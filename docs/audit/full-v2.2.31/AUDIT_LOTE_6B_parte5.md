# Auditoria ARK Router v2.2.31 — LOTE 6 Parte B (SPA Frontend — Parte 5: `devices.js`, `doctor_perf.js` e `storage_wol.js`)

- **Continuação direta de:** `docs/audit/full-v2.2.31/AUDIT_LOTE_6B_parte3.md` (onde constam o cabeçalho de versão `2.2.31`, a verificação consolidada de RPC/ACL, as fichas de `network.js` 71/71 e `netwatch.js` 68/68, e a tabela completa `## Achados do Lote` com todos os 32 achados `L6B-P0-301..311`, `L6B-P1-301..312`, `L6B-P2-301..309`).
- **Escopo deste arquivo (`AUDIT_LOTE_6B_parte5.md`):**
  - `src/modules/devices.js` (2020 linhas — **44/44** funções)
  - `src/modules/doctor_perf.js` (1720 linhas — **62/62** funções)
  - `src/modules/storage_wol.js` (1209 linhas — **42/42** funções)
  - **Subtotal Parte 5:** **148/148** funções | **Total consolidado Helper B (Parte 3 + Parte 5):** **287/287** funções (`100%`).

## Comando de contagem reproduzível (Parte 5)

```sh
for f in devices doctor_perf storage_wol; do
  printf "%-30s %d\n" "src/modules/$f.js" "$(rg -cP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt "src/modules/$f.js")"
done
```

| Arquivo | Linhas | Funções encontradas (`rg -cP -f`) | Funções auditadas |
|---|---:|---:|---:|
| `src/modules/devices.js` | 2020 | 44 | 44/44 |
| `src/modules/doctor_perf.js` | 1720 | 62 | 62/62 |
| `src/modules/storage_wol.js` | 1209 | 42 | 42/42 |
| **Subtotal Parte 5** | **4949** | **148** | **148/148** |

---

# 3. `src/modules/devices.js`

**Funções encontradas: 44 | Funções auditadas: 44/44**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/devices.js`

### `renderDevices()` (`src/modules/devices.js:L3-L914`) — Nota: C
- **O que faz e papel arquitetural:** Correlaciona leases DHCPv4/DHCPv6, `/proc/net/arp`, associações Wi-Fi/stations, fingerprints (DHCP Option 60), regras DSCP, limites de banda, protocolo IPv6/IPv4 e controle parental para renderizar (full ou atualização in-place) a tabela de dispositivos conectados `#ex-device-body`.
- **Contrato / forma correta de chamar:** `(data, rates)`. Exige `data.leases`, `data.mainAssoc`, `data.guestAssoc`, `data.names`, `data.hostHints`, `data.lanStatus`, `data.dhcpConfig`, `data.firewallConfig`, `data.equipeDashboardConfig`, `data.deviceStations`, `data.deviceFingerprints`, `data.arpTable`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L1001`, `src/modules/devices.js:L948,L961`.
- **Auditoria de engenharia:** Renderização segura contra XSS (hostnames, `vendor_class`, SSIDs e nomes entram exclusivamente via `[texto]` ou `.textContent`), e boa estratégia de atualização in-place para amortecer jitter visual na ordenação por velocidade (`4s`). Contudo, possui **4 defeitos reais**:
  1. **Achado P1 (`L6B-P1-306`):** (a) o badge `🎯 DMZ Ativa` é renderizado no ramo in-place (`L771-L773`), mas foi **omitido** no ramo full-render (`L842-L848`) — o usuário só vê a badge DMZ após o 2º ciclo de polling; (b) o ramo in-place retorna em `L811` **sem** atualizar `this.devices = devices` (`L896`) e os botões `Configurar` criados no full-render (`L888`: `L.bind(this.configureDevice, this, d)`) ficam presos à closure `d` antiga (se o IP, nome, banda ou fingerprint mudar durante updates in-place, abrir `Configurar` exibe dados obsoletos).
  2. **Achado P2 (`L6B-P2-302`):** fallback hardcoded de IP de laboratório `192.168.73.1` em `L9`, `L688` e `L870` (`d.ip === masterGwIp || d.ip === '192.168.73.1'`), podendo rotular erroneamente qualquer cliente `192.168.73.1` como `Roteador Principal (Gateway)` em modo AP.
  3. **Achado P2 (`L6B-P2-304`):** links `target="_blank"` em `L868-L887` omitem `rel="noopener noreferrer"` e montam `http://<d.ip>/` sem validar se `d.ip` é IPv4 (gerando URLs quebradas como `http://—/` ou IPv6 sem colchetes).
  4. **Achado P2 (`L6B-P2-309`):** seletor `body.querySelector('tr[data-mac="' + d.mac + '"]')` em `L734` interpola `d.mac` sem `CSS.escape()` (defensivo contra MAC malformado vindo de hints/leases).
- **Confronto com upstream:** `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`), `rel="noopener"` (`https://developer.mozilla.org/en-US/docs/Web/HTML/Attributes/rel/noopener`), `CSS.escape()` (`https://developer.mozilla.org/en-US/docs/Web/API/CSS/escape_static`).
- **Sugestão:**
```js
// Antes (src/modules/devices.js:L734,L810-L812,L842-L843,L888)
const row = body.querySelector('tr[data-mac="' + d.mac + '"]');
...
this.updateSecondaryBanner(devices, reservedMap);
return;
// (full-render L842 omite badge DMZ; L888 fecha sobre d)
'click': L.bind(this.configureDevice, this, d)

// Depois: unificar helper buildDeviceBadges(d, ...), buscar d atual por MAC e escapar seletor
const escMac = (window.CSS && CSS.escape) ? CSS.escape(d.mac) : String(d.mac).replace(/"/g, '\\"');
const row = body.querySelector('tr[data-mac="' + escMac + '"]');
...
this.devices = devices;
this.updateSecondaryBanner(devices, reservedMap);
return;
// Em full-render L842: incluir a mesma verificação this.dmzActive usada em L771-L773
// Em L868-L887: adicionar rel: 'noopener noreferrer' e validar IPv4 antes do href
// Em L888: buscar o objeto atual em this.devices por d.mac
'click': L.bind(function(mac) {
	const cur = (this.devices || []).find(function(x) { return x.mac === mac; }) || d;
	this.configureDevice(cur);
}, this, d.mac)
```
Impacto: elimina badge DMZ faltante no 1º render, remove closure obsoleta ao abrir modal, corrige segurança `noopener` e elimina IP hardcoded de laboratório.

### `renderDevices > isPrivateMac()` (`src/modules/devices.js:L65-L71`) — Nota: S
- **O que faz e papel arquitetural:** Detecta MAC localmente administrado (bit U/L = 1, segundo dígito hexadecimal em `{2, 6, A, E}` — típico de privacidade iOS/Android/Windows).
- **Contrato / forma correta de chamar:** `(mac)` → `boolean`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L703`.
- **Auditoria de engenharia:** Implementação IEEE 802 exata (`(octet0 & 0x02) !== 0`), trata strings vazias/curtas e delimitadores `:` ou `-`.
- **Confronto com upstream:** IEEE 802.3 / EUI-48 locally administered unicast bit (`x2`, `x6`, `xA`, `xE`).

### `renderDevices > detectDeviceCategory()` (`src/modules/devices.js:L158-L238`) — Nota: A
- **O que faz e papel arquitetural:** Classifica cada dispositivo em 10 categorias (`tv`, `console`, `printer`, `iot`, `computer`, `tablet`, `phone`, `other`) combinando DHCP Option 60 (`vendor_class`), prefixos OUI, regex de nome/SSID e tipo de conexão cabeada.
- **Contrato / forma correta de chamar:** `(mac, name, hostname, isWired, band, ssid, fp)` → string de categoria. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L700`.
- **Auditoria de engenharia:** Boa precedência (Option 60 antes de OUI/heurísticas) e regexes lineares sem risco de ReDoS. Pequena oportunidade de performance: as 5 listas OUI (`iotOuiPrefixes`, `tvOuiPrefixes`, `printerOuiPrefixes`, `consoleOuiPrefixes`, `appleOuiPrefixes`) são recriadas como arrays a cada chamada de `renderDevices()` e pesquisadas via `Array.prototype.indexOf` (`O(n)`) em vez de `Set` constante no escopo do módulo (`O(1)`).
- **Confronto com upstream:** DHCP Option 60 (RFC 2132) / IEEE OUI.
- **Sugestão:** Elevar as tabelas de OUI e regexes para constantes de módulo com `new Set(...)`. Impacto: reduz alocações a cada tick de 3s da tabela de dispositivos.

### `renderDevices > buildCategoryBadges()` (`src/modules/devices.js:L240-L295`) — Nota: A
- **O que faz e papel arquitetural:** Constrói os badges de categoria (Mestre, Secundário, Smart Home, TV, Console, PC, MAC Privado, IP Fixo/Dinâmico) e botões de fixação rápida (`🔒 Amarrar MAC`, `🔒 Fixar IP`).
- **Contrato / forma correta de chamar:** `(d, reservedIp, quickReserveFn)` → array de elementos DOM. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/devices.js:L753,L825`.
- **Auditoria de engenharia:** Seguro contra XSS (`[texto]` e atributos `title`), evita sugerir fixação IPv4 em clientes `ipv6_only` ou sem IPv4 válido (`L279,L289`). Pontos menores: textos sem `_t()` (`L6B-P2-308`) e tooltip `L252` usa fallback fixo `'192.168.1.2'` mesmo em outras sub-redes.
- **Confronto com upstream:** `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`).
- **Sugestão:** Passar textos de badges/tooltips por `_t()` e derivar o fallback de IP a partir de `lanPrefix`. Impacto: i18n e precisão em sub-redes não-`192.168.1.x`.

### `renderDevices > deviceWifiInfo()` (`src/modules/devices.js:L304-L349`) — Nota: A
- **O que faz e papel arquitetural:** Extrai banda (`2g`/`5g`/`6g`), SSID, RSSI, geração Wi-Fi (`wifi4`–`wifi7`), largura de canal, QAM, MLO e taxa PHY a partir dos mapas `mainAssoc`/`guestAssoc` e `deviceStations`.
- **Contrato / forma correta de chamar:** `(mac, ip)` → objeto de metadados Wi-Fi ou cabeado. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L502,L542,L590,L642,L670`.
- **Auditoria de engenharia:** Boa heurística com prioridade para `devStationsMap` (dados precisos de `iw`/`hostapd`) e fallback para `iwinfo` assoclist. Único ponto menor: em `L324`, quando `st.generation` vem ausente em rádio 5 GHz de roteador Wi-Fi 5 (802.11ac), o fallback assume `'wifi6'` / `'160 MHz'` mesmo quando `a.rx.vht` indica Wi-Fi 5.
- **Confronto com upstream:** OpenWrt `iwinfo assoclist` (`rx.vht`, `rx.he`, `rx.eht`, `rx.mhz`).
- **Sugestão:** Diferenciar `a && (a.rx && a.rx.he)` para Wi-Fi 6 vs `vht` para Wi-Fi 5 no fallback de `L323-L325`. Impacto: evita exibir selo Wi-Fi 6 falso em roteadores 802.11ac sem `deviceStations`.

### `renderDevices > renderNetworkCell()` (`src/modules/devices.js:L350-L433`) — Nota: A
- **O que faz e papel arquitetural:** Renderiza a célula "Rede / Conexão" exibindo SSID, banda, selo de geração Wi-Fi, badge `MLO ⚡`, RSSI em dBm e detalhes PHY (`Mbps • MHz • QAM`), ou `Cabo / LAN` / `Enlace Mesh / Mestre`.
- **Contrato / forma correta de chamar:** `(d)` → `HTMLElement`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L791,L860`.
- **Auditoria de engenharia:** 100% seguro contra XSS (SSID arbitrário entra via `[d.ssid]`). Reaproveitado de forma limpa tanto no ramo in-place quanto no full-render. Apenas omite `_t()` em rótulos como `'Enlace Mesh / Mestre'`, `'Cabo / LAN'` (`L6B-P2-308`).
- **Confronto com upstream:** `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`).
- **Sugestão:** Envolver rótulos literais em `_t()`. Impacto: i18n.

### `renderDevices > quickReserveFn (in-place)` (`src/modules/devices.js:L749-L752`) — Nota: A
- **O que faz e papel arquitetural:** Callback repassado a `buildCategoryBadges` no ramo in-place para encaminhar fixação rápida a `quickReserveSecondary` ou `quickReserveIot`.
- **Contrato / forma correta de chamar:** `(type, dev)` vinculado com `L.bind(..., this)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/devices.js:L252,L290` (via `L753`).
- **Auditoria de engenharia:** Duplicado idêntico em `L821-L824` (full-render) e recriado dentro do `forEach` para cada linha.
- **Confronto com upstream:** `LuCI.bind`.
- **Sugestão:** Declarar uma única função `quickReserveFn` fora dos dois loops `forEach`. Impacto: elimina duplicação e alocações por linha.

### `renderDevices > quickReserveFn (full)` (`src/modules/devices.js:L821-L824`) — Nota: A
- **O que faz e papel arquitetural:** Mesma delegação de fixação rápida para o ramo full-render da tabela.
- **Contrato / forma correta de chamar:** `(type, dev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/devices.js:L252,L290` (via `L825`).
- **Auditoria de engenharia:** Cópia literal de `L749-L752`.
- **Confronto com upstream:** `LuCI.bind`.
- **Sugestão:** Unificar com `L749-L752` em uma definição única no escopo de `renderDevices`. Impacto: manutenção mais limpa.

### `sortDevices()` (`src/modules/devices.js:L915-L930`) — Nota: S
- **O que faz e papel arquitetural:** Ordena o array `devices` in-place por `'total'`, `'now'` ou `'name'` respeitando direção (`asc`/`desc`) e critério determinístico de desempate (MAC ou nome com `numeric: true`).
- **Contrato / forma correta de chamar:** `(devices)` array mutado in-place. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L713`.
- **Auditoria de engenharia:** Ordenação estável e determinística (`localeCompare` com `numeric: true, sensitivity: 'base'` e desempate por MAC), evitando saltos aleatórios entre dispositivos empatados em 0 B/s.
- **Confronto com upstream:** `String.prototype.localeCompare` ECMAScript.

### `sortDevices > metric()` (`src/modules/devices.js:L917-L921`) — Nota: S
- **O que faz e papel arquitetural:** Extrai a chave de ordenação (nome em minúsculas, total RX+TX em bytes ou taxa instantânea RX+TX).
- **Contrato / forma correta de chamar:** `(d)` → `string | number`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L923`.
- **Auditoria de engenharia:** Trata `NaN`/`undefined` via `Number(...) || 0`. Pura e segura.
- **Confronto com upstream:** N/A.

### `setDeviceSort()` (`src/modules/devices.js:L931-L949`) — Nota: A
- **O que faz e papel arquitetural:** Altera o critério de ordenação da tabela (`total`/`now`/`name`), define direção padrão intuitiva (`asc` para nome, `desc` para métricas), atualiza o rótulo do botão de direção e força reordenação imediata.
- **Contrato / forma correta de chamar:** `(key)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/render.js:L247`.
- **Auditoria de engenharia:** Zera `lastDeviceReorderTime` e ativa `forceDeviceReorder = true` corretamente para responder sem delay de 4s. Único ponto menor: strings `'A → Z'`, `'Maior primeiro'` sem `_t()`.
- **Confronto com upstream:** N/A.
- **Sugestão:** Usar `_t()` nos textos de direção (e extrair helper compartilhado com `toggleDeviceSortDirection`). Impacto: i18n e DRY.

### `toggleDeviceSortDirection()` (`src/modules/devices.js:L950-L962`) — Nota: A
- **O que faz e papel arquitetural:** Inverte `this.deviceSortDir` (`asc` ↔ `desc`), atualiza o botão e re-renderiza a tabela imediatamente.
- **Contrato / forma correta de chamar:** `(button)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/render.js:L248`.
- **Auditoria de engenharia:** Null-check em `button` e `this.currentData`, sem vazamentos. Falta `_t()` nos rótulos de direção (`L6B-P2-308`).
- **Confronto com upstream:** N/A.
- **Sugestão:** Aplicar `_t()` e compartilhar formatação de rótulo com `setDeviceSort`. Impacto: i18n.

### `quickReserveSecondary()` (`src/modules/devices.js:L963-L978`) — Nota: B
- **O que faz e papel arquitetural:** Reserva no DHCP o IP de um roteador secundário/ponto adicional via `device-reserve-secondary` e recarrega a página após 1,5s.
- **Contrato / forma correta de chamar:** `(d)` dispositivo com `mac`, `ip`, `name`. RPC: `['device-reserve-secondary', d.mac, targetIp, targetName]` — conferido 1:1 com `devices.sh:L1861-L1897`.
- **Chamadores reais e ordem:** `src/modules/devices.js:L750,L822,L1044`.
- **Auditoria de engenharia:** Excelente: usa `checkControlResult` (`L967`) e trata `.catch()` (`L975`). Porém: (1) em `L964`, se `d.ip` for `'IPv6 Puro'` ou um endereço IPv6 (`:`), envia-o como `targetIp` em vez de validar IPv4; (2) em `L973` força `window.location.reload()` completo em vez de `fetchData().then(update)` como `quickReserveIot` (`L1005`), gerando piscada desnecessária; (3) ausência de trava contra duplo-clique.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `devices.sh:L1861-L1897`.
- **Sugestão:** Validar `targetIp` com `/^(?:\d{1,3}\.){3}\d{1,3}$/` (exibindo aviso se não houver IPv4) e preferir `this.fetchData().then(L.bind(this.update, this))` após sucesso. Impacto: evita erro de IP inválido e melhora fluidez da SPA.

### `quickReserveIot()` (`src/modules/devices.js:L979-L1014`) — Nota: A
- **O que faz e papel arquitetural:** Fixa o IP atual de dispositivos recomendados (IoT, impressora, Smart TV, console, PC) via `device-reserve-quick` e atualiza a tabela sem reload completo.
- **Contrato / forma correta de chamar:** `(d)`. RPC: `['device-reserve-quick', d.mac, targetIp, rawName]` — conferido 1:1 com `devices.sh:L1898-L1929`.
- **Chamadores reais e ordem:** `src/modules/devices.js:L751,L823`.
- **Auditoria de engenharia:** Verifica `r.code !== 0`, trata `.catch()`, valida `targetIp` e atualiza suavemente via `this.fetchData().then(this.update)`. Ponto menor: `L980` poderia também rejeitar `'IPv6 Puro'`/`':'` diretamente (hoje só o botão em `L289` filtra) e envolver mensagens em `_t()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `devices.sh:L1898-L1929`.
- **Sugestão:** Trocar `L980` para validar `/^(?:\d{1,3}\.){3}\d{1,3}$/.test(d.ip || '')` e aplicar `_t()` nas mensagens. Impacto: robustez defensiva e i18n.

### `updateSecondaryBanner()` (`src/modules/devices.js:L1015-L1076`) — Nota: B
- **O que faz e papel arquitetural:** Exibe ou oculta o banner `#ex-secondary-routers-banner` listando todos os roteadores secundários/pontos adicionais detectados na rede com status de amarração DHCP e link para abrir o painel de cada um.
- **Contrato / forma correta de chamar:** `(devices, reservedMap)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L810,L897`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `[sr.name]`, `[srIp]` e `replaceChildren`). Contudo:
  1. **Achado P2 (`L6B-P2-302`):** exibe rótulos hardcoded `'🔒 MAC Amarrado (.2)'` (`L1035`) e `'🔒 Amarrar MAC (.2)'` (`L1046`) mesmo quando `srIp` termina em outro octeto (por exemplo `.3`, `.10` ou `.50`)!
  2. **Achado P2 (`L6B-P2-304`):** link `target="_blank"` em `L1047-L1052` omite `rel="noopener noreferrer"` e monta `http://' + srIp + '/'` sem validar IPv4.
- **Confronto com upstream:** `rel="noopener"` (`https://developer.mozilla.org/en-US/docs/Web/HTML/Attributes/rel/noopener`).
- **Sugestão:** Derivar o sufixo real `'.' + srIp.split('.').pop()` (quando IPv4 válido) ou exibir `srIp`, adicionar `rel: 'noopener noreferrer'` e validar `srIp` antes de gerar o `href`. Impacto: informação precisa em redes com múltiplos pontos secundários e segurança contra reverse tabnabbing.

### `updateSecondaryBanner > click [Amarrar MAC]` (`src/modules/devices.js:L1042-L1045`) — Nota: S
- **O que faz e papel arquitetural:** Impede propagação do evento e dispara `this.quickReserveSecondary(sr)` para o roteador secundário correspondente.
- **Contrato / forma correta de chamar:** Handler `click` vinculado via `L.bind`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1042`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** `Event.stopPropagation`.

### `flushStaleLeases()` (`src/modules/devices.js:L1077-L1108`) — Nota: S
- **O que faz e papel arquitetural:** Executa `flush-stale-leases` para remover concessões DHCP obsoletas, exibe contagem purgada com tradução (`translateText`) e agenda `scheduleAdaptiveRefresh(100)`.
- **Contrato / forma correta de chamar:** `this.flushStaleLeases()`. RPC: `['flush-stale-leases']` (`devices.sh:L2312`).
- **Chamadores reais e ordem:** `src/modules/render.js:L2134`.
- **Auditoria de engenharia:** Padrão ouro do módulo: desabilita botão durante execução, usa `checkControlResult`, trata JSON com `try/catch`, reabilita no sucesso e no `.catch()`, usa `translateText` e atualiza sem reload completo.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `devices.sh:L2312`.

### `togglePassword()` (`src/modules/devices.js:L1110`) — Nota: B
- **O que faz e papel arquitetural:** Alterna o desfoque (`blur(5px)` / `none`) de um campo de senha Wi-Fi identificado por `id` e atualiza o rótulo do botão (`Ocultar senha` / `Ver senha`).
- **Contrato / forma correta de chamar:** `(id, button)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/render.js:L224`.
- **Auditoria de engenharia:** **Achado P2 (`L6B-P2-309`):** acessa `n.dataset.hidden` e `button.textContent` sem verificar `if (!n || !button) return;`, podendo lançar `TypeError` se o elemento não existir no DOM; também omite `_t()` nos rótulos.
- **Confronto com upstream:** DOM `HTMLElement.dataset`.
- **Sugestão:**
```js
// Antes (src/modules/devices.js:L1110)
togglePassword: function(id, button) { const n=document.getElementById(id), hidden=n.dataset.hidden!=='0'; n.dataset.hidden=hidden?'0':'1'; n.style.filter=hidden?'none':'blur(5px)'; button.textContent=hidden?'Ocultar senha':'Ver senha'; },

// Depois
togglePassword: function(id, button) {
	const n = document.getElementById(id);
	if (!n) return;
	const hidden = n.dataset.hidden !== '0';
	n.dataset.hidden = hidden ? '0' : '1';
	n.style.filter = hidden ? 'none' : 'blur(5px)';
	if (button) button.textContent = hidden ? _t('Ocultar senha') : _t('Ver senha');
},
```
Impacto: elimina `TypeError` em DOM dinâmico e adiciona i18n.

### `configureDevice()` (`src/modules/devices.js:L1111-L2019`) — Nota: D
- **O que faz e papel arquitetural:** Consulta `device-status <mac>` e abre o modal completo de configuração individual do aparelho (nome amigável, reserva DHCP, prioridade SQM/DSCP, rota Multi-WAN, limite de banda + bypass LAN, protocolo IPv4/IPv6, controle parental/AdGuard, Wake-on-LAN, DNS DHCP Option 6 e DMZ) persistindo tudo via `device-save` (19 argumentos).
- **Contrato / forma correta de chamar:** `(device)`. RPCs: `['device-status', device.mac]` (`devices.sh:L1930-L1960`), `['wol-target-save', ...]` (`storage_wol.sh:L821-L865`) e `['device-save', mac, name, mode, ip, prio, dscp, wanRoute, limEn, limDown, limUp, parMode, parBlock, safeSearch, servList, lanBypass, ipProto, customDns, dmz]` (`devices.sh:L2018-L2170` — 19 argumentos conferidos 1:1).
- **Chamadores reais e ordem:** `src/modules/devices.js:L888`.
- **Auditoria de engenharia:** Boa checagem `if (result.code)` / `if (r.code)` e bom uso de `reloadAfterExpectedDisconnect`. Porém possui **3 achados confirmados** (incluindo o handler inline de salvar em `L1987-L2015`):
  1. **Achado P0 (`L6B-P0-308` — contrato IPv4 quebrado em `L1956` e `L1995`):** em `L1995` (`finalIp = isV6Only ? '' : (isReserved ? ipInput.value.trim() : (device.ip || state.ip || ''))`), se o dispositivo estiver em modo `dual_stack`/`ipv4_only` mas sem IPv4 atual (`device.ip` é `'—'`, `'IPv6 Puro'` ou endereço IPv6), o frontend envia essa string não-IPv4 como `$5` (`finalIp`) para `device-save`. Em `devices.sh:L2125`, o fallback `[ -z "$ip" ]` para localizar IPv4 só roda se `$ip` estiver vazio — logo o valor `'—'`/IPv6 burla o fallback e quebra política de rota WAN/DMZ! O mesmo ocorre em `L1956` com `wol-target-save`, que rejeita o endereço em `storage_wol.sh:L836-L837` (`"Endereco IPv4 invalido"`).
  2. **Achado P1 (`L6B-P1-309`):** `L2010` (pós-save) e `L2018` (`.catch()` do `device-status`) chamam `ui.hideModal()` diretamente em vez de `closeModal()` (apesar do botão `Cancelar` em `L1987` usar `closeModal`).
  3. **Achado P2 (`L6B-P2-302`):** placeholder hardcoded de laboratório `192.168.73.120` em `L1118`.
- **Confronto com upstream:** `devices.sh:L2018-L2170`, `storage_wol.sh:L836-L837`, `formatters.js:L576`, IETF RFC 8925 (`https://datatracker.ietf.org/doc/html/rfc8925`).
- **Sugestão:**
```js
// Antes (src/modules/devices.js:L1995,L2010,L2018)
const finalIp = isV6Only ? '' : (isReserved ? ipInput.value.trim() : (device.ip || state.ip || ''));
...
ui.hideModal();

// Depois
const ipv4Re = /^(?:\d{1,3}\.){3}\d{1,3}$/;
const validCurrentIpv4 = ipv4Re.test(device.ip || '') ? device.ip : (ipv4Re.test(state.ip || '') ? state.ip : '');
const finalIp = isV6Only ? '' : (isReserved ? ipInput.value.trim() : validCurrentIpv4);
// Em L2010 e L2018: usar closeModal();
```
Impacto: corrige falha real ao salvar dispositivos sem IPv4 ou IPv6-only e garante limpeza de scroll do modal.

### `configureDevice > click [reserveBtnAuto]` (`src/modules/devices.js:L1124`) — Nota: S
- **O que faz e papel arquitetural:** Alterna a reserva DHCP do formulário para modo automático (`updateReserveMode(false)`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1124`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `configureDevice > click [reserveBtnFixed]` (`src/modules/devices.js:L1130`) — Nota: S
- **O que faz e papel arquitetural:** Alterna a reserva DHCP do formulário para IP fixo (`updateReserveMode(true)`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1130`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `configureDevice > updateReserveMode()` (`src/modules/devices.js:L1135-L1170`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza classes `.active` dos botões de reserva e reconstrói `reserveDescBox` exibindo o campo `ipInput` e aviso de concessão estática quando `reserved=true`.
- **Contrato / forma correta de chamar:** `(reserved)` booleano. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1124,L1130,L1172,L1663`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `[device.mac]`, `[device.ip]`). Pontos menores: `L1139` usa `reserveDescBox.innerHTML = ''` (preferível `replaceChildren()`) e `L1168` chama `ipInput.focus()` incondicionalmente mesmo no mobile (abrindo o teclado virtual ao abrir o modal de um dispositivo já reservado, contradizendo a guarda de `L2017`).
- **Confronto com upstream:** `Element.replaceChildren` / `LuCI.dom`.
- **Sugestão:** Usar `reserveDescBox.replaceChildren(...)` e só focar `ipInput` em desktop (ou quando acionado por clique do usuário). Impacto: evita teclado virtual intrusivo ao abrir modal no celular.

### `configureDevice > updatePrioritySelection()` (`src/modules/devices.js:L1350-L1363`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza a seleção visual de prioridade SQM (`none`/`gamer`/`video`) e renderiza a descrição explicativa correspondente (mais dica anti-abuso na Fila Gamer).
- **Contrato / forma correta de chamar:** `(newId)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1369,L1374`.
- **Auditoria de engenharia:** Seguro (`[matched.desc]`). Apenas usa `descContainer.innerHTML = ''` (`L1356`) em vez de `replaceChildren()` e omite `_t()`.
- **Confronto com upstream:** `LuCI.dom`, RFC 8290 (`https://datatracker.ietf.org/doc/html/rfc8290`).
- **Sugestão:** Trocar por `replaceChildren` e envolver strings em `_t()`. Impacto: higiene DOM e i18n.

### `configureDevice > click [priorityBtn]` (`src/modules/devices.js:L1369`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona o perfil de prioridade DSCP clicado (`updatePrioritySelection(item.id)`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1369`.
- **Auditoria de engenharia:** Delegação direta limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > updateWanRouteSelection()` (`src/modules/devices.js:L1403-L1416`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza os botões de Policy Routing (`default`, `wan`, `wan2`, …) e exibe a descrição da rota escolhida.
- **Contrato / forma correta de chamar:** `(newId)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1422,L1427`.
- **Auditoria de engenharia:** Seguro contra XSS (`[matched.desc]`). Usa `wanDescBox.innerHTML = ''` (`L1409`) em vez de `replaceChildren()` e omite `_t()`.
- **Confronto com upstream:** `LuCI.dom`.
- **Sugestão:** Trocar por `replaceChildren` e aplicar `_t()`. Impacto: higiene DOM e i18n.

### `configureDevice > click [wanRouteBtn]` (`src/modules/devices.js:L1422`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona a interface WAN de saída clicada (`updateWanRouteSelection(item.id)`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1422`.
- **Auditoria de engenharia:** Delegação direta limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > updateLanBypassUI()` (`src/modules/devices.js:L1507-L1523`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza cores, pílula e texto explicativo do bloco de Bypass de Rede Local conforme `lanBypassToggle.checked`.
- **Contrato / forma correta de chamar:** `updateLanBypassUI()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1541,L1542`.
- **Auditoria de engenharia:** Seguro (`textContent`), lógica clara e coerente com o backend (`devices.sh`). Apenas sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** N/A.
- **Sugestão:** Envolver os textos em `_t()`. Impacto: i18n.

### `configureDevice > updatePresetActive()` (`src/modules/devices.js:L1545-L1558`) — Nota: S
- **O que faz e papel arquitetural:** Destaca o preset de limite de banda correspondente aos inputs atuais e alterna visibilidade de `limitFieldsRow` e `limitLanBypassBlock`.
- **Contrato / forma correta de chamar:** `updatePresetActive()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1575,L1582-L1587`.
- **Auditoria de engenharia:** Determinístico, sem efeitos colaterais e sem mutação desnecessária de DOM.
- **Confronto com upstream:** N/A.

### `configureDevice > click [limitPresetBtn]` (`src/modules/devices.js:L1565-L1576`) — Nota: S
- **O que faz e papel arquitetural:** Aplica o preset clicado (desativando limite quando `0/0` ou preenchendo `downInput`/`upInput` e marcando `limitToggle.checked = true`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1565`.
- **Auditoria de engenharia:** Limpo e imediato.
- **Confronto com upstream:** N/A.

### `configureDevice > click [ipv6BtnDual]` (`src/modules/devices.js:L1617`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona modo `dual_stack` (`setIpProtocol('dual_stack', true)`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1617`.
- **Auditoria de engenharia:** Delegação direta limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > click [ipv6BtnOnly]` (`src/modules/devices.js:L1626`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona modo `ipv6_only` somente se o IPv6 global não estiver desabilitado (`!globalIpv6Disabled`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1626`.
- **Auditoria de engenharia:** Proteção dupla (`disabled` no botão + guarda lógica `if (!globalIpv6Disabled)`).
- **Confronto com upstream:** IETF RFC 8925 (`https://datatracker.ietf.org/doc/html/rfc8925`).

### `configureDevice > click [ipv6BtnBlocked]` (`src/modules/devices.js:L1633`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona modo `ipv4_only` (`setIpProtocol('ipv4_only', true)`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1633`.
- **Auditoria de engenharia:** Delegação direta limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > setIpProtocol()` (`src/modules/devices.js:L1643-L1670`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza o estado visual dos 3 modos de protocolo (`dual_stack`, `ipv6_only`, `ipv4_only`) e desativa a reserva IPv4 automaticamente quando o usuário clica em `ipv6_only`.
- **Contrato / forma correta de chamar:** `(proto, fromClick)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1617,L1626,L1633,L1671`.
- **Auditoria de engenharia:** Coerente com a lógica de salvamento em `L1993-L2006` (zera DMZ, DNS IPv4 e rota WAN em `ipv6_only`). Excelente usar `textContent`. Apenas omite `_t()` nas descrições (`L6B-P2-308`).
- **Confronto com upstream:** IETF RFC 8925 (`https://datatracker.ietf.org/doc/html/rfc8925`).
- **Sugestão:** Envolver os textos de status/descrição em `_t()`. Impacto: i18n.

### `configureDevice > click [parModeDefaultBtn]` (`src/modules/devices.js:L1715`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona política parental `'default'` (`updateParentalModeUI('default')`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1715`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > click [parModeBypassBtn]` (`src/modules/devices.js:L1721`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona política parental `'bypass'` (sem filtragem AdGuard).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1721`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > click [parModeCustomBtn]` (`src/modules/devices.js:L1727`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona política parental `'custom'` (filtro individual por dispositivo).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1727`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `configureDevice > makeSimpleToggleRow()` (`src/modules/devices.js:L1732-L1743`) — Nota: S
- **O que faz e papel arquitetural:** Helper local que constrói uma linha estilizada com título, descrição e switch `<label class="ex-switch">`.
- **Contrato / forma correta de chamar:** `(title, desc, input)` → `HTMLElement`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1745,L1751`.
- **Auditoria de engenharia:** Seguro (`[title]`, `[desc]`), sem XSS e reaproveitado de forma limpa.
- **Confronto com upstream:** `LuCI.dom`.

### `configureDevice > renderChip()` (`src/modules/devices.js:L1763-L1773`) — Nota: A
- **O que faz e papel arquitetural:** Renderiza o conteúdo interno de um chip de bloqueio de app/serviço (TikTok, YouTube, Instagram, Facebook, Roblox, Free Fire, Minecraft) via `btn.replaceChildren()`.
- **Contrato / forma correta de chamar:** `(btn, checked)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1789,L1792`.
- **Auditoria de engenharia:** Seguro (`replaceChildren` + `[opt.name]`). Ponto menor: falta `aria-pressed` no chip e `_t('BLOQUEADO')`.
- **Confronto com upstream:** ARIA `button` role (`https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`).
- **Sugestão:** Definir `btn.setAttribute('aria-pressed', checked ? 'true' : 'false')` e `_t('BLOQUEADO')`. Impacto: acessibilidade e i18n.

### `configureDevice > click [serviceChip]` (`src/modules/devices.js:L1778-L1790`) — Nota: S
- **O que faz e papel arquitetural:** Adiciona ou remove `opt.id` no `Set` `selectedServices`, atualiza classe `.active`, tooltip e re-renderiza o chip.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1778`.
- **Auditoria de engenharia:** Uso idiomático de `Set`, sem mutações globais até o usuário clicar em Salvar.
- **Confronto com upstream:** ECMAScript `Set`.

### `configureDevice > updateParentalModeUI()` (`src/modules/devices.js:L1797-L1824`) — Nota: A
- **O que faz e papel arquitetural:** Alterna o conteúdo de `parDetailContainer` conforme o modo parental (`custom`, `bypass` ou `default`).
- **Contrato / forma correta de chamar:** `(mode)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1715,L1721,L1727,L1826`.
- **Auditoria de engenharia:** Seguro (reaproveita nós `rowParBlock`, `rowSafeSearch`, `servicesWrap` preservando o estado dos toggles ao alternar abas!). Apenas usa `parDetailContainer.innerHTML = ''` (`L1802`) em vez de `replaceChildren()` e omite `_t()`.
- **Confronto com upstream:** `LuCI.dom`.
- **Sugestão:** Trocar por `replaceChildren()` e aplicar `_t()`. Impacto: higiene DOM e i18n.

### `configureDevice > updateDnsPresetActive()` (`src/modules/devices.js:L1861-L1871`) — Nota: S
- **O que faz e papel arquitetural:** Marca `.active` no botão preset de DNS cujo valor coincide com `customDnsInput.value` (completo ou servidor primário).
- **Contrato / forma correta de chamar:** `updateDnsPresetActive()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1880,L1887-L1889`.
- **Auditoria de engenharia:** Normaliza espaços (`replace(/\s+/g, '')`) corretamente antes de comparar.
- **Confronto com upstream:** N/A.

### `configureDevice > click [dnsPresetBtn]` (`src/modules/devices.js:L1878-L1881`) — Nota: S
- **O que faz e papel arquitetural:** Preenche `customDnsInput.value` com o preset DNS selecionado e sincroniza destaque visual.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1878`.
- **Auditoria de engenharia:** Limpo e direto.
- **Confronto com upstream:** N/A.

### `configureDevice > click [Acordar Wake]` (`src/modules/devices.js:L1946-L1948`) — Nota: B
- **O que faz e papel arquitetural:** Dispara pacote mágico Wake-on-LAN para o aparelho atual chamando `selfDev.triggerWolWake(device.mac, name.value.trim() || device.name, 'br-lan', ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Delega para `storage_wol.js:L968`.
- **Chamadores reais e ordem:** `src/modules/devices.js:L1946`.
- **Auditoria de engenharia:** Delegação correta de argumentos, porém é atingida pelo bug `L6B-P0-307` em `triggerWolWake` (`storage_wol.js:L974-L982`), onde erro de `etherwake` ainda dispara `setTimeout` sobrescrevendo o botão; além disso, fixa `'br-lan'` em vez de usar a interface real do dispositivo se houver VLAN/guest.
- **Confronto com upstream:** `storage_wol.js:L968`, `storage_wol.sh:L865`.
- **Sugestão:** Corrigir `triggerWolWake` (`L6B-P0-307`) para preservar e restaurar o rótulo original somente após sucesso. Impacto: elimina corrupção de estado do botão em falhas WoL.

### `configureDevice > click [Fixar no WoL]` (`src/modules/devices.js:L1953-L1965`) — Nota: D
- **O que faz e papel arquitetural:** Salva o aparelho nos favoritos de Wake-on-LAN via `wol-target-save` e atualiza o card WoL.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['wol-target-save', mac, name, ip, iface]` (`storage_wol.sh:L821-L865`).
- **Chamadores reais e ordem:** `src/modules/devices.js:L1953`.
- **Auditoria de engenharia:** Usa `checkControlResult` e `.catch()` corretamente, porém possui **Achado P0 (`L6B-P0-308`)**: em `L1956`, passa `ipInput.value.trim() || device.ip || ''` como `$4` para `wol-target-save`. Quando o aparelho é IPv6-only ou sem IPv4 (`device.ip` é `'IPv6 Puro'`, `'—'` ou endereço IPv6), o backend `storage_wol.sh:L836-L837` rejeita a string com `"Endereco IPv4 invalido"` e impede favoritar o dispositivo (embora o IP seja opcional no backend quando vazio!).
- **Confronto com upstream:** `storage_wol.sh:L821-L865` (aceita `$4` vazio, mas valida regex IPv4 se não vazio).
- **Sugestão:**
```js
// Antes (src/modules/devices.js:L1956)
fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-target-save', device.mac, name.value.trim() || device.name || 'PC LAN', ipInput.value.trim() || device.ip || '', 'br-lan'])

// Depois
const rawWolIp = ipInput.value.trim() || device.ip || '';
const wolIpv4 = /^(?:\d{1,3}\.){3}\d{1,3}$/.test(rawWolIp) ? rawWolIp : '';
fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-target-save', device.mac, name.value.trim() || device.name || 'PC LAN', wolIpv4, 'br-lan'])
```
Impacto: permite favoritar dispositivos IPv6-only ou sem lease IPv4 no Wake-on-LAN sem erro espúrio.

---

# 4. `src/modules/doctor_perf.js`

**Funções encontradas: 62 | Funções auditadas: 62/62**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/doctor_perf.js`

### `showHighRamZramConfirmModal()` (`src/modules/doctor_perf.js:L3-L54`) — Nota: B
- **O que faz e papel arquitetural:** Exibe modal de confirmação com trava temporal de 5 segundos antes de forçar a ativação de ZRAM (`zram-toggle 1`) em roteadores com RAM física abundante (`>= 512 MB`).
- **Contrato / forma correta de chamar:** `(f)` objeto de feature ZRAM (`f.mem_total_mb`). RPC: `['zram-toggle', '1']` (`system.sh:L1773`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1133`, `src/modules/system.js:L3154`.
- **Auditoria de engenharia:** Boa proteção UX (contagem regressiva de 5s + `_t()` em todas as mensagens + verificação `if (r.code)`). Contudo: (1) em `L24`, usa `ui.hideModal()` em vez de `closeModal()` (**`L6B-P1-309`**); (2) em `L6-L16`, o `setInterval` de 100ms não verifica `document.body.contains(finalButton)` — se o usuário fechar o modal via `Escape` ou clique no backdrop (sem clicar em Cancelar), o timer continua rodando por até 5s em nó desconectado (**`L6B-P2-309`**).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), `formatters.js:L576`, `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão:** Checar `if (!document.body.contains(finalButton)) { window.clearInterval(timer); return; }` no tick do `setInterval` e usar `closeModal()` em `L24` e `L48`. Impacto: elimina timer órfão e restaura scroll no mobile.

### `showHighRamZramConfirmModal > click [Cancelar]` (`src/modules/doctor_perf.js:L48`) — Nota: B
- **O que faz e papel arquitetural:** Cancela o `setInterval` da trava de 5s e fecha o modal ZRAM.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L48`.
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-309`):** chama `ui.hideModal()` diretamente em vez de `closeModal()`.
- **Confronto com upstream:** `formatters.js:L576`.
- **Sugestão:** Substituir `ui.hideModal()` por `closeModal()`. Impacto: limpeza correta de `modal-open` e scroll.

### `showLowEndMipsZramConfirmModal()` (`src/modules/doctor_perf.js:L55-L89`) — Nota: B
- **O que faz e papel arquitetural:** Modal de aviso específico para roteadores MIPS single-core antes de ativar ZRAM em modo conservador (`swappiness=15`, teto `32 MB`) via `zram-toggle 1`.
- **Contrato / forma correta de chamar:** `(f)`. RPC: `['zram-toggle', '1']` (`system.sh:L1773`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1137`, `src/modules/system.js:L3155`.
- **Auditoria de engenharia:** Verifica `if (r.code)`, usa `_t()` consistentemente e reabilita o botão em `.catch()`. Porém em `L62` e no botão Cancelar `L84` (`click: ui.hideModal`) chama `ui.hideModal` diretamente (**`L6B-P1-309`**).
- **Confronto com upstream:** `LuCI.ui.hideModal`, `formatters.js:L576`.
- **Sugestão:** Trocar `ui.hideModal` em `L62` e `L84` por `closeModal`. Impacto: restauração segura de scroll no mobile.

### `openDnsTurboModal()` (`src/modules/doctor_perf.js:L90-L528`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `dns-turbo-status` e abre modal completo para configurar servidores DNS primário/secundário (IPv4/IPv6), disparo paralelo (`allservers`), tamanho de cache `dnsmasq`, benchmark automático e transporte Dual-DoH (`https-dns-proxy`, RFC 8484).
- **Contrato / forma correta de chamar:** `this.openDnsTurboModal()`. RPCs: `['dns-turbo-status']`, `['dns-turbo-benchmark', ...]`, `['dns-turbo-doh', '0'|'1']`, `['dns-turbo-save', alls, s1, s2, '', '', '0', cache]` — conferidos 1:1 com `system.sh:L1076-L1355`.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L397,L1070`, `src/modules/render.js:L2503`.
- **Auditoria de engenharia:** Boa blindagem contra bloqueadores DNS (`hasDnsBlocker` / AdGuard Home) e títulos seguros. Pontos de atenção: (1) `L93-L95` não verifica `if (r.code)` ao carregar `dns-turbo-status`, podendo abrir formulário preenchido com defaults falsos em caso de falha backend; (2) `L511` chama `ui.hideModal()` em vez de `closeModal()` (`L6B-P1-309`); (3) ausência de `_t()` em todos os textos do modal (`L6B-P2-308`).
- **Confronto com upstream:** IETF RFC 8484 (`https://datatracker.ietf.org/doc/html/rfc8484`), `system.sh:L1076-L1355`.
- **Sugestão:** Checar `if (r.code) throw new Error(r.stderr || 'Falha ao consultar DNS Turbo');` em `L94` (aproveitando o `.catch()` já existente em `L525`) e usar `closeModal()` em `L511`. Impacto: evita exibir defaults enganosos em erro de leitura.

### `openDnsTurboModal > click [Aplicar Recomendado]` (`src/modules/doctor_perf.js:L186-L190`) — Nota: S
- **O que faz e papel arquitetural:** Define `cacheSelect` e `customCacheInput` para `recCache` (calculado conforme a RAM do roteador) e oculta o campo customizado.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L186`.
- **Auditoria de engenharia:** Simples, seguro e determinístico.
- **Confronto com upstream:** `dnsmasq` `--cache-size`.

### `openDnsTurboModal > applyPreset()` (`src/modules/doctor_perf.js:L204-L210`) — Nota: S
- **O que faz e papel arquitetural:** Preenche `ipInputs[0..1]` com os IPs do preset escolhido e reseta os badges de latência para `'— ms'`.
- **Contrato / forma correta de chamar:** `(arr)` array de strings IP. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L217,L223,L229,L235,L241,L247,L253,L259,L284`.
- **Auditoria de engenharia:** Seguro (`value`, `textContent`), sem efeitos colaterais fora do modal.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset Dual-Stack]` (`src/modules/doctor_perf.js:L217`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset Dual-Stack `1.1.1.1` (Cloudflare IPv4) + `2001:4860:4860::8888` (Google IPv6).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L217`.
- **Auditoria de engenharia:** Endereços anycast públicos oficiais válidos.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset IPv6 Cloudflare + Google]` (`src/modules/doctor_perf.js:L223`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv6 puro `2606:4700:4700::1111` + `2001:4860:4860::8888`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L223`.
- **Auditoria de engenharia:** Endereços públicos oficiais corretos.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset IPv6 Segurança]` (`src/modules/doctor_perf.js:L229`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv6 anti-malware `2620:fe::fe` (Quad9) + `2606:4700:4700::1112` (Cloudflare Security).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L229`.
- **Auditoria de engenharia:** Endereços públicos oficiais corretos.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset Cloudflare + Google IPv4]` (`src/modules/doctor_perf.js:L235`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv4 clássico `1.1.1.1` + `8.8.8.8`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L235`.
- **Auditoria de engenharia:** Correto e limpo.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset Segurança IPv4]` (`src/modules/doctor_perf.js:L241`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv4 anti-malware `1.1.1.2` (Cloudflare) + `9.9.9.9` (Quad9).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L241`.
- **Auditoria de engenharia:** Correto e limpo.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset AdGuard IPv6]` (`src/modules/doctor_perf.js:L247`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv6 AdGuard DNS `2a10:50c0::ad1:ff` + `2a10:50c0::ad2:ff`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L247`.
- **Auditoria de engenharia:** Endereços públicos oficiais AdGuard DNS corretos.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset AdGuard IPv4]` (`src/modules/doctor_perf.js:L253`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv4 AdGuard DNS `94.140.14.14` + `94.140.15.15`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L253`.
- **Auditoria de engenharia:** Endereços oficiais corretos.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Preset Cisco OpenDNS]` (`src/modules/doctor_perf.js:L259`) — Nota: S
- **O que faz e papel arquitetural:** Aplica preset IPv4 Cisco OpenDNS `208.67.222.222` + `208.67.220.220`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L259`.
- **Auditoria de engenharia:** Endereços oficiais corretos.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Auto-Escolher Melhor DNS]` (`src/modules/doctor_perf.js:L271-L307`) — Nota: A
- **O que faz e papel arquitetural:** Executa `dns-turbo-benchmark` no roteador para medir latência real de resolução DNS dos provedores conhecidos e aplica automaticamente os 2 melhores nos inputs do modal.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['dns-turbo-benchmark']` (`system.sh:L1320-L1355`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L271`.
- **Auditoria de engenharia:** Excelente tratamento: desabilita botão, verifica `if (res.code)`, parseia JSON com `try/catch`, escreve saída via `textContent` (zero XSS), trata `.catch()` e reabilita em `.finally()`. Apenas sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `system.sh:L1320-L1355`.
- **Sugestão:** Envolver rótulos e textos de status em `_t()`. Impacto: i18n.

### `openDnsTurboModal > click [Testar Latência dos Servidores]` (`src/modules/doctor_perf.js:L314-L370`) — Nota: B
- **O que faz e papel arquitetural:** Valida os 2 IPs digitados (bloqueando loopback/CIDR/`0.0.0.0`), consulta `dns-turbo-benchmark <ip1> [ip2]` e atualiza os badges `latBadges[0..1]`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['dns-turbo-benchmark', ...validIps]` (`system.sh:L1320-L1355`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L314`.
- **Auditoria de engenharia:** Omite `if (res.code) throw ...` em `L341`! Se o backend retornar erro com stdout vazio, `byIp` fica vazio e `if (!ip || !byIp[ip]) return;` (`L349`) abandona os badges presos permanentemente em `'Medindo…'`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Inserir `if (res.code) throw new Error(res.stderr || 'Falha no teste DNS');` em `L341` e marcar `'Falha'` quando `!byIp[ip]` em `L349`. Impacto: impede badges travados em `'Medindo…'`.

### `openDnsTurboModal > toggleDohAction()` (`src/modules/doctor_perf.js:L384-L403`) — Nota: A
- **O que faz e papel arquitetural:** Instala/ativa ou desativa o transporte criptografado Dual-DoH (`https-dns-proxy`) via `dns-turbo-doh 1|0` e reabre o modal atualizado.
- **Contrato / forma correta de chamar:** `(enableVal, ev)`. RPC: `['dns-turbo-doh', '0'|'1']` (`system.sh:L1219-L1260`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L419,L435`.
- **Auditoria de engenharia:** Verifica `if (r.code)`, trata `.catch()` e reabilita botão. Detalhe menor em `L400`: se `status.doh_installed` for `true` e falhar ao ativar, restaura o texto para `'🔒 Instalar e Ativar Dual-DoH'` em vez de `'🔒 Ativar Dual-DoH Agora'`.
- **Confronto com upstream:** IETF RFC 8484 (`https://datatracker.ietf.org/doc/html/rfc8484`), `system.sh:L1219-L1260`.
- **Sugestão:** Salvar `const origText = btn.textContent;` antes de `btn.disabled = true` e restaurar `btn.textContent = origText` no `.catch()`. Impacto: texto consistente em caso de falha.

### `openDnsTurboModal > click [Desativar DoH]` (`src/modules/doctor_perf.js:L419`) — Nota: S
- **O que faz e papel arquitetural:** Delega desativação de Dual-DoH para `toggleDohAction('0', ev)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L419`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Ativar Dual-DoH]` (`src/modules/doctor_perf.js:L435`) — Nota: S
- **O que faz e papel arquitetural:** Delega instalação/ativação de Dual-DoH para `toggleDohAction('1', ev)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L435`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `openDnsTurboModal > click [Salvar configurações]` (`src/modules/doctor_perf.js:L495-L519`) — Nota: B
- **O que faz e papel arquitetural:** Sanitiza os IPs de DNS via `cleanIp`, monta os 8 argumentos de `dns-turbo-save`, persiste via RPC e atualiza o dashboard.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['dns-turbo-save', alls, s1, s2, '', '', '0', cache]` — conferido 1:1 com `system.sh:L1076-L1150`.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L495`.
- **Auditoria de engenharia:** Verifica `if (r.code)`, trata `.catch()` e reabilita botão em erro. Porém em `L511` chama `ui.hideModal()` em vez de `closeModal()` (**`L6B-P1-309`**).
- **Confronto com upstream:** `formatters.js:L576`, `system.sh:L1076-L1150`.
- **Sugestão:** Substituir `ui.hideModal()` em `L511` por `closeModal()`. Impacto: limpeza correta de modal no mobile.

### `openDnsTurboModal > cleanIp()` (`src/modules/doctor_perf.js:L499-L503`) — Nota: A
- **O que faz e papel arquitetural:** Rejeita strings vazias, CIDR (`/`), loopback (`127.*`, `::1`) e `0.0.0.0` antes de enviar ao backend.
- **Contrato / forma correta de chamar:** `(v)` → `string`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L504-L505`.
- **Auditoria de engenharia:** Evita loops de encaminhamento no `dnsmasq` (validação completa de IP ocorre no backend `system.sh`). Pequena melhoria: aceitar apenas caracteres válidos de IPv4/IPv6 no client para dar feedback imediato.
- **Confronto com upstream:** `system.sh:L1076-L1150`.
- **Sugestão:** Validar regex básica de IPv4/IPv6 e notificar o usuário se um campo preenchido for descartado como inválido. Impacto: UX mais clara.

### `openNetworkCapacityModal()` (`src/modules/doctor_perf.js:L529-L739`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `network-capacity-status` e abre modal para dimensionar tabela Conntrack (`nf_conntrack_max`), `dnsforwardmax`, cache DNS, lease DHCP e timeout TCP estabelecido.
- **Contrato / forma correta de chamar:** `this.openNetworkCapacityModal()`. RPCs: `['network-capacity-status']` e `['network-capacity-save', ct, fwd, cache, lease, timeout]` (`system.sh:L1433-L1497`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1085`.
- **Auditoria de engenharia:**
  1. **Achado P1 (`L6B-P1-309`):** em `L531`, declara `const closeModal = function() { ui.hideModal(); };`, **sombreando** o helper global `closeModal()` (`formatters.js:L576`)! Assim, tanto `Cancelar` (`L706`), quanto `Fechar` (`L737`), quanto `L722` pulam a remoção da classe `modal-open` e `ArkTheme.restoreScroll()`.
  2. Não verifica `if (r.code)` em `L534` ao consultar `network-capacity-status`.
  3. Ausência de `_t()` nos textos (`L6B-P2-308`).
- **Confronto com upstream:** `formatters.js:L576`, `system.sh:L1433-L1497`.
- **Sugestão:** Remover a linha `L531` (`const closeModal = ...`), trocar `L722` para `closeModal()` e adicionar `if (r.code) throw new Error(r.stderr || 'Falha ao consultar limites');` em `L534`. Impacto: restaura o fechamento seguro do modal e evita formulário com defaults falsos em falha.

### `openNetworkCapacityModal > closeModal()` (`src/modules/doctor_perf.js:L531`) — Nota: D
- **O que faz e papel arquitetural:** Shadowing local que encapsula apenas `ui.hideModal()`, ocultando o `closeModal()` global de `src/core/formatters.js:L576`.
- **Contrato / forma correta de chamar:** `closeModal()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L706,L737`.
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-309`):** viola diretamente a regra anti-duplicação e quebra a restauração de scroll em iOS/Android do tema ARK.
- **Confronto com upstream:** `src/core/formatters.js:L576`.
- **Sugestão:**
```js
// Antes (src/modules/doctor_perf.js:L529-L532)
openNetworkCapacityModal: function() {
	const self = this;
	const closeModal = function() { ui.hideModal(); };

// Depois: remover shadowing e usar o closeModal global de formatters.js
openNetworkCapacityModal: function() {
	const self = this;
```
Impacto: corrige travamento de scroll no mobile após fechar o modal de dimensionamento.

### `openNetworkCapacityModal > applyPreset()` (`src/modules/doctor_perf.js:L603-L616`) — Nota: S
- **O que faz e papel arquitetural:** Preenche os 5 controles do modal de capacidade (conntrack, dnsforwardmax, cache, lease, timeout TCP) com os valores de um perfil de densidade.
- **Contrato / forma correta de chamar:** `(ct, fwd, cache, lease, timeout)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L623,L629,L635`.
- **Auditoria de engenharia:** Alterna corretamente o modo custom do `capCacheSelect` quando `cache` não está em `capPresets`.
- **Confronto com upstream:** N/A.

### `openNetworkCapacityModal > click [Preset Alta Densidade]` (`src/modules/doctor_perf.js:L623`) — Nota: S
- **O que faz e papel arquitetural:** Aplica perfil Alta Densidade (`131072` conntrack, `2000` fwd, `10000` cache, lease `2h`, timeout `3600s`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L623`.
- **Auditoria de engenharia:** Valores compatíveis com a faixa validada em `system.sh:L1433-L1497`.
- **Confronto com upstream:** Linux Netfilter `nf_conntrack_max` / `nf_conntrack_tcp_timeout_established`.

### `openNetworkCapacityModal > click [Preset Extremo / Eventos]` (`src/modules/doctor_perf.js:L629`) — Nota: S
- **O que faz e papel arquitetural:** Aplica perfil Extremo/Eventos (`262144` conntrack, `3000` fwd, `20000` cache, lease `1h`, timeout `1800s`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L629`.
- **Auditoria de engenharia:** Limpo e dentro dos limites do backend (`<= 524288`).
- **Confronto com upstream:** Netfilter conntrack / `dnsmasq`.

### `openNetworkCapacityModal > click [Preset Residencial]` (`src/modules/doctor_perf.js:L635`) — Nota: S
- **O que faz e papel arquitetural:** Aplica perfil Residencial (`65536` conntrack, `1000` fwd, `5000` cache, lease `12h`, timeout `432000s` = 5 dias padrão Linux).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L635`.
- **Auditoria de engenharia:** Coerente com default Linux `432000s`.
- **Confronto com upstream:** Linux kernel `nf_conntrack_tcp_timeout_established` (default 432000s).

### `openNetworkCapacityModal > click [Salvar Limites]` (`src/modules/doctor_perf.js:L710-L730`) — Nota: B
- **O que faz e papel arquitetural:** Envia `network-capacity-save` com os 5 parâmetros numéricos/textuais e recarrega estado do painel.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['network-capacity-save', ctVal, fwdVal, cacheVal, leaseVal, timeoutVal]` (`system.sh:L1433-L1497`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L710`.
- **Auditoria de engenharia:** Verifica `if (r.code)` e trata `.catch()`. Dois pontos menores: (1) `L722` usa `ui.hideModal()` em vez de `closeModal()` (`L6B-P1-309`); (2) **Achado P2 (`L6B-P2-306`):** em `L727`, no `.catch()`, troca o rótulo do botão de `'Salvar Limites'` (`L731`) para `'Salvar configurações'`.
- **Confronto com upstream:** `system.sh:L1433-L1497`, `formatters.js:L576`.
- **Sugestão:** Usar `closeModal()` em `L722` e restaurar `'Salvar Limites'` em `L727`. Impacto: consistência visual e fechamento seguro.

### `systemPerfCard()` (`src/modules/doctor_perf.js:L740-L1471`) — Nota: C
- **O que faz e papel arquitetural:** Monta o card colapsável "Desempenho & Blindagem de Memória" com botões de limpeza RAM/Flash e calibração automática, switches de Conntrack Recycle, Auto-Purge, Auto-Trim, ZRAM, Speedify, nlbwmon Lite, IRQ Balance, IGMP Snooping, UPnP e acesso aos modais DNS Turbo / Dimensionamento.
- **Contrato / forma correta de chamar:** `(data)` com `perfStatus`, `hardwareInfo`, `capabilities`. Sem RPC direta na montagem.
- **Chamadores reais e ordem:** `src/modules/render.js:L591`.
- **Auditoria de engenharia:** Seguro contra XSS (todos os textos entram via `[texto]`). Contudo concentra 3 achados além dos defeitos de `savePerf` (`L6B-P0-305`):
  1. **Achado P2 (`L6B-P2-306`):** (a) em `L761`, `const isOpkg = !!(hwInfo.target && (hwInfo.target.indexOf('ar71xx') >= 0 || hwInfo.target.indexOf('ath79') >= 0));` assume incorretamente que apenas `ar71xx`/`ath79` usam `opkg` — no OpenWrt 24.10, **todas** as arquiteturas (incluindo `mediatek/filogic`, `ramips`, `x86/64`, `qualcommax`) usam `opkg` (e `apk` só chegou no 25.x); (b) em `L1422`, passa `'💡 Recomendado manter ATIVADO...'` como `hwAdvice` para `makePerfRow`, que já prefixa `'💡 '` em `L964`, renderizando `'💡 💡 Recomendado...'` duplicado!
  2. **Achado P2 (`L6B-P2-301`):** logs de debug `console.log('[PERF_SAVE]...')` e `console.log('[PERF_CLICK]...')` em `L893,L895,L933,L938`.
  3. **Achado P2 (`L6B-P2-308`):** todo o card omite `_t()`.
- **Confronto com upstream:** OpenWrt 24.10 (`opkg`) vs 25.12 (`apk-tools 3.0.x`), `system.sh:L1499-L1773`.
- **Sugestão:** Remover a heurística quebrada `isOpkg` em `L761` (usar campo `pkg_mgr` vindo do backend ou remover se não usado), remover o `'💡 '` excedente em `L1422` e remover os `console.log`. Impacto: precisão entre OpenWrt 19.07–25.12 e console/UI limpos.

### `systemPerfCard > countActive()` (`src/modules/doctor_perf.js:L768-L783`) — Nota: S
- **O que faz e papel arquitetural:** Conta quantas otimizações de desempenho estão ativas para alimentar o badge e subtítulo do card.
- **Contrato / forma correta de chamar:** `countActive()` → inteiro `>= 0`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L786,L1429`.
- **Auditoria de engenharia:** Trata corretamente a lógica invertida de `speedify_encryption` (`hasSpeedify && !self.perfState.speedify_encryption`) e `isNativeIrq`.
- **Confronto com upstream:** N/A.

### `systemPerfCard > updateBadges()` (`src/modules/doctor_perf.js:L785-L796`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza `#ex-perf-active-badge` e `#ex-perf-summary-sub` no cabeçalho do card usando `countActive()`.
- **Contrato / forma correta de chamar:** `updateBadges()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L880,L905,L1143,L1206,L1343`.
- **Auditoria de engenharia:** Null-checks presentes e `textContent` seguro. Apenas sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** N/A.
- **Sugestão:** Envolver `'ATIVAS'`/`'PADRÃO'` e subtítulo em `_t()`. Impacto: i18n.

### `systemPerfCard > click [Liberar Memória RAM]` (`src/modules/doctor_perf.js:L803-L817`) — Nota: A
- **O que faz e papel arquitetural:** Dispara `system-memory-purge` (`drop_caches` + limpeza segura de temporários órfãos em `/tmp`) com feedback no botão e notificação.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['system-memory-purge']` (`system.sh:L1697`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L803`.
- **Auditoria de engenharia:** Usa `checkControlResult`, trata `.catch()` e restaura botão em `.finally()`. Ação não destrutiva (cache de página do kernel). Único ponto menor: falta `_t()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `system.sh:L1697`.
- **Sugestão:** Aplicar `_t()` nas mensagens. Impacto: i18n.

### `systemPerfCard > click [Otimizar Espaço Flash]` (`src/modules/doctor_perf.js:L825-L842`) — Nota: C
- **O que faz e papel arquitetural:** Executa `system-storage-purge` (remove caches/pacotes/redundâncias no overlay da partição Flash) e exibe o espaço livre resultante em MB.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['system-storage-purge']` (`system.sh:L1706`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L825`.
- **Auditoria de engenharia:** Usa `checkControlResult`, trata `.catch()` e `.finally()`. Porém **Achado P1 (`L6B-P1-307`)**: altera diretamente o filesystem persistente `/overlay` (remoção/compactação de arquivos na Flash) em 1 clique sem modal de confirmação explicando o que será limpo.
- **Confronto com upstream:** `system.sh:L1706`.
- **Sugestão:** Exibir breve modal de confirmação antes de executar `system-storage-purge`. Impacto: impede acionamento acidental em toque mobile.

### `systemPerfCard > click [Calibrar por Hardware]` (`src/modules/doctor_perf.js:L850-L875`) — Nota: C
- **O que faz e papel arquitetural:** Dispara `system-hardware-auto-tune`, que recalibra automaticamente Offload, IRQ Balance, buffers TCP, RPS/XPS e Conntrack conforme o SoC detectado e recarrega o estado do painel.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['system-hardware-auto-tune']` (`system.sh:L2070` / `hw-tune.sh`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L850`.
- **Auditoria de engenharia:** Usa `checkControlResult`, trata `.catch()` e `.finally()`. Porém **Achado P1 (`L6B-P1-307`)**: sobrescreve múltiplas configurações de rede/kernel (offload, conntrack, IRQ, sysctl) em 1 clique sem modal de confirmação — podendo desfazer ajustes manuais do operador acidentalmente.
- **Confronto com upstream:** `system.sh` / `hw-tune.sh`.
- **Sugestão:** Solicitar confirmação resumida via `ui.showModal` listando os subsistemas que serão recalibrados. Impacto: protege ajustes manuais contra clique acidental.

### `systemPerfCard > savePerf()` (`src/modules/doctor_perf.js:L878-L908`) — Nota: D
- **O que faz e papel arquitetural:** Atualiza otimisticamente `self.perfState[key] = val` e os badges, dispara `system-perf-save` com todos os 9 parâmetros consolidados e tenta reverter o estado no `.catch()` em caso de falha.
- **Contrato / forma correta de chamar:** `(key, val, inputEl, pillEl)`. RPC: `['system-perf-save', conntrack_recycle, ram_autopurge, speedify_encryption, speedify_log_cap, nlbwmon_lite, dns_allservers, '0', ram_trim_interval, igmp_snooping]` — conferido 1:1 com `system.sh:L1499-L1680`.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L923,L1344`.
- **Auditoria de engenharia:** Dois defeitos sérios:
  1. **Achado P0 (`L6B-P0-305` — rollback corrompido em `L900-L904`):**
     - Quando `makePerfRow` é chamado com `isNegated = true` (`speedify_encryption` em `L1382-L1385`), `val` é `!desired` (`L921`). Se o RPC falhar, `L901` faz `inputEl.checked = !val`, que equivale a `!!desired` — ou seja, **o checkbox continua preso no estado que falhou**, em contradição total com o `self.perfState.speedify_encryption = !val` revertido!
     - Quando chamado pelo `<select>` `trimSelect` (`L1344`: `savePerf('ram_trim_interval', val)`, onde `val` é string `'1h'`, `'6h'`, `'24h'` ou `'0'`), se o RPC falhar, `L900` executa `self.perfState['ram_trim_interval'] = !val` → booleano **`false`**! Além de corromper o tipo para `false` (que depois serializa `'0'` em futuras chamadas), `trimSelect.value` nunca é revertido para o valor anterior!
  2. **Achado P2 (`L6B-P2-301`):** `console.log('[PERF_SAVE] ...')` deixado em produção (`L893,L895`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`), `Promise.prototype.catch` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/catch`), `console.log()` (`https://developer.mozilla.org/en-US/docs/Web/API/console/log_static`), `system.sh:L1499-L1680`.
- **Sugestão:**
```js
// Antes (src/modules/doctor_perf.js:L878-L908)
const savePerf = function(key, val, inputEl, pillEl) {
	self.perfState[key] = val;
	...
	console.log('[PERF_SAVE] Iniciando:', key, '=', val, 'args:', args);
	return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
		console.log('[PERF_SAVE] Resposta r:', r);
		if (r.code) throw new Error(r.stderr || 'Falha ao salvar ajustes de desempenho');
		ui.addNotification(null, E('p', {}, ['Ajuste de desempenho aplicado!']));
	}).catch(function(e) {
		self.perfState[key] = !val;
		if (inputEl) inputEl.checked = !val;
		if (pillEl) pillEl.textContent = (inputEl && inputEl.checked) ? 'LIGADA' : 'DESLIGADA';
		updateBadges();
		ui.addNotification(null, E('p', {}, [e.message]), 'danger');
	});
};

// Depois: capturar prevVal antes da mutação e suportar isNegated + select
const savePerf = function(key, val, inputEl, pillEl, opts) {
	const prevVal = (opts && 'prevVal' in opts) ? opts.prevVal : self.perfState[key];
	const isNegated = !!(opts && opts.isNegated);
	self.perfState[key] = val;
	updateBadges();
	...
	return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
		if (r.code) throw new Error(r.stderr || _t('Falha ao salvar ajustes de desempenho'));
		ui.addNotification(null, E('p', {}, [_t('Ajuste de desempenho aplicado!')]));
	}).catch(function(e) {
		self.perfState[key] = prevVal;
		if (inputEl) {
			if (inputEl.type === 'checkbox') {
				inputEl.checked = isNegated ? !prevVal : !!prevVal;
			} else {
				inputEl.value = String(prevVal || '0');
			}
		}
		if (pillEl && inputEl && inputEl.type === 'checkbox') {
			pillEl.textContent = inputEl.checked ? _t('LIGADA') : _t('DESLIGADA');
		}
		updateBadges();
		ui.addNotification(null, E('p', {}, [e.message]), 'danger');
	});
};
```
Impacto: corrige rollback real em `speedify_encryption` e `ram_trim_interval` e remove poluição de console em produção.

### `systemPerfCard > makePerfRow()` (`src/modules/doctor_perf.js:L910-L970`) — Nota: B
- **O que faz e papel arquitetural:** Fábrica de linhas de otimização com ícone, título, badge, descrição, dica de hardware, botão extra opcional e switch clicável.
- **Contrato / forma correta de chamar:** `(icon, title, badgeText, badgeClass, desc, hwAdvice, isChecked, isEnabled, onChangeKey, isNegated, extraBtn)` → `HTMLElement`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1260-L1427`.
- **Auditoria de engenharia:** Seguro contra XSS (`[title]`, `[desc]`, `['💡 ' + hwAdvice]`). Porém: (1) não repassa `isNegated` ao `savePerf` (`L923`, causa raiz de `L6B-P0-305`); (2) o wrapper `switchControl` (`L929`) usa `div` clicável com `pointer-events: none` no `<label>`, impedindo navegação por teclado (`Tab`/`Space`) até `toggleInput` se o usuário não focar o checkbox oculto; (3) `L933,L938` emitem `console.log('[PERF_CLICK]...')` (`L6B-P2-301`).
- **Confronto com upstream:** `LuCI.dom`, ARIA `button` / checkbox semantics.
- **Sugestão:** Passar `{ isNegated: isNegated }` para `savePerf`, remover `console.log` e usar `<label>` nativo diretamente no controle do switch. Impacto: rollback exato, console limpo e acessibilidade por teclado.

### `systemPerfCard > makePerfRow > change [toggleInput]` (`src/modules/doctor_perf.js:L919-L924`) — Nota: C
- **O que faz e papel arquitetural:** Traduz `checked` (invertendo quando `isNegated=true`), atualiza `statePill` e invoca `savePerf`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L919` (disparado também por `L939`).
- **Auditoria de engenharia:** Parte de `L6B-P0-305`: não passa `isNegated` nem `prevVal` para `savePerf`.
- **Confronto com upstream:** N/A.
- **Sugestão:** Alterar `L923` para `savePerf(onChangeKey, finalVal, ev.currentTarget, statePill, { isNegated: isNegated });`. Impacto: corrige rollback de `speedify_encryption`.

### `systemPerfCard > makePerfRow > click [switchControl]` (`src/modules/doctor_perf.js:L932-L940`) — Nota: B
- **O que faz e papel arquitetural:** Alterna manualmente `toggleInput.checked` e despacha evento `change` ao clicar na área do switch.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L932`.
- **Auditoria de engenharia:** **Achado P2 (`L6B-P2-301`):** contém dois `console.log('[PERF_CLICK]...')` em produção (`L933,L938`).
- **Confronto com upstream:** DOM `EventTarget.dispatchEvent`.
- **Sugestão:** Remover os dois `console.log`. Impacto: console limpo em produção.

### `systemPerfCard > click [Desativar IRQ Balance Nativo]` (`src/modules/doctor_perf.js:L987-L994`) — Nota: A
- **O que faz e papel arquitetural:** Desativa `irqbalance` em hardware com distribuição nativa por silício (`irqbalance-toggle 0`) e dispara refresh imediato.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['irqbalance-toggle', '0']` (`sqm.sh:L2141`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L987`.
- **Auditoria de engenharia:** Verifica `if (r.code)` e trata `.catch()`. Pequena lacuna: não desabilita o botão durante o RPC contra duplo-clique.
- **Confronto com upstream:** `sqm.sh:L2141`.
- **Sugestão:** Receber `ev`, desabilitar `ev.currentTarget` durante o `fs.exec` e restaurar em `.finally()`. Impacto: evita RPC duplicado.

### `systemPerfCard > change [irqInput]` (`src/modules/doctor_perf.js:L1011-L1023`) — Nota: S
- **O que faz e papel arquitetural:** Alterna `irqbalance` via `irqbalance-toggle 1|0`, revertendo `input.checked` e `irqStatePill` corretamente em caso de erro.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['irqbalance-toggle', '1'|'0']` (`sqm.sh:L2141`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1011`.
- **Auditoria de engenharia:** Excelente: checa `if (r.code)`, reverte UI exatamente no `.catch()`, sem vazamentos.
- **Confronto com upstream:** `sqm.sh:L2141`.

### `systemPerfCard > click [irqControl]` (`src/modules/doctor_perf.js:L1031-L1037`) — Nota: S
- **O que faz e papel arquitetural:** Propaga o clique no wrapper do switch de IRQ Balance para `irqInput` respeitando `irqbalance.installed` e `disabled`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1031`.
- **Auditoria de engenharia:** Limpo e sem logs de debug.
- **Confronto com upstream:** N/A.

### `systemPerfCard > click [dnsTurboBtn]` (`src/modules/doctor_perf.js:L1067-L1071`) — Nota: S
- **O que faz e papel arquitetural:** Impede propagação para o acordeão e abre `self.openDnsTurboModal()`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1067`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** N/A.

### `systemPerfCard > click [capacityBtn]` (`src/modules/doctor_perf.js:L1082-L1086`) — Nota: S
- **O que faz e papel arquitetural:** Impede propagação e abre `self.openNetworkCapacityModal()`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1082`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** N/A.

### `systemPerfCard > change [zramInput]` (`src/modules/doctor_perf.js:L1128-L1150`) — Nota: S
- **O que faz e papel arquitetural:** Intercepta ativação de ZRAM em hardware `is_high_ram` ou `is_low_end_mips` redirecionando para os respectivos modais de confirmação; nos demais perfis executa `zram-toggle 1|0` com rollback completo em erro.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['zram-toggle', '1'|'0']` (`system.sh:L1773`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1128`.
- **Auditoria de engenharia:** Excelente: desmarca `input.checked` antes de abrir os modais de confirmação, valida `if (r.code)`, atualiza `zramFeat.active` + `updateBadges()` somente após sucesso e reverte `checked` + pílula no `.catch()`.
- **Confronto com upstream:** `system.sh:L1773`.

### `systemPerfCard > click [zramControl]` (`src/modules/doctor_perf.js:L1158-L1164`) — Nota: S
- **O que faz e papel arquitetural:** Aciona o checkbox `zramInput` ao clicar no wrapper do switch ZRAM.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1158`.
- **Auditoria de engenharia:** Limpo e protegido contra estado desabilitado/não instalado.
- **Confronto com upstream:** N/A.

### `systemPerfCard > change [upnpInput]` (`src/modules/doctor_perf.js:L1199-L1213`) — Nota: S
- **O que faz e papel arquitetural:** Alterna `miniupnpd` via `upnp-toggle 1|0` com aviso de segurança ao ativar e rollback completo no `.catch()`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['upnp-toggle', '1'|'0']` (`system.sh:L2099`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1199`.
- **Auditoria de engenharia:** Excelente: verifica `if (r.code)`, reverte `input.checked` e `upnpStatePill` em erro e alerta claramente sobre exposição WAN ao ativar UPnP.
- **Confronto com upstream:** OpenWrt `miniupnpd`, `system.sh:L2099`.

### `systemPerfCard > click [upnpControl]` (`src/modules/doctor_perf.js:L1221-L1227`) — Nota: S
- **O que faz e papel arquitetural:** Propaga o clique no wrapper do switch UPnP para `upnpInput`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1221`.
- **Auditoria de engenharia:** Limpo e protegido.
- **Confronto com upstream:** N/A.

### `systemPerfCard > change [trimSelect]` (`src/modules/doctor_perf.js:L1340-L1345`) — Nota: D
- **O que faz e papel arquitetural:** Altera `ram_trim_interval` (`0`, `1h`, `2h`, `6h`, `12h`, `24h`) e chama `savePerf('ram_trim_interval', val)`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. Delega para `savePerf`.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1340`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-305`):** faz mutação precoce `self.perfState.ram_trim_interval = val` em `L1342` (perdendo o valor anterior antes de `savePerf` rodar) e chama `savePerf('ram_trim_interval', val)` sem passar `trimSelect` nem `prevVal`. Se `system-perf-save` falhar, `savePerf` atribui `self.perfState.ram_trim_interval = !val` (`false`!) e `trimSelect` permanece visualmente na opção que falhou.
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`), `Promise.prototype.catch` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/catch`), `console.log()` (`https://developer.mozilla.org/en-US/docs/Web/API/console/log_static`), `system.sh:L1499-L1680`.
- **Sugestão:**
```js
// Antes (src/modules/doctor_perf.js:L1340-L1345)
change: function(ev) {
	const val = ev.currentTarget.value;
	self.perfState.ram_trim_interval = val;
	updateBadges();
	savePerf('ram_trim_interval', val);
}

// Depois
change: function(ev) {
	const prev = self.perfState.ram_trim_interval || '0';
	const val = ev.currentTarget.value;
	savePerf('ram_trim_interval', val, ev.currentTarget, null, { prevVal: prev });
}
```
Impacto: preserva tipo string válido e reverte o `<select>` fielmente em falha RPC.

### `showDoctorModal()` (`src/modules/doctor_perf.js:L1473-L1666`) — Nota: A
- **O que faz e papel arquitetural:** Abre o modal do Ark Doctor com resumo da auditoria, aba "Diagnóstico Detalhado" (cards OK/AVISO/FALHA/REPARADO), aba "Log do Sistema" (`/var/log/ark-doctor.log`) com cópia e botões de Auditoria e Autocura (`--fix`).
- **Contrato / forma correta de chamar:** `(initialTab)` `'diagnosis' | 'log'`. Sem RPC direta (carrega log sob demanda em `loadLogContent`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1683,L1711`, `src/modules/lifecycle.js:L1128`, `src/modules/system.js:L3346,L3350`, `src/modules/render.js:L576,L2470,L2475,L3003`.
- **Auditoria de engenharia:** Excelente uso de `_t()`, renderização 100% segura contra XSS (`[c.name]`, `[c.message]`, `logPreEl.textContent` com strip de códigos ANSI), e ótimo fallback de clipboard (`L1548-L1577`). Único ponto de melhoria: botão `closeBtn` (`L1647`) usa `ui.hideModal()` em vez de `closeModal()` (`L6B-P1-309`).
- **Confronto com upstream:** `LuCI.ui.showModal`, `formatters.js:L576`.
- **Sugestão:** Trocar `ui.hideModal()` em `L1647` por `closeModal()`. Impacto: restauração consistente de scroll no mobile.

### `showDoctorModal > click [tabBtnDiagnosis]` (`src/modules/doctor_perf.js:L1502`) — Nota: S
- **O que faz e papel arquitetural:** Alterna a aba ativa do modal para `'diagnosis'`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1502`.
- **Auditoria de engenharia:** Limpo e direto.
- **Confronto com upstream:** N/A.

### `showDoctorModal > click [tabBtnLog]` (`src/modules/doctor_perf.js:L1507`) — Nota: S
- **O que faz e papel arquitetural:** Alterna a aba ativa do modal para `'log'` e dispara `loadLogContent()`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1507`.
- **Auditoria de engenharia:** Limpo e sob demanda (só lê `/var/log/ark-doctor.log` ao abrir a aba).
- **Confronto com upstream:** N/A.

### `showDoctorModal > click [copyLogBtn]` (`src/modules/doctor_perf.js:L1541-L1583`) — Nota: S
- **O que faz e papel arquitetural:** Copia o conteúdo de `logPreEl` para a área de transferência via `navigator.clipboard.writeText` com fallback automático para `textarea` + `execCommand('copy')` e seleção de texto.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1541`.
- **Auditoria de engenharia:** Implementação referência no projeto (funciona tanto em HTTPS quanto em HTTP local `http://192.168.1.1` onde `navigator.clipboard` é indisponível) — modelo ideal para corrigir `L6B-P2-303` em `network.js` e `netwatch.js`.
- **Confronto com upstream:** `Clipboard.writeText()` (`https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`), `Document.execCommand()` (`https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand`).

### `showDoctorModal > markCopied()` (`src/modules/doctor_perf.js:L1544-L1547`) — Nota: S
- **O que faz e papel arquitetural:** Exibe confirmação visual `'✅ Copiado!'` no botão por 2 segundos e restaura o texto original.
- **Contrato / forma correta de chamar:** `markCopied()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1565,L1579`.
- **Auditoria de engenharia:** Limpo e seguro (`textContent` + `_t()`).
- **Confronto com upstream:** N/A.

### `showDoctorModal > fallbackCopy()` (`src/modules/doctor_perf.js:L1548-L1577`) — Nota: S
- **O que faz e papel arquitetural:** Fallback completo de cópia em contextos HTTP sem Clipboard API usando `<textarea readonly>` fora da viewport + `execCommand('copy')`, e como último recurso seleciona o texto do `<pre>` para cópia manual (`Ctrl+C`).
- **Contrato / forma correta de chamar:** `fallbackCopy()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1579,L1581`.
- **Auditoria de engenharia:** Remove sempre o `<textarea>` temporário dentro do `try`, protege ambos os fallbacks contra exceções e suporta iOS via `setSelectionRange(0, txt.length)`.
- **Confronto com upstream:** `Document.execCommand()` (`https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand`).

### `showDoctorModal > click [refreshLogBtn]` (`src/modules/doctor_perf.js:L1589`) — Nota: S
- **O que faz e papel arquitetural:** Recarrega o conteúdo de `/var/log/ark-doctor.log` via `loadLogContent()`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1589`.
- **Auditoria de engenharia:** Limpo e direto.
- **Confronto com upstream:** N/A.

### `showDoctorModal > loadLogContent()` (`src/modules/doctor_perf.js:L1605-L1614`) — Nota: A
- **O que faz e papel arquitetural:** Executa `doctor-log`, remove códigos de cor ANSI (`\u001b[...m` e `[...m`) e escreve o log em `logPreEl.textContent`.
- **Contrato / forma correta de chamar:** `loadLogContent()`. RPC: `['doctor-log']` (`doctor.sh:L3079`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1589,L1623,L1628`.
- **Auditoria de engenharia:** Seguro contra XSS (`textContent`). Ponto menor: envolve `fs.exec` em `safe(..., {})`, o que torna o `.catch()` de `L1611` inalcançável (falha de RPC resulta em `res = {}` → mensagem `'Nenhum registro...'` em vez de `'Não foi possível ler o log...'`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `doctor.sh:L3079`.
- **Sugestão:** Remover `safe(...)` ou verificar `if (!res || res.code)` para distinguir log vazio de erro de leitura. Impacto: diagnóstico mais honesto quando o RPC falha.

### `showDoctorModal > switchTab()` (`src/modules/doctor_perf.js:L1616-L1625`) — Nota: S
- **O que faz e papel arquitetural:** Alterna classes `.is-active` e visibilidade entre as abas `'diagnosis'` e `'log'`, carregando o log sob demanda ao entrar em `'log'`.
- **Contrato / forma correta de chamar:** `(t)` `'diagnosis' | 'log'`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1502,L1507`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `showDoctorModal > click [auditBtn]` (`src/modules/doctor_perf.js:L1635`) — Nota: S
- **O que faz e papel arquitetural:** Delega a execução de diagnóstico completo para `self.runDoctorAudit(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1635`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `showDoctorModal > click [fixBtn]` (`src/modules/doctor_perf.js:L1641`) — Nota: S
- **O que faz e papel arquitetural:** Delega a execução da autocura (`--fix`) para `self.runDoctorFix(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1641`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `showDoctorModal > click [closeBtn]` (`src/modules/doctor_perf.js:L1647`) — Nota: B
- **O que faz e papel arquitetural:** Fecha o modal do Ark Doctor.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1647`.
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-309`):** chama `ui.hideModal()` diretamente em vez de `closeModal()`.
- **Confronto com upstream:** `formatters.js:L576`.
- **Sugestão:** Substituir `ui.hideModal()` por `closeModal()`. Impacto: restaura scroll no mobile.

### `runDoctorAudit()` (`src/modules/doctor_perf.js:L1668-L1691`) — Nota: D
- **O que faz e papel arquitetural:** Dispara `doctor-run`, atualiza `self.currentData.doctorStatus` + badge do topo (`updateDoctorStatus`) e reabre o modal na aba de diagnóstico.
- **Contrato / forma correta de chamar:** `(btn)`. RPC: `['doctor-run']` (`doctor.sh:L3071`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1635`.
- **Auditoria de engenharia:**
  1. **Achado P0 (`L6B-P0-311`):** não verifica `if (r.code)` em `L1675-L1677`! Se `doctor-run` retornar erro (exit != 0, stdout vazio ou mensagem de erro), `JSON.parse(r.stdout || '{}')` produz `{}` (truthy!), sobrescreve `self.currentData.doctorStatus = {}` (apagando o último diagnóstico válido e fazendo o badge mostrar `SISTEMA 100% SAUDÁVEL` porque `errors=0 && warnings=0`!) e exibe notificação verde `'Auditoria do Ark Doctor concluída!'`.
  2. **Achado P2 (`L6B-P2-305`):** não restaura `btn.disabled` em `.finally()` caso `btn` seja externo ao modal.
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276), `doctor.sh:L3071`.
- **Sugestão:**
```js
// Antes (src/modules/doctor_perf.js:L1675-L1689)
return fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-run']).then(function(r) {
	let doc = null;
	try { doc = JSON.parse(r.stdout || '{}'); } catch(e){}
	if (doc && self.currentData) {
		self.currentData.doctorStatus = doc;
		self.updateDoctorStatus(doc);
	}
	ui.addNotification(null, E('p', {}, [_t('Auditoria do Ark Doctor concluída!')]), 'info');
	self.showDoctorModal('diagnosis');
}).catch(function(err) { ... });

// Depois
return fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-run']).then(function(r) {
	if (r.code) throw new Error((r.stderr || r.stdout || '').trim() || _t('Erro ao executar Ark Doctor'));
	const doc = JSON.parse(r.stdout || '');
	if (!doc || !Array.isArray(doc.checks)) throw new Error(_t('Resposta inválida do Ark Doctor'));
	if (self.currentData) {
		self.currentData.doctorStatus = doc;
		self.updateDoctorStatus(doc);
	}
	ui.addNotification(null, E('p', {}, [_t('Auditoria do Ark Doctor concluída!')]), 'info');
	self.showDoctorModal('diagnosis');
}).catch(function(err) {
	ui.addNotification(null, E('p', {}, [_t('Falha ao executar auditoria: ') + (err.message || err)]), 'danger');
}).finally(function() {
	if (btn && btn.nodeType === 1) {
		btn.disabled = false;
		btn.textContent = '🔍 ' + _t('Executar Diagnóstico');
	}
});
```
Impacto: elimina falso positivo grave que marcava o roteador como "100% saudável" após falha de auditoria.

### `runDoctorFix()` (`src/modules/doctor_perf.js:L1693-L1719`) — Nota: D
- **O que faz e papel arquitetural:** Limpa a supressão do banner do Doctor, executa `doctor-fix` (`--fix`), atualiza `doctorStatus` e reabre o modal mostrando os reparos aplicados.
- **Contrato / forma correta de chamar:** `(btn)` (elemento ou `Event` com `currentTarget`). RPC: `['doctor-fix']` (`doctor.sh:L3075`).
- **Chamadores reais e ordem:** `src/modules/doctor_perf.js:L1641`, `src/modules/lifecycle.js:L1132`.
- **Auditoria de engenharia:**
  1. **Achado P0 (`L6B-P0-311`):** mesma falha de `runDoctorAudit` — omite `if (r.code)` em `L1702-L1704`, sobrescrevendo `doctorStatus = {}` em erro e exibindo toast verde `'Ark Doctor aplicou 0 reparos com sucesso!'`.
  2. **Achado P2 (`L6B-P2-305`):** (a) `localStorage.removeItem('ark_doctor_banner_dismissed_ts')` em `L1701` não está em `try/catch` — em navegadores com storage bloqueado (modo privado estrito), lança `SecurityError` síncrono e aborta o `doctor-fix` antes mesmo de chamar o RPC; (b) quando chamado pelo botão do banner de alerta do dashboard (`lifecycle.js:L1132`), `btn` não é destruído pelo modal e nunca é reabilitado após sucesso (fica travado em `'⏳ Reparando…'`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276), `Window.localStorage` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/localStorage`), `doctor.sh:L3075`.
- **Sugestão:**
```js
// Antes (src/modules/doctor_perf.js:L1701-L1718)
localStorage.removeItem('ark_doctor_banner_dismissed_ts');
return fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-fix']).then(function(r) {
	let doc = null;
	try { doc = JSON.parse(r.stdout || '{}'); } catch(e){}
...

// Depois
const origLabel = (btn && btn.nodeType === 1) ? btn.textContent : '';
try { localStorage.removeItem('ark_doctor_banner_dismissed_ts'); } catch (_e) {}
return fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-fix']).then(function(r) {
	if (r.code) throw new Error((r.stderr || r.stdout || '').trim() || _t('Erro na autocura do Ark Doctor'));
	const doc = JSON.parse(r.stdout || '');
	if (!doc || !Array.isArray(doc.checks)) throw new Error(_t('Resposta inválida do Ark Doctor'));
	if (self.currentData) {
		self.currentData.doctorStatus = doc;
		self.updateDoctorStatus(doc);
	}
	const fixes = doc.fixes_applied || 0;
	ui.addNotification(null, E('p', {}, [_t('Ark Doctor aplicou ') + fixes + _t(' reparos com sucesso!')]), 'info');
	self.showDoctorModal('diagnosis');
}).catch(function(err) {
	ui.addNotification(null, E('p', {}, [_t('Falha ao aplicar autocura: ') + (err.message || err)]), 'danger');
}).finally(function() {
	if (btn && btn.nodeType === 1) {
		btn.disabled = false;
		btn.textContent = origLabel || ('🔧 ' + _t('Reparar Tudo (--fix)'));
	}
});
```
Impacto: elimina falso positivo de reparo, protege contra `SecurityError` do `localStorage` e evita travar o botão do banner no dashboard.

---

# 5. `src/modules/storage_wol.js`

**Funções encontradas: 42 | Funções auditadas: 42/42**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/storage_wol.js`

### `ksmbdCard()` (`src/modules/storage_wol.js:L8-L111`) — Nota: C
- **O que faz e papel arquitetural:** Renderiza o card colapsável "Central de Armazenamento & KSMBD" (SMB 3.1.1 no kernel Linux) com resumo de unidades USB, caminho de rede, zonas autorizadas e botões de instalação/controle rápido.
- **Contrato / forma correta de chamar:** `this.ksmbdCard()` → `HTMLElement` `<section>`. Agenda `refreshKsmbdCardSummary()` em `250ms` (`L109`).
- **Chamadores reais e ordem:** `src/modules/render.js:L2194`.
- **Auditoria de engenharia:**
  1. **Achado P1 (`L6B-P1-302`):** dispara `window.setTimeout(..., 250)` chamando `refreshKsmbdCardSummary()` (1 fork `/bin/sh` completo `ksmbd-status`) incondicionalmente no boot do dashboard, mesmo quando o KSMBD não está instalado ou o card está colapsado!
  2. Não inicializa `self._ksmbdRunning = active;` antes do timer de 250ms, criando janela de corrida com o botão `quick-toggle` (`L71`).
  3. **Achado P2 (`L6B-P2-308`):** todo o card omite `_t()`.
- **Confronto com upstream:** `LuCI.dom`, `setupCardAccordion`, `storage_wol.sh:L440-L818`.
- **Sugestão:** Inicializar `self._ksmbdRunning = active;`, condicionar o boot fetch (`if (installed || active)`) ou usar `onToggle(expanded)` do acordeão para buscar status sob demanda. Impacto: elimina 1 fork de shell desnecessário a cada abertura do painel quando KSMBD não é usado.

### `ksmbdCard > click [Instalar KSMBD]` (`src/modules/storage_wol.js:L59`) — Nota: S
- **O que faz e papel arquitetural:** Delega a instalação opcional do motor KSMBD para `self.installFeature('ksmbd')`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L59`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `ezsetup.sh:L2441-L2470`.

### `ksmbdCard > click [Abrir Painel KSMBD]` (`src/modules/storage_wol.js:L64`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de gestão KSMBD & discos USB (`self.openKsmbdModal()`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L64`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `ksmbdCard > click [quick-toggle]` (`src/modules/storage_wol.js:L70-L76`) — Nota: D
- **O que faz e papel arquitetural:** Inicia ou pausa rapidamente o serviço KSMBD no card principal via `ksmbd-control start|pause`.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-control', 'start'|'pause']` (`storage_wol.sh:L575`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L70`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-310`):** omite `if (r.code)` / `checkControlResult` e não possui `.catch()`! Em qualquer erro do daemon, exibe toast verde `'Servidor KSMBD iniciado/pausado.'`, não desabilita o botão contra duplo-clique e pode emitir comando invertido se clicado antes do timer de 250ms (`self._ksmbdRunning === undefined`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `storage_wol.sh:L575`.
- **Sugestão:**
```js
// Antes (src/modules/storage_wol.js:L70-L76)
click: function() {
	const cmd = self._ksmbdRunning ? 'pause' : 'start';
	fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', cmd]).then(function() {
		ui.addNotification(null, E('p', {}, [cmd === 'start' ? 'Servidor KSMBD iniciado.' : 'Servidor KSMBD pausado.']));
		self.refreshKsmbdCardSummary();
	});
}

// Depois
click: function(ev) {
	const btn = ev.currentTarget;
	const cmd = self._ksmbdRunning ? 'pause' : 'start';
	btn.disabled = true;
	fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', cmd])
		.then(checkControlResult)
		.then(function() {
			ui.addNotification(null, E('p', {}, [cmd === 'start' ? _t('Servidor KSMBD iniciado.') : _t('Servidor KSMBD pausado.')]));
			return self.refreshKsmbdCardSummary();
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
		}).finally(function() { btn.disabled = false; });
}
```
Impacto: elimina falso positivo de controle do serviço e previne duplo-clique.

### `ksmbdCard > click [Ocultar sugestão]` (`src/modules/storage_wol.js:L80`) — Nota: S
- **O que faz e papel arquitetural:** Oculta o card opcional de KSMBD via `self.setFeatureHidden('ksmbd', true)`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L80`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `refreshKsmbdCardSummary()` (`src/modules/storage_wol.js:L113-L174`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `ksmbd-status`, armazena em `this._ksmbdLastStatus` / `this._ksmbdRunning` e atualiza pílula, contagem de discos montados, caminho UNC, zonas de firewall e botão rápido no card.
- **Contrato / forma correta de chamar:** `this.refreshKsmbdCardSummary()` → `Promise`. RPC: `['ksmbd-status']` (`storage_wol.sh:L440`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L74,L109,L297`.
- **Auditoria de engenharia:** Renderização segura (`textContent`), null-checks em todos os nós DOM. Porém faz parte de **`L6B-P1-302`**: quando chamado de dentro de `openKsmbdModal()` (`L297`), dispara um segundo fork `ksmbd-status` idêntico imediatamente após `openKsmbdModal` já ter recebido o mesmo JSON! Aceitar um parâmetro opcional `existingStatus` (evitando novo `fs.exec` quando já disponível) cortaria metade dos forks do KSMBD.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L440`.
- **Sugestão:** Extrair `_applyKsmbdCardSummary(st)` e chamá-lo diretamente a partir de `openKsmbdModal` sem novo `fs.exec('ksmbd-status')`. Impacto: elimina 1 fork redundante a cada abertura e a cada clique dentro do modal KSMBD.

### `openKsmbdFormatConfirmModal()` (`src/modules/storage_wol.js:L176-L254`) — Nota: D
- **O que faz e papel arquitetural:** Exibe modal de confirmação de formatação destrutiva de unidade USB (exFAT/EXT4/FAT32), solicita token single-use via `ksmbd-disk-action format-prepare <dev>` e exige que o usuário digite `SIM`.
- **Contrato / forma correta de chamar:** `(disk)` objeto com `device`, `label`, `name`, `size`. RPCs: `['ksmbd-disk-action', 'format-prepare', disk.device]` e `['ksmbd-disk-action', 'format', disk.device, fs, label, token]` (`storage_wol.sh:L747-L795`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L530`.
- **Auditoria de engenharia:** Boa blindagem conceitual (token anti-replay + digitação de `SIM` + bloqueio de MTD/UBI no backend). Porém apresenta **2 achados confirmados**:
  1. **Achado P0 (`L6B-P0-306` — corrida e token single-use em `L197-L228`):**
     - `confirmInput`'s `input` listener (`L226-L228`) destrava `formatBtn` apenas verificando `confirmInput.value.trim() !== 'SIM'`, **sem verificar se `formatToken` já chegou**! Se o usuário digitar `SIM` rapidamente (ou se `format-prepare` falhar silenciosamente em `L203` — `.catch(function() {})`), `args` (`L212-L213`) é enviado sem token e o backend rejeita sempre.
     - Adicionalmente, `classifyArkMutation` (`src/core/formatters.js:L288-L307`) não lista `format-prepare` como read-only, então `format-prepare` aciona a trava global de mutação da UI.
     - Finalmente, `storage_wol.sh:L756` remove o arquivo de token na primeira tentativa de `format`; se ocorrer erro recuperável (ex.: disco ocupado `EBUSY`), clicar novamente em `formatBtn` no `.catch()` (`L219`) reenvia o token já consumido e falha permanentemente sem reemitir `format-prepare`.
  2. **Achado P1 (`L6B-P1-308`):** `L230` passa string dinâmica `'⚠️ Formatar Unidade USB (' + disk.device + ')'` diretamente como `title` para `ui.showModal(...)` (`h4.innerHTML` em `ui.js:L3962`).
  - *Handler inline `L250`* (`click: function() { self.openKsmbdModal(); }`): volta corretamente ao modal KSMBD ao cancelar.
- **Confronto com upstream:** `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js` L3956–L3962), `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`), `storage_wol.sh:L747-L795`, `formatters.js:L288-L307`.
- **Sugestão:**
```js
// Antes (src/modules/storage_wol.js:L197-L230)
let formatToken = '';
fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'format-prepare', disk.device]).then(function(r) {
	try { const parsed = JSON.parse(r.stdout || '{}'); if (parsed && parsed.token) formatToken = parsed.token; } catch (e) {}
}).catch(function() {});
...
confirmInput.addEventListener('input', function() {
	formatBtn.disabled = (confirmInput.value.trim() !== 'SIM');
});
ui.showModal('⚠️ Formatar Unidade USB (' + disk.device + ')', [ ... ]);

// Depois: aguardar token, reemitir em falha e envolver título em array [title]
let formatToken = '';
const syncFormatBtn = function() {
	formatBtn.disabled = !(confirmInput.value.trim() === 'SIM' && !!formatToken);
};
const requestFormatToken = function() {
	formatToken = '';
	syncFormatBtn();
	return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'format-prepare', disk.device]).then(function(r) {
		if (r.code) throw new Error(r.stderr || _t('Falha ao preparar token de formatação'));
		const parsed = JSON.parse(r.stdout || '{}');
		if (!parsed.token) throw new Error(_t('Token de formatação não retornado'));
		formatToken = parsed.token;
		syncFormatBtn();
	}).catch(function(e) {
		ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
	});
};
requestFormatToken();
confirmInput.addEventListener('input', syncFormatBtn);
// No .catch() de formatBtn (L218): chamar requestFormatToken() para renovar o token single-use
ui.showModal([_t('⚠️ Formatar Unidade USB (') + disk.device + ')'], [ ... ]);
```
Impacto: elimina condição de corrida do token, corrige retries após falha e blinda o título contra HTML injection.

### `openKsmbdFormatConfirmModal > click [formatBtn]` (`src/modules/storage_wol.js:L208-L223`) — Nota: D
- **O que faz e papel arquitetural:** Envia `ksmbd-disk-action format <dev> <fs> <label> <token>` após confirmar `'SIM'`, notifica resultado e retorna ao modal KSMBD.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-disk-action', 'format', disk.device, fs, label, token]`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L208`.
- **Auditoria de engenharia:** Verifica `if (r.code)` e trata `.catch()`. Porém é parte direta de **`L6B-P0-306`**: permite envio sem `formatToken` se clicado antes do `format-prepare` resolver, e após qualquer erro reabilita o botão com o token já invalidado pelo backend.
- **Confronto com upstream:** `storage_wol.sh:L747-L795`.
- **Sugestão:** Checar `if (confirmInput.value.trim() !== 'SIM' || !formatToken) return;` em `L209` e renovar o token no `.catch()` conforme mostrado acima. Impacto: garante envio atômico e retry funcional.

### `openKsmbdWanWarningModal()` (`src/modules/storage_wol.js:L256-L285`) — Nota: A
- **O que faz e papel arquitetural:** Exibe alerta crítico de segurança antes de liberar a porta TCP 445 (SMB) na WAN, recomendando WireGuard/ZeroTier.
- **Contrato / forma correta de chamar:** `(onConfirm, onCancel)` callbacks opcionais. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L581`.
- **Auditoria de engenharia:** Excelente barreira de segurança com CTA positivo em "Manter Bloqueado na WAN" e título literal seguro. Ponto menor: sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** Boas práticas de segurança OpenWrt (nunca expor SMB 445 na WAN sem consentimento explícito).
- **Sugestão:** Envolver os textos em `_t()`. Impacto: i18n.

### `openKsmbdWanWarningModal > click [Manter Bloqueado]` (`src/modules/storage_wol.js:L277`) — Nota: S
- **O que faz e papel arquitetural:** Invoca `onCancel()` se fornecido.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L277`.
- **Auditoria de engenharia:** Seguro e com guarda `if (onCancel)`.
- **Confronto com upstream:** N/A.

### `openKsmbdWanWarningModal > click [Assumir Risco]` (`src/modules/storage_wol.js:L281`) — Nota: S
- **O que faz e papel arquitetural:** Invoca `onConfirm()` se fornecido.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L281`.
- **Auditoria de engenharia:** Seguro e com guarda `if (onConfirm)`.
- **Confronto com upstream:** N/A.

### `openKsmbdModal()` (`src/modules/storage_wol.js:L287-L818`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `ksmbd-status` e renderiza o painel completo do KSMBD (instalação, start/restart/pause/disable, keepalive, cartões de discos USB com montar/ejetar/benchmark/FSCK/formatar, zonas de firewall LAN/Guest/IoT/WAN, contas SMB com isolamento do SSH, parâmetros Workgroup/SMBv1 e guia Windows/macOS).
- **Contrato / forma correta de chamar:** `this.openKsmbdModal()`. RPC principal: `['ksmbd-status']` (`storage_wol.sh:L440`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L64,L217,L250,L353-L774`, `src/modules/system.js:L3147`.
- **Auditoria de engenharia:** Usa `closeModal` corretamente nos botões Fechar (`L809,L815`) e escapa todos os nomes de discos/usuários via `[valor]`. Contudo apresenta **2 problemas arquiteturais**:
  1. **Achado P1 (`L6B-P1-302`):** em `L293-L297`, executa `ksmbd-status` e imediatamente chama `self.refreshKsmbdCardSummary()`, que executa **outro** `ksmbd-status` concorrente! Como quase todo botão interno chama `self.openKsmbdModal()` após concluir, cada clique dispara **3 forks `/bin/sh`** (ação + `ksmbd-status` ×2).
  2. Não verifica `if (r.code)` em `L294` ao carregar `ksmbd-status` (em falha exibe modal vazio em vez de cair no `.catch()` de `L812`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276), `storage_wol.sh:L440-L818`.
- **Sugestão:**
```js
// Antes (src/modules/storage_wol.js:L293-L297 e similar em openWolModal L997-L1001)
return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-status']).then(function(r) {
	let st = {};
	try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
	self._ksmbdLastStatus = st;
	self.refreshKsmbdCardSummary(); // 2º fork idêntico!

// Depois: aplicar resumo no card a partir do payload já recebido
return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-status']).then(function(r) {
	if (r.code) throw new Error((r.stderr || '').trim() || _t('Falha ao consultar KSMBD'));
	const st = JSON.parse(r.stdout || '{}');
	self._applyKsmbdCardSummary(st); // 0 forks extras!
```
Impacto: reduz em 50% os forks do modal e trata falhas de leitura honestamente.

### `openKsmbdModal > click [Instalar KSMBD Agora]` (`src/modules/storage_wol.js:L322-L325`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal com `closeModal()` e aciona `self.installFeature('ksmbd')`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L322`.
- **Auditoria de engenharia:** Usa `closeModal()` corretamente antes de iniciar instalação.
- **Confronto com upstream:** `formatters.js:L576`.

### `openKsmbdModal > click [Iniciar / Ativar]` (`src/modules/storage_wol.js:L348-L358`) — Nota: A
- **O que faz e papel arquitetural:** Executa `ksmbd-control start` com `checkControlResult` e recarrega o modal.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-control', 'start']`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L348`.
- **Auditoria de engenharia:** Excelente uso de `checkControlResult` e `.catch()`. Apenas não desabilita o botão durante o RPC contra duplo-clique e herda `L6B-P1-302` via `openKsmbdModal()`.
- **Confronto com upstream:** `storage_wol.sh:L575`.
- **Sugestão:** Desabilitar `ev.currentTarget` durante o RPC. Impacto: evita acionamentos duplicados.

### `openKsmbdModal > click [Reiniciar]` (`src/modules/storage_wol.js:L362-L372`) — Nota: A
- **O que faz e papel arquitetural:** Executa `ksmbd-control restart` com `checkControlResult` e recarrega o modal.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-control', 'restart']`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L362`.
- **Auditoria de engenharia:** Valida erro corretamente via `checkControlResult` + `.catch()`; falta apenas disable anti-duplo-clique.
- **Confronto com upstream:** `storage_wol.sh:L575`.
- **Sugestão:** Receber `ev` e desabilitar `ev.currentTarget` durante o RPC. Impacto: evita duplo-clique.

### `openKsmbdModal > click [Pausar]` (`src/modules/storage_wol.js:L376-L386`) — Nota: A
- **O que faz e papel arquitetural:** Executa `ksmbd-control pause` (parada temporária sem desabilitar no boot) e recarrega o modal.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-control', 'pause']`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L376`.
- **Auditoria de engenharia:** Usa `checkControlResult` e `.catch()`; falta disable temporário no botão.
- **Confronto com upstream:** `storage_wol.sh:L575`.
- **Sugestão:** Desabilitar `ev.currentTarget` durante o RPC. Impacto: evita duplo-clique.

### `openKsmbdModal > click [Desativar]` (`src/modules/storage_wol.js:L391-L401`) — Nota: C
- **O que faz e papel arquitetural:** Para o servidor KSMBD e desabilita sua inicialização no boot (`ksmbd-control disable`).
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-control', 'disable']`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L391`.
- **Auditoria de engenharia:** Usa `checkControlResult` e `.catch()`, porém **Achado P1 (`L6B-P1-307`)**: desativa permanentemente o serviço no boot (interrompendo transferências SMB ativas de toda a rede) em 1 clique sem modal de confirmação.
- **Confronto com upstream:** `storage_wol.sh:L575`.
- **Sugestão:** Solicitar confirmação breve antes de executar `ksmbd-control disable` (diferenciando-o do `Pausar`). Impacto: evita queda acidental do NAS em clique errado.

### `openKsmbdModal > change [kaInput Keepalive]` (`src/modules/storage_wol.js:L418-L423`) — Nota: D
- **O que faz e papel arquitetural:** Liga ou desliga o keepalive anti-hibernação de HDs mecânicos USB via `ksmbd-control keepalive_on|keepalive_off`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['ksmbd-control', 'keepalive_on'|'keepalive_off']` (`storage_wol.sh:L602`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L418`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-310`):** omite `if (r.code)` / `checkControlResult` e não tem `.catch()`! Em falha do backend, exibe toast verde de sucesso e deixa `kaInput.checked` invertido em relação ao estado real no roteador (sem reverter o checkbox).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L602`.
- **Sugestão:**
```js
// Antes (src/modules/storage_wol.js:L418-L423)
change: function(ev) {
	const desired = ev.currentTarget.checked ? 'keepalive_on' : 'keepalive_off';
	fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', desired]).then(function() {
		ui.addNotification(null, E('p', {}, [desired === 'keepalive_on' ? 'Keepalive de HD externo ativado.' : 'Keepalive de HD externo desativado.']));
	});
}

// Depois
change: function(ev) {
	const input = ev.currentTarget;
	const checked = !!input.checked;
	const desired = checked ? 'keepalive_on' : 'keepalive_off';
	input.disabled = true;
	fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', desired])
		.then(checkControlResult)
		.then(function() {
			ui.addNotification(null, E('p', {}, [checked ? _t('Keepalive de HD externo ativado.') : _t('Keepalive de HD externo desativado.')]));
		}).catch(function(err) {
			input.checked = !checked;
			ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
		}).finally(function() { input.disabled = false; });
}
```
Impacto: elimina falso positivo e garante reversão do switch em caso de erro.

### `openKsmbdModal > click [Ejetar com Segurança]` (`src/modules/storage_wol.js:L456-L467`) — Nota: S
- **O que faz e papel arquitetural:** Desabilita o botão, executa `ksmbd-disk-action umount <dev>`, verifica `if (res.code)` e recarrega o modal.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['ksmbd-disk-action', 'umount', d.device]` (`storage_wol.sh:L660`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L456`.
- **Auditoria de engenharia:** Boa proteção contra duplo-clique, checagem de `res.code` e `.catch()` completos.
- **Confronto com upstream:** `storage_wol.sh:L660`.

### `openKsmbdModal > click [Montar Unidade]` (`src/modules/storage_wol.js:L471-L482`) — Nota: S
- **O que faz e papel arquitetural:** Monta e compartilha a partição USB via `ksmbd-disk-action mount <dev>`, validando `res.code` e atualizando o modal.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['ksmbd-disk-action', 'mount', d.device]` (`storage_wol.sh:L640`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L471`.
- **Auditoria de engenharia:** Desabilita o botão, verifica `res.code` e trata `.catch()`.
- **Confronto com upstream:** `storage_wol.sh:L640`.

### `openKsmbdModal > click [Benchmark de Velocidade]` (`src/modules/storage_wol.js:L486-L503`) — Nota: S
- **O que faz e papel arquitetural:** Executa benchmark sequencial de leitura/gravação na unidade USB (`ksmbd-disk-action benchmark <dev>`) e exibe resultado via `benchResultEl.textContent`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['ksmbd-disk-action', 'benchmark', d.device]` (`storage_wol.sh:L680`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L486`.
- **Auditoria de engenharia:** Desabilita botão, verifica `res.code`, trata `.catch()`, restaura rótulo em ambos os ramos e renderiza resultado via `textContent` (zero XSS).
- **Confronto com upstream:** `storage_wol.sh:L680`.

### `openKsmbdModal > click [Verificar / Reparar FSCK]` (`src/modules/storage_wol.js:L507-L524`) — Nota: S
- **O que faz e papel arquitetural:** Executa diagnóstico/reparo FSCK na partição USB (`ksmbd-disk-action checkfs <dev>`) e exibe a saída em `benchResultEl.textContent`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['ksmbd-disk-action', 'checkfs', d.device]` (`storage_wol.sh:L710`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L507`.
- **Auditoria de engenharia:** Checa `res.code`, trata `.catch()`, restaura botão e usa `textContent` (sem XSS mesmo com saída bruta do `fsck`).
- **Confronto com upstream:** `storage_wol.sh:L710`.

### `openKsmbdModal > click [Formatar…]` (`src/modules/storage_wol.js:L529-L531`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de confirmação destrutiva `self.openKsmbdFormatConfirmModal(d)` para o disco `d`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L529`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `openKsmbdModal > click [Atualizar / Sincronizar /mnt]` (`src/modules/storage_wol.js:L543-L547`) — Nota: D
- **O que faz e papel arquitetural:** Ressincroniza montagens `/mnt` e compartilhamentos via `ksmbd-disk-action sync_shares` e reabre o modal.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-disk-action', 'sync_shares']` (`storage_wol.sh:L796`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L543`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-310`):** não verifica `if (r.code)` / `checkControlResult` e não tem `.catch()`, engolindo qualquer erro de sincronização ou gerando `UnhandledPromiseRejection`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L796`.
- **Sugestão:** Encadear `.then(checkControlResult)` e `.catch(function(err) { ui.addNotification(..., 'danger'); })`, desabilitando o botão durante o RPC. Impacto: erros de sincronização passam a ser reportados.

### `openKsmbdModal > change [zChk Zona Firewall]` (`src/modules/storage_wol.js:L576-L606`) — Nota: S
- **O que faz e papel arquitetural:** Altera o acesso KSMBD por zona de firewall (`lan`/`guest`/`iot`/`wan`) via `ksmbd-interface-access <zona> 1|0`, interceptando a habilitação em `wan` para exigir o modal crítico `openKsmbdWanWarningModal`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['ksmbd-interface-access', z.key, '1'|'0']` (`storage_wol.sh:L510`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L576`.
- **Auditoria de engenharia:** Excelente segurança: desmarca `input.checked = false` imediatamente antes de exibir o alerta WAN, usa `checkControlResult`, desabilita o checkbox durante o RPC e trata `.catch()` em ambos os fluxos.
- **Confronto com upstream:** OpenWrt `fw4`/`fw3`, `storage_wol.sh:L510`.

### `openKsmbdModal > click [Mudar Permissão SMB]` (`src/modules/storage_wol.js:L660-L671`) — Nota: A
- **O que faz e papel arquitetural:** Alterna permissão de usuário SMB entre `ro` e `rw` via `ksmbd-user-action permission <user> ro|rw` e recarrega o modal.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-user-action', 'permission', u.username, nextPerm]` (`storage_wol.sh:L620`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L660`.
- **Auditoria de engenharia:** Usa `checkControlResult` e `.catch()`. Apenas falta desabilitar o botão contra duplo-clique.
- **Confronto com upstream:** `storage_wol.sh:L620`.
- **Sugestão:** Desabilitar `ev.currentTarget` enquanto o RPC estiver em voo. Impacto: evita cliques duplos.

### `openKsmbdModal > click [Remover Conta SMB]` (`src/modules/storage_wol.js:L676-L686`) — Nota: C
- **O que faz e papel arquitetural:** Remove permanentemente um usuário do banco `/etc/ksmbd/ksmbdpwd.db` via `ksmbd-user-action delete <user>`.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-user-action', 'delete', u.username]` (`storage_wol.sh:L615`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L676`.
- **Auditoria de engenharia:** Usa `checkControlResult` e `.catch()`, porém **Achado P1 (`L6B-P1-307`)**: exclui a conta SMB imediatamente em 1 clique sem modal de confirmação.
- **Confronto com upstream:** `storage_wol.sh:L615`.
- **Sugestão:** Solicitar confirmação breve (`Remover conta SMB <user>?`) antes de disparar `delete`. Impacto: impede exclusão acidental de contas em uso.

### `openKsmbdModal > click [Adicionar / Atualizar Conta SMB]` (`src/modules/storage_wol.js:L730-L744`) — Nota: A
- **O que faz e papel arquitetural:** Valida preenchimento de usuário e senha e cria/atualiza conta SMB via `ksmbd-user-action add <user> <pass> <perm>`.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-user-action', 'add', u, p, perm]` (`storage_wol.sh:L608`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L730`.
- **Auditoria de engenharia:** Verifica `if (res.code)` e trata `.catch()`. Como `fs.exec` passa argumentos via vetor `execv` (sem shell expansion no `rpcd`), caracteres especiais na senha não injetam comandos no `rpcd`. Ponto menor: desabilitar botão durante o RPC e usar `_t()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L608`.
- **Sugestão:** Desabilitar o botão durante a execução e aplicar `_t()`. Impacto: evita criação duplicada por duplo-clique.

### `openKsmbdModal > click [Salvar Parâmetros SMB]` (`src/modules/storage_wol.js:L764-L778`) — Nota: A
- **O que faz e papel arquitetural:** Persiste Workgroup, descrição do servidor, flag `guest_ok` e compatibilidade `smbv1_legacy` via `ksmbd-config-save`.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['ksmbd-config-save', wg, desc, guest, smbv1]` (`storage_wol.sh:L545`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L764`.
- **Auditoria de engenharia:** Verifica `if (res.code)` e trata `.catch()`. Ponto menor: desabilitar botão durante o RPC e exibir lembrete de segurança caso `smbv1Chk.checked === true` (SMBv1 é protocolo legado vulnerável).
- **Confronto com upstream:** `storage_wol.sh:L545`.
- **Sugestão:** Desabilitar botão durante o salvamento e aplicar `_t()`. Impacto: evita envios duplicados.

### `wolCard()` (`src/modules/storage_wol.js:L823-L907`) — Nota: C
- **O que faz e papel arquitetural:** Constrói o card colapsável "Wake-on-LAN (WoL)" com resumo de interface, hosts detectados, favoritos salvos, strip de disparo rápido e ações.
- **Contrato / forma correta de chamar:** `this.wolCard()` → `HTMLElement` `<section>`. Agenda `refreshWolCardSummary()` em `350ms` (`L905`).
- **Chamadores reais e ordem:** `src/modules/render.js:L2195`.
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-302`):** dispara `window.setTimeout(..., 350)` executando `wol-status` (1 fork `/bin/sh` completo lendo ARP/DHCP/UCI) a cada carregamento do dashboard mesmo com `etherwake` desinstalado ou card recolhido; além disso omite `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** `LuCI.dom`, `storage_wol.sh:L800`.
- **Sugestão:** Condicionar o boot fetch à instalação/expansão do card (`onToggle(expanded)`). Impacto: reduz forks no boot do painel.

### `wolCard > click [Instalar Wake-on-LAN]` (`src/modules/storage_wol.js:L866`) — Nota: S
- **O que faz e papel arquitetural:** Delega instalação do pacote `etherwake` para `self.installFeature('wol')`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L866`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `ezsetup.sh:L2441`.

### `wolCard > click [Abrir Central Wake-on-LAN]` (`src/modules/storage_wol.js:L871`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal da Central Wake-on-LAN (`self.openWolModal()`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L871`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `wolCard > click [Ocultar sugestão]` (`src/modules/storage_wol.js:L875`) — Nota: S
- **O que faz e papel arquitetural:** Oculta o card opcional Wake-on-LAN via `self.setFeatureHidden('wol', true)`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L875`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `refreshWolCardSummary()` (`src/modules/storage_wol.js:L909-L966`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `wol-status`, atualiza contadores de hosts/favoritos e renderiza os botões de disparo rápido no `#ex-wol-quick-strip`.
- **Contrato / forma correta de chamar:** `this.refreshWolCardSummary()` → `Promise`. RPC: `['wol-status']` (`storage_wol.sh:L800`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L905,L1001`, `src/modules/devices.js:L1960`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `[fv.name]` e `textContent`). Contudo faz parte de **`L6B-P1-302`**: quando chamado por `openWolModal` (`L1001`), repete integralmente a chamada `wol-status` que acabou de retornar na linha `L997`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L800`.
- **Sugestão:** Extrair `_applyWolCardSummary(st)` e reaproveitar o payload já obtido em `openWolModal`. Impacto: elimina fork duplicado a cada abertura/ação do modal WoL.

### `refreshWolCardSummary > click [Acordar favorito]` (`src/modules/storage_wol.js:L956-L958`) — Nota: A
- **O que faz e papel arquitetural:** Dispara Wake-on-LAN para um favorito diretamente do card principal (`self.triggerWolWake(fv.mac, fv.name, fv.iface || st.lan_iface || 'br-lan')`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L956`.
- **Auditoria de engenharia:** Não passa `ev.currentTarget` (o que por acaso evita a corrupção de rótulo de `L6B-P0-307`, mas também deixa o botão sem estado `disabled` durante o disparo).
- **Confronto com upstream:** N/A.
- **Sugestão:** Após corrigir `L6B-P0-307` em `triggerWolWake` (preservando `origLabel`), passar `ev.currentTarget` para impedir duplo-clique. Impacto: feedback visual imediato sem destruir o nome do favorito no botão.

### `triggerWolWake()` (`src/modules/storage_wol.js:L968-L989`) — Nota: D
- **O que faz e papel arquitetural:** Envia pacote mágico IEEE 802.3 (`wol-wake <mac> <iface>`) com feedback visual temporário no botão e notificação.
- **Contrato / forma correta de chamar:** `(mac, name, iface, btnEl)`. RPC: `['wol-wake', mac, iface || 'br-lan']` (`storage_wol.sh:L865`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L957,L1099,L1132`, `src/modules/devices.js:L1947`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-307` — ordem invertida + corrupção de rótulo em `L974-L982`):**
  1. `L975-L979` define `btnEl.textContent = '✅ Pacote Enviado!'` e agenda `window.setTimeout(..., 2500)` **antes** de verificar `if (r.code) throw new Error(...)` em `L980`! Quando o backend falha (por exemplo `etherwake` não instalado — exit 3), o bloco `.catch()` restaura o botão imediatamente em `L985`, mas o timer já agendado continua vivo e reescreve o botão 2,5s depois (ou exibe `'✅ Pacote Enviado!'` brevemente antes do erro).
  2. Tanto `L978` quanto `L985` hardcoded sobrescrevem o texto do botão para `'⚡ Acordar (Wake)'`, destruindo permanentemente o rótulo `'⚡ Disparar Magic Packet Agora'` do botão manual (`L1101`)!
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276), `Window.setInterval` / timers (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`), `storage_wol.sh:L865`.
- **Sugestão:**
```js
// Antes (src/modules/storage_wol.js:L968-L989)
triggerWolWake: function(mac, name, iface, btnEl) {
	if (btnEl) { btnEl.disabled = true; btnEl.textContent = '⚡ Enviando…'; }
	return fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-wake', mac, iface || 'br-lan']).then(function(r) {
		if (btnEl) {
			btnEl.disabled = false;
			btnEl.textContent = '✅ Pacote Enviado!';
			window.setTimeout(function() { btnEl.textContent = '⚡ Acordar (Wake)'; }, 2500);
		}
		if (r.code) throw new Error(r.stderr || 'Falha ao enviar Magic Packet');
		ui.addNotification(null, E('p', {}, ['⚡ Magic Packet ...']));
	}).catch(function(err) {
		if (btnEl) { btnEl.disabled = false; btnEl.textContent = '⚡ Acordar (Wake)'; }
		ui.addNotification(null, E('p', {}, [err.message]), 'danger');
	});
}

// Depois
triggerWolWake: function(mac, name, iface, btnEl) {
	const origLabel = btnEl ? btnEl.textContent : '';
	if (btnEl) {
		btnEl.disabled = true;
		btnEl.textContent = _t('⚡ Enviando…');
	}
	return fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-wake', mac, iface || 'br-lan']).then(function(r) {
		if (r.code) throw new Error((r.stderr || '').trim() || _t('Falha ao enviar Magic Packet'));
		if (btnEl) {
			btnEl.disabled = false;
			btnEl.textContent = _t('✅ Pacote Enviado!');
			window.setTimeout(function() {
				if (document.body.contains(btnEl)) btnEl.textContent = origLabel;
			}, 2500);
		}
		ui.addNotification(null, E('p', {}, ['⚡ Magic Packet (Wake-on-LAN) enviado para ' + (name || mac) + ' [' + mac + '] na interface ' + (iface || 'br-lan') + '!']));
	}).catch(function(err) {
		if (btnEl) {
			btnEl.disabled = false;
			btnEl.textContent = origLabel;
		}
		ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
	});
}
```
Impacto: impede falso feedback positivo e preserva o rótulo original de cada botão chamador.

### `openWolModal()` (`src/modules/storage_wol.js:L991-L1208`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `wol-status` e renderiza a Central Wake-on-LAN (banner de instalação `etherwake`, formulário manual MAC/nome/interface, tabela ordenada de hosts ARP+DHCP+Favoritos e guia BIOS/Windows).
- **Contrato / forma correta de chamar:** `this.openWolModal()`. RPC: `['wol-status']` (`storage_wol.sh:L800`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L871,L1082,L1143`, `src/modules/system.js:L3148`.
- **Auditoria de engenharia:** Renderização 100% segura contra XSS (`[d.name]`, `[d.mac]`, `[d.ip]`) e uso correto de `closeModal` em `L1199,L1205`. Porém: (1) **Achado P1 (`L6B-P1-302`)**: chama `self.refreshWolCardSummary()` (`L1001`) logo após receber `wol-status` (`L997`), duplicando o fork shell a cada abertura/ação; (2) não verifica `if (r.code)` em `L998`; (3) sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L800`.
- **Sugestão:** Verificar `if (r.code) throw ...` em `L998` e atualizar o card com o objeto `st` já recebido sem refazer `wol-status`. Impacto: corta forks pela metade e trata falhas de status.

### `openWolModal > click [Instalar etherwake Agora]` (`src/modules/storage_wol.js:L1029-L1032`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal com `closeModal()` e dispara `self.installFeature('wol')`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L1029`.
- **Auditoria de engenharia:** Limpo e usa `closeModal()`.
- **Confronto com upstream:** `formatters.js:L576`.

### `openWolModal > click [Fixar nos Favoritos]` (`src/modules/storage_wol.js:L1071-L1086`) — Nota: A
- **O que faz e papel arquitetural:** Valida o MAC digitado no formato `AA:BB:CC:DD:EE:FF` e salva nos favoritos via `wol-target-save <mac> <name> '' <iface>`.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['wol-target-save', m, n, '', ifc]` (`storage_wol.sh:L821`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L1071`.
- **Auditoria de engenharia:** Boa validação de MAC, envia `''` no campo IP (evitando `L6B-P0-308`), checa `if (res.code)` e trata `.catch()`. Apenas falta disable contra duplo-clique e `_t()`.
- **Confronto com upstream:** `storage_wol.sh:L821`.
- **Sugestão:** Desabilitar botão durante o RPC e aplicar `_t()`. Impacto: evita cliques duplicados.

### `openWolModal > click [Disparar Magic Packet Agora]` (`src/modules/storage_wol.js:L1091-L1100`) — Nota: B
- **O que faz e papel arquitetural:** Valida o MAC manual e dispara `self.triggerWolWake(m, n, ifc, ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Delega para `triggerWolWake`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L1091`.
- **Auditoria de engenharia:** Validação de MAC correta; impactado por `L6B-P0-307` em `triggerWolWake`, que após 2,5s ou em erro sobrescreve permanentemente o texto `'⚡ Disparar Magic Packet Agora'` para `'⚡ Acordar (Wake)'`.
- **Confronto com upstream:** `storage_wol.js:L968`.
- **Sugestão:** Resolvido automaticamente pela correção de `triggerWolWake` (`origLabel`). Impacto: preserva rótulo original do botão.

### `openWolModal > click [Acordar Wake tabela]` (`src/modules/storage_wol.js:L1131-L1133`) — Nota: B
- **O que faz e papel arquitetural:** Dispara Wake-on-LAN para a linha da tabela (`self.triggerWolWake(d.mac, d.name, d.iface || lanIface, ev.currentTarget)`).
- **Contrato / forma correta de chamar:** Handler `click(ev)`. Delega para `triggerWolWake`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L1131`.
- **Auditoria de engenharia:** Delegação correta, mas afetado pela ordem invertida em `triggerWolWake` (`L6B-P0-307`) quando o backend falha.
- **Confronto com upstream:** `storage_wol.js:L968`.
- **Sugestão:** Resolvido pela correção de `L6B-P0-307`. Impacto: feedback fidedigno em falha.

### `openWolModal > click [Fixado / Favoritar]` (`src/modules/storage_wol.js:L1138-L1145`) — Nota: D
- **O que faz e papel arquitetural:** Alterna o status de favorito de um dispositivo na tabela chamando `wol-target-delete <mac>` ou `wol-target-save <mac> <name> <ip> <iface>` e recarregando o modal.
- **Contrato / forma correta de chamar:** Handler `click`. RPCs: `['wol-target-delete', d.mac]` (`storage_wol.sh:L852`) e `['wol-target-save', ...]` (`storage_wol.sh:L821`).
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L1138`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-310`):** não verifica `if (r.code)` / `checkControlResult` e não possui `.catch()` em `L1142-L1144`! Além disso, se `d.ip` não for IPv4 válido (ex.: IPv6), o backend rejeita `wol-target-save` e a falha é silenciosamente ignorada enquanto o modal simplesmente recarrega sem avisar o usuário.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `storage_wol.sh:L821-L865`.
- **Sugestão:**
```js
// Antes (src/modules/storage_wol.js:L1138-L1145)
click: function() {
	const cmd = d.favorite
		? ['wol-target-delete', d.mac]
		: ['wol-target-save', d.mac, d.name || 'PC LAN', d.ip || '', d.iface || lanIface];
	fs.exec('/usr/sbin/equipe-dashboard-control', cmd).then(function() {
		self.openWolModal();
	});
}

// Depois
click: function(ev) {
	const btn = ev.currentTarget;
	const validIpv4 = /^(?:\d{1,3}\.){3}\d{1,3}$/.test(d.ip || '') ? d.ip : '';
	const cmd = d.favorite
		? ['wol-target-delete', d.mac]
		: ['wol-target-save', d.mac, d.name || 'PC LAN', validIpv4, d.iface || lanIface];
	btn.disabled = true;
	fs.exec('/usr/sbin/equipe-dashboard-control', cmd)
		.then(checkControlResult)
		.then(function() {
			return self.openWolModal();
		}).catch(function(err) {
			btn.disabled = false;
			ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
		});
}
```
Impacto: elimina falhas silenciosas ao favoritar/remover e impede rejeição por IPv6 no campo IPv4.

---

## Achados da Parte 5 (Subconjunto de `devices.js`, `doctor_perf.js` e `storage_wol.js`)

*A tabela consolidada completa dos 5 arquivos (11 P0, 12 P1, 9 P2 = 32 achados) está em `docs/audit/full-v2.2.31/AUDIT_LOTE_6B_parte3.md`. Abaixo o subconjunto específico dos 3 arquivos desta Parte 5, com exatamente os mesmos IDs canônicos:*

| ID | Sev | Arquivo:Linha | Função | Resumo do achado |
|---|---|---|---|---|
| `L6B-P0-305` | **P0** | `src/modules/doctor_perf.js:L878-L907,L920-L923,L1340-L1345` | `systemPerfCard > savePerf`, `change [toggleInput]`, `change [trimSelect]` | Rollback corrompido em falha de `system-perf-save` (`isNegated` trava checkbox errado; `ram_trim_interval` vira `false` e não reverte `<select>`). |
| `L6B-P0-306` | **P0** | `src/modules/storage_wol.js:L197-L228` | `openKsmbdFormatConfirmModal` | Corrida no token single-use `format-prepare` (`formatBtn` destrava antes do token chegar; retry falha sem reemitir token; falta read-only em `classifyArkMutation`). |
| `L6B-P0-307` | **P0** | `src/modules/storage_wol.js:L974-L982` | `triggerWolWake` | Exibe `'✅ Pacote Enviado!'` + agenda `setTimeout(2500)` antes de checar `if (r.code)` e corrompe rótulo `'⚡ Disparar Magic Packet Agora'` para `'⚡ Acordar (Wake)'`. |
| `L6B-P0-308` | **P0** | `src/modules/devices.js:L1956,L1995` | `configureDevice` | Envia `'IPv6 Puro'`/`'—'`/IPv6 como argumento IPv4 para `wol-target-save` (rejeitado em `storage_wol.sh:L836`) e `device-save` (burla fallback `[ -z "$ip" ]` em `devices.sh:L2125`). |
| `L6B-P0-310` | **P0** | `src/modules/storage_wol.js:L72,L420,L544,L1142` *(+ `netwatch.js` na Parte 3)* | `ksmbdCard`, `openKsmbdModal`, `openWolModal` | Ausência de `if (r.code)`/`checkControlResult` e `.catch()` em `ksmbd-control`, `keepalive`, `sync_shares` e `wol-target-save/delete`. |
| `L6B-P0-311` | **P0** | `src/modules/doctor_perf.js:L1675-L1684,L1702-L1711` | `runDoctorAudit`, `runDoctorFix` | Ausência de `if (r.code)` em `doctor-run` e `doctor-fix` — erro com stdout vazio sobrescreve `doctorStatus = {}` (marcando "SISTEMA 100% SAUDÁVEL") e exibe toast verde. |
| `L6B-P1-302` | **P1** | `src/modules/storage_wol.js:L109,L293-L297,L905,L997-L1001` | `ksmbdCard`, `openKsmbdModal`, `wolCard`, `openWolModal` | Forks duplicados `ksmbd-status`/`wol-status` (×2 ao abrir modal, ×3 por clique interno) + boot fetch incondicional em 250ms/350ms mesmo colapsado/não instalado. |
| `L6B-P1-306` | **P1** | `src/modules/devices.js:L732-L896` | `renderDevices` | Badge `🎯 DMZ Ativa` ausente no ramo full-render (`L842-L848`); ramo in-place retorna sem atualizar `this.devices = devices` (`L811`) deixando closures `d` obsoletas em `Configurar` (`L888`). |
| `L6B-P1-307` | **P1** | `src/modules/doctor_perf.js:L825,L850`; `src/modules/storage_wol.js:L391,L676` *(+ `network.js`/`netwatch.js`)* | `systemPerfCard`, `openKsmbdModal` | Ações destrutivas/estruturais em 1 clique sem confirmação (`system-storage-purge`, `system-hardware-auto-tune`, `ksmbd-control disable`, `ksmbd-user-action delete`). |
| `L6B-P1-308` | **P1** | `src/modules/storage_wol.js:L230` *(+ `network.js`)* | `openKsmbdFormatConfirmModal` | Título dinâmico passado como string crua para `ui.showModal(...)` (`h4.innerHTML` em `ui.js:L3962`). |
| `L6B-P1-309` | **P1** | `src/modules/devices.js:L2010,L2018`; `src/modules/doctor_perf.js:L24,L48,L62,L84,L511,L531,L722,L1647` *(+ `network.js`/`netwatch.js`)* | `configureDevice`, `showHighRamZramConfirmModal`, `showLowEndMipsZramConfirmModal`, `openDnsTurboModal`, `openNetworkCapacityModal`, `showDoctorModal` | Shadowing local `const closeModal = function() { ui.hideModal(); };` (`L531`) e chamadas diretas a `ui.hideModal()` pulando `closeModal()` global (`formatters.js:L576`). |
| `L6B-P2-301` | **P2** | `src/modules/doctor_perf.js:L893,L895,L933,L938` | `systemPerfCard` | `console.log('[PERF_SAVE]...')` e `console.log('[PERF_CLICK]...')` em produção. |
| `L6B-P2-302` | **P2** | `src/modules/devices.js:L9,L688,L870,L1035,L1046,L1118` | `renderDevices`, `updateSecondaryBanner`, `configureDevice` | IP de laboratório hardcoded `192.168.73.1` / `192.168.73.120` e sufixo hardcoded `(.2)` no banner de roteadores secundários. |
| `L6B-P2-304` | **P2** | `src/modules/devices.js:L868-L887,L1047-L1052` | `renderDevices`, `updateSecondaryBanner` | Links `target="_blank"` sem `rel="noopener noreferrer"` e `http://<ip>/` sem validação IPv4. |
| `L6B-P2-305` | **P2** | `src/modules/doctor_perf.js:L1670-L1689,L1696-L1717` (`localStorage` em `L1701`) | `runDoctorAudit`, `runDoctorFix` | `localStorage.removeItem` sem `try/catch` em `L1701` (lança `SecurityError` em modo privado estrito) + botão externo (`lifecycle.js:L1132`) nunca reabilitado após sucesso. |
| `L6B-P2-306` | **P2** | `src/modules/doctor_perf.js:L727,L761,L1422` *(+ `network.js`)* | `openNetworkCapacityModal`, `systemPerfCard` | Botão restaura texto errado em erro (`L727`); `isOpkg` assume `opkg` só em `ar71xx`/`ath79` (`L761`); emoji `'💡 💡'` duplicado (`L1422`). |
| `L6B-P2-308` | **P2** | `src/modules/devices.js`, `src/modules/doctor_perf.js`, `src/modules/storage_wol.js` | Múltiplas funções de UI | Lacunas generalizadas de `_t()` em títulos, badges, notificações e modais. |
| `L6B-P2-309` | **P2** | `src/modules/devices.js:L734,L1110`; `src/modules/doctor_perf.js:L6` *(+ `network.js`)* | `renderDevices`, `togglePassword`, `showHighRamZramConfirmModal` | `d.mac` sem `CSS.escape` em `querySelector`; `togglePassword` sem null-check; `setInterval` de 5s sem guarda `document.body.contains(finalButton)`. |

---

## Referências consultadas

- LuCI JSAPI (`dom`, `fs`, `poll`, `ui`, `view`, `rpc`): `https://openwrt.github.io/luci/jsapi/`, `https://openwrt.github.io/luci/jsapi/luci/dom`, `https://openwrt.github.io/luci/jsapi/luci/fs`, `https://openwrt.github.io/luci/jsapi/luci/ui`
- Código-fonte LuCI `openwrt-24.10` / `openwrt-25.12`:
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/luci.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/ui.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/fs.js`
- MDN Web Docs (HTTP 200 verificados):
  - `https://developer.mozilla.org/en-US/docs/Web/API/Window/localStorage`
  - `https://developer.mozilla.org/en-US/docs/Web/API/console/log_static`
  - `https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`
  - `https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/catch`
  - `https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`
  - `https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`
  - `https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand`
  - `https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`
  - `https://developer.mozilla.org/en-US/docs/Web/HTML/Attributes/rel/noopener`
  - `https://developer.mozilla.org/en-US/docs/Web/API/CSS/escape_static`
  - `https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`
- IETF RFCs (HTTP 200 verificados):
  - `https://datatracker.ietf.org/doc/html/rfc8925` (IPv6-Only Preferred Option)
  - `https://datatracker.ietf.org/doc/html/rfc8290` (FQ-CoDel / SQM)
  - `https://datatracker.ietf.org/doc/html/rfc8484` (DNS over HTTPS — DoH)
