# Auditoria Completa ARK Router v2.2.31 — Lote 4 (Parte 2: `wifi.sh` L1471–L2602)

- **Escopo:** `root/usr/lib/ark/modules/wifi.sh` L1471–L2602 — 23 ramos `case` finais da função `handle_wifi()` (iniciada em L588; a Parte 1 do Lote 4 cobre L1–L1470).
- **Versão auditada:** `2.2.31` — confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Ramos encontrados: 23 | auditados: 23/23** (de 33 ramos totais em `handle_wifi()`).
- **Comandos de contagem usados:**
  - Comando base do protocolo (`rg -n '^\t[a-z_|*-]+\)' root/usr/lib/ark/modules/wifi.sh | awk -F: '$1>=1471'`): retornou **21** ramos, pois a classe `[a-z_|*-]` omite dígitos e exclui `wifi-wifi6-status` (L2399) e `wifi-wifi6-toggle` (L2466).
  - Comando corrigido (`rg -n '^\t[a-z0-9_|*-]+\)' root/usr/lib/ark/modules/wifi.sh | awk -F: '$1>=1471'`): retornou todos os **23** ramos auditados abaixo (`wifi-maxpower-toggle`, `wifi-wed-toggle`, `wifi-wps-status`, `wifi-wps-toggle`, `wifi-wps-pbc`, `wifi-roaming-status`, `wifi-roaming-toggle`, `wifi-usteer-toggle`, `wifi-txbalance-toggle`, `wifi-mesh-pair-open`, `wifi-mesh-set`, `wifi-mesh-cleanup|wifi-cleanup-mesh`, `wifi-mesh-satellite-discover`, `wifi-mesh-satellite-pull-master`, `wifi-mesh-satellite-apply`, `wifi-mesh-satellite-revert`, `wifi-wifi6-status`, `wifi-wifi6-toggle`, `country`, `wifi-enhancer-status`, `wifi-enhancer-upgrade`, `wifi-mlo-status`, `wifi-mlo-toggle`).

---

## Auditoria por ramo `case` de `handle_wifi()` (`root/usr/lib/ark/modules/wifi.sh:L1471-L2602`)

### Nota transversal sobre `wifi reload` vs `wifi reconf` vs `wifi` e contexto de despacho

Todos os ramos abaixo são despachados por `root/usr/sbin/equipe-dashboard-control:L302-305` (`wifi*|channels|country`), que antes faz `source` de `common.sh`, `logging.sh`, `validation.sh` e adquire `ark_mutation.lock` (L270-278) exceto quando `ark_is_readonly_action` (`common.sh:L3442-3477`) retorna `0` (cobrindo `*-status` e `*-discover`, mas **não** `wifi-mesh-satellite-pull-master`). No OpenWrt 24.10 e 25.12 (`/sbin/wifi`), `wifi reload` executa apenas `ubus call network reload` (reconfiguração diferencial via `netifd`; em `hostapd.uc:L424-432`, alterações apenas de BSS recarregam via `bss.set_config` sem derrubar a PHY nem reiniciar CAC DFS, enquanto alterações de rádio — `country`, `channel`, `txpower`, `he_*` — derrubam a PHY e reiniciam CAC DFS de 60–600 s). Já `wifi reconf` força `ubus call network reload` + `ubus call network.wireless reconf`, e `wifi`/`wifi up` executa teardown total (`down` + `reload` + `up`). Portanto, preferir `wifi reload` sobre `wifi` é positivo, mas enfileirar `(sleep 1; wifi reload; ...) &` em subshell **após** a liberação de `ark_mutation.lock` cria corridas entre múltiplos `reload` simultâneos (`L4-P1-44`).

---

#### handle_wifi › `wifi-maxpower-toggle` (`wifi.sh:L1471-L1492`) — Nota: D
- **O que faz e papel arquitetural:** Alterna todos os rádios Wi-Fi para o domínio regulatório `PA` (Panamá) na tentativa de elevar EIRP máximo, salvando `previous_country` em `equipe_dashboard.wifi` para restauração posterior.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-maxpower-toggle <1|on|enable|0|off|disable>` (padrão `1`). Requer `common.sh` (`ark_invalidate_caches`) e `uci`. Executado sob `ark_mutation.lock` (liberado antes do `wifi reload` assíncrono). Saída: `enabled` ou `disabled`, exit code `0`.
- **Chamadores reais e ordem:** Nenhum chamador ativo encontrado em `src/` ou `root/` (código órfão/CLI-only; apenas leitura do estado via `ezsetup.sh:L2124-2126` verificando `country = PA`). Exposto via `equipe-dashboard-control` (ACL `write` em `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`).
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `state`, `old_country`, `restore_country`, `r` não são `local` (`L4-P2-40`). `uci -q show wireless | grep '=wifi-device'` sem `$` âncora pode casar strings literais em valores (ex.: SSID contendo `=wifi-device`), e `$r` não é validado.
  - *Segurança / Regulatório:* Forçar `country=PA` viola o domínio regulatório físico do equipamento (ANATEL/FCC/ETSI) e remove a exigência de detecção DFS nas faixas 5250–5350 e 5470–5725 MHz.
  - *Preservação de estado / Concorrência:* **(1)** L1475 faz `uci -q set "equipe_dashboard.wifi.previous_country=$old_country"` **sem garantir que a seção `equipe_dashboard.wifi=settings` exista** — em instalação limpa falha silenciosamente (`|| true`), perdendo o país original e restaurando `'BR'` hardcoded (L1483). **(2)** Captura apenas `radio0` (ou `radio1`) e aplica o mesmo valor em todos os rádios, descartando divergências por rádio. **(3)** `(sleep 1; wifi reload; ark_invalidate_caches) &` corre fora de `ark_mutation.lock`, e a mudança de `country` reinicia todos os rádios (queda de clientes + novo CAC DFS).
- **Confronto com upstream:** No `wireless-regdb` oficial (`db.txt`, `https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain/db.txt`), `country PA: DFS-FCC` declara apenas `(2400 - 2483.5 @ 40), (36)`, `(5150 - 5250 @ 80), (36)`, `(5250 - 5350 @ 80), (30)`, `(5470 - 5725 @ 160), (30)`, `(5725 - 5850 @ 80), (36)` e `(57000 - 64000 @ 2160), (43)` — **não possui nenhuma entrada para a faixa de 6 GHz (5925–7125 MHz)**, ao passo que `country BR: DFS-FCC` possui `(5925 - 7125 @ 320), (12), NO-OUTDOOR`. Em qualquer roteador Wi-Fi 6E/7 tri-band, ativar `wifi-maxpower-toggle` **desliga integralmente o rádio 6 GHz** (`L4-P0-42`).
- **Sugestão (Nota < S):** Remover o truque ilegal/destrutivo de `country=PA` ou, no mínimo, restringi-lo a hardware sem rádio 6 GHz com snapshot por rádio e criação prévia da seção `equipe_dashboard.wifi=settings`.
  - **Antes (`wifi.sh:L1474-L1479`):**
    ```sh
    old_country="$(uci -q get wireless.radio0.country || uci -q get wireless.radio1.country || echo 'BR')"
    [ "$old_country" != "PA" ] && uci -q set "equipe_dashboard.wifi.previous_country=$old_country" && uci commit equipe_dashboard 2>/dev/null || true
    for r in $(uci -q show wireless | grep '=wifi-device' | cut -d. -f2 | cut -d= -f1); do
    	uci -q set "wireless.$r.country=PA"
    done
    ```
  - **Depois:**
    ```sh
    local state="${2:-1}" r cur_c old_c
    if [ -n "$(wifi_radio_6g)" ]; then
    	echo 'Incompativel com radio 6 GHz: dominio PA nao autoriza faixa 5925-7125 MHz' >&2
    	return 2
    fi
    uci -q set equipe_dashboard.wifi=settings
    for r in $(wifi_known_radios); do
    	cur_c="$(uci -q get "wireless.$r.country" || echo 'BR')"
    	[ "$cur_c" != "PA" ] && [ -z "$(uci -q get "equipe_dashboard.wifi.saved_country_$r")" ] && \
    		uci -q set "equipe_dashboard.wifi.saved_country_$r=$cur_c"
    	uci -q set "wireless.$r.country=PA"
    done
    uci commit equipe_dashboard 2>/dev/null || true
    ```
  - **Impacto:** Evita derrubar o rádio 6 GHz em dispositivos Wi-Fi 6E/7 e garante preservação por rádio em instalações limpas.

---

#### handle_wifi › `wifi-wed-toggle` (`wifi.sh:L1493-L1551`) — Nota: B
- **O que faz e papel arquitetural:** Habilita ou desabilita persistentemente MediaTek WED (`wed_enable=Y|N`) em `/etc/modules.conf` e `/etc/modules.d/<mod>` para drivers `mt76`, reportando quando é necessário reboot e registrando avisos de conflito com SQM ou falta de `flow_offloading_hw`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-wed-toggle <1|on|enable|0|off|disable>` (padrão `1`). Lê `ARK_ROOT`. Executado sob `ark_mutation.lock`. Saída: `enabled`, `enabled_reboot_required`, `disabled`, `disabled_reboot_required`; exit code `0`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1547` (`fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-wed-toggle', enable ? '1' : '0'])`). **Desalinhamento no chamador:** `render.js:L1548-L1560` nunca inspeciona `r.stdout` para detectar `enabled_reboot_required`/`disabled_reboot_required` e exibe imediatamente `"Ativo • Despacho direto..."` mesmo antes do reboot.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Usa `local` corretamente (L1495-1498), mas `state` e `mod` não são `local`. Suporta `ARK_ROOT` de forma exemplar em todos os caminhos (`/etc/modules.d`, `/etc/modules.conf`, `/sys/module/...`, `/tmp/ark-*.cache`).
  - *Segurança / Estado:* Corretamente **não** escreve em `/sys/module/*/parameters/wed_enable` em runtime (L1510-1511), evitando fabricar estado falso. Porém: **(1)** L1505 testa `[ -e ".../wed_enable" ] || { [ -z "$root_p" ] && lsmod | grep -q "$mod"; }` incluindo `mt7921e`, que não suporta WED; **(2)** L1514/L1518 fazem `echo "$mod wed_enable=..." > "${mod_d}/$mod"`, sobrescrevendo quaisquer parâmetros pré-existentes no arquivo sem preservá-los; **(3)** Quando `found_mod=0` e `target_val="Y"` (hardware sem mt76), L1540 retorna `enabled` com exit `0` (falso positivo); **(4)** `sed -i` na L1517 não é atômico e apaga a linha inteira caso haja outros parâmetros `options $mod ...` na mesma linha.
- **Confronto com upstream:**
  - No `openwrt/mt76` (`master`), `module_param(wed_enable, bool, 0644)` existe em `mt7915/mmio.c:L16-18` e `mt7996/mmio.c:L17-18` (`https://raw.githubusercontent.com/openwrt/mt76/master/mt7915/mmio.c`, `.../mt7996/mmio.c`), sendo avaliado apenas no probe (`mt7915/mmio.c:L640`, `mt7996/mmio.c:L490`) — confirmando que reboot é obrigatório. **Não existe `wed_enable` em `mt7921`** (`mt7921/pci.c`, `mt7921/main.c`, `mt7921/init.c`, `mt792x_core.c`). No kernel Linux v6.12 (`kernel/module/main.c:L2798-2815`), parâmetro desconhecido gera `pr_warn("%s: unknown parameter 'wed_enable' ignored")` e o arquivo `/sys/module/mt7921e/parameters/wed_enable` nunca aparece — fazendo `wifi-wed-toggle 1` gravar config inútil e responder `enabled_reboot_required` eternamente em placas `mt7921e` (`L4-P1-40`).
  - No OpenWrt 24.10 (`package/kernel/mt76/Makefile:L239,324` + `include/kernel.mk:L183-191,289-291`), `AutoProbe` cria `/etc/modules.d/mt7915e` e `/etc/modules.d/mt7996e` (sem prefixo numérico), e o `ubox/kmodloader.c:L594,1215-1230,1304-1365` carrega `/etc/modules.conf` e concatena opções de `/etc/modules.d/*`. Logo, gravar em ambos gera `wed_enable=Y wed_enable=Y` duplicado (benigno, mas redundante; apenas `/etc/modules.conf` já basta para `kmodloader`).
- **Sugestão (Nota < S):** Remover `mt7921e` da lista, exigir existência real de `/sys/module/$mod/parameters/wed_enable` (removendo o fallback `lsmod`), retornar erro se `found_mod=0` ao habilitar, e atualizar apenas `/etc/modules.conf` (ou preservar demais opções de `/etc/modules.d/$mod` via troca atômica).
  - **Antes (`wifi.sh:L1504-L1524` e `L1536-L1541`):**
    ```sh
    for mod in mt7915e mt7996e mt7921e; do
    	if [ -e "${root_p}/sys/module/$mod/parameters/wed_enable" ] || { [ -z "$root_p" ] && lsmod 2>/dev/null | grep -q "$mod"; }; then
    		...
    	fi
    done
    ...
    if [ "$target_val" = "Y" ]; then
    	if [ "$reboot_needed" -eq 1 ]; then echo "enabled_reboot_required"; else echo "enabled"; fi
    ```
  - **Depois:**
    ```sh
    local state="${2:-1}" mod
    for mod in mt7915e mt7996e; do
    	if [ -e "${root_p}/sys/module/$mod/parameters/wed_enable" ]; then
    		found_mod=1
    		...
    	fi
    done
    if [ "$found_mod" -eq 0 ] && [ "$target_val" = "Y" ]; then
    	echo 'Hardware sem suporte a MediaTek WED (mt7915e/mt7996e)' >&2
    	return 2
    fi
    ```
  - **Impacto:** Elimina falso positivo em `mt7921e` e em roteadores não-MediaTek, evita `pr_warn` no boot e preserva opções customizadas do usuário em `/etc/modules.d/`.

---

#### handle_wifi › `wifi-wps-status` (`wifi.sh:L1552-L1574`) — Nota: B
- **O que faz e papel arquitetural:** Consulta UCI (`wps_pushbutton=1`) e o timestamp em `/tmp/ark-wps-pbc.state` para retornar JSON com estado do WPS e contagem regressiva de 120 s do PBC.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-wps-status`. Read-only (isento de `ark_mutation.lock` por `*-status` em `common.sh:L3465`, embora remova `/tmp/ark-wps-pbc.state` quando expirado). Saída JSON: `{"enabled":bool,"pbc_active":bool,"remaining_seconds":int}`.
- **Chamadores reais e ordem:** Nenhum chamador direto em `src/` ou `root/` (`src/modules/wifi.js:L94` lê `w.wpsEnabled` do dump UCI).
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis globais sem `local`; `wireless.$iface.wps_pushbutton` sem aspas (`SC2086`).
  - *Segurança / Robustez:* **(1)** `/tmp/ark-wps-pbc.state` hardcoded sem `${ARK_ROOT:-}` e sem checagem `[ ! -L "$pbc_file" ]` (`L4-P2-42`). **(2)** `pbc_time` não é validado como inteiro antes de `elapsed=$((now - pbc_time))` — se o arquivo estiver vazio ou corrompido, BusyBox `ash` aborta com erro aritmético. **(3)** Se o relógio NTP saltar para trás após o boot, `elapsed` fica negativo e `remaining=$((120 - elapsed))` ultrapassa 120 s (sem guarda `[ "$elapsed" -ge 0 ]`).
- **Confronto com upstream:** No OpenWrt 24.10 (`package/network/services/hostapd/src/src/ap/ubus.c:L1631`), o próprio `hostapd` expõe `ubus call hostapd.<ifname> wps_status` retornando o estado real da janela PBC diretamente do daemon (em vez de depender exclusivamente de um arquivo de timestamp em `/tmp`, que diverge quando o PBC termina mais cedo por pareamento concluído ou falha ao iniciar). Além disso, se o pacote instalado for `wpad-basic-*` (`hostapd-basic.config:L124`: `#CONFIG_WPS=y`), `wps_pushbutton=1` no UCI não habilita WPS real.
- **Sugestão (Nota < S):** Usar `${ARK_ROOT:-}/tmp/ark-wps-pbc.state`, validar `-f` + `! -L` + numérico + `elapsed >= 0`, e consultar `ubus call hostapd.<ifname> wps_status` quando disponível.
  - **Antes (`wifi.sh:L1558-L1568`):**
    ```sh
    pbc_file="/tmp/ark-wps-pbc.state"
    if [ -f "$pbc_file" ]; then
    	pbc_time="$(cat "$pbc_file" 2>/dev/null || echo 0)"
    	now="$(date +%s)"
    	elapsed=$((now - pbc_time))
    	if [ "$elapsed" -lt 120 ] 2>/dev/null; then
    ```
  - **Depois:**
    ```sh
    local wps_en=0 pbc_active=0 remaining=0 iface pbc_file pbc_time now elapsed
    pbc_file="${ARK_ROOT:-}/tmp/ark-wps-pbc.state"
    if [ -f "$pbc_file" ] && [ ! -L "$pbc_file" ]; then
    	pbc_time="$(cat "$pbc_file" 2>/dev/null || echo 0)"
    	case "$pbc_time" in ''|*[!0-9]*) pbc_time=0 ;; esac
    	now="$(date +%s)"
    	elapsed=$((now - pbc_time))
    	if [ "$elapsed" -ge 0 ] && [ "$elapsed" -lt 120 ]; then
    ```
  - **Impacto:** Elimina crash aritmético, bug de salto NTP negativo e risco de symlink em `/tmp`.

---

#### handle_wifi › `wifi-wps-toggle` (`wifi.sh:L1575-L1606`) — Nota: C
- **O que faz e papel arquitetural:** Habilita ou desabilita WPS Push-Button (`wps_pushbutton=1`, `wps_label=0`) em interfaces AP, tentando restringir a ativação ao rádio 2.4 GHz sem WPA3-SAE puro ou rede aberta.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-wps-toggle <1|on|enable|0|off|disable>` (padrão `1`). Executado sob `ark_mutation.lock`. Saída: `enabled` ou `disabled`, exit code `0`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1958` (`['wifi-wps-toggle', desired ? '1' : '0']`). Ordem e tipos corretos.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `state`, `radio2`, `iface`, `mode`, `dev`, `enc` sem `local`; `wireless.$iface.*` sem aspas (`SC2086`).
  - *Segurança:* **(1)** Não filtra `network=lan` — habilita WPS PBC também na rede **Guest** (`network=guest`) em 2.4 GHz (`L4-P1-46`). **(2)** Se `radio2` retornar vazio (`[ -z "$radio2" ]` em L1585), habilita WPS em **todos** os rádios (incluindo 5 GHz e 6 GHz). **(3)** L1585 só exclui `sae` e `none`, deixando passar `owe`, `sae+ccmp`, `sae-ext*` e `wpa*` (802.1X EAP). **(4)** `rm -f /tmp/ark-wps-pbc.state` na L1601 ignora `${ARK_ROOT:-}`.
  - *Preservação de estado / Concorrência:* Não salva valores originais de `wps_pushbutton`/`wps_label` (`saved_*`); `wifi reload` em background corre fora de `ark_mutation.lock`.
- **Confronto com upstream:**
  - No OpenWrt 24.10 (`package/network/services/hostapd/files/hostapd-basic.config:L124`), `wpad-basic-*` compila com `#CONFIG_WPS=y` (WPS **desabilitado**); apenas `wpad-mbedtls`/`wpad-openssl`/`wpad-wolfssl` (`hostapd-full.config:L124`: `CONFIG_WPS=y`) ou `hostapd-*` completos suportam WPS. `wifi-wps-toggle` nunca verifica se o `wpad`/`hostapd` instalado tem `CONFIG_WPS`, retornando `enabled` falsamente em imagens `wpad-basic-*` (`L4-P1-46`).
  - No `openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh:L701-714`, `encryption=owe` define `wps_not_configured=1` (`wps_state=1`), o que em WPS aberto/OWE é indesejado; e no `hostapd` (`src/ap/wps_hostapd.c:L1200-1208`), `sae` mapeia `auth_types` para `WPS_AUTH_WPA2PSK` (incompatível com APs `sae`/`sae+ccmp` puros que exigem PMF obrigatório `ieee80211w=2`).
- **Sugestão (Nota < S):** Verificar suporte a WPS no binário/pacote antes de habilitar, exigir `network=lan`, exigir `[ -n "$radio2" ] && [ "$dev" = "$radio2" ]`, e usar `case "$enc"` permitindo apenas `psk*|sae-mixed`.
  - **Antes (`wifi.sh:L1578-L1591`):**
    ```sh
    if { [ -z "$radio2" ] || [ "$dev" = "$radio2" ]; } && [ "$enc" != "sae" ] && [ "$enc" != "none" ]; then
    	uci -q set "wireless.$iface.wps_pushbutton=1"
    	uci -q set "wireless.$iface.wps_label=0"
    ```
  - **Depois:**
    ```sh
    if ! ubus -S list 'hostapd.*' 2>/dev/null | head -n 1 | xargs -r -I{} ubus -v list {} 2>/dev/null | grep -q '"wps_start"'; then
    	echo 'Pacote wpad/hostapd atual nao possui suporte a WPS (requer wpad completo)' >&2
    	return 2
    fi
    ...
    net="$(uci -q get "wireless.$iface.network" || echo lan)"
    case "$enc" in
    	psk|psk2|psk-mixed|psk2+ccmp|sae-mixed) enc_ok=1 ;;
    	*) enc_ok=0 ;;
    esac
    if [ -n "$radio2" ] && [ "$dev" = "$radio2" ] && [ "$net" = "lan" ] && [ "$enc_ok" = "1" ]; then
    	uci -q set "wireless.$iface.wps_pushbutton=1"
    	uci -q set "wireless.$iface.wps_label=0"
    ```
  - **Impacto:** Impede falso positivo em `wpad-basic`, evita expor WPS em Guest/6 GHz/OWE/EAP e corrige segurança.

---

#### handle_wifi › `wifi-wps-pbc` (`wifi.sh:L1607-L1619`) — Nota: D
- **O que faz e papel arquitetural:** Inicia a janela de 120 segundos de pareamento WPS Push-Button (PBC) nos APs ativos e registra o timestamp em `/tmp/ark-wps-pbc.state`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-wps-pbc`. Executado sob `ark_mutation.lock`. Saída JSON: `{"ok":true,"remaining_seconds":120}`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1982` (`['wifi-wps-pbc']`). A UI inicia contagem regressiva de 120 s e exibe notificação de sucesso confiando cegamente na resposta.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `now`, `iface`, `mode`, `dev` sem `local`; `wireless.$iface.mode` sem aspas (`SC2086`).
  - *Segurança / Confiabilidade:* Grava `/tmp/ark-wps-pbc.state` diretamente (sem `${ARK_ROOT:-}`, sem checar symlink) **antes** mesmo de tentar acionar o WPS, e **suprime todas as falhas com `|| true`**, sempre retornando `{"ok":true,"remaining_seconds":120}` mesmo quando 0 interfaces ativaram PBC (**falso positivo completo**, `L4-P0-40`).
- **Confronto com upstream:**
  - No OpenWrt 24.10 (`package/network/services/hostapd/src/src/ap/ubus.c:L1674`), cada BSS registra seu objeto ubus como `asprintf(&name, "hostapd.%s", hapd->conf->iface)` — ou seja, o **nome da interface de rede Linux** (`hostapd.phy0-ap0`, `hostapd.wlan0`), **nunca** o nome da seção UCI (`default_radio0`, `cfg023579`).
  - O script oficial do OpenWrt (`package/network/services/hostapd/files/wps-hotplug.sh:L48-51`) faz exatamente:
    ```sh
    ubusobjs="$( ubus -S list hostapd.* )"
    for ubusobj in $ubusobjs; do
        ubus -S call $ubusobj wps_start && wps_done=1
    done
    ```
  - Em `wifi.sh:L1610-L1614`, o Loop 1 passa a seção UCI `$iface` tanto para `ubus call "hostapd.$iface" wps_start` quanto para `hostapd_cli -i "$iface"` — **falhando 100% das vezes**. No Loop 2 (`L1615-L1617`), itera `iw dev` (netdevs reais), mas chama **apenas `hostapd_cli`**, binário ausente na instalação padrão do OpenWrt (requer o pacote opcional `hostapd-utils`), jamais chamando `ubus call "hostapd.$dev" wps_start`! Resultado: em todo roteador OpenWrt sem `hostapd-utils`, `wifi-wps-pbc` **nunca aciona o WPS PBC em nenhuma interface** e ainda assim reporta sucesso (`L4-P0-40`).
- **Sugestão (Nota < S):** Seguir exatamente o padrão upstream (`ubus -S list 'hostapd.*'` + `ubus -S call "$obj" wps_start`), manter fallback `hostapd_cli` por netdev, contabilizar `wps_done`, só gravar o arquivo de estado se `wps_done=1`, e retornar `{"ok":false,...}` com exit non-zero caso nenhuma interface aceite PBC.
  - **Antes (`wifi.sh:L1608-L1618`):**
    ```sh
    now="$(date +%s)"
    echo "$now" > /tmp/ark-wps-pbc.state
    for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
    	mode="$(uci -q get wireless.$iface.mode || echo ap)"
    	[ "$mode" = "ap" ] || continue
    	ubus call "hostapd.$iface" wps_start '{}' >/dev/null 2>&1 || hostapd_cli -i "$iface" wps_pbc >/dev/null 2>&1 || true
    done
    for dev in $(iw dev 2>/dev/null | grep Interface | awk '{print $2}'); do
    	hostapd_cli -i "$dev" wps_pbc >/dev/null 2>&1 || true
    done
    printf '{"ok":true,"remaining_seconds":120}\n'
    ```
  - **Depois:**
    ```sh
    local now wps_done=0 obj dev pbc_file="${ARK_ROOT:-}/tmp/ark-wps-pbc.state"
    for obj in $(ubus -S list 'hostapd.*' 2>/dev/null); do
    	ubus -S call "$obj" wps_start '{}' >/dev/null 2>&1 && wps_done=1
    done
    if [ "$wps_done" = "0" ] && command -v hostapd_cli >/dev/null 2>&1; then
    	for dev in $(iw dev 2>/dev/null | awk '$1=="Interface"{print $2}'); do
    		hostapd_cli -i "$dev" wps_pbc 2>/dev/null | grep -q '^OK' && wps_done=1
    	done
    fi
    if [ "$wps_done" = "1" ]; then
    	now="$(date +%s)"
    	rm -f "$pbc_file" 2>/dev/null || true
    	( umask 077; printf '%s\n' "$now" > "$pbc_file" )
    	printf '{"ok":true,"remaining_seconds":120}\n'
    else
    	printf '{"ok":false,"error":"WPS PBC indisponivel (verifique wpad completo e WPS ativo)"}\n'
    	return 1
    fi
    ```
  - **Impacto:** Corrige bug P0 funcional (WPS PBC passa a operar em OpenWrt padrão via ubus sem `hostapd-utils`) e elimina falso positivo.

---

#### handle_wifi › `wifi-roaming-status` (`wifi.sh:L1620-L1650`) — Nota: C
- **O que faz e papel arquitetural:** Agrega em JSON o estado de roaming 802.11k/r, instalação/execução do `usteer`, `txpower_balanced` e presença de interface `mode=mesh` com seu `mesh_id`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-roaming-status`. Read-only (isento de `ark_mutation.lock` por `*-status` em `common.sh:L3465`). Saída JSON com 7 chaves.
- **Chamadores reais e ordem:** Nenhum chamador em `src/` ou `root/` (código órfão/CLI-only; referenciado em `tests/feature_contracts.yaml:L1812`).
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis sem `local`; múltiplos `SC2086` (`wireless.$iface.*`, `wireless.$sec.*`).
  - *Segurança / JSON:* **Injeção/quebra de JSON em L1649** (`L4-P0-47`): `"$mesh_id"` é interpolado diretamente em `"mesh_id":"%s"` **sem `json_escape`**. Como `valid_ssid` (`validation.sh:L126-130`) permite `"` e `\`, um `mesh_id` com aspas viola RFC 8259 §7 (`https://www.rfc-editor.org/rfc/rfc8259.html`) e gera JSON inválido/injetado.
  - *Confiabilidade:* **(1)** L1630 marca `ust_run=1` quando `pidof usteerd` **OU** `equipe_dashboard.wifi.usteer_enabled=1` **OU** `/etc/init.d/usteer enabled`, reportando `"usteer_running":true` mesmo se `usteerd` não estiver rodando ou tiver falhado na instalação (`L4-P2-46`). **(2)** L1623 ignora `bss_transition` (802.11v) ao determinar `roaming_enabled`, e L1636 não verifica se a seção `mesh` tem `disabled='1'`.
- **Confronto com upstream:** No OpenWrt 24.10/25.12 (`usteer/openwrt/usteer/files/etc/init.d/usteer`), o binário real é `/sbin/usteerd` (gerenciado via `procd`) e o estado de runtime confiável é `ubus list usteer` ou `pidof usteerd` — confundir `init.d enabled`/flag UCI com `running` distorce o diagnóstico.
- **Sugestão (Nota < S):** Escapar `$mesh_id` com `json_escape`, separar `usteer_running` (apenas `pidof usteerd` / `ubus list usteer`) de `usteer_enabled`, e ignorar interfaces mesh com `disabled='1'`.
  - **Antes (`wifi.sh:L1630` e `L1649`):**
    ```sh
    { pidof usteerd >/dev/null 2>&1 || [ "$(uci -q get equipe_dashboard.wifi.usteer_enabled)" = "1" ] || { [ -x /etc/init.d/usteer ] && /etc/init.d/usteer enabled >/dev/null 2>&1; }; } && ust_run=1
    ...
    "$mesh_id"
    ```
  - **Depois:**
    ```sh
    { pidof usteerd >/dev/null 2>&1 || ubus -S list usteer >/dev/null 2>&1; } && ust_run=1
    ...
    "$(json_escape "$mesh_id")"
    ```
  - **Impacto:** Elimina quebra/injeção de JSON e falso positivo de daemon em execução.

---

#### handle_wifi › `wifi-roaming-toggle` (`wifi.sh:L1651-L1739`) — Nota: C
- **O que faz e papel arquitetural:** Ativa ou desativa parâmetros de roaming 802.11k, 802.11v (`bss_transition`), RNR, blindagem anti-queda (`disassoc_low_ack=0`, `max_inactivity=600`, `wpa_group_rekey=0`) e 802.11r (em 5/6 GHz sem SAE/OWE), aplicando tuning adicional em Qualcomm QSDK (`wifi_qca_apply_roaming_tuning`).
- **Contrato / forma correta de chamar:** `handle_wifi wifi-roaming-toggle <1|on|enable|0|off|disable>` (padrão `1`). Depende de `wifi_radio_5g`, `wifi_radio_6g`, `ark_hostapd_has_wnm`, `ark_has_qca_wifi`, `wifi_qca_apply_roaming_tuning`, `ark_invalidate_caches`. Executado sob `ark_mutation.lock` (mas `wifi reload` roda fora do lock). Saída: `enabled` ou `disabled`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2014`, `wifi.sh:L120` (`wifi_auto_enable_mesh_optimizations`), `wifi.sh:L476` (`wifi_enhancer_run_upgrade`). Argumentos corretos.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Apenas `iface_enc` usa `local` — e com `SC2155` (`local iface_enc="$(...)"`, L1692). Demais 8 variáveis são globais (colidem quando invocado de `wifi_auto_enable_mesh_optimizations` via `handle_wifi` recursivo). Múltiplos `SC2086` (`wireless.$iface.*`).
  - *Segurança:* **L1671 grava `wpa_group_rekey=0` em TODOS os APs (inclusive Guest)** (`L4-P0-48`), desligando permanentemente a rotação periódica de GTK (`hostapd` `wpa_auth.c:L633,897`) sem snapshot e sem reversão no `else`.
  - *Preservação de estado / Lógica:* **(1)** `else` (L1722-L1734) apaga 11 chaves, mas **nunca restaura nem apaga** `rrm`, `disassoc_low_ack`, `wpa_group_rekey`, `skip_inactivity_poll`, `max_inactivity`, `auth_cache` e não captura `saved_*` antes de sobrescrever (`L4-P1-41`). **(2)** L1693-L1713 usam `case "$iface_enc" in *sae*|*owe*) ... *) ...`: isso aplica `ieee80211r=1` e `ft_psk_generate_local=1` também a `wpa2`/`wpa3` (802.1X EAP Enterprise!), onde `ft_psk_generate_local=1` é inválido, e a `none` (rede aberta). **(3)** L1701 testa `[ "$dev" = "$radio5" ] || [ "$dev" = "radio1" ] || ... || [ "$dev" = "radio2" ]` — em placas onde `radio1` é 2.4 GHz, ativa 802.11r em 2.4 GHz contra a intenção do próprio código. **(4)** `mob_dom="a1b2"` hardcoded (exemplo literal de `hostapd.conf:L2692`), em vez de usar o default derivado do SSID no OpenWrt (`md5(ssid)[0..3]`). **(5)** Quando `ark_has_qca_wifi` é verdadeiro (L1716-1718), `wifi_qca_apply_roaming_tuning` apaga `ieee80211r` de todos os APs logo após L1702-1705 tê-lo ativado (inconsistência benigna, porém redundante). **(6)** Não define `reassociation_deadline` (OpenWrt 24.10 usa default `1000` TU em `hostapd.sh:L966`; OpenWrt 25.12 usa `20000` TU em `wireless.wifi-iface.json:L967` — aceitável delegar ao default do OpenWrt).
- **Confronto com upstream:**
  - **`ieee80211v` (L1679) e `rrm` (L1665) NÃO EXISTEM no OpenWrt 24.10 nem 25.12** (`openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh:L326-339,904-935`; `openwrt-25.12/.../wireless.wifi-iface.json` e `ap.uc:L61,252-258`). No OpenWrt, 802.11k usa `ieee80211k=1` (que já ativa `rrm_neighbor_report=1` e `rrm_beacon_report=1` por padrão) + `rnr=1`; 802.11v WNM usa `bss_transition=1` (e opcionalmente `wnm_sleep_mode`, `time_advertisement`). `rrm=1` só tem significado em drivers proprietários QSDK.
  - **`ft_psk_generate_local=1` com SAE/EAP:** Tanto `hostapd.sh:L968-975` (24.10) quanto `ap.uc:L386-399` (25.12) definem `ft_psk_generate_local=1` **somente** para `auth_type == 'psk'`, usando `0` + derivação automática de `r0kh`/`r1kh` via `md5(mobility_domain/key)` para `sae`/`psk-sae`/`eap`. A decisão defensiva de omitir 802.11r em `*sae*|*owe*` é tecnicamente justificável por compatibilidade com clientes FT-SAE problemáticos, mas forçar `ft_psk_generate_local=1` no ramo `*)` quebra redes EAP (`L4-P1-41`).
  - **`wpa_group_rekey=0`:** `hostapd.sh:L670` e `ap.uc:L203` repassam `wpa_group_rekey=0` literalmente ao `hostapd.conf`, e `hostapd/src/ap/wpa_auth.c:L633,897` omitem o registro de `eloop_register_timeout(..., wpa_rekey_gtk)` quando `0` (`L4-P0-48`).
  - **`ark_hostapd_has_wnm` (`common.sh:L126-142`):** Corretamente protege imagens `wpad-basic-*` (onde `hostapd-basic.config:L162` tem `#CONFIG_WNM=y`) contra crash do `hostapd` por `bss_transition=1`.
- **Sugestão (Nota < S):** Remover chaves inexistentes (`ieee80211v`; manter `rrm` apenas sob `ark_has_qca_wifi`), substituir `wpa_group_rekey=0` pelo padrão seguro `86400` (ou não alterar), restringir 802.11r estritamente a `psk|psk2|psk-mixed|psk2+ccmp` nos rádios `$radio5`/`$radio6` detectados por banda (sem `radio1`/`radio2` fixos), e salvar/restaurar estado prévio.
  - **Antes (`wifi.sh:L1665-L1713`):**
    ```sh
    uci -q set "wireless.$iface.rrm=1"
    ...
    uci -q set "wireless.$iface.wpa_group_rekey=0"
    ...
    if ark_hostapd_has_wnm; then
    	uci -q set "wireless.$iface.ieee80211v=1"
    	uci -q set "wireless.$iface.bss_transition=1"
    fi
    ...
    local iface_enc="$(uci -q get "wireless.$iface.encryption" || echo '')"
    case "$iface_enc" in
    	*sae*|*owe*) ... ;;
    	*)
    		if [ "$dev" = "$radio5" ] || [ "$dev" = "radio1" ] || { [ -n "$radio6" ] && [ "$dev" = "$radio6" ]; } || [ "$dev" = "radio2" ]; then
    			uci -q set "wireless.$iface.ieee80211r=1"
    			uci -q set "wireless.$iface.ft_over_ds=0"
    			uci -q set "wireless.$iface.ft_psk_generate_local=1"
    			uci -q set "wireless.$iface.mobility_domain=$mob_dom"
    ```
  - **Depois:**
    ```sh
    local iface_enc
    iface_enc="$(uci -q get "wireless.$iface.encryption" || echo '')"
    # Preservar rotacao periodica GTK (padrao IEEE 802.11 / hostapd: 86400s para CCMP)
    uci -q set "wireless.$iface.wpa_group_rekey=86400"
    if ark_hostapd_has_wnm; then
    	uci -q set "wireless.$iface.bss_transition=1"
    else
    	uci -q delete "wireless.$iface.bss_transition" 2>/dev/null || true
    fi
    case "$iface_enc" in
    	psk|psk2|psk-mixed|psk2+ccmp)
    		if { [ -n "$radio5" ] && [ "$dev" = "$radio5" ]; } || { [ -n "$radio6" ] && [ "$dev" = "$radio6" ]; }; then
    			uci -q set "wireless.$iface.ieee80211r=1"
    			uci -q set "wireless.$iface.ft_over_ds=0"
    			uci -q set "wireless.$iface.ft_psk_generate_local=1"
    			uci -q delete "wireless.$iface.mobility_domain" 2>/dev/null || true
    		else
    			uci -q delete "wireless.$iface.ieee80211r"
    			uci -q delete "wireless.$iface.ft_over_ds"
    			uci -q delete "wireless.$iface.ft_psk_generate_local"
    			uci -q delete "wireless.$iface.mobility_domain"
    		fi
    		;;
    	*)
    		uci -q delete "wireless.$iface.ieee80211r"
    		uci -q delete "wireless.$iface.ft_over_ds"
    		uci -q delete "wireless.$iface.ft_psk_generate_local"
    		uci -q delete "wireless.$iface.mobility_domain"
    		;;
    esac
    ```
  - **Impacto:** Fecha vulnerabilidade de GTK sem rotação, corrige FT em EAP e rádios invertidos, elimina opções UCI mortas e usa derivação automática de `mobility_domain` por SSID do OpenWrt.

---

#### handle_wifi › `wifi-usteer-toggle` (`wifi.sh:L1740-L1840`) — Nota: D
- **O que faz e papel arquitetural:** Habilita (auto-instalando via `apk`/`opkg` em background se ausente) ou desabilita o daemon `usteer`, aplicando calibração via `ark_usteer_apply_defaults` (`common.sh:L3684-L3710`) e configurando 802.11k/v nos APs LAN; bloqueia a execução se `ark_has_qualcomm_son` estiver ativo.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-usteer-toggle <1|on|enable|0|off|disable>` (padrão `1`). Depende de `ark_has_qualcomm_son`, `ark_hostapd_has_wnm`, `ark_usteer_apply_defaults`, `ark_clear_feature_user_disabled`. Executado sob `ark_mutation.lock`. Saída: `qualcomm_son_active`, `enabled` ou `disabled`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2039`, `wifi.sh:L123` (`wifi_auto_enable_mesh_optimizations`), `root/usr/lib/ark/modules/ezsetup.sh:L385,2455,2534`. Ordem correta. **Atenção:** Em `src/modules/wifi.js:L2040-2060`, se `wifi-usteer-toggle` retornar `qualcomm_son_active` com exit `0`, a UI trata como sucesso e mostra `"Assistente usteer iniciado com sucesso!"`.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis sem `local`; `wireless.$iface.*` sem aspas (`SC2086`); `seq 1 15` (BusyBox tem `seq`, mas loop contador POSIX evita fork); `ping -c 1 -W 2` (compatível com AL-ARK-001, sem `-i` float).
  - *Concorrência / Estado / Bugs críticos (`L4-P0-46`):*
    1. **Mudança em `wireless` sem `wifi reload` (L1792-L1826):** No caminho já instalado, modifica 802.11k/v/RNR/`disassoc_low_ack`/`wpa_group_rekey`/`auth_cache` e chama `uci commit wireless` (L1820), mas **nunca chama `wifi reload`**, logo o `hostapd` em execução não recebe `rrm_neighbor_report=1` nem `bss_transition=1` (dos quais o `usteer` depende!).
    2. **Assimetria e falso estado no auto-install (L1748, L1752-L1787):** L1748 grava `usteer_enabled=1` **antes** do download em background. Se `apk add`/`opkg install` falhar, L1778 zera `usteer_installing=0`, mas **nunca zera `usteer_enabled`** (permanecendo `1`, o que leva `wifi-roaming-status` a reportar `usteer_running=true` sem o pacote instalado!). Além disso, o caminho auto-install **nunca configura 802.11k/v** no `/etc/config/wireless`, roda totalmente fora de `ark_mutation.lock` e não invalida caches ao concluir.
    3. **Violação de guardrail AL-ARK-021 no disable (L1829-L1839):** Ao desabilitar `usteer`, não grava `equipe_dashboard.usteer.user_disabled=1` (e `enabled=0`), contrariando a simetria com `ark_clear_feature_user_disabled usteer` (L1780, L1822) e o contrato de `ark_feature_policy_drifted` (`common.sh:L544-550`).
    4. **Efeitos colaterais destrutivos e segurança:** L1795 aplica `wpa_group_rekey=0` em todos os APs (`L4-P0-48`); L1812-L1818 apagam destrutivamente `ieee80211k`/`rrm_*`/`bss_transition` de APs não-LAN (ex.: Guest) sem snapshot; L1744 usa `return 0` enquanto outros ramos usam `exit 2`.
- **Confronto com upstream:** (`github.com/openwrt/usteer`)
  - **Guardrail AL-ARK-004 (POSITIVO):** `ark_usteer_expected_ssids` (`common.sh:L3576-3610`) verifica `local_mode` e, quando `local_mode=1`, seleciona **apenas SSIDs presentes em ≥ 2 rádios locais** (`sort | uniq -d`), impedindo que `usteerd` (`local_node.c:L661-665,808-820`) zere `rrm_nr_set` em SSIDs banda-única!
  - **Valores negativos `-70`/`-74`/`-78` (VALIDADO OK — zero falso positivo):** Em `usteer/policy.c:L157-162` (`usteer_snr_to_signal`), valores `< 0` são aceitos diretamente como nível de sinal absoluto em dBm (`if (snr < 0) return snr;`).
  - **BUG 1 (`L4-P1-42`) — `local_mode='1'` hardcoded quebra roaming multi-roteador:** Em `usteer/remote.c:L318-319`, `if (config.local_mode) return;` desativa completamente toda comunicação UDP entre APs. Porém `ark_usteer_apply_defaults` (`common.sh:L3694`) força `local_mode='1'` **inclusive quando chamado via `wifi-mesh-set` / `wifi-mesh-satellite-apply` → `wifi_auto_enable_mesh_optimizations()`**! Numa rede Master + Satélites, o `usteer` fica cego para os nós vizinhos.
  - **BUG 2 (`L4-P1-42`) — Opção `max_retries='3'` inexistente:** `common.sh:L3706` grava `usteer.@usteer[0].max_retries='3'`, mas tanto `openwrt/usteer/files/etc/init.d/usteer:L73-84` quanto `usteer/ubus.c:L157` utilizam **`max_retry_band`** (não `max_retries`).
  - **BUG 3:** `ieee80211v=1` na L1806 é opção inexistente no OpenWrt 24.10/25.12 (`hostapd.sh`/`ap.uc`).
- **Sugestão (Nota < S):** Corrigir `local_mode` (usar `0` em topologia multi-AP/mesh/satellite, preservando `1` em roteador único para AL-ARK-004), trocar `max_retries` por `max_retry_band`, disparar `wifi reload` após alterar `wireless`, reverter `usteer_enabled=0` em caso de falha do auto-install, registrar `user_disabled=1` no disable e remover `wpa_group_rekey=0`/`ieee80211v`.
  - **Antes (`wifi.sh:L1778-L1786` e `L1820-L1838`):**
    ```sh
    uci -q set equipe_dashboard.wifi.usteer_installing=0
    if [ -x /etc/init.d/usteer ] || [ "$inst_ok" = "1" ]; then
    	...
    	uci -q set equipe_dashboard.wifi.usteer_enabled=1
    fi
    uci commit equipe_dashboard 2>/dev/null || true
    ...
    uci commit wireless 2>/dev/null || true
    ark_usteer_apply_defaults
    ark_clear_feature_user_disabled usteer || true
    [ -x /etc/init.d/usteer ] && { /etc/init.d/usteer enable ...; /etc/init.d/usteer restart ...; }
    ```
  - **Depois:**
    ```sh
    uci -q set equipe_dashboard.wifi.usteer_installing=0
    if [ -x /etc/init.d/usteer ] || [ "$inst_ok" = "1" ]; then
    	ark_clear_feature_user_disabled usteer || true
    	ark_usteer_apply_defaults
    	/etc/init.d/usteer enable >/dev/null 2>&1 || true
    	/etc/init.d/usteer restart >/dev/null 2>&1 || true
    	uci -q set equipe_dashboard.wifi.usteer_enabled=1
    else
    	uci -q set equipe_dashboard.wifi.usteer_enabled=0
    fi
    uci commit equipe_dashboard 2>/dev/null || true
    ark_invalidate_caches
    ...
    # No caminho ja instalado, recarregar wireless para hostapd aplicar 802.11k/v:
    uci commit wireless 2>/dev/null || true
    ark_clear_feature_user_disabled usteer || true
    ark_usteer_apply_defaults
    [ -x /etc/init.d/usteer ] && { /etc/init.d/usteer enable >/dev/null 2>&1 || true; /etc/init.d/usteer restart >/dev/null 2>&1 || true; }
    (sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
    ...
    # No disable:
    uci -q set equipe_dashboard.usteer=feature
    uci -q set equipe_dashboard.usteer.user_disabled=1
    uci -q set equipe_dashboard.usteer.enabled=0
    ```
  - **Impacto:** Faz `usteer` realmente operar com `hostapd` 802.11k/v, corrige falso estado em falha de rede/pacote, cumpre AL-ARK-021 e restaura coordenação inter-AP em malhas multi-roteador.

---

#### handle_wifi › `wifi-txbalance-toggle` (`wifi.sh:L1841-L1900`) — Nota: B
- **O que faz e papel arquitetural:** Ajusta `txpower` dos rádios para 15 dBm (2.4 GHz), 20 dBm (5 GHz) e 23 dBm (6 GHz) para reduzir sticky clients, tentando salvar as potências anteriores em `saved_txpower_*` e restaurá-las ao desativar.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-txbalance-toggle <1|on|enable|0|off|disable>` (padrão `1`). Depende de `wifi_radio_2g`, `wifi_radio_5g`, `wifi_radio_6g`, `ark_invalidate_caches`. Executado sob `ark_mutation.lock`. Saída: `enabled` ou `disabled`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2207` e `wifi.sh:L106` (`wifi_auto_enable_mesh_optimizations`). Ordem correta.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `state`, `radio2`, `radio5`, `radio6`, `cur_tx*`, `saved_tx*` sem `local`; L1847-1848 usam `/etc/config` sem `${ARK_ROOT:-}`.
  - *Preservação de estado / Idempotência (`L4-P1-50` — violação do padrão AL-ARK-017):* A estrutura `saved_txpower_*` está bem intencionada, **porém falha em clean slate quando habilitado duas vezes**: se originalmente `wireless.$radio2.txpower` estava vazio (`auto`), na 1ª ativação `[ -n "$cur_tx2" ]` é falso e `saved_txpower_2g` permanece vazio enquanto `txpower=15` é gravado. Se `wifi-txbalance-toggle 1` for chamado uma 2ª vez, `[ -z "$(uci -q get ...saved_txpower_2g)" ]` ainda é verdadeiro, lê `cur_tx2=15` (o próprio valor balanceado!) e grava `saved_txpower_2g=15`! Ao desativar depois, restaura `15`/`20`/`23` em vez de deletar para `auto`, perdendo o estado original permanentemente.
  - *Concorrência:* `wifi reload` em background fora do lock.
- **Confronto com upstream:** No OpenWrt 24.10/25.12 (`mac80211.sh:L39`, `wireless.wifi-device.json`, `hostapd.uc:L428`), `txpower` é opção de `wifi-device` (nível de rádio). Alterar `txpower` via UCI + `wifi reload` faz `old_config.radio != config.radio` em `hostapd.uc:L428`, derrubando clientes e reiniciando CAC DFS se o rádio 5 GHz estiver em canal DFS (no Brasil/FCC, 23 dBm em 6 GHz também será clampado pelo kernel para 12 dBm em `country BR`, o que é seguro no `cfg80211`).
- **Sugestão (Nota < S):** Adotar sentinela `__unset__` (padrão AL-ARK-017) ao capturar `txpower` vazio na 1ª ativação, tratar `__unset__` com `uci delete` no revert, e respeitar `${ARK_ROOT:-}`.
  - **Antes (`wifi.sh:L1851-L1854` e `L1876-L1880`):**
    ```sh
    if [ -z "$(uci -q get equipe_dashboard.wifi.saved_txpower_2g)" ]; then
    	cur_tx2="$(uci -q get "wireless.$radio2.txpower" || true)"
    	[ -n "$cur_tx2" ] && uci -q set "equipe_dashboard.wifi.saved_txpower_2g=$cur_tx2"
    fi
    ...
    if [ -n "$saved_tx2" ] && [ -n "$radio2" ]; then
    	uci -q set "wireless.$radio2.txpower=$saved_tx2"
    elif [ -n "$radio2" ]; then
    	uci -q delete "wireless.$radio2.txpower"
    fi
    ```
  - **Depois:**
    ```sh
    if [ -n "$radio2" ] && [ -z "$(uci -q get equipe_dashboard.wifi.saved_txpower_2g)" ]; then
    	cur_tx2="$(uci -q get "wireless.$radio2.txpower" || true)"
    	uci -q set "equipe_dashboard.wifi.saved_txpower_2g=${cur_tx2:-__unset__}"
    fi
    ...
    if [ -n "$radio2" ]; then
    	if [ -n "$saved_tx2" ] && [ "$saved_tx2" != "__unset__" ]; then
    		uci -q set "wireless.$radio2.txpower=$saved_tx2"
    	else
    		uci -q delete "wireless.$radio2.txpower"
    	fi
    fi
    ```
  - **Impacto:** Garante idempotência real e preservação de estado exata em clean slate (zero regressão após ativações repetidas).

---

#### handle_wifi › `wifi-mesh-pair-open` (`wifi.sh:L1901-L1908`) — Nota: B
- **O que faz e papel arquitetural:** Abre janela temporária de 180 segundos de pareamento no Roteador Mestre, gerando um token aleatório de 12 caracteres gravado em `${ARK_ROOT}/tmp/ark-mesh-pair.token` (consumido por `/www/cgi-bin/ark-mesh-export`).
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mesh-pair-open`. Lê `ARK_ROOT`; depende de `json_escape`. Executado sob `ark_mutation.lock`. Saída JSON: `{"ok":true,"token":"<tok>","expires_in":180}`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2275` (`['wifi-mesh-pair-open']`). Consumidor do arquivo: `root/www/cgi-bin/ark-mesh-export:L151-160`.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `pair_tok`, `exp_ts` sem `local`; usa `${ARK_ROOT}` corretamente e `umask 077` em subshell (bom!).
  - *Segurança (`L4-P2-43`):* **(1)** Fallback em L1903 cai para `date +%s` (timestamp previsível de 10 dígitos!) caso `/dev/urandom` ou `hexdump` falhem, em vez de abortar com erro. **(2)** `rm -f` + `>` (L1905-1906) em `/tmp` tem janela TOCTOU em vez de escrita atômica via `mktemp` + `chmod 600` + `mv`. **(3)** Uso de `json_escape` na L1907 é correto.
  - *Concorrência:* Cada chamada sobrescreve o token anterior, o que é adequado para janela única de 3 min.
- **Confronto com upstream:** `/dev/urandom` e `umask 077` seguem boas práticas Linux/BusyBox; o consumidor `ark-mesh-export:L152` verifica `[ -f "$pair_file" ] && [ ! -L "$pair_file" ]` e valida `${#client_tok} -ge 8` e `$now -le $saved_exp`, coerente com este gerador.
- **Sugestão (Nota < S):** Remover o fallback inseguro `date +%s` (falhar seguro se não houver CSPRNG) e gravar atomicamente via arquivo temporário + `mv`.
  - **Antes (`wifi.sh:L1902-L1906`):**
    ```sh
    pair_tok="$(tr -dc 'A-HJ-NP-Za-km-z2-9' < /dev/urandom 2>/dev/null | head -c 12)"
    [ "${#pair_tok}" -ge 8 ] || pair_tok="$(hexdump -n 8 -e '8/1 "%02x"' /dev/urandom 2>/dev/null || date +%s)"
    exp_ts=$(( $(date +%s) + 180 ))
    rm -f "${ARK_ROOT}/tmp/ark-mesh-pair.token" 2>/dev/null || true
    ( umask 077; printf '%s %s\n' "$pair_tok" "$exp_ts" > "${ARK_ROOT}/tmp/ark-mesh-pair.token" )
    ```
  - **Depois:**
    ```sh
    local pair_tok exp_ts tmp_tok target_tok="${ARK_ROOT:-}/tmp/ark-mesh-pair.token"
    pair_tok="$(dd if=/dev/urandom bs=64 count=1 2>/dev/null | tr -dc 'A-HJ-NP-Za-km-z2-9' | head -c 12)"
    [ "${#pair_tok}" -ge 8 ] || pair_tok="$(hexdump -n 8 -e '8/1 "%02x"' /dev/urandom 2>/dev/null || true)"
    [ "${#pair_tok}" -ge 8 ] || { echo '{"ok":false,"error":"Entropia indisponivel"}'; return 1; }
    exp_ts=$(( $(date +%s) + 180 ))
    tmp_tok="${target_tok}.tmp.$$"
    ( umask 077; printf '%s %s\n' "$pair_tok" "$exp_ts" > "$tmp_tok" ) && mv -f "$tmp_tok" "$target_tok"
    ```
  - **Impacto:** Elimina risco de token previsível e escrita parcial/TOCTOU em `/tmp`, além de evitar `SIGPIPE` contínuo de `tr < /dev/urandom`.

---

#### handle_wifi › `wifi-mesh-set` (`wifi.sh:L1909-L1940`) — Nota: C
- **O que faz e papel arquitetural:** Cria/habilita a interface de backhaul sem fio 802.11s (`wireless.extra_mesh_r1`) em 5 GHz (fallback 2.4 GHz / `radio0`) com criptografia WPA3-SAE e dispara `wifi_auto_enable_mesh_optimizations`, ou remove todas as interfaces mesh quando desabilitado.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mesh-set <1|enable|0|disable> [mesh_id] [mesh_key]`. Depende de `wifi_radio_5g`, `wifi_radio_2g`, `valid_ssid`, `valid_wifi_password`, `wifi_auto_enable_mesh_optimizations`, `wifi_cleanup_mesh_interfaces`, `ark_invalidate_caches`. Executado sob `ark_mutation.lock`. Saída: `enabled` ou `disabled`; exit `2` em entrada inválida.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2302` (`['wifi-mesh-set', '0']`) e `L2333` (`['wifi-mesh-set', '1', id, key]`). **Divergência crítica com a UI:** `src/modules/wifi.js:L2226` pré-preenche `meshKeyInput` com a chave padrão legada (proibida pela AUD-001); no backend (L1917-1921), esse valor é trocado silenciosamente por 24 chars aleatórios **sem devolvê-lo à UI**, impossibilitando configurar manualmente um 2º roteador com a mesma chave (`L4-P1-43`).
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `state`, `mesh_id`, `mesh_key`, `radio5` sem `local`; validação de `mesh_id` (`valid_ssid`) e `mesh_key` (`valid_wifi_password`) é boa contra injeção UCI.
  - *Concorrência (`L4-P1-44`):* L1932 chama `wifi_auto_enable_mesh_optimizations`, que chama até 4 vezes `handle_wifi` (disparando até 3–4 `(sleep 1; wifi reload) &`), seguido de mais um `(sleep 1; wifi reload) &` na L1933 — gerando até **4–5 `wifi reload` concorrentes** fora de `ark_mutation.lock`!
  - *Efeitos colaterais:* Ativar mesh altera `txpower`, `wifi6_accel`, `roaming` e ativa `usteer` (com `local_mode=1`, `L4-P1-42`!), e o disable (L1936) apenas remove interfaces mesh, sem reverter nenhum dos ajustes colaterais.
- **Confronto com upstream:**
  - **Requisito `CONFIG_MESH` (`L4-P1-43`):** No OpenWrt 24.10 e 25.12 (`package/network/services/hostapd/Makefile:L106-151`), `wpad-basic-*` **não** compila `CONFIG_MESH=y`; 802.11s criptografado (`encryption='sae'`) exige `wpad-mesh-*` ou `wpad-*` completo (`wpad-mbedtls`/`wpad-openssl`/`wpad-wolfssl`). `wifi-mesh-set` não verifica esse pré-requisito e responde `enabled` mesmo quando `wpa_supplicant` não consegue subir a interface mesh.
  - **Canal fixo obrigatório (`L4-P1-43`):** Em `openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh:L853-880`, a interface 802.11s opera na frequência exata do rádio (`freq`). Se `wireless.$radio5.channel` estiver em `auto`, nós distintos escolhem canais diferentes via ACS e nunca formam peering 802.11s.
  - **`mesh_fwding`:** Em `mac80211` / `wireless.wifi-iface.json:L637`, `mesh_fwding` assume padrão `1` (OK omitir quando HWMP L2 é desejado, mas declarar explícito evita ambiguidade).
- **Sugestão (Nota < S):** Validar `CONFIG_MESH` no `wpad`/`wpa_supplicant` instalado, exigir ou alertar sobre canal fixo (não-`auto`) no rádio mesh, rejeitar chave default insegura (em vez de trocá-la silenciosamente sem informar o usuário) ou retorná-la no JSON, e consolidar um único `wifi reload`.
  - **Antes (`wifi.sh:L1913-L1934`):**
    ```sh
    case "$mesh_key" in
    	''|arkmeshkey'123')
    		mesh_key="$(tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 24)"
    		;;
    esac
    valid_wifi_password "$mesh_key" || { echo 'Chave Mesh WPA3 invalida (8 a 63 caracteres)' >&2; exit 2; }
    ...
    uci commit wireless
    wifi_auto_enable_mesh_optimizations
    (sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
    ```
  - **Depois:**
    ```sh
    # Verificar suporte a 802.11s SAE (wpad-mesh-* ou wpad completo)
    if ! wpa_supplicant -v 2>/dev/null | grep -qiE 'mesh' && \
       { ark_has_apk && apk list -I 2>/dev/null | grep -Eq '^wpad-basic' || ark_has_opkg && opkg list-installed 2>/dev/null | grep -Eq '^wpad-basic'; }; then
    	echo 'Pacote wpad-basic nao suporta 802.11s SAE (instale wpad-mbedtls ou wpad-mesh-mbedtls)' >&2
    	exit 2
    fi
    case "$mesh_key" in
    	''|arkmeshkey'123')
    		echo 'Defina uma chave Mesh WPA3 dedicada (nao use a chave padrao)' >&2
    		exit 2
    		;;
    esac
    ```
  - **Impacto:** Elimina falha silenciosa em `wpad-basic`, previne dessincronia silenciosa de chaves entre Mestre/Satélite e reduz reloads concorrentes.

---

#### handle_wifi › `wifi-mesh-cleanup|wifi-cleanup-mesh` (`wifi.sh:L1941-L1945`) — Nota: B
- **O que faz e papel arquitetural:** Alias duplo para purgar todas as interfaces mesh ativas no kernel (`iw`/`ip link`) e seções UCI `mode=mesh` via `wifi_cleanup_mesh_interfaces` (L126-L156), seguido de `wifi reload`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mesh-cleanup` ou `handle_wifi wifi-cleanup-mesh`. Depende de `wifi_cleanup_mesh_interfaces`, `ark_invalidate_caches`. Executado sob `ark_mutation.lock`. Saída: `ok`.
- **Chamadores reais e ordem:** Nenhum chamador direto em `src/` ou `root/` (código CLI/recuperação manual).
- **Auditoria de engenharia:**
  - *POSIX/ash:* Ramo em si é limpo (5 linhas).
  - *Efeitos colaterais (`L4-P2-47`):* Delega diretamente a `wifi_cleanup_mesh_interfaces` (`wifi.sh:L126-L156`), cuja linha 134 coleta qualquer interface de rede cujo nome case `grep -E 'mesh'` e executa `ip link delete dev "$iface"` — podendo destruir bridges, VLANs ou túneis não-Wi-Fi nomeados com `mesh`. Além disso, agenda `wifi reload` assíncrono fora de `ark_mutation.lock`.
- **Confronto com upstream:** Em OpenWrt `netifd`/`mac80211.sh`, a remoção da seção `wifi-iface` (`mode='mesh'`) seguida de `wifi reload` já invoca `wdev_tool`/`wpa_supplicant config_set` para desfazer a interface `mesh point` de forma limpa; o teardown manual via `iw dev <if> del` é defensivo contra interfaces órfãs, desde que restrito a interfaces `type mesh point` (`iw dev`).
- **Sugestão (Nota < S):** Consolidar um único nome canônico de comando (manter alias apenas se exigido por compatibilidade CLI) e restringir `wifi_cleanup_mesh_interfaces` (L134) apenas às interfaces efetivamente `type mesh point` retornadas por `iw dev` (sem `ip link | grep mesh` genérico).
  - **Antes (`wifi.sh:L133-L134` chamado por `L1942`):**
    ```sh
    all_mesh="$(printf '%s\n%s' "$mesh_ifaces" "$(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | grep -E 'mesh')" | sort -u)"
    ```
  - **Depois:**
    ```sh
    all_mesh="$(printf '%s\n' "$mesh_ifaces" | sort -u)"
    ```
  - **Impacto:** Evita derrubar interfaces não-802.11s que contenham a substring `mesh` no nome.

---

#### handle_wifi › `wifi-mesh-satellite-discover` (`wifi.sh:L1946-L2032`) — Nota: B
- **O que faz e papel arquitetural:** Coleta estado local do roteador (gateway padrão, alcance via ping, IP/máscara/DNS LAN, MAC da `br-lan`, SSIDs/chaves 2.4 GHz e 5 GHz, `mobility_domain`, mesh e modo de potência) para pré-preencher o assistente de configuração de Roteador Secundário (Satélite).
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mesh-satellite-discover`. Read-only (isento de `ark_mutation.lock` por `*-discover` em `common.sh:L3465`). Depende de `wifi_radio_2g`, `wifi_radio_5g`, `json_escape`. Saída: JSON com 20 campos.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2580` (`['wifi-mesh-satellite-discover']`).
- **Auditoria de engenharia:**
  - *POSIX/ash:* 26 variáveis sem `local` (`L4-P2-40`); múltiplos `SC2086` (`wireless.$iface.*`, `wireless.$r5.*`, `wireless.$r2.*`). L1985 lê `/sys/class/net/br-lan/address` diretamente sem `${ARK_ROOT:-}` (`L4-P2-41`). L1954 usa `ping -c 1 -W 1` (compatível com AL-ARK-001).
  - *Lógica morta (`L4-P2-41`):* Em L2002-L2009, ambos os ramos do `if/else` atribuem o **mesmo valor** `cur_tx_mode="balanced"` — tornando o teste `txpower_balanced = 1` inoperante quando o modo real é `max`/padrão!
  - *Segurança:* Todos os 19 campos string usam `json_escape` (correto!). Porém retorna `key_2g`, `key_5g` e `mesh_key` em texto claro; como `equipe-dashboard-control` exige ACL `write` (`luci-app-equipe-dashboard.json`), o acesso é restrito a administradores autenticados, mas qualquer exposição extra de credenciais sem necessidade deve ser minimizada.
  - *Edge cases:* L1959-1961 assumem sub-rede `/24` (`subnet="${gw%.*}"; sat_ip="${subnet}.2"`), podendo sugerir IP inválido se `gw` for `/30` ou já ocupado na rede. L1968-1983 não ignoram interfaces AP com `disabled='1'`.
- **Confronto com upstream:** `ubus call network.interface.wan status` + `jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop'` (L1949) é idiomático e correto para `netifd` no OpenWrt 19.07–25.12.
- **Sugestão (Nota < S):** Corrigir o `if/else` idêntico em `cur_tx_mode`, ignorar APs desabilitados (`disabled=1`), e declarar variáveis como `local`.
  - **Antes (`wifi.sh:L2002-L2009`):**
    ```sh
    cur_tx_mode="$(uci -q get equipe_dashboard.wifi.txpower_mode || echo '')"
    [ -n "$cur_tx_mode" ] || {
    	if [ "$(uci -q get equipe_dashboard.wifi.txpower_balanced)" = "1" ]; then
    		cur_tx_mode="balanced"
    	else
    		cur_tx_mode="balanced"
    	fi
    }
    ```
  - **Depois:**
    ```sh
    cur_tx_mode="$(uci -q get equipe_dashboard.wifi.txpower_mode || echo '')"
    [ -n "$cur_tx_mode" ] || {
    	if [ "$(uci -q get equipe_dashboard.wifi.txpower_balanced)" = "1" ]; then
    		cur_tx_mode="balanced"
    	else
    		cur_tx_mode="max"
    	fi
    }
    ```
  - **Impacto:** Reflete o modo real de potência na UI do assistente de satélite.

---

#### handle_wifi › `wifi-mesh-satellite-pull-master` (`wifi.sh:L2033-L2073`) — Nota: D
- **O que faz e papel arquitetural:** Busca no Roteador Mestre (`http://<master_ip>/cgi-bin/ark-mesh-export`), autenticando via header `X-Ark-Mesh-Token`, o JSON de credenciais Wi-Fi/Mesh/canais/`mobility_domain` para importar no Satélite.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mesh-satellite-pull-master [master_ip] [pair_token]`. Depende de `valid_ipv4`, `json_escape` e `uclient-fetch`/`wget`/`curl`. **Lock:** Não está listado em `ark_is_readonly_action()` (`common.sh:L3465`), portanto adquire `ark_mutation.lock` apesar de ser somente leitura (`L4-P1-47`). Saída: JSON do mestre ou `{"ok":false,"error":"..."}`; exit `2` se IP inválido.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2745-2747` (`['wifi-mesh-satellite-pull-master', targetIp, pairTok]`). Ordem e tipos corretos.
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis `master_ip`, `pair_token`, `res` sem `local`. Boa validação de `master_ip` (`valid_ipv4` + bloqueio de `127.*`, L2038) e sanitização de `pair_token` (`tr -cd 'A-Za-z0-9_-'`, L2042) contra CRLF/header injection!
  - *Segurança (`L4-P1-47`):* Transmite `X-Ark-Mesh-Token` e recebe `key_2g`, `key_5g`, `mesh_key` sobre **HTTP em texto claro** (`http://${master_ip}/cgi-bin/ark-mesh-export`). Qualquer sniff na LAN/Wi-Fi (especialmente se o satélite ainda estiver conectado sem TLS) captura as PSKs. Além disso, `valid_ipv4` não bloqueia endereços públicos roteáveis (SSRF para porta 80 de hosts arbitrários na WAN se o admin digitar IP externo).
  - *Concorrência:* Adquire `ark_mutation.lock` durante espera de rede (`-T 2`), podendo bloquear outras mutações desnecessariamente.
- **Confronto com upstream:** (`openwrt/uclient`)
  - **BUG CRÍTICO P0 (`L4-P0-41`):** Em `openwrt/uclient` (`uclient-fetch.c:L568,653,675,700`, `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c`):
    ```c
    /* usage(), L568 */
    "	--header='Header: value'	Add HTTP header. Multiple allowed\n"
    /* getopt_long(), L700 */
    while ((ch = getopt_long(argc, argv, "46cO:P:qsT:U:vY:", longopts, &longopt_idx)) != -1)
    ```
    **`uclient-fetch` NÃO POSSUI A FLAG CURTA `-H`!** Aceita exclusivamente `--header='Header: value'`. Na L2048, `wifi.sh` executa:
    `uclient-fetch -q -T 2 -H "X-Ark-Mesh-Token: ${pair_token}" -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true`
    Como `uclient-fetch` está instalado em **100% das imagens OpenWrt padrão** e é testado primeiro (`if command -v uclient-fetch`), a chamada com token **falha imediatamente** com `unrecognized option: -H` (exit 1, `res=""`) sem cair para `wget`/`curl`, enquanto chamadas sem token recebem sempre `403 Pareamento bloqueado` de `root/www/cgi-bin/ark-mesh-export:L180-183`! Ou seja, **o pareamento autenticado Satélite↔Mestre está 100% quebrado em todo OpenWrt padrão**.
- **Sugestão (Nota < S):** Corrigir `-H` para `--header="X-Ark-Mesh-Token: ${pair_token}"` no `uclient-fetch`, incluir `wifi-mesh-satellite-pull-master` em `ark_is_readonly_action()`, restringir `master_ip` a faixas RFC1918/link-local e tentar HTTPS antes de HTTP quando disponível.
  - **Antes (`wifi.sh:L2046-L2051`):**
    ```sh
    if command -v uclient-fetch >/dev/null 2>&1; then
    	if [ -n "$pair_token" ]; then
    		res="$(uclient-fetch -q -T 2 -H "X-Ark-Mesh-Token: ${pair_token}" -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
    	else
    		res="$(uclient-fetch -q -T 2 -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
    	fi
    ```
  - **Depois:**
    ```sh
    if command -v uclient-fetch >/dev/null 2>&1; then
    	if [ -n "$pair_token" ]; then
    		res="$(uclient-fetch -q -T 2 --header="X-Ark-Mesh-Token: ${pair_token}" -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
    	else
    		res="$(uclient-fetch -q -T 2 -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
    	fi
    ```
  - **Impacto:** Restaura 100% da funcionalidade de importação autenticada Mestre→Satélite em OpenWrt padrão; zero custo adicional de RAM/Flash.

---

#### handle_wifi › `wifi-mesh-satellite-apply` (`wifi.sh:L2074-L2308`) — Nota: D
- **O que faz e papel arquitetural:** Converte o roteador inteiro em modo Roteador Secundário (AP/Satélite): captura snapshot de LAN/DHCP, desliga DHCP/RA/DHCPv6 locais, reconfigura IP/gateway/DNS da LAN, coloca a porta WAN na bridge `br-lan`, sincroniza SSIDs/chaves/roaming/canais/txpower, configura opcionalmente enlace 802.11s, altera hostname para `ARK-Secundario-XXXX`, executa `wifi_auto_enable_mesh_optimizations` e reinicia `dnsmasq`, `network` e `wifi`.
- **Contrato / forma correta de chamar:** 16 argumentos posicionais (`$2..$17`): `master_ip ip_mode sat_ip enable_wireless_mesh mesh_id mesh_key ssid_2g key_2g ssid_5g key_5g mobility_domain sat_netmask sat_dns target_channel_5g target_channel_2g tx_power_mode`. Executado sob `ark_mutation.lock`. Saída: `{"ok":true,"new_ip":"...","ip_mode":"..."}`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3391-L3410` passa todos os 16 argumentos na ordem exata (com `target_channel_2g` fixo como `''` em L3407).
- **Auditoria de engenharia:**
  - *Segurança / Validação (`L4-P0-43`):* **ZERO validação em todos os 16 parâmetros `$2..$17`!**
    - Não valida `master_ip`, `sat_ip`, `sat_netmask` nem `sat_dns` via `valid_ipv4` (pode gravar IP/máscara inválidos em `network.lan` e causar lockout total após `/etc/init.d/network restart`).
    - Não valida `ssid_2g`, `ssid_5g`, `mesh_id` via `valid_ssid`, nem `key_2g`, `key_5g`, `mesh_key` via `valid_wifi_password`, nem `mobility_domain` (`^[0-9a-fA-F]{4}$`), nem `target_channel_5g`/`target_channel_2g` (inteiros válidos).
    - L2135 faz `for d in $(echo "$sat_dns" | tr ',' ' ')` sem `set -f` — um `*` em `$sat_dns` sofre expansão de glob do shell.
    - L2307 faz `printf '{"ok":true,"new_ip":"%s","ip_mode":"%s"}\n' "$sat_ip" "$ip_mode"` **sem `json_escape`**, permitindo injeção/quebra de JSON.
  - *Preservação de estado (`L4-P0-44` e `L4-P1-48`):*
    - **Bug destrutivo de snapshot DHCP (L2110-L2112):** Ao contrário de L2105-L2109 (que testam `[ -z "$(uci -q get ...saved_*)" ]`), L2110-L2112 sobrescrevem `saved_dhcp_ignore`, `saved_dhcp_ra` e `saved_dhcpv6` incondicionalmente em toda chamada! Se o usuário reaplicar configurações num satélite já ativo, grava `1`/`disabled`/`disabled` no snapshot e **destrói permanentemente a restauração do DHCP no `wifi-mesh-satellite-revert`**.
    - Não captura snapshot de `system.@system[0].hostname`, `network.wan.disabled`, `wireless` (SSIDs, chaves, canais, txpower, roaming) nem `network.wan6` (`L4-P1-48`).
    - L2243/2251/2259 gravam `equipe_dashboard.wifi.txpower_mode` e `txpower_balanced` **sem garantir `equipe_dashboard.wifi=settings`** (em instalação limpa, falha silenciosamente!).
  - *Compatibilidade OpenWrt 19.07–25.12 (`L4-P1-48`):*
    - L2145-L2156 só adicionam `wan_dev` a seções `=device` (`name='br-lan'`, sintaxe DSA 21.02+), ignorando `swconfig` / `network.lan.ifname` legado (19.07), e **não desativam `network.wan6`**, deixando o cliente DHCPv6/SLAAC `wan6` rodando sobre uma porta que foi movida para `br-lan`!
    - L2177/L2202 gravam `ieee80211v=1` (inexistente no OpenWrt 24.10/25.12, `L4-P1-41`). L2218-L2221 caem em `*)` para EAP/open, forçando `ft_psk_generate_local=1`.
    - L2265-L2276 configuram 802.11s `encryption='sae'` sem checar `CONFIG_MESH` (`wpad-basic`, `L4-P1-43`).
  - *Tempestade de concorrência (`L4-P1-44`):* L2297 chama `wifi_auto_enable_mesh_optimizations()`, que dispara até **4** subshells `(sleep 1; wifi reload; ark_invalidate_caches) &` simultâneas (além de configurar `usteer` com `local_mode=1`, `L4-P1-42`!), e 1 linha depois L2300-L2305 disparam `(sleep 2; /etc/init.d/dnsmasq restart; /etc/init.d/network restart; wifi reload) &` — criando uma corrida severa entre 5 reloads de Wi-Fi + `network restart` fora de `ark_mutation.lock`!
  - *POSIX/ash:* ~35 variáveis sem `local`; `local slave_enc="$(...)"` (L2209, `SC2155`); múltiplos `SC2086`. L2102-2103 e L2283 ignoram `${ARK_ROOT:-}`.
- **Confronto com upstream:**
  - `openwrt-24.10/hostapd.sh` e `openwrt-25.12/ap.uc`: `ieee80211v` não existe; `ft_psk_generate_local=1` só vale para `psk`.
  - `openwrt-24.10/package/network/services/hostapd/Makefile:L106-151`: 802.11s SAE requer `CONFIG_MESH=y`.
  - `openwrt/usteer/remote.c:L318`: `local_mode=1` (aplicado via L2297 → `wifi-usteer-toggle`) anula o propósito do `usteer` em satélites.
  - No `netifd`, `/etc/init.d/network restart` já recarrega integralmente os dispositivos wireless, tornando o `wifi reload` subsequente (e os 4 `wifi reload` da L2297) redundantes e conflitantes.
- **Sugestão (Nota < S):** Adicionar validação estrita de todos os 16 argumentos no início, proteger `saved_dhcp_*` contra sobrescrita (usando sentinela `__unset__`), escapar saída JSON, desabilitar `wan6`, criar `equipe_dashboard.wifi=settings`, e executar a configuração sem disparar 5 reloads concorrentes.
  - **Antes (`wifi.sh:L2075-L2113` e `L2297-L2307`):**
    ```sh
    master_ip="${2:-192.168.1.1}"
    ip_mode="${3:-static}"
    sat_ip="${4:-192.168.1.2}"
    ...
    uci -q set "equipe_dashboard.mesh.saved_dhcp_ignore=$cur_dhcp_ignore"
    [ -n "$cur_dhcp_ra" ] && uci -q set "equipe_dashboard.mesh.saved_dhcp_ra=$cur_dhcp_ra"
    [ -n "$cur_dhcpv6" ] && uci -q set "equipe_dashboard.mesh.saved_dhcpv6=$cur_dhcpv6"
    ...
    wifi_auto_enable_mesh_optimizations
    ( sleep 2; /etc/init.d/dnsmasq restart; /etc/init.d/network restart; wifi reload ) >/dev/null 2>&1 &
    printf '{"ok":true,"new_ip":"%s","ip_mode":"%s"}\n' "$sat_ip" "$ip_mode"
    ```
  - **Depois:**
    ```sh
    valid_ipv4 "$master_ip" || { echo 'IP do Mestre invalido' >&2; exit 2; }
    case "$ip_mode" in static|dhcp) ;; *) echo 'Modo IP invalido' >&2; exit 2 ;; esac
    if [ "$ip_mode" = "static" ]; then
    	valid_ipv4 "$sat_ip" || { echo 'IP do Satelite invalido' >&2; exit 2; }
    	valid_ipv4 "${sat_netmask:-255.255.255.0}" || { echo 'Mascara invalida' >&2; exit 2; }
    fi
    [ -z "$ssid_2g" ] || valid_ssid "$ssid_2g" || { echo 'SSID 2.4G invalido' >&2; exit 2; }
    [ -z "$ssid_5g" ] || valid_ssid "$ssid_5g" || { echo 'SSID 5G invalido' >&2; exit 2; }
    [ -z "$key_2g" ] || valid_wifi_password "$key_2g" || { echo 'Chave 2.4G invalida' >&2; exit 2; }
    [ -z "$key_5g" ] || valid_wifi_password "$key_5g" || { echo 'Chave 5G invalida' >&2; exit 2; }
    printf '%s' "$mobility_domain" | grep -Eq '^[0-9a-fA-F]{4}$' || mobility_domain="a1b2"
    ...
    [ -z "$(uci -q get equipe_dashboard.mesh.saved_dhcp_ignore)" ] && uci -q set "equipe_dashboard.mesh.saved_dhcp_ignore=${cur_dhcp_ignore:-__unset__}"
    [ -z "$(uci -q get equipe_dashboard.mesh.saved_dhcp_ra)" ] && uci -q set "equipe_dashboard.mesh.saved_dhcp_ra=${cur_dhcp_ra:-__unset__}"
    [ -z "$(uci -q get equipe_dashboard.mesh.saved_dhcpv6)" ] && uci -q set "equipe_dashboard.mesh.saved_dhcpv6=${cur_dhcpv6:-__unset__}"
    ...
    ( sleep 2; /etc/init.d/dnsmasq restart; /etc/init.d/network restart; ark_invalidate_caches ) </dev/null >/dev/null 2>&1 &
    printf '{"ok":true,"new_ip":"%s","ip_mode":"%s"}\n' "$(json_escape "$sat_ip")" "$(json_escape "$ip_mode")"
    ```
  - **Impacto:** Elimina risco de lockout por entrada inválida, corrige corrupção de snapshot DHCP em reaplicação, fecha injeção JSON e elimina corrida de 5 `wifi reload` simultâneos.

---

#### handle_wifi › `wifi-mesh-satellite-revert` (`wifi.sh:L2309-L2398`) — Nota: D
- **O que faz e papel arquitetural:** Reverte um Roteador Secundário de volta ao modo Roteador Principal (`master`), restaurando DHCP/RA/DHCPv6 e LAN do snapshot `equipe_dashboard.mesh.*`, removendo a porta WAN da `br-lan`, limpando interfaces mesh e reiniciando `dnsmasq`, `network` e `wifi`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mesh-satellite-revert`. Depende de `wifi_cleanup_mesh_interfaces`. Executado sob `ark_mutation.lock`. Saída: `ok`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3341` (`['wifi-mesh-satellite-revert']`). **Nota na UI:** `src/modules/wifi.js:L3343` exibe `"Reconectando em 192.168.1.1…"` hardcoded mesmo quando o IP restaurado/padrão é `192.168.73.1` ou o IP do snapshot.
- **Auditoria de engenharia:**
  - *Bugs comprovados na restauração (`L4-P0-45`):*
    1. **Parser `awk` quebrado para `/rom/etc/config/network` (L2349):**
       `awk -F= '/\.lan\.ipaddr=/ {gsub(/[\047"]/, "", $2); print $2; exit}' /rom/etc/config/network`
       Um arquivo UCI `/rom/etc/config/network` utiliza blocos `config interface 'lan'` + `option ipaddr '192.168.1.1'`, **nunca** a sintaxe pontilhada `network.lan.ipaddr=` do comando `uci show`! Assim, o `awk` retorna sempre vazio (com exit 0, logo `|| echo '192.168.73.1'` nem executa!), gravando **`network.lan.ipaddr=` (VAZIO!)** na L2357 quando `/rom/etc/config/network` existe e não contém `192.168.73.1` — **derrubando o IP da LAN em clean slate!**
    2. **`ipaddr`/`netmask` gravados em modo `dhcp` (L2356-L2358):** Se `target_proto=dhcp`, L2357-2358 continuam gravando `network.lan.ipaddr` e `network.lan.netmask`.
    3. **Corrupção de lista multi-DNS (L2365):** `saved_dns` retornado por `uci -q get network.lan.dns` contém valores separados por espaço (ex.: `1.1.1.1 8.8.8.8`). L2365 faz `uci -q set "network.lan.dns=$saved_dns"`, transformando a `list dns` em uma única `option dns '1.1.1.1 8.8.8.8'` inválida para `netifd`/`dnsmasq`!
  - *Restauração incompleta (`L4-P1-48`):* Não restaura `system.@system[0].hostname` (permanece `ARK-Secundario-XXXX`), não restaura `network.wan6.disabled`, só remove `wan_dev` de seções `=device` (DSA), e não restaura `wireless` nem `equipe_dashboard.wifi.txpower_mode`.
  - *Concorrência:* Subshell (L2390-2395) sem `</dev/null` (pode segurar descritor do caller `fs.exec`/rpcd!), sem `ark_invalidate_caches`, e chama `wifi reload` redundante logo após `/etc/init.d/network restart`.
  - *POSIX/ash:* Variáveis sem `local`; `network.$s.name` sem aspas (`SC2086`).
- **Confronto com upstream:** No OpenWrt `uci`, `uci -c /rom/etc/config -q get network.lan.ipaddr` é a forma nativa e confiável de ler opções do `/rom` (em vez de `awk` com regex incorreto). Para listas UCI como `network.lan.dns`, `netifd` espera múltiplas entradas via `uci add_list network.lan.dns="<ip>"`.
- **Sugestão (Nota < S):** Ler `/rom/etc/config` via `uci -c /rom/etc/config -q get network.lan.ipaddr`, só aplicar `ipaddr`/`netmask` quando `target_proto=static`, restaurar `saved_dns` com `uci delete` + loop `uci add_list`, redirecionar `</dev/null` no background e invalidar caches.
  - **Antes (`wifi.sh:L2346-L2368`):**
    ```sh
    if [ -f /rom/etc/config/network ] && grep -q '192.168.73.1' /rom/etc/config/network 2>/dev/null; then
    	target_ip='192.168.73.1'
    elif [ -f /rom/etc/config/network ]; then
    	target_ip="$(awk -F= '/\.lan\.ipaddr=/ {gsub(/[\047"]/, "", $2); print $2; exit}' /rom/etc/config/network 2>/dev/null || echo '192.168.73.1')"
    else
    	target_ip='192.168.73.1'
    fi
    ...
    uci -q set "network.lan.proto=$target_proto"
    uci -q set "network.lan.ipaddr=$target_ip"
    uci -q set "network.lan.netmask=$target_mask"
    ...
    if [ -n "$saved_dns" ]; then
    	uci -q set "network.lan.dns=$saved_dns"
    ```
  - **Depois:**
    ```sh
    if [ -f /rom/etc/config/network ]; then
    	target_ip="$(uci -c /rom/etc/config -q get network.lan.ipaddr 2>/dev/null || true)"
    fi
    [ -n "$target_ip" ] || target_ip='192.168.73.1'
    ...
    uci -q set "network.lan.proto=$target_proto"
    if [ "$target_proto" = "static" ]; then
    	uci -q set "network.lan.ipaddr=$target_ip"
    	uci -q set "network.lan.netmask=$target_mask"
    else
    	uci -q delete network.lan.ipaddr
    	uci -q delete network.lan.netmask
    fi
    ...
    uci -q delete network.lan.dns
    if [ -n "$saved_dns" ]; then
    	for d in $saved_dns; do
    		valid_ip "$d" && uci -q add_list "network.lan.dns=$d"
    	done
    fi
    ```
  - **Impacto:** Corrige bug P0 que podia gravar `network.lan.ipaddr=''` (lockout) em clean slate e corrige restauração de `proto=dhcp` e listas multi-DNS.

---

#### handle_wifi › `wifi-wifi6-status` (`wifi.sh:L2399-L2465`) — Nota: C
- **O que faz e papel arquitetural:** Detecta suporte a Wi-Fi 6 (HE) / Wi-Fi 7 (EHT) / 6 GHz via `iw list` (cacheado em `ark-iw-info.cache`) e inspeciona UCI, `/var/run/hostapd-phy*.conf` e `/sys/kernel/debug/ieee80211/phy*` (`airtime_flags`, `aql_enable`) para reportar em JSON o estado de `bss_color`, `spatial_reuse`, `su_beamformer`, `airtime_fairness`, `twt` e `pmf`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-wifi6-status`. Read-only (isento de `ark_mutation.lock` por `*-status` em `common.sh:L3465`, embora crie `${ARK_ROOT:-}/tmp/ark-iw-info.cache` se ausente). Saída JSON com 10 campos booleanos.
- **Chamadores reais e ordem:** Nenhum chamador em `src/` ou `root/` (código órfão/CLI-only; testado em `tests/test_wifi_hostapd_safety.py:L475` e listado em `tests/feature_contracts.yaml:L1897`).
- **Auditoria de engenharia:**
  - *POSIX/ash:* 15 variáveis sem `local`; vários `SC2086` (`wireless.$r.*`, `wireless.$iface.*`). L2400 usa `${ARK_ROOT:-}`, mas L2435-2448 leem `/var/run/hostapd-phy*.conf` e `/sys/kernel/debug/ieee80211/phy*` sem `${ARK_ROOT:-}`.
  - *Bugs funcionais:*
    1. **Falso negativo de PMF em WPA3/OWE (`L4-P0-50`):** L2452 testa `[ "$(uci -q get wireless.$iface.ieee80211w)" = "1" ]`, ignorando **`ieee80211w=2`** (PMF obrigatório)! Em qualquer roteador puramente WPA3-SAE/OWE — inclusive após rodar o próprio `wifi-wifi6-toggle 1` (L2521) — reporta `"pmf":false`!
    2. **Precedência incorreta de `he_bss_color_enabled=0` (L2422):** Sem `hostapd-phy*.conf`, testa `he_bss_color_enabled=1 || -n he_bss_color`, reportando `bss_col=1` mesmo quando `he_bss_color_enabled=0`.
    3. **Falso positivo de `enabled` (L2412-2419):** Mesmo com `equipe_dashboard.wifi.wifi6_accel=0`, se qualquer rádio tiver `he_bss_color_enabled=1` ou `he_su_beamformer=1` (que são os **padrões nativos** do OpenWrt 24.10/25.12!), reporta `"enabled":true`.
    4. **Leitura de `he_spr_sr_control` (CORRETO — zero falso positivo):** L2431 e L2439 verificam `[ $((spr_raw & 3)) -ne 3 ]`, coerente com `hostapd.conf:L946-952` (bits B0=PSR Disallowed, B1=Non-SRG OBSS PD SR Disallowed → valor `3` desabilita Spatial Reuse).
    5. **Leitura de `airtime_flags` e `aql_enable` (CORRETO — zero falso positivo):** No kernel Linux v6.12 (`net/mac80211/debugfs.c:L152-171,315-325`), `aql_enable` retorna `"1\n"`/`"0\n"` e `airtime_flags` retorna `"AIRTIME_TX\t(1)\nAIRTIME_RX\t(2)\n"` (não-vazio quando ativo, vazio `""` quando `0`), logo o teste em L2447 funciona corretamente.
- **Confronto com upstream:**
  - `openwrt-25.12/.../wireless.wifi-iface.json:L449-453`: `ieee80211w` tem enum `[0, 1, 2]` (`1=optional`, `2=required`) e `ap.uc:L93` define `2` por padrão para SAE/OWE.
  - `openwrt-24.10/.../mac80211.sh:L453-457` e `openwrt-25.12/.../wireless.wifi-device.json:L184-206,332-350`: `he_bss_color_enabled=true`, `he_su_beamformer=true`, `he_su_beamformee=true` já vêm ativos por padrão no OpenWrt.
  - `he_twt_responder` e `twt_responder` (L2425, L2442) **não existem** nos schemas do OpenWrt 24.10/25.12 (`wireless.wifi-device.json` só possui `he_twt_required`).
- **Sugestão (Nota < S):** Corrigir checagem de PMF para aceitar `1` ou `2`, respeitar `he_bss_color_enabled=0` na L2422 e declarar variáveis `local`.
  - **Antes (`wifi.sh:L2451-L2453`):**
    ```sh
    for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
    	[ "$(uci -q get wireless.$iface.ieee80211w)" = "1" ] && pmf_val=1
    done
    ```
  - **Depois:**
    ```sh
    for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
    	pmf_raw="$(uci -q get "wireless.$iface.ieee80211w" || echo 0)"
    	[ "$pmf_raw" = "1" ] || [ "$pmf_raw" = "2" ] && pmf_val=1
    done
    ```
  - **Impacto:** Elimina falso negativo de PMF em redes WPA3-SAE e OWE puras.

---

#### handle_wifi › `wifi-wifi6-toggle` (`wifi.sh:L2466-L2576`) — Nota: D
- **O que faz e papel arquitetural:** Habilita ou desabilita o conjunto de otimizações "Aceleração Wi-Fi 6/7" nos rádios (`he_*`, `eht_*`, `vendor_vht`, `txpower` 2.4 GHz), interfaces AP (`ieee80211w`, `disassoc_low_ack`, `wpa_group_rekey`, `iw_qos_map_set`, `auth_cache`) e debugfs `mac80211` (`aql_enable`, `airtime_flags`), seguido de `wifi reload` + `/etc/init.d/ark-hardware-tune reload`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-wifi6-toggle <1|on|enable|0|off|disable>` (padrão `1`). Depende de `iw`, `wifi_radio_2g`, `wifi_radio_5g`, `/etc/init.d/ark-hardware-tune`, `ark_invalidate_caches`. Executado sob `ark_mutation.lock`. Saída: `enabled` ou `disabled`; exit `2` se sem suporte HE/EHT.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2081` e `wifi.sh:L115` (`wifi_auto_enable_mesh_optimizations`). **Desalinhamento UI vs código:** `src/modules/wifi.js:L2088` afirma ao usuário `"Ativo • BSS Coloring, TWT, OFDMA, Beamforming e Puncturing operando nos rádios."`, mas o código configura `he_spr_sr_control=3` (Spatial Reuse OFF), `he_twt_required=0`/`he_twt_responder=0` (TWT OFF), `he_mu_beamformer=0`/`mu_beamformer=0` (MU-BF OFF) e `eht_puncturing=1` (chave inexistente no OpenWrt!).
- **Auditoria de engenharia:**
  - *POSIX/ash:* Variáveis sem `local`; `iw_cache="/tmp/ark-iw-info.cache"` ignora `${ARK_ROOT:-}` (ao contrário de `wifi-wifi6-status:L2400`); múltiplos `SC2086`. L2533/L2567 gravam `equipe_dashboard.wifi.wifi6_accel` sem garantir `equipe_dashboard.wifi=settings`.
  - *Segurança (`L4-P0-48`):* L2525 grava `wpa_group_rekey=0` em todos os APs (desabilitando rotação GTK permanentemente, inclusive na rede Guest) sem salvar nem reverter no disable!
  - *Preservação de estado (`L4-P1-45`):* **Zero `saved_*`!** Altera `radio2.txpower=16` (L2485), `vendor_vht=1` (L2481), `disassoc_low_ack=0`, `wpa_group_rekey=0`, `skip_inactivity_poll=0`, `max_inactivity=600`, `iw_qos_map_set`, `auth_cache=1`, `he_mu_beamformer=0`, `mu_beamformer=0`, e no disable (L2543-L2575) **nunca restaura nenhum deles**; pior, no disable (L2545, L2554-2555) força `he_bss_color_enabled=0`, `he_su_beamformer=0`, `he_su_beamformee=0`, **degradando o Wi-Fi abaixo dos padrões de fábrica do OpenWrt**!
  - *Auto-contradição no disable (`L4-P1-45`):* L2571 grava `echo 0 > "$phy/airtime_flags"` (desligando Airtime Fairness abaixo do default do kernel `AIRTIME_USE_TX|AIRTIME_USE_RX = 3`), e **4 segundos depois** L2573 executa `/etc/init.d/ark-hardware-tune reload`, que chama `ark_hw_apply_wifi_aql` (`root/usr/lib/ark/hw-tune.sh:L2050-2051`) e **sobrescreve `airtime_flags` imediatamente de volta para `3` e `aql_enable` para `1`**!
  - *Auto-contradição de chaves "legadas":* L2490 comenta `# Remove chaves legadas nao reconhecidas pelo hostapd.uc / mac80211.sh`, L2497 deleta `eht_puncturing` e L2499 deleta `airtime_fairness` — mas **15 linhas abaixo** L2512 seta `eht_puncturing=1` e no `else` L2553 seta `airtime_fairness=0`!
- **Confronto com upstream:**
  - **Chaves UCI inexistentes no OpenWrt 24.10 (`mac80211.sh`) e 25.12 (`hostapd.uc`, `wireless.wifi-device.json`):** `vendor_vht` (L2481), `he_twt_responder` (L2506), `eht_puncturing` (L2512) e `airtime_fairness` (L2553) **não existem** no schema nem no parser UCI do OpenWrt (`wireless.wifi-device.json` só define `he_twt_required` e `airtime_mode`; `eht_puncturing` não existe em `hostapd.uc` nem em `mac80211.sh`).
  - **Defaults do OpenWrt 24.10 (`mac80211.sh:L328,449-457`) e 25.12 (`wireless.wifi-device.json:L184-206,327-350,538-542`):** `he_bss_color_enabled=1`, `he_bss_color=128` (cor aleatória no OpenWrt — válido!), `he_spr_sr_control=3` (bits B0+B1 = Spatial Reuse **desabilitado**, `hostapd.conf:L946-952`), `he_spr_psr_enabled=0`, `he_twt_required=0`, `he_su_beamformer=1`, `he_su_beamformee=1`, `he_mu_beamformer=1`, `mu_beamformer=1`. Portanto, "ativar Aceleração Wi-Fi 6/7" na prática **mantém quase todos os defaults do OpenWrt enquanto desliga `he_mu_beamformer` e `mu_beamformer`**!
  - **`iw_qos_map_set` (L2528):** Válido em `openwrt-24.10/hostapd.sh:L1149-1154` (não exige `iw_enabled=1`) e alias de `qos_map_set` em `openwrt-25.12/wireless.wifi-iface.json:L536-539` e `ap.uc:L61`. O default do OpenWrt é `0,0,2,16,1,1,255,255,18,22,24,38,40,40,44,46,48,56`; o ARK rebaixa CS1 (`8,1` → AC_BK) e CS6/CS7 (`48,0`, `56,0` → AC_BE, removendo UP 7 `48,56` → `255,255`) para evitar starvation de airtime em AC_VO — tecnicamente válido pela sintaxe de `hostapd.conf:L3373-3382`, porém deveria ser salvo/restaurado no toggle.
  - **Kernel Linux v6.12 (`net/mac80211/main.c:L966`):** `local->airtime_flags = AIRTIME_USE_TX | AIRTIME_USE_RX` (`3`) já é o padrão do kernel — escrever `0` no disable degrada o escalonador `mac80211`.
- **Sugestão (Nota < S):** Remover todas as chaves UCI inexistentes (`vendor_vht`, `he_twt_responder`, `eht_puncturing`, `airtime_fairness`), parar de gravar `wpa_group_rekey=0`, parar de desligar `he_mu_beamformer`/`mu_beamformer` e `airtime_flags=0`, implementar `saved_*` antes de alterar `txpower`/`iw_qos_map_set`/opções `he_*`, e no disable restaurar o snapshot (ou deletar para retornar aos defaults do OpenWrt em vez de forçar `0`).
  - **Antes (`wifi.sh:L2501-L2513` e `L2543-L2573`):**
    ```sh
    uci -q set "wireless.$r.he_bss_color_enabled=1"
    uci -q set "wireless.$r.he_bss_color=128"
    uci -q set "wireless.$r.he_spr_sr_control=3"
    uci -q set "wireless.$r.he_spr_psr_enabled=0"
    uci -q set "wireless.$r.he_twt_required=0"
    uci -q set "wireless.$r.he_twt_responder=0"
    uci -q set "wireless.$r.he_su_beamformer=1"
    uci -q set "wireless.$r.he_su_beamformee=1"
    uci -q set "wireless.$r.he_mu_beamformer=0"
    uci -q set "wireless.$r.mu_beamformer=0"
    if [ "$sup_be" = 1 ]; then uci -q set "wireless.$r.eht_puncturing=1"; fi
    ...
    # disable:
    uci -q set "wireless.$r.he_bss_color_enabled=0"
    uci -q set "wireless.$r.airtime_fairness=0"
    uci -q set "wireless.$r.he_su_beamformer=0"
    uci -q set "wireless.$r.he_su_beamformee=0"
    ...
    [ -w "$phy/airtime_flags" ] && echo 0 > "$phy/airtime_flags" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    # Usar apenas chaves oficiais do schema OpenWrt 24.10/25.12:
    uci -q set "wireless.$r.he_bss_color_enabled=1"
    uci -q set "wireless.$r.he_bss_color=128"
    uci -q set "wireless.$r.he_su_beamformer=1"
    uci -q set "wireless.$r.he_su_beamformee=1"
    uci -q set "wireless.$r.he_mu_beamformer=1"
    uci -q set "wireless.$r.mu_beamformer=1"
    ...
    # disable: deletar overrides para retornar aos defaults OpenWrt (ou restaurar saved_*)
    uci -q delete "wireless.$r.he_bss_color_enabled" 2>/dev/null || true
    uci -q delete "wireless.$r.he_bss_color" 2>/dev/null || true
    uci -q delete "wireless.$r.he_su_beamformer" 2>/dev/null || true
    uci -q delete "wireless.$r.he_su_beamformee" 2>/dev/null || true
    uci -q delete "wireless.$r.he_mu_beamformer" 2>/dev/null || true
    uci -q delete "wireless.$r.mu_beamformer" 2>/dev/null || true
    # Nao zerar airtime_flags abaixo do padrao do kernel mac80211
    ```
  - **Impacto:** Elimina opções UCI mortas, remove degradação no disable, corrige contradição com `ark-hardware-tune` e fecha exposição de GTK (`wpa_group_rekey=0`).

---

#### handle_wifi › `country` (`wifi.sh:L2577-L2587`) — Nota: B
- **O que faz e papel arquitetural:** Valida o código ISO-3166 alpha-2 (ou `00`) informado em `$2`, aplica `country` e redefine `channel=auto` em todos os rádios conhecidos, recarregando o Wi-Fi em segundo plano.
- **Contrato / forma correta de chamar:** `handle_wifi country <CC|00>`. Depende de `wifi_known_radios`, `ark_invalidate_caches`. Executado sob `ark_mutation.lock`. Saída: `ok`; exit `2` se código inválido.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1939` (`['country', code]`). Ordem e tipo corretos (e o modal em `wifi.js:L1934` avisa explicitamente que as bandas voltarão para `auto`).
- **Auditoria de engenharia:**
  - *Segurança (POSITIVO):* Validação estrita `^([A-Z]{2}|00)$` na L2579 impede qualquer injeção UCI/shell.
  - *POSIX/ash:* Variáveis `country` e `radio` sem `local` (`L4-P2-40`).
  - *Impacto operacional (`L4-P1-49`):* **(1)** Forçar `channel=auto` em todos os rádios (L2582) **quebra imediatamente qualquer backhaul 802.11s Mesh ativo** (que exige canal fixo idêntico entre Mestre e Satélites) e descarta canais manuais sem salvar `saved_*`. **(2)** Não valida se `$country` existe no `wireless-regdb` do kernel (códigos inexistentes como `ZZ` caem silenciosamente para domínio mundial `00` restritivo no `cfg80211`). **(3)** `(sleep 2; wifi reload; ...)` roda fora de `ark_mutation.lock` e força reinício completo da PHY + CAC DFS.
- **Confronto com upstream:** No OpenWrt 24.10/25.12 (`hostapd.uc:L84`, `wireless.wifi-device.json`), `country` é mapeado para `country_code` no `hostapd` e aplicado via `iw reg set`; canais fora do novo domínio regulatório podem impedir o rádio de subir se mantidos fixos, justificando resetar apenas canais que não sejam válidos no novo domínio (ou preservar canal fixo se continuar válido no `iwinfo freqlist` / se houver mesh ativo).
- **Sugestão (Nota < S):** Validar o código contra `iwinfo <dev> countrylist` quando disponível, e preservar o canal fixo quando houver interface `mode=mesh` ativa (ou avisar) e declarar `local country radio`.
  - **Antes (`wifi.sh:L2578-L2584`):**
    ```sh
    country="$(printf '%s' "$2" | tr 'a-z' 'A-Z')"
    printf '%s' "$country" | grep -Eq '^([A-Z]{2}|00)$' || { echo 'Codigo de pais invalido' >&2; exit 2; }
    for radio in $(wifi_known_radios); do
    	uci set "wireless.$radio.country=$country"
    	uci set "wireless.$radio.channel=auto"
    done
    ```
  - **Depois:**
    ```sh
    local country radio
    country="$(printf '%s' "$2" | tr 'a-z' 'A-Z')"
    printf '%s' "$country" | grep -Eq '^([A-Z]{2}|00)$' || { echo 'Codigo de pais invalido' >&2; exit 2; }
    for radio in $(wifi_known_radios); do
    	uci -q set "wireless.$radio.country=$country"
    	# Somente resetar para auto se nao houver mesh 802.11s dependente de canal fixo neste radio
    	if ! uci -q show wireless | grep -q "\.device='$radio'" || \
    	   ! uci -q show wireless | grep -q "\.mode='mesh'"; then
    		uci -q set "wireless.$radio.channel=auto"
    	fi
    done
    ```
  - **Impacto:** Preserva links 802.11s em trocas de país e evita vazamento de escopo de variáveis.

---

#### handle_wifi › `wifi-enhancer-status` (`wifi.sh:L2588-L2590`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper fino que delega à função `wifi_enhancer_status` (`wifi.sh:L207-L293`, auditada na Parte 1) para retornar em JSON elegibilidade e progresso do upgrade de `wpad-basic` → `wpad-mbedtls`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-enhancer-status`. Read-only (isento de `ark_mutation.lock` por `*-status` em `common.sh:L3465`). Saída: JSON emitido por `wifi_enhancer_status`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2358`, `L2409`, `L2507` (`['wifi-enhancer-status']`). Ordem e uso corretos.
- **Auditoria de engenharia:** Ramo dispatcher de 1 linha, sem efeitos colaterais próprios, corretamente classificado como read-only. Qualquer fragilidade interna reside em `wifi_enhancer_status` (L207-L293, escopo da Parte 1).
- **Confronto com upstream:** Não invoca comandos upstream diretamente no ramo; delegação limpa.
- **Sugestão (Nota < S):** Nenhuma alteração estrutural necessária no ramo; apenas garantir que `wifi_enhancer_status` respeite `${ARK_ROOT:-}` (escopo da Parte 1) e repassar código de saída (`wifi_enhancer_status || return $?`).

---

#### handle_wifi › `wifi-enhancer-upgrade` (`wifi.sh:L2591-L2594`) — Nota: C
- **O que faz e papel arquitetural:** Dispara `wifi_enhancer_run_upgrade` (`wifi.sh:L357-L484`) em subshell de segundo plano para substituir `wpad-basic` por `wpad-mbedtls` (ou calibrar QSDK) e responde imediatamente `started`.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-enhancer-upgrade`. Executado sob `ark_mutation.lock` no processo pai, **que termina imediatamente** e libera o lock enquanto a subshell continua rodando. Saída: `started`, exit `0`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2505` (`['wifi-enhancer-upgrade']`), seguido de polling em `wifi-enhancer-status`.
- **Auditoria de engenharia:**
  - *Concorrência e Lock (`L4-P1-44`):* **(1)** Ao executar `(wifi_enhancer_run_upgrade) >/dev/null 2>&1 &`, o processo pai (`equipe-dashboard-control`) sai milissegundos depois e executa `ark_release_mutation_lock` (`equipe-dashboard-control:L345`), deixando toda a operação crítica (`sed /etc/apk/world`, `apk add wpad-mbedtls` / `opkg install`, `/etc/init.d/wpad restart`, `handle_wifi wifi-roaming-toggle 1`, `wifi reload`) rodando **sem `ark_mutation.lock`** (podendo colidir com qualquer outra alteração UCI/pacotes disparada pela UI!). Pior: o `trap` interno em `wifi_enhancer_run_upgrade:L368` tenta chamar `ark_release_mutation_lock` herdando `_ark_has_mut_lock=1` no filho — felizmente `ark_release_mutation_lock` checa `[ "$owner_pid" = "$$" ]`, mas a ausência de exclusão mútua real permanece. **(2)** Falta `</dev/null` no background subshell, podendo manter stdin aberto sob `rpcd`.
  - *Retorno falso-positivo (`L4-P2-45`):* Se `/tmp/ark_wifi_enhancer.lock` já estiver ativo (upgrade em andamento), `wifi_enhancer_run_upgrade` retorna `1` em background mas L2593 já imprimiu `started` com exit `0`!
- **Confronto com upstream:** No OpenWrt (`apk-tools` / `opkg`), execuções concorrentes de gerenciador de pacotes e mutações UCI sem serialização levam a falha de lock do banco de pacotes (`/var/lock/opkg.lock` / `/lib/apk/db/lock`) ou estado inconsistente em `/etc/config/wireless`.
- **Sugestão (Nota < S):** Verificar `/tmp/ark_wifi_enhancer.lock` sincronamente antes de dar fork (retornando `already_running` se ocupado), adicionar `</dev/null`, e usar `serialized-job.sh` ou adquirir lock dedicado/coordenado com `ark_mutation.lock`.
  - **Antes (`wifi.sh:L2591-L2594`):**
    ```sh
    wifi-enhancer-upgrade)
    	(wifi_enhancer_run_upgrade) >/dev/null 2>&1 &
    	echo 'started'
    	;;
    ```
  - **Depois:**
    ```sh
    wifi-enhancer-upgrade)
    	if [ -f /tmp/ark_wifi_enhancer.lock ]; then
    		_ep="$(cat /tmp/ark_wifi_enhancer.lock 2>/dev/null || true)"
    		case "$_ep" in ''|*[!0-9]*) _ep='' ;; esac
    		if [ -n "$_ep" ] && kill -0 "$_ep" 2>/dev/null; then
    			echo 'already_running'
    			return 0
    		fi
    	fi
    	( _ark_has_mut_lock=0; wifi_enhancer_run_upgrade ) </dev/null >/dev/null 2>&1 &
    	echo 'started'
    	;;
    ```
  - **Impacto:** Evita resposta falsa `started` em cliques duplos, evita prender descritores de `rpcd` e limpa herança indevida de `_ark_has_mut_lock`.

---

#### handle_wifi › `wifi-mlo-status` (`wifi.sh:L2595-L2597`) — Nota: C
- **O que faz e papel arquitetural:** Wrapper fino que delega a `wifi_mlo_status` (`wifi.sh:L486-L513`) para reportar em JSON suporte e estado de Wi-Fi 7 Multi-Link Operation (MLO).
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mlo-status`. Read-only (isento de `ark_mutation.lock` por `*-status` em `common.sh:L3465`). Saída JSON: `{"supported":bool,"enabled":bool,"ssid":"...","mode":"...","encryption":"..."}`.
- **Chamadores reais e ordem:** Nenhum chamador em `src/` ou `root/` (testado em `tests/test_amneziawg_and_mlo.py:L84`).
- **Auditoria de engenharia:** O ramo dispatcher em si é limpo, mas herda diretamente o defeito de contrato de `wifi_mlo_status` (`L486-L513`): verifica apenas seções `=wifi-mld` (L497) para determinar `enabled`, ignorando `option mlo '1'` em `wifi-iface` (o schema real do OpenWrt 25.12, `L4-P0-49`)! Também usa `/tmp/ark-iw-info.cache` sem `${ARK_ROOT:-}`.
- **Confronto com upstream:** Em `openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json:L711-714` e `.../ucode/wifi/ap.uc:L615-619`, o OpenWrt 25.12 **não possui** seção `wifi-mld` (nem `wireless.wifi-mld.json`); o MLO nativo é ativado por `option mlo '1'` em `wifi-iface`, que gera `mld_ap=1` e `mld_link_id` no `hostapd`. Assim, `wifi-mlo-status` reporta `"enabled":false` mesmo quando MLO oficial do OpenWrt 25.12 está ativo!
- **Sugestão (Nota < S):** Atualizar `wifi_mlo_status` (coordenado com a Parte 1) para detectar tanto `option mlo '1'` em `wifi-iface` (OpenWrt 25.12 mainline) quanto `=wifi-mld` (Qualcomm QSDK).
  - **Antes (`wifi.sh:L497-L505` chamado por `L2596`):**
    ```sh
    for s in $(uci -q show wireless | grep -E "=wifi-mld$" | cut -d. -f2 | cut -d= -f1); do
    	if [ "$(uci -q get "wireless.$s.disabled")" != "1" ]; then en_mlo=1; ...; break; fi
    done
    ```
  - **Depois:**
    ```sh
    for s in $(uci -q show wireless | grep -E "=wifi-mld$" | cut -d. -f2 | cut -d= -f1); do
    	if [ "$(uci -q get "wireless.$s.disabled")" != "1" ]; then en_mlo=1; ...; break; fi
    done
    if [ "$en_mlo" = "0" ]; then
    	for s in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
    		if [ "$(uci -q get "wireless.$s.mlo")" = "1" ] && [ "$(uci -q get "wireless.$s.disabled")" != "1" ]; then
    			en_mlo=1; mlo_ssid="$(uci -q get "wireless.$s.ssid" || true)"; break
    		fi
    	done
    fi
    ```
  - **Impacto:** Compatibilidade real com OpenWrt 25.12 Wi-Fi 7 (`mt7996e`/mac80211) preservando QSDK.

---

#### handle_wifi › `wifi-mlo-toggle` (`wifi.sh:L2598-L2600`) — Nota: D
- **O que faz e papel arquitetural:** Wrapper fino que delega a `wifi_mlo_toggle "$2"` (`wifi.sh:L515-L586`) para habilitar/desabilitar MLO Wi-Fi 7 nos rádios EHT.
- **Contrato / forma correta de chamar:** `handle_wifi wifi-mlo-toggle <1|on|enable|0|off|disable>`. Executado sob `ark_mutation.lock`. Saída: `enabled` ou `disabled`; exit `2` se bloqueado em QSDK multi-VAP (`mlo_mbssid=0`).
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2105` (`['wifi-mlo-toggle', desired ? '1' : '0']`).
- **Auditoria de engenharia:**
  - *Validação / Preservação de estado:* Não valida `$2` (`L4-P2-45`); `wifi_mlo_toggle` (L563-564) sobrescreve `encryption='sae'` e `ieee80211w='2'` sem salvar `saved_*` (logo desligar MLO não restaura `sae-mixed`/`psk2`, podendo desconectar clientes Wi-Fi 5/6 que não suportam WPA3 puro!).
  - *Blindagem QSDK (POSITIVO):* A trava `mlo_mbssid=0` em `wifi_mlo_toggle:L523-540` e o guard `ark_qca_coldboot_busy` (L571, L581) protegem adequadamente o Acer Predator T7 / QCN9224 contra kernel panic.
- **Confronto com upstream:** (`L4-P0-49`)
  - Em `openwrt-25.12` (`package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json:L711-714` e `.../ucode/wifi/ap.uc:L615-619`), **não existem** seção `config wifi-mld`, opção `option mld 'mld0'` nem `option eht_t2lmnegosupport '1'` — essa sintaxe pertence exclusivamente ao **Qualcomm QSDK (`qcawificfg80211`)**!
  - No OpenWrt 25.12 oficial (ex.: MediaTek Filogic 880 / `mt7996e`), MLO é configurado por `option mlo '1'` diretamente nas seções `wifi-iface` que compartilham o mesmo `ssid`/`key`/`encryption='sae'`/`ieee80211w='2'` (`ap.uc:L615-619` emite `mld_ap=1` e `mld_link_id=<radio>`). Assim, chamar `wifi-mlo-toggle 1` em OpenWrt 25.12 mainline cria seções UCI ignoradas pelo `netifd`/`hostapd.uc`, converte as interfaces para WPA3 puro sem ativar MLO, e retorna `enabled` (falso positivo P0).
- **Sugestão (Nota < S):** Ramificar `wifi_mlo_toggle` por plataforma (`ark_has_qca_wifi` → `wifi-mld` QSDK; OpenWrt 25.12 mac80211 → `option mlo '1'` nas `wifi-iface` EHT), salvar `encryption`/`ieee80211w` em `saved_*` antes de promover para `sae`/`2`, e validar `$2` no ramo dispatcher.
  - **Antes (`wifi.sh:L2598-L2600` e `L541-L569`):**
    ```sh
    wifi-mlo-toggle)
    	wifi_mlo_toggle "$2"
    	;;
    # em wifi_mlo_toggle():
    uci -q set wireless.$mld_sec=wifi-mld
    uci -q set wireless.$mld_sec.eht_t2lmnegosupport='1'
    ...
    uci -q set wireless.$iface.mld="$mld_sec"
    ```
  - **Depois:**
    ```sh
    wifi-mlo-toggle)
    	case "${2:-1}" in
    		1|on|enable|0|off|disable) wifi_mlo_toggle "${2:-1}" ;;
    		*) echo 'Estado MLO invalido (use 1 ou 0)' >&2; exit 2 ;;
    	esac
    	;;
    # em wifi_mlo_toggle():
    if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
    	# Sintaxe QSDK (wifi-mld + option mld)
    	...
    else
    	# Sintaxe OpenWrt 25.12 mainline (wireless.wifi-iface.json: option mlo '1')
    	uci -q set "wireless.$iface.mlo=1"
    fi
    ```
  - **Impacto:** Faz o MLO Wi-Fi 7 funcionar de verdade em OpenWrt 25.12 mainline (`mt7996e`/mac80211) mantendo intacta a compatibilidade QSDK.

---

## Achados da parte 2

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L4-P0-40` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L1607-L1619` | `wifi-wps-pbc` chama `ubus call hostapd.<uci_sec>` (em vez de `hostapd.<netdev>`) e no loop `iw dev` usa apenas `hostapd_cli` (ausente sem `hostapd-utils`); falha silenciosamente em OpenWrt padrão e retorna `{"ok":true}` falso-positivo. | `openwrt-24.10/.../hostapd/src/src/ap/ubus.c:L1674`; `.../hostapd/files/wps-hotplug.sh:L48-51`; `hostapd-basic.config:L124` |
| `L4-P0-41` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L2046-L2051` | `wifi-mesh-satellite-pull-master` invoca `uclient-fetch -H "..."`, mas `uclient-fetch` não possui flag `-H` (exige `--header=...`), quebrando 100% da importação autenticada Satélite↔Mestre em OpenWrt padrão. | `openwrt/uclient` `uclient-fetch.c:L568,653,675,700` |
| `L4-P0-42` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L1471-L1492` | `wifi-maxpower-toggle` força `country=PA` (Panamá), que não possui entrada 6 GHz no `wireless-regdb`, derrubando integralmente o rádio 6 GHz (Wi-Fi 6E/7) e removendo DFS; além disso grava `previous_country` sem criar seção `equipe_dashboard.wifi=settings`. | `wireless-regdb` `db.txt` (`country PA` vs `country BR`) |
| `L4-P0-43` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L2074-L2308` | `wifi-mesh-satellite-apply` não valida nenhum dos 16 argumentos `$2..$17` (IP/máscara/DNS/SSID/chaves/canais/MDID), sofre globbing em `$sat_dns` (L2135) e emite JSON sem `json_escape` (L2307), com risco de lockout e injeção JSON. | `root/usr/lib/ark/validation.sh`; `root/usr/lib/ark/common.sh:L51` |
| `L4-P0-44` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L2110-L2112` | `wifi-mesh-satellite-apply` sobrescreve `saved_dhcp_ignore`, `saved_dhcp_ra` e `saved_dhcpv6` sem checar se já existem, corrompendo o snapshot em reaplicação e deixando DHCP/RA/DHCPv6 desligados após `revert`. | `10-spec-driven-governance.md` (Preservação de Estado); `wifi.sh:L2105-L2112` |
| `L4-P0-45` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L2348-L2365` | `wifi-mesh-satellite-revert` usa `awk '/\.lan\.ipaddr=/'` inválido no formato UCI de `/rom/etc/config/network` (gravando `ipaddr` vazio em clean slate), grava `ipaddr`/`netmask` com `proto=dhcp` e corrompe lista `network.lan.dns` via `uci set` em vez de `add_list`. | OpenWrt UCI / `netifd` (`network.lan.dns` list) |
| `L4-P0-46` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L1746-L1839` | `wifi-usteer-toggle` altera `/etc/config/wireless` sem `wifi reload` (hostapd nunca recebe 802.11k/v); no auto-install omite 802.11k/v e mantém `usteer_enabled=1` se o download falhar; no disable omite `user_disabled=1` (viola AL-ARK-021). | `AL-ARK-021`; `common.sh:L461,544-550`; `openwrt/usteer` |
| `L4-P0-47` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L1642-L1650` | `wifi-roaming-status` interpola `"$mesh_id"` no JSON sem `json_escape` (`valid_ssid` permite `"` e `\`), causando quebra/injeção de JSON. | RFC 8259 §7 (`https://www.rfc-editor.org/rfc/rfc8259.html`); `validation.sh:L126-130`; `common.sh:L51` |
| `L4-P0-48` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L1671,L1795,L2525` | `wifi-roaming-toggle`, `wifi-usteer-toggle` e `wifi-wifi6-toggle` forçam `wpa_group_rekey=0` em todos os APs (inclusive Guest) sem snapshot nem reversão, desabilitando completamente a rotação periódica de GTK. | `w1.fi` `hostapd/src/ap/wpa_auth.c:L633,897`; `hostapd.conf:L2034-2039`; `openwrt-24.10/hostapd.sh:L670`; `openwrt-25.12/ap.uc:L203` |
| `L4-P0-49` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L2595-L2600` (→ `L486-L586`) | `wifi-mlo-toggle` e `wifi-mlo-status` usam exclusivamente schema Qualcomm QSDK (`wifi-mld`, `option mld`, `eht_t2lmnegosupport`), incompatível com OpenWrt 25.12 mainline (`option mlo '1'` em `wifi-iface`), causando falso positivo e alteração destrutiva para `sae`/`ieee80211w=2` sem ativar MLO. | `openwrt-25.12/.../wireless.wifi-iface.json:L711-714`; `.../ucode/wifi/ap.uc:L615-619` |
| `L4-P0-50` | **P0** | `root/usr/lib/ark/modules/wifi.sh:L2451-L2453` | `wifi-wifi6-status` checa apenas `ieee80211w = 1`, ignorando `ieee80211w = 2` (PMF obrigatório) e reportando `"pmf":false` em redes WPA3-SAE e OWE puras. | `openwrt-25.12/.../wireless.wifi-iface.json:L449-453`; `.../ucode/wifi/ap.uc:L93` |
| `L4-P1-40` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1493-L1551` | `wifi-wed-toggle` inclui `mt7921e` (driver sem parâmetro `wed_enable`, gerando `pr_warn` no kernel e `enabled_reboot_required` eterno via `lsmod`), retorna `enabled` quando `found_mod=0`, sobrescreve `/etc/modules.d/$mod` sem snapshot e `render.js:L1547-1560` ignora `*_reboot_required`. | `openwrt/mt76` `mt7915/mmio.c:L16-18`, `mt7996/mmio.c:L17-18`, `mt7921/`; Linux `v6.12` `kernel/module/main.c:L2798-2815`; `ubox/kmodloader.c` |
| `L4-P1-41` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1651-L1739,L1791-L1827,L2170-L2226` | Grava chaves UCI inexistentes no OpenWrt 24.10/25.12 (`ieee80211v`, `rrm`), aplica `ft_psk_generate_local=1` a redes EAP/open (`*)`), usa `radio1`/`radio2` fixos podendo habilitar 11r em 2.4 GHz, fixa `mobility_domain=a1b2` e não salva/restaura estado prévio no disable. | `openwrt-24.10/hostapd.sh:L326-339,904-985`; `openwrt-25.12/ap.uc:L61,252-258,383-415`; `hostapd.conf:L2692` |
| `L4-P1-42` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1781,L1821,L1932,L2297` (→ `common.sh:L3684-L3710`) | `ark_usteer_apply_defaults` força `local_mode='1'` mesmo quando chamado por `wifi-mesh-set`/`wifi-mesh-satellite-apply` (bloqueando comunicação inter-AP do `usteer`), grava opção inexistente `max_retries='3'` (correto: `max_retry_band`), e L1812-1818 apagam 802.11k/v de APs não-LAN sem snapshot. | `openwrt/usteer` `remote.c:L318`, `ubus.c:L157`, `files/etc/init.d/usteer` |
| `L4-P1-43` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1909-L1940,L2264-L2280` | 802.11s criptografado (`encryption='sae'`) configurado sem checar `CONFIG_MESH=y` (`wpad-basic` falha silenciosamente), sem exigir canal fixo (`channel != auto`), e `wifi-mesh-set` troca silenciosamente a chave default da UI (`wifi.js:L2226`) por chave aleatória sem retorná-la. | `openwrt-24.10` & `25.12` `package/network/services/hostapd/Makefile:L106-151`; `mac80211.sh:L853-880` |
| `L4-P1-44` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1480,L1594,L1719,L1869,L1933,L2297-L2305,L2390-L2395,L2540,L2573,L2585,L2592` | Subshells `(sleep 1; wifi reload) &` e `(wifi_enhancer_run_upgrade) &` rodam após liberação de `ark_mutation.lock`; `wifi-mesh-satellite-apply` dispara até 4 `wifi reload` (via `wifi_auto_enable_mesh_optimizations`) + `network restart` + `wifi reload` concorrentes, causando corridas no `netifd` e reinícios múltiplos de CAC DFS. | `openwrt-24.10` & `25.12` `wifi-scripts/files/sbin/wifi`; `hostapd/files/hostapd.uc:L424-432`; `equipe-dashboard-control:L270-278,345` |
| `L4-P1-45` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L2466-L2576` | `wifi-wifi6-toggle` usa chaves UCI inexistentes (`vendor_vht`, `he_twt_responder`, `eht_puncturing`, `airtime_fairness`), desabilita defaults do OpenWrt (`he_mu_beamformer=0`, `mu_beamformer=0`, `he_spr_sr_control=3`), degrada HE no disable, escreve `airtime_flags=0` desfeito 4 s depois por `ark-hardware-tune reload` (`hw-tune.sh:L2050-2051`) e não usa `saved_*`. | `openwrt-24.10/mac80211.sh:L328,449-486`; `openwrt-25.12/hostapd.uc:L417-469` & `wireless.wifi-device.json`; Linux `v6.12` `net/mac80211/main.c:L966` |
| `L4-P1-46` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1575-L1606` | `wifi-wps-toggle` habilita WPS também na rede Guest, em 5/6 GHz quando `radio2` é vazio, não exclui `owe`/`sae+*`/`wpa*`, não checa `CONFIG_WPS=y` (`wpad-basic`) e não salva estado prévio. | `openwrt-24.10/hostapd-basic.config:L124`; `hostapd.sh:L701-745`; `w1.fi` `wps_hostapd.c:L1200-1208` |
| `L4-P1-47` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L2033-L2073` | `wifi-mesh-satellite-pull-master` trafega token de pareamento e PSKs Wi-Fi/Mesh via HTTP em texto claro e não consta em `ark_is_readonly_action()`, segurando `ark_mutation.lock` durante requisições de rede. | `common.sh:L3465`; `root/www/cgi-bin/ark-mesh-export` |
| `L4-P1-48` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L2144-L2157,L2243-L2260,L2282-L2296,L2369-L2388` | Conversão WAN→LAN em `wifi-mesh-satellite-apply` suporta apenas DSA (`=device`), esquece `network.wan6`, grava `equipe_dashboard.wifi.*` sem criar seção; e `revert` não restaura `hostname`, config Wi-Fi nem `wan.disabled` original. | OpenWrt 19.07 (`swconfig`) vs 21.02–25.12 (DSA) |
| `L4-P1-49` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L2577-L2587` | `country` redefine `channel=auto` em todos os rádios sem `saved_*`, quebrando canais fixos de links 802.11s Mesh ativos e reiniciando CAC DFS sem validar o código no `wireless-regdb`. | `openwrt-24.10/mac80211.sh:L878`; `wireless-regdb` `db.txt` |
| `L4-P1-50` | **P1** | `root/usr/lib/ark/modules/wifi.sh:L1841-L1900` | `wifi-txbalance-toggle` não grava marcador `__unset__` (padrão AL-ARK-017) quando `txpower` original está vazio; uma 2ª ativação grava `15`/`20`/`23` em `saved_txpower_*`, impedindo retorno a `auto` ao desativar. | `AL-ARK-017`; `wifi.sh:L1851-L1866` |
| `L4-P2-40` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1471-L2600` | Variáveis de trabalho nos ramos `case` não declaradas com `local` (vazamento em chamadas recursivas de `handle_wifi`), dezenas de `SC2086` (`wireless.$iface.*`/`wireless.$r.*`) e 2 `SC2155` (L1692, L2209). | `shellcheck -s sh`; `10-spec-driven-governance.md` |
| `L4-P2-41` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1985,L2002-L2009` | `wifi-mesh-satellite-discover` possui `if/else` com ramos idênticos (`cur_tx_mode="balanced"`) e lê `/sys/class/net` sem `${ARK_ROOT:-}`. | `wifi.sh:L2002-L2009` |
| `L4-P2-42` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1558-L1568,L1601,L1609` | `/tmp/ark-wps-pbc.state` hardcoded sem `${ARK_ROOT:-}`, sem checagem `! -L` (symlink) e sem validação numérica de `pbc_time` / `elapsed >= 0` antes de aritmética. | BusyBox `ash` arithmetic safety |
| `L4-P2-43` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1901-L1908` | `wifi-mesh-pair-open` cai para fallback previsível `date +%s` em falha de entropia e faz `rm -f` + `>` em `/tmp` em vez de escrita atômica (`mktemp`+`mv`). | `wifi.sh:L1902-L1906` |
| `L4-P2-44` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1471,L1552,L1620,L1941,L2399,L2467,L2595` | 6 ramos sem chamador ativo na UI (`src/`), e inconsistência de `${ARK_ROOT:-}` entre `wifi-wifi6-status` (L2400) e `wifi-wifi6-toggle` (L2467). | Busca `rg` em `src/` e `root/` |
| `L4-P2-45` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L2591-L2600` | `wifi-enhancer-upgrade` responde `started` mesmo se `/tmp/ark_wifi_enhancer.lock` já estiver ativo (e sem `</dev/null`); `wifi-mlo-toggle` não valida `$2`. | `wifi.sh:L361-L366,L2591-L2600` |
| `L4-P2-46` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1628-L1631` | `wifi-roaming-status` sinaliza `usteer_running=true` quando `usteer_enabled=1` ou `/etc/init.d/usteer enabled`, confundindo configuração com processo em execução. | `openwrt/usteer/files/etc/init.d/usteer` |
| `L4-P2-47` | **P2** | `root/usr/lib/ark/modules/wifi.sh:L1941-L1945` (→ `L134`) | Alias duplicado `wifi-mesh-cleanup\|wifi-cleanup-mesh` herda filtro amplo `ip link \| grep -E 'mesh'` (L134), com risco de remover interfaces não-802.11s contendo `mesh` no nome. | `wifi.sh:L126-L156` |

**Resumo quantitativo da Parte 2:** 23/23 ramos auditados — **11 P0**, **11 P1**, **8 P2** (30 achados no total).

---

## Referências consultadas

Todas as URLs primárias abaixo foram acessadas e verificadas diretamente durante esta auditoria:

1. OpenWrt `openwrt-24.10` — `/sbin/wifi`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/sbin/wifi`
2. OpenWrt `openwrt-25.12` — `/sbin/wifi`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/sbin/wifi`
3. OpenWrt `openwrt-24.10` — `wifi-scripts` `hostapd.sh`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh`
4. OpenWrt `openwrt-24.10` — `wifi-scripts` `mac80211.sh`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`
5. OpenWrt `openwrt-25.12` — `wifi-scripts` `ap.uc`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/ap.uc`
6. OpenWrt `openwrt-25.12` — `wifi-scripts` `iface.uc`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/iface.uc`
7. OpenWrt `openwrt-25.12` — `wifi-scripts` `hostapd.uc`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/hostapd.uc`
8. OpenWrt `openwrt-25.12` — `wifi-scripts` `common.uc`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/common.uc`
9. OpenWrt `openwrt-25.12` — `wifi-scripts` `supplicant.uc`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/supplicant.uc`
10. OpenWrt `openwrt-25.12` — `wifi-scripts` `mac80211.sh` (ucode): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/lib/netifd/wireless/mac80211.sh`
11. OpenWrt `openwrt-25.12` — Schema `wireless.wifi-device.json`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-device.json`
12. OpenWrt `openwrt-25.12` — Schema `wireless.wifi-iface.json`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json`
13. OpenWrt `openwrt-25.12` — Diretório de schemas (confirmando ausência de `wireless.wifi-mld.json`): `https://github.com/openwrt/openwrt/tree/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema`
14. OpenWrt `openwrt-24.10` — `hostapd` ucode service (`iface_reload_config`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd.uc`
15. OpenWrt `openwrt-24.10` — `hostapd` `wps-hotplug.sh`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/wps-hotplug.sh`
16. OpenWrt `openwrt-24.10` — `hostapd` `ubus.c`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/src/src/ap/ubus.c`
17. OpenWrt `openwrt-24.10` — `hostapd-basic.config`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-basic.config`
18. OpenWrt `openwrt-24.10` — `hostapd-full.config`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-full.config`
19. OpenWrt `openwrt-24.10` — `hostapd/Makefile`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/Makefile`
20. OpenWrt `openwrt-25.12` — `hostapd/Makefile`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/hostapd/Makefile`
21. Upstream `hostap` (`w1.fi`) — `hostapd.conf`: `https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf`
22. Upstream `hostap` (`w1.fi`) — `hostapd/config_file.c`: `https://w1.fi/cgit/hostap/plain/hostapd/config_file.c`
23. Upstream `hostap` (`w1.fi`) — `src/ap/wpa_auth.c`: `https://w1.fi/cgit/hostap/plain/src/ap/wpa_auth.c`
24. Upstream `hostap` (`w1.fi`) — `src/ap/wps_hostapd.c`: `https://w1.fi/cgit/hostap/plain/src/ap/wps_hostapd.c`
25. OpenWrt `usteer` (`master`) — `files/etc/config/usteer`: `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/config/usteer`
26. OpenWrt `usteer` (`master`) — `files/etc/init.d/usteer`: `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/init.d/usteer`
27. OpenWrt `usteer` (`master`) — `policy.c`: `https://raw.githubusercontent.com/openwrt/usteer/master/policy.c`
28. OpenWrt `usteer` (`master`) — `ubus.c`: `https://raw.githubusercontent.com/openwrt/usteer/master/ubus.c`
29. OpenWrt `usteer` (`master`) — `local_node.c`: `https://raw.githubusercontent.com/openwrt/usteer/master/local_node.c`
30. OpenWrt `usteer` (`master`) — `remote.c`: `https://raw.githubusercontent.com/openwrt/usteer/master/remote.c`
31. OpenWrt `openwrt-24.10` — `package/kernel/mt76/Makefile`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/mt76/Makefile`
32. OpenWrt `mt76` (`master`) — `mt7915/mmio.c`: `https://raw.githubusercontent.com/openwrt/mt76/master/mt7915/mmio.c`
33. OpenWrt `mt76` (`master`) — `mt7996/mmio.c`: `https://raw.githubusercontent.com/openwrt/mt76/master/mt7996/mmio.c`
34. OpenWrt `mt76` (`master`) — `mt7921/pci.c`, `main.c`, `init.c`, `mt792x_core.c`: `https://raw.githubusercontent.com/openwrt/mt76/master/mt7921/pci.c`
35. OpenWrt `ubox` (`master`) — `kmodloader.c`: `https://raw.githubusercontent.com/openwrt/ubox/master/kmodloader.c`
36. OpenWrt `openwrt-24.10` — `include/kernel.mk` (`AutoLoad`/`AutoProbe`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/kernel.mk`
37. OpenWrt `uclient` (`master`) — `uclient-fetch.c`: `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c`
38. Linux `wireless-regdb` — `db.txt`: `https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain/db.txt`
39. Linux Kernel `v6.12` — `net/mac80211/debugfs.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12`
40. Linux Kernel `v6.12` — `net/mac80211/main.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/main.c?h=v6.12`
41. Linux Kernel `v6.12` — `kernel/module/main.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/kernel/module/main.c?h=v6.12`
42. IETF RFC 8259 (JSON §7 Strings/escaping): `https://www.rfc-editor.org/rfc/rfc8259.html`
