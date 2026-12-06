# Auditoria Técnica ARK Router v2.2.31 — LOTE 4 (Parte 1: `wifi.sh` L1–L1470, `99-ark-router-wifi`, `98-ark-mlo-bridge`)

- **Repositório:** `GitHub/luci-app-ark-router`
- **Versão confirmada:** `2.2.31` (`VERSION`, `Makefile:L4 PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8 ARK_ROUTER_VERSION="2.2.31"` — sem divergências).
- **Modo:** Somente leitura do código-fonte.
- **Cobertura desta Parte 1:**
  - `root/usr/lib/ark/modules/wifi.sh` (`2602` linhas): **Funções encontradas: 17 | Funções auditadas nesta Parte 1: 16 funções auxiliares (L1–L586) + `handle_wifi()` (L588–L2602, ficha geral + ramos 1–10 de 33, L590–L1470; ramos 11–33 em `AUDIT_LOTE_4_parte2.md` -> cobertura combinada 17/17 funções e 33/33 ramos)**.
  - `root/etc/uci-defaults/99-ark-router-wifi` (`261` linhas): **Funções encontradas: 0 (script procedural) | Blocos lógicos auditados: 9/9**.
  - `root/etc/hotplug.d/net/98-ark-mlo-bridge` (`34` linhas): **Funções encontradas: 0 (script hotplug) | Blocos lógicos auditados: 2/2**.
- **Comandos de contagem executados:**
  ```sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/wifi.sh
  # Resultado: 17 funções (L15, L24, L81, L83, L85, L87, L101, L126, L158, L207, L294, L310, L348, L357, L486, L515, L588)

  rg -n '^\t[a-z0-9_|*-]+\)' root/usr/lib/ark/modules/wifi.sh
  # Resultado: 33 ramos case em handle_wifi() (10 ramos em L590–L1470; 23 ramos em L1471–L2602)

  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/uci-defaults/99-ark-router-wifi root/etc/hotplug.d/net/98-ark-mlo-bridge
  # Resultado: 0 funções
  ```

---

## Síntese Transversal (Upstream Kernel 6.6/6.12 + OpenWrt 24.10/25.12)

### A. `wifi reconf` vs `wifi reload` vs `wifi` (Impacto em Clientes e DFS CAC)
Confrontando `package/network/config/wifi-scripts/files/sbin/wifi` (`openwrt-24.10` e `openwrt-25.12`), `netifd/wireless.c` (`7901e66c`, `openwrt-24.10`) e `package/network/services/hostapd/files/hostapd.uc` (`openwrt-24.10`):
1. **`wifi` / `wifi up [dev]`** (`sbin/wifi:L39-L51`): executa `ubus call network.wireless down`, depois `ubus call network reload`, depois `ubus call network.wireless up`. Sempre derruba o(s) rádio(s), desconecta todos os clientes e limpa o estado DFS CAC ativo (obrigando novo CAC de 60 s em DFS padrão ou 600 s em radar meteorológico ETSI 5600–5650 MHz).
2. **`wifi reload`** (`sbin/wifi:L53-L55`): executa apenas `ubus call network reload` (ignora qualquer `$2`). No `netifd`, `wdev_change_config()` (`wireless.c:L751-L768`) compara `blob_attr_equal(wdev->config, new_config)` e marca `wdev->config_update = true` **somente** nos rádios cuja configuração UCI realmente mudou. Como `wdev->reconf` é **`true` por padrão** (`wireless.c:L1131-L1132`), `wdev_set_config_state(wdev, IFC_RELOAD)` (`wireless.c:L730-L733`) chama `wireless_device_reconf(wdev)` diretamente **sem `teardown`**. Em seguida, `hostapd.uc` (`iface_reload_config()`, `L424-L520`) compara `old_config.radio` e `old_config.bss`: se apenas parâmetros de BSS mudaram (ex.: SSID, senha, `hidden`, `disassoc_low_ack`, criação/remoção de VAP), recarrega o BSS in-place preservando os demais rádios e sem reiniciar DFS CAC no rádio se a configuração de rádio não mudou. Se a configuração do rádio mudou (canal, `htmode`, `country`), `iface_reload_config` retorna `false` e reinicia somente aquele rádio. Além disso, o patch OpenWrt `310-cfg80211-allow-grace-period-for-DFS-available-after-.patch` concede uma janela de graça no kernel para reconfigurações rápidas em canais DFS já disponíveis.
3. **`wifi reconf <dev>`** (`sbin/wifi:L45-L50`): executa `ubus call network reload` **E LOGO EM SEGUIDA** `ubus call network.wireless reconf '{"device":"<dev>"}'`. Como `network reload` já reconfigurou `<dev>` via `wdev_set_config_state()`, a segunda chamada força um **segundo `setup` consecutivo** no mesmo rádio em OpenWrt 22.03–25.12 (dupla reconfiguração redundante; nos drivers com `reconf=0`, a 2ª chamada é ignorada em `__wireless_device_set_up`). Em OpenWrt 19.07–21.02 (sem subcomando `reconf`), retorna erro e cai no fallback `wifi reload`. Portanto, `wifi.sh` (`L1264,L1267,L1270,L1373,L1376,L1379`) usa `wifi reconf "$radio"` sob a premissa incorreta de que `wifi reload` derrubaria todos os rádios.

### B. AQL / AQM / Airtime em Linux mac80211 `v6.6` vs `v6.12`
Confrontando `net/mac80211/debugfs.c`, `net/mac80211/tx.c`, `net/mac80211/sta_info.c`, `net/mac80211/main.c` e `include/net/cfg80211.h` em `v6.6` e `v6.12`:
- Padrões do kernel (`include/net/cfg80211.h` `v6.6:L3244-L3248` / `v6.12:L3421-L3425` e `net/mac80211/main.c` `v6.6:L797-L804` / `v6.12:L960-L967`): `aql_txq_limit_low = 5000 us`, `aql_txq_limit_high = 12000 us`, `aql_threshold = 24000 us`, `airtime_flags = AIRTIME_USE_TX | AIRTIME_USE_RX` (`3`), `fq.memory_limit = 4 MiB` para não-VHT (`tx.c:L1605`, 32 MiB via `fq_init` para VHT+).
- Semântica de `ieee80211_txq_airtime_check()` (`tx.c` `v6.6:L4123` / `v6.12:L4144-L4175`): só aplica se `NL80211_EXT_FEATURE_AQL` estiver presente no `wiphy` (presente em `openwrt/mt76/mac80211.c:L462`; ausente em `ath11k/mac.c` e `ath12k/mac.c` em `v6.12`). Permite dequeue se `sta.aql_tx_pending < aql_limit_low`, OU se `total_pending < aql_threshold` **e** `sta.aql_tx_pending < aql_limit_high`.
- **Diferença crítica `v6.6` -> `v6.12`:** em `debugfs.c` `v6.12:L291-L303`, `aql_txq_limit_write()` trocou `mutex_lock(&local->sta_mtx)` por `wiphy_lock(local->hw.wiphy)` e propaga os novos limites a todas as STAs existentes não customizadas (`sta_info.c:L637-L638` inicializa novas STAs). Já `aql_enable` (`debugfs.c:L327-L356`) altera uma `static_key` **global** (`aql_disable`) que afeta todos os PHYs `mac80211` simultaneamente.

---

## Arquivo 1: `root/usr/lib/ark/modules/wifi.sh` (L1–L1470)

**Funções encontradas no arquivo completo:** `17` | **Auditadas nesta Parte 1:** `16` funções auxiliares (`L15–L586`) + `handle_wifi()` (`L588–L2602`, ramos 1–10 de 33 em `L590–L1470`).

### `_ark_wifi_resync_aql()` (`root/usr/lib/ark/modules/wifi.sh:L15-L22`) — Nota: B
- **O que faz e papel arquitetural:** Reaplica os limites de AQL/AQM (`aql_threshold`, `aql_txq_limit`, `aqm`, `airtime_flags`, `mt76/implicit_txbf`) no debugfs do kernel após reconfiguração de rádio Wi-Fi, escolhendo modo `"sqm"` se algum perfil SQM estiver ativo ou `"restore"` caso contrário.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_LIB_DIR` (fallback `/usr/lib/ark`). Carrega sob demanda `${ARK_LIB_DIR}/hw-tune.sh` caso `ark_hw_apply_wifi_aql` ainda não esteja definida. Requer `uci` e `grep` no `PATH`; não exige lock explícito pois só escreve em debugfs. Saída silenciada; retorna `0` sempre (`|| true`).
- **Chamadores reais e ordem:** Chamada internamente em `wifi.sh:L1171` (`channels`), `L1306` (`wifi-width`), `L1386` (`wifi-txpower`), `L1439` e `L1451` (`wifi-iot-optimize`). Não é chamada pelos demais ramos que disparam `wifi reload` (`wifi`, `wifi-toggle`, `wifi-settings`, `wifi-add`, `wifi-delete`, `wifi-dfs-optimize`, `wifi_mlo_toggle`, `wifi-wifi6-toggle`, `country`).
- **Auditoria de engenharia:** POSIX/BusyBox ash limpo (usa `local`, quoting adequado, 2 forks leves `uci | grep`). Segurança ok (sem entrada externa). Concorrência/estado: (1) não repassa `ARK_ROOT` no `uci -q show sqm` (`L17`), divergindo de `ark_hw_apply_wifi_aql()` (`hw-tune.sh:L1950`) que respeita `ARK_ROOT`; (2) quando chamada após `wifi reload` com `sleep 2` (`L1385`, `L1439`), um rádio 5 GHz em DFS CAC (60 s ou 600 s) ainda reporta largura `0` em `iw dev`, fazendo `ark_hw_apply_wifi_aql()` cair no fallback de 80 MHz em vez de 160 MHz; (3) `hw-tune.sh:L2050` escreve `1` em `aql_enable` (chave estática global do `mac80211`) mesmo antes de checar `aql_supported`.
- **Confronto com upstream:** Os caminhos e formatos escritos por `ark_hw_apply_wifi_aql()` (`aql_enable`, `aql_threshold`, `aql_txq_limit` `"<ac> <low> <high>"`, `aqm` `"fq_limit|fq_memory_limit|fq_quantum <val>"`, `airtime_flags` `3`, `mt76/implicit_txbf` `1`) estão 100% conformes com `net/mac80211/debugfs.c` (`v6.6` e `v6.12`, https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12 `L135-L140,L191,L282,L346,L667-L675`) e `openwrt/mt76` (`mt7915/debugfs.c:L1284`, `mt7996/debugfs.c:L969`, https://raw.githubusercontent.com/openwrt/mt76/master/mt7915/debugfs.c). O filtro `iw phy ... info | grep -qi '\[ AQL \]'` alinha-se com `NL80211_EXT_FEATURE_AQL` em `mt76/mac80211.c:L462` (ausente em `ath11k`/`ath12k` `v6.12`). Porém, na omissão de chamada em `wifi-wifi6-toggle`/`country`/`wifi-mlo-toggle` e no `sleep 2` pré-CAC, o resync perde a largura real.
- **Sugestão:** Respeitar `ARK_ROOT` no `uci show sqm`, invocar `_ark_wifi_resync_aql` também após `country`/`wifi-wifi6-toggle`/`wifi_mlo_toggle` e, em `hw-tune.sh`, priorizar o `htmode` UCI quando `iw dev` retornar largura `0` durante DFS CAC (`L4-P1-09`):
  ```sh
  # Antes (wifi.sh:L15-L22)
  _ark_wifi_resync_aql() {
  	local sqm_mode="restore"
  	uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && sqm_mode="sqm"
  	...
  }
  # Depois
  _ark_wifi_resync_aql() {
  	local sqm_mode="restore" root_p="${ARK_ROOT:-}"
  	uci -q ${root_p:+-c "$root_p/etc/config"} show sqm 2>/dev/null | grep -q "\.enabled='1'" && sqm_mode="sqm"
  	if ! command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
  		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
  	fi
  	command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && ark_hw_apply_wifi_aql "$sqm_mode" >/dev/null 2>&1 || true
  }
  ```
  - *Impacto:* Evita perda de calibração AQL/AQM para 160/320 MHz após reload e garante testabilidade sob `ARK_ROOT`.

---

### `wifi_radio_by_band()` (`root/usr/lib/ark/modules/wifi.sh:L24-L79`) — Nota: C
- **O que faz e papel arquitetural:** Resolve o nome da seção UCI `wifi-device` correspondente à banda solicitada (`2g`, `5g`, `6g`, `60g`), inferindo por `band`, `hwmode`, `htmode`, sufixo do nome e fallback posicional.
- **Contrato / forma correta de chamar:** `$1` = `"2g"|"5g"|"6g"|"60g"`. Lê `/etc/config/wireless` via `uci -q show wireless` (ignora `ARK_ROOT`). Sem lock. Imprime no stdout o nome da seção (ex. `radio0`) ou vazio; exit code do `awk` (`0`).
- **Chamadores reais e ordem:** Chamada via wrappers `wifi_radio_2g/5g/6g` em `wifi.sh` (`L81,L83,L85`) e por toda a suíte `wifi.sh` (`L94,L162-164,L333,L663,L924,L1018,L1176,L1311-1313,L1392-1393,L1456,L1577,L1654-1655,L1843-1845,L1911,L1965-1966,L2160-2162,L2478-2479`) e `ezsetup.sh:L1606`.
- **Auditoria de engenharia:** POSIX/BusyBox `awk`: sem bashisms, mas declara variáveis `local` inúteis (`section value r b hw ht`, ShellCheck `SC2034` em `L25`) que são usadas apenas dentro do script `awk`. Segurança ok (`-v wanted="$wanted"`). **Bug funcional grave (`L68,L71,L74`):** o fallback posicional `if (count >= 1) print radios[1]` (para `2g`), `count >= 2 -> radios[2]` (para `5g`) e `count >= 3 -> radios[3]` (para `6g`) retorna um rádio de **outra banda** quando a banda solicitada não existe! Exemplos reais: (a) em roteador 5 GHz-only (1 rádio `band='5g'`), `wifi_radio_2g()` retorna `radio0` (o rádio 5 GHz!), fazendo `wifi-iot-optimize` gravar `legacy_rates=0` e `channels=1,6,11` num rádio 5 GHz; (b) em roteador tri-band `2g + 5g_low + 5g_high` (sem 6 GHz), `wifi_radio_6g()` retorna `radios[3]` (o 2º rádio 5 GHz!), fazendo `wifi-settings` e `wifi-add` forçarem `encryption=sae` + `ieee80211w=2` e `channels` fixar `channel=37` (canal 6 GHz!) num rádio 5 GHz! (c) na regra `L54`, `ht ~ /80/ || ht ~ /160/` marca qualquer rádio 6 GHz sem `band` explícito (ex. `htmode=HE160`) como `5g` antes da checagem de fallback de nome.
- **Confronto com upstream:** Em OpenWrt 21.02–25.12 (`package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc:L5`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc), a ordem de criação dos rádios é `const bands_order = [ "6G", "5G", "2G" ]` (logo `radio0` pode ser 5 GHz ou 6 GHz!) e roteadores tri-band frequentemente têm dois rádios 5 GHz sem 6 GHz. Presumir `radios[1]=2g`, `radios[2]=5g`, `radios[3]=6g` viola a topologia real do OpenWrt 24.10/25.12.
- **Sugestão (`L4-P1-08`):** Remover o fallback cego por índice `radios[1/2/3]` quando os rádios já foram classificados positivamente em outra banda; manter apenas o fallback de nome para rádios **não classificados** (`radio0`/`wifi0` -> `2g`, `radio1`/`wifi1` -> `5g`, `radio2`/`wifi2` -> `6g`, já implementado em `L58-L65`), e respeitar `ARK_ROOT`:
  ```sh
  # Antes (wifi.sh:L24-L27, L66-L77)
  wifi_radio_by_band() {
  	local wanted section value r b hw ht
  	wanted="$1"
  	uci -q show wireless 2>/dev/null | awk -F= -v wanted="$wanted" '
  ...
  			if (wanted=="2g") {
  				for (i=1; i<=count; i++) { if (is_2g[radios[i]]) { print radios[i]; exit; } }
  				if (count >= 1) { print radios[1]; exit; }
  			} else if (wanted=="5g") {
  				for (i=1; i<=count; i++) { if (is_5g[radios[i]]) { print radios[i]; exit; } }
  				if (count >= 2) { print radios[2]; exit; }
  			} else if (wanted=="6g") {
  				for (i=1; i<=count; i++) { if (is_6g[radios[i]]) { print radios[i]; exit; } }
  				if (count >= 3) { print radios[3]; exit; }
  			}
  # Depois
  wifi_radio_by_band() {
  	local wanted="$1" root_p="${ARK_ROOT:-}"
  	uci -q ${root_p:+-c "$root_p/etc/config"} show wireless 2>/dev/null | awk -F= -v wanted="$wanted" '
  ...
  			if (wanted=="2g") {
  				for (i=1; i<=count; i++) { if (is_2g[radios[i]]) { print radios[i]; exit; } }
  			} else if (wanted=="5g") {
  				for (i=1; i<=count; i++) { if (is_5g[radios[i]]) { print radios[i]; exit; } }
  			} else if (wanted=="6g") {
  				for (i=1; i<=count; i++) { if (is_6g[radios[i]]) { print radios[i]; exit; } }
  			} else if (wanted=="60g") {
  				for (i=1; i<=count; i++) { if (is_60g[radios[i]]) { print radios[i]; exit; } }
  			}
  ```
  - *Impacto:* Impede corrupção de configuração 5 GHz/6 GHz em dispositivos tri-band (2.4+5+5) e single-band (5 GHz-only).

---

### `wifi_radio_2g()` (`root/usr/lib/ark/modules/wifi.sh:L81-L81`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper conveniente para `wifi_radio_by_band 2g`.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna stdout e exit code de `wifi_radio_by_band 2g`.
- **Chamadores reais e ordem:** `wifi.sh` (`L94,L162,L663,L924,L1018,L1176,L1311,L1392,L1577,L1843,L1911,L1965,L2160,L2478`) e `ezsetup.sh:L1606`.
- **Auditoria de engenharia:** POSIX puro, 1 linha. Herda o bug do fallback posicional de `wifi_radio_by_band()` (ver ficha anterior).
- **Confronto com upstream:** Delegação direta; validação upstream coberta em `wifi_radio_by_band()`.
- **Sugestão:** Nenhuma alteração necessária no wrapper após corrigir `wifi_radio_by_band()`.

---

### `wifi_radio_5g()` (`root/usr/lib/ark/modules/wifi.sh:L83-L83`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper conveniente para `wifi_radio_by_band 5g`.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna stdout e exit code de `wifi_radio_by_band 5g`.
- **Chamadores reais e ordem:** `wifi.sh` (`L94,L163,L663,L924,L1018,L1176,L1312,L1393,L1456,L1654,L1844,L1911,L1966,L2161,L2479`) e `ezsetup.sh:L1606`.
- **Auditoria de engenharia:** POSIX puro, 1 linha. Herda o comportamento de `wifi_radio_by_band()`.
- **Confronto com upstream:** Delegação direta; validação upstream coberta em `wifi_radio_by_band()`.
- **Sugestão:** Nenhuma alteração necessária no wrapper após corrigir `wifi_radio_by_band()`.

---

### `wifi_radio_6g()` (`root/usr/lib/ark/modules/wifi.sh:L85-L85`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper conveniente para `wifi_radio_by_band 6g`.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna stdout e exit code de `wifi_radio_by_band 6g`.
- **Chamadores reais e ordem:** `wifi.sh` (`L94,L164,L333,L663,L924,L1018,L1176,L1313,L1655,L1845,L2162`) e `ezsetup.sh:L1606`.
- **Auditoria de engenharia:** POSIX puro, 1 linha. Herda o bug crítico de falso positivo em roteadores `2g+5g+5g` via `wifi_radio_by_band()`.
- **Confronto com upstream:** Delegação direta; validação upstream coberta em `wifi_radio_by_band()`.
- **Sugestão:** Nenhuma alteração necessária no wrapper após corrigir `wifi_radio_by_band()`.

---

### `wifi_known_radios()` (`root/usr/lib/ark/modules/wifi.sh:L87-L99`) — Nota: A
- **O que faz e papel arquitetural:** Lista todos os nomes de seções `wifi-device` declarados em `/etc/config/wireless`, um por linha.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `wireless` via `uci -q show wireless` (ignora `ARK_ROOT`). Sem lock. Imprime 1 nome de seção por linha; exit `0`.
- **Chamadores reais e ordem:** `wifi.sh:L2580` (`country`) e `ezsetup.sh:L1541`.
- **Auditoria de engenharia:** POSIX/ash correto (`local rads`, `printf '%s\n'`). Porém o bloco `else` (`L92-L98`) é código morto: se `uci -q show wireless` não encontrou nenhuma seção `=wifi-device`, chamar `wifi_radio_2g/5g/6g` (que executam o mesmo `uci -q show wireless` + regex `/^[^.]+\.[^.]+=wifi-device/`) retornará sempre vazio (3 forks `uci+awk` desperdiçados quando não há Wi-Fi).
- **Confronto com upstream:** Formato `wireless.<sec>=wifi-device` é padrão UCI desde OpenWrt 19.07 até 25.12 (`openwrt.org/docs/guide-user/network/wifi/basic`).
- **Sugestão:** Suportar `ARK_ROOT` e remover o fallback redundante no `else`:
  ```sh
  # Antes (wifi.sh:L87-L99)
  wifi_known_radios() {
  	local rads
  	rads="$(uci -q show wireless 2>/dev/null | awk -F= '/^[^.]+\.[^.]+=wifi-device/ { sub(/^wireless\./, "", $1); print $1 }')"
  	if [ -n "$rads" ]; then ... else ... fi
  }
  # Depois
  wifi_known_radios() {
  	local root_p="${ARK_ROOT:-}"
  	uci -q ${root_p:+-c "$root_p/etc/config"} show wireless 2>/dev/null | \
  		awk -F= '/^[^.]+\.[^.]+=wifi-device$/ { sub(/^wireless\./, "", $1); print $1 }'
  }
  ```
  - *Impacto:* Elimina 3 forks `uci+awk` inúteis em dispositivos sem Wi-Fi e padroniza suporte a `ARK_ROOT`.

---

### `wifi_auto_enable_mesh_optimizations()` (`root/usr/lib/ark/modules/wifi.sh:L101-L124`) — Nota: B
- **O que faz e papel arquitetural:** Ativa em lote 4 otimizações voltadas a malha Mesh (potência balanceada, aceleração Wi-Fi 6/7, roaming 802.11k/v/r e `usteer`) ao configurar um nó Mesh ou satélite.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `wifi.sh` carregado e `handle_wifi()` disponível. Assume estar sob `ark_mutation.lock` (adquirido pelo chamador RPC `wifi-mesh-set` ou `wifi-mesh-satellite-apply`). Saída silenciada; retorna `0`.
- **Chamadores reais e ordem:** `wifi.sh:L1932` (`wifi-mesh-set 1`) e `wifi.sh:L2297` (`wifi-mesh-satellite-apply`).
- **Auditoria de engenharia:** POSIX: `SC2155` em `L103` (`local cur_tx_mode="$(...)"`). Segurança: cria `/tmp/ark-iw-info.cache` diretamente (`L112`, escrita não-atômica, sem proteção contra symlink em `/tmp`). Concorrência/performance (`L4-P2-05`): chama `handle_wifi` 4 vezes em sequência (`wifi-txbalance-toggle`, `wifi-wifi6-toggle`, `wifi-roaming-toggle`, `wifi-usteer-toggle`), e **cada um desses ramos agenda `(sleep 1..2; wifi reload) &` em background** — disparando até 4 reloads de Wi-Fi simultâneos/sobrepostos no `netifd` e `hostapd` além do reload do próprio chamador (`wifi-mesh-set`/`wifi-mesh-satellite-apply`), gerando corrida de reload e múltiplos restarts de DFS CAC! Além disso, silencia todos os erros com `>/dev/null 2>&1 || true`, mascarando falhas reais (ex.: `wifi-usteer-toggle` bloqueado em QCA SON).
- **Confronto com upstream:** No `netifd` (`wireless.c:L472-L520`, https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/wireless.c), múltiplos `ubus call network reload` sobrepostos enquanto um `setup` está em andamento acionam `wireless_device_setup_cancel` e cancelam/reiniciam scripts `mac80211.sh` em voo, causando instabilidade no `hostapd` e reset de CAC. Em relação ao `usteer`, `wifi-usteer-toggle` respeita `ark_has_qualcomm_son` e `ark_usteer_sync_ssids` (AL-ARK-004).
- **Sugestão (`L4-P2-05`):** Passar flag de supressão de reload (ex.: `ARK_WIFI_DEFER_RELOAD=1`) às chamadas internas de `handle_wifi` e executar um único `wifi reload` ao final, usando escrita atômica para o cache `iw list`:
  ```sh
  # Antes (wifi.sh:L101-L124)
  	[ -s "$iw_cache" ] || iw list 2>/dev/null > "$iw_cache" || true
  	...
  	handle_wifi "wifi-txbalance-toggle" "1" >/dev/null 2>&1 || true
  	...
  	handle_wifi "wifi-wifi6-toggle" "1" >/dev/null 2>&1 || true
  	handle_wifi "wifi-roaming-toggle" "1" >/dev/null 2>&1 || true
  	handle_wifi "wifi-usteer-toggle" "1" >/dev/null 2>&1 || true
  # Depois
  	if [ ! -s "$iw_cache" ] && [ ! -L "$iw_cache" ]; then
  		iw list 2>/dev/null > "${iw_cache}.$$" && mv -f "${iw_cache}.$$" "$iw_cache" || rm -f "${iw_cache}.$$"
  	fi
  	ARK_WIFI_DEFER_RELOAD=1 handle_wifi "wifi-txbalance-toggle" "1" >/dev/null 2>&1 || true
  	...
  	ARK_WIFI_DEFER_RELOAD=1 handle_wifi "wifi-roaming-toggle" "1" >/dev/null 2>&1 || true
  	ARK_WIFI_DEFER_RELOAD=1 handle_wifi "wifi-usteer-toggle" "1" >/dev/null 2>&1 || true
  ```
  - *Impacto:* Elimina tempestade de 4–5 `wifi reload` concorrentes ao provisionar Mesh, reduzindo tempo de indisponibilidade e risco de falha em `netifd`/`hostapd`.

---

### `wifi_cleanup_mesh_interfaces()` (`root/usr/lib/ark/modules/wifi.sh:L126-L156`) — Nota: C
- **O que faz e papel arquitetural:** Remove interfaces 802.11s (`mesh point`) órfãs no kernel (desvinculando de bridge, derrubando e excluindo via `iw dev`/`ip link`) e remove todas as seções `wifi-iface` com `mode='mesh'` no UCI.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer privilégio root, `iw`, `ip`, `uci`. Deve ser chamada sob `ark_mutation.lock`. Executa `uci commit wireless` ao final. Exit code do `uci commit wireless`.
- **Chamadores reais e ordem:** `wifi.sh:L1936` (`wifi-mesh-set 0`), `L1942` (`wifi-mesh-cleanup|wifi-cleanup-mesh`), `L2381` (`wifi-mesh-satellite-revert`).
- **Auditoria de engenharia:** POSIX: `local` ok; sem bashisms. **Bug sério de destruição colateral (`L134`):** `ip -o link show | awk -F': ' '{print $2}' | grep -E 'mesh'` casa **QUALQUER** netdev cujo nome contenha a substring `mesh` — incluindo uma interface WireGuard (`wg_mesh`), bridge customizada (`br-mesh`), VLAN (`eth0.10_mesh`) ou BATMAN-adv (`batmesh`) que não é uma interface 802.11s! Em seguida `L140-L146` desvincula da bridge, derruba e executa `ip link delete dev "$iface"` nela! Além disso, `ip -o link show` exibe VLANs/veth como `name@parent` (ex. `mesh0@eth0`), logo sem `sub(/@.*/, "", $2)` o nome passado a `ip link` fica inválido. Também não usa `ARK_ROOT` no `uci`.
- **Confronto com upstream:** No Linux `cfg80211`/`nl80211` (`iw dev`), interfaces IEEE 802.11s são univocamente identificadas por `type mesh point` (`NL80211_IFTYPE_MESH_POINT`) ou por possuírem `/sys/class/net/<iface>/phy80211` com `wireless/type=7` (ou `iw dev <iface> info` contendo `type mesh point`). A heurística por substring em `ip link` não tem base no kernel e destrói interfaces L2/L3 não-Wi-Fi.
- **Sugestão (`L4-P1-06`):** Restringir a limpeza exclusivamente a interfaces `type mesh point` (via `iw dev`) ou interfaces cujo diretório `/sys/class/net/<iface>/phy80211` exista **e** estejam associadas a seções `mode='mesh'` no UCI:
  ```sh
  # Antes (wifi.sh:L129-L137)
  	local mesh_ifaces all_mesh
  	mesh_ifaces="$(iw dev 2>/dev/null | awk '/Interface/ {i=$2} /type mesh point/ {print i}')"
  	all_mesh="$(printf '%s\n%s' "$mesh_ifaces" "$(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | grep -E 'mesh')" | sort -u)"
  	for iface in $all_mesh; do
  # Depois
  	local mesh_ifaces uci_mesh_ifaces all_mesh
  	mesh_ifaces="$(iw dev 2>/dev/null | awk '/^[[:space:]]*Interface / {i=$2} /type mesh point/ {if (i!="") print i}')"
  	uci_mesh_ifaces="$(for s in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do [ "$(uci -q get "wireless.$s.mode")" = "mesh" ] && uci -q get "wireless.$s.ifname"; done)"
  	all_mesh="$(printf '%s\n%s\n' "$mesh_ifaces" "$uci_mesh_ifaces" | awk 'NF' | sort -u)"
  	for iface in $all_mesh; do
  		[ -d "/sys/class/net/$iface/phy80211" ] || continue
  ```
  - *Impacto:* Impede destruição acidental de túneis VPN/bridges/VLANs contendo `"mesh"` no nome.

---

### `wifi_get_ap_sections()` (`root/usr/lib/ark/modules/wifi.sh:L158-L205`) — Nota: B
- **O que faz e papel arquitetural:** Retorna (separados por espaço em 1 linha) os nomes das seções UCI `wifi-iface` pertencentes à rede `"main"` (LAN AP não-guest) ou `"guest"`.
- **Contrato / forma correta de chamar:** `$1` = `"main"` (padrão) ou `"guest"`. Lê `/etc/config/wireless` via `uci` e chama `wifi_radio_2g/5g/6g`. Imprime nomes separados por espaço no stdout; retorna `0`.
- **Chamadores reais e ordem:** `wifi.sh:L592` (`wifi`), `L611` (`wifi-toggle`), `L668,L672` (`wifi-settings`).
- **Auditoria de engenharia:** POSIX: `SC2155` em `L162-L164` (`local r2="$(...)"`). Lógica: (1) para `kind="main"`, `L169-L173` inclui **todas** as seções `mode=ap` em `network=lan` que não tenham `guest` no nome — isso **INCLUI redes `extra_*` criadas por `wifi-add` na LAN**! Consequência real: alterar a senha principal via `handle_wifi wifi main <senha>` (`L592`) ou editar `wifi-settings main` (`L668`) ou desligar `wifi-toggle main 0` (`L611`) sobrescreve silenciosamente o SSID/senha/criptografia de **todas as redes extras da LAN** (`extra_*`) junto com a rede principal! (2) Nos fallbacks `L177-L185` e `L193-L201`, `[ -n "$r2" ] || [ -z "$r5" ]` é avaliado por precedência da esquerda para a direita como `( [ -n "$r2" ] || [ -z "$r5" ] ) && sections=...`, gerando `default_radio0` mesmo em hardware 5 GHz+6 GHz sem 2.4 GHz se `r5` estiver vazio; e ignora `ARK_ROOT`.
- **Confronto com upstream:** No OpenWrt (`package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc:L46`), as interfaces principais geradas de fábrica seguem `default_radio<N>` (e em QSDK `wifi<N>_ap`), enquanto o próprio `wifi-add` (`wifi.sh:L937,L955,L974`) cria redes adicionais com prefixo `extra_<id>_r<N>`. Misturar `extra_*` no retorno de `wifi_get_ap_sections main` quebra o isolamento entre a rede principal e redes extras na LAN.
- **Sugestão:** Excluir `extra_*` em `kind="main"` (assim como já exclui `*guest*`) e separar `local` das atribuições:
  ```sh
  # Antes (wifi.sh:L167-L175)
  	if [ "$kind" = "main" ]; then
  		for s in $ifaces; do
  			case "$s" in *guest*) continue ;; esac
  # Depois
  	if [ "$kind" = "main" ]; then
  		for s in $ifaces; do
  			case "$s" in *guest*|extra_*) continue ;; esac
  ```
  - *Impacto:* Evita que editar senha/SSID/estado da rede principal sobrescreva redes `extra_*` da LAN criadas pelo usuário.

---

### `wifi_enhancer_status()` (`root/usr/lib/ark/modules/wifi.sh:L207-L292`) — Nota: B
- **O que faz e papel arquitetural:** Gera JSON com elegibilidade de hardware (`ram_mb >= 256` e `flash_free_kb >= 4096`), pacote `wpad`/`hostapd` instalado, suporte a WNM 802.11v, detecção QCA QSDK e estado/progresso do upgrade assíncrono em `/tmp/ark_wifi_enhancer.status`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`ark_has_qca_wifi`, `ark_has_apk`, `ark_has_opkg`, `ark_hostapd_has_wnm`). Readonly (`*-status` em `ark_is_readonly_action`). Saída: JSON em stdout; exit `0`.
- **Chamadores reais e ordem:** `handle_wifi` `wifi-enhancer-status` (`wifi.sh:L2589`) <- `src/modules/wifi.js:L2358,L2409,L2507`.
- **Auditoria de engenharia:** POSIX/ash limpo. Segurança / integridade JSON (`L4-P2-01`): (1) `L280,L283,L284,L288,L289` interpolam `$current_pkg`, `$state`, `$stage`, `$message`, `$error` **sem `json_escape`** em `cat <<EOF` — qualquer aspa ou barra invertida quebra o JSON retornado à UI; (2) lê `/tmp/ark_wifi_enhancer.status` com 6 `grep|cut` separados sobre um arquivo escrito de forma **não-atômica** por `wifi_enhancer_update_status()`, permitindo leitura parcial/vazia durante o polling de 1 s da UI (`src/modules/wifi.js:L2507`); (3) em `L213`, se `/overlay` tiver linha quebrada pelo `df -k` em mount paths longos, `awk 'NR>1 {print $4}'` pode capturar o campo errado (em OpenWrt `df -Pk /overlay` ou `awk 'NR>1{v=$(NF-2)}END{print v}'` evita quebra de linha); (4) `L230`: `apk list -I` lista pacotes como `wpad-basic-mbedtls-2024.09...`, cujo `$1` inclui a versão — funcional para exibição, mas diferente do `opkg list-installed` que retorna só o nome.
- **Confronto com upstream:** `ark_hostapd_has_wnm()` (`common.sh:L126-L142`) checa ausência de `basic` em `wpad`/`hostapd`, o que coincide com `package/network/services/hostapd/files/hostapd-basic.config:L162` (`#CONFIG_WNM=y` comentado) vs `hostapd-full.config:L162` (`CONFIG_WNM=y` ativo) nas branches `openwrt-24.10` e `openwrt-25.12` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-basic.config).
- **Sugestão (`L4-P2-01`):** Usar `json_escape` em todos os campos string e `df -Pk`:
  ```sh
  # Antes (wifi.sh:L280-L289)
    "current_pkg": "$current_pkg",
    ...
    "message": "$message",
    "error": "$error"
  # Depois
    "current_pkg": "$(json_escape "$current_pkg")",
    ...
    "message": "$(json_escape "$message")",
    "error": "$(json_escape "$error")"
  ```
  - *Impacto:* Elimina JSON malformado e leituras truncadas durante o polling do Wi-Fi Enhancer.

---

### `wifi_enhancer_update_status()` (`root/usr/lib/ark/modules/wifi.sh:L294-L308`) — Nota: B
- **O que faz e papel arquitetural:** Grava o JSON de estado/progresso do Wi-Fi Enhancer em `/tmp/ark_wifi_enhancer.status`.
- **Contrato / forma correta de chamar:** `$1=state`, `$2=stage`, `$3=stage_num` (int), `$4=progress` (int), `$5=message`, `$6=error`. Escreve em `/tmp/ark_wifi_enhancer.status`; exit code do `cat`.
- **Chamadores reais e ordem:** Chamada 13 vezes exclusivamente por `wifi_enhancer_run_upgrade()` (`wifi.sh:L374,L376,L382,L394,L399,L405,L416,L422,L428,L434,L441,L456,L462,L466,L473,L479`). Todos os chamadores passam os 6 argumentos na ordem correta.
- **Auditoria de engenharia:** POSIX ok. **Defeitos (`L4-P2-01`):** (1) escrita direta `> /tmp/ark_wifi_enhancer.status` não é atômica (trunca o arquivo antes de preencher, causando race com `wifi_enhancer_status()`); (2) vulnerável a symlink preexistente em `/tmp`; (3) não escapa `$msg`/`$err` via `json_escape`.
- **Confronto com upstream:** Padrão POSIX/Linux para arquivos de estado em `/tmp` compartilhados entre escritor e leitor concorrente exige `write tmp.$$ + mv -f` no mesmo filesystem (`tmpfs`) para atomicidade de `rename(2)`.
- **Sugestão (`L4-P2-01`):** Escrever em arquivo temporário próprio e mover atomicamente com `json_escape`:
  ```sh
  # Antes (wifi.sh:L294-L308)
  wifi_enhancer_update_status() {
  	local state="$1" stage="$2" num="$3" pct="$4" msg="$5" err="$6"
  	cat <<EOF > /tmp/ark_wifi_enhancer.status
  ...
  # Depois
  wifi_enhancer_update_status() {
  	local state="$1" stage="$2" num="$3" pct="$4" msg="$5" err="$6" tmp="/tmp/ark_wifi_enhancer.status.$$"
  	cat <<EOF > "$tmp"
  {
    "state": "$(json_escape "$state")",
    "stage": "$(json_escape "$stage")",
    "stage_num": $num,
    "total_stages": 7,
    "progress": $pct,
    "message": "$(json_escape "$msg")",
    "error": "$(json_escape "$err")",
    "timestamp": $(date +%s)
  }
  EOF
  	mv -f "$tmp" /tmp/ark_wifi_enhancer.status 2>/dev/null || rm -f "$tmp"
  }
  ```
  - *Impacto:* Elimina race de leitura parcial no polling da UI.

---

### `wifi_qca_apply_roaming_tuning()` (`root/usr/lib/ark/modules/wifi.sh:L310-L346`) — Nota: B
- **O que faz e papel arquitetural:** Aplica perfil de roaming Qualcomm QSDK (`rrm=1`, `ieee80211k=1`, `rrm_neighbor_report=1`, `rrm_beacon_report=1`, `bss_transition=1`, `rnr=1`, `disassoc_low_ack=0`, `wpa_group_rekey=0`, `max_inactivity=600`, remove 802.11r) e calibra `rnr_6ghz_colocated`, `acs_6g_only_psc` e `enable_fils 1 20` via `cfg80211tool` respeitando o guarda de coldboot QCA (`ark_qca_coldboot_busy`).
- **Contrato / forma correta de chamar:** Sem argumentos. Destinada apenas a dispositivos Qualcomm QSDK (`ark_has_qca_wifi`). Requer `common.sh` (`ark_qca_coldboot_busy`), `uci` e opcionalmente `cfg80211tool`. Faz `uci commit wireless` (não dispara `wifi reload` por si só).
- **Chamadores reais e ordem:** `wifi.sh:L375` (`wifi_enhancer_run_upgrade` no branch QCA) e `wifi.sh:L1717` (`wifi-roaming-toggle`).
- **Auditoria de engenharia:** POSIX: `SC2155` em `L333` (`local r6="$(wifi_radio_6g)"`). Estado/segurança (`L4-P2-03`): (1) não captura `saved_*` antes de sobrescrever `disassoc_low_ack`, `wpa_group_rekey`, `max_inactivity` nem antes de deletar `ieee80211r`/`ft_*`/`mobility_domain`; (2) `wpa_group_rekey=0` (`L322`) desativa a rotação periódica de GTK indefinidamente; (3) `L340` tenta `for vap6 in ath2 wifi2_ap` hardcoded — se o VAP de 6 GHz estiver em `ath20`/`ath21` ou outro índice, `enable_fils 1 20` não é aplicado; (4) `L375` chama `wifi_qca_apply_roaming_tuning` e retorna sucesso **sem aplicar** as mudanças UCI (`wifi reload` não é executado no branch QCA de `wifi_enhancer_run_upgrade`), logo as mudanças em `/etc/config/wireless` ficam pendentes até o próximo reboot!
- **Confronto com upstream:** As opções `rrm`, `rnr_6ghz_colocated`, `acs_6g_only_psc`, `enable_fils` são extensões proprietárias do driver Qualcomm QSDK `qcawificfg80211` / `qca-hostapd` (`[REF NÃO VERIFICADA — código proprietário Qualcomm QSDK SPF-12.x não publicado em fonte aberta]`), protegidas por `ark_has_qca_wifi` e `ark_qca_coldboot_busy`. Já `wpa_group_rekey=0` desabilita a re-geração periódica da chave de grupo GTK (padrão upstream `86400` s em `w1.fi/cgit/hostap/plain/hostapd/hostapd.conf:L2036-L2039` e `config_file.c:L3034-L3036`).
- **Sugestão (`L4-P2-03`):** Descobrir dinamicamente o VAP 6 GHz via `/sys/class/net` ou `uci show wireless` vinculado a `$r6`, capturar valores anteriores em `saved_*` e evitar `wpa_group_rekey=0` (preferir `86400` s):
  ```sh
  # Antes (wifi.sh:L322, L340-L344)
  		uci -q set "wireless.$iface.wpa_group_rekey=0"
  ...
  		for vap6 in ath2 wifi2_ap; do
  			if [ -d "/sys/class/net/$vap6" ]; then
  				cfg80211tool "$vap6" enable_fils 1 20 >/dev/null 2>&1 || true
  			fi
  		done
  # Depois
  		uci -q set "wireless.$iface.wpa_group_rekey=86400"
  ...
  		for vap6 in $(iwconfig 2>/dev/null | awk '/^[a-zA-Z0-9_-]+/ {print $1}') ath2 wifi2_ap; do
  			[ -d "/sys/class/net/$vap6" ] || continue
  			case "$vap6" in ath2*|${r6}*) cfg80211tool "$vap6" enable_fils 1 20 >/dev/null 2>&1 || true ;; esac
  		done
  ```
  - *Impacto:* Preserva rotação diária de GTK e aplica FILS mesmo quando o VAP 6 GHz não se chama literalmente `ath2`.

---

### `wifi_enhancer_cleanup_lock()` (`root/usr/lib/ark/modules/wifi.sh:L348-L355`) — Nota: B
- **O que faz e papel arquitetural:** Remove `/tmp/ark_wifi_enhancer.lock` e restaura o `trap` do mutation lock (ou limpa `EXIT INT TERM`).
- **Contrato / forma correta de chamar:** Sem argumentos. Deve ser chamada antes de todo `return` em `wifi_enhancer_run_upgrade()`.
- **Chamadores reais e ordem:** `wifi_enhancer_run_upgrade()` (`wifi.sh:L377,L395,L400,L417,L429,L435,L457,L468,L482`).
- **Auditoria de engenharia:** POSIX ok. **Bug de interação com subshell background (`L4-P0-05`):** como `wifi_enhancer_run_upgrade` é iniciada em background por `handle_wifi` (`L2592`: `(wifi_enhancer_run_upgrade) >/dev/null 2>&1 &`), o subshell herda `_ark_has_mut_lock=1` do pai `equipe-dashboard-control`. Ao chamar `ark_restore_mutation_trap` (`common.sh:L3564-L3567`), o subshell reinstala `trap 'ark_release_mutation_lock' EXIT`; quando o subshell termina, `ark_release_mutation_lock()` (`common.sh:L3542`) roda `ark_invalidate_caches` (inofensivo para o lock porque compara `$owner_pid = $$` e o `$$` no subshell é igual ao do pai em BusyBox `ash`!!). **ALERTA CRÍTICO DE `$$` EM SUBSHELL:** em POSIX/BusyBox `ash`, `$$` dentro de `( ... ) &` **retorna o PID do processo PAI**, NÃO do subshell! Se o pai saiu e o SO/kernel reutilizar o PID ou se outro comando estiver rodando, a comparação `owner_pid = $$` e o `echo "$$" > "$lock_file"` (`L367`) gravam o PID do **processo pai já encerrado** em `/tmp/ark_wifi_enhancer.lock`! Assim `kill -0 "$pid"` (`L363`) falha imediatamente e o lock de exclusão mútua do Wi-Fi Enhancer **NUNCA impede duas execuções simultâneas**!
- **Confronto com upstream:** Especificação POSIX Shell Command Language §2.5.2 (`Special Parameters`): `"$$"` expande para o ID de processo do shell invocador, e **não muda em subshells** `( ... ) &` (https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html#tag_18_05_02).
- **Sugestão (`L4-P0-05`):** Zerar `_ark_has_mut_lock=0` ao entrar no worker em background, usar `mkdir` atômico para o lock e obter o PID real do subshell via `sh -c 'echo "$$"'` (ou `exec sh -c ...` no dispatcher):
  ```sh
  # Antes (wifi.sh:L2592 e L367)
  (wifi_enhancer_run_upgrade) >/dev/null 2>&1 &
  ...
  echo "$$" > "$lock_file"
  # Depois (L2592: lançar processo próprio para $$ ser o PID real, sem herdar _ark_has_mut_lock)
  _ark_has_mut_lock=0 sh -c '. "${ARK_LIB_DIR:-/usr/lib/ark}/modules/wifi.sh"; wifi_enhancer_run_upgrade' </dev/null >/dev/null 2>&1 &
  ```
  - *Impacto:* Corrige a falha total do lock de exclusão mútua do Wi-Fi Enhancer e impede que o trap do worker mexa no mutation lock do pai.

---

### `wifi_enhancer_run_upgrade()` (`root/usr/lib/ark/modules/wifi.sh:L357-L484`) — Nota: D
- **O que faz e papel arquitetural:** Executa em 7 estágios o upgrade do daemon Wi-Fi compacto (`wpad-basic*`) para a versão completa (`wpad-mbedtls`) com suporte a 802.11v WNM, ou apenas calibra roaming em Qualcomm QSDK.
- **Contrato / forma correta de chamar:** Sem argumentos. Chamada em background por `handle_wifi wifi-enhancer-upgrade` (`L2592`). Requer `common.sh` (`ark_has_qca_wifi`, `ark_has_apk`, `ark_has_opkg`), conectividade WAN e acesso de escrita a `/etc/apk/world` ou `/usr/lib/opkg`. Escreve progresso em `/tmp/ark_wifi_enhancer.status` e logs em `/tmp/ark_enhancer_{apk,opkg}.log`. Retorna `0` em sucesso, `1` em falha/lock ocupado.
- **Chamadores reais e ordem:** `wifi.sh:L2592` (`handle_wifi › wifi-enhancer-upgrade`) <- `src/modules/wifi.js:L2505`.
- **Auditoria de engenharia:** Múltiplos defeitos graves (**P0 — `L4-P0-05`**):
  1. **Lock completamente quebrado (`L361-L368`):** (a) TOCTOU não-atômico (`[ -f ]` seguido de `echo >`); (b) como roda em subshell `(wifi_enhancer_run_upgrade) &`, `$$` é o PID do pai `equipe-dashboard-control` que encerra em milissegundos -> `kill -0 "$pid"` falha e permite múltiplos `apk add`/`opkg install` simultâneos; (c) herda `_ark_has_mut_lock=1` e o `trap` (`L368`) chama `ark_release_mutation_lock`.
  2. **Corrupção de `/etc/apk/world` antes do `apk update` (`L425-L431`):** `sed -i -E '/^wpad-basic/d' /etc/apk/world` remove o pacote de Wi-Fi da lista `world` **antes** de verificar se `apk update` funcionou. Se o repositório estiver offline/falhar em `L427`, `wpad-basic-*` permanece removido de `/etc/apk/world` (próximo `apk fix`/`apk upgrade` desinstala o Wi-Fi!).
  3. **Conflito de pacote não tratado em `opkg` e ausência de rollback (`L448-L459`):** em `opkg`, `wpad-mbedtls` declara `CONFLICTS` com todos os `HOSTAPD_PROVIDERS` e `SUPPLICANT_PROVIDERS` (incluindo `wpad-basic-mbedtls`/`wpad-basic-wolfssl`/`wpad-basic-openssl`). `opkg install --force-overwrite` apenas ignora colisão de arquivos, não `Conflicts:`, falhando na instalação sem primeiro executar `opkg remove` (ou baixar o `.ipk` antes de remover para não ficar sem Wi-Fi sem internet!). E quando falha (`L454-L459`), o rollback só tem `if ark_has_apk; then apk add wpad-basic-mbedtls`, **não fazendo nada em `opkg`** apesar da mensagem dizer `"Rollback de protecao executado"`, e em `apk` hardcodeia `wpad-basic-mbedtls` mesmo se o roteador usasse `wpad-basic-openssl`/`wolfssl`.
  4. **Stage 5 `VERIFYING` é falso-positivo (`L461-L470`):** anuncia `"Validando integridade do binario hostapd e suporte a WNM..."`, mas testa apenas `[ ! -x /usr/sbin/hostapd ]`, sem checar `ark_hostapd_has_wnm` nem se o `wpad` realmente foi atualizado.
  5. **Branch QCA não recarrega Wi-Fi (`L373-L379`):** aplica mudanças UCI via `wifi_qca_apply_roaming_tuning`, marca `COMPLETED`, e nunca aplica `wifi reload` (quando fora do coldboot), deixando UCI desincronizado do `qca-hostapd` rodando.
  6. **Permissões/tmp:** grava logs fixos em `/tmp/ark_enhancer_{apk,opkg}.log` sem `mktemp` ou checagem de symlink.
- **Confronto com upstream:** Em OpenWrt `openwrt-24.10` (`package/network/services/hostapd/Makefile:L271-L272`) e `openwrt-25.12` (`Makefile:L278-L279`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/hostapd/Makefile), `Package/wpad/Default` define `PROVIDES:=hostapd wpa-supplicant` e `CONFLICTS:=$(HOSTAPD_PROVIDERS) $(SUPPLICANT_PROVIDERS)`. O procedimento seguro documentado no OpenWrt (https://openwrt.org/docs/guide-user/network/wifi/basic) para trocar `wpad-basic-*` por `wpad-mbedtls` em `opkg` é: baixar primeiro com `opkg download wpad-mbedtls` (ou validar cache), remover o pacote antigo capturado dinamicamente (`old_wpad`), instalar o `.ipk` local e, se falhar, restaurar `old_wpad`; em `apk`, usar `apk del "$old_wpad" && apk add wpad-mbedtls` (ou `apk add --simulate` antes de alterar `/etc/apk/world` — guardrail AL-ARK-015).
- **Sugestão (`L4-P0-05`):**
  ```sh
  # Antes (wifi.sh:L425-L459)
  	if ark_has_apk; then
  		sed -i -E '/^wpad-basic/d' /etc/apk/world 2>/dev/null || true
  		if ! apk update >/tmp/ark_enhancer_apk.log 2>&1; then ... return 1; fi
  	...
  	if ark_has_apk; then
  		if apk add wpad-mbedtls >>/tmp/ark_enhancer_apk.log 2>&1; then install_ok=1; fi
  	elif ark_has_opkg; then
  		if opkg install --force-overwrite wpad-mbedtls >>/tmp/ark_enhancer_opkg.log 2>&1; then install_ok=1; fi
  	fi
  # Depois
  	local old_wpad=""
  	if ark_has_apk; then
  		old_wpad="$(apk info 2>/dev/null | grep -E '^wpad-basic' | head -n 1)"
  		if ! apk update >/tmp/ark_enhancer_apk.log 2>&1; then ... return 1; fi
  		if ! apk add --simulate wpad-mbedtls >>/tmp/ark_enhancer_apk.log 2>&1; then
  			# Testa substituição atômica sem corromper world antes
  			if [ -n "$old_wpad" ] && apk add --simulate "!$old_wpad" wpad-mbedtls >>/tmp/ark_enhancer_apk.log 2>&1; then
  				apk del "$old_wpad" >>/tmp/ark_enhancer_apk.log 2>&1 && apk add wpad-mbedtls >>/tmp/ark_enhancer_apk.log 2>&1 && install_ok=1
  			fi
  		else
  			apk add wpad-mbedtls >>/tmp/ark_enhancer_apk.log 2>&1 && install_ok=1
  		fi
  		if [ "$install_ok" = "0" ] && [ -n "$old_wpad" ]; then
  			apk add "$old_wpad" >/dev/null 2>&1 || true
  		fi
  	elif ark_has_opkg; then
  		old_wpad="$(opkg list-installed 2>/dev/null | awk '/^wpad-basic/{print $1; exit}')"
  		if ! opkg update >/tmp/ark_enhancer_opkg.log 2>&1; then ... return 1; fi
  		mkdir -p /tmp/ark_wpad_dl && (cd /tmp/ark_wpad_dl && opkg download wpad-mbedtls) >>/tmp/ark_enhancer_opkg.log 2>&1
  		if ls /tmp/ark_wpad_dl/wpad-mbedtls_*.ipk >/dev/null 2>&1; then
  			[ -n "$old_wpad" ] && opkg remove "$old_wpad" >>/tmp/ark_enhancer_opkg.log 2>&1 || true
  			if opkg install /tmp/ark_wpad_dl/wpad-mbedtls_*.ipk >>/tmp/ark_enhancer_opkg.log 2>&1; then
  				install_ok=1
  			elif [ -n "$old_wpad" ]; then
  				opkg install "$old_wpad" >>/tmp/ark_enhancer_opkg.log 2>&1 || true
  			fi
  		fi
  		rm -rf /tmp/ark_wpad_dl
  	fi
  ```
  E no Stage 5 (`L465`), validar também `ark_hostapd_has_wnm`.
  - *Impacto:* Evita perda permanente de Wi-Fi (soft-brick wireless) em falha de rede/conflito `apk`/`opkg` e corrige falha de exclusão mútua do lock.

---

### `wifi_mlo_status()` (`root/usr/lib/ark/modules/wifi.sh:L486-L513`) — Nota: C
- **O que faz e papel arquitetural:** Reporta em JSON se o hardware suporta Wi-Fi 7 MLO (`supported`), se há uma seção `wifi-mld` ativa (`enabled`), e seus campos `ssid`, `mode`, `encryption`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`json_escape`), `uci`, `iw`. Readonly (`*-status`). Saída JSON em stdout; exit `0`.
- **Chamadores reais e ordem:** `handle_wifi` `wifi-mlo-status` (`wifi.sh:L2596`). (Obs.: não há chamador direto em `src/modules/wifi.js` por nome de string — verificar se é exposto via API de status agregada ou CLI).
- **Auditoria de engenharia:** POSIX ok; `json_escape` corretamente aplicado em `L510-L512`. **Defeitos (`L4-P2-02` e `L4-P0-06`):**
  1. `L493`: `grep -qE '=wifi-mld$' /etc/config/wireless` **nunca casa** com `/etc/config/wireless` no disco (onde seções são escritas como `config wifi-mld 'mld0'`, e não `wireless.mld0=wifi-mld` que é saída de `uci show`).
  2. `L497-L505`: só reconhece `=wifi-mld$` (esquema proprietário QSDK) e **não detecta** MLO nativo do OpenWrt 25.12/main (`wireless.<iface>.mlo='1'`), reportando `"enabled": false` mesmo quando MLO upstream estiver ativo.
  3. `L489`: escrita direta não-atômica em `/tmp/ark-iw-info.cache` sem proteção contra symlink.
- **Confronto com upstream:** Em OpenWrt 25.12 (`package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json:L711-L714`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json) e `main` (`L731-L734`), MLO é configurado por `option mlo '1'` em `config wifi-iface` (sem `config wifi-mld`).
- **Sugestão (`L4-P2-02`):** Corrigir `grep` de `wifi-mld` para `grep -qE "^[[:space:]]*config[[:space:]]+wifi-mld([[:space:]]|$)"` e detectar também `option mlo '1'` em `wifi-iface` para ambientes mac80211 25.12+:
  ```sh
  # Antes (wifi.sh:L493-L505)
  	   grep -qE '=wifi-mld$' /etc/config/wireless 2>/dev/null; then
  ...
  	for s in $(uci -q show wireless | grep -E "=wifi-mld$" | cut -d. -f2 | cut -d= -f1); do
  # Depois
  	   grep -qE '^[[:space:]]*config[[:space:]]+wifi-mld([[:space:]]|$)' /etc/config/wireless 2>/dev/null; then
  		sup_mlo=1
  	fi
  	# Detecta tanto wifi-mld (QSDK) quanto option mlo '1' (OpenWrt 25.12+ mac80211)
  	for s in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-mld$/\1/p'); do
  		...
  	done
  	if [ "$en_mlo" = "0" ]; then
  		for s in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
  			[ "$(uci -q get "wireless.$s.mlo")" = "1" ] && [ "$(uci -q get "wireless.$s.disabled")" != "1" ] || continue
  			en_mlo=1; mlo_ssid="$(uci -q get "wireless.$s.ssid" || true)"; mlo_mode="$(uci -q get "wireless.$s.mode" || echo ap)"; mlo_enc="$(uci -q get "wireless.$s.encryption" || echo sae)"; break
  		done
  	fi
  ```
  - *Impacto:* Corrige falso negativo de status MLO no OpenWrt 25.12+ e bug de regex em `/etc/config/wireless`.

---

### `wifi_mlo_toggle()` (`root/usr/lib/ark/modules/wifi.sh:L515-L586`) — Nota: D
- **O que faz e papel arquitetural:** Ativa ou desativa Multi-Link Operation (Wi-Fi 7 MLO), bloqueando múltiplos VAPs em Qualcomm QSDK (`mlo_mbssid=0`), criando seção `wireless.mld0=wifi-mld`, associando interfaces AP `EHT*` a `mld0` e forçando WPA3-SAE (`ieee80211w=2`).
- **Contrato / forma correta de chamar:** `$1` = `1|on|enable` (padrão `1`) ou qualquer outro valor para desabilitar (`0`). Requer `common.sh` (`ark_has_qca_wifi`, `ark_qca_coldboot_busy`, `ark_invalidate_caches`). Deve rodar sob `ark_mutation.lock`. Imprime `enabled` ou `disabled`; retorna `2` se bloqueado em QSDK multi-VAP, `0` caso contrário.
- **Chamadores reais e ordem:** `wifi.sh:L2599` (`handle_wifi › wifi-mlo-toggle "$2"`) <- `src/modules/wifi.js:L2105` (`['wifi-mlo-toggle', desired ? '1' : '0']`).
- **Auditoria de engenharia:** POSIX: variáveis `$iface` sem aspas em `L551,L553,L554,L558,L559,L563,L564,L578` (`SC2086`). **Defeitos críticos (`L4-P0-06`):**
  1. **Esquema UCI errado para OpenWrt mac80211 (`L541-L558`):** Cria `config wifi-mld 'mld0'`, `option eht_t2lmnegosupport '1'` e `wireless.$iface.mld='mld0'`. Esses nomes pertencem exclusivamente ao **Qualcomm QSDK**; no OpenWrt upstream 24.10 e 25.12 (`wifi-scripts`), `wifi-mld`, `mld` e `eht_t2lmnegosupport` **não existem** (em 25.12 `validate.uc:L87` registra `mld is not present in the schema` e ignora tudo!). Logo, em hardware OpenWrt Wi-Fi 7 (`mt7996`, `ath12k`), `wifi_mlo_toggle 1` **não ativa MLO**.
  2. **Destruição irreversível da criptografia do usuário (`L559-L566` vs `L576-L584`):** Ao habilitar MLO, altera `wireless.$iface.encryption='sae'` e `ieee80211w='2'` em toda interface AP de rádio `EHT*` **sem salvar os valores anteriores em `saved_*`**. Ao desligar MLO (`L576-L584`), apenas deleta `wireless.$iface.mld` e desliga `mld0`, deixando o Wi-Fi permanentemente travado em WPA3-only (`sae` + `ieee80211w=2`), derrubando todos os dispositivos WPA2/IoT do usuário!
  3. **Em Qualcomm QSDK, `mld0` é criado SEM senha (`key`) (`L541-L547`):** define `wireless.mld0.encryption='sae'` e `ssid='ARK_MLO_...'`, mas nunca define `wireless.mld0.key` (nem copia a senha da interface principal), resultando em MLD SAE sem passphrase.
  4. **Não chama `_ark_wifi_resync_aql`** após `wifi reload` (`L572,L582`).
  5. **Ponto positivo verificado:** A blindagem QSDK multi-VAP (`L523-L540`, DNR-05 `mlo_mbssid=0`) e a guarda `ark_qca_coldboot_busy` (`L571,L581`) são bem construídas e evitam kernel panic no QCN9224.
- **Confronto com upstream:** Em OpenWrt `openwrt-25.12` (`package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json:L711-L714`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json) e `main` (`usr/share/ucode/wifi/ap.uc:L726-L731`, `usr/share/ucode/wifi/iface.uc:L29-L44`, https://raw.githubusercontent.com/openwrt/openwrt/main/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/ap.uc), MLO mac80211 usa `option mlo '1'` diretamente em `wifi-iface` (e o próprio `ap.uc` trata a compatibilidade RSNO2/SAE conforme IEEE 802.11be-2024 §12.6.2).
- **Sugestão (`L4-P0-06`):** Ramificar por driver (`ark_has_qca_wifi` -> esquema `wifi-mld` copiando `key` do AP principal; mac80211 OpenWrt 25.12+ -> `option mlo '1'`) e salvar/restaurar `saved_mlo_enc_<iface>` e `saved_mlo_11w_<iface>` em `equipe_dashboard.wifi`:
  ```sh
  # Antes (wifi.sh:L541-L569, L576-L580)
  		if [ "$(uci -q get wireless.$mld_sec)" != "wifi-mld" ]; then
  			uci -q set wireless.$mld_sec=wifi-mld
  			uci -q set wireless.$mld_sec.encryption='sae'
  			...
  		fi
  		...
  		uci -q set wireless.$iface.mld="$mld_sec"
  		uci -q set wireless.$iface.encryption='sae'
  		uci -q set wireless.$iface.ieee80211w='2'
  # Depois (conceitual com preservação de estado)
  		uci -q set equipe_dashboard.wifi=settings
  		if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
  			local _mld_key=""
  			_mld_key="$(uci -q get wireless.wifi0_ap.key || uci -q get wireless.default_radio0.key || true)"
  			[ -n "$_mld_key" ] || { echo "Defina uma senha Wi-Fi antes de ativar MLO." >&2; return 2; }
  			if [ "$(uci -q get "wireless.$mld_sec")" != "wifi-mld" ]; then
  				uci -q set "wireless.$mld_sec=wifi-mld"
  				uci -q set "wireless.$mld_sec.mode=ap"
  				uci -q set "wireless.$mld_sec.encryption=sae"
  				uci -q set "wireless.$mld_sec.key=$_mld_key"
  				uci -q set "wireless.$mld_sec.eht_t2lmnegosupport=1"
  				uci -q set "wireless.$mld_sec.ssid=ARK_MLO_$(uci -q get system.@system[0].hostname 2>/dev/null || echo 7)"
  			fi
  			uci -q set "wireless.$mld_sec.disabled=0"
  		fi
  		# Em cada iface EHT* elegível: salvar estado prévio antes de alterar
  		if [ -z "$(uci -q get "equipe_dashboard.wifi.saved_mlo_enc_${iface}")" ]; then
  			uci -q set "equipe_dashboard.wifi.saved_mlo_enc_${iface}=${_if_enc:-__unset__}"
  			uci -q set "equipe_dashboard.wifi.saved_mlo_11w_${iface}=$(uci -q get "wireless.$iface.ieee80211w" || echo __unset__)"
  		fi
  		if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
  			uci -q set "wireless.$iface.mld=$mld_sec"
  		else
  			uci -q set "wireless.$iface.mlo=1"
  		fi
  		# E no ramo disable: deletar wireless.$iface.mlo / mld e restaurar saved_mlo_enc_* / saved_mlo_11w_*!
  ```
  - *Impacto:* Faz o MLO funcionar de fato no OpenWrt 25.12+ mac80211, corrige `mld0` sem senha no QSDK e evita quebra irreversível de dispositivos WPA2 ao desativar MLO.

---

### `handle_wifi()` (`root/usr/lib/ark/modules/wifi.sh:L588-L2602`) — Nota Geral: C
- **O que faz e papel arquitetural:** Dispatcher monolítico de 2015 linhas com 33 ramos `case` para todas as ações RPC/CLI de Wi-Fi (`wifi*`, `channels`, `country`).
- **Contrato / forma correta de chamar:** `$1` = nome da ação; `$2..$N` = argumentos específicos do ramo. Invocada por `root/usr/sbin/equipe-dashboard-control:L302-L305` (padrão `wifi*|channels|country`), que já carregou `common.sh`, `logging.sh`, `validation.sh` e adquiriu `ark_mutation.lock` para ações não-readonly.
- **Chamadores reais e ordem:** `equipe-dashboard-control:L304`, `wifi.sh:L106,L115,L120,L123,L476`, `ezsetup.sh:L385,L2455,L2534`.
- **Auditoria de engenharia (estrutural da função):**
  1. **Ausência de ramo `*)` (`L2601`):** como `equipe-dashboard-control:L302` despacha qualquer `wifi*` para `handle_wifi`, uma ação inexistente (ex. `wifi-typo`) cai fora do `case` sem erro e retorna `exit 0` silenciosamente (`L4-P2-06`).
  2. **Uso sistemático de `exit 2`/`exit 3` em vez de `return` (`L593,L597,L616,...`):** quando `handle_wifi` é chamada de dentro de outro módulo (`ezsetup.sh`, `wifi_auto_enable_mesh_optimizations`), um erro encerra o processo inteiro (pulando limpezas intermediárias se fora de subshell).
  3. **Nenhuma variável `local` em toda `handle_wifi()` (`L588-L2602`):** centenas de variáveis (`radio2`, `radio5`, `sections`, `iface`, `state`, `mode`) são globais — chamadas reentrantes (`wifi-mesh-set` -> `wifi_auto_enable_mesh_optimizations` -> `handle_wifi`) sobrescrevem variáveis do chamador (`L4-P2-08`).
- **Confronto com upstream:** Em OpenWrt/BusyBox `ash`, variáveis não declaradas como `local` em funções compartilham o escopo global do shell.
- **Sugestão:** Adicionar ramo `*)` explícito ao final do `case`, declarar variáveis `local` por handler (ou extrair ramos longos para funções dedicadas com `local`) e padronizar `return` em vez de `exit`:
  ```sh
  # Antes (wifi.sh:L2598-L2602)
  	wifi-mlo-toggle)
  		wifi_mlo_toggle "$2"
  		;;
  	esac
  }
  # Depois
  	wifi-mlo-toggle)
  		wifi_mlo_toggle "$2"
  		;;
  	*)
  		echo "Acao Wi-Fi desconhecida: $1" >&2
  		return 1
  		;;
  	esac
  }
  ```

Abaixo, a **sub-ficha obrigatória de cada um dos 10 ramos** da faixa `L590–L1470`:

---

#### `handle_wifi › wifi` (`root/usr/lib/ark/modules/wifi.sh:L590-L605`) — Nota: B
- **O que faz e papel arquitetural:** Altera rapidamente a senha (`key`) de todas as interfaces AP da rede `"main"` ou `"guest"`.
- **Contrato / forma correta de chamar:** `$1="wifi"`, `$2="main"|"guest"`, `$3=<password>` (8–63 chars sem caracteres de controle). Requer `ark_mutation.lock` (adquirido pelo dispatcher). Saída: `ok`; exit `0` ou `2`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L170` (`['wifi', kind, password]`) — ordem e tipo corretos.
- **Auditoria de engenharia:** POSIX ok (`${#password}` em BusyBox ash mede bytes; atenção: senhas WPA2/3 UTF-8 multibyte podem ter <=63 chars mas >63 bytes, embora IEEE 802.11 limite a 63 octetos ASCII). Segurança: bloqueia caracteres de controle (`[[:cntrl:]]`), mas não rejeita se a rede estiver em `encryption=none` (grava `key` ociosa) e não atualiza `sae_password` caso exista na seção (ao contrário de `wifi-settings:L846`!). Também sofre o efeito colateral de `wifi_get_ap_sections main` incluir `extra_*` na LAN (altera a senha de redes extras sem avisar). Não resincroniza AQL após `wifi reload`.
- **Confronto com upstream:** `hostapd.conf` (`w1.fi/cgit/hostap/plain/hostapd/hostapd.conf`) e `owrt2410_hostapd.sh:L715-L740,L1445` usam `wireless.<sec>.key` (8–63 ASCII ou 64 hex PSK) para `psk2`/`sae-mixed`/`sae`, mas quando `sae_password` está presente em configurações customizadas, `key` sozinho não a atualiza. `wifi reload` (L603) aplica corretamente sem derrubar rádios inalterados.
- **Sugestão:** Sincronizar `sae_password` se existente e usar `valid_wifi_password` (já disponível em `validation.sh:L120`), além de corrigir `wifi_get_ap_sections main`:
  ```sh
  # Antes (wifi.sh:L599-L601)
  		for section in $sections; do
  			uci -q set "wireless.$section.key=$password"
  		done
  # Depois
  		for section in $sections; do
  			uci -q set "wireless.$section.key=$password"
  			[ -n "$(uci -q get "wireless.$section.sae_password")" ] && uci -q set "wireless.$section.sae_password=$password"
  		done
  ```
  - *Impacto:* Evita divergência entre `key` e `sae_password` e impede sobrescrever senhas de redes `extra_*`.

---

#### `handle_wifi › wifi-toggle` (`root/usr/lib/ark/modules/wifi.sh:L606-L660`) — Nota: D
- **O que faz e papel arquitetural:** Liga (`1`) ou desliga (`0`) a rede principal (`main`, incluindo todos os `wifi-device` e gravando `equipe_dashboard.main.wifi_user_disabled`), visitante (`guest`, incluindo `dhcp.guest.ignore`) ou rede adicional (`extra_*`).
- **Contrato / forma correta de chamar:** `$1="wifi-toggle"`, `$2="main"|"guest"|<extra_id>`, `$3="1"|"0"` (padrão `1`). Requer `ark_mutation.lock`. Saída: `ok`; exit `0` ou `2`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L340` (`['wifi-toggle', kind, desired ? '1' : '0']`) — ordem e tipo corretos.
- **Auditoria de engenharia:**
  1. **Injeção de ERE (`L614-L616` — `L4-P0-02`):** `$wifi_kind` não é validado antes de `grep -E "^(extra_)?${clean_prefix}"`. Um valor como `.*` ou `default` casa todas as seções `wifi-iface` (inclusive `default_radio*`, `guest_*`, `mesh`), permitindo desativar/ativar interfaces fora do alvo. Mesmo um nome legítimo `iot` casa tanto `extra_iot_r0` quanto `extra_iot2_r0` (sem delimitador `(_r[0-9]+)?$`).
  2. **Detecção de SAE incompatível com `apk` (`L620-L623` — `L4-P1-03`):** usa `opkg list-installed | grep -q "^wpad-basic -"` — quebrada no OpenWrt 25.12 (`apk-tools`, onde `opkg` não existe).
  3. **Ligando `guest` ou `extra_*` religa TODOS os rádios físicos (`L630-L632`):** ao ligar apenas a rede visitante ou extra (`desired_state=1`), o loop `L630-L632` define `disabled=0` em **todos** os `wifi-device`, mesmo se o usuário tiver desligado propositalmente o rádio 2.4 GHz ou 6 GHz (`wifi-settings enable_2g=0`) ou a rede `main`!
  4. **Ordem correta AL-ARK-021:** L627 grava `wifi_user_disabled='0'` e faz `uci commit equipe_dashboard` **antes** de religar os rádios e chamar `wifi reload` (correto conforme AL-ARK-021!).
  5. **Segurança 6 GHz (`L636-L639`):** se `has_sae=0` (em `wpad-basic` legado), rebaixa `sae` -> `psk2` mesmo em interface 6 GHz (onde `psk2` é inválido por IEEE 802.11ax 6 GHz).
- **Confronto com upstream:** Em OpenWrt 24.10/25.12 (`package/network/services/hostapd/Makefile:L133,L354-L363`), `wpad-basic-mbedtls` já compila `CONFIG_SAE=y`, ao passo que `wpad-basic` (sem sufixo TLS) não tem SAE; no OpenWrt 25.12 o gerenciador é `apk` (`apk list -I`). Em 6 GHz (`owrt2512_iface.uc:L71-L72`), `psk2` é rejeitado/remapeado para `sae`.
- **Sugestão (`L4-P0-02`, `L4-P1-03`):** Validar `clean_prefix` estritamente como `^[a-zA-Z0-9_-]+$` e ancorar o match; suportar `apk` na detecção de SAE; e só religar todos os rádios físicos quando `wifi_kind=main`:
  ```sh
  # Antes (wifi.sh:L614-L623)
  				clean_prefix="$(printf '%s' "$wifi_kind" | sed 's/^extra_//')"
  				sections="$(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1 | grep -E "^(extra_)?${clean_prefix}")"
  ...
  		has_sae=1
  		if opkg list-installed 2>/dev/null | grep -q "^wpad-basic -"; then has_sae=0; fi
  # Depois
  				clean_prefix="$(printf '%s' "$wifi_kind" | sed 's/^extra_//')"
  				printf '%s' "$clean_prefix" | grep -Eq '^[a-zA-Z0-9_-]+$' || { echo 'Identificador invalido' >&2; return 2; }
  				sections="$(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p' | grep -E "^(extra_)?${clean_prefix}(_r[0-9]+)?$")"
  ...
  		has_sae=1
  		if ark_has_apk; then
  			apk info 2>/dev/null | grep -qx 'wpad-basic' && has_sae=0
  		elif ark_has_opkg; then
  			opkg list-installed 2>/dev/null | grep -q '^wpad-basic -' && has_sae=0
  		fi
  ```
  - *Impacto:* Fecha injeção de regex em nomes de rede e restaura paridade `apk`/`opkg` no OpenWrt 25.12.

---

#### `handle_wifi › wifi-settings` (`root/usr/lib/ark/modules/wifi.sh:L661-L912`) — Nota: D
- **O que faz e papel arquitetural:** Edição completa de configurações de uma rede Wi-Fi (`main`, `guest` ou `extra_*`): SSID unificado ou dividido (`split`), senha, criptografia unificada ou por banda (`split_enc`), visibilidade (`hidden`), habilitação por banda (`enable_2g/5g/6g`), limites de banda Guest (`guest_download`/`guest_upload`), backup `ez_backup` e sincronização de `usteer`.
- **Contrato / forma correta de chamar:** `$1="wifi-settings"`, `$2="main"|"guest"|<extra_id>`, `$3..$N` = pares `chave=valor` (`ssid`, `ssid2`, `ssid5`, `ssid6`, `password`, `encryption`, `encryption2/5/6`, `split_enc`, `enabled`, `hidden`, `enable_2g/5g/6g`, `split`, `guest_download`, `guest_upload`). Requer `ark_mutation.lock` e `ezsetup.sh`. Saída: `ok`; exit `0`, `2` ou `3`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1027-L1038` — envia exatamente esses pares `chave=valor`. (Nota: em `src/modules/wifi.js:L1029`, para hardware 6 GHz sempre envia `enable_6g=1` quando checkbox 6G está marcada, o que dispara diretamente o bug P0 `L4-P0-03` ao escolher `encryption=none`!).
- **Auditoria de engenharia:** Múltiplos bugs reais:
  1. **Contradição fatal 6 GHz aberta (`L825-L830` vs `L855-L887` — `L4-P0-03`):** Ao escolher `encryption=none` numa rede com 6 GHz, `L828` grava `wireless.$section.disabled=1` e `L829` apaga `key` (deixando `encryption=sae` anterior!), **mas** `L857-L883` logo abaixo executa `enable_6g=1 -> uci set wireless.$section.disabled=0` (ou `enabled=1 -> disabled=0`), reativando imediatamente a interface 6 GHz **sem senha** com `encryption=sae` -> falha no `hostapd` (`SAE_NO_PASSWORD`).
  2. **Mutação cruzada de `dhcp.guest.ignore` para redes `extra_*` (`L899-L900` — `L4-P0-04`):** `allow_toggle` é `1` tanto para `guest` (`L673`) quanto para `extra_*` (`L686`). Assim, desabilitar qualquer rede extra da LAN (`enabled=0`) executa `uci set dhcp.guest.ignore=1` e derruba o DHCP da rede Visitante!
  3. **Injeção de ERE em `wifi_kind` (`L676-L678` — `L4-P0-02`):** Mesmo padrão inseguro `grep -E "^(extra_)?${clean_prefix}"` de `wifi-toggle`.
  4. **Três bugs de estado (`L4-P1-07`):** (a) `L750` faz `uci set equipe_dashboard.main.wifi_user_disabled='0'` mas **nunca** chama `uci commit equipe_dashboard` (só faz commit em `wireless`, `network`, `dhcp`, `firewall` nas `L894-L898`), deixando `wifi_user_disabled=1` no disco! (b) `L680-L685` adiciona forçadamente `extra_${clean_prefix}_r0/r1/r2` mesmo se a rede extra foi criada somente em 5 GHz, e `L754-L784` cria os VAPs extras nos outros rádios; (c) `L780` usa senha padrão hardcoded `'arkrouter0100'` se não houver senha; (d) `L741` ignora validação de senha quando `split_enc=1` e `encryption=none` (global) enquanto `encryption2=psk2`, e permite mudar de `none` para `sae`/`psk2` sem informar `password` (`[ -n "$password" ]`), deixando o AP sem `key`!
  5. **Código morto (`L755-L763`):** após `uci -q get "wireless.$section" >/dev/null 2>&1 && continue`, a seção garantidamente não existe, logo `sec_dev="$(uci -q get "wireless.$section.device")"` (`L756`) é sempre vazio.
  6. **`opkg` only (`L837` — `L4-P1-03`):** ignora `apk` no OpenWrt 25.12.
  7. **`SC2015` em `L885`:** `[ "$enabled" = 1 ] && uci -q set ... || uci -q set ...` — se o primeiro `uci set` falhar, o `||` executa `disabled=1`!
  8. **Ponto positivo:** `ark_usteer_sync_ssids 0` (`L895`) + reload condicional do `usteer` (`L909`) respeita AL-ARK-004 (`local_mode=1` só inclui SSIDs multi-banda).
- **Confronto com upstream:** Em OpenWrt `openwrt-25.12` (`usr/share/ucode/wifi/ap.uc:L65-L70`, https://raw.githubusercontent.com/openwrt/openwrt/main/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/ap.uc), um BSS `sae` sem senha retorna `SAE_NO_PASSWORD` e aborta a criação do BSS. Em `24.10` (`owrt2410_hostapd.sh:L715-L740`), 6 GHz sem OWE e sem `key` também falha ao subir no `hostapd`.
- **Sugestão (`L4-P0-03`, `L4-P0-04`, `L4-P1-07`):**
  ```sh
  # 1. Rastreie force_disable_6g na L825-L830 e respeite antes de L855:
  			force_disable_sec=0
  			if [ "$sec_enc" = none ]; then
  				if [ "$is_sec_6g" = 1 ]; then
  					uci -q set "wireless.$section.disabled=1"
  					uci -q delete "wireless.$section.key"
  					force_disable_sec=1
  					...
  			# Antes de L855:
  			if [ "$force_disable_sec" = 1 ]; then
  				uci -q set "wireless.$section.disabled=1"
  			elif [ "$enabled" = 0 ]; then
  				...
  # 2. L895: commitar equipe_dashboard
  		[ "$wifi_kind" = main ] && uci commit equipe_dashboard 2>/dev/null || true
  # 3. L899-L900: restringir dhcp.guest.ignore somente a guest!
  		[ "$wifi_kind" = guest ] && [ "$enabled" = 0 ] && uci -q set dhcp.guest.ignore=1 && uci commit dhcp
  		[ "$wifi_kind" = guest ] && [ "$enabled" = 1 ] && uci -q delete dhcp.guest.ignore && uci commit dhcp
  ```
  - *Impacto:* Corrige crash do `hostapd` em 6 GHz com rede aberta, elimina derrubada acidental do DHCP Guest ao mexer em redes extras e persiste `wifi_user_disabled=0`.

---

#### `handle_wifi › wifi-add` (`root/usr/lib/ark/modules/wifi.sh:L913-L1002`) — Nota: C
- **O que faz e papel arquitetural:** Cria uma nova rede Wi-Fi adicional (`extra_<id>_r0/r1/r2`) na LAN ou rede Visitante, para bandas `both`, `2g`, `5g` ou `6g`, sincronizando `usteer` e recarregando Wi-Fi.
- **Contrato / forma correta de chamar:** `$1="wifi-add"`, `$2=ssid`, `$3=password`, `$4=network` (`lan|guest`), `$5=band_mode` (`both|2g|5g|6g`), `$6=encryption` (`psk2|sae-mixed|sae|none`), `$7=hidden` (`0|1`). Requer `ark_mutation.lock`. Saída: `ok`; exit `0`, `2` ou `3`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L281` (`['wifi-add', name, (enc === 'none' ? '' : pass), netSelect.value, bandSelect.value, enc, (hiddenAddInput.checked ? '1' : '0')]`) — ordem e tipo corretos.
- **Auditoria de engenharia:**
  1. **Sobrescrita silenciosa por colisão de ID (`L930-L938` — `L4-P2-07`):** `id` pega apenas os 8 primeiros caracteres alfanuméricos do SSID (`"Minha Rede 1"` e `"Minha Rede 2"` ambos viram `minhared` -> `extra_minhared_r0`), sobrescrevendo silenciosamente a rede extra anterior sem checar se `wireless.extra_${id}_r0` já existe!
  2. **Permite criar AP criptografado sem senha (`L916` — `L4-P2-07`):** `[ "$new_encryption" = none ] || [ -z "$new_password" ] || valid_wifi_password "$new_password"` aceita `$new_password=""` quando `$new_encryption="sae-mixed"` ou `"sae"`, criando um VAP WPA2/WPA3 sem `key` (que falha ao iniciar no `hostapd`).
  3. **`opkg` only (`L921` — `L4-P1-03`):** ignora `apk` no OpenWrt 25.12.
  4. **6 GHz sem `encryption=none` explícito (`L980-L985`):** se `new_encryption=none` e `band_mode=6g`, cria `wireless.extra_${id}_r2` já `disabled=1` sem `encryption` definida e retorna `ok` para o usuário (experiência enganosa — deveria rejeitar `band_mode=6g` + `encryption=none` com mensagem clara ou configurar `owe`).
  5. **Não faz `uci commit dhcp` (`L934,L998-L999`):** quando `target_network=guest`, `ez_apply_guest_network 1` altera `network`, `dhcp` e `firewall`, mas `L998-L999` só faz commit em `network` e `firewall` — **esquece `uci commit dhcp` e reload de `dnsmasq`/`firewall`**! Se a rede Visitante nunca existia antes, o DHCP/firewall do Guest não entram em vigor!
  6. **Ponto positivo:** Em 6 GHz (`L987-L988`) força corretamente `encryption=sae` e `ieee80211w=2`, e sincroniza `ark_usteer_sync_ssids 0` (`L997`).
- **Confronto com upstream:** `owrt2410_hostapd.sh:L715-L740` e `owrt2512_ap.uc:L69-L70` exigem `key` para `psk2`/`sae`/`sae-mixed`; em 6 GHz (`owrt2512_iface.uc:L71-L72`), rede aberta exige `owe` (RFC 8110 / Wi-Fi 6E).
- **Sugestão (`L4-P2-07`):** Exigir senha quando `new_encryption != none`, desambiguar colisões de `$id` com sufixo numérico e commitar `dhcp` + recarregar `dnsmasq`/`firewall` quando `target_network=guest`:
  ```sh
  # Antes (wifi.sh:L916, L930-L931, L998-L1000)
  		[ "$new_encryption" = none ] || [ -z "$new_password" ] || valid_wifi_password "$new_password" || { echo 'A senha deve ter entre 8 e 63 caracteres' >&2; exit 2; }
  		...
  		id="$(printf '%s' "$new_ssid" | tr -dc '0-9a-zA-Z' | head -c 8 | tr 'A-Z' 'a-z')"
  # Depois
  		if [ "$new_encryption" != none ]; then
  			valid_wifi_password "$new_password" || { echo 'A senha deve ter entre 8 e 63 caracteres' >&2; return 2; }
  		fi
  		id="$(printf '%s' "$new_ssid" | tr -dc '0-9a-zA-Z' | head -c 8 | tr '[:upper:]' '[:lower:]')"
  		[ -n "$id" ] || id="$(date +%s | head -c 8)"
  		base_id="$id"; suffix=2
  		while uci -q get "wireless.extra_${id}_r0" >/dev/null 2>&1 || uci -q get "wireless.extra_${id}_r1" >/dev/null 2>&1 || uci -q get "wireless.extra_${id}_r2" >/dev/null 2>&1; do
  			id="${base_id}${suffix}"; suffix=$((suffix + 1))
  		done
  		...
  		uci commit dhcp 2>/dev/null || true
  ```
  - *Impacto:* Impede sobrescrita de redes extras com prefixos iguais, bloqueia criação de AP WPA sem senha e corrige primeira criação de rede Guest.

---

#### `handle_wifi › wifi-delete` (`root/usr/lib/ark/modules/wifi.sh:L1003-L1016`) — Nota: D
- **O que faz e papel arquitetural:** Remove seções `wifi-iface` de uma rede adicional (`extra_*`), sincroniza `usteer` e dispara `wifi reload`.
- **Contrato / forma correta de chamar:** `$1="wifi-delete"`, `$2=sec_prefix` (ex. `extra_iot` ou `iot`). Requer `ark_mutation.lock`. Saída: `ok`; exit `0` ou `2`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L966` (`['wifi-delete', targetId]`).
- **Auditoria de engenharia (`L4-P0-01` — BUG CRÍTICO DE SEGURANÇA E DESTRUIÇÃO):**
  ```sh
  clean_prefix="$(printf '%s' "$sec_prefix" | sed 's/^extra_//')"
  for s in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
      case "$s" in
          ${sec_prefix}*|extra_${sec_prefix}*|extra_${clean_prefix}*) uci -q delete "wireless.$s" ;;
      esac
  done
  ```
  1. **Expansão de glob não-quotada em `case`:** se `$2` for `*`, `?`, `[a-z]` ou `extra_` (o que torna `clean_prefix=""` -> `extra_*`), o padrão `case` casa e **APAGA TODAS as seções `wifi-iface` do roteador** (principal, visitante, mesh e todas as extras)!
  2. **Sem restrição ao namespace `extra_`:** passar `default_radio0`, `default` ou `wifi0` apaga diretamente a rede principal do roteador (lockout Wi-Fi!).
  3. **Colisão de prefixo:** mesmo com entrada benigna `extra_iot`, o wildcard `*` no final apaga `extra_iot_r0` **e também** `extra_iotcam_r0`!
- **Confronto com upstream:** Em POSIX Shell (`case` pattern matching, IEEE Std 1003.1 §2.9.4.3, https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html#tag_18_09_04_03), expansões de variável sem aspas no padrão `case` são interpretadas como caracteres de glob (`*`, `?`, `[...]`). Além disso, `wifi-add` (`wifi.sh:L937,L955,L974`) gera estritamente seções `extra_<id>_r0`, `extra_<id>_r1`, `extra_<id>_r2`.
- **Sugestão (`L4-P0-01`):** Validar `$clean_prefix` com regex estrita e exigir casamento exato com `extra_<clean_prefix>_r<N>` (ou exatamente `extra_<clean_prefix>`), nunca permitindo apagar seções fora de `extra_*`:
  ```sh
  # Antes (wifi.sh:L1004-L1011)
  		sec_prefix="$2"
  		[ -n "$sec_prefix" ] || { echo 'Identificador invalido' >&2; exit 2; }
  		clean_prefix="$(printf '%s' "$sec_prefix" | sed 's/^extra_//')"
  		for s in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
  			case "$s" in
  				${sec_prefix}*|extra_${sec_prefix}*|extra_${clean_prefix}*) uci -q delete "wireless.$s" ;;
  			esac
  		done
  # Depois
  		sec_prefix="$2"
  		clean_prefix="$(printf '%s' "$sec_prefix" | sed 's/^extra_//')"
  		printf '%s' "$clean_prefix" | grep -Eq '^[a-zA-Z0-9_-]+$' || { echo 'Identificador invalido' >&2; return 2; }
  		for s in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
  			case "$s" in
  				"extra_${clean_prefix}"|"extra_${clean_prefix}_r"[0-9]) uci -q delete "wireless.$s" ;;
  			esac
  		done
  ```
  - *Impacto:* Fecha completamente a destruição acidental/maliciosa de redes principais e colisão de prefixos em redes adicionais.

---

#### `handle_wifi › channels` (`root/usr/lib/ark/modules/wifi.sh:L1017-L1174`) — Nota: C
- **O que faz e papel arquitetural:** Define canais fixos (`fixed|set`) ou modo Auto Inteligente (`auto`) para 2.4 GHz (1/6/11), 5 GHz (UNII-1 36–48 e UNII-3 149–161 sem DFS, rebaixando 160 MHz -> 80 MHz em `auto` ou canais >=132) e 6 GHz (PSC canal 37 em mac80211 ou `acs_6g_only_psc` em QSDK), com watchdog DFS pós-reload e resync de AQL.
- **Contrato / forma correta de chamar:** `$1="channels"`, `$2="fixed"|"set"|"auto"`, e quando `fixed|set`: `$3=ch2`, `$4=ch5`, `$5=ch6` (cada um pode ser `auto`, número de canal ou vazio). Requer `ark_mutation.lock`. Saída: `ok`; exit `0`, `2` ou `3`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1309-L1312` (`['channels', 'set', ch2, ch5, ch6?]`) e `L1392` (`['channels', mode, ch2?, ch5?]`). Ordem e tipos batem (nota: em `L1392` o modo `fixed` não envia `$5=ch6`, aceitável pois `$channel6` fica vazio e preserva 6 GHz).
- **Auditoria de engenharia:**
  1. **Watchdog DFS/CAC quebrado (`L1141-L1170` — `L4-P1-01`):**
     - `max_wait=75` s é insuficiente para **ETSI radar meteorológico** (5600–5650 MHz, canais 120/124/128 ou 160 MHz em 100–128), onde o CAC obrigatório é **600 s (10 minutos)** — após 75 s o watchdog considera o rádio "morto" e rebaixa destrutivamente o `htmode`!
     - `logread | tail -n 30 | grep -q "DFS-CAC-START"` (`L1147`): em roteadores com log ativo (firewall/dnsmasq/usteer/netwatch), 30 linhas rolam em poucos segundos -> `is_dfs_waiting` fica `0` -> o watchdog sai em **15 segundos** (`L1154`) e **derruba até mesmo CAC normal de 60 s** (inclusive no Brasil `BR` em canal 52–64 ou 160 MHz)!
     - `iwinfo | grep -q "Channel: 0 (unknown GHz)"` (`L1150,L1158`) testa globalmente todas as interfaces (uma interface STA desconectada ou 6 GHz pendente dispara falso positivo sobre o 5 GHz).
     - **Hardcode `HE80` no fallback (`L1164`):** rebaixa `VHT160` (Wi-Fi 5!) para `HE80` (Wi-Fi 6!), quebrando o `hostapd` em rádios sem 802.11ax, e rebaixa `EHT160` (Wi-Fi 7) para `HE80` em vez de `EHT80`!
  2. **Omissão de `EHT160` em `fixed|set` com `channel5=auto` (`L1038-L1045` — `L4-P1-05`):** diferente do ramo `auto)` (`L1106`, que trata `EHT160 -> EHT80`), o ramo `fixed|set` com `channel5=auto` só trata `HE160` e `VHT160`, esquecendo `EHT160` (deixa `EHT160` com `acs_exclude_dfs=1` e `channels=36..48,149..161`, impossibilitando 160 MHz não-DFS!).
  3. **Opção UCI `ieee80211h=1` ignorada em OpenWrt 19.07–24.10 (`L1049,L1115` — `L4-P0-07`):** em 19.07–24.10 a opção UCI é `doth` (embora `doth` já tenha padrão `1` em `hostapd.sh:L150`).
  4. **Sem validação dos valores `$channel2`/`$channel5`/`$channel6` (`L1033,L1055,L1084` — `L4-P2-08`):** aceita qualquer string não-vazia em `wireless.*.channel` (sem validar `^[0-9]+$` e faixa da banda).
  5. **Subshell background solta sem lock:** o watchdog de até 75 s (`L1135-L1172`) modifica `/etc/config/wireless` e chama `uci commit wireless` + `wifi reload` **fora do `ark_mutation.lock`** (o pai já saiu e liberou o lock), criando condição de corrida se o usuário fizer outra edição Wi-Fi durante o CAC!
- **Confronto com upstream:**
  - `acs_exclude_dfs=1` e `list channels` -> `chanlist=...` são 100% válidos em OpenWrt 24.10 (`owrt2410_mac80211.sh:L144-L152,L529`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh) e 25.12 (`owrt2512_hostapd.uc:L540,L546`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/hostapd.uc).
  - Canais 5 GHz `>= 132` (UNII-2e alto e UNII-3 149–165) de fato não comportam 160 MHz em `wireless-regdb` `BR` (`5725 - 5850 @ 80`, https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain/db.txt) nem `DE` (`5725 - 5875 @ 80`), logo o ajuste `160 -> 80` em `L1061-L1077` é tecnicamente correto!
  - Em ETSI EN 301 893 / Linux `v6.12` (`drivers/net/wireless/ath/ath11k/reg.c:L18-L20,L593`, `ath12k/reg.c:L17-L19,L579`, `net/wireless/chan.c:L1128-L1181`, https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/wireless/chan.c?h=v6.12), canais que tocam 5590/5600–5650 MHz exigem `dfs_cac_ms = 600000` (600 s), e o `hostapd` anuncia `cac_time=%ds` na própria linha `DFS-CAC-START` (`src/ap/dfs.c:L904-L905`, https://w1.fi/cgit/hostap/plain/src/ap/dfs.c).
  - Canal 37 em 6 GHz (6135 MHz) é um canal PSC válido no 1º bloco de 160/320 MHz (`idx=31` para `EHT320` em `owrt2410_mac80211.sh:L303`).
- **Sugestão (`L4-P1-01`, `L4-P1-05`, `L4-P2-08`):**
  1. Validar canais (`auto` ou inteiro na faixa válida da banda).
  2. Incluir `EHT160) uci -q set "wireless.$radio5.htmode=EHT80" ;;` em `L1040`.
  3. No watchdog DFS, consultar o estado real via `ubus call hostapd.<ifname> get_status` (que retorna `"state":"DFS"` e `cac_time_left_seconds`!) ou parsear `cac_time=` do `logread | tail -n 200`, e no fallback preservar o prefixo (`EHT160->EHT80`, `HE160->HE80`, `VHT160->VHT80`):
  ```sh
  # Antes (wifi.sh:L1162-L1165)
  					cur_ht="$(uci -q get "wireless.$r.htmode")"
  					case "$cur_ht" in
  						*160) uci -q set "wireless.$r.htmode=HE80" ;;
  					esac
  # Depois
  					cur_ht="$(uci -q get "wireless.$r.htmode")"
  					case "$cur_ht" in
  						EHT160) uci -q set "wireless.$r.htmode=EHT80" ;;
  						HE160)  uci -q set "wireless.$r.htmode=HE80" ;;
  						VHT160) uci -q set "wireless.$r.htmode=VHT80" ;;
  					esac
  ```
  - *Impacto:* Evita aborto prematuro de DFS CAC (60 s e 600 s ETSI) e impede quebrar Wi-Fi 5 GHz em roteadores VHT (Wi-Fi 5) ao reverter 160 MHz.

---

#### `handle_wifi › wifi-width` (`root/usr/lib/ark/modules/wifi.sh:L1175-L1309`) — Nota: C
- **O que faz e papel arquitetural:** Altera a largura de canal (`htmode`) dos rádios 2.4 GHz (20/40 MHz, controlando `noscan`/`ht_coex`/`disablecoext`), 5 GHz (20/40/80/160 MHz, ajustando canal incompatível para 36 em 160 MHz) e 6 GHz (20/40/80/160/320 MHz), recarrega Wi-Fi, roda watchdog DFS e resincroniza AQL.
- **Contrato / forma correta de chamar:** `$1="wifi-width"`, `$2=width2` (`20|40|""`), `$3=width5` (`20|40|80|160|""`), `$4=width6` (`20|40|80|160|320|""`). Requer `ark_mutation.lock`. Saída: `ok`; exit `0`, `2` ou `3`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1626-L1628` (`['wifi-width', w2, w5, w6?]`) — ordem e tipo corretos.
- **Auditoria de engenharia:**
  1. **Dupla reconfiguração redundante com `wifi reconf "$radio"` (`L1264,L1267,L1270` — `L4-P1-02`):** `wifi reconf "$radio5"` executa `ubus call network reload` (que já aplica a mudança somente ao rádio alterado graças a `blob_attr_equal` e `wdev->reconf=true` em `netifd`) e imediatamente executa `ubus call network.wireless reconf '{"device":"radio5"}'`, disparando uma segunda reconfiguração redundante em seguida!
  2. **Watchdog DFS com os mesmos 4 bugs de `channels` (`L1278-L1302` — `L4-P1-01`):** `max_wait=75` (quebra ETSI 600 s), `logread | tail -n 30` (quebra CAC 60 s em 15 s), `iwinfo` global (sem filtrar `$radio5`) e fallback hardcoded `wireless.$radio5.htmode=HE80` (`L1298`) — que quebra rádios Wi-Fi 5 (`VHT`) e rebaixa Wi-Fi 7 (`EHT`)! Ainda pior: o watchdog roda mesmo quando apenas `changed2=1` ou `changed6=1` (pois testa `[ -n "$radio5" ]` em `L1278` em vez de `[ "$changed5" = 1 ]`!).
  3. **Corrupção de `htmode` em QSDK 6 GHz e Wi-Fi 4 5 GHz (`L1215,L1232-L1244` — `L4-P1-05`):**
     - Em QSDK (`HT320`), mudar `320 -> 160` gera `HT160`; ao voltar para `320`, `current_ht6="HT160"` não casa `HT320*` em `L1241`, gravando **`EHT320`** (inválido no driver QSDK `qcawificfg80211`!).
     - Em rádio 5 GHz `HT40` (Wi-Fi 4), escolher `width5=80` ou `160` gera `HT80`/`HT160`, inexistentes no `mac80211`!
     - Em `L1194-L1205`: `width2=40` sempre marca `changed2=1` (mesmo sem alteração real), enquanto `width2=20` apaga `noscan`/`ht_coex` **sem** marcar `changed2=1` se `htmode` já era `20`, nunca aplicando a remoção de `noscan`.
     - Em `L1223`, `SC2234`: subshell desnecessário `([ "$cur_ch5" -ge 132 ] ...)`.
     - Em `L1226`: o log afirma erroneamente que canal 36 em 160 MHz é `"canal base não-DFS"`: 160 MHz centrado no bloco de canal 36 ocupa **5170–5330 MHz (canais 36–64)**, abrangendo toda a banda UNII-2A (52–64), que **exige DFS CAC de 60 s** em `BR`, `US`, `DE` (`wireless-regdb/db.txt`).
- **Confronto com upstream:** `owrt2410_wifi.sh:L45-L55`, `netifd/wireless.c:L632-L637,L730-L733,L1131-L1132` (`wdev->reconf` padrão `true`). `noscan` e `ht_coex` são válidos em `owrt2410_mac80211.sh:L37,L156-L158,L199-L200` e `owrt2512_schema_device.json`; `HT80`/`HT160` não existem no `mac80211.sh` nem no schema 25.12. `EHT320` é válido em `owrt2410_mac80211.sh:L301` e `owrt2512_mac80211_uc.sh:L147`.
- **Sugestão (`L4-P1-01`, `L4-P1-02`, `L4-P1-05`):**
  ```sh
  # 1. Em L1232-L1244, detectar QCA explicitamente via ark_has_qca_wifi:
  			if ark_has_qca_wifi; then
  				ht6="HT${width6}"
  			else
  				case "$width6" in
  					320) ht6="EHT320" ;;
  					20|40|80|160) ht6="${pfx6}${width6}" ;;
  					*) ht6="HE160" ;;
  				esac
  			fi
  # 2. Em L1260-L1274, usar simplesmente `wifi reload` (já seletivo por diff no netifd sem dupla reconf!):
  			if [ "$changed2" = 1 ] || [ "$changed5" = 1 ] || [ "$changed6" = 1 ]; then
  				wifi reload >/dev/null 2>&1 || true
  			fi
  # 3. Rodar watchdog apenas se [ "$changed5" = 1 ] e preservar prefixo (VHT80/HE80/EHT80).
  ```
  - *Impacto:* Elimina dupla reconfiguração por rádio, impede quebra de QSDK 6 GHz e Wi-Fi 5 VHT, e evita watchdog desnecessário ao mexer só em 2.4 GHz.

---

#### `handle_wifi › wifi-txpower|wifi-txpower-set` (`root/usr/lib/ark/modules/wifi.sh:L1310-L1390`) — Nota: B
- **O que faz e papel arquitetural:** Ajusta `txpower` (em dBm ou `auto`/`0`/`max` para deletar a opção) dos rádios 2.4/5/6 GHz, atualiza flag `equipe_dashboard.wifi.txpower_balanced`, recarrega Wi-Fi e resincroniza AQL.
- **Contrato / forma correta de chamar:** `$1="wifi-txpower"|"wifi-txpower-set"`, `$2=tx2`, `$3=tx5`, `$4=tx6`. Requer `ark_mutation.lock`. Saída: `ok`; exit `0` ou `3`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1814-L1816` (`['wifi-txpower', val2, val5, sel6?]`) — ordem correta.
- **Auditoria de engenharia (`L4-P1-02`, `L4-P2-04`):**
  1. **Sem validação de faixa/tipo (`L1329-L1358`):** não valida se `$tx2`/`$tx5`/`$tx6` são inteiros positivos dentro de uma faixa razoável (ex. `1..36` dBm). Passar `abc` ou `-5` grava lixo em `wireless.<radio>.txpower`, o que faz `validate.uc` em OpenWrt 25.12 abortar o setup do rádio (`NaN`/tipo inválido)!
  2. **Guard incompleto (`L1314`):** `[ -n "$radio2" ] || [ -n "$radio5" ]` rejeita um roteador 6 GHz-only (omite `|| [ -n "$radio6" ]`).
  3. **Dupla reconfiguração via `wifi reconf "$radio"` (`L1373,L1376,L1379` — `L4-P1-02`):** mesmo defeito de `wifi-width`.
  4. **Reset indevido de `txpower_balanced` (`L1361-L1365`):** se o usuário alterar apenas `tx6` deixando `tx2=""` e `tx5=""` (com 2.4G=15 e 5G=20 já configurados), `[ "$tx2" = "15" ] && [ "$tx5" = "20" ]` falha e sobrescreve `txpower_balanced=0`! Deveria ler os valores efetivos atuais de 2.4G e 5G após a escrita.
  5. **Nota de impacto em clientes:** alterar `txpower` via `wifi reload` recarrega a configuração do rádio no `mac80211.sh`/`hostapd.uc` (quando `old_config.radio` muda em `hostapd.uc:L428`, `iface_reload_config` retorna `false` e reinicia o rádio, derrubando clientes daquela banda — ao passo que `iw dev <iface> set txpower fixed <mBm>` aplica a quente sem derrubar clientes, embora não persista em UCI sozinho).
- **Confronto com upstream:** `owrt2512_schema_device.json` define `txpower` como `"type": "number"`; `owrt2410_mac80211.sh:L35` declara `config_add_int ... txpower`. Em `netifd/wireless.c`, `wifi reload` já é seletivo por rádio alterado.
- **Sugestão (`L4-P2-04`, `L4-P1-02`):** Validar `tx2`/`tx5`/`tx6` (`auto|0|max` ou `valid_uint_range "$tx" 1 36`), incluir `$radio6` em `L1314`, avaliar `txpower_balanced` pelos valores UCI finais e substituir `wifi reconf "$radio"` por `wifi reload`:
  ```sh
  # Antes (wifi.sh:L1314, L1329-L1331, L1361-L1365)
  		[ -n "$radio2" ] || [ -n "$radio5" ] || { echo 'Nenhum radio Wi-Fi encontrado' >&2; exit 3; }
  		...
  		elif [ "$tx2" != "$cur_tx2" ]; then
  			uci -q set "wireless.$radio2.txpower=$tx2"
  		...
  		if [ "$tx2" = "15" ] && [ "$tx5" = "20" ]; then
  # Depois
  		[ -n "$radio2" ] || [ -n "$radio5" ] || [ -n "$radio6" ] || { echo 'Nenhum radio Wi-Fi encontrado' >&2; return 3; }
  		# Validar cada tx não-vazio (auto|0|max ou 1..36)
  		...
  		eff_tx2="$(uci -q get "wireless.$radio2.txpower" || echo auto)"
  		eff_tx5="$(uci -q get "wireless.$radio5.txpower" || echo auto)"
  		if [ "$eff_tx2" = "15" ] && [ "$eff_tx5" = "20" ]; then
  			uci -q set equipe_dashboard.wifi.txpower_balanced=1
  		else
  			uci -q set equipe_dashboard.wifi.txpower_balanced=0
  		fi
  ```
  - *Impacto:* Evita corrupção de `txpower` em 25.12 `validate.uc`, elimina dupla reconfiguração e mantém `txpower_balanced` consistente.

---

#### `handle_wifi › wifi-iot-optimize` (`root/usr/lib/ark/modules/wifi.sh:L1391-L1454`) — Nota: C
- **O que faz e papel arquitetural:** Ativa (`1`) ou desativa (`0`) o modo de estabilidade 2.4 GHz para IoT/Alexa (`iot_stability`, `vendor_vht`, `txpower=16`, `legacy_rates=0`, `disassoc_low_ack=0`, `dtim_period=1`, `wpa_group_rekey=0`, `skip_inactivity_poll=0`, `max_inactivity=600`, `multicast_to_unicast=0` e regra sticky `mwan3.iot_alexa_mqtt` nas portas TCP 8883/8886).
- **Contrato / forma correta de chamar:** `$1="wifi-iot-optimize"`, `$2="1"|"on"|"enable"|"0"` (padrão `1`). Requer `ark_mutation.lock`. Saída: `enabled` ou `disabled`; exit `0` ou `3`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1642` (`['wifi-iot-optimize', enable ? '1' : '0']`) e `src/modules/wifi.js:L1412` (`['wifi-iot-optimize']`, sem `$2` -> padrão `1`).
- **Auditoria de engenharia (`L4-P1-04`):**
  1. **Violação grave de preservação de estado no toggle OFF (`L1441-L1453`):** Ao ativar (`1`), modifica 10 parâmetros UCI em `wireless` + cria `mwan3.iot_alexa_mqtt` **sem salvar nada em `saved_*`**. Ao desativar (`0`), **só grava `iot_stability=0`** e deleta condicionalmente `disassoc_low_ack` — deixando permanentemente alterados `txpower=16`, `vendor_vht=1`, `legacy_rates=0`, `dtim_period=1`, `wpa_group_rekey=0`, `skip_inactivity_poll=0`, `max_inactivity=600`, `multicast_to_unicast=0` e `mwan3.iot_alexa_mqtt`! A UI (`src/modules/render.js:L1648`) promete `"Desativado • Configuração padrão do OpenWrt"`, o que é falso!
  2. **Opções UCI inexistentes no OpenWrt upstream (`L1397-L1398`):** `vendor_vht=1` não existe em `openwrt-24.10` nem `openwrt-25.12` (`mac80211.sh`/`hostapd.uc`/`wireless.wifi-device.json`); `iot_stability` é um marcador privado do ARK gravado em `/etc/config/wireless` que gera aviso `iot_stability is not present in the schema` no `validate.uc` do OpenWrt 25.12 (deveria viver em `equipe_dashboard.wifi.iot_stability`!).
  3. **Segurança (`L1415`):** `wpa_group_rekey=0` desativa indefinidamente a rotação da chave de grupo GTK na rede 2.4 GHz.
  4. **POSIX (`L1411`):** `$iface` sem aspas (`SC2086`).
  5. **Ponto positivo:** `L1405-L1408` (`legacy_rates=0`, removendo `beacon_rate`/`basic_rate`) é conforme OpenWrt 24.10/25.12 (desabilita taxas 802.11b de 1/2/5.5/11 Mbps mantendo piso 6 Mbps OFDM), e `L1439,L1451` chamam `_ark_wifi_resync_aql`.
- **Confronto com upstream:** `owrt2512_validate.uc:L87` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/validate.uc`) rejeita/loga opções fora de `wireless.wifi-device.json` (`vendor_vht` e `iot_stability` ausentes). `legacy_rates`, `dtim_period`, `disassoc_low_ack`, `max_inactivity`, `skip_inactivity_poll`, `multicast_to_unicast` são válidos em 24.10 (`hostapd.sh`) e 25.12 (`ap.uc`).
- **Sugestão (`L4-P1-04`):** Remover `vendor_vht`, salvar estado prévio em `equipe_dashboard.wifi.saved_iot_*` antes de aplicar e restaurá-lo integralmente no ramo `else` (inclusive deletando `mwan3.iot_alexa_mqtt` se foi criada pelo toggle):
  ```sh
  # Antes (wifi.sh:L1397-L1404, L1441-L1450)
  			uci -q set "wireless.$radio2.iot_stability=1"
  			uci -q set "wireless.$radio2.vendor_vht=1"
  			...
  		else
  			uci -q set "wireless.$radio2.iot_stability=0"
  			# Não restaura txpower, dtim_period, wpa_group_rekey, legacy_rates, multicast_to_unicast, mwan3!
  # Depois (resumo da preservação)
  			uci -q set equipe_dashboard.wifi=settings
  			if [ "$(uci -q get equipe_dashboard.wifi.iot_stability 2>/dev/null || echo 0)" != "1" ]; then
  				uci -q set "equipe_dashboard.wifi.saved_iot_txpower=$(uci -q get "wireless.$radio2.txpower" || echo __unset__)"
  				uci -q set "equipe_dashboard.wifi.saved_iot_legacy_rates=$(uci -q get "wireless.$radio2.legacy_rates" || echo __unset__)"
  				# idem por iface para dtim_period, wpa_group_rekey, max_inactivity, multicast_to_unicast, disassoc_low_ack
  			fi
  			uci -q set equipe_dashboard.wifi.iot_stability=1
  			uci -q set "wireless.$radio2.iot_stability=1" # manter apenas se UI ainda lê de wireless até migração
  			# No else: restaurar cada saved_iot_* (__unset__ -> uci delete) e remover mwan3.iot_alexa_mqtt se criado aqui
  ```
  - *Impacto:* Cumpre preservação estrita de estado (`saved_*`), elimina poluição de schema 25.12 e corrige o toggle OFF enganoso.

---

#### `handle_wifi › wifi-dfs-optimize` (`root/usr/lib/ark/modules/wifi.sh:L1455-L1470`) — Nota: D
- **O que faz e papel arquitetural:** Tenta ativar (`1`) ou desativar (`0`) o protocolo 802.11h (DFS + CSA) no rádio 5 GHz via `wireless.$radio5.ieee80211h`.
- **Contrato / forma correta de chamar:** `$1="wifi-dfs-optimize"`, `$2="1"|"on"|"enable"|"0"` (padrão `1`). Requer `ark_mutation.lock`. Saída: `enabled` ou `disabled`; exit `0` ou `3`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1692` (`['wifi-dfs-optimize', enable ? '1' : '0']`) e `src/modules/wifi.js:L1442` (`['wifi-dfs-optimize']`, sem `$2` -> padrão `1`).
- **Auditoria de engenharia (`L4-P0-07` — FUNCIONALIDADE TOTALMENTE INOPERANTE EM TODAS AS VERSÕES OPENWRT):**
  1. **No OpenWrt 19.07–24.10:** `hostapd.sh` **NÃO lê a opção UCI `ieee80211h`** — a opção UCI registrada é exclusivamente **`doth`** (que já tem `set_default doth 1`!). Portanto:
     - `wifi-dfs-optimize 1` grava `wireless.$radio5.ieee80211h=1` (ignorado pelo netifd; 802.11h já estava ativo via `doth=1`).
     - `wifi-dfs-optimize 0` executa `uci -q delete wireless.$radio5.ieee80211h`, deixando `doth` no padrão `1` (**não desativa 802.11h!**), mas dispara `wifi reload` desnecessariamente!
  2. **No OpenWrt 25.12 (ucode):** `wireless.wifi-device.json:L391-L394` define `"ieee80211h": { "type": "boolean", "default": true }` e `"doth": { "type": "alias", "default": "ieee80211h" }`. Portanto:
     - `wifi-dfs-optimize 0` executa `uci -q delete wireless.$radio5.ieee80211h`, que faz o schema aplicar **`default: true`** — **802.11h CONTINUA ATIVO!**
  3. **Equívoco regulatório / de UI (`src/modules/render.js:L1675-L1677`):** a UI lê `w.r5g.ieee80211h === '1'`, mostrando *"Desativado"* por padrão mesmo quando 802.11h está ativo no `hostapd`! Além disso, desligar 802.11h (`doth=0`) em um canal DFS (52–144) é **ilegal** perante FCC/ETSI EN 301 893/Anatel e impede o `hostapd` de operar em canais DFS; se a intenção é "prevenir quedas de radar DFS", a opção real relevante no OpenWrt 24.10/25.12 para zero-wait DFS é `background_radar=1` (em drivers que suportam `NL80211_EXT_FEATURE_RADAR_BACKGROUND`, ex. `mt7915`/`mt7986`/`mt7996`) ou `acs_exclude_dfs=1` — **não** desligar `ieee80211h`!
- **Confronto com upstream:**
  - `openwrt-24.10` `package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh:L113,L150,L164`: `config_add_boolean country_ie doth`, `set_default doth 1`, `[ "$hwmode" = "a" -a "$doth" -gt 0 ] && append base_cfg "ieee80211h=1"` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh).
  - `openwrt-25.12` `package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-device.json:L147-L150,L391-L394` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-device.json): `doth` é alias de `ieee80211h`, cujo padrão é `true`.
  - `openwrt-25.12` `hostapd.uc:L534-L540`: `background_radar` (`enable_background_radar`) só habilita quando `phy_features` possui `NL80211_EXT_FEATURE_RADAR_BACKGROUND` (`61`).
- **Sugestão (`L4-P0-07`):** Usar `doth` (funciona em 19.07–24.10 **e** via alias em 25.12!) gravando explicitamente `0`/`1` (e só permitir `0` fora de canais DFS, ou redirecionar o toggle para `background_radar=1` quando suportado + `doth=1` sempre ativo):
  ```sh
  # Antes (wifi.sh:L1459-L1469)
  		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
  			uci -q set "wireless.$radio5.ieee80211h=1"
  		else
  			uci -q delete "wireless.$radio5.ieee80211h"
  		fi
  # Depois (mantendo compatibilidade 19.07–25.12 via `doth` + `background_radar` se suportado)
  		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
  			uci -q set "wireless.$radio5.doth=1"
  			uci -q set "wireless.$radio5.ieee80211h=1"
  			iw list 2>/dev/null | grep -q 'RADAR_BACKGROUND' && uci -q set "wireless.$radio5.background_radar=1"
  		else
  			cur_ch5="$(uci -q get "wireless.$radio5.channel" || echo auto)"
  			if [ "$cur_ch5" != "auto" ] && [ "$cur_ch5" -ge 52 ] 2>/dev/null && [ "$cur_ch5" -le 144 ] 2>/dev/null; then
  				echo "802.11h e obrigatorio no canal DFS $cur_ch5; troque para canal nao-DFS antes de desativar." >&2
  				return 2
  			fi
  			uci -q set "wireless.$radio5.doth=0"
  			uci -q set "wireless.$radio5.ieee80211h=0"
  			uci -q delete "wireless.$radio5.background_radar"
  		fi
  ```
  - *Impacto:* Torna o toggle funcional em OpenWrt 19.07–25.12, impede configuração ilegal em canal DFS e ativa Zero-Wait DFS (`background_radar`) em hardware Filogic/mt7915/mt7996 suportado.

---

## Arquivo 2: `root/etc/uci-defaults/99-ark-router-wifi` (L1–L261)

**Funções encontradas:** `0` (script procedural `uci-defaults`) | **Blocos lógicos auditados:** `9/9`.

### Script `99-ark-router-wifi` (`root/etc/uci-defaults/99-ark-router-wifi:L1-L261`) — Nota Geral: D
- **O que faz e papel arquitetural:** Script `uci-defaults` executado no primeiro boot pós-instalação/sysupgrade (e a cada **upgrade de pacote** via `default_postinst`!) para ativar rádios e interfaces AP, aplicar otimizações de 2.4/5/6 GHz, parâmetros Wi-Fi 6 (`HE*`/`EHT*`), QoS Map Set, regra `mwan3` IoT, saneamento de `wpad` e disparo de `ark-hardware-tune`.
- **Contrato / forma correta de chamar:** Executado por `/etc/init.d/boot` (`uci_apply_defaults`) e por `default_postinst` (`/lib/functions.sh:L384-L390`) como `( . ./99-ark-router-wifi ) && rm -f 99-ark-router-wifi`. Deve sair com `0` para ser removido após aplicação. Permissão no repo: `0755` (`Makefile:L78` garante `0755`). Não é chamado manualmente pelo `Makefile` `postinst` (`L140-L144`), mas **é** executado automaticamente pelo `default_postinst` do OpenWrt na instalação/upgrade!
- **Chamadores reais e ordem:** OpenWrt `package/base-files/files/etc/init.d/boot:L15` (no boot, antes de `netifd`/`wpad` subirem) e `package/base-files/files/lib/functions.sh:L387` (`default_postinst`, durante `opkg`/`apk` install/upgrade).
- **Auditoria de engenharia (síntese por bloco lógico — 9/9 blocos):**
- **Sugestão estrutural (guarda de primeira execução, `L4-P0-08`):**
  ```sh
  # Antes (99-ark-router-wifi:L10-L15): sem guarda de primeira execução; reexecuta em todo upgrade!
  # Depois: pular se defaults já aplicados em instalação anterior
  if [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_dashboard.wifi.defaults_applied 2>/dev/null || echo 0)" = "1" ]; then
  	exit 0
  fi
  ```

#### Bloco 0 — Cabeçalho, blindagem QCA e detecção de rádios (`99-ark-router-wifi:L1-L57`) — Nota: B
- **O que faz:** Aborta se `wireless` não existir (`L4`), carrega `common.sh`, sai com `0` em Qualcomm QSDK (`L10-L13`, DNR-03) e mapeia `radio2`/`radio5`/`radio6` por `band`/`hwmode`/`htmode`/nome.
- **Defeitos:** (1) `L4,L11` respeitam `ARK_ROOT`, mas todos os comandos `uci` a partir de `L19` omitem `${ARK_ROOT:+-c ...}` (`L4-P2-09`); (2) `L20-L22` sem aspas em `$dev` (`SC2086`); (3) duplica a lógica de `wifi_radio_by_band()` em vez de reutilizá-la; (4) `L40-L41` usa `A && B || C`: se `radio5` já estiver preenchido, um segundo rádio 5 GHz `HE80` cai no `|| radio6="$dev"`, classificando erroneamente o 2º rádio 5 GHz como 6 GHz!
- **Sugestão:**
  ```sh
  # Antes (99-ark-router-wifi:L40)
  EHT160|VHT*|HE160|HE80) [ -z "$radio5" ] && radio5="$dev" || radio6="$dev" ;;
  # Depois (não classificar 2o rádio 5 GHz como 6 GHz e usar uci com ARK_ROOT)
  EHT160|VHT*|HE160|HE80) [ -z "$radio5" ] && radio5="$dev" ;;
  ```

#### Bloco 1 — Ativação forçada de todos os rádios e `country=BR` (`99-ark-router-wifi:L59-L74`) — Nota: D
- **O que faz:** Altera `disabled=1 -> disabled=0` em **todos** os `wifi-device` e define `country=BR` se ausente.
- **Defeitos (`L4-P0-08`):** Não checa `equipe_dashboard.main.wifi_user_disabled` nem qualquer flag de primeira execução (`defaults_applied`). Como `default_postinst` reexecuta `99-ark-router-wifi` em **todo upgrade** do pacote `luci-app-ark-router`, um usuário que desligou explicitamente o Wi-Fi (ou um rádio específico como 2.4 GHz) tem todos os rádios religados à força ao atualizar o pacote! Além disso, forçar `country=BR` em routers fora do Brasil pode não refletir o país real (embora só atue quando `country` está vazio).
- **Sugestão (`L4-P0-08`):**
  ```sh
  # Antes (99-ark-router-wifi:L63-L67)
  	is_dis="$(uci -q get "wireless.$dev.disabled")"
  	if [ "$is_dis" = "1" ]; then uci -q set "wireless.$dev.disabled=0"; changed=1; fi
  # Depois
  	if [ "$(uci -q get equipe_dashboard.main.wifi_user_disabled 2>/dev/null || echo 0)" != "1" ]; then
  		[ "$(uci -q get "wireless.$dev.disabled")" = "1" ] && { uci -q set "wireless.$dev.disabled=0"; changed=1; }
  	fi
  ```

#### Bloco 2 — Ativação forçada de todas as interfaces AP e renomeação de SSID (`99-ark-router-wifi:L76-L95`) — Nota: D
- **O que faz:** Altera `disabled=1 -> disabled=0` em **todas** as seções `wifi-iface` e renomeia SSIDs `"OpenWrt"` ou vazios para `"ARK Router"` / `"ARK Router 5G"` / `"ARK Router 6G"`.
- **Defeitos (`L4-P0-08`):** **Risco de segurança e privacidade:** o loop `L77-L82` não filtra por `default_*` nem por `mode=ap`! Se o usuário criou e desligou uma rede **Visitante (`guest_radio0`)**, uma rede extra aberta, ou uma interface `mesh`/`sta` desabilitada (`disabled=1`), atualizar o pacote `luci-app-ark-router` **reativa silenciosamente todas elas**!
- **Sugestão (`L4-P0-08`):**
  ```sh
  # Antes (99-ark-router-wifi:L77-L82)
  for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
  	is_if_dis="$(uci -q get "wireless.$iface.disabled")"
  	if [ "$is_if_dis" = "1" ]; then uci -q set "wireless.$iface.disabled=0"; changed=1; fi
  # Depois (restringir estritamente a APs default de fábrica na 1a instalação)
  for iface in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
  	case "$iface" in default_radio*|wifi*_ap) ;; *) continue ;; esac
  	[ "$(uci -q get equipe_dashboard.main.wifi_user_disabled 2>/dev/null || echo 0)" = "1" ] || \
  		{ [ "$(uci -q get "wireless.$iface.disabled")" = "1" ] && { uci -q set "wireless.$iface.disabled=0"; changed=1; }; }
  ```

#### Bloco 3 — Otimizações de 2.4 GHz (`99-ark-router-wifi:L97-L123`) — Nota: C
- **O que faz:** Configura `channels=1,6,11` se `channel=auto`/vazio sem lista, força `legacy_rates=0`, deleta `beacon_rate`/`basic_rate`, e em todos os APs de `$radio2` força `disassoc_low_ack=0`, `dtim_period=1`, `multicast_to_unicast=0`.
- **Defeitos (`L4-P0-08`, `L4-P2-09`):** (1) Sobrescreve incondicionalmente `legacy_rates`, `beacon_rate`, `basic_rate`, `disassoc_low_ack`, `dtim_period` e `multicast_to_unicast` em todo upgrade, apagando escolhas do usuário (ex.: `dtim_period=3` para economia de bateria mobile ou `legacy_rates=1` para dispositivo 802.11b); (2) define `changed=1` mesmo quando nada mudou (`L122`); (3) variáveis sem aspas (`SC2086` em `L99-L119`).
- **Sugestão (`L4-P0-08`, `L4-P2-09`):**
  ```sh
  # Antes (99-ark-router-wifi:L111-L120)
  	uci -q set wireless.$radio2.legacy_rates='0'
  	...
  	uci -q set wireless.$iface.dtim_period='1'
  # Depois (só preencher se ainda não configurado pelo usuário, com aspas)
  	[ -z "$(uci -q get "wireless.$radio2.legacy_rates")" ] && { uci -q set "wireless.$radio2.legacy_rates=0"; changed=1; }
  	...
  	[ -z "$(uci -q get "wireless.$iface.dtim_period")" ] && { uci -q set "wireless.$iface.dtim_period=1"; changed=1; }
  ```

#### Bloco 4 — Otimizações de 5 GHz e salvaguarda UNII-3 (`99-ark-router-wifi:L125-L150`) — Nota: C
- **O que faz:** Em `channel=auto`/vazio sem lista, define `ieee80211h=1` e (se não for `HE160`/`VHT160`) configura `acs_exclude_dfs=1` + lista não-DFS `36..48, 149..161`; se canal fixo `>= 132` com `HE160`/`VHT160`, rebaixa para `HE80`/`VHT80`.
- **Defeitos (`L4-P0-07`, `L4-P1-10`):** (1) Usa `ieee80211h='1'` (`L132`) em vez de `doth='1'` (ignorado em OpenWrt 19.07–24.10); (2) **esquece `EHT160`** tanto em `L133` quanto no `case` `L145-L148`, permitindo `EHT160` + `acs_exclude_dfs=1` ou canal `>= 132` (causando falha do `hostapd` em roteadores Wi-Fi 7 5 GHz!).
- **Sugestão (`L4-P0-07`, `L4-P1-10`):**
  ```sh
  # Antes (99-ark-router-wifi:L132-L133, L145-L148)
  			uci -q set wireless.$radio5.ieee80211h='1'
  			if [ "$cur_ht5" != "HE160" ] && [ "$cur_ht5" != "VHT160" ]; then
  ...
  		case "$cur_ht5" in
  			HE160) uci -q set wireless.$radio5.htmode='HE80'; changed=1 ;;
  			VHT160) uci -q set wireless.$radio5.htmode='VHT80'; changed=1 ;;
  		esac
  # Depois
  			uci -q set "wireless.$radio5.doth=1"
  			case "$cur_ht5" in
  				EHT160|HE160|VHT160) ;;
  				*) uci -q set "wireless.$radio5.channel=auto"; uci -q set "wireless.$radio5.acs_exclude_dfs=1"; ... ;;
  			esac
  ...
  		case "$cur_ht5" in
  			EHT160) uci -q set "wireless.$radio5.htmode=EHT80"; changed=1 ;;
  			HE160)  uci -q set "wireless.$radio5.htmode=HE80"; changed=1 ;;
  			VHT160) uci -q set "wireless.$radio5.htmode=VHT80"; changed=1 ;;
  		esac
  ```

#### Bloco 5 — Rádio 6 GHz (`99-ark-router-wifi:L152-L159`) — Nota: B
- **O que faz:** Se `$radio6` existe e `channel` é `auto` ou vazio, grava `wireless.$radio6.channel='auto'`.
- **Defeitos (`L4-P1-10`):** Contradição direta com `wifi.sh:L1125-L1127`, cujo próprio comentário documenta que `channel=auto` em 6 GHz mac80211/mt76 falha no ACS (`No available channels found`), exigindo canal PSC fixo (`37`).
- **Sugestão (`L4-P1-10`):**
  ```sh
  # Antes (99-ark-router-wifi:L155-L158)
  	if [ "$ch6" = "auto" ] || [ -z "$ch6" ]; then uci -q set wireless.$radio6.channel='auto'; changed=1; fi
  # Depois (alinhado com wifi.sh:L1127 para mac80211/mt76)
  	if [ "$ch6" = "auto" ] || [ -z "$ch6" ]; then uci -q set "wireless.$radio6.channel=37"; changed=1; fi
  ```

#### Bloco 6 — Aceleração Wi-Fi 6 e blindagem de sono/QoS Map (`99-ark-router-wifi:L161-L212`) — Nota: C
- **O que faz:** Em rádios `HE*`/`EHT*`, remove opções legadas/obsoletas (`bss_color`, `he_spatial_reuse`, `twt_responder`, `he_ul_mumimo`, `he_ul_ofdma`, `he_puncturing`, `airtime_mode`, `airtime_fairness`), configura `he_bss_color_enabled=1`, `he_bss_color=128`, `he_spr_sr_control=3`, `he_spr_psr_enabled=0`, `he_twt_required=0`, `he_twt_responder=0`, `he_su_beamformer=1`, `he_su_beamformee=1`, `he_mu_beamformer=0`, `mu_beamformer=0` e `equipe_dashboard.wifi.wifi6_accel=1`. Em todos os APs, aplica `disassoc_low_ack=0`, `wpa_group_rekey=0`, `skip_inactivity_poll=0`, `max_inactivity=600`, `iw_qos_map_set=...`, `multicast_to_unicast=1` (5/6 GHz) e deleta `wnm_sleep_mode`.
- **Confronto com upstream e defeitos (`L4-P0-08`, `L4-P1-10`):**
  - **Válido e verificado:** `he_bss_color=128` é o padrão oficial do OpenWrt para cor aleatória (`owrt2410_mac80211.sh:L451` e `owrt2512_schema_device.json:L184-L190`); `he_spr_sr_control=3`, `he_spr_psr_enabled=0`, `he_twt_required=0`, `he_su_beamformer/ee`, `he_mu_beamformer`, `mu_beamformer` existem em 24.10 e 25.12; `iw_qos_map_set=0,0,8,1,48,0,56,0,2,16,1,1,255,255,18,22,24,38,40,40,44,46,255,255` possui formato válido IEEE 802.11u (`hostapd.conf:L3371-L3382` — 4 exceções DSCP: `0->0, 8->1, 48->0, 56->0` + 8 faixas UP 0..7 desativando UP7 contra abuso de CS6/CS7 em VO); `multicast_to_unicast=1` é válido em 24.10 (`netifd`) e 25.12 (`ap.uc:L43-L44`, onde também aciona `ap_isolate=1` com hairpin na bridge).
  - **Defeitos reais:** (1) `he_twt_responder=0` (`L179`) **não existe** no schema OpenWrt 24.10 nem 25.12 (gerando aviso `not present in the schema` em 25.12 e sendo ignorado pelo `hostapd.uc`); (2) `wpa_group_rekey=0` (`L197`) desativa indefinidamente a rotação periódica de GTK (padrão `hostapd` é `86400` s); (3) desativa `he_mu_beamformer=0` e `mu_beamformer=0` e sobrescreve todas as configurações do usuário sem guarda de primeira execução em upgrades (`L4-P0-08`).
- **Sugestão (`L4-P1-10`):**
  ```sh
  # Antes (99-ark-router-wifi:L179, L197)
  			uci -q set "wireless.$dev.he_twt_responder=0"
  			...
  		uci -q set "wireless.$iface.wpa_group_rekey=0"
  # Depois (remover chave fora do schema e manter rotação diária de GTK)
  			uci -q delete "wireless.$dev.he_twt_responder" 2>/dev/null || true
  			...
  		uci -q set "wireless.$iface.wpa_group_rekey=86400"
  ```

#### Bloco 7 — Regra `mwan3.iot_alexa_mqtt` (`99-ark-router-wifi:L214-L227`) — Nota: A
- **O que faz:** Se `/etc/config/mwan3` existir e a regra `iot_alexa_mqtt` não existir, adiciona regra sticky TCP portas `8883,8886` (`timeout=3600`).
- **Auditoria:** Idempotente (`! uci -q get mwan3.iot_alexa_mqtt`), POSIX limpo. Apenas ignora `ARK_ROOT` (`L215`).

#### Bloco 8 — Limpeza de `wireless.globals`, patch em `/etc/init.d/wpad`, reparo de SSIDs e `ark-hardware-tune` (`99-ark-router-wifi:L229-L261`) — Nota: C
- **O que faz:** Deleta `wireless.globals`, aplica `sed -i` em `/etc/init.d/wpad` se encontrar `wireless.globals.supplicant`, troca SSIDs de `default_radio0`/`default_radio1` se `radio0=5g` e `radio1=2g` com sufixo `5G` invertido, e dispara `/etc/init.d/ark-hardware-tune start`.
- **Defeitos (`L4-P1-10`):**
  1. **Patch `sed -i` em arquivo de pacote de sistema (`L232-L234`):** modifica `/etc/init.d/wpad` (pertencente a `hostapd-common` — ver `openwrt-24.10`/`25.12` `package/network/services/hostapd/files/wpad.init`), corrompendo hashes de integridade do `apk audit` / `opkg` e ignorando `ARK_ROOT`.
  2. **Remoção incondicional de `wireless.globals` (`L230`):** apaga a seção mesmo que o usuário ou outro pacote tenha armazenado configurações legítimas ali.
  3. **Execução síncrona de `/etc/init.d/ark-hardware-tune start` dentro de `uci-defaults` (`L257-L259`):** durante `/etc/init.d/boot` (`START=10`), os rádios Wi-Fi e interfaces de rede **ainda não foram inicializados** pelo `netifd` (`START=20`) nem `wpad` (`START=19`), logo a calibragem de largura/AQL via `iw dev` roda cedo demais e ainda atrasa o boot (além de rodar sem `ARK_ROOT` durante testes).
- **Sugestão consolidada para `99-ark-router-wifi` (`L4-P0-08`, `L4-P1-10`):**
  ```sh
  # 1. No início (após L13): guarda de primeira execução para não destruir escolhas do usuário em upgrades!
  if [ "$(uci -q get equipe_dashboard.wifi.defaults_applied 2>/dev/null || echo 0)" = "1" ]; then
  	exit 0
  fi
  # 2. Em Bloco 1/2: respeitar wifi_user_disabled e só ativar default_radio* (nunca guest/extra/mesh!)
  [ "$(uci -q get equipe_dashboard.main.wifi_user_disabled 2>/dev/null || echo 0)" != "1" ] && ...
  case "$iface" in default_radio*|wifi*_ap) ... ;; esac
  # 3. Em Bloco 4: incluir EHT160 e usar doth='1'
  # 4. Em Bloco 5: usar canal PSC 37 em 6 GHz mac80211 (alinhado com wifi.sh:L1127)
  # 5. Em Bloco 6: remover he_twt_responder=0 (fora do schema) e trocar wpa_group_rekey=0 por 86400
  # 6. No final: gravar equipe_dashboard.wifi.defaults_applied='1' e não executar sed -i em /etc/init.d/wpad.
  ```
  - *Impacto:* Preserva todas as preferências do usuário em upgrades, evita reativar redes Guest desligadas e elimina violações de schema/integridade de pacotes no OpenWrt 25.12.

---

## Arquivo 3: `root/etc/hotplug.d/net/98-ark-mlo-bridge` (L1–L34)

**Funções encontradas:** `0` (script hotplug netdev) | **Blocos lógicos auditados:** `2/2`.

### Script `98-ark-mlo-bridge` (`root/etc/hotplug.d/net/98-ark-mlo-bridge:L1-L34`) — Nota: B
- **O que faz e papel arquitetural:** Script hotplug `net` disparado pelo `procd`/`hotplug-call` quando uma interface `mld[0-9]*` é criada (`add`/`bind`), vinculando-a à bridge da rede LAN (`network.lan.device` ou `br-lan`) caso não seja Qualcomm QSDK e não tenha MAC zerado.
- **Contrato / forma correta de chamar:** Invocado por `/sbin/hotplug-call net` com variáveis de ambiente `$ACTION` e `$INTERFACE` (opcionalmente `ARK_ROOT`, `ARK_LIB_DIR` em testes). Permissão verificada: `0755` (`Makefile:L79` garante `0755`, respeitando AL-ARK-025). Sem lock necessário (operação idempotente por `brif/$INTERFACE`). Exit `0`.
- **Chamadores reais e ordem:** `procd` netdev hotplug (`/etc/hotplug.d/net/98-ark-mlo-bridge`).
- **Auditoria de engenharia por bloco lógico:**
  - **Bloco 1 — Inicialização (`L1-L9`):** Respeita `ARK_ROOT` e `ARK_LIB_DIR`; carrega `common.sh` (atenção: carrega ~3.800 linhas de `common.sh` em **TODO** evento `net` do kernel — eth, veth, lo, wg, ppp, phy-ap — antes mesmo de testar `case "$INTERFACE" in mld[0-9]*)`! Custo de CPU/latência desnecessário em todo evento hotplug de rede!).
  - **Bloco 2 — Filtro `mld[0-9]*` e bind na bridge (`L10-L34` — `L4-P1-11`):**
    1. **Performance no fast-path hotplug (`L8`):** deveria carregar `common.sh` **dentro** do `case "$INTERFACE" in mld[0-9]*)` + `add|bind)` para evitar parsear 3.800 linhas de shell em eventos `net` comuns!
    2. **Sem verificação da rede UCI do MLD (`L21-L29`):** vincula **qualquer** `mld[0-9]*` incondicionalmente à bridge da `lan` (`network.lan.device`), sem checar `wireless.<INTERFACE>.network`! Se um MLD for configurado na rede `guest` ou VLAN isolada, esse script coloca a interface MLD visitante diretamente em `br-lan` (vazamento L2!).
    3. **Divergência com MLO upstream OpenWrt 25.12/main:** no OpenWrt upstream (`mac80211`), o `netifd` gerencia as interfaces AP MLO (com nomes `phyX-apY`, não `mld0`) e as vincula automaticamente à bridge da rede configurada via `interface_handle_link` (`netifd/wireless.c:L415`). O padrão `mld[0-9]*` atende apenas forks/patches que criam netdevs `mld0`.
    4. **Ponto positivo:** Proteção contra QSDK (`ark_has_qca_wifi`) e contra interfaces dummy com MAC `00:00:00:00:00:00` (`L15-L20`), checagem de idempotência `brif/$INTERFACE` (`L24`) e suporte correto a `ARK_ROOT`.
- **Confronto com upstream:** Em OpenWrt `openwrt-24.10` e `openwrt-25.12` (`package/base-files/files/sbin/hotplug-call:L14-L16`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call e https://openwrt.org/docs/guide-user/base-system/hotplug), cada script em `/etc/hotplug.d/net/` é executado em subshell próprio `( [ -f $script ] && . $script )`, logo `exit 0` em `L15,L19,L23,L24` é seguro e não aborta scripts posteriores como `99-ark-doctor`. Contudo, carregar `common.sh` fora do `case` penaliza todo evento `net` com o parse completo da biblioteca.
- **Sugestão (`L4-P1-11`):** Mover o `. "${lib_dir}/common.sh"` para dentro do `case`, respeitar `wireless.$INTERFACE.network` para resolver a bridge correta (evitando vincular MLD visitante à `br-lan`):
  ```sh
  # Antes (98-ark-mlo-bridge:L6-L24)
  root_prefix="${ARK_ROOT:-}"
  lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
  [ -f "${lib_dir}/common.sh" ] && . "${lib_dir}/common.sh"
  case "$INTERFACE" in
  	mld[0-9]*)
  		case "$ACTION" in
  			add|bind)
  				command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi && exit 0
  # Depois
  case "$INTERFACE" in
  	mld[0-9]*)
  		case "$ACTION" in
  			add|bind)
  				root_prefix="${ARK_ROOT:-}"
  				lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
  				[ -f "${lib_dir}/common.sh" ] && . "${lib_dir}/common.sh"
  				command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi && exit 0
  				if [ -r "${root_prefix}/sys/class/net/$INTERFACE/address" ]; then
  					_mlo_mac="$(cat "${root_prefix}/sys/class/net/$INTERFACE/address" 2>/dev/null || true)"
  					[ "$_mlo_mac" = "00:00:00:00:00:00" ] && exit 0
  				fi
  				mlo_net="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get "wireless.$INTERFACE.network" 2>/dev/null || echo lan)"
  				bridge="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get "network.${mlo_net}.device" 2>/dev/null || true)"
  				[ -n "$bridge" ] || [ "$mlo_net" != "lan" ] || bridge="br-lan"
  				[ -n "$bridge" ] && [ -d "${root_prefix}/sys/class/net/$bridge" ] || exit 0
  				[ -d "${root_prefix}/sys/class/net/$bridge/brif/$INTERFACE" ] && exit 0
  				ip link set dev "$INTERFACE" up 2>/dev/null || true
  				if ! ip link set dev "$INTERFACE" master "$bridge" 2>/dev/null; then
  					command -v brctl >/dev/null 2>&1 && brctl addif "$bridge" "$INTERFACE" 2>/dev/null || true
  				fi
  				logger -t ark-mlo "Hotplug: Interface MLD $INTERFACE vinculada com sucesso a $bridge"
  				;;
  		esac
  		;;
  esac
  ```
  - *Impacto:* Evita carregar 3.800 linhas de `common.sh` em todo evento `net` do kernel e impede vazamento L2 caso MLD seja vinculado a rede `guest`/VLAN.

---

## Achados da Parte 1

| ID | Sev | Arquivo:Linhas | Resumo | Referência |
|---|---|---|---|---|
| `L4-P0-01` | P0 | `root/usr/lib/ark/modules/wifi.sh:L1003-L1016` | `wifi-delete` expande `$sec_prefix` sem validação/aspas em padrão `case` (`${sec_prefix}*`), permitindo apagar `default_radio*`, `guest_*` ou todas as interfaces Wi-Fi (glob `*` / `extra_`) e causando colisão de prefixos. | POSIX Shell §2.9.4.3 (`pubs.opengroup.org`) |
| `L4-P0-02` | P0 | `root/usr/lib/ark/modules/wifi.sh:L614-L616,L676-L678` | `wifi-toggle` e `wifi-settings` interpolam `$clean_prefix` sem sanitização em `grep -E "^(extra_)?${clean_prefix}"`, permitindo injeção de ERE (ex. `.*`) que casa e altera todas as seções `wifi-iface`. | POSIX ERE / OpenWrt UCI `wireless` |
| `L4-P0-03` | P0 | `root/usr/lib/ark/modules/wifi.sh:L825-L830,L855-L887` | `wifi-settings` com `encryption=none` em 6 GHz grava `disabled=1` e apaga `key` (mantendo `encryption=sae`), mas 25 linhas depois `enable_6g=1`/`enabled=1` reescreve `disabled=0`, quebrando `hostapd` em 6 GHz (`SAE_NO_PASSWORD`). | OpenWrt `main` `wifi-scripts/.../ap.uc:L65-L70` |
| `L4-P0-04` | P0 | `root/usr/lib/ark/modules/wifi.sh:L899-L900` | `wifi-settings` testa `[ "$allow_toggle" = 1 ]` (verdadeiro para `guest` **e** `extra_*`) para modificar `dhcp.guest.ignore`; desligar um SSID extra na LAN derruba o DHCP da rede Visitante. | `wifi.sh:L673,L686` |
| `L4-P0-05` | P0 | `root/usr/lib/ark/modules/wifi.sh:L348-L484,L2592` | `wifi_enhancer_run_upgrade`: (1) `$$` em subshell background `( ... ) &` grava PID do pai morto no lock (exclusão mútua inoperante) e herda `_ark_has_mut_lock=1`; (2) `sed -i` apaga `wpad-basic` de `/etc/apk/world` antes de `apk update`; (3) `opkg install --force-overwrite` falha por `CONFLICTS` sem remover antigo nem fazer rollback; (4) Stage 5 não valida WNM. | OpenWrt `24.10`/`25.12` `hostapd/Makefile:L271-L279`; POSIX §2.5.2 |
| `L4-P0-06` | P0 | `root/usr/lib/ark/modules/wifi.sh:L515-L586` | `wifi_mlo_toggle` usa esquema QSDK (`config wifi-mld`, `option mld`, `eht_t2lmnegosupport`) inexistente no OpenWrt mac80211 25.12 (`option mlo '1'`), força `encryption=sae`+`ieee80211w=2` sem `saved_*` (quebrando WPA2 após disable), e em QSDK cria `mld0` `sae` sem `key`. | OpenWrt `25.12` `wireless.wifi-iface.json:L711-L714`; `main` `ap.uc:L726-L731` |
| `L4-P0-07` | P0 | `root/usr/lib/ark/modules/wifi.sh:L1455-L1470` | `wifi-dfs-optimize` usa `ieee80211h` (ignorado em 19.07–24.10 onde UCI é `doth` padrão `1`) e no disable executa `uci delete ieee80211h` — que no OpenWrt 25.12 reverte para `"default": true`, tornando o toggle OFF totalmente inoperante em todas as versões. | OpenWrt `24.10` `hostapd.sh:L113,L150,L164`; `25.12` `wireless.wifi-device.json:L147-L150,L391-L394` |
| `L4-P0-08` | P0 | `root/etc/uci-defaults/99-ark-router-wifi:L61-L95,L161-L207` | Sem guarda de primeira execução: reexecuta em todo upgrade via `default_postinst`, religando rádios desativados (`wifi_user_disabled=1`) e todas as interfaces `wifi-iface` desligadas (ex. Guest Wi-Fi!) e sobrescrevendo ajustes do usuário sem `saved_*`. | OpenWrt `25.12` `base-files/files/lib/functions.sh:L384-L390` |
| `L4-P1-01` | P1 | `root/usr/lib/ark/modules/wifi.sh:L1141-L1170,L1278-L1302` | Watchdog DFS de `channels`/`wifi-width`: `max_wait=75s` aborta CAC ETSI weather radar (600 s); `logread \| tail -n 30` perde `DFS-CAC-START` abortando CAC 60 s em 15 s; `iwinfo` é global; fallback força `htmode=HE80` quebrando rádios Wi-Fi 5 (`VHT`). | Linux `v6.12` `ath11k/reg.c:L18-L20`, `ath12k/reg.c:L17-L19`, `net/wireless/chan.c:L1128-L1181`; `hostapd` `src/ap/dfs.c:L904-L905` |
| `L4-P1-02` | P1 | `root/usr/lib/ark/modules/wifi.sh:L1264,L1267,L1270,L1373,L1376,L1379` | `wifi reconf "$radio"` em `wifi-width`/`wifi-txpower` dispara `ubus call network reload` (já seletivo por diff com `wdev->reconf=true`) seguido de `ubus call network.wireless reconf`, causando dupla reconfiguração consecutiva. | OpenWrt `24.10`/`25.12` `sbin/wifi:L45-L55`; `netifd/wireless.c:L730-L733,L1131-L1132` |
| `L4-P1-03` | P1 | `root/usr/lib/ark/modules/wifi.sh:L621,L837,L921` | Detecção de suporte SAE usa somente `opkg list-installed`, quebrando paridade `apk` no OpenWrt 25.12. | OpenWrt `25.12` `hostapd/Makefile:L133,L354-L363` |
| `L4-P1-04` | P1 | `root/usr/lib/ark/modules/wifi.sh:L1391-L1454` | `wifi-iot-optimize 0` não restaura `txpower=16`, `legacy_rates`, `dtim_period`, `wpa_group_rekey`, `max_inactivity`, `multicast_to_unicast` nem remove `mwan3.iot_alexa_mqtt`; grava `vendor_vht=1` (inexistente) e `iot_stability` fora do schema 25.12. | OpenWrt `25.12` `validate.uc:L87`, `wireless.wifi-device.json` |
| `L4-P1-05` | P1 | `root/usr/lib/ark/modules/wifi.sh:L1038-L1045,L1215,L1226,L1232-L1244` | `EHT160` omitido em `channels fixed` (`channel5=auto`); transição QSDK `HT320->HT160->320` corrompe para `EHT320`; rádio 5G `HT40` gera `HT80`/`HT160` inválidos; log classifica erroneamente ch 36@160 MHz como não-DFS (abrange UNII-2A 52–64). | `owrt2410_mac80211.sh:L265-L304`; `wireless-regdb/db.txt` (`BR`, `DE`) |
| `L4-P1-06` | P1 | `root/usr/lib/ark/modules/wifi.sh:L126-L156` | `wifi_cleanup_mesh_interfaces` exclui via `ip link delete` qualquer netdev cujo nome contenha `"mesh"` (ex. `wg_mesh`, `br-mesh`), não apenas interfaces 802.11s (`phy80211`). | Linux `nl80211` `NL80211_IFTYPE_MESH_POINT` |
| `L4-P1-07` | P1 | `root/usr/lib/ark/modules/wifi.sh:L680-L685,L741,L750,L780` | `wifi-settings` não commita `equipe_dashboard.main.wifi_user_disabled=0`, cria VAPs extras em bandas não desejadas ao editar `extra_*`, usa senha fallback hardcoded `'arkrouter0100'` e permite troca `none->sae` sem senha ou `split_enc=1` sem validar senha. | `owrt2512_ap.uc:L65-L70` |
| `L4-P1-08` | P1 | `root/usr/lib/ark/modules/wifi.sh:L24-L79,L158-L205` | `wifi_radio_by_band` retorna rádio de outra banda via fallback posicional `radios[1/2/3]` quando a banda pedida inexiste (ex. tri-band `2g+5g+5g` retorna 5G como 6G); `wifi_get_ap_sections main` inclui redes `extra_*` da LAN. | OpenWrt `24.10` `lib/wifi/mac80211.uc:L5,L46` |
| `L4-P1-09` | P1 | `root/usr/lib/ark/modules/wifi.sh:L15-L22` (+ `hw-tune.sh:L2050-L2123`) | `_ark_wifi_resync_aql` é omitida em 9 ramos que fazem `wifi reload`, ignora `ARK_ROOT`, e o `sleep 2` após `wifi reload` roda antes do fim de DFS CAC (60 s/600 s), aplicando perfil 80 MHz em vez de 160 MHz. | Linux `v6.6`/`v6.12` `net/mac80211/debugfs.c`, `tx.c`, `sta_info.c`, `cfg80211.h` |
| `L4-P1-10` | P1 | `root/etc/uci-defaults/99-ark-router-wifi:L133,L145-L156,L179,L197,L230-L259` | Grava `he_twt_responder=0` (fora do schema 24.10/25.12), `channel=auto` em 6 GHz (contradiz `wifi.sh:L1127`), omite `EHT160`, desativa `wpa_group_rekey=0` globalmente, faz `sed -i` em `/etc/init.d/wpad` (quebra integridade de pacote) e dispara `ark-hardware-tune` sincronamente antes dos rádios subirem. | OpenWrt `25.12` `wireless.wifi-device.json`, `wpad.init`; `w1.fi/hostapd.conf:L2036-L2039` |
| `L4-P1-11` | P1 | `root/etc/hotplug.d/net/98-ark-mlo-bridge:L1-L34` | Carrega `common.sh` (~3.8k linhas) em todo evento `net` antes de filtrar `mld[0-9]*`; vincula qualquer `mld[0-9]*` à `lan` sem checar `wireless.$INTERFACE.network` (risco de vazamento L2 se MLD for Guest/VLAN); diverge do MLO upstream 25.12 (`netifd` gerencia `phyX-apY`). | OpenWrt `24.10`/`25.12` `sbin/hotplug-call`; `netifd/wireless.c:L415` |
| `L4-P2-01` | P2 | `root/usr/lib/ark/modules/wifi.sh:L207-L308` | `wifi_enhancer_status` / `wifi_enhancer_update_status`: escrita não-atômica em `/tmp/ark_wifi_enhancer.status`, falta de `json_escape` e sem proteção contra symlink `/tmp`. | POSIX `rename(2)` |
| `L4-P2-02` | P2 | `root/usr/lib/ark/modules/wifi.sh:L486-L513` | `wifi_mlo_status`: `grep -qE '=wifi-mld$' /etc/config/wireless` nunca casa com sintaxe de arquivo UCI; não detecta `option mlo '1'` (OpenWrt 25.12+); cache `/tmp/ark-iw-info.cache` não-atômico. | OpenWrt `25.12` `wireless.wifi-iface.json:L711` |
| `L4-P2-03` | P2 | `root/usr/lib/ark/modules/wifi.sh:L310-L346` | `wifi_qca_apply_roaming_tuning` não preserva `saved_*`, hardcodeia VAPs `ath2 wifi2_ap` para `enable_fils`, seta `wpa_group_rekey=0` e no branch QCA do Enhancer não aplica reload pós-commit. | `w1.fi/hostapd.conf:L2036-L2039` |
| `L4-P2-04` | P2 | `root/usr/lib/ark/modules/wifi.sh:L1310-L1390` | `wifi-txpower` sem validação numérica de dBm (quebra `validate.uc` em 25.12), falha em dispositivos 6 GHz-only (`L1314`) e zera `txpower_balanced` ao ajustar só 6 GHz. | OpenWrt `25.12` `wireless.wifi-device.json` |
| `L4-P2-05` | P2 | `root/usr/lib/ark/modules/wifi.sh:L101-L124` | `wifi_auto_enable_mesh_optimizations` dispara até 4 `wifi reload` concorrentes em background e mascara todos os erros com `\|\| true`. | `netifd/wireless.c:L472-L520` |
| `L4-P2-06` | P2 | `root/usr/lib/ark/modules/wifi.sh:L588-L605,L2601` | `handle_wifi` sem ramo `*)` (retorna `0` para `wifi*` desconhecido); ramo `wifi` não sincroniza `sae_password`; uso generalizado de `exit` em vez de `return` em módulo sourced. | `equipe-dashboard-control:L302-L305` |
| `L4-P2-07` | P2 | `root/usr/lib/ark/modules/wifi.sh:L913-L1002` | `wifi-add`: colisão de ID de 8 chars sobrescreve rede extra existente; permite criar AP WPA sem senha (`L916`); esquece `uci commit dhcp` ao criar rede `guest`. | `owrt2410_hostapd.sh:L715-L740` |
| `L4-P2-08` | P2 | `root/usr/lib/ark/modules/wifi.sh:L588,L1033,L1055,L1084` | `channels` grava canal sem validar inteiro/faixa; `handle_wifi()` não declara variáveis `local` (vazamento global em chamadas reentrantes). | POSIX Shell / BusyBox `ash` |
| `L4-P2-09` | P2 | `root/usr/lib/ark/modules/wifi.sh` + `99-ark-router-wifi` | Higiene POSIX/ShellCheck: `SC2155` (`L103,L162-164,L333,L362`), `SC2034` (`L25`), `SC2086` (`L551-578,L1411` e `99-ark-router-wifi:L20-195`), `SC2015` (`L885`), `SC2234` (`L1223`), e `ARK_ROOT` parcial em `99-ark-router-wifi`. | `shellcheck -s sh` |

---

## Referências consultadas (Parte 1)

1. Linux Kernel `v6.6` — `net/mac80211/debugfs.c`: https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.6
2. Linux Kernel `v6.12` — `net/mac80211/debugfs.c`: https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12
3. Linux Kernel `v6.6` e `v6.12` — `net/mac80211/tx.c`: https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/tx.c?h=v6.6 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/tx.c?h=v6.12
4. Linux Kernel `v6.6` e `v6.12` — `net/mac80211/sta_info.c` e `sta_info.h`: https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/sta_info.c?h=v6.12 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/sta_info.h?h=v6.12
5. Linux Kernel `v6.6` e `v6.12` — `net/mac80211/main.c` e `include/net/cfg80211.h`: https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/main.c?h=v6.12 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/cfg80211.h?h=v6.12
6. Linux Kernel `v6.12` — DFS/CAC `net/wireless/chan.c`, `net/wireless/reg.c`, `net/wireless/nl80211.c`, `net/mac80211/cfg.c`: https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/wireless/chan.c?h=v6.12 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/wireless/reg.c?h=v6.12
7. Linux Kernel `v6.12` — `drivers/net/wireless/ath/ath11k/{mac.c,reg.c}` e `ath12k/{mac.c,reg.c}` (ETSI weather radar 600 s CAC): https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/ath/ath11k/reg.c?h=v6.12 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/ath/ath12k/reg.c?h=v6.12
8. OpenWrt `mt76` (`master`) — `mac80211.c`, `mt7915/{debugfs.c,init.c,mmio.c,pci.c}`, `mt7996/{debugfs.c,init.c}`: https://raw.githubusercontent.com/openwrt/mt76/master/mac80211.c e https://raw.githubusercontent.com/openwrt/mt76/master/mt7915/debugfs.c
9. OpenWrt `openwrt-24.10` — `package/network/config/wifi-scripts`:
   - `files/sbin/wifi`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/sbin/wifi
   - `files/lib/netifd/hostapd.sh`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh
   - `files/lib/netifd/wireless/mac80211.sh`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh
   - `files/lib/wifi/mac80211.uc`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc
10. OpenWrt `openwrt-25.12` e `main` — `package/network/config/wifi-scripts` (ucode):
    - `files/sbin/wifi`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/sbin/wifi
    - `files-ucode/usr/share/ucode/wifi/{hostapd.uc,ap.uc,validate.uc,netifd.uc}`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/hostapd.uc e https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/validate.uc
    - `files-ucode/usr/share/schema/wireless.wifi-{device,iface}.json`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-device.json e https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json
    - `main` MLO (`ap.uc`, `iface.uc`, `wireless.wifi-iface.json`): https://raw.githubusercontent.com/openwrt/openwrt/main/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/ap.uc
11. OpenWrt `netifd` (`7901e66c5f273bceee8981bc8a0c8b0e60945f60`, `openwrt-24.10`) — `wireless.c` e `ubus.c`: https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/wireless.c e https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/ubus.c
12. OpenWrt `openwrt-24.10` e `openwrt-25.12` — `package/network/services/hostapd/{Makefile,files/hostapd-basic.config,files/hostapd-full.config,files/hostapd.uc,files/wpad.init}`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/hostapd/Makefile e https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd.uc
13. OpenWrt `openwrt-24.10` — DFS grace period patch: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/mac80211/patches/subsys/310-cfg80211-allow-grace-period-for-DFS-available-after-.patch
14. OpenWrt `openwrt-25.12` — `base-files/files/lib/functions.sh` (`default_postinst`) e `etc/init.d/boot`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh
15. `w1.fi` hostap — `hostapd/hostapd.conf`, `hostapd/config_file.c`, `src/ap/dfs.c`, `src/drivers/driver_nl80211_capa.c`: https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf e https://w1.fi/cgit/hostap/plain/src/ap/dfs.c
16. `wireless-regdb` — `db.txt` (`BR`, `DE`, `PA`): https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain/db.txt
17. OpenWrt `usteer` (`master`) — `local_node.c`, `ubus.c`, `openwrt/usteer/files/etc/init.d/usteer`: https://raw.githubusercontent.com/openwrt/usteer/master/local_node.c
18. OpenWrt Hotplug Docs e `sbin/hotplug-call` (`openwrt-24.10`/`openwrt-25.12`): https://openwrt.org/docs/guide-user/base-system/hotplug e https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call
19. POSIX Shell Command Language (`$$` em subshells e `case` patterns): https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html#tag_18_05_02
