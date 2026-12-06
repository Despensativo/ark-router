# Auditoria Técnica — LOTE 1 (Parte 2): `root/usr/lib/ark/common.sh` (L1–L1830)

- **Escopo:** `root/usr/lib/ark/common.sh` linhas `L1–L1830` (código top-level `L1–L31`, `L46–L50`, `L805–L808` + funções de `bool()` `L32` até `ark_sync_rfc9096_odhcpd()` `L1818`, inclusive). Linhas `L1831–L3798` pertencem a `AUDIT_LOTE_1_parte3.md` (`lote1-common-b`).
- **Versão auditada:** `2.2.31` — **confirmada sem divergências** entre `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`). Commit: `9ed78c34`.
- **Funções encontradas:** `66` | **Funções auditadas:** `66/66` (+ 1 bloco top-level auditado em ficha dedicada).
  - **Nota de contagem:** o brief citou 67 funções; a recontagem real na faixa `L1–L1830` produz exatamente **66** funções (`bool()` `L32` a `ark_sync_rfc9096_odhcpd()` `L1818`). A 67ª função do arquivo (`ark_sanitize_lan_ipv6()`) inicia em `L1831` (escopo da parte 3). Total no arquivo inteiro (`L1–L3798`): 139 funções. Nenhum falso negativo (`awk 'NR<=1830 && /\(\)/'` retornou 0 linhas fora das 66).
- **Comandos de contagem e análise estática usados:**
  ```sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/common.sh | awk -F: '$1<=1830' | wc -l
  # Saída: 66
  shellcheck -s sh -e SC3043 -f gcc root/usr/lib/ark/common.sh 2>&1 | awk -F: '$2 <= 1830' | wc -l
  # Saída: 69 avisos/notas (31x SC2155, 19x SC2235, 5x SC2086, 2x SC2166, 2x SC2012, 1x SC2009, 1x SC2013, 1x SC2034, 1x SC1091)
  ```
- **Guardrails verificados nesta faixa:** `AL-ARK-001..027` (`.agents/rules/00-aprendizados-ativos.md`), com foco direto em `AL-ARK-015` (`apk-tools 3.0.x`), `AL-ARK-019` (`apk` no `PATH`), `AL-ARK-021` (`user_disabled=0` antes de subir daemon + `ark_mutation.lock`), e governança `10-spec-driven-governance.md` (POSIX/BusyBox ash, dual `fw4`/`fw3`, `apk`/`opkg`, preservação de estado `saved_*`, anti-duplicação).

---

## Bloco Top-Level (`root/usr/lib/ark/common.sh:L1-L31`, `L46-L50`, `L805-L808`) — Nota: A

- **O que faz e papel arquitetural:** Define o guard de inclusão idempotente (`_ARK_COMMON_SH_LOADED`), constantes globais de identidade (`ARK_ROUTER_VERSION`, `ARK_UPDATE_REPO_DEFAULT`), raiz de sandbox (`ARK_ROOT`), resolução automática de `ARK_LIB_DIR`, constantes de controle ASCII para fast-path de `json_escape()` (`_ARK_JSON_CR`, `_ARK_JSON_LF`, `_ARK_JSON_TAB`) e diretório padrão de locks (`ARK_LOCK_DIR`).
- **Contrato / forma correta de chamar:** Carregado via `. "${ARK_LIB_DIR}/common.sh"`. Respeita `ARK_ROOT` e `ARK_LIB_DIR` pré-definidos no ambiente. Não exige `source` prévio nem locks; retorna `0` imediatamente se `_ARK_COMMON_SH_LOADED` já estiver não-vazio.
- **Chamadores reais e ordem:** Carregado no bootstrap de `root/usr/sbin/equipe-dashboard-control:L263`, `root/usr/sbin/ark-netwatchd:L18`, todos os módulos `root/usr/lib/ark/modules/*.sh` (ex.: `adblock.sh:L9`, `network_ipv6_mwan.sh:L9`), hotplugs (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L18`, `15-ark-ipv6-hygiene`, `98-ark-hardware-tune`) e `uci-defaults` (`99-ark-router-wifi:L5`, `99-ark-router-dhcp-sanitize:L240,L402`).
- **Auditoria de engenharia:**
  - POSIX/BusyBox ash: `L5-L29` limpo e sem bashisms; `L46` (`_ARK_JSON_CR=$(printf '\r')`) gera 1 subshell apenas uma vez por processo ao carregar a biblioteca (aceitável). `L21` usa `$(dirname "$0")` apenas quando `ARK_LIB_DIR` não está definido e `/usr/lib/ark` não existe (testes locais).
  - Concorrência/estado: `L806-L807` (`ARK_LOCK_DIR="${ARK_ROOT}/var/lock"; [ -d "$ARK_LOCK_DIR" ] || ARK_LOCK_DIR="${ARK_ROOT}/tmp"`) sobrescreve incondicionalmente `ARK_LOCK_DIR` mesmo quando o chamador exportou um valor customizado (diverge de `root/usr/sbin/equipe-dashboard-control:L25`, que preserva `${ARK_LOCK_DIR:-}`).
  - Segurança: Sem expansão insegura ou exposição de segredos. `ARK_ROUTER_VERSION="2.2.31"` sincronizado com `VERSION` e `Makefile`.
- **Confronto com upstream:** No OpenWrt 19.07–25.12 (`base-files`), `/var` é symlink para `/tmp` e `/var/lock` (`/tmp/lock`) é criado no boot pelo `preinit`/`boot` (`package/base-files/files/etc/init.d/boot`). Usar `/var/lock` com fallback `/tmp` está alinhado ao OpenWrt.
- **Sugestão (Nota A — `L1-P2-211`):**
  - Problema: `L806` ignora `ARK_LOCK_DIR` já definido no ambiente.
  - Antes (`common.sh:L806-L807`):
    ```sh
    ARK_LOCK_DIR="${ARK_ROOT}/var/lock"
    [ -d "$ARK_LOCK_DIR" ] || ARK_LOCK_DIR="${ARK_ROOT}/tmp"
    ```
  - Depois:
    ```sh
    if [ -z "${ARK_LOCK_DIR:-}" ]; then
    	ARK_LOCK_DIR="${ARK_ROOT}/var/lock"
    	[ -d "$ARK_LOCK_DIR" ] || ARK_LOCK_DIR="${ARK_ROOT}/tmp"
    fi
    ```
  - Impacto: Garante coerência de caminho de lock entre `equipe-dashboard-control:L25` e `common.sh` em ambientes com `ARK_LOCK_DIR` customizado.

---

## Fichas Individuais das Funções (`L32–L1828`)

### 1. `bool()` (`root/usr/lib/ark/common.sh:L32-L37`) — Nota: S
- **O que faz e papel arquitetural:** Converte valores booleanos de shell/UCI (`1`, `true`, `yes`, `on`) em literais JSON `true` ou `false` em stdout (sem quebra de linha).
- **Contrato / forma correta de chamar:** `bool <valor>`. Aceita `$1` vazio/ausente via `${1:-}`. Não lê globais, não exige locks, saída em stdout (`true`|`false`), exit code sempre `0`.
- **Chamadores reais e ordem:** 28+ pontos em `root/usr/lib/ark/modules/sqm.sh` (`L783,L1812,L1910`), `ezsetup.sh` (`L168,L1171,L1217-1218,L1306,L1337,L1391,L1402,L2065,L2136,L2356,L2408-2430`), `devices.sh` (`L317,L439,L469,L2008`), `system.sh` (`L1770`), `speedify.sh` (`L551`), `storage_wol.sh` (`L318`), `starlink.sh` (`L201`). Todos passam argumentos corretos. (Ocorrências em `system.sh:L971` e `ark-pppoe-padt:L376` são `bool()` do Python embutido).
- **Auditoria de engenharia:** 100% POSIX/BusyBox ash, zero forks internos (apenas builtins `case` e `printf`), seguro sob `set -u`, imune a injeção (saída restrita a duas constantes literais).
- **Confronto com upstream:** Literais `true`/`false` em minúsculas conformes com RFC 8259 §3 (`https://www.rfc-editor.org/rfc/rfc8259.txt`). Builtin `printf` presente no BusyBox ash OpenWrt 19.07–25.12.
- **Sugestão:** Nenhuma (Nota S; nota arquitetural: `json_bool_value()` em `L62` é duplicata desnecessária desta função).

### 2. `ez_bool()` (`root/usr/lib/ark/common.sh:L39-L44`) — Nota: A
- **O que faz e papel arquitetural:** Normaliza valores booleanos (`1`, `true`, `yes`, `on`, `enabled`) para inteiro UCI (`1` ou `0`).
- **Contrato / forma correta de chamar:** `ez_bool <valor>`. Saída em stdout (`1\n` ou `0\n`), exit code `0`. Não requer locks nem globais.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/storage_wol.sh:L504,L505,L529`, `root/usr/lib/ark/modules/ezsetup.sh:L1447`. Todos passam 1 argumento com aspas.
- **Auditoria de engenharia:** Zero forks (builtins `case` e `echo`). Usa `"$1"` sem `${1:-}` (falharia sob `set -u` se chamado sem argumentos). Sem risco de injeção.
- **Confronto com upstream:** Convenção booleana UCI do OpenWrt (`1`/`0`, ver `lib/functions.sh:config_get_bool`).
- **Sugestão (Nota A):**
  - Problema: Falta default `${1:-}` para segurança sob `set -u` e consistência com `bool()`.
  - Antes (`common.sh:L39-L44`):
    ```sh
    ez_bool() {
    	case "$1" in
    		1|true|yes|on|enabled) echo 1 ;;
    		*) echo 0 ;;
    	esac
    }
    ```
  - Depois:
    ```sh
    ez_bool() {
    	case "${1:-}" in
    		1|true|yes|on|enabled) printf '1\n' ;;
    		*) printf '0\n' ;;
    	esac
    }
    ```
  - Impacto: Robustez sob `set -u` sem custo adicional de CPU/RAM.

### 3. `json_escape()` (`root/usr/lib/ark/common.sh:L51-L60`) — Nota: B
- **O que faz e papel arquitetural:** Escapa uma string arbitrária para interpolação segura dentro de aspas duplas JSON, com fast-path 0-fork quando não há caracteres especiais.
- **Contrato / forma correta de chamar:** `json_escape "<texto>"`. Depende das constantes `_ARK_JSON_CR`, `_ARK_JSON_LF`, `_ARK_JSON_TAB` definidas em `L46-L49`. Saída em stdout sem quebra de linha final; exit code `0`.
- **Chamadores reais e ordem:** ~250 pontos em todos os módulos RPC (`adblock.sh`, `speedify.sh`, `starlink.sh`, `system.sh`, `devices.sh`, `ezsetup.sh`, `sqm.sh`, `storage_wol.sh`, `wifi.sh`, `vpn.sh`, `network.sh`). Nota: `root/www/cgi-bin/ark-mesh-export:L185-L196` redefine uma cópia duplicada de `json_escape()` sem fast-path.
- **Auditoria de engenharia:**
  - Fast-path: Excelente otimização no caso comum (`case "$1"` evita fork de `awk` para 95%+ das strings em RPCs de polling).
  - **Bug RFC 8259 (`L1-P1-201`):** O padrão do `case` (`L53`) e o loop `awk` (`L54`) só tratam `"`, `\`, `\r`, `\n`, `\t`. Caracteres de controle `0x00–0x1F` restantes — como ESC (`0x1B`, comum em saídas coloridas ANSI capturadas em `$out` de `starlink.sh:L388,L390` ou `speedify.sh:L551`), `\b` (`0x08`) e `\f` (`0x0C`) — passam crus para o JSON. Em `JSON.parse()` no navegador (LuCI), qualquer byte `< 0x20` não escapado lança `SyntaxError: Bad control character in string literal`, derrubando a renderização do painel.
  - **Perda de `\n` final:** No `awk` de `L54`, se `$1` terminar em `\n`, o `awk` consome o separador de registro sem iniciar novo registro (`NR`), descartando a quebra de linha final.
  - Duplicação: `root/www/cgi-bin/ark-mesh-export:L185-L196` duplica a função.
- **Confronto com upstream:** RFC 8259 §7 (`https://www.rfc-editor.org/rfc/rfc8259.txt`): *"All Unicode characters may be placed within the quotation marks, except for the characters that MUST be escaped: quotation mark, reverse solidus, and the control characters (U+0000 through U+001F)."*
- **Sugestão (Nota B — `L1-P1-201`):**
  - Problema: Bytes de controle `< 0x20` (ex.: ANSI `\033`) quebram o JSON emitido para o LuCI; duplicação em `ark-mesh-export`.
  - Antes (`common.sh:L51-L60`):
    ```sh
    json_escape() {
    	case "$1" in
    		*[\"\\$_ARK_JSON_CR$_ARK_JSON_LF$_ARK_JSON_TAB]*)
    			printf '%s' "$1" | awk 'BEGIN{ORS=""}{if(NR>1)printf "%s","\\n";len=length($0);for(i=1;i<=len;i++){c=substr($0,i,1);if(c=="\"")printf "%s","\\\"";else if(c=="\\")printf "%s","\\\\";else if(c=="\r")printf "%s","\\r";else if(c=="\t")printf "%s","\\t";else printf "%s",c}}'
    			;;
    		*)
    			printf '%s' "$1"
    			;;
    	esac
    }
    ```
  - Depois:
    ```sh
    json_escape() {
    	local s="${1:-}"
    	case "$s" in
    		*[\"\\[:cntrl:]]*)
    			printf '%s\n' "$s" | awk 'BEGIN{ORS="";for(i=1;i<32;i++)ord[sprintf("%c",i)]=i}{
    				if(NR>1)printf "\\n";
    				len=length($0);
    				for(i=1;i<=len;i++){
    					c=substr($0,i,1);
    					if(c=="\"")printf "\\\"";
    					else if(c=="\\")printf "\\\\";
    					else if(c=="\r")printf "\\r";
    					else if(c=="\t")printf "\\t";
    					else if(c=="\b")printf "\\b";
    					else if(c=="\f")printf "\\f";
    					else if(c in ord)printf "\\u%04x",ord[c];
    					else printf "%s",c;
    				}
    			}'
    			;;
    		*)
    			printf '%s' "$s"
    			;;
    	esac
    }
    ```
  - Impacto: Conformidade estrita com RFC 8259 §7 mantendo 0 forks no fast-path; elimina quebra de JSON por SSIDs/hostnames/logs com sequências ANSI ou caracteres de controle.

### 4. `json_bool_value()` (`root/usr/lib/ark/common.sh:L62-L64`) — Nota: B
- **O que faz e papel arquitetural:** Converte `1`/`true`/`yes`/`on` em literal JSON `true` ou `false`.
- **Contrato / forma correta de chamar:** `json_bool_value <valor>`. Saída em stdout (`true`|`false`), exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/ezsetup.sh:L1016,L1019,L1033,L1044,L1052,L1053` e `root/usr/lib/ark/modules/netwatch.sh:L917-L919,L926-L927,L937,L1368,L1874-L1875` (16 chamadas). Todos passam 1 argumento.
- **Auditoria de engenharia:**
  - **Duplicação integral (`L1-P2-201`):** É funcionalmente idêntica a `bool()` (`L32-L37`), violando a regra anti-duplicação (`10-spec-driven-governance.md`).
  - Executa até 4 invocações de `[` em vez de um único `case`, e acessa `"$1"` sem `${1:-}`.
- **Confronto com upstream:** RFC 8259 §3 (`https://www.rfc-editor.org/rfc/rfc8259.txt`).
- **Sugestão (Nota B — `L1-P2-201`):**
  - Problema: Duplicação desnecessária de `bool()` com lógica mais verbosa.
  - Antes (`common.sh:L62-L64`):
    ```sh
    json_bool_value() {
    	[ "$1" = 1 ] || [ "$1" = true ] || [ "$1" = yes ] || [ "$1" = on ] && printf true || printf false
    }
    ```
  - Depois:
    ```sh
    json_bool_value() {
    	bool "${1:-}"
    }
    ```
  - Impacto: Elimina divergência futura entre helpers booleanos e reduz avaliações no `ash`.

### 5. `ark_has_apk()` (`root/usr/lib/ark/common.sh:L67-L69`) — Nota: A
- **O que faz e papel arquitetural:** Detecta se o gerenciador de pacotes `apk` (OpenWrt 25.12+ / snapshots `apk-tools 3.0.x`) está disponível no `PATH`.
- **Contrato / forma correta de chamar:** `ark_has_apk` (sem argumentos). Exit code `0` se `apk` existir no `PATH`, `1` caso contrário. Sem saída.
- **Chamadores reais e ordem:** `common.sh:L130,L414,L970,L983,L1000,L1035,L1044,L1075` e `root/usr/lib/ark/modules/wifi.sh:L229,L425,L444,L455,L467` (13 chamadas). Todos sem argumentos.
- **Auditoria de engenharia:** Zero forks (`command -v` é builtin POSIX). Não verifica `ARK_ROOT`, o que em testes depende de manipulação de `PATH` (ver guardrail `AL-ARK-019`, onde `apk` no `PATH` do host macOS/sandbox já causou falso positivo em `run_local_tests.sh`).
- **Confronto com upstream:** OpenWrt 25.12 substituiu `opkg` por `apk-tools` v3 (`https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`); `command -v apk` é o idioma oficial do OpenWrt para detecção dual `apk`/`opkg`.
- **Sugestão (Nota A):**
  - Problema: Sob `ARK_ROOT`, um `apk` presente no `PATH` do host (cenário `AL-ARK-019`) pode mascarar um rootfs `opkg`.
  - Antes (`common.sh:L67-L69`):
    ```sh
    ark_has_apk() {
    	command -v apk >/dev/null 2>&1
    }
    ```
  - Depois (opcional se o contrato de sandbox não exigir mock exclusivamente via `PATH`):
    ```sh
    ark_has_apk() {
    	if [ -n "${ARK_ROOT:-}" ] && [ -d "${ARK_ROOT}/usr/lib/opkg" ] && [ ! -x "${ARK_ROOT}/usr/bin/apk" ] && [ ! -d "${ARK_ROOT}/lib/apk" ]; then
    		return 1
    	fi
    	command -v apk >/dev/null 2>&1
    }
    ```
  - Impacto: Blinda testes/sandboxes `opkg` contra vazamento de `apk` no `PATH` do host (`AL-ARK-019`).

### 6. `ark_has_opkg()` (`root/usr/lib/ark/common.sh:L71-L73`) — Nota: S
- **O que faz e papel arquitetural:** Detecta se o gerenciador `opkg` (OpenWrt 19.07–24.10) está disponível no `PATH`.
- **Contrato / forma correta de chamar:** `ark_has_opkg` (sem argumentos). Exit code `0` se presente, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L135`, `root/usr/lib/ark/modules/wifi.sh:L232,L432,L448`. Todos corretos.
- **Auditoria de engenharia:** 100% POSIX, zero forks, sem riscos de segurança ou concorrência.
- **Confronto com upstream:** Padrão OpenWrt 19.07–24.10 (`https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`).
- **Sugestão:** Nenhuma (Nota S).

### 7. `ark_has_qca_wifi()` (`root/usr/lib/ark/common.sh:L76-L82`) — Nota: B
- **O que faz e papel arquitetural:** Detecta drivers proprietários Qualcomm QSDK Wi-Fi (`qcawificfg80211` / `cfg80211tool`, ex.: Acer Predator Connect T7) para desviar de caminhos mac80211/nl80211/usteer incompatíveis.
- **Contrato / forma correta de chamar:** `ark_has_qca_wifi` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se QCA QSDK, `1` caso contrário.
- **Chamadores reais e ordem:** 19 chamadas: `root/etc/hotplug.d/net/90-ark-rps-tune:L16`, `root/etc/hotplug.d/net/98-ark-mlo-bridge:L15`, `root/etc/uci-defaults/99-ark-router-wifi:L10`, `root/usr/lib/ark/hw-tune.sh:L873-874`, `root/usr/lib/ark/modules/wifi.sh` (`L224,L373,L523,L1122,L1197,L1716`), `ezsetup.sh` (`L1081,L1542,L1610,L1778`), `common.sh:L101,L127,L147,L3262`.
- **Auditoria de engenharia:**
  - **Forks redundantes em hotplug e polling (`L1-P1-213`):** Em 99% dos roteadores (não-QCA: MediaTek Filogic, ARM, x86), `L78` faz fork de `grep` em `/etc/config/wireless` (falha), e `L79` executa `uci -q show wireless | grep -q qcawificfg80211` (+2 forks e parse completo do UCI sobre o **mesmo arquivo** já greppado em `L78`!). Como `ark_has_qca_wifi()` é chamada em hotplugs de rede (`90-ark-rps-tune` a cada evento netlink) e 6× dentro de `wifi.sh`, isso desperdiça 3 forks por chamada em todo hardware não-QCA.
  - Ordem subótima: testar `[ -x "${root_p}/usr/sbin/cfg80211tool" ]` primeiro dá curto-circuito 0-fork em hardware QCA; e só rodar `uci show wireless` se houver alterações não-commitadas em `/tmp/.uci/wireless`.
  - Respeita `ARK_ROOT` corretamente (incluindo proteção em `L81` `[ -z "$root_p" ]`).
- **Confronto com upstream:** No OpenWrt oficial mac80211 (`package/network/config/wifi-scripts`), `wireless` usa `option type 'mac80211'`; o QSDK Qualcomm usa `option type 'qcawificfg80211'` e o utilitário `/usr/sbin/cfg80211tool` (compatível com a documentação interna de QSDK SPF-12.2).
- **Sugestão (Nota B — `L1-P1-213`):**
  - Problema: 3 forks por invocação em hardware não-QCA devido a `uci show | grep` redundante.
  - Antes (`common.sh:L76-L82`):
    ```sh
    ark_has_qca_wifi() {
    	local root_p="${ARK_ROOT:-}"
    	grep -q "qcawificfg80211" "${root_p}/etc/config/wireless" 2>/dev/null || \
    	uci -q ${root_p:+-c "$root_p/etc/config"} show wireless 2>/dev/null | grep -q "qcawificfg80211" || \
    	[ -x "${root_p}/usr/sbin/cfg80211tool" ] || \
    	{ [ -z "$root_p" ] && command -v cfg80211tool >/dev/null 2>&1; }
    }
    ```
  - Depois:
    ```sh
    ark_has_qca_wifi() {
    	local root_p="${ARK_ROOT:-}"
    	[ -x "${root_p}/usr/sbin/cfg80211tool" ] && return 0
    	[ -z "$root_p" ] && command -v cfg80211tool >/dev/null 2>&1 && return 0
    	[ -r "${root_p}/etc/config/wireless" ] && grep -q "qcawificfg80211" "${root_p}/etc/config/wireless" 2>/dev/null && return 0
    	[ -f "${root_p}/tmp/.uci/wireless" ] && grep -q "qcawificfg80211" "${root_p}/tmp/.uci/wireless" 2>/dev/null && return 0
    	return 1
    }
    ```
  - Impacto: 0 forks em QCA e redução de 3 forks para 1 fork (0 se `wireless` ausente) em todo hardware mac80211/hotplug.

### 8. `ark_is_predator_t7()` (`root/usr/lib/ark/common.sh:L85-L95`) — Nota: A
- **O que faz e papel arquitetural:** Identifica especificamente o roteador Acer Predator Connect T7 (IPQ5332 + QCN9224, QSDK SPF-12.2) para guardas anti-bootloop e ajustes de hardware.
- **Contrato / forma correta de chamar:** `ark_is_predator_t7` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se T7, `1` caso contrário.
- **Chamadores reais e ordem:** `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L245`, `root/usr/lib/ark/hw-tune.sh:L878-879`.
- **Auditoria de engenharia:** POSIX limpo, respeita `ARK_ROOT` integralmente, sem risco de injeção. Pequena melhoria: `L87-L88` passa 3 caminhos para `grep` mesmo quando ausentes (1 fork + 3 `open()` ENOENT); sem impacto prático pois é chamada apenas em `uci-defaults` e `hw-tune.sh`.
- **Confronto com upstream:** No OpenWrt (`package/base-files/files/lib/preinit/10_sysinfo`), `/tmp/sysinfo/model` e `/tmp/sysinfo/board_name` são os arquivos canônicos de identificação de placa; QSDK OEM também popula `/tmp/model` e `/etc/version` (`T7_*`).
- **Sugestão (Nota A):**
  - Problema: Padrão `predator.*t7` já engloba `predator[- ]connect[- ]t7` (redundância mínima na regex).
  - Antes (`common.sh:L87`): `if grep -qiE 'predator[- ]connect[- ]t7|predator.*t7' \`
  - Depois: `if grep -qiE 'predator.*t7' \`
  - Impacto: Micro-simplificação de regex sem mudança funcional.

### 9. `ark_qca_coldboot_busy()` (`root/usr/lib/ark/common.sh:L99-L121`) — Nota: B
- **O que faz e papel arquitetural:** Detecta janela crítica de coldboot do driver Qualcomm QCA (`insmod wifi_3_0` ou uptime `< 95s` ou lock `/tmp/ark-qca-coldboot.lock`), prevenindo deadlock State D + watchdog reset de 30s no IPQ5332.
- **Contrato / forma correta de chamar:** `ark_qca_coldboot_busy` (sem argumentos). Lê `ARK_ROOT` e `ARK_TEST_QCA_COLDBOOT_BUSY`. Exit code `0` se ocupado (bloqueia operações Wi-Fi), `1` se pronto.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L454,L456` (em loop `while` até 100 iterações!), `root/usr/lib/ark/modules/ezsetup.sh:L1780-1781`, `root/usr/lib/ark/modules/wifi.sh:L332,L571,L581`, `common.sh:L2131`.
- **Auditoria de engenharia:**
  - Curto-circuito eficiente para não-QCA (`L101`: `ark_has_qca_wifi || return 1`).
  - **Forks desnecessários em loop (`L1-P2-209`):** `L109` e `L115` forkam `awk '{print int($1)}' /proc/uptime` (e duplicam o bloco `if/elif`) quando `read -r up_sec _ < "${root_p}/proc/uptime"; up_sec="${up_sec%%.*}"` lê `/proc/uptime` com **0 forks** — crítico no loop de `ark-hardware-tune:L456`!
  - **`ps -w` vs `ps -ww` (`L105`):** Verificado em BusyBox `procps/ps.c:L667-678` (`https://raw.githubusercontent.com/mirror/busybox/master/procps/ps.c`): um único `-w` limita a saída a **132 colunas**, enquanto `-ww` remove o limite. Linhas de comando `insmod /lib/modules/.../wifi_3_0.ko ...` com parâmetros de módulo podem exceder 132 caracteres; `-ww` (ou `pgrep -f`) evita truncamento.
- **Confronto com upstream:** OpenWrt 19.07, 24.10 e 25.12 habilitam `BUSYBOX_DEFAULT_FEATURE_PS_WIDE=y` e `BUSYBOX_DEFAULT_PGREP=y` (`openwrt/openwrt` `package/utils/busybox/Config-defaults.in`, branches `openwrt-19.07`, `openwrt-24.10`, `openwrt-25.12`). `/proc/uptime` sempre tem formato `<secs>.<cs> <idle>.<cs>` (`fs/proc/uptime.c` no kernel Linux).
- **Sugestão (Nota B — `L1-P2-209`):**
  - Problema: Fork de `awk` + duplicação de código em loop de espera e truncamento de 132 chars no `ps -w`.
  - Antes (`common.sh:L104-L119`):
    ```sh
    	if [ -z "$root_p" ]; then
    		if ps -w 2>/dev/null | grep -Eq '[i]nsmod.*(wifi_3_0|qca_ol|qca_da|ath_pktlog)'; then
    			return 0
    		fi
    		if [ -r /proc/uptime ]; then
    			up_sec="$(awk '{print int($1)}' /proc/uptime 2>/dev/null || true)"
    			if [ -n "$up_sec" ] && [ "$up_sec" -lt 95 ] 2>/dev/null; then
    				return 0
    			fi
    		fi
    	elif [ -r "${root_p}/proc/uptime" ]; then
    		up_sec="$(awk '{print int($1)}' "${root_p}/proc/uptime" 2>/dev/null || true)"
    		if [ -n "$up_sec" ] && [ "$up_sec" -lt 95 ] 2>/dev/null; then
    			return 0
    		fi
    	fi
    ```
  - Depois:
    ```sh
    	if [ -z "$root_p" ] && ps -ww 2>/dev/null | grep -Eq '[i]nsmod.*(wifi_3_0|qca_ol|qca_da|ath_pktlog)'; then
    		return 0
    	fi
    	if [ -r "${root_p}/proc/uptime" ]; then
    		read -r up_sec _ < "${root_p}/proc/uptime" 2>/dev/null || up_sec=""
    		up_sec="${up_sec%%.*}"
    		if [ -n "$up_sec" ] && [ "$up_sec" -lt 95 ] 2>/dev/null; then
    			return 0
    		fi
    	fi
    ```
  - Impacto: Elimina 1 fork/iteração no coldboot loop e previne truncamento de `insmod` longo em QSDK.

### 10. `ark_hostapd_has_wnm()` (`root/usr/lib/ark/common.sh:L126-L142`) — Nota: C
- **O que faz e papel arquitetural:** Informa se o binário `hostapd`/`wpad` instalado foi compilado com suporte a 802.11v WNM (`CONFIG_WNM`, `bss_transition`), protegendo o `wifi.sh` de quebrar Wi-Fi em variantes reduzidas.
- **Contrato / forma correta de chamar:** `ark_hostapd_has_wnm` (sem argumentos). Exit code `0` = suporta WNM, `1` = não suporta.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/wifi.sh:L239,L1678,L1805,L2176,L2201`, `root/usr/lib/ark/modules/doctor.sh:L1845`. Contrato respeitado pelos chamadores (testado por `tests/test_wifi_hostapd_safety.py`).
- **Auditoria de engenharia:**
  - **Bug P0 comprovado contra upstream (`L1-P0-210`):** `L131` e `L136` apenas rejeitam pacotes que casem `grep -q 'basic'`. Porém no OpenWrt oficial, **`wpad-mini` e `hostapd-mini` também NÃO compilam `CONFIG_WNM`**! Em roteadores com `wpad-mini` ou `hostapd-mini` (comuns em flash 8 MB/16 MB), `ark_hostapd_has_wnm()` retorna `0` (falso positivo), levando `wifi.sh` a gravar `bss_transition=1` / `wnm_sleep_mode=1` em um `hostapd` que rejeita ou ignora essas diretivas.
  - **Vazamento de `ARK_ROOT`:** Consulta `apk list -I` / `opkg list-installed` do host mesmo quando `ARK_ROOT` está definido.
  - **Forks repetidos:** Executa `apk list -I` ou `opkg list-installed` + 2 `grep` (3 forks) a cada chamada (5× em `wifi.sh`) sem cache.
- **Confronto com upstream:** Verificado diretamente em `openwrt/openwrt` (`openwrt-24.10`):
  - `package/network/services/hostapd/files/hostapd-mini.config:L162`: `#CONFIG_WNM=y` (desabilitado) — `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-mini.config`
  - `package/network/services/hostapd/files/hostapd-basic.config:L162`: `#CONFIG_WNM=y` (desabilitado) — `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-basic.config`
  - `package/network/services/hostapd/files/hostapd-full.config:L162`: `CONFIG_WNM=y` (habilitado; usado por `full-*` e `mesh-*`, conforme `package/network/services/hostapd/Makefile:L67-68`).
- **Sugestão (Nota C — `L1-P0-210`):**
  - Problema: `wpad-mini`/`hostapd-mini` não têm `CONFIG_WNM`, mas retornam `0` (suportado).
  - Antes (`common.sh:L130-L141`):
    ```sh
    	if ark_has_apk; then
    		if apk list -I 2>/dev/null | grep -E '^(wpad|hostapd)' | grep -q 'basic'; then
    			return 1
    		fi
    		return 0
    	elif ark_has_opkg; then
    		if opkg list-installed 2>/dev/null | grep -E '^(wpad|hostapd)' | grep -q 'basic'; then
    			return 1
    		fi
    		return 0
    	fi
    ```
  - Depois:
    ```sh
    	if [ -n "${ARK_ROOT:-}" ] && [ -d "${ARK_ROOT}/usr/lib/opkg/info" ]; then
    		if ls -1 "${ARK_ROOT}/usr/lib/opkg/info"/wpad-*.control "${ARK_ROOT}/usr/lib/opkg/info"/hostapd-*.control 2>/dev/null | grep -Eq '(basic|mini)'; then
    			return 1
    		fi
    		return 0
    	fi
    	if ark_has_apk; then
    		if apk list -I 2>/dev/null | grep -Eq '^(wpad|hostapd)-[^[:space:]]*(basic|mini)'; then
    			return 1
    		fi
    		return 0
    	elif ark_has_opkg; then
    		if opkg list-installed 2>/dev/null | grep -Eq '^(wpad|hostapd)-[^[:space:]]*(basic|mini)'; then
    			return 1
    		fi
    		return 0
    	fi
    ```
  - Impacto: Impede quebra do `hostapd` em firmwares com `wpad-mini`/`hostapd-mini`, reduz 1 `grep` por chamada e respeita `ARK_ROOT`.

### 11. `ark_has_qualcomm_son()` (`root/usr/lib/ark/common.sh:L146-L152`) — Nota: B
- **O que faz e papel arquitetural:** Detecta pilha proprietária Qualcomm Wi-Fi SON (`hyfi_bridging`, `qca_mcs`, `qca_ssdk`, daemon `hyd`) para bloquear `usteer` (incompatível com steering em silício / `qca-hostapd`).
- **Contrato / forma correta de chamar:** `ark_has_qualcomm_son` (sem argumentos). Exit code `0` se SON presente, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/doctor.sh:L1777`, `root/usr/lib/ark/modules/wifi.sh:L1742`.
- **Auditoria de engenharia:**
  - **Ordem subótima de forks (`L1-P2-209`):** `L148` executa `lsmod | grep` (2 forks) ANTES das checagens 0-fork em `/sys/module/hyfi_bridging` e `[ -x /etc/init.d/hyd ]`. Testar `/sys/module/{hyfi_bridging,qca_mcs,qca_ssdk}` e `/etc/init.d/hyd` primeiro elimina `lsmod | grep` totalmente em sistemas com sysfs montado (Linux 2.6+).
  - **Vazamento de `ARK_ROOT`:** `L148-L151` consultam `lsmod`, `/sys/module/hyfi_bridging`, `pgrep -x hyd` e `/etc/init.d/hyd` do host sem checar `ARK_ROOT`.
- **Confronto com upstream:** No Linux, todo módulo carregado em `lsmod` (`/proc/modules`) expõe `/sys/module/<modname>` via `kernel/module/sysfs.c`.
- **Sugestão (Nota B — `L1-P2-209`):**
  - Problema: Forks de `lsmod | grep` desnecessários e falta de isolamento `ARK_ROOT`.
  - Antes (`common.sh:L146-L152`):
    ```sh
    ark_has_qualcomm_son() {
    	ark_has_qca_wifi || \
    	lsmod 2>/dev/null | grep -qE 'hyfi_bridging|qca_mcs|qca_ssdk' || \
    	[ -d /sys/module/hyfi_bridging ] || \
    	pgrep -x hyd >/dev/null 2>&1 || \
    	[ -x /etc/init.d/hyd ]
    }
    ```
  - Depois:
    ```sh
    ark_has_qualcomm_son() {
    	local root_p="${ARK_ROOT:-}"
    	ark_has_qca_wifi && return 0
    	[ -d "${root_p}/sys/module/hyfi_bridging" ] || \
    	[ -d "${root_p}/sys/module/qca_mcs" ] || \
    	[ -d "${root_p}/sys/module/qca_ssdk" ] || \
    	[ -x "${root_p}/etc/init.d/hyd" ] && return 0
    	[ -z "$root_p" ] && pgrep -x hyd >/dev/null 2>&1
    }
    ```
  - Impacto: Zero forks adicionais além de `ark_has_qca_wifi` e isolamento correto em sandbox `ARK_ROOT`.

### 12. `ark_ensure_working_distfeeds()` (`root/usr/lib/ark/common.sh:L154-L205`) — Nota: C
- **O que faz e papel arquitetural:** Migra feeds EOL OpenWrt `19.07` (`downloads.openwrt.org` -> `archive.openwrt.org`), blinda ABI QSDK ARMv7 mantendo `openwrt_base` comentado, e registra stub de `kmod-sched-cake` no banco `opkg` quando `sch_cake.ko` já vem no kernel (ex.: T7 kernel 5.4 sobre base 19.07).
- **Contrato / forma correta de chamar:** `ark_ensure_working_distfeeds` (sem argumentos). Lê `ARK_ROOT`. Deve ser chamada sob lock de mutação ou antes de `opkg update`/`install`. Exit code `0`.
- **Chamadores reais e ordem:** `scripts/install.sh:L785`, `root/usr/lib/ark/modules/ezsetup.sh:L621,L2545,L2557,L2564`, `tests/test_fw3_1907_parity.py:L48`.
- **Auditoria de engenharia:**
  - **Escrita não-atômica em `/etc/opkg/distfeeds.conf` (`L170`, `L1-P1-203`):** `cat << 'EOF' > "$distfeeds"` trunca o arquivo no lugar; queda de energia ou leitura concorrente corrompe `distfeeds.conf` (contrasta com `L183`, que usa `.tmp` + `mv -f`, porém ainda com sufixo fixo `.tmp` sem `$$`).
  - **Append não-atômico e sem lock em `/usr/lib/opkg/status` (`L192-L200`, `L1-P1-203`):** `cat << EOF >> "$status_file"` modifica diretamente o banco de pacotes do `opkg` sem lock (`/var/lock/opkg.lock`) e sem escrita atômica (`cp` + append em tmp + `mv`). Corrupção parcial de `status` quebra todas as operações `opkg` futuras.
  - **Segurança de transporte (`L173-L176`):** Feeds gravados com `http://archive.openwrt.org/...` em texto claro. Embora `opkg` verifique assinaturas `usign` quando `option check_signature` está ativa (e firmwares 19.07 frequentemente não possuem `ca-bundle`/`libustream-mbedtls` para HTTPS), builds QSDK OEM costumam desabilitar `check_signature`, expondo `opkg install` a MITM.
  - **Vazamento de host em `ARK_ROOT` (`L162`, `L187`):** `uname -m` e `uname -r` leem o kernel do host em vez do sandbox; `Installed-Time: 1741683461` é hardcoded.
  - Preservação de estado: cria `${distfeeds}.orig` em `L167` e `L182` antes da primeira alteração (bom).
- **Confronto com upstream:** OpenWrt 19.07 atingiu EOL e seus pacotes foram movidos para `archive.openwrt.org/releases/19.07.10/` (documentado no anúncio EOL OpenWrt 19.07). O formato de estrofe `Package/Version/Depends/Status/Architecture/Installed-Time` corresponde a `openwrt/opkg` (`libopkg/pkg_parse.c`).
- **Sugestão (Nota C — `L1-P1-203`):**
  - Problema: Escritas não-atômicas em `distfeeds.conf` e `/usr/lib/opkg/status` sem PID no arquivo temporário.
  - Antes (`common.sh:L170-L177, L183, L192-L200`):
    ```sh
    cat << 'EOF' > "$distfeeds"
    ...
    EOF
    ...
    sed '...' "$distfeeds" > "${distfeeds}.tmp" 2>/dev/null && mv -f "${distfeeds}.tmp" "$distfeeds" ...
    ...
    cat << EOF >> "$status_file"
    ...
    EOF
    ```
  - Depois:
    ```sh
    local tmp_df="${distfeeds}.tmp.$$" tmp_st="${status_file}.tmp.$$" now_ts
    cat << 'EOF' > "$tmp_df" && mv -f "$tmp_df" "$distfeeds" || rm -f "$tmp_df"
    ...
    EOF
    # (em L183 usar "$tmp_df")
    # (em L192: copiar + append + mv atômico com timestamp real)
    now_ts="$(date +%s 2>/dev/null || echo 1741683461)"
    if cp -p "$status_file" "$tmp_st" 2>/dev/null; then
    	cat << EOF >> "$tmp_st"
    ...
    Installed-Time: ${now_ts}
    EOF
    	mv -f "$tmp_st" "$status_file" 2>/dev/null || rm -f "$tmp_st"
    fi
    ```
  - Impacto: Elimina risco de truncamento/corrupção em `/etc/opkg/distfeeds.conf` e `/usr/lib/opkg/status` sob falha elétrica ou concorrência.

### 13. `ark_has_fw4()` (`root/usr/lib/ark/common.sh:L207-L209`) — Nota: B
- **O que faz e papel arquitetural:** Detecta presença do binário `fw4` (OpenWrt 22.03–25.12, nftables).
- **Contrato / forma correta de chamar:** `ark_has_fw4` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se `fw4` presente, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L216` (`ark_firewall_engine`).
- **Auditoria de engenharia:**
  - **Vazamento de `ARK_ROOT` (`L1-P1-211`):** `command -v fw4` e `[ -x "/sbin/fw4" ]` executam incondicionalmente mesmo quando `ARK_ROOT` está definido! Ao testar um rootfs `fw3` em um roteador/VM que possua `/sbin/fw4`, `ark_has_fw4` retorna falsamente `0`.
  - Zero forks (apenas `command -v` e `[ -x ]`).
- **Confronto com upstream:** `firewall4` instala o executável em `/sbin/fw4` (`openwrt/openwrt` `package/network/config/firewall4/Makefile`, branches `openwrt-22.03`..`openwrt-25.12`).
- **Sugestão (Nota B — `L1-P1-211`):**
  - Problema: Ignora isolamento `ARK_ROOT`.
  - Antes (`common.sh:L207-L209`):
    ```sh
    ark_has_fw4() {
    	command -v fw4 >/dev/null 2>&1 || [ -x "${ARK_ROOT}/sbin/fw4" ] || [ -x "/sbin/fw4" ]
    }
    ```
  - Depois:
    ```sh
    ark_has_fw4() {
    	if [ -n "${ARK_ROOT:-}" ]; then
    		[ -x "${ARK_ROOT}/sbin/fw4" ]
    	else
    		[ -x "/sbin/fw4" ] || command -v fw4 >/dev/null 2>&1
    	fi
    }
    ```
  - Impacto: Garante detecção fiel de `fw3` vs `fw4` em sandboxes/chroots com `ARK_ROOT`.

### 14. `ark_has_nftables()` (`root/usr/lib/ark/common.sh:L211-L213`) — Nota: B
- **O que faz e papel arquitetural:** Detecta presença do binário `nft` (`nftables`).
- **Contrato / forma correta de chamar:** `ark_has_nftables` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se presente, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L216` (`ark_firewall_engine`).
- **Auditoria de engenharia:** Mesmo vazamento de `ARK_ROOT` de `ark_has_fw4()` (`L1-P1-211`): `command -v nft` e `[ -x "/usr/sbin/nft" ]` consultam o host quando `ARK_ROOT` está ativo.
- **Confronto com upstream:** OpenWrt instala `nft` em `/usr/sbin/nft` (`package/network/utils/nftables/Makefile`).
- **Sugestão (Nota B — `L1-P1-211`):**
  - Problema: Vazamento de `ARK_ROOT`.
  - Antes (`common.sh:L211-L213`):
    ```sh
    ark_has_nftables() {
    	command -v nft >/dev/null 2>&1 || [ -x "${ARK_ROOT}/usr/sbin/nft" ] || [ -x "/usr/sbin/nft" ]
    }
    ```
  - Depois:
    ```sh
    ark_has_nftables() {
    	if [ -n "${ARK_ROOT:-}" ]; then
    		[ -x "${ARK_ROOT}/usr/sbin/nft" ]
    	else
    		[ -x "/usr/sbin/nft" ] || command -v nft >/dev/null 2>&1
    	fi
    }
    ```
  - Impacto: Isolamento determinístico em testes `ARK_ROOT`.

### 15. `ark_firewall_engine()` (`root/usr/lib/ark/common.sh:L215-L221`) — Nota: B
- **O que faz e papel arquitetural:** Ponto canônico único de detecção do motor de firewall (`fw4` vs `fw3`), exigido por `10-spec-driven-governance.md`.
- **Contrato / forma correta de chamar:** `ark_firewall_engine` (sem argumentos). Lê `ARK_ROOT`. Emite `fw4` ou `fw3` em stdout (sem `\n`); exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L224,L228,L1016,L1263`, `root/usr/lib/ark/modules/system.sh:L351`, `root/usr/lib/ark/modules/system_hardware_leds.sh:L1994`.
- **Auditoria de engenharia:**
  - **Acerto arquitetural importante:** Exigir `nft list table inet fw4` (e não apenas existência do binário `nft`) impede falso positivo em sistemas `fw3` (OpenWrt 21.02) que tenham instalado `nftables` avulso.
  - **Vazamento de `ARK_ROOT` (`L1-P1-211`):** Herda o vazamento de `ark_has_fw4`/`ark_has_nftables` e ainda executa `nft list table inet fw4` contra o kernel do host quando `ARK_ROOT` está definido!
  - **Custo de fork repetido:** Sem cache per-process (`_ARK_FW_ENGINE`), cada invocação via `$(ark_firewall_engine)` forka subshell (e `nft` em sistemas híbridos).
- **Confronto com upstream:** `firewall4` sempre instancia a tabela `inet fw4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`).
- **Sugestão (Nota B — `L1-P1-211`):**
  - Problema: Executa `nft` no kernel do host sob `ARK_ROOT` e não faz cache do resultado imutável no processo.
  - Antes (`common.sh:L215-L221`):
    ```sh
    ark_firewall_engine() {
    	if ark_has_fw4 || { ark_has_nftables && nft list table inet fw4 >/dev/null 2>&1; }; then
    		printf 'fw4'
    	else
    		printf 'fw3'
    	fi
    }
    ```
  - Depois:
    ```sh
    ark_firewall_engine() {
    	if [ "${_ARK_FW_ENGINE_ROOT:-__unset__}" != "${ARK_ROOT:-}" ] || [ -z "${_ARK_FW_ENGINE:-}" ]; then
    		if ark_has_fw4 || { [ -z "${ARK_ROOT:-}" ] && ark_has_nftables && nft list table inet fw4 >/dev/null 2>&1; }; then
    			_ARK_FW_ENGINE="fw4"
    		else
    			_ARK_FW_ENGINE="fw3"
    		fi
    		_ARK_FW_ENGINE_ROOT="${ARK_ROOT:-}"
    	fi
    	printf '%s' "$_ARK_FW_ENGINE"
    }
    ```
  - Impacto: Isola `ARK_ROOT` e reduz chamadas subsequentes a custo mínimo.

### 16. `is_fw4()` (`root/usr/lib/ark/common.sh:L223-L225`) — Nota: B
- **O que faz e papel arquitetural:** Predicado booleano canônico indicando motor `fw4` (nftables).
- **Contrato / forma correta de chamar:** `is_fw4` (sem argumentos). Exit code `0` se `fw4`, `1` se `fw3`.
- **Chamadores reais e ordem:** 36 chamadas espalhadas em `common.sh`, `hw-tune.sh`, `ark-firewall-guard`, `ark-hardware-tune`, `network_ipv6_mwan.sh`, `system.sh`, `sqm.sh`, `devices.sh`, `starlink.sh`, `doctor.sh`, `network.sh`, `ezsetup.sh`.
- **Auditoria de engenharia:** `[ "$(ark_firewall_engine)" = "fw4" ]` forka um subshell `$()` em **todas as 36 ocorrências** (`L1-P1-211`), além de herdar o vazamento de `ARK_ROOT` de `ark_firewall_engine`.
- **Confronto com upstream:** `firewall4` (`openwrt-22.03`..`openwrt-25.12`).
- **Sugestão (Nota B — `L1-P1-211`):**
  - Problema: Subshell fork desnecessário em predicado quente.
  - Antes (`common.sh:L223-L225`):
    ```sh
    is_fw4() {
    	[ "$(ark_firewall_engine)" = "fw4" ]
    }
    ```
  - Depois:
    ```sh
    is_fw4() {
    	ark_has_fw4 || { [ -z "${ARK_ROOT:-}" ] && ark_has_nftables && nft list table inet fw4 >/dev/null 2>&1; }
    }
    ```
  - Impacto: Zero subshells por chamada em todos os módulos e hotplugs (melhoria imediata em 36 pontos).

### 17. `is_fw3()` (`root/usr/lib/ark/common.sh:L227-L229`) — Nota: B
- **O que faz e papel arquitetural:** Predicado booleano canônico indicando motor legado `fw3` (iptables, OpenWrt 19.07–21.02).
- **Contrato / forma correta de chamar:** `is_fw3` (sem argumentos). Exit code `0` se `fw3`, `1` se `fw4`.
- **Chamadores reais e ordem:** 27 chamadas em `common.sh`, `hw-tune.sh`, `ark-firewall-guard`, `ark-hardware-tune`, `network_ipv6_mwan.sh`, `ezsetup.sh`, `sqm.sh`, `network.sh`, `doctor.sh`, `devices.sh`, `system.sh`.
- **Auditoria de engenharia:** Mesmo fork subshell `$()` em todas as 27 chamadas (`L1-P1-211`). Como o espaço de motores é estritamente binário (`fw4` | `fw3`), `! is_fw4` elimina o subshell completamente.
- **Confronto com upstream:** OpenWrt `firewall3` (19.07–21.02) vs `firewall4` (22.03–25.12).
- **Sugestão (Nota B — `L1-P1-211`):**
  - Problema: Subshell fork desnecessário em 27 pontos.
  - Antes (`common.sh:L227-L229`):
    ```sh
    is_fw3() {
    	[ "$(ark_firewall_engine)" = "fw3" ]
    }
    ```
  - Depois:
    ```sh
    is_fw3() {
    	! is_fw4
    }
    ```
  - Impacto: Zero subshells por chamada mantendo equivalência estrita.

### 18. `is_swconfig()` (`root/usr/lib/ark/common.sh:L231-L233`) — Nota: B
- **O que faz e papel arquitetural:** Detecta arquitetura legada de switch `swconfig` (vs DSA moderno no OpenWrt 21.02–25.12), controlando geração de VLANs (`config switch_vlan` vs `config device type 8021q`) e leitura de portas físicas.
- **Contrato / forma correta de chamar:** `is_swconfig` (sem argumentos). Exit code `0` se `swconfig` ativo, `1` se DSA/sem switch.
- **Chamadores reais e ordem:** **54 chamadas** (`common.sh:L2198,L2577,L2736,L3019,L3054,L3070`, `port_topology.sh` 11×, `network.sh` 15×, `network_ipv6_mwan.sh` 6×, `validation.sh:L165`).
- **Auditoria de engenharia:**
  - **Alto custo de CPU/MDIO em fast-path (`L1-P1-212`):** `swconfig dev switch0 show` abre socket Generic Netlink e faz dump completo de **todos os registradores de portas, VLANs e contadores MIB** do chip switch via barramento MDIO/SMI. Em `port_topology.sh` (chamado em polling de status de rede/portas!), `is_swconfig()` é invocado até **11 vezes na mesma requisição**, causando 11 forks + 11 dumps MDIO completos!
  - **Nome `switch0` fixo:** Em placas `swconfig` onde o switch tem nome diferente (ou multi-switch), testar `switch0` diretamente é menos portátil que `swconfig list`.
  - **Vazamento de `ARK_ROOT`:** Executa `swconfig` do host mesmo sob `ARK_ROOT`.
- **Confronto com upstream:** Verificado em `openwrt/openwrt` (`openwrt-24.10`) `package/network/config/swconfig/src/cli.c:L271,L312` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/swconfig/src/cli.c`): o subcomando `swconfig list` enumera switches registrados (`Found: switch0 - ...`) sem ler portas nem VLANs, sendo ordens de grandeza mais leve que `show`.
- **Sugestão (Nota B — `L1-P1-212`):**
  - Problema: 54 chamadas sem cache executando `swconfig dev switch0 show` (dump MDIO pesado).
  - Antes (`common.sh:L231-L233`):
    ```sh
    is_swconfig() {
    	command -v swconfig >/dev/null 2>&1 && swconfig dev switch0 show >/dev/null 2>&1
    }
    ```
  - Depois:
    ```sh
    is_swconfig() {
    	if [ -z "${_ARK_IS_SWCONFIG:-}" ] || [ "${_ARK_IS_SWCONFIG_ROOT:-__unset__}" != "${ARK_ROOT:-}" ]; then
    		_ARK_IS_SWCONFIG=0
    		if [ -z "${ARK_ROOT:-}" ] && command -v swconfig >/dev/null 2>&1 && \
    		   swconfig list 2>/dev/null | grep -q '^Found:'; then
    			_ARK_IS_SWCONFIG=1
    		fi
    		_ARK_IS_SWCONFIG_ROOT="${ARK_ROOT:-}"
    	fi
    	[ "$_ARK_IS_SWCONFIG" = "1" ]
    }
    ```
  - Impacto: Reduz de 11+ dumps MDIO/Netlink para 1 chamada leve `swconfig list` por processo RPC (economia direta de CPU e latência de polling em roteadores MIPS/ARM `swconfig`).

### 19. `ark_cpu_cores()` (`root/usr/lib/ark/common.sh:L235-L240`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o número de CPUs lógicas online do roteador (mínimo `1`).
- **Contrato / forma correta de chamar:** `ark_cpu_cores` (sem argumentos). Emite inteiro `>= 1` em stdout (sem `\n`), exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L280`, `root/usr/lib/ark/modules/doctor.sh:L2399`.
- **Auditoria de engenharia:**
  - Quirk menor (`L1-P2-212`): se `/proc/cpuinfo` existir mas não tiver linhas `^processor` (ex.: ambiente exótico/mock vazio), `grep -c` imprime `0` **e** retorna exit code `1`, acionando `|| echo 1`, resultando em `cores="0\n1"` (o `[ "$cores" -ge 1 ] 2>/dev/null || cores=1` na `L238` resgata para `1`, mas depende de erro sintático de `[`).
  - Ignora `ARK_ROOT` (`${ARK_ROOT:-}/proc/cpuinfo`).
- **Confronto com upstream:** No kernel Linux (`arch/{x86,arm,arm64,mips}/kernel/proc.c`), `/proc/cpuinfo` emite `processor\t: N` para cada CPU online em todas as arquiteturas suportadas pelo OpenWrt.
- **Sugestão (Nota A — `L1-P2-212`):**
  - Problema: `grep -c ... || echo 1` produz string multilinha `"0\n1"` quando há 0 matches, além de ignorar `ARK_ROOT`.
  - Antes (`common.sh:L235-L240`):
    ```sh
    ark_cpu_cores() {
    	local cores
    	cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
    	[ "$cores" -ge 1 ] 2>/dev/null || cores=1
    	printf '%s' "$cores"
    }
    ```
  - Depois:
    ```sh
    ark_cpu_cores() {
    	local cores
    	cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null)" || cores=1
    	[ "$cores" -ge 1 ] 2>/dev/null || cores=1
    	printf '%s' "$cores"
    }
    ```
  - Impacto: Evita erro oculto em `[` e respeita `ARK_ROOT`.

### 20. `ark_has_native_hw_queues()` (`root/usr/lib/ark/common.sh:L242-L285`) — Nota: B
- **O que faz e papel arquitetural:** Detecta SoCs com filas RX/DMA em hardware, PPE ou WED (MediaTek Filogic/MT7622/MT7623, Qualcomm IPQ/NSS/EDMA, Marvell MVNETA/MVPP2/Armada, NXP Layerscape/DPAA, Broadcom BCM49xx, Cavium Octeon e Realtek RTL93xx) ou NICs multi-queue reais, para decidir se `irqbalance` e RPS em software são redundantes.
- **Contrato / forma correta de chamar:** `ark_has_native_hw_queues` (sem argumentos). Exit code `0` se há filas nativas em hardware, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/sqm.sh:L2144`, `network.sh:L2035,L2268`, `ezsetup.sh:L1954`, `system_hardware_leds.sh:L1295`, `doctor.sh:L2396`.
- **Auditoria de engenharia:**
  - **Bug comprovado no fallback `ubus` (`L266`, `L1-P2-202`):** `ubus call system board` (sem flag `-S`) usa `blobmsg_format_json_indent(msg, true, 0)` (verificado em `openwrt/ubus` `cli.c:L93`), que formata `"target": "mediatek/filogic"` **com espaço após `:`**. O `grep -o '"target":"[^"]*"'` em `L266` **nunca casa** no OpenWrt real (código morto; só funcionaria com `ubus -S` ou `jsonfilter`).
  - **Tier 4 inclui interfaces virtuais (`L275-L279`):** O glob `/sys/class/net/*/queues/rx-1` não verifica se a interface possui dispositivo físico (`/sys/class/net/$dev/device`), podendo dar falso positivo em dispositivos virtuais multi-queue (`veth`, `virtio_net`, `dummy` com `numrxqueues > 1`).
  - **UUOC (`L255`):** `cat /proc/device-tree/compatible | tr '\0' ' '` forka `cat` desnecessariamente (`tr '\0' ' ' < /proc/device-tree/compatible`).
  - **Ignora `ARK_ROOT`** em todas as 4 camadas.
- **Confronto com upstream:** Verificado em `openwrt/ubus` (`master`) `cli.c:L93` (`https://raw.githubusercontent.com/openwrt/ubus/master/cli.c`): `blobmsg_format_json_indent(msg, true, simple_output ? -1 : 0)` emite espaço após `:` por padrão. A documentação do kernel `Documentation/networking/scaling.rst:L233-236` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/networking/scaling.rst`) confirma que em sistemas multi-queue/RSS, RPS em software é redundante.
- **Sugestão (Nota B — `L1-P2-202`):**
  - Problema: Fallback `ubus` quebrado por espaço após `:`, UUOC em `device-tree`, e tier 4 sem filtro de dispositivo físico.
  - Antes (`common.sh:L255, L265-L266, L275-L279`):
    ```sh
    dt_comp="$(cat /proc/device-tree/compatible 2>/dev/null | tr '\0' ' ' || true)"
    ...
    dist_target="$(grep 'DISTRIB_TARGET' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo '')"
    [ -n "$dist_target" ] || dist_target="$(ubus call system board 2>/dev/null | grep -o '"target":"[^"]*"' | cut -d'"' -f4 || echo '')"
    ...
    for rx_q in /sys/class/net/*/queues/rx-1; do
    	if [ -d "$rx_q" ]; then
    		q_cnt=$((q_cnt + 1))
    	fi
    done
    ```
  - Depois:
    ```sh
    dt_comp="$(tr '\0' ' ' < "${ARK_ROOT:-}/proc/device-tree/compatible" 2>/dev/null || true)"
    ...
    dist_target="$(sed -n "s/^DISTRIB_TARGET=['\"]\([^'\"]*\)['\"].*/\1/p" "${ARK_ROOT:-}/etc/openwrt_release" 2>/dev/null)"
    [ -n "$dist_target" ] || [ -n "${ARK_ROOT:-}" ] || dist_target="$(ubus call system board 2>/dev/null | jsonfilter -e '@.release.target' 2>/dev/null || true)"
    ...
    for rx_q in "${ARK_ROOT:-}"/sys/class/net/*/queues/rx-1; do
    	if [ -d "$rx_q" ] && [ -e "${rx_q%/queues/rx-1}/device" ]; then
    		q_cnt=$((q_cnt + 1))
    	fi
    done
    ```
  - Impacto: Corrige o fallback `ubus` (`@.release.target`), evita falso positivo em interfaces virtuais e reduz forks.

### 21. `ark_is_hub_mode()` (`root/usr/lib/ark/common.sh:L287-L293`) — Nota: B
- **O que faz e papel arquitetural:** Detecta se o dispositivo opera no perfil `hub` (switch/ponto intermediário gerenciado sem roteamento WAN nativo), lendo `equipe_dashboard.{general,mesh}.role` e `equipe_dashboard.{main,general}.network_mode`.
- **Contrato / forma correta de chamar:** `ark_is_hub_mode` (sem argumentos). Exit code `0` se modo `hub`, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system_hardware_leds.sh:L1207,L1239`, `devices.sh:L1041,L1228`, `doctor.sh:L540`.
- **Auditoria de engenharia:**
  - **Forks e isolamento (`L1-P1-213`):** Executa até 4 forks `uci -q get` por invocação e é frequentemente chamada imediatamente adjacente a `ark_is_satellite_or_ap()` (`devices.sh:L1041,L1228`, `doctor.sh:L540`, `system_hardware_leds.sh:L1207-L1209`), duplicando as exatas mesmas 4 leituras UCI (8+ forks consecutivos!). Além disso, ignora `ARK_ROOT` (`-c "${ARK_ROOT}/etc/config"`).
  - `SC2155` (`L288`, `L290`): `local var="$(...)"`.
- **Confronto com upstream:** Schemas UCI customizados do próprio ARK (`equipe_dashboard`); no OpenWrt `uci` aceita `-c <dir>` para isolamento de rootfs (`openwrt/uci` `cli.c`).
- **Sugestão (Nota B — `L1-P1-213`):**
  - Problema: Ignora `ARK_ROOT` e dispara 4 forks `uci` por chamada.
  - Antes (`common.sh:L287-L293`):
    ```sh
    ark_is_hub_mode() {
    	local role="$(uci -q get equipe_dashboard.general.role || uci -q get equipe_dashboard.mesh.role || true)"
    	[ "$role" = "hub" ] && return 0
    	local net_mode="$(uci -q get equipe_dashboard.main.network_mode || uci -q get equipe_dashboard.general.network_mode || true)"
    	[ "$net_mode" = "hub" ] && return 0
    	return 1
    }
    ```
  - Depois:
    ```sh
    ark_is_hub_mode() {
    	local role net_mode
    	role="$(_ark_nat_uci get equipe_dashboard.general.role || _ark_nat_uci get equipe_dashboard.mesh.role || true)"
    	[ "$role" = "hub" ] && return 0
    	net_mode="$(_ark_nat_uci get equipe_dashboard.main.network_mode || _ark_nat_uci get equipe_dashboard.general.network_mode || true)"
    	[ "$net_mode" = "hub" ]
    }
    ```
  - Impacto: Corrige `ARK_ROOT` e elimina `SC2155`; idealmente compartilhar um único `uci show equipe_dashboard` com `ark_is_satellite_or_ap()`.

### 22. `ark_is_satellite_or_ap()` (`root/usr/lib/ark/common.sh:L295-L311`) — Nota: B
- **O que faz e papel arquitetural:** Determina se o roteador está em modo Satélite Mesh, Ponto de Acesso (AP) ou Hub — usado para desativar diagnósticos/serviços exclusivos de gateway (DHCP LAN, UPnP, NAT, WAN6, SQM WAN).
- **Contrato / forma correta de chamar:** `ark_is_satellite_or_ap` (sem argumentos). Exit code `0` se satélite/AP/hub, `1` se roteador/gateway.
- **Chamadores reais e ordem:** **34 pontos** (`root/etc/hotplug.d/iface/55-ark-upnp-resync:L13`, `common.sh:L1108,L1719,L1837,L1957`, `doctor.sh` **16×**, `system_hardware_leds.sh` 4×, `devices.sh` 2×, `speedify.sh` 2×, `adblock.sh`, `sqm.sh`, `ezsetup.sh`, `network.sh`, `network_ipv6_mwan.sh`).
- **Auditoria de engenharia:**
  - **Vazamento de `ARK_ROOT` + tempestade de forks (`L1-P1-213`):**
    1. Faz até **7 forks `uci`** por chamada (4 em `equipe_dashboard`, 1 em `dhcp`, 2 em `network`). Em uma única execução de `doctor.sh`, onde é chamada 16 vezes, gera até **~112 forks `uci`** redundantes!
    2. **Ignora `ARK_ROOT` completamente**, mesmo sendo invocada por `ark_sanitize_upnp_config` (`L1108`), `ark_sanitize_wan6_config` (`L1719`), `ark_sanitize_lan_ipv6` (`L1837`) e `doctor.sh` — todos projetados para suportar `ARK_ROOT`! Em testes sandbox com `ARK_ROOT`, lê o `/etc/config/*` do host em vez do sandbox.
  - `SC2155` em `L296,L301,L306,L307,L308`.
- **Confronto com upstream:** A heurística fallback (`dhcp.lan.ignore=1` + `network.lan.gateway` ou `proto=dhcp`) corresponde exatamente ao guia oficial OpenWrt de Dumb AP (`https://openwrt.org/docs/guide-user/network/wifi/wifiextenders/bridgedap`).
- **Sugestão (Nota B — `L1-P1-213`):**
  - Problema: Até 7 forks `uci` × 16 chamadas em `doctor.sh` e ignorância de `ARK_ROOT`.
  - Antes (`common.sh:L295-L311`): 7 invocações diretas de `uci -q get` sem `-c "$ARK_ROOT/etc/config"`.
  - Depois: Usar `_ark_nat_uci` (promovido a `_ark_uci`) e cachear o resultado por chamada de `doctor.sh` (ou via `uci -c ... batch`/leitura única quando `role`/`net_mode` não estiverem em mutação):
    ```sh
    ark_is_satellite_or_ap() {
    	local role net_mode dhcp_ignore lan_gw lan_proto
    	role="$(_ark_nat_uci get equipe_dashboard.general.role || _ark_nat_uci get equipe_dashboard.mesh.role || true)"
    	case "$role" in
    		master|primary|gateway) return 1 ;;
    		secondary|satellite|hub) return 0 ;;
    	esac
    	net_mode="$(_ark_nat_uci get equipe_dashboard.main.network_mode || _ark_nat_uci get equipe_dashboard.general.network_mode || true)"
    	case "$net_mode" in
    		router) return 1 ;;
    		ap|hub) return 0 ;;
    	esac
    	dhcp_ignore="$(_ark_nat_uci get dhcp.lan.ignore || echo 0)"
    	lan_gw="$(_ark_nat_uci get network.lan.gateway || true)"
    	lan_proto="$(_ark_nat_uci get network.lan.proto || true)"
    	[ "$dhcp_ignore" = "1" ] && { [ -n "$lan_gw" ] || [ "$lan_proto" = "dhcp" ]; }
    }
    ```
  - Impacto: Corrige o vazamento de `ARK_ROOT` em 34 chamadores e prepara cache para eliminar ~100 forks no `doctor.sh`.

### 23. `ark_ap_uplink_dev()` (`root/usr/lib/ark/common.sh:L313-L339`) — Nota: C
- **O que faz e papel arquitetural:** Descobre a porta física de uplink de um roteador em modo AP/satélite (via rota default -> ARP/neigh -> FDB da bridge -> fallback `network.wan.device`/`br-lan`) e grava em cache `/tmp/ark-ap-uplink`.
- **Contrato / forma correta de chamar:** `ark_ap_uplink_dev` (sem argumentos). Emite o nome da interface em stdout (sem `\n`); exit code `0`.
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-traffic-history:L35` (daemon periódico!), `root/usr/lib/ark/modules/network.sh:L495` (RPC de status).
- **Auditoria de engenharia (`L1-P1-202`):**
  - **Cache permanente sem TTL/invalidação (`L315-L318`):** Se `ark_ap_uplink_dev()` rodar cedo no boot antes de o ARP/FDB do gateway popular, grava `br-lan` em `/tmp/ark-ap-uplink`. Como `/sys/class/net/br-lan` sempre existe, o cache **nunca expira até o próximo reboot**, mesmo após mover o cabo de uplink ou resolver ARP!
  - **Escrita não-atômica + risco de symlink race em `/tmp` (`L337`):** `printf '%s' "$uplink" > /tmp/ark-ap-uplink` trunca diretamente arquivo previsível em `/tmp` (pode entregar leitura vazia/parcial ao daemon concorrente `equipe-traffic-history` ou seguir symlink pré-existente). Além disso, `L317` não valida o nome lido de `$cached` antes de interpolá-lo em `/sys/class/net/$cached` (aceitaria `..` se corrompido).
  - **Bug de regex/substring em `/proc/net/arp` (`L324`):** `grep "$gw_ip " /proc/net/arp` trata `.` como curinga regex e não ancora início de linha (`10.0.0.1 ` casa `110.0.0.1 `!).
  - **Parsing frágil de `bridge fdb show` (`L326`):** `bridge fdb show | grep -i "$gw_mac" | awk '{print $3}'` pode retornar `br-lan` (`dev br-lan self permanent`) em vez da porta física escrava (`master br-lan`), e o utilitário `bridge` não vem instalado no OpenWrt padrão (requer pacote `ip-bridge`).
  - `SC2155` em `L330`. Ignora `ARK_ROOT`.
- **Confronto com upstream:** No Linux (`/proc/net/arp` gerado por `net/ipv4/arp.c`), a coluna `$1` é o endereço IP exato e `$4` é o MAC; no `iproute2` `bridge fdb show`, entradas da bridge local carregam `self permanent`, enquanto portas escravas carregam `master <bridge>`. Em OpenWrt padrão sem `ip-bridge`, `bridge` inexiste.
- **Sugestão (Nota C — `L1-P1-202`):**
  - Problema: Cache imortal, escrita não-atômica em `/tmp`, `grep` sem âncora em `/proc/net/arp` e FDB sem excluir `self`.
  - Antes (`common.sh:L315-L338`):
    ```sh
    	if [ -f /tmp/ark-ap-uplink ]; then
    		cached="$(cat /tmp/ark-ap-uplink 2>/dev/null)"
    		[ -n "$cached" ] && [ -d "/sys/class/net/$cached" ] && { printf '%s' "$cached"; return 0; }
    	fi
    	...
    		[ -n "$gw_mac" ] || gw_mac="$(grep "$gw_ip " /proc/net/arp 2>/dev/null | awk '{print $4}' | head -n 1)"
    		if [ -n "$gw_mac" ]; then
    			uplink="$(bridge fdb show 2>/dev/null | grep -i "$gw_mac" | awk '{print $3}' | head -n 1)"
    		fi
    	...
    	[ -n "$uplink" ] && printf '%s' "$uplink" > /tmp/ark-ap-uplink 2>/dev/null
    ```
  - Depois:
    ```sh
    	local cache_f="/tmp/ark-ap-uplink" now_ts c_ts
    	if [ -f "$cache_f" ] && [ ! -L "$cache_f" ]; then
    		read -r cached c_ts < "$cache_f" 2>/dev/null || cached=""
    		now_ts="$(date +%s 2>/dev/null || echo 0)"
    		case "$cached" in
    			''|*[!A-Za-z0-9_.-]*|.*|br-lan) ;;
    			*)
    				if [ -d "/sys/class/net/$cached" ] && [ "$((now_ts - ${c_ts:-0}))" -lt 300 ] 2>/dev/null; then
    					printf '%s' "$cached"; return 0
    				fi
    				;;
    		esac
    	fi
    	...
    		[ -n "$gw_mac" ] || gw_mac="$(awk -v ip="$gw_ip" '$1 == ip {print $4; exit}' /proc/net/arp 2>/dev/null)"
    		if [ -n "$gw_mac" ]; then
    			uplink="$(bridge fdb show 2>/dev/null | awk -v m="$gw_mac" 'tolower($1)==tolower(m) && $0 !~ /self/ {print $3; exit}')"
    		fi
    	...
    	if [ -n "$uplink" ] && [ "$uplink" != "br-lan" ]; then
    		printf '%s %s\n' "$uplink" "$(date +%s 2>/dev/null || echo 0)" > "${cache_f}.tmp.$$" 2>/dev/null && \
    			mv -f "${cache_f}.tmp.$$" "$cache_f" 2>/dev/null || rm -f "${cache_f}.tmp.$$"
    	fi
    ```
  - Impacto: Evita cache eterno de `br-lan`, elimina race/symlink em `/tmp` e corrige falsos matches em ARP/FDB.

### 24. `ark_language()` (`root/usr/lib/ark/common.sh:L341-L361`) — Nota: B
- **O que faz e papel arquitetural:** Resolve o idioma ativo da UI (`pt-br`, `en` ou `es`) consultando `equipe_dashboard.main.language` -> `luci.main.lang` -> `$LANG`/`$LC_ALL` -> default `pt-br`.
- **Contrato / forma correta de chamar:** `ark_language` (sem argumentos). Emite código de idioma em stdout (sem `\n`); exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/ezsetup.sh:L2065` — interpolado diretamente em JSON **sem `json_escape()`**: `printf '{"language":"%s",...' "$(ark_language)"`.
- **Auditoria de engenharia (`L1-P2-208`):**
  - **Validação ausente no retorno (`L342, L359`):** Se `equipe_dashboard.main.language` contiver um valor inesperado ou com aspas/quebras de linha (não `auto`), `ark_language()` o retorna cru para `ezsetup.sh:L2065`, podendo corromper o JSON da RPC `features`.
  - Ignora `ARK_ROOT` e tem `SC2155` em `L342, L344`.
- **Confronto com upstream:** `luci.main.lang` é a opção padrão do LuCI (`openwrt/luci` `modules/luci-base/root/etc/config/luci`).
- **Sugestão (Nota B — `L1-P2-208`):**
  - Problema: Falta whitelist dos 3 idiomas suportados e respeito a `ARK_ROOT`.
  - Antes (`common.sh:L341-L361`): retorna `$lang` arbitrário sem sanitização.
  - Depois:
    ```sh
    ark_language() {
    	local lang luci_lang sys_lang
    	lang="$(_ark_nat_uci get equipe_dashboard.main.language || true)"
    	if [ -z "$lang" ] || [ "$lang" = "auto" ]; then
    		luci_lang="$(_ark_nat_uci get luci.main.lang || true)"
    		case "$luci_lang" in
    			en*) lang="en" ;;
    			es*) lang="es" ;;
    			pt*) lang="pt-br" ;;
    			*)
    				sys_lang="${LANG:-${LC_ALL:-}}"
    				case "$sys_lang" in
    					en*) lang="en" ;;
    					es*) lang="es" ;;
    					*) lang="pt-br" ;;
    				esac
    				;;
    		esac
    	fi
    	case "$lang" in
    		pt-br|en|es) ;;
    		*) lang="pt-br" ;;
    	esac
    	printf '%s' "$lang"
    }
    ```
  - Impacto: Garante saída JSON-safe garantida para `ezsetup.sh:L2065` e compatibilidade com `ARK_ROOT`.

### 25. `installed()` (`root/usr/lib/ark/common.sh:L364-L421`) — Nota: C
- **O que faz e papel arquitetural:** Verifica se um pacote/recurso está instalado no roteador, respeitando o tombstone `equipe_dashboard.<key>.user_removed=1` e suportando fast-paths de arquivo + `apk`/`opkg`.
- **Contrato / forma correta de chamar:** `installed <pacote_ou_chave>`. Lê `ARK_ROOT`. Exit code `0` = instalado, `1` = não instalado/removido.
- **Chamadores reais e ordem:** `common.sh:L436`, `adblock.sh:L32`, `speedify.sh:L19,L525-526,L740`, `sqm.sh:L2143`, `storage_wol.sh:L197,L328`, `ezsetup.sh:L72,L76,L133,L143,L203,L205,L245,L252,L1252,L2454,L2461,L2469,L2474,L2479` (chamada em loops na RPC `features` e no `cleanup`).
- **Auditoria de engenharia (`L1-P1-210`):**
  - **16 subshells desnecessárias `(...)` (`SC2235`, `L393-L412`):** Todas as 16 ramificações do `case` usam `([ -f ... ] || [ -f ... ]) && return 0`, forkando um processo subshell completo em **cada chamada** a `installed()`, quando `{ [ -f ... ] || [ -f ... ]; } && return 0` faz o mesmo em **0 forks**! Em `ezsetup.sh` `features` (que verifica ~18 módulos + limpeza), isso desperdiça dezenas de forks por abertura do painel.
  - **Vazamento sistemático de `ARK_ROOT` (`L388, L393-L420`):**
    - `L388`: `uci -q get` ignora `ARK_ROOT`.
    - `L393-L412`: testa `${ARK_ROOT}/...` **OU** caminho absoluto do host (`/etc/config/sqm`, `/usr/sbin/zerotier-one`, `/usr/bin/wg`), dando falso positivo com arquivos do host!
    - `L414-L420`: `apk info -e "$1"`, `/usr/lib/opkg/info/$1.control` e `opkg status "$1"` ignoram `ARK_ROOT`.
  - **Fall-through para `apk`/`opkg` em chaves virtuais (`L396-L412`):** Ao contrário de `L392-L395` (que tem `return 1`), se `custom_qos` não existir, cai em `L414-L420` e forka `apk info -e custom_qos` ou `opkg status custom_qos` (pacote inexistente).
  - Falta guarda `[ -n "${1:-}" ] || return 1`.
- **Confronto com upstream:** `apk info -e <pkg>` é o comando oficial de consulta de pacote instalado no `apk-tools` v3 / OpenWrt 25.12 (`https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`); `/usr/lib/opkg/info/<pkg>.control` é o layout canônico do `opkg` no OpenWrt 19.07–24.10.
- **Sugestão (Nota C — `L1-P1-210`):**
  - Problema: 16 subshells `(...)` em hot-path e vazamento de `ARK_ROOT` para o host.
  - Antes (`common.sh:L393, L396, L414-L420`):
    ```sh
    ([ -f "${ARK_ROOT}/etc/init.d/$1" ] || [ -f "/etc/init.d/$1" ]) && return 0
    ...
    luci-app-sqm) ([ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || [ -f /usr/share/luci/menu.d/luci-app-sqm.json ]) && return 0 ;;
    ...
    if ark_has_apk; then
    	apk info -e "$1" >/dev/null 2>&1
    elif [ -d /usr/lib/opkg/info ]; then
    	[ -f "/usr/lib/opkg/info/$1.control" ] || [ -f "/usr/lib/opkg/info/$1.list" ]
    ```
  - Depois (trocar todos os `(...)` por `{ ...; }` e usar `local r="${ARK_ROOT:-}"` sem fallback ao host):
    ```sh
    local r="${ARK_ROOT:-}" _feat_key=""
    [ -n "${1:-}" ] || return 1
    ...
    if [ -n "$_feat_key" ] && [ "$(_ark_nat_uci get "equipe_dashboard.${_feat_key}.user_removed" 2>/dev/null)" = "1" ]; then
    	return 1
    fi
    case "$1" in
    	ark-hardware-tune|...|equipe-traffic-history)
    		[ -f "${r}/etc/init.d/$1" ] && return 0; return 1 ;;
    	luci-app-sqm)
    		{ [ -f "${r}/etc/config/sqm" ] || [ -f "${r}/usr/share/luci/menu.d/luci-app-sqm.json" ]; } && return 0 ;;
    	custom_qos)
    		{ [ -f "${r}/etc/config/qos_equipe" ] || { [ -z "$r" ] && command -v tc >/dev/null 2>&1; }; } && return 0; return 1 ;;
    	...
    esac
    if [ -n "$r" ]; then
    	[ -f "${r}/usr/lib/opkg/info/$1.control" ] || [ -f "${r}/usr/lib/opkg/info/$1.list" ]
    elif ark_has_apk; then
    	apk info -e "$1" >/dev/null 2>&1
    elif [ -d /usr/lib/opkg/info ]; then
    	[ -f "/usr/lib/opkg/info/$1.control" ] || [ -f "/usr/lib/opkg/info/$1.list" ]
    else
    	opkg status "$1" 2>/dev/null | grep -q '^Status:.* installed$'
    fi
    ```
  - Impacto: Elimina 16 subshell forks na detecção de módulos e isola 100% o sandbox `ARK_ROOT`.

### 26. `hidden()` (`root/usr/lib/ark/common.sh:L423-L425`) — Nota: B
- **O que faz e papel arquitetural:** Consulta se o card de uma feature foi ocultado pelo usuário em `equipe_dashboard.<key>.hidden`.
- **Contrato / forma correta de chamar:** `hidden <feature_key>`. Exit code `0` se `hidden == 1`, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/ezsetup.sh:L1169,L1215,L1286,L1312,L1341,L1397` (6 pontos na RPC `features`). Todos passam chave válida (`ark`, `zram`, `"$key"`).
- **Auditoria de engenharia (`L1-P2-208`):**
  - `SC2086` (`L424`): `$1` sem aspas em `uci -q get equipe_dashboard.$1.hidden` (word splitting/globbing se argumento vier malformado).
  - Ignora `ARK_ROOT`.
- **Confronto com upstream:** `uci get` padrão OpenWrt.
- **Sugestão (Nota B — `L1-P2-208`):**
  - Problema: `$1` sem aspas e ignora `ARK_ROOT`.
  - Antes (`common.sh:L423-L425`):
    ```sh
    hidden() {
    	[ "$(uci -q get equipe_dashboard.$1.hidden)" = 1 ]
    }
    ```
  - Depois:
    ```sh
    hidden() {
    	[ -n "${1:-}" ] && [ "$(_ark_nat_uci get "equipe_dashboard.$1.hidden")" = "1" ]
    }
    ```
  - Impacto: Segurança contra word splitting e isolamento `ARK_ROOT`.

### 27. `running()` (`root/usr/lib/ark/common.sh:L427-L445`) — Nota: D
- **O que faz e papel arquitetural:** Verifica se um serviço/daemon específico está atualmente em execução (`pidof`/`pgrep`/init.d `status`).
- **Contrato / forma correta de chamar:** `running <serviço>`. Exit code `0` = rodando, `1` = parado.
- **Chamadores reais e ordem:** `common.sh:L497,L503,L510,L534,L541,L545,L552,L562,L572` (9 pontos críticos dentro de `ark_feature_policy_drifted()`).
- **Auditoria de engenharia:**
  - **BUG P0 COMPROVADO (`L1-P0-201`) — FALSO POSITIVO EM `"not running"` E `"active with no instances"` (`L435`, `L440`)!**
    - Quando `pidof`/`pgrep` falha (serviço **parado**), `L435` (`ksmbd`) e `L440` (ramo `*`: `zerotier`, `speedify` e demais serviços `procd`) executam `"/etc/init.d/$1" status | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'`.
    - No OpenWrt (`procd.sh:_procd_status()`), um serviço **PARADO** imprime literalmente **`not running`** (exit code 5), e um serviço sem instâncias imprime **`active with no instances`**!
    - Teste real em `/bin/sh`:
      - `echo "not running" | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'` -> **EXIT 0 (TRUE!!)** (`[[:space:]]` casa o espaço antes de `running` e `$` casa o fim da linha!).
      - `echo "active with no instances" | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'` -> **EXIT 0 (TRUE!!)** (`^` casa início e `[[:space:]]` casa espaço após `active`!).
    - Consequência real: `running zerotier`, `running ksmbd`, `running speedify` retornam **`0` (RODANDO) quando o serviço está PARADO**! Como `ark_feature_policy_drifted()` chama `running()` para esses serviços, qualquer feature desabilitada pelo usuário é falsamente classificada como "drifted" em todo ciclo do `ark-doctor` e `ark-hardware-tune`, disparando `feature-toggle <feat> 0` e `stop`/`disable` em loop!
  - **Vazamento de `ARK_ROOT` e falta de validação de `$1` (`L429-L442`):** Quando `ARK_ROOT` está definido, `pidof`, `pgrep` e `/etc/init.d/$1` executam contra o host; `$1` não é sanitizado contra `../`.
- **Confronto com upstream:** Verificado diretamente em `openwrt/openwrt` (`openwrt-24.10`):
  - `package/system/procd/files/procd.sh:L572,L588-L595` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`): `_procd_status()` imprime `"active with no instances"` (L572), `"running"` (L588), `"running (N/M)"` (L591) ou **`"not running"`** (L594, return 5).
  - `package/base-files/files/etc/rc.common:L117,L189-L191` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`): scripts `USE_PROCD=1` expõem nativamente `/etc/init.d/<svc> running` (exit code `0` somente se instância estiver realmente rodando via `ubus`).
- **Sugestão (Nota D — `L1-P0-201`):**
  - Problema: Regex casa `"not running"` e `"active with no instances"` como serviço rodando.
  - Antes (`common.sh:L435, L438-L442`):
    ```sh
    ksmbd|ksmbd-server) pidof ksmbd.mountd >/dev/null 2>&1 || pgrep -x ksmbd.mountd >/dev/null 2>&1 || { [ -x "${ARK_ROOT}/etc/init.d/ksmbd" ] && "${ARK_ROOT}/etc/init.d/ksmbd" status 2>/dev/null | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'; } || { [ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd status 2>/dev/null | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'; } ;;
    ...
    *)
    	pidof "$1" >/dev/null 2>&1 || pgrep -x "$1" >/dev/null 2>&1 || {
    		[ -x "/etc/init.d/$1" ] && {
    			"/etc/init.d/$1" status 2>/dev/null | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'
    		}
    	}
    	;;
    ```
  - Depois:
    ```sh
    _ark_init_status_running() {
    	local script="$1" out
    	[ -x "$script" ] || return 1
    	"$script" running >/dev/null 2>&1 && return 0
    	out="$("$script" status 2>/dev/null)" || return 1
    	case "$out" in
    		*"not running"*|*"inactive"*|*"stopped"*|*"no instances"*) return 1 ;;
    		*running*|*active*) return 0 ;;
    	esac
    	return 1
    }
    ```
    (e validar `[ -n "${1:-}" ]` + `[ -z "${ARK_ROOT:-}" ]` para chamadas ao host `pidof`/`pgrep`/`/etc/init.d`).
  - Impacto: Corrige falso positivo P0 em todos os serviços `procd` parados e elimina falsos drifts contínuos no `ark-doctor`.

### 28. `ark_is_init_enabled()` (`root/usr/lib/ark/common.sh:L447-L457`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se um serviço OpenWrt está habilitado no boot (`/etc/rc.d/S*` ou `/etc/init.d/<svc> enabled`).
- **Contrato / forma correta de chamar:** `ark_is_init_enabled <nome_init>`. Lê `ARK_ROOT`. Exit code `0` = habilitado, `1` = desabilitado.
- **Chamadores reais e ordem:** `common.sh:L494,L500,L504,L511,L521,L522,L538,L542,L549,L553,L559,L563,L566,L569,L573,L576,L579,L582` (18 pontos em `ark_feature_policy_drifted()`).
- **Auditoria de engenharia (`L1-P1-209`):**
  - **Colisão de substring por glob `S*${svc}*` sem aspas (`L451, L454`, `SC2086`):**
    - `ls -1 /etc/rc.d/S*${svc}*` casa qualquer symlink que contenha `$svc` como substring! Exemplos concretos no OpenWrt:
      - `ark_is_init_enabled adblock` casa `/etc/rc.d/S95adblock-fast`!
      - `ark_is_init_enabled sqm` casa `/etc/rc.d/S99sqm-autorate`!
      - `ark_is_init_enabled zram` casa qualquer script contendo `zram` no nome!
  - **Fork desnecessário de `ls -1`:** Em BusyBox ash, um loop `for` sobre o glob exato `S[0-9][0-9]"$svc"` executa em **0 forks**.
- **Confronto com upstream:** Verificado em `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/etc/rc.common:L45-L60` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`): `enable()` cria exclusivamente `$IPKG_INSTROOT/etc/rc.d/S${START}${name}` (dois dígitos + nome exato do script, sem sufixo arbitrário).
- **Sugestão (Nota B — `L1-P1-209`):**
  - Problema: Glob `S*${svc}*` causa falsos positivos por colisão de nome e forka `ls`.
  - Antes (`common.sh:L447-L457`):
    ```sh
    ark_is_init_enabled() {
    	local svc="$1"
    	[ -n "$svc" ] || return 1
    	if [ -n "${ARK_ROOT:-}" ]; then
    		ls -1 "${ARK_ROOT}/etc/rc.d"/S*${svc}* >/dev/null 2>&1 && return 0
    		return 1
    	fi
    	ls -1 /etc/rc.d/S*${svc}* >/dev/null 2>&1 && return 0
    	[ -x "/etc/init.d/${svc}" ] && "/etc/init.d/${svc}" enabled >/dev/null 2>&1 && return 0
    	return 1
    }
    ```
  - Depois:
    ```sh
    ark_is_init_enabled() {
    	local svc="${1:-}" f
    	case "$svc" in ''|*[!/A-Za-z0-9_.-]*|*/*) return 1 ;; esac
    	for f in "${ARK_ROOT:-}/etc/rc.d"/S[0-9][0-9]"$svc"; do
    		[ -e "$f" ] || [ -L "$f" ] && return 0
    	done
    	[ -z "${ARK_ROOT:-}" ] && [ -x "/etc/init.d/${svc}" ] && "/etc/init.d/${svc}" enabled >/dev/null 2>&1 && return 0
    	return 1
    }
    ```
  - Impacto: Zero colisões de substring (`adblock` vs `adblock-fast`), zero forks de `ls`, e proteção contra path traversal.

### 29. `ark_clear_feature_user_disabled()` (`root/usr/lib/ark/common.sh:L461-L478`) — Nota: A
- **O que faz e papel arquitetural:** Implementa o guardrail `AL-ARK-021`: limpa `user_disabled=0`, marca `enabled=1`, remove `user_removed` e faz `uci commit equipe_dashboard` **antes** de subir um daemon, impedindo que `ark_post_upgrade_hygiene` desligue o serviço em paralelo.
- **Contrato / forma correta de chamar:** `ark_clear_feature_user_disabled <feature_key>`. Lê `ARK_ROOT`. Deve ser chamada sob `ark_mutation.lock` e **antes** de iniciar o serviço. Não invalida `/tmp/ark-features.cache` (responsabilidade do chamador). Exit code `0` sucesso, `1` erro UCI.
- **Chamadores reais e ordem:** 15 pontos em `sqm.sh:L2151`, `vpn.sh:L155,L319,L881,L899`, `wifi.sh:L1780,L1822`, `storage_wol.sh:L449`, `adblock.sh:L908,L1179`, `system.sh:L490,L1785,L2040`, `network.sh:L362`, `speedify.sh:L839`. Ordem correta (antes de subir o daemon) conforme `AL-ARK-021`.
- **Auditoria de engenharia:** Respeita `ARK_ROOT` com quoting seguro (suporta espaços no caminho!). Pequenas melhorias: (a) duplicação entre ramo `ARK_ROOT` e ramo padrão (5 linhas repetidas que poderiam usar `_ark_nat_uci`); (b) não valida `key` contra caracteres inválidos de UCI; (c) faz `uci commit equipe_dashboard` mesmo quando o estado já é `user_disabled=0` e `enabled=1` (escrita extra na flash em reativações repetidas).
- **Confronto com upstream:** `uci commit` no OpenWrt usa escrita atômica via arquivo temporário + `rename()` em `/etc/config/` (`openwrt/uci` `file.c:uci_file_commit`).
- **Sugestão (Nota A):**
  - Problema: Duplicação de ramos UCI e commit na flash quando já está limpo.
  - Antes (`common.sh:L461-L478`): 2 blocos idênticos de 5 chamadas `uci` com commit incondicional.
  - Depois:
    ```sh
    ark_clear_feature_user_disabled() {
    	local key="${1:-}"
    	case "$key" in ''|*[!A-Za-z0-9_]*) return 1 ;; esac
    	if [ "$(_ark_nat_uci get "equipe_dashboard.${key}.user_disabled" 2>/dev/null)" = "0" ] && \
    	   [ "$(_ark_nat_uci get "equipe_dashboard.${key}.enabled" 2>/dev/null)" = "1" ] && \
    	   [ -z "$(_ark_nat_uci get "equipe_dashboard.${key}.user_removed" 2>/dev/null)" ]; then
    		return 0
    	fi
    	_ark_nat_uci set "equipe_dashboard.${key}=feature" || return 1
    	_ark_nat_uci set "equipe_dashboard.${key}.user_disabled=0" || return 1
    	_ark_nat_uci set "equipe_dashboard.${key}.enabled=1" || return 1
    	_ark_nat_uci delete "equipe_dashboard.${key}.user_removed" 2>/dev/null || true
    	_ark_nat_uci commit equipe_dashboard || return 1
    }
    ```
  - Impacto: Evita desgaste desnecessário de flash NOR/NAND em toggles repetidos e elimina duplicação de código.

### 30. `ark_feature_policy_drifted()` (`root/usr/lib/ark/common.sh:L480-L586`) — Nota: C
- **O que faz e papel arquitetural:** Detecta se uma feature marcada como `user_disabled=1` ou `user_removed=1` voltou a ficar ativa/habilitada (ex.: após upgrade de pacote que reativa `/etc/rc.d/S*`).
- **Contrato / forma correta de chamar:** `ark_feature_policy_drifted <feature_key>`. Lê `ARK_ROOT`. Exit code `0` = sofreu drift (está ativa apesar de desabilitada pelo usuário), `1` = conforme política.
- **Chamadores reais e ordem:** `common.sh:L591` (`ark_get_drifted_features`), `root/usr/lib/ark/modules/ezsetup.sh:L462-L463`.
- **Auditoria de engenharia (`L1-P0-201`, `L1-P1-209`, `L1-P1-213`):**
  - **Herda o bug P0 de `running()` (`L497,L503,L510,L534,L541,L545,L552,L562,L572`):** Qualquer feature desabilitada cujo `/etc/init.d/<svc> status` retorne `"not running"` é marcada falsamente como drifted!
  - **Herda o bug de colisão de `ark_is_init_enabled()` (`L494..L582`):** `adblock` colide com `adblock-fast`.
  - **Vazamento de `ARK_ROOT` (`L525, L556`):** `[ -d "${ARK_ROOT}/sys/class/net/wg0" ] || [ -d /sys/class/net/wg0 ]` e `grep -q zram /proc/swaps || grep -q zram "${ARK_ROOT}/proc/swaps"` inspecionam o host mesmo com `ARK_ROOT` definido!
  - **Falso positivo de `pgrep -f 'AdGuardHome'` (`L514`):** Casa qualquer processo com a string `AdGuardHome` na linha de comando (contrasta com `detect_dns_blocker:L877`, que usa `pgrep -x`).
  - **WireGuard limitado a `wg0` (`L525-L531`):** Ignora interfaces WireGuard com outros nomes (ex.: `wg_client`).
  - **Omissão de `wol` e `htop`:** Listados por `ark_get_drifted_features()` (`L590`), mas ausentes no `case`, desperdiçando 4 forks `uci`.
- **Confronto com upstream:** Alinhado aos nomes de init scripts OpenWrt (`sqm`, `mwan3`, `nlbwmon`, `miniupnpd`, `adguardhome`, `adblock`, `zerotier`, `usteer`, `irqbalance`, `zram`, `ksmbd`), exceto pela dependência em `running()` e `ark_is_init_enabled()`.
- **Sugestão (Nota C):**
  - Problema: Herança de bugs de `running()`/`ark_is_init_enabled()`, vazamento de `ARK_ROOT` em `wg0`/`zram` e `pgrep -f` amplo.
  - Antes (`common.sh:L514, L525, L556`):
    ```sh
    if pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -x 'adguardhome' >/dev/null 2>&1; then
    ...
    if [ -d "${ARK_ROOT}/sys/class/net/wg0" ] || [ -d /sys/class/net/wg0 ]; then
    ...
    if grep -q zram /proc/swaps 2>/dev/null || grep -q zram "${ARK_ROOT}/proc/swaps" 2>/dev/null; then
    ```
  - Depois:
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && { pgrep -x 'AdGuardHome' >/dev/null 2>&1 || pgrep -x 'adguardhome' >/dev/null 2>&1; }; then
    ...
    if [ -d "${ARK_ROOT:-}/sys/class/net/wg0" ]; then
    ...
    if grep -q zram "${ARK_ROOT:-}/proc/swaps" 2>/dev/null; then
    ```
    (combinado com as correções em `running()` e `ark_is_init_enabled()`).
  - Impacto: Elimina falsos drifts em produção e vazamento de estado do host em sandboxes.

### 31. `ark_get_drifted_features()` (`root/usr/lib/ark/common.sh:L588-L600`) — Nota: B
- **O que faz e papel arquitetural:** Agrega em lista separada por vírgula todas as features com drift de política de usuário.
- **Contrato / forma correta de chamar:** `ark_get_drifted_features` (sem argumentos). Emite string `feat1, feat2` (ou vazio) em stdout (sem `\n`); exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L635` (`ark_check_post_upgrade_drift`), `common.sh:L706` (`ark_post_upgrade_hygiene`).
- **Auditoria de engenharia (`L1-P1-213`, `L1-P2-212`):**
  - **40+ forks `uci` em roteadores limpos (`L590-L591`):** Itera 20 chaves chamando `ark_feature_policy_drifted` (2 `uci get` cada = **40 forks `uci` mínimos**), mesmo quando NENHUMA feature tem `user_disabled=1` ou `user_removed=1`! Um único `uci show equipe_dashboard` filtrando seções com `user_disabled='1'` ou `user_removed='1'` reduz de 40+ forks para **1 fork**!
  - Inclui `wol` e `htop` (`L590`) que não têm tratamento em `ark_feature_policy_drifted()`.
- **Confronto com upstream:** `uci show <config>` lê o arquivo UCI uma única vez em memória (`openwrt/uci`).
- **Sugestão (Nota B — `L1-P1-213`):**
  - Problema: 40+ forks `uci` mesmo sem nenhuma feature desabilitada + chaves mortas `wol`/`htop`.
  - Antes (`common.sh:L588-L600`): loop fixo de 20 chaves chamando `uci get` 2× por chave.
  - Depois:
    ```sh
    ark_get_drifted_features() {
    	local key drifted="" candidates
    	candidates="$(_ark_nat_uci show equipe_dashboard 2>/dev/null | sed -n "s/^equipe_dashboard\.\([A-Za-z0-9_]*\)\.\(user_disabled\|user_removed\)='1'$/\1/p" | sort -u)"
    	for key in $candidates; do
    		if ark_feature_policy_drifted "$key"; then
    			drifted="${drifted:+${drifted}, }$key"
    		fi
    	done
    	printf '%s' "$drifted"
    }
    ```
  - Impacto: Reduz de 40+ forks `uci` para 1 fork no caso comum (boot/`ark-doctor`/`ark-hardware-tune`).

### 32. `ark_ensure_adguardhome_circuit_breaker()` (`root/usr/lib/ark/common.sh:L602-L630`) — Nota: B
- **O que faz e papel arquitetural:** Injeta guarda UCI ("ARK Router Circuit Breaker") em `start_service()` e `boot()` de `/etc/init.d/adguardhome`, garantindo que AdGuard Home nunca suba após upgrade se desabilitado pelo usuário em `equipe_perf`.
- **Contrato / forma correta de chamar:** `ark_ensure_adguardhome_circuit_breaker` (sem argumentos). Lê `ARK_ROOT`. Modifica `/etc/init.d/adguardhome` in-place via `.tmp` + `mv`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L738` (`ark_post_upgrade_hygiene`).
- **Auditoria de engenharia (`L1-P2-205`):**
  - **Vazamento de `ARK_ROOT` (`L604-L605`):** `[ -f "$adg_init" ] || adg_init="/etc/init.d/adguardhome"` altera o `/etc/init.d/adguardhome` **do host** se `ARK_ROOT` estiver definido mas sem `adguardhome` no sandbox!
  - **Temporário previsível e não limpo em falha (`L625`):** `${adg_init}.tmp` não inclui `$$`, não é removido se `awk` falhar (`|| rm -f`), e não verifica se o marcador `ARK Router Circuit Breaker` foi realmente inserido (se o formato de `start_service()` mudar no upstream, sobrescreverá o arquivo na flash a cada execução sem jamais inserir o marcador!).
  - `chmod 755` em `L626` garante executabilidade (bom).
- **Confronto com upstream:** Verificado em `openwrt/packages` (`openwrt-24.10`) `net/adguardhome/files/adguardhome.init:L12-L21` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`): o script oficial define exatamente `boot() {` (L12) e `start_service() {` (L17), confirmando que os padrões `awk` casam na versão 24.10.
- **Sugestão (Nota B — `L1-P2-205`):**
  - Problema: Vazamento de `ARK_ROOT`, `.tmp` sem PID/cleanup e sem verificação pós-`awk`.
  - Antes (`common.sh:L603-L606, L625-L627`):
    ```sh
    local adg_init="${ARK_ROOT}/etc/init.d/adguardhome"
    [ -f "$adg_init" ] || [ -f /etc/init.d/adguardhome ] || return 0
    [ -f "$adg_init" ] || adg_init="/etc/init.d/adguardhome"
    ...
    ' "$adg_init" > "${adg_init}.tmp" && mv -f "${adg_init}.tmp" "$adg_init"
    chmod 755 "$adg_init" 2>/dev/null || true
    ```
  - Depois:
    ```sh
    local adg_init="${ARK_ROOT:-}/etc/init.d/adguardhome" tmp_f
    [ -f "$adg_init" ] || return 0
    if ! grep -q 'ARK Router Circuit Breaker' "$adg_init" 2>/dev/null; then
    	tmp_f="${adg_init}.tmp.$$"
    	if awk '...' "$adg_init" > "$tmp_f" && grep -q 'ARK Router Circuit Breaker' "$tmp_f"; then
    		chmod 755 "$tmp_f" 2>/dev/null || true
    		mv -f "$tmp_f" "$adg_init"
    	else
    		rm -f "$tmp_f" 2>/dev/null || true
    		return 1
    	fi
    fi
    ```
  - Impacto: Protege o host em testes `ARK_ROOT`, evita loop de reescrita em flash e previne arquivo `.tmp` órfão em `/etc/init.d/`.

### 33. `ark_check_post_upgrade_drift()` (`root/usr/lib/ark/common.sh:L632-L691`) — Nota: B
- **O que faz e papel arquitetural:** Audita (somente leitura) 5 vetores de drift pós-upgrade: features reativadas, controller `mwan3.lua` órfão em OpenWrt ucode puro, ausência do circuit breaker do AdGuard, ausência de `luci.themes.ARK`, e resíduos `.apk-new`/`-opkg`.
- **Contrato / forma correta de chamar:** `ark_check_post_upgrade_drift [nome_var_saida]`. Lê `ARK_ROOT`. Grava resumo legível na variável nomeada em `$1` (via `eval`). Exit code `0` = limpo (sem drift), `1` = drift detectado.
- **Chamadores reais e ordem:** `common.sh:L697` (`ark_post_upgrade_hygiene check`), `root/usr/lib/ark/modules/doctor.sh:L2628` (espera `0 = limpo`, `1 = drift` — contrato correto).
- **Auditoria de engenharia (`L1-P2-206`):**
  - **`eval` sem validação de identificador (`L688`):** `eval "$_out_var=\"\$_drift\""` — embora os chamadores atuais passem literais (`dummy`, `_drift_info`), um nome inválido em `$1` causaria injeção de comandos no shell.
  - **Vazamento de `ARK_ROOT` (`L641, L643, L653, L663`):** Testa arquivos do host quando `ARK_ROOT` está definido.
  - **Subshells `SC2235` (`L641, L643`), `[ ... -o ... ]` obsoleto `SC2166` (`L663`) e `SC2155` (`L635, L662`).**
- **Confronto com upstream:** OpenWrt 23.05+ migrou LuCI para `ucode` (`luci-mod-system`/`luci-lua-runtime` opcional; OpenWrt 25.12 remove Lua por padrão); `apk` cria `*.apk-new` e `opkg` cria `*-opkg` para conffiles modificados (`openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`).
- **Sugestão (Nota B — `L1-P2-206`):**
  - Problema: `eval` sem whitelist de identificador, vazamento `ARK_ROOT`, subshells `(...)` e `-o` obsoleto.
  - Antes (`common.sh:L641-L643, L663, L687-L689`):
    ```sh
    ([ -x "${ARK_ROOT}/usr/bin/lua" ] || [ -x /usr/bin/lua ]) && has_lua=1
    ...
    if [ -f "${ARK_ROOT}/etc/config/luci" -o -f /etc/config/luci ] && ...
    ...
    if [ -n "$_out_var" ]; then
    	eval "$_out_var=\"\$_drift\""
    fi
    ```
  - Depois:
    ```sh
    local r="${ARK_ROOT:-}"
    [ -x "${r}/usr/bin/lua" ] && has_lua=1
    [ -f "${r}/usr/lib/lua/luci/controller/mwan3.lua" ] && orphan_lua=1
    ...
    if [ -f "${r}/etc/config/luci" ] && [ "$ark_theme" != "/luci-static/ark" ]; then
    ...
    case "$_out_var" in
    	[A-Za-z_][A-Za-z0-9_]*) eval "$_out_var=\"\$_drift\"" ;;
    esac
    ```
  - Impacto: Blinda `eval` contra injeção, isola `ARK_ROOT` e remove subshells/sintaxe obsoleta.

### 34. `ark_post_upgrade_hygiene()` (`root/usr/lib/ark/common.sh:L693-L784`) — Nota: D
- **O que faz e papel arquitetural:** Reconcilia automaticamente os 5 vetores de drift pós-upgrade (reativação de serviços desabilitados, `mwan3.lua` órfão, circuit breaker AdGuard, tema ARK em `luci`, resíduos `.apk-new`/`-opkg` e `99-ark-conntrack-max.conf`), respeitando o guardrail `AL-ARK-021`.
- **Contrato / forma correta de chamar:** `ark_post_upgrade_hygiene [fix|check]`. Lê `ARK_ROOT` e `ARK_MUTATION_LOCK_HELD`. Em `mode=check` retorna exit code de `ark_check_post_upgrade_drift`; em `mode=fix` retorna `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L428`, `root/usr/lib/ark/modules/doctor.sh:L2632`, `root/usr/lib/ark/modules/ezsetup.sh:L2438`, `tests/test_hardware_tune.py:L1692`, `tests/test_post_upgrade_safeguards.py:L246`.
  - **Discrepância de chamador:** `ezsetup.sh:L2437-L2439` faz `ark_post_upgrade_hygiene "${2:-fix}"; echo ok` — ao invocar `post-upgrade-hygiene check`, o exit code `1` de drift é descartado e o comando imprime `ok` com exit `0`!
- **Auditoria de engenharia:**
  - **BUG P0 DE DESTRUIÇÃO POR WILDCARD + VAZAMENTO DE `ARK_ROOT` (`L1-P0-203`):**
    1. `L720`: `rm -f "${ARK_ROOT}/etc/rc.d"/*"$_d_feat"* /etc/rc.d/*"$_d_feat"*` e `L749`: `rm -f "${ARK_ROOT}/etc/rc.d"/*adguardhome* /etc/rc.d/*adguardhome*` e `L732-L733`: `rm -rf ... /tmp/luci-modulecache` **apagam arquivos reais no `/` do host mesmo quando `ARK_ROOT` está definido!** O mesmo ocorre nos `elif [ -x /etc/init.d/... ]` de `L710-L711`, `L716-L718`, `L729` e `L745-L747`.
    2. **Glob de substring `*"$_d_feat"*` (`L720`) apaga symlinks alheios e erra os próprios nomes!** Se `_d_feat="adblock"`, `rm -f /etc/rc.d/*adblock*` apaga `/etc/rc.d/S95adblock-fast`! Ao mesmo tempo, para chaves cujo init script tem outro nome (`hardware_tune` -> `ark-hardware-tune`, `firewall_guard` -> `ark-firewall-guard`, `upnp` -> `miniupnpd`, `history` -> `equipe-traffic-history`, `speedify` -> `ark-speedify`, `autowan` -> `ark-autowan`, `clock_preserver` -> `ark-clock-preserver`, `safe_shutdown` -> `ark-safe-shutdown`), `L713-L720` procura `/etc/init.d/hardware_tune` e `/etc/rc.d/*hardware_tune*`, que **não existem**, falhando em parar/desabilitar o serviço se `equipe-dashboard-control` falhar!
  - **Lock órfão bloqueia reconciliação (`L705`, `L1-P2-207`):** `[ ! -d "${ARK_ROOT}/tmp/ark_mutation.lock" ]` não verifica se o PID em `ark_mutation.lock/pid` ainda está vivo (ao contrário de `equipe-dashboard-control:L30-L35`); um `SIGKILL`/OOM deixa o lock preso e silencia o bloco 1 até que outra mutação o limpe.
  - `L753`: `SC2166` (`[ -f ... -o -f ... ]`).
- **Confronto com upstream:** `rc.common:disable()` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`, L39–L43) remove estritamente `S??$name` e `K??$name` (nunca `*$name*`).
- **Sugestão (Nota D — `L1-P0-203`, `L1-P2-207`):**
  - Problema: `rm -f /etc/rc.d/*$_d_feat*` apaga arquivos do host sob `ARK_ROOT`, colide por substring e não mapeia chaves para o nome real do init script.
  - Antes (`common.sh:L705-L722`):
    ```sh
    	if [ ! -d "${ARK_ROOT}/tmp/ark_mutation.lock" ] || [ "${ARK_MUTATION_LOCK_HELD:-0}" = "1" ]; then
    		for _d_feat in $(ark_get_drifted_features | tr ',' ' '); do
    			...
    			if [ -x "${ARK_ROOT}/etc/init.d/$_d_feat" ]; then
    				...
    			elif [ -x "/etc/init.d/$_d_feat" ]; then
    				...
    			fi
    			rm -f "${ARK_ROOT}/etc/rc.d"/*"$_d_feat"* /etc/rc.d/*"$_d_feat"* 2>/dev/null || true
    		done
    	fi
    ```
  - Depois:
    ```sh
    	local r="${ARK_ROOT:-}" _lock_alive=0 _lpid="" _svc_name=""
    	if [ "${ARK_MUTATION_LOCK_HELD:-0}" != "1" ] && [ -d "${r}/tmp/ark_mutation.lock" ]; then
    		read -r _lpid < "${r}/tmp/ark_mutation.lock/pid" 2>/dev/null || _lpid=""
    		case "$_lpid" in ''|*[!0-9]*) _lpid="" ;; esac
    		[ -n "$_lpid" ] && [ -z "$r" ] && kill -0 "$_lpid" 2>/dev/null && _lock_alive=1
    		[ -n "$r" ] && _lock_alive=1
    	fi
    	if [ "$_lock_alive" = "0" ]; then
    		for _d_feat in $(ark_get_drifted_features | tr ',' ' '); do
    			[ -n "$_d_feat" ] || continue
    			[ -x "${r}/usr/sbin/equipe-dashboard-control" ] && \
    				"${r}/usr/sbin/equipe-dashboard-control" feature-toggle "$_d_feat" 0 >/dev/null 2>&1 || true
    			case "$_d_feat" in
    				upnp) _svc_name="miniupnpd" ;;
    				speedify) _svc_name="ark-speedify" ;;
    				history) _svc_name="equipe-traffic-history" ;;
    				hardware_tune) _svc_name="ark-hardware-tune" ;;
    				firewall_guard) _svc_name="ark-firewall-guard" ;;
    				autowan) _svc_name="ark-autowan" ;;
    				clock_preserver) _svc_name="ark-clock-preserver" ;;
    				safe_shutdown) _svc_name="ark-safe-shutdown" ;;
    				*) _svc_name="$_d_feat" ;;
    			esac
    			if [ -x "${r}/etc/init.d/$_svc_name" ]; then
    				"${r}/etc/init.d/$_svc_name" stop >/dev/null 2>&1 || true
    				"${r}/etc/init.d/$_svc_name" disable >/dev/null 2>&1 || true
    			fi
    			rm -f "${r}/etc/rc.d"/[SK][0-9][0-9]"$_svc_name" 2>/dev/null || true
    		done
    	fi
    ```
  - Impacto: Impede deleção de symlinks alheios e do host sob `ARK_ROOT`, resolve mapeamento correto dos 8 serviços com prefixo/hífen e ignora locks mortos.

### 35. `ark_current_version()` (`root/usr/lib/ark/common.sh:L787-L795`) — Nota: A
- **O que faz e papel arquitetural:** Retorna a versão instalada do ARK Router lendo `/usr/share/ark-router/VERSION` com fallback para a constante `ARK_ROUTER_VERSION` (`2.2.31`).
- **Contrato / forma correta de chamar:** `ark_current_version` (sem argumentos). Lê `ARK_ROOT` e `ARK_ROUTER_VERSION`. Emite versão em stdout; exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/ezsetup.sh:L814,L2114,L2253,L2307`.
- **Auditoria de engenharia (`L1-P2-212`):** `L790` faz fallback para `/usr/share/ark-router/VERSION` do host mesmo quando `ARK_ROOT` está definido; e `cat` gera 1 fork além de emitir `\n` final (ao contrário do `printf '%s'` em `L793`).
- **Confronto com upstream:** N/A (metadado interno do pacote ARK Router instalado pelo `Makefile`).
- **Sugestão (Nota A — `L1-P2-212`):**
  - Problema: Fallback para arquivo do host sob `ARK_ROOT` e fork de `cat`.
  - Antes (`common.sh:L787-L795`):
    ```sh
    ark_current_version() {
    	if [ -f "${ARK_ROOT}/usr/share/ark-router/VERSION" ]; then
    		cat "${ARK_ROOT}/usr/share/ark-router/VERSION" 2>/dev/null
    	elif [ -f "/usr/share/ark-router/VERSION" ]; then
    		cat /usr/share/ark-router/VERSION 2>/dev/null
    	else
    		printf '%s' "$ARK_ROUTER_VERSION"
    	fi
    }
    ```
  - Depois:
    ```sh
    ark_current_version() {
    	local v="" vf="${ARK_ROOT:-}/usr/share/ark-router/VERSION"
    	if [ -r "$vf" ] && read -r v < "$vf" 2>/dev/null && [ -n "$v" ]; then
    		printf '%s' "$v"
    	else
    		printf '%s' "$ARK_ROUTER_VERSION"
    	fi
    }
    ```
  - Impacto: 0 forks, isolamento `ARK_ROOT` e formato consistente sem `\n`.

### 36. `ark_update_repo()` (`root/usr/lib/ark/common.sh:L797-L799`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o repositório GitHub (`owner/repo`) configurado para OTA em `equipe_dashboard.update.repo`, com fallback para `ARK_UPDATE_REPO_DEFAULT` (`Despensativo/ark-router`).
- **Contrato / forma correta de chamar:** `ark_update_repo` (sem argumentos). Emite `owner/repo` em stdout; exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/ezsetup.sh:L781,L799,L815,L2115,L2190`.
- **Auditoria de engenharia (`L1-P2-212`):** Ignora `ARK_ROOT` e não valida se o valor vindo do UCI obedece ao formato estrito `owner/repo` antes de ser interpolado em URLs da API do GitHub em `ezsetup.sh`.
- **Confronto com upstream:** Convenção de slug de repositório GitHub (`[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+`).
- **Sugestão (Nota A — `L1-P2-212`):**
  - Problema: Falta validação do slug `owner/repo` e isolamento `ARK_ROOT`.
  - Antes (`common.sh:L797-L799`):
    ```sh
    ark_update_repo() {
    	uci -q get equipe_dashboard.update.repo 2>/dev/null || printf '%s' "$ARK_UPDATE_REPO_DEFAULT"
    }
    ```
  - Depois:
    ```sh
    ark_update_repo() {
    	local repo
    	repo="$(_ark_nat_uci get equipe_dashboard.update.repo 2>/dev/null || true)"
    	case "$repo" in
    		*/*/*|*[!A-Za-z0-9_./-]*|/*|*/|'') repo="$ARK_UPDATE_REPO_DEFAULT" ;;
    		*/*) ;;
    		*) repo="$ARK_UPDATE_REPO_DEFAULT" ;;
    	esac
    	printf '%s' "$repo"
    }
    ```
  - Impacto: Previne injeção de path/query na URL OTA se o UCI for corrompido.

### 37. `normalize_version()` (`root/usr/lib/ark/common.sh:L801-L803`) — Nota: A
- **O que faz e papel arquitetural:** Remove prefixo `v` e sufixos não numéricos (`-rc1`, `+build`) de uma string semver para comparação numérica.
- **Contrato / forma correta de chamar:** `normalize_version <string_versao>`. Emite versão limpa em stdout (sem `\n`); exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/ezsetup.sh:L471,L832,L2213,L2255`.
- **Auditoria de engenharia (`L1-P2-212`):** Correto e seguro (`printf '%s'`). Forka `sed` quando expansão POSIX nativa (`v="${1#v}"; v="${v%%[!0-9.]*}"`) entrega resultado idêntico com **0 forks** (validado em `/bin/sh`: `v2.2.31-rc1` -> `2.2.31`).
- **Confronto com upstream:** POSIX Shell Command Language §2.6.2 (Parameter Expansion `${var#pat}` / `${var%%pat}`), suportado em BusyBox ash desde OpenWrt 19.07.
- **Sugestão (Nota A — `L1-P2-212`):**
  - Problema: Fork evitável de `sed`.
  - Antes (`common.sh:L801-L803`):
    ```sh
    normalize_version() {
    	printf '%s' "$1" | sed 's/^v//; s/[^0-9.].*$//'
    }
    ```
  - Depois:
    ```sh
    normalize_version() {
    	local v="${1:-}"
    	v="${v#v}"
    	v="${v%%[!0-9.]*}"
    	printf '%s' "$v"
    }
    ```
  - Impacto: Zero forks na comparação de versões OTA.

### 38. `ark_acquire_lock()` (`root/usr/lib/ark/common.sh:L809-L831`) — Nota: D
- **O que faz e papel arquitetural:** Implementa um lock exclusivo baseado em `mkdir` com detecção de stale lock por PID em `ARK_LOCK_DIR/<nome>.lock.d`.
- **Contrato / forma correta de chamar:** `ark_acquire_lock [lockname]` (default `ark_operation`). Lê `ARK_LOCK_DIR`. Deve ser pareado com `ark_release_lock`. Exit code `0` = lock adquirido, `1` = timeout.
- **Chamadores reais e ordem:** **CÓDIGO MORTO — 0 chamadores em todo o repositório** (`rg -w ark_acquire_lock root/ src/ tests/ scripts/` retorna apenas a própria definição `common.sh:L809`). O sistema real usa `ark_try_lock_dir()` / `ark_acquire_mutation_lock()` (`L3480–L3575`).
- **Auditoria de engenharia — MÚLTIPLOS BUGS P0 COMPROVADOS (`L1-P0-202`):**
  1. **Deadlock permanente se crashar entre `mkdir` (`L815`) e `echo $$ > pid` (`L816`):** Se o processo sofrer `SIGKILL`/OOM logo após `mkdir`, o diretório `${_lockfile}.d` fica criado **sem o arquivo `pid`**. A checagem de stale lock (`L820`: `if [ -f "${_lockfile}.d/pid" ]`) será sempre falsa -> **deadlock eterno** sem fallback por `mtime`/idade!
  2. **Corrida TOCTOU que quebra exclusão mútua (`L822-L824`):** Processos B e C detectam PID morto `$_holder` ao mesmo tempo. B executa `rm -rf "${_lockfile}.d"`, ganha o `mkdir` (`L815`) e entra na seção crítica. Em seguida, C (preemptado entre `L822` e `L823`) executa `rm -rf "${_lockfile}.d"` — **apagando o lock ativo de B**! Processo D então adquire o lock simultaneamente com B -> **duas mutações simultâneas!**
  3. **Reuso de PID (PID wraparound):** Testa somente `kill -0 "$_holder"`, sem conferir tempo de vida nem comando em `/proc/$_holder/cmdline`.
  4. **Espera bloqueante de 50 segundos no OpenWrt padrão (`L827` — verificado upstream!):** `sleep 0.1 2>/dev/null || sleep 1` sempre falha em `sleep 0.1` porque `BUSYBOX_DEFAULT_FLOAT_DURATION=n` no OpenWrt 19.07, 24.10 e 25.12! Assim, `50` tentativas × `1 s` = **50 segundos bloqueados**, excedendo o timeout padrão de 30 s do `rpcd`/ubus do LuCI!
  5. **Path traversal em `$_lockname` (`L812`):** `ark_acquire_lock "../../tmp/x"` conduz `rm -rf` a caminhos arbitrários.
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/utils/busybox/Config-defaults.in`: `BUSYBOX_DEFAULT_FLOAT_DURATION=n` em `openwrt-19.07` (`L181`), `openwrt-24.10` (`L187`) e `openwrt-25.12` (`L190`); `mirror/busybox` `libbb/duration.c:L84-L88` (`https://raw.githubusercontent.com/mirror/busybox/master/libbb/duration.c`) aborta imediatamente com erro ao receber `"0.1"` sem `ENABLE_FLOAT_DURATION`.
  - **Enquanto isso, `BUSYBOX_DEFAULT_FLOCK=y` está habilitado por padrão em 19.07 (`L1538`), 24.10 (`L1592`) e 25.12 (`L1598`)!** `flock(2)` é gerenciado pelo kernel e liberado atomicamente na morte do processo (zero stale lock, zero TOCTOU).
- **Sugestão (Nota D — `L1-P0-202`):**
  - Problema: Deadlock sem `pid`, corrida TOCTOU no `rm -rf`, espera de 50 s e código morto duplicando `ark_try_lock_dir()`.
  - Antes (`common.sh:L809-L831`): implementação `mkdir` vulnerável a TOCTOU + `sleep 0.1 || sleep 1` (50 s).
  - Depois (remover se obsoleta ou delegar a `ark_try_lock_dir()` com sanitização e remoção atômica via `mv` + limite de timeout compatível com RPC; para locks de longa duração, preferir `flock -w 5`):
    ```sh
    ark_acquire_lock() {
    	local _lockname="${1:-ark_operation}" _lockdir _tries=0 _holder _stale
    	case "$_lockname" in ''|*[!A-Za-z0-9_.-]*|.*|*/*) return 1 ;; esac
    	_lockdir="${ARK_LOCK_DIR}/${_lockname}.lock.d"
    	while [ "$_tries" -lt 10 ]; do
    		if mkdir "$_lockdir" 2>/dev/null; then
    			printf '%s\n' "$$" > "${_lockdir}/pid.tmp.$$" && mv -f "${_lockdir}/pid.tmp.$$" "${_lockdir}/pid"
    			return 0
    		fi
    		if [ -r "${_lockdir}/pid" ]; then
    			read -r _holder < "${_lockdir}/pid" 2>/dev/null || _holder=""
    			case "$_holder" in ''|*[!0-9]*) _holder="" ;; esac
    			if [ -n "$_holder" ] && ! kill -0 "$_holder" 2>/dev/null; then
    				_stale="${_lockdir}.stale.$$"
    				mv "$_lockdir" "$_stale" 2>/dev/null && rm -rf "$_stale" 2>/dev/null || true
    				continue
    			fi
    		elif [ -d "$_lockdir" ] && [ -n "$(find "$_lockdir" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
    			_stale="${_lockdir}.stale.$$"
    			mv "$_lockdir" "$_stale" 2>/dev/null && rm -rf "$_stale" 2>/dev/null || true
    			continue
    		fi
    		sleep 1
    		_tries=$((_tries + 1))
    	done
    	return 1
    }
    ```
  - Impacto: Elimina TOCTOU (rename atômico `mv` antes de `rm -rf` garante que só 1 competidor limpa o lock morto), elimina deadlock sem `pid` e reduz teto para 10 s (compatível com ubus/rpcd).

### 39. `ark_release_lock()` (`root/usr/lib/ark/common.sh:L833-L838`) — Nota: C
- **O que faz e papel arquitetural:** Libera o lock de diretório criado por `ark_acquire_lock()`.
- **Contrato / forma correta de chamar:** `ark_release_lock [lockname]`. Lê `ARK_LOCK_DIR`. Exit code `0`.
- **Chamadores reais e ordem:** **CÓDIGO MORTO — 0 chamadores em todo o repositório** (`rg -w ark_release_lock` retorna apenas `common.sh:L833`).
- **Auditoria de engenharia (`L1-P0-202`):**
  - **Remoção sem verificação de propriedade (`L837`):** Executa `rm -rf "${_lockfile}.d"` cegamente sem conferir se `pid == $$`! Se usada em `trap EXIT` após timeout de `ark_acquire_lock`, destrói o lock ativo de outro processo.
  - **Path traversal em `$_lockname`:** Sem validação de nome antes de `rm -rf`.
- **Confronto com upstream:** Boas práticas POSIX de lockfile (verificar ownership antes de unlink/rmdir).
- **Sugestão (Nota C — `L1-P0-202`):**
  - Problema: `rm -rf` incondicional sem checar se o processo atual detém o lock.
  - Antes (`common.sh:L833-L838`):
    ```sh
    ark_release_lock() {
    	local _lockname _lockfile
    	_lockname="${1:-ark_operation}"
    	_lockfile="${ARK_LOCK_DIR}/${_lockname}.lock"
    	rm -rf "${_lockfile}.d" 2>/dev/null || true
    }
    ```
  - Depois:
    ```sh
    ark_release_lock() {
    	local _lockname="${1:-ark_operation}" _lockdir _holder=""
    	case "$_lockname" in ''|*[!A-Za-z0-9_.-]*|.*|*/*) return 1 ;; esac
    	_lockdir="${ARK_LOCK_DIR}/${_lockname}.lock.d"
    	[ -r "${_lockdir}/pid" ] && read -r _holder < "${_lockdir}/pid" 2>/dev/null || true
    	[ "$_holder" = "$$" ] && rm -rf "$_lockdir" 2>/dev/null || true
    }
    ```
  - Impacto: Impede destruição acidental de lock pertencente a outro PID.

### 40. `ez_backup()` (`root/usr/lib/ark/common.sh:L840-L869`) — Nota: D
- **O que faz e papel arquitetural:** Cria snapshot `.tar.gz` em `/tmp` com 11 arquivos UCI essenciais antes de alterações arriscadas (EZ Setup, WAN, LAN, Wi-Fi, Speedify), mantém os 3 backups mais recentes e registra o caminho via `ez_set backup`.
- **Contrato / forma correta de chamar:** `ez_backup` (sem argumentos). Lê `ARK_ROOT`. Deve ser chamada sob `ark_mutation.lock`. Emite caminho do arquivo `.tar.gz` em stdout (sem `\n`); exit code `0` sucesso, `1` falha. Nota: `ez_set backup "$file"` em `L867` NÃO faz `uci commit equipe_dashboard` (e `ez_set` em `L2672` ignora `ARK_ROOT`).
- **Chamadores reais e ordem:** `common.sh:L2681`, `root/usr/lib/ark/modules/speedify.sh:L466`, `ezsetup.sh:L1519`, `network.sh:L658,L747,L1266`, `wifi.sh:L746`. Todos tratam erro (`|| exit 3` / `return 3`).
- **Auditoria de engenharia — SEGURANÇA E ATOMICIDADE (`L1-P0-204`):**
  1. **Exposição de credenciais em `/tmp` world-readable (`L845-L863`):** O backup copia `/etc/config/wireless` (chaves PSK/SAE Wi-Fi), `/etc/config/network` (senhas PPPoE e chaves privadas WireGuard) e `/etc/config/equipe_dashboard` para `/tmp/ark-router-ezsetup-backup-<stamp>.tar.gz` **sem `umask 077` / `chmod 600`**! Com o `umask 022` padrão do OpenWrt, o diretório `$stage` (`0755`) e o `.tar.gz` (`0644`) ficam **legíveis por qualquer processo não-root** (`nobody`: `dnsmasq`, `https-dns-proxy`, `adguardhome`, `uhttpd` CGI/terceiros).
  2. **Nome previsível em `/tmp` + escrita não-atômica + vazamento em erro (`L846-L864`):** `rm -rf "$stage"` + `mkdir -p "$stage"` em `/tmp` sem `mktemp -d`; `tar -czf "$file"` escreve direto no destino final (arquivo parcial corrompido se interrompido); se `tar` falhar (`L863: || return 1`), `$stage` com cópias em texto claro de `wireless`/`network` fica abandonado em `/tmp`!
  3. **Rotação quebra com espaços em `ARK_ROOT` (`L865-L866`, `SC2012`):** `ls -1t "$_tmp_base"/... | tail -n +4 | xargs rm -f` divide caminhos com espaço (como `/Users/user/Desktop/FEITOS COM IA/...`) em múltiplos argumentos no `xargs`!
  4. **Vazamento de `ARK_ROOT` (`L844, L850`):** Se `${ARK_ROOT}/etc/config` não existir, cai para `/etc/config` do host!
  5. **Cobertura parcial de backup (`L851`):** Omite `equipe_perf`, `upnpd`, `adblock`, `usteer`, `zerotier`, `ksmbd` (nota de contrato).
- **Confronto com upstream:** `sysupgrade -b` do OpenWrt (`package/base-files/files/sbin/sysupgrade`) protege backups com permissões restritas e criação em temp seguro; `mktemp -d` está disponível no BusyBox OpenWrt (`BUSYBOX_DEFAULT_MKTEMP=y`).
- **Sugestão (Nota D — `L1-P0-204`):**
  - Problema: Credenciais Wi-Fi/PPPoE/WireGuard world-readable em `/tmp`, escrita não-atômica, vazamento de `$stage` e `xargs` quebrado com espaços.
  - Antes (`common.sh:L841-L868`):
    ```sh
    	file="$_tmp_base/ark-router-ezsetup-backup-$stamp.tar.gz"
    	stage="$_tmp_base/ark-router-ezsetup-backup-$stamp"
    	rm -rf "$stage"
    	mkdir -p "$stage/etc/config" "$stage/metadata" || return 1
    	...
    	tar -czf "$file" -C "$stage" . || return 1
    	rm -rf "$stage"
    	ls -1t "$_tmp_base"/ark-router-ezsetup-backup-*.tar.gz 2>/dev/null | tail -n +4 | xargs rm -f 2>/dev/null || true
    ```
  - Depois:
    ```sh
    	local old_umask tmp_file i
    	old_umask="$(umask)"
    	umask 077
    	stage="$(mktemp -d "$_tmp_base/ark-ezbackup.XXXXXX" 2>/dev/null)" || { umask "$old_umask"; return 1; }
    	mkdir -p "$stage/etc/config" "$stage/metadata" || { rm -rf "$stage"; umask "$old_umask"; return 1; }
    	...
    	tmp_file="${file}.tmp.$$"
    	if ! tar -czf "$tmp_file" -C "$stage" .; then
    		rm -rf "$stage" "$tmp_file"
    		umask "$old_umask"
    		return 1
    	fi
    	mv -f "$tmp_file" "$file" || { rm -rf "$stage" "$tmp_file"; umask "$old_umask"; return 1; }
    	rm -rf "$stage"
    	umask "$old_umask"
    	# Rotação segura para espaços com while read:
    	ls -1t "$_tmp_base"/ark-router-ezsetup-backup-*.tar.gz 2>/dev/null | tail -n +4 | while IFS= read -r cfg; do rm -f "$cfg"; done
    	ls -1t "$_tmp_base"/ark-profile-backup-*.tar.gz 2>/dev/null | tail -n +4 | while IFS= read -r cfg; do rm -f "$cfg"; done
    ```
  - Impacto: Fecha vazamento local de PSKs/chaves privadas (`0600`), garante atomicidade do tarball, limpa `$stage` em falha e suporta caminhos com espaços.

### 41. `detect_dns_blocker()` (`root/usr/lib/ark/common.sh:L871-L922`) — Nota: D
- **O que faz e papel arquitetural:** Detecta qual bloqueador de anúncios/DNS está ativo no roteador (`AdGuard Home`, `Bloqueador em Nuvem`, `Adblock Fast`, `Adblock` ou `Pi-hole`) para evitar conflito com DNS Turbo / `allservers`.
- **Contrato / forma correta de chamar:** `detect_dns_blocker` (sem argumentos). Lê `ARK_ROOT`. Emite nome legível do bloqueador em stdout + exit code `0` se detectado; vazio + exit code `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system.sh:L111,L1058,L1115,L1521`. Todos tratam `|| true`.
- **Auditoria de engenharia — 4 BUGS COMPROVADOS CONTRA UPSTREAM (`L1-P0-209`):**
  1. **`Adblock` (`L913`) e `Adblock Fast` (`L909`) NUNCA são detectados em operação normal no OpenWrt 24.10/25.12:**
     - `L909` e `L913` exigem `status | grep -v 'not running' | grep -q 'running'`.
     - Porém, no OpenWrt upstream, `adblock` grava `"enabled"` quando ativo (`"running"` é apenas estado transitório durante download!), e `adblock-fast` imprime `* adblock-fast 1.2.4 is blocking N domains (...)` — **nenhum dos dois imprime a palavra `running` quando está ativamente bloqueando DNS!**
  2. **`nc -z 127.0.0.1 5335` (`L882`) SEMPRE falha no BusyBox padrão OpenWrt:**
     - No BusyBox `networking/nc.c:L136-L137`, a flag `-z` **não existe** (e `BUSYBOX_DEFAULT_NC_EXTRA=n` em 19.07, 24.10 e 25.12). `nc -z` sempre aborta com erro de opção inválida, fazendo `L882` depender exclusivamente de `netstat -ln | grep -q ':5335 '` (que falha se AdGuard Home usar porta diferente ou se `netstat` não estiver presente/formatar IPv6).
  3. **Lógica `ARK_ROOT` invertida (`L903-L908`):** `if [ "$_adb_en" != "0" ] && [ "$_agh_en" != "0" ] && [ -n "${ARK_ROOT:-}" ]; then` executa `/etc/init.d/adguardhome status` **do host** *exatamente quando* `ARK_ROOT` está definido! Além disso, `L909`, `L913` e `L917` também ignoram `ARK_ROOT`.
  4. **Falso positivo de `"Bloqueador em Nuvem"` (`L895-L899`):** Quando `adblock_cloud=1` mas `cur_dns` não bate com nenhum DNS bloqueador em `L891`, `L896` retorna `"Bloqueador em Nuvem"` mesmo assim sempre que `adblock_cloud_provider` estiver preenchido (o que permanece preenchido após qualquer uso anterior), anulando a checagem de `cur_dns`!
  - `SC2235` subshell desnecessária em `L881` e `SC2155` em `L889`.
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10`) `net/adblock/files/adblock.sh:L1181,L1339` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.sh`) e `net/adblock/files/adblock.init:L84-L103` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.init`): `status_service()` imprime `+ adblock_status  : enabled` (e `running` só durante reload).
  - `openwrt/packages` (`openwrt-24.10`) `net/adblock-fast/files/lib/adblock-fast/adblock-fast.uc:L2438-L2441` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/lib/adblock-fast/adblock-fast.uc`): quando `status == 'statusSuccess'`, imprime `* <stats>` (`is blocking N domains`), sem a palavra `running`.
  - `mirror/busybox` `networking/nc.c:L136-L137` (`https://raw.githubusercontent.com/mirror/busybox/master/networking/nc.c`) e `openwrt/openwrt` `package/utils/busybox/Config-defaults.in` (`BUSYBOX_DEFAULT_NC_EXTRA=n` em 19.07/24.10/25.12): `nc` não suporta `-z`.
- **Sugestão (Nota D — `L1-P0-209`):**
  - Problema: `adblock`/`adblock-fast` indetectáveis, `nc -z` inexistente no BusyBox, `ARK_ROOT` invertido em `L903`.
  - Antes (`common.sh:L881-L886, L903-L916`):
    ```sh
    elif (pgrep -x 'AdGuardHome' ... || ... ); then
    	if nc -z 127.0.0.1 5335 >/dev/null 2>&1 || netstat -ln 2>/dev/null | grep -q ':5335 '; then
    ...
    if [ "$_adb_en" != "0" ] && [ "$_agh_en" != "0" ] && [ -n "${ARK_ROOT:-}" ]; then
    	if [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome status ...
    ...
    if [ -f /etc/init.d/adblock-fast ] && /etc/init.d/adblock-fast status 2>/dev/null | grep -v 'not running' | grep -q 'running'; then
    ...
    if [ -f /etc/init.d/adblock ] && /etc/init.d/adblock status 2>/dev/null | grep -v 'not running' | grep -q 'running'; then
    ```
  - Depois:
    ```sh
    elif [ -z "${ARK_ROOT:-}" ] && { pgrep -x 'AdGuardHome' >/dev/null 2>&1 || pgrep -x 'adguardhome' >/dev/null 2>&1; }; then
    	if netstat -ln 2>/dev/null | grep -Eq ':(5335|53)[[:space:]]' || ss -lntu 2>/dev/null | grep -Eq ':(5335|53)[[:space:]]'; then
    		echo "AdGuard Home"
    		return 0
    	fi
    fi
    ...
    if [ -z "${ARK_ROOT:-}" ]; then
    	if [ -x /etc/init.d/adblock-fast ] && /etc/init.d/adblock-fast status 2>/dev/null | grep -Eqi 'blocking|running|statusSuccess'; then
    		echo "Adblock Fast"; return 0
    	fi
    	if [ -x /etc/init.d/adblock ] && /etc/init.d/adblock status 2>/dev/null | grep -Eqi 'adblock_status[[:space:]]*:[[:space:]]*(enabled|running)'; then
    		echo "Adblock"; return 0
    	fi
    fi
    ```
    (e remover o bloco invertido `L903-L908`, além de exigir `cur_dns` compatível em `L896` quando `ARK_ROOT` está vazio).
  - Impacto: Restaura detecção real de `adblock` e `adblock-fast` no OpenWrt 24.10/25.12, elimina erro silencioso `nc -z` e corrige vazamento `ARK_ROOT`.

### 42. `ark_calculate_rps_mask()` (`root/usr/lib/ark/common.sh:L924-L940`) — Nota: D
- **O que faz e papel arquitetural:** Calcula a máscara hexadecimal de CPUs (`rps_cpus`) para distribuição de pacotes RPS (`/sys/class/net/<dev>/queues/rx-<n>/rps_cpus`) a partir da contagem de núcleos.
- **Contrato / forma correta de chamar:** `ark_calculate_rps_mask <cores>`. Emite máscara hex em stdout (`\n` ao final pelo `awk print`); exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system_hardware_leds.sh:L1317`. **Duplicada verbatim** em `root/etc/init.d/ark-hardware-tune:L22-L38` (chamada em `L163`). Testada (sem executar o shell!) em `tests/test_hardware_tune.py:L141-L165`.
- **Auditoria de engenharia — BUG P0 DE KERNEL (`L1-P0-205`):**
  1. **Rejeitada pelo kernel Linux com `-EOVERFLOW` para `cores > 32` (`L928-L939`):**
     - O loop `for (i = 0; i < full_f; i++) mask = mask "f"` emite uma string hex contígua **sem separadores de vírgula** (ex.: `36` cores -> `f` + 8×`f` = `fffffffff` [9 dígitos]; `64` cores -> `ffffffffffffffff` [16 dígitos]).
     - O kernel Linux `store_rps_map()` chama `bitmap_parse()`, que exige que dígitos hexadecimais sejam agrupados por **vírgulas em chunks de no máximo 32 bits (8 dígitos hex)**! Qualquer chunk `> 32 bits` retorna **`-EOVERFLOW`** (`errno 75`), fazendo a gravação em `/sys/class/net/*/queues/rx-*/rps_cpus` falhar em máquinas x86/ARM server >32 threads!
     - Inclusive `tests/test_hardware_tune.py:L157` consagra o valor quebrado `64: "ffffffffffffffff"` (e ainda reimplementa a fórmula em Python em vez de invocar a função real).
  2. **Duplicação de código:** Definida de forma idêntica em `root/etc/init.d/ark-hardware-tune:L22-L38` (violando regra 2 de `10-spec-driven-governance.md`).
  3. **Fork evitável de `awk`** e falta de validação estrita numérica (`[ "$cores" -lt 1 ]` falha em string não numérica, caindo por acaso em `1`).
- **Confronto com upstream:** Verificado diretamente no kernel Linux `v6.12`:
  - `net/core/net-sysfs.c:L908-L921` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/net-sysfs.c`): `store_rps_map()` invoca `bitmap_parse(buf, len, cpumask_bits(mask), nr_cpumask_bits)`.
  - `lib/bitmap-str.c:L466-L497` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/lib/bitmap-str.c`): *"Commas group hex digits into chunks. Each chunk defines exactly 32 bits of the resultant bitmask. No chunk may specify a value larger than 32 bits (%-EOVERFLOW)"*.
- **Sugestão (Nota D — `L1-P0-205`):**
  - Problema: Falha `-EOVERFLOW` no sysfs `rps_cpus` acima de 32 CPUs, duplicação em `ark-hardware-tune` e fork de `awk`.
  - Antes (`common.sh:L924-L940`):
    ```sh
    ark_calculate_rps_mask() {
    	local cores="$1"
    	[ -z "$cores" ] || [ "$cores" -lt 1 ] 2>/dev/null && cores=1
    	awk -v cores="$cores" 'BEGIN { ... for (i = 0; i < full_f; i++) mask = mask "f"; ... print mask; }' 2>/dev/null || echo "f"
    }
    ```
  - Depois (0 forks, compatível com `bitmap_parse` para 1..1024+ cores, e remover cópia de `ark-hardware-tune:L22-L38`):
    ```sh
    ark_calculate_rps_mask() {
    	local cores="${1:-1}" rem nibbles chunk="" out=""
    	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
    	[ "$cores" -ge 1 ] || cores=1
    	while [ "$cores" -gt 0 ]; do
    		if [ "$cores" -ge 32 ]; then
    			chunk="ffffffff"
    			cores=$((cores - 32))
    		else
    			nibbles=$((cores / 4))
    			rem=$((cores % 4))
    			case "$rem" in
    				1) chunk="1" ;; 2) chunk="3" ;; 3) chunk="7" ;; *) chunk="" ;;
    			esac
    			while [ "$nibbles" -gt 0 ]; do
    				chunk="${chunk}f"
    				nibbles=$((nibbles - 1))
    			done
    			cores=0
    		fi
    		out="${chunk}${out:+,$out}"
    	done
    	printf '%s\n' "${out:-1}"
    }
    ```
  - Impacto: Gera `ffffffff,ffffffff` para 64 cores (aceito por `bitmap_parse()`), 0 forks de `awk` e elimina duplicação entre `common.sh` e `ark-hardware-tune`.

### 43. `ark_sqm_owns_device()` (`root/usr/lib/ark/common.sh:L942-L954`) — Nota: B
- **O que faz e papel arquitetural:** Informa se alguma fila `sqm` habilitada é dona da interface `$1` (ou de sua contraparte ingress `ifb4<dev>`), impedindo que `ark-hardware-tune` ou `sqm.sh` sobrescrevam o qdisc raiz CAKE/HFSC.
- **Contrato / forma correta de chamar:** `ark_sqm_owns_device <ifname>`. Exit code `0` se pertence ao SQM, `1` caso contrário.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L10` (`ark_tune_preserve_root`), `root/usr/lib/ark/modules/sqm.sh:L1542`.
- **Auditoria de engenharia (`L1-P2-212`):**
  - Ignora `ARK_ROOT` (`uci -q show sqm` e `uci -q get` sem `-c`).
  - Executa `uci show | sed` + `2*N` forks `uci get` a cada chamada em loop sobre interfaces; um único `uci show sqm | awk` resolve em 2 forks totais.
- **Confronto com upstream:** A convenção `ifb4${IFACE}` está 100% alinhada ao upstream `sqm-scripts` (`src/functions.sh:get_ifb_for_if`).
- **Sugestão (Nota B — `L1-P2-212`):**
  - Problema: Ignora `ARK_ROOT` e realiza `2 + 2N` forks por dispositivo checado.
  - Antes (`common.sh:L942-L954`): loop de `uci get` por seção.
  - Depois:
    ```sh
    ark_sqm_owns_device() {
    	local wanted="${1:-}"
    	[ -n "$wanted" ] || return 1
    	_ark_nat_uci show sqm 2>/dev/null | awk -v w="$wanted" '
    		/^sqm\.[^.=]+\.enabled='\''1'\''$/ { sub(/^sqm\./,""); sub(/\.enabled=.*/,""); en[$0]=1 }
    		/^sqm\.[^.=]+\.interface=/ {
    			s=$0; sub(/^sqm\./,"",s); sub(/\.interface=.*/,"",s);
    			v=$0; sub(/^[^=]*='\''/,"",v); sub(/'\''$/,"",v);
    			iface[s]=v
    		}
    		END {
    			for (s in en) if (iface[s]==w || ("ifb4" iface[s])==w) exit 0;
    			exit 1
    		}'
    }
    ```
  - Impacto: Respeita `ARK_ROOT` e reduz forks para O(1) independentemente do número de filas SQM.

### 44. `ark_cake_memlimit()` (`root/usr/lib/ark/common.sh:L956-L959`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper que carrega `${ARK_LIB_DIR}/qos-resources.sh` e delega a `ark_qos_cake_memlimit` o cálculo do teto de memória `memlimit` do qdisc CAKE conforme a RAM total do roteador.
- **Contrato / forma correta de chamar:** `ark_cake_memlimit` (sem argumentos). Lê `ARK_LIB_DIR` e `ARK_ROOT`. Emite string como `4M`, `16M`, `32M`, `64M`; exit code `0` ou `1` se `qos-resources.sh` falhar.
- **Chamadores reais e ordem:** 11 pontos em `sqm.sh` (`L316,L728,L1022,L1875,L2164,L2432,L2492`), `ezsetup.sh:L882`, `doctor.sh:L287`, `99-ark-router-dhcp-sanitize:L405`, `tests/test_qos_resources.py`.
- **Auditoria de engenharia (`L1-P2-212`):** `qos-resources.sh` possui include guard `_ARK_QOS_RESOURCES_LOADED` (`L3`), portanto re-sourcing é seguro, mas ainda executa `open()`+`read()`+parse em toda invocação. Verificar `command -v ark_qos_cake_memlimit >/dev/null 2>&1 || . "${ARK_LIB_DIR}/qos-resources.sh" || return 1` evita I/O repetido.
- **Confronto com upstream:** `memlimit` é parâmetro nativo do `tc qdisc ... cake` no kernel Linux (`net/sched/sch_cake.c`).
- **Sugestão (Nota A — `L1-P2-212`):**
  - Problema: Re-abre `qos-resources.sh` em cada chamada.
  - Antes (`common.sh:L956-L959`): `. "${ARK_LIB_DIR}/qos-resources.sh" || return 1`
  - Depois: `command -v ark_qos_cake_memlimit >/dev/null 2>&1 || . "${ARK_LIB_DIR}/qos-resources.sh" || return 1`
  - Impacto: Elimina syscalls `open`/`read` redundantes em chamadas consecutivas de `sqm.sh`.

### 45. `ark_upnp_is_legacy_iptables()` (`root/usr/lib/ark/common.sh:L963-L990`) — Nota: B
- **O que faz e papel arquitetural:** Detecta se o `miniupnpd` instalado é a variante `iptables` (`miniupnpd-iptables` / `libip4tc` / `miniupnpd` legado), incompatível com motor `fw4` puro.
- **Contrato / forma correta de chamar:** `ark_upnp_is_legacy_iptables` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se variante legada iptables, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L1024`, `ezsetup.sh:L67,L2466,L2662`, `doctor.sh:L840`.
- **Auditoria de engenharia:**
  - **Acerto importante em `apk` virtual provides (`L983-L984`):** Em `openwrt/packages` `net/miniupnpd/Makefile:L36`, tanto `miniupnpd-nftables` quanto `miniupnpd-iptables` declaram `PROVIDES:=miniupnpd`. A checagem `apk info -e miniupnpd && ! apk info -e miniupnpd-nftables` evita corretamente falso positivo quando `miniupnpd-nftables` está instalado!
  - **Acerto em `strings`:** Confirmado que `BUSYBOX_DEFAULT_STRINGS=y` em OpenWrt 19.07, 24.10 e 25.12 — portanto o fallback `strings "$upnp_bin" | grep -q libip4tc` (`L979`) **funciona** em roteadores OpenWrt reais!
  - **Problema (`ARK_ROOT` em `apk`, `L970-L971, L983-L984`):** Quando `ARK_ROOT` está definido em host com `apk`, `ark_has_apk` retorna verdadeiro e `apk info -e` consulta o banco do host em vez de `${ARK_ROOT}/usr/lib/opkg/info`!
- **Confronto com upstream:** Verificado em `openwrt/packages`:
  - `openwrt-24.10/net/miniupnpd/Makefile:L29-L62` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile`) e `master/net/miniupnpd/Makefile:L29-L62`: `miniupnpd-iptables` depende de `+libip4tc`; `miniupnpd-nftables` (`DEFAULT_VARIANT:=1`) depende de `+libnftnl`; ambos `PROVIDES:=miniupnpd`.
  - `openwrt-19.07/net/miniupnpd/Makefile:L29-L36` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-19.07/net/miniupnpd/Makefile`): pacote único `miniupnpd` ligado a `libip4tc`.
- **Sugestão (Nota B):**
  - Problema: Ramos `apk` ignoram `ARK_ROOT`.
  - Antes (`common.sh:L970-L974, L983-L987`): `if ark_has_apk; then apk info -e ...` sem checar `[ -z "${ARK_ROOT:-}" ]`.
  - Depois: Guard `[ -z "${ARK_ROOT:-}" ] && ark_has_apk` antes de chamar `apk info -e`.
  - Impacto: Evita consulta ao banco `apk` do host durante testes com `ARK_ROOT`.

### 46. `ark_upnp_is_legacy_nftables_on_fw3()` (`root/usr/lib/ark/common.sh:L992-L1013`) — Nota: B
- **O que faz e papel arquitetural:** Detecta inversão incompatível onde `miniupnpd-nftables` (`libnftnl`) foi instalado em um sistema rodando firewall `fw3`.
- **Contrato / forma correta de chamar:** `ark_upnp_is_legacy_nftables_on_fw3` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se `fw3` + `miniupnpd-nftables`, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L1068`, `doctor.sh:L867`, `ezsetup.sh:L69,L2466,L2662`.
- **Auditoria de engenharia:** Lógica precisa (`is_fw3 || return 1`, checa pacote + ELF `libnftnl`). Mesmo único ajuste de #45: `L1000` consulta `apk info -e` do host mesmo quando `ARK_ROOT` está definido.
- **Confronto com upstream:** `openwrt/packages` `openwrt-24.10/net/miniupnpd/Makefile:L54-L62`: `miniupnpd-nftables` depende de `+libnftnl`.
- **Sugestão (Nota B):**
  - Problema: `L1000` ignora `ARK_ROOT` no ramo `apk`.
  - Antes (`common.sh:L1000`): `if ark_has_apk; then`
  - Depois: `if [ -z "${ARK_ROOT:-}" ] && ark_has_apk; then`
  - Impacto: Isolamento completo de `ARK_ROOT`.

### 47. `ark_migrate_upnp_variant()` (`root/usr/lib/ark/common.sh:L1015-L1097`) — Nota: D
- **O que faz e papel arquitetural:** Migra automaticamente o daemon UPnP entre `miniupnpd-iptables` e `miniupnpd-nftables` para manter paridade com o motor de firewall ativo (`fw4` vs `fw3`).
- **Contrato / forma correta de chamar:** `ark_migrate_upnp_variant` (sem argumentos). Lê `ARK_ROOT`. Requer conectividade aos repositórios de pacotes e `ark_mutation.lock`. Exit code `0` (incluindo no-op ou falha mascarada!) ou `1` se motor desconhecido.
- **Chamadores reais e ordem:** `scripts/install.sh:L786`, `root/usr/lib/ark/modules/ezsetup.sh:L2467,L2663` (note que `L2663` testa `ark_migrate_upnp_variant || ok=0`, confiando que exit code indique sucesso real!), `doctor.sh:L869`.
- **Auditoria de engenharia — MÚLTIPLOS BUGS P0 (`L1-P0-207`):**
  1. **Remove pacote ANTES de validar rede/repositório e mascara falha de instalação com `|| true` -> deixa roteador SEM UPnP e reporta sucesso (`L1035-L1065`, `L1075-L1094`):**
     - `L1036`/`L1038` executam `apk del` / `opkg remove --force-depends` imediatamente.
     - `L1045-L1049` executam `apk update || true; apk add luci-app-upnp miniupnpd-nftables || true` (idem `opkg` e ramo `fw3` `L1075-L1081`, que sequer chama `update`!).
     - Se o roteador estiver **offline** ou o feed indisponível, o `miniupnpd` já foi desinstalado, a instalação falha silenciosamente, a função grava no syslog `"Migracao UPnP concluida: miniupnpd-nftables ativo no fw4."` e retorna **`0`** — quebrando inclusive o `|| ok=0` do chamador `ezsetup.sh:L2663`!
  2. **Perda de configuração do usuário + symlink race em `/tmp/upnpd.conf.bak` (`L1021, L1032, L1053-L1056, L1083-L1086`):**
     - Usa caminho fixo previsível `/tmp/upnpd.conf.bak` sem `$$` nem `ARK_ROOT`.
     - Em `L1054`/`L1084`, `[ -s "$cfg_file" ] || cp -f "$bak_file" "$cfg_file"`: se o novo pacote instalar uma configuração padrão não-vazia em `/etc/config/upnpd`, `[ -s "$cfg_file" ]` é verdadeiro e o backup do usuário é **descartado** (`rm -f "$bak_file"`) sem ser restaurado!
  3. **Ignora `ARK_ROOT` em comandos destrutivos (`L1029, L1035-L1049, L1072, L1075-L1081`):** Executa `killall miniupnpd`, `apk del/add` e `opkg remove/install` no sistema real mesmo com `ARK_ROOT` setado!
  4. **Viola preservação de estado (`L1060-L1063, L1089-L1092`):** Executa `enable` e `start` incondicionalmente sem checar se o usuário tinha `upnpd.config.enabled=0` ou `equipe_dashboard.upnp.user_disabled=1`.
  5. **Pacote ambíguo no ramo `fw3` (`L1077, L1080`):** Instala `miniupnpd` em vez de tentar `miniupnpd-iptables` com fallback para `miniupnpd` (em feeds 22.03+, `miniupnpd` virtual resolve para `miniupnpd-nftables` por `DEFAULT_VARIANT:=1`!).
- **Confronto com upstream:** `openwrt/packages` `openwrt-24.10/net/miniupnpd/Makefile:L54-L62` define `miniupnpd-nftables` com `DEFAULT_VARIANT:=1` e `CONFLICTS:=miniupnpd-iptables`.
- **Sugestão (Nota D — `L1-P0-207`):**
  - Problema: Desinstalação sem pré-checagem de repositório, `|| true` mascarando falha total, perda potencial de config, reativação forçada e falta de guarda `ARK_ROOT`.
  - Antes (`common.sh:L1021-L1065`): remove primeiro, instala com `|| true`, sempre faz `enable`/`start` e `return 0`.
  - Depois (resumo estrutural):
    ```sh
    ark_migrate_upnp_variant() {
    	[ -z "${ARK_ROOT:-}" ] || return 0
    	local target_engine="$(ark_firewall_engine)" cfg_file="/etc/config/upnpd" init_script="/etc/init.d/miniupnpd"
    	local bak_file="/tmp/upnpd.conf.bak.$$" was_enabled=0 ok=0
    	[ "$(uci -q get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ] && was_enabled=1
    	if [ "$target_engine" = "fw4" ]; then
    		ark_upnp_is_legacy_iptables || return 0
    		# 1. Atualizar índice ANTES de remover pacote existente
    		if ark_has_apk; then
    			apk update >/dev/null 2>&1 || return 1
    		else
    			opkg update >/dev/null 2>&1 || return 1
    		fi
    		[ -x "$init_script" ] && "$init_script" stop >/dev/null 2>&1 || true
    		[ -f "$cfg_file" ] && cp -p "$cfg_file" "$bak_file" 2>/dev/null || true
    		if ark_has_apk; then
    			apk del miniupnpd-iptables miniupnpd >/dev/null 2>&1 || true
    			apk add luci-app-upnp miniupnpd-nftables >/dev/null 2>&1 && ok=1
    		else
    			opkg remove --force-depends miniupnpd-iptables miniupnpd >/dev/null 2>&1 || true
    			opkg install luci-app-upnp miniupnpd-nftables >/dev/null 2>&1 && ok=1
    		fi
    		if [ -f "$bak_file" ]; then
    			cp -f "$bak_file" "$cfg_file" 2>/dev/null || true
    			rm -f "$bak_file" 2>/dev/null || true
    		fi
    		[ "$ok" = "1" ] && ! ark_upnp_is_legacy_iptables || return 1
    		[ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
    		if [ "$was_enabled" = "1" ] && [ -x "$init_script" ]; then
    			"$init_script" enable >/dev/null 2>&1 || true
    			"$init_script" start >/dev/null 2>&1 || true
    		fi
    		return 0
    	fi
    	# (mesmo padrão no ramo fw3 tentando miniupnpd-iptables || miniupnpd)
    }
    ```
  - Impacto: Elimina perda de UPnP em roteadores offline, preserva a configuração e o estado `enabled` do usuário, fecha symlink race e honra o exit code esperado por `ezsetup.sh:L2663`.

### 48. `ark_sanitize_upnp_config()` (`root/usr/lib/ark/common.sh:L1099-L1143`) — Nota: C
- **O que faz e papel arquitetural:** Ajusta `upnpd.config.external_iface` (`wan` quando vazio ou `ark_clat6`) e força `use_stun=1`, `stun_host=stun.cloudflare.com`, `stun_port=3478` quando UPnP está habilitado em modo gateway.
- **Contrato / forma correta de chamar:** `ark_sanitize_upnp_config` (sem argumentos). Lê `ARK_ROOT`. Exit code `0`.
- **Chamadores reais e ordem:** **CÓDIGO MORTO — 0 chamadores em todo o repositório** (`rg -w ark_sanitize_upnp_config` retorna apenas `common.sh:L1099`).
- **Auditoria de engenharia (`L1-P0-208`, `L1-P1-214`):**
  1. **Bug de word-splitting em `$uci_cmd` com espaços em `ARK_ROOT` (`L1104`):** `local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` seguido de `$uci_cmd get ...` quebra o caminho de `-c` em múltiplos argumentos quando `ARK_ROOT` contém espaços (comprovado via `/bin/sh`: `-c /tmp/dir with spaces/...` vira 3 tokens!). Deveria usar `_ark_nat_uci` definido 3 linhas abaixo!
  2. **Violação de preservação de estado (`L1119-L1130`, `L1-P1-214`):** Sobrescreve incondicionalmente `use_stun`, `stun_host` e `stun_port` escolhidos pelo usuário sem salvar `saved_*` — mesmo se o usuário tiver IPv4 público e desligou STUN propositalmente para evitar consultas externas à Cloudflare!
  3. **Chama `ark_is_satellite_or_ap` (`L1108`)** que ignora `ARK_ROOT`. `SC2155` em `L1109-L1111`.
- **Confronto com upstream:** Verificado em `openwrt/packages` (`openwrt-24.10`) `net/miniupnpd/files/miniupnpd.init:L70,L83-L85,L140,L143-L145` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init`): as opções UCI `external_iface`, `use_stun`, `stun_host` e `stun_port` são exatamente os nomes oficiais suportados pelo `miniupnpd.init`.
- **Sugestão (Nota C — `L1-P0-208`, `L1-P1-214`):**
  - Problema: Função morta, `$uci_cmd` quebrado com espaços e sobrescrita forçada de STUN do usuário.
  - Antes (`common.sh:L1104, L1119-L1130`): `$uci_cmd` em string + sobrescrita incondicional de `stun_host`/`stun_port`.
  - Depois: Remover se obsoleta ou substituir `$uci_cmd` por `_ark_nat_uci` e preencher `stun_host`/`stun_port` apenas se vazios (`[ -z "$(_ark_nat_uci get upnpd.config.stun_host)" ]`) preservando escolhas existentes do usuário.
  - Impacto: Corrige quebra sob caminhos com espaços e respeita configuração explícita do administrador.

### 49. `_ark_nat_uci()` (`root/usr/lib/ark/common.sh:L1146-L1152`) — Nota: A
- **O que faz e papel arquitetural:** Helper interno seguro para chamadas `uci -q` que isola `-c "${ARK_ROOT}/etc/config"` sem word-splitting mesmo quando `ARK_ROOT` contém espaços.
- **Contrato / forma correta de chamar:** `_ark_nat_uci <subcomando_uci> [args...]`. Lê `ARK_ROOT`. Propaga stdout e exit code do `uci`.
- **Chamadores reais e ordem:** 20 chamadas internas em `common.sh:L1161-L1445`.
- **Auditoria de engenharia:** Implementação exemplar (zero forks adicionais, quoting impecável em `"${ARK_ROOT}/etc/config"` e `"$@"`). Nota A (e não S) apenas pelo escopo arquitetural (`L1-P2-211`): está enterrada na `L1146` com nome restrito `_ark_nat_uci`, enquanto 15+ funções acima e abaixo em `common.sh` duplicam padrões `uci -c` quebrados (`$uci_cmd`) ou ignoram `ARK_ROOT`.
- **Confronto com upstream:** Padrão POSIX para wrappers de comandos com flags condicionais sem `eval` ou expansão de variável sem aspas; `uci -c` padrão OpenWrt (`openwrt/uci`).
- **Sugestão (Nota A — `L1-P2-211`):**
  - Problema: Helper subaproveitado e posicionado tarde no arquivo.
  - Antes (`common.sh:L1146`): definida apenas na seção NAT como `_ark_nat_uci`.
  - Depois: Promover para `ark_uci()` logo após `L30` (mantendo `_ark_nat_uci() { ark_uci "$@"; }` por retrocompatibilidade) e substituir todos os `$uci_cmd` e `uci -q` diretos do arquivo.
  - Impacto: Elimina sistematicamente todos os bugs de espaço em `ARK_ROOT` e vazamentos de host UCI em `common.sh`.

### 50. `ark_wan_ipv4_get()` (`root/usr/lib/ark/common.sh:L1155-L1164`) — Nota: B
- **O que faz e papel arquitetural:** Obtém o endereço IPv4 atual da WAN primária consultando `ubus` (`wan` -> `wan1`) com fallback para UCI (`network.wan.ipaddr` -> `network.wan1.ipaddr`).
- **Contrato / forma correta de chamar:** `ark_wan_ipv4_get` (sem argumentos). Lê `ARK_ROOT`. Emite IPv4 (ou vazio) em stdout sem `\n`; exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L1332` (`ark_nat_detect_capabilities`), `root/usr/lib/ark/modules/system.sh:L761`.
- **Auditoria de engenharia (`L1-P2-203`):**
  - **Vazamento de `ARK_ROOT` (`L1157-L1160`):** Executa `ubus call network.interface.wan status` contra o daemon `netifd` do **host** mesmo quando `ARK_ROOT` está definido!
  - **Omissão de `wan2`:** O multi-WAN do ARK Router usa `wan` e `wan2` (ex.: `ezsetup.sh`, `speedify.sh`, `ark_sanitize_wan6_config`), mas esta função testa `wan` e `wan1` e ignora `wan2` em cenário de failover onde `wan` está down!
- **Confronto com upstream:** `ubus call network.interface.<name> status` retorna JSON com `@["ipv4-address"][0].address` conforme `openwrt/netifd` `ubus.c:netifd_dump_status`.
- **Sugestão (Nota B — `L1-P2-203`):**
  - Problema: Consulta `ubus` do host sob `ARK_ROOT` e omite `wan2`.
  - Antes (`common.sh:L1157-L1162`):
    ```sh
    	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    		ip="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
    		[ -n "$ip" ] || ip="$(ubus call network.interface.wan1 status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
    	fi
    ```
  - Depois:
    ```sh
    	if [ -z "${ARK_ROOT:-}" ] && command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    		local w
    		for w in wan wan1 wan2; do
    			ip="$(ubus call "network.interface.$w" status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
    			[ -n "$ip" ] && break
    		done
    	fi
    	[ -n "$ip" ] || ip="$(_ark_nat_uci get network.wan.ipaddr 2>/dev/null || true)"
    	[ -n "$ip" ] || ip="$(_ark_nat_uci get network.wan1.ipaddr 2>/dev/null || true)"
    	[ -n "$ip" ] || ip="$(_ark_nat_uci get network.wan2.ipaddr 2>/dev/null || true)"
    ```
  - Impacto: Isola `ARK_ROOT` e detecta IPv4 corretamente durante failover para `wan2`.

### 51. `ark_classify_ipv4_scope()` (`root/usr/lib/ark/common.sh:L1167-L1196`) — Nota: A
- **O que faz e papel arquitetural:** Classifica um endereço IPv4 em `public`, `cgnat`, `private` ou `none` em shell puro (0 forks), alimentando diagnósticos de NAT/CGNAT e PPPoE Turbo.
- **Contrato / forma correta de chamar:** `ark_classify_ipv4_scope <ipv4>`. Emite um dos 4 rótulos em stdout (sem `\n`); exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L1333`, `root/usr/lib/ark/modules/system.sh:L762`, `root/usr/lib/ark/pppoe-turbo.sh:L146`, `tests/test_firewall_engine.py:L201`.
- **Auditoria de engenharia:**
  - **Excelente implementação POSIX:** 0 forks, salva/restaura `IFS`, rejeita `*[!0-9.]*|.*|*.|*..*` ANTES de `set -- $ip` (tornando `L1179` 100% imune a glob expansion — `SC2086` aqui é seguro!).
  - **Lacuna RFC 6890 (`L1-P2-204`):** Classifica faixas não roteáveis da RFC 6890 como `public`! O caso mais relevante no ARK Router é **`192.0.0.0/24` (RFC 6333 DS-Lite / RFC 7335 464XLAT CLAT — endereço `192.0.0.2`!)**, além de multicast `224.0.0.0/4`, reservado `240.0.0.0/4` (`255.255.255.255`) e `198.18.0.0/15`. Em um ISP IPv6-only com DS-Lite ou 464XLAT, `192.0.0.2` seria classificado falsamente como `public`!
- **Confronto com upstream:** Verificado contra RFC 6598 (`100.64.0.0/10` CGNAT, `https://www.rfc-editor.org/rfc/rfc6598.txt`), RFC 1918 (`10/8`, `172.16/12`, `192.168/16`), RFC 3927 (`169.254/16`) e RFC 6890 §2.2.2 (`https://www.rfc-editor.org/rfc/rfc6890.txt`, tabelas de `192.0.0.0/24`, `224.0.0.0/4`, `240.0.0.0/4`).
- **Sugestão (Nota A — `L1-P2-204`):**
  - Problema: `192.0.0.0/24` (DS-Lite/CLAT) e `224.0.0.0/3` (multicast/reservado) caem em `public`.
  - Antes (`common.sh:L1187-L1195`):
    ```sh
    	if [ "$o1" -eq 0 ] || [ "$o1" -eq 127 ] || { [ "$o1" -eq 169 ] && [ "$o2" -eq 254 ]; }; then
    		printf 'none'
    	elif [ "$o1" -eq 100 ] && [ "$o2" -ge 64 ] && [ "$o2" -le 127 ]; then
    		printf 'cgnat'
    ```
  - Depois:
    ```sh
    	if [ "$o1" -eq 0 ] || [ "$o1" -eq 127 ] || [ "$o1" -ge 224 ] || { [ "$o1" -eq 169 ] && [ "$o2" -eq 254 ]; }; then
    		printf 'none'
    	elif { [ "$o1" -eq 100 ] && [ "$o2" -ge 64 ] && [ "$o2" -le 127 ]; } || { [ "$o1" -eq 192 ] && [ "$o2" -eq 0 ] && [ "$o3" -eq 0 ]; }; then
    		printf 'cgnat'
    ```
  - Impacto: Evita falso diagnóstico `FULL_CONE_NAT1`/`OPEN_NAT` em conexões DS-Lite/464XLAT (`192.0.0.x`) ou endereços inválidos `>= 224.0.0.0`.

### 52. `ark_has_einat_ebpf()` (`root/usr/lib/ark/common.sh:L1198-L1205`) — Nota: S
- **O que faz e papel arquitetural:** Detecta presença do motor Full-Cone NAT eBPF (`einat-ebpf`: binário `/usr/bin/einat` ou `/etc/init.d/einat`).
- **Contrato / forma correta de chamar:** `ark_has_einat_ebpf` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se presente, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L1272,L1280`, `root/usr/lib/ark/modules/system.sh:L664`.
- **Auditoria de engenharia:** Zero forks, isola `ARK_ROOT` corretamente (só chama `command -v einat` quando `root_prefix` é vazio), 100% POSIX, sem riscos de segurança. (Nota de contexto: a presença do binário não garante BTF no kernel em tempo de execução — responsabilidade corretamente verificada em runtime por `ark_einat_active()`).
- **Confronto com upstream:** `einat-ebpf` instala `/usr/bin/einat` e `/etc/init.d/einat` em builds OpenWrt/ImmortalWrt.
- **Sugestão:** Nenhuma (Nota S).

### 53. `ark_einat_active()` (`root/usr/lib/ark/common.sh:L1207-L1213`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se `einat-ebpf` está ativo (usado para relatório NAT e conflito com Hardware Flow Offloading).
- **Contrato / forma correta de chamar:** `ark_einat_active` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se ativo, `1` se inativo.
- **Chamadores reais e ordem:** `common.sh:L1272`, `root/usr/lib/ark/hw-tune.sh:L1728`, `network.sh:L2203`, `system_hardware_leds.sh:L1230`.
- **Auditoria de engenharia (`L1-P2-203`):**
  - **Falso positivo quando o daemon `einat` falhou ao iniciar (`L1209-L1212`):** Em execução real (`[ -z "$root_prefix" ]`), se `pidof einat` falhar (ex.: kernel sem `CONFIG_DEBUG_INFO_BTF` ou erro ao anexar programa TC eBPF), a função cai para `L1212` e retorna **`0` (ATIVO)** só porque `einat.global.enabled=1` está no UCI! Isso leva o sistema a reportar `FULL_CONE_NAT1` e bloquear flow offloading mesmo com `einat` morto!
  - **Variante de seção UCI:** Alguns pacotes `luci-app-einat` usam `einat.config.enabled` ou `einat.@einat[0].enabled` além de `einat.global.enabled`.
- **Confronto com upstream:** `einat-ebpf` requer `CONFIG_BPF_SYSCALL`, `CONFIG_BPF_JIT` e `CONFIG_DEBUG_INFO_BTF` no kernel (falhando no start em kernels OpenWrt oficiais sem BTF); em execução real, `pidof einat` (ou `tc filter show ... bpf`) é a fonte de verdade.
- **Sugestão (Nota B — `L1-P2-203`):**
  - Problema: Fallback UCI em sistema live dá falso positivo se daemon crashou.
  - Antes (`common.sh:L1207-L1213`):
    ```sh
    ark_einat_active() {
    	local root_prefix="${ARK_ROOT:-}"
    	if [ -z "$root_prefix" ] && pidof einat >/dev/null 2>&1; then
    		return 0
    	fi
    	[ "$(_ark_nat_uci get einat.global.enabled 2>/dev/null || echo 0)" = "1" ]
    }
    ```
  - Depois:
    ```sh
    ark_einat_active() {
    	local root_prefix="${ARK_ROOT:-}"
    	if [ -z "$root_prefix" ]; then
    		pidof einat >/dev/null 2>&1
    		return $?
    	fi
    	[ "$(_ark_nat_uci get einat.global.enabled 2>/dev/null || _ark_nat_uci get einat.config.enabled 2>/dev/null || echo 0)" = "1" ]
    }
    ```
  - Impacto: Garante verdade de runtime (`pidof einat`) em produção mantendo testabilidade via UCI sob `ARK_ROOT`.

### 54. `ark_has_fw4_fullcone_support()` (`root/usr/lib/ark/common.sh:L1215-L1242`) — Nota: A
- **O que faz e papel arquitetural:** Valida suporte real a Full-Cone NAT em `fw4`, exigindo cumulativamente: motor `fw4`, módulo de kernel `nft_fullcone` (carregado, em `/lib/modules` ou pacote instalado) **E** suporte nos templates ucode do `firewall4` (`fw4.uc`/`zone-masq.uc`/`zone-fullcone.uc`).
- **Contrato / forma correta de chamar:** `ark_has_fw4_fullcone_support` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se suportado, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L1276,L1428`, `root/usr/lib/ark/modules/system.sh:L643`, `system_hardware_leds.sh:L1232`.
- **Auditoria de engenharia:**
  - **Excelente design de engenharia:** Exigir **tanto** o módulo `nft_fullcone` quanto a presença de `fullcone` nos templates `fw4` previne quebrar `fw4 reload` em imagens OpenWrt oficiais (que não têm o patch `fullcone` no `fw4.uc`!). Isola corretamente `apk` com `[ -z "$root_prefix" ]` (`L1227`).
  - Melhoria menor de desempenho (`L1223`): `find "${root_prefix}/lib/modules" -name 'nft_fullcone.ko*'` percorre toda a árvore `/lib/modules` em toda chamada no OpenWrt oficial (onde `nft_fullcone` não existe); testar diretamente `"${root_prefix}/lib/modules/$(uname -r)/nft_fullcone.ko"*` em glob 0-fork (quando `root_prefix` vazio) evita o fork de `find` + `grep`.
- **Confronto com upstream:** Verificado em `openwrt/firewall4` (`master`): `root/usr/share/ucode/fw4.uc` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`) e `root/usr/share/firewall4/templates/zone-masq.uc` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`) possuem **0 ocorrências** de `fullcone` — confirmando que o suporte só existe em forks patchados (ex.: ImmortalWrt) e que a dupla validação do ARK está 100% correta!
- **Sugestão (Nota A):**
  - Problema: Fork recursivo de `find /lib/modules` em 100% das imagens OpenWrt oficiais.
  - Antes (`common.sh:L1223`):
    ```sh
    elif [ -d "${root_prefix}/lib/modules" ] && find "${root_prefix}/lib/modules" -name 'nft_fullcone.ko*' 2>/dev/null | grep -q .; then
    ```
  - Depois:
    ```sh
    elif [ -z "$root_prefix" ] && { [ -f "/lib/modules/$(uname -r)/nft_fullcone.ko" ] || [ -f "/lib/modules/$(uname -r)/nft_fullcone.ko.gz" ]; }; then
    	has_kmod=1
    elif [ -n "$root_prefix" ] && [ -d "${root_prefix}/lib/modules" ] && find "${root_prefix}/lib/modules" -name 'nft_fullcone.ko*' 2>/dev/null | grep -q .; then
    ```
  - Impacto: Evita 2 forks + travessia completa de `/lib/modules` em cada consulta de status NAT em OpenWrt oficial.

### 55. `ark_has_fw3_fullcone_support()` (`root/usr/lib/ark/common.sh:L1244-L1253`) — Nota: B
- **O que faz e papel arquitetural:** Detecta suporte a Full-Cone NAT em `fw3` verificando presença do módulo `xt_FULLCONENAT` ou pacotes `kmod-ipt-fullconenat`/`iptables-mod-fullconenat`.
- **Contrato / forma correta de chamar:** `ark_has_fw3_fullcone_support` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se suportado, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L1291,L1440`, `root/usr/lib/ark/modules/system.sh:L709`.
- **Auditoria de engenharia (`L1-P2-203`):**
  - **Assimetria com `ark_has_fw4_fullcone_support()`:** Não verifica se o binário `/sbin/fw3` foi compilado com o patch `fullcone`! Em OpenWrt 19.07/21.02 oficial com `xt_FULLCONENAT.ko` instalado manualmente (ou via feed de terceiros), o `/sbin/fw3` stock ignora silenciosamente `option fullcone '1'` na zona WAN, levando o painel a reportar `FULL_CONE_NAT1` quando a regra `FULLCONENAT` nunca foi inserida no iptables!
  - Mesma travessia recursiva `find /lib/modules` em `L1249`.
- **Confronto com upstream:** `openwrt/firewall3` oficial não inclui `option fullcone` (patch exclusivo de forks Lean/ImmortalWrt). Como `BUSYBOX_DEFAULT_STRINGS=y` em OpenWrt 19.07–25.12, `strings /sbin/fw3 | grep -q 'fullcone'` (ou `grep -q 'fullcone' /sbin/fw3`) funciona nativamente.
- **Sugestão (Nota B — `L1-P2-203`):**
  - Problema: Não valida suporte `fullcone` no binário `/sbin/fw3`.
  - Antes (`common.sh:L1247-L1252`): retorna `0` assim que encontra o kmod `xt_FULLCONENAT`.
  - Depois: Após confirmar `has_kmod=1`, exigir que `[ ! -x "${root_prefix}/sbin/fw3" ] || grep -q 'fullcone' "${root_prefix}/sbin/fw3" 2>/dev/null` (evitando falso positivo em `fw3` stock).
  - Impacto: Garante que `FULL_CONE_NAT1` só seja reportado em `fw3` quando `/sbin/fw3` efetivamente suporta gerar a regra `-j FULLCONENAT`.

### 56. `ark_nat_detect_capabilities()` (`root/usr/lib/ark/common.sh:L1256-L1388`) — Nota: B
- **O que faz e papel arquitetural:** Coleta (read-only) 20 atributos de capacidade e topologia NAT (motor firewall, Full Cone kernel/eBPF, `masquerade persistent`, UPnP/IGDv1/pinholes, DMZ, conflito DMZ+UPnP, conflito Flow Offload+Full Cone, escopo IPv4 WAN, IPv6 WAN e classificação `EFFECTIVE_NAT_GRADE`) em formato `KEY=VALUE`.
- **Contrato / forma correta de chamar:** `ark_nat_detect_capabilities` (sem argumentos). Lê `ARK_ROOT`. Depende de `firewall_wan_zone_section()` (`common.sh:L2897`) em `fw3`. Emite 20 linhas `KEY=VALUE` em stdout; exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system.sh:L562` e `root/usr/lib/ark/modules/doctor.sh:L2591` — **ambos** fazem parsing seguro via `while IFS='=' read -r _k _v` (sem `eval` — excelente!).
- **Auditoria de engenharia (`L1-P2-203`):**
  1. **Vazamento de `ARK_ROOT` em `L1336-L1338` (IPv6 via `ubus`) e via `firewall_wan_zone_section()` (`L1286`) e `ark_wan_ipv4_get()` (`L1332`):** Embora `L1339` proteja corretamente `ip -6 addr` com `[ -z "$root_prefix" ]`, `L1336` executa `ubus call network.interface.wan6 status` sem checar `$root_prefix`! E `firewall_wan_zone_section()` (`common.sh:L2897`) chama `uci -q show firewall` sem `-c "$ARK_ROOT/etc/config"`.
  2. **UPnP/Pinholes inferidos apenas por UCI (`L1305-L1309`):** `upnp_active=1` se `upnpd.config.enabled=1`, mesmo se `miniupnpd` estiver parado ou desinstalado; `ipv6_pinholes=1` mesmo quando `upnp_active=0`!
  3. **25+ forks por chamada:** 11 chamadas `_ark_nat_uci` individuais + `ark_firewall_engine` + `ark_has_fw4_fullcone_support` + `ark_wan_ipv4_get` + `ubus wan6`.
  4. **Precisão semântica sobre `masquerade persistent` (`L1299-L1302, L1348-L1362`):** Ver confronto com upstream abaixo — o label `EIM_CONE_STABLE` (`MODERATE_CONE`) superestima levemente o efeito de `NF_NAT_RANGE_PERSISTENT` em WAN single-IP (embora corretamente NÃO o promova a `FULL_CONE_NAT1`).
- **Confronto com upstream:** Verificado no kernel Linux `v6.12` `net/netfilter/nf_nat_core.c:L548-L573` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/net/netfilter/nf_nat_core.c`) e RFC 4787 §4.1/§5 (`https://www.rfc-editor.org/rfc/rfc4787.txt`):
  - A flag `NF_NAT_RANGE_PERSISTENT` (`masquerade persistent` em `root/etc/nftables.d/15-ark-dscp-priority.nft:L150`) remove `tuple->dst.u3` do hash de seleção de **endereço IP externo** (útil em pools SNAT multi-IP). Em uma WAN doméstica de IP único, o conntrack Linux já tenta preservar a porta de origem (EIM na ausência de colisão), e `persistent` não altera a alocação de portas em colisão nem habilita Endpoint-Independent Filtering (EIF — que exige `nft_fullcone` ou `einat-ebpf`, corretamente exigidos em `L1272-L1284`!).
- **Sugestão (Nota B — `L1-P2-203`):**
  - Problema: Vazamento `ARK_ROOT` em `ubus wan6`, `upnp_active` sem checar processo em execução e `ipv6_pinholes=1` mesmo com UPnP desligado.
  - Antes (`common.sh:L1304-L1309, L1336-L1338`):
    ```sh
    	upnp_active=0
    	[ "$(_ark_nat_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ] && upnp_active=1
    	igdv1_enabled=0
    	[ "$(_ark_nat_uci get upnpd.config.igdv1 2>/dev/null || echo 0)" = "1" ] && igdv1_enabled=1
    	ipv6_pinholes=1
    	[ "$(_ark_nat_uci get upnpd.config.ipv6_disable 2>/dev/null || echo 0)" = "1" ] && ipv6_pinholes=0
    	...
    	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    		wan_v6_addr="$(ubus call network.interface.wan6 status ...)"
    	fi
    ```
  - Depois:
    ```sh
    	upnp_active=0
    	if [ "$(_ark_nat_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ]; then
    		if [ -n "$root_prefix" ] || pidof miniupnpd >/dev/null 2>&1; then
    			upnp_active=1
    		fi
    	fi
    	ipv6_pinholes=0
    	if [ "$upnp_active" = "1" ] && [ "$(_ark_nat_uci get upnpd.config.ipv6_disable 2>/dev/null || echo 0)" != "1" ]; then
    		ipv6_pinholes=1
    	fi
    	...
    	if [ -z "$root_prefix" ] && command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    		wan_v6_addr="$(ubus call network.interface.wan6 status 2>/dev/null | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
    	fi
    ```
  - Impacto: Evita falso `OPEN_NAT` com `miniupnpd` morto/ausente, corrige `ipv6_pinholes` quando UPnP está inativo e isola `ARK_ROOT`.

### 57. `ark_fw4_reload_preserving_upnp()` (`root/usr/lib/ark/common.sh:L1391-L1406`) — Nota: B
- **O que faz e papel arquitetural:** Recarrega o firewall (`fw4`) e reinicia `miniupnpd` caso esteja habilitado e em execução, para repopular as chains dinâmicas `upnp_prerouting`/`upnp_forward`/`upnp_postrouting` em `inet fw4` zeradas pelo reload do `fw4`.
- **Contrato / forma correta de chamar:** `ark_fw4_reload_preserving_upnp` (sem argumentos). Lê `ARK_ROOT`. Deve ser chamada sob `ark_mutation.lock`. Exit code sempre `0` (mascara erros!).
- **Chamadores reais e ordem:** `common.sh:L1436`, `root/usr/lib/ark/modules/system.sh:L239,L254,L662`.
- **Auditoria de engenharia (`L1-P1-208`):**
  1. **Bypass dos hooks `/etc/hotplug.d/firewall/*` (`L1393-L1396`):** Chamar `/sbin/fw4 reload` diretamente em vez de `/etc/init.d/firewall reload` recarrega a tabela `inet fw4` e `/etc/nftables.d/*.nft`, mas **pula a execução dos scripts em `/etc/hotplug.d/firewall/*`** (usados por `mwan3`, `banip`, `bcp38`, `sqm` e pelo próprio `99-ark-doctor`)!
  2. **Engole falhas de reload com `|| true` (`L1394, L1396, L1398, L1400`):** Se um snippet `.nft` tiver erro de sintaxe e `fw4 reload` falhar, a função retorna `0` e o chamador (`system.sh:L662`) imprime `ok` para a UI!
  3. **Sem `upnp_lease_file` configurado, o restart ainda perde leases em memória** (embora o `miniupnpd` OpenWrt compile `--leasefile` e por padrão use `/var/run/miniupnpd.leases`, o que restaura mapeamentos ativos no restart!).
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10`) `net/miniupnpd/files/miniupnpd.init:L170-L173, L184-L185, L208-L210` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init`): confirma que `miniupnpd-nftables` usa `upnp_table_name=fw4` e `upnp_nat_table_name=fw4`, portanto `fw4 reload` de fato zera as chains dinâmicas e reiniciar `miniupnpd` é necessário para recriar regras a partir do leasefile.
  - `openwrt/openwrt` `package/network/config/firewall4/files/firewall.init`: `/etc/init.d/firewall reload` chama `fw4 reload` via procd e dispara hotplugs `firewall`.
- **Sugestão (Nota B — `L1-P1-208`):**
  - Problema: `fw4 reload` direto pula `/etc/hotplug.d/firewall/*` e `|| true` oculta erro de compilação do ruleset.
  - Antes (`common.sh:L1391-L1406`):
    ```sh
    	if [ -x "${root_prefix}/sbin/fw4" ]; then
    		"${root_prefix}/sbin/fw4" reload >/dev/null 2>&1 || true
    	elif [ -z "$root_prefix" ] && command -v fw4 >/dev/null 2>&1; then
    		fw4 reload >/dev/null 2>&1 || true
    	elif [ -x "${root_prefix}/etc/init.d/firewall" ]; then
    		"${root_prefix}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
    ```
  - Depois:
    ```sh
    	local rc=0
    	if [ -x "${root_prefix}/etc/init.d/firewall" ]; then
    		"${root_prefix}/etc/init.d/firewall" reload >/dev/null 2>&1 || rc=$?
    	elif [ -x "${root_prefix}/sbin/fw4" ]; then
    		"${root_prefix}/sbin/fw4" reload >/dev/null 2>&1 || rc=$?
    	elif [ -z "$root_prefix" ] && command -v fw4 >/dev/null 2>&1; then
    		fw4 reload >/dev/null 2>&1 || rc=$?
    	fi
    	if [ -z "$root_prefix" ] && [ "$(_ark_nat_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ] && \
    		pidof miniupnpd >/dev/null 2>&1 && [ -x /etc/init.d/miniupnpd ]; then
    		/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
    	fi
    	return "$rc"
    ```
  - Impacto: Preserva hotplugs de firewall (`mwan3`, `banip`, `bcp38`, `sqm` e `99-ark-doctor`) e propaga falhas reais de ruleset nftables.

### 58. `ark_optimize_nat_endpoint_independent()` (`root/usr/lib/ark/common.sh:L1412-L1452`) — Nota: B
- **O que faz e papel arquitetural:** Cura eventual drift legado em `/usr/share/firewall4/templates/zone-masq.uc` (restaurando de `/rom/`) e reconcilia a preferência `equipe_dashboard.nat.fullcone_mode` com UCI `firewall` em `fw4` e `fw3`.
- **Contrato / forma correta de chamar:** `ark_optimize_nat_endpoint_independent` (sem argumentos). Lê `ARK_ROOT`. Deve ser chamada sob lock de mutação ou no boot (`ark-firewall-guard`). Exit code `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-firewall-guard:L21`, `tests/test_firewall_engine.py:L212,L227`.
- **Auditoria de engenharia (`L1-P1-207`):**
  1. **Assimetria `fw3` vs `fw4` violando opt-in e preservação de estado (`L1440-L1448`):**
     - No ramo `fw4` (`L1428`), só aplica `fullcone` se `pref_mode` for explicitamente `1` ou `2` (opt-in limpo!).
     - No ramo `fw3` (`L1440`), testa `if [ "$pref_mode" != "0" ] && ark_has_fw3_fullcone_support;` — quando `pref_mode` está **vazio** (instalação limpa sem escolha do usuário!), `"" != "0"` é **VERDADEIRO**, ativando `firewall.$z.fullcone=1` **sem consentimento e sem capturar `equipe_dashboard.nat.saved_fullcone`**!
  2. **Não reconcilia `pref_mode="0"`:** Se o usuário desligou Full Cone (`fullcone_mode=0`) e um upgrade restaurou `firewall.@defaults[0].fullcone=1` (ou `firewall.$z.fullcone=1` em `fw3`), a função não reverte.
  3. **Cópia não-atômica em overlayfs (`L1425`):** `cp -f "$rom_tpl" "$cur_tpl"` escreve no lugar (preferir `.tmp.$$` + `mv -f`).
  4. **Chama `firewall_wan_zone_section` (`L1441`)** que ignora `ARK_ROOT`.
- **Confronto com upstream:** `openwrt/firewall4` `root/usr/share/firewall4/templates/zone-masq.uc` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`) emite `masquerade comment "!fw4: ..."` (sem `persistent`), confirmando a assinatura de cura em `L1423-L1424`.
- **Sugestão (Nota B — `L1-P1-207`):**
  - Problema: `fw3` ativa `fullcone=1` sem consentimento quando `pref_mode=""` e sem salvar `saved_fullcone`.
  - Antes (`common.sh:L1440-L1448`):
    ```sh
    	elif is_fw3; then
    		local z
    		if [ "$pref_mode" != "0" ] && ark_has_fw3_fullcone_support; then
    			z="$(firewall_wan_zone_section 2>/dev/null || echo '')"
    			if [ -n "$z" ]; then
    				if [ "$(_ark_nat_uci get "firewall.$z.fullcone" 2>/dev/null || echo 0)" != "1" ]; then
    					_ark_nat_uci set "firewall.$z.fullcone=1"
    ```
  - Depois:
    ```sh
    	elif is_fw3; then
    		local z cur_fc saved_fc
    		if [ "$pref_mode" = "1" ] && ark_has_fw3_fullcone_support; then
    			z="$(firewall_wan_zone_section 2>/dev/null || echo '')"
    			if [ -n "$z" ]; then
    				cur_fc="$(_ark_nat_uci get "firewall.$z.fullcone" 2>/dev/null || true)"
    				if [ "$cur_fc" != "1" ]; then
    					saved_fc="$(_ark_nat_uci get equipe_dashboard.nat.saved_fullcone 2>/dev/null || true)"
    					[ -n "$saved_fc" ] || _ark_nat_uci set "equipe_dashboard.nat.saved_fullcone=${cur_fc:-__unset__}"
    					_ark_nat_uci set "firewall.$z.fullcone=1"
    					_ark_nat_uci commit firewall 2>/dev/null || true
    					_ark_nat_uci commit equipe_dashboard 2>/dev/null || true
    					[ -x "${root_prefix}/etc/init.d/firewall" ] && "${root_prefix}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
    				fi
    			fi
    		fi
    ```
  - Impacto: Restaura simetria opt-in entre `fw3` e `fw4` e preserva o estado original em `saved_fullcone`.

### 59. `ark_sync_clat_p2p_routes()` (`root/usr/lib/ark/common.sh:L1457-L1502`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza a tabela de roteamento PBR `5200` e as regras `ip -4 rule` (`895`, `900`, `902`) para `fwmark 0x1450` (Smart Split-CLAT), roteando tráfego UDP P2P/STUN/jogos pela WAN IPv4 nativa enquanto TCP/QUIC 443 seguem pelo CLAT Cloudflare Anycast (`ark_clat6`).
- **Contrato / forma correta de chamar:** `ark_sync_clat_p2p_routes` (sem argumentos). Lê `ARK_ROOT` (retorna `0` imediatamente se `ARK_ROOT` não vazio — bom isolamento!). Exit code `0`.
- **Chamadores reais e ordem:** `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene:L32,L41`, `root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1479,L1556`, `root/usr/lib/ark/modules/doctor.sh:L2534`.
- **Auditoria de engenharia (`L1-P1-206`):**
  1. **Limpeza incompleta no ramo `else` quando WAN perde IPv4 (`L1497-L1500`):** Quando `wan_dev` ou `wan_ip` ficam vazios (ex.: queda temporária da WAN IPv4), `L1498` remove **apenas** a regra de prioridade `900` (`from "$wan_ip"`), deixando as regras **`895` e `902` (`fwmark 0x1450`) órfãs** na RPDB do kernel! Compare com `L1467-L1469`, que limpa corretamente todas as três (`895`, `900`, `902`).
  2. **4 forks de `jsonfilter` sobre o mesmo JSON (`L1478-L1481`):** Executa `printf | jsonfilter` 4 vezes seguidas; uma única chamada `jsonfilter -s "$status_json" -e ...` extrai os 3 campos em 1 fork.
  3. **Janela não-atômica em `L1491-L1496`:** Deleta regras e readiciona uma a uma; breve janela sub-ms durante `ifup` (inerente sem `ip -batch`).
  4. **Acerto verificado:** Prioridades `895/900/902` ficam abaixo da faixa `1001–2050` do `mwan3` (sem colisão!) e `suppress_prefixlength 0` é de fato suportado no BusyBox `ip rule` (ver abaixo!).
  5. `SC2155` em `L1463-L1464`.
- **Confronto com upstream:** Verificado diretamente em `mirror/busybox` `networking/libiproute/iprule.c:L38` (`https://raw.githubusercontent.com/mirror/busybox/master/networking/libiproute/iprule.c`) e `1_30_stable` (`https://raw.githubusercontent.com/mirror/busybox/1_30_stable/networking/libiproute/iprule.c`): BusyBox `ip rule` suporta nativamente `suppress_prefixlength` desde OpenWrt 19.07 até 25.12!
- **Sugestão (Nota B — `L1-P1-206`):**
  - Problema: Ramo `else` deixa prioridades `895` e `902` órfãs quando WAN perde IPv4; 4 forks `jsonfilter`.
  - Antes (`common.sh:L1497-L1500`):
    ```sh
    	else
    		while ip -4 rule del priority 900 2>/dev/null; do :; done
    		ip -4 route flush table 5200 2>/dev/null || true
    	fi
    ```
  - Depois:
    ```sh
    	else
    		while ip -4 rule del priority 895 2>/dev/null; do :; done
    		while ip -4 rule del priority 900 2>/dev/null; do :; done
    		while ip -4 rule del priority 902 2>/dev/null; do :; done
    		ip -4 route flush table 5200 2>/dev/null || true
    	fi
    ```
  - Impacto: Mantém a RPDB limpa em quedas de WAN IPv4 sem deixar regras `fwmark 0x1450` órfãs.

### 60. `ark_graceful_pppoe_teardown()` (`root/usr/lib/ark/common.sh:L1506-L1532`) — Nota: B
- **O que faz e papel arquitetural:** Encerra graciosamente todas as interfaces WAN `proto=pppoe` ativas via `ifdown` antes de reboot/shutdown, garantindo que `pppd` envie PPPoE PADT (RFC 2516) ao BRAS do provedor para evitar sessão zumbi/lockout de 60–180s ao religar.
- **Contrato / forma correta de chamar:** `ark_graceful_pppoe_teardown` (sem argumentos). Lê `ARK_ROOT` (no-op seguro se `ARK_ROOT` não vazio). Depende de `active_wan_networks()` (`common.sh:L2724`). Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L1542` (`ark_safe_storage_reboot`).
- **Auditoria de engenharia (`L1-P2-210`):**
  1. **`usleep 500000 2>/dev/null || sleep 1` (`L1528`):** Confirmado no upstream OpenWrt que `BUSYBOX_DEFAULT_USLEEP=n` em 19.07, 24.10 e 25.12! Logo `usleep` sempre falha (7 execs/buscas PATH desperdiçadas) e cai em `sleep 1`, dobrando a espera máxima de 3,5 s para **7 segundos**.
  2. **Nome rígido `/sys/class/net/pppoe-${w}` (`L1512, L1522`):** Funciona para `wan`/`wan2`, mas falha se o nome da interface exceder `IFNAMSIZ` (15 caracteres, ex.: `pppoe-wan_fibra` truncado) ou usar `l3_device` diferente; consultar `ubus` `l3_device` com fallback `pppoe-${w}` é mais seguro.
  3. **Processos `ifdown "$w" &` (`L1514`) não recebem `wait`** antes de retornar.
- **Confronto com upstream:**
  - `openwrt/openwrt` (`openwrt-24.10`) `package/network/services/ppp/files/ppp.sh:L200,L263-L264` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`): `ifdown` aciona `proto_pppoe_teardown` -> `proto_kill_command`, enviando `SIGTERM` ao `pppd` que transmite LCP Terminate-Request e PPPoE PADT conforme RFC 2516 §5.5 (`https://www.rfc-editor.org/rfc/rfc2516.txt`).
  - `openwrt/openwrt` `package/utils/busybox/Config-defaults.in`: `BUSYBOX_DEFAULT_USLEEP=n` em `openwrt-19.07:L866`, `openwrt-24.10:L902` e `openwrt-25.12:L905`.
- **Sugestão (Nota B — `L1-P2-210`):**
  - Problema: `usleep` inexistente no BusyBox padrão dobra timeout para 7 s sem necessidade; `ifdown &` sem `wait`.
  - Antes (`common.sh:L1519-L1530`):
    ```sh
    	while [ "$wait_cnt" -lt 7 ]; do
    		...
    		usleep 500000 2>/dev/null || sleep 1
    		wait_cnt=$((wait_cnt + 1))
    	done
    ```
  - Depois:
    ```sh
    	while [ "$wait_cnt" -lt 4 ]; do
    		...
    		sleep 1
    		wait_cnt=$((wait_cnt + 1))
    	done
    	wait 2>/dev/null || true
    ```
  - Impacto: Limita o tempo real de espera a 4 s determinísticos sem forks falhos de `usleep` e aguarda encerramento limpo dos subshell `ifdown`.

### 61. `ark_safe_storage_reboot()` (`root/usr/lib/ark/common.sh:L1538-L1632`) — Nota: C
- **O que faz e papel arquitetural:** Sequência completa de desligamento seguro antes de reboot/poweroff: encerra PPPoE (PADT), pausa/para Transmission e Aria2, para servidores web/DB/compartilhamentos, faz flush de Starlink/NetWatch/`nlbwmon`, sincroniza buffers (`sync`) e remonta `/mnt/*` como `ro`.
- **Contrato / forma correta de chamar:** `ark_safe_storage_reboot` (sem argumentos). Lê `ARK_ROOT`. Deve ser invocada antes de `/sbin/reboot` ou no `stop()` do `ark-safe-shutdown`. Exit code `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-safe-shutdown:L24`, `root/usr/lib/ark/modules/system.sh:L2237`, `root/usr/lib/ark/modules/devices.sh:L2309`, `tests/test_netwatch.py:L1025`.
- **Auditoria de engenharia (`L1-P1-204`, `L1-P2-210`):**
  1. **Exposição de senha RPC + word-splitting/globbing em `transmission-remote` (`L1554, L1556`, `SC2086`):**
     - `t_auth="-n ${t_user}:${t_pass}"` expandido **sem aspas** em `transmission-remote "$t_port" $t_auth -t all --stop` quebra quando `t_pass` contém espaços ou metacaracteres (`*`, `?`, `[`), **e** expõe usuário/senha em texto claro na linha de comando (`/proc/<pid>/cmdline`). O `transmission-remote` suporta nativamente a variável de ambiente `TR_AUTH` com `--authenv` (`-ne`)!
  2. **`killall -USR1 nlbwmon` assíncrono antes de `sync` (`L1613-L1618`):**
     - Confirmado no código-fonte upstream do `nlbwmon`: `SIGUSR1` aciona `handle_shutdown()`, que compacta e grava o banco persistente (`save_persistent` + `database_save`) e sai do `uloop`. Como `killall -USR1` retorna imediatamente sem esperar o processo terminar, `sync` (`L1618`) e o `reboot` subsequente podem ocorrer **enquanto o `nlbwmon` ainda está gravando o arquivo `.db.gz`**, arriscando truncamento do banco de tráfego!
  3. **Vazamento perigoso de `ARK_ROOT` (`L1545, L1562, L1570-L1571, L1575, L1580, L1583, L1587-L1588, L1613-L1614`):** Mesmo quando `ARK_ROOT` está definido (como em `tests/test_netwatch.py:L1025`), executa `pidof` e **`killall -TERM`/`-9`/`-USR1` contra processos reais do host** (`transmission-daemon`, `aria2c`, `nlbwmon`)!
  4. **Remount `/mnt/*` frágil (`L1625`, `SC2013`):** `for mp in $(awk '$2 ~ /^\/mnt\/[^ ]+/ {print $2}' /proc/mounts)` falha em mountpoints com espaço (codificados como `\040` em `/proc/mounts`) e tenta remontar diretórios pais antes de submounts aninhados (`EBUSY`); deve iterar em ordem reversa (`sort -r`) com `while IFS= read -r mp`.
  5. **`usleep 500000 || sleep 1` (`L1567, L1584`):** Com `BUSYBOX_DEFAULT_USLEEP=n`, dobra esperas de 3 s para 6 s cada. `SC2155` em `L1548-L1553`. `sync` triplo (`L1618-L1620`) é inofensivo (no Linux `sync(2)` já é síncrono).
- **Confronto com upstream:**
  - `transmission/transmission` `utils/remote.cc:L274,L2642` (`https://raw.githubusercontent.com/transmission/transmission/main/utils/remote.cc`): `--authenv` (`-ne`) lê `TR_AUTH="user:pw"` do ambiente, evitando exposição em argv.
  - `jow-/nlbwmon` `nlbwmon.c:L109-L125, L362-L364` (`https://raw.githubusercontent.com/jow-/nlbwmon/master/nlbwmon.c`): `SIGUSR1` chama `handle_shutdown()`, grava banco persistente + temporário e encerra `uloop_run()`.
- **Sugestão (Nota C — `L1-P1-204`):**
  - Problema: Senha Transmission sem aspas em argv, `nlbwmon -USR1` sem espera antes de `sync`, `killall` vazando sob `ARK_ROOT` e remount sem ordem reversa.
  - Antes (`common.sh:L1545-L1557, L1613-L1628`):
    ```sh
    	if pidof transmission-daemon >/dev/null 2>&1; then
    		...
    		[ -n "$t_user" ] && t_auth="-n ${t_user}:${t_pass}"
    		transmission-remote "$t_port" $t_auth -t all --stop >/dev/null 2>&1 || true
    	...
    	if pidof nlbwmon >/dev/null 2>&1; then
    		killall -USR1 nlbwmon 2>/dev/null || true
    	fi
    	sync; sync; sync
    	if [ -z "$root_prefix" ] && [ -r /proc/mounts ]; then
    		for mp in $(awk '$2 ~ /^\/mnt\/[^ ]+/ {print $2}' /proc/mounts 2>/dev/null); do
    			mount -o remount,ro "$mp" >/dev/null 2>&1 || true
    		done
    	fi
    ```
  - Depois:
    ```sh
    	if [ -z "$root_prefix" ] && pidof transmission-daemon >/dev/null 2>&1; then
    		...
    		if [ -n "$t_user" ]; then
    			TR_AUTH="${t_user}:${t_pass}" transmission-remote "$t_port" -ne -t all --stop >/dev/null 2>&1 || \
    				transmission-remote "$t_port" -n "${t_user}:${t_pass}" -t all --stop >/dev/null 2>&1 || true
    		else
    			transmission-remote "$t_port" -t all --stop >/dev/null 2>&1 || true
    		fi
    	...
    	if [ -z "$root_prefix" ] && pidof nlbwmon >/dev/null 2>&1; then
    		killall -USR1 nlbwmon 2>/dev/null || true
    		local nl_wait=0
    		while pidof nlbwmon >/dev/null 2>&1 && [ "$nl_wait" -lt 3 ]; do
    			sleep 1; nl_wait=$((nl_wait + 1))
    		done
    	fi
    	sync
    	if [ -z "$root_prefix" ] && [ -r /proc/mounts ]; then
    		awk '$2 ~ /^\/mnt\// {gsub(/\\040/, " ", $2); print $2}' /proc/mounts 2>/dev/null | sort -r | while IFS= read -r mp; do
    			mount -o remount,ro "$mp" >/dev/null 2>&1 || true
    		done
    	fi
    ```
  - Impacto: Protege credenciais Transmission, garante integridade do banco `nlbwmon` antes do `sync`/reboot, blinda o host sob `ARK_ROOT` e corrige remount de USBs aninhados ou com espaços.

### 62. `ark_harden_transmission_config()` (`root/usr/lib/ark/common.sh:L1635-L1690`) — Nota: B
- **O que faz e papel arquitetural:** Endurece `/etc/config/transmission` para desempenho e privacidade (desativa UPnP, LPD e uTP; exige criptografia `>= 1`; limita `peer_limit_per_torrent <= 60` e `peer_limit_global <= 180`; remove `nice 10`).
- **Contrato / forma correta de chamar:** `ark_harden_transmission_config` (sem argumentos). Lê `ARK_ROOT`. Modifica e faz `uci commit transmission`, mas **não reinicia** o serviço `transmission`. Exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system.sh:L2219` (`transmission-harden`). **Lacuna do chamador:** `system.sh:L2218-L2221` apenas chama `ark_harden_transmission_config` e `echo ok` sem reiniciar `/etc/init.d/transmission`, portanto as mudanças não entram em vigor no daemon já rodando até reinício manual!
- **Auditoria de engenharia (`L1-P1-214`):**
  1. **Inconsistência `'0'` vs `'false'` causando reescrita desnecessária na flash (`L1642-L1645, L1655-L1658` vs `L1661-L1664`):**
     - `transmission.init` (`append_params`) grava o valor UCI **literalmente** em `settings.json` (`"$p": $v,`).
     - O pacote oficial `transmission` do OpenWrt traz `option lpd_enabled false` e `option port_forwarding_enabled true` em `/etc/config/transmission`. Embora a `libtransmission` (`variant.h:L440-L472`) aceite tanto `false` quanto inteiro `0`, `L1655` compara `[ "$(uci get ...lpd_enabled)" != "0" ]` e sobrescreve o default válido `'false'` para `'0'`, gerando `uci commit` inútil na flash e misturando `0` e `false` no mesmo arquivo (já que `L1662` usa `'false'` para `utp_enabled`)!
  2. **Comparações inteiras sem validação (`L1668, L1674`):** `[ "$p_torrent" -gt 80 ]` e `[ "$p_global" -gt 250 ]` não validam se o valor é numérico nem redirecionam `2>/dev/null` — um valor não-numérico no UCI gera erro `ash: illegal number` no stderr.
  3. **Sem preservação de estado (`saved_*`):** Sobrescreve 7 opções do usuário sem capturar valores originais (contraria diretriz de reversibilidade).
  4. `SC2155` em `L1648, L1667, L1673` e 14 forks `uci` separados.
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10`) `net/transmission/files/transmission.init:L12-L22, L112-L128` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/transmission/files/transmission.init`) e `net/transmission/files/transmission.config:L8,L26,L32,L35-L36,L43,L75` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/transmission/files/transmission.config`): esquema canônico usa `true`/`false` para opções booleanas (`lpd_enabled false`, `port_forwarding_enabled true`, `utp_enabled true`).
  - `transmission/transmission` `libtransmission/variant.h:L440-L472` (`https://raw.githubusercontent.com/transmission/transmission/main/libtransmission/variant.h`): `tr_variant::value_if<bool>()` coage `0`/`1` para `false`/`true`, portanto `'0'` não quebra o daemon, sendo defeito de consistência/flash e não crash.
- **Sugestão (Nota B — `L1-P1-214`):**
  - Problema: Reescrita de `'false'` -> `'0'`, comparação `-gt` sem guarda numérica e falta de restart/estado salvo.
  - Antes (`common.sh:L1642-L1677`):
    ```sh
    if [ "$(uci -q ... get transmission.@transmission[0].port_forwarding_enabled)" != "0" ]; then
    	uci -q ... set transmission.@transmission[0].port_forwarding_enabled='0'
    ...
    if [ "$(uci -q ... get transmission.@transmission[0].lpd_enabled)" != "0" ]; then
    	uci -q ... set transmission.@transmission[0].lpd_enabled='0'
    ...
    if [ -z "$p_torrent" ] || [ "$p_torrent" -gt 80 ]; then
    ```
  - Depois:
    ```sh
    local pf lpd utp
    pf="$(_ark_nat_uci get transmission.@transmission[0].port_forwarding_enabled 2>/dev/null || true)"
    case "$pf" in 0|false) ;; *) _ark_nat_uci set transmission.@transmission[0].port_forwarding_enabled='false'; changed=1 ;; esac
    lpd="$(_ark_nat_uci get transmission.@transmission[0].lpd_enabled 2>/dev/null || true)"
    case "$lpd" in 0|false) ;; *) _ark_nat_uci set transmission.@transmission[0].lpd_enabled='false'; changed=1 ;; esac
    ...
    case "$p_torrent" in ''|*[!0-9]*) p_torrent=999 ;; esac
    if [ "$p_torrent" -gt 80 ]; then
    	_ark_nat_uci set transmission.@transmission[0].peer_limit_per_torrent='60'; changed=1
    fi
    ```
    (e se `changed=1` e `[ -z "$root_prefix" ]` e `pidof transmission-daemon >/dev/null 2>&1`, recarregar/reiniciar `/etc/init.d/transmission`).
  - Impacto: Alinha 100% com `transmission.config` do OpenWrt, elimina escritas espúrias na flash e evita erros em `[ -gt ]`.

### 63. `ark_cleanup_dhcpv6_orphans()` (`root/usr/lib/ark/common.sh:L1693-L1711`) — Nota: D
- **O que faz e papel arquitetural:** Identifica e encerra processos `odhcp6c` órfãos (com `PPid == 1`, reparentados após queda/restart anormal do `netifd`) para evitar avalanches concorrentes de eventos DHCPv6 no `netifd`.
- **Contrato / forma correta de chamar:** `ark_cleanup_dhcpv6_orphans` (sem argumentos). **Contrato quebrado:** retorna `return $cleaned` (número de processos mortos!) como exit code.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-safe-shutdown:L14`, `root/etc/uci-defaults/99-ark-router-theme:L57`, `root/usr/lib/ark/modules/doctor.sh:L953` (todos obrigados a usar `|| true`), e `tests/test_wan_matrix.py:L340` (que usa `&& ark_cleanup_dhcpv6_orphans` — **falharia se algum órfão fosse realmente limpo!**).
- **Auditoria de engenharia — 3 BUGS P0 (`L1-P0-206`):**
  1. **`sleep 0.2` SEM FALLBACK falha imediatamente no BusyBox padrão OpenWrt 19.07–25.12 (`L1705`):**
     - Verificado no upstream: `BUSYBOX_DEFAULT_FLOAT_DURATION=n` em OpenWrt 19.07, 24.10 e 25.12!
     - BusyBox `sleep 0.2` aborta em 0 ms imprimindo `sleep: invalid number '0.2'` no stderr, fazendo `kill -9 "$pid"` (`L1706`) disparar imediatamente após `kill -15 "$pid"` (`L1704`) sem qualquer janela de encerramento gracioso!
  2. **Exit code semântico quebrado (`return $cleaned`, `L1710`):** Retorna `1` quando limpa 1 órfão (parecendo erro em cadeias `&&` e scripts com `set -e`) e faz wrap-around mod 256!
  3. **Ignora `ARK_ROOT` (`L1696-L1708`):** Varre `pgrep`/`/proc` do host e envia `kill -9` a processos `odhcp6c` reais do host durante testes com `ARK_ROOT`!
  4. **Precedência ineficiente em `L1696`:** `pgrep -x odhcp6c || ps w | awk '/[o]dhcp6c/ {print $1}'` sempre executa o fallback `ps w | awk` (2 forks extras!) quando não há nenhum `odhcp6c` rodando (`pgrep` sai com `1`), além de `awk '/[o]dhcp6c/'` poder casar scripts com `odhcp6c` no argumento (não apenas `comm` exato).
  - **Acerto técnico confirmado:** A heurística `PPid == 1` é **correta** no OpenWrt, pois sob operação normal o `netifd` lança `odhcp6c` como filho direto (`PPid == pidof netifd`), só virando `PPid == 1` quando órfão!
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/utils/busybox/Config-defaults.in`: `BUSYBOX_DEFAULT_FLOAT_DURATION=n` (`openwrt-19.07:L181`, `openwrt-24.10:L187`, `openwrt-25.12:L190`); `mirror/busybox` `libbb/duration.c:L84-L88` (`https://raw.githubusercontent.com/mirror/busybox/master/libbb/duration.c`).
  - `openwrt/netifd` `proto-shell.c` (`https://raw.githubusercontent.com/openwrt/netifd/master/proto-shell.c`): confirma `odhcp6c` gerenciado como subprocesso filho direto do `netifd`.
- **Sugestão (Nota D — `L1-P0-206`):**
  - Problema: `sleep 0.2` quebrado no BusyBox padrão, exit code `$cleaned` invertido e falta de isolamento `ARK_ROOT`.
  - Antes (`common.sh:L1693-L1711`):
    ```sh
    ark_cleanup_dhcpv6_orphans() {
    	local pid
    	local cleaned=0
    	for pid in $(pgrep -x odhcp6c 2>/dev/null || ps w 2>/dev/null | awk '/[o]dhcp6c/ {print $1}'); do
    		...
    			kill -15 "$pid" 2>/dev/null || true
    			sleep 0.2
    			kill -9 "$pid" 2>/dev/null || true
    			cleaned=$((cleaned + 1))
    		fi
    	done
    	return $cleaned
    }
    ```
  - Depois:
    ```sh
    ark_cleanup_dhcpv6_orphans() {
    	[ -z "${ARK_ROOT:-}" ] || return 0
    	local pid pids ppid
    	if command -v pgrep >/dev/null 2>&1; then
    		pids="$(pgrep -x odhcp6c 2>/dev/null || true)"
    	else
    		pids="$(pidof odhcp6c 2>/dev/null || true)"
    	fi
    	for pid in $pids; do
    		[ -n "$pid" ] && [ -r "/proc/$pid/status" ] || continue
    		ppid="$(awk '/^PPid:/ {print $2; exit}' "/proc/$pid/status" 2>/dev/null)"
    		if [ "$ppid" = "1" ]; then
    			logger -t ark-anti-zombie "Encerrando processo odhcp6c orfao (PID $pid, PPID 1) para evitar loops de recarga..."
    			kill -TERM "$pid" 2>/dev/null || true
    			sleep 1
    			kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
    		fi
    	done
    	return 0
    }
    ```
  - Impacto: Concede janela real de 1 s antes de `SIGKILL` sem erro BusyBox, normaliza exit code POSIX (`0`), elimina 2 forks quando sem `odhcp6c` e protege o host sob `ARK_ROOT`.

### 64. `ark_sanitize_wan6_config()` (`root/usr/lib/ark/common.sh:L1714-L1804`) — Nota: D
- **O que faz e papel arquitetural:** Sanitiza interfaces `proto=dhcpv6` em `/etc/config/network`: remove interfaces órfãs/duplicadas, força `device=@<parent>` e `ifname=@<parent>`, e define `reqaddress=try`, `reqprefix=auto`, `norelease=1`.
- **Contrato / forma correta de chamar:** `ark_sanitize_wan6_config` (sem argumentos). Lê `ARK_ROOT`. Depende de `ark_is_satellite_or_ap()` e `firewall_wan_zone_section()`. Exit code `0`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-safe-shutdown:L15`, `root/etc/uci-defaults/99-ark-router-theme:L56`, `root/usr/lib/ark/modules/doctor.sh:L954`, `tests/test_wan_matrix.py:L340`.
- **Auditoria de engenharia — MÚLTIPLOS BUGS P0 (`L1-P0-208`):**
  1. **Deleção destrutiva de interfaces `proto=dhcpv6` legítimas não-WAN ou IPv6-only (`L1724-L1756`):**
     - Itera **todas** as interfaces `proto=dhcpv6` de `/etc/config/network` (não apenas `wan6`/`wan*_6`!).
     - Se o usuário possui uma interface IPv6 cliente legítima como `wwan6` (repeater Wi-Fi sem seção `wwan` IPv4), `mgmt6`, `isp_v6` ou `vlan6`, `L1739-L1740` deriva `parent_wan="wwan"`/`"mgmt"`/`"vlan"`, vê que `network.$parent_wan` não existe em `L1746` e **DELETA `network.$sec` (`L1750`) sem aviso nem backup!**
     - Mesmo para `wan6`, em ISPs **IPv6-only sobre VLAN dedicada** (ex.: `wan6` em `eth0.10` enquanto `wan` está desabilitada ou em outra VLAN), `L1776` sobrescreve `device` para `@wan`, quebrando a conectividade IPv6!
  2. **Mutação de `firewall` NUNCA commitada (`L1752, L1763` vs `L1800`):**
     - Quando remove seção órfã ou duplicada, executa `$uci_cmd del_list "firewall.$z.network=$sec"`, alterando o staging `/tmp/.uci/firewall`, mas `L1800` só faz `uci commit network` — **jamais chama `uci commit firewall`**! O delta fica pendente no staging de `firewall` indefinidamente.
  3. **Bug de word-splitting em `$uci_cmd` com espaços em `ARK_ROOT` (`L1722`):** Idêntico a `L1104` — quebra `-c "$root_prefix/etc/config"` em múltiplos tokens se o caminho de `ARK_ROOT` tiver espaços!
  4. **Injeção de opção legada `ifname` no OpenWrt 21.02–25.12 (`L1774-L1778`):** Exige `[ "$cur_ifname" != "$canonical_dev" ]` e grava **ambos** `device=@wan` e `ifname=@wan`. Em qualquer OpenWrt 22.03/24.10/25.12 limpo (que usa apenas `device='@wan'`), `cur_ifname` é vazio -> dispara reescrita + `uci commit network` indevidos injetando a opção deprecated `ifname` (que gera aviso de migração no LuCI moderno)!
  5. **Vazamento de `ARK_ROOT` indireto** via `ark_is_satellite_or_ap` (`L1719`) e `firewall_wan_zone_section` (`L1751, L1762`). `SC2155` em 8 linhas (`L1725..L1792`).
- **Confronto com upstream:**
  - `openwrt/netifd` `interface.c:L52-L53, L1109-L1113` (`https://raw.githubusercontent.com/openwrt/netifd/master/interface.c`): `IFACE_ATTR_IFNAME` é marcado `/* Backward compatibility */`; quando `device` está presente, `netifd` ignora `ifname`. `ifname` só é necessário em OpenWrt 19.07 (`is_fw3`).
  - `openwrt/openwrt` (`openwrt-24.10`) `package/network/ipv6/odhcp6c/files/dhcpv6.sh:L10-L18` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.sh`): confirma as opções oficiais `reqaddress` (`try`|`force`|`none`), `reqprefix` (`auto`|`no`|`0..64`) e `norelease` (`bool`, passa `-k` ao `odhcp6c`).
- **Sugestão (Nota D — `L1-P0-208`):**
  - Problema: Deleta interfaces `dhcpv6` não-WAN, deixa `firewall` sem commit, `$uci_cmd` quebra com espaços e injeta `ifname` obsoleto em OpenWrt 22.03–25.12.
  - Antes (`common.sh:L1722-L1802`): itera todo `proto=dhcpv6` via `$uci_cmd`, grava sempre `device` + `ifname`, e commita só `network`.
  - Depois (resumo das correções essenciais):
    ```sh
    	local changed=0 changed_fw=0 sec
    	for sec in $(_ark_nat_uci show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9a-zA-Z_]*\)=interface$/\1/p'); do
    		local proto dev parent_wan canonical_dev
    		proto="$(_ark_nat_uci get "network.$sec.proto" || true)"
    		[ "$proto" = "dhcpv6" ] || continue
    		# ... (derivar parent_wan somente para seções wan6/wan*_6; pular se wan tiver proto=none ou VLAN dedicada diferente) ...
    		# Ao remover órfã/duplicada:
    		if [ -n "$z" ]; then
    			_ark_nat_uci del_list "firewall.$z.network=$sec" 2>/dev/null && changed_fw=1 || true
    		fi
    		# Gravar ifname SOMENTE em fw3 (19.07/21.02); em fw4 usar apenas device:
    		if is_fw3; then
    			if [ "$dev" != "$canonical_dev" ] || [ "$cur_ifname" != "$canonical_dev" ]; then
    				_ark_nat_uci set "network.$sec.device=$canonical_dev"
    				_ark_nat_uci set "network.$sec.ifname=$canonical_dev"
    				changed=1
    			fi
    		else
    			if [ "$dev" != "$canonical_dev" ]; then
    				_ark_nat_uci set "network.$sec.device=$canonical_dev"
    				changed=1
    			fi
    		fi
    	done
    	[ "$changed" -eq 1 ] && _ark_nat_uci commit network 2>/dev/null || true
    	[ "$changed_fw" -eq 1 ] && _ark_nat_uci commit firewall 2>/dev/null || true
    ```
  - Impacto: Impede deleção de interfaces IPv6 customizadas (`wwan6`, `mgmt6`, `isp_v6` e `vlan6`), commita `firewall` consistentemente, suporta espaços em `ARK_ROOT` e não polui OpenWrt 24.10/25.12 com `ifname` obsoleto.

### 65. `ark_rfc9096_odhcpd_ok()` (`root/usr/lib/ark/common.sh:L1806-L1816`) — Nota: C
- **O que faz e papel arquitetural:** Verifica se as configurações RFC 9096 (depreciação de prefixos IPv6 obsoletos na LAN) estão presentes no `odhcpd` (`/etc/config/dhcp`).
- **Contrato / forma correta de chamar:** `ark_rfc9096_odhcpd_ok` (sem argumentos). Lê `ARK_ROOT`. Exit code `0` se conforme, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L1865` (`ark_sanitize_lan_ipv6`), `root/usr/lib/ark/modules/doctor.sh:L976`, `tests/test_sqm_reliability.py:L766`.
- **Auditoria de engenharia (`L1-P0-208`, `L1-P1-205`):**
  1. **Exige opção REMOVIDA `dhcp.lan.ra_useleasetime='0'` no OpenWrt 24.10 e 25.12 (`L1814`):**
     - Verificado no código-fonte real do `odhcpd`: `ra_useleasetime` existiu até `openwrt-23.05`, mas foi **REMOVIDA** no `odhcpd` do OpenWrt 24.10 (`b14cf98c`) e 25.12 (`5d7be43f`)!
     - Consequência: Em um OpenWrt 25.12 limpo — onde o próprio `odhcpd.defaults` já configurou `piodir=/tmp/odhcpd-piodir` e os defaults do daemon já são `max_preferred_lifetime=45m` / `max_valid_lifetime=90m` — `ark_rfc9096_odhcpd_ok()` **falha sempre** (retorna `1`), forçando o `doctor.sh` a reportar WARN e gravar a opção morta `ra_useleasetime='0'`!
     - Inversamente, no OpenWrt 24.10, `piodir` ainda **não existe** no `odhcpd` (`b14cf98c`), e no OpenWrt 19.07–23.05 nenhuma das três (`piodir`, `max_preferred_lifetime`, `max_valid_lifetime`) existe no daemon (são ignoradas silenciosamente).
  2. **Bug de word-splitting em `$uci_cmd` com espaços em `ARK_ROOT` (`L1808`):** Idêntico a `L1104` e `L1722`.
  3. **Nota de conformidade confirmada sobre `/tmp/odhcpd-piodir` (`L1811`):** O próprio `odhcpd.defaults` do OpenWrt 25.12 (`L53,L130`) adota exatamente `piodir=/tmp/odhcpd-piodir` (tmpfs) para evitar desgaste de flash NOR/NAND — portanto o caminho `/tmp/odhcpd-piodir` **está alinhado com o upstream OpenWrt 25.12** (com o trade-off conhecido de cobrir renumeração PPPoE em runtime, mas não renumeração através de reboot frio conforme RFC 9096 §3.5).
  4. **6 forks `uci`** por chamada.
- **Confronto com upstream:** Verificado diretamente em `openwrt/odhcpd` (`src/config.c`) nos commits exatos empacotados pelo OpenWrt:
  - `openwrt-23.05` (`d8118f6e`, `https://raw.githubusercontent.com/openwrt/odhcpd/d8118f6e76e5519881f9a37137c3a06b3cb60fd2/src/config.c`): `ra_useleasetime=True`, `piodir=False`, `max_preferred_lifetime=False`, `max_valid_lifetime=False`.
  - `openwrt-24.10` (`b14cf98c`, `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c`): `max_preferred_lifetime=True`, `max_valid_lifetime=True`, `piodir=False`, **`ra_useleasetime=False`**.
  - `openwrt-25.12` (`5d7be43f`, `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c`) e `openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults:L53,L130` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults`): `piodir=/tmp/odhcpd-piodir`, `max_preferred_lifetime=45m`, `max_valid_lifetime=90m`, **`ra_useleasetime=False`**.
  - RFC 9096 §3.2 e §3.5 (`https://www.rfc-editor.org/rfc/rfc9096.txt`): recomenda limites `<= 45 min` (preferred) e `<= 90 min` (valid) e persistência de PIOs para deprecar prefixos obsoletos.
- **Sugestão (Nota C — `L1-P1-205`, `L1-P0-208`):**
  - Problema: `$uci_cmd` quebrado com espaços e exigência de `ra_useleasetime='0'` removida no OpenWrt 24.10/25.12.
  - Antes (`common.sh:L1806-L1816`):
    ```sh
    ark_rfc9096_odhcpd_ok() {
    	local root_prefix="${ARK_ROOT:-}"
    	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
    	...
    	[ "$($uci_cmd get dhcp.lan.ra_useleasetime 2>/dev/null || true)" = "0" ] || return 1
    	return 0
    }
    ```
  - Depois:
    ```sh
    ark_rfc9096_odhcpd_ok() {
    	[ -z "$(_ark_nat_uci get dhcp.lan.ra_prefer_old 2>/dev/null || true)" ] || return 1
    	[ "$(_ark_nat_uci get dhcp.odhcpd 2>/dev/null || true)" = "odhcpd" ] || return 1
    	[ "$(_ark_nat_uci get dhcp.odhcpd.piodir 2>/dev/null || true)" = "/tmp/odhcpd-piodir" ] || return 1
    	[ "$(_ark_nat_uci get dhcp.lan.max_preferred_lifetime 2>/dev/null || true)" = "45m" ] || return 1
    	[ "$(_ark_nat_uci get dhcp.lan.max_valid_lifetime 2>/dev/null || true)" = "90m" ] || return 1
    	# ra_useleasetime só existia em odhcpd <= 23.05; em 24.10+/25.12 só rejeitar se explicitamente = '1'
    	[ "$(_ark_nat_uci get dhcp.lan.ra_useleasetime 2>/dev/null || echo 0)" = "0" ] || return 1
    	return 0
    }
    ```
  - Impacto: Corrige espaços em `ARK_ROOT` e aceita instalações limpas 24.10/25.12 sem exigir opção obsoleta `ra_useleasetime='0'` (ainda bloqueando se `ra_useleasetime='1'` existir em sistemas legados 23.05!).

### 66. `ark_sync_rfc9096_odhcpd()` (`root/usr/lib/ark/common.sh:L1818-L1828`) — Nota: C
- **O que faz e papel arquitetural:** Grava no staging UCI de `dhcp` as opções RFC 9096 do `odhcpd` (`piodir`, `max_preferred_lifetime=45m`, `max_valid_lifetime=90m`), removendo a opção legada/inválida `ra_prefer_old`.
- **Contrato / forma correta de chamar:** `ark_sync_rfc9096_odhcpd` (sem argumentos). Lê `ARK_ROOT`. **Não executa `uci commit dhcp`** — o chamador é responsável pelo commit e restart do `odhcpd`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L1866` (`ark_sanitize_lan_ipv6`, commita `dhcp`), `root/usr/lib/ark/modules/doctor.sh:L978,L1296` (comitam `dhcp`), `root/usr/lib/ark/modules/network_ipv6_mwan.sh:L624,L1619,L1730` (todos comitam `dhcp` logo em seguida — contrato respeitado!).
- **Auditoria de engenharia (`L1-P0-208`, `L1-P1-205`):**
  1. **Bug de word-splitting em `$uci_cmd` com espaços em `ARK_ROOT` (`L1820`):** Falha quando `ARK_ROOT` contém espaços.
  2. **Grava opção removida `dhcp.lan.ra_useleasetime='0'` (`L1826`):** Opção obsoleta removida do `odhcpd` no OpenWrt 24.10/25.12; em sistemas 24.10/25.12 o ideal é deletar `ra_useleasetime` (ou só manter `0` se o binário `odhcpd` a suportar, verificável via `strings /usr/sbin/odhcpd | grep -q ra_useleasetime`).
  3. **Não verifica existência da seção `dhcp.lan`:** Se `dhcp.lan` não existir (ex.: LAN renomeada), os `uci -q set dhcp.lan.*` falham silenciosamente mas a função retorna `0`.
- **Confronto com upstream:** Mesmas referências verificadas da ficha #65 (`openwrt/odhcpd` commits `d8118f6e`, `b14cf98c`, `5d7be43f`; `odhcpd.defaults` OpenWrt 25.12; RFC 9096).
- **Sugestão (Nota C — `L1-P1-205`, `L1-P0-208`):**
  - Problema: `$uci_cmd` quebra com espaços, grava opção obsoleta `ra_useleasetime='0'` em 24.10/25.12 e silencia erro se `dhcp.lan` não existir.
  - Antes (`common.sh:L1818-L1828`):
    ```sh
    ark_sync_rfc9096_odhcpd() {
    	local root_prefix="${ARK_ROOT:-}"
    	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
    	$uci_cmd delete dhcp.lan.ra_prefer_old 2>/dev/null || true
    	$uci_cmd set dhcp.odhcpd=odhcpd
    	$uci_cmd set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'
    	$uci_cmd set dhcp.lan.max_preferred_lifetime='45m'
    	$uci_cmd set dhcp.lan.max_valid_lifetime='90m'
    	$uci_cmd set dhcp.lan.ra_useleasetime='0'
    	return 0
    }
    ```
  - Depois:
    ```sh
    ark_sync_rfc9096_odhcpd() {
    	_ark_nat_uci set dhcp.odhcpd=odhcpd || return 1
    	_ark_nat_uci set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir' || return 1
    	if _ark_nat_uci get dhcp.lan >/dev/null 2>&1; then
    		_ark_nat_uci delete dhcp.lan.ra_prefer_old 2>/dev/null || true
    		_ark_nat_uci set dhcp.lan.max_preferred_lifetime='45m' || return 1
    		_ark_nat_uci set dhcp.lan.max_valid_lifetime='90m' || return 1
    		# Em odhcpd <= 23.05, desativa ra_useleasetime; em 24.10+, limpa se existir
    		if [ -z "${ARK_ROOT:-}" ] && [ -x /usr/sbin/odhcpd ] && strings /usr/sbin/odhcpd 2>/dev/null | grep -q 'ra_useleasetime'; then
    			_ark_nat_uci set dhcp.lan.ra_useleasetime='0'
    		else
    			_ark_nat_uci delete dhcp.lan.ra_useleasetime 2>/dev/null || true
    		fi
    	fi
    	return 0
    }
    ```
  - Impacto: Suporta espaços em `ARK_ROOT`, evita poluir UCI com opção removida em OpenWrt 24.10/25.12 mantendo retrocompatibilidade em 19.07–23.05, e propaga falhas UCI.

---

## Achados (parte2)

**Resumo quantitativo:** `10 P0` | `14 P1` | `12 P2` (Total: `36` achados consolidados sobre 66 funções + 1 bloco top-level).

| ID | Sev | arquivo:linhas | resumo | referência |
| :--- | :--- | :--- | :--- | :--- |
| `L1-P0-201` | P0 | `root/usr/lib/ark/common.sh:L435,L440` | `running()` casa `"not running"` e `"active with no instances"` como serviço rodando, gerando falso drift contínuo em `ark_feature_policy_drifted()` | `openwrt/openwrt` (`openwrt-24.10`) `package/system/procd/files/procd.sh:L572,L594` |
| `L1-P0-202` | P0 | `root/usr/lib/ark/common.sh:L809-L838` | `ark_acquire_lock()`/`ark_release_lock()` (código morto): deadlock se crashar antes de gravar `pid`, TOCTOU no `rm -rf` que destrói lock ativo de outro processo, `ark_release_lock` sem checar `pid == $$`, `sleep 0.1 \|\| sleep 1` bloqueando 50 s (`FLOAT_DURATION=n`), traversal em `$_lockname` | `openwrt/openwrt` `busybox/Config-defaults.in` (`FLOAT_DURATION=n`, `FLOCK=y`); `mirror/busybox` `libbb/duration.c:L84-L88` |
| `L1-P0-203` | P0 | `root/usr/lib/ark/common.sh:L710-L720,L732-L733,L745-L749` | `ark_post_upgrade_hygiene()` apaga `/etc/rc.d/*$_d_feat*` e `/tmp/luci-modulecache` no host mesmo com `ARK_ROOT` setado; glob `*"$_d_feat"*` apaga serviços vizinhos (`adblock` apaga `adblock-fast`) e falha nos 8 serviços com prefixo/hífen (`hardware_tune` vs `ark-hardware-tune`) | `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/etc/rc.common:L39-L43` |
| `L1-P0-204` | P0 | `root/usr/lib/ark/common.sh:L840-L869` | `ez_backup()` grava PSKs Wi-Fi, senhas PPPoE e chaves WireGuard em `/tmp/*.tar.gz` sem `umask 077` (`0644`/`0755` world-readable), sem escrita atômica, vazando `$stage` em erro de `tar` e quebrando `xargs rm -f` com espaços em `ARK_ROOT` | OpenWrt `sysupgrade` / BusyBox `mktemp` (`BUSYBOX_DEFAULT_MKTEMP=y`) |
| `L1-P0-205` | P0 | `root/usr/lib/ark/common.sh:L924-L940` (+ `root/etc/init.d/ark-hardware-tune:L22-L38`) | `ark_calculate_rps_mask()` gera hex contíguo sem vírgulas para `>32` cores (`ffffffffffffffff`), rejeitado pelo kernel com `-EOVERFLOW` em `bitmap_parse()`; duplicada verbatim em `ark-hardware-tune` | Linux `v6.12` `lib/bitmap-str.c:L466-L497` e `net/core/net-sysfs.c:L908-L921` |
| `L1-P0-206` | P0 | `root/usr/lib/ark/common.sh:L1693-L1711` | `ark_cleanup_dhcpv6_orphans()` usa `sleep 0.2` sem fallback (falha imediata no BusyBox padrão com `FLOAT_DURATION=n`, enviando `SIGKILL` sem grace), ignora `ARK_ROOT` (mata `odhcp6c` do host) e retorna contagem `$cleaned` como exit code | `openwrt/openwrt` `busybox/Config-defaults.in`; `mirror/busybox` `libbb/duration.c:L84-L88` |
| `L1-P0-207` | P0 | `root/usr/lib/ark/common.sh:L1015-L1097` | `ark_migrate_upnp_variant()` desinstala `miniupnpd` antes de validar rede/feed e silencia `apk add`/`opkg install` com `\|\| true` (deixa roteador sem UPnP e retorna `0`), descarta backup se config default for não-vazia (`[ -s ]`), ignora `ARK_ROOT` e reativa serviço desabilitado | `openwrt/packages` (`openwrt-24.10`) `net/miniupnpd/Makefile:L29-L62` |
| `L1-P0-208` | P0 | `root/usr/lib/ark/common.sh:L1104,L1714-L1828` | `ark_sanitize_wan6_config()` deleta interfaces `proto=dhcpv6` legítimas não-WAN (`wwan6`, `mgmt6`), não commita `uci del_list firewall`, injeta `ifname` deprecated em OpenWrt 24.10/25.12; padrão `$uci_cmd` (também em `L1104,L1808,L1820`) sofre word-splitting quando `ARK_ROOT` tem espaços | `openwrt/netifd` `interface.c:L52-L53,L1109-L1113`; `openwrt/openwrt` (`openwrt-24.10`) `dhcpv6.sh` |
| `L1-P0-209` | P0 | `root/usr/lib/ark/common.sh:L871-L922` | `detect_dns_blocker()` falha em detectar `adblock` (`status=enabled`) e `adblock-fast` (`is blocking N domains`) no OpenWrt 24.10/25.12; usa `nc -z` inexistente no BusyBox `nc`; executa init do host em `L903` apenas quando `ARK_ROOT` está definido; falso positivo de bloqueador em nuvem via `adblock_cloud_provider` | `openwrt/packages` (`openwrt-24.10`) `adblock.sh:L1181`, `adblock.init:L84`, `adblock-fast.uc:L2438`; `mirror/busybox` `networking/nc.c:L136` |
| `L1-P0-210` | P0 | `root/usr/lib/ark/common.sh:L126-L142` | `ark_hostapd_has_wnm()` só rejeita `*basic*`, retornando falso positivo (`0`) em `wpad-mini` e `hostapd-mini` (que também compilam sem `CONFIG_WNM`), além de ignorar `ARK_ROOT` | `openwrt/openwrt` (`openwrt-24.10`) `package/network/services/hostapd/files/hostapd-mini.config:L162` |
| `L1-P1-201` | P1 | `root/usr/lib/ark/common.sh:L51-L60` (+ `root/www/cgi-bin/ark-mesh-export:L185-L196`) | `json_escape()` não escapa caracteres de controle `U+0000`–`U+001F` além de `\r\n\t` (ex.: ANSI ESC `0x1B`), quebrando `JSON.parse()` no LuCI; perde `\n` final; duplicada em `ark-mesh-export` | RFC 8259 §7 (`https://www.rfc-editor.org/rfc/rfc8259.txt`) |
| `L1-P1-202` | P1 | `root/usr/lib/ark/common.sh:L313-L339` | `ark_ap_uplink_dev()` grava `/tmp/ark-ap-uplink` não-atomicamente (symlink race), sem TTL/invalidação (trava em `br-lan` do boot), faz `grep "$gw_ip "` sem âncora em `/proc/net/arp` e não filtra `self permanent` em `bridge fdb` | Linux `/proc/net/arp` (`net/ipv4/arp.c`) e `iproute2` `bridge fdb` |
| `L1-P1-203` | P1 | `root/usr/lib/ark/common.sh:L154-L205` | `ark_ensure_working_distfeeds()` trunca `/etc/opkg/distfeeds.conf` in-place (`L170`), faz append direto sem lock/atomicidade em `/usr/lib/opkg/status` (`L192-L200`), usa `http://` em texto claro e `.tmp` sem `$$` | OpenWrt 19.07 EOL (`archive.openwrt.org`) e `openwrt/opkg` |
| `L1-P1-204` | P1 | `root/usr/lib/ark/common.sh:L1538-L1632` | `ark_safe_storage_reboot()` expande `$t_auth` sem aspas (quebra com espaços/globs e expõe senha em `/proc/*/cmdline`), não aguarda término de `nlbwmon` após `SIGUSR1` antes do `sync`, envia `killall -9` ao host sob `ARK_ROOT` e remonta `/mnt/*` sem ordem reversa nem decodificação de `\040` | `transmission/transmission` `utils/remote.cc:L274,L2642`; `jow-/nlbwmon` `nlbwmon.c:L109-L125,L364` |
| `L1-P1-205` | P1 | `root/usr/lib/ark/common.sh:L1806-L1828` | `ark_rfc9096_odhcpd_ok()`/`ark_sync_rfc9096_odhcpd()` exigem/gravam `dhcp.lan.ra_useleasetime='0'`, opção removida do `odhcpd` em OpenWrt 24.10 e 25.12 (gerando falso drift permanente em imagens limpas 25.12) | `openwrt/odhcpd` `src/config.c` (`b14cf98c` 24.10, `5d7be43f` 25.12); `openwrt-25.12` `odhcpd.defaults`; RFC 9096 |
| `L1-P1-206` | P1 | `root/usr/lib/ark/common.sh:L1457-L1502` | `ark_sync_clat_p2p_routes()` remove apenas prioridade `900` no ramo `else` (WAN sem IPv4), deixando regras `895` e `902` (`fwmark 0x1450`) órfãs; 4 forks `jsonfilter` redundantes | `mirror/busybox` `networking/libiproute/iprule.c:L38` |
| `L1-P1-207` | P1 | `root/usr/lib/ark/common.sh:L1412-L1452` | `ark_optimize_nat_endpoint_independent()` ativa `firewall.$z.fullcone=1` em `fw3` quando `pref_mode` está vazio (`!= "0"`), violando opt-in e preservação `saved_fullcone` | `openwrt/firewall4` `zone-masq.uc` e regra `saved_*` (`10-spec-driven-governance.md`) |
| `L1-P1-208` | P1 | `root/usr/lib/ark/common.sh:L1391-L1406` | `ark_fw4_reload_preserving_upnp()` chama `fw4 reload` diretamente pulando `/etc/hotplug.d/firewall/*` (`mwan3`, `banip`, `99-ark-doctor`) e mascara erro de reload com `\|\| true` | `openwrt/packages` (`openwrt-24.10`) `miniupnpd.init:L170-L210` |
| `L1-P1-209` | P1 | `root/usr/lib/ark/common.sh:L447-L457` | `ark_is_init_enabled()` usa `ls -1 /etc/rc.d/S*${svc}*` sem aspas, sofrendo colisões de substring (`adblock` casa `S95adblock-fast`) e forkando `ls` | `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/etc/rc.common:L45-L60` |
| `L1-P1-210` | P1 | `root/usr/lib/ark/common.sh:L364-L421` | `installed()` forka 16 subshells `(...)` (`SC2235`) em fast-path da UI `features`, vaza `ARK_ROOT` para caminhos/pacotes do host e cai em `apk`/`opkg` para chaves virtuais (`custom_qos`) | `openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet` |
| `L1-P1-211` | P1 | `root/usr/lib/ark/common.sh:L207-L229` | `ark_has_fw4`/`ark_has_nftables`/`ark_firewall_engine`/`is_fw4`/`is_fw3` vazam `ARK_ROOT` (consultam `/sbin/fw4`, `/usr/sbin/nft` e kernel do host) e forkam subshell `$()` em 63 pontos de chamada sem cache | `openwrt/firewall4` `fw4.uc` |
| `L1-P1-212` | P1 | `root/usr/lib/ark/common.sh:L231-L233` | `is_swconfig()` executa `swconfig dev switch0 show` (dump completo de portas/VLANs/MIBs via MDIO) sem cache em 54 chamadas (11× por RPC de `port_topology.sh`) e fixa `switch0` | `openwrt/openwrt` (`openwrt-24.10`) `package/network/config/swconfig/src/cli.c:L271,L312` |
| `L1-P1-213` | P1 | `root/usr/lib/ark/common.sh:L76-L82,L287-L311,L480-L600` | Tempestade de forks em caminhos quentes: `ark_is_satellite_or_ap` faz até 7 `uci` × 16 chamadas em `doctor.sh` (~112 forks) e ignora `ARK_ROOT`; `ark_get_drifted_features` faz >=40 `uci` mesmo com 0 features desabilitadas; `ark_has_qca_wifi` repete `uci show wireless \| grep` após `grep` no próprio arquivo | `openwrt/uci` (`uci show` em passagem única) |
| `L1-P1-214` | P1 | `root/usr/lib/ark/common.sh:L1099-L1143,L1635-L1690` | `ark_harden_transmission_config()` e `ark_sanitize_upnp_config()` (morta) não capturam `saved_*`; `transmission` reescreve default válido `lpd_enabled='false'` para `'0'` na flash, compara `-gt` sem guarda numérica e chamador `system.sh:L2219` não reinicia daemon | `openwrt/packages` (`openwrt-24.10`) `transmission.init:L12-L22`, `transmission.config:L32,L43,L75`; `transmission` `variant.h:L440-L472` |
| `L1-P2-201` | P2 | `root/usr/lib/ark/common.sh:L62-L64` | `json_bool_value()` duplica integralmente `bool()` (`L32-L37`) com 4 testes `[` e `"$1"` sem `${1:-}` | Governança `10-spec-driven-governance.md` (Anti-Duplicação) |
| `L1-P2-202` | P2 | `root/usr/lib/ark/common.sh:L242-L285` | `ark_has_native_hw_queues()` tem fallback `ubus \| grep '"target":"...'` morto (ubus imprime espaço após `:`), UUOC `cat \| tr` (`L255`), tier 4 sem filtrar interfaces virtuais e ignora `ARK_ROOT` | `openwrt/ubus` `cli.c:L93`; Linux `v6.12` `Documentation/networking/scaling.rst` |
| `L1-P2-203` | P2 | `root/usr/lib/ark/common.sh:L1155-L1388` | `ark_wan_ipv4_get`/`ark_nat_detect_capabilities` vazam `ARK_ROOT` em `ubus` e omitem `wan2`; `ark_einat_active` dá falso positivo por UCI com daemon morto; `ark_has_fw3_fullcone_support` não valida `/sbin/fw3`; `upnp_active`/`ipv6_pinholes` sem checar daemon; precisão de `masquerade persistent` | Linux `v6.12` `net/netfilter/nf_nat_core.c:L548-L573`; RFC 4787 §4.1/§5 |
| `L1-P2-204` | P2 | `root/usr/lib/ark/common.sh:L1167-L1196` | `ark_classify_ipv4_scope()` classifica faixas RFC 6890 (`192.0.0.0/24` DS-Lite/CLAT `192.0.0.2`, `224.0.0.0/4`, `240.0.0.0/4`) como `public` | RFC 6598, RFC 6890 §2.2.2 (`https://www.rfc-editor.org/rfc/rfc6890.txt`) |
| `L1-P2-205` | P2 | `root/usr/lib/ark/common.sh:L602-L630` | `ark_ensure_adguardhome_circuit_breaker()` vaza `ARK_ROOT` para `/etc/init.d/adguardhome` do host, usa `.tmp` sem `$$`/cleanup e não confirma inserção do marcador antes do `mv` | `openwrt/packages` (`openwrt-24.10`) `net/adguardhome/files/adguardhome.init:L12-L21` |
| `L1-P2-206` | P2 | `root/usr/lib/ark/common.sh:L632-L691` | `ark_check_post_upgrade_drift()` faz `eval "$_out_var=..."` sem validar identificador, usa subshells `SC2235`, `-o` obsoleto `SC2166`, vaza `ARK_ROOT`; chamador `ezsetup.sh:L2438` ignora exit code de `check` | POSIX Shell (`SC2235`, `SC2166`) |
| `L1-P2-207` | P2 | `root/usr/lib/ark/common.sh:L705` | `ark_post_upgrade_hygiene()` checa apenas `[ ! -d ark_mutation.lock ]` sem verificar se o PID em `ark_mutation.lock/pid` está vivo (lock órfão após SIGKILL bloqueia higiene) | Guardrail `AL-ARK-021` (`.agents/rules/00-aprendizados-ativos.md`) |
| `L1-P2-208` | P2 | `root/usr/lib/ark/common.sh:L341-L361,L423-L425` | `hidden()` usa `$1` sem aspas (`SC2086`) e ignora `ARK_ROOT`; `ark_language()` não faz whitelist de idioma antes de `ezsetup.sh:L2065` interpolá-lo sem `json_escape` | RFC 8259 §7; POSIX quoting (`SC2086`) |
| `L1-P2-209` | P2 | `root/usr/lib/ark/common.sh:L99-L121,L146-L152` | `ark_qca_coldboot_busy()` forka `awk` em `/proc/uptime` dentro de loop e usa `ps -w` (132 cols) em vez de `ps -ww`; `ark_has_qualcomm_son()` roda `lsmod \| grep` antes de `/sys/module/*` e ignora `ARK_ROOT` | `mirror/busybox` `procps/ps.c:L667-L678` |
| `L1-P2-210` | P2 | `root/usr/lib/ark/common.sh:L1506-L1532,L1567,L1584` | `usleep 500000` sempre falha no BusyBox padrão (`BUSYBOX_DEFAULT_USLEEP=n`) dobrando timeouts; `pppoe-${w}` pode divergir sob `IFNAMSIZ` (15 chars) e `ifdown &` não tem `wait` | `openwrt/openwrt` `busybox/Config-defaults.in`; `ppp.sh:L200,L263`; RFC 2516 §5.5 |
| `L1-P2-211` | P2 | `root/usr/lib/ark/common.sh:L806-L808,L1146-L1152` | `ARK_LOCK_DIR` sobrescreve env pré-exportado; `_ark_nat_uci` merece promoção a `ark_uci()` no topo do arquivo; 31 ocorrências de `SC2155` (`local x="$(...)"`) na faixa L1–L1830 | POSIX / ShellCheck `SC2155` |
| `L1-P2-212` | P2 | `root/usr/lib/ark/common.sh:L235-L240,L590,L787-L803,L942-L959` | Limpezas de forks/isolamento: `wol`/`htop` sem `case` em `ark_feature_policy_drifted`; `ark_sqm_owns_device` com `2+2N` forks e sem `ARK_ROOT`; `ark_cake_memlimit` re-carregando `qos-resources.sh`; `ark_cpu_cores` quirk `grep -c` retornando `0`; `ark_current_version`/`ark_update_repo`/`normalize_version` | OpenWrt `sqm-scripts`; POSIX Parameter Expansion §2.6.2 |

---

## Referências consultadas

Todas as URLs abaixo foram efetivamente abertas e verificadas durante esta auditoria:

1. **Linux Kernel `v6.12` — `lib/bitmap-str.c` (`bitmap_parse`, chunks de 32 bits separados por vírgula / `-EOVERFLOW`):**
   `https://raw.githubusercontent.com/torvalds/linux/v6.12/lib/bitmap-str.c`
2. **Linux Kernel `v6.12` — `net/core/net-sysfs.c` (`store_rps_map`):**
   `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/net-sysfs.c`
3. **Linux Kernel `v6.12` — `Documentation/networking/scaling.rst` (`rps_cpus` e multi-queue/RSS):**
   `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/networking/scaling.rst`
4. **Linux Kernel `v6.12` — `net/netfilter/nf_nat_core.c` (`NF_NAT_RANGE_PERSISTENT`):**
   `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/netfilter/nf_nat_core.c`
5. **OpenWrt `openwrt-19.07`, `openwrt-24.10`, `openwrt-25.12` — `package/utils/busybox/Config-defaults.in` (`FLOAT_DURATION=n`, `USLEEP=n`, `FLOCK=y`, `STRINGS=y`, `NC_EXTRA=n`, `FEATURE_PS_WIDE=y`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/utils/busybox/Config-defaults.in`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/Config-defaults.in`
6. **BusyBox (`master` / `1_30_stable`) — `libbb/duration.c`, `coreutils/sleep.c`, `procps/ps.c`, `networking/nc.c`, `networking/libiproute/iprule.c`:**
   - `https://raw.githubusercontent.com/mirror/busybox/master/libbb/duration.c`
   - `https://raw.githubusercontent.com/mirror/busybox/master/coreutils/sleep.c`
   - `https://raw.githubusercontent.com/mirror/busybox/master/procps/ps.c`
   - `https://raw.githubusercontent.com/mirror/busybox/master/networking/nc.c`
   - `https://raw.githubusercontent.com/mirror/busybox/master/networking/libiproute/iprule.c`
   - `https://raw.githubusercontent.com/mirror/busybox/1_30_stable/networking/libiproute/iprule.c`
7. **OpenWrt `procd` e `rc.common` (`openwrt-24.10`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`
8. **OpenWrt `hostapd` (`openwrt-24.10` — `CONFIG_WNM` em `mini`/`basic`/`full` e `Makefile`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-mini.config`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-basic.config`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-full.config`
9. **OpenWrt `firewall4` (`master`) — `fw4.uc` e `zone-masq.uc`:**
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`
10. **OpenWrt `miniupnpd` (`openwrt-19.07`, `openwrt-24.10`, `master`):**
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-19.07/net/miniupnpd/Makefile`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile`
    - `https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/Makefile`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.hotplug`
11. **OpenWrt `odhcpd` (`openwrt-23.05`, `openwrt-24.10`, `openwrt-25.12`, `master`):**
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/package/network/services/odhcpd/Makefile`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/Makefile`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/Makefile`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults`
    - `https://raw.githubusercontent.com/openwrt/odhcpd/d8118f6e76e5519881f9a37137c3a06b3cb60fd2/src/config.c`
    - `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c`
    - `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c`
    - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/config.c`
    - `https://raw.githubusercontent.com/openwrt/odhcpd/master/README.md`
12. **OpenWrt `netifd`, `odhcp6c`, `ppp`, `swconfig`, `ubus`:**
    - `https://raw.githubusercontent.com/openwrt/netifd/master/config.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/master/interface.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/master/proto-shell.c`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/ipv6/odhcp6c/files/dhcpv6.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/swconfig/src/cli.c`
    - `https://raw.githubusercontent.com/openwrt/ubus/master/cli.c`
13. **OpenWrt Packages (`adguardhome`, `adblock`, `adblock-fast`, `transmission`, `nlbwmon`) & `transmission` upstream:**
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.init`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.sh`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/etc/init.d/adblock-fast`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/lib/adblock-fast/cli.uc`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/lib/adblock-fast/adblock-fast.uc`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/transmission/files/transmission.init`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/transmission/files/transmission.config`
    - `https://raw.githubusercontent.com/transmission/transmission/main/libtransmission/variant.h`
    - `https://raw.githubusercontent.com/transmission/transmission/main/utils/remote.cc`
    - `https://raw.githubusercontent.com/jow-/nlbwmon/master/nlbwmon.c`
14. **Documentação OpenWrt `apk` (`opkg-to-apk-cheatsheet`) e RFCs IETF:**
    - `https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`
    - `https://www.rfc-editor.org/rfc/rfc8259.txt` (RFC 8259 — JSON)
    - `https://www.rfc-editor.org/rfc/rfc9096.txt` (RFC 9096 — Improving General Behavior of CE Routers / IPv6 Renumbering)
    - `https://www.rfc-editor.org/rfc/rfc4787.txt` (RFC 4787 — NAT Behavioral Requirements for Unicast UDP)
    - `https://www.rfc-editor.org/rfc/rfc6598.txt` (RFC 6598 — IANA-Reserved IPv4 Prefix for Shared Address Space / CGNAT)
    - `https://www.rfc-editor.org/rfc/rfc6890.txt` (RFC 6890 — Special-Purpose IP Address Registries)
    - `https://www.rfc-editor.org/rfc/rfc2516.txt` (RFC 2516 — PPPoE / PADT)
