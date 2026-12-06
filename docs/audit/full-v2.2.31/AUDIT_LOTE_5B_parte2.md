# Auditoria Lote 5B (Parte 2) — LEDs/Hardware, KSMBD/WoL e Speedify (`ARK Router v2.2.31`)

## Cabeçalho e Escopo

- **Repositório canônico:** `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router`
- **Versão auditada:** `2.2.31` — confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Regime:** Somente leitura do código-fonte; análise estática (`shellcheck -s sh`), rastreamento de chamadores (`equipe-dashboard-control`, `system.sh`, `ezsetup.sh`, `ark-theme-ro`, `ark-theme.js`, `src/modules/`, `root/etc/`, ACLs `rpcd`) e confronto com fontes primárias upstream (Linux `v6.12`, OpenWrt `openwrt-24.10`/`main`/`master`, `cifsd-team/ksmbd-tools`, `exfatprogs`, `apk-tools`, Debian `etherwake(8)`, RFC 5382, Speedify).
- **Guardrails verificados:** `AL-ARK-001..027` (`.agents/rules/00-aprendizados-ativos.md`) e governança `.agents/rules/10-spec-driven-governance.md`.

### Resumo de Contagens

| Arquivo | Linhas | Funções encontradas | Funções auditadas | Funções aninhadas / fora do padrão |
| :--- | ---: | ---: | ---: | :--- |
| `root/usr/lib/ark/modules/system_hardware_leds.sh` | 2037 | 12 | 12/12 | 0 |
| `root/usr/lib/ark/modules/storage_wol.sh` | 875 | 9 | 9/9 | 0 |
| `root/usr/lib/ark/modules/speedify.sh` | 1126 | 54 | 54/54 | 0 (inclui 2 one-liners L745, L893 e entrypoint CLI L1124-L1126) |
| **Total** | **4038** | **75** | **75/75** | **0** |

### Comandos de contagem executados

```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router/root/usr/lib/ark/modules"
for f in system_hardware_leds.sh storage_wol.sh speedify.sh; do
  echo "== $f"
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f"
  rg -c '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f"
done
# Checagem de funções com sintaxe 'function foo' ou aninhadas/indentadas:
rg -n '^\s*function\s|\(\)\s*$' system_hardware_leds.sh storage_wol.sh speedify.sh
rg -n '\(\)\s*\{' system_hardware_leds.sh storage_wol.sh speedify.sh | rg -v '^[^:]+:[0-9]+:[A-Za-z_]'
```

---

## 1. `root/usr/lib/ark/modules/system_hardware_leds.sh`

- **Funções encontradas: 12 | Funções auditadas: 12/12**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/system_hardware_leds.sh` (retorno: 12; zero funções aninhadas ou `function`).
- **Observação estrutural:** A linha 12 faz `source` automático de `${ARK_LIB_DIR}/led.sh`. Em produção (onde `/usr/lib/ark/led.sh` está presente), os desvios iniciais em `update_wan_led()` (`L48-L51`), `apply_aw21018_leds()` (`L498-L513`), `set_led_rgb_color()` (`L550-L559`) e `set_led_preset()` (`L705-L708`) delegam para a HAL `ark_led_*`, tornando ~490 linhas de fallback legado praticamente inativas em produção — mas tanto os caminhos ativos quanto os fallbacks apresentam defeitos reais documentados abaixo.

---

### `cleanup_orphan_leds()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L15-L44`) — Nota: C
- **O que faz e papel arquitetural:** Remove seções `config led` em `/etc/config/system` consideradas órfãs ou duplicadas (`led_wan` apontando ao mesmo `sysfs` que `led_status`, `sysfs` inexistente em `/sys/class/leds/`, ou `sysfs` repetido) e reinicia `/etc/init.d/led`.
- **Contrato / forma correta de chamar:** Sem argumentos (`$# = 0`). Depende de `uci` e `/etc/init.d/led`. Modifica `/etc/config/system` (`uci commit system` -> escrita em Flash/overlay), portanto **exige `ark_mutation.lock`** e não deve ser chamada em rotas read-only. Exit code `0` implícito.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2178` (`cleanup-orphan-leds`, mutante — com lock).
  - `root/usr/lib/ark/modules/system_hardware_leds.sh:L186` dentro de `get_led_hardware_info()` (chamada via `/usr/libexec/ark-theme-ro` em `root/www/luci-static/ark/ark-theme.js:L3432,L3457` — **read-only sem lock e sob ACL `read`!**).
  - `root/usr/lib/ark/modules/system_hardware_leds.sh:L703` dentro de `set_led_preset()` (mutante — com lock).
  - `root/usr/lib/ark/modules/system_hardware_leds.sh:L959` dentro de `get_led_status()` (`get-led-status` — **read-only sem lock!**).
- **Auditoria de engenharia:**
  - **POSIX/BusyBox ash:** `local` correto; `L32` usa `echo "$seen_sysfs" | grep -q " $sysfs "` que interpreta `$sysfs` como regex BRE (caracteres `.` ou `[` no nome sysfs viram metacaracteres), além de forkar subshell + `grep` por LED.
  - **Segurança (`L5B-P0-201`):** Sendo invocada por `get_led_hardware_info()` e `get_led_status()`, rompe o isolamento do wrapper `/usr/libexec/ark-theme-ro` (`root/usr/share/rpcd/acl.d/ark-theme.json`, bloco `read` — mitigação `P0-SEC-02`), permitindo que uma sessão apenas de leitura dispare `uci delete`, `uci commit system` (flash wear) e `/etc/init.d/led restart` sem `ark_mutation.lock`.
  - **Concorrência/UCI/preservação de estado (`L5B-P0-202`):** `L26-L39` itera em ordem crescente sobre `uci show system | grep '=led$'` e executa `uci delete "system.$sec"`. Em seções anônimas (`@led[0]`, `@led[1]`, `@led[2]`), deletar `@led[0]` desloca imediatamente `@led[1]` para `@led[0]`, fazendo a iteração seguinte pular a seção deslocada ou deletar a seção errada! Além disso, `L29` testa `[ ! -e "/sys/class/leds/$sysfs" ]` ignorando `${ARK_ROOT}` e sem tolerar drivers ainda não carregados no coldboot (ex.: LEDs USB/Wi-Fi/I2C), destruindo permanentemente seções válidas do usuário sem snapshot `saved_*`.
- **Confronto com upstream:** No OpenWrt (`package/base-files/files/etc/init.d/led` em `openwrt-24.10` e `main`, `L90`), o init script simplesmente ignora LEDs cujo `/sys/class/leds/${sysfs}/brightness` ainda não existe em vez de deletá-los da UCI. No `libuci`, índices `@type[N]` são resolvidos dinamicamente contra a lista corrente após cada `delete`.
- **Sugestão:** (1) Remover chamadas a `cleanup_orphan_leds` de `get_led_hardware_info()` e `get_led_status()`, deixando-a apenas em `cleanup-orphan-leds` explícito (sob lock). (2) Iterar seções anônimas em ordem reversa e usar `case` em vez de `grep -q` regex, respeitando `${ARK_ROOT}`:
  ```sh
  # Antes (L26-L39):
  for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
      sysfs="$(uci -q get "system.$sec.sysfs" || true)"
      if [ -n "$sysfs" ]; then
          if [ ! -e "/sys/class/leds/$sysfs" ]; then
              uci -q delete "system.$sec"; changed=1
          elif echo "$seen_sysfs" | grep -q " $sysfs "; then
              uci -q delete "system.$sec"; changed=1
  ...
  # Depois:
  local led_base="${ARK_ROOT:-}/sys/class/leds"
  [ -d "$led_base" ] || return 0
  # Coleta primeiro (ordem de leitura para duplicatas) e deleta em ordem reversa para evitar deslocamento de @led[N]
  local del_list=""
  for sec in $(uci -q show system 2>/dev/null | sed -n 's/^system\.\([^=]*\)=led$/\1/p'); do
      sysfs="$(uci -q get "system.$sec.sysfs" 2>/dev/null || true)"
      [ -n "$sysfs" ] || continue
      case "$seen_sysfs" in
          *"|$sysfs|"*) del_list="$sec $del_list" ;;
          *)
              if [ ! -e "$led_base/$sysfs" ]; then
                  del_list="$sec $del_list"
              else
                  seen_sysfs="${seen_sysfs}|$sysfs|"
              fi
              ;;
      esac
  done
  for sec in $del_list; do
      uci -q delete "system.$sec" && changed=1
  done
  ```
  Impacto: elimina mutação em endpoints `read`, corrige deleção incorreta de `@led[N]` e previne desgaste de Flash e perda de configuração no coldboot.

---

### `update_wan_led()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L46-L180`) — Nota: C
- **O que faz e papel arquitetural:** Sincroniza o LED de WAN/Internet (RGB multicolor ou monocromático + LED de alerta) conforme o estado de link (`carrier`) das interfaces WAN; delega para `ark_led_update_wan_status` quando `led.sh` está carregado.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`get_active_online_wan_dev`, `get_internet_led_sysfs`, `get_internet_alert_led_sysfs`) e opcionalmente `led.sh`. Escreve em `/sys/class/leds/*`, `/etc/hotplug.d/*` e `/etc/config/system` (`uci commit system`). Exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2216` (`update-wan-led`).
  - `root/etc/hotplug.d/iface/99-ark-led-wan:L6`, `root/etc/hotplug.d/net/99-ark-led-wan:L7`, `root/etc/uci-defaults/99-ark-router-leds:L13,L26,L34`, `root/usr/sbin/ark-autowan-daemon:L271,L293,L309,L312,L351,L372,L388,L391`.
  - `system_hardware_leds.sh:L490` (`update_led_alert`), `L768` e `L950` (`set_led_preset` fallback).
  - Nota de contrato de lock: `common.sh:L3462` classifica `update-wan-led` como **read-only** em `ark_is_readonly_action()`, dispensando `ark_mutation.lock` apesar de realizar escritas sysfs, criar scripts em `/etc/hotplug.d` e executar `uci commit system`!
- **Auditoria de engenharia:**
  - **POSIX/BusyBox ash:** 11 ocorrências de `local var="$(...)"` (`L53-L55,L69,L74,L93,L101-L102,L137,L168,L175`, SC2155 — mascara exit codes).
  - **Flash wear / concorrência (`L5B-P1-202`):**
    1. `L60-L66` (fallback): escreve `/etc/hotplug.d/iface/99-ark-led-wan` e `/etc/hotplug.d/net/99-ark-led-wan` em `/etc` (overlay) de forma divergente dos arquivos versionados (`root/etc/hotplug.d/iface/99-ark-led-wan` filtra `case "$INTERFACE" in wan*|lan|rescue)`, mas `L62` omite esse filtro, disparando em toda interface!).
    2. `L175-L179` (fallback): se `system.led_internet` não existir na UCI e `$active_dev` for não-vazio, `uci_dev` fica `"" != "$active_dev"`, `uci -q set system.led_internet.dev=...` falha silenciosamente em seção inexistente, e `uci commit system` roda em **todo evento hotplug** (flash wear desnecessário).
    3. Executa sem `ark_mutation.lock` por estar listado em `ark_is_readonly_action()` (`common.sh:L3462`), podendo correr em paralelo com `set-led-preset` ou `set-led-rgb-color`.
  - **Hardware / sysfs (`L5B-P1-202`):**
    1. `L87,L113`: escreve `R G B` direto em `multi_intensity` sem consultar `multi_index` (inverte cores em LEDs `grb`/`bgr`).
    2. `L131,L144`: `[ -e "/sys/class/leds/$inet_led/mode" ] && echo link > ...` — atributo `mode` não existe na ABI upstream Linux `ledtrig-netdev`.
    3. `L145`: `echo 1 > "$sec_wan/brightness" || echo 255 > ...` — invertido frente a `L132`: em LEDs PWM (`max_brightness=255`), `echo 1` tem sucesso e reduz o brilho para `1/255` (~0,4%, visualmente apagado).
- **Confronto com upstream:**
  - Linux `v6.12` `Documentation/ABI/testing/sysfs-class-led-trigger-netdev`: os atributos válidos de `ledtrig-netdev` são `device_name`, `interval`, `link`, `tx`, `rx`, `offloaded`, `link_*`, `half_duplex`, `full_duplex` — não há arquivo `mode`.
  - Linux `v6.12` `drivers/leds/led-core.c:L349` (`led_set_brightness_nosleep`): faz `min(value, led_cdev->max_brightness)`. OpenWrt `package/base-files/files/etc/init.d/led:L110` (`main`) copia `cat max_brightness > brightness`.
  - Linux `v6.12` `Documentation/leds/leds-class-multicolor.rst`: a ordem de canais em `multi_intensity` é arbitrária e definida por `multi_index`.
- **Sugestão:** Remover o fallback duplicado (ou corrigir `L145` para ler `max_brightness`, remover escrita de `mode` e criação de hotplugs em runtime, e checar `[ -n "$(uci -q get system.led_internet)" ]` antes de `L177-L178`). Exemplo para brilho e UCI:
  ```sh
  # Antes (L145, L175-L179):
  echo 1 > "$sec_wan/brightness" 2>/dev/null || echo 255 > "$sec_wan/brightness" 2>/dev/null || true
  ...
  local uci_dev="$(uci -q get system.led_internet.dev || echo "")"
  if [ "$uci_dev" != "$active_dev" ]; then
      uci -q set "system.led_internet.dev=$active_dev"
      uci commit system 2>/dev/null || true
  fi
  # Depois:
  cat "$sec_wan/max_brightness" > "$sec_wan/brightness" 2>/dev/null || echo 1 > "$sec_wan/brightness" 2>/dev/null || true
  ...
  if [ -n "$active_dev" ] && [ -n "$(uci -q get system.led_internet 2>/dev/null)" ]; then
      uci_dev="$(uci -q get system.led_internet.dev 2>/dev/null || echo "")"
      if [ "$uci_dev" != "$active_dev" ]; then
          uci -q set "system.led_internet.dev=$active_dev" && uci commit system 2>/dev/null || true
      fi
  fi
  ```
  Impacto: elimina escrita ociosa em Flash por hotplug, corrige brilho de LEDs PWM e alinha ao ABI real do kernel.

---

### `get_led_hardware_info()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L182-L486`) — Nota: C
- **O que faz e papel arquitetural:** Inventaria os LEDs presentes em `/sys/class/leds`, detecta suporte RGB (multicolor `multi_intensity`, trio discreto R/G/B ou matriz I2C `aw21018_led`), classifica cada LED por tipo/cor/descrição amigável e emite JSON para o modal de LEDs do tema ARK.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`json_escape`, `get_active_online_wan_dev`) e `led.sh` (`ark_led_detect_topology`). Honra parcialmente `${ARK_ROOT}`. Saída: JSON único em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2182` (`get-led-hardware-info`).
  - `root/usr/libexec/ark-theme-ro:L6` -> `root/www/luci-static/ark/ark-theme.js:L3432,L3457` (ACL `read` em `ark-theme.json`).
- **Auditoria de engenharia:**
  - **Segurança / ACL (`L5B-P0-201`):** `L186` chama `cleanup_orphan_leds`, executando escrita UCI + restart do serviço `led` a partir de endpoint estritamente read-only (`/usr/libexec/ark-theme-ro`) sem `ark_mutation.lock`.
  - **Bug de lógica (`L5B-P0-203`):** `L214` contém erro tipográfico na detecção de trio RGB discreto:
    `g_base="$(printf '%s' "$r_base" | sed 's/red/green/; s/:r:/:g:/; s/_r$/_b/')"` — substitui `_r$` por `_b` em vez de `_g`! Em hardware com nós `*_r`, `*_g`, `*_b`, `rgb_trio_g` vira igual a `rgb_trio_b`, fazendo `L245` não ocultar o LED `*_g` e duplicar o card.
  - **Integridade JSON / parsing (`L5B-P1-201`):**
    1. `L274-L281` (`aw21018_led`): interpola `$cur_rgb_hex` diretamente no JSON sem `json_escape` (se `system.led_status.hex_color` contiver `"` ou `\`, corrompe o JSON) e interpola `$aw_bri` como número JSON sem validar `^[0-9]+$`.
    2. `L250,L482`: `cur_brightness` lido do sysfs é interpolado como inteiro JSON sem sanitização (se o arquivo sysfs falhar na leitura e devolver vazio, gera `"brightness":,`).
    3. `L453`: `port_num="$(printf '%s' "$led" | grep -o '[1-8]')"` extrai **todos** os dígitos `1..8` do nome do LED (ex.: em `mt7531:green:lan2` produz 5 linhas `7\n5\n3\n1\n2` em vez de `2`!).
    4. `L380,L396`: lê `/sys/class/leds/d-link:orange:*` diretamente em vez de `$led_base/d-link:orange:*` (ignora `ARK_ROOT`).
    5. `L249`: `cat "$led_base/$led/trigger" | grep -o '\[.*\]' | tr -d '[]'` forka 3 processos por LED (`cat`, `grep`, `tr`) quando um único `sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$led_base/$led/trigger"` basta.
    6. `L342-L353`: assume `mt76-phy0` = 5 GHz e `mt76-phy1` = 2.4 GHz, em contradição direta com `get_system_hardware_info_raw()` `L1941-L1942` (que assume `mt7915_phy0` = 2.4 GHz e `mt7915_phy1` = 5 GHz).
- **Confronto com upstream:** Linux `v6.12` `Documentation/leds/leds-class.rst` define a convenção `devicename:color:function` (ex.: `mt7530-0:01:green:lan1`), confirmando que `devicename` frequentemente contém dígitos `1..8` antes de `lanN`.
- **Sugestão:** Remover `L186` (`cleanup_orphan_leds`), corrigir `L214`, sanitizar inteiros e escapar JSON, e ancorar a extração de porta em `lan([1-8])`:
  ```sh
  # Antes (L186, L214, L250, L276, L453):
  cleanup_orphan_leds
  g_base="$(printf '%s' "$r_base" | sed 's/red/green/; s/:r:/:g:/; s/_r$/_b/')"
  cur_brightness="$(cat "$led_base/$led/brightness" 2>/dev/null || echo '0')"
  ... "$aw_bri" "$cur_rgb_hex"
  port_num="$(printf '%s' "$led" | grep -o '[1-8]')"
  # Depois:
  # (sem cleanup_orphan_leds em leitura)
  g_base="$(printf '%s' "$r_base" | sed 's/red/green/; s/:r:/:g:/; s/_r$/_g/')"
  cur_brightness="$(cat "$led_base/$led/brightness" 2>/dev/null || echo 0)"
  case "$cur_brightness" in ''|*[!0-9]*) cur_brightness=0 ;; esac
  ... "$aw_bri" "$(json_escape "$cur_rgb_hex")"
  port_num="$(printf '%s' "$led" | sed -n 's/.*lan\([1-8]\).*/\1/p')"
  ```
  Impacto: restaura o isolamento read-only do `ark-theme-ro`, corrige trio RGB `_r/_g/_b`, evita JSON quebrado e corrige nomes de portas LAN.

---

### `update_led_alert()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L488-L491`) — Nota: A
- **O que faz e papel arquitetural:** Gate simples que só aciona `update_wan_led` se o modo de alerta de LED (`/etc/config/ark_led_alert_mode`) estiver ativo.
- **Contrato / forma correta de chamar:** Sem argumentos. Depende de `update_wan_led()`. Exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system.sh:L2213` (`update-led-alert`, listado em `src/core/formatters.js:L291` e em `common.sh:L3462` `ark_is_readonly_action`).
- **Auditoria de engenharia:** POSIX limpo; único ponto menor (`L5B-P2-202`) é não respeitar `${ARK_ROOT}` ao testar `/etc/config/ark_led_alert_mode` e herdar a ausência de lock de `update-wan-led`.
- **Confronto com upstream:** Arquivo sentinela próprio do ARK em `/etc/config/ark_led_alert_mode` (nota: colocar arquivos sentinela não-UCI em `/etc/config/` não quebra `uci`, mas `/etc/config/` no OpenWrt é reservado para arquivos UCI; `/etc/ark-router/` seria mais limpo).
- **Sugestão:** Respeitar `${ARK_ROOT}`:
  ```sh
  # Antes (L489):
  [ -f /etc/config/ark_led_alert_mode ] || return 0
  # Depois:
  [ -f "${ARK_ROOT:-}/etc/config/ark_led_alert_mode" ] || return 0
  ```
  Impacto: compatibilidade com sandbox/testes `ARK_ROOT`.

---

### `apply_aw21018_leds()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L493-L543`) — Nota: B
- **O que faz e papel arquitetural:** Controla o controlador I2C RGB AW21018 (Acer Predator Connect T7), configurando curvas de respiração/blink e os modos independentes dos painéis frontal (`target 1`) e superior (`target 0`); delega para `ark_led_calibrate_curves` + `ark_led_set_effect` quando `led.sh` está carregado.
- **Contrato / forma correta de chamar:** `apply_aw21018_leds [hex_color=00ff00] [top_mode=3] [front_mode=1]`. Modos: `0` (off), `1` (fixo), `2` (blink), `3` (respiração hardware). Requer `led.sh` para o caminho HAL.
- **Chamadores reais e ordem:** Chamada apenas nos caminhos fallback internos de `set_led_rgb_color()` (`L656`) e `set_led_preset()` (`L730,L764,L783,L948`) — todos com argumentos corretos `(hex, top_mode, front_mode)`.
- **Auditoria de engenharia:**
  - **Saída / contrato:** No caminho ativo (`L510-L511`), `ark_led_set_effect` emite um objeto JSON em `stdout` (`led.sh:L432`); chamá-la duas vezes sem `>/dev/null` concatenaria dois JSONs se invocada por um caller que espere saída limpa.
  - **Segurança / validação no fallback (`L515-L542`):** Não valida que `$clean_hex` corresponde exatamente a 6 dígitos hexadecimais (`^[0-9a-f]{6}$`) nem que `$front_mode`/`$top_mode` estão em `{0,1,2,3}` antes de escrever em `/sys/class/leds/aw21018_led/led`; não desativa `trigger` no nó raiz (`echo none > trigger`, ao contrário de `led.sh:L151`); ignora `${ARK_ROOT}`; `L515` usa `local x="$(...)"` (SC2155).
- **Confronto com upstream:** O driver `aw21018_led` é proprietário/out-of-tree do QSDK Acer Predator Connect T7 (não presente no kernel Linux mainline `v6.12`); o próprio `led.sh:L151` documenta que omitir `echo none > trigger` no nó raiz causa colisão de broadcast.
- **Sugestão:** Redirecionar `stdout` de `ark_led_set_effect` em `L510-L511` (`>/dev/null`) e validar `$clean_hex` e modos no fallback (além de respeitar `${ARK_ROOT}`):
  ```sh
  # Antes (L510-L516):
  ark_led_set_effect "front" "$color" "$front_effect"
  ark_led_set_effect "top" "$color" "$top_effect"
  return 0
  ...
  local clean_hex="$(printf '%s' "$color" | tr -d '#' | tr 'A-Z' 'a-z')"
  [ -n "$clean_hex" ] || clean_hex="00ff00"
  # Depois:
  ark_led_set_effect "front" "$color" "$front_effect" >/dev/null
  ark_led_set_effect "top" "$color" "$top_effect" >/dev/null
  return 0
  ...
  local clean_hex
  clean_hex="$(printf '%s' "$color" | tr -d '#' | tr 'A-Z' 'a-z')"
  case "$clean_hex" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;; *) clean_hex="00ff00" ;; esac
  ```
  Impacto: impede poluição de stdout JSON e escrita malformada no sysfs I2C.

---

### `set_led_rgb_color()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L545-L698`) — Nota: C
- **O que faz e papel arquitetural:** Aplica uma cor RGB (hexadecimal, nome de cor ou tripla R G B), efeito e velocidade no hardware RGB disponível (`aw21018_led`, `multi_intensity` ou trio discreto), persiste em `/etc/config/system` (`system.led_status`) e retorna JSON.
- **Contrato / forma correta de chamar:** `set_led_rgb_color [color=#00FF00] [effect] [speed]` (ou no fallback legado, `R G B`). Requer `ark_mutation.lock` (aplicado por `equipe-dashboard-control`), `common.sh` e `led.sh`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2188` (`set-led-rgb-color|set-led-color`, passa `"$2" "$3" "$4"`).
  - `root/www/luci-static/ark/ark-theme.js:L3224` (`['set-led-rgb-color', chosenColor, chosenEffect, chosenSpeed]`) — argumentos na ordem correta para o caminho ativo (`led.sh`), porém incompatíveis com o ramo `*)` do fallback (`L597-L602`), que interpreta `$2`/`$3` como canais `G`/`B`!
- **Auditoria de engenharia:**
  - **Caminho ativo (`L550-L559`, `L5B-P0-204`):**
    1. `ark_led_apply_preset custom "$raw_color" "$chosen_effect" "$chosen_speed" >/dev/null 2>&1` descarta o código de retorno — mesmo em falha, retorna `{"success":true,...}` com exit code `0`.
    2. `L556-L557` interpola `$cur_eff` e `$cur_spd` (lidos da UCI) diretamente no JSON sem `json_escape`.
    3. `L554-L555` usam `local x="$(...)"` (SC2155).
  - **Caminho fallback (`L622-L636,L672-L674`, `L5B-P0-204`):**
    1. **Dupla permutação de canais RGB:** `L623-L636` lê `multi_index` (ex.: `green red blue`) e permuta para `hw_byte0=$g_val; hw_byte1=$r_val; hw_byte2=$b_val`, mas `L672-L674` grava `system.led_status.color_red=$hw_byte0`, `color_green=$hw_byte1`, `color_blue=$hw_byte2`! Ao rodar `/etc/init.d/led restart` (`L678`) e em todo boot subsequente, o `led_color_set()` do OpenWrt lê `multi_index` novamente e busca `color_${color}` pelo nome semântico, invertendo os canais (ex.: `green` recebe `hw_byte1` = vermelho e `red` recebe `hw_byte0` = verde)!
    2. `L691-L693` (trio discreto): escreve valores 0..255 direto em `brightness`, mas LEDs GPIO com `max_brightness=1` acendem 100% para qualquer valor `>= 1` (`led-core.c:L349`).
    3. `L696-L697`: `hw_byte0/1/2` podem estar corretos, mas `$hex_display` não passa por `json_escape` (embora venha normalizado no `case`).
- **Confronto com upstream:**
  - OpenWrt `openwrt-24.10` e `main` (`package/base-files/files/etc/init.d/led:L10-L41`, `led_color_set()`):
    `colors="$(cat /sys/class/leds/${sysfs}/multi_index | tr " " "\n")"; for color in $colors; do config_get value $1 "color_${color}" "0"; ...`. Logo `color_red`, `color_green` e `color_blue` na UCI DEVEM sempre armazenar os valores semânticos `$r_val`, `$g_val`, `$b_val` (nunca pré-permutados!).
  - Linux `v6.12` `Documentation/leds/leds-class-multicolor.rst`: confirma que `multi_intensity` segue a ordem de `multi_index`, enquanto os nomes das cores vêm de `multi_index`.
- **Sugestão:** Checar erro de `ark_led_apply_preset`, escapar `$cur_eff`/`$cur_spd` e gravar `$r_val`/`$g_val`/`$b_val` em `color_red`/`color_green`/`color_blue` no fallback:
  ```sh
  # Antes (L553-L558 e L672-L674):
  ark_led_apply_preset custom "$raw_color" "$chosen_effect" "$chosen_speed" >/dev/null 2>&1
  local cur_eff="$(uci -q get system.led_status.effect || echo 'breathe')"
  local cur_spd="$(uci -q get system.led_status.speed || echo 'normal')"
  printf '{"success":true,"hex":"%s","r":%d,"g":%d,"b":%d,"hw_intensity":"%d %d %d","effect":"%s","speed":"%s"}\n' \
      "$hex_display" "$r_val" "$g_val" "$b_val" "$r_val" "$g_val" "$b_val" "$cur_eff" "$cur_spd"
  ...
  uci -q set "system.led_status.color_red=$hw_byte0"
  uci -q set "system.led_status.color_green=$hw_byte1"
  uci -q set "system.led_status.color_blue=$hw_byte2"
  # Depois:
  ark_led_apply_preset custom "$raw_color" "$chosen_effect" "$chosen_speed" >/dev/null 2>&1 || {
      printf '{"success":false,"error":"apply_preset_failed"}\n'
      return 1
  }
  local cur_eff cur_spd
  cur_eff="$(uci -q get system.led_status.effect || echo 'breathe')"
  cur_spd="$(uci -q get system.led_status.speed || echo 'normal')"
  printf '{"success":true,"hex":"%s","r":%d,"g":%d,"b":%d,"hw_intensity":"%d %d %d","effect":"%s","speed":"%s"}\n' \
      "$(json_escape "$hex_display")" "$r_val" "$g_val" "$b_val" "$r_val" "$g_val" "$b_val" \
      "$(json_escape "$cur_eff")" "$(json_escape "$cur_spd")"
  ...
  uci -q set "system.led_status.color_red=$r_val"
  uci -q set "system.led_status.color_green=$g_val"
  uci -q set "system.led_status.color_blue=$b_val"
  ```
  Impacto: elimina cores invertidas após reboot em controladores GRB/BGR e impede falso positivo e JSON corrompido.

---

### `set_led_preset()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L700-L955`) — Nota: C
- **O que faz e papel arquitetural:** Aplica perfis globais de LEDs (`smart`, `night`, `alert`, `default`), configura `/etc/config/system` e hotplugs de alerta; delega para `ark_led_apply_preset` quando `led.sh` está carregado.
- **Contrato / forma correta de chamar:** `set_led_preset [smart|night|alert|default]`. Requer `ark_mutation.lock`, `common.sh` e `led.sh`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2185` (`set-led-preset`, passa `"${2:-smart}"`).
  - `root/www/luci-static/ark/ark-theme.js:L3415` (`['set-led-preset', presetName]`).
  - `root/etc/uci-defaults/99-ark-router-leds:L33` (`set-led-preset smart`).
- **Auditoria de engenharia:**
  - **Validação / JSON (`L5B-P1-202`):** Não valida `$preset` contra whitelist (`smart|night|alert|default`) — valores inválidos caem silenciosamente no braço `default|smart|*)` (`L770`) e, no fallback `L954`, `$preset` é impresso no JSON sem `json_escape`.
  - **Bug UCI (`L5B-P0-202`):** `L703` chama `cleanup_orphan_leds`, e `L773-L777` (`default`) deleta todas as seções `=led$` em ordem crescente — sofrendo deslocamento de índice `@led[N]` e deixando metade das seções anônimas sobreviverem.
  - **Preservação de estado (`L5B-P1-202`):** `night` (`L717-L720`) sobrescreve `trigger=none` e `default=0` de todas as seções `led` sem salvar `saved_*`; `default` (`L773-L777`) apaga todas as seções `led` (incluindo definições de fábrica geradas por `board.d/01_leds`) sem restaurá-las nem possuir snapshot `saved_*`.
  - **Tempestade de forks (`L5B-P1-202`):** No fallback `alert` (`L738-L750`), cria `/etc/hotplug.d/iface/99-ark-led-alert` e `/etc/hotplug.d/net/99-ark-led-alert` **sem filtrar `$ACTION` nem `$INTERFACE`**, disparando `equipe-dashboard-control update-wan-led` em cada evento de `lo`, `ifb*`, `wlan*`, `br-*`!
  - **POSIX:** Múltiplos `local x="$(...)"` (`L780-L781,L908,L945-L946`, SC2155).
- **Confronto com upstream:** OpenWrt `/etc/init.d/led` (`openwrt-24.10` / `main`) já implementa `extra_command "turnoff"` e `extra_command "turnon"` usando `/var/run/led.state` para restaurar estado sem destruir `/etc/config/system` — padrão muito superior a sobrescrever cada seção UCI no modo `night`.
- **Sugestão:** Validar whitelist de `$preset`, escapar `$preset` no JSON, corrigir deleção reversa em `default`, e filtrar `ACTION`/`INTERFACE` no hotplug `alert` (ou consolidar na HAL `led.sh` removendo o fallback duplicado):
  ```sh
  # Antes (L702, L738-L750, L954):
  preset="${1:-smart}"
  ...
  # 99-ark-led-alert sem filtro de ACTION/INTERFACE
  ...
  printf '{"success":true,"preset":"%s"}\n' "$preset"
  # Depois:
  preset="${1:-smart}"
  case "$preset" in
      smart|night|alert|default) ;;
      *) echo "Preset de LED invalido: $preset" >&2; return 2 ;;
  esac
  ...
  printf '{"success":true,"preset":"%s"}\n' "$(json_escape "$preset")"
  ```
  Impacto: evita injeção em JSON, elimina forks desnecessários em eventos hotplug e evita corrupção de seções UCI anônimas.

---

### `get_led_status()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L957-L970`) — Nota: C
- **O que faz e papel arquitetural:** Lista as seções `config led` em `/etc/config/system` com seus respectivos `sysfs` e `trigger` em formato JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`json_escape`). Classificada como read-only (`*-status` em `ark_is_readonly_action`, sem `ark_mutation.lock`). Exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system.sh:L2191` (`get-led-status`). Sem chamadores diretos em `src/`.
- **Auditoria de engenharia:**
  - **Segurança / concorrência (`L5B-P0-201`):** `L959` chama `cleanup_orphan_leds`, transformando um endpoint read-only sem lock em mutador de `/etc/config/system` (Flash) + restart de `/etc/init.d/led`.
  - **JSON/POSIX:** `L967` escapa corretamente `sec`, `sysfs` e `trigger` com `json_escape`; variáveis locais declaradas corretamente.
- **Confronto com upstream:** Leitura de `system.@led` segue o schema padrão de `/etc/config/system` (`openwrt.org/docs/guide-user/base-system/led_configuration`).
- **Sugestão:** Remover a chamada `cleanup_orphan_leds` em `L959`:
  ```sh
  # Antes (L958-L961):
  local first_s sec sysfs trigger
  cleanup_orphan_leds
  first_s=1
  # Depois:
  local first_s sec sysfs trigger
  first_s=1
  ```
  Impacto: garante semântica estritamente read-only e elimina desgaste de Flash e corridas sem lock.

---

### `detect_hardware_silicon_profile()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L972-L1134`) — Nota: A
- **O que faz e papel arquitetural:** Identifica modelo, placa, arquitetura, núcleos, faixa de RAM (`ram_tier`), família de silício (`silicon_class`), perfil de tuning e suporte real de kernel a PPE/NSS/WED via sysfs/debugfs, populando variáveis de saída para `system_hardware_auto_tune`, `get_system_hardware_info_raw` e `ezsetup.sh`.
- **Contrato / forma correta de chamar:** Sem argumentos. Saída via variáveis globais (`silicon_model`, `silicon_board`, `silicon_target`, `silicon_compat`, `silicon_cpu_arch`, `silicon_cpu_cores`, `silicon_mem_total_kb`, `silicon_mem_total_mb`, `silicon_ram_tier`, `silicon_ram_tier_desc`, `silicon_multicore`, `silicon_hw_offload_capable`, `silicon_wed_capable`, `silicon_class`, `silicon_name`, `silicon_tuning_profile`). Honra parcialmente `${ARK_ROOT}`. Exit code `0`.
- **Chamadores reais e ordem:**
  - `system_hardware_leds.sh:L1140` (`system_hardware_auto_tune`), `L1775` (`get_system_hardware_info_raw`).
  - `root/usr/lib/ark/modules/ezsetup.sh:L2129` (dentro de `features_payload`).
- **Auditoria de engenharia:**
  - **POSIX/BusyBox ash:** `local` usado para auxiliares (`haystack`, `meminfo_file`, `_wed_dir`, `_dbg_root`, `_ppe_d`). `L986` usa `tr '\0' ' '` (`\000` é mais portátil que `\0`).
  - **Sandbox (`L5B-P2-202`):** Respeita `${ARK_ROOT}` em `/proc/meminfo`, `/tmp/sysinfo/*`, `/sys/kernel/debug`, `/sys/module` e `/sys/devices/platform/soc`, mas lê `/etc/openwrt_release` (`L985`), `/proc/device-tree/compatible` (`L986`) e `/proc/cpuinfo` (`L988`) direto da raiz real do host.
  - **Qualidade de detecção:** Boa ordem de prioridade no `case "$haystack"` (SoCs MediaTek Filogic, Qualcomm IPQ, Rockchip, Broadcom, MIPS antes de `x86_64`) e verificação positiva de PPE/NSS/WED via debugfs/sysfs (`L1109-L1133`).
- **Confronto com upstream:** Paths `/sys/kernel/debug/mtk_ppe/entries`, `/sys/kernel/debug/wed0` (OpenWrt `mt76`/Filogic), `/sys/module/qca_nss_ecm` (QSDK) e `/proc/device-tree/compatible` conferem com a árvore Linux `v6.6`/`v6.12` e OpenWrt `24.10`/`25.12`.
- **Sugestão:** Estender `${ARK_ROOT}` para `/etc/openwrt_release`, `/proc/device-tree/compatible` e `/proc/cpuinfo` e trocar `tr '\0'` por `tr '\000'`:
  ```sh
  # Antes (L985-L988):
  silicon_target="$(grep 'DISTRIB_TARGET' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo '')"
  silicon_compat="$(cat /proc/device-tree/compatible 2>/dev/null | tr '\0' ' ' || echo '')"
  silicon_cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
  # Depois:
  local rel_f="${_dbg_root}/etc/openwrt_release" cpu_f="${_dbg_root}/proc/cpuinfo" dt_f="${_dbg_root}/proc/device-tree/compatible"
  [ -r "$rel_f" ] || rel_f="/etc/openwrt_release"
  [ -r "$cpu_f" ] || cpu_f="/proc/cpuinfo"
  [ -r "$dt_f" ] || dt_f="/proc/device-tree/compatible"
  silicon_target="$(grep 'DISTRIB_TARGET' "$rel_f" 2>/dev/null | cut -d"'" -f2 || echo '')"
  silicon_compat="$(tr '\000' ' ' < "$dt_f" 2>/dev/null || echo '')"
  silicon_cpu_cores="$(grep -c '^processor' "$cpu_f" 2>/dev/null || echo 1)"
  ```
  Impacto: consistência total em testes sandbox `ARK_ROOT` e portabilidade POSIX.

---

### `system_hardware_auto_tune()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L1136-L1583`) — Nota: B
- **O que faz e papel arquitetural:** Motor de auto-ajuste sensível ao contexto (SQM, mwan3, VPN, nlbwmon, storage, modo AP/HUB, Full Cone, QSDK ECM, RAM disponível): configura `flow_offloading`, `irqbalance`, máscaras RPS, `/etc/sysctl.d/99-ark-hardware-tune.conf`, `nf_conntrack` `hashsize`, `dnsmasq` `cachesize`, grava telemetria em `equipe_perf` e emite resumo JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock` (garantido por `equipe-dashboard-control`), `common.sh`, `hw-tune.sh`. Emite JSON único. Exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2210` (`system-hardware-auto-tune`).
  - `src/modules/doctor_perf.js:L854` e `src/modules/system.js:L2968` (`['system-hardware-auto-tune']`).
- **Auditoria de engenharia:**
  - **Bug funcional grave (`L5B-P0-205`):** `L1260` verifica limites de banda por dispositivo com `uci -q show equipe_devices | grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]"`. Porém `equipe_devices` **nunca** usa chaves `dl_kbps`/`ul_kbps` — o schema real (`devices.sh:L804-L806,L1958-L1961` e o helper pronto `ark_has_active_device_limits()` em `common.sh:L1937-L1951`) usa `limit_enabled='1'` + `limit_down`/`limit_up`! Consequência: ao rodar auto-tune com limites por dispositivo ativos, `flow_offloading=1` (e `flow_offloading_hw=1` em PPE) é ativado indevidamente e faz os fluxos contornarem o shaping por dispositivo!
  - **Preservação de estado & Flash wear (`L5B-P1-203`):**
    1. Sobrescreve `firewall.@defaults[0].flow_offloading*`, `network.lan.igmp_snooping`, `wireless.*.multicast_to_unicast`, `dhcp.@dnsmasq[0].cachesize` sem capturar `saved_*` previamente.
    2. `L1289-L1290` sempre executa `uci commit firewall` e `/etc/init.d/firewall reload` mesmo que `flow_offloading*` não tenham mudado; `L1452-L1491` reescreve `/etc/sysctl.d/99-ark-hardware-tune.conf` diretamente (não atômico, sem diff -> flash wear); `L1558-L1559` grava `last_auto_tune=$(date +%s)` em `/etc/config/equipe_perf` a cada execução (força escrita em Flash toda vez).
  - **POSIX / Escopo / `ARK_ROOT` (`L5B-P1-203`):**
    1. `dev_weight` (`L1361..L1417`) e `iface_dir` (`L1318`) não declaradas `local` (vazamento global).
    2. `L1151,L1158,L1183,L1501,L1506,L1532`: 9 ocorrências de `[ ... -a ... ]` (obsoleto/ambíguo em POSIX.1-2008, SC2166).
    3. `L1216` (`/proc/meminfo`), `L1318` (`/sys/class/net/*`), `L1526-L1529` (`sysctl -p` e escrita em `/sys/module/nf_conntrack/parameters/hashsize`) e `L1551-L1552` (`/etc/config/equipe_perf`) ignoram `${ARK_ROOT}` — mutam o kernel do host se rodado em sandbox!
  - **Conformidade positiva:** Respeita `[AL-ARK-013]` (`ark_hw_apply_budget_usecs` em `L1430-L1432`), respeita `ark_qsdk_ecm_owns_offload` (`L1276`), `ark_einat_active` / `nft_fullcone` (`L1230-L1238`) e `RFC 5382 REQ-5` (`7440` s em `L1489`).
- **Confronto com upstream:**
  - Linux `v6.12` `Documentation/admin-guide/sysctl/net.rst`: `netdev_budget_usecs`, `dev_weight`, `netdev_max_backlog`, `rps_sock_flow_entries` são válidos; `Documentation/networking/ip-sysctl.rst:L601` (`tcp_mtu_probing=1`, `tcp_base_mss=1024`) e `L2875` (`bridge-nf-call-iptables=0` em AP L2) são válidos.
  - Linux `v6.12` `Documentation/networking/nf_conntrack-sysctl.rst:L10-L137`: `nf_conntrack_acct=1`, `nf_conntrack_max`, `nf_conntrack_tcp_timeout_established=7440` (alinhado ao RFC 5382 REQ-5, >= 2h 4min = 7440s) e `/sys/module/nf_conntrack/parameters/hashsize` (`ct_max / 4`) são válidos.
- **Sugestão:** Substituir `L1260` por `ark_has_active_device_limits`, declarar `dev_weight` e `iface_dir` como `local`, trocar `[ -a ]` por `&&`, proteger `sysctl -p`/`/sys` com `[ -z "${ARK_ROOT:-}" ]`, e só commitar `firewall`/escrever `99-ark-hardware-tune.conf` via `mv` atômico quando houver diff:
  ```sh
  # Antes (L1260):
  elif uci -q show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]"; then
  # Depois:
  elif command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits; then
  ```
  Impacto: restaura proteção dos limites de banda por dispositivo contra bypass por flow offloading e reduz desgaste de Flash e bugs de escopo/sandbox.

---

### `get_system_hardware_info_raw()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L1585-L1998`) — Nota: B
- **O que faz e papel arquitetural:** Coleta telemetria completa de hardware (CPU, frequência, uso % via delta `/proc/stat`, memória, tipo/espaço de Flash e `/tmp`, capacidades Wi-Fi via `iw list`, telemetria PPE/WED, sensores térmicos `thermal_zone` + `hwmon` com trip points dinâmicos, topologia de portas e motor de firewall) e emite JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`json_escape`, `ark_firewall_engine`), `hw-tune.sh` (`ark_hw_collect_offload_telemetry`), `port_topology.sh` (`ark_port_emit_hardware_json`). Saída: JSON único em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** Invocada exclusivamente por `get_system_hardware_info()` (`L2031`).
- **Auditoria de engenharia:**
  - **Concorrência / crash aritmético (`L5B-P1-204`):** `L1675-L1689` lê e escreve `/tmp/ark-cpu-usage.prev` sem `${ARK_ROOT}`, sem `mv` atômico e sem validar se `prev_total`/`prev_idle` são numéricos antes de `$((curr_total - prev_total))`. Como `system-hardware-info` é read-only (sem lock), duas execuções simultâneas podem ler arquivo truncado e abortar o subshell com erro aritmético do BusyBox `ash`, gerando JSON vazio/truncado!
  - **Performance / forks excessivos (`L5B-P1-204`):** `L1692-L1696` executa 5 processos `awk` separados em `/proc/meminfo` (pode ser 1 único `awk`); `L1706-L1707` e `L1728-L1731` executam 4–6 forks de `df -k` + `awk` (`/overlay` 3×, `/tmp` 2×).
  - **Falso positivo Wi-Fi (`L5B-P1-204`):** `L1771` executa `grep -qE 'HT320|EHT320|320' /etc/config/wireless` — o padrão `320` puro casa qualquer SSID, senha, MAC ou comentário contendo `320`, reportando falsamente suporte a 320 MHz (Wi-Fi 7)!
  - **Contradição de bandas Wi-Fi (`L5B-P1-204`):** `L1941-L1942` rotula `mt7915_phy0` como 2.4 GHz e `mt7915_phy1` como 5 GHz, o oposto de `get_led_hardware_info()` (`L342-L353`).
  - **Escopo POSIX (`L5B-P1-204`, `L5B-P2-201`):** 15 variáveis sem `local` (`cpu_arch_desc`, `boot_dev`, `_blk_base`, `_blk_link`, `wifi_wed_*`, `ppe_*`, `wed_*`, `mod`, `ztemp_c`, `tt_c`, `htemp_c`) vazam no escopo global; 17 variáveis `local` (`L1592-L1593`: `first_p`..`sw_wan`) nunca são usadas (SC2034). `L1764-L1766` escreve `/tmp/ark-iw-info.cache` sem gravação atômica nem `${ARK_ROOT}`.
  - **Dual firewall:** `L1994-L1996` usa corretamente `ark_firewall_engine()`.
- **Confronto com upstream:**
  - Linux `v6.12` `Documentation/driver-api/thermal/sysfs-api.rst` e `Documentation/hwmon/sysfs-interface.rst:L251-L261`: temperaturas em miligraus Celsius (divisão por 1000 quando `> 1000` está correta para `> 1 °C`), `temp*_crit` > `temp*_max` confere; `temp*_emergency` existe no hwmon mas não é lido (usa `default_max_c`).
  - ACL `rpcd` (`[AL-ARK-023]`): esta função roda no backend `equipe-dashboard-control` (root) com acesso completo ao sysfs.
- **Sugestão:** Consolidar `/proc/meminfo` e `df -k`, validar inteiros de `/proc/stat`, usar `mv` atômico em `stat_file` e `iw_cache`, corrigir regex `wifi_320` para `option htmode '.*320'`, declarar todas as variáveis como `local` e remover as 17 não utilizadas:
  ```sh
  # Antes (L1679-L1689 e L1771):
  prev_stat="$(cat "$stat_file" 2>/dev/null || echo '0 0')"
  prev_total="${prev_stat%% *}"; prev_idle="${prev_stat#* }"
  diff_total=$((curr_total - prev_total))
  ...
  echo "$curr_stat" > "$stat_file"
  ...
  if [ "$wifi_be" = true ] || grep -qE 'Supported Channel Width: 320 MHz|320 MHz in 6 GHz|EHT320|HT320' "$iw_cache" 2>/dev/null || grep -qE 'HT320|EHT320|320' /etc/config/wireless 2>/dev/null; then wifi_320=true; fi
  # Depois:
  prev_stat="$(cat "$stat_file" 2>/dev/null || echo '0 0')"
  prev_total="${prev_stat%% *}"; prev_idle="${prev_stat#* }"
  case "$prev_total" in ''|*[!0-9]*) prev_total=0 ;; esac
  case "$prev_idle" in ''|*[!0-9]*) prev_idle=0 ;; esac
  case "$curr_total" in ''|*[!0-9]*) curr_total=0 ;; esac
  case "$curr_idle" in ''|*[!0-9]*) curr_idle=0 ;; esac
  diff_total=$((curr_total - prev_total))
  ...
  printf '%s\n' "$curr_stat" > "$stat_file.$$" && mv -f "$stat_file.$$" "$stat_file"
  ...
  if [ "$wifi_be" = true ] || grep -qE 'Supported Channel Width: 320 MHz|320 MHz in 6 GHz|EHT320|HT320' "$iw_cache" 2>/dev/null || grep -qE "htmode.*(HT320|EHT320)" /etc/config/wireless 2>/dev/null; then wifi_320=true; fi
  ```
  Impacto: elimina crash sob concorrência, corta ~10 forks por coleta fria e elimina falso positivo Wi-Fi 7.

---

### `get_system_hardware_info()` (`root/usr/lib/ark/modules/system_hardware_leds.sh:L2000-L2036`) — Nota: B
- **O que faz e papel arquitetural:** Cacheia a saída de `get_system_hardware_info_raw()` em `${ARK_ROOT}/tmp/ark-hw-cache.json` por 30 s, atualizando apenas `usage_pct` via `/proc/stat` durante hits de cache.
- **Contrato / forma correta de chamar:** Sem argumentos. Respeita `${ARK_ROOT}` nos caminhos de cache. Classificada como read-only (`*-info`, sem lock). Exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/system.sh:L2207` (`system-hardware-info`).
  - `root/usr/sbin/equipe-dashboard-control:L206,L236-L252` (intercepta antes no fast-path se cache válido!).
  - `src/modules/lifecycle.js:L288`, `root/usr/libexec/ark-theme-ro:L6`, `root/etc/init.d/ark-hardware-tune:L463`.
- **Auditoria de engenharia:**
  - **Concorrência / corrupção de cache (`L5B-P1-204`):**
    1. `L2015-L2025` sofre do mesmo risco de `get_system_hardware_info_raw()`: leitura/gravação não-atômica em `ark-cpu-usage.prev` sem validar `prev_total`/`prev_idle` numéricos antes da aritmética `$((...))`.
    2. `L2031-L2035`: executa `get_system_hardware_info_raw > "$hw_cache.$$.tmp"` e faz `mv -f` **sem checar `[ -s "$hw_cache.$$.tmp" ]`** nem código de saída — se a coleta falhar, grava um cache vazio válido por 30 s (que o fast-path ignora por `[ -s ]`, mas retorna vazio nesta chamada)!
    3. Código de patch de `usage_pct` duplicado entre `equipe-dashboard-control:L236-L252` e `system_hardware_leds.sh:L2010-L2026`.
  - **Ponto positivo:** Gravação do cache e timestamp usa `mv -f "$f.$$.tmp" "$f"` atômico no mesmo filesystem (`/tmp`), evitando leitura parcial do JSON.
- **Confronto com upstream:** Leitura de `/proc/stat` (`user+nice+system+idle+iowait+irq+softirq` = `$2..$8`, `idle` = `$5`) confere com `proc(5)` / Linux `fs/proc/stat.c` (`v6.12`) — nota menor: `$9` (`steal`) existe em VMs (KVM/QEMU) e poderia ser somado ao total.
- **Sugestão:** Sanitizar `prev_total`/`prev_idle`, gravar `stat_file` atomicamente e validar `[ -s "$hw_cache.$$.tmp" ]` antes de substituir o cache:
  ```sh
  # Antes (L2031-L2035):
  get_system_hardware_info_raw > "$hw_cache.$$.tmp"
  mv -f "$hw_cache.$$.tmp" "$hw_cache"
  printf '%s\n' "$now" > "$hw_ts.$$.tmp"
  mv -f "$hw_ts.$$.tmp" "$hw_ts"
  cat "$hw_cache"
  # Depois:
  if get_system_hardware_info_raw > "$hw_cache.$$.tmp" && [ -s "$hw_cache.$$.tmp" ]; then
      mv -f "$hw_cache.$$.tmp" "$hw_cache"
      printf '%s\n' "$now" > "$hw_ts.$$.tmp" && mv -f "$hw_ts.$$.tmp" "$hw_ts"
      cat "$hw_cache"
  else
      rm -f "$hw_cache.$$.tmp"
      [ -s "$hw_cache" ] && cat "$hw_cache" || return 1
  fi
  ```
  Impacto: impede envenenamento de cache por falha transitória e elimina erros aritméticos sob concorrência.

---

## 2. `root/usr/lib/ark/modules/storage_wol.sh`

- **Funções encontradas: 9 | Funções auditadas: 9/9**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/storage_wol.sh` (retorno: 9; zero funções aninhadas ou `function`).
- **Observação estrutural (`L5B-P2-203`):** Ao contrário de `system_hardware_leds.sh` e `speedify.sh`, o cabeçalho (`L1-L11`) **não faz `source`** de `common.sh`, `logging.sh` ou `validation.sh`, dependendo inteiramente do chamador (`equipe-dashboard-control` ou `ezsetup.sh`) já tê-los carregado antes de chamar qualquer função do módulo.

---

### `is_safe_usb_partition()` (`root/usr/lib/ark/modules/storage_wol.sh:L12-L52`) — Nota: B
- **O que faz e papel arquitetural:** Valida se um caminho de dispositivo de bloco corresponde a uma partição externa segura (`sd*`, `nvme*`, `mmcblk*`), rejeitando flash interna (`mtd`, `ubi`, `rom`, `rootfs`, `zram`, `loop`) e pontos de montagem críticos do sistema.
- **Contrato / forma correta de chamar:** `is_safe_usb_partition <dev_path>` (ex.: `/dev/sda1`). Usa `${ARK_ROOT}`. Sem efeitos colaterais. Exit code: `0` se seguro, `1` se rejeitado.
- **Chamadores reais e ordem:**
  - `storage_wol.sh:L237` (`ksmbd_status_json`), `L633` (`handle_storage_wol ksmbd-disk-action`).
  - Nota: existe uma reimplementação paralela em `root/usr/lib/ark/ark-netwatchd.uc:L247` (`is_safe_usb_partition`).
- **Auditoria de engenharia:**
  - **Validação permissiva (`L5B-P1-205`):** `L19` usa glob de shell `/dev/sd[a-z][0-9]*|/dev/nvme[0-9]*n[0-9]*p[0-9]*|/dev/mmcblk[0-9]*p[0-9]*`. Em `case`, `*` casa **qualquer caractere**, não apenas dígitos — caminhos como `/dev/sda1foo` ou `/dev/mmcblk0p1-boot` passam em `L19` e também em `L28` (`[!A-Za-z0-9_-]`)!
  - **Risco em roteadores/SBCs com eMMC interno (`L5B-P1-205`):** Em placas com eMMC interno (MediaTek Filogic R3/R4, Raspberry Pi, NanoPi, x86 MMC), partições de bootloader/FIP/u-boot-env (`/dev/mmcblk0p1`..`p4`) não estão montadas em `/proc/mounts` e seu `sys_path` em `/sys/class/block/` contém `mmc` (não `mtd`/`ubi`/`rootfs`). `is_safe_usb_partition` aprova essas partições internas como "USB seguras", permitindo que `ksmbd-disk-action format` apague o bootloader ou partição de firmware!
  - **Swap ativo / subcaminhos / sandbox (`L5B-P1-205`):** (a) Não verifica `/proc/swaps` — formatar partição de swap ativa corrompe memória do kernel. (b) `L45` protege exatamente `/boot`, `/overlay`, mas não subcaminhos como `/boot/efi` ou `/overlay/upper`. (c) `L43` passa `"${ARK_ROOT}/proc/mounts" /proc/mounts` para `awk`: com `ARK_ROOT` vazio lê `/proc/mounts` duas vezes; com `ARK_ROOT` definido vaza montagens do host!
- **Confronto com upstream:** No Linux `v6.12`, dispositivos removíveis/externos expõem `/sys/class/block/<parent>/removable` e o barramento real via `readlink -f /sys/class/block/<dev>` (`.../usb.../`). No OpenWrt `block-mount` (`openwrt.org/docs/guide-user/storage/fstab`), a identificação segura de partições externas verifica `block info` e exclui dispositivos contendo o rootfs/overlay (mesmo disco pai de `/overlay` ou `/boot`).
- **Sugestão:** Usar regex estrita para nome de partição, rejeitar qualquer partição cujo disco pai contenha `/`, `/rom`, `/overlay`, `/boot` ou swap em `/proc/swaps`, e isolar `ARK_ROOT`:
  ```sh
  # Antes (L18-L24, L42-L49):
  case "$dev" in
      /dev/sd[a-z][0-9]*|/dev/nvme[0-9]*n[0-9]*p[0-9]*|/dev/mmcblk[0-9]*p[0-9]*) ;;
      *) return 1 ;;
  esac
  ...
  mp="$(awk -v d="$dev" '$1 == d {print $2; exit}' "${ARK_ROOT}/proc/mounts" /proc/mounts 2>/dev/null || true)"
  # Depois:
  printf '%s' "$dev" | grep -Eq '^/dev/(sd[a-z][0-9]+|nvme[0-9]+n[0-9]+p[0-9]+|mmcblk[0-9]+p[0-9]+)$' || return 1
  local mounts_f="${ARK_ROOT}/proc/mounts" swaps_f="${ARK_ROOT}/proc/swaps"
  [ -r "$mounts_f" ] || mounts_f="/proc/mounts"
  [ -r "$swaps_f" ] || swaps_f="/proc/swaps"
  local parent_disk
  case "$bname" in
      nvme*|mmcblk*) parent_disk="${bname%p*}" ;;
      *) parent_disk="$(printf '%s' "$bname" | sed 's/[0-9]*$//')" ;;
  esac
  # Bloqueia partições no mesmo disco físico que hospeda /, /rom, /overlay ou /boot
  if awk -v p="/dev/$parent_disk" 'index($1, p)==1 && ($2=="/" || $2=="/rom" || $2=="/overlay" || $2=="/boot" || index($2,"/boot/")==1) {found=1} END{exit !found}' "$mounts_f" 2>/dev/null; then
      return 1
  fi
  if [ -r "$swaps_f" ] && awk -v d="$dev" 'NR>1 && $1 == d {found=1} END{exit !found}' "$swaps_f" 2>/dev/null; then
      return 1
  fi
  ```
  Impacto: protege partições de bootloader/FIP em discos eMMC/NVMe de sistema, bloqueia swap ativo e fecha brecha no glob.

---

### `ksmbd_ensure_config()` (`root/usr/lib/ark/modules/storage_wol.sh:L54-L77`) — Nota: B
- **O que faz e papel arquitetural:** Garante a existência dos diretórios `/etc/config` e `/etc/ksmbd` e inicializa `/etc/config/ksmbd` com uma seção `config globals` padrão caso ausente.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer permissão de escrita em `/etc/config` e `/etc/ksmbd` (mutação de Flash -> exige `ark_mutation.lock`). Honra parcialmente `${ARK_ROOT}`. Exit code `0`.
- **Chamadores reais e ordem:**
  - `storage_wol.sh:L108` (`ksmbd_sync_shares`), `L195` (`ksmbd_status_json` — **chamada indevida em rota read-only!**), `L446` (`ksmbd-control`), `L506` (`ksmbd-config-save`), `L534` (`ksmbd-interface-access`).
- **Auditoria de engenharia:**
  - **Divergência com upstream (`L5B-P1-206`):** `L64-L65,L73-L74` grava `option guest_ok '0'` e `option smbv1_legacy '0'` na seção `ksmbd.@globals[0]`. Nenhuma dessas duas opções é lida pelo `/etc/init.d/ksmbd` oficial do OpenWrt 24.10!
  - **Flash wear / read-only (`L5B-P1-207`):** Invocada por `ksmbd_status_json()` (`ksmbd-status`, endpoint read-only sem lock), escrevendo em `/etc/config/ksmbd` durante polling da UI mesmo quando `ksmbd-server` sequer está instalado!
  - **Sandbox `ARK_ROOT`:** `L58-L67` escreve em `${ARK_ROOT}/etc/config/ksmbd`, mas `L68-L75` invoca `uci` sem `-c "${ARK_ROOT}/etc/config"` (depende de `UCI_CONFIG_DIR` estar exportado).
- **Confronto com upstream:**
  - OpenWrt `openwrt/packages` (`openwrt-24.10`, `net/ksmbd-tools/files/ksmbd.init:L55-L58` e `master:L55-L59`): `smb_header()` lê `interface`, `workgroup`, `description`, `allow_legacy_protocols` (e `allow_guest_ipc` em `master`). Não existe `smbv1_legacy` nem `guest_ok` em `globals`.
  - Linux `v6.12` `Documentation/filesystems/smb/ksmbd.rst`: `ksmbd` implementa apenas SMB2.1, SMB3.0 e SMB3.1.1 e **exclui intencionalmente SMB1** por segurança.
- **Sugestão:** Não chamar `ksmbd_ensure_config()` a partir de `ksmbd_status_json()`, usar `allow_legacy_protocols` apenas se o propósito for `server signing = disabled` (deixando claro na UI que o kernel `ksmbd` não suporta SMB1), e passar `-c` quando `ARK_ROOT` estiver definido:
  ```sh
  # Antes (L64-L65, L73-L74):
  option guest_ok '0'
  option smbv1_legacy '0'
  # Depois:
  # guest_ok mantido apenas como metadado ARK (documentado) ou sincronizado com allow_guest_ipc no 25.12;
  # substituir smbv1_legacy por allow_legacy_protocols (lido pelo ksmbd.init upstream):
  option allow_legacy_protocols '0'
  ```
  Impacto: evita escrita em Flash durante leituras e alinha a UCI ao `ksmbd.init` oficial do OpenWrt.

---

### `ksmbd_get_user_perm()` (`root/usr/lib/ark/modules/storage_wol.sh:L79-L90`) — Nota: A
- **O que faz e papel arquitetural:** Consulta a permissão (`ro` ou `rw`) de um usuário SMB no arquivo de metadados `${ARK_ROOT}/etc/ksmbd/ark_users_meta`.
- **Contrato / forma correta de chamar:** `ksmbd_get_user_perm <username>`. Imprime `ro` ou `rw` em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `storage_wol.sh:L120` (`ksmbd_sync_shares`), `L308` (`ksmbd_status_json`).
- **Auditoria de engenharia:** POSIX limpo (`local` correto, `awk -F: -v u="$user" '$1 == u'` seguro contra injeção de regex). Único detalhe de engenharia defensiva: caso `ark_users_meta` esteja ausente ou corrompido, o fallback `*) printf 'rw'` (`L88`) é **fail-open** (concede escrita a um usuário que poderia ser `ro`); para contas já cadastradas com política restritiva, falhar fechado ou exigir presença explícita é mais seguro.
- **Confronto com upstream:** Metadado auxiliar próprio do ARK para alimentar `read_list`/`write_list` do `/etc/config/ksmbd` (`openwrt/packages` `ksmbd.init:L97-L98`).
- **Sugestão:** Em ambiente onde o padrão de novas contas é explícito (`ksmbd-user-action add` sempre grava em `ark_users_meta`), considerar fallback conservador `ro` quando o arquivo existir mas o registro estiver corrompido, ou documentar explicitamente o padrão `rw` para usuários pré-existentes criados fora do ARK.
  ```sh
  # Exemplo fail-closed quando ark_users_meta existe mas entrada tem valor inválido:
  case "$perm" in
      ro|rw) printf '%s' "$perm" ;;
      '')    printf 'rw' ;; # legado pré-ARK sem entrada em ark_users_meta
      *)     printf 'ro' ;; # valor corrompido -> fail-closed
  esac
  ```
  Impacto: evita escalação acidental para `rw` em caso de corrupção do arquivo de metadados.

---

### `ksmbd_set_user_perm()` (`root/usr/lib/ark/modules/storage_wol.sh:L92-L105`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza ou insere a permissão (`ro`/`rw`) de um usuário SMB em `${ARK_ROOT}/etc/ksmbd/ark_users_meta`.
- **Contrato / forma correta de chamar:** `ksmbd_set_user_perm <username> <ro|rw>`. Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `storage_wol.sh:L593` (`ksmbd-user-action add|setuser`), `L610` (`ksmbd-user-action permission`).
- **Auditoria de engenharia:**
  - **Atomicidade / Flash (`L5B-P1-211`):** `L96` cria o temporário em `${ARK_ROOT}/tmp/ark_users_meta.$$` (`tmpfs`) e `L104` executa `mv "$tmp" "$meta"` para `${ARK_ROOT}/etc/ksmbd/ark_users_meta` (`overlay` flash). `mv` entre filesystems distintos **não é atômico** (executa cópia + unlink), podendo truncar `ark_users_meta` em queda de energia!
  - **Permissões e erros silenciosos (`L5B-P1-211`):** Não usa `umask 077` ao criar o temporário e silencia falhas com `mv ... 2>/dev/null || true`, deixando arquivo órfão em `/tmp` se falhar.
  - **Validação interna:** Não valida `$perm` nem `$user` internamente (depende do chamador).
- **Confronto com upstream:** `rename(2)` só é atômico no mesmo ponto de montagem (POSIX.1-2008).
- **Sugestão:** Criar o arquivo temporário no mesmo diretório `${ARK_ROOT}/etc/ksmbd/.ark_users_meta.$$` sob `umask 077` e propagar erro de `mv`:
  ```sh
  # Antes (L95-L105):
  local meta="${ARK_ROOT}/etc/ksmbd/ark_users_meta"
  local tmp="${ARK_ROOT}/tmp/ark_users_meta.$$"
  ...
  printf '%s:%s\n' "$user" "$perm" >> "$tmp"
  mv "$tmp" "$meta" 2>/dev/null || true
  # Depois:
  local meta="${ARK_ROOT}/etc/ksmbd/ark_users_meta"
  local tmp="${ARK_ROOT}/etc/ksmbd/.ark_users_meta.$$"
  mkdir -p "${ARK_ROOT}/etc/ksmbd" 2>/dev/null || return 1
  (
      umask 077
      if [ -f "$meta" ]; then
          awk -F: -v u="$user" '$1 != u && NF >= 2 {print $1 ":" $2}' "$meta" > "$tmp" 2>/dev/null || : > "$tmp"
      else
          : > "$tmp"
      fi
      printf '%s:%s\n' "$user" "$perm" >> "$tmp"
  ) && mv -f "$tmp" "$meta" || { rm -f "$tmp" 2>/dev/null || true; return 1; }
  ```
  Impacto: garante atualização atômica `rename(2)` e permissões restritas `0600`.

---

### `ksmbd_sync_shares()` (`root/usr/lib/ark/modules/storage_wol.sh:L107-L166`) — Nota: C
- **O que faz e papel arquitetural:** Reconstrói todas as seções `config share` em `/etc/config/ksmbd` a partir dos volumes montados em `/mnt/*`, aplicando `guest_ok`, `read_list` (`ro_users`) e `write_list` (`rw_users`).
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock` e `ksmbd_ensure_config()`. Exit code `0`.
- **Chamadores reais e ordem:**
  - `storage_wol.sh:L450` (`ksmbd-control start|restart`), `L521` (`ksmbd-config-save`), `L617` (`ksmbd-user-action`), `L629,L649,L658,L662,L734,L766,L786` (`ksmbd-disk-action`).
  - `root/usr/lib/ark/modules/ezsetup.sh:L2548` (pós-instalação KSMBD).
- **Auditoria de engenharia:**
  - **Preservação de estado (`L5B-P1-207`):** `L130-L132` deleta incondicionalmente **todos** os `ksmbd.@share[0]`, destruindo qualquer compartilhamento manual criado pelo administrador no OpenWrt/LuCI (sem marcador de autoria ARK nem `saved_*`).
  - **Segurança / modelo fail-open (`L5B-P1-207`):**
    1. `L110`: `guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '1')"` — fallback fail-open para `guest_ok=1` (`yes`), contradizendo o default seguro `'0'` de `ksmbd_ensure_config()` (`L64,L73`)!
    2. `L147`: executa `chmod 0777 "$d"` na raiz de cada volume montado em `/mnt/*` (em ext4/btrfs altera permissões reais do filesystem para world-writable).
    3. `L153-L159`: configura `read_only=no`, `create_mask=0777`, `dir_mask=0777`, `force_root=1`, `read_list=$ro_users`, `write_list=$rw_users`. No OpenWrt `ksmbd.init:L113-L118`, `force_root=1` emite `force user = root` / `force group = root` e **omite `valid users`**. Combinado com `read_only=no`, trata escrita como padrão (fail-open) — se `guest_ok=no` e existem contas configuradas, o seguro (fail-closed) é `read_only=yes` + `write_list=$rw_users` (ou definir `users` sem `force_root=1` quando possível).
  - **POSIX / Flash wear (`L5B-P1-207`, `L5B-P2-203`):** `L118` usa `for u in $(cut -d: -f1 "$db")` (word splitting/globbing se o arquivo contiver espaços ou `*`); `L150` declara `has_any=1` nunca usada (SC2034); `L164` faz `uci commit ksmbd` incondicionalmente (mesmo quando nenhum share mudou -> desgaste de Flash).
- **Confronto com upstream:** OpenWrt `openwrt/packages` (`openwrt-24.10`, `net/ksmbd-tools/files/ksmbd.init:L84-L140`): quando `force_root=1`, `smb_add_share` gera `force user = root` e **não gera `valid users`**, delegando restrição de escrita apenas a `read only` / `read list` / `write list`; e `ksmbd.conf.template` define `map to guest = Bad User` globalmente.
- **Sugestão:** Usar fallback `guest_ok='0'` (fail-closed), ler usuários com `while IFS=: read -r u _`, marcar shares gerenciados pelo ARK (ex.: `option ark_managed '1'`) preservando shares manuais, e usar `read_only=yes` quando `guest_ok=no` e houver `rw_users`:
  ```sh
  # Antes (L110, L118, L153):
  guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '1')"
  for u in $(cut -d: -f1 "$db" 2>/dev/null); do ...
  uci -q set "ksmbd.$sec_id.read_only=no"
  # Depois:
  guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '0')"
  while IFS=: read -r u _; do
      [ -n "$u" ] || continue
      ...
  done < "$db"
  if [ "$guest_str" = "no" ]; then
      uci -q set "ksmbd.$sec_id.read_only=yes"
  else
      uci -q set "ksmbd.$sec_id.read_only=no"
  fi
  ```
  Impacto: elimina fail-open de escrita/guest, preserva shares manuais do usuário e evita `chmod 0777` destrutivo.

---

### `ksmbd_sync_firewall()` (`root/usr/lib/ark/modules/storage_wol.sh:L168-L192`) — Nota: B
- **O que faz e papel arquitetural:** Cria ou remove regra de firewall nomeada `firewall.ark_ksmbd_<zone>` permitindo acesso SMB a partir de zonas `guest`, `iot` ou `wan` e recarrega o firewall.
- **Contrato / forma correta de chamar:** `ksmbd_sync_firewall <guest|iot|wan> <1|0>`. Requer `ark_mutation.lock`. Compatível com `fw4` e `fw3` (regra UCI declarativa). Exit code `0`.
- **Chamadores reais e ordem:** `storage_wol.sh:L557` (`handle_storage_wol ksmbd-interface-access`).
- **Auditoria de engenharia:**
  - **Superfície de ataque desnecessária (`L5B-P1-208`):** `L182` abre `dest_port=445 139`. O servidor kernel `ksmbd` escuta **exclusivamente na porta TCP 445** e não implementa NetBIOS sobre TCP 139! Abrir TCP 139 em `wan`/`guest`/`iot` é superfície inútil.
  - **Flash wear / reload desnecessário (`L5B-P1-208`):** `L188-L191` executa `uci commit firewall` e `/etc/init.d/firewall reload` mesmo quando o estado da regra não mudou (ex.: desativar regra que já não existia).
  - **Pontos positivos:** Whitelist estrita (`guest|iot|wan`), seção nomeada (`ark_ksmbd_${zone}` sem risco de índice anônimo), respeita `ARK_ROOT` antes do reload.
- **Confronto com upstream:** Linux `v6.12` `Documentation/filesystems/smb/ksmbd.rst` ("open a dedicated port 445 for listening to SMB requests") e OpenWrt `openwrt/packages` `net/ksmbd-tools/files/ksmbd.init:L52,L197` ("we dont use netbios anymore as default", `procd_add_mdns "smb" "tcp" "445"`).
- **Sugestão:** Restringir `dest_port` para `445` e só commitar/recarregar quando `uci changes firewall` for não-vazio:
  ```sh
  # Antes (L182, L188-L191):
  uci -q set "firewall.$rule_name.dest_port=445 139"
  ...
  uci -q commit firewall 2>/dev/null || true
  if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/firewall ]; then
      /etc/init.d/firewall reload >/dev/null 2>&1 || true
  fi
  # Depois:
  uci -q set "firewall.$rule_name.dest_port=445"
  ...
  if [ -n "$(uci -q changes firewall 2>/dev/null)" ]; then
      uci -q commit firewall 2>/dev/null || true
      if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/firewall ]; then
          /etc/init.d/firewall reload >/dev/null 2>&1 || true
      fi
  fi
  ```
  Impacto: fecha porta TCP 139 supérflua e evita reloads/escritas em Flash sem alteração.

---

### `ksmbd_status_json()` (`root/usr/lib/ark/modules/storage_wol.sh:L194-L321`) — Nota: B
- **O que faz e papel arquitetural:** Agrega estado de instalação/execução/keepalive do KSMBD, parâmetros globais, zonas de rede habilitadas, partições USB/NVMe/MMC externas montadas ou disponíveis e lista de contas SMB em JSON para a UI.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`installed`, `running`, `bool`, `json_escape`). Classificada como read-only (`*-status` em `ark_is_readonly_action`, sem `ark_mutation.lock`). Exit code `0`.
- **Chamadores reais e ordem:**
  - `storage_wol.sh:L442` (`ksmbd-status`), `L495`, `L525`, `L561`, `L621`, `L630`, `L650`, `L664`, `L767`, `L788`.
  - `src/modules/storage_wol.js:L115,L293` (`['ksmbd-status']`).
- **Auditoria de engenharia:**
  - **Mutação em endpoint read-only (`L5B-P1-207`):** `L195` chama `ksmbd_ensure_config`, criando diretórios e `/etc/config/ksmbd` na Flash durante consulta somente-leitura (sem lock) e mesmo sem `ksmbd-server` instalado.
  - **Bug de quebra de linha do BusyBox `df` (`L5B-P1-208`):** `L251` e `L289` usam `df -h "$mp" | awk 'NR==2 {print $2 "|" $3 "|" $4 "|" $5}'`. No BusyBox `df`, nomes de dispositivo com >= 20 caracteres (ex.: `/dev/mmcblk0p1`, `/dev/nvme0n1p1` ou `/dev/mapper/*`) quebram a linha 2 (colocando só o device na linha 2 e os números na linha 3!), retornando campos vazios/deslocados no JSON! O padrão POSIX `df -Ph` garante 1 linha por entrada.
  - **Fallback fail-open (`L5B-P1-207`):** `L211` faz `guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok || printf '1')"` em vez de `'0'`.
  - **Word splitting / performance:** `L306` usa `for u in $(cut -d: -f1 "$db")`; `L238-L240` chama `awk` 3 vezes por partição (pode ser 1 chamada).
- **Confronto com upstream:** POSIX `df -P` (e BusyBox `df -Ph`) força saída em linha única independentemente do comprimento do campo `Filesystem`.
- **Sugestão:** Remover `ksmbd_ensure_config` de `L195`, alterar fallback de `L211` para `'0'` e trocar `df -h` por `df -Ph` em `L251` e `L289`:
  ```sh
  # Antes (L195, L211, L251):
  ksmbd_ensure_config
  ...
  guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '1')"
  ...
  df_line="$(df -h "$mp" 2>/dev/null | awk 'NR==2 {print $2 "|" $3 "|" $4 "|" $5}' || true)"
  # Depois:
  # (sem escrita em Flash na leitura)
  guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '0')"
  ...
  df_line="$(df -Ph "$mp" 2>/dev/null | awk 'NR==2 {print $2 "|" $3 "|" $4 "|" $5}' || true)"
  ```
  Impacto: torna `ksmbd-status` realmente read-only e corrige telemetria de uso em discos NVMe/MMC.

---

### `wol_status_json()` (`root/usr/lib/ark/modules/storage_wol.sh:L326-L424`) — Nota: B
- **O que faz e papel arquitetural:** Mescla favoritos configurados em `/etc/config/equipe_devices`, leases DHCP (`/tmp/dhcp.leases`) e tabela ARP (`/proc/net/arp`) em um único `awk`, emitindo JSON de alvos Wake-on-LAN com status online/favorito/interface.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`installed`, `json_escape`). Classificada como read-only (`*-status`, sem lock). Exit code `0`.
- **Chamadores reais e ordem:**
  - `storage_wol.sh:L797` (`wol-status`), `L857` (`wol-target-save`), `L868` (`wol-target-delete`).
  - `src/modules/storage_wol.js:L911,L997` (`['wol-status']`).
- **Auditoria de engenharia:**
  - **Bug em `awk` (`L5B-P1-209`):** Em `L395-L396`, dentro do bloco `BEGIN`, `while ((getline < arp) > 0) { if (NR == 1) continue ... }` é código morto — segundo POSIX `awk`, `getline < file` **não incrementa `NR`** (`NR` fica `0` durante todo `BEGIN`)! O cabeçalho de `/proc/net/arp` só é descartado por acaso porque `$4` (`HW`) não casa a regex MAC de `L398`.
  - **Escape JSON incompleto (`L5B-P1-209`):** `L413-L418` escapa apenas `\` e `"` em `n` (faltam `\t`, `\r`, caracteres de controle), e **não escapa `ip_v` nem `if_v`** (ambos vindos de `/etc/config/equipe_devices`, permitindo quebra do JSON caso um valor contenha `"` ou `\`).
  - **Cálculo de broadcast assumindo `/24` (`L5B-P1-209`):** `L333` gera `broadcast_ip` substituindo o 4º octeto por `.255` (`NF==4 {printf "%s.%s.%s.255", $1, $2, $3}`), o que está errado em LANs com máscara diferente de `/24` (`/23`, `/22`, `/25`, `/16`).
  - **Parser UCI manual frágil (`L5B-P1-209`):** `L353-L375` remove aspas com `sub` simples (quebra se `option name` contiver apóstrofos escapados pelo UCI `'foo'\''bar'`), e se existirem duas seções para o mesmo MAC (`dev_<suf>` legada com `wol_favorite '1'` e `device_<MAC>` com `wol_favorite '0'`), `L373` só seta `is_fav[mac]=1` e nunca limpa quando `fav=="0"`.
- **Confronto com upstream:** POSIX.1-2008 `awk` (`getline < expression` não altera `NR`/`FNR`). No OpenWrt, `ipcalc.sh <ip> <netmask>` calcula `BROADCAST=` exato para qualquer máscara CIDR.
- **Sugestão:** Usar contador local `arp_ln++` no loop ARP, escapar todos os campos string no `awk`, tratar `fav == "0"` explicitamente e calcular `broadcast_ip` via `ipcalc.sh`:
  ```sh
  # Antes (L333, L395-L396, L413-L418):
  broadcast_ip="$(printf '%s' "$lan_ip" | awk -F. 'NF==4 {printf "%s.%s.%s.255", $1, $2, $3}')"
  ...
  while ((getline < arp) > 0) {
      if (NR == 1) continue
  ...
  gsub(/\\/, "\\\\", n); gsub(/"/, "\\\"", n)
  printf "{\"mac\":\"%s\",\"ip\":\"%s\",\"name\":\"%s\",\"online\":%s,\"favorite\":%s,\"iface\":\"%s\"}", m, ip_v, n, on_v, fv_v, if_v
  # Depois:
  lan_mask="$(uci -q get network.lan.netmask 2>/dev/null || printf '255.255.255.0')"
  broadcast_ip="$(ipcalc.sh "$lan_ip" "$lan_mask" 2>/dev/null | sed -n 's/^BROADCAST=//p')"
  [ -n "$broadcast_ip" ] || broadcast_ip="192.168.1.255"
  ...
  arp_ln = 0
  while ((getline < arp) > 0) {
      if (++arp_ln == 1) continue
  ...
  # função jesc(s) escapando \, ", \t, \r e removendo controle aplicada a n, ip_v e if_v
  ```
  Impacto: JSON sempre válido, broadcast exato em qualquer sub-rede e sem lógica morta em `awk`.

---

### `handle_storage_wol()` (`root/usr/lib/ark/modules/storage_wol.sh:L429-L875`) — Nota: D
- **O que faz e papel arquitetural:** Dispatcher unificado para os 11 subcomandos `ksmbd-*` (`ksmbd-toggle`, `ksmbd-status`, `ksmbd-control`, `ksmbd-config-save`, `ksmbd-interface-access`, `ksmbd-user-action`, `ksmbd-disk-action`) e `wol-*` (`wol-status`, `wol-wake`, `wol-target-save`, `wol-target-delete`).
- **Contrato / forma correta de chamar:** `handle_storage_wol <cmd> [args...]`. Requer `common.sh` + `validation.sh` pré-carregados e `ark_mutation.lock` para comandos mutantes (garantido por `equipe-dashboard-control`; `ksmbd-status`, `ksmbd-control status`, `wol-status` são read-only). Exit codes: `0` ok, `1` comando desconhecido, `2` validação/segurança, `3` erro de runtime/dependência.
- **Chamadores reais e ordem:**
  - `root/usr/sbin/equipe-dashboard-control:L332` (`ksmbd-*|wol-*`).
  - `root/usr/lib/ark/modules/ezsetup.sh:L394` (`handle_storage_wol ksmbd-toggle "$desired"`).
  - `src/modules/storage_wol.js`: `L72,L349,L363,L377,L392,L420` (`ksmbd-control`), `L115,L293` (`ksmbd-status`), `L198,L214,L459,L474,L490,L511,L544` (`ksmbd-disk-action`), `L582,L597` (`ksmbd-interface-access`), `L662,L677,L737` (`ksmbd-user-action`), `L765` (`ksmbd-config-save`), `L911,L997` (`wol-status`), `L974` (`wol-wake`), `L1079,L1142` (`wol-target-save`/`wol-target-delete`).
  - `src/modules/devices.js:L1956` (`['wol-target-save', device.mac, name, ip, 'br-lan']`).
  - Conferência de argumentos UI -> backend: todos os 11 subcomandos recebem os argumentos na ordem esperada (incluindo o token de 5º argumento em `format` em `src/modules/storage_wol.js:L212-L214`).
- **Auditoria de engenharia:**
  - **P0 — Senha SMB em `argv` + deleção por curinga BRE em `ksmbdpwd.db` (`L568,L581,L587,L602`, `L5B-P0-206`):**
    1. `L581`: `ksmbd.adduser -a "$uname" -p "$upass" >/dev/null 2>&1 || ksmbd.adduser -u "$uname" -p "$upass" >/dev/null 2>&1 || true` expõe a senha em texto claro na linha de comando (`/proc/<pid>/cmdline`, `ps`) e mascara qualquer falha com `|| true`! O código upstream `cifsd-team/ksmbd-tools` (`adduser/user_admin.c:L27-L58`) suporta explicitamente leitura de senha via pipe `stdin` para evitar expor senhas em `argv`.
    2. `L568` permite `.` em `$uname` (`^[a-zA-Z0-9_.-]{1,32}$`), mas `L587` e `L602` filtram `$db` com `grep -v "^${uname}:"` (expressão regular BRE, onde `.` casa qualquer caractere!). Criar ou remover usuário `a.b` apaga `axb`; remover `....` apaga todas as contas de 4 caracteres em `/etc/ksmbd/ksmbdpwd.db`! E em `delete` (`L596-L605`), além de rodar esse `grep -v` regex sobre o DB real após `ksmbd.adduser -d`, faz `mv` não-atômico cross-FS (`/tmp` -> `/etc/ksmbd`, `L5B-P1-211`), deixa a entrada órfã em `ark_users_meta` e **não bloqueia remover o último usuário enquanto SMB na WAN está habilitado** (contornando a guarda `L535-L544`, `L5B-P1-207`)!
  - **P0 — `fsck` sobre partição montada RW + `fsck.exfat -r` interativo (`L704-L734`, `L5B-P0-207`):**
    1. `L704` executa `umount "$dev" 2>/dev/null || true` **sem parar `ksmbd` e ignorando falha de `umount`**! Se houver qualquer arquivo aberto via SMB, `umount` falha e `L709/L716/L723` rodam `e2fsck -p`/`fsck.exfat`/`fsck.fat -a` em filesystem montado RW (risco severo de corrupção!).
    2. `L716` chama `fsck.exfat -r "$dev"` — segundo `exfatprogs` (`manpages/fsck.exfat.8`), `-r` é reparo **interativo** (aguarda confirmação no stdin). Em RPC sem TTY, trava ou aborta no EOF sem reparar; deve usar `-p`!
  - **P0 — `dd` de 32 MB na Flash interna em `benchmark` (`L666-L692`, `L5B-P0-208`):**
    1. `L667-L677`: se `$dev` não estiver montado em `/proc/mounts`, `mp` permanece `"${ARK_ROOT}/mnt/$bname"`. Se o diretório vazio existir na Flash (`/mnt/sda1`), `[ -d "$mp" ]` passa e `L681` grava **32 MB com `conv=fsync` direto no `/overlay`**, enchendo a Flash!
    2. `L681,L686` usam `|| true`, retornando `"status":"ok"` com `32 MB/s` mesmo se o disco for read-only ou cheio; além disso `L686` lê do page cache da RAM (sem `iflag=direct` / `drop_caches`).
  - **P0 — Destruição de seção legada em `wol-target-save` + violação de `[AL-ARK-021]` em `ksmbd-control disable` (`L849,L466-L475`, `L5B-P0-209`):**
    1. `L849`: `uci -q delete "equipe_devices.dev_${suf}"` deleta a seção inteira `dev_${suf}` (apagando quaisquer outras configurações do dispositivo), ao contrário de `wol-target-delete` (`L865`) que apaga apenas `.wol_favorite`.
    2. `L466-L475` (`ksmbd-control disable`): não grava `equipe_dashboard.ksmbd.user_disabled=1`, em assimetria com `start` (`L449` `ark_clear_feature_user_disabled ksmbd`) e violando `[AL-ARK-021]`.
  - **P1 — Flash wear em `keepalive_on`, falhas de estado em `umount`/`format` e erro silenciado em `wol-wake` (`L476-L488,L652-L664,L770-L788,L799-L827`, `L5B-P1-210`):**
    1. `L480`: cron `* * * * *` faz `touch "$d/.ark_keepalive"` a cada 1 minuto em todo `/mnt/*` — em pendrives/SD/SSDs causa 525.600 escritas/ano de desgaste de Flash; `sed -i` edita `/etc/crontabs/root` sem escrita atômica.
    2. `L655-L659` (`umount`): religa `/etc/init.d/ksmbd start` mesmo quando o serviço estava parado antes do `umount`.
    3. `L771-L782` (`format`): para o `ksmbd` em `L771`, mas em caso de erro de `mkfs.*` (`return 3`) nunca reinicia o `ksmbd`.
    4. `L810-L820` (`wol-wake`): passa `-D` (nível de debug segundo `etherwake(8)`) com saída descartada em `/dev/null`, seguido de `-b`, e ambos têm `|| true` — sempre retorna `{"status":"ok"}` mesmo se a interface inexistir ou `etherwake` falhar!
  - **POSIX:** `L529` usa `local allow="$(ez_bool "${2:-0}")"` (SC2155).
- **Confronto com upstream:**
  - `cifsd-team/ksmbd-tools` (`master`, `adduser/user_admin.c:L27-L58` e `adduser/adduser.c:L27-L67`): `ksmbd.adduser` sem `-a/-u/-d` adiciona ou atualiza automaticamente e lê senha via stdin pipe (`is_tty = !tcgetattr(STDIN_FILENO, &term)`).
  - `exfatprogs` (`master`, `manpages/fsck.exfat.8`): `-r` = reparo interativo; `-p` = reparo automático seguro sem interação.
  - Debian `bookworm` `etherwake(8)` (`https://manpages.debian.org/bookworm/etherwake/etherwake.8.en.html`) e OpenWrt `openwrt/packages` (`openwrt-24.10`, `net/etherwake/files/etherwake.init`): `-D` apenas aumenta o nível de debug; `-b` envia ao endereço broadcast; `-i` seleciona a interface.
  - OpenWrt `openwrt/packages` (`openwrt-24.10`, `net/ksmbd-tools/files/ksmbd.init:L57,L186`): `smbv1_legacy` não existe (`allow_legacy_protocols`) e mudanças em `[global]` exigem `restart` completo (não `reload`).
- **Sugestão:** Corrigir os 4 P0s prioritários:
  ```sh
  # 1) ksmbd-user-action (L581, L587, L602): senha via stdin, filtro literal via awk e atomicidade mesmo-FS
  # Antes:
  ksmbd.adduser -a "$uname" -p "$upass" >/dev/null 2>&1 || ksmbd.adduser -u "$uname" -p "$upass" >/dev/null 2>&1 || true
  ...
  grep -v "^${uname}:" "$db" > "$tmp_db" 2>/dev/null || true
  # Depois:
  printf '%s\n%s\n' "$upass" "$upass" | ksmbd.adduser "$uname" >/dev/null 2>&1 || {
      echo "Falha ao salvar credenciais SMB para $uname" >&2; return 3
  }
  ...
  awk -F: -v u="$uname" '$1 != u' "$db" > "${ARK_ROOT}/etc/ksmbd/.ksmbdpwd.$$" && \
      mv -f "${ARK_ROOT}/etc/ksmbd/.ksmbdpwd.$$" "$db"

  # 2) checkfs (L703-L716): parar ksmbd, exigir umount bem-sucedido, e usar fsck.exfat -p
  # Antes:
  sync; umount "$dev" 2>/dev/null || true
  ...
  out="$(fsck.exfat -r "$dev" 2>&1 || true)"
  # Depois:
  local was_running=0; running ksmbd && was_running=1
  [ "$was_running" = 1 ] && [ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd stop >/dev/null 2>&1 || true
  sync
  if awk -v d="$dev" '$1 == d {found=1} END{exit !found}' /proc/mounts 2>/dev/null; then
      umount "$dev" 2>/dev/null || {
          [ "$was_running" = 1 ] && /etc/init.d/ksmbd start >/dev/null 2>&1 || true
          echo "Falha ao desmontar $dev com seguranca; checkfs abortado para evitar corrupcao." >&2
          return 3
      }
  fi
  ...
  out="$(fsck.exfat -p "$dev" 2>&1 || true)"

  # 3) benchmark (L667-L682): exigir montagem real em /proc/mounts e validar sucesso do dd
  # Antes:
  local mp="${ARK_ROOT}/mnt/$bname" ... [ -d "$mp" ] || ...
  dd if=/dev/zero of="$tf" bs=1M count=32 conv=fsync >/dev/null 2>&1 || true
  # Depois:
  local mp=""
  mp="$(awk -v d="$dev" '$1 == d {print $2; exit}' /proc/mounts 2>/dev/null || true)"
  [ -n "$mp" ] && [ -d "$mp" ] || { echo "Unidade $dev nao esta montada para benchmark" >&2; return 3; }
  dd if=/dev/zero of="$tf" bs=1M count=32 conv=fsync >/dev/null 2>&1 || { rm -f "$tf"; echo "Falha de escrita no benchmark em $dev" >&2; return 3; }

  # 4) wol-wake (L810-L820): remover -D inútil, exigir interface existente e checar exit code
  # Antes:
  etherwake -D -i "$iface" "$mac" >/dev/null 2>&1 || true
  etherwake -b -i "$iface" "$mac" >/dev/null 2>&1 || true
  # Depois:
  [ -d "/sys/class/net/$iface" ] || { echo "Interface inexistente: $iface" >&2; return 2; }
  "$ew_bin" -b -i "$iface" "$mac" >/dev/null 2>&1 || "$ew_bin" -i "$iface" "$mac" >/dev/null 2>&1 || {
      echo "Falha ao disparar Magic Packet via $iface" >&2; return 3
  }
  ```
  Impacto: fecha vazamento de senha SMB em `/proc`, impede deleção de contas alheias, elimina corrupção de filesystem e escrita de 32 MB na Flash interna, e restaura integridade de estado/erros em WoL e KSMBD.

---

## 3. `root/usr/lib/ark/modules/speedify.sh`

- **Funções encontradas: 54 | Funções auditadas: 54/54**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/speedify.sh` (retorno: 54; inclui 2 funções one-liner em `L745` e `L893`; zero funções aninhadas ou `function`; entrypoint CLI direto em `L1124-L1126`).
- **Observação global (`L5B-P2-206`):** Todo o módulo `speedify.sh` ignora `${ARK_ROOT}`, operando diretamente em `/etc`, `/tmp`, `/overlay`, `/lib`, `/proc/meminfo` e `/usr/share/speedify`.

---

### `speedify_detected_install_mode()` (`root/usr/lib/ark/modules/speedify.sh:L13-L28`) — Nota: A
- **O que faz e papel arquitetural:** Infere o modo de instalação efetivo do Speedify (`ram`, `external`, `internal`, ou fallback salvo/auto) inspecionando binários presentes no sistema e a UCI `equipe_dashboard.speedify`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`installed`). Imprime `ram|external|internal|auto` em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L529` (`speedify_status_json`), `root/usr/lib/ark/modules/ezsetup.sh:L1258` (`feature_json speedify`).
- **Auditoria de engenharia:** POSIX limpo (`local saved_m`, quoting adequado). Em `L17`, executa `uci -q get equipe_dashboard.speedify.external_target` duas vezes seguidas na mesma linha (poderia guardar em variável `local ext`); ignora `${ARK_ROOT}` (`L5B-P2-206`).
- **Confronto com upstream:** `/usr/share/speedify/speedify` corresponde ao layout oficial dos pacotes Speedify OpenWrt (`support.speedify.com/article/922-manually-installing-on-openwrt`).
- **Sugestão:** Cachear `external_target` em `local ext`:
  ```sh
  # Antes (L17):
  elif [ -n "$(uci -q get equipe_dashboard.speedify.external_target)" ] && [ -x "$(uci -q get equipe_dashboard.speedify.external_target)/ark-router/speedify-root/usr/share/speedify/speedify" ]; then
  # Depois:
  local ext; ext="$(uci -q get equipe_dashboard.speedify.external_target 2>/dev/null || true)"
  ...
  elif [ -n "$ext" ] && [ -x "$ext/ark-router/speedify-root/usr/share/speedify/speedify" ]; then
  ```
  Impacto: evita 1 fork redundante de `uci`.

---

### `speedify_ipk_name()` (`root/usr/lib/ark/modules/speedify.sh:L30-L46`) — Nota: B
- **O que faz e papel arquitetural:** Determina o nome do pacote `.ipk` oficial do Speedify para a arquitetura do roteador via `opkg info kernel` com fallback em `uname -m`.
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime `speedify_<arch>.ipk` em `stdout`; retorna `0` se suportado ou `1` caso contrário.
- **Chamadores reais e ordem:** `speedify.sh:L82` (`install_speedify_official` no fallback `opkg`).
- **Auditoria de engenharia:** POSIX limpo (`local arch`). Porém: (a) `L35` aceita apenas 4 arquiteturas (`aarch64_cortex-a53|aarch64_cortex-a72|aarch64_generic|x86_64`), omitindo `aarch64_cortex-a53_neon-vfpv4`, `aarch64_cortex-a76`, `glibc_x86_64` e as variantes `arm_cortex-*` que o próprio instalador oficial publica; (b) em `L33`, `opkg info kernel | grep Architecture:` faz `opkg` ler o índice inteiro para descobrir a arquitetura quando `opkg print-architecture` ou `/etc/openwrt_release` é instantâneo.
- **Confronto com upstream:** O script oficial `https://get.speedify.com` (`supported_ipks`, linhas 243–258) publica `.ipk` e `.apk` para `aarch64_cortex-a53`, `aarch64_cortex-a53_neon-vfpv4`, `aarch64_cortex-a72`, `aarch64_cortex-a76`, `aarch64_generic`, `arm_cortex-a15_neon-vfpv4`, `arm_cortex-a7`, `arm_cortex-a7_neon-vfpv4`, `arm_cortex-a9`, `arm_cortex-a9_vfpv3-d16`, `glibc_x86_64`, `x86_64`.
- **Sugestão:** Ampliar a whitelist em `L35` para incluir `aarch64_cortex-a53_neon-vfpv4|aarch64_cortex-a76` (compatível com `speedify_supported`) e reutilizar a mesma detecção de arquitetura (incluindo `/etc/apk/arch` no OpenWrt 25.12) em `speedify_package_url()`:
  ```sh
  # Antes (L35):
  aarch64_cortex-a53|aarch64_cortex-a72|aarch64_generic|x86_64)
  # Depois:
  aarch64_cortex-a53|aarch64_cortex-a53_neon-vfpv4|aarch64_cortex-a72|aarch64_cortex-a76|aarch64_generic|x86_64)
  ```
  Impacto: evita baixar binário errado ou falhar em SoCs ARMv8 Cortex-A76 / A53-neon.

---

### `speedify_extract_package()` (`root/usr/lib/ark/modules/speedify.sh:L48-L65`) — Nota: D
- **O que faz e papel arquitetural:** Extrai um pacote Speedify (`.apk` via `apk extract` ou `.ipk` via `tar -xzf` + `data.tar.gz`) para um diretório de destino (RAM ou USB externo).
- **Contrato / forma correta de chamar:** `speedify_extract_package <pkg_path> <dest_dir>`. Exit code `0` sucesso, `1` falha.
- **Chamadores reais e ordem:** `speedify.sh:L297` (`speedify_install_external`), `L328` (`speedify_install_ram`).
- **Auditoria de engenharia:**
  - **P0 — Incompatibilidade total com `.apk` ADB v3 no OpenWrt <= 24.10 (`L5B-P0-210`):** Quando `apk` não existe (OpenWrt 19.07–24.10 com `opkg`), `speedify_package_url()` ainda baixa `.apk`, cujo formato verificado em `downloads.speedify.com` é **ADBd** (binário `apk-tools` v3, bytes `41 44 42 64`). `L55` testa `tar -tzf "$pkg"`, que **sempre falha** sobre arquivos ADB!
  - **P0 — Extração sem verificação de assinatura/integridade (`L5B-P0-211`):** `L53` executa `apk --allow-untrusted extract` e `L56-L58` extrai `tar` sem validar assinatura/SHA256; além disso `L58` tem `|| true` ao extrair `data.tar.gz`, mascarando corrupção/disco cheio na extração de `.ipk`!
  - **POSIX / segurança:** Grava log em caminho fixo `/tmp/ark-speedify-extract.log`.
- **Confronto com upstream:**
  - `apk-tools` v3 (`https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-extract.8.scd`): `apk extract --destination <PATH> <files>` existe e aceita opção global `--allow-untrusted`, confirmando o uso em OpenWrt 25.12+.
  - Magic bytes verificados em `https://downloads.speedify.com/speedify_aarch64_cortex-a53.apk` (`41 44 42 64` = `ADBd`) vs `.ipk` (`1f 8b 08 00` = gzip `tar.gz`).
- **Sugestão:** Sincronizar formato baixado em `speedify_package_url()` (`.apk` quando `apk` presente, `.ipk` quando `opkg`), remover `|| true` em `L58` e não extrair binários não confiáveis obtidos via TLS degradado:
  ```sh
  # Antes (L57-L60):
  if [ -f "$dest/data.tar.gz" ]; then
      tar -xzf "$dest/data.tar.gz" -C "$dest" >>/tmp/ark-speedify-extract.log 2>&1 || true
      rm -f "$dest/data.tar.gz" "$dest/control.tar.gz" "$dest/debian-binary" 2>/dev/null || true
  fi
  # Depois:
  if [ -f "$dest/data.tar.gz" ]; then
      tar -xzf "$dest/data.tar.gz" -C "$dest" >>/tmp/ark-speedify-extract.log 2>&1 || { cat /tmp/ark-speedify-extract.log >&2; return 1; }
      rm -f "$dest/data.tar.gz" "$dest/control.tar.gz" "$dest/debian-binary" 2>/dev/null || true
  fi
  ```
  Impacto: restaura instalação `external`/`ram` no OpenWrt 19.07–24.10 e evita extração parcial silenciosa.

---

### `install_speedify_official()` (`root/usr/lib/ark/modules/speedify.sh:L67-L105`) — Nota: D
- **O que faz e papel arquitetural:** Instala o Speedify na Flash interna (`/overlay`) baixando e executando `https://get.speedify.com` com `--no-ui`, com fallback para download direto do `.ipk` via `opkg install`, grava metadados UCI e reinicia `rpcd`/`uhttpd` em background.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`, `common.sh` (`ark_wget_tls`), `wget`, >= 22 MB livres em `/overlay` e arquitetura `aarch64`/`x86_64`. Exit codes: `0` sucesso, `1` falha de instalação, `3` pré-requisito ausente.
- **Chamadores reais e ordem:** `speedify.sh:L348` (`speedify_install_auto_safe`), `L1078` (`handle_speedify speedify-install-mode internal` em subshell background sem lock!).
- **Auditoria de engenharia:**
  - **P0 — Execução remota como `root` com downgrade silencioso de TLS (`L5B-P0-211`):** `L77-L78` usa `ark_wget_tls -q https://get.speedify.com -O "$tmp"` e executa `sh "$tmp" --no-ui` como `root`! Como `ark_wget_tls` (`common.sh:L3742-L3748`) cai silenciosamente para `wget --no-check-certificate` quando o relógio do roteador ou `ca-bundle` não está validado, um atacante na rede pode injetar shell arbitrário como `root` (e o mesmo vale no fallback `.ipk` em `L86`)! O repositório já dispõe de `ark_http_download_strict()` (`common.sh:L3767-L3788`) criado exatamente para proibir downgrade TLS em binários/scripts executáveis!
  - **Fallback incompleto para OpenWrt 25.12 (`apk`):** `L83` só tenta fallback de pacote direto quando `command -v opkg` existe; em OpenWrt 25.12 (`apk`), se `get.speedify.com` falhar, não tenta `.apk`.
  - **Limpeza / timeout:** `L77,L86` chamam `wget` sem `-T` (timeout); `L78` não remove `$tmp` após execução; `L74` usa caminho previsível em `/tmp`.
  - **Reload de serviços:** `L99-L103` reinicia `rpcd` e `uhttpd` após `sleep 2` (bom para não derrubar resposta RPC síncrona, embora esta função rode em background via `speedify-install*`).
- **Confronto com upstream:** O script `https://get.speedify.com` (`L198,L317,L345`) de fato suporta `--no-ui` tanto em `opkg` quanto em `apk`, e o fallback `https://downloads.speedify.com/<pkg>` confere com `https://support.speedify.com/article/922-manually-installing-on-openwrt`.
- **Sugestão:** Substituir `ark_wget_tls` por `ark_http_download_strict`, limpar `$tmp` ao terminar e evitar exigir `wget` quando `uclient-fetch`/`curl` existem:
  ```sh
  # Antes (L70, L77-L79, L86):
  command -v wget >/dev/null 2>&1 || { echo 'wget nao encontrado' >&2; return 3; }
  ...
  if ark_wget_tls -q https://get.speedify.com -O "$tmp" && [ -s "$tmp" ]; then
      sh "$tmp" --no-ui && inst_ok=1
  fi
  ...
  if ark_wget_tls -q "https://downloads.speedify.com/$ipk_file" -O "$ipk_tmp" && [ -s "$ipk_tmp" ]; then
  # Depois:
  if ark_http_download_strict "https://get.speedify.com" "$tmp" 60; then
      sh "$tmp" --no-ui && inst_ok=1
  fi
  rm -f "$tmp"
  ...
  if ark_http_download_strict "https://downloads.speedify.com/$ipk_file" "$ipk_tmp" 90; then
  ```
  Impacto: fecha vetor crítico de RCE via MITM quando relógio/CA não estão prontos e garante timeout de rede.

---

### `speedify_save_config()` (`root/usr/lib/ark/modules/speedify.sh:L107-L121`) — Nota: C
- **O que faz e papel arquitetural:** Faz backup de `/etc/speedify`, `/usr/share/speedify/settings` e `/usr/share/speedify/*.conf` para `/etc/ark-router/speedify/` e marca `equipe_dashboard.speedify.saved_config=1`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Imprime `saved` em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L1087` (`speedify-save-config`), chamado por `src/modules/speedify.js:L29` (`['speedify-save-config']`).
- **Auditoria de engenharia:**
  - **P0 — Exposição de credenciais/tokens com permissões frouxas (`L5B-P0-215`):** `L109` cria `/etc/ark-router/speedify` sem `chmod 700` e `L113-L114` cria tarballs e cópias de `/etc/speedify` e `/usr/share/speedify/settings` (que armazenam tokens de autenticação/sessão Speedify) sem `umask 077` (`0644` legível por qualquer usuário local!).
  - **Incompletude funcional (`L5B-P2-204`):** (a) Nos modos `external` e `ram`, o daemon grava runtime/chaves em `/etc/ark-router/speedify/runtime` e `/etc/ark-router/speedify/keys` (`L269`), não em `/etc/speedify` ou `/usr/share/speedify/settings` — esta função nunca captura nem existe função `restore` em todo o repositório que leia `/etc/ark-router/speedify/*.tar.gz`! (b) `L113-L114` silenciam falhas com `|| true`, imprimindo `saved` mesmo se nada foi copiado ou se o `tar` falhou por falta de espaço na Flash!
- **Confronto com upstream:** No Speedify OpenWrt (`support.speedify.com/article/922-manually-installing-on-openwrt`), o estado/sessão e configuração do daemon ficam no diretório de dados (`-d`) e `/etc/speedify`.
- **Sugestão:** Proteger `/etc/ark-router/speedify` com `umask 077` e `chmod 700`, verificar se algum arquivo foi efetivamente salvo e falhar em caso de erro de `tar`/`cp`:
  ```sh
  # Antes (L109-L115):
  mkdir -p /etc/ark-router/speedify
  for src in /etc/speedify /usr/share/speedify/settings /usr/share/speedify/*.conf; do
      ...
      if [ -d "$src" ]; then tar -czf "/etc/ark-router/speedify/$name.tar.gz" -C "$(dirname "$src")" "$name" 2>/dev/null || true
      else cp "$src" "/etc/ark-router/speedify/$name" 2>/dev/null || true
      fi
  done
  # Depois:
  (
      umask 077
      mkdir -p /etc/ark-router/speedify
      chmod 700 /etc/ark-router/speedify
      for src in /etc/speedify /usr/share/speedify/settings /usr/share/speedify/*.conf; do
          [ -e "$src" ] || continue
          name="$(basename "$src")"
          if [ -d "$src" ]; then
              tar -czf "/etc/ark-router/speedify/$name.tar.gz" -C "$(dirname "$src")" "$name" || exit 1
          else
              cp -p "$src" "/etc/ark-router/speedify/$name" || exit 1
          fi
      done
  ) || { echo 'Falha ao salvar configuracoes do Speedify.' >&2; return 1; }
  ```
  Impacto: protege credenciais Speedify em `0700`/`0600` e elimina falso positivo de backup.

---

### `speedify_loader_path()` (`root/usr/lib/ark/modules/speedify.sh:L123-L140`) — Nota: A
- **O que faz e papel arquitetural:** Localiza o dynamic linker glibc (`ld-linux-aarch64.so.1` ou `ld-linux-x86-64.so.2`) embutido no runtime extraído do Speedify (necessário porque o OpenWrt usa `musl`).
- **Contrato / forma correta de chamar:** `speedify_loader_path <speedify_share_dir>`. Imprime caminho em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L155` (`speedify_write_cli_wrapper`), `L246` (`speedify_start_extracted`).
- **Auditoria de engenharia:** POSIX limpo (`local r`, quoting correto). Ramo `aarch64|*)` cai silenciosamente em `aarch64` caso chamado em outra arquitetura (embora `speedify_supported` restrinja a `aarch64|x86_64` antes).
- **Confronto com upstream:** O pacote Speedify OpenWrt empacota seu próprio glibc loader em `/usr/share/speedify/lib/` para rodar em sistemas musl (`get.speedify.com` / `support.speedify.com`).
- **Sugestão:** Retornar erro `1` no ramo `*)` para falhar explícito em arquiteturas não suportadas:
  ```sh
  # Antes (L133):
  aarch64|*)
  # Depois:
  aarch64) ... ;;
  *) return 1 ;;
  ```
  Impacto: evita gerar wrapper apontando para loader ARM64 em CPU incompatível.

---

### `speedify_library_path()` (`root/usr/lib/ark/modules/speedify.sh:L142-L149`) — Nota: A
- **O que faz e papel arquitetural:** Monta o valor de `--library-path` para o loader glibc do Speedify conforme a arquitetura (`x86_64` ou `aarch64`).
- **Contrato / forma correta de chamar:** `speedify_library_path <speedify_share_dir>`. Imprime `dir/lib:dir/lib/<triple>` em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L156` (`speedify_write_cli_wrapper`), `L247` (`speedify_start_extracted`).
- **Auditoria de engenharia:** POSIX limpo; mesma observação menor do ramo `aarch64|*)` que em `speedify_loader_path()`.
- **Confronto com upstream:** Layout `lib/` + `lib/<arch>-linux-gnu` confere com glibc multiarch empacotada pelo Speedify.
- **Sugestão:** Separar `aarch64)` de `*) return 1 ;;`.
  ```sh
  # Antes (L147):
  aarch64|*) printf '%s/lib:%s/lib/aarch64-linux-gnu' "$r" "$r" ;;
  # Depois:
  aarch64) printf '%s/lib:%s/lib/aarch64-linux-gnu' "$r" "$r" ;;
  *) return 1 ;;
  ```
  Impacto: fail-fast em arquitetura inesperada.

---

### `speedify_write_cli_wrapper()` (`root/usr/lib/ark/modules/speedify.sh:L151-L163`) — Nota: D
- **O que faz e papel arquitetural:** Gera um script wrapper executável (`/etc/ark-router/speedify-cli` ou `/tmp/ark-speedify-cli`) que invoca `speedify_cli` através do loader glibc e `--library-path` do runtime extraído.
- **Contrato / forma correta de chamar:** `speedify_write_cli_wrapper <wrapper_path> <speedify_share_dir>`. Escreve script executável `0755`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L265` (`speedify_start_extracted`).
- **Auditoria de engenharia:**
  - **P0 — Injeção de comandos no script gerado (`L5B-P0-214`):** `L157-L161` usa heredoc não-quoted (`<<EOF`) interpolando `$r`, `$ld` e `$lib_path` dentro de aspas duplas em um shell script que será executado como `root`! Como `$r` deriva de `ARK_SPEEDIFY_EXTERNAL_TARGET` ou da opção UCI `equipe_dashboard.speedify.external_target`, qualquer caminho contendo `"`, `` ` ``, `$()` ou quebra de linha injeta comandos arbitrários executados como `root` em toda invocação do wrapper!
  - **Atomicidade:** Escreve direto em `>"$wrapper"` sem `mv` atômico (pode ser lido parcialmente se `speedify-status` rodar concorrentemente).
- **Confronto com upstream:** Boas práticas POSIX `sh`: caminhos gravados em scripts gerados devem passar por whitelist estrita (`^/[A-Za-z0-9._/-]+$`) e escrita atômica via arquivo temporário no mesmo diretório.
- **Sugestão:** Validar `$r` contra caracteres de shell/traversal e gravar o wrapper atomicamente:
  ```sh
  # Antes (L152-L162):
  local wrapper r ld lib_path
  wrapper="$1"; r="$2"
  ...
  cat >"$wrapper" <<EOF
  #!/bin/sh
  R="$r"
  exec "$ld" --library-path "$lib_path" "\$R/speedify_cli" "\$@"
  EOF
  chmod +x "$wrapper"
  # Depois:
  local wrapper r ld lib_path tmp_w
  wrapper="$1"; r="$2"
  case "$r" in
      /*) ;;
      *) echo "Caminho Speedify invalido: $r" >&2; return 2 ;;
  esac
  case "$r" in
      *..*|*[!A-Za-z0-9_./-]*) echo "Caracteres invalidos em caminho Speedify: $r" >&2; return 2 ;;
  esac
  mkdir -p "$(dirname "$wrapper")"
  ld="$(speedify_loader_path "$r")" || return 1
  lib_path="$(speedify_library_path "$r")" || return 1
  tmp_w="${wrapper}.$$.tmp"
  cat >"$tmp_w" <<EOF
  #!/bin/sh
  R='$r'
  exec '$ld' --library-path '$lib_path' "\$R/speedify_cli" "\$@"
  EOF
  chmod 0755 "$tmp_w" && mv -f "$tmp_w" "$wrapper"
  ```
  Impacto: fecha injeção de código no wrapper e evita execução de arquivo truncado.

---

### `speedify_package_url()` (`root/usr/lib/ark/modules/speedify.sh:L165-L171`) — Nota: D
- **O que faz e papel arquitetural:** Retorna a URL oficial de download do pacote Speedify para instalação extraída (`external` ou `ram`).
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime URL HTTPS em `stdout`; retorna `0` ou `1`.
- **Chamadores reais e ordem:** `speedify.sh:L176` (`speedify_fetch_package`).
- **Auditoria de engenharia:**
  - **P0 — Sempre baixa `.apk` ADB v3 mesmo em OpenWrt <= 24.10 (`opkg`) (`L5B-P0-210`):** Em OpenWrt 19.07–24.10 não existe `apk-tools`, mas `L167-L168` sempre retorna `speedify_*.apk` (arquivo binário `ADBd` incompatível com `tar -tzf`), quebrando 100% dos modos `external` e `ram` em todas as versões OpenWrt com `opkg`!
  - **Sub-arquitetura ignorada:** Mesmo em OpenWrt 25.12 (`apk`), ignora `/etc/apk/arch` (ex.: `aarch64_cortex-a72`, `aarch64_generic`), fixando `cortex-a53`.
- **Confronto com upstream:** `https://get.speedify.com` (`L259-L355`) consulta `/etc/apk/arch` para `.apk` e `opkg` para `.ipk`; magic bytes confirmados via `curl --range 0-31` em `downloads.speedify.com` (`ADBd` para `.apk`, gzip para `.ipk`).
- **Sugestão:** Selecionar `.apk` quando `command -v apk >/dev/null 2>&1` (respeitando `/etc/apk/arch`) e `.ipk` via `speedify_ipk_name` no `opkg`:
  ```sh
  # Antes (L165-L171):
  speedify_package_url() {
      case "$(uname -m 2>/dev/null)" in
          aarch64) printf 'https://downloads.speedify.com/speedify_aarch64_cortex-a53.apk' ;;
          x86_64) printf 'https://downloads.speedify.com/speedify_x86_64.apk' ;;
          *) return 1 ;;
      esac
  }
  # Depois:
  speedify_package_url() {
      local arch ipk
      if command -v apk >/dev/null 2>&1; then
          arch="$(cat /etc/apk/arch 2>/dev/null || true)"
          case "$arch" in
              aarch64_cortex-a53|aarch64_cortex-a53_neon-vfpv4|aarch64_cortex-a72|aarch64_cortex-a76|aarch64_generic|x86_64)
                  printf 'https://downloads.speedify.com/speedify_%s.apk' "$arch"; return 0 ;;
          esac
          case "$(uname -m 2>/dev/null)" in
              aarch64) printf 'https://downloads.speedify.com/speedify_aarch64_cortex-a53.apk' ;;
              x86_64) printf 'https://downloads.speedify.com/speedify_x86_64.apk' ;;
              *) return 1 ;;
          esac
      else
          ipk="$(speedify_ipk_name)" || return 1
          printf 'https://downloads.speedify.com/%s' "$ipk"
      fi
  }
  ```
  Impacto: corrige a quebra total de instalação `external`/`ram` no OpenWrt 19.07–24.10 e respeita a sub-arquitetura real em 25.12.

---

### `speedify_fetch_package()` (`root/usr/lib/ark/modules/speedify.sh:L173-L189`) — Nota: C
- **O que faz e papel arquitetural:** Baixa (ou reutiliza em cache) o pacote Speedify para o caminho destino informado, usando arquivo temporário e `mv`.
- **Contrato / forma correta de chamar:** `speedify_fetch_package <dest_pkg_path>`. Exit codes: `0` ok, `1` falha de download, `3` arquitetura/ferramenta ausente.
- **Chamadores reais e ordem:** `speedify.sh:L294` (`speedify_install_external`), `L325` (`speedify_install_ram`).
- **Auditoria de engenharia:**
  - **P0 — Downgrade silencioso de TLS (`L5B-P0-211`):** `L185` usa `ark_wget_tls` (que aceita `--no-check-certificate` se NTP/CA falhar!) e sem timeout `-T`, em vez de `ark_http_download_strict()`.
  - **Cache sem validação de formato/extensão:** `L178` aceita qualquer arquivo não-vazio já presente em `/tmp/ark-speedify-cache/speedify.apk` (que em `opkg` pode até ser um `.apk` inválido de tentativa anterior, sem validar integridade/assinatura).
  - **Dependência desnecessária de `wget`:** `L182` exige `wget` em vez de usar `ark_http_download_strict` (que suporta `curl`, `wget` e `uclient-fetch`).
- **Confronto com upstream:** `common.sh:L3767-L3788` (`ark_http_download_strict`) é o padrão interno obrigatório do ARK para downloads de pacotes executáveis.
- **Sugestão:** Trocar `ark_wget_tls` por `ark_http_download_strict "$url" "$tmp" 120`:
  ```sh
  # Antes (L182-L187):
  command -v wget >/dev/null 2>&1 || { echo 'wget nao encontrado' >&2; return 3; }
  tmp="$pkg.download.$$"
  rm -f "$tmp"
  ark_wget_tls -q "$url" -O "$tmp" || { rm -f "$tmp"; ...; return 1; }
  [ -s "$tmp" ] || { rm -f "$tmp"; ...; return 1; }
  mv "$tmp" "$pkg"
  # Depois:
  tmp="$pkg.download.$$"
  ark_http_download_strict "$url" "$tmp" 120 || { rm -f "$tmp"; echo 'Falha ao baixar pacote Speedify (verifique Internet, NTP e certificados CA).' >&2; return 1; }
  mv -f "$tmp" "$pkg"
  ```
  Impacto: impede download inseguro MITM, adiciona timeout e suporta `uclient-fetch`/`curl`.

---

### `speedify_ensure_tun()` (`root/usr/lib/ark/modules/speedify.sh:L191-L209`) — Nota: A
- **O que faz e papel arquitetural:** Garante a disponibilidade de `/dev/net/tun` carregando `modprobe tun` ou instalando `kmod-tun` via `apk` ou `opkg`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`ark_run_limited`) e privilégio `root`. Exit codes: `0` `/dev/net/tun` disponível, `3` falha.
- **Chamadores reais e ordem:** `speedify.sh:L250` (`speedify_start_extracted`).
- **Auditoria de engenharia:** POSIX limpo, trata corretamente `apk` (OpenWrt 25.12+) e `opkg` (19.07–24.10). Ponto menor: `L200-L201` (`opkg update`/`opkg install`) não usa `ark_run_limited` (diferente do ramo `apk` em `L197-L198`), podendo travar indefinidamente se o feed estiver sem resposta; e `L197-L201` escreve em `/tmp/ark-speedify-kmod-tun.log` fixo.
- **Confronto com upstream:** No OpenWrt (`24.10` e `25.12`), `kmod-tun` fornece o módulo `tun` e cria `/dev/net/tun`.
- **Sugestão:** Envolver também `opkg update`/`opkg install` com `ark_run_limited`:
  ```sh
  # Antes (L200-L201):
  opkg update >/tmp/ark-speedify-kmod-tun.log 2>&1 || true
  opkg install kmod-tun >>/tmp/ark-speedify-kmod-tun.log 2>&1 || { ...; return 3; }
  # Depois:
  ark_run_limited 90 opkg update >/tmp/ark-speedify-kmod-tun.log 2>&1 || true
  ark_run_limited 120 opkg install kmod-tun >>/tmp/ark-speedify-kmod-tun.log 2>&1 || { ...; return 3; }
  ```
  Impacto: evita hang indefinido no `opkg` durante inicialização do Speedify.

---

### `speedify_tunnel_device()` (`root/usr/lib/ark/modules/speedify.sh:L211-L215`) — Nota: S
- **O que faz e papel arquitetural:** Descobre o nome da interface TUN ativa do Speedify (`connectify[0-9]*`, tipicamente `connectify0`) via `ip -o link show`, com fallback para `connectify0`.
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime nome da interface em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L238,L363,L393,L573,L583` (note que `L541` em `speedify_status_json` esqueceu de chamá-la e hardcodou `connectify0`).
- **Auditoria de engenharia:** POSIX limpo (`local dev`, quoting correto, remove sufixo `@ifN` com `cut -d@ -f1`, sem efeitos colaterais).
- **Confronto com upstream:** O daemon Speedify Linux/OpenWrt cria a interface TUN `connectify0` (`support.speedify.com`).

---

### `speedify_firewall_zone_section()` (`root/usr/lib/ark/modules/speedify.sh:L217-L221`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o identificador de seção UCI (ex.: `@zone[2]` ou nomeada) da zona de firewall cujo `.name` é `'speedify'`.
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime o nome da seção em `stdout` (vazio se ausente). Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L417` (`speedify_prepare_runtime_network`).
- **Auditoria de engenharia:** POSIX limpo; funciona tanto para zonas anônimas quanto nomeadas.
- **Confronto com upstream:** Formato `firewall.<sec>.name='speedify'` compatível com UCI `fw3` e `fw4`.

---

### `speedify_firewall_forwarding_exists()` (`root/usr/lib/ark/modules/speedify.sh:L223-L231`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se já existe uma regra `config forwarding` no `/etc/config/firewall` com `src=$1` e `dest=$2`.
- **Contrato / forma correta de chamar:** `speedify_firewall_forwarding_exists <src_zone> <dest_zone>`. Exit code `0` se existir, `1` se não existir.
- **Chamadores reais e ordem:** `speedify.sh:L425,L430` (`speedify_prepare_runtime_network`).
- **Auditoria de engenharia:** POSIX limpo, exceto `local src dest v` em `L224` onde `v` nunca é usada no shell (é variável interna do `awk`, SC2034 — `L5B-P2-204`). Além disso, `L227-L228` casa qualquer seção de `firewall` com `.src=` e `.dest=` (o que inclui `config rule` com `src` e `dest` ou `config redirect`, não apenas `config forwarding`! Se existir uma `rule` com `src=lan` e `dest=speedify`, retorna falso positivo `0`!).
- **Confronto com upstream:** No `/etc/config/firewall` (`openwrt/firewall4`), tanto `config forwarding` quanto `config rule` e `config redirect` possuem opções `src` e `dest`.
- **Sugestão:** Filtrar apenas seções cujo tipo seja `=forwarding` e remover `v` de `local`:
  ```sh
  # Antes (L224-L230):
  local src dest v
  ...
  uci -q show firewall 2>/dev/null | awk -F= -v src="$src" -v dest="$dest" '
      /\.src=/ { ... }
      /\.dest=/ { ... }
      END { for (s in a) if (b[s]) { found=1; break } exit found ? 0 : 1 }
  '
  # Depois:
  local src dest
  src="$1"; dest="$2"
  uci -q show firewall 2>/dev/null | awk -F= -v src="$src" -v dest="$dest" '
      /=forwarding$/ { s=$1; sub(/^firewall\./, "", s); is_fwd[s]=1 }
      /\.src=/ { s=$1; sub(/^firewall\./, "", s); sub(/\.src$/, "", s); val=$2; gsub(/\047/, "", val); if (val==src) a[s]=1 }
      /\.dest=/ { s=$1; sub(/^firewall\./, "", s); sub(/\.dest$/, "", s); val=$2; gsub(/\047/, "", val); if (val==dest) b[s]=1 }
      END { for (s in is_fwd) if (a[s] && b[s]) { found=1; break } exit found ? 0 : 1 }
  '
  ```
  Impacto: evita falso positivo de `config rule`/`redirect` impedindo criação do forwarding necessário.

---

### `speedify_clean_zone_devices()` (`root/usr/lib/ark/modules/speedify.sh:L233-L240`) — Nota: B
- **O que faz e papel arquitetural:** Remove o dispositivo de túnel (`connectify0`) da lista `device` de qualquer zona de firewall que não seja `speedify`.
- **Contrato / forma correta de chamar:** Sem argumentos (altera delta UCI sem commitar). Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L419` (`speedify_prepare_runtime_network`).
- **Auditoria de engenharia:**
  - **Bug de cobertura (`L5B-P1-215`):** `L236` usa `sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name=.*/\1/p"`, capturando **apenas zonas anônimas `@zone[N]`** e ignorando zonas nomeadas (ex.: `config zone 'wan'`).
  - **Performance:** `L238` invoca `$(speedify_tunnel_device)` (fork + `ip` + `awk` + `cut`) dentro do loop para cada zona, em vez de calcular uma vez antes do loop.
- **Confronto com upstream:** OpenWrt UCI permite seções `config zone` tanto anônimas (`@zone[N]`) quanto nomeadas (`config zone 'wan'`).
- **Sugestão:** Iterar sobre todas as seções `=zone$` e cachear `tdev`:
  ```sh
  # Antes (L234-L239):
  local sec name
  for sec in $(uci -q show firewall 2>/dev/null | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name=.*/\1/p"); do
      name="$(uci -q get "firewall.$sec.name" 2>/dev/null || true)"
      [ "$name" = speedify ] || uci -q del_list "firewall.$sec.device=$(speedify_tunnel_device)"
  done
  # Depois:
  local sec name tdev
  tdev="$(speedify_tunnel_device)"
  for sec in $(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^=]*\)=zone$/\1/p'); do
      name="$(uci -q get "firewall.$sec.name" 2>/dev/null || true)"
      [ "$name" = speedify ] || uci -q del_list "firewall.$sec.device=$tdev"
  done
  ```
  Impacto: cobre zonas nomeadas e elimina forks repetidos.

---

### `speedify_start_extracted()` (`root/usr/lib/ark/modules/speedify.sh:L242-L280`) — Nota: C
- **O que faz e papel arquitetural:** Inicializa o daemon `speedify` extraído em armazenamento externo ou RAM usando o loader glibc embutido, cria symlinks em `/lib`/`/lib64`, gera o wrapper CLI, prepara rede/firewall, sobe o processo e aplica bypass padrão para domínios GitHub.
- **Contrato / forma correta de chamar:** `speedify_start_extracted <root_dir> <cli_wrapper_path>`. Requer `ark_mutation.lock` (porém frequentemente chamada de subshells background sem lock!). Exit codes: `0` ok, `1` falha, `3` runtime inválido.
- **Chamadores reais e ordem:** `speedify.sh:L298` (`speedify_install_external`), `L312` (`speedify_start_external_saved`), `L331` (`speedify_install_ram`).
- **Auditoria de engenharia:**
  - **P0 — Permissões inseguras em diretórios de credenciais/chaves e `/tmp` (`L5B-P0-215`):** `L251` cria `/etc/ark-router/speedify/runtime` (settings/tokens), `/etc/ark-router/speedify/keys` (`-k`, chaves criptográficas do daemon) e `/tmp/speedify-logs` com umask padrão (`0755`, legível por todos!). `L253-L254` cria symlinks de `settings.txt.lastGoodRead`/`.lastGoodWrite` para nomes fixos previsíveis em `/tmp` (mitigando flash wear desses arquivos temporários, mas expondo-os em `/tmp` e mantendo `settings.txt` principal em `/etc` sujeito a escritas do daemon).
  - **P1 — Poluição de `/lib` e `/lib64` + `sleep 6` cego + flash wear (`L5B-P1-214`, `L5B-P1-215`, `L5B-P2-206`):**
    1. `L255-L264`: cria symlinks em `/lib/aarch64-linux-gnu`, `/lib/ld-linux-aarch64.so.1`, `/lib/x86_64-linux-gnu`, `/lib64/ld-linux-x86-64.so.2` na raiz do sistema apontando para `$r` (que pode estar em `/tmp` RAM ou pendrive removível — deixando symlinks quebrados no sistema após reboot/remoção do USB).
    2. `L268`: `pkill -f "$r/speedify"` (usa substring `-f` sem ancora; se `$r` estiver em nome de outro processo, pode atingir alvo extra).
    3. `L271`: `sleep 6` fixo em vez de polling de prontidão do CLI (lento quando sobe em 1 s e falha quando CPU lenta leva 8 s).
    4. `L272`: chama `speedify_prepare_runtime_network` **duas vezes** (`L266` e `L272`), causando dois `uci commit` e dois reloads de network/firewall!
    5. `L274`: adiciona `api.github.com github.com raw.githubusercontent.com objects.githubusercontent.com` ao streamingbypass sem consentimento do usuário (`L5B-P2-206`).
    6. `L275-L278`: `uci commit equipe_dashboard` a cada boot/start mesmo que `saved_config=1` e `prepared=1` já estejam gravados (flash wear em todo boot).
- **Confronto com upstream:** Speedify daemon flags `-d <data_dir> -r <resource_dir> -g <log_dir> -k <keys_dir>` e `speedify_cli streamingbypass domains add <domain>` conferem com a CLI oficial (`support.speedify.com/article/563-speedify-command-line-interface`).
- **Sugestão:** Aplicar `umask 077` e `chmod 700` em `/etc/ark-router/speedify/{runtime,keys}` e `/tmp/ark-speedify-run` (movendo os targets de `.lastGood*` para um subdiretório `0700`), substituir `sleep 6` por loop de espera até `"$wrapper" version` responder (máx 12 s), remover a chamada duplicada de `speedify_prepare_runtime_network` e evitar `uci commit` sem diff:
  ```sh
  # Antes (L251-L254, L271-L273):
  mkdir -p /lib /lib64 /etc/ark-router/speedify/runtime /etc/ark-router/speedify/keys /tmp/speedify-logs
  rm -f /etc/ark-router/speedify/runtime/*.lastGood* 2>/dev/null || true
  ln -sf /tmp/speedify-lastGoodRead /etc/ark-router/speedify/runtime/settings.txt.lastGoodRead 2>/dev/null || true
  ln -sf /tmp/speedify-lastGoodWrite /etc/ark-router/speedify/runtime/settings.txt.lastGoodWrite 2>/dev/null || true
  ...
  sleep 6
  speedify_prepare_runtime_network >/dev/null 2>&1 || true
  "$wrapper" version >/tmp/ark-speedify-version.log 2>&1 || ...
  # Depois:
  ( umask 077; mkdir -p /etc/ark-router/speedify/runtime /etc/ark-router/speedify/keys /tmp/ark-speedify-priv /tmp/speedify-logs )
  chmod 700 /etc/ark-router/speedify /etc/ark-router/speedify/runtime /etc/ark-router/speedify/keys /tmp/ark-speedify-priv
  ln -sf /tmp/ark-speedify-priv/lastGoodRead /etc/ark-router/speedify/runtime/settings.txt.lastGoodRead 2>/dev/null || true
  ln -sf /tmp/ark-speedify-priv/lastGoodWrite /etc/ark-router/speedify/runtime/settings.txt.lastGoodWrite 2>/dev/null || true
  ...
  local _i=0
  while [ "$_i" -lt 12 ]; do
      "$wrapper" version >/tmp/ark-speedify-version.log 2>&1 && break
      sleep 1; _i=$((_i + 1))
  done
  "$wrapper" version >/tmp/ark-speedify-version.log 2>&1 || { cat /tmp/ark-speedify-daemon.log /tmp/ark-speedify-version.log 2>/dev/null >&2; return 1; }
  ```
  Impacto: protege chaves/sessão Speedify em `0700`, corta 1 reload redundante de rede/firewall e acelera startup.

---

### `speedify_install_external()` (`root/usr/lib/ark/modules/speedify.sh:L282-L304`) — Nota: C
- **O que faz e papel arquitetural:** Baixa, extrai e inicia o Speedify em armazenamento externo (`ARK_SPEEDIFY_EXTERNAL_TARGET` ou `speedify_external_target`), salvando `install_mode='external'` e `external_target` na UCI.
- **Contrato / forma correta de chamar:** Sem argumentos (lê opcionalmente `ARK_SPEEDIFY_EXTERNAL_TARGET`). Requer `ark_mutation.lock`. Exit codes: `0` ok, `1` falha extração/start, `3` espaço/alvo/arch indisponível.
- **Chamadores reais e ordem:** `speedify.sh:L351` (`speedify_install_auto_safe`), `L1079` (`handle_speedify speedify-install-mode external`, em background sem lock!).
- **Auditoria de engenharia:**
  - Herda `L5B-P0-210` (baixa `.apk` ADB que falha em `opkg`), `L5B-P0-211` (download com `ark_wget_tls`), `L5B-P0-214` (`$target` vindo de `ARK_SPEEDIFY_EXTERNAL_TARGET` não é validado contra caracteres de shell antes de ir para `speedify_write_cli_wrapper` e `rm -rf "$root"`!) e `L5B-P1-215` (`speedify_external_target()` aceita `/opt` na Flash interna sem verificar `/proc/mounts`!).
  - `L292`: fixa cache como `/tmp/ark-speedify-cache/speedify.apk` mesmo quando o sistema usa `.ipk`; e não apaga o cache após extração (diferente de `speedify_install_ram` `L329`), ocupando ~15–20 MB de RAM em `/tmp`.
  - `L285`: exige `wget` em vez de `ark_http_download_strict`.
- **Confronto com upstream:** Armazenamento externo em OpenWrt deve validar montagem real em `/proc/mounts` (`openwrt.org/docs/guide-user/storage/fstab`).
- **Sugestão:** Validar `$target` (caminho absoluto seguro e montado em `/proc/mounts`), usar nome de cache coerente com a extensão do pacote (`.apk`/`.ipk`) e limpar cache temporário se criado em `/tmp`:
  ```sh
  # Antes (L286-L292):
  target="${ARK_SPEEDIFY_EXTERNAL_TARGET:-$(speedify_external_target)}"
  [ -n "$target" ] && [ -d "$target" ] || { ...; return 3; }
  ...
  pkg="/tmp/ark-speedify-cache/speedify.apk"
  # Depois:
  target="${ARK_SPEEDIFY_EXTERNAL_TARGET:-$(speedify_external_target)}"
  case "$target" in /*) ;; *) echo 'Target externo invalido.' >&2; return 2 ;; esac
  case "$target" in *..*|*[!A-Za-z0-9_./-]*) echo 'Target externo com caracteres invalidos.' >&2; return 2 ;; esac
  awk -v mp="$target" '$2 == mp {f=1} END{exit !f}' /proc/mounts 2>/dev/null || { echo "Alvo $target nao esta montado." >&2; return 3; }
  pkg="/tmp/ark-speedify-cache/speedify.pkg"
  ```
  Impacto: impede instalação acidental na flash interna (`/opt`) e fecha injeção de caminho.

---

### `speedify_start_external_saved()` (`root/usr/lib/ark/modules/speedify.sh:L306-L313`) — Nota: B
- **O que faz e papel arquitetural:** Reativa um runtime Speedify previamente instalado em armazenamento externo a partir de `equipe_dashboard.speedify.external_target` (ou detecção `speedify_external_target`).
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` ok, `1`/`3` erro.
- **Chamadores reais e ordem:** `speedify.sh:L820` (`speedify_recover_runtime`).
- **Auditoria de engenharia:** Não valida `$target` antes de passar para `speedify_start_extracted` (`L5B-P0-214`) nem confirma que `$target` está montado em `/proc/mounts` (embora `speedify_start_extracted` falhe com exit 3 se `$root/usr/share/speedify/speedify` não existir).
- **Confronto com upstream:** Consistente com recuperação pós-reboot de volume USB/extroot.
- **Sugestão:** Validar que `$target` corresponde ao regex seguro `^/[A-Za-z0-9_./-]+$` sem `..` e existe em `/proc/mounts`:
  ```sh
  # Antes (L310-L312):
  [ -n "$target" ] || { echo 'Armazenamento externo salvo nao encontrado.' >&2; return 3; }
  root="$target/ark-router/speedify-root"
  speedify_start_extracted "$root" /etc/ark-router/speedify-cli
  # Depois:
  case "$target" in ''|*..*|*[!A-Za-z0-9_./-]*) echo 'Target externo salvo invalido.' >&2; return 2 ;; /*) ;; *) return 2 ;; esac
  root="$target/ark-router/speedify-root"
  speedify_start_extracted "$root" /etc/ark-router/speedify-cli
  ```
  Impacto: impede passagem de caminho corrompido/tainted ao wrapper CLI.

---

### `speedify_install_ram()` (`root/usr/lib/ark/modules/speedify.sh:L315-L336`) — Nota: C
- **O que faz e papel arquitetural:** Instala e inicia o Speedify inteiramente em RAM (`/tmp/ark-speedify-root`) quando `/tmp` dispõe de >= 80 MB livres, removendo docs/locales após extração para economizar memória.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`, >= 80000 KB em `/tmp` (`ARK_SPEEDIFY_RAM_MIN_KB`). Exit codes: `0` ok, `1` erro, `3` sem espaço/arch.
- **Chamadores reais e ordem:** `speedify.sh:L354` (`speedify_install_auto_safe`), `L822` (`speedify_recover_runtime`), `L1080` (`handle_speedify speedify-install-mode ram`).
- **Auditoria de engenharia:**
  - Herda `L5B-P0-210` (baixa `.apk` ADB que falha em `opkg`), `L5B-P0-211` (`ark_wget_tls`) e executa `rm -rf /tmp/ark-speedify-cache` (`L329`) apagando eventual pacote offline pré-posicionado pelo usuário (contradizendo a mensagem de `L185` que sugere colocar o pacote em `/tmp/ark-speedify-cache/speedify.apk`!).
  - `L332-L333`: grava `install_mode='ram'` + `uci commit equipe_dashboard` em **todo boot** quando chamada por `speedify_recover_runtime()` (`L822`), gerando desgaste de Flash desnecessário mesmo quando `install_mode` já era `'ram'`!
- **Confronto com upstream:** `/tmp` no OpenWrt é `tmpfs` (limitado por padrão a 50% da RAM).
- **Sugestão:** Só commitar `install_mode='ram'` se o valor atual diferir de `'ram'` e corrigir formato do pacote em `speedify_package_url()`:
  ```sh
  # Antes (L332-L333):
  uci -q set equipe_dashboard.speedify.install_mode='ram'
  uci commit equipe_dashboard
  # Depois:
  if [ "$(uci -q get equipe_dashboard.speedify.install_mode 2>/dev/null || true)" != "ram" ]; then
      uci -q set equipe_dashboard.speedify.install_mode='ram'
      uci commit equipe_dashboard
  fi
  ```
  Impacto: evita escrita em Flash em cada reboot no modo RAM com autostart.

---

### `speedify_install_auto_safe()` (`root/usr/lib/ark/modules/speedify.sh:L338-L359`) — Nota: B
- **O que faz e papel arquitetural:** Escolhe automaticamente o modo de instalação seguro do Speedify na prioridade `internal` (`/overlay` >= 22 MB) -> `external` (`speedify_external_target`) -> `ram` (`/tmp` >= 80 MB).
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: propaga retorno da função de instalação escolhida, ou `3` sem espaço/arch.
- **Chamadores reais e ordem:** `speedify.sh:L1067` (`handle_speedify speedify-install`, em subshell background sem lock!).
- **Auditoria de engenharia:** POSIX limpo (`local` correto). Herda `L5B-P1-215` de `speedify_external_target()` (que pode eleger `/opt` na flash interna como "externo" se existir diretório `/opt`) e `L5B-P2-206` (ignora `ARK_ROOT`). Se `overlay_avail` ou `need_internal` contiverem caracteres não numéricos (ex. `min_internal_kb` corrompido na UCI), `[ "$overlay_avail" -ge "$need_internal" ]` gera erro sintático no `ash`.
- **Confronto com upstream:** Prioridade overlay -> externo -> tmpfs coerente com dispositivos OpenWrt de Flash limitada (16 MB SPI vs 128 MB+ NAND).
- **Sugestão:** Sanitizar inteiros `need_internal`/`need_ram` antes da comparação numérica:
  ```sh
  # Após L344:
  case "$need_internal" in ''|*[!0-9]*) need_internal=22000 ;; esac
  case "$need_ram" in ''|*[!0-9]*) need_ram=80000 ;; esac
  ```
  Impacto: evita erro de teste numérico com UCI malformada.

---

### `speedify_clean_runtime_network()` (`root/usr/lib/ark/modules/speedify.sh:L361-L389`) — Nota: D
- **O que faz e papel arquitetural:** Remove a interface `network.speedify`, o `@device` do túnel `connectify*`, a zona `speedify` e os forwardings envolvendo `speedify` no `/etc/config/network` e `/etc/config/firewall`, recarregando o firewall.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L693` (`speedify_safe_disconnect`), `L714` (`speedify_stop_runtime`), `L991` (`speedify_uninstall`).
- **Auditoria de engenharia:**
  - **P0 — Bug de deslocamento de índice em seções UCI anônimas (`L5B-P0-213`):** `speedify_prepare_runtime_network()` cria seções anônimas `@device[N]`, `@zone[N]` e **duas** seções adjacentes `@forwarding[M]` (`speedify->lan`) e `@forwarding[M+1]` (`lan->speedify`). `L369-L386` itera em ordem crescente e chama `uci -q delete`: ao deletar `@forwarding[M]`, `@forwarding[M+1]` desloca imediatamente para `@forwarding[M]` e **nunca é deletado**, ficando órfão em `/etc/config/firewall` a cada desconexão/desinstalação! O mesmo bug afeta `@device` (`L369-L374`) e `@zone` (`L375-L379`) caso existam múltiplos itens.
  - **Flash wear / commit dentro de loop:** `L372` executa `uci commit network` dentro do loop `for d` em vez de uma única vez após o loop; e `L387-L388` executa `uci commit firewall` + `/etc/init.d/firewall reload` mesmo se nada mudou!
  - **Rede não recarregada após remoção de `@device`:** `L371-L372` deleta `network.@device` sem `/etc/init.d/network reload` (se `network.speedify` não existia, `ifdown speedify` não rodou).
- **Confronto com upstream:** Comportamento `libuci` de índices anônimos `@type[N]` (recalculados imediatamente a cada `uci delete`).
- **Sugestão:** Coletar em ordem reversa (`del="$sec $del"`) antes de deletar e só commitar/recarregar quando `uci changes` for não-vazio:
  ```sh
  # Antes (L380-L388):
  for fwd in $(uci -q show firewall 2>/dev/null | grep "=forwarding$" | cut -d. -f2 | cut -d= -f1); do
      src="$(uci -q get "firewall.$fwd.src" 2>/dev/null)"
      dest="$(uci -q get "firewall.$fwd.dest" 2>/dev/null)"
      if [ "$src" = "speedify" ] || [ "$dest" = "speedify" ]; then
          uci -q delete "firewall.$fwd"
      fi
  done
  uci commit firewall
  /etc/init.d/firewall reload >/dev/null 2>&1 || true
  # Depois:
  local del_fwds=""
  for fwd in $(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^=]*\)=forwarding$/\1/p'); do
      src="$(uci -q get "firewall.$fwd.src" 2>/dev/null || true)"
      dest="$(uci -q get "firewall.$fwd.dest" 2>/dev/null || true)"
      if [ "$src" = "speedify" ] || [ "$dest" = "speedify" ]; then
          del_fwds="$fwd $del_fwds"
      fi
  done
  for fwd in $del_fwds; do uci -q delete "firewall.$fwd"; done
  if [ -n "$(uci -q changes firewall 2>/dev/null)" ]; then
      uci commit firewall
      /etc/init.d/firewall reload >/dev/null 2>&1 || true
  fi
  ```
  Impacto: elimina regras órfãs no firewall e reduz gravações/reloads desnecessários.

---

### `speedify_prepare_runtime_network()` (`root/usr/lib/ark/modules/speedify.sh:L391-L440`) — Nota: D
- **O que faz e papel arquitetural:** Provisiona a interface lógica `network.speedify` (`proto=none`, `dns=10.202.0.1`), dispositivo `connectify0` (`acceptlocal=1`), zona de firewall `speedify` (`masq=1`, `mtu_fix=1`) e forwardings entre `lan` e `speedify`, recarregando firewall e rede.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L266,L272` (`speedify_start_extracted`), `L649` (`speedify_safe_connect`).
- **Auditoria de engenharia:**
  - **P0 — Firewall aberto na zona externa de túnel VPN (`L5B-P0-212`):** `L409-L415` cria a zona externa `speedify` (`connectify0`, saída para Internet via VPN) com `input=ACCEPT`, `output=ACCEPT`, `forward=ACCEPT`, e `L425-L429` cria forwarding explícito `src=speedify dest=lan`! Isso desabilita o firewall na interface de túnel, expondo LuCI, SSH, DNS, KSMBD e toda a LAN a conexões não solicitadas originadas no túnel VPN! O tráfego de retorno de `lan -> speedify` já é permitido por conntrack (`ct state established,related accept`).
  - **P1 — Duplicação de `@device` + flash wear e reload incondicional (`L5B-P1-215`):**
    1. `L400`: `grep -q "device.*name='$tunnel_dev'"` não casa seções `device` nomeadas (`network.dev_sfy.name='connectify0'`), podendo duplicar `@device` a cada execução.
    2. `L435-L438`: executa `uci commit network`, `uci commit firewall`, `/etc/init.d/firewall reload` e `/etc/init.d/network reload` **mesmo quando nenhuma configuração mudou** (e em `speedify_start_extracted` isso roda 2× seguidas, `L266` e `L272`, causando quedas momentâneas e flash wear!).
    3. Usa seções anônimas (`add firewall zone`, `add firewall forwarding`, `add network device`) em vez de seções nomeadas (`firewall.ark_speedify_zone`, `firewall.ark_speedify_fwd_lan`, `network.ark_speedify_dev`), o que torna a limpeza frágil (`L5B-P0-213`).
- **Confronto com upstream:** OpenWrt `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/config/firewall`): zona externa padrão (`wan`) usa `input REJECT`, `output ACCEPT`, `forward DROP`, `masq 1`, `mtu_fix 1` e forwarding unidirecional `lan -> wan`.
- **Sugestão:** Endurecer a zona `speedify` como zona externa (`input=REJECT`, `forward=DROP`), remover o forwarding `speedify -> lan`, usar seções nomeadas idempotentes e só commitar/recarregar se `uci changes` for não-vazio:
  ```sh
  # Antes (L409-L438):
  set firewall.@zone[-1].name=speedify
  set firewall.@zone[-1].input=ACCEPT
  set firewall.@zone[-1].output=ACCEPT
  set firewall.@zone[-1].forward=ACCEPT
  ...
  if ! speedify_firewall_forwarding_exists speedify lan; then
      uci -q add firewall forwarding
      uci -q set firewall.@forwarding[-1].src=speedify
      uci -q set firewall.@forwarding[-1].dest=lan
  fi
  # Depois:
  uci -q set firewall.ark_speedify_zone=zone
  uci -q set firewall.ark_speedify_zone.name=speedify
  uci -q set firewall.ark_speedify_zone.input=REJECT
  uci -q set firewall.ark_speedify_zone.output=ACCEPT
  uci -q set firewall.ark_speedify_zone.forward=DROP
  uci -q set firewall.ark_speedify_zone.masq=1
  uci -q set firewall.ark_speedify_zone.mtu_fix=1
  # (remover forwarding speedify -> lan; manter apenas lan -> speedify)
  uci -q set firewall.ark_speedify_fwd_lan=forwarding
  uci -q set firewall.ark_speedify_fwd_lan.src=lan
  uci -q set firewall.ark_speedify_fwd_lan.dest=speedify
  ```
  Impacto: fecha exposição crítica do roteador e da LAN pelo túnel VPN, elimina duplicação/índice anônimo e reduz reloads/flash wear.

---

### `speedify_auto_prepare_wan2()` (`root/usr/lib/ark/modules/speedify.sh:L442-L460`) — Nota: B
- **O que faz e papel arquitetural:** Função legada que converte `lan1` em `network.wan2` DHCP caso existam >= 3 portas na bridge LAN.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`lan_bridge_port_count`, `remove_lan_port`) e `ark_mutation.lock` (altera UCI `network` sem commitar). Exit codes: `0` ok, `3` sem portas suficientes.
- **Chamadores reais e ordem:** **Nenhum chamador no repositório** (código morto — `L5B-P2-204`). Entretanto, o texto do modal em `src/modules/speedify.js:L5` ainda afirma incorretamente ao usuário que *"a LAN1 será convertida em WAN2 DHCP automaticamente"*.
- **Auditoria de engenharia:** Além de morta, não salva estado anterior (`saved_*`) de `lan1` antes de removê-la da bridge LAN, e em `L454-L455` faz `add_list network.wan2.dns` sem deletar lista prévia (embora só entre quando `network.wan2.proto` está vazio).
- **Confronto com upstream:** Em OpenWrt 21.02+ (DSA), portas físicas `lan1..lanN` pertencem a `@device[0].ports` (`br-lan`), coerente com `remove_lan_port`.
- **Sugestão:** Remover a função morta (e alinhar a descrição em `src/modules/speedify.js:L5` ao comentário real de `speedify_prepare_wans()` `L467-L468`).
  ```sh
  # Remover speedify_auto_prepare_wan2() (L442-L460) se não houver plano de reativá-la.
  ```
  Impacto: elimina código morto e divergência entre documentação da UI e comportamento real.

---

### `speedify_prepare_wans()` (`root/usr/lib/ark/modules/speedify.sh:L462-L518`) — Nota: C
- **O que faz e papel arquitetural:** Prepara as interfaces WAN existentes (`wan`, `wan2`, `wan3`, `wan4`) para o Speedify: cria backup (`ez_backup`), define `metric`/`ip6metric` crescentes (10, 20, 30, 40), faz snapshot `saved_*` de `delegate`/`ipv6`, desliga `delegate=0`/`ipv6=0`, garante presença na zona `wan` do firewall e recarrega rede/firewall em background.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`, `common.sh` (`ez_backup`, `firewall_wan_zone_section`, `firewall_zone_has_network`). Imprime `prepared:<wan_count>`. Exit codes: `0` ok, `3` erro de pré-requisito.
- **Chamadores reais e ordem:** `speedify.sh:L1090` (`speedify-prepare`), chamada por `src/modules/speedify.js:L9,L109` (`['speedify-prepare']`).
- **Auditoria de engenharia:**
  - **P0 — Snapshot `saved_*` órfão nunca restaurado (`L5B-P0-216`):** `L485-L489` salva `saved_${iface}_delegate` e `saved_${iface}_ipv6`, mas **nenhuma função no repositório os restaura** — e `speedify_uninstall()` (`L995`) apaga toda a seção `equipe_dashboard.speedify`, perdendo o snapshot e deixando IPv6/delegação permanentemente desabilitados nas WANs!
  - **Inconsistências lógicas:**
    1. `L474` inclui `dhcpv6` nos protos aceitos e depois seta `delegate=0` e `ipv6=0` sobre a própria interface `dhcpv6`!
    2. `L491-L494` só seta `ipv6=0` quando `cur_ipv6` está vazio (`-z "$cur_ipv6"`), mas se `ipv6='1'` já estava explícito na UCI, grava `saved_${iface}_ipv6=1` e deixa `ipv6='1'` ativo!
    3. Não salva `saved_${iface}_metric` / `saved_${iface}_ip6metric` antes de alterá-los (`L481,L483`).
  - **Reload assíncrono sem lock (`L516`):** `( sleep 1; /etc/init.d/network reload; /etc/init.d/firewall reload ) &` roda após liberação de `ark_mutation.lock` — e em `src/modules/speedify.js:L109-L111` o frontend dispara `speedify-install-mode` imediatamente após `speedify-prepare` retornar, correndo em paralelo com o `network reload` em background!
- **Confronto com upstream:** No OpenWrt (`netifd`), `option metric` e `option ip6metric` em `/etc/config/network` controlam prioridade de rotas padrão por WAN; `speedify` exige métricas distintas para que múltiplas rotas coexistam na tabela principal.
- **Sugestão:** Remover `dhcpv6` da lista de WANs IPv4 para Speedify (ou não desligar IPv6 nela), restaurar todos os `saved_${iface}_{delegate,ipv6,metric,ip6metric}` em `speedify_uninstall()`, e corrigir `L491-L494` para refletir a política real:
  ```sh
  # Antes (L474, L491-L494):
  dhcp|pppoe|static|qmi|qmi-sh|dhcpv6|wwan)
  ...
  cur_ipv6="$(uci -q get "network.$iface.ipv6" || true)"
  if [ -z "$cur_ipv6" ]; then
      uci -q set "network.$iface.ipv6=0"
  fi
  # Depois:
  dhcp|pppoe|static|qmi|qmi-sh|wwan)
  ...
  uci -q set "network.$iface.ipv6=0"
  ```
  Impacto: garante consistência entre snapshot `saved_*` e mutação real e prepara a restauração completa no `speedify_uninstall()`.

---

### `speedify_status_json()` (`root/usr/lib/ark/modules/speedify.sh:L520-L554`) — Nota: B
- **O que faz e papel arquitetural:** Coleta e serializa em JSON o estado completo do Speedify (instalação, runtime, LuCI, suporte, métricas WAN, modo, estado CLI, versão, adaptadores, modo de bonding, IP do túnel, conta mascarada e resumo de armazenamento).
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`installed`, `bool`, `json_escape`) e `jsonfilter`. Classificada como read-only (`*-status`, sem lock). Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L1047` (`speedify-status`). Em `src/`, o dashboard principal consome dados equivalentes via `ezsetup.sh:L1248-L1308` (`features`).
- **Auditoria de engenharia:**
  - **Bug (`L5B-P1-215`):** `L541` usa `ip -4 addr show connectify0` hardcoded em vez de `"$(speedify_tunnel_device)"` — se o túnel subir como `connectify1`, retorna `tunnel_ip=""`.
  - **Performance / timeouts:** `L536-L544` faz 4 invocações sequenciais de `"$cli"` (`version`, `show adapters`, `show settings`, `show user`) sem timeout (`ark_run_limited`) — se o daemon `speedify` estiver travado/em deadlock IPC, `speedify-status` bloqueia até o timeout do `uhttpd`/`rpcd`!
  - **POSIX / segurança:** `L525` usa subshell `([ -x "$cli" ] || installed speedify)` (desnecessário; `{ ... ; }` evita 1 fork); `L547` mascara corretamente o e-mail com `speedify_mask_email` (ao contrário de `speedify_user_json`).
- **Confronto com upstream:** `speedify_cli -s <cmd>` (modo silencioso / saída JSON única) e campos JSON `@.bondingMode`, `@.email`, `@.bytesAvailable` conferem com a CLI oficial do Speedify (`support.speedify.com/article/563-speedify-command-line-interface`).
- **Sugestão:** Usar `$(speedify_tunnel_device)` em `L541` e proteger chamadas `"$cli"` com timeout curto (`ark_run_limited 4`):
  ```sh
  # Antes (L541):
  tunnel_ip="$(ip -4 addr show connectify0 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1)"
  # Depois:
  local tdev; tdev="$(speedify_tunnel_device)"
  tunnel_ip="$(ip -4 addr show "$tdev" 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1)"
  ```
  Impacto: funciona com qualquer índice `connectifyN` e previne travamento do painel.

---

### `speedify_cli_action()` (`root/usr/lib/ark/modules/speedify.sh:L556-L569`) — Nota: A
- **O que faz e papel arquitetural:** Despacha ações de controle operacional do Speedify (`connect`, `disconnect`, `mode-speed`, `mode-streaming`, `mode-redundant`, `router-role`), persistindo `bonding_mode` na UCI quando a troca de modo tem sucesso.
- **Contrato / forma correta de chamar:** `speedify_cli_action <connect|disconnect|mode-speed|mode-streaming|mode-redundant|router-role>`. Requer `ark_mutation.lock`. Exit codes: `0` ok, `2` ação inválida, `3` CLI ausente, ou exit code da ação CLI.
- **Chamadores reais e ordem:**
  - `speedify.sh:L850` (`speedify_power_set`), `L880` (`speedify_autostart_run`), `L1111` (`handle_speedify speedify <action>`), `L1114` (`speedify-connect|speedify-disconnect`).
  - `src/modules/speedify.js:L145` (`['speedify', action]`).
  - `root/usr/lib/ark/modules/ezsetup.sh:L378,L380` (`handle_speedify speedify-connect|speedify-disconnect`).
- **Auditoria de engenharia:** POSIX limpo (`local cli rc`), whitelist estrita de ações, só grava na UCI se `rc -eq 0`. Ponto menor: em `L559` testa apenas `[ -n "$cli" ]` sem `[ -x "$cli" ]`, e herda o bug de `speedify_cli_path()` (`L889`, que pode retornar o daemon `/usr/bin/speedify` em vez do CLI!).
- **Confronto com upstream:** Subcomandos `speedify_cli mode <speed|streaming|redundant>` e `speedify_cli devicerole router` conferem com a CLI oficial do Speedify (`support.speedify.com`).
- **Sugestão:** Verificar `[ -n "$cli" ] && [ -x "$cli" ]` e corrigir `speedify_cli_path()`:
  ```sh
  # Antes (L559):
  [ -n "$cli" ] || { echo 'Speedify CLI nao encontrado. Instale e faca login no Speedify primeiro.' >&2; return 3; }
  # Depois:
  [ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify CLI nao encontrado. Instale e faca login no Speedify primeiro.' >&2; return 3; }
  ```
  Impacto: garante validação consistente com `handle_speedify`.

---

### `speedify_wait_tunnel()` (`root/usr/lib/ark/modules/speedify.sh:L571-L579`) — Nota: A
- **O que faz e papel arquitetural:** Aguarda até 20 segundos (10 tentativas × 2 s) até que a interface TUN `connectify*` exista e possua endereço IPv4 atribuído.
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` túnel com IPv4 pronto, `1` timeout.
- **Chamadores reais e ordem:** `speedify.sh:L655` (`speedify_safe_connect`), `L674` (`speedify_watchdog`).
- **Auditoria de engenharia:** POSIX limpo (`local dev _wait`). Ponto de atenção (`L5B-P1-213`): quando chamado dentro do loop de `speedify_watchdog()` (`L674`), cada verificação com túnel caído bloqueia 20 s antes de incrementar `fails`, atrasando o rollback automático para ~75 s (em `speedify_watchdog` o teste de túnel deveria ser instantâneo, não um `wait` de 20 s!).
- **Confronto com upstream:** `ip link show` e `ip -4 addr show` compatíveis com iproute2 e BusyBox `ip` no OpenWrt.
- **Sugestão:** Aceitar número opcional de tentativas (`local max_tries="${1:-10}"`) para que `speedify_watchdog` chame `speedify_wait_tunnel 1` (check instantâneo):
  ```sh
  # Antes (L572-L577):
  local dev _wait
  dev="$(speedify_tunnel_device)"
  for _wait in 1 2 3 4 5 6 7 8 9 10; do
      ip link show "$dev" >/dev/null 2>&1 && ip -4 addr show "$dev" | grep -q 'inet ' && return 0
      sleep 2
  done
  # Depois:
  local dev max_tries _i
  max_tries="${1:-10}"; _i=0
  dev="$(speedify_tunnel_device)"
  while [ "$_i" -lt "$max_tries" ]; do
      ip link show "$dev" >/dev/null 2>&1 && ip -4 addr show "$dev" | grep -q 'inet ' && return 0
      _i=$((_i + 1))
      [ "$_i" -lt "$max_tries" ] && sleep 2
  done
  ```
  Impacto: reduz tempo de detecção de queda no watchdog de ~75 s para ~15 s.

---

### `speedify_route_ok()` (`root/usr/lib/ark/modules/speedify.sh:L581-L587`) — Nota: A
- **O que faz e papel arquitetural:** Valida se a rota para `1.1.1.1` aponta para a interface de túnel `connectify*` e testa conectividade ICMP real através dela (`1.1.1.1` ou `8.8.8.8`).
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` rota e saída OK, `1` falha.
- **Chamadores reais e ordem:** `speedify.sh:L593` (`speedify_wait_route`), `L674` (`speedify_watchdog`).
- **Auditoria de engenharia:** POSIX limpo (`local dev`), usa `ping -c 1 -W 3` (inteiros — respeita `[AL-ARK-001]`). Único detalhe: `L585` `grep -q "dev $dev"` pode casar prefixo (`dev connectify0` em `dev connectify01` — usar `grep -Eq "dev ${dev}([[:space:]]|$)"`), e `ping -I "$dev"` exige que o servidor VPN do Speedify não bloqueie ICMP (raro, mas pode ocorrer em servidores restritos).
- **Confronto com upstream:** `ip -4 route get` e BusyBox `ping -c 1 -W 3 -I <iface>` válidos no OpenWrt `19.07`–`25.12`.
- **Sugestão:** Ancorar o match de `$dev` em `L585`:
  ```sh
  # Antes (L585):
  ip -4 route get 1.1.1.1 2>/dev/null | grep -q "dev $dev" || return 1
  # Depois:
  ip -4 route get 1.1.1.1 2>/dev/null | grep -Eq "dev ${dev}([[:space:]]|$)" || return 1
  ```
  Impacto: evita falso positivo em múltiplos dispositivos `connectify*`.

---

### `speedify_wait_route()` (`root/usr/lib/ark/modules/speedify.sh:L589-L597`) — Nota: S
- **O que faz e papel arquitetural:** Aguarda em loop (10 tentativas × 2 s) até `speedify_route_ok()` confirmar rota e ping saindo pelo túnel Speedify.
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` rota validada, `1` timeout.
- **Chamadores reais e ordem:** `speedify.sh:L655` (`speedify_safe_connect`).
- **Auditoria de engenharia:** POSIX limpo (`local _route_wait`), lógica de polling clara e com limite determinístico.
- **Confronto com upstream:** Alinhado ao atraso natural entre criação da interface `connectify0` e instalação das rotas padrão (`0.0.0.0/1` + `128.0.0.0/1` ou `default`) pelo daemon Speedify.

---

### `mwan3_service_running()` (`root/usr/lib/ark/modules/speedify.sh:L599-L601`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se os processos do `mwan3` (`mwan3rtmon` ou `mwan3track`) estão em execução.
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` rodando, `1` parado.
- **Chamadores reais e ordem:** `speedify.sh:L606` (`speedify_pause_mwan3`).
- **Auditoria de engenharia:** Funcional e POSIX, porém é duplicação exata de `running mwan3` já existente em `root/usr/lib/ark/common.sh:L429` (`L5B-P2-204`).
- **Confronto com upstream:** OpenWrt `mwan3` executa `mwan3rtmon` e `mwan3track` como daemons principais.
- **Sugestão:** Reutilizar `running mwan3` de `common.sh` (ou delegar `mwan3_service_running() { running mwan3; }`):
  ```sh
  # Antes (L599-L601):
  mwan3_service_running() {
      pgrep -f mwan3rtmon >/dev/null 2>&1 || pgrep -f mwan3track >/dev/null 2>&1
  }
  # Depois:
  mwan3_service_running() { running mwan3; }
  ```
  Impacto: elimina duplicação de lógica com `common.sh`.

---

### `speedify_pause_mwan3()` (`root/usr/lib/ark/modules/speedify.sh:L603-L612`) — Nota: B
- **O que faz e papel arquitetural:** Captura o estado de execução do `mwan3` em `equipe_dashboard.speedify.mwan3_previous` / `mwan3_state_saved=1` (preservação de estado) e para `/etc/init.d/mwan3` antes de ativar o túnel Speedify.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L647` (`speedify_safe_connect`).
- **Auditoria de engenharia:**
  - **Vazamento global (`L5B-P1-212`):** `L606` atribui `previous=1`/`previous=0` **sem declarar `local previous`**!
  - **Seção UCI ausente:** `L607-L608` faz `uci set equipe_dashboard.speedify.mwan3_previous=...` sem garantir antes `uci set equipe_dashboard.speedify=feature` (se a seção `speedify` ainda não existir em `equipe_dashboard`, o `uci set` falha silenciosamente e o estado do `mwan3` NÃO é salvo!).
  - **Ponto positivo:** Implementa captura de estado prévio (ao invés de assumir default fixo) antes de parar `mwan3`.
- **Confronto com upstream:** `mwan3` e Speedify conflitam na marcação de rotas `fwmark`/tabelas de roteamento no OpenWrt (`support.speedify.com`).
- **Sugestão:** Declarar `local previous` e garantir a criação da seção `equipe_dashboard.speedify=feature`:
  ```sh
  # Antes (L603-L610):
  speedify_pause_mwan3() {
      [ -x /etc/init.d/mwan3 ] || return 0
      if [ "$(uci -q get equipe_dashboard.speedify.mwan3_state_saved || printf 0)" != 1 ]; then
          if mwan3_service_running; then previous=1; else previous=0; fi
          uci -q set equipe_dashboard.speedify.mwan3_previous="$previous"
  # Depois:
  speedify_pause_mwan3() {
      local previous
      [ -x /etc/init.d/mwan3 ] || return 0
      if [ "$(uci -q get equipe_dashboard.speedify.mwan3_state_saved || printf 0)" != 1 ]; then
          if mwan3_service_running; then previous=1; else previous=0; fi
          uci -q set equipe_dashboard.speedify=feature
          uci -q set equipe_dashboard.speedify.mwan3_previous="$previous"
  ```
  Impacto: impede vazamento de variável global e garante persistência do snapshot de `mwan3`.

---

### `speedify_restore_mwan3()` (`root/usr/lib/ark/modules/speedify.sh:L614-L625`) — Nota: S
- **O que faz e papel arquitetural:** Restaura o serviço `mwan3` exatamente ao estado anterior salvo por `speedify_pause_mwan3()` (`restart` se estava rodando, `stop` se estava parado) e limpa a flag `mwan3_state_saved=0`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L649,L654` (`speedify_safe_connect` em rollback), `L701` (`speedify_safe_disconnect`), `L715` (`speedify_stop_runtime`), `L992` (`speedify_uninstall`).
- **Auditoria de engenharia:** Exemplar em preservação de estado: `local saved previous`, só age se `mwan3_state_saved=1` (evita commit UCI e restart desnecessário quando `mwan3` não foi pausado pelo Speedify), respeita ambos estados anteriores (`1` e `0`).
- **Confronto com upstream:** `/etc/init.d/mwan3 restart|stop` padrão do pacote OpenWrt `mwan3`.

---

### `speedify_configure_downstream_subnets()` (`root/usr/lib/ark/modules/speedify.sh:L627-L641`) — Nota: B
- **O que faz e papel arquitetural:** Descobre os prefixos CIDR IPv4 ativos das interfaces `lan` e `guest` via `ubus` + `ipcalc.sh` e os registra no Speedify CLI (`subnets <cidr>...`) para roteamento de clientes downstream.
- **Contrato / forma correta de chamar:** `speedify_configure_downstream_subnets <cli_path>`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L651` (`speedify_safe_connect`).
- **Auditoria de engenharia:**
  - **Vazamento global (`L5B-P1-212`):** `L633` atribui `ip="$(...)"` **sem declarar `ip` na lista `local`** de `L628`!
  - **Word splitting controlado / cobertura:** `L640` passa `$args` sem aspas propositalmente para expandir múltiplos CIDRs (cada item vem de `ipcalc.sh`, logo sem espaços, mas `set --` posicional é mais seguro em POSIX); cobre apenas `lan` e `guest` (se o roteador tiver sub-rede `iot`, não é registrada em `subnets`).
  - **Performance:** `L636-L637` executa `ipcalc.sh "$ip" "$mask"` duas vezes por interface (pode ler `NETWORK` e `PREFIX` em uma única chamada).
- **Confronto com upstream:** `speedify_cli subnets [subnet/length ...]` confere com a CLI oficial (`support.speedify.com/article/563-speedify-command-line-interface`).
- **Sugestão:** Declarar `ip` em `local`, estender para `iot` se existir e chamar `ipcalc.sh` uma vez por interface:
  ```sh
  # Antes (L628, L631, L636-L637):
  local cli args iface status mask net prefix
  for iface in lan guest; do
      ...
      net="$(ipcalc.sh "$ip" "$mask" 2>/dev/null | sed -n 's/^NETWORK=//p')"
      prefix="$(ipcalc.sh "$ip" "$mask" 2>/dev/null | sed -n 's/^PREFIX=//p')"
  # Depois:
  local cli args iface status ip mask calc net prefix
  for iface in lan guest iot; do
      ...
      calc="$(ipcalc.sh "$ip" "$mask" 2>/dev/null || true)"
      net="$(printf '%s\n' "$calc" | sed -n 's/^NETWORK=//p')"
      prefix="$(printf '%s\n' "$calc" | sed -n 's/^PREFIX=//p')"
  ```
  Impacto: elimina vazamento global de `ip`, cobre zona `iot` e reduz forks.

---

### `speedify_safe_connect()` (`root/usr/lib/ark/modules/speedify.sh:L643-L665`) — Nota: B
- **O que faz e papel arquitetural:** Executa a sequência segura de conexão do Speedify: pausa `mwan3`, prepara rede/firewall, configura `devicerole router`, sub-redes downstream, `route default on`, modo de bonding, conecta, valida túnel e ping (`speedify_wait_tunnel` + `speedify_wait_route`), faz rollback automático em falha e dispara `speedify_watchdog` em background.
- **Contrato / forma correta de chamar:** `speedify_safe_connect <cli_path>`. Requer `ark_mutation.lock`. Exit codes: `0` conectado e verificado, `3` CLI vazio, `4` conectado sem saída verificável (revertido), ou código de falha do CLI.
- **Chamadores reais e ordem:** `speedify.sh:L561` (`speedify_cli_action connect`).
- **Auditoria de engenharia:**
  - **Vazamento global (`L5B-P1-212`):** `L649` e `L654` atribuem `rc=$?` sem declarar `local rc`.
  - **Concorrência (`L5B-P1-213`):** `L663` lança `speedify_watchdog >/tmp/ark-speedify-watchdog.log 2>&1 &` sem encerrar watchdog anterior nem usar pidfile/lock — reconexões sucessivas acumulam múltiplos watchdogs simultâneos que, em caso de queda, executam `speedify_safe_disconnect` em paralelo sem `ark_mutation.lock`!
  - **Qualidade de rollback:** Boa proteção anti-lockout — se `speedify_wait_tunnel` ou `speedify_wait_route` falharem (`L655-L659`), executa `speedify_safe_disconnect` restaurando as WANs e o `mwan3`.
- **Confronto com upstream:** Sequência `devicerole router` -> `subnets` -> `route default on` -> `mode` -> `connect` confere com a CLI Speedify em OpenWrt (`support.speedify.com/article/563-speedify-command-line-interface`).
- **Sugestão:** Declarar `local cli rc`, gerenciar pidfile do watchdog (encerrando instância prévia) e fazer o rollback do watchdog adquirir `ark_mutation.lock`:
  ```sh
  # Antes (L644, L663):
  local cli
  ...
  speedify_watchdog >/tmp/ark-speedify-watchdog.log 2>&1 &
  # Depois:
  local cli rc old_wd
  ...
  old_wd="$(cat /tmp/ark-speedify-watchdog.pid 2>/dev/null || true)"
  case "$old_wd" in ''|*[!0-9]*) ;; *) kill "$old_wd" 2>/dev/null || true ;; esac
  speedify_watchdog >/tmp/ark-speedify-watchdog.log 2>&1 &
  printf '%s\n' "$!" > /tmp/ark-speedify-watchdog.pid
  ```
  Impacto: evita múltiplos watchdogs concorrentes e elimina vazamento global de `rc`.

---

### `speedify_watchdog()` (`root/usr/lib/ark/modules/speedify.sh:L667-L684`) — Nota: C
- **O que faz e papel arquitetural:** Monitora em background (12 ciclos) a saúde inicial do túnel Speedify após a conexão; após 3 falhas consecutivas, executa rollback automático para WAN normal via `speedify_safe_disconnect`.
- **Contrato / forma correta de chamar:** Sem argumentos (executada em background por `speedify_safe_connect`). Exit codes: `0` túnel saudável ou desconectado intencionalmente, `1` rollback acionado.
- **Chamadores reais e ordem:** `speedify.sh:L663` (`speedify_safe_connect`).
- **Auditoria de engenharia:**
  - **Concorrência / sem lock (`L5B-P1-213`):** Executa em background após `equipe-dashboard-control` liberar `ark_mutation.lock`; quando dispara `speedify_safe_disconnect` (`L681`), altera UCI `network`/`firewall`/`equipe_dashboard` e reinicia `mwan3` **sem lock**, podendo colidir com ações da UI!
  - **Atraso excessivo no rollback (`L5B-P1-213`):** `L674` chama `speedify_wait_tunnel` (que dorme até `10 × 2s = 20s` quando o túnel cai!) dentro de um loop que exige `fails -ge 3` + `sleep 5` entre tentativas — levando **~75 segundos** para detectar a perda do túnel e fazer rollback!
- **Confronto com upstream:** Watchdogs de rota em roteadores devem usar probes rápidos e locks de mutação para não corromper UCI/netifd.
- **Sugestão:** Usar `speedify_wait_tunnel 1` (check sem sleep de 20 s) e adquirir `ark_acquire_mutation_lock` (ou chamar `equipe-dashboard-control speedify-disconnect`) no rollback:
  ```sh
  # Antes (L674, L681):
  if speedify_wait_tunnel && speedify_route_ok; then
  ...
  speedify_safe_disconnect "$cli"
  # Depois:
  if speedify_wait_tunnel 1 && speedify_route_ok; then
  ...
  /usr/sbin/equipe-dashboard-control speedify-disconnect >/dev/null 2>&1 || speedify_safe_disconnect "$cli"
  ```
  Impacto: reduz tempo de rollback de ~75 s para ~15 s e serializa a desconexão sob `ark_mutation.lock`.

---

### `speedify_safe_disconnect()` (`root/usr/lib/ark/modules/speedify.sh:L686-L706`) — Nota: A
- **O que faz e papel arquitetural:** Desconecta o Speedify (`disconnect` e `route default off` com timeout 5 s), remove rede/firewall de runtime do túnel, reativa interfaces WAN configuradas (`ifup`), restaura `mwan3` e grava `desired_state='disconnected'`.
- **Contrato / forma correta de chamar:** `speedify_safe_disconnect [cli_path]`. Requer `ark_mutation.lock` e `common.sh` (`ark_run_limited`). Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L562` (`speedify_cli_action disconnect`), `L657` (`speedify_safe_connect` rollback), `L681` (`speedify_watchdog`), `L712` (`speedify_stop_runtime`).
- **Auditoria de engenharia:** POSIX limpo (`local cli iface proto`), uso excelente de `ark_run_limited 5` evitando hang se o daemon estiver morto/travado. Ponto menor: `L698` chama `ifup "$iface"` incondicionalmente para `wan..wan4`, o que reinicia interfaces PPPoE/DHCP que já estavam ativas (causando breve interrupção de sessão PPPoE); checar se a interface já está `up` ou só fazer `ifup` quando `default` route estiver ausente evita renegociação PPPoE desnecessária. Herda `L5B-P0-213` de `speedify_clean_runtime_network()`.
- **Confronto com upstream:** `speedify_cli disconnect` e `speedify_cli route default off` conferem com a CLI oficial (`support.speedify.com/article/563-speedify-command-line-interface`).
- **Sugestão:** Evitar `ifup` destrutivo em WANs já `up` com rota válida (ou usar `ubus call network.interface.$iface renew` / apenas se `! ip route show default | grep -q .`):
  ```sh
  # Antes (L698):
  dhcp|pppoe|static|qmi|qmi-sh|dhcpv6|wwan) ifup "$iface" >/dev/null 2>&1 || true ;;
  # Depois:
  dhcp|pppoe|static|qmi|qmi-sh|dhcpv6|wwan)
      ubus call "network.interface.$iface" status 2>/dev/null | grep -q '"up": true' || ifup "$iface" >/dev/null 2>&1 || true
      ;;
  ```
  Impacto: evita derrubar/rediscar sessões PPPoE saudáveis durante desconexão do Speedify.

---

### `speedify_stop_runtime()` (`root/usr/lib/ark/modules/speedify.sh:L708-L737`) — Nota: B
- **O que faz e papel arquitetural:** Desconecta o Speedify, remove registros do `procd` via `ubus call service delete`, para e desabilita `/etc/init.d/speedify` e `/etc/init.d/sfy-ws-auth`, remove symlinks em `/etc/rc.d/` e encerra forçadamente os processos residuais.
- **Contrato / forma correta de chamar:** `speedify_stop_runtime [cli_path]`. Requer `ark_mutation.lock`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L870` (`speedify_power_set 0`), `L957` (`speedify_uninstall`).
- **Auditoria de engenharia:**
  - **Risco de `kill -9` por reutilização de PID (`L5B-P1-214`):** `L730-L731` lê `$pid` de `/tmp/ark-speedify.pid` e dispara `kill -9 "$pid"` **sem validar se `$pid` é numérico e sem verificar em `/proc/$pid/cmdline` se o processo ainda é `speedify`**! Após crashes ou longos uptimes, o kernel pode reutilizar o PID para outro daemon e `kill -9` matará um processo inocente!
  - **Watchdog órfão:** Não encerra eventual `speedify_watchdog` em execução (embora o watchdog saia no próximo ciclo ao ler `desired_state != connected`).
  - **Ponto positivo:** Usa `pkill -9 -x speedify` (exato, sem `-f` — respeita `test_super_manual_p1_fixes.py:L219-220`!).
- **Confronto com upstream:** `ubus call service delete '{"name":"speedify"}'` é a interface correta do `procd` OpenWrt para impedir respawn automático.
- **Sugestão:** Validar que `$pid` é numérico e que `/proc/$pid/cmdline` contém `speedify` antes de enviar `TERM` -> `KILL`:
  ```sh
  # Antes (L730-L731):
  pid="$(cat /tmp/ark-speedify.pid 2>/dev/null || true)"
  [ -n "$pid" ] && [ "$pid" != "$$" ] && kill -9 "$pid" >/dev/null 2>&1 || true
  # Depois:
  pid="$(cat /tmp/ark-speedify.pid 2>/dev/null || true)"
  case "$pid" in ''|*[!0-9]*) pid='' ;; esac
  if [ -n "$pid" ] && [ "$pid" != "$$" ] && tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'speedify'; then
      kill -9 "$pid" >/dev/null 2>&1 || true
  fi
  ```
  Impacto: elimina risco de matar processo não relacionado por PID reuse.

---

### `speedify_start_ui_helper()` (`root/usr/lib/ark/modules/speedify.sh:L739-L743`) — Nota: S
- **O que faz e papel arquitetural:** Inicia o helper WebSocket `sfy-ws-auth` se `luci-app-speedify` estiver instalado e o script init existir.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`installed`). Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L826` (`speedify_recover_runtime`).
- **Auditoria de engenharia:** POSIX limpo, mínimo, idempotente e sem efeitos colaterais fora de escopo.
- **Confronto com upstream:** `sfy-ws-auth` é o daemon oficial de autenticação WebSocket fornecido por `luci-app-speedify`.

---

### `speedify_adapter_valid()` (`root/usr/lib/ark/modules/speedify.sh:L745-L745`) — Nota: S
- **O que faz e papel arquitetural:** Valida nome/ID de adaptador de rede para chamadas `speedify_cli adapter *` contra regex estrita (`^[A-Za-z0-9_.:-]{1,32}$`).
- **Contrato / forma correta de chamar:** `speedify_adapter_valid <adapter_id>`. Exit code `0` válido, `1` inválido.
- **Chamadores reais e ordem:** `speedify.sh:L1035` (`speedify-adapter-priority`), `L1041` (`speedify-adapter-rate`).
- **Auditoria de engenharia:** Função one-liner POSIX limpa; bloqueia espaços, shell metacharacters, traversal e flags excessivas. (Nota menor: adaptadores começando com `-` passariam na regex, mas em `L1037/L1043` `$2` vem após `adapter priority` / `adapter ratelimit`; restringir primeiro caractere a `[A-Za-z0-9]` seria ainda mais rígido contra injeção de flags.)
- **Confronto com upstream:** Compatível com nomes de interfaces Linux (`IFNAMSIZ = 16`, estendido a 32 para IDs Speedify).

---

### `speedify_mask_email()` (`root/usr/lib/ark/modules/speedify.sh:L747-L758`) — Nota: S
- **O que faz e papel arquitetural:** Mascara endereços de e-mail (`usuario@dominio.com` -> `u***@dominio.com`) para exibição segura no painel.
- **Contrato / forma correta de chamar:** `speedify_mask_email <email>`. Imprime string mascarada em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L547` (`speedify_status_json`), `L783` (`speedify_user_json`), `root/usr/lib/ark/modules/ezsetup.sh:L1283` (`feature_json speedify`).
- **Auditoria de engenharia:** POSIX limpo (`local email localpart domain first`, quoting correto, sem vazamentos).
- **Confronto com upstream:** Boas práticas de minimização de PII em telemetria de interface web.

---

### `speedify_pairing_json()` (`root/usr/lib/ark/modules/speedify.sh:L760-L769`) — Nota: B
- **O que faz e papel arquitetural:** Invoca `speedify_cli activationcode`, extrai `activationCode` e `activationUrl` via `jsonfilter` e emite JSON para o modal de pareamento no navegador.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`json_escape`) e `jsonfilter`. Exit codes: `0` ok, `1` erro do CLI ou URL ausente, `3` CLI ausente.
- **Chamadores reais e ordem:** `speedify.sh:L1105` (`speedify-pairing`), chamada por `src/modules/speedify.js:L35` (`['speedify-pairing']`).
- **Auditoria de engenharia:**
  - **Segurança / logs (`L5B-P0-215` / higiene):** `L764` grava `stderr` em `/tmp/ark-speedify-activation.log` sem `umask 077` e sem timeout (`ark_run_limited`), além de nunca remover o arquivo temporário.
  - **Validação de URL (`L5B-P0-215` / defensivo):** Não valida se `$url` começa com `https://` antes de devolvê-la para `src/modules/speedify.js:L42,L44` (`href: url` e `window.open(url)` — embora venha do CLI local, validar `https://` impede `javascript:` caso a resposta seja adulterada).
  - **Escape JSON:** Corretamente escapado com `json_escape` (`L768`).
- **Confronto com upstream:** `speedify_cli activationcode` retorna JSON com `activationCode` e `activationUrl` (`https://my.speedify.com/activate?...`) conforme `support.speedify.com`.
- **Sugestão:** Validar prefixo `https://` em `$url`, aplicar timeout `ark_run_limited 15` e limpar log temporário:
  ```sh
  # Antes (L764-L768):
  out="$("$cli" activationcode 2>/tmp/ark-speedify-activation.log)" || { cat /tmp/ark-speedify-activation.log >&2; return 1; }
  ...
  [ -n "$url" ] || { echo 'Speedify nao retornou URL de ativacao.' >&2; return 1; }
  # Depois:
  out="$(ark_run_limited 15 "$cli" activationcode 2>/tmp/ark-speedify-activation.log)" || { cat /tmp/ark-speedify-activation.log >&2; rm -f /tmp/ark-speedify-activation.log; return 1; }
  rm -f /tmp/ark-speedify-activation.log
  case "$url" in https://*) ;; *) echo 'URL de ativacao Speedify invalida.' >&2; return 1 ;; esac
  ```
  Impacto: evita hang RPC, impede esquemas de URL não-HTTPS e limpa logs residuais.

---

### `speedify_user_json()` (`root/usr/lib/ark/modules/speedify.sh:L771-L784`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `speedify_cli show user` e retorna JSON com status de login, licença (`bytesAvailable == -1`), e-mail, plano e flag de equipe.
- **Contrato / forma correta de chamar:** Sem argumentos. Classificada como read-only (`speedify-user` em `common.sh:L3465`, sem `ark_mutation.lock`). Exit codes: `0` ok, `1` erro do CLI, `3` CLI ausente.
- **Chamadores reais e ordem:** `speedify.sh:L1108` (`speedify-user`), chamada por `src/modules/speedify.js:L49` (`['speedify-user']`).
- **Auditoria de engenharia:**
  - **P0 — Vazamento de PII em endpoint read-only (`L5B-P0-215`):** `L782-L783` emite `"email":"%s"` com o **e-mail completo sem máscara** além de `"email_masked"`, mesmo sendo um endpoint read-only e mesmo `src/modules/speedify.js:L56` exibindo exclusivamente `data.email_masked`!
  - **Timeout / log temporário:** `L775` executa `"$cli" show user` sem timeout (`ark_run_limited`) e deixa `/tmp/ark-speedify-user.log` persistindo em `/tmp`.
- **Confronto com upstream:** Campos `email`, `bytesAvailable` (`-1` = ilimitado/licenciado), `paymentType`, `isTeam` conferem com `speedify_cli show user` (`support.speedify.com`).
- **Sugestão:** Remover o campo `"email"` em texto claro (ou retornar apenas o valor mascarado), aplicar timeout e limpar `/tmp/ark-speedify-user.log`:
  ```sh
  # Antes (L782-L783):
  printf '{"logged_in":%s,"licensed":%s,"email":"%s","email_masked":"%s","bytesAvailable":"%s","paymentType":"%s","isTeam":"%s"}\n' \
      "$logged" "$licensed" "$(json_escape "$email")" "$(json_escape "$(speedify_mask_email "$email")")" ...
  # Depois:
  local masked; masked="$(speedify_mask_email "$email")"
  printf '{"logged_in":%s,"licensed":%s,"email_masked":"%s","bytesAvailable":"%s","paymentType":"%s","isTeam":"%s"}\n' \
      "$logged" "$licensed" "$(json_escape "$masked")" ...
  ```
  Impacto: elimina exposição desnecessária de PII no JSON de consulta.

---

### `speedify_autostart_set()` (`root/usr/lib/ark/modules/speedify.sh:L786-L799`) — Nota: B
- **O que faz e papel arquitetural:** Habilita ou desabilita a auto-recuperação do Speedify no boot (`equipe_dashboard.speedify.autostart` e `/etc/init.d/ark-speedify`), mantendo os inits oficiais `speedify` e `sfy-ws-auth` desabilitados para o ARK controlar o ciclo de vida.
- **Contrato / forma correta de chamar:** `speedify_autostart_set <1|on|true|enabled|0|off|false|disabled>`. Requer `ark_mutation.lock`. Imprime `1` ou `0`. Exit codes: `0` ok, `2` valor inválido.
- **Chamadores reais e ordem:** `speedify.sh:L1093` (`speedify-autostart`), chamada por `src/modules/speedify.js:L67` (`['speedify-autostart', desired]`).
- **Auditoria de engenharia:**
  - **Vazamento global (`L5B-P1-212`):** `L787` atribui `value=1`/`value=0` **sem declarar `local value`**!
  - **Armadilha de operador `&&`/`||` (`L793`):** `[ "$value" = 1 ] && /etc/init.d/ark-speedify enable >/dev/null 2>&1 || /etc/init.d/ark-speedify disable >/dev/null 2>&1` — se `$value = 1` mas `ark-speedify enable` retornar código != 0, o `||` executa `ark-speedify disable` imediatamente!
  - **Conformidade positiva:** `L790` limpa `user_disabled=0` e `user_removed` ao habilitar (`[AL-ARK-021]`).
- **Confronto com upstream:** `enable`/`disable` de `/etc/init.d/*` segue `/etc/rc.common` do OpenWrt.
- **Sugestão:** Declarar `local value` e substituir `&& ... || ...` por `if/else`:
  ```sh
  # Antes (L786-L794):
  speedify_autostart_set() {
      case "$1" in 1|on|true|enabled) value=1 ;; 0|off|false|disabled) value=0 ;; *) echo 'Valor invalido para auto recuperacao Speedify' >&2; return 2 ;; esac
      ...
      if [ -x /etc/init.d/ark-speedify ]; then
          [ "$value" = 1 ] && /etc/init.d/ark-speedify enable >/dev/null 2>&1 || /etc/init.d/ark-speedify disable >/dev/null 2>&1
      fi
  # Depois:
  speedify_autostart_set() {
      local value
      case "$1" in 1|on|true|enabled) value=1 ;; 0|off|false|disabled) value=0 ;; *) echo 'Valor invalido para auto recuperacao Speedify' >&2; return 2 ;; esac
      ...
      if [ -x /etc/init.d/ark-speedify ]; then
          if [ "$value" = 1 ]; then /etc/init.d/ark-speedify enable >/dev/null 2>&1 || true
          else /etc/init.d/ark-speedify disable >/dev/null 2>&1 || true
          fi
      fi
  ```
  Impacto: evita vazamento de `value` e impede `disable` acidental em caso de falha do `enable`.

---

### `speedify_recover_runtime()` (`root/usr/lib/ark/modules/speedify.sh:L801-L829`) — Nota: B
- **O que faz e papel arquitetural:** Sobe ou recupera o daemon Speedify conforme o modo efetivo (`internal` tem precedência sobre metadado antigo se `/usr/share/speedify/speedify` existir; senão `external` ou `ram`), registra status em `/tmp/ark-speedify-autostart.status` e inicia `sfy-ws-auth`.
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` runtime pronto, `1` falha/não suportado.
- **Chamadores reais e ordem:** `speedify.sh:L844` (`speedify_power_set 1` em background sem lock!), `L879` (`speedify_autostart_run`).
- **Auditoria de engenharia:**
  - **Flash wear (`L814-L815`):** Se `/etc/init.d/speedify` e `/usr/share/speedify/speedify` existirem, faz `uci set equipe_dashboard.speedify.install_mode='internal'` e `uci commit equipe_dashboard` **em todo boot/power-on**, mesmo quando `install_mode` já é `'internal'`!
  - **Bug no caso `already-running`:** `L807-L808` grava `already-running` em `/tmp/ark-speedify-autostart.status`, mas `L827` imediatamente sobrescreve com `ok` (tornando `L808` inútil).
  - **Ping sem uso do resultado (`L805`):** `ping -c 1 -W 1 1.1.1.1 || ping -c 1 -W 1 8.8.8.8 || true` — serve apenas como aquecimento/espera de ~1–2 s, mas não verifica se realmente há internet antes de tentar `speedify_install_ram`!
  - **Esperar CLI após `/etc/init.d/speedify start` (`L821`):** Não aguarda o daemon oficial responder a `version` antes de retornar `0`, podendo fazer o `show user` imediato em `speedify_power_set` (`L846`) retornar vazio e deixar o Speedify em standby incorretamente!
- **Confronto com upstream:** `/etc/init.d/speedify start` (procd) é assíncrono; o daemon leva 2–5 s para abrir o socket IPC do `speedify_cli`.
- **Sugestão:** Só commitar `install_mode='internal'` se diferente, e aguardar prontidão do CLI após `/etc/init.d/speedify start`:
  ```sh
  # Antes (L813-L816, L821):
  mode=internal
  uci -q set equipe_dashboard.speedify.install_mode='internal'
  uci commit equipe_dashboard
  ...
  internal|auto) [ -x /etc/init.d/speedify ] && /etc/init.d/speedify start >/dev/null 2>&1 || { echo internal-service-missing >/tmp/ark-speedify-autostart.status; return 1; } ;;
  # Depois:
  mode=internal
  if [ "$(uci -q get equipe_dashboard.speedify.install_mode 2>/dev/null || true)" != "internal" ]; then
      uci -q set equipe_dashboard.speedify=feature
      uci -q set equipe_dashboard.speedify.install_mode='internal'
      uci commit equipe_dashboard
  fi
  ...
  internal|auto)
      [ -x /etc/init.d/speedify ] && /etc/init.d/speedify start >/dev/null 2>&1 || { echo internal-service-missing >/tmp/ark-speedify-autostart.status; return 1; }
      local _w=0; cli="$(speedify_cli_path)"
      while [ "$_w" -lt 10 ] && [ -n "$cli" ]; do "$cli" version >/dev/null 2>&1 && break; sleep 1; _w=$((_w + 1)); done
      ;;
  ```
  Impacto: elimina escrita em Flash em cada boot e evita falha falsa de login por corrida de startup.

---

### `speedify_power_set()` (`root/usr/lib/ark/modules/speedify.sh:L831-L874`) — Nota: C
- **O que faz e papel arquitetural:** Liga (`1`) ou desliga (`0`) o Speedify (bloqueando em modo Satélite/AP); ao ligar, limpa `user_disabled`, marca `desired_state='connected'` e dispara recuperação + auto-conexão em subshell background; ao desligar, grava `desired_state='disconnected'` e encerra o runtime.
- **Contrato / forma correta de chamar:** `speedify_power_set <1|on|true|enabled|0|off|false|disabled>`. Requer `ark_mutation.lock`, `common.sh` (`ark_is_satellite_or_ap`, `ark_clear_feature_user_disabled`). Imprime `starting` ou `stopped`. Exit codes: `0` ok, `2` AP/Satélite ou valor inválido.
- **Chamadores reais e ordem:** `speedify.sh:L1096` (`speedify-power`), chamada por `src/modules/speedify.js:L127,L430` (`['speedify-power', desired]`).
- **Auditoria de engenharia:**
  - **P1 — Corrida sem lock em subshell background (`L5B-P1-213`):** `L843-L863` executa `speedify_recover_runtime` + `speedify_cli_action connect` + `uci commit equipe_dashboard` em background (`&`), **depois** que `equipe-dashboard-control` libera `ark_mutation.lock` ao receber `return 0` em `L865`! Se o usuário clicar novamente ou outra mutação ocorrer, há condição de corrida direta em UCI, rede e firewall!
  - **P1 — Assimetria `[AL-ARK-021]` (`L5B-P1-213`):** No ramo `value=1` (`L839`), chama `ark_clear_feature_user_disabled speedify` corretamente ANTES de subir o daemon, mas no ramo `value=0` (`L867-L873`), **não grava `equipe_dashboard.speedify.user_disabled='1'`**!
  - **Vazamento global (`L5B-P1-212`):** `L837` atribui `value=1`/`value=0` sem declarar `local value`!
  - **Blindagem Satélite/AP:** `L833-L836` bloqueia corretamente com exit code `2` (coberto por `tests/test_satellite_shield.py:L27-L33`).
- **Confronto com upstream:** Segue arquitetura de operações assíncronas para evitar timeout XHR no LuCI (`uhttpd` timeout padrão 60 s), porém precisa serialização via lock próprio no job background.
- **Sugestão:** Declarar `local value`, gravar `user_disabled='1'` ao desligar (`value=0`) e adquirir `ark_acquire_mutation_lock` (ou usar `serialized-job.sh`) dentro do subshell background:
  ```sh
  # Antes (L832, L867-L869):
  local cli user_out bytes_avail user_email
  ...
  uci -q set equipe_dashboard.speedify=feature
  uci -q set equipe_dashboard.speedify.desired_state='disconnected'
  uci commit equipe_dashboard
  # Depois:
  local value cli user_out bytes_avail user_email
  ...
  uci -q set equipe_dashboard.speedify=feature
  uci -q set equipe_dashboard.speedify.desired_state='disconnected'
  uci -q set equipe_dashboard.speedify.user_disabled='1'
  uci commit equipe_dashboard
  ```
  Impacto: cumpre `[AL-ARK-021]` simetricamente, elimina vazamento de `value` e evita corridas de mutação.

---

### `speedify_autostart_run()` (`root/usr/lib/ark/modules/speedify.sh:L876-L882`) — Nota: A
- **O que faz e papel arquitetural:** Entrypoint de boot chamado por `/etc/init.d/ark-speedify`: só recupera o runtime e conecta se `autostart=1` e `desired_state=connected`.
- **Contrato / forma correta de chamar:** Sem argumentos. Executa sob `ark_mutation.lock` quando chamada via `equipe-dashboard-control speedify-autostart-run`. Exit codes: `0` ou falha de `speedify_recover_runtime`.
- **Chamadores reais e ordem:** `speedify.sh:L1102` (`speedify-autostart-run`), invocada por `root/etc/init.d/ark-speedify:L10` (após `sleep 25`).
- **Auditoria de engenharia:** POSIX limpo, respeita `autostart` e `desired_state`. Ponto menor: não checa `user_disabled=1` nem `ark_is_satellite_or_ap` explicitamente (embora `speedify_recover_runtime` chame `speedify_supported`, que já bloqueia Satélite/AP), e em `L880` silencia erro de `connect` com `|| true` enquanto `/tmp/ark-speedify-autostart.status` permanece `ok`.
- **Confronto com upstream:** Integrada ao `rc.common` (`START=98` em `root/etc/init.d/ark-speedify`).
- **Sugestão:** Checar `user_disabled != 1` antes de subir no boot e refletir falha de `connect` em `/tmp/ark-speedify-autostart.status`:
  ```sh
  # Antes (L877-L880):
  [ "$(uci -q get equipe_dashboard.speedify.autostart || printf 0)" = 1 ] || { echo disabled >/tmp/ark-speedify-autostart.status; return 0; }
  [ "$(uci -q get equipe_dashboard.speedify.desired_state || true)" = connected ] || { echo inactive >/tmp/ark-speedify-autostart.status; return 0; }
  speedify_recover_runtime || return $?
  speedify_cli_action connect >/tmp/ark-speedify-autoconnect.log 2>&1 || true
  # Depois:
  [ "$(uci -q get equipe_dashboard.speedify.user_disabled 2>/dev/null || printf 0)" != 1 ] || { echo user-disabled >/tmp/ark-speedify-autostart.status; return 0; }
  ...
  speedify_cli_action connect >/tmp/ark-speedify-autoconnect.log 2>&1 || echo connect-failed >/tmp/ark-speedify-autostart.status
  ```
  Impacto: honra `user_disabled` no boot e dá visibilidade de falha na auto-conexão.

---

### `speedify_cli_path()` (`root/usr/lib/ark/modules/speedify.sh:L884-L891`) — Nota: C
- **O que faz e papel arquitetural:** Resolve o caminho executável do cliente CLI `speedify_cli` (instalação interna, wrapper externo `/etc/ark-router/speedify-cli`, wrapper RAM `/tmp/ark-speedify-cli`, ou `PATH`).
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime caminho do binário CLI em `stdout` (vazio se ausente). Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L523,L558,L670,L762,L773,L806,L845,L870,L946,L956,L1021,L1028,L1037,L1043`; `root/usr/lib/ark/modules/ezsetup.sh:L1250,L2089`.
- **Auditoria de engenharia:**
  - **P1 — Fallback errado para o binário do DAEMON (`which speedify`) + `which` não-POSIX (`L5B-P1-215`):** `L889` executa `p="$(which speedify_cli 2>/dev/null || which speedify 2>/dev/null || true)"`! Se `speedify_cli` não estiver no `PATH` mas `/usr/bin/speedify` (o **daemon**) estiver, `speedify_cli_path()` retorna o daemon como se fosse o CLI, fazendo todas as chamadas `"$cli" -s state`, `"$cli" show user` e `"$cli" connect` falharem ou dispararem instâncias indevidas do daemon! Além disso, `which` não é POSIX (usar `command -v`).
  - **Exit code:** Quando nenhum binário existe, chega ao fim da função sem `return 1` (exit code depende do último `if`, sendo `0` em alguns casos).
- **Confronto com upstream:** No pacote Speedify OpenWrt (`support.speedify.com`), `/usr/share/speedify/speedify` é o daemon e `/usr/share/speedify/speedify_cli` é o binário de controle CLI.
- **Sugestão:** Remover o fallback para `speedify` (daemon), trocar `which` por `command -v` e retornar `1` explicitamente quando ausente:
  ```sh
  # Antes (L889-L890):
  p="$(which speedify_cli 2>/dev/null || which speedify 2>/dev/null || true)"
  if [ -n "$p" ] && [ -x "$p" ]; then printf '%s' "$p"; return 0; fi
  # Depois:
  p="$(command -v speedify_cli 2>/dev/null || true)"
  if [ -n "$p" ] && [ -x "$p" ]; then printf '%s' "$p"; return 0; fi
  return 1
  ```
  Impacto: impede invocação acidental do daemon no lugar do CLI e melhora portabilidade POSIX.

---

### `speedify_runtime_running()` (`root/usr/lib/ark/modules/speedify.sh:L893-L893`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se o daemon `speedify` está em execução (modo extraído via `-d` ou modo nativo via nome exato `-x speedify`).
- **Contrato / forma correta de chamar:** Sem argumentos. Exit codes: `0` rodando, `1` parado.
- **Chamadores reais e ordem:** `speedify.sh:L524,L689,L711,L945`; `root/usr/lib/ark/modules/ezsetup.sh:L1251,L2090`.
- **Auditoria de engenharia:** One-liner POSIX limpa; `pgrep -f '/speedify -d'` + `pgrep -x 'speedify'` evita falso positivo em scripts com `speedify` no nome (ex.: `speedify.sh` ou `equipe-dashboard-control speedify-status`).
- **Confronto com upstream:** Compatível com BusyBox `pgrep` / `procps` no OpenWrt.

---

### `speedify_supported()` (`root/usr/lib/ark/modules/speedify.sh:L895-L906`) — Nota: B
- **O que faz e papel arquitetural:** Determina se o roteador suporta Speedify: exige modo Roteador Mestre (bloqueia Satélite/AP), CPU `aarch64` ou `x86_64`, e >= 160 MB de RAM (`MemTotal >= 160000` KB).
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`ark_is_satellite_or_ap`). Exit codes: `0` suportado, `1` não suportado.
- **Chamadores reais e ordem:** `speedify.sh:L69,L284,L317,L340,L464,L527,L803`; `root/usr/lib/ark/modules/ezsetup.sh:L1249`.
- **Auditoria de engenharia:**
  - **POSIX / segurança numérica (`L903-L904`):** `local mem_kb="$(awk ...)"` (SC2155 — `L5B-P2-204`); se `/proc/meminfo` estiver ilegível ou retornar vazio (ex. sandbox sem `/proc`), `awk` sai com `0` e saída vazia (não dispara `|| echo 0`), fazendo `[ "$mem_kb" -ge 160000 ]` falhar com erro sintático no `ash`! Além disso ignora `${ARK_ROOT}` (`L5B-P2-206`).
- **Confronto com upstream:** Embora `get.speedify.com` também publique builds ARMv7 (`arm_cortex-a7/a9/a15`), restringir no ARK a `aarch64`/`x86_64` + >= 160 MB RAM é uma decisão de capacidade conservadora válida para evitar OOM em roteadores 32-bit de pouca RAM.
- **Sugestão:** Separar declaração `local mem_kb`, sanitizar inteiro e suportar `${ARK_ROOT}`:
  ```sh
  # Antes (L903-L904):
  local mem_kb="$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
  [ "$mem_kb" -ge 160000 ] || return 1
  # Depois:
  local mem_kb mem_f="${ARK_ROOT:-}/proc/meminfo"
  [ -r "$mem_f" ] || mem_f="/proc/meminfo"
  mem_kb="$(awk '/MemTotal:/ {print $2; exit}' "$mem_f" 2>/dev/null || echo 0)"
  case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
  [ "$mem_kb" -ge 160000 ] || return 1
  ```
  Impacto: evita erro sintático aritmético e melhora testabilidade em `ARK_ROOT`.

---

### `speedify_external_target()` (`root/usr/lib/ark/modules/speedify.sh:L908-L918`) — Nota: C
- **O que faz e papel arquitetural:** Procura um diretório de armazenamento externo (`/opt`, `/mnt/sda1`, `/mnt/usb`, `/mnt/sdb1`, `/mnt/mmcblk0p1`) com espaço livre >= `min_internal_kb` (22 MB) para instalação externa do Speedify.
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime caminho encontrado em `stdout`; exit code `0` encontrado, `1` nenhum.
- **Chamadores reais e ordem:** `speedify.sh:L286` (`speedify_install_external`), `L309` (`speedify_start_external_saved`), `L345` (`speedify_install_auto_safe`), `L933` (`speedify_storage_json`).
- **Auditoria de engenharia:**
  - **P1 — Não verifica se o diretório está montado em `/proc/mounts` (`L5B-P1-215`):** `L911-L915` testa apenas `[ -d "$mp" ]` e `df -k "$mp"`. Se `/opt` existir na Flash interna (comum em imagens com Entware/Docker/pacotes) ou `/mnt/sda1` for uma pasta vazia não montada no rootfs, `df -k` mede o espaço livre do `/overlay` e **elege a Flash interna como "armazenamento externo"**! Adicionalmente, `L913` (`[ "$mp" = /overlay ] && continue`) é código morto porque `/overlay` sequer está na lista de `L911`!
  - **Bug de quebra de linha no BusyBox `df`:** `L914` usa `df -k "$mp" | awk 'NR==2{print $4}'` sem `-P` (pode quebrar linha em `/dev/mmcblk0p1`).
- **Confronto com upstream:** No OpenWrt (`openwrt.org/docs/guide-user/storage/fstab`), pontos externos montados constam na coluna `$2` de `/proc/mounts` com filesystem distinto de `overlay`/`squashfs`/`tmpfs`.
- **Sugestão:** Exigir que `$mp` seja ponto de montagem real em `/proc/mounts` com filesystem de disco (excluindo `overlay`, `squashfs`, `jffs2`, `ubifs`, `tmpfs`) e usar `df -Pk`:
  ```sh
  # Antes (L911-L916):
  for mp in /opt /mnt/sda1 /mnt/usb /mnt/sdb1 /mnt/mmcblk0p1; do
      [ -d "$mp" ] || continue
      [ "$mp" = /overlay ] && continue
      avail="$(df -k "$mp" 2>/dev/null | awk 'NR==2{print $4}')"
      [ -n "$avail" ] && [ "$avail" -ge "$need" ] && { printf '%s' "$mp"; return 0; }
  done
  # Depois:
  for mp in /opt /mnt/sda1 /mnt/usb /mnt/sdb1 /mnt/mmcblk0p1; do
      [ -d "$mp" ] || continue
      awk -v m="$mp" '$2 == m && $3 !~ /^(overlay|squashfs|jffs2|tmpfs|ramfs)$/ {found=1} END{exit !found}' /proc/mounts 2>/dev/null || continue
      avail="$(df -Pk "$mp" 2>/dev/null | awk 'NR==2{print $4}')"
      case "$avail" in ''|*[!0-9]*) continue ;; esac
      [ "$avail" -ge "$need" ] && { printf '%s' "$mp"; return 0; }
  done
  ```
  Impacto: impede que o modo externo grave ~25 MB na Flash interna e corrige `df` em dispositivos de nome longo.

---

### `speedify_storage_json()` (`root/usr/lib/ark/modules/speedify.sh:L920-L941`) — Nota: B
- **O que faz e papel arquitetural:** Emite o fragmento JSON `"storage":{...}` com espaço livre/total em `/overlay` e `/tmp`, limiares mínimos, viabilidade `internal`/`external`/`ram` e modo recomendado.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`json_escape`). Imprime fragmento de propriedade JSON (sem chaves externas `{}`). Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L552` (`speedify_status_json`), `root/usr/lib/ark/modules/ezsetup.sh:L1307` (`feature_json speedify`).
- **Auditoria de engenharia:**
  - **Performance / BusyBox `df`:** `L922-L925` chama `df -k /overlay` 2× e `df -k /tmp` 2× (4 forks onde 2 bastam) e sem `-P` (`df -Pk`).
  - **Sanitização numérica:** Se `min_internal_kb` na UCI contiver texto não numérico, `L930` falha em `[ -ge ]` e `L939` emite JSON inválido em `"need_internal_kb":%s`.
  - Herda `L5B-P1-215` de `speedify_external_target()` (pode recomendar `external` em `/opt` na flash) e `L5B-P2-206` (ignora `ARK_ROOT`).
- **Confronto com upstream:** `df -Pk` garante formato POSIX de 1 linha em BusyBox/OpenWrt.
- **Sugestão:** Reduzir para 2 chamadas `df -Pk` e validar inteiros antes de comparar/emitir JSON:
  ```sh
  # Antes (L922-L929):
  overlay_avail="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
  overlay_total="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')"
  ...
  # Depois:
  set -- $(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $2, $4}')
  overlay_total="${1:-0}"; overlay_avail="${2:-0}"
  set -- $(df -Pk /tmp 2>/dev/null | awk 'NR==2{print $2, $4}')
  tmp_total="${1:-0}"; tmp_avail="${2:-0}"
  case "$need_internal" in ''|*[!0-9]*) need_internal=22000 ;; esac
  case "$need_ram" in ''|*[!0-9]*) need_ram=80000 ;; esac
  ```
  Impacto: corta 2 forks por chamada de `features` e garante JSON válido.

---

### `speedify_state_value()` (`root/usr/lib/ark/modules/speedify.sh:L943-L951`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o estado atual do Speedify (`STOPPED`, `unavailable`, `CONNECTED`, `CONNECTING`, `LOGGED_IN`, `unknown`) consultando `speedify_cli -s state`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `jsonfilter`. Imprime estado em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L535` (`speedify_status_json`), `root/usr/lib/ark/modules/ezsetup.sh:L1254` (`feature_json speedify`).
- **Auditoria de engenharia:** POSIX limpo (`local cli out state`), retorna rápido `STOPPED` quando o daemon não roda. Ponto menor: `L948` chama `"$cli" -s state` sem timeout (`ark_run_limited 4`) — se o daemon travar, pode bloquear o endpoint `features` do dashboard inteiro!
- **Confronto com upstream:** `speedify_cli -s state` retorna `{"state":"CONNECTED"}` (ou estado equivalente) na CLI oficial (`support.speedify.com/article/563-speedify-command-line-interface`).
- **Sugestão:** Envolver `"$cli" -s state` com `ark_run_limited 4`:
  ```sh
  # Antes (L948):
  out="$("$cli" -s state 2>/dev/null || true)"
  # Depois:
  out="$(ark_run_limited 4 "$cli" -s state 2>/dev/null || true)"
  ```
  Impacto: protege o dashboard de congelamento caso o daemon Speedify entre em deadlock IPC.

---

### `speedify_uninstall()` (`root/usr/lib/ark/modules/speedify.sh:L953-L1009`) — Nota: D
- **O que faz e papel arquitetural:** Desinstala completamente o Speedify: para daemons/serviços, remove pacotes (`opkg`/`apk`), apaga arquivos em armazenamento externo, `/usr/share/speedify`, `/etc/speedify`, `/etc/ark-router/speedify`, `/tmp`, symlinks em `/lib*`, limpa rede/firewall, restaura `mwan3`, remove seção UCI e reinicia `rpcd`/`uhttpd` em background.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Imprime `uninstalled`. Exit code `0`.
- **Chamadores reais e ordem:** `speedify.sh:L1099` (`speedify-uninstall`), chamada por `src/modules/speedify.js:L200` (`['speedify-uninstall']`).
- **Auditoria de engenharia:**
  - **P0 — Destruição do snapshot `saved_*` sem restaurar IPv6/delegação das WANs (`L5B-P0-216`):** `speedify_prepare_wans()` (`L485-L494`) salvou `equipe_dashboard.speedify.saved_${iface}_delegate` e `saved_${iface}_ipv6` antes de zerar IPv6/delegate em `wan..wan4`. `speedify_uninstall()` **nunca lê nem restaura esses valores** e em `L995` executa `uci -q delete equipe_dashboard.speedify`, destruindo o snapshot e deixando o IPv6 permanentemente desligado nas WANs!
  - **P1 — `rm -rf` sem validação de `$ext_target` + remoção indiscriminada de symlinks `/lib/ld-linux-*` + `opkg remove --autoremove` (`L5B-P1-214`):**
    1. `L973-L974`: `[ -n "$ext_target" ] && rm -rf "$ext_target/ark-router/speedify-root"` não valida `$ext_target` (se corrompido ou `/`, tenta apagar `/ark-router/speedify-root`).
    2. `L985-L988`: remove `/lib/aarch64-linux-gnu`, `/lib/ld-linux-aarch64.so.1`, `/lib/x86_64-linux-gnu`, `/lib64/ld-linux-x86-64.so.2` apenas checando `[ -L ... ]`, **sem verificar se o alvo do symlink (`readlink`) aponta para `speedify`** — pode quebrar outros runtimes glibc instalados no sistema!
    3. `L965`: `opkg remove --autoremove luci-app-speedify speedify` pode remover dependências compartilhadas (`kmod-tun`, `ca-bundle`, `libopenssl3`) usadas por WireGuard, OpenVPN ou HTTPS do painel!
  - **Herança `L5B-P0-213`:** `L991` chama `speedify_clean_runtime_network()`, que deixa a regra `@forwarding` `lan -> speedify` órfã no firewall.
  - **Não define `user_removed=1`:** Embora apague `equipe_dashboard.speedify`, isso é ok para reinstalação limpa, porém se `speedify` ainda existir na ROM squashfs, `installed speedify` voltará a dar `true` após desinstalar.
- **Confronto com upstream:** `opkg remove --autoremove` remove automaticamente qualquer pacote instalado como dependência automática sem dependentes declarados no banco opkg (mesmo quando utilizado manualmente por scripts ARK como `kmod-tun`).
- **Sugestão:** Restaurar `saved_${iface}_delegate`/`saved_${iface}_ipv6` antes de deletar `equipe_dashboard.speedify`, remover `--autoremove` em `L965`, validar `$ext_target` e verificar destino dos symlinks `/lib*` antes de removê-los:
  ```sh
  # Antes (L965, L985-L988, L994-L996):
  opkg remove --autoremove luci-app-speedify speedify >/dev/null 2>&1 || true
  ...
  [ -L /lib/aarch64-linux-gnu ] && rm -f /lib/aarch64-linux-gnu
  ...
  uci -q delete equipe_dashboard.speedify
  uci commit equipe_dashboard
  # Depois:
  opkg remove luci-app-speedify speedify >/dev/null 2>&1 || true
  ...
  local _lnk _tgt
  for _lnk in /lib/aarch64-linux-gnu /lib/ld-linux-aarch64.so.1 /lib/x86_64-linux-gnu /lib64/ld-linux-x86-64.so.2; do
      [ -L "$_lnk" ] || continue
      _tgt="$(readlink "$_lnk" 2>/dev/null || true)"
      case "$_tgt" in *speedify*) rm -f "$_lnk" ;; esac
  done
  # Restaurar snapshot saved_* de IPv6/delegate nas WANs antes de apagar equipe_dashboard.speedify
  local _if _sd _si _net_chg=0
  for _if in wan wan2 wan3 wan4; do
      _sd="$(uci -q get "equipe_dashboard.speedify.saved_${_if}_delegate" 2>/dev/null || true)"
      _si="$(uci -q get "equipe_dashboard.speedify.saved_${_if}_ipv6" 2>/dev/null || true)"
      if [ -n "$_sd" ]; then
          [ "$_sd" = "__unset__" ] && uci -q delete "network.${_if}.delegate" || uci -q set "network.${_if}.delegate=$_sd"
          _net_chg=1
      fi
      if [ -n "$_si" ]; then
          [ "$_si" = "__unset__" ] && uci -q delete "network.${_if}.ipv6" || uci -q set "network.${_if}.ipv6=$_si"
          _net_chg=1
      fi
  done
  [ "$_net_chg" = 1 ] && { uci commit network; /etc/init.d/network reload >/dev/null 2>&1 || true; }
  uci -q delete equipe_dashboard.speedify
  uci commit equipe_dashboard
  ```
  Impacto: restaura conformidade estrita de preservação de estado (`saved_*`), protege `kmod-tun`/bibliotecas glibc e fecha risco de `rm -rf`.

---

### `handle_speedify()` (`root/usr/lib/ark/modules/speedify.sh:L1013-L1122`, entrypoint `L1124-L1126`) — Nota: D
- **O que faz e papel arquitetural:** Dispatcher unificado para os 19 comandos `speedify*` e `rpc-disconnect-test` (`speedify-bypass-service`, `speedify-bypass-master`, `speedify-adapter-priority`, `speedify-adapter-rate`, `speedify-status`, `rpc-disconnect-test`, `speedify-install`, `speedify-install-mode`, `speedify-save-config`, `speedify-prepare`, `speedify-autostart`, `speedify-power`, `speedify-uninstall`, `speedify-autostart-run`, `speedify-pairing`, `speedify-user`, `speedify`, `speedify-connect`, `speedify-disconnect`).
- **Contrato / forma correta de chamar:** `handle_speedify <action> [args...]`. Requer `common.sh`, `logging.sh`, `validation.sh` (já carregados no topo do arquivo) e `ark_mutation.lock` para comandos mutantes. Exit codes: `0` ok, `1` erro/desconhecido, `2` validação, `3` CLI indisponível/falha.
- **Chamadores reais e ordem:**
  - `root/usr/sbin/equipe-dashboard-control:L312` (`speedify*|rpc-disconnect-test`).
  - `root/usr/lib/ark/modules/ezsetup.sh:L378,L380` (`handle_speedify speedify-connect|speedify-disconnect`).
  - `speedify.sh:L1124-L1126` (execução direta como CLI standalone).
  - `src/modules/speedify.js`: `L9,L109` (`speedify-prepare`), `L24,L111` (`speedify-install-mode`), `L29` (`speedify-save-config`), `L35` (`speedify-pairing`), `L49` (`speedify-user`), `L67` (`speedify-autostart`), `L127,L430` (`speedify-power`), `L145` (`speedify`), `L152` (`speedify-bypass-service`), `L170` (`speedify-bypass-master`), `L183` (`speedify-adapter-priority`), `L186` (`speedify-adapter-rate`), `L200` (`speedify-uninstall`). Argumentos UI -> backend na ordem correta.
- **Auditoria de engenharia:**
  - **P0 — Bypass de validação em `speedify-adapter-rate` (`L1042`, `L5B-P0-214`):** `for rate in "$3" "$4"; do case "$rate" in unlimited|[0-9]*) ;; *) echo 'Limite invalido' >&2; exit 2 ;; esac; done` — o padrão glob `[0-9]*` em `case` **aceita qualquer string começando com um dígito** (ex.: `0 --debug`, `100abc`, `1;touch /tmp/x`), permitindo injeção de argumentos arbitrários no `speedify_cli`! (Além disso, se `$3` ou `$4` estiverem vazios, falha; mas `100foo` passa!).
  - **P1 — `exit` em vez de `return` + nenhuma variável `local` (`L5B-P1-212`):** `handle_speedify()` é função de biblioteca carregada com `source` por `equipe-dashboard-control` e `ezsetup.sh`, mas chama `exit 1/2/3` em 15 pontos (matando o processo chamador em vez de retornar código de erro!) e não declara nenhuma variável `local` (`action`, `cli`, `rate`, `mode`, `status`, `log`, `_probe_pid` vazam para o escopo global; em `L1030`, `action=enable` sobrescreve o próprio `action` de `L1014`!).
  - **P1 — Corrida TOCTOU e mutação sem lock em `speedify-install` / `speedify-install-mode` (`L1063-L1085`, `L5B-P1-213`):** (a) Check-then-write não-atômico em `/tmp/equipe-dashboard-install-speedify.status` (`[ "$(cat "$status")" != running ]` seguido de `echo running > "$status"`). (b) A instalação inteira roda em subshell background (`&`) **após** `equipe-dashboard-control` liberar `ark_mutation.lock`, permitindo sobreposição de instalações e mutações UCI/rede concorrentes!
  - **P1 — Falso positivo em `speedify-bypass-master` (`L1031`) e `cli` não verificado em `speedify-adapter-*` (`L1037,L1043`, `L5B-P1-215`):**
    1. `L1031`: `"$cli" streamingbypass service "$action" || "$cli" streamingbypass "$2" || true; echo ok` — o `|| true` faz retornar `ok` e exit 0 mesmo se ambos os comandos falharem!
    2. `L1037` e `L1043`: executam `"$(speedify_cli_path)" adapter ...` sem checar se `speedify_cli_path` retornou caminho válido e executável (se ausente, executa `"" adapter ...`).
  - **P2 — Acoplamento e avisos shellcheck (`L5B-P2-204`, `L5B-P2-205`):**
    1. `L1049-L1062` (`rpc-disconnect-test`): recurso Dual-WAN genérico (`ark-probe-disconnect`) embutido em `speedify.sh` (protegido por `dev_mode=1`, e `ark-probe-disconnect:L87-L91` valida `$TARGET`, `$PORT`, `$INTERVAL_MS` antes de rodar — mas o cliente `ark-probe-disconnect` exige `python3`, ausente na maioria dos OpenWrt embarcados, e `L1057` deixa um processo `sleep 15` órfão em background mesmo quando o probe termina em < 15 s!).
    2. `L1067` e `L1082`: `echo done >"$status"` gera warning SC1010 (usar `echo 'done'`).
- **Confronto com upstream:** `speedify_cli adapter priority <id> <automatic|always|secondary|backup|never>`, `speedify_cli adapter ratelimit <id> <bps|unlimited> <bps|unlimited>` e `speedify_cli streamingbypass` conferem com `support.speedify.com/article/563-speedify-command-line-interface`.
- **Sugestão:** Declarar todas as variáveis `local`, trocar todos `exit` por `return` (mantendo `exit $?` apenas no entrypoint `L1125`), corrigir validação estrita de `rate`, checar `cli` em `adapter-*`, remover `|| true` em `speedify-bypass-master` e serializar instalação com lock:
  ```sh
  # Antes (L1013-L1016, L1031, L1037, L1042-L1043):
  handle_speedify() {
      action="$1"
      [ -n "$action" ] || { echo "Uso: $0 <comando> [args...]" >&2; exit 1; }
      ...
      "$cli" streamingbypass service "$action" >/dev/null 2>&1 || "$cli" streamingbypass "$2" >/dev/null 2>&1 || true
      echo ok
      ...
      "$(speedify_cli_path)" adapter priority "$2" "$3" >/dev/null 2>&1 || { echo 'Falha ao salvar prioridade' >&2; exit 3; }
      ...
      for rate in "$3" "$4"; do case "$rate" in unlimited|[0-9]*) ;; *) echo 'Limite invalido' >&2; exit 2 ;; esac; done
      "$(speedify_cli_path)" adapter ratelimit "$2" "$3" "$4" >/dev/null 2>&1 || { echo 'Falha ao salvar limite' >&2; exit 3; }
  # Depois:
  handle_speedify() {
      local action="$1" cli rate mode status log _probe_pid sub_act
      [ -n "$action" ] || { echo "Uso: $0 <comando> [args...]" >&2; return 1; }
      ...
      "$cli" streamingbypass service "$sub_act" >/dev/null 2>&1 || "$cli" streamingbypass "$2" >/dev/null 2>&1 || { echo 'Falha ao alterar Bypass geral' >&2; return 3; }
      echo ok
      ...
      cli="$(speedify_cli_path)"; [ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify indisponivel' >&2; return 3; }
      "$cli" adapter priority "$2" "$3" >/dev/null 2>&1 || { echo 'Falha ao salvar prioridade' >&2; return 3; }
      ...
      for rate in "$3" "$4"; do
          case "$rate" in
              unlimited) ;;
              ''|*[!0-9]*) echo 'Limite invalido' >&2; return 2 ;;
          esac
      done
      cli="$(speedify_cli_path)"; [ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify indisponivel' >&2; return 3; }
      "$cli" adapter ratelimit "$2" "$3" "$4" >/dev/null 2>&1 || { echo 'Falha ao salvar limite' >&2; return 3; }
  ```
  Impacto: fecha bypass de validação de taxa, evita matar processos chamadores (`ezsetup.sh`), elimina falsos positivos e melhora robustez sob concorrência.

---

## Achados

**Totais (Parte 2 — `L5B-*-2xx`):** **16 P0** (`L5B-P0-201`..`L5B-P0-216`) | **15 P1** (`L5B-P1-201`..`L5B-P1-215`) | **6 P2** (`L5B-P2-201`..`L5B-P2-206`) — **37 achados**.

| ID | Sev | arquivo:linhas | resumo | referência |
| :--- | :---: | :--- | :--- | :--- |
| `L5B-P0-201` | **P0** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L15-L44,L186,L959` | Endpoints read-only (`get-led-hardware-info`, exposto em `/usr/libexec/ark-theme-ro` no bloco `read` de `ark-theme.json`, e `get-led-status`) chamam `cleanup_orphan_leds()`, executando `uci delete`, `uci commit system` (flash wear) e `/etc/init.d/led restart` sem `ark_mutation.lock` — quebra de isolamento `P0-SEC-02`. | `root/usr/libexec/ark-theme-ro:L6`; `root/usr/share/rpcd/acl.d/ark-theme.json:L4-L8`; `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/led` |
| `L5B-P0-202` | **P0** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L26-L39,L774-L776` | Deslocamento de índice ao deletar seções UCI anônimas `@led[N]` em loop crescente (`cleanup_orphan_leds` e `set_led_preset default`), pulando/deletando seções erradas; somado à ausência de `${ARK_ROOT}`, regex BRE em `grep -q " $sysfs "` e remoção definitiva de LEDs válidos ausentes no coldboot. | `https://raw.githubusercontent.com/openwrt/openwrt/main/package/base-files/files/etc/init.d/led` (`L90`); `https://openwrt.org/docs/guide-user/base-system/led_configuration` |
| `L5B-P0-203` | **P0** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L214` | Bug tipográfico `s/_r$/_b/` em vez de `s/_r$/_g/` em `get_led_hardware_info()`, fazendo `g_base` apontar para o LED azul e corrompendo a detecção/ocultação de trios RGB discretos `*_r/*_g/*_b`. | `https://docs.kernel.org/leds/leds-class.html` (`Documentation/leds/leds-class.rst`, `v6.12`) |
| `L5B-P0-204` | **P0** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L553-L557,L622-L636,L672-L674` | Em `set_led_rgb_color()`: no fallback, grava bytes já permutados por `multi_index` em `color_red`/`color_green`/`color_blue`, causando dupla permutação pelo `led_color_set()` do OpenWrt após reboot; no caminho ativo (`led.sh`), mascara falha de `ark_led_apply_preset` (sempre retorna `success:true`) e emite `cur_eff`/`cur_spd` sem `json_escape`. | `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/led` (`led_color_set`, `L6-L34`); `https://docs.kernel.org/leds/leds-class-multicolor.html` (`v6.12`) |
| `L5B-P0-205` | **P0** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L1260` | `system_hardware_auto_tune()` procura `.dl_kbps`/`.ul_kbps` inexistentes em `equipe_devices` em vez de chamar `ark_has_active_device_limits()` (`limit_enabled`/`limit_down`/`limit_up`), ativando `flow_offloading=1`/`flow_offloading_hw=1` e contornando limites de banda ativos por dispositivo. | `root/usr/lib/ark/common.sh:L1937-L1951`; `root/usr/lib/ark/modules/devices.sh:L804-L806` |
| `L5B-P0-206` | **P0** | `root/usr/lib/ark/modules/storage_wol.sh:L568,L581,L587,L602` | Em `ksmbd-user-action`, senha SMB é passada em texto claro via `-p "$upass"` em `argv` (exposta em `/proc/<pid>/cmdline`), `\|\| true` mascara falha de `ksmbd.adduser`, e `grep -v "^${uname}:"` trata `.` (permitido em `uname`) como curinga BRE apagando contas de terceiros em `/etc/ksmbd/ksmbdpwd.db`. | `https://raw.githubusercontent.com/cifsd-team/ksmbd-tools/master/adduser/user_admin.c` (`L27-L58`); `https://raw.githubusercontent.com/cifsd-team/ksmbd-tools/master/adduser/adduser.c` (`L27-L67`) |
| `L5B-P0-207` | **P0** | `root/usr/lib/ark/modules/storage_wol.sh:L704-L734` | `ksmbd-disk-action checkfs` não para o `ksmbd`, ignora falha de `umount` (`\|\| true`) e executa `e2fsck`/`fsck.exfat`/`fsck.fat` sobre filesystem potencialmente montado RW (corrupção de dados); além disso usa `fsck.exfat -r` (modo interativo), travando ou abortando sob RPC sem TTY. | `https://raw.githubusercontent.com/exfatprogs/exfatprogs/master/manpages/fsck.exfat.8` (`-r` vs `-p`) |
| `L5B-P0-208` | **P0** | `root/usr/lib/ark/modules/storage_wol.sh:L666-L692` | `ksmbd-disk-action benchmark` testa apenas `[ -d "$mp" ]` (sem confirmar montagem em `/proc/mounts`), podendo gravar 32 MB com `dd conv=fsync` diretamente na Flash interna (`/overlay`) quando `/mnt/$bname` existe sem disco montado, e mascara erros de `dd` com `\|\| true` retornando `"status":"ok"`. | `https://openwrt.org/docs/guide-user/storage/fstab` |
| `L5B-P0-209` | **P0** | `root/usr/lib/ark/modules/storage_wol.sh:L466-L475,L849` | `wol-target-save` executa `uci delete equipe_devices.dev_${suf}`, apagando toda a seção legada do dispositivo em vez de apenas chaves WoL; e `ksmbd-control disable` não persiste `equipe_dashboard.ksmbd.user_disabled=1`, violando `[AL-ARK-021]`. | `.agents/rules/00-aprendizados-ativos.md` (`AL-ARK-021`); `root/usr/lib/ark/modules/storage_wol.sh:L449,L865` |
| `L5B-P0-210` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L48-L65,L165-L171` | `speedify_package_url()` sempre baixa `.apk` (formato binário `ADBd` do `apk-tools` v3, verificado em `downloads.speedify.com`), quebrando 100% das instalações `external` e `ram` no OpenWrt 19.07–24.10 (`opkg`), onde `speedify_extract_package()` tenta `tar -tzf` sobre arquivo `ADBd` (além de `\|\| true` mascarar falha em `data.tar.gz`). | `https://get.speedify.com` (`L243-L358`); `https://downloads.speedify.com/speedify_aarch64_cortex-a53.apk` (magic `ADBd`) vs `.ipk` (magic `1f 8b`); `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-extract.8.scd` |
| `L5B-P0-211` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L53,L77-L88,L185` | `install_speedify_official()` e `speedify_fetch_package()` usam `ark_wget_tls` (downgrade silencioso para `--no-check-certificate` sem CA/NTP) para baixar e executar `sh "$tmp" --no-ui` como `root` e baixar pacotes extraídos com `apk --allow-untrusted` sem verificação de hash/assinatura, em vez de `ark_http_download_strict()`. | `root/usr/lib/ark/common.sh:L3742-L3788`; `https://get.speedify.com` |
| `L5B-P0-212` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L407-L434` | `speedify_prepare_runtime_network()` cria a zona externa de túnel VPN `speedify` (`connectify0`) com `input=ACCEPT`, `forward=ACCEPT` e forwarding `src=speedify dest=lan`, expondo serviços do roteador (LuCI/SSH/DNS/SMB) e toda a LAN a conexões não solicitadas vindas do túnel. | `https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/config/firewall` (política externa `input REJECT`, `forward DROP`, forwarding unidirecional `lan -> wan`) |
| `L5B-P0-213` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L369-L386` | `speedify_clean_runtime_network()` deleta seções UCI anônimas `@device[N]`, `@zone[N]` e `@forwarding[N]` em ordem crescente, provocando deslocamento de índice e deixando a segunda regra `@forwarding` (`lan -> speedify`) órfã em `/etc/config/firewall` a cada desconexão/desinstalação. | OpenWrt `uci` (índices anônimos `@type[N]` recalculados a cada `delete`); `root/usr/lib/ark/modules/speedify.sh:L425-L434` |
| `L5B-P0-214` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L151-L163,L1042` | Injeção de código shell no wrapper gerado por `speedify_write_cli_wrapper()` (interpola `$r`/`$ld`/`$lib_path` derivados de `external_target` sem validação/escape em script executado como `root`) e bypass de validação em `speedify-adapter-rate` (`case "$rate" in unlimited\|[0-9]*)` aceita payload arbitrário após o primeiro dígito). | `https://support.speedify.com/article/563-speedify-command-line-interface` (`adapter ratelimit`) |
| `L5B-P0-215` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L107-L116,L251-L254,L782-L783` | Diretórios de credenciais e chaves Speedify (`/etc/ark-router/speedify`, `runtime`, `keys`) criados com permissões padrão `0755`/`0644`, `settings.txt.lastGood*` apontados por symlink para nomes previsíveis em `/tmp`, e `speedify_user_json()` (read-only) expõe `"email"` em texto claro além de `"email_masked"`. | `https://support.speedify.com/article/922-manually-installing-on-openwrt`; `src/modules/speedify.js:L56` |
| `L5B-P0-216` | **P0** | `root/usr/lib/ark/modules/speedify.sh:L485-L494,L995` | Violação de preservação de estado: `speedify_prepare_wans()` salva `saved_${iface}_delegate` e `saved_${iface}_ipv6` antes de desligar IPv6/delegação nas WANs, mas nenhuma função os restaura e `speedify_uninstall()` deleta `equipe_dashboard.speedify` destruindo o snapshot permanentemente. | `.agents/rules/10-spec-driven-governance.md` (Seção 1, Preservação de Estado) |
| `L5B-P1-201` | **P1** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L249-L250,L274-L281,L380,L396,L453,L482` | JSON sem escape/sanitização em `get_led_hardware_info()` (`cur_rgb_hex`, `aw_bri`, `cur_brightness`), `grep -o '[1-8]'` multi-linha em nomes de LEDs com múltiplos dígitos (`mt7531:green:lan2`), paths D-Link hardcoded sem `$led_base` e contradição `mt76-phy0/phy1` vs `get_system_hardware_info_raw()`. | `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/leds/leds-class.rst?h=v6.12` |
| `L5B-P1-202` | **P1** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L60-L66,L131,L144-L145,L175-L179,L717-L750,L954` | Em `update_wan_led()` e `set_led_preset()`: escrita de hotplugs sem filtro de `ACTION`/`INTERFACE` (tempestade de forks), escrita em atributo sysfs inexistente `mode` do `ledtrig-netdev`, `echo 1` em LEDs PWM (0,4% brilho), `uci commit system` ocioso em hotplug (flash wear), ausência de snapshot `saved_*` em `night`/`default` e `$preset` não escapado em `L954`. | `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/ABI/testing/sysfs-class-led-trigger-netdev?h=v6.12`; `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/leds/led-core.c?h=v6.12` (`L349`) |
| `L5B-P1-203` | **P1** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L1136-L1583` | Em `system_hardware_auto_tune()`: ausência de snapshot `saved_*`, `uci commit firewall`/`reload` e escrita de `99-ark-hardware-tune.conf` sem diff nem `mv` atômico (flash wear), `sysctl -p` e escrita `/sys/module/nf_conntrack/parameters/hashsize` no host sob `ARK_ROOT`, vazamento global (`dev_weight`, `iface_dir`) e `[ -a ]` obsoleto POSIX (SC2166). | `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/admin-guide/sysctl/net.rst?h=v6.12`; `https://datatracker.ietf.org/doc/html/rfc5382` |
| `L5B-P1-204` | **P1** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L1585-L2036` | Em `get_system_hardware_info_raw()` / `get_system_hardware_info()`: leitura/escrita não-atômica de `ark-cpu-usage.prev` sem validação numérica (risco de crash aritmético concorrente), 5× `awk` + 4× `df -k` redundantes, falso positivo `wifi_320` por `grep '320'` em `/etc/config/wireless`, ~15 variáveis sem `local`, duplicação de cache com `equipe-dashboard-control:L236-L252`, e `mv` do cache sem validar arquivo não-vazio. | `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/driver-api/thermal/sysfs-api.rst?h=v6.12`; `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/hwmon/sysfs-interface.rst?h=v6.12` |
| `L5B-P1-205` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L12-L52` | `is_safe_usb_partition()` usa glob `[0-9]*` permissivo (aceita `/dev/sda1foo`), permite partições `/dev/mmcblk0p*` de eMMC interno não montadas (bootloader/FIP em SBCs/Filogic), não verifica `/proc/swaps` e vaza `/proc/mounts` do host quando `ARK_ROOT` está definido. | `https://openwrt.org/docs/guide-user/storage/fstab` |
| `L5B-P1-206` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L58-L75,L501-L519` | `smbv1_legacy` gravado em `ksmbd.@globals[0]` não existe no init oficial OpenWrt (que lê `allow_legacy_protocols`), e o kernel Linux `ksmbd` exclui SMB1 intencionalmente (a checkbox SMBv1 da UI não produz efeito real de SMB1). | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.init` (`L55-L75`); `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/filesystems/smb/ksmbd.rst?h=v6.12` |
| `L5B-P1-207` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L107-L166,L195,L211,L595-L606` | `ksmbd_sync_shares()` apaga shares manuais do usuário, aplica `chmod 0777`, usa padrão fail-open (`read_only=no` + `force_root=1` sem `valid users` e fallback `guest_ok='1'`) e commita sem diff; `ksmbd-status` (read-only) muta Flash via `ksmbd_ensure_config()`; `ksmbd-user-action delete` deixa `ark_users_meta` órfão e permite deletar o último usuário com SMB na WAN ativo. | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.init` (`L84-L140`); `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.conf.template` |
| `L5B-P1-208` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L168-L192,L251,L289` | `ksmbd_sync_firewall()` abre TCP `139` desnecessariamente (`ksmbd` usa apenas TCP `445`) e recarrega firewall sem diff; `ksmbd_status_json()` usa `df -h` vulnerável a quebra de linha no BusyBox para `/dev/nvme*` e `/dev/mmcblk*` (usar `df -Ph`). | `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/filesystems/smb/ksmbd.rst?h=v6.12`; `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.init` (`L197`) |
| `L5B-P1-209` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L333,L348-L420` | `wol_status_json()` tem bug `if (NR == 1)` inoperante em `BEGIN { while (getline < arp) }`, falta escape JSON para `ip_v`/`if_v` e controles em `n`, calcula `broadcast_ip` assumindo `/24` hardcoded e usa parser UCI manual frágil em `awk`. | POSIX.1-2008 `awk` (`getline < file`); OpenWrt `ipcalc.sh` |
| `L5B-P1-210` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L476-L488,L652-L664,L770-L788,L799-L827` | `keepalive_on` grava `.ark_keepalive` a cada 1 min em `/mnt/*` (flash wear em pendrives/SD/SSD) e usa `sed -i` em `/etc/crontabs/root`; `umount` religa `ksmbd` mesmo se estava parado; `format` deixa `ksmbd` parado se `mkfs.*` falhar; `wol-wake` usa `-D` (debug) descartado e `\|\| true` em todas as chamadas `etherwake` (sempre retorna `"status":"ok"`). | `https://manpages.debian.org/bookworm/etherwake/etherwake.8.en.html`; `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/etherwake/files/etherwake.init` |
| `L5B-P1-211` | **P1** | `root/usr/lib/ark/modules/storage_wol.sh:L96-L105,L584-L605` | `mv` cross-filesystem (`/tmp` `tmpfs` -> `/etc/ksmbd` `overlay`) em `ksmbd_set_user_perm()` e `ksmbd-user-action` não é atômico (`rename(2)` vira copy+unlink, risco de truncamento em queda de energia) e falta `umask 077` em `ksmbd_set_user_perm()`. | POSIX.1-2008 `rename(2)` |
| `L5B-P1-212` | **P1** | `root/usr/lib/ark/modules/speedify.sh:L606,L633,L649,L654,L787,L837,L1013-L1122` | `handle_speedify()` usa `exit` em vez de `return` dentro de biblioteca `source`d (derrubando chamadores como `ezsetup.sh`) e não declara nenhuma variável `local`; vazamento de globais também em `speedify_pause_mwan3` (`previous`), `speedify_configure_downstream_subnets` (`ip`), `speedify_safe_connect` (`rc`), `speedify_autostart_set` (`value`) e `speedify_power_set` (`value`). | `.agents/rules/10-spec-driven-governance.md` (Seção 1); `root/usr/lib/ark/modules/ezsetup.sh:L378-L380` |
| `L5B-P1-213` | **P1** | `root/usr/lib/ark/modules/speedify.sh:L663-L684,L831-L874,L1063-L1085` | Subshells em background (`speedify-install*`, `speedify_power_set 1`, `speedify_watchdog`) executam mutações UCI/rede/instalação após liberação de `ark_mutation.lock` (TOCTOU e corridas), watchdogs múltiplos sem pidfile levam ~75 s para rollback (por chamar `speedify_wait_tunnel` de 20 s dentro do loop), e `speedify_power_set 0` não grava `user_disabled=1`. | `root/usr/sbin/equipe-dashboard-control:L270-L278,L344-L346`; `.agents/rules/00-aprendizados-ativos.md` (`AL-ARK-021`) |
| `L5B-P1-214` | **P1** | `root/usr/lib/ark/modules/speedify.sh:L255-L264,L731,L965-L988` | `speedify_uninstall()` faz `rm -rf "$ext_target/ark-router/speedify-root"` sem validar `$ext_target`, remove symlinks `/lib/ld-linux-*` sem checar destino, usa `opkg remove --autoremove` (risco de remover `kmod-tun` compartilhado), e `speedify_stop_runtime()` dispara `kill -9 "$pid"` sem validar processo (risco de PID reuse). | OpenWrt `opkg remove --autoremove`; Linux `/proc/<pid>/cmdline` |
| `L5B-P1-215` | **P1** | `root/usr/lib/ark/modules/speedify.sh:L236,L400,L435-L438,L541,L889,L908-L918,L1031,L1037,L1043` | `speedify_external_target()` não verifica `/proc/mounts` (elege `/opt` na Flash interna), `speedify_cli_path()` tem fallback incorreto para o daemon `speedify` e usa `which`, `speedify_status_json()` hardcoda `connectify0`, `speedify_clean_zone_devices()` ignora zonas nomeadas, `speedify_prepare_runtime_network()` recarrega rede/firewall sem diff e duplica `@device` nomeado, `speedify-bypass-master` sempre retorna `ok`, e `speedify-adapter-*` não validam `cli` vazio. | `https://openwrt.org/docs/guide-user/storage/fstab`; `https://support.speedify.com/article/563-speedify-command-line-interface` |
| `L5B-P2-201` | **P2** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L53-L180,L498-L543,L550-L955,L1592-L1593` | ~490 linhas de fallback legado de LEDs duplicado de `led.sh` + 17 variáveis `local` não usadas em `get_system_hardware_info_raw()` (SC2034) + declarações `local x="$(...)"` (SC2155). | `root/usr/lib/ark/led.sh`; `shellcheck -s sh` |
| `L5B-P2-202` | **P2** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L489,L985-L988` | Suporte parcial a `${ARK_ROOT}` em `detect_hardware_silicon_profile()` (`/etc/openwrt_release`, `/proc/cpuinfo`, `/proc/device-tree/compatible`) e `update_led_alert()` (`/etc/config/ark_led_alert_mode`), além de `tr '\0'` em vez de `\000`. | POSIX.1-2008 `tr` |
| `L5B-P2-203` | **P2** | `root/usr/lib/ark/modules/storage_wol.sh:L1-L11,L150,L529` | `storage_wol.sh` não faz `source` defensivo de `common.sh`/`validation.sh` no cabeçalho (falha se carregado standalone), variável morta `has_any` (`L150`, SC2034) e SC2155 (`L529`). | `shellcheck -s sh` |
| `L5B-P2-204` | **P2** | `root/usr/lib/ark/modules/speedify.sh:L107-L121,L224,L442-L460,L599-L601,L903,L1067,L1082` | Função morta `speedify_auto_prepare_wan2()` (enquanto `src/modules/speedify.js:L5` ainda promete conversão automática de LAN1), `speedify_save_config()` sem par `restore` e sem cobrir `runtime`/`keys`, `mwan3_service_running()` duplicada de `common.sh:L429`, `v` não usada (`L224`), SC2155 (`L903`), SC1010 (`L1067,L1082`). | `root/usr/lib/ark/common.sh:L429`; `src/modules/speedify.js:L5`; `shellcheck -s sh` |
| `L5B-P2-205` | **P2** | `root/usr/lib/ark/modules/speedify.sh:L1049-L1062` | `rpc-disconnect-test` acoplado em `speedify.sh` apesar de ser utilitário Dual-WAN genérico (`ark-probe-disconnect`), deixando `sleep 15` órfão quando o probe termina antes e dependendo de `python3` no cliente embarcado. | `root/usr/sbin/ark-probe-disconnect:L81-L120` |
| `L5B-P2-206` | **P2** | `root/usr/lib/ark/modules/speedify.sh:L1-L1126,L274` | Módulo `speedify.sh` inteiro ignora `${ARK_ROOT}` (impedindo testes de sandbox isolados) e hardcoda bypass de domínios `github.com` em `speedify_start_extracted()` (`L274`) sem opção configurável. | `root/usr/lib/ark/modules/speedify.sh:L274` |

---

## Referências consultadas

1. **Linux Kernel `v6.12` — LED Class (`leds-class.rst` / `leds-class.html`):**
   - `https://docs.kernel.org/leds/leds-class.html`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/leds/leds-class.rst?h=v6.12`
2. **Linux Kernel `v6.12` — Multicolor LED Class (`leds-class-multicolor.rst` / `leds-class-multicolor.html`):**
   - `https://docs.kernel.org/leds/leds-class-multicolor.html`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/leds/leds-class-multicolor.rst?h=v6.12`
3. **Linux Kernel `v6.12` — Netdev LED Trigger ABI (`sysfs-class-led-trigger-netdev`):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/ABI/testing/sysfs-class-led-trigger-netdev?h=v6.12`
4. **Linux Kernel `v6.12` — LED Class & Core Implementation (`led-class.c`, `led-core.c`):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/leds/led-class.c?h=v6.12` (`brightness_store`, `L39-L64`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/leds/led-core.c?h=v6.12` (`led_set_brightness_nosleep`, `L293-L350`)
5. **OpenWrt (`openwrt-24.10` e `main`) — Configuração e Init Script de LEDs:**
   - `https://openwrt.org/docs/guide-user/base-system/led_configuration`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/led` (`led_color_set`, `load_led`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/main/package/base-files/files/etc/init.d/led`
6. **Linux Kernel `v6.12` — Sysctl, Conntrack, Thermal & Hwmon:**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/admin-guide/sysctl/net.rst?h=v6.12` (`dev_weight`, `netdev_budget_usecs`, `netdev_max_backlog`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12` (`tcp_mtu_probing`, `bridge-nf-call-iptables`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12` (`nf_conntrack_acct`, `nf_conntrack_buckets`, `nf_conntrack_max`, `nf_conntrack_tcp_timeout_established`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/driver-api/thermal/sysfs-api.rst?h=v6.12`
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/hwmon/sysfs-interface.rst?h=v6.12`
   - `https://datatracker.ietf.org/doc/html/rfc5382` (RFC 5382 — NAT Behavioral Requirements for TCP, REQ-5)
7. **Linux Kernel `v6.12` & OpenWrt (`openwrt-24.10` / `master`) — KSMBD & `ksmbd-tools`:**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/filesystems/smb/ksmbd.rst?h=v6.12`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.init`
   - `https://raw.githubusercontent.com/openwrt/packages/master/net/ksmbd-tools/files/ksmbd.init`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.config`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/ksmbd-tools/files/ksmbd.conf.template`
   - `https://raw.githubusercontent.com/cifsd-team/ksmbd-tools/master/adduser/adduser.c` (`L27-L124`)
   - `https://raw.githubusercontent.com/cifsd-team/ksmbd-tools/master/adduser/user_admin.c` (`L27-L58`)
8. **Armazenamento, `exfatprogs` & OpenWrt `fstab`/`block-mount`:**
   - `https://raw.githubusercontent.com/exfatprogs/exfatprogs/master/manpages/fsck.exfat.8`
   - `https://openwrt.org/docs/guide-user/storage/fstab`
9. **Wake-on-LAN (`etherwake` & `ethtool`):**
   - `https://manpages.debian.org/bookworm/etherwake/etherwake.8.en.html`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/etherwake/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/etherwake/files/etherwake.init`
   - `https://docs.kernel.org/networking/ethtool-netlink.html`
10. **OpenWrt `firewall4` (`master`):**
    - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/config/firewall`
11. **`apk-tools` v3 (`master`):**
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-extract.8.scd`
12. **Speedify OpenWrt & CLI:**
    - `https://support.speedify.com/article/563-speedify-command-line-interface`
    - `https://support.speedify.com/article/922-manually-installing-on-openwrt`
    - `https://get.speedify.com` (inspeção somente leitura de arquiteturas suportadas, `--no-ui`, `opkg`/`apk`)
    - `https://downloads.speedify.com/speedify_aarch64_cortex-a53.apk` e `https://downloads.speedify.com/speedify_aarch64_cortex-a53.ipk` (inspeção de cabeçalhos `ADBd` vs gzip)
