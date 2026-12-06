# Auditoria Técnica — LOTE 2 (Parte 1): Hardware Tune, Datapath Kernel, Flowtable Híbrido, Hotplug e Conntrack

- **Projeto / Versão verificada:** ARK Router `2.2.31` (`VERSION` = `2.2.31`, `Makefile:L4` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"` — sem divergência).
- **Auditor:** `lote2` (perspectiva de revisor `netdev` / `cake@lists.bufferbloat.net`).
- **Modo:** Somente leitura do código-fonte.
- **Índice consolidado:** [AUDIT_LOTE_2.md](AUDIT_LOTE_2.md) (consolida Parte 1, Parte 2 [`sqm.sh`] e Parte 3 [`qos-ingress.sh`, `qos-resources.sh`, `ark_hfsc_fqcodel.qos`, `ark-firewall-guard`, `15-ark-dscp-priority.nft`]).

## Cobertura da Parte 1

Comando real utilizado para contagem de funções em todos os arquivos desta parte:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' \
  root/usr/lib/ark/hw-tune.sh \
  root/etc/init.d/ark-hardware-tune \
  root/etc/hotplug.d/iface/98-ark-hardware-tune \
  root/etc/hotplug.d/net/90-ark-rps-tune \
  root/etc/sysctl.d/99-ark-conntrack.conf
```
Verificação adicional de bashismo `function nome`: `rg -n '^\s*function ' ...` retornou `0` ocorrências.

| Arquivo | Linhas | Funções encontradas | Funções auditadas | Observação |
|---|---:|---:|---:|---|
| `root/usr/lib/ark/hw-tune.sh` | 2134 | 36 | 36/36 | Biblioteca POSIX compartilhada |
| `root/etc/init.d/ark-hardware-tune` | 487 | 10 | 10/10 | Script `rc.common` (`START=98`) |
| `root/etc/hotplug.d/iface/98-ark-hardware-tune` | 107 | 2 | 2/2 | + fichas dos blocos top-level (`L1-L8`, `L18-L46`, `L73-L107`) |
| `root/etc/hotplug.d/net/90-ark-rps-tune` | 94 | 0 | 0/0 | Script sem funções — ficha do script + 6 blocos lógicos |
| `root/etc/sysctl.d/99-ark-conntrack.conf` | 9 | 0 | 0/0 | Config `sysctl.d` — ficha do arquivo + cada diretiva (6 chaves) |
| **Total Parte 1** | **2831** | **48** | **48/48** | **100% coberto** |

---

## 1. `root/usr/lib/ark/hw-tune.sh`

- **Funções encontradas:** 36 | **Funções auditadas:** 36/36
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/hw-tune.sh`

### `ark_hw_cpu_bitmask()` (`root/usr/lib/ark/hw-tune.sh:L10-L24`) — Nota: C
- **O que faz e papel arquitetural:** Converte um índice de CPU decimal (`0..63`) em máscara hexadecimal com um único bit ligado para escrita em `smp_affinity`, `xps_cpus` e `taskset -p`.
- **Contrato / forma correta de chamar:** `$1` = índice inteiro de CPU (não-numérico vira `0`, clamp em `[0, 63]`). Sem globais obrigatórias nem `source` prévio. Saída em stdout (`[0-9a-f]+`), exit code `0`.
- **Chamadores reais e ordem:** Chamada internamente por `ark_hw_tune_irq_affinity()` (`hw-tune.sh:L743,L770`) e `ark_hw_apply_xps_all()` (`hw-tune.sh:L1223`). Todos passam índices numéricos válidos.
- **Auditoria de engenharia:** POSIX/BusyBox `ash` limpo (`local`, quoting correto, sem bashismos), mas spawna um processo `awk` a cada chamada dentro de loops de filas IRQ/TX. Sem risco de injeção (sanitização `case "$idx" in ''|*[!0-9]*)`). **Defeito de contrato acima de 32 CPUs (`L2-P1-101`):** o comentário na `L6` promete `safe up to 64 CPUs`, porém para `idx >= 32` emite 9–16 dígitos hexadecimais contínuos sem vírgula separadora a cada 32 bits (ex.: CPU 32 -> `100000000` em vez de `1,00000000`).
- **Confronto com upstream:** No Linux v6.6 (`lib/bitmap.c:L866-L942`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap.c?h=v6.6`) e v6.12 (`lib/bitmap-str.c:L433-L510`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap-str.c?h=v6.12`), `bitmap_get_x32_reverse()` parseia chunks de no máximo 32 bits (8 dígitos hex) separados por vírgula e retorna `-EOVERFLOW` se houver 9º dígito contíguo (`if (hex_to_bin(*end--) >= 0) return ERR_PTR(-EOVERFLOW);`). Como `store_rps_map()` (`net/core/net-sysfs.c:L920`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`), `xps_cpus` e `/proc/irq/*/smp_affinity` usam `bitmap_parse()`, qualquer CPU `>= 32` falha silenciosamente (`2>/dev/null || true`). Nota: `taskset -p` (`L771`) aceita hex sem vírgula, portanto uma flag opcional `--no-comma` ou formatação específica para `taskset` é necessária.
- **Sugestão (Nota C — `L2-P1-101`):**
  - **Problema:** Saída sem vírgula a cada 8 dígitos hex falha com `-EOVERFLOW` em sysfs/procfs para CPUs `32..63`.
  - **Antes (`hw-tune.sh:L16-L23`):**
    ```sh
    		nib = int(idx / 4);
    		bit = idx % 4;
    		val = 1;
    		for (i = 0; i < bit; i++) val *= 2;
    		hex = sprintf("%x", val);
    		for (i = 0; i < nib; i++) hex = hex "0";
    		print hex;
    ```
  - **Depois:**
    ```sh
    		nib = int(idx / 4);
    		bit = idx % 4;
    		val = 1;
    		for (i = 0; i < bit; i++) val *= 2;
    		hex = sprintf("%x", val);
    		for (i = nib - 1; i >= 0; i--) {
    			if (sep && ((i + 1) % 8 == 0)) hex = hex ",";
    			hex = hex "0";
    		}
    		print hex;
    ```
    (Passando `-v sep=1` para sysfs/procfs e `sep=0` para `taskset -p`, ou usando `taskset -p -c "$chosen_cpu"` que aceita lista decimal de CPUs conforme BusyBox `CONFIG_FEATURE_TASKSET_CPULIST`.)
  - **Impacto:** Compatibilidade real com hosts x86_64/ARM64 de 33–64 CPUs em `/proc/irq/*/smp_affinity` e `xps_cpus`.

### `ark_hw_cpus_to_bitmask()` (`root/usr/lib/ark/hw-tune.sh:L27-L55`) — Nota: C
- **O que faz e papel arquitetural:** Converte uma lista de índices de CPU separados por espaço/vírgula em máscara hexadecimal combinada para `rps_cpus` e `xps_cpus`.
- **Contrato / forma correta de chamar:** `$1` = lista de inteiros (`"0 4 5 6 7"`). Ignora tokens não-numéricos ou fora de `0..63`; imprime `"0"` se lista vazia. Sem dependências externas além de `awk`.
- **Chamadores reais e ordem:** Chamada por `ark_hw_compute_rps_target()` (`hw-tune.sh:L502,L512,L523,L541,L550,L559,L573,L582,L591,L609,L618,L627`) e `ark_hw_apply_xps_all()` (`hw-tune.sh:L1236`).
- **Auditoria de engenharia:** Lógica de acumulação por nibble (4 bits) evita overflow de inteiro 32-bit no BusyBox `awk`. Entretanto, incorre no mesmo defeito de `ark_hw_cpu_bitmask()` (`L2-P1-101`): quando `max_nib >= 8` (CPU `>= 32`), concatena todos os nibbles sem vírgula entre grupos de 8 dígitos (`L48-L50`), causando `-EOVERFLOW` em `bitmap_parse()`.
- **Confronto com upstream:** `lib/bitmap-str.c:L433-L510` (v6.12) e `lib/bitmap.c:L866-L942` (v6.6) exigem vírgula separando palavras de 32 bits (8 caracteres hex); `Documentation/networking/scaling.rst` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`) e `net/core/net-sysfs.c:L920` encaminham `rps_cpus` diretamente a `bitmap_parse()`.
- **Sugestão (Nota C — `L2-P1-101`):**
  - **Problema:** Máscaras > 32 bits rejeitadas silenciosamente por `rps_cpus` e `xps_cpus`.
  - **Antes (`hw-tune.sh:L48-L53`):**
    ```sh
    		for (k = max_nib; k >= 0; k--) {
    			out = out sprintf("%x", nibble[k] + 0);
    		}
    		sub(/^0+/, "", out);
    		if (out == "") out = "0";
    		print out;
    ```
  - **Depois:**
    ```sh
    		for (k = max_nib; k >= 0; k--) {
    			out = out sprintf("%x", nibble[k] + 0);
    			if (k > 0 && (k % 8 == 0)) out = out ",";
    		}
    		sub(/^0+/, "", out);
    		if (out == "" || out ~ /^,/) out = "0" out;
    		print out;
    ```
  - **Impacto:** Elimina falha silenciosa de RPS/XPS em roteadores/gateways x86_64/ARM64 com mais de 32 threads.

### `_ark_hw_uci()` (`root/usr/lib/ark/hw-tune.sh:L61-L67`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper interno de `uci -q` que injeta `-c "${ARK_ROOT}/etc/config"` quando `ARK_ROOT` está definido, garantindo hermeticidade nos testes de sandbox.
- **Contrato / forma correta de chamar:** `$@` = argumentos padrão de `uci` (`get`, `set`, `show`, `commit`). Lê global `ARK_ROOT`. Propaga stdout e exit code do `uci`.
- **Chamadores reais e ordem:** Chamada em 34 pontos dentro de `hw-tune.sh` e também diretamente por `root/etc/hotplug.d/net/90-ark-rps-tune:L33,L35,L36,L87` (que faz `source` de `hw-tune.sh` em `L12`).
- **Auditoria de engenharia:** POSIX limpo, quoting adequado (`"$@"`). Pequena violação de encapsulamento: função prefixada com `_` (privada) é chamada externamente por `90-ark-rps-tune`. Além disso, cada chamada em loops (`show` + vários `get` por seção) gera 3–5 forks de `uci` onde um único `uci show` ou cache em memória bastaria (`L2-P2-108`).
- **Confronto com upstream:** Sintaxe `uci -q -c <dir>` validada contra documentação oficial do UCI (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão (Nota A):**
  - **Problema:** Função privada (`_ark_hw_uci`) usada fora do módulo (`90-ark-rps-tune`) e múltiplos forks de `uci` em hotplug.
  - **Antes (`hw-tune.sh:L61-L67`):**
    ```sh
    _ark_hw_uci() {
    	if [ -n "${ARK_ROOT:-}" ]; then
    		uci -q -c "${ARK_ROOT}/etc/config" "$@"
    	else
    		uci -q "$@"
    	fi
    }
    ```
  - **Depois:**
    ```sh
    ark_hw_uci() {
    	if [ -n "${ARK_ROOT:-}" ]; then
    		uci -q -c "${ARK_ROOT}/etc/config" "$@"
    	else
    		uci -q "$@"
    	fi
    }
    _ark_hw_uci() { ark_hw_uci "$@"; }
    ```
  - **Impacto:** Clareza de API interna e manutenção.

### `ark_hw_resolve_phys_dev()` (`root/usr/lib/ark/hw-tune.sh:L70-L102`) — Nota: A
- **O que faz e papel arquitetural:** Resolve um dispositivo lógico (`pppoe-wan`), VLAN 802.1Q (`eth1.10`) ou seção UCI `@device` (`config device`) para o netdev físico subjacente (`eth1`).
- **Contrato / forma correta de chamar:** `$1` = nome do dispositivo ou `pppoe-<iface>`. Lê `ARK_ROOT` via `_ark_hw_uci`. Retorna nome físico em stdout e exit `0` (vazio se `$1` vazio ou interface PPPoE sem `device`/`ifname`).
- **Chamadores reais e ordem:** `hw-tune.sh:L120` (`ark_hw_list_wan_phys_devs`), `hw-tune.sh:L169` (`ark_hw_is_pppoe_wan_dev`), `hw-tune.sh:L1327` (`ark_hw_sync_pppoe_parent_rxhash`), `root/etc/hotplug.d/net/90-ark-rps-tune:L38`.
- **Auditoria de engenharia:** POSIX puro, seguro contra word-splitting em `dev` (usa `printf '%s\n'`). Nota: `local root_prefix="${ARK_ROOT:-}"` (`L72`) não é utilizada no corpo da função. Para nomes com VLAN QinQ (`eth1.10.20`), `${dev%%.*}` extrai corretamente `eth1`. Entretanto, se `network.$s` for `config device` do tipo `macvlan` ou `8021q`, a opção UCI padrão em OpenWrt 21.02–25.12 é `ifname` (verificada em `L94` com fallback para `device` — correto). Limitação menor: para `device` que aponta para uma `bridge` (raro em WAN), `ifname` não existe (usa `ports`), retornando a própria bridge.
- **Confronto com upstream:** Modelo UCI `network.<iface>.device` (OpenWrt 21.02–25.12) com fallback `ifname` (OpenWrt 19.07) e `config device` com `name`/`ifname` conforme `https://openwrt.org/docs/guide-user/network/uci_manage_interfaces`.
- **Sugestão (Nota A):**
  - **Problema:** Variável morta `root_prefix` em `L72` e múltiplos forks de `uci` em `L92-L98`.
  - **Antes (`hw-tune.sh:L71-L73`):**
    ```sh
    	local dev="$1"
    	local root_prefix="${ARK_ROOT:-}"
    	local uci_iface="" parent="" s=""
    ```
  - **Depois:**
    ```sh
    	local dev="$1"
    	local uci_iface="" parent="" s=""
    ```
  - **Impacto:** Limpeza de código sem alteração funcional.

### `ark_hw_list_wan_phys_devs()` (`root/usr/lib/ark/hw-tune.sh:L105-L131`) — Nota: A
- **O que faz e papel arquitetural:** Enumera, deduplicados e separados por espaço, todos os dispositivos WAN ativos (tanto a subinterface VLAN quanto o netdev físico pai), respeitando `wan1_disabled` e `auto='0'`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `network` via `_ark_hw_uci`. Imprime lista separada por espaço em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1262,L1740`, `ark-hardware-tune:L359`, `90-ark-rps-tune:L49`, `sqm.sh:L163,L417,L434,L452,L520`, `system_hardware_leds.sh:L1315`.
- **Auditoria de engenharia:** POSIX puro, deduplicação limpa via `case " $out "`. Filtra corretamente `wan6`/`*_6`/`*6`, `proto=none`, `auto=0`, `wan1_disabled=1`, aliases `@*`, `lo`, `br-*`, `pppoe-*`, `wg*`, `tun*`, `tap*`. Observação: em `L111`, o filtro `*6` descartaria uma hipotética interface chamada `wan6` (correto) mas também `wan16` (edge case improvável, mas `wan[0-9]*_6|wan6` seria mais preciso que `*6`). Em `L119`, se a WAN estiver configurada sobre uma bridge (`br-wan`, incomum mas possível em setups com bridge IPTV), ela é ignorada.
- **Confronto com upstream:** Convenção de interfaces WAN (`wan`, `wan2`, `wwan`) e `device`/`ifname` do `netifd` (`https://openwrt.org/docs/guide-user/network/uci_manage_interfaces`).
- **Sugestão (Nota A):**
  - **Problema:** Glob `*6` em `L111` é amplo demais (descartaria `wwan6` corretamente, mas também `wan16`).
  - **Antes (`hw-tune.sh:L111`):**
    ```sh
    				case "$sec" in wan6|*_6|*6) [ "$sec" = "wan" ] || continue ;; esac
    ```
  - **Depois:**
    ```sh
    				case "$sec" in wan6|wwan6|*_6|wan[0-9]*_6|wan[0-9]*v6) continue ;; esac
    ```
  - **Impacto:** Evita falso descarte de seções multi-WAN numeradas terminadas em `6`.

### `ark_hw_netdev_rx_queues()` (`root/usr/lib/ark/hw-tune.sh:L134-L142`) — Nota: S
- **O que faz e papel arquitetural:** Conta quantas filas de recepção (`queues/rx-*`) o kernel expõe em sysfs para uma interface de rede.
- **Contrato / forma correta de chamar:** `$1` = nome da interface. Lê `ARK_ROOT`. Imprime inteiro `>= 0` em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L457` (`ark_hw_compute_rps_target`).
- **Auditoria de engenharia:** POSIX puro, zero forks externos (usa glob nativo do shell + `[ -d "$q" ]` que trata glob não expandido com segurança). Quoting completo em `"${root_prefix}/sys/class/net/${iface}"`.
- **Confronto com upstream:** Diretórios `/sys/class/net/<dev>/queues/rx-<n>` criados por `net_rx_queue_update_kobjects()` em `net/core/net-sysfs.c` (v6.6/v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`) e documentados em `Documentation/networking/scaling.rst:L216`.
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_netdev_tx_queues()` (`root/usr/lib/ark/hw-tune.sh:L145-L153`) — Nota: S
- **O que faz e papel arquitetural:** Conta quantas filas de transmissão (`queues/tx-*`) o kernel expõe em sysfs para uma interface de rede.
- **Contrato / forma correta de chamar:** `$1` = nome da interface. Lê `ARK_ROOT`. Imprime inteiro `>= 0` em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1209` (`ark_hw_apply_xps_all`). Nota: deveria ser usada também por `ark-hardware-tune:L391` para evitar 16–32 forks de `tc` em filas inexistentes (ver `L2-P1-103`).
- **Auditoria de engenharia:** POSIX puro, zero forks, seguro contra glob vazio.
- **Confronto com upstream:** Diretórios `/sys/class/net/<dev>/queues/tx-<n>` documentados em `Documentation/networking/scaling.rst:L531` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_is_pppoe_wan_dev()` (`root/usr/lib/ark/hw-tune.sh:L156-L175`) — Nota: A
- **O que faz e papel arquitetural:** Predicado booleano (exit `0`/`1`) que verifica se um dispositivo físico ou VLAN sustenta uma interface WAN configurada com `proto='pppoe'`.
- **Contrato / forma correta de chamar:** `$1` = nome do dispositivo (`eth1`, `eth1.10`). Lê UCI `network` via `_ark_hw_uci`. Retorna `0` se for subjacente a PPPoE, `1` caso contrário.
- **Chamadores reais e ordem:** `hw-tune.sh:L466` (`ark_hw_compute_rps_target`).
- **Auditoria de engenharia:** POSIX limpo. Pequeno detalhe: diferente de `ark_hw_list_wan_phys_devs()` (`L114-L116`), não verifica `auto='0'` nem `wan1_disabled='1'`. Se uma WAN PPPoE estiver desativada (`auto='0'`) e o mesmo dispositivo físico tiver sido reutilizado por outra interface IPoE (`wan2`), `ark_hw_is_pppoe_wan_dev()` ainda retornaria `0` e forçaria `rps=0` nessa interface IPoE.
- **Confronto com upstream:** Opção UCI `network.<iface>.auto` e `proto='pppoe'` do `netifd` (`https://openwrt.org/docs/guide-user/network/uci_manage_interfaces`).
- **Sugestão (Nota A):**
  - **Problema:** Ignora `auto='0'` e `wan1_disabled='1'` ao testar se a interface PPPoE está ativa.
  - **Antes (`hw-tune.sh:L165-L167`):**
    ```sh
    		proto="$(_ark_hw_uci get "network.${sec}.proto" || echo '')"
    		[ "$proto" = "pppoe" ] || continue
    		wdev="$(_ark_hw_uci get "network.${sec}.device" || _ark_hw_uci get "network.${sec}.ifname" || echo '')"
    ```
  - **Depois:**
    ```sh
    		proto="$(_ark_hw_uci get "network.${sec}.proto" || echo '')"
    		[ "$proto" = "pppoe" ] || continue
    		[ "$(_ark_hw_uci get "network.${sec}.auto" || echo 1)" = "0" ] && continue
    		[ "$sec" = "wan" ] && [ "$(_ark_hw_uci get network.ark_ports.wan1_disabled || echo 0)" = "1" ] && continue
    		wdev="$(_ark_hw_uci get "network.${sec}.device" || _ark_hw_uci get "network.${sec}.ifname" || echo '')"
    ```
  - **Impacto:** Evita falso positivo em cenários de migração PPPoE -> IPoE com seção PPPoE desativada.

### `ark_hw_ccd0_worker_cpus()` (`root/usr/lib/ark/hw-tune.sh:L178-L240`) — Nota: A
- **O que faz e papel arquitetural:** Em sistemas multi-CCD/multi-L3 com `>= 8` CPUs (ex.: AMD Ryzen/EPYC x86_64), identifica os CPUs trabalhadores dentro do domínio L3 de `cpu0` (preferindo cores físicos primários via `thread_siblings_list` para evitar SMT e tráfego inter-CCD), excluindo os CPUs reservados para IRQs de Ethernet (`1`, `2`) e Wi-Fi (`3`).
- **Contrato / forma correta de chamar:** `$1` = total de CPUs (`cores`), `$2` = `wifi_active` (`0` ou `1`, default `0`). Lê `${ARK_ROOT}/sys/devices/system/cpu/...`. Imprime lista de CPUs separada por espaço (ou vazio se não for multi-L3 / `< 8` cores); exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L500,L539,L571,L607` (`ark_hw_compute_rps_target`).
- **Auditoria de engenharia:** POSIX limpo, valida `l3_cnt < cores` (`L212`) para atuar somente quando há múltiplos domínios L3 (evitando restringir CPUs em um Intel monolítico 8-core onde todos compartilham L3). Observação técnica: assume que o nível L3 está sempre em `cache/index3` (`L187`), o que é verdadeiro em x86_64 padrão (`index0=L1d, index1=L1i, index2=L2, index3=L3`), mas em alguns ARM64 big.LITTLE/server ou sistemas com cache unificado, L3 pode estar em `index2` ou ausente — ler `cache/index*/level == 3` seria mais portável. Em `L234`, `$wifi_active` não é sanitizado contra valor não-numérico antes de `-eq 1`.
- **Confronto com upstream:** `Documentation/networking/scaling.rst:L228` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`) recomenda explicitamente alinhar `rps_cpus` ao mesmo domínio de memória/cache da IRQ; sysfs `cache/index*/shared_cpu_list` e `topology/thread_siblings_list` documentados em `Documentation/ABI/testing/sysfs-devices-system-cpu` (v6.6/v6.12).
- **Sugestão (Nota A):**
  - **Problema:** `index3` hardcoded e `$wifi_active` sem sanitização numérica.
  - **Antes (`hw-tune.sh:L187-L188`):**
    ```sh
    	l3_file="${root_prefix}/sys/devices/system/cpu/cpu0/cache/index3/shared_cpu_list"
    	[ -r "$l3_file" ] || return 0
    ```
  - **Depois:**
    ```sh
    	local idx_d
    	l3_file=""
    	for idx_d in "${root_prefix}/sys/devices/system/cpu/cpu0/cache"/index*; do
    		[ "$(cat "$idx_d/level" 2>/dev/null || echo 0)" = "3" ] || continue
    		[ -r "$idx_d/shared_cpu_list" ] && { l3_file="$idx_d/shared_cpu_list"; break; }
    	done
    	[ -n "$l3_file" ] || return 0
    ```
  - **Impacto:** Portabilidade entre arquiteturas x86_64 e ARM64 multi-cluster.

### `ark_hw_detect_wifi_active()` (`root/usr/lib/ark/hw-tune.sh:L243-L274`) — Nota: A
- **O que faz e papel arquitetural:** Detecta se há subsistema Wi-Fi ativo (netdevs `operstate != down`, IRQs de drivers Wi-Fi em `/proc/interrupts` ou rádios habilitados em UCI `wireless`) para decidir se um core deve ser isolado para IRQs Wi-Fi.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/sys/class/net`, `/proc/interrupts` e UCI `wireless`. Retorna exit `0` (ativo) ou `1` (ausente/desabilitado).
- **Chamadores reais e ordem:** `hw-tune.sh:L655,L1261`, `ark-hardware-tune:L358`, `90-ark-rps-tune:L48`, `sqm.sh:L162,L504`, `system_hardware_leds.sh:L1314`.
- **Auditoria de engenharia:** Boa heurística com precedência correta (netdev `up` vence; todos os rádios UCI `disabled='1'` retornam `1` mesmo com módulo PCIe carregado). Ponto de atenção: em `L254`, `grep -qE '...|rtl|...' /proc/interrupts` pode gerar falso positivo em roteadores wired-only com NIC Ethernet Realtek cujo IRQ contenha `rtl` (ex.: `rtl8169`/`rtl8125` se o driver ou PCIe reportar `rtl`), embora o driver mainstream use `r8169`/`r8125` e `enp*`. Também em `L247`, interfaces Wi-Fi `mld*` (Wi-Fi 7 MLO) não constam no glob (cobertas indiretamente por `phy*`/`mt79` IRQ, mas vale listar).
- **Confronto com upstream:** Convenção de nomes de netdev `phy*-ap*` do OpenWrt 23.05–25.12 (`https://openwrt.org/docs/guide-user/network/wifi/basic`), `operstate` via RFC 2863 (`net/core/net-sysfs.c`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`).
- **Sugestão (Nota A):**
  - **Problema:** Padrão `rtl` em `L254` é amplo para IRQs (pode colidir com controladores Ethernet Realtek) e `mld*` não está no glob de netdevs.
  - **Antes (`hw-tune.sh:L247,L254`):**
    ```sh
    	for d in "${root_prefix}/sys/class/net"/phy* "${root_prefix}/sys/class/net"/wlan* "${root_prefix}/sys/class/net"/ath* "${root_prefix}/sys/class/net"/ra*; do
    ...
    	if grep -qE 'mt76|mt79|ath|qca|rtw|rtl|brcm|wifi|wlan' "${root_prefix}/proc/interrupts" 2>/dev/null; then
    ```
  - **Depois:**
    ```sh
    	for d in "${root_prefix}/sys/class/net"/phy* "${root_prefix}/sys/class/net"/wlan* "${root_prefix}/sys/class/net"/ath* "${root_prefix}/sys/class/net"/ra* "${root_prefix}/sys/class/net"/mld*; do
    ...
    	if grep -qE 'mt76|mt79|ath[0-9]|qca|rtw|rtl8[0-9]{3}c|rtl88|brcmfmac|iwlwifi|wifi|wlan' "${root_prefix}/proc/interrupts" 2>/dev/null; then
    ```
  - **Impacto:** Evita reservar core Wi-Fi erroneamente em roteadores wired-only com NICs Realtek.

### `ark_hw_has_ingress_sqm()` (`root/usr/lib/ark/hw-tune.sh:L281-L291`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se existe ao menos uma fila SQM ativa (`enabled='1'`) com modelagem de ingresso configurada (`download > 0`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `sqm` via `_ark_hw_uci`. Retorna `0` se houver ingress SQM ativo, `1` caso contrário.
- **Chamadores reais e ordem:** `hw-tune.sh:L393` (`ark_hw_apply_iface_latency`).
- **Auditoria de engenharia:** POSIX limpo, sanitiza `dl` contra valores não-numéricos (`L287`). Sem efeitos colaterais.
- **Confronto com upstream:** Semântica de `sqm.<sec>.download='0'` (desabilita modelagem de ingress em `sqm-scripts`: `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_latency_profile()` (`root/usr/lib/ark/hw-tune.sh:L294-L323`) — Nota: A
- **O que faz e papel arquitetural:** Calcula o perfil unificado de latência/NAPI/GRO/GSO em variáveis globais (`ARK_LAT_MODE`, `ARK_GRO_CAP`, `ARK_GRO_TO`, `ARK_NAPI_DEF`, `ARK_BUDGET_USECS`) conforme o modo operacional (`sqm`, `hw_offload` ou `cpu_only`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `sqm` e `firewall.@defaults[0].flow_offloading_hw`. Exporta (no escopo do shell chamador) as 5 globais `ARK_*`; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L389`, `ark-hardware-tune:L174`, `90-ark-rps-tune:L46`, `sqm.sh:L402`.
- **Auditoria de engenharia:** POSIX puro, fonte única de verdade que evita conflito entre `ark-hardware-tune`, `90-ark-rps-tune` e `sqm.sh`. Observações técnicas:
  1. Em `sqm` (`L306-L309`): `ARK_GRO_CAP=8192`, `ARK_GRO_TO=20000` (20 µs), `ARK_NAPI_DEF=2`, `ARK_BUDGET_USECS=4000`. Valores tecnicamente sólidos para reduzir rajadas GSO/GRO antes do CAKE (`sch_cake.c` divide GSO por padrão, mas limitar `gro_max_size`/`gso_max_size` em 8 KB reduz atraso de serialização no ingress/egress).
  2. Em `cpu_only` (`L319-L320`): `ARK_GRO_TO=50000` (50 µs) com `ARK_NAPI_DEF=4` mantém o hrtimer de NAPI adiando IRQs por até 4 × 50 µs = 200 µs após o fim de um burst, o que reduz carga de interrupção em forwarding puro via CPU, mas adiciona até 50–200 µs de latência tail em fluxos esparsos (jogos/VoIP sem SQM).
  3. Em `L297`: `grep -q "\.enabled='1'"` pode casar um hipotético comentário ou seção que não seja `=queue` se existir outra seção em `/etc/config/sqm`, embora na prática UCI `sqm` só tenha seções `queue`.
- **Confronto com upstream:** `net/core/dev.c` (v6.6 L10643+, v6.12 L6235-L6245 e L11063-L11064: `netdev_sw_irq_coalesce_default_on()` usa `gro_flush_timeout = 20000` ns e `napi_defer_hard_irqs = 1`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`). Em `napi_complete_done()`, `napi_defer_hard_irqs` só produz efeito quando `gro_flush_timeout > 0` (`L6243`), ambos definidos em conjunto aqui — correto.
- **Sugestão (Nota A):**
  - **Problema:** No modo `cpu_only`, `ARK_GRO_TO=50000` e `ARK_NAPI_DEF=4` é mais agressivo que o default `20000`/`1` do kernel e pode elevar jitter em tráfego interativo sem SQM.
  - **Antes (`hw-tune.sh:L319-L320`):**
    ```sh
    		ARK_GRO_TO=50000
    		ARK_NAPI_DEF=4
    ```
  - **Depois:**
    ```sh
    		ARK_GRO_TO=20000
    		ARK_NAPI_DEF=2
    ```
  - **Impacto:** Reduz cauda de latência (até ~150 µs a menos em rajadas esparsas) mantendo coalescência SW eficiente em forwarding CPU-only.

### `ark_hw_apply_budget_usecs()` (`root/usr/lib/ark/hw-tune.sh:L327-L345`) — Nota: A
- **O que faz e papel arquitetural:** Aplica `net.core.netdev_budget_usecs` com escalonamento automático (`$target`, `8000`, `10000`, `20000`) para respeitar o piso mínimo dinâmico imposto pelo `CONFIG_HZ` do kernel (guardrail `AL-ARK-013`).
- **Contrato / forma correta de chamar:** `$1` = valor alvo em microssegundos (default `8000`). Lê `ARK_ROOT` (em sandbox apenas ecoa `$target`). Imprime o valor efetivamente aceito em stdout; exit `0`.
- **Chamadores reais e ordem:** `ark-hardware-tune:L307`, `sqm.sh:L412`, `system_hardware_leds.sh:L1431`.
- **Auditoria de engenharia:** **Guardrail `AL-ARK-013` respeitado integralmente.** Único ponto menor (`L2-P2-108`): não sanitiza `$target` não-numérico antes do teste `[ "$cand" -lt "$target" ]` (`L338`); em `L339`, se `$target` contiver caracteres inválidos, o `sysctl` falha e o loop prossegue, mas sanitizar logo na entrada evita comportamento indefinido.
- **Confronto com upstream:** Confirmado diretamente em `net/core/sysctl_net_core.c` em `linux-6.6.y` (`L34,L617`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=linux-6.6.y`) e `linux-6.12.y` (`L37,L584`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=linux-6.12.y`): `static int netdev_budget_usecs_min = 2 * USEC_PER_SEC / HZ;` usado como `.extra1` em `proc_dointvec_minmax`. Assim, em ARM/ARM64/MIPS com `HZ=100`, o piso é `20000` µs (qualquer valor `< 20000` retorna `-EINVAL`); em `HZ=250` é `8000` µs; em `HZ=1000` é `2000` µs. Além disso, em `net/core/dev.c` (`net_rx_action()`, v6.6 L6722, v6.12 L6934), o limite de tempo usa `usecs_to_jiffies(netdev_budget_usecs)` (2 jiffies), explicando a razão do piso.
- **Sugestão (Nota A — `L2-P2-108`):**
  - **Problema:** Falta sanitização numérica de `$target` antes da comparação `-lt`.
  - **Antes (`hw-tune.sh:L328-L330`):**
    ```sh
    	local target="${1:-8000}"
    	local root_prefix="${ARK_ROOT:-}"
    ```
  - **Depois:**
    ```sh
    	local target="${1:-8000}"
    	local root_prefix="${ARK_ROOT:-}"
    	case "$target" in ''|*[!0-9]*) target=8000 ;; esac
    ```
  - **Impacto:** Robustez defensiva contra entradas malformadas.

### `ark_hw_apply_gso_gro_caps()` (`root/usr/lib/ark/hw-tune.sh:L350-L379`) — Nota: S
- **O que faz e papel arquitetural:** Aplica `txqueuelen`, `gso_max_size`/`gso_ipv4_max_size` e `gro_max_size`/`gro_ipv4_max_size` em chamadas `ip link set` separadas para que kernels `<= 6.2` (sem os atributos IPv4 BIG TCP) não abortem os ajustes suportados.
- **Contrato / forma correta de chamar:** `$1` = `dev`, `$2` = `gro_sz` (opcional), `$3` = `gso_sz` (opcional), `$4` = `txq` (opcional). Em `ARK_ROOT`, só executa `ip` se o binário estiver no sandbox (`/tmp/*`, `${ARK_ROOT}*`, `/var/folders/*`), protegendo o host de testes. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L403,L409,L424` (`ark_hw_apply_iface_latency`), `sqm.sh:L130`, `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L242`. Todos respeitam a ordem `<dev> <gro_sz> <gso_sz> <txq>`.
- **Auditoria de engenharia:** POSIX limpo, blindagem excelente contra execução de `ip` real em testes de sandbox e excelente separação de chamadas netlink para compatibilidade 19.07–25.12.
- **Confronto com upstream:** `net/core/rtnetlink.c` v6.6 (`L1081-L1084,L1958-L1984`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.6`) e v6.12 (`L1116-L1119,L2035-L2061`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.12`) expõem `IFLA_GSO_MAX_SIZE`, `IFLA_GRO_MAX_SIZE`, `IFLA_GSO_IPV4_MAX_SIZE` e `IFLA_GRO_IPV4_MAX_SIZE` (os dois últimos adicionados no Linux 6.3 com BIG TCP IPv4). A separação das chamadas evita `EINVAL`/`EOPNOTSUPP` em bloco em kernels 5.4/5.15/6.1.
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_apply_iface_latency()` (`root/usr/lib/ark/hw-tune.sh:L382-L427`) — Nota: A
- **O que faz e papel arquitetural:** Aplica de forma unificada `gro_flush_timeout`, `napi_defer_hard_irqs`, features `ethtool -K` (`gro`, `gso`, `rx-gro-list off`, `rx-udp-gro-forwarding on`) e caps GSO/GRO/`txqueuelen` a uma interface individual conforme sua classe (`pppoe*`, `ifb*` ou física Ethernet/DSA).
- **Contrato / forma correta de chamar:** `$1` = nome da interface. Lê `ARK_ROOT` e `ARK_LAT_MODE`/`ARK_GRO_CAP`/`ARK_GRO_TO`/`ARK_NAPI_DEF` (se `ARK_GRO_CAP` estiver vazio, chama `ark_hw_latency_profile()`). Exit `0`.
- **Chamadores reais e ordem:** `98-ark-hardware-tune:L52-L53`, `90-ark-rps-tune:L58,L69`, `ark-hardware-tune:L372`, `sqm.sh:L420,L424,L428`.
- **Auditoria de engenharia:** Boa arquitetura de decoupling:
  - Em `pppoe*` (`L399-L404`): zera `gro_flush_timeout`/`napi_defer_hard_irqs` (túnel virtual sem NAPI hardware) e aplica `txqueuelen 128` + `gso_max_size`.
  - Em `eth*|lan*|...` escravizadas a uma bridge (`[ -e "$iface_dir/master" ]`, `L413-L416`): preserva `65536` para throughput LAN wire-speed, mantendo `eff_gro`/`eff_gso` reduzidos apenas em portas WAN.
  - Em `L421`: `ethtool -K "$iface" rx-gro-list off` previne bugs de `GRO_FRAGLIST` + forwarding/encapsulamento conhecidos no OpenWrt/netfilter.
  - Pequena lacuna: `L419-L423` não checa `command -v ethtool` (inofensivo com `2>/dev/null || true`, mas gera 3 tentativas de fork/lookup se `ethtool` não estiver instalado) e não há captura em `saved_*` dos valores originais de `txqueuelen`/`gro_flush_timeout`/`ethtool` para reversão caso `hardware_tune` seja desativado.
- **Confronto com upstream:** `gro_flush_timeout` e `napi_defer_hard_irqs` em `net/core/net-sysfs.c:L416-L445` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`) e `net/core/dev.c:L6235-L6245`; features `NETIF_F_GRO_FRAGLIST` (`rx-gro-list`) e `NETIF_F_GRO_UDP_FWD` (`rx-udp-gro-forwarding`) válidas no Linux 6.6 e 6.12.
- **Sugestão (Nota A):**
  - **Problema:** Invoca `ethtool` 3 vezes por interface sem verificar `command -v ethtool`, e não guarda estado inicial para reversão.
  - **Antes (`hw-tune.sh:L419-L423`):**
    ```sh
    			if [ -z "$root_prefix" ]; then
    				ethtool -K "$iface" gro on gso on 2>/dev/null || true
    				ethtool -K "$iface" rx-gro-list off 2>/dev/null || true
    				ethtool -K "$iface" rx-udp-gro-forwarding on 2>/dev/null || true
    			fi
    ```
  - **Depois:**
    ```sh
    			if [ -z "$root_prefix" ] && command -v ethtool >/dev/null 2>&1; then
    				ethtool -K "$iface" gro on gso on 2>/dev/null || true
    				ethtool -K "$iface" rx-gro-list off 2>/dev/null || true
    				ethtool -K "$iface" rx-udp-gro-forwarding on 2>/dev/null || true
    			fi
    ```
  - **Impacto:** Evita forks inúteis em roteadores sem `ethtool` instalado.

### `ark_hw_compute_rps_target()` (`root/usr/lib/ark/hw-tune.sh:L434-L639`) — Nota: B
- **O que faz e papel arquitetural:** Calcula a máscara hexadecimal de RPS ideal para uma interface exclusivamente a partir da topologia de CPU (`cores`, `wifi_active`, multi-CCD L3, filas RX RSS e tipo de WAN PPPoE vs IPoE), desacoplada do tier de RAM.
- **Contrato / forma correta de chamar:** `$1` = `iface`, `$2` = `cpu_cores`, `$3` = `wifi_active` (`0`/`1`), `$4` = `wan_phys_list` (opcional). Lê `ARK_ROOT`. Imprime máscara hex em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1270`, `ark-hardware-tune:L365`, `90-ark-rps-tune:L52,L60`, `sqm.sh:L168,L508`, `system_hardware_leds.sh:L1324`. Todos passam os 4 argumentos na ordem correta.
- **Auditoria de engenharia:** Design arquitetural sólido:
  - Desliga RPS (`0`) em virtuais (`lo|ifb*|br-*|wg*|...`, `L450`), em NICs multi-queue RSS (`rx_q > 1`, `L458` — preservando localidade de cache RSS nativa), em condutores DSA brutos (`L631`) e em pais físicos/VLAN de PPPoE (`L466-L475`, evitando duplo RPS antes de `pppoe-wan`).
  - Redireciona WAN IPoE single-queue para a lógica `pppoe-ipoe` (`L480-L482`), desacoplando IFB/CAKE da IRQ da NIC.
  - **Defeitos:**
    1. Herda o bug de `ark_hw_cpus_to_bitmask()` (`L2-P1-101`): acima de 32 CPUs gera máscara sem vírgula, causando `-EOVERFLOW` em `rps_cpus`.
    2. Em `L526-L561` (`lan[0-9]*`) e `L594-L629` (`eth*|en*` em bridge) para `5..7 cores` (`L553`, `L621`): `cpu_list="0 1 2"` inclui `CPU2` mesmo quando `wifi_active=1` (onde `ark_hw_tune_irq_affinity` para 4..7 cores coloca Wi-Fi IRQ em `CPU2`, `L665-L666`, e `pppoe*` em `L517` pula `CPU2` quando `wifi_active=1`). Inconsistência menor entre `pppoe*` e `lan*` em 5–7 cores.
    3. Em `L562`: interfaces `mld*` (Wi-Fi 7 MLO) caem no default `*) -> 0`.
    4. Muita repetição dos blocos `elif [ "$cpu_cores" -ge 8 ]` / `else` entre 4 ramos do `case`.
- **Confronto com upstream:** Alinhado a `Documentation/networking/scaling.rst:L228-L236` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`): não habilitar RPS sobre multi-queue RSS (a menos que se deseje distribuir além das filas HW) e alinhar RPS ao domínio de cache L3.
- **Sugestão (Nota B — relacionado a `L2-P1-101`):**
  - **Problema:** Em 5–7 cores com Wi-Fi ativo, `lan*`/`eth*` em bridge coloca RPS em `CPU2` (colidindo com IRQ Wi-Fi), além da herança de `L2-P1-101` para > 32 CPUs.
  - **Antes (`hw-tune.sh:L552-L560`):**
    ```sh
    			else
    				cpu_list="0 1 2"
    				c=4
    ```
  - **Depois:**
    ```sh
    			else
    				cpu_list="0 1"
    				[ "$wifi_active" -eq 0 ] && cpu_list="$cpu_list 2"
    				c=4
    ```
    (Mesma correção em `L621`.)
  - **Impacto:** Preserva isolamento do core Wi-Fi (`CPU2`) em sistemas de 5–7 cores e elimina falha > 32 CPUs junto com o fix de `ark_hw_cpus_to_bitmask()`.

### `ark_hw_tune_irq_affinity()` (`root/usr/lib/ark/hw-tune.sh:L642-L795`) — Nota: B
- **O que faz e papel arquitetural:** Distribui afinidade de IRQs de Ethernet, NICs USB (`xhci_hcd` associado a PCI BDF) e Wi-Fi em `/proc/irq/<n>/smp_affinity` (com round-robin para NICs RSS `> 2` IRQs), além de fixar kthreads NAPI threaded (`[napi/*]`) e `[mt76-tx*]` via `taskset` em sistemas live.
- **Contrato / forma correta de chamar:** `$1` = número de cores (`cores`). Lê `ARK_ROOT`, `/proc/interrupts`, `/proc/irq`, `/sys/class/net`. Opcionalmente usa `ark_has_qsdk_ecm()` de `common.sh` (com fallback interno `L702-L704`). Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L45,L50` (`ark_tune_irq_affinity`).
- **Auditoria de engenharia:**
  - **Guardrails verificados:** Respeita `AL-ARK-022` (`readlink -f "$_ndev/device"` com fallback `readlink`, `L679-L683`) para extrair BDF PCI de NICs USB. Respeita blindagem QSDK/ECM/Predator T7 (`L700-L705`) retornando `0` sem tocar em IRQs EDMA/NSS/QCN9224. Separa `[mt76-tx*]` (`SCHED_FIFO`) de `[napi/phy*]` (`CFS`) em 4+ cores (`L779-L786`) — excelente prática de latência.
  - **Defeitos encontrados (`L2-P2-101` e `L2-P1-101`):**
    1. `L760`: `[ -w /sys/module/mtk_eth/parameters/rx_dim_max_us ] && echo 40 > ...` — este parâmetro de módulo **não existe** em `drivers/net/ethernet/mediatek/mtk_eth_soc.c` nos kernels Linux v6.6 e v6.12 (único `module_param` do driver é `msg_level`, `L35`). É código morto inofensivo graças ao `[ -w ... ]`.
    2. `L766`: O filtro de kthreads NAPI `*mtk_eth*|*eth*|*edma*|*nss*|*igb*|*igc*|*ixgbe*` falha para interfaces com nomes previsíveis (`enp*`, `eno*`, `ens*`, `wan*`, `lan*`, `sfp*`), pois o kernel nomeia kthreads como `napi/<dev->name>-<napi_id>` (`net/core/dev.c:L1432`), usando o nome da interface e não o nome do driver (`igc`/`igb`).
    3. `L710,L735`: `ubdf` contém pontos literais (`0000:01:00.0`) usados em regex `awk` (`$0 ~ ubdf`, pequeno risco de falso match), e busca somente `/xhci_hcd/` (PCI), perdendo controladores USB integrados de SoC que registram `xhci-hcd:usb*` com hífen via `drivers/usb/core/hcd.c:L2720`. Ademais, `/proc/interrupts` em xHCI PCI MSI normalmente registra apenas `xhci_hcd` (sem o BDF PCI na linha, ver `drivers/usb/host/xhci-pci.c:L171`), logo `$0 ~ ubdf` raramente casa em x86_64/ARM PCIe real (só casa se o controlador GIC/APIC/OF incluir o endereço na descrição).
    4. `L734`: `print $1, $NF` imprime apenas o último token da linha de `/proc/interrupts`; em IRQs compartilhados (`eth0, i2c0`), `$NF` é `i2c0` e a IRQ de rede é ignorada no `case` da `L738`.
    5. Herda `L2-P1-101` em `L743` (`smp_affinity` falha com `-EOVERFLOW` para CPU `>= 32`) e usa `taskset -p "$target_mask"` (`L771`).
- **Confronto com upstream:**
  - `drivers/net/ethernet/mediatek/mtk_eth_soc.c:L34-L36` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_eth_soc.c?h=v6.12`): único parâmetro é `msg_level`.
  - `net/core/dev.c:L1424-L1434` (v6.6 L1423, v6.12 L1432, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`): `kthread_run(napi_threaded_poll, n, "napi/%s-%d", n->dev->name, n->napi_id)`.
  - `drivers/usb/core/hcd.c:L2720` e `drivers/usb/host/xhci-pci.c:L171` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/usb/host/xhci-pci.c?h=v6.12`).
- **Sugestão (Nota B — `L2-P2-101`):**
  - **Problema:** Parâmetro morto `rx_dim_max_us`, omissão de `enp*`/`eno*`/`ens*`/`wan*` no pinning NAPI e captura frágil via `$NF` em IRQs compartilhados.
  - **Antes (`hw-tune.sh:L760,L766`):**
    ```sh
    		[ -w /sys/module/mtk_eth/parameters/rx_dim_max_us ] && echo 40 > /sys/module/mtk_eth/parameters/rx_dim_max_us 2>/dev/null || true
    ...
    				case "$nname" in
    					*mtk_eth*|*eth*|*edma*|*nss*|*igb*|*igc*|*ixgbe*)
    ```
  - **Depois:**
    ```sh
    		# Coalescência RX de mtk_eth é gerida via Net DIM (ethtool -C), sem param rx_dim_max_us em upstream 6.6/6.12
    ...
    				case "$nname" in
    					*mtk_eth*|*eth*|*enp*|*eno*|*ens*|*wan*|*sfp*|*edma*|*nss*|*igb*|*igc*|*ixgbe*|*i40e*|*r81*)
    ```
    (E no `awk` de `L734`, imprimir do campo `cores+2` até `NF` em vez de apenas `$NF`, usando `taskset -p -c "$chosen_cpu"` em `L771`.)
  - **Impacto:** Garante afinidade correta de kthreads NAPI em NICs PCIe com nomes previsíveis (`enp*`/`wan*`) e IRQs compartilhados, removendo sysfs inexistente.

### `ark_hw_max_thermal_mc()` (`root/usr/lib/ark/hw-tune.sh:L802-L826`) — Nota: S
- **O que faz e papel arquitetural:** Lê a temperatura máxima de CPU/SoC em miligraus Celsius combinando `/sys/class/thermal/thermal_zone*/temp` e sensores x86/ARM `hwmon` (`k10temp`, `coretemp`, `zenpower`, `cpu_thermal`, `acpitz`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Imprime inteiro `>= 0` (miligraus C) em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1015` (`ark_hw_tune_cpufreq`).
- **Auditoria de engenharia:** POSIX puro, valida tokens numéricos (`case "$t" in ''|*[!0-9]*) continue ;; esac`, rejeitando leituras negativas ou erros de sensor). Atenção menor: `thermal_zone*` inclui zonas de Wi-Fi/DDR/bateria em alguns SoCs — usar o máximo conservador é seguro para o guard térmico.
- **Confronto com upstream:** ABI padrão Linux Thermal (`Documentation/driver-api/thermal/sysfs-api.rst`) e HWMON (`Documentation/hwmon/sysfs-interface.rst`, valores `temp*_input` em miligraus Celsius) nas tags v6.6 e v6.12.
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_tune_usb_nic()` (`root/usr/lib/ark/hw-tune.sh:L829-L855`) — Nota: A
- **O que faz e papel arquitetural:** Ajusta anel RX (`rx 512`) e coalescência RX (`rx-usecs 250` quando `> 500`) em adaptadores USB 2.5GbE/5GbE Realtek (`r8152`/RTL8156) em roteadores com `>= 512 MB` RAM.
- **Contrato / forma correta de chamar:** `$1` = `mem_kb` (RAM total em KiB). Lê `ARK_ROOT`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L171`.
- **Auditoria de engenharia:** POSIX limpo. Blindagem de RAM (`>= 524288` KiB) e verificação prévia do estado atual antes de chamar `ethtool -G`/`-C` (evita resetar o NAPI do `r8152` desnecessariamente a cada reload — importante pois `rtl8152_set_coalesce` faz `netif_stop_queue` + `napi_disable`!). Atenção menor: em `ARK_ROOT` de teste, `ethtool` é chamado sem checar se o binário está no sandbox (ao contrário de `ark_hw_apply_gso_gro_caps` `L362` e `ark_hw_sync_pppoe_parent_rxhash` `L1294`), e não guarda valores originais em `saved_*` para restauração.
- **Confronto com upstream:** `drivers/net/usb/r8152.c` v6.6 (`L9025,L9136`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/usb/r8152.c?h=v6.6`) e v6.12 (`L9110-L9141,L9210-L9244`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/usb/r8152.c?h=v6.12`): `rtl8152_set_ringparam()` aceita `rx_pending >= RTL8152_MAX_RX * 2` e `rtl8152_set_coalesce()` aceita `rx_coalesce_usecs <= COALESCE_SLOW` (parando brevemente a fila/NAPI quando há mudança). Ambas as opções existem e são efetivas.
- **Sugestão (Nota A):**
  - **Problema:** Falta guarda de sandbox para `ethtool` quando `ARK_ROOT` está definido (evita tocar NIC real do host se um teste criar symlink `r8152`).
  - **Antes (`hw-tune.sh:L834`):**
    ```sh
    	command -v ethtool >/dev/null 2>&1 || return 0
    ```
  - **Depois:**
    ```sh
    	command -v ethtool >/dev/null 2>&1 || return 0
    	if [ -n "$root_prefix" ]; then
    		case "$(command -v ethtool 2>/dev/null)" in
    			"${root_prefix}"*|/tmp/*|/var/folders/*) ;;
    			*) return 0 ;;
    		esac
    	fi
    ```
  - **Impacto:** Hermeticidade em sandbox `ARK_ROOT`.

### `ark_hw_disable_power_saving()` (`root/usr/lib/ark/hw-tune.sh:L859-L994`) — Nota: C
- **O que faz e papel arquitetural:** Desativa modos de economia de energia geradores de latência (PCIe ASPM `policy=performance`, `l1_aspm=0`, runtime PM `power/control=on` em PCIe `0x02*`/netdevs/USB rede/hubs preservando USB mass-storage `bClass 08`, Wi-Fi `iw power_save off`, `/etc/modules.d/iwlwifi` e EEE 802.3az via `ethtool --set-eee off`), com blindagens para Qualcomm QSDK/ECM/Predator T7.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `equipe_dashboard.tuning.power_save` (opt-out `='1'`), e funções opcionais de `common.sh` (`ark_has_qsdk_ecm`, `ark_has_qca_wifi`, `ark_is_predator_t7`) com fallbacks internos. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L170`.
- **Auditoria de engenharia:**
  - **Pontos positivos:** Blindagens críticas corretas contra QSDK/QCN9224 (pula PCIe ASPM/runtime PM quando `0x17cb` ou `_is_qsdk_ecm=1`), pula `iw power_save` em `qcawificfg80211`, pula EEE em `eth0` do Acer Predator T7, e preserva discos USB mass-storage (`bDeviceClass`/`bInterfaceClass == 08`) para `hd-idle`. Escrita em `/etc/modules.d/iwlwifi` usa `.tmp` + `mv` (atômico).
  - **Defeitos sérios (`L2-P1-104`):**
    1. **Sobrescrita destrutiva de `/etc/modules.d/iwlwifi` (`L967-L974`):** Se `/etc/modules.d/iwlwifi` existir, substitui o arquivo inteiro pela string fixa `iwlwifi power_save=0\niwlmvm power_scheme=1\niwldvm\niwlmld\n`, apagando quaisquer outras opções configuradas pelo usuário (`swcrypto`, `bt_coex_active`, `uapsd_disable`) e declarando o módulo `iwlmld` que **não existe** nos kernels v6.6 e v6.12 (introduzido apenas no Linux 6.15+), fazendo o `kmodloader` logar erro em todo boot.
    2. **Violação da Preservação de Estado (`saved_*`) ao ativar `power_save='1'` (`L864-L865`):** Quando o usuário ativa economia de energia (`equipe_dashboard.tuning.power_save='1'`), a função retorna imediatamente sem restaurar ASPM (`policy`/`l1_aspm`), runtime PM (`auto`), USB autosuspend, Wi-Fi `power_save`, `/etc/modules.d/iwlwifi` ou EEE — o opt-out só funciona após reboot (e mesmo após reboot, `/etc/modules.d/iwlwifi` permanece alterado permanentemente na flash!).
    3. **Falta guarda de sandbox em `iw`/`ethtool` (`L950-L991`):** Com `ARK_ROOT` setado em host Linux com `iw`/`ethtool`, executaria comandos contra interfaces reais do host.
- **Confronto com upstream:**
  - `drivers/pci/pcie/aspm.c:L239-L269,L1112` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/pci/pcie/aspm.c?h=v6.12`): `policy` (`performance`) e `link/l1_aspm` válidos.
  - `drivers/net/wireless/intel/iwlwifi/iwl-drv.c:L2007` (`power_save`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/intel/iwlwifi/iwl-drv.c?h=v6.12`) e `drivers/net/wireless/intel/iwlwifi/mvm/ops.c:L46` (`power_scheme`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/intel/iwlwifi/mvm/ops.c?h=v6.12`): válidos (somente `0444`, requerem carga de módulo); `iwlmld` ausente na árvore v6.6 e v6.12.
- **Sugestão (Nota C — `L2-P1-104`):**
  - **Problema:** Sobrescrita destrutiva de `/etc/modules.d/iwlwifi` com `iwlmld` inexistente em 6.6/6.12 e impossibilidade de reverter quando `power_save=1`.
  - **Antes (`hw-tune.sh:L864-L865,L967-L974`):**
    ```sh
    	ps_cfg="$(_ark_hw_uci get equipe_dashboard.tuning.power_save || echo '0')"
    	[ "$ps_cfg" = "1" ] && return 0
    ...
    	mod_file="${root_prefix}/etc/modules.d/iwlwifi"
    	if [ -f "$mod_file" ]; then
    		rm -f "${root_prefix}/etc/modules.d/99-ark-iwlmvm-lowlat"
    		if ! grep -q '^iwlmvm power_scheme=1$' "$mod_file" 2>/dev/null || ! grep -q '^iwlwifi power_save=0$' "$mod_file" 2>/dev/null; then
    			printf 'iwlwifi power_save=0\niwlmvm power_scheme=1\niwldvm\niwlmld\n' > "${mod_file}.tmp" && \
    			mv "${mod_file}.tmp" "$mod_file"
    		fi
    	fi
    ```
  - **Depois:**
    ```sh
    	ps_cfg="$(_ark_hw_uci get equipe_dashboard.tuning.power_save || echo '0')"
    	mod_file="${root_prefix}/etc/modules.d/iwlwifi"
    	if [ "$ps_cfg" = "1" ]; then
    		if [ -f "${mod_file}.ark_orig" ]; then
    			mv -f "${mod_file}.ark_orig" "$mod_file" 2>/dev/null || true
    		fi
    		# Restaurar runtime PM / ASPM / EEE capturados em /tmp/ark_ps_saved.* quando presentes
    		return 0
    	fi
    ...
    	if [ -f "$mod_file" ]; then
    		rm -f "${root_prefix}/etc/modules.d/99-ark-iwlmvm-lowlat"
    		[ -f "${mod_file}.ark_orig" ] || cp -p "$mod_file" "${mod_file}.ark_orig" 2>/dev/null || true
    		awk '
    			/^iwlwifi([[:space:]]|$)/ { if ($0 !~ /power_save=/) $0 = $0 " power_save=0"; else sub(/power_save=[^[:space:]]+/, "power_save=0") }
    			/^iwlmvm([[:space:]]|$)/  { if ($0 !~ /power_scheme=/) $0 = $0 " power_scheme=1"; else sub(/power_scheme=[^[:space:]]+/, "power_scheme=1") }
    			{ print }
    		' "$mod_file" > "${mod_file}.tmp" && mv -f "${mod_file}.tmp" "$mod_file"
    	fi
    ```
  - **Impacto:** Preserva opções do usuário em `iwlwifi`, elimina erro de `kmodloader` para `iwlmld` em 6.6/6.12 e garante reversibilidade ao ligar `power_save=1`.

### `ark_hw_tune_cpufreq()` (`root/usr/lib/ark/hw-tune.sh:L997-L1066`) — Nota: A
- **O que faz e papel arquitetural:** Calibra o governor `cpufreq` e `energy_performance_preference` (EPP em `intel_pstate`/`amd-pstate`) em SoCs DVFS (no-op limpo em PLL fixo como MT7986/MT7981), aplicando guarda térmica de 75 °C em modo `auto` e 90 °C em override `performance`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `equipe_dashboard.tuning.cpu_governor` (`auto`, `default` ou nome explícito de governor). Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L169`.
- **Auditoria de engenharia:** POSIX limpo, trata tanto `cpufreq/policy*` quanto legado `cpu*/cpufreq`, valida contra `scaling_available_governors` (evita injeção de string arbitrária ou escrita inválida), e impõe teto térmico seguro. Observações menores:
  1. Em `L1002`: quando `cfg_gov="default"`, faz `return 0` sem restaurar o governor original previamente sobrescrito em memória (mesmo padrão de ausência de `saved_*` no runtime até reboot).
  2. Em `L1057-L1059`: em `amd-pstate`/`intel_pstate` no modo ativo com `scaling_governor=performance`, o driver pode rejeitar escrita em `energy_performance_preference` com valor diferente de `performance` (aqui `epp_val="performance"`, correto; `2>/dev/null || true` protege outros casos).
  3. Em `L1063`: loga apenas o último `target_gov` do loop (em SoCs heterogêneos big.LITTLE com políticas diferentes, o log só mostra o último cluster).
- **Confronto com upstream:** `drivers/cpufreq/cpufreq.c:L789-L852` (`scaling_governor`, `scaling_available_governors`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/cpufreq.c?h=v6.12`), `drivers/cpufreq/intel_pstate.c:L826` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/intel_pstate.c?h=v6.12`) e `drivers/cpufreq/amd-pstate.c:L1155` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/amd-pstate.c?h=v6.12`).
- **Sugestão (Nota A):**
  - **Problema:** Modo `default` não restaura o governor capturado inicialmente em runtime.
  - **Antes (`hw-tune.sh:L1001-L1002`):**
    ```sh
    	cfg_gov="$(_ark_hw_uci get equipe_dashboard.tuning.cpu_governor || echo 'auto')"
    	[ "$cfg_gov" = "default" ] && return 0
    ```
  - **Depois:**
    ```sh
    	cfg_gov="$(_ark_hw_uci get equipe_dashboard.tuning.cpu_governor || echo 'auto')"
    	if [ "$cfg_gov" = "default" ]; then
    		for pol in "${root_prefix}/sys/devices/system/cpu/cpufreq"/policy*; do
    			[ -r "${root_prefix}/tmp/ark_cpufreq_saved_${pol##*/}" ] && [ -w "$pol/scaling_governor" ] && \
    				cat "${root_prefix}/tmp/ark_cpufreq_saved_${pol##*/}" > "$pol/scaling_governor" 2>/dev/null || true
    		done
    		return 0
    	fi
    ```
    (Gravando `cat "$pol/scaling_governor"` em `/tmp/ark_cpufreq_saved_${pol##*/}` na primeira aplicação.)
  - **Impacto:** Troca de perfil de CPU reversível sem exigir reboot.

### `ark_hw_collect_offload_telemetry()` (`root/usr/lib/ark/hw-tune.sh:L1078-L1154`) — Nota: B
- **O que faz e papel arquitetural:** Coleta telemetria real de kernel/UCI sobre MediaTek WED (`wed_enable`, debugfs `/sys/kernel/debug/wed*/txinfo`), PPE (`/sys/kernel/debug/ppe*/entries` contando `BND`/`UNB`), estado SW/HW flow offload, SQM e conflitos (`ARK_WED_CONFLICT_SQM`, `ARK_WED_MISSING_HW_OFFLOAD`), expondo 13 variáveis globais `ARK_*`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/sys/module/*/parameters/wed_enable`, `/etc/modules.d/*`, `/etc/modules.conf`, `/sys/kernel/debug/{wed*,ppe*,mtk_ppe}`, UCI `firewall` e `sqm`. Define 13 globais; exit `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system_hardware_leds.sh:L1741`.
- **Auditoria de engenharia:**
  - Lógica geral clara e útil (distingue runtime vs configurado para sinalizar `ARK_WED_REBOOT_REQUIRED`).
  - **Defeitos (`L2-P2-106`):**
    1. `L1096`: inclui `mt7921e` na lista `for mod in mt7915e mt7996e mt7921e;`, porém `mt7921e` é chipset cliente/STA sem suporte a WED (`wed_enable` não existe no driver v6.6/v6.12).
    2. `L1080,L1110`: `cfg_hit` é inicializado uma única vez fora do loop `for mod` e nunca resetado por módulo. Se um módulo (ex.: `mt7915e`) possuir `/etc/modules.d/mt7915e` com `wed_enable=0` (`cfg_hit=1`), um segundo módulo (`mt7996e`) configurado via `/etc/modules.conf` com `wed_enable=1` será ignorado porque `[ "$cfg_hit" -eq 0 ]` (`L1110`) será falso!
    3. `L1136-L1137`: `grep -c "BND" "$ppe_dir/entries"` pode contar falsamente caso alguma linha contenha substring `BND` fora da coluna de estado (em `mtk_ppe_debugfs.c:L22-L24`, o formato é espaço-delimitado `BND`/`UNB`, usar `grep -cw` ou `awk` é mais seguro).
- **Confronto com upstream:**
  - `drivers/net/wireless/mediatek/mt76/mt7915/mmio.c:L16-L18` (v6.6 e v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/mmio.c?h=v6.12`) e `mt7996/mmio.c:L17-L18` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7996/mmio.c?h=v6.12`): `module_param(wed_enable, bool, 0644)`. Confirmado ausente em `mt7921`.
  - `drivers/net/ethernet/mediatek/mtk_ppe_debugfs.c:L22-L24,L191` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_ppe_debugfs.c?h=v6.12`): estados `"UNB"`, `"BND"`, `"FIN"` no arquivo `entries`.
  - `drivers/net/ethernet/mediatek/mtk_wed_debugfs.c:L92,L153` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_wed_debugfs.c?h=v6.12`): expõe `txinfo`.
- **Sugestão (Nota B — `L2-P2-106`):**
  - **Problema:** `cfg_hit` vaza entre iterações do loop de módulos e `mt7921e` não possui `wed_enable`.
  - **Antes (`hw-tune.sh:L1096,L1102-L1118`):**
    ```sh
    	for mod in mt7915e mt7996e mt7921e; do
    		...
    		if [ -f "${root_prefix}/etc/modules.d/${mod}" ]; then
    			if grep -qE "wed_enable=(Y|1)" ...
    				cfg_hit=1
    		...
    		if [ "$cfg_hit" -eq 0 ] && [ -f "${root_prefix}/etc/modules.conf" ]; then
    ```
  - **Depois:**
    ```sh
    	local mod_cfg_hit
    	for mod in mt7915e mt7996e; do
    		mod_cfg_hit=0
    		...
    		if [ -f "${root_prefix}/etc/modules.d/${mod}" ]; then
    			if grep -qE "wed_enable=(Y|1)" "${root_prefix}/etc/modules.d/${mod}" 2>/dev/null; then
    				ARK_WED_CONFIGURED_ENABLED=true
    				mod_cfg_hit=1; cfg_hit=1
    			elif grep -qE "wed_enable=(N|0)" "${root_prefix}/etc/modules.d/${mod}" 2>/dev/null; then
    				mod_cfg_hit=1; cfg_hit=1
    			fi
    		fi
    		if [ "$mod_cfg_hit" -eq 0 ] && [ -f "${root_prefix}/etc/modules.conf" ]; then
    ```
  - **Impacto:** Telemetria WED precisa em placas dual-radio com combinações `mt7915e` + `mt7996e`.

### `ark_is_packet_steering_enabled()` (`root/usr/lib/ark/hw-tune.sh:L1157-L1169`) — Nota: S
- **O que faz e papel arquitetural:** Retorna a preferência efetiva do usuário sobre packet steering (default habilitado `0`, desabilitado `1` se `equipe_dashboard.settings.sqm_packet_steering='0'` ou alguma seção `sqm.*.packet_steering='0'`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `equipe_dashboard` e `sqm` via `_ark_hw_uci`. Exit `0` = habilitado, `1` = desabilitado.
- **Chamadores reais e ordem:** `hw-tune.sh:L1185,L1259,L1376`, `90-ark-rps-tune:L52,L60`, `sqm.sh:L761`, `doctor.sh:L2411`.
- **Auditoria de engenharia:** POSIX limpo, precedência explícita (`equipe_dashboard.settings.sqm_packet_steering` sobrepõe legado `sqm.*.packet_steering`).
- **Confronto com upstream:** Integra a opção própria do ARK com a política de RPS/XPS do Linux (`Documentation/networking/scaling.rst`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_apply_xps_all()` (`root/usr/lib/ark/hw-tune.sh:L1172-L1243`) — Nota: B
- **O que faz e papel arquitetural:** Aplica mapeamento 1:1 (ou distribuído por módulo quando `tx_q < cores`) de XPS (`tx-*/xps_cpus`) em interfaces multi-queue Ethernet/DSA/IFB quando `cores > 1` e packet steering está ativo; zera `xps_cpus` em virtuais/Wi-Fi ou quando desabilitado.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/proc/cpuinfo` e `/sys/class/net/*/queues/tx-*`. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1279` (`ark_hw_apply_rps_all`), `90-ark-rps-tune:L78`, `sqm.sh:L325`.
- **Auditoria de engenharia:**
  - Lógica de distribuição 1:1 (`tx_q >= cores`, zerando filas extras `>= cores`) e round-robin (`tx_q < cores`) está matematicamente correta.
  - **Defeitos:**
    1. Herda `L2-P1-101`: para sistemas `> 32` CPUs, `ark_hw_cpu_bitmask()` (`L1223`) e `ark_hw_cpus_to_bitmask()` (`L1236`) emitem máscaras sem vírgula, falhando com `-EOVERFLOW` em `xps_cpus`.
    2. Em `L1208`: inclui `ifb*`. No kernel Linux (`drivers/net/ifb.c:L395-L408`, v6.12), `ifb` criado via `ip link add ... numtxqueues N type ifb` suporta múltiplas filas TX (como no `cake_mq` em OpenWrt), embora o guardrail `AL-ARK-024` desative `cake_mq` automático em `ifb*`; quando `tx_q <= 1` (`L1210`), a função zera `xps_cpus` corretamente.
    3. Em `L1181`: fallback `cores=2` se `/proc/cpuinfo` não existir (apenas relevante em sandbox incompleto; preferível `1`).
- **Confronto com upstream:** `Documentation/networking/scaling.rst:L452-L531` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`) e `drivers/net/ifb.c:L395-L408` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ifb.c?h=v6.12`).
- **Sugestão (Nota B — `L2-P1-101`):**
  - **Problema:** Falha silenciosa em `xps_cpus` para CPUs `>= 32` devido à falta de vírgula nas máscaras de `ark_hw_cpu_bitmask`/`ark_hw_cpus_to_bitmask` e fallback `cores=2` quando `/proc/cpuinfo` está ausente.
  - **Antes (`hw-tune.sh:L1180-L1182,L1223,L1236`):**
    ```sh
    	else
    		cores=2
    	fi
    ...
    						xps_m="$(ark_hw_cpu_bitmask "$q_idx")"
    ...
    						xps_m="$(ark_hw_cpus_to_bitmask "$cpu_list")"
    ```
  - **Depois:**
    ```sh
    	else
    		cores=1
    	fi
    ...
    						xps_m="$(ark_hw_cpu_bitmask "$q_idx" 1)" # com separador ',' a cada 8 dígitos hex
    ...
    						xps_m="$(ark_hw_cpus_to_bitmask "$cpu_list")" # com separador ',' a cada 8 dígitos hex
    ```
  - **Impacto:** XPS funcional em hosts de 33–64 CPUs e fallback conservador em sandbox sem `/proc/cpuinfo`.

### `ark_hw_apply_rps_all()` (`root/usr/lib/ark/hw-tune.sh:L1246-L1281`) — Nota: A
- **O que faz e papel arquitetural:** Aplica as máscaras RPS unificadas em todas as interfaces de `/sys/class/net/*` respeitando `ark_is_packet_steering_enabled()`, e encadeia `ark_hw_apply_xps_all` e `ark_hw_sync_pppoe_parent_rxhash`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/proc/cpuinfo`, `/sys/class/net/*`, UCI. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1399,L1420` (`ark_sync_packet_steering`), `98-ark-hardware-tune:L55`, `sqm.sh:L158,L500`.
- **Auditoria de engenharia:** POSIX limpo, boa composição centralizada. Nota: diferente de `ark-hardware-tune:L369-L371`, não zera `rps_flow_cnt` (RFS por fila), confiando que `net.core.rps_sock_flow_entries=0` desativa RFS globalmente. Também invoca `ark_hw_apply_xps_all` que re-lê `/proc/cpuinfo` e re-consulta `ark_is_packet_steering_enabled()` (forks extras evitáveis).
- **Confronto com upstream:** `Documentation/networking/scaling.rst:L216,L381` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`): com `rps_sock_flow_entries=0`, `sock_flow_table` é `NULL` em `get_rps_cpu()` (`net/core/dev.c:L4640-L4641`), logo RFS fica efetivamente desativado.
- **Sugestão (Nota A):**
  - **Problema:** Reconsulta redundante de `cores` e `ark_is_packet_steering_enabled()` em `ark_hw_apply_xps_all`.
  - **Antes (`hw-tune.sh:L1279`):**
    ```sh
    	ark_hw_apply_xps_all
    ```
  - **Depois:**
    ```sh
    	ark_hw_apply_xps_all "$cores" "$ps_on"
    ```
    (Aceitando `cores="${1:-}"` e `ps_on="${2:-}"` em `ark_hw_apply_xps_all` para pular a releitura de `/proc/cpuinfo` e 2 chamadas `uci`.)
  - **Impacto:** Redução de forks em hotplug e reload.

### `ark_hw_sync_pppoe_parent_rxhash()` (`root/usr/lib/ark/hw-tune.sh:L1285-L1364`) — Nota: B
- **O que faz e papel arquitetural:** Desativa `receive-hashing` (`ethtool -K <phys_dev> rxhash off`) na NIC física pai de interfaces PPPoE quando `pppoe-<sec>` usa software RPS, salvando o estado em `/tmp/ark_rxhash_<phys_dev>.saved` e restaurando `rxhash on` quando o RPS PPPoE não está mais ativo.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `network`, `/sys/class/net/pppoe-*/queues/rx-*/rps_cpus`, e grava/remove `/tmp/ark_rxhash_*.saved`. Em `ARK_ROOT`, exige `ethtool` dentro do sandbox. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1280` (`ark_hw_apply_rps_all`), `90-ark-rps-tune:L79`.
- **Auditoria de engenharia:**
  - **Mérito técnico validado no kernel:** A hipótese do comentário (`L1283-L1284`) é **VERDADEIRA** nos kernels v6.6 e v6.12! Em `drivers/net/ppp/ppp_generic.c:L2519-L2521`, após desencapsular o quadro PPPoE, o kernel chama `skb_scrub_packet(skb, !net_eq(ppp->ppp_net, dev_net(ppp->dev)))` seguido de `netif_rx(skb)`. Em `net/core/skbuff.c:L6112-L6133`, `skb_scrub_packet()` **não** chama `skb_clear_hash()` (nem mesmo quando `xnet=true`, e muito menos no mesmo netns!), preservando `skb->hash`/`skb->l4_hash` calculado pela NIC física sobre o cabeçalho externo PPPoE (que possui o mesmo par MAC/Session-ID para todos os fluxos!). Quando `netif_rx()` entra em `get_rps_cpu()` (`net/core/dev.c:L4636`), `skb_get_hash(skb)` reutiliza o hash já salvo em `skb->hash` sem recomputar o 5-tuple interno IPv4/IPv6, colapsando 100% do tráfego PPPoE em 1 único CPU! Desativar `rxhash` na NIC pai impede a NIC de preencher `skb->hash`, forçando `get_rps_cpu()` a computar `flow_dissector` sobre o pacote IP interno após o desencapsulamento PPPoE. Excelente engenharia de kernel!
  - **Ressalvas (`L2-P2-102`):**
    1. `L1342`: `printf 'on\n' > "${root_prefix}/tmp/ark_rxhash_${phys_dev}.saved"` não usa `mv` atômico nem valida `phys_dev` contra `/` ou `..` (se UCI contiver caractere inesperado, pode escrever fora de `/tmp`).
    2. Efeito colateral em topologias "router-on-a-stick" (mesma porta física `eth0` carregando VLAN de LAN + VLAN de PPPoE, ou switch DSA onde `phys_dev` é o conduit `eth0`): desativar `rxhash` em `eth0` desabilita RX hashing de hardware para TODAS as VLANs/portas daquela NIC, não apenas o PPPoE.
- **Confronto com upstream:**
  - `drivers/net/ppp/ppp_generic.c:L2519-L2521` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/ppp_generic.c?h=v6.12`).
  - `net/core/skbuff.c:L6112-L6133` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/skbuff.c?h=v6.12`): `skb_scrub_packet()` não zera `skb->hash`.
  - `net/core/dev.c:L4636` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`): `hash = skb_get_hash(skb)` reutiliza `skb->hash` pré-existente.
- **Sugestão (Nota B — `L2-P2-102`):**
  - **Problema:** Escrita não-atômica sem sanitização de `$phys_dev` em `/tmp/ark_rxhash_*.saved` e ausência de verificação se `phys_dev` é conduit DSA compartilhado com LAN.
  - **Antes (`hw-tune.sh:L1341-L1343`):**
    ```sh
    						mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
    						printf 'on\n' > "${root_prefix}/tmp/ark_rxhash_${phys_dev}.saved"
    						ethtool -K "$phys_dev" rxhash off >/dev/null 2>&1 || true
    ```
  - **Depois:**
    ```sh
    						case "$phys_dev" in ''|*/*|*..*) continue ;; esac
    						mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
    						printf 'on\n' > "${root_prefix}/tmp/ark_rxhash_${phys_dev}.saved.$$" && \
    							mv -f "${root_prefix}/tmp/ark_rxhash_${phys_dev}.saved.$$" "${root_prefix}/tmp/ark_rxhash_${phys_dev}.saved"
    						ethtool -K "$phys_dev" rxhash off >/dev/null 2>&1 || true
    ```
  - **Impacto:** Escrita atômica e proteção contra path traversal via UCI malformado.

### `ark_sync_packet_steering()` (`root/usr/lib/ark/hw-tune.sh:L1367-L1422`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza `network.globals.packet_steering`, desativa o serviço stock `/etc/init.d/packet_steering` quando `ark-hardware-tune` está presente (para impedir que `packet-steering.uc` sobrescreva a topologia de RPS do ARK) e aplica RPS/XPS via `ark_hw_apply_rps_all`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/proc/cpuinfo`, UCI `network`, `equipe_dashboard`, `sqm`; pode gravar `uci commit network` (flash!) se `cur_ps` diferir. Exit `0`.
- **Chamadores reais e ordem:** `ark-hardware-tune:L374`, `sqm.sh:L187,L2273`, `doctor.sh:L2414,L2421`.
- **Auditoria de engenharia (`L2-P1-108`):**
  1. Em `L1379-L1384,L1401-L1405`, lê e grava a seção nomeada `network.globals.packet_steering` (`uci set network.globals=globals`). Contudo, o script upstream `/etc/init.d/packet_steering` lê `network.@globals[0].packet_steering`. Se o dispositivo tiver uma seção anônima `config globals` antes da nomeada, `uci set network.globals=globals` cria uma segunda seção sem alterar `@globals[0]`.
  2. Em `L1389,L1408`, desativa `/etc/init.d/packet_steering` (presente no OpenWrt 24.10 e 25.12), mas no OpenWrt 22.03/23.05 o mecanismo stock era `/etc/hotplug.d/net/20-smp-packet-steering`, que lê `network.globals.packet_steering` — ao gravar `packet_steering=1` em `L1383`, em 22.03/23.05 o `20-smp-packet-steering` roda em todo hotplug `net` antes de `90-ark-rps-tune`.
  3. Em `L1413-L1418` (ramo `else`), zera `eth*/queues/rx-*/rps_cpus` manualmente e na linha seguinte (`L1420`) chama `ark_hw_apply_rps_all`, que já itera todas as interfaces e zera `rps_cpus` — código duplicado desnecessário.
  4. Modifica `network.globals.packet_steering` e desativa `/etc/init.d/packet_steering` sem salvar o estado original em `saved_*`.
- **Confronto com upstream:** `package/network/config/netifd/files/etc/init.d/packet_steering:L3-L18` em `openwrt-24.10` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/packet_steering`) e `openwrt-25.12` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/packet_steering`): `START=25`, `USE_PROCD=1`, lê `network.@globals[0].packet_steering` e registra `procd_add_reload_trigger "network" "firewall"` + `interface.*`. Parar e desabilitar o serviço via `/etc/init.d/packet_steering stop && disable` remove corretamente os triggers `procd` no 24.10/25.12.
- **Sugestão (Nota B — `L2-P1-108`):**
  - **Problema:** Escrita em `network.globals` pode divergir de `network.@globals[0]`, loop redundante em `L1413-L1418`, e ausência de `saved_*`.
  - **Antes (`hw-tune.sh:L1379-L1385`):**
    ```sh
    	cur_ps="$(_ark_hw_uci get network.globals.packet_steering 2>/dev/null || echo '')"
    	if [ "$ps_want" = "1" ]; then
    		if [ "$cur_ps" != "1" ]; then
    			_ark_hw_uci set network.globals=globals 2>/dev/null || true
    			_ark_hw_uci set "network.globals.packet_steering=$ps_want"
    			_ark_hw_uci commit network 2>/dev/null || true
    		fi
    ```
  - **Depois:**
    ```sh
    	local gsec="globals"
    	if _ark_hw_uci get network.@globals[0] >/dev/null 2>&1; then
    		gsec="@globals[0]"
    	else
    		_ark_hw_uci set network.globals=globals 2>/dev/null || true
    	fi
    	cur_ps="$(_ark_hw_uci get "network.${gsec}.packet_steering" 2>/dev/null || echo '')"
    	if [ "$cur_ps" != "$ps_want" ]; then
    		_ark_hw_uci set "network.${gsec}.packet_steering=$ps_want"
    		_ark_hw_uci commit network 2>/dev/null || true
    	fi
    ```
    (E remover o loop redundante `L1413-L1418` coberto por `ark_hw_apply_rps_all` em `L1420`.)
  - **Impacto:** Compatibilidade garantida com `network.@globals[0]` do OpenWrt 24.10/25.12 e eliminação de código duplicado.

### `_ark_write_hybrid_ft_nft()` (`root/usr/lib/ark/hw-tune.sh:L1424-L1450`) — Nota: C
- **O que faz e papel arquitetural:** Gera o arquivo nftables da tabela `inet ark_hybrid_ft` com `flowtable ark_ft` (software offload em `hook ingress priority 0`) e chain `ark_selective_offload` (`hook forward priority filter + 5`) para acelerar fluxos bulk (`> 256 KiB` no reply com `avgpkt > 700 B`, `dscp == cs0`, sem marca de prioridade no byte inferior de `ct mark`).
- **Contrato / forma correta de chamar:** `$1` = caminho do arquivo `.nft` a gravar, `$2` = lista de dispositivos separados por espaço (`devs_str`). Sem validação interna dos nomes em `$2`. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1807,L1814` (`ark_sync_hybrid_flow_offload`).
- **Auditoria de engenharia (`L2-P1-102`):**
  1. **Validação de sintaxe nftables (corretos):**
     - `table inet ark_hybrid_ft` + `delete table inet ark_hybrid_ft` (padrão idempotente de recriação atômica no `nft -f`).
     - Em família `inet`, `ip dscp != cs0 return` (`L1443`) gera match implícito `meta nfproto ipv4` e não dispara em pacotes IPv6 (e vice-versa em `L1444`) — correto.
     - `ct reply bytes > 262144 ct reply avgpkt > 700` (`L1446`): `NFT_CT_AVGPKT` e `NFT_CT_BYTES` com direção `IP_CT_DIR_REPLY` existem e habilitam `nf_ct_set_acct(ctx->net, true)` automaticamente (`net/netfilter/nft_ct.c:L135-L143,L509-L512`).
     - Interação com SQM (SW flowtable): em `net/core/dev.c` (v6.6 L5412-L5421, v6.12 L5530-L5539), `sch_handle_ingress()` (`tc ingress` -> `act_mirred` -> `ifb4*` -> CAKE) roda **antes** de `nf_ingress()` (`NF_NETDEV_INGRESS` do flowtable), e na saída `nf_flow_offload_ip_hook` envia via `neigh_xmit()`/`dev_queue_xmit()` (passando pelo `tc egress` CAKE). Logo, o SW flowtable **não** contorna o shaping `tc` do SQM!
  2. **Falhas arquiteturais reais na interação com `15-ark-dscp-priority.nft` (`L2-P1-102`):**
     - **Bypass do wash DSCP de WAN (`15-ark-dscp-priority.nft:L27-L28`):** Quando o ISP marca downloads bulk com DSCP não-CS0 (ex.: `AF21`/`CS3`), os primeiros 256 KiB são lavados para `cs0` em `prerouting` (`15-ark-dscp-priority.nft:L27`). Na `forward`, `L1443` vê `ip dscp == cs0` e executa `flow add @ark_ft` (`L1446`). Do pacote seguinte em diante, `nf_flow_offload_ip_hook()` (`net/netfilter/nf_flow_table_ip.c:L414-L459`) intercepta o pacote no hook `ingress` e retorna `NF_STOLEN`, **contornando `prerouting` completamente**! Se CAKE estiver em `besteffort` ou sem `wash`, o DSCP malicioso do ISP volta a vazar intacto até o Wi-Fi WMM (`AC_VI`/`AC_VO`)!
     - **Anulação da demolição dinâmica Bulk (`15-ark-dscp-priority.nft:L33-L36`):** A regra de demolição Bulk para `CS1` só dispara após **128 MiB** (`ct bytes > 134217728`) em `prerouting`, mas `ark_hybrid_ft` faz offload do mesmo download HTTP/HTTPS/QUIC aos **256 KiB** (`ct reply bytes > 262144`)! Após 256 KiB o fluxo nunca mais passa por `prerouting`, tornando o detector de bulk 128 MiB código morto para fluxos offloadados (que permanecem eternamente em `CS0` Best Effort em vez de `CS1` Bulk).
     - **Injeção potencial via `$devs_str` (`L1426-L1428`):** Nomes de interfaces em `$devs_str` não são validados contra aspas/chaves/newlines antes de interpolar em `devices = { ... };` (embora venham de `/sys/class/net`, validar `^[A-Za-z0-9_.:-]+$` é trivial e obrigatório para código que gera `.nft`).
- **Confronto com upstream:**
  - `net/core/dev.c` v6.6 (`L5412-L5421`) e v6.12 (`L5530-L5539`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`): ordem `sch_handle_ingress()` -> `nf_ingress()`.
  - `net/netfilter/nf_flow_table_ip.c` v6.6 (`L409+`) e v6.12 (`L414-L459`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.12`): `NF_STOLEN` contorna todos os hooks `prerouting`/`forward`/`postrouting`.
  - `net/netfilter/nft_ct.c:L135-L143,L509-L512` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_ct.c?h=v6.12`): `NFT_CT_AVGPKT` e auto-ativação de `nf_conntrack_acct`.
- **Sugestão (Nota C — `L2-P1-102`):**
  - **Problema:** Offload em 256 KiB impede a demolição Bulk (128 MiB) e contorna o wash DSCP de `prerouting` se o CAKE ingress não estiver com `wash` ativo; nomes de device sem whitelist.
  - **Antes (`hw-tune.sh:L1426-L1428,L1446`):**
    ```sh
    	for d in $devs_str; do
    		nft_devs="${nft_devs:+${nft_devs}, }\"${d}\""
    	done
    ...
    		meta l4proto { tcp, udp } ct reply bytes > 262144 ct reply avgpkt > 700 counter flow add @ark_ft
    ```
  - **Depois:**
    ```sh
    	for d in $devs_str; do
    		case "$d" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
    		nft_devs="${nft_devs:+${nft_devs}, }\"${d}\""
    	done
    ```
    E garantir que o wash de DSCP ocorra na camada `tc ingress` (CAKE com `wash` obrigatório — confirmado em `net/sched/sch_cake.c:L1614-L1616` v6.12 que `wash` roda antes de `CAKE_DIFFSERV_BESTEFFORT`) ou em `netdev ingress priority -10` antes do flowtable (`priority 0`), além de decidir explicitamente se `ark_hybrid_ft` deve esperar `ct mark` / limiar compatível ou se o bulk demotion deve atuar via `tc`/CAKE em vez de `prerouting` 128 MiB.
  - **Impacto:** Elimina vazamento de DSCP do ISP em fluxos offloadados, concilia a arquitetura bulk vs flowtable e sanitiza nomes de interface no `.nft`.

### `ark_sqm_hybrid_cutoff_kbps()` (`root/usr/lib/ark/hw-tune.sh:L1453-L1505`) — Nota: S
- **O que faz e papel arquitetural:** Determina o limiar adaptativo de banda de download SQM (kbps) acima do qual o flowtable híbrido ativa automaticamente no modo `auto`, com base em override UCI (`equipe_perf.settings.hybrid_cutoff_kbps`), arquitetura (`x86_64`, `mips*`, `aarch64` + `CPU part`, `arm*`) e número de núcleos.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `ARK_TEST_ARCH`, UCI `equipe_perf.settings.hybrid_cutoff_kbps`, `/proc/cpuinfo`. Imprime inteiro em kbps em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1694` (`ark_sync_hybrid_flow_offload`), `sqm.sh:L777`.
- **Auditoria de engenharia:** POSIX limpo, valida override numérico `> 0`, diferencia núcleos Cortex-A53 (`0xd03` -> `400000`) de Cortex-A57/A72/A73/A75/A76/A77/Neoverse (`0xd07..0xd0d,0xd4*` -> `850000`), e desabilita efetivamente até 2 Gbps em x86_64 ou `>= 8` cores (`2000000`). Calibração bem fundamentada para capacidade real de CAKE/CPU em hardware embarcado.
- **Confronto com upstream:** IDs `CPU part` ARMv8 oficiais (`arch/arm64/include/asm/cputype.h` v6.6/v6.12: `0xd03`=A53, `0xd07`=A57, `0xd08`=A72, `0xd09`=A73, `0xd0a`=A75, `0xd0b`=A76, `0xd0d`=A77, `0xd4*`=A78/X1/A510/A710/N2).
- **Sugestão:** Nenhuma (Nota S).

### `_ark_ensure_fw3_resync_include()` (`root/usr/lib/ark/hw-tune.sh:L1508-L1520`) — Nota: A
- **O que faz e papel arquitetural:** Garante uma entrada `config include 'ark_fw3_resync'` em `/etc/config/firewall` com `reload='1'` apontando para `/usr/lib/ark/fw3-resync.sh`, para que chains iptables customizadas do ARK sobrevivam a `/etc/init.d/firewall reload` no `fw3` (OpenWrt 19.07–21.02).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/etc/config/firewall`; pode executar `uci commit firewall`. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1590` (`_ark_sync_hybrid_flow_offload_fw3`), `hw-tune.sh:L1654` (`_ark_sync_priority_devices_fw3`).
- **Auditoria de engenharia:** Idempotente (só grava na flash se `path` diferir). Verificado que `root/usr/lib/ark/fw3-resync.sh` existe (`0755`) e reexecuta `/tmp/ark_gaming_ports_fw3.sh`, `/tmp/ark-prio-devices-fw3.sh` e `/tmp/ark-hybrid-offload-fw3.sh`. Nota: `fw3-resync.sh` sai cedo se `/sbin/fw4` existir (`[ -x /sbin/fw4 ] && exit 0`), evitando interferência após sysupgrade para `fw4`.
- **Confronto com upstream:** Esquema `config include` com `option type 'script'` e `option reload '1'` do `firewall3` (`https://openwrt.org/docs/guide-user/firewall/firewall_configuration#includes_for_2102_and_earlier_with_fw3`).
- **Sugestão (Nota A):**
  - **Problema:** Quando todos os recursos `fw3` customizados são desativados, a entrada `firewall.ark_fw3_resync` permanece órfã em `/etc/config/firewall`.
  - **Antes (`hw-tune.sh:L1512-L1519`):**
    ```sh
    	if [ "$(_ark_hw_uci get firewall.ark_fw3_resync.path || true)" != "/usr/lib/ark/fw3-resync.sh" ]; then
    		_ark_hw_uci set firewall.ark_fw3_resync='include'
    		...
    		_ark_hw_uci commit firewall 2>/dev/null || true
    	fi
    	return 0
    ```
  - **Depois:**
    ```sh
    	# Ao desativar todos os hooks /tmp/ark_*_fw3.sh, limpar a seção include órfã:
    	if [ ! -s "${root_prefix}/tmp/ark_gaming_ports_fw3.sh" ] && \
    	   [ ! -s "${root_prefix}/tmp/ark-prio-devices-fw3.sh" ] && \
    	   [ ! -s "${root_prefix}/tmp/ark-hybrid-offload-fw3.sh" ]; then
    		_ark_hw_uci delete firewall.ark_fw3_resync 2>/dev/null && _ark_hw_uci commit firewall 2>/dev/null || true
    	fi
    ```
  - **Impacto:** Higiene de configuração UCI em `fw3`.

### `_ark_sync_hybrid_flow_offload_fw3()` (`root/usr/lib/ark/hw-tune.sh:L1524-L1606`) — Nota: C
- **O que faz e papel arquitetural:** Implementa o offload híbrido seletivo para `fw3` (`iptables`/`ip6tables` + `xt_FLOWOFFLOAD` + `xt_connbytes` + `xt_connmark`), gerando `/tmp/ark-hybrid-offload-fw3.sh` e injetando a chain `ARK_HYBRID_FT` em `forwarding_rule` (ou `FORWARD`), pulando alvos Qualcomm QSDK ECM.
- **Contrato / forma correta de chamar:** `$1` = `hybrid_allow` (`0` ou `1`). Requer `is_fw3` carregada via `common.sh` (para o ramo de limpeza `L1596`). Lê `ARK_ROOT`, `ARK_TEST_FW3_FLOWOFFLOAD`, UCI `sqm`, `mwan3`, `firewall`, `equipe_devices`. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1710` (`ark_sync_hybrid_flow_offload`).
- **Auditoria de engenharia (`L2-P0-101`):**
  1. **Detecção falha de `dev_limits` (`L1546-L1547`):** Usa dois `grep` globais descorrelacionados sobre `uci show equipe_devices`: `L1546` busca `\.(dl_kbps|ul_kbps|limit_enabled)='1` — se um dispositivo A tiver `limit_enabled='1'` com `limit_down='0'` e um dispositivo B tiver `limit_enabled='0'` com resíduo `limit_down='10'`, dá falso positivo; inversamente, se houvesse chave legada `dl_kbps='5000'` sem `limit_enabled`, `'1` não casa `'5000'`! Deve iterar por seção como `ark_has_active_device_limits()` em `common.sh:L1937-L1949`.
  2. **Detecção QSDK ECM incompleta em `L1531-L1535`:** Checa `/sys/module/ecm` em vez de `/sys/module/qca_nss_ecm` (comparar com `hw-tune.sh:L702` e `common.sh:L3259`, que checam `qca_nss_ecm` e `ark_has_qsdk_ecm`). Embora `/sys/kernel/debug/ecm` cubra a maioria dos builds QSDK, usar `ark_has_qsdk_ecm` garante consistência.
  3. **Comportamento de `connmark` em `L1575`:** `-m connmark ! --mark 0x0/0x00000080 -j RETURN` retorna se o bit `0x80` estiver **ligado** (`!= 0`), impedindo offload de dispositivos priorizados (`0x80 | dscp`) — coerente com `_ark_sync_priority_devices_fw3` (`L1637-L1639`). Porém, se `xt_FLOWOFFLOAD` estiver ausente ou se `ip6tables` não tiver `xt_connbytes`, cada regra falha silenciosamente deixando chain parcial.
  4. **Atomicidade:** Usa `.new` + `chmod 0755` + `mv -f` — bom.
- **Confronto com upstream:** `xt_FLOWOFFLOAD` é patch OpenWrt (presente em OpenWrt 19.07–21.02 com `kmod-ipt-offload`); `xt_connbytes` (`--connbytes`, `--connbytes-dir both`, `--connbytes-mode bytes`) e `xt_connmark` (`--mark value/mask`) validados em `https://ipset.netfilter.org/iptables-extensions.man.html`.
- **Sugestão (Nota C — `L2-P0-101`):**
  - **Problema:** Verificação quebrada de `dev_limits` (`L1546-L1547`) e divergência na detecção de QSDK ECM (`L1531-L1535`).
  - **Antes (`hw-tune.sh:L1531-L1535,L1546-L1550`):**
    ```sh
    	if [ -d "${root_prefix}/sys/kernel/debug/ecm" ] || [ -d "${root_prefix}/sys/module/ecm" ]; then
    		qsdk_ecm=1
    ...
    		if _ark_hw_uci show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps|limit_enabled)='1"; then
    			if _ark_hw_uci show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps|limit_down|limit_up)='[1-9]"; then
    				dev_limits=1
    			fi
    		fi
    ```
  - **Depois:**
    ```sh
    	if command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; then
    		qsdk_ecm=1
    	elif [ -d "${root_prefix}/sys/kernel/debug/ecm" ] || [ -d "${root_prefix}/sys/module/qca_nss_ecm" ] || [ -d "${root_prefix}/sys/module/ecm" ]; then
    		qsdk_ecm=1
    	fi
    ...
    		local _dsec _den _ddl _dul
    		for _dsec in $(_ark_hw_uci show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
    			_den="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_enabled" || echo 0)"
    			[ "$_den" = "1" ] || continue
    			_ddl="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_down" || echo 0)"
    			_dul="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_up" || echo 0)"
    			case "$_ddl" in ''|*[!0-9]*) _ddl=0 ;; esac
    			case "$_dul" in ''|*[!0-9]*) _dul=0 ;; esac
    			if [ "$_ddl" -gt 0 ] || [ "$_dul" -gt 0 ]; then
    				dev_limits=1; break
    			fi
    		done
    ```
  - **Impacto:** Evita bypass de limite por dispositivo em `fw3` e unifica blindagem QSDK/ECM.

### `_ark_sync_priority_devices_fw3()` (`root/usr/lib/ark/hw-tune.sh:L1609-L1669`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza regras UCI `firewall.ark_priority_*` (prioridade por MAC de dispositivo) para `iptables`/`ip6tables -t mangle` (`ARK_PRIO_DEVICES` em `PREROUTING`), gravando DSCP (`CS4`/`AF41`/`CS1`) e `CONNMARK` (`0xa0`/`0xa2`/`0x88`) no `fw3`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `firewall`; requer `is_fw3` para limpeza live (`L1660`). Grava `/tmp/ark-prio-devices-fw3.sh` atomicamente (`mv -f`) e registra `fw3-resync.sh`. Exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L1869` (`ark_sync_priority_devices_nft`).
- **Auditoria de engenharia:** Validação rigorosa do endereço MAC (`^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$`, `L1633`) impedindo injeção de shell/iptables; mapeamento `case` fechado para `dscp_cls`/`ct_mark`; escrita atômica `.new` + `mv -f`. Observação menor: cria o arquivo `.new` mesmo quando não há nenhuma regra (`L1616`), removendo-o em `L1659` (desnecessário se não houver regras, mas é em `/tmp` tmpfs, sem desgaste de flash).
- **Confronto com upstream:** Sintaxe `iptables`/`ip6tables` `-m mac --mac-source`, `-m connmark --mark 0x0/0x00000080`, `-j DSCP --set-dscp-class`, `-j CONNMARK --set-xmark val/mask` validada em `https://ipset.netfilter.org/iptables-extensions.man.html`.
- **Sugestão (Nota A):**
  - **Problema:** Grava e apaga `.new` em `/tmp` mesmo quando não há regras `ark_priority_*`.
  - **Antes (`hw-tune.sh:L1615-L1627`):**
    ```sh
    	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
    	cat << 'EOF' > "$fw3_new"
    #!/bin/sh
    ...
    EOF
    ```
  - **Depois:**
    ```sh
    	# Acumular regras no loop L1629-L1649 em variável $rules_buf e gravar $fw3_new somente se [ "$has_rules" -eq 1 ]:
    	if [ "$has_rules" -eq 1 ]; then
    		mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
    		printf '%s\n%s\n' "$hdr_buf" "$rules_buf" > "$fw3_new"
    		chmod 0755 "$fw3_new" 2>/dev/null || true
    		mv -f "$fw3_new" "$fw3_sh" 2>/dev/null || true
    	fi
    ```
  - **Impacto:** Menor I/O em `/tmp` quando não há dispositivos priorizados.

### `ark_sync_hybrid_flow_offload()` (`root/usr/lib/ark/hw-tune.sh:L1672-L1847`) — Nota: D
- **O que faz e papel arquitetural:** Orquestra a ativação, seleção de dispositivos, validação (`nft -c -f`) e aplicação atômica da tabela `inet ark_hybrid_ft` (ou delegação para `_ark_sync_hybrid_flow_offload_fw3` em `fw3`) quando SQM está ativo acima do limiar de CPU e sem conflitos (`mwan3 >= 2`, FullCone/eINAT, limites por dispositivo).
- **Contrato / forma correta de chamar:** Sem argumentos. Faz `source` condicional de `common.sh` (`L1679-L1681`). Lê `ARK_ROOT`, `ARK_LIB_DIR`, UCI `equipe_perf`, `sqm`, `mwan3`, `firewall`, `einat`, `equipe_devices`, `/sys/class/net/*`. Grava `/tmp/ark-hybrid-offload.nft` e executa `nft -f` (ou `nft delete table`). Exit `0`.
- **Chamadores reais e ordem:** `ark-hardware-tune:L422`, `sqm.sh:L1499`.
- **Auditoria de engenharia:**
  1. **BUG CRÍTICO `L2-P0-101` (`L1735`):**
     ```sh
     if _ark_hw_uci show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]"; then
         dev_limits=1
     fi
     ```
     As chaves `dl_kbps` e `ul_kbps` **não existem** em `/etc/config/equipe_devices` em nenhum lugar do código-fonte! `root/usr/lib/ark/modules/devices.sh:L804-L806,L2220-L2222` e `root/usr/lib/ark/common.sh:L1937-L1949` (`ark_has_active_device_limits()`) gravam e leem exclusivamente `limit_enabled`, `limit_down` e `limit_up`! Consequentemente, em `fw4` (OpenWrt 22.03–25.12), `dev_limits` é **sempre `0`**, mantendo o flowtable `ark_hybrid_ft` ativo mesmo com limites de banda por dispositivo habilitados e permitindo que qualquer fluxo `> 256 KiB` do dispositivo limitado contorne a chain de limitação de banda na `forward` via `NF_STOLEN` no hook `ingress`!
  2. **Defeito de escopo de interfaces (`L2-P1-102`, `L1795-L1802`):** Após filtrar cuidadosamente apenas `br-lan` e pontes listadas em `hybrid_ft_bridges` (`L1754-L1794`), o loop `for ifd in "${root_prefix}/sys/class/net"/lan*;` (`L1795-L1802`) adiciona **incondicionalmente** todas as interfaces `lan*` existentes no sistema — incluindo portas `lan*` pertencentes a `br-guest` ou `br-iot` que haviam sido deliberadamente excluídas em `L1757-L1764`!
  3. **Falta de verificação de `firewall.@defaults[0].flow_offloading=1`:** Se o usuário habilitou o flowtable nativo do `fw4` simultaneamente (fora do fluxo padrão do `sqm.sh`), `fw4` faz offload na prioridade `filter` (0) antes de `ark_selective_offload` (`filter + 5`), criando dois flowtables concorrentes no mesmo conjunto de dispositivos.
  4. **Pontos positivos:** Valida o arquivo com `nft -c -f` antes de aplicar (`L1812,L1821`), possui fallback para `base_dev_list` caso alguma porta de bridge falhe no `nft -c -f` (`L1813-L1815`), evita reload desnecessário com `cmp -s` + `nft list table` (`L1817`), e `dev_fill_forward_path()` em `nft_flow_offload.c:L95-L215` confirma que incluir as interfaces físicas/DSA + `br-lan` permite offload correto inclusive para WAN PPPoE e VLANs.
- **Confronto com upstream:**
  - `net/netfilter/nft_flow_offload.c:L95-L215` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_flow_offload.c?h=v6.12`): resolução de `DEV_PATH_PPPOE`/`DEV_PATH_VLAN`/`DEV_PATH_BRIDGE`/`DEV_PATH_DSA` exige que `info.indev` (dispositivo físico/DSA) esteja em `ft->hook_list` (`nft_flowtable_find_dev`).
  - `net/netfilter/nf_flow_table_ip.c:L414-L459` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.12`): retorno `NF_STOLEN` contorna integralmente `forward` (e, portanto, rate-limiters por dispositivo em `devices.sh`).
- **Sugestão (Nota D — `L2-P0-101` + `L2-P1-102`):**
  - **Problema:** `dev_limits` nunca é ativado em `fw4` (quebrando limites por dispositivo) e `L1795-L1802` vaza portas `lan*` de outras bridges (`br-guest`/`br-iot`) para o flowtable.
  - **Antes (`hw-tune.sh:L1735-L1737,L1795-L1802`):**
    ```sh
    		if _ark_hw_uci show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]"; then
    			dev_limits=1
    		fi
    ...
    			for ifd in "${root_prefix}/sys/class/net"/lan*; do
    				[ -d "$ifd" ] || continue
    				d="${ifd##*/}"
    				case " $dev_list " in
    					*" $d "*) ;;
    					*) dev_list="${dev_list:+$dev_list }$d" ;;
    				esac
    			done
    ```
  - **Depois:**
    ```sh
    		local _dsec _den _ddl _dul
    		for _dsec in $(_ark_hw_uci show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
    			_den="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_enabled" || echo 0)"
    			[ "$_den" = "1" ] || continue
    			_ddl="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_down" || echo 0)"
    			_dul="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_up" || echo 0)"
    			case "$_ddl" in ''|*[!0-9]*) _ddl=0 ;; esac
    			case "$_dul" in ''|*[!0-9]*) _dul=0 ;; esac
    			if [ "$_ddl" -gt 0 ] || [ "$_dul" -gt 0 ]; then
    				dev_limits=1; break
    			fi
    		done
    ```
    E remover o loop incondicional `L1795-L1802` (as portas `lan*` de `br-lan` já foram coletadas via `/sys/class/net/br-lan/brif/*` em `L1766-L1793`; se um `lan*` estiver fora de `br-lan` como WAN promovida, já foi coletado via `ark_hw_list_wan_phys_devs` em `L1740`).
  - **Impacto:** Restaura enforcement real dos limites de banda por dispositivo em `fw4` e impede inclusão indevida de portas `br-guest`/`br-iot` no flowtable.

### `ark_sync_priority_devices_nft()` (`root/usr/lib/ark/hw-tune.sh:L1851-L1929`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza regras UCI `firewall.ark_priority_*` para uma tabela dedicada `inet ark_prio_devices` (`hook prerouting priority mangle - 6`, executada imediatamente antes de `15-ark-dscp-priority.nft` em `mangle - 5`), gravando DSCP e `ct mark` (`0x80 | dscp`) por MAC de origem em `br-*` (ou delegando para `_ark_sync_priority_devices_fw3` em `fw3`).
- **Contrato / forma correta de chamar:** Sem argumentos. Faz `source` condicional de `common.sh`. Lê `ARK_ROOT`, `ARK_LIB_DIR`, UCI `firewall`. Valida com `nft -c -f`, evita reload redundante via `cmp -s`, aplica atomicamente via `mv -f` + `nft -f` ou deleta tabela se vazio. Exit `0`.
- **Chamadores reais e ordem:** `ark-hardware-tune:L421`, `sqm.sh:L1500`, `devices.sh:L2284`.
- **Auditoria de engenharia:** Excelente implementação:
  - Prioridade `mangle - 6` (`-156`) roda estritamente antes de `15-ark-dscp-priority.nft` (`mangle - 5` = `-155`), permitindo que o guard anti-elefante (`15-ark-dscp-priority.nft:L45-L48`) ainda despeje downloads `> 2 MB` de dispositivos priorizados de volta para `CS0` (`0x80`) e que `ark_selective_offload` (`hw-tune.sh:L1442`) respeite `ct mark & 0xff != 0 && != 0x80`!
  - Valida estritamente formato MAC (`^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$`), normaliza para minúsculas, usa tabela fechada para `nft_dscp`/`ct_mark`, valida com `nft -c -f` e usa `mv -f` atômico.
- **Confronto com upstream:** Prioridades netfilter `mangle = -150` (portanto `mangle - 6 = -156`, `mangle - 5 = -155`) e match `ether saddr` válido no hook `prerouting` da família `inet` para frames Ethernet chegando de `br-*` conforme `https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`.
- **Sugestão:** Nenhuma (Nota S).

### `_ark_hw_htmode_to_width()` (`root/usr/lib/ark/hw-tune.sh:L1937-L1946`) — Nota: S
- **O que faz e papel arquitetural:** Converte strings `htmode` do UCI `wireless` (ex.: `EHT320`, `HE160`, `VHT80P80`, `HT40+`, `NOHT`) em largura de canal inteira (`320`, `160`, `80`, `40`, `20` ou `0`).
- **Contrato / forma correta de chamar:** `$1` = string `htmode`. Imprime largura em MHz em stdout; exit `0`.
- **Chamadores reais e ordem:** `hw-tune.sh:L2016` (`ark_hw_apply_wifi_aql`).
- **Auditoria de engenharia:** POSIX puro, zero forks, ordem decrescente de especificidade (`*320*` -> `*160*|*80+80*|*80P80*` -> `*80*` -> `*40*` -> `*20*`), tratando corretamente `80+80`/`80P80` como `160` antes de testar `*80*`.
- **Confronto com upstream:** Nomenclatura `htmode` (`HT20`, `HT40`, `VHT80`, `VHT80P80`, `VHT160`, `HE80`, `HE160`, `EHT160`, `EHT320`) do OpenWrt `wifi-scripts` (`https://openwrt.org/docs/guide-user/network/wifi/basic`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_hw_apply_wifi_aql()` (`root/usr/lib/ark/hw-tune.sh:L1948-L2134`) — Nota: B
- **O que faz e papel arquitetural:** Calibra parâmetros `mac80211` debugfs AQL (`aql_enable`, `airtime_flags`, `aql_threshold`, `aql_txq_limit` para AC 0..3) e AQM (`aqm`: `fq_limit`, `fq_memory_limit`, `fq_quantum`), além de `mt76/implicit_txbf`, adaptados à largura real do canal (`20`/`40`/`80`/`160`/`320 MHz`) e RAM (`< 200 MB` vs `>= 200 MB`), e limpa legado `RTS=512` em 2.4 GHz.
- **Contrato / forma correta de chamar:** `$1` = `mode` (`"sqm"` ou `"restore"`, default `"sqm"`). Lê `ARK_ROOT`, `/proc/meminfo`, `/sys/kernel/debug/ieee80211/phy*`, `/sys/class/ieee80211/phy*/device`, UCI `equipe_dashboard.wifi.wifi6_accel` e `wireless`. Exit `0`.
- **Chamadores reais e ordem:** `ark-hardware-tune:L60` (`ark_tune_wifi_aql`), `90-ark-rps-tune:L87`, `sqm.sh:L384`, `wifi.sh:L21`, `doctor.sh:L2318`. Todos passam `"sqm"` ou `"restore"`.
- **Auditoria de engenharia:**
  - **Pontos fortes:** Fonte única de verdade entre `ark-hardware-tune`, `sqm.sh`, `wifi.sh`, `doctor.sh` e `90-ark-rps-tune`; respeita `VI <= BE` (protegendo jogos CS4 em `AC_VI` sem starvation de `AC_BE`); valida suporte AQL via `iw phy info` (`[ AQL ]`) antes de gravar `aql_threshold`/`aql_txq_limit`; diferencia corretamente single-wiphy vs split-wiphy (`+N` no `path`); dimensiona `fq_memory_limit` com margem realista para `skb->truesize` ARM64 (`low_ram` reduz limites pela metade).
  - **Defeitos (`L2-P2-107`):**
    1. `L2127`: O check de limpeza de RTS (`RTS threshold: 512`) consulta `wireless.radio${radio_idx}.rts` em vez de iterar os `$matched_radios` já resolvidos em `L1981-L2008`! Em sistemas split-wiphy ou quando `phy1` mapeia para `radio0`, pode consultar o rádio errado e remover um `rts=512` intencional do usuário.
    2. `L1955-L1958`: Quando `equipe_dashboard.wifi.wifi6_accel='0'` e `mode != "restore"`, retorna `0` sem restaurar `aql_txq_limit`/`aqm`/`implicit_txbf` aos defaults capturados (e mesmo `mode="restore"` aplica valores customizados altos como `fq_memory_limit=33554432`, não os defaults originais salvos em `saved_*`).
    3. `L2052`: `echo 1 > "$phy_d/mt76/implicit_txbf"` ativa beamforming implícito em `mt7915` mesmo durante operação ativa (em algumas revisões de firmware mt7915, alterar `implicit_txbf` exige reconexão de STAs ou pode falhar se o rádio estiver em estado transitório — `2>/dev/null || true` contém o erro, mas não respeita opt-out explícito do usuário).
- **Confronto com upstream:**
  - `include/net/mac80211.h:L168-L173` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/mac80211.h?h=v6.12`): `IEEE80211_AC_VO=0`, `VI=1`, `BE=2`, `BK=3` — confere exatamente com `L2113-L2116`!
  - `net/mac80211/debugfs.c` v6.6 (`L116,L173,L261,L326,L671`) e v6.12 (`L116-L143,L173-L196,L261-L307,L327-L357,L674-L675`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12`): todos os arquivos debugfs (`aql_enable`, `airtime_flags`, `aql_threshold`, `aql_txq_limit`, `aqm` com `fq_limit`/`fq_memory_limit`/`fq_quantum`) existem e aceitam exatamente a sintaxe escrita.
  - `drivers/net/wireless/mediatek/mt76/mt7915/debugfs.c:L22-L45,L1233` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/debugfs.c?h=v6.12`): confirma existência de `mt76/implicit_txbf`.
- **Sugestão (Nota B — `L2-P2-107`):**
  - **Problema:** `L2127` ignora `$matched_radios` ao checar `rts`/`rts_threshold` configurado pelo usuário.
  - **Antes (`hw-tune.sh:L2126-L2131`):**
    ```sh
    		if [ "$has_high_band" -eq 0 ] && [ -z "$root_prefix" ] && command -v iw >/dev/null 2>&1; then
    			cur_rts="$(_ark_hw_uci get "wireless.radio${radio_idx}.rts" || _ark_hw_uci get "wireless.radio${radio_idx}.rts_threshold" || true)"
    			if [ -z "$cur_rts" ] && iw phy "$phy_name" info 2>/dev/null | grep -q "RTS threshold: 512"; then
    				iw phy "$phy_name" set rts off >/dev/null 2>&1 || true
    			fi
    		fi
    ```
  - **Depois:**
    ```sh
    		if [ "$has_high_band" -eq 0 ] && [ -z "$root_prefix" ] && command -v iw >/dev/null 2>&1; then
    			cur_rts=""
    			for r_sec in ${matched_radios:-radio${radio_idx}}; do
    				cur_rts="$(_ark_hw_uci get "wireless.${r_sec}.rts" || _ark_hw_uci get "wireless.${r_sec}.rts_threshold" || true)"
    				[ -n "$cur_rts" ] && break
    			done
    			if [ -z "$cur_rts" ] && iw phy "$phy_name" info 2>/dev/null | grep -q "RTS threshold: 512"; then
    				iw phy "$phy_name" set rts off >/dev/null 2>&1 || true
    			fi
    		fi
    ```
  - **Impacto:** Evita apagar `rts=512` configurado pelo usuário em rádios cujo índice UCI não coincide com `phyN`.

---

## 2. `root/etc/init.d/ark-hardware-tune`

- **Funções encontradas:** 10 | **Funções auditadas:** 10/10
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-hardware-tune`
- **Metadados `rc.common`:** `START=98` (`L6`), sem `USE_PROCD`, sem `stop()` definido (usa default no-op do `/etc/rc.common`).

### `ark_tune_preserve_root()` (`root/etc/init.d/ark-hardware-tune:L8-L13`) — Nota: S
- **O que faz e papel arquitetural:** Retorna sucesso (`0`) se a interface já possui qdisc raiz gerenciado pelo SQM (`ark_sqm_owns_device`) ou qualquer shaper `cake`/`cake_mq`/`hfsc` root ativo, impedindo que `ark_hardware_tune_apply` sobrescreva o SQM com `mq`/`fq_codel`.
- **Contrato / forma correta de chamar:** `$1` = nome da interface. Opcionalmente usa `ark_sqm_owns_device()` (definida em `common.sh:L942`, já carregada na `L143`). Exit `0` = preservar, `1` = pode aplicar qdisc base.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L386` (dentro de `ark_hardware_tune_apply`).
- **Auditoria de engenharia:** POSIX limpo, quoting adequado em `"$1"`. Resolve corretamente a corrida transitória durante recriação do qdisc raiz do SQM consultando primeiro o UCI via `ark_sqm_owns_device()` e, em seguida, o estado live via `tc qdisc show` (`cake|cake_mq|hfsc`).
- **Confronto com upstream:** Saída canônica de `tc qdisc show dev <if>` do `iproute2` (`qdisc <kind> <handle>: root ...`) e existência de `cake`/`hfsc` no Linux v6.6/v6.12 (`cake_mq` via patch OpenWrt — detalhado na Parte 2).
- **Sugestão:** Nenhuma (Nota S).

### `boot()` (`root/etc/init.d/ark-hardware-tune:L15-L20`) — Nota: S
- **O que faz e papel arquitetural:** Gancho de inicialização do `/etc/rc.common` no boot (`START=98`): dispara `/usr/sbin/ark-pppoe-padt flush` uma única vez (fora de `ARK_ROOT`) para limpar sessões PPPoE órfãs pré-boot e invoca `start`.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.common` durante `/etc/rc.d/S98ark-hardware-tune boot`. Lê `ARK_ROOT`. Propaga exit code de `start`.
- **Chamadores reais e ordem:** Boot do sistema via `procd`/`rcS` (`S98ark-hardware-tune`, habilitado em `Makefile:L135,L161` e `root/etc/uci-defaults/99-ark-router-theme:L67`).
- **Auditoria de engenharia:** **Guardrail `AL-ARK-025` respeitado integralmente:** `ark-pppoe-padt flush` roda **exclusivamente** em `boot()`, nunca em `start()` ou `reload()` (evitando derrubar sessões PPPoE ativas durante reloads de hotplug).
- **Confronto com upstream:** Ciclo de vida `boot()` de `/etc/rc.common` no OpenWrt (`https://openwrt.org/docs/techref/initscripts`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_calculate_rps_mask()` (`root/etc/init.d/ark-hardware-tune:L22-L38`) — Nota: C
- **O que faz e papel arquitetural:** Calcula uma máscara hexadecimal all-ones (`2^cores - 1`) para `cores` CPUs (ex.: 4 -> `f`, 8 -> `ff`).
- **Contrato / forma correta de chamar:** `$1` = `cores`. Imprime máscara hex em stdout; exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L163` (usada **somente** para a mensagem `logger` na `L165`!). A função homônima em `common.sh:L924-L940` é chamada por `system_hardware_leds.sh:L1317`.
- **Auditoria de engenharia (`L2-P1-101` + `L2-P2-103`):**
  1. **Duplicação exata com `common.sh:L924-L940`:** Viola a regra Anti-Duplicação (`10-spec-driven-governance.md`), inclusive sendo sobrescrita em runtime quando `L143` faz `. /usr/lib/ark/common.sh`!
  2. **Log enganoso (`L163-L165`):** O resultado (`f`) é apenas logado como `"RPS Mask: f"`, embora nenhuma interface receba `f` (as máscaras reais vêm de `ark_hw_compute_rps_target()`, ex. `0` para `eth*`, `3` para `pppoe*`/`lan*`).
  3. **Incompatibilidade > 32 CPUs (`L2-P1-101`):** Para `cores > 32`, emite > 8 dígitos hex sem vírgula (ex.: 64 -> `ffffffffffffffff`), rejeitada com `-EOVERFLOW` por `bitmap_parse()` se algum dia escrita em sysfs.
- **Confronto com upstream:** `lib/bitmap-str.c:L433-L510` (v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap-str.c?h=v6.12`) e `lib/bitmap.c:L866-L942` (v6.6, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap.c?h=v6.6`) exigem vírgula a cada 8 dígitos hex.
- **Sugestão (Nota C — `L2-P2-103` + `L2-P1-101`):**
  - **Problema:** Função duplicada, sobrescrita por `common.sh` na `L143`, gerando log enganoso e máscara inválida acima de 32 CPUs.
  - **Antes (`ark-hardware-tune:L22-L38,L163-L165`):**
    ```sh
    ark_calculate_rps_mask() { ... }
    ...
    	local rps_mask="$(ark_calculate_rps_mask "$cpu_cores")"
    	logger -t ark-hardware-tune "Iniciando calibracao de hardware: ${cpu_cores} CPUs (RPS Mask: ${rps_mask}), $((mem_total_kb / 1024)) MB RAM."
    ```
  - **Depois:**
    ```sh
    	# Remover ark_calculate_rps_mask() duplicada de ark-hardware-tune (manter apenas em common.sh com vírgula a cada 8 dígitos hex)
    	logger -t ark-hardware-tune "Iniciando calibracao de hardware: ${cpu_cores} CPUs, $((mem_total_kb / 1024)) MB RAM."
    ```
  - **Impacto:** Elimina duplicação e log impreciso em diagnósticos.

### `ark_tune_irq_affinity()` (`root/etc/init.d/ark-hardware-tune:L40-L52`) — Nota: S
- **O que faz e papel arquitetural:** Wrapper fino que garante o `source` de `hw-tune.sh` (se ainda não carregado) e delega o balanceamento de IRQs/NAPI para `ark_hw_tune_irq_affinity "$cores"`.
- **Contrato / forma correta de chamar:** `$1` = número de CPUs (`cores >= 2`, senão no-op). Lê `ARK_LIB_DIR`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L168`.
- **Auditoria de engenharia:** POSIX limpo, respeita `ARK_LIB_DIR`, no-op seguro em sistemas single-core.
- **Confronto com upstream:** Delega para `ark_hw_tune_irq_affinity()` (ver ficha em `hw-tune.sh:L642-L795`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_tune_wifi_aql()` (`root/etc/init.d/ark-hardware-tune:L54-L61`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper que detecta se há fila SQM ativa (`sqm` vs `restore`) e invoca `ark_hw_apply_wifi_aql` de `hw-tune.sh`.
- **Contrato / forma correta de chamar:** Sem argumentos. Faz `source` de `/usr/lib/ark/hw-tune.sh` se necessário. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L172`.
- **Auditoria de engenharia:** Pequena inconsistência de hermeticidade: `L57-L58` usa caminho fixo `/usr/lib/ark/hw-tune.sh` (diferente de `L48` que usa `${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh`) e `L56` chama `uci -q` diretamente sem `${ARK_ROOT}`. Como `ark_hardware_tune_apply` já fez `source` de `hw-tune.sh` em `L144`, na prática `L57-L58` é fallback defensivo.
- **Confronto com upstream:** Delega para `ark_hw_apply_wifi_aql()` (`net/mac80211/debugfs.c`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12`).
- **Sugestão (Nota A):**
  - **Problema:** Caminho hardcoded `/usr/lib/ark/hw-tune.sh` em `L57-L58`.
  - **Antes (`ark-hardware-tune:L57-L59`):**
    ```sh
    	if ! command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && [ -f /usr/lib/ark/hw-tune.sh ]; then
    		. /usr/lib/ark/hw-tune.sh
    	fi
    ```
  - **Depois:**
    ```sh
    	if ! command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
    		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
    	fi
    ```
  - **Impacto:** Consistência de `ARK_LIB_DIR` em testes e instalações não-padrão.

### `ark_tune_tcp_stack()` (`root/etc/init.d/ark-hardware-tune:L63-L99`) — Nota: D
- **O que faz e papel arquitetural:** Aplica parâmetros `sysctl` de TCP (TFO, `tcp_notsent_lowat`, TSQ `tcp_limit_output_bytes`, `tcp_pacing_ss_ratio`, `tcp_window_scaling`, `tcp_timestamps`, `tcp_ecn`, PLPMTUD, BBR) e Netfilter (`nf_conntrack_acct`, `nf_flowtable_udp_timeout`, `nf_flowtable_tcp_timeout`).
- **Contrato / forma correta de chamar:** `$1` = `mem_kb` (parâmetro declarado mas **não utilizado** no corpo da função — `SC2034`). Executa `sysctl -q -w` e `modprobe tcp_bbr`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L173`.
- **Auditoria de engenharia:**
  1. **BUG P0 `L2-P0-103` (`L90-L91`) — Inversão de timeout de flowtable vs conntrack:**
     - `L90`: `net.netfilter.nf_flowtable_udp_timeout=180` é **maior** que `net.netfilter.nf_conntrack_udp_timeout_stream=120` definido em `root/etc/sysctl.d/99-ark-conntrack.conf:L9`!
     - No kernel Linux (`net/netfilter/nf_flow_table_core.c`, `flow_offload_fixup_ct()`, v6.6 L182-L192 e v6.12 L189-L199), ao remover um fluxo UDP do flowtable (teardown, GC, alteração de rota, `fw4 reload`), o kernel recalcula `timeout = tn->timeouts[state] - tn->offload_timeout`. Com `120 - 180 = -60`, o kernel satura em **`timeout = 0`**, escrevendo `ct->timeout = nfct_time_stamp + 0` e **destruindo o mapeamento NAT UDP imediatamente** no teardown em vez de preservar o saldo de conntrack!
     - `L91`: `net.netfilter.nf_flowtable_tcp_timeout=1800` eleva o timeout de ociosidade do flowtable em **60×** acima do default do kernel (`30s` em `net/netfilter/nf_conntrack_proto_tcp.c:L1615`). Como cada pacote encaminhado já renova `flow->timeout` (`flow_offload_refresh()`, `nf_flow_table_core.c:L308-L315`), `30s` é o tempo sem **nenhum** pacote para devolver um fluxo ocioso ao conntrack (que continua mantendo o fluxo vivo por `7440s`!). Manter `1800s` (30 minutos!) prende entradas TCP mortas/ociosas na tabela finita de HW PPE (MediaTek MT798x) por 30 minutos e atrasa reciclagem de slots sob churn. O comentário `L88` (`RFC 4787 NAT Flowtable Timeouts`) confunde timeout de mapeamento NAT (conntrack) com o timeout de aging do cache de flowtable.
  2. **Degradação P1 `L2-P1-106` (`L73`) — `net.ipv4.tcp_limit_output_bytes=262144`:**
     - Desde o Linux 5.x/6.6/6.12 (`net/ipv4/tcp_ipv4.c` v6.6 L3244, v6.12 L3481; `Documentation/networking/ip-sysctl.rst:L1086`), o default do kernel já é **`1048576` (`16 * 65536`, 1 MiB)**, calibrado por Eric Dumazet especificamente para suportar BBR + TSO/pacing em links multi-gigabit sem estrangular TSQ. Reduzir para `262144` (256 KiB, 4× abaixo do default) pode limitar a taxa de sockets TCP locais (ex.: VPN TCP, SMB/ksmbd, iperf3 local, proxy) em interfaces 2.5GbE/10GbE, enquanto `tcp_notsent_lowat=16384` (`L72`) e `fq_codel`/`CAKE` já controlam o bufferbloat local.
  3. **Outros parâmetros verificados (corretos contra v6.6/v6.12):**
     - `tcp_fastopen=3` (`L68`): válido (`0x1` client + `0x2` server, `ip-sysctl.rst:L841`).
     - `tcp_notsent_lowat=16384` (`L72`): válido (`ip-sysctl.rst:L1042`; atenção: em SMB/file-server local de altíssima vazão 16 KB pode aumentar syscalls `epoll`/`sendmsg`, mas em roteador é razoável para DoH/SSH/LuCI).
     - `tcp_pacing_ss_ratio=150` (`L74`): válido (default 200 em `tcp_ipv4.c:L3491`, reduz rajadas no slow-start).
     - `tcp_window_scaling=1`, `tcp_timestamps=1`, `tcp_ecn=2` (`L77-L82`): válidos (`tcp_ecn=2` já é default do kernel em `tcp_ipv4.c:L3434`).
     - `tcp_mtu_probing=1`, `tcp_base_mss=1024` (`L85-L86`): válidos (`ip-sysctl.rst:L378,L601`; `1024` já é o `TCP_BASE_MSS` default).
     - `nf_conntrack_acct=1` (`L89`): válido e necessário para `ct bytes`/`ct avgpkt`.
     - `modprobe tcp_bbr` + `tcp_congestion_control=bbr` (`L95-L98`): defensivo, só aplica se disponível em `tcp_available_congestion_control`. (Atenção: `tcp_congestion_control=bbr` também sobrescreve escolha explícita de `cubic`/`reno` feita pelo usuário em `system.sh:L1456` em todo reload!)
  4. **Parâmetro morto (`L2-P2-104`):** `local mem_kb="$1"` (`L64`) nunca é usada.
- **Confronto com upstream:**
  - `net/netfilter/nf_flow_table_core.c` v6.6 (`L163-L193`) e v6.12 (`L170-L200,L308-L315`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_core.c?h=v6.12`).
  - `net/netfilter/nf_conntrack_proto_tcp.c:L1615` (`30 * HZ`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_tcp.c?h=v6.12`) e `nf_conntrack_proto_udp.c:L278` (`30 * HZ`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_udp.c?h=v6.12`).
  - `Documentation/networking/nf_conntrack-sysctl.rst:L220-L230` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12`).
  - `net/ipv4/tcp_ipv4.c` v6.6 (`L3218-L3267`) e v6.12 (`L3434-L3506`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_ipv4.c?h=v6.12`) e `Documentation/networking/ip-sysctl.rst:L1076-L1086` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12`).
- **Sugestão (Nota D — `L2-P0-103` + `L2-P1-106` + `L2-P2-104`):**
  - **Problema:** `nf_flowtable_udp_timeout=180 > nf_conntrack_udp_timeout_stream=120` zera `ct->timeout` no teardown; `nf_flowtable_tcp_timeout=1800` prende fluxos ociosos por 30 min em PPE/flowtable; `tcp_limit_output_bytes=262144` fica 4× abaixo do default Linux 6.6/6.12.
  - **Antes (`ark-hardware-tune:L73,L88-L91`):**
    ```sh
    	sysctl -q -w net.ipv4.tcp_limit_output_bytes=262144 2>/dev/null || true
    ...
    	# 5. RFC 4787 NAT Flowtable Timeouts & Conntrack Accounting (necessario para ct bytes no DSCP dinamico)
    	sysctl -q -w net.netfilter.nf_conntrack_acct=1 2>/dev/null || true
    	sysctl -q -w net.netfilter.nf_flowtable_udp_timeout=180 2>/dev/null || true
    	sysctl -q -w net.netfilter.nf_flowtable_tcp_timeout=1800 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    	# Manter TSQ >= 1 MiB em >= 512 MB RAM (default Linux 6.6/6.12 = 1048576) para não estrangular BBR/2.5G+; reduzir apenas em Low-Spec
    	if [ "${mem_kb:-0}" -le 262144 ] 2>/dev/null; then
    		sysctl -q -w net.ipv4.tcp_limit_output_bytes=262144 2>/dev/null || true
    	else
    		sysctl -q -w net.ipv4.tcp_limit_output_bytes=1048576 2>/dev/null || true
    	fi
    ...
    	# 5. Flowtable Aging (manter estritamente < nf_conntrack_udp_timeout_stream para preservar ct->timeout em flow_offload_fixup_ct)
    	sysctl -q -w net.netfilter.nf_conntrack_acct=1 2>/dev/null || true
    	sysctl -q -w net.netfilter.nf_flowtable_udp_timeout=30 2>/dev/null || true
    	sysctl -q -w net.netfilter.nf_flowtable_tcp_timeout=30 2>/dev/null || true
    ```
  - **Impacto:** Elimina expiração instantânea (`0s`) de sessões UDP NAT após teardown do flowtable, impede exaustão de slots PPE por fluxos TCP mortos durante 30 min, preserva throughput multi-gigabit local sob BBR e passa a utilizar `mem_kb`.

### `ark_hardware_tune_apply()` (`root/etc/init.d/ark-hardware-tune:L101-L440`) — Nota: D
- **O que faz e papel arquitetural:** Motor principal de calibração de hardware e datapath: ajusta `cronloglevel`, suprime IPv6 link-local em portas físicas PPPoE, normaliza modelo OEM T7, chama IRQ/CPUFreq/power-saving/USB-NIC/Wi-Fi AQL/TCP/latency profile, gerencia ZRAM, aplica tiers de RAM (`low`/`mid`/`high`/`ultra` -> `uhttpd`, `netdev_max_backlog`, `min_free_kbytes`, `dev_weight`, `netdev_budget`, `netdev_budget_usecs`, `rmem`/`wmem`, RFS=0), injeta DSCP em `fw3` low-spec, aplica RPS/latency/packet steering, configura qdisc base `mq`/`fq_codel`, re-sincroniza ganchos SQM/nftables/flowtable/IPv6/LEDs.
- **Contrato / forma correta de chamar:** Sem argumentos. Deve rodar serializado via `ark_serialized_job /tmp/ark-hardware-tune ark_hardware_tune_apply`. Lê `equipe_dashboard.hardware_tune.enabled` (default `1`), `equipe_perf.settings.zram_enabled` (default `auto`), `/proc/cpuinfo`, `/proc/meminfo`, `/sys/class/net/*`. Faz `source` de `common.sh`, `hw-tune.sh`, `modules/sqm.sh` e `led.sh`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L478` (`start`, e via `reload` -> `start`, `boot` -> `start`).
- **Auditoria de engenharia (múltiplos defeitos comprovados):**
  1. **BUG P0 `L2-P0-102` (`L324-L325,L348-L349`) — Sintaxe `iptables` inválida no ramo `fw3` Low-Spec:**
     - `L324-L325`: `iptables -t mangle -A PREROUTING ! -i br-lan ! -i lo -j DSCP --set-dscp 0` falha **sempre** com `iptables: multiple -i flags not allowed` (exit 2), silenciado por `2>/dev/null || true`! O wash DSCP de WAN nunca é instalado em `fw3`!
     - `L348-L349`: `iptables -t mangle -A PREROUTING -i br-lan -p udp ! --dport 53 ! --dport 443 ...` falha **sempre** com `multiple --dport flags not allowed` (exit 2 — exige `-m multiport ! --dports 53,443`)!
     - Adicionalmente, só atua se `ram_tier == "low"` (ignorando roteadores `fw3` `mid`/`high`/`ultra`), ignora `ip6tables` completamente, e não persiste as regras em `/usr/lib/ark/fw3-resync.sh` (perdidas em qualquer `firewall reload`).
  2. **BUG P1 `L2-P1-103` (`L236-L248,L388-L400`) — `mq`/`fq_codel` quebrado no tier `low`, ECN nunca desativado e 16–32 forks desperdiçados:**
     - Em `L388-L400`, o ramo `else` (`qdisc_ecn=""` no tier `low`) simplesmente omite a palavra `ecn`, porém em `net/sched/sch_fq_codel.c` (v6.6 L475, v6.12 L484) `q->cparams.ecn = true` é o **default do kernel**! Para desativar ECN é obrigatório passar `noecn`.
     - No tier `low`, `subq_list=""` (`L247`), mas `L395` tenta `tc qdisc replace dev "$iface" root handle 1: mq` antes de `fq_codel`. Em qualquer NIC multi-queue (`netif_is_multiqueue(dev)` verdadeiro, `net/sched/sch_mq.c:L79`), `mq` **sucede** criando filhos default (`fq_codel` com `memory_limit 32Mb`, `limit 10240`, `ecn`), fazendo o `||` pular `L396` e o loop `L397` rodar 0 vezes — ou seja, um roteador de 128 MB RAM fica com **32 MiB/fila** em vez de `2Mb`/`1024`!
     - Nos tiers `mid`/`high`/`ultra`, `L391` executa 16 ou 32 invocações de `tc` para `parent 1:1..1:10` (ou `1:20`) em TODA interface (`eth*`, `lan1..lan4`), inclusive quando `mq` falhou (`-EOPNOTSUPP` em single-queue) ou quando o hardware tem apenas 1–4 filas TX (em vez de consultar `ark_hw_netdev_tx_queues "$iface"`).
  3. **Defeito P1 `L2-P1-106` (`L361-L375`) — Escrita dupla e conflitante de `rps_cpus`:**
     - `L362-L373` grava `rps_cpus` em todas as interfaces usando `ark_hw_compute_rps_target()` **sem checar `ark_is_packet_steering_enabled()`**. Na linha seguinte (`L374`), `ark_sync_packet_steering` chama `ark_hw_apply_rps_all`, que reitera todas as interfaces, recalcula `ark_hw_compute_rps_target()` uma segunda vez e zera `rps_cpus` de volta se o usuário tiver desabilitado packet steering!
  4. **Defeito P1 `L2-P1-106` (`L295-L300`) — Restart síncrono de `uhttpd` durante RPC:**
     - Quando `ark-hardware-tune` é invocado a partir de RPCs do LuCI (`system.sh:L1676,L2120`, `sqm.sh:L537,L2222`), se `uhttpd.main.max_connections` diferir, `/etc/init.d/uhttpd restart` encerra o servidor web no meio da requisição HTTP. Além disso, altera `max_connections` e `tcp_keepalive` sem `saved_*`.
  5. **Defeitos P2 (`L2-P2-104`):**
     - `L106-L110`: força `system.@system[0].cronloglevel='9'` e comita na flash sem `saved_*`; no `package/utils/busybox/files/cron:L31` do OpenWrt (`crond -l "${loglevel:-5}"`), nível `9` suprime até logs de erro do cron.
     - `SC2155` (`local var="$(...)"`) em 8 linhas (`L102,L147,L160,L162,L163,L177,L178,L359`).
     - ZRAM (`L194-L218`): BusyBox OpenWrt habilita `CONFIG_FEATURE_SH_MATH_64=y` e `CONFIG_FEATURE_SWAPON_PRI=y` (verificado em `package/utils/busybox/Config-defaults.in:L1811,L3174`), logo `mem_total_kb * 1024 / 2` e `swapon -p 10` funcionam corretamente.
     - `L112-L140`: supressão de `disable_ipv6=1` em portas físicas/VLAN de PPPoE e reabilitação (`0`) em `dhcp`/`static` é tecnicamente sólida (nota: se a porta física for compartilhada por `wan` PPPoE e outra interface `static` na mesma NIC pai, o último laço vence).
     - `L303-L314`: `netdev_max_backlog`, `min_free_kbytes` (com blindagem QSDK `16384` em `L265-L268`), `dev_weight` (`64` em low/mid, `256` em high/ultra), `netdev_budget` (`300`/`1200`/`1000`), `ark_hw_apply_budget_usecs` (`AL-ARK-013`), `rmem_max`/`wmem_max`/`tcp_rmem`/`tcp_wmem`, `rps_sock_flow_entries=0` existem e são efetivos em v6.6 e v6.12 (`Documentation/admin-guide/sysctl/net.rst:L132,L272,L288`).
     - `L406-L422`: esquece de chamar `ark_promote_cake_mq` (chamado apenas em `98-ark-hardware-tune:L67`), agravando a corrida de `L2-P0-104`.
- **Confronto com upstream:**
  - `net/sched/sch_fq_codel.c` v6.6 (`L468-L476`) e v6.12 (`L475-L484`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.12`): `q->cparams.ecn = true`, `q->memory_limit = 32 << 20`.
  - `net/sched/sch_mq.c` v6.6 (`L67-L81`) e v6.12 (`L67-L95`, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_mq.c?h=v6.12`): retorna `-EOPNOTSUPP` se `!netif_is_multiqueue(dev)` e instancia `default_qdisc` em todas as `dev->num_tx_queues`.
  - `iproute2` `lib/utils_math.c:L90-L123` (`https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils_math.c?h=v6.12.0`): `get_size()` usa `strcasecmp(p, "mb") == 0` -> `1024*1024`, logo `"64Mb"` e `"2Mb"` são aceitos como 64 MiB e 2 MiB (verificado sem falso positivo!).
  - `iptables` man pages (`https://ipset.netfilter.org/iptables.man.html` e `https://ipset.netfilter.org/iptables-extensions.man.html`): `-i` único por regra e `--dport` único no match `udp` (múltiplas portas exigem `-m multiport`).
  - `package/utils/busybox/files/cron:L31` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/cron`) e `package/utils/busybox/Config-defaults.in:L1811,L3174` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`).
- **Sugestão (Nota D — `L2-P0-102` + `L2-P1-103` + `L2-P1-106`):**
  - **Problema 1 (`fw3` iptables inválido):** `L324-L325` e `L348-L349` são rejeitados pelo `iptables`.
  - **Antes (`ark-hardware-tune:L324-L325,L348-L349`):**
    ```sh
    			iptables -t mangle -A PREROUTING ! -i br-lan ! -i lo -j DSCP --set-dscp 0 2>/dev/null || true
    ...
    			iptables -t mangle -A PREROUTING -i br-lan -p udp ! --dport 53 ! --dport 443 -m length --length 0:256 -m dscp --dscp 0 -j DSCP --set-dscp-class cs4 2>/dev/null || true
    ```
  - **Depois:** Criar chain dedicada `ARK_DSCP_PRERO` (aplicada em `iptables` e `ip6tables` e gravada em `/tmp/ark-dscp-fw3.sh` para `fw3-resync.sh`):
    ```sh
    			iptables -t mangle -N ARK_WAN_WASH 2>/dev/null || iptables -t mangle -F ARK_WAN_WASH
    			iptables -t mangle -A ARK_WAN_WASH -i br-+ -j RETURN
    			iptables -t mangle -A ARK_WAN_WASH -i lo -j RETURN
    			iptables -t mangle -A ARK_WAN_WASH -j DSCP --set-dscp 0
    			iptables -t mangle -C PREROUTING -j ARK_WAN_WASH 2>/dev/null || iptables -t mangle -I PREROUTING 1 -j ARK_WAN_WASH
    ...
    			iptables -t mangle -A PREROUTING -i br-+ -p udp -m multiport ! --dports 53,443 -m length --length 0:256 -m dscp --dscp 0 -j DSCP --set-dscp-class cs4 2>/dev/null || true
    ```
  - **Problema 2 (`mq`/`fq_codel` e `noecn`):** `L388-L400` deixa ECN ligado no tier `low`, ignora `2Mb`/`1024` em multi-queue `low`, e forka `tc` 16–32× em vão.
  - **Antes (`ark-hardware-tune:L388-L400`):**
    ```sh
    				if [ -n "$qdisc_ecn" ]; then
    					tc qdisc replace dev "$iface" root handle 1: mq 2>/dev/null || \
    					tc qdisc replace dev "$iface" root fq_codel memory_limit "$qdisc_mem" limit "$qdisc_limit" target 5ms quantum 1514 ecn 2>/dev/null || true
    					for subq in $subq_list; do
    						tc qdisc replace dev "$iface" parent 1:${subq} fq_codel memory_limit "$qdisc_mem" limit "$qdisc_limit" target 5ms quantum 1514 ecn 2>/dev/null || true
    					done
    				else
    					tc qdisc replace dev "$iface" root handle 1: mq 2>/dev/null || \
    					tc qdisc replace dev "$iface" root fq_codel memory_limit "$qdisc_mem" limit "$qdisc_limit" target 5ms quantum 1514 2>/dev/null || true
    					for subq in $subq_list; do
    						tc qdisc replace dev "$iface" parent 1:${subq} fq_codel memory_limit "$qdisc_mem" limit "$qdisc_limit" target 5ms quantum 1514 2>/dev/null || true
    					done
    				fi
    ```
  - **Depois:**
    ```sh
    				local ecn_arg="noecn" tx_q q_i q_hex
    				[ -n "$qdisc_ecn" ] && ecn_arg="ecn"
    				tx_q="$(ark_hw_netdev_tx_queues "$iface")"
    				if [ "$tx_q" -gt 1 ] 2>/dev/null && tc qdisc replace dev "$iface" root handle 1: mq 2>/dev/null; then
    					q_i=1
    					while [ "$q_i" -le "$tx_q" ]; do
    						q_hex="$(printf '%x' "$q_i")"
    						tc qdisc replace dev "$iface" parent "1:${q_hex}" fq_codel memory_limit "$qdisc_mem" limit "$qdisc_limit" target 5ms quantum 1514 "$ecn_arg" 2>/dev/null || true
    						q_i=$((q_i + 1))
    					done
    				else
    					tc qdisc replace dev "$iface" root fq_codel memory_limit "$qdisc_mem" limit "$qdisc_limit" target 5ms quantum 1514 "$ecn_arg" 2>/dev/null || true
    				fi
    ```
  - **Problema 3 (`rps_cpus` duplo em `L362-L374`):** Remover escrita de `rps_cpus` em `L365-L368` (deixar `ark_sync_packet_steering` em `L374` como único escritor de `rps_cpus`, mantendo apenas o zeramento de `rps_flow_cnt` e `ark_hw_apply_iface_latency` no loop).
  - **Impacto:** Corrige DSCP wash/gaming em `fw3`, economiza dezenas de MB de RAM em multi-queue low-spec, honra `noecn`, reduz forks de `tc` e `awk` drasticamente e elimina glitch de `rps_cpus`.

### `ark_hardware_tune_warmup()` (`root/etc/init.d/ark-hardware-tune:L442-L473`) — Nota: B
- **O que faz e papel arquitetural:** Agenda um subshell assíncrono em `nice -n 19` com atraso de 12s (e espera até 100s pelo fim do coldboot QCA `ark_qca_coldboot_busy` — DNR-03) para pré-aquecer 5 caches JSON do dashboard em `/tmp` via `equipe-dashboard-control`, protegido por lock `mkdir /tmp/ark-hardware-warmup.lock`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_LIB_DIR`. Grava e remove `/tmp/ark-hardware-warmup.lock` via `trap`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L482` (`start`, e consequentemente `reload` e `boot`).
- **Auditoria de engenharia:**
  - Lock `mkdir` atômico + `trap` em `EXIT`/`HUP`/`INT`/`TERM` bem estruturado, evita múltiplas corridas simultâneas e respeita `ark_qca_coldboot_busy` no Predator T7.
  - **Defeitos moderados:**
    1. **Disparado em todo `reload` (não só no `boot`):** Como `reload()` chama `start()` (`L486`), e `90-ark-rps-tune:L91` chama `/etc/init.d/ark-hardware-tune reload` em cada evento `net/add` (inclusive criação de `ifb4*` e reconexões PPPoE), `ark_hardware_tune_warmup()` invalida 9 arquivos de cache (`L462`) e re-executa 5 RPCs pesados 12s depois de cada hotplug, mesmo quando o dashboard nem está aberto!
    2. **Lock órfão sob `SIGKILL`:** Se o subshell receber `SIGKILL` durante o `sleep 12`, `/tmp/ark-hardware-warmup.lock` nunca é removido (sem validação de PID nem timeout de stale lock), desabilitando o warmup até o próximo reboot.
- **Confronto com upstream:** Ciclo `boot()` vs `reload()` do `rc.common` no OpenWrt (`https://openwrt.org/docs/techref/initscripts`).
- **Sugestão (Nota B):**
  - **Problema:** Warmup de caches do dashboard dispara em todo hotplug/reload e não recupera de lock órfão após `SIGKILL`.
  - **Antes (`ark-hardware-tune:L442-L449,L482`):**
    ```sh
    ark_hardware_tune_warmup() {
    	mkdir /tmp/ark-hardware-warmup.lock 2>/dev/null || return 0
    	(
    		trap 'rmdir /tmp/ark-hardware-warmup.lock 2>/dev/null' EXIT
    ...
    start() {
    	...
    	ark_hardware_tune_warmup
    }
    ```
  - **Depois:**
    ```sh
    ark_hardware_tune_warmup() {
    	[ -f /tmp/ark-hw-cache.json ] && [ "${ARK_FORCE_WARMUP:-0}" != "1" ] && return 0
    	if ! mkdir /tmp/ark-hardware-warmup.lock 2>/dev/null; then
    		local wp=""
    		read -r wp 2>/dev/null < /tmp/ark-hardware-warmup.lock/pid || true
    		[ -n "$wp" ] && kill -0 "$wp" 2>/dev/null && return 0
    		rm -rf /tmp/ark-hardware-warmup.lock 2>/dev/null || true
    		mkdir /tmp/ark-hardware-warmup.lock 2>/dev/null || return 0
    	fi
    	(
    		printf '%s\n' "$$" > /tmp/ark-hardware-warmup.lock/pid 2>/dev/null || true
    		trap 'rm -rf /tmp/ark-hardware-warmup.lock 2>/dev/null' EXIT
    ```
  - **Impacto:** Reduz picos de CPU e I/O em hotplugs de interface e evita travamento permanente do warmup após `SIGKILL`.

### `start()` (`root/etc/init.d/ark-hardware-tune:L475-L483`) — Nota: C
- **O que faz e papel arquitetural:** Executa `ark_hardware_tune_apply` sob `ark_serialized_job /tmp/ark-hardware-tune`, trata código `75` (coalescência de job concorrente) como sucesso `0`, e dispara `ark_hardware_tune_warmup`.
- **Contrato / forma correta de chamar:** Invocado via `/etc/init.d/ark-hardware-tune start` (ou `boot`/`reload`/`restart`). Requer `/usr/lib/ark/serialized-job.sh`. Exit `0` em sucesso ou coalescência (`75`), ou `rc` do worker em erro.
- **Chamadores reais e ordem:** `ark-hardware-tune:L19` (`boot`), `L486` (`reload`), `98-ark-hardware-tune:L106`, `99-ark-router-theme:L68`, `99-ark-router-wifi:L258`, `system.sh:L1676,L2120`, `ezsetup.sh:L277` (`restart`).
- **Auditoria de engenharia (`L2-P0-104` + `L2-P1-106`):**
  1. **Colisão de worker no lock `/tmp/ark-hardware-tune` (`L2-P0-104`):** `L478` usa exatamente o mesmo prefixo de lock `/tmp/ark-hardware-tune` que `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86,L88`, cujo worker é `_ark_ht_pppoe_ifup` (um subconjunto distinto que chama `ark_promote_cake_mq` mas não aplica sysctls/qdiscs/flowtable). Em `serialized-job.sh:L5-L28`, o coalescing via `.pending` faz o detentor atual re-executar **o próprio worker**, descartando silenciosamente o worker do chamador concorrente!
  2. **Ausência de `stop()` no init script (`L2-P1-106`):** `ezsetup.sh:L279` invoca `/etc/init.d/ark-hardware-tune stop`, que atualmente é no-op herdado de `/etc/rc.common`.
  3. **Caminho fixo `/usr/lib/ark/serialized-job.sh` (`L476`):** Ignora `ARK_LIB_DIR`.
- **Confronto com upstream:** Contrato de `start()`/`stop()` em `/etc/rc.common` (`https://openwrt.org/docs/techref/initscripts`) e implementação real de `root/usr/lib/ark/serialized-job.sh`.
- **Sugestão (Nota C — `L2-P0-104`):**
  - **Problema:** Dois workers incompatíveis (`ark_hardware_tune_apply` vs `_ark_ht_pppoe_ifup`) compartilham o mesmo lock `/tmp/ark-hardware-tune` em `ark_serialized_job`.
  - **Antes (`ark-hardware-tune:L475-L483`):**
    ```sh
    start() {
    	. /usr/lib/ark/serialized-job.sh || return 1
    	local job_rc
    	ark_serialized_job /tmp/ark-hardware-tune ark_hardware_tune_apply
    	job_rc=$?
    	[ "$job_rc" = 75 ] && return 0
    	[ "$job_rc" = 0 ] || return "$job_rc"
    	ark_hardware_tune_warmup
    }
    ```
  - **Depois:**
    ```sh
    _ark_hw_apply_serialized() {
    	. "${ARK_LIB_DIR:-/usr/lib/ark}/serialized-job.sh" || return 1
    	local job_rc
    	ark_serialized_job /tmp/ark-hardware-tune ark_hardware_tune_apply
    	job_rc=$?
    	[ "$job_rc" = 75 ] && return 0
    	return "$job_rc"
    }
    start() {
    	_ark_hw_apply_serialized || return $?
    	ark_hardware_tune_warmup
    }
    ```
    (Combinado com lock dedicado `/tmp/ark-hardware-tune-pppoe` em `98-ark-hardware-tune:L86,L88` e inclusão de `ark_promote_cake_mq` em `ark_hardware_tune_apply`.)
  - **Impacto:** Elimina perda silenciosa de calibração de hardware ou de promoção `cake_mq` em reconexões PPPoE.

### `reload()` (`root/etc/init.d/ark-hardware-tune:L485-L487`) — Nota: B
- **O que faz e papel arquitetural:** Reaplica toda a calibração de hardware delegando diretamente para `start()`.
- **Contrato / forma correta de chamar:** Invocado via `/etc/init.d/ark-hardware-tune reload`. Exit code de `start()`.
- **Chamadores reais e ordem:** `90-ark-rps-tune:L91`, `sqm.sh:L537,L2222`, `system_hardware_leds.sh:L1576`, `wifi.sh:L2540,L2573`, `doctor.sh:L571,L584,L623,L2422`.
- **Auditoria de engenharia:** Delegar para `start()` faz cada `reload()` disparar também `ark_hardware_tune_warmup()` (12s depois + 5 RPCs pesados), o que é indesejável em hotplugs frequentes (ver ficha de `ark_hardware_tune_warmup`).
- **Confronto com upstream:** Convenção `reload()` do OpenWrt `rc.common` (`https://openwrt.org/docs/techref/initscripts`: recarregar configuração/estado sem reexecutar tarefas exclusivas de boot).
- **Sugestão (Nota B):**
  - **Problema:** `reload()` aciona `ark_hardware_tune_warmup()` desnecessariamente.
  - **Antes (`ark-hardware-tune:L485-L487`):**
    ```sh
    reload() {
    	start
    }
    ```
  - **Depois:**
    ```sh
    reload() {
    	_ark_hw_apply_serialized
    }
    ```
  - **Impacto:** Elimina churn de caches e CPU 12s após cada hotplug ou reload de SQM/Wi-Fi.

---

## 3. `root/etc/hotplug.d/iface/98-ark-hardware-tune`

- **Funções encontradas:** 2 | **Funções auditadas:** 2/2 (+ fichas dos 3 blocos top-level `L1-L8`, `L18-L46`, `L73-L107`)
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/hotplug.d/iface/98-ark-hardware-tune`

### Bloco top-level A — Cabeçalho e ambiente (`root/etc/hotplug.d/iface/98-ark-hardware-tune:L1-L8`) — Nota: S
- **O que faz e papel arquitetural:** Inicializa `root_prefix` (`ARK_ROOT`) e exporta `ARK_LIB_DIR` (`/usr/lib/ark` por padrão) para uso pelas funções do hotplug e bibliotecas carregadas.
- **Contrato / forma correta de chamar:** Executado pelo `netifd`/`procd` hotplug `iface` com `ACTION`, `INTERFACE` e `DEVICE` no ambiente.
- **Chamadores reais e ordem:** `/sbin/hotplug-call iface` (prioridade `98`, executa após `11-sqm` e `20-firewall` do OpenWrt stock).
- **Auditoria de engenharia:** POSIX puro, bom suporte a `ARK_ROOT`/`ARK_LIB_DIR`.
- **Confronto com upstream:** Contrato do `/etc/hotplug.d/iface/` documentado em `https://openwrt.org/docs/guide-user/base-system/hotplug`.
- **Sugestão:** Nenhuma (Nota S).

### `_ark_ht_can_run_ip()` (`root/etc/hotplug.d/iface/98-ark-hardware-tune:L9-L16`) — Nota: S
- **O que faz e papel arquitetural:** Predicado de segurança de sandbox: autoriza executar `ip`/`tc` apenas fora de `ARK_ROOT` ou quando o binário `ip` está dentro do diretório de sandbox (`${ARK_ROOT}*`, `/tmp/*`, `/var/folders/*`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `root_prefix`. Exit `0` = permitido, `1` = bloqueado.
- **Chamadores reais e ordem:** `root/etc/hotplug.d/iface/98-ark-hardware-tune:L36` (bloco `ifdown`).
- **Auditoria de engenharia:** POSIX limpo, idêntico à guarda de `ark_hw_apply_gso_gro_caps`.
- **Confronto com upstream:** Convenção POSIX `command -v`.
- **Sugestão:** Nenhuma (Nota S).

### Bloco top-level B — Limpeza de `ifb4pppoe-*` em `ACTION=ifdown` (`root/etc/hotplug.d/iface/98-ark-hardware-tune:L18-L46`) — Nota: B
- **O que faz e papel arquitetural:** Quando uma interface PPPoE cai (`ACTION=ifdown`) e o netdev `pppoe-<iface>` já desapareceu do sysfs, remove o dispositivo órfão `ifb4pppoe-<iface>` (`tc qdisc del`, `ip link set down`, `ip link del`) para impedir que o próximo `ifup` herde um IFB stale.
- **Contrato / forma correta de chamar:** Invocado automaticamente quando `ACTION=ifdown`; encerra com `exit 0` (`L43`) ou sai se `ACTION != ifup` (`L46`).
- **Chamadores reais e ordem:** `/sbin/hotplug-call iface` em `ifdown` de `wan`/`wan2`.
- **Auditoria de engenharia (`L2-P2-105`):**
  - Lógica de limpeza de `ifb4pppoe-*` órfão é muito boa e evita IFBs zumbis após quedas de PPPoE.
  - **Defeito menor:** `L28` chama `uci -q get "network.${INTERFACE}.proto"` diretamente **sem** `${root_prefix:+-c "$root_prefix/etc/config"}` (apesar de `L5` definir `root_prefix="${ARK_ROOT:-}"` e `L35` usá-lo!), quebrando hermeticidade em testes com `ARK_ROOT` quando `DEVICE` não traz prefixo `pppoe-`.
  - Também: `L37-L39` assume que se `_ark_ht_can_run_ip` retornou `0`, `tc` também está seguro no sandbox (sem checar `command -v tc`).
- **Confronto com upstream:** Ciclo de vida `ifb4<dev>` do `sqm-scripts` (`https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh`) e hotplug `iface` `ifdown` do OpenWrt (`https://openwrt.org/docs/guide-user/base-system/hotplug`).
- **Sugestão (Nota B — `L2-P2-105`):**
  - **Problema:** `uci` em `L28` ignora `ARK_ROOT`.
  - **Antes (`98-ark-hardware-tune:L28`):**
    ```sh
    			if [ "$(uci -q get "network.${INTERFACE}.proto" 2>/dev/null || echo '')" = "pppoe" ]; then
    ```
  - **Depois:**
    ```sh
    			if [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get "network.${INTERFACE}.proto" 2>/dev/null || echo '')" = "pppoe" ]; then
    ```
  - **Impacto:** Hermeticidade de testes `ARK_ROOT` no fluxo `ifdown`.

### `_ark_ht_pppoe_ifup()` (`root/etc/hotplug.d/iface/98-ark-hardware-tune:L48-L71`) — Nota: B
- **O que faz e papel arquitetural:** Worker executado no `ifup` de interfaces PPPoE: aplica perfil de latência em `pppoe-*` e `ifb4pppoe-*`, reaplica RPS/XPS/rxhash via `ark_hw_apply_rps_all`, e se houver SQM ativo na interface, reaplica filtros de Voice Tin ingress, promoção `cake_mq` e portas gaming/BQL.
- **Contrato / forma correta de chamar:** `$1` = `lib_dir`, `$2` = `ppp_dev`, `$3` = `ifb_dev`, `$4` = `INTERFACE`, `$5` = `root_prefix`. Deve rodar sob `ark_serialized_job`. Faz `source` de `hw-tune.sh` e (se SQM ativo) `modules/sqm.sh`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86,L88,L92,L94`.
- **Auditoria de engenharia (`L2-P2-105` + `L2-P1-105`):**
  1. `L56-L58`: chama `uci -q show sqm` e `uci -q get` diretamente em vez de `_ark_hw_uci` (já carregada na `L50`!), ignorando `ARK_ROOT`.
  2. Não verifica `equipe_dashboard.hardware_tune.enabled` (se o usuário desabilitou Hardware Tune, ainda reaplica latência/RPS/XPS em `pppoe-*`).
  3. Não executa `ark_sync_hybrid_flow_offload` nem `ark_sync_priority_devices_nft` após reconexão PPPoE (embora o parent físico não mude de `ifindex`, um novo `ifup` que colida no lock `/tmp/ark-hardware-tune` pode suprimir `ark_hardware_tune_apply` — ver `L2-P0-104`).
- **Confronto com upstream:** Hotplug `iface` `ifup` OpenWrt (`https://openwrt.org/docs/guide-user/base-system/hotplug`) e interação com `sqm-scripts` (`11-sqm` roda antes de `98-ark-hardware-tune`, garantindo que `ifb4pppoe-*` já exista quando `98` executa).
- **Sugestão (Nota B — `L2-P2-105`):**
  - **Problema:** `uci` em `L56-L58` ignora `ARK_ROOT` mesmo após carregar `_ark_hw_uci`.
  - **Antes (`98-ark-hardware-tune:L56-L58`):**
    ```sh
    	for _s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
    		[ "$(uci -q get "sqm.${_s}.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
    		_sq_if="$(uci -q get "sqm.${_s}.interface" 2>/dev/null || true)"
    ```
  - **Depois:**
    ```sh
    	for _s in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
    		[ "$(_ark_hw_uci get "sqm.${_s}.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
    		_sq_if="$(_ark_hw_uci get "sqm.${_s}.interface" 2>/dev/null || true)"
    ```
  - **Impacto:** Testes determinísticos sob `ARK_ROOT` e consistência com `hw-tune.sh`.

### Bloco top-level C — Roteamento de `ifup` (PPPoE vs exclusões vs `ark-hardware-tune start`) (`root/etc/hotplug.d/iface/98-ark-hardware-tune:L73-L107`) — Nota: D
- **O que faz e papel arquitetural:** Despacha `ifup` de PPPoE para `_ark_ht_pppoe_ifup` via `ark_serialized_job`, ignora interfaces virtuais/túneis/IPv6/guest/iot/Wi-Fi (`L99`), e para demais interfaces físicas/WAN dispara `/etc/init.d/ark-hardware-tune start &`.
- **Contrato / forma correta de chamar:** Continuação do hotplug quando `ACTION=ifup`; respeita `ARK_HOTPLUG_SYNC=1` para execução síncrona em testes. Exit `0`.
- **Chamadores reais e ordem:** `/sbin/hotplug-call iface` em `ifup`.
- **Auditoria de engenharia (`L2-P0-104` + `L2-P2-105`):**
  1. **BUG P0 `L2-P0-104` (`L86,L88`):** Chama `ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune" _ark_ht_pppoe_ifup ...`, **compartilhando o mesmo arquivo de lock `/tmp/ark-hardware-tune`** com `/etc/init.d/ark-hardware-tune:L478` (`ark_serialized_job /tmp/ark-hardware-tune ark_hardware_tune_apply`). Na reconexão PPPoE, `90-ark-rps-tune:L91` (`net/add` de `pppoe-wan` e `ifb4pppoe-wan`) agenda `/etc/init.d/ark-hardware-tune reload` ao mesmo tempo em que `98-ark-hardware-tune:L88` roda `_ark_ht_pppoe_ifup`. Como `serialized-job.sh` só sinaliza `.pending` sem guardar qual worker pediu a reexecução, o perdedor da corrida tem seu worker **silenciosamente descartado** (ou perde `ark_hardware_tune_apply` completo, ou perde `ark_promote_cake_mq` de `_ark_ht_pppoe_ifup`)!
  2. **Inconsistência em `L75-L80` (`L2-P2-105`):** Diferente do ramo `ifdown` (`L28-L30`), não há fallback verificando `uci get network.${INTERFACE}.proto = pppoe` caso `$DEVICE` venha vazio no evento `ifup`; se `$INTERFACE=wan` e `$DEVICE=""`, o `case` cai em `L106` (`ark-hardware-tune start &`) sem rodar `ark_promote_cake_mq`.
  3. **Exclusão correta em `L99`:** Evita storms em `loopback`, `wan6*`, `xlatd*`, `*_4`, `464-*`, `wg*`, `zt*`, `tun*`, `tap*`, `guest*`, `iot*`, Wi-Fi.
- **Confronto com upstream:** Semântica de `serialized-job.sh` do projeto e contrato de eventos `ifup` (`INTERFACE`/`DEVICE`) em `https://openwrt.org/docs/guide-user/base-system/hotplug`.
- **Sugestão (Nota D — `L2-P0-104` + `L2-P2-105`):**
  - **Problema:** Colisão de lock entre workers heterogêneos em `/tmp/ark-hardware-tune` e ausência de fallback `proto=pppoe` em `ifup`.
  - **Antes (`98-ark-hardware-tune:L86-L88`):**
    ```sh
    			if [ "${ARK_HOTPLUG_SYNC:-0}" = "1" ]; then
    				ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix" >/dev/null 2>&1 || true
    			else
    				ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix" >/dev/null 2>&1 &
    			fi
    ```
  - **Depois:**
    ```sh
    			if [ "${ARK_HOTPLUG_SYNC:-0}" = "1" ]; then
    				ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune-pppoe" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix" >/dev/null 2>&1 || true
    			else
    				ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune-pppoe" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix" >/dev/null 2>&1 &
    			fi
    ```
    (E adicionar fallback `uci get network.${INTERFACE}.proto = pppoe` antes de `L75` quando `$DEVICE` vier vazio.)
  - **Impacto:** Elimina descarte silencioso de workers concorrentes durante reconexões PPPoE.

---

## 4. `root/etc/hotplug.d/net/90-ark-rps-tune`

- **Funções encontradas:** 0 | **Funções auditadas:** 0/0 (script hotplug sem funções — ficha do script inteiro + 6 blocos lógicos)
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/hotplug.d/net/90-ark-rps-tune`

### Ficha geral do script (`root/etc/hotplug.d/net/90-ark-rps-tune:L1-L94`) — Nota: C
- **O que faz e papel arquitetural:** Responde a eventos `net` (`ACTION=add|bind`) de criação/vinculação de netdevs no kernel, desativando runtime PM / Wi-Fi power_save, suprimindo IPv6 link-local em portas físicas PPPoE, aplicando perfil de latência e RPS/XPS/rxhash unificados via `hw-tune.sh`, e disparando `ark_hw_apply_wifi_aql` (para Wi-Fi) ou `/etc/init.d/ark-hardware-tune reload` (para interfaces cabeadas/PPPoE/IFB).
- **Contrato / forma correta de chamar:** Invocado por `/sbin/hotplug-call net` com `ACTION` e `INTERFACE` no ambiente. Lê `ARK_ROOT`, `ARK_LIB_DIR`; faz `source` de `common.sh` e `hw-tune.sh`. Exit `0`.
- **Chamadores reais e ordem:** Kernel uevent -> `procd` hotplug `net` (prioridade `90`, após `00-sysctl` do `base-files` e após `20-smp-packet-steering` em OpenWrt 22.03/23.05).
- **Auditoria de engenharia (`L2-P1-105`):**
  1. **Nunca verifica `equipe_dashboard.hardware_tune.enabled`:** Mesmo com o usuário desabilitando explicitamente Hardware Tune (`equipe_dashboard.hardware_tune.enabled='0'`), este hotplug aplica todas as mutações (PM, `iw power_save`, `disable_ipv6`, GRO/GSO/NAPI, `ethtool -K`, RPS, XPS, `rxhash` e Wi-Fi AQL) em todo evento `net/add|bind`!
  2. **Tempestade de reloads em `L90-L92`:** Qualquer criação de `ifb*`, `pppoe*`, `lan*`, `wan*`, `eth*` dispara `( sleep 1; /etc/init.d/ark-hardware-tune reload ) &` sem debounce, causando reloads completos (+ `warmup` 12s depois) quando o SQM cria `ifb4*` e colidindo com `98-ark-hardware-tune` no lock `/tmp/ark-hardware-tune` (`L2-P0-104`).
- **Confronto com upstream:** OpenWrt hotplug `net` (`https://openwrt.org/docs/guide-user/base-system/hotplug`) e `package/base-files/files/etc/hotplug.d/net/00-sysctl` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/hotplug.d/net/00-sysctl`).
- **Sugestão (Nota C — `L2-P1-105`):**
  - **Problema:** Ignora `equipe_dashboard.hardware_tune.enabled='0'` e dispara `/etc/init.d/ark-hardware-tune reload` até para criação de `ifb*`/`pppoe*` (já tratados por `sqm.sh` e `98-ark-hardware-tune`).
  - **Antes (`90-ark-rps-tune:L9-L13,L90-L92`):**
    ```sh
    root_prefix="${ARK_ROOT:-}"
    lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
    [ -f "${lib_dir}/common.sh" ] && . "${lib_dir}/common.sh"
    [ -f "${lib_dir}/hw-tune.sh" ] && . "${lib_dir}/hw-tune.sh"
    ...
    		pppoe*|ifb*|lan*|wan*|eth*|en*|igb*|igc*|ixgbe*|sfp*)
    			[ -x /etc/init.d/ark-hardware-tune ] && ( sleep 1; /etc/init.d/ark-hardware-tune reload ) </dev/null >/dev/null 2>&1 &
    			;;
    ```
  - **Depois:**
    ```sh
    root_prefix="${ARK_ROOT:-}"
    lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
    [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get equipe_dashboard.hardware_tune.enabled 2>/dev/null || echo 1)" = "1" ] || exit 0
    [ -f "${lib_dir}/common.sh" ] && . "${lib_dir}/common.sh"
    [ -f "${lib_dir}/hw-tune.sh" ] && . "${lib_dir}/hw-tune.sh"
    ...
    		lan*|wan*|eth*|en*|igb*|igc*|ixgbe*|sfp*)
    			[ -x /etc/init.d/ark-hardware-tune ] && ( sleep 1; /etc/init.d/ark-hardware-tune reload ) </dev/null >/dev/null 2>&1 &
    			;;
    ```
    (Para `pppoe*` e `ifb*`, RPS/XPS/latência já foram aplicados inline nas linhas `L55-L79`, e `98-ark-hardware-tune` / `sqm.sh` cuidam dos ganchos SQM sem acionar reload completo.)
  - **Impacto:** Respeita opt-out de Hardware Tune e elimina tempestade de reloads na criação de `ifb4*` e reconexão PPPoE.

### Bloco 1 — Filtro de evento/interface e carga de libs (`root/etc/hotplug.d/net/90-ark-rps-tune:L1-L18`) — Nota: A
- **O que faz e papel arquitetural:** Aceita somente `ACTION=add|bind`, exige `INTERFACE` não-vazio, exclui `lo|br-*|veth*|mld-wifi*|soc[0-9]*`, carrega `common.sh`/`hw-tune.sh` e detecta QCA Wi-Fi / QSDK ECM.
- **Contrato / forma correta de chamar:** Entrada do hotplug `net`.
- **Chamadores reais e ordem:** `/sbin/hotplug-call net`.
- **Auditoria de engenharia:** Exclusão de `mld-wifi*` e `soc[0-9]*` (dispositivos internos QSDK Wi-Fi 7) protege o coldboot do Predator T7. Falta apenas checar `equipe_dashboard.hardware_tune.enabled` aqui (`L2-P1-105`).
- **Confronto com upstream:** Variáveis `ACTION` e `INTERFACE` fornecidas pelo hotplug `net` (`https://openwrt.org/docs/guide-user/base-system/hotplug`).
- **Sugestão (Nota A — `L2-P1-105`):**
  - **Problema:** Bloco de entrada não verifica `equipe_dashboard.hardware_tune.enabled`.
  - **Antes (`90-ark-rps-tune:L9-L11`):**
    ```sh
    root_prefix="${ARK_ROOT:-}"
    lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
    [ -f "${lib_dir}/common.sh" ] && . "${lib_dir}/common.sh"
    ```
  - **Depois:**
    ```sh
    root_prefix="${ARK_ROOT:-}"
    lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
    [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get equipe_dashboard.hardware_tune.enabled 2>/dev/null || echo 1)" = "1" ] || exit 0
    [ -f "${lib_dir}/common.sh" ] && . "${lib_dir}/common.sh"
    ```
  - **Impacto:** Honra opt-out global do usuário em eventos hotplug `net`.

### Bloco 2 — Desativação de Power Management / Wi-Fi `power_save` (`root/etc/hotplug.d/net/90-ark-rps-tune:L19-L30`) — Nota: A
- **O que faz e papel arquitetural:** Se `equipe_dashboard.tuning.power_save != 1`, grava `on` em `/sys/class/net/${INTERFACE}/device/power/control` (exceto QSDK ECM) e executa `iw dev "$INTERFACE" set power_save off` em interfaces Wi-Fi (exceto QCA Wi-Fi — blindagem DNR-03).
- **Contrato / forma correta de chamar:** Continuação do script; lê `root_prefix`, `_is_qsdk_ecm`, `_is_qca_wifi`.
- **Chamadores reais e ordem:** Inline em `90-ark-rps-tune`.
- **Auditoria de engenharia:** Respeita `ARK_ROOT` no `uci` (`L19`) e blindagens QSDK/QCA. Pequeno detalhe: `L26` executa `iw` mesmo se `ARK_ROOT` estiver definido (em testes em host Linux com `iw`, poderia tentar atingir interface real de mesmo nome).
- **Confronto com upstream:** Sysfs `device/power/control` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/pci/pcie/aspm.c?h=v6.12`) e `iw dev <if> set power_save off` (`https://openwrt.org/docs/guide-user/network/wifi/basic`).
- **Sugestão (Nota A):**
  - **Problema:** `iw` é invocado mesmo sob `ARK_ROOT`.
  - **Antes (`90-ark-rps-tune:L26`):**
    ```sh
    				command -v iw >/dev/null 2>&1 && iw dev "$INTERFACE" set power_save off >/dev/null 2>&1 || true
    ```
  - **Depois:**
    ```sh
    				[ -z "$root_prefix" ] && command -v iw >/dev/null 2>&1 && iw dev "$INTERFACE" set power_save off >/dev/null 2>&1 || true
    ```
  - **Impacto:** Hermeticidade de testes em sandbox `ARK_ROOT`.

### Bloco 3 — Supressão de IPv6 link-local em pais físicos/VLAN de PPPoE (`root/etc/hotplug.d/net/90-ark-rps-tune:L32-L41`) — Nota: S
- **O que faz e papel arquitetural:** Mesmo em roteadores 1-core (antes do `exit 0` na `L44`), seta `disable_ipv6=1` nos dispositivos físicos e VLANs que sustentam WANs `proto='pppoe'`, impedindo vazamento de `fe80::` / MLD / RS fora do túnel PPPoE.
- **Contrato / forma correta de chamar:** Requer `_ark_hw_uci` e `ark_hw_resolve_phys_dev` de `hw-tune.sh`.
- **Chamadores reais e ordem:** Inline em `90-ark-rps-tune`.
- **Auditoria de engenharia:** Posicionamento antes do `exit 0` de 1-core (`L44`) é excelente; respeita `ARK_ROOT`.
- **Confronto com upstream:** `Documentation/networking/ip-sysctl.rst` (`net/ipv6/conf/<dev>/disable_ipv6`, v6.6/v6.12).
- **Sugestão:** Nenhuma (Nota S).

### Bloco 4 — Cálculo de topologia CPU/Wi-Fi/WAN e aplicação em todas as WANs físicas (`root/etc/hotplug.d/net/90-ark-rps-tune:L43-L67`) — Nota: A
- **O que faz e papel arquitetural:** Em sistemas `> 1` core, computa `ark_hw_latency_profile`, `wifi_active`, `wan_phys_list`, `rps_target` da interface do evento, e reaplica latência + `rps_cpus` + `rps_flow_cnt=0` em todos os dispositivos de `wan_phys_list`.
- **Contrato / forma correta de chamar:** Inline em `90-ark-rps-tune`.
- **Chamadores reais e ordem:** Inline em `90-ark-rps-tune`.
- **Auditoria de engenharia:** Garante consistência quando interfaces WAN sobem fora de ordem. Observação: se o evento for para um `wdev` já contido em `wan_phys_list`, `L58-L66` e `L69-L76` aplicam latência e `rps_cpus` duas vezes na mesma interface (redundante, mas idempotente).
- **Confronto com upstream:** `Documentation/networking/scaling.rst:L216,L381` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`).
- **Sugestão (Nota A):**
  - **Problema:** Reaplica latência e `rps_cpus` duas vezes quando `$INTERFACE` já consta em `$wan_phys_list`.
  - **Antes (`90-ark-rps-tune:L56-L58`):**
    ```sh
    for wdev in $wan_phys_list; do
    	[ -d "${root_prefix}/sys/class/net/${wdev}" ] || continue
    	ark_hw_apply_iface_latency "$wdev"
    ```
  - **Depois:**
    ```sh
    for wdev in $wan_phys_list; do
    	[ "$wdev" = "$INTERFACE" ] && continue
    	[ -d "${root_prefix}/sys/class/net/${wdev}" ] || continue
    	ark_hw_apply_iface_latency "$wdev"
    ```
  - **Impacto:** Evita forks duplicados de `ethtool`/`ip link` em eventos da interface WAN.

### Bloco 5 — Aplicação na interface do evento + XPS + `rxhash` PPPoE (`root/etc/hotplug.d/net/90-ark-rps-tune:L69-L79`) — Nota: A
- **O que faz e papel arquitetural:** Aplica `ark_hw_apply_iface_latency "$INTERFACE"`, escreve `rps_cpus` e `rps_flow_cnt=0` em todas as filas RX da interface, e dispara `ark_hw_apply_xps_all` e `ark_hw_sync_pppoe_parent_rxhash`.
- **Contrato / forma correta de chamar:** Inline em `90-ark-rps-tune`.
- **Chamadores reais e ordem:** Inline em `90-ark-rps-tune`.
- **Auditoria de engenharia:** POSIX limpo, respeita `ARK_ROOT`. Chama `ark_hw_apply_xps_all` sobre todas as interfaces do sistema a cada evento `net/add` (gerando vários forks `awk` via `ark_hw_cpu_bitmask` durante o boot quando 10+ interfaces são criadas em sequência).
- **Confronto com upstream:** `Documentation/networking/scaling.rst:L216,L531` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`) e `net/core/dev.c:L4636` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`).
- **Sugestão (Nota A):**
  - **Problema:** Reaplica XPS em todas as interfaces do sistema a cada evento `net/add`.
  - **Antes (`90-ark-rps-tune:L78`):**
    ```sh
    command -v ark_hw_apply_xps_all >/dev/null 2>&1 && ark_hw_apply_xps_all
    ```
  - **Depois:**
    ```sh
    command -v ark_hw_apply_xps_all >/dev/null 2>&1 && ark_hw_apply_xps_all "$cores" "" "$INTERFACE"
    ```
    (Aceitando filtro opcional de interface em `ark_hw_apply_xps_all` no caminho hotplug.)
  - **Impacto:** Reduz tempestade de forks no boot quando múltiplos netdevs são registrados.

### Bloco 6 — Gatilhos assíncronos pós-hotplug (`Wi-Fi AQL` e `ark-hardware-tune reload`) (`root/etc/hotplug.d/net/90-ark-rps-tune:L81-L94`) — Nota: C
- **O que faz e papel arquitetural:** Em sistemas live (`-z "$root_prefix"`), agenda após `sleep 1` em background: para Wi-Fi (fora QCA), `ark_hw_apply_wifi_aql`; para `pppoe*|ifb*|lan*|wan*|eth*|en*|igb*|igc*|ixgbe*|sfp*`, `/etc/init.d/ark-hardware-tune reload`.
- **Contrato / forma correta de chamar:** Inline em `90-ark-rps-tune`.
- **Chamadores reais e ordem:** Inline em `90-ark-rps-tune`.
- **Auditoria de engenharia (`L2-P1-105` + `L2-P0-104`):**
  - Para Wi-Fi (`L83-L88`): excelente decisão de rodar apenas `ark_hw_apply_wifi_aql` em vez de reload completo (evitando hotplug storm e respeitando QCA DNR-03).
  - Para `pppoe*|ifb*` (`L90-L92`): **causa hotplug storm e colisão de lock!** Quando o SQM inicia, cria `ifb4pppoe-wan` -> dispara `net/add` -> `L91` agenda `ark-hardware-tune reload` (1s depois) -> dispara `ark_hardware_tune_apply` + `warmup` (12s depois) e compete pelo lock `/tmp/ark-hardware-tune` com `98-ark-hardware-tune` (`L2-P0-104`).
- **Confronto com upstream:** OpenWrt hotplug `net` (`https://openwrt.org/docs/guide-user/base-system/hotplug`).
- **Sugestão (Nota C — `L2-P1-105`):**
  - **Problema:** `pppoe*` e `ifb*` disparam `ark-hardware-tune reload` completo e colidem no lock com `98-ark-hardware-tune`.
  - **Antes (`90-ark-rps-tune:L90-L92`):**
    ```sh
    		pppoe*|ifb*|lan*|wan*|eth*|en*|igb*|igc*|ixgbe*|sfp*)
    			[ -x /etc/init.d/ark-hardware-tune ] && ( sleep 1; /etc/init.d/ark-hardware-tune reload ) </dev/null >/dev/null 2>&1 &
    			;;
    ```
  - **Depois:**
    ```sh
    		lan*|wan*|eth*|en*|igb*|igc*|ixgbe*|sfp*)
    			[ -x /etc/init.d/ark-hardware-tune ] && ( sleep 1; /etc/init.d/ark-hardware-tune reload ) </dev/null >/dev/null 2>&1 &
    			;;
    ```
  - **Impacto:** Elimina storm de reloads em subida de SQM (`ifb4*`) e reconexão PPPoE.

---

## 5. `root/etc/sysctl.d/99-ark-conntrack.conf`

- **Funções encontradas:** 0 | **Funções auditadas:** 0/0 (arquivo `sysctl.d` — ficha geral + auditoria de cada uma das 6 chaves)
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/sysctl.d/99-ark-conntrack.conf`

### Ficha geral do arquivo (`root/etc/sysctl.d/99-ark-conntrack.conf:L1-L9`) — Nota: C
- **O que faz e papel arquitetural:** Define parâmetros persistentes de Netfilter Conntrack aplicados no boot pelo `/etc/init.d/sysctl` (`START=11`, antes de `firewall` `START=19` e `ark-hardware-tune` `START=98`), sobrepondo o stock `/etc/sysctl.d/11-nf-conntrack.conf` do OpenWrt por ordem lexicográfica (`99` > `11`).
- **Contrato / forma correta de chamar:** Lido por `/etc/init.d/sysctl` (`for CONF in /etc/sysctl.d/*.conf /etc/sysctl.conf; do sysctl -e -p "$CONF"; done`) e por `system_hardware_leds.sh:L1526`. **Atenção:** `root/usr/lib/ark/modules/system.sh:L1466,L1471,L1583,L1589` **sobrescreve ou deleta** este arquivo inteiro em runtime!
- **Chamadores reais e ordem:** OpenWrt `/etc/init.d/sysctl` (`START=11`), `root/usr/lib/ark/modules/system_hardware_leds.sh:L1526`, `root/usr/lib/ark/modules/system.sh:L1466,L1471,L1583,L1589`.
- **Auditoria de engenharia (`L2-P1-107` + `L2-P0-103`):**
  1. **Comentário falso na `L3`:** `# O limite maximo (nf_conntrack_max) e dimensionado dinamicamente pelo ark-hardware-tune por RAM tier` — **INVERÍDICO!** `root/etc/init.d/ark-hardware-tune` nunca define `net.netfilter.nf_conntrack_max` (verificado com `rg -n nf_conntrack_max root/`). Quem define `nf_conntrack_max` é o kernel/OpenWrt por padrão, ou `system_hardware_leds.sh:L1454` (`99-ark-hardware-tune.conf`) / `system.sh:L1451` (`99-ark-conntrack-max.conf`) somente quando acionados pela UI.
  2. **Conflito P0 com `ark-hardware-tune:L90` (`L2-P0-103`):** `L9` define `nf_conntrack_udp_timeout_stream=120` (reduzindo o default `180` do OpenWrt `11-nf-conntrack.conf:L8`), enquanto `ark-hardware-tune:L90` define `nf_flowtable_udp_timeout=180` — causando `timeout = 120 - 180 -> 0` em `flow_offload_fixup_ct()`!
  3. **Sobrescrita/deleção sem `nf_conntrack_acct=1` por `system.sh`:** Quando o usuário salva capacidade de rede ou alterna reciclagem de conntrack (`system.sh:L1466,L1471,L1583,L1589`), `system.sh` reescreve `99-ark-conntrack.conf` **sem** `net.netfilter.nf_conntrack_acct=1` (ou apaga o arquivo). No OpenWrt stock isso é mascarado porque `11-nf-conntrack.conf` já inclui `nf_conntrack_acct=1`, mas em builds/QSDK sem `11-nf-conntrack.conf` desliga o accounting na fase pré-`ark-hardware-tune`.
  4. **Permissões no Git:** `100644` (verificado via `git ls-files -s` — correto).
- **Confronto com upstream:**
  - OpenWrt stock `package/kernel/linux/files/sysctl-nf-conntrack.conf` (`openwrt-24.10`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf`): `nf_conntrack_acct=1`, `nf_conntrack_checksum=0`, `nf_conntrack_tcp_timeout_established=7440`, `nf_conntrack_udp_timeout=60`, `nf_conntrack_udp_timeout_stream=180`.
  - OpenWrt `package/base-files/files/etc/init.d/sysctl` (`openwrt-24.10`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysctl`): `START=11`, aplica `/etc/sysctl.d/*.conf` em ordem alfabética com `sysctl -e -p`.
  - Linux `Documentation/networking/nf_conntrack-sysctl.rst` (v6.6 e v6.12, `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12`).

### Auditoria diretiva por diretiva (`99-ark-conntrack.conf:L4-L9`)

| Linha | Diretiva | Default Linux v6.6/v6.12 | Default OpenWrt `11-nf-conntrack.conf` | Avaliação técnica & Nota |
|---|---|---|---|---|
| `L4` | `net.netfilter.nf_conntrack_acct=1` | `0` (`nf_conntrack-sysctl.rst:L10`) | `1` (`L4`) | **Nota S.** Existe e é efetiva em v6.6/v6.12 (`nf_conntrack_standalone.c:L661`). Obrigatória para `ct bytes`/`ct avgpkt` em `15-ark-dscp-priority.nft` e `ark_hybrid_ft` (garante accounting já na criação de fluxos antes das regras nft). |
| `L5` | `net.netfilter.nf_conntrack_tcp_timeout_established=7440` | `432000` (5 dias, `L136`) | `7440` (`L6`) | **Nota S.** Alinhada à RFC 5382 REQ-5 (`>= 2h04m` = 7440s) e idêntica ao OpenWrt stock; evita esgotamento da tabela sob CGNAT mantendo sessões SSH/APNs/FCM intactas. |
| `L6` | `net.netfilter.nf_conntrack_tcp_timeout_time_wait=30` | `120` (`L154`) | `120` (kernel) | **Nota A.** Existe (`nf_conntrack_standalone.c:L734`). 30s reduz ocupação de slots sob alta taxa de conexões curtas; seguro para NAT doméstico (abaixo de 2×MSL=120s da RFC 793, mas aceito em roteadores NAT modernos; `nf_conntrack_tcp_timeout_fin_wait` permanece 120s). |
| `L7` | `net.netfilter.nf_conntrack_tcp_timeout_close_wait=15` | `60` (`L133`) | `60` (kernel) | **Nota B.** Existe (`nf_conntrack_standalone.c:L722`). 15s é agressivo para aplicações TCP half-closed (um lado enviou FIN mas o outro ainda transmite dados por > 15s, ex.: HTTP/1.0 ou scripts `nc`/SSH pipelined); note-se também inconsistência interna com `system.sh:L1466,L1583`, que grava `30` ao reescrever o mesmo arquivo. Recomenda-se `30` ou `60`. |
| `L8` | `net.netfilter.nf_conntrack_udp_timeout=30` | `30` (`L195`) | `60` (`L7`) | **Nota A.** Existe (`nf_conntrack_standalone.c:L796`). Igual ao default do kernel Linux (30s para UDP unreplied), porém reduz o default do OpenWrt (60s). Seguro para DNS/QUIC/STUN. |
| `L9` | `net.netfilter.nf_conntrack_udp_timeout_stream=120` | `120` (`L198`) | `180` (`L8`) | **Nota C (`L2-P0-103`, `L2-P1-107`).** Existe (`nf_conntrack_standalone.c:L802`). Igual ao piso estrito RFC 4787 REQ-5 (120s), mas **inferior** ao OpenWrt stock (180s) e **inferior** a `nf_flowtable_udp_timeout=180` (`ark-hardware-tune:L90`), disparando o bug de `timeout = 120 - 180 -> 0` em `flow_offload_fixup_ct()`. Recomenda-se restaurar para `180` (com `nf_flowtable_udp_timeout=30`). |

- **Sugestão para `99-ark-conntrack.conf` (`L2-P1-107` + `L2-P0-103`):**
  - **Antes (`99-ark-conntrack.conf:L3-L9`):**
    ```ini
    # O limite maximo (nf_conntrack_max) e dimensionado dinamicamente pelo ark-hardware-tune por RAM tier
    net.netfilter.nf_conntrack_acct=1
    net.netfilter.nf_conntrack_tcp_timeout_established=7440
    net.netfilter.nf_conntrack_tcp_timeout_time_wait=30
    net.netfilter.nf_conntrack_tcp_timeout_close_wait=15
    net.netfilter.nf_conntrack_udp_timeout=30
    net.netfilter.nf_conntrack_udp_timeout_stream=120
    ```
  - **Depois:**
    ```ini
    # O limite maximo (nf_conntrack_max) segue o default do kernel ou 99-ark-conntrack-max.conf / 99-ark-hardware-tune.conf
    net.netfilter.nf_conntrack_acct=1
    net.netfilter.nf_conntrack_tcp_timeout_established=7440
    net.netfilter.nf_conntrack_tcp_timeout_time_wait=30
    net.netfilter.nf_conntrack_tcp_timeout_close_wait=30
    net.netfilter.nf_conntrack_udp_timeout=30
    net.netfilter.nf_conntrack_udp_timeout_stream=180
    ```
  - **Impacto:** Alinha `close_wait` com `system.sh`, devolve margem de 60s acima do piso RFC 4787 (igual ao OpenWrt stock), elimina o comentário incorreto sobre `nf_conntrack_max` e (junto com `nf_flowtable_udp_timeout=30`) elimina o bug P0 de expiração instantânea no teardown do flowtable.

---

## Achados da Parte 1

| ID | Sev | Arquivo:linhas | Resumo | Referência |
|---|---|---|---|---|
| `L2-P0-101` | **P0** | `root/usr/lib/ark/hw-tune.sh:L1735` (e `fw3` `L1546-L1547`) | `ark_sync_hybrid_flow_offload()` busca chaves UCI inexistentes (`dl_kbps`/`ul_kbps`) em `equipe_devices` em vez de `limit_enabled`/`limit_down`/`limit_up`, mantendo `ark_hybrid_ft` ativo e permitindo bypass completo dos limites por dispositivo via `NF_STOLEN` no hook `ingress`. | `net/netfilter/nf_flow_table_ip.c:L414-L459` (v6.12); `root/usr/lib/ark/modules/devices.sh:L804-L806,L2220-L2222`; `common.sh:L1937-L1949` |
| `L2-P0-102` | **P0** | `root/etc/init.d/ark-hardware-tune:L324-L325,L348-L349` | Regras `iptables` com sintaxe inválida (`! -i br-lan ! -i lo` -> `multiple -i flags not allowed`; `! --dport 53 ! --dport 443` -> `multiple --dport flags not allowed`) falham silenciosamente (`2>/dev/null \|\| true`), deixando `fw3` Low-Spec sem wash de WAN e sem classificação UDP gaming (além de faltar `ip6tables` e `fw3-resync.sh`). | `https://ipset.netfilter.org/iptables.man.html`; `https://ipset.netfilter.org/iptables-extensions.man.html` |
| `L2-P0-103` | **P0** | `root/etc/init.d/ark-hardware-tune:L90-L91` + `root/etc/sysctl.d/99-ark-conntrack.conf:L9` | `nf_flowtable_udp_timeout=180` excede `nf_conntrack_udp_timeout_stream=120`, fazendo `flow_offload_fixup_ct()` calcular `120 - 180 -> 0` e expirar imediatamente o conntrack UDP no teardown; `nf_flowtable_tcp_timeout=1800` (60× default 30s) prende fluxos TCP ociosos por 30 min em flowtable/HW PPE. | `net/netfilter/nf_flow_table_core.c` (v6.6 L163-L193, v6.12 L170-L200); `nf_conntrack_proto_tcp.c:L1615`; `nf_conntrack_proto_udp.c:L278`; `nf_conntrack-sysctl.rst:L220-L230` |
| `L2-P0-104` | **P0** | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86-L88` + `root/etc/init.d/ark-hardware-tune:L478` + `root/etc/hotplug.d/net/90-ark-rps-tune:L91` | Colisão de lock `/tmp/ark-hardware-tune` em `ark_serialized_job` entre workers heterogêneos (`_ark_ht_pppoe_ifup` vs `ark_hardware_tune_apply`): sob corrida na reconexão PPPoE, o `.pending` re-executa o worker detentor e descarta silenciosamente o outro worker (perdendo calibração completa ou `ark_promote_cake_mq`). | `root/usr/lib/ark/serialized-job.sh:L3-L37` |
| `L2-P1-101` | **P1** | `root/usr/lib/ark/hw-tune.sh:L10-L55` + `root/etc/init.d/ark-hardware-tune:L22-L38` | Helpers de bitmask prometem suporte até 64 CPUs mas não inserem vírgula separadora a cada 8 dígitos hex (32 bits); para CPUs `32..63`, `bitmap_get_x32_reverse()` retorna `-EOVERFLOW` em `rps_cpus`, `xps_cpus` e `smp_affinity`. | `lib/bitmap-str.c:L433-L510` (v6.12); `lib/bitmap.c:L866-L942` (v6.6); `net/core/net-sysfs.c:L920` |
| `L2-P1-102` | **P1** | `root/usr/lib/ark/hw-tune.sh:L1424-L1450,L1795-L1802` | `ark_hybrid_ft` faz offload em 256 KiB via `NF_STOLEN` no hook `ingress`, contornando o wash DSCP de `prerouting` (`15-ark-dscp-priority.nft:L27-L28`, vazando DSCP do ISP após 256 KiB se CAKE não lavar) e anulando a demolição Bulk (`128 MiB -> CS1`, `L33-L36`); `L1795-L1802` inclui todas as portas `lan*` indiscriminadamente (até de `br-guest`/`br-iot`). | `net/netfilter/nf_flow_table_ip.c:L414-L459` (v6.12); `net/core/dev.c:L5530-L5539` (v6.12); `net/sched/sch_cake.c:L1614-L1620` (v6.12) |
| `L2-P1-103` | **P1** | `root/etc/init.d/ark-hardware-tune:L236-L248,L388-L400` | No tier `low`, omitir `ecn` não desativa ECN (`sch_fq_codel` tem `ecn=true` por padrão, exigindo `noecn`); com `subq_list=""`, `root handle 1: mq` sucede em NIC multi-queue deixando `32Mb`/`10240` default em roteador `<= 192 MB` RAM; nos demais tiers, forka `tc` 16–32× mesmo em NIC single-queue onde `mq` falhou (`-EOPNOTSUPP`). | `net/sched/sch_fq_codel.c` (v6.6 L468-L475, v6.12 L475-L484); `net/sched/sch_mq.c:L67-L95` (v6.6/v6.12) |
| `L2-P1-104` | **P1** | `root/usr/lib/ark/hw-tune.sh:L859-L994` | `ark_hw_disable_power_saving()` sobrescreve destrutivamente `/etc/modules.d/iwlwifi` (apagando opções do usuário e inserindo `iwlmld`, inexistente em v6.6/v6.12) e não salva/restaura estado (`saved_*`) quando `power_save='1'` é reativado. | `drivers/net/wireless/intel/iwlwifi/iwl-drv.c:L2007`; `iwlwifi/mvm/ops.c:L46` (v6.12) |
| `L2-P1-105` | **P1** | `root/etc/hotplug.d/net/90-ark-rps-tune:L1-L94` | Hotplug `net` nunca verifica `equipe_dashboard.hardware_tune.enabled='0'` (aplicando tuning mesmo desabilitado) e dispara `ark-hardware-tune reload` (+ `warmup`) para cada criação de `ifb*`/`pppoe*`. | `https://openwrt.org/docs/guide-user/base-system/hotplug` |
| `L2-P1-106` | **P1** | `root/etc/init.d/ark-hardware-tune:L73,L295-L300,L362-L374,L475-L487` | `tcp_limit_output_bytes=262144` reduz em 4× o default Linux 6.6/6.12 (`1048576`); escrita dupla/conflitante de `rps_cpus` ignorando `ark_is_packet_steering_enabled()` em `L365-L368`; restart síncrono de `uhttpd` dentro do caminho de RPC; ausência de `stop()` e de `saved_*` para restauração. | `net/ipv4/tcp_ipv4.c` (v6.6 L3244, v6.12 L3481); `Documentation/networking/ip-sysctl.rst:L1076-L1086` |
| `L2-P1-107` | **P1** | `root/etc/sysctl.d/99-ark-conntrack.conf:L3,L7,L9` | Comentário da `L3` incorretamente atribui `nf_conntrack_max` a `ark-hardware-tune`; `close_wait=15` diverge de `system.sh` (`30`) e é agressivo para TCP half-closed; `udp_timeout_stream=120` fica abaixo do OpenWrt stock (`180`) e colide com `nf_flowtable_udp_timeout=180`; `system.sh` reescreve/deleta o arquivo omitindo `nf_conntrack_acct=1`. | `package/kernel/linux/files/sysctl-nf-conntrack.conf` (`openwrt-24.10`); `Documentation/networking/nf_conntrack-sysctl.rst` (v6.12) |
| `L2-P1-108` | **P1** | `root/usr/lib/ark/hw-tune.sh:L1367-L1422` | `ark_sync_packet_steering()` grava `network.globals.packet_steering` (seção nomeada) enquanto `/etc/init.d/packet_steering` lê `network.@globals[0].packet_steering`; em OpenWrt 22.03/23.05 não inibe `/etc/hotplug.d/net/20-smp-packet-steering`; loop redundante `L1413-L1418`; sem `saved_*`. | `package/network/config/netifd/files/etc/init.d/packet_steering:L17` (`openwrt-24.10` e `openwrt-25.12`) |
| `L2-P2-101` | **P2** | `root/usr/lib/ark/hw-tune.sh:L733-L794` | Knob morto `/sys/module/mtk_eth/parameters/rx_dim_max_us` (`L760`, inexistente em v6.6/v6.12); filtro NAPI (`L766`) omite `enp*`/`eno*`/`ens*`/`wan*`/`sfp*`; `$NF` em `L734` perde IRQs compartilhados; regex USB BDF sem escape de `.` e sem `xhci-hcd`. | `drivers/net/ethernet/mediatek/mtk_eth_soc.c:L34-L36`; `net/core/dev.c:L1432`; `drivers/usb/host/xhci-pci.c:L171` (v6.12) |
| `L2-P2-102` | **P2** | `root/usr/lib/ark/hw-tune.sh:L1341-L1343` | Escrita não-atômica em `/tmp/ark_rxhash_${phys_dev}.saved` sem validação de `$phys_dev` contra `/`/`..` (embora o diagnóstico de `skb->hash` em PPPoE esteja 100% correto no kernel). | `drivers/net/ppp/ppp_generic.c:L2519`; `net/core/skbuff.c:L6112-L6133`; `net/core/dev.c:L4636` (v6.12) |
| `L2-P2-103` | **P2** | `root/etc/init.d/ark-hardware-tune:L22-L38,L163-L165` | `ark_calculate_rps_mask()` duplicada de `common.sh:L924-L940` e usada apenas em mensagem `logger` enganosa (`RPS Mask: f`). | Governança `10-spec-driven-governance.md` §2 |
| `L2-P2-104` | **P2** | `root/etc/init.d/ark-hardware-tune:L64,L106-L110` | Parâmetro `mem_kb` não utilizado em `ark_tune_tcp_stack()`, 8 ocorrências `SC2155`, e `cronloglevel='9'` forçado globalmente em flash sem `saved_*`. | `package/utils/busybox/files/cron:L31` (`openwrt-24.10`) |
| `L2-P2-105` | **P2** | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L28,L56-L58,L75-L80` | Chamadas `uci -q` em `L28` e `L56-L58` ignoram `ARK_ROOT`; ramo `ifup` (`L75`) não tem fallback `proto=pppoe` quando `$DEVICE` vem vazio (diferente de `ifdown` `L28`). | `https://openwrt.org/docs/guide-user/base-system/hotplug` |
| `L2-P2-106` | **P2** | `root/usr/lib/ark/hw-tune.sh:L1080,L1096-L1118` | `ark_hw_collect_offload_telemetry()` inclui `mt7921e` (sem `wed_enable`) e não reseta `cfg_hit` por módulo no loop `L1096-L1118`. | `drivers/net/wireless/mediatek/mt76/mt7915/mmio.c:L17`; `mt7996/mmio.c:L18` (v6.12) |
| `L2-P2-107` | **P2** | `root/usr/lib/ark/hw-tune.sh:L1955-L1958,L2126-L2131` | Limpeza de `RTS=512` em `ark_hw_apply_wifi_aql()` consulta `radio${radio_idx}` em vez de `$matched_radios`; opt-out `wifi6_accel=0` não restaura AQL/AQM salvos. | `net/mac80211/debugfs.c:L116-L357,L674` (v6.12) |
| `L2-P2-108` | **P2** | `root/usr/lib/ark/hw-tune.sh:L327-L345` (e loops `uci`/`awk`) | `ark_hw_apply_budget_usecs()` não sanitiza `$target` não-numérico antes de `-lt`; forks repetidos de `uci`/`awk` em hotplug/loops. | `net/core/sysctl_net_core.c` (`linux-6.6.y:L34,L617`, `linux-6.12.y:L37,L584`) |

---

## Referências consultadas (Parte 1)

1. Linux Kernel `net/core/sysctl_net_core.c` (`v6.6`, `v6.12`, `linux-6.6.y`, `linux-6.12.y`):
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=linux-6.6.y`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=linux-6.12.y`
2. Linux Kernel `net/core/dev.c`, `net/core/net-sysfs.c`, `net/core/rtnetlink.c`, `net/core/skbuff.c` (`v6.6` e `v6.12`):
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/skbuff.c?h=v6.12`
3. Linux Kernel `lib/bitmap.c` (`v6.6`) e `lib/bitmap-str.c` (`v6.12`):
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap-str.c?h=v6.12`
4. Linux Kernel Netfilter & Flowtable (`v6.6` e `v6.12`):
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_core.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_core.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_flow_offload.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_flow_offload.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_standalone.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_standalone.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_tcp.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_udp.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_ct.c?h=v6.12`
5. Linux Kernel Qdiscs, TCP, Drivers e mac80211 (`v6.6` e `v6.12`):
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_mq.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_mq.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_ipv4.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_ipv4.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/ppp_generic.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ifb.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/usb/r8152.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/usb/r8152.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_eth_soc.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_ppe_debugfs.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_wed_debugfs.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/mmio.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/mmio.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/debugfs.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7996/mmio.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/intel/iwlwifi/iwl-drv.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/intel/iwlwifi/mvm/ops.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/pci/pcie/aspm.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/usb/core/hcd.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/usb/host/xhci-pci.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/cpufreq.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/intel_pstate.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/amd-pstate.c?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/mac80211.h?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.6`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12`
6. Linux Kernel Documentation (`v6.12`):
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/sysctl/net.rst?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12`
7. iproute2 (`v6.12.0`):
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_fq_codel.c?h=v6.12.0`
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils_math.c?h=v6.12.0`
8. OpenWrt (`openwrt-24.10` e `openwrt-25.12`):
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/packet_steering`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/packet_steering`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/sysctl.d/10-default.conf`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysctl`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/hotplug.d/net/00-sysctl`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/cron`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`
9. Netfilter / iptables / nftables / OpenWrt docs:
   - `https://ipset.netfilter.org/iptables.man.html`
   - `https://ipset.netfilter.org/iptables-extensions.man.html`
   - `https://man7.org/linux/man-pages/man8/iptables.8.html`
   - `https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`
   - `https://openwrt.org/docs/guide-user/base-system/hotplug`
   - `https://openwrt.org/docs/techref/initscripts`
   - `https://openwrt.org/docs/guide-user/base-system/uci`
   - `https://openwrt.org/docs/guide-user/network/uci_manage_interfaces`
   - `https://openwrt.org/docs/guide-user/firewall/firewall_configuration`
   - `https://openwrt.org/docs/guide-user/network/wifi/basic`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh`
