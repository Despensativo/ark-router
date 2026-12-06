# Auditoria Completa ARK Router v2.2.31 — Lote 5A (Parte 2): `ezsetup.sh`

- **Escopo exclusivo:** `root/usr/lib/ark/modules/ezsetup.sh` (2.855 linhas)
- **Versão auditada:** `2.2.31` — confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Cobertura:** `Funções encontradas: 45 | Funções auditadas: 45/45` (44 funções de topo + 1 função aninhada `features_payload()` em `L1864-L2137`; adicionalmente, todos os 37 blocos `case` de `handle_ezsetup()` possuem sub-ficha individual).
- **Comando de contagem utilizado:**
  ```sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/ezsetup.sh
  ```
- **Checagem estática complementar:** `shellcheck -s sh -e SC3043 -S warning root/usr/lib/ark/modules/ezsetup.sh` e `wc -l` dos 13 módulos carregados no preâmbulo (`22.448` linhas importadas + `2.855` linhas de `ezsetup.sh` = `25.303` linhas parseadas a cada invocação).

## Observação sobre o Preâmbulo do Módulo (`root/usr/lib/ark/modules/ezsetup.sh:L1-L23`)

O preâmbulo aplica corretamente guarda de reentrada (`_ARK_EZSETUP_SH_LOADED`), porém faz `source` incondicional de 13 arquivos (`common.sh`, `logging.sh`, `validation.sh` e 10 módulos de domínio: `network.sh`, `sqm.sh`, `wifi.sh`, `devices.sh`, `starlink.sh`, `speedify.sh`, `vpn.sh`, `adblock.sh`, `system.sh`, `storage_wol.sh` — somando **22.448 linhas**). Isso penaliza qualquer operação leve roteada ao módulo (`card-state-get`, `self-update-status`, `ez-setup-install-status`, `features`) e até outros módulos que fazem `. ezsetup.sh` apenas para ler `ark_package_manager()` ou `feature_active()` (`devices.sh:L1551,L1737,L2006,L2074`). Recomenda-se lazy-loading por ação dentro de `handle_ezsetup()` e mover helpers puros (`ark_package_manager`, `ark_operation_profile`) para `common.sh` (**achado `L5A-P1-201`**).

---

## Fichas por Função (ordem exata do arquivo)

### 1. `feature_package()` (`root/usr/lib/ark/modules/ezsetup.sh:L24-L49`) — Nota: **A**
- **O que faz e papel arquitetural:** Mapeia a chave lógica de qualquer uma das 21 funcionalidades registradas (`sqm`, `mwan3`, `nlbwmon`, `upnp`, `speedtest`, `speedify`, `zerotier`, `wireguard`, `adblock`, `irqbalance`, `usteer`, `htop`, `zram`, `ksmbd`, `wol`, `history`, `hardware_tune`, `firewall_guard`, `autowan`, `clock_preserver`, `safe_shutdown`) para o nome do pacote principal correspondente, atuando também como allowlist de chaves válidas de recursos.
- **Contrato / forma correta de chamar:** `feature_package <key>`. Sem globais lidas, sem `source` prévio e sem lock. Imprime o nome do pacote em stdout sem `\n` e retorna `0`; retorna `1` para chave desconhecida.
- **Chamadores reais e ordem:** Chamada apenas internamente em `ezsetup.sh` (`L57`, `L260`, `L1506`, `L1818`, `L2390`, `L2442`, `L2597`, `L2614`, `L2650`). Todos passam `$1` corretamente.
- **Auditoria de engenharia:** POSIX/BusyBox ash limpo (zero forks, `case` + `printf` puro). Segurança: funciona bem como allowlist estrita contra path traversal em `/tmp/equipe-dashboard-install-$key.*` (`L2449`, `L2598`, `L2615`) e injeção em nomes de seção UCI (`L263`, `L2392`, `L2443`). Inconsistência arquitetural menor: retorna `kmod-zram` para `zram` (`L38`), enquanto `ark_feature_remove_internal()` (`L417`) tenta remover `zram-swap`; e retorna `ark-*` para recursos nativos embutidos (`L42-L46`), que não existem como pacotes individuais nos repositórios OpenWrt (fazendo `feature-install` tentar `apk add ark-hardware-tune` se o arquivo init faltar).
- **Confronto com upstream:** No OpenWrt (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/zram-swap/Makefile` L15-L24), o pacote de gerenciamento de swap ZRAM é `zram-swap`, que já declara `DEPENDS:=+kmod-zram`; instalar apenas `kmod-zram` não instala o script `/etc/init.d/zram`.
- **Sugestão:** Alinhar `zram` entre `feature_package` e `ark_feature_remove_internal` e separar a allowlist de recursos nativos (não instaláveis via `apk`/`opkg`) dos pacotes de repositório.
  - **Antes (`L38`, `L42-L46`):**
    ```sh
    zram) printf kmod-zram ;;
    hardware_tune) printf ark-hardware-tune ;;
    ```
  - **Depois:**
    ```sh
    zram) printf zram-swap ;;
    # Para recursos nativos embutidos, usar helper is_native_feature() antes de acionar apk/opkg
    ```
  - **Impacto:** Consistência de ciclo de vida instalar/remover ZRAM e prevenção de erro confuso no `apk`/`opkg` para recursos nativos.

---

### 2. `bulk_feature_keys()` (`root/usr/lib/ark/modules/ezsetup.sh:L51-L53`) — Nota: **S**
- **O que faz e papel arquitetural:** Retorna a lista canônica de chaves de recursos leves elegíveis para instalação em lote (`sqm mwan3 nlbwmon upnp`).
- **Contrato / forma correta de chamar:** `bulk_feature_keys` (sem argumentos, sem globais, sem lock). Imprime lista separada por espaços em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L2629` (`feature-install-missing`). Chamador correto.
- **Auditoria de engenharia:** POSIX puro, zero forks, determinístico, sem risco de segurança ou concorrência.
- **Confronto com upstream:** Os quatro pacotes correspondentes (`luci-app-sqm`, `luci-app-mwan3`, `luci-app-nlbwmon`, `luci-app-upnp`) são pacotes padrão dos feeds OpenWrt `luci`/`packages` (`openwrt-24.10` e `main`).

---

### 3. `feature_missing_installable()` (`root/usr/lib/ark/modules/ezsetup.sh:L55-L80`) — Nota: **C**
- **O que faz e papel arquitetural:** Decide se um recurso listado para instalação em lote está ausente (ou com variante UPnP incompatível com o motor de firewall) e elegível para instalação automática.
- **Contrato / forma correta de chamar:** `feature_missing_installable <key>`. Requer `common.sh` (`is_fw4`, `is_fw3`, `installed`, `ark_upnp_is_legacy_iptables`, `ark_upnp_is_legacy_nftables_on_fw3`). Lê `ARK_SPEEDTEST_RAM_MIN_KB` (default `25600`). Sem lock. Retorna `0` se faltante e instalável, `1` caso contrário.
- **Chamadores reais e ordem:** `ezsetup.sh:L2630` (`feature-install-missing`) e `tests/test_firewall_engine.py:L119`. Chamadores passam `$1` corretamente.
- **Auditoria de engenharia:** POSIX válido (`local` aceito em BusyBox ash). **Defeito real (`L5A-P0-212`):** no ramo `speedtest` (`L60-L65`), chama `feature_active speedtest && return 1`, porém `feature_active speedtest` (`L244`) retorna `0` sempre que `wget` ou `curl` existir no sistema — e BusyBox `wget` existe em 100% dos roteadores OpenWrt! Consequentemente, `feature_missing_installable speedtest` nunca retorna `0` (código morto em `L62-L64`). Adicionalmente, `L62` duplica `ark_tmp_avail_kb()` com `df -k /tmp | awk` (**`L5A-P2-203`**) e não checa `user_removed=1` (que já faz `installed` retornar `1` em `common.sh:L378`, ou seja, um recurso explicitamente removido pelo usuário seria reinstalado pelo `feature-install-missing`!).
- **Confronto com upstream:** O ramo `upnp` (`L66-L74`) acerta na distinção `fw4` (`miniupnpd-nftables`) vs `fw3` (`miniupnpd-iptables`/`miniupnpd`), coerente com `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile` (`L42-L54`).
- **Sugestão:** Não chamar `feature_active speedtest` com fallback `wget`/`curl`; verificar binário real `speedtest-go`, reutilizar `ark_tmp_avail_kb` e respeitar `user_removed=1`.
  - **Antes (`L60-L65`):**
    ```sh
    speedtest)
        feature_active speedtest && return 1
        tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4}')"; [ -n "$tmp_avail" ] || tmp_avail=0
        [ "$tmp_avail" -ge "${ARK_SPEEDTEST_RAM_MIN_KB:-25600}" ] || return 1
        return 0
        ;;
    ```
  - **Depois:**
    ```sh
    speedtest)
        { command -v speedtest-go >/dev/null 2>&1 || [ -x /tmp/ark-speedtest/speedtest-go ]; } && return 1
        tmp_avail="$(ark_tmp_avail_kb)"
        [ "$tmp_avail" -ge "${ARK_SPEEDTEST_RAM_MIN_KB:-25600}" ] || return 1
        return 0
        ;;
    ```
  - **Impacto:** Corrige bug funcional no diagnóstico de instalabilidade do `speedtest-go` e respeita a preferência `user_removed`.

---

### 4. `cleanup_packages()` (`root/usr/lib/ark/modules/ezsetup.sh:L82-L98`) — Nota: **B**
- **O que faz e papel arquitetural:** Mapeia cada categoria de limpeza de Flash (`updater`, `package_manager`, `ipv6`, `translations`, `upnp`, `speedify_residue`) para a lista de pacotes OpenWrt associados.
- **Contrato / forma correta de chamar:** `cleanup_packages <key>`. Requer `common.sh` (`is_fw4`). Sem lock. Imprime lista separada por espaços em stdout e retorna `0`; retorna `1` para chave inválida.
- **Chamadores reais e ordem:** `ezsetup.sh:L143`, `L198`, `L201` e `tests/test_firewall_engine.py:L96`. Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo, sem risco de injeção. **Defeito arquitetural (`L5A-P0-211`):** os pacotes listados em `updater` (`luci-app-attendedsysupgrade attendedsysupgrade-common owut`), `translations` (`luci-i18n-*-pt-br`) e `upnp` (`luci-app-upnp miniupnpd-nftables`) estão todos declarados em `DEPENDS` do `Makefile:L29,L46` de `luci-app-ark-router` e `luci-app-ark-router-full`. Além disso, no ramo `else` (`fw3`, `L92`), omite `miniupnpd-iptables`.
- **Confronto com upstream:** Em `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile` (`L42-L54`), existem dois pacotes concretos (`miniupnpd-iptables` e `miniupnpd-nftables`, ambos com `PROVIDES:=miniupnpd`). Remover apenas `miniupnpd` no `fw3` não remove `miniupnpd-iptables` explicitamente.
- **Sugestão:** Incluir `miniupnpd-iptables` no ramo `fw3` e, no empacotamento (`Makefile`), desacoplar pacotes opcionais de limpeza do `DEPENDS` rígido de `luci-app-ark-router` (ou marcar como não removíveis quando pertencentes ao pacote principal).
  - **Antes (`L88-L94`):**
    ```sh
    upnp)
        if is_fw4; then
            printf 'luci-app-upnp miniupnpd-nftables miniupnpd'
        else
            printf 'luci-app-upnp miniupnpd'
        fi
        ;;
    ```
  - **Depois:**
    ```sh
    upnp)
        if is_fw4; then
            printf 'luci-app-upnp miniupnpd-nftables miniupnpd-iptables miniupnpd'
        else
            printf 'luci-app-upnp miniupnpd-iptables miniupnpd'
        fi
        ;;
    ```
  - **Impacto:** Garante remoção completa da variante `miniupnpd-iptables` em OpenWrt 22.03–24.10.

---

### 5. `cleanup_label()` (`root/usr/lib/ark/modules/ezsetup.sh:L100-L110`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o rótulo legível para cada categoria da ferramenta de limpeza de Flash.
- **Contrato / forma correta de chamar:** `cleanup_label <key>`. Sem globais, sem `source`, sem lock. Imprime texto em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L168` (`cleanup_status_json`). Chamador correto.
- **Auditoria de engenharia:** POSIX puro, zero forks, seguro (a saída é passada por `json_escape` no chamador). Observação **`L5A-P2-202`**: textos hardcoded em PT-BR no backend ignoram `ark_language()` (`en`/`es`).
- **Confronto com upstream:** Não invoca utilitários upstream; segue convenção interna do painel.
- **Sugestão:** Retornar chave/texto ou traduzir no frontend via tabela `i18n` mantendo PT-BR como fallback.
  - **Antes (`L102`):** `updater) printf 'Atualizador de firmware via LuCI' ;;`
  - **Depois:** Emitir `label_key` ou delegar tradução ao `src/modules/ezsetup.js` usando `key`.
  - **Impacto:** Consistência de i18n em PT-BR/EN/ES sem custo de CPU no roteador.

---

### 6. `cleanup_desc()` (`root/usr/lib/ark/modules/ezsetup.sh:L112-L122`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna a descrição explicativa de cada categoria de limpeza exibida no modal de otimização de Flash.
- **Contrato / forma correta de chamar:** `cleanup_desc <key>`. Sem globais, sem `source`, sem lock. Imprime texto em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L168` (`cleanup_status_json`). Chamador correto.
- **Auditoria de engenharia:** POSIX puro, zero forks, sem risco de injeção (escapado pelo chamador). Mesma observação **`L5A-P2-202`** de texto hardcoded em PT-BR no backend; adicionalmente, a descrição de `speedify_residue` (`L119`) promete remover apenas restos de falha de instalação, o que não corresponde ao comportamento real destrutivo de `cleanup_speedify_residue()` (`L5A-P0-201`).
- **Confronto com upstream:** N/A (metadado interno).
- **Sugestão:** Delegar tradução para i18n no frontend e só descrever/ofertar `speedify_residue` quando houver marcador real de instalação incompleta do Speedify.
  - **Antes (`L119`):** `speedify_residue) printf 'Remove restos conhecidos de Speedify/Nginx/OpenSSL quando uma instalação falha.' ;;`
  - **Depois:** Alinhar descrição após restringir `cleanup_speedify_residue()` estritamente a arquivos exclusivos do Speedify (sem `libcrypto`/`libssl`/`libstdc++` compartilhados).
  - **Impacto:** Elimina descrição enganosa e melhora i18n.

---

### 7. `cleanup_recommended()` (`root/usr/lib/ark/modules/ezsetup.sh:L124-L126`) — Nota: **C**
- **O que faz e papel arquitetural:** Indica se uma categoria de limpeza deve ser pré-marcada como recomendada na UI.
- **Contrato / forma correta de chamar:** `cleanup_recommended <key>`. Sem globais, sem `source`, sem lock. Retorna `0` (recomendado) ou `1`.
- **Chamadores reais e ordem:** `ezsetup.sh:L164` (`cleanup_status_json`). Chamador correto.
- **Auditoria de engenharia:** POSIX puro. **Defeito de segurança/integridade (`L5A-P0-201`):** recomenda `speedify_residue` (`L125`) por padrão, o que combinado com `cleanup_installed_count()` (`L145`) pré-seleciona a exclusão de `libcrypto.so.3`/`libssl.so.3`/`libstdc++.so.6` em `/overlay/upper` para qualquer roteador que tenha instalado `curl`, `zerotier` ou `openssl`! Também lista `package_manager` como recomendado (embora `cleanup_status_json:L166` sobrescreva para falso por `cleanup_removable=1`) e recomenda remover `ipv6` (desabilitando conectividade IPv6 de provedores dual-stack/CGNAT por padrão).
- **Confronto com upstream:** No OpenWrt (`https://openwrt.org/docs/guide-user/additional-software/managing_packages`), bibliotecas compartilhadas como `libopenssl3` e `libstdcpp6` são dependências centrais de múltiplos pacotes e não devem ser pré-selecionadas para remoção manual.
- **Sugestão:** Retirar `speedify_residue`, `package_manager` e `ipv6` da recomendação automática.
  - **Antes (`L125`):**
    ```sh
    case "$1" in updater|package_manager|ipv6|translations|speedify_residue) return 0 ;; *) return 1 ;; esac
    ```
  - **Depois:**
    ```sh
    case "$1" in updater|translations) return 0 ;; *) return 1 ;; esac
    ```
  - **Impacto:** Evita pré-seleção destrutiva de bibliotecas compartilhadas e perda acidental de IPv6.

---

### 8. `cleanup_removable()` (`root/usr/lib/ark/modules/ezsetup.sh:L128-L138`) — Nota: **B**
- **O que faz e papel arquitetural:** Indica se uma categoria de limpeza pode ser removida com segurança sem arrastar a coleção base do LuCI.
- **Contrato / forma correta de chamar:** `cleanup_removable <key>`. Requer `common.sh` (`installed`). Sem lock. Retorna `0` (removível) ou `1` (protegido).
- **Chamadores reais e ordem:** `ezsetup.sh:L165`, `L199`. Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo. **Defeito funcional (`L5A-P0-211`):** protege apenas `package_manager` e parcialmente `ipv6`, retornando `0` (removível) para `updater`, `translations` e `upnp`, apesar de todos esses pacotes serem `DEPENDS` diretos de `luci-app-ark-router` no `Makefile:L29,L46` — tornando a remoção efetivamente bloqueada no `opkg` e no-op no `apk`.
- **Confronto com upstream:** Conforme `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/app_del.c` (`L105-L180`) e `https://raw.githubusercontent.com/openwrt/opkg-lede/master/libopkg/opkg_remove.c` (`L43-L48`, `L155`), qualquer pacote referenciado como dependência instalada por `luci-app-ark-router` não será removido por `apk del` (sem `-r`) nem por `opkg remove` (sem `--force-depends`).
- **Sugestão:** Checar dinamicamente dependências reversas reais antes de declarar `removable=0` (ex.: `apk info -r` / `opkg whatdepends`).
  - **Antes (`L136`):**
    ```sh
    *) return 0 ;;
    ```
  - **Depois:**
    ```sh
    *)
        local _p
        for _p in $(cleanup_packages "$1"); do
            installed "$_p" || continue
            if command -v apk >/dev/null 2>&1; then
                apk info -r "$_p" 2>/dev/null | grep -vq "^$_p" && return 1
            elif command -v opkg >/dev/null 2>&1; then
                opkg whatdepends "$_p" 2>/dev/null | grep -q '^[[:space:]]' && return 1
            fi
        done
        return 0
        ;;
    ```
  - **Impacto:** Impede promessa falsa de remoção e erro/no-op no gerenciador de pacotes.

---

### 9. `cleanup_installed_count()` (`root/usr/lib/ark/modules/ezsetup.sh:L140-L150`) — Nota: **D**
- **O que faz e papel arquitetural:** Conta quantos pacotes ou artefatos residuais de uma categoria de limpeza estão presentes no roteador para exibição no painel de otimização de Flash.
- **Contrato / forma correta de chamar:** `cleanup_installed_count <key>`. Requer `common.sh` (`installed`) e `cleanup_packages()`. Sem lock. Imprime inteiro em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L160` (`cleanup_status_json`). Chamador correto.
- **Auditoria de engenharia:** POSIX válido (`local`). **Defeito crítico (`L5A-P0-201`):** no bloco `speedify_residue` (`L144-L148`), contabiliza `/overlay/upper/usr/lib/libcrypto.so.3`, `libssl.so.3`, `libstdc++.so.6.0.33`, `libpcre2-8.so.0.15.0`, `/overlay/upper/etc/nginx` e `/overlay/upper/usr/lib/nginx` **sem verificar se pertencem a pacotes legitimamente instalados** (como `libopenssl3`, `libstdcpp6`, `libpcre2`, `nginx`, `zerotier`, `curl`) e sem verificar se há instalação falha de Speedify! Qualquer roteador com esses pacotes no overlay passa a exibir `speedify_residue` como `recommended: true` e `removable: true`. Também ignora `${ARK_ROOT}` e assume versões fixas de `.so` (`6.0.33`, `0.15.0`).
- **Confronto com upstream:** `libopenssl3` (`libcrypto.so.3`/`libssl.so.3`) e `libstdcpp6` (`libstdc++.so.6`) são pacotes compartilhados de infraestrutura no OpenWrt (`https://openwrt.org/docs/guide-user/additional-software/managing_packages`); sua presença em `/overlay/upper/usr/lib/` indica apenas instalação pós-ROM, nunca "resíduo de Speedify".
- **Sugestão:** Contabilizar exclusivamente marcadores/diretórios privados do Speedify (ex.: `/tmp/ark-speedify-*`, `/etc/sysctl.d/99-speedify-tcp-cca.conf`, `/usr/share/speedify` órfão quando `speedify` não estiver instalado).
  - **Antes (`L144-L148`):**
    ```sh
    if [ "$1" = speedify_residue ]; then
        for f in /overlay/upper/usr/lib/libcrypto.so.3 /overlay/upper/usr/lib/libssl.so.3 /overlay/upper/usr/lib/libstdc++.so.6.0.33 /overlay/upper/usr/lib/libpcre2-8.so.0.15.0 /overlay/upper/etc/nginx /overlay/upper/usr/lib/nginx; do
            [ -e "$f" ] && count=$((count+1))
        done
    fi
    ```
  - **Depois:**
    ```sh
    if [ "$1" = speedify_residue ] && ! installed speedify; then
        for f in "${ARK_ROOT}/etc/sysctl.d/99-speedify-tcp-cca.conf" "${ARK_ROOT}/tmp/ark-speedify-cache" "${ARK_ROOT}/usr/share/speedify"; do
            [ -e "$f" ] && count=$((count+1))
        done
    fi
    ```
  - **Impacto:** Elimina falso positivo catastrófico que induzia o usuário a apagar `libcrypto`/`libssl`/`libstdc++` em produção.

---

### 10. `cleanup_status_json()` (`root/usr/lib/ark/modules/ezsetup.sh:L152-L171`) — Nota: **A**
- **O que faz e papel arquitetural:** Serializa em JSON o espaço livre/total em `/overlay`, o caminho do último backup de limpeza e a lista de categorias elegíveis com contagens e flags `recommended`/`removable`.
- **Contrato / forma correta de chamar:** `cleanup_status_json` (sem argumentos). Requer `common.sh` (`json_escape`, `bool`) e helpers `cleanup_*`. Read-only (sem lock). Imprime JSON em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L2721` (`cleanup-status`, chamado por `src/modules/ezsetup.js:L822`). Chamador correto.
- **Auditoria de engenharia:** POSIX limpo (`local` completo), usa `json_escape` para `backup`, `label` e `description`, e garante fallback `0` para `overlay_avail`/`overlay_total` (embora se `df` devolver algo não numérico em ambiente exótico, `%s` produziria JSON inválido). Faz 2 forks de `df -k /overlay | awk` (`L154-L155`) em vez de 1 única leitura ou uso de `ark_overlay_avail_kb()` (**`L5A-P2-203`**). Propaga os falsos positivos de `cleanup_installed_count` e `cleanup_recommended` (`L5A-P0-201`).
- **Confronto com upstream:** `df -k /overlay` em BusyBox retorna colunas `Filesystem 1K-blocks Used Available Use% Mounted on` (colunas `$2` = total, `$4` = disponível), correto quando o nome do filesystem não quebra linha (mas em filesystems longos `df -kP` é o padrão POSIX para evitar quebra de linha!).
- **Sugestão:** Unificar `overlay_avail` e `overlay_total` em uma única invocação de `df -kP /overlay` com validação numérica.
  - **Antes (`L154-L155`):**
    ```sh
    overlay_avail="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"; [ -n "$overlay_avail" ] || overlay_avail=0
    overlay_total="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')"; [ -n "$overlay_total" ] || overlay_total=0
    ```
  - **Depois:**
    ```sh
    set -- $(df -kP /overlay 2>/dev/null | awk 'NR==2{print $2, $4}')
    overlay_total="${1:-0}"; overlay_avail="${2:-0}"
    case "$overlay_total" in ''|*[!0-9]*) overlay_total=0 ;; esac
    case "$overlay_avail" in ''|*[!0-9]*) overlay_avail=0 ;; esac
    ```
  - **Impacto:** Metade dos forks e imunidade a quebra de linha em `df` ou valores não numéricos no JSON.

---

### 11. `cleanup_speedify_residue()` (`root/usr/lib/ark/modules/ezsetup.sh:L173-L190`) — Nota: **D**
- **O que faz e papel arquitetural:** Tenta apagar arquivos residuais de uma instalação abortada de Speedify/Nginx diretamente na camada superior do OverlayFS (`/overlay/upper/`).
- **Contrato / forma correta de chamar:** `cleanup_speedify_residue` (sem argumentos). Exige execução como `root` e lock de mutação (`ark_mutation.lock`, obtido em `equipe-dashboard-control:L272`). Sem saída; retorna status do último `rm` (`0` via `|| true`).
- **Chamadores reais e ordem:** `ezsetup.sh:L200` (`cleanup_apply_keys`). Chamador correto.
- **Auditoria de engenharia:** **Defeito crítico múltiplo (`L5A-P0-201`):**
  1. **Violação direta de OverlayFS montado (`L175-L189`):** apaga arquivos diretamente em `/overlay/upper/...` enquanto o overlay está montado em `/`, deixando dentries/inodes incoerentes em cache do VFS até reboot.
  2. **Destruição de bibliotecas compartilhadas sem checar dependentes (`L176-L183`):** apaga `libcrypto.so.3`, `libssl.so.3`, `libstdc++.so.6*`, `libpcre2-8.so*`, `libcap.so*`, `libbz2.so*`, `libkeyutils.so*`, `nginx` — quebrando imediatamente `curl`, `openssl`, `zerotier`, `uhttpd` (se linkado a OpenSSL), `openvpn` e qualquer outro pacote no overlay que dependa delas!
  3. **Corrupção do banco de pacotes (`L187-L189`):** apaga arquivos em `/overlay/upper/lib/apk/packages/` fora do `apk`, dessincronizando `/lib/apk/db/installed` sem remover as entradas do banco do `apk`.
  4. **Glob não escapado no `for` (`L187-L188`):** `for p in nginx-* luci-nginx.* ...` sofre pathname expansion contra o **CWD atual** (não contra `/overlay/upper/lib/apk/packages/`), e `$p` sem aspas na L188 sofre segunda expansão.
- **Confronto com upstream:** Documentação oficial do kernel Linux (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/filesystems/overlayfs.rst?h=v6.12`, linhas `613-619`): *"Changes to the underlying filesystems while part of a mounted overlay filesystem are not allowed. If the underlying filesystem is changed, the behavior of the overlay is undefined, though it will not result in a crash or deadlock."*
- **Sugestão:** Nunca tocar `/overlay/upper/` diretamente. Usar o gerenciador de pacotes (`apk del` / `opkg remove`) para pacotes específicos do Speedify e remover apenas arquivos temporários/configurações exclusivas do Speedify pelo caminho montado normal (`/etc/...`, `/tmp/...`).
  - **Antes (`L173-L190`):**
    ```sh
    cleanup_speedify_residue() {
        local f p
        for f in /overlay/upper/usr/lib/libcrypto.so.3 ...; do
            rm -rf "$f"
        done
        for p in nginx-* ...; do
            rm -f /overlay/upper/lib/apk/packages/$p 2>/dev/null || true
        done
    }
    ```
  - **Depois:**
    ```sh
    cleanup_speedify_residue() {
        installed speedify && return 0
        if command -v apk >/dev/null 2>&1; then
            apk del luci-app-speedify speedify 2>/dev/null || true
        elif command -v opkg >/dev/null 2>&1; then
            opkg remove luci-app-speedify speedify 2>/dev/null || true
        fi
        rm -f "${ARK_ROOT}/etc/sysctl.d/99-speedify-tcp-cca.conf" 2>/dev/null || true
        rm -rf "${ARK_ROOT}/tmp/ark-speedify-cache" "${ARK_ROOT}/tmp/ark-speedify-download" 2>/dev/null || true
    }
    ```
  - **Impacto:** Elimina comportamento indefinido de OverlayFS e previne quebra irreversível de TLS (`libssl`/`libcrypto`) e C++ (`libstdc++`) no roteador.

---

### 12. `cleanup_apply_keys()` (`root/usr/lib/ark/modules/ezsetup.sh:L192-L216`) — Nota: **C**
- **O que faz e papel arquitetural:** Cria backup completo de configuração, remove os pacotes ou resíduos das categorias selecionadas pelo usuário, limpa caches do LuCI e agenda reinício assíncrono de `rpcd` e `uhttpd`.
- **Contrato / forma correta de chamar:** `cleanup_apply_keys <key1> [key2 ...]`. Requer `common.sh` (`cleanup_backup`, `installed`) e `ark_mutation.lock` (obtido pelo dispatcher). Imprime `Backup: <arquivo>` + `ok` em stdout; retorna `0` (sucesso), `2` (chave ausente/inválida), `3` (falha de backup).
- **Chamadores reais e ordem:** `ezsetup.sh:L2725` (`cleanup-apply`, chamado por `src/modules/ezsetup.js:L845` passando `['cleanup-apply'].concat(selected)`). Chamador correto.
- **Auditoria de engenharia:**
  - **Falha estrutural de remoção (`L5A-P0-211`):** em `L203` (`apk del "$pkg" || true`) e `L205` (`opkg remove "$pkg" || true`), todos os erros de remoção são descartados com `|| true` e a função sempre imprime `ok` — mascarando que `updater`, `translations` e `upnp` falham no `opkg` e são no-op no `apk` por estarem em `DEPENDS` de `luci-app-ark-router` (`Makefile:L29,L46`).
  - **Exposição de segredos no backup (`L5A-P1-212`):** `cleanup_backup()` (`common.sh:L2674-L2687`) executa `sysupgrade -b` em `/tmp/ark-router-before-cleanup-*.tar.gz` sem `umask 077`/`chmod 600`, deixando `/etc/shadow`, chaves Wi-Fi e senhas PPPoE legíveis por qualquer usuário local em `/tmp`.
  - **Subshell em background (`L209-L213`):** não fecha stdin (`</dev/null`), e reinicia `rpcd` + `uhttpd` após apenas `sleep 2` mesmo quando nenhum pacote LuCI foi removido; falta `|| true` no `uhttpd restart`. Além disso, `L203`/`L205` removem um pacote por vez em loop (para `upnp`, remover `miniupnpd` antes de `luci-app-upnp` falharia por dependência; aqui `luci-app-upnp` vem primeiro, mas passar todos os pacotes numa única transação `apk del` / `opkg remove` é mais limpo).
- **Confronto com upstream:** Em `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade` (`L248-L324`), `sysupgrade -b` não impõe `umask 077` no tarball gerado; a responsabilidade de proteger o arquivo em `/tmp` é do chamador. `apk del` / `opkg remove` conforme `app_del.c` e `opkg_remove.c`.
- **Sugestão:** Proteger permissões do backup (`chmod 600`), verificar remoção real (sem engolir falha com `|| true`), redirecionar `</dev/null` no subshell e só reiniciar `rpcd`/`uhttpd` quando houver remoção efetiva.
  - **Antes (`L195-L214`):**
    ```sh
    backup="$(cleanup_backup)" || { echo 'Falha ao criar backup antes da limpeza' >&2; return 3; }
    ...
    for pkg in $pkgs; do installed "$pkg" && apk del "$pkg" || true; done
    ...
    (
        sleep 2
        [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
        [ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd enable >/dev/null 2>&1 && /etc/init.d/uhttpd restart
    ) >/dev/null 2>&1 &
    ```
  - **Depois:**
    ```sh
    backup="$( ( umask 077 && cleanup_backup ) )" || { echo 'Falha ao criar backup antes da limpeza' >&2; return 3; }
    chmod 600 "$backup" 2>/dev/null || true
    ...
    local failed=0
    for pkg in $pkgs; do
        installed "$pkg" || continue
        if command -v apk >/dev/null 2>&1; then
            apk del "$pkg" || failed=1
            apk info -e "$pkg" >/dev/null 2>&1 && failed=1
        elif command -v opkg >/dev/null 2>&1; then
            opkg remove "$pkg" || failed=1
        fi
    done
    ...
    (
        sleep 2
        [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart || true
        [ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart || true
    ) </dev/null >/dev/null 2>&1 &
    [ "$failed" -eq 0 ] || return 1
    ```
  - **Impacto:** Protege `/etc/shadow` e senhas em `/tmp` e elimina falso positivo de sucesso na limpeza.

---

### 13. `feature_active()` (`root/usr/lib/ark/modules/ezsetup.sh:L218-L255`) — Nota: **C**
- **O que faz e papel arquitetural:** Avalia se uma funcionalidade do roteador está atualmente ativa em runtime/UCI, respeitando overrides `user_disabled=1` e `user_removed=1`.
- **Contrato / forma correta de chamar:** `feature_active <key>`. Requer `common.sh` (`installed`, `running`). Lê `ARK_ROOT`. Sem lock. Sem saída; retorna `0` (ativo) ou `1` (inativo/desconhecido).
- **Chamadores reais e ordem:**
  - Internos em `ezsetup.sh`: `L61`, `L1168`, `L1395`, `L1396`, `L1823`, `L2451`, `L2452`.
  - Externos em `root/usr/lib/ark/modules/devices.sh`: `L1738` (`feature_active speedtest`), `L2008` (`feature_active sqm`), `L2075` (`feature_active sqm`). Todos com assinatura correta (`$1` = chave).
- **Auditoria de engenharia:**
  - **Bug crítico (`L5A-P0-212`, `L244`):** `speedtest)` testa `command -v speedtest-go || [ -x /tmp/ark-speedtest/speedtest-go ] || command -v wget || command -v curl`. Como `wget` existe em todo OpenWrt, retorna `0` sempre, bloqueando `feature-install speedtest` (`L2451`) e `feature_missing_installable speedtest` (`L61`)! (Nota: `devices.sh:L1738` usa `feature_active speedtest` para permitir speedtest via Fast.com/Cloudflare usando `wget`/`curl`, criando conflito semântico entre "medidor HTTP disponível" e "pacote `speedtest-go` instalado".)
  - **Falsos positivos de daemon ativo (`L5A-P1-206`):**
    - `nlbwmon` (`L225`): `|| [ -f "${ARK_ROOT}/etc/config/nlbwmon" ]` marca `nlbwmon` como ativo mesmo com o daemon parado/crashed, bastando existir o arquivo de config!
    - `upnp` (`L226`): `|| [ -f "${ARK_ROOT}/etc/config/upnpd" ]` marca `miniupnpd` ativo mesmo parado, desde que `upnpd.config.enabled=1`.
    - `history` (`L237`): `|| [ -f "${ARK_ROOT}/tmp/equipe-traffic-history.csv" ]` marca ativo mesmo com daemon parado se sobrar CSV antigo.
  - **Segurança / `ARK_ROOT`:** `L219` não usa `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` no `uci` (ao contrário de `L460`), enquanto `L225-L237` misturam caminhos com e sem `${ARK_ROOT}`; `L234-L235` usam `ls /sys/class/...` (fork desnecessário, mas seguro sob glob).
- **Confronto com upstream:** No OpenWrt (`https://openwrt.org/docs/guide-user/base-system/uci`), a presença de `/etc/config/<svc>` indica apenas configuração/instalação do pacote, nunca execução do processo gerenciado pelo `procd`.
- **Sugestão:** Separar "speedtest binário instalado" de "speedtest HTTP fallback disponível", e remover os fallbacks de existência de arquivo estático em `nlbwmon`, `upnp` e `history` (restringindo fallbacks de arquivo apenas quando `ARK_ROOT` de teste está ativo).
  - **Antes (`L225-L226`, `L237`, `L244`):**
    ```sh
    nlbwmon) pidof nlbwmon >/dev/null 2>&1 || running nlbwmon || [ -f "${ARK_ROOT}/etc/config/nlbwmon" ] ;;
    upnp) [ "$(uci -q get upnpd.config.enabled || echo 0)" = "1" ] && { pidof miniupnpd >/dev/null 2>&1 || running miniupnpd || [ -f "${ARK_ROOT}/etc/config/upnpd" ]; } ;;
    history) pgrep -f equipe-traffic-history >/dev/null 2>&1 || running equipe-traffic-history || [ -f "${ARK_ROOT}/tmp/equipe-traffic-history.csv" ] ;;
    speedtest) command -v speedtest-go >/dev/null 2>&1 || [ -x /tmp/ark-speedtest/speedtest-go ] || command -v wget >/dev/null 2>&1 || command -v curl >/dev/null 2>&1 ;;
    ```
  - **Depois:**
    ```sh
    nlbwmon) pidof nlbwmon >/dev/null 2>&1 || running nlbwmon || { [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/etc/config/nlbwmon" ]; } ;;
    upnp) [ "$(uci -q get upnpd.config.enabled || echo 0)" = "1" ] && { pidof miniupnpd >/dev/null 2>&1 || running miniupnpd || { [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/etc/config/upnpd" ]; }; } ;;
    history) pgrep -f equipe-traffic-history >/dev/null 2>&1 || running equipe-traffic-history || { [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/equipe-traffic-history.csv" ]; } ;;
    speedtest) command -v speedtest-go >/dev/null 2>&1 || [ -x /tmp/ark-speedtest/speedtest-go ] ;;
    # E em devices.sh:L1738 checar: feature_active speedtest || command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1
    ```
  - **Impacto:** Status real de daemons no painel e restauração do fluxo de instalação do `speedtest-go`.

---

### 14. `ark_feature_toggle_internal()` (`root/usr/lib/ark/modules/ezsetup.sh:L257-L402`) — Nota: **C**
- **O que faz e papel arquitetural:** Liga (`1`) ou desliga (`0`) qualquer recurso registrado em `feature_package()`, persistindo `user_disabled`/`enabled` em `equipe_dashboard.<key>` e orquestrando init scripts ou handlers de módulo correspondentes.
- **Contrato / forma correta de chamar:** `ark_feature_toggle_internal <key> <0|1>`. Requer `common.sh` e os módulos de domínio carregados (`network.sh`, `sqm.sh`, `wifi.sh`, `vpn.sh`, `speedify.sh`, `adblock.sh`, `system.sh`, `storage_wol.sh`). Deve executar sob `ark_mutation.lock`. Lê `ARK_ROOT`. Retorna `0` (sucesso), `2` (argumento inválido) ou código do handler SQM.
- **Chamadores reais e ordem:** `ezsetup.sh:L425`, `L465`, `L2399`, `L2489` (além de `common.sh:L709,L711` via CLI `feature-toggle`, e `src/modules/system.js:L3599,L3618`; testes em `tests/test_doctor_safety.py:L203-L233`). Todos os chamadores passam `<key> <0|1>` na ordem certa.
- **Auditoria de engenharia:**
  - **Guardrail `AL-ARK-021`:** corretamente grava `user_disabled=0` **antes** de subir o daemon (`L265-L271`, exceto `sqm` que sincroniza via `handle_sqm`).
  - **Violação de preservação de estado (`L5A-P1-202`):**
    1. `hardware_tune` (`L279-L282`): ao desligar, `root/etc/init.d/ark-hardware-tune` nem sequer define `stop()`, e `L280-L281` fazem `sysctl -q -w net.core.netdev_max_backlog=1000` e `rps_sock_flow_entries=0` **hardcoded**, sem salvar em `saved_*` os valores anteriores do kernel e ignorando dezenas de outros sysctls/qdiscs alterados por `ark-hardware-tune` (`tcp_fastopen`, `tcp_ecn`, `tcp_notsent_lowat`, `nf_conntrack_acct`, RPS/RFS).
    2. `wireguard` (`L356-L368`): ao desligar (`0`), faz `ifdown` e `disabled=1` em `wg0` **e** `wgclient` (sem checar se existem nem salvar `saved_*`), mas ao religar (`1`), só reativa `wg0` — quem usa apenas cliente WireGuard (`wgclient`) fica desconectado ao religar o toggle!
  - **Contaminação do host sob `ARK_ROOT` (`L5A-P0-215`):** `L336` (`rm -f "${ARK_ROOT}/etc/rc.d"/*mwan3* /etc/rc.d/*mwan3*`), `L347` (`rm -f "${ARK_ROOT}/etc/rc.d"/*nlbwmon* /etc/rc.d/*nlbwmon*`) e `L400` (`rm -f "${ARK_ROOT}/tmp/ark-features.cache" /tmp/ark-features.cache`) removem arquivos fora do sandbox no host real!
  - **Limpeza incompleta de regras `mwan3` (`L5A-P1-202`, `L337-L339`):** remove apenas `ip rule` `2000..2255`, omitindo as faixas `1001..1250` e `3001..3250` e regras IPv6 (`ip -6 rule`).
  - **Silenciamento total de falhas (`L5A-P1-202`):** todos os ramos exceto `sqm` terminam com `|| true`, e a função retorna `0` incondicionalmente na `L401` mesmo se o serviço falhou ao subir.
  - **Higiene (`L5A-P2-201`):** 7 variáveis locais não utilizadas na `L258` (`s`, `dev`, `active_sections`, `network_section`, `sqm_section`, `wan_device`, `wan_count`), e falta ramo explícito para `speedtest`.
- **Confronto com upstream:** Em `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` (`L530-L532`, `L552`), `mwan3` cria regras em `1000+id` (`iif`), `2000+id` (`fwmark lookup`), `2253`/`2254` (`blackhole`/`unreachable`) e `3000+id` (`fwmark unreachable`), e sua própria função de limpeza itera `$1 > 1000 && $1 < 4000` (IPv4 e IPv6).
- **Sugestão:** Salvar/restaurar `saved_*` para `hardware_tune` e `wireguard`, expandir limpeza `mwan3` para `1001..3255` (v4/v6), isolar `rm -f` sob `${ARK_ROOT:-}` e propagar erro de ativação.
  - **Antes (`L279-L282`, `L336-L339`, `L356-L368`):**
    ```sh
    sysctl -q -w net.core.netdev_max_backlog=1000 2>/dev/null || true
    sysctl -q -w net.core.rps_sock_flow_entries=0 2>/dev/null || true
    ...
    rm -f "${ARK_ROOT}/etc/rc.d"/*mwan3* /etc/rc.d/*mwan3* 2>/dev/null || true
    ip rule show 2>/dev/null | awk -F: '$1+0 >= 2000 && $1+0 <= 2255 {print $1}' | while read -r pref; do
        [ -n "$pref" ] && ip rule del pref "$pref" 2>/dev/null || true
    done
    ...
    wireguard)
        if [ "$desired" = "1" ]; then
            uci -q set network.wg0.disabled=0
            uci commit network 2>/dev/null || true
            ifup wg0 >/dev/null 2>&1 || true
        else
            ifdown wg0 >/dev/null 2>&1 || true
            ifdown wgclient >/dev/null 2>&1 || true
            uci -q set network.wg0.disabled=1
            uci -q set network.wgclient.disabled=1
            uci commit network 2>/dev/null || true
        fi
        ;;
    ```
  - **Depois:**
    ```sh
    # hardware_tune: restaurar valores capturados em equipe_dashboard.hardware_tune.saved_*
    local _orig_bl _orig_rfs
    _orig_bl="$(uci -q get equipe_dashboard.hardware_tune.saved_netdev_max_backlog 2>/dev/null || true)"
    _orig_rfs="$(uci -q get equipe_dashboard.hardware_tune.saved_rps_sock_flow_entries 2>/dev/null || true)"
    [ -n "$_orig_bl" ] && sysctl -q -w "net.core.netdev_max_backlog=$_orig_bl" 2>/dev/null || true
    [ -n "$_orig_rfs" ] && sysctl -q -w "net.core.rps_sock_flow_entries=$_orig_rfs" 2>/dev/null || true
    ...
    # mwan3: respeitar ARK_ROOT e limpar faixas 1001..3255 em IPv4 e IPv6
    rm -f "${ARK_ROOT:-}/etc/rc.d"/*mwan3* 2>/dev/null || true
    for _ipcmd in "ip -4" "ip -6"; do
        $_ipcmd rule show 2>/dev/null | awk -F: '$1+0 > 1000 && $1+0 < 4000 {print $1}' | while read -r pref; do
            [ -n "$pref" ] && $_ipcmd rule del pref "$pref" 2>/dev/null || true
        done
    done
    ...
    # wireguard: capturar/restaurar saved_wg0_disabled e saved_wgclient_disabled apenas em secoes existentes
    wireguard)
        local _wg _sav
        for _wg in wg0 wgclient; do
            uci -q get "network.$_wg" >/dev/null 2>&1 || continue
            if [ "$desired" = "1" ]; then
                _sav="$(uci -q get "equipe_dashboard.wireguard.saved_${_wg}_disabled" 2>/dev/null || echo 0)"
                uci -q set "network.${_wg}.disabled=${_sav}"
                [ "$_sav" = "0" ] && ifup "$_wg" >/dev/null 2>&1 || true
            else
                uci -q set "equipe_dashboard.wireguard.saved_${_wg}_disabled=$(uci -q get "network.${_wg}.disabled" 2>/dev/null || echo 0)"
                ifdown "$_wg" >/dev/null 2>&1 || true
                uci -q set "network.${_wg}.disabled=1"
            fi
        done
        uci commit equipe_dashboard 2>/dev/null || true
        uci commit network 2>/dev/null || true
        ;;
    ```
  - **Impacto:** Preservação real de estado (`saved_*`), limpeza completa de policy routing `mwan3`, fim do vazamento de `ARK_ROOT` e suporte correto a `wgclient`.

---

### 15. `ark_feature_remove_internal()` (`root/usr/lib/ark/modules/ezsetup.sh:L404-L455`) — Nota: **C**
- **O que faz e papel arquitetural:** Desativa um recurso opcional, remove seus pacotes via `apk`/`opkg` e grava `user_removed=1` + `user_disabled=1` + `enabled=0` em `equipe_dashboard.<key>` para impedir reativação pós-upgrade.
- **Contrato / forma correta de chamar:** `ark_feature_remove_internal <key>`. Requer `common.sh` e `ark_feature_toggle_internal()`. Deve rodar sob `ark_mutation.lock`. Lê `ARK_ROOT` (pula remoção de pacotes quando `ARK_ROOT` está definido). Retorna `0` (sucesso), `1` (chave não removível ou falha de remoção/UCI) ou `3` (sem gerenciador de pacotes).
- **Chamadores reais e ordem:** `ezsetup.sh:L2402` (`feature-remove`, chamado por `src/modules/system.js:L3647`) e `tests/test_feature_remove_failures.py:L27`. Chamadores corretos.
- **Auditoria de engenharia:**
  - **Defeito crítico (`L5A-P0-211`):**
    1. Em **OpenWrt 25.x (`apk`, `L429-L434`)**: `apk del "$pkg"` sem `-r` retorna `0` mesmo quando o pacote **não foi removido** por ser dependência de `luci-app-ark-router` (`Makefile:L29,L46`: `luci-app-sqm`, `luci-app-mwan3`, `luci-app-nlbwmon`, `luci-app-upnp`, `miniupnpd-nftables`, `irqbalance`, `zerotier`). O código não revalida `apk info -e "$pkg"` após `apk del`, grava `user_removed=1` e reporta sucesso falso enquanto os pacotes permanecem na Flash!
    2. Em **OpenWrt 19.07–24.10 (`opkg`, `L435-L440`)**: `opkg remove "$pkg"` falha com erro de dependência reversa para todos esses mesmos pacotes, abortando com `return 1` (e se o 1º pacote da lista for removido antes de o 2º falhar, o sistema fica em estado parcialmente desinstalado sem `user_removed=1`).
  - **Pacotes divergentes da instalação:** `upnp` (`L410`) omite `miniupnpd-iptables`; `zram` (`L417`) tenta remover `zram-swap` enquanto `feature_package` (`L38`) instala `kmod-zram`; `wireguard` (`L412`) deixa `kmod-wireguard` e `qrencode` órfãos.
  - **Vazamento de `ARK_ROOT` (`L5A-P0-215`):** `L453` executa `rm -f "${ARK_ROOT}/tmp/ark-features.cache" /tmp/ark-features.cache` (apagando cache fora do sandbox).
- **Confronto com upstream:** `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/app_del.c` (`L140-L185`) confirma que `apk del` retorna `0` e imprime aviso *not removed due to* quando outro pacote de `world` depende do alvo; `https://raw.githubusercontent.com/openwrt/opkg-lede/master/libopkg/opkg_remove.c` (`L152-L156`) confirma recusa com erro. `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile` (`L42-L54`) confirma o nome `miniupnpd-iptables`.
- **Sugestão:** Verificar pós-condição `! apk info -e "$pkg"` após `apk del`, incluir `miniupnpd-iptables`, alinhar `zram` e isolar `rm -f` em `${ARK_ROOT:-}` (além de tornar opcionais no `Makefile` os recursos que o usuário pode desinstalar).
  - **Antes (`L410`, `L431-L433`, `L453`):**
    ```sh
    upnp) pkgs="luci-app-upnp miniupnpd-nftables miniupnpd" ;;
    ...
    if apk info -e "$pkg" >/dev/null 2>&1; then
        apk del "$pkg" >/dev/null 2>&1 || return 1
    fi
    ...
    rm -f "${ARK_ROOT}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    upnp) pkgs="luci-app-upnp miniupnpd-nftables miniupnpd-iptables miniupnpd" ;;
    ...
    if apk info -e "$pkg" >/dev/null 2>&1; then
        apk del "$pkg" >/dev/null 2>&1 || return 1
        if apk info -e "$pkg" >/dev/null 2>&1; then
            echo "Pacote $pkg protegido por dependencia reversa no gerenciador apk" >&2
            return 1
        fi
    fi
    ...
    rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
    ```
  - **Impacto:** Elimina falso positivo de desinstalação no `apk` (OpenWrt 25.x), garante remoção de `miniupnpd-iptables` e preserva isolamento de sandbox.

---

### 16. `ark_enforce_saved_feature_policies()` (`root/usr/lib/ark/modules/ezsetup.sh:L457-L468`) — Nota: **B**
- **O que faz e papel arquitetural:** Reaplica no boot/pós-upgrade a política de recursos explicitamente desativados (`user_disabled=1`) ou removidos (`user_removed=1`), desativando serviços que tenham sofrido drift.
- **Contrato / forma correta de chamar:** `ark_enforce_saved_feature_policies` (sem argumentos). Requer `common.sh` (`ark_feature_policy_drifted`) e `ark_feature_toggle_internal()`. Lê `ARK_ROOT`, `ARK_MUTATION_LOCK_HELD`. Deve rodar sob `ark_mutation.lock` (quando invocada via `equipe-dashboard-control feature-enforce-policies`). Sem saída; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L2434` (`feature-enforce-policies`, invocado por `root/etc/uci-defaults/99-ark-router-theme:L73`). Chamador correto.
- **Auditoria de engenharia:** Respeita `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` nas consultas UCI (`L460-L461`) e usa `ark_feature_policy_drifted` para evitar trabalho ocioso. **Fragilidades (`L5A-P2-204`):** (1) lista hardcoded de 20 chaves (`L459`) duplica `feature_package()` e omite `speedtest`; (2) não verifica `[ ! -d "${ARK_ROOT}/tmp/ark_mutation.lock" ] || [ "${ARK_MUTATION_LOCK_HELD:-0}" = "1" ]` caso seja chamada diretamente fora do dispatcher (guardrail **`AL-ARK-021`** aplicado em `ark_post_upgrade_hygiene`, `common.sh:L705`, mas ausente aqui); (3) na chamada `ark_feature_toggle_internal "$key" 0` (`L465`), o destino não usa `-c "$ARK_ROOT/etc/config"` no `uci`.
- **Confronto com upstream:** Scripts em `/etc/uci-defaults/*` rodam no boot via `/etc/init.d/boot` (`https://openwrt.org/docs/guide-user/base-system/uci`), podendo concorrer com hotplugs de interface; o guardrail `AL-ARK-021` exige checar `ark_mutation.lock` antes de reverter drift.
- **Sugestão:** Proteger contra corrida com `ark_mutation.lock` e centralizar a lista de chaves de recursos.
  - **Antes (`L457-L468`):**
    ```sh
    ark_enforce_saved_feature_policies() {
        local key
        for key in hardware_tune ... htop; do
    ```
  - **Depois:**
    ```sh
    ark_enforce_saved_feature_policies() {
        local key
        if [ -d "${ARK_ROOT}/tmp/ark_mutation.lock" ] && [ "${ARK_MUTATION_LOCK_HELD:-0}" != "1" ]; then
            return 0
        fi
        for key in hardware_tune firewall_guard history autowan clock_preserver safe_shutdown sqm mwan3 nlbwmon upnp adblock wireguard zerotier speedify usteer irqbalance zram ksmbd wol htop speedtest; do
    ```
  - **Impacto:** Elimina corrida `AL-ARK-021` em invocações diretas e alinha a lista de recursos.

---

### 17. `version_gt()` (`root/usr/lib/ark/modules/ezsetup.sh:L470-L480`) — Nota: **A**
- **O que faz e papel arquitetural:** Compara duas strings semânticas de versão (`$1 > $2`) usando `normalize_version()` e até 4 segmentos numéricos em `awk`.
- **Contrato / forma correta de chamar:** `version_gt <ver_a> <ver_b>`. Requer `common.sh` (`normalize_version`). Sem globais, sem lock. Sem saída; retorna `0` se `ver_a > ver_b`, `1` caso contrário.
- **Chamadores reais e ordem:** `ezsetup.sh:L829` (`ark_update_json`) e `ezsetup.sh:L2256` (`self-update-start`). Ambos passam `<latest> <current>` corretamente.
- **Auditoria de engenharia:** POSIX limpo (BusyBox `awk` compatível; `normalize_version` remove prefixo `v` e sufixos não numéricos). Observação **`L5A-P2-206`**: `normalize_version()` (`common.sh:L801`) descarta sufixos pré-release (ex.: `2.2.32-rc1` vira `2.2.32`, igualando pré-release a release final), e o loop `i <= 4` trunca versões com mais de 4 segmentos. Sem risco de injeção porque `normalize_version` só deixa `[0-9.]` (exceto se `$1` contiver pontos em excesso, ainda assim `A[i] + 0` em `awk` é seguro).
- **Confronto com upstream:** `awk` em BusyBox segue IEEE Std 1003.1; `split()` + `+ 0` trata campos vazios como `0` de forma determinística.
- **Sugestão:** Iterar até o maior número de segmentos (`n = (na > nb ? na : nb)`).
  - **Antes (`L472-L473`):**
    ```awk
    split(a, A, "."); split(b, B, ".");
    for (i = 1; i <= 4; i++) {
    ```
  - **Depois:**
    ```awk
    na = split(a, A, "."); nb = split(b, B, ".");
    n = (na > nb) ? na : nb;
    for (i = 1; i <= n; i++) {
    ```
  - **Impacto:** Suporta versões arbitrárias `X.Y.Z.W.P` sem limite fixo de 4 componentes.

---

### 18. `ark_package_manager()` (`root/usr/lib/ark/modules/ezsetup.sh:L482-L487`) — Nota: **S**
- **O que faz e papel arquitetural:** Detecta o gerenciador de pacotes ativo no sistema (`apk`, `opkg` ou `none`), priorizando `apk` sobre `opkg` conforme o padrão dual-package OpenWrt 19.07–25.x.
- **Contrato / forma correta de chamar:** `ark_package_manager` (sem argumentos, sem `source`, sem lock). Imprime `apk`, `opkg` ou `none` em stdout sem `\n`; retorna `0`.
- **Chamadores reais e ordem:** Internos em `ezsetup.sh` (`L555`, `L816`, `L1865`, `L2281`); externo em `root/usr/lib/ark/modules/devices.sh:L1552` (que faz `. ezsetup.sh` só para chamá-la — vide `L5A-P1-201`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX puro (`command -v`), zero forks externos, idempotente, alinhado com `10-spec-driven-governance.md` (`command -v apk` / `command -v opkg`). (Nota: mover futuramente para `common.sh` evita o custo de carregar `ezsetup.sh` em `devices.sh`, coberto por `L5A-P1-201`.)
- **Confronto com upstream:** Alinhado com a transição OpenWrt `opkg` -> `apk` (`https://openwrt.org/docs/guide-user/additional-software/managing_packages`).

---

### 19. `ark_cpu_arch()` (`root/usr/lib/ark/modules/ezsetup.sh:L489-L493`) — Nota: **S**
- **O que faz e papel arquitetural:** Retorna a arquitetura de CPU (`uname -m`) com fallback seguro `unknown`.
- **Contrato / forma correta de chamar:** `ark_cpu_arch` (sem argumentos, sem globais, sem lock). Imprime arquitetura em stdout sem `\n`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L496` (`ark_can_run_aarch64`). Chamador correto.
- **Auditoria de engenharia:** POSIX limpo, `local v` declarado, tratamento de falha/vazio correto.
- **Confronto com upstream:** `uname -m` POSIX padrão no BusyBox/Linux (`aarch64`, `armv7l`, `mips`, `x86_64`).

---

### 20. `ark_can_run_aarch64()` (`root/usr/lib/ark/modules/ezsetup.sh:L495-L500`) — Nota: **A**
- **O que faz e papel arquitetural:** Determina se a arquitetura do roteador é compatível com o perfil `full` (`aarch64*` ou `arm64*`).
- **Contrato / forma correta de chamar:** `ark_can_run_aarch64` (sem argumentos, sem lock). Usa `ark_cpu_arch()`. Retorna `0` (verdadeiro) ou `1` (falso).
- **Chamadores reais e ordem:** `ezsetup.sh:L523` (`ark_best_profile`), `ezsetup.sh:L545` (`ark_installed_profile`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX puro, seguro. Observação arquitetural menor: o comentário em `L522` diz *"Never select Full on 32-bit / non-AArch64 architectures"*, mas também bloqueia roteadores `x86_64` (ex.: VMs UTM/VirtualBox ou mini-PCs x86_64 com 2 GB RAM) de receber o perfil `full`, mesmo o `Makefile:L45` definindo `luci-app-ark-router-full` como `PKGARCH:=all` (sem binários de arquitetura embutidos no pacote, apenas `DEPENDS` resolvidos pelo feed do próprio roteador!).
- **Confronto com upstream:** No OpenWrt (`https://raw.githubusercontent.com/openwrt/openwrt/main/include/package-pack.mk`), `PKGARCH:=all` produz pacotes independentes de arquitetura, com dependências resolvidas para a arquitetura nativa do dispositivo (inclusive `x86_64`).
- **Sugestão:** Se `full` também deve suportar gateways `x86_64`, criar `ark_can_run_full_arch()` aceitando `aarch64*|arm64*|x86_64*` (ou documentar explicitamente a restrição caso seja intencional apenas para ARM64).
  - **Antes (`L496-L499`):**
    ```sh
    case "$(ark_cpu_arch)" in
        aarch64*|arm64*) return 0 ;;
        *) return 1 ;;
    esac
    ```
  - **Depois:**
    ```sh
    case "$(ark_cpu_arch)" in
        aarch64*|arm64*|x86_64) return 0 ;;
        *) return 1 ;;
    esac
    ```
  - **Impacto:** Permite seleção adequada do perfil `full` também em roteadores `x86_64` com RAM/Flash abundantes.

---

### 21. `ark_mem_total_kb()` (`root/usr/lib/ark/modules/ezsetup.sh:L502-L506`) — Nota: **A**
- **O que faz e papel arquitetural:** Lê `MemTotal` (em KiB) de `/proc/meminfo`, retornando `0` em caso de ausência.
- **Contrato / forma correta de chamar:** `ark_mem_total_kb` (sem argumentos, sem lock). Imprime inteiro em stdout sem `\n`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L527` (`ark_best_profile`), `ezsetup.sh:L820` (`ark_update_json`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo (`local v`), faz 1 fork `awk` e sai na primeira linha casada (`exit`). Melhoria menor: validar que `$v` é numérico puro (`case "$v" in ''|*[!0-9]*) v=0 ;; esac`) e suportar `${ARK_ROOT}/proc/meminfo` quando em sandbox.
- **Confronto com upstream:** Formato `/proc/meminfo` (`MemTotal: <N> kB`) é ABI estável do kernel Linux (`fs/proc/meminfo.c`).
- **Sugestão:** Adicionar guarda numérica para impedir erro aritmético nos chamadores.
  - **Antes (`L505`):** `[ -n "$v" ] && printf '%s' "$v" || printf 0`
  - **Depois:** `case "$v" in ''|*[!0-9]*) printf 0 ;; *) printf '%s' "$v" ;; esac`
  - **Impacto:** Imunidade contra retorno não numérico em comparações `[ "$ram" -ge ... ]` e serialização JSON.

---

### 22. `ark_overlay_avail_kb()` (`root/usr/lib/ark/modules/ezsetup.sh:L508-L512`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o espaço livre em `/overlay` (em KiB), ou `0` se `/overlay` não existir.
- **Contrato / forma correta de chamar:** `ark_overlay_avail_kb` (sem argumentos, sem lock). Imprime inteiro em stdout sem `\n`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L528` (`ark_best_profile`), `ezsetup.sh:L821` (`ark_update_json`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo (`local v`). Dois pontos menores: (1) `df -k` sem `-P` pode quebrar linha quando o nome do dispositivo montado é longo (fazendo `NR==2{print $4}` retornar vazio -> `0`, falso positivo de falta de espaço!); (2) em sistemas `ext4`/x86 sem `/overlay` separado (onde `/` é gravável diretamente), `df -k /overlay` falha e retorna `0`, bloqueando `self-update-start` em x86_64/ext4 (compare com `features_payload:L2025-L2026`, que faz fallback para `df -k /`!).
- **Confronto com upstream:** Imagens OpenWrt `ext4`/`x86` montam `/` diretamente sem `/overlay` (OverlayFS é usado em `squashfs`). POSIX `df -kP` garante saída em linha única.
- **Sugestão:** Usar `df -kP`, fallback para `/` quando `/overlay` não existir e validação numérica.
  - **Antes (`L510-L511`):**
    ```sh
    v="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
    [ -n "$v" ] && printf '%s' "$v" || printf 0
    ```
  - **Depois:**
    ```sh
    local target="/overlay"
    [ -d "$target" ] || target="/"
    v="$(df -kP "$target" 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
    case "$v" in ''|*[!0-9]*) printf 0 ;; *) printf '%s' "$v" ;; esac
    ```
  - **Impacto:** Corrige bloqueio indevido de self-update em alvos `ext4` (x86/RPi/VMs) e nomes longos de mountpoint.

---

### 23. `ark_tmp_avail_kb()` (`root/usr/lib/ark/modules/ezsetup.sh:L514-L518`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o espaço livre em `/tmp` (tmpfs em RAM, em KiB), ou `0` em falha.
- **Contrato / forma correta de chamar:** `ark_tmp_avail_kb` (sem argumentos, sem lock). Imprime inteiro em stdout sem `\n`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L822` (`ark_update_json`). Chamador correto.
- **Auditoria de engenharia:** POSIX limpo (`local v`). Mesma melhoria de `df -kP` + guarda numérica contra strings vazias/inválidas.
- **Confronto com upstream:** POSIX `df -kP` garante 1 linha por filesystem no BusyBox.
- **Sugestão:** Usar `df -kP` e validação numérica estrita.
  - **Antes (`L516-L517`):**
    ```sh
    v="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
    [ -n "$v" ] && printf '%s' "$v" || printf 0
    ```
  - **Depois:**
    ```sh
    v="$(df -kP /tmp 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
    case "$v" in ''|*[!0-9]*) printf 0 ;; *) printf '%s' "$v" ;; esac
    ```
  - **Impacto:** Previne erro de sintaxe JSON ou falha aritmética no cálculo de espaço em `/tmp`.

---

### 24. `ark_best_profile()` (`root/usr/lib/ark/modules/ezsetup.sh:L520-L532`) — Nota: **A**
- **O que faz e papel arquitetural:** Escolhe automaticamente entre o perfil de pacote `full` ou `lite` conforme arquitetura, RAM total (`>= 480000` KiB por padrão) e espaço livre em `/overlay` (`>= 35000` KiB por padrão).
- **Contrato / forma correta de chamar:** `ark_best_profile` (sem argumentos). Lê `ARK_ROUTER_FULL_MIN_RAM_KB` (default `480000`) e `ARK_ROUTER_FULL_MIN_OVERLAY_KB` (default `35000`). Sem lock. Imprime `full` ou `lite`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L549` (`ark_installed_profile`), `ezsetup.sh:L819` (`ark_update_json`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo (`local` completo). Pequeno risco de erro se `ARK_ROUTER_FULL_MIN_RAM_KB` ou `ARK_ROUTER_FULL_MIN_OVERLAY_KB` receberem valor não numérico do ambiente, e herda a limitação de `ark_overlay_avail_kb()` em alvos `ext4` sem `/overlay`.
- **Confronto com upstream:** Coerente com os dois pacotes declarados em `Makefile:L23-L56` (`luci-app-ark-router` e `luci-app-ark-router-full`).
- **Sugestão:** Validar numericamente `min_ram`/`min_overlay` antes de `-ge`.
  - **Antes (`L529-L531`):**
    ```sh
    min_ram="${ARK_ROUTER_FULL_MIN_RAM_KB:-480000}"
    min_overlay="${ARK_ROUTER_FULL_MIN_OVERLAY_KB:-35000}"
    if [ "$ram" -ge "$min_ram" ] && [ "$overlay" -ge "$min_overlay" ]; then printf full; else printf lite; fi
    ```
  - **Depois:**
    ```sh
    min_ram="${ARK_ROUTER_FULL_MIN_RAM_KB:-480000}"
    min_overlay="${ARK_ROUTER_FULL_MIN_OVERLAY_KB:-35000}"
    case "$min_ram" in ''|*[!0-9]*) min_ram=480000 ;; esac
    case "$min_overlay" in ''|*[!0-9]*) min_overlay=35000 ;; esac
    if [ "$ram" -ge "$min_ram" ] && [ "$overlay" -ge "$min_overlay" ]; then printf full; else printf lite; fi
    ```
  - **Impacto:** Evita erro de operador inteiro em BusyBox `ash` se variáveis de ambiente estiverem corrompidas.

---

### 25. `ark_actual_profile()` (`root/usr/lib/ark/modules/ezsetup.sh:L534-L540`) — Nota: **A**
- **O que faz e papel arquitetural:** Identifica qual variante do pacote ARK Router está efetivamente registrada no gerenciador de pacotes (`full`, `lite` ou `source` quando instalado manualmente fora de pacote).
- **Contrato / forma correta de chamar:** `ark_actual_profile` (sem argumentos, sem lock). Imprime `full`, `lite` ou `source`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L544` (`ark_installed_profile`), `ezsetup.sh:L817` (`ark_update_json`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo, dual `apk`/`opkg` correto. Pequena melhoria de performance: faz até 4 `command -v` + 2 `opkg status` (em sistemas com `apk` só testa `apk`, mas se ambos existirem no PATH ou no fallback `opkg`, usar `case "$(ark_package_manager)"` evita checagens cruzadas redundantes). Nota: quando `ark_install_package_file` cai na contingência de extração direta (`L639-L733`), o pacote não entra no banco do `apk`/`opkg`, logo `ark_actual_profile` retorna `source`.
- **Confronto com upstream:** `apk info -e <pkg>` retorna `0` se instalado (`https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd`) e `opkg status <pkg>` exibe `Status: install ... installed` (`https://openwrt.org/docs/guide-user/additional-software/opkg`).
- **Sugestão:** Ramificar por `ark_package_manager` para evitar testar `opkg` quando o sistema já é `apk`.
  - **Antes (`L535-L539`):** 4 `if` sequenciais independentes.
  - **Depois:**
    ```sh
    case "$(ark_package_manager)" in
        apk)
            apk info -e luci-app-ark-router-full >/dev/null 2>&1 && { printf full; return 0; }
            apk info -e luci-app-ark-router >/dev/null 2>&1 && { printf lite; return 0; }
            ;;
        opkg)
            opkg status luci-app-ark-router-full 2>/dev/null | grep -q '^Status:.* installed' && { printf full; return 0; }
            opkg status luci-app-ark-router 2>/dev/null | grep -q '^Status:.* installed' && { printf lite; return 0; }
            ;;
    esac
    printf source
    ```
  - **Impacto:** Menos forks e comportamento determinístico em ambientes híbridos.

---

### 26. `ark_installed_profile()` (`root/usr/lib/ark/modules/ezsetup.sh:L542-L550`) — Nota: **B**
- **O que faz e papel arquitetural:** Decide o perfil alvo de atualização (`full` ou `lite`), preservando `full` se já instalado em hardware AArch64 ou delegando a `ark_best_profile()`.
- **Contrato / forma correta de chamar:** `ark_installed_profile` (sem argumentos, sem lock). Usa `ark_actual_profile()`, `ark_can_run_aarch64()`, `ark_best_profile()`. Imprime `full` ou `lite`; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L554` (`ark_update_asset_name`), `ezsetup.sh:L818` (`ark_update_json`). Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo (`local actual`). **Defeito de lógica/UX:** se o usuário deliberadamente instalou `luci-app-ark-router` (`lite`) em um roteador AArch64 com >= 512 MB RAM e >= 35 MB de overlay (para economizar Flash ou não instalar ZeroTier/Jool), `ark_installed_profile()` ignora `actual=lite`, chama `ark_best_profile()` -> retorna `full`, fazendo `ark_update_json()` (`L830`: `[ "$profile" = full ] && [ "$actual_profile" != full ]`) forçar um "upgrade" de `lite` para `full` na mesma versão e disparar `ark_remove_opposite_profile()`! Isso contraria o princípio de preservar a escolha do usuário.
- **Confronto com upstream:** Pacotes distintos (`luci-app-ark-router` vs `luci-app-ark-router-full` em `Makefile:L23-L56`) representam variantes com conjuntos diferentes de dependências (`+zerotier`, `+kmod-jool-netfilter`).
- **Sugestão:** Se `actual` for `lite` ou `full` em arquitetura compatível, respeitar o perfil atual (salvo opção explícita de migração para `full`), delegando a `ark_best_profile` apenas quando `actual=source` ou arquitetura incompatível.
  - **Antes (`L542-L550`):**
    ```sh
    ark_installed_profile() {
        local actual
        actual="$(ark_actual_profile)"
        if [ "$actual" = full ] && ark_can_run_aarch64; then
            printf full
            return 0
        fi
        ark_best_profile
    }
    ```
  - **Depois:**
    ```sh
    ark_installed_profile() {
        local actual
        actual="$(ark_actual_profile)"
        if [ "$actual" = full ] && ark_can_run_aarch64; then
            printf full; return 0
        elif [ "$actual" = lite ]; then
            printf lite; return 0
        fi
        ark_best_profile
    }
    ```
  - **Impacto:** Impede troca involuntária de `lite` para `full` (que puxa ZeroTier/Jool) durante updates de rotina.

---

### 27. `ark_update_asset_name()` (`root/usr/lib/ark/modules/ezsetup.sh:L552-L562`) — Nota: **S**
- **O que faz e papel arquitetural:** Resolve o nome exato do arquivo de release no GitHub (`luci-app-ark-router[-full].{apk,ipk}`) a partir do gerenciador de pacotes e do perfil alvo.
- **Contrato / forma correta de chamar:** `ark_update_asset_name` (sem argumentos, sem lock). Usa `ark_installed_profile()` e `ark_package_manager()`. Imprime nome do asset e retorna `0`; retorna `1` se gerenciador for `none`.
- **Chamadores reais e ordem:** `ezsetup.sh:L823` (`ark_update_json`). Chamador correto.
- **Auditoria de engenharia:** POSIX puro (`local profile`), sem globbing nem riscos de injeção, falha limpa quando `manager=none`.
- **Confronto com upstream:** Nomes de artefato `.apk` (OpenWrt 25.x `apk-tools`) e `.ipk` (OpenWrt 19.07–24.10 `opkg`) correspondem exatamente ao `Makefile` e ao fluxo de releases do projeto.

---

### 28. `ark_remove_opposite_profile()` (`root/usr/lib/ark/modules/ezsetup.sh:L564-L593`) — Nota: **C**
- **O que faz e papel arquitetural:** Ao alternar entre `luci-app-ark-router` (`lite`) e `luci-app-ark-router-full` (`full`), faz backup de arquivos UCI, remove o pacote oposto e restaura os arquivos UCI.
- **Contrato / forma correta de chamar:** `ark_remove_opposite_profile <asset_name> <apk|opkg>`. Requer execução como `root` e lock de mutação. Imprime mensagem informativa; retorna `0` ou status do último comando.
- **Chamadores reais e ordem:** `ezsetup.sh:L602` (`ark_install_package_file`). **Bug de integração no chamador indireto (`L5A-P1-204`):** `manual-update-start` (`L2305`) chama `ark_install_package_file "$pkg_file" "$manager"` sem `$3`, fazendo `$asset` virar `upload.apk`/`upload.ipk` — nunca casa com `L569-L570`!
- **Auditoria de engenharia:**
  - **Vazamento de `ARK_ROOT` (`L5A-P0-215`):** `L582-L591` operam diretamente sobre `/etc/config/$cfg` ignorando `${ARK_ROOT:-}` — durante testes sandboxed (`test_installer_ipk_qsdk.py`), se um pacote oposto existir no host, toca `/etc/config/` real!
  - **Backup incompleto e inseguro (`L5A-P1-211`):**
    1. Salva apenas 3 configs (`equipe_dashboard equipe_devices qos_equipe`), omitindo `equipe_perf` e `starlink_telemetry` declarados em `Makefile:L58-L72` (`conffiles`)!
    2. Usa diretório previsível `/tmp/ark-router-profile-switch-backup` (`L579`) sem `mktemp -d` e sem `umask 077`, copiando arquivos contendo segredos (`equipe_dashboard`, `starlink_telemetry`) com permissão padrão (`0644` em `/tmp`).
    3. Variável `old_pkg` (`L569-L570`) **não está declarada em `local`** (`L565`), vazando para o escopo global!
  - **Ordem destrutiva (`L5A-P0-203`):** executada na `L602` **antes** de confirmar se o novo pacote é válido/instalável; além disso, se `apk del`/`opkg remove` falhar na `L586-L587`, o script continua (exceto sob `set -e` no subshell) e se o novo pacote falhar depois, o roteador fica sem o pacote antigo!
- **Confronto com upstream:** `Makefile:L58-L72` lista os 5 `conffiles` oficiais; tanto `apk` quanto `opkg` preservam `conffiles` modificados em upgrades do mesmo pacote, mas `apk del`/`opkg remove` de um pacote diferente remove os arquivos registrados se não salvos antes.
- **Sugestão:** Declarar `local old_pkg`, respeitar `${ARK_ROOT:-}`, usar `mktemp -d` + `umask 077`, preservar todos os 5 `conffiles` e validar integridade do novo pacote antes de remover o perfil oposto.
  - **Antes (`L565-L592`):**
    ```sh
    local asset manager backup_dir cfg
    ...
    backup_dir="/tmp/ark-router-profile-switch-backup"
    rm -rf "$backup_dir"
    mkdir -p "$backup_dir/etc/config"
    for cfg in equipe_dashboard equipe_devices qos_equipe; do
        [ -f "/etc/config/$cfg" ] && cp "/etc/config/$cfg" "$backup_dir/etc/config/$cfg" || true
    done
    ```
  - **Depois:**
    ```sh
    local asset manager backup_dir cfg old_pkg root_p="${ARK_ROOT:-}"
    [ -z "$root_p" ] || return 0
    ...
    backup_dir="$(umask 077 && mktemp -d /tmp/ark-profile-switch.XXXXXX)" || return 1
    mkdir -p "$backup_dir/etc/config"
    for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
        [ -f "/etc/config/$cfg" ] && cp -p "/etc/config/$cfg" "$backup_dir/etc/config/$cfg" || true
    done
    ```
  - **Impacto:** Preserva todos os 5 arquivos de configuração, protege segredos em `/tmp` e impede contaminação de host em testes.

---

### 29. `ark_install_package_file()` (`root/usr/lib/ark/modules/ezsetup.sh:L595-L735`) — Nota: **D**
- **O que faz e papel arquitetural:** Instala um arquivo `.apk` ou `.ipk` local usando `apk add` / `opkg install` com múltiplos fallbacks, incluindo contingência de extração direta do tarball sobre o filesystem raiz quando o gerenciador rejeita o pacote.
- **Contrato / forma correta de chamar:** `ark_install_package_file <pkg_path> <apk|opkg> [asset_name]`. Requer `common.sh` (`ark_ensure_working_distfeeds`) e `ark_remove_opposite_profile()`. Lê `ARK_ROOT`, `TMPDIR`, `ARK_INSTALL_ALLOW_SANDBOX_POSTINST`. Exige `root` e exclusão mútua. Retorna `0` (instalado) ou `1` (falha na extração).
- **Chamadores reais e ordem:** `ezsetup.sh:L2252` (`self-update-start`, passa 3 args), `ezsetup.sh:L2305` (`manual-update-start`, omite `$3` -> ver `L5A-P1-204`), `tests/test_installer_ipk_qsdk.py:L317,L332`.
- **Auditoria de engenharia:** **Múltiplos defeitos críticos (`L5A-P0-202`, `L5A-P0-203`):**
  1. **Ausência de assinatura criptográfica (`L611`, `L615`):** `apk add --allow-untrusted --force-overwrite "$pkg"` aceita qualquer pacote não assinado ou com assinatura forjada, permitindo sobrescrever arquivos de outros pacotes sem checagem de confiança.
  2. **Remoção prematura do pacote instalado (`L602`):** chama `ark_remove_opposite_profile` **antes** de verificar o novo arquivo; se `$pkg` estiver corrompido ou a instalação falhar (`L731`), o roteador perde o pacote ARK Router inteiro!
  3. **Zip Slip / Path Traversal e ataque de symlink na contingência (`L653-L694`):** descompacta `$abs_pkg` / `data.tar.*` com `tar -xzf` sem validar entradas (`..`, caminhos absolutos `/etc/...` ou symlinks apontando para fora de `$unpack_dir`), e então executa `cp -a "$unpack_dir/." "${root_p:-/}"` como `root`!
  4. **Engole falhas de `ENOSPC` / I/O (`L693`):** `cp -a "$unpack_dir/." "${root_p:-/}" 2>/dev/null || cp -R "$unpack_dir/." "${root_p:-/}" 2>/dev/null || true` — se `/overlay` encher durante a cópia, o erro é descartado, `install_ok=1` é marcado e retorna `0` com sistema meio sobrescrito!
  5. **Diretórios previsíveis em `/tmp` (`L646-L648`):** `${TMPDIR:-/tmp}/ark-router-{wrap,unpack,ctrl}-stage` sem `mktemp -d` (vulnerável a symlink/corrida).
  6. **Incompatibilidade com APKv3 ADB na contingência (`L653-L680`):** OpenWrt 25.x gera `.apk` no formato binário ADB v3 (`apk mkpkg`, schema `ADB_SCHEMA_PACKAGE = 0x676b6370`), que **não** é um tarball `.tar.gz` — `tar -xzf`/`tar -xf`/`ar` falham todos sobre um APKv3 legítimo!
  7. **Execução de `postinst` não verificado como root (`L721-L725`):** na contingência (inclusive via `manual-update-start`), executa `sh "$ctrl_dir/postinst"` de um pacote rejeitado pelo gerenciador sem validação de assinatura.
  8. **Loop de `chmod 0755` (`L697-L720`):** aplica `0755` corretamente aos scripts (inclusive `/etc/ppp/ip-up.d/*` e `*.uc`, atendendo **`AL-ARK-025`**!), porém `chmod` em `"$root_p/etc/uci-defaults/"*` pode alterar scripts de terceiros se o glob bater neles (seguro, já que são executáveis, mas mais amplo do que o payload extraído).
- **Confronto com upstream:**
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd` (`L117`, `L186`): `--allow-untrusted` desativa verificação de assinatura; `--force-overwrite` é válido em `apk-tools` 3.0.0.
  - `https://raw.githubusercontent.com/openwrt/openwrt/main/include/package-pack.mk` (`L610-L615`) e `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/apk_adb.h` (`L6`): OpenWrt 25.x empacota `.apk` via `apk mkpkg` em formato ADB (`0x676b6370`), não tarball APKv2.
- **Sugestão:** (a) Validar que `$pkg` existe, não é symlink e tem payload íntegro antes de remover o perfil oposto; (b) na contingência, usar `mktemp -d`, inspecionar `tar -tzf`/`tar -tf` rejeitando caminhos com `..`, `/` inicial ou symlinks maliciosos, e **nunca** colocar `|| true` na cópia final; (c) adotar chaves públicas confiáveis (`/etc/apk/keys/ark-router.rsa.pub` / `usign`) em vez de `--allow-untrusted`.
  - **Antes (`L602`, `L646-L650`, `L693`):**
    ```sh
    ark_remove_opposite_profile "$asset_name" "$pm"
    ...
    wrap_dir="${TMPDIR:-/tmp}/ark-router-wrap-stage"
    unpack_dir="${TMPDIR:-/tmp}/ark-router-unpack-stage"
    ctrl_dir="${TMPDIR:-/tmp}/ark-router-ctrl-stage"
    rm -rf "$wrap_dir" "$unpack_dir" "$ctrl_dir"
    mkdir -p "$wrap_dir" "$unpack_dir" "$ctrl_dir"
    ...
    cp -a "$unpack_dir/." "${root_p:-/}" 2>/dev/null || cp -R "$unpack_dir/." "${root_p:-/}" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    [ -f "$pkg" ] && [ ! -L "$pkg" ] && [ -s "$pkg" ] || { echo "Pacote invalido: $pkg" >&2; return 1; }
    # Testar simulacao/legibilidade antes de remover perfil oposto (AL-ARK-015: apk --simulate)
    if [ "$pm" = apk ]; then
        apk add --simulate --allow-untrusted "$pkg" >/dev/null 2>&1 && ark_remove_opposite_profile "$asset_name" "$pm"
    else
        ark_remove_opposite_profile "$asset_name" "$pm"
    fi
    ...
    local stage_root
    stage_root="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/ark-pkg-stage.XXXXXX")" || return 1
    wrap_dir="$stage_root/wrap"; unpack_dir="$stage_root/unpack"; ctrl_dir="$stage_root/ctrl"
    mkdir -p "$wrap_dir" "$unpack_dir" "$ctrl_dir"
    # Validar tabela tar contra path traversal antes de extrair data_file:
    if tar -tf "$data_file" 2>/dev/null | grep -Eq '(^/|^\.\./|/\.\./|/\.\.$)'; then
        echo "BLOQUEIO: path traversal detectado no pacote" >&2
        rm -rf "$stage_root"; return 1
    fi
    ...
    if ! cp -a "$unpack_dir/." "${root_p:-/}" 2>/dev/null && ! cp -R "$unpack_dir/." "${root_p:-/}" 2>/dev/null; then
        echo "Erro critico ao copiar payload (possivel ENOSPC em /overlay)" >&2
        rm -rf "$stage_root"; return 1
    fi
    ```
  - **Impacto:** Fecha vetor de Zip Slip/symlink attack, impede perda do pacote em erro de download/corrupção e elimina instalação parcialmente gravada sob `ENOSPC`.

---

### 30. `ark_http_get()` (`root/usr/lib/ark/modules/ezsetup.sh:L737-L759`) — Nota: **C**
- **O que faz e papel arquitetural:** Busca conteúdo HTTP/HTTPS para stdout com timeout de 10s e cabeçalho opcional, tentando sequencialmente `curl`, `wget` e `uclient-fetch`.
- **Contrato / forma correta de chamar:** `ark_http_get <url> [header]`. Requer `common.sh` (`ark_curl_tls`, `ark_wget_tls`, `ark_uclient_tls`). Sem lock. Imprime corpo da resposta em stdout; retorna `0` (sucesso) ou `1` (falha).
- **Chamadores reais e ordem:** `ezsetup.sh:L785,L788,L792` (`ark_latest_release`), `ezsetup.sh:L803,L806` (`ark_latest_changelog`). Chamadores corretos.
- **Auditoria de engenharia:** **Defeito de segurança (`L5A-P0-217`):**
  1. **Downgrade silencioso de TLS:** usa `ark_curl_tls`/`ark_wget_tls`/`ark_uclient_tls` (`common.sh:L3742-L3764`), que passam `-k` / `--no-check-certificate` automaticamente quando o relógio do roteador está `< 2024-01-01` ou falta CA bundle. Como `ark_latest_release()` usa `ark_http_get()` para definir `$latest` e a URL de `self-update-start`, um MITM pode manipular a detecção de versão ou injetar changelog arbitrário (incluindo downgrade para versão antiga conhecida com vulnerabilidade se `force` ou manipulação de tag).
  2. **Sem validação de esquema `https://` nem limite de tamanho:** aceita qualquer URL (inclusive `file://` no `curl`!) e não limita o tamanho da resposta capturada em RAM via `$(ark_http_get ...)` (um servidor comprometido ou MITM pode causar OOM no roteador enviando centenas de MB para `$(...)`).
  3. **Inconsistência em `uclient-fetch` (`L755-L756`):** ignora completamente `$header` mesmo quando informado, apesar de `uclient-fetch` moderno suportar `--header=`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (`L568`, `L675`, `L795`) confirma que `uclient-fetch` aceita `--header='Header: value'` e envia por padrão `User-Agent: uclient-fetch` (`L395`). Em `curl`, `--proto '=https'` e `--max-filesize` restringem protocolo e consumo de RAM.
- **Sugestão:** Exigir prefixo `https://`, suportar parâmetro de modo estrito (obrigatório para metadados de update), limitar tamanho da leitura (`head -c 262144` ou `--max-filesize`) e repassar `--header` ao `uclient-fetch` quando suportado.
  - **Antes (`L737-L759`):**
    ```sh
    ark_http_get() {
        local url header
        url="$1"; header="${2:-}"
        if command -v curl >/dev/null 2>&1; then
            if [ -n "$header" ]; then
                ark_curl_tls -fsSL -m 10 -H "$header" "$url" 2>/dev/null && return 0
            ...
        if command -v uclient-fetch >/dev/null 2>&1; then
            ark_uclient_tls -T 10 -qO- "$url" 2>/dev/null && return 0
        fi
        return 1
    }
    ```
  - **Depois:**
    ```sh
    ark_http_get() {
        local url header strict
        url="$1"; header="${2:-}"; strict="${3:-0}"
        case "$url" in https://*) ;; *) return 1 ;; esac
        if [ "$strict" = "1" ] && ! ark_tls_verify_ready; then return 1; fi
        if command -v curl >/dev/null 2>&1; then
            if [ "$strict" = "1" ]; then
                curl --proto '=https' --max-filesize 524288 -fsSL -m 10 ${header:+-H "$header"} "$url" 2>/dev/null && return 0
            else
                ark_curl_tls --proto '=https' --max-filesize 524288 -fsSL -m 10 ${header:+-H "$header"} "$url" 2>/dev/null && return 0
            fi
        fi
        if command -v wget >/dev/null 2>&1; then
            if [ "$strict" = "1" ]; then
                wget -T 10 -qO- ${header:+--header="$header"} "$url" 2>/dev/null | head -c 524288 && return 0
            else
                ark_wget_tls -T 10 -qO- ${header:+--header="$header"} "$url" 2>/dev/null | head -c 524288 && return 0
            fi
        fi
        if command -v uclient-fetch >/dev/null 2>&1; then
            if [ "$strict" = "1" ]; then
                uclient-fetch -T 10 -qO- ${header:+--header="$header"} "$url" 2>/dev/null | head -c 524288 && return 0
            else
                ark_uclient_tls -T 10 -qO- ${header:+--header="$header"} "$url" 2>/dev/null | head -c 524288 && return 0
            fi
        fi
        return 1
    }
    ```
    *(Nota: ao usar `${header:+-H "$header"}` ou `if [ -n "$header" ]`, preferir `if [ -n "$header" ]` explícito em BusyBox ash para evitar word-splitting em `$header` com espaços como `"User-Agent: ARK-Router"`!)*
  - **Impacto:** Elimina downgrade silencioso de TLS em consultas críticas, bloqueia `file://`/`http://` e protege roteadores de baixa RAM contra OOM por resposta gigante.

---

### 31. `ark_http_download()` (`root/usr/lib/ark/modules/ezsetup.sh:L761-L777`) — Nota: **C**
- **O que faz e papel arquitetural:** Baixa um arquivo remoto para `$2` com timeout opcional usando `ark_curl_tls` / `ark_wget_tls` / `ark_uclient_tls`.
- **Contrato / forma correta de chamar:** `ark_http_download <url> <dest> [timeout_s]`. Requer `common.sh` (`ark_*_tls`). Sem lock. Retorna `0` se arquivo gravado e não vazio (`[ -s "$dest" ]`), `1` caso contrário.
- **Chamadores reais e ordem:** **Nenhum chamador ativo no repositório** (verificado via `rg -n 'ark_http_download\b' root/ tests/`). Substituída por `ark_http_download_strict()` (`common.sh:L3767`) em `self-update-start`.
- **Auditoria de engenharia:** **Código morto com superfície insegura (`L5A-P0-217`, `L5A-P2-205`):** permite downgrade silencioso para `-k`/`--no-check-certificate`, aceita qualquer esquema de URL (`http://`, `file://`), não limita tamanho de download (pode encher `/tmp` e travar o roteador por OOM), e se um dos clientes gravar arquivo parcial e falhar com erro diferente de 0, o arquivo parcial fica em `$dest` até o próximo cliente sobrescrever (ou até retornar `1`, ao contrário de `ark_http_download_strict` que limpa `rm -f "$dest"` antes de `return 1`).
- **Confronto com upstream:** `curl`, `wget` e `uclient-fetch` (`uclient-fetch.c:L585`); em OpenWrt, `wget` aponta para `uclient-fetch` por padrão quando `wget-ssl` não está instalado.
- **Sugestão:** Remover a função morta ou torná-la wrapper delegando diretamente para `ark_http_download_strict()`.
  - **Antes (`L761-L777`):** Implementação duplicada com downgrade TLS.
  - **Depois:**
    ```sh
    ark_http_download() {
        ark_http_download_strict "$@"
    }
    ```
  - **Impacto:** Elimina código morto inseguro e evita uso acidental de download sem validação TLS estrita.

---

### 32. `ark_latest_release()` (`root/usr/lib/ark/modules/ezsetup.sh:L779-L795`) — Nota: **B**
- **O que faz e papel arquitetural:** Consulta a versão mais recente do ARK Router no GitHub em 3 níveis de fallback (`raw.githubusercontent.com/.../VERSION`, API `releases/latest` e API `tags`).
- **Contrato / forma correta de chamar:** `ark_latest_release` (sem argumentos). Requer `common.sh` (`ark_update_repo`), `ark_http_get()` e `jsonfilter`. Sem lock. Imprime string de versão limpa (`X.Y.Z`) ou vazio em stdout; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L824` (`ark_update_json`). Chamador correto.
- **Auditoria de engenharia:**
  - **Risco TLS e validação de resposta (`L5A-P0-217`):** usa `ark_http_get()` (com downgrade TLS silencioso). Além disso, na `L785`, `tr -d '\r\n v'` sobre a resposta bruta de `raw.githubusercontent.com/.../VERSION` não valida formato de versão (`^[0-9]+(\.[0-9]+){1,3}$`): se um proxy cativo (captive portal de hotel/ISP) responder HTTP 200 com HTML de login, `tag` vira lixo HTML e bloqueia os fallbacks 2 e 3 (além de poluir o campo `latest` do JSON)!
  - **Validação de `$repo` (`L5A-P1-211`):** não valida que `repo` (`equipe_dashboard.update.repo`) tem formato estrito `^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$`.
- **Confronto com upstream:** `jsonfilter` é o parser JSON padrão do OpenWrt (`package/utils/jsonfilter`). A API GitHub exige `User-Agent` (enviado em `L788` e `L792`).
- **Sugestão:** Validar `$repo` e validar formato semântico de `$tag` antes de aceitar o resultado de cada etapa, exigindo TLS estrito.
  - **Antes (`L785-L794`):**
    ```sh
    tag="$(ark_http_get "https://raw.githubusercontent.com/$repo/main/VERSION?t=$ts" | tr -d '\r\n v')"
    if [ -z "$tag" ]; then
        tag="$(ark_http_get "https://api.github.com/repos/$repo/releases/latest" "User-Agent: ARK-Router" | jsonfilter -e '@.tag_name' 2>/dev/null | head -n 1 | tr -d '\r\n v')"
    fi
    ```
  - **Depois:**
    ```sh
    printf '%s' "$repo" | grep -Eq '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' || return 1
    tag="$(ark_http_get "https://raw.githubusercontent.com/$repo/main/VERSION?t=$ts" "" 1 | head -n 1 | tr -d '\r\n v')"
    printf '%s' "$tag" | grep -Eq '^[0-9]+(\.[0-9]+){1,3}$' || tag=""
    if [ -z "$tag" ]; then
        tag="$(ark_http_get "https://api.github.com/repos/$repo/releases/latest" "User-Agent: ARK-Router" 1 | jsonfilter -e '@.tag_name' 2>/dev/null | head -n 1 | tr -d '\r\n v')"
        printf '%s' "$tag" | grep -Eq '^[0-9]+(\.[0-9]+){1,3}$' || tag=""
    fi
    ```
  - **Impacto:** Imune a captive portals HTTP 200, injeção em `repo` e downgrade TLS na descoberta de release.

---

### 33. `ark_latest_changelog()` (`root/usr/lib/ark/modules/ezsetup.sh:L797-L809`) — Nota: **B**
- **O que faz e papel arquitetural:** Obtém as notas da última versão a partir do corpo do GitHub Release (`releases/latest`) com fallback em `docs/LATEST_CHANGELOG.md`.
- **Contrato / forma correta de chamar:** `ark_latest_changelog` (sem argumentos). Requer `common.sh` (`ark_update_repo`), `ark_http_get()` e `jsonfilter`. Sem lock. Imprime texto Markdown em stdout; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L855` (`ark_update_json`). Chamador correto.
- **Auditoria de engenharia:** Sem validação de `$repo`, sem limite de tamanho do texto retornado (um changelog grande ou resposta de captive portal é lido inteiro para variável shell e serializado via `json_escape` no `awk`, gerando latência e consumo de RAM em `self-update-check`), e herda o downgrade TLS de `ark_http_get()`.
- **Confronto com upstream:** `jsonfilter -e '@.body'` extrai a string JSON decodificada; caso o corpo seja muito extenso, `awk` caractere-a-caractere em `json_escape()` (`common.sh:L51`) tem custo linear alto em BusyBox `awk`.
- **Sugestão:** Validar `$repo`, truncar o changelog a um limite seguro (ex.: `head -c 16384`) e só buscar changelog quando `latest` foi obtido com sucesso.
  - **Antes (`L803-L808`):**
    ```sh
    body="$(ark_http_get "https://api.github.com/repos/$repo/releases/latest" "User-Agent: ARK-Router" | jsonfilter -e '@.body' 2>/dev/null || true)"
    if [ -z "$body" ]; then
        body="$(ark_http_get "https://raw.githubusercontent.com/$repo/main/docs/LATEST_CHANGELOG.md?t=$ts" 2>/dev/null || true)"
    fi
    printf '%s' "$body"
    ```
  - **Depois:**
    ```sh
    printf '%s' "$repo" | grep -Eq '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' || return 0
    body="$(ark_http_get "https://api.github.com/repos/$repo/releases/latest" "User-Agent: ARK-Router" 1 | jsonfilter -e '@.body' 2>/dev/null | head -c 16384 || true)"
    if [ -z "$body" ]; then
        body="$(ark_http_get "https://raw.githubusercontent.com/$repo/main/docs/LATEST_CHANGELOG.md?t=$ts" "" 1 2>/dev/null | head -c 16384 || true)"
    fi
    printf '%s' "$body"
    ```
  - **Impacto:** Protege RAM/CPU contra payloads grandes em `self-update-check` e evita vazamento de HTML de captive portal.

---

### 34. `ark_update_json()` (`root/usr/lib/ark/modules/ezsetup.sh:L811-L859`) — Nota: **B**
- **O que faz e papel arquitetural:** Agrega estado completo de atualização OTA (versão atual/mais recente, perfil, RAM, espaço livre em `/overlay` e `/tmp`, URL do artefato, disponibilidade e changelog) em um único objeto JSON.
- **Contrato / forma correta de chamar:** `ark_update_json` (sem argumentos). Requer `common.sh` (`ark_current_version`, `ark_update_repo`, `normalize_version`, `json_escape`) e os helpers `ark_*` deste módulo. Sem lock. Imprime JSON em stdout; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L2162` (`self-update-check`), `ezsetup.sh:L2180` (`self-update-start`). Chamadores corretos.
- **Auditoria de engenharia:**
  - **Variáveis globais vazadas (`L5A-P1-211`):** `clean_latest` (`L832`) e `url` (`L834-L838`) **não estão declaradas como `local`** (`L812-L813`), poluindo o escopo global do shell!
  - **Validação de `$repo` (`L5A-P1-211`):** `repo="$(ark_update_repo)"` vem de `equipe_dashboard.update.repo` sem validação de formato (`owner/repo`), sendo interpolado diretamente em `https://github.com/$repo/releases/...`.
  - **Limiares de espaço fixos (`L842-L843`):** `need_overlay_kb=650` e `need_tmp_kb=1500` são idênticos para `lite` e `full`, embora o perfil `full` (`Makefile:L46`) exija dependências significativamente maiores (`+zerotier` ~6-8 MB, `+jool-*`) quando migrando de `lite` para `full`!
  - **Latência desnecessária:** mesmo quando `latest` está vazio (roteador offline, `L828`), chama `ark_latest_changelog()` (`L855`), disparando mais 2 requisições HTTPS de 10s cada (+20s de trava na UI offline)!
  - **Troca forçada `lite` -> `full` (`L830`):** combinada com `ark_installed_profile()`, marca `available=true` na mesma versão quando `actual_profile=lite` em ARM64 com >= 512 MB RAM.
- **Confronto com upstream:** `Makefile:L29,L46` confirma a diferença substancial de dependências entre `luci-app-ark-router` e `luci-app-ark-router-full`.
- **Sugestão:** Declarar `local clean_latest url`, validar `repo`, pular `ark_latest_changelog` quando `latest` for vazio e ajustar `need_overlay_kb` quando houver migração para `full`.
  - **Antes (`L812-L813`, `L842-L855`):**
    ```sh
    local current repo manager actual_profile profile best_profile ram_kb overlay_kb tmp_kb asset latest available
    local error need_overlay_kb need_tmp_kb space_ok space_warning changelog
    ...
    need_overlay_kb=650
    need_tmp_kb=1500
    ...
    changelog="$(ark_latest_changelog)"
    ```
  - **Depois:**
    ```sh
    local current repo manager actual_profile profile best_profile ram_kb overlay_kb tmp_kb asset latest available
    local error need_overlay_kb need_tmp_kb space_ok space_warning changelog clean_latest url
    ...
    printf '%s' "$repo" | grep -Eq '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' || repo="$ARK_UPDATE_REPO_DEFAULT"
    ...
    need_overlay_kb=650
    [ "$profile" = full ] && [ "$actual_profile" != full ] && need_overlay_kb=8192
    need_tmp_kb=1500
    ...
    changelog=""
    [ -n "$latest" ] && changelog="$(ark_latest_changelog)"
    ```
  - **Impacto:** Elimina +20s de timeout offline no `self-update-check`, previne falta de espaço na migração `lite`->`full` e fecha vazamento de globais.

---

### 35. `ark_operation_profile()` (`root/usr/lib/ark/modules/ezsetup.sh:L861-L861`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o perfil operacional salvo (`standard` ou `gamer`), com fallback `standard`.
- **Contrato / forma correta de chamar:** `ark_operation_profile` (sem argumentos, sem lock). Imprime valor em stdout sem `\n`; retorna `0`.
- **Chamadores reais e ordem:** Internos em `ezsetup.sh` (`L1871`, `L2356`, `L2366`, `L2373`); externo em `root/usr/lib/ark/modules/devices.sh:L2008`. Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo. Melhoria menor: se `equipe_dashboard.main.operation_profile` tiver sido editado manualmente para valor inesperado ou string vazia, `uci get` retorna `0` e `|| printf 'standard'` só ativa em erro; validar `standard|gamer` garante contrato limpo para JSON (e mover para `common.sh` evita o custo de `devices.sh` carregar `ezsetup.sh` — `L5A-P1-201`).
- **Confronto com upstream:** `uci -q get` retorna `1` quando a opção não existe (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão:** Validar o valor lido contra `standard|gamer`.
  - **Antes (`L861`):**
    ```sh
    ark_operation_profile() { uci -q get equipe_dashboard.main.operation_profile 2>/dev/null || printf 'standard'; }
    ```
  - **Depois:**
    ```sh
    ark_operation_profile() {
        local v
        v="$(uci -q get equipe_dashboard.main.operation_profile 2>/dev/null || true)"
        case "$v" in standard|gamer) printf '%s' "$v" ;; *) printf 'standard' ;; esac
    }
    ```
  - **Impacto:** Garante saída canônica mesmo sob configuração UCI corrompida.

---

### 36. `apply_operation_profile()` (`root/usr/lib/ark/modules/ezsetup.sh:L863-L954`) — Nota: **C**
- **O que faz e papel arquitetural:** Alterna o perfil operacional do roteador entre `standard` e `gamer`, criando backup de configurações, ajustando `set_dscp` das regras `ark_priority_*` no firewall, reconfigurando filas SQM/CAKE e recarregando `firewall` e `sqm`.
- **Contrato / forma correta de chamar:** `apply_operation_profile <standard|gamer>`. Requer `sqm.sh` (`ark_cake_memlimit`, `ark_sqm_ingress_rtt_opt`, `ark_cake_use_besteffort_ingress`, `sync_sqm_flow_offload`, `ark_promote_cake_mq`) e `ark_mutation.lock`. Retorna `0` (sucesso) ou `2` (perfil inválido).
- **Chamadores reais e ordem:** `ezsetup.sh:L2371` (`profile <standard|gamer>`, chamado por `src/modules/lifecycle.js:L173`). Chamador correto.
- **Auditoria de engenharia:** **Defeitos sérios de preservação de estado, segurança e desgaste de Flash (`L5A-P1-203`):**
  1. **Violação de preservação de estado (`saved_*`):** sobrescreve incondicionalmente `qdisc`, `script`, `squash_dscp`, `squash_ingress`, `ingress_ecn`, `egress_ecn`, `eqdisc_opts` e `iqdisc_opts` em **todas** as filas SQM sem capturar previamente o motor escolhido pelo usuário (ex.: `hfsc_fq_codel` ou `piece_of_cake.qos` é destruído ao ativar/desativar `gamer`!). Pior: os ramos `gamer` (`L887-L915`) e `standard` (`L916-L945`) aplicam **exatamente os mesmos parâmetros CAKE** (`layer_cake.qos`, `diffserv4 nat dual-srchost wash no-ack-filter`, `ECN`/`NOECN`), diferindo apenas em `gamer` definir `qdisc=cake` (`L905`) e `standard` apagar `sqm.$sec.opts` (`L934`) — ou seja, a única diferença funcional real é `set_dscp=EF` vs `AF41` no firewall!
  2. **Segredos em `/etc/config/ark_last_profile_backup.tar.gz` e `/tmp` world-readable (`L871-L879`):** copia `/etc/config/wireless` (chaves Wi-Fi), `/etc/config/network` (senhas PPPoE) e `/etc/config/equipe_dashboard` (chaves/senhas) para estágio previsível `/tmp/ark-profile-backup-stage` sem `umask 077`/`chmod 600` e grava um `.tar.gz` **dentro de `/etc/config/`** (desgaste extra de Flash SPI NOR, poluição do diretório de configs UCI e inclusão recursiva nos próximos backups `sysupgrade -b`!).
  3. **Ignora `${ARK_ROOT}`:** hardcode de `/etc/config/`, `/tmp/ark-profile-backup-stage`, `/etc/init.d/firewall`, `/etc/init.d/sqm`.
  4. **Variável local não usada (`L864`):** `mem_total_kb` declarada e nunca lida (`L5A-P2-201`). (Nota: o pipeline `uci show firewall | grep | while read` em `L888`/`L917` funciona em BusyBox ash porque `uci set` persiste em `/tmp/.uci/firewall`, não em variáveis do shell — não é falso positivo.)
- **Confronto com upstream:** Em `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh` (`L65-L70`), `sqm-scripts` lê `qdisc`, `script`, `eqdisc_opts`, `iqdisc_opts` diretamente do UCI; e em `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade`, tudo dentro de `/etc/config/` entra nos backups de sistema.
- **Sugestão:** Armazenar o backup de perfil em `/etc/ark-router/last_profile_backup.tar.gz` (fora de `/etc/config/`, com `umask 077` + `chmod 600`, contendo apenas `firewall`, `sqm`, `equipe_dashboard` — nunca `network`/`wireless` que o perfil não altera!), preservar `saved_*` no SQM/respeitar `ark_engine` (`hfsc_fq_codel`), e eliminar duplicação entre os blocos `gamer`/`standard`.
  - **Antes (`L871-L879`, `L905-L913`):**
    ```sh
    stage="/tmp/ark-profile-backup-stage"
    rm -rf "$stage" && mkdir -p "$stage/etc/config"
    for cfg in sqm firewall equipe_dashboard equipe_devices network wireless; do
        [ -f "/etc/config/$cfg" ] && cp "/etc/config/$cfg" "$stage/etc/config/$cfg"
    done
    tar -czf "/etc/config/ark_last_profile_backup.tar.gz" -C "$stage" . 2>/dev/null || true
    stamp="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)"
    tar -czf "/tmp/ark-profile-backup-$stamp.tar.gz" -C "$stage" . 2>/dev/null || true
    rm -rf "$stage"
    ```
  - **Depois:**
    ```sh
    stage="$(umask 077 && mktemp -d /tmp/ark-profile-backup.XXXXXX)" || return 1
    mkdir -p "$stage/etc/config" /etc/ark-router
    for cfg in sqm firewall equipe_dashboard equipe_devices; do
        [ -f "/etc/config/$cfg" ] && cp -p "/etc/config/$cfg" "$stage/etc/config/$cfg"
    done
    ( umask 077 && tar -czf "/etc/ark-router/last_profile_backup.tar.gz" -C "$stage" . ) 2>/dev/null || true
    chmod 600 "/etc/ark-router/last_profile_backup.tar.gz" 2>/dev/null || true
    rm -rf "$stage"
    # No SQM: somente ajustar filas cujo ark_engine != hfsc_fq_codel, salvando saved_qdisc/saved_script antes da 1ª alteração.
    ```
  - **Impacto:** Protege segredos, elimina poluição de `/etc/config/` e evita destruição de configurações `hfsc_fq_codel`/rede/Wi-Fi.

---

### 37. `ez_progress()` (`root/usr/lib/ark/modules/ezsetup.sh:L956-L956`) — Nota: **A**
- **O que faz e papel arquitetural:** Persiste o passo concluído (`applied_step`) e o rótulo da última etapa (`last_step`) do assistente EZ Setup em `equipe_dashboard.setup`.
- **Contrato / forma correta de chamar:** `ez_progress <step_int> <step_label>`. Requer `common.sh` (`ez_set`) e `ark_mutation.lock`. Sem saída; retorna status de `uci commit equipe_dashboard`.
- **Chamadores reais e ordem:** `ezsetup.sh:L1520,L1555,L1575,L1652,L1744,L1767,L1786` (Passos 1 a 7 de `ez-setup-apply`). Todos corretos.
- **Auditoria de engenharia:** POSIX limpo, simples e idempotente. Melhoria menor: faz 7 commits separados em Flash durante um único `ez-setup-apply` (intencional para retomada após queda de Wi-Fi, aceitável), mas poderia garantir `chmod 600 /etc/config/equipe_dashboard` se a seção `setup` ainda contiver credenciais temporárias (`L5A-P0-207`).
- **Confronto com upstream:** `uci commit` realiza substituição atômica via arquivo temporário em `/etc/config/` (`https://openwrt.org/docs/guide-user/base-system/uci`), porém recria o arquivo com permissões padrão do `umask` se não preservadas.
- **Sugestão:** Aplicar `chmod 600` em `/etc/config/equipe_dashboard` após commit quando houver campos sensíveis em `setup`.
  - **Antes (`L956`):** `ez_progress() { ez_set applied_step "$1"; ez_set last_step "$2"; uci commit equipe_dashboard; }`
  - **Depois:**
    ```sh
    ez_progress() {
        ez_set applied_step "$1"; ez_set last_step "$2"
        uci commit equipe_dashboard && chmod 600 "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
    }
    ```
  - **Impacto:** Evita janela de exposição `0644` do `equipe_dashboard` contendo `wan*_password` entre os passos 1 e 7.

---

### 38. `ez_json()` (`root/usr/lib/ark/modules/ezsetup.sh:L958-L1055`) — Nota: **C**
- **O que faz e papel arquitetural:** Monta e imprime o objeto JSON completo de estado do assistente EZ Setup (Wi-Fi principal/visitante, WAN1/WAN2, SQM, DNS, IPv6, WPS e módulos), fazendo fallback nos valores ativos de `network`/`wireless` quando o rascunho ainda não existe.
- **Contrato / forma correta de chamar:** `ez_json` (sem argumentos). Requer `common.sh` (`ez_get`, `json_escape`, `json_bool_value`), `ubus` e `jsonfilter`. Sem lock (read-only). Imprime JSON em stdout; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L1412` (`ez-setup-status`, chamado por `src/modules/ezsetup.js:L4`), `L1512` (`ez-setup-save`), `L1516` e `L1793` (`ez-setup-apply`). Chamadores corretos.
- **Auditoria de engenharia:**
  - **Exposição de segredos em texto claro (`L5A-P0-207`):** serializa em plaintext `main_key` (`L1013`), `main_key_5g` (`L1015`), `guest_key` (`L1018`), `wan1_password` (`L1025`) e `wan2_password` (`L1037`) em toda resposta de `ez-setup-status`/`ez-setup-save`/`ez-setup-apply` (apesar de `ez-setup-apply` apagar `wan*_password` do rascunho, `L965`/`L975` releem imediatamente `network.wan.password` e `network.wan2.password` e devolvem as senhas PPPoE em texto claro na resposta HTTP/RPC!).
  - **Heurística frágil de fallback para `guest_ssid` / `main_ssid_5g` (`L985`, `L995-L996`):** ambos `cur_main_ssid_5g` (`L985`) e `cur_guest_ssid` (`L995`) usam o mesmo fallback `wireless.@wifi-iface[1].ssid` e `wireless.@wifi-iface[1].key`! Em roteadores dual-band com seções anônimas (`@wifi-iface[0]` = 2.4 GHz, `@wifi-iface[1]` = 5 GHz), `cur_guest_ssid` e `cur_guest_key` leem o SSID e a **senha da rede principal 5 GHz** e os exibem como rede de visitantes!
  - **Validação numérica de `applied_step` (`L1005`):** `"applied_step":%s` recebe `$(ez_get applied_step 0)` sem garantia numérica (se UCI corrompido, quebra JSON).
  - **Performance:** executa ~55 invocações sequenciais de `uci -q get` (forks) por chamada.
- **Confronto com upstream:** Em OpenWrt (`https://openwrt.org/docs/guide-user/network/wifi/basic`), roteadores dual-band configuram por padrão `@wifi-iface[0]` (`default_radio0`) para 2.4 GHz e `@wifi-iface[1]` (`default_radio1`) para 5 GHz, ambos em `network 'lan'` — nunca `guest`.
- **Sugestão:** Não devolver senhas PPPoE/Wi-Fi em texto claro no status (emitir apenas flags `*_has_password: true/false` e só aceitar nova senha se o usuário preencher o campo), corrigir o fallback de `cur_guest_ssid`/`cur_guest_key` para buscar apenas `wifi-iface` com `network='guest'`, e validar `applied_step` como inteiro.
  - **Antes (`L995-L996`, `L1005`, `L1025`):**
    ```sh
    cur_guest_ssid="$(uci -q get wireless.guest_radio0.ssid || uci -q get wireless.@wifi-iface[1].ssid || printf 'ARK Router Visitantes')"
    cur_guest_key="$(uci -q get wireless.guest_radio0.key || uci -q get wireless.@wifi-iface[1].key || true)"
    ...
    "$(ez_get applied_step 0)"
    ...
    "$(json_escape "$(ez_get wan1_password "$cur_wan_pass")")"
    ```
  - **Depois:**
    ```sh
    cur_guest_ssid="$(uci -q get wireless.guest_radio0.ssid || printf 'ARK Router Visitantes')"
    cur_guest_key="$(uci -q get wireless.guest_radio0.key || true)"
    local app_step="$(ez_get applied_step 0)"
    case "$app_step" in ''|*[!0-9]*) app_step=0 ;; esac
    # Emitir wan1_has_password / main_has_key booleanos e manter campos *_password vazios na leitura de status
    ```
  - **Impacto:** Elimina vazamento da senha principal 5 GHz para o campo Visitantes e reduz exposição de credenciais PPPoE/Wi-Fi em tráfego/DOM do navegador.

---

### 39. `ez_resolve_qca_ap_section()` (`root/usr/lib/ark/modules/ezsetup.sh:L1057-L1072`) — Nota: **A**
- **O que faz e papel arquitetural:** Localiza a seção UCI `wifi-iface` existente para um rádio Qualcomm QSDK (`wifi0`/`wifi1`/`wifi2`) e rede alvo (`lan` ou `guest`), retornando um nome de fallback caso não encontre.
- **Contrato / forma correta de chamar:** `ez_resolve_qca_ap_section <target_dev> <lan|guest> <fallback_section>`. Sem globais, sem lock. Imprime o nome da seção em stdout; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L1614,L1615,L1616,L1630,L1631` (`ez-setup-apply` no ramo QSDK). Chamadores corretos.
- **Auditoria de engenharia:** POSIX limpo (`local` completo, quoting seguro). Pequena fragilidade na `L1059`: `sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'` casa corretamente seções nomeadas (ex.: `wifinet0`, `wifi0_ap`), porém **seções anônimas** (`wireless.@wifi-iface[0]=wifi-iface`) também casam porque `@wifi-iface[0]` não contém `.` nem `=` — e o `for sec in $(...)` fica sujeito a pathname expansion caso exista um arquivo no CWD casando com `@wifi-iface[0]` (improvável, mas `set -f` ou `while read -r sec` elimina globbing). Além disso, `s_net` pode ser lista com espaços em UCI (`lan guest`), e o teste `[ "$s_net" != "guest" ]` pode pegar interfaces de outra rede (ex.: `iot`).
- **Confronto com upstream:** `uci show wireless` exibe seções anônimas como `wireless.@wifi-iface[N]=wifi-iface` e nomeadas como `wireless.<name>=wifi-iface` (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão:** Iterar com `while read -r sec` (evitando globbing em `[0]`) e checar correspondência de rede com `case " $s_net " in *" $target_net "*)`.
  - **Antes (`L1059`):**
    ```sh
    for sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
    ```
  - **Depois:**
    ```sh
    local _found=""
    _found="$(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p' | while IFS= read -r sec; do
        s_dev="$(uci -q get "wireless.$sec.device" 2>/dev/null || true)"
        [ "$s_dev" = "$target_dev" ] || continue
        s_mode="$(uci -q get "wireless.$sec.mode" 2>/dev/null || echo ap)"
        [ "$s_mode" = "ap" ] || continue
        s_net="$(uci -q get "wireless.$sec.network" 2>/dev/null || echo lan)"
        if [ "$target_net" = "guest" ]; then
            [ "$s_net" = "guest" ] && { printf '%s' "$sec"; break; }
        else
            [ "$s_net" != "guest" ] && { printf '%s' "$sec"; break; }
        fi
    done)"
    printf '%s' "${_found:-$fallback}"
    ```
  - **Impacto:** Elimina pathname expansion sobre `@wifi-iface[0]` em qualquer CWD.

---

### 40. `ez_apply_wifi_iface()` (`root/usr/lib/ark/modules/ezsetup.sh:L1074-L1092`) — Nota: **D**
- **O que faz e papel arquitetural:** Cria ou atualiza uma seção UCI `wifi-iface` em modo AP com rádio, rede, SSID, criptografia, senha e estado `disabled`.
- **Contrato / forma correta de chamar:** `ez_apply_wifi_iface <section> <device> <network> <ssid> <key> <disabled>`. Não faz `uci commit` (responsabilidade do chamador). Deve rodar sob `ark_mutation.lock`. Sem saída; retorna status do último `uci set`.
- **Chamadores reais e ordem:**
  - Internos em `ezsetup.sh`: `L1617,L1618,L1622,L1630,L1631` (QCA) e `L1636,L1637,L1640,L1641,L1643,L1644` (não-QCA).
  - Externo em `root/usr/lib/ark/modules/wifi.sh:L783`. Todos passam os 6 argumentos na ordem correta.
- **Auditoria de engenharia:** **Defeitos críticos (`L5A-P0-213`):**
  1. **Downgrade forçado para `psk2` em hardware não-QCA (`L1088`):** enquanto o ramo QCA (`L1081-L1086`) preserva `sae*`/`psk2*`/`wpa*`/`ccmp*`, o ramo não-QCA (`L1088`) **sempre sobrescreve** `encryption=psk2`, destruindo WPA3 (`sae`/`sae-mixed`) em roteadores MediaTek Filogic/Qualcomm mac80211 e **quebrando rádios 6 GHz** (onde WPA2-PSK é proibido pelo `hostapd`)!
  2. **AP inacessível quando `$key` está vazio (`L1088`, `L1090`):** se `$key` for `""` (permitido por `ez-setup-save:L1443` e `ez-setup-apply:L1586`!), `uci set wireless.$section.encryption=psk2` + `uci set wireless.$section.key=` (que apaga `key` segundo `uci/list.c:L700-L706`) cria um AP WPA2-PSK **sem passphrase** e com `/var/run/hostapd-*.psk` vazio — nenhum cliente consegue conectar!
  3. **Sem validação interna de `$section` ou `$ssid`:** se chamada com `$key` contendo erro de validação por outro chamador, grava direto no UCI.
- **Confronto com upstream:**
  - `https://w1.fi/cgit/hostap/plain/src/ap/ap_config.c?h=hostap_2_11` (`L1207-L1226`): `hostapd_config_check_bss_6g()` rejeita explicitamente `WPA_KEY_MGMT_PSK` na banda de 6 GHz (*"Invalid AKM suite for 6 GHz"*) e exige `ieee80211w=2` + `WPA_PROTO_RSN` (`sae`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh` (`L715-L734`): com `auth_type=psk` e `key` vazio, nenhum `wpa_passphrase`/`wpa_psk` é escrito na config do `hostapd`.
  - `https://raw.githubusercontent.com/openwrt/uci/master/list.c` (`L700-L706`): `uci set opt=` com valor vazio aciona `uci_delete`.
- **Sugestão:** Preservar criptografia existente válida (`sae*`, `psk2*`, `wpa*`) em qualquer hardware (não só QCA), exigir `sae` em rádios `band='6g'`, e se `$key` estiver vazio não sobrescrever a senha/criptografia existente (ou usar `none` somente se explicitamente solicitado).
  - **Antes (`L1081-L1091`):**
    ```sh
    if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
        cur_enc="$(uci -q get "wireless.$section.encryption" 2>/dev/null || true)"
        case "$cur_enc" in
            sae*|psk2*|wpa*|ccmp*) ;;
            *) uci -q set "wireless.$section.encryption=psk2" ;;
        esac
    else
        uci -q set "wireless.$section.encryption=psk2"
    fi
    uci -q set "wireless.$section.key=$key"
    ```
  - **Depois:**
    ```sh
    local band
    band="$(uci -q get "wireless.$device.band" 2>/dev/null || true)"
    cur_enc="$(uci -q get "wireless.$section.encryption" 2>/dev/null || true)"
    if [ "$band" = "6g" ]; then
        case "$cur_enc" in sae|owe) ;; *) uci -q set "wireless.$section.encryption=sae" ;; esac
    else
        case "$cur_enc" in
            sae*|psk2*|wpa*|ccmp*) ;;
            *)
                if [ -n "$key" ]; then
                    uci -q set "wireless.$section.encryption=psk2"
                else
                    uci -q set "wireless.$section.encryption=none"
                fi
                ;;
        esac
    fi
    [ -n "$key" ] && uci -q set "wireless.$section.key=$key"
    ```
  - **Impacto:** Mantém compatibilidade WPA3 e 6 GHz em mac80211/Filogic e impede criação de AP `psk2` sem senha.

---

### 41. `ez_apply_guest_network()` (`root/usr/lib/ark/modules/ezsetup.sh:L1094-L1140`) — Nota: **C**
- **O que faz e papel arquitetural:** Provisiona ou desativa a infraestrutura UCI da rede de visitantes (bridge `br-guest`, interface estática `guest` em `192.168.20.1/24`, pool DHCP `dhcp.guest` e zona/regras de isolamento no firewall permitindo apenas WAN, DHCP e DNS).
- **Contrato / forma correta de chamar:** `ez_apply_guest_network <0|1> [ipaddr]`. Não faz `uci commit` (responsabilidade do chamador). Deve rodar sob `ark_mutation.lock`. Sem saída; retorna status do último `uci set`.
- **Chamadores reais e ordem:**
  - Internos em `ezsetup.sh`: `L1629,L1633,L1639,L1645`.
  - Externos em `root/usr/lib/ark/modules/wifi.sh`: `L752`, `L934`. Todos passam `1` ou `0` (sem `$2`).
- **Auditoria de engenharia:**
  - **Quebra em OpenWrt 19.07 (`L5A-P0-214`, `L1098-L1103`):** grava apenas `network.br_guest=device` + `network.guest.device='br-guest'`, sem `option type 'bridge'` / `option ifname` para `netifd` 19.07! Em roteadores OpenWrt 19.07 / QSDK (suportados pelo projeto), a interface `guest` sobe sem bridge e clientes visitantes não recebem DHCP!
  - **Colisão de sub-rede não checada (`L1105`):** usa `192.168.20.1/24` hardcoded sem verificar se `network.lan.ipaddr` ou `wan` já estão em `192.168.20.0/24` (o que quebraria o roteamento da LAN!).
  - **Desativação incompleta (`L1138`):** quando `$enabled != 1`, faz apenas `uci -q set dhcp.guest.ignore=1` — deixa `network.guest` ativa (consumindo IP/rota) e `firewall.guest_forwarding` ativa; além disso, se `dhcp.guest` nunca existiu, `uci -q set dhcp.guest.ignore=1` falha silenciosamente (`uci/list.c:L689`).
  - **Isolamento de segurança (ponto positivo):** `input=REJECT`, `forward=REJECT`, `output=ACCEPT`, `src=guest -> dest=wan`, regras restritas a UDP 68->67 e TCP/UDP 53 estão corretas para isolamento Guest->LAN e bloqueio de LuCI/SSH pelo gateway! (Atenção menor: `firewall.guest_dhcp` fixa `src_port=68`, `dest_port=67` — válido pela RFC 2131.)
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/netifd/openwrt-19.07/interface.c` (`L55`) comprova que `openwrt-19.07` `netifd` só possui `IFACE_ATTR_IFNAME` (`ifname`) e **não** reconhece `option device` em `config interface` (introduzido em 21.02, presente em `https://raw.githubusercontent.com/openwrt/netifd/master/interface.c` `L84`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/base-files/files/bin/config_generate` (`L75-L84`) mostra o formato legado (`option type 'bridge'`).
- **Sugestão:** Detectar 19.07/swconfig vs 21.02+ para definir `type='bridge'`/`bridge_empty='1'` (ou `config device`), validar conflito de sub-rede com `network.lan.ipaddr`, e desabilitar `network.guest.disabled=1` quando `enabled=0`.
  - **Antes (`L1098-L1106`, `L1137-L1139`):**
    ```sh
    uci -q set network.br_guest=device
    uci -q set network.br_guest.name='br-guest'
    uci -q set network.br_guest.type='bridge'
    uci -q set network.br_guest.bridge_empty='1'
    uci -q set network.guest=interface
    uci -q set network.guest.device='br-guest'
    uci -q set network.guest.proto=static
    uci -q set network.guest.ipaddr="${2:-192.168.20.1}"
    ...
    else
        uci -q set dhcp.guest.ignore=1
    fi
    ```
  - **Depois:**
    ```sh
    local guest_ip="${2:-192.168.20.1}" lan_ip
    lan_ip="$(uci -q get network.lan.ipaddr 2>/dev/null || true)"
    [ "$(ipv4_prefix24 "$lan_ip")" = "$(ipv4_prefix24 "$guest_ip")" ] && guest_ip="192.168.21.1"
    uci -q set network.guest=interface
    uci -q delete network.guest.disabled 2>/dev/null || true
    if is_fw3 && [ -z "$(uci -q get network.@device[0].name 2>/dev/null || true)" ]; then
        uci -q set network.guest.type='bridge'
        uci -q set network.guest.bridge_empty='1'
    else
        uci -q set network.br_guest=device
        uci -q set network.br_guest.name='br-guest'
        uci -q set network.br_guest.type='bridge'
        uci -q set network.br_guest.bridge_empty='1'
        uci -q set network.guest.device='br-guest'
    fi
    uci -q set network.guest.proto=static
    uci -q set "network.guest.ipaddr=$guest_ip"
    ...
    else
        uci -q get dhcp.guest >/dev/null 2>&1 && uci -q set dhcp.guest.ignore=1
        uci -q get network.guest >/dev/null 2>&1 && uci -q set network.guest.disabled=1
    fi
    ```
  - **Impacto:** Restaura funcionamento da rede de visitantes em OpenWrt 19.07 e evita colisão de sub-rede com a LAN.

---

### 42. `ez_apply_guest_limit()` (`root/usr/lib/ark/modules/ezsetup.sh:L1142-L1157`) — Nota: **C**
- **O que faz e papel arquitetural:** Grava na configuração UCI `qos_equipe.guest` os limites de banda (upload e download em kbps) da rede de visitantes.
- **Contrato / forma correta de chamar:** `ez_apply_guest_limit <0|1> <upload_kbps> [download_kbps]`. Requer `sqm.sh` (`ensure_qos_equipe`) e `validation.sh` (`valid_uint_range`). Não faz `uci commit`. Retorna `0` (sucesso) ou `1` (faixa inválida).
- **Chamadores reais e ordem:**
  - Interno em `ezsetup.sh:L1763-L1764` (`ez-setup-apply`).
  - **Chamador externo com erro de contrato (`L5A-P0-216`):** `root/usr/lib/ark/modules/wifi.sh:L902` chama `ez_apply_guest_limit 1 "${guest_upload:-0}" "${guest_download:-0}"` **sem checar o exit code**! Quando o usuário define apenas download (deixando upload vazio/`0` = ilimitado), `valid_uint_range 0 128 100000` (`L1147`) retorna `1`, a gravação falha silenciosamente e `wifi.sh` prossegue imprimindo `ok`!
- **Auditoria de engenharia:** **Inconsistência de contrato (`L5A-P0-216`):**
  1. `ez-setup-save` (`L1450-L1451`) valida `guest_upload_kbps` e `guest_download_kbps` com `valid_sqm_rate` (`0..100000000`), aceitando `0` (ilimitado) e valores `> 100000` (ex.: `200000` = 200 Mbps). Porém `ez_apply_guest_limit` (`L1147-L1148`) exige `upload` em `128..100000` e `download` em `0..100000`! Se o usuário salvar `guest_upload_kbps=0` ou `150000` no EZ Setup, `ez-setup-save` aprova e `ez-setup-apply` **aborta no Passo 6** depois de já ter alterado Wi-Fi e WAN!
  2. `apply_guest_tc_limit()` (`sqm.sh:L1354-L1364`) já trata `upload=0` e `download=0` como "sem limite naquela direção", logo proibir `upload=0` em `L1147` é artificial e incoerente com `sqm.sh`.
- **Confronto com upstream:** `tc qdisc replace ... tbf rate` e `tc filter ... police rate` aceitam taxas até Gbps em kernels Linux 5.4/6.6/6.12; o teto arbitrário de `100000` kbps (100 Mbps) é restritivo em conexões fibra gigabit modernas.
- **Sugestão:** Alinhar validação com `valid_uint_range 0 10000000` (permitindo `0` = ilimitado se a outra direção for `> 0`, ou rejeitando apenas quando ambos forem `0` com `enabled=1`) e validar igualmente em `ez-setup-save`.
  - **Antes (`L1146-L1149`):**
    ```sh
    if [ "$enabled" = 1 ]; then
        valid_uint_range "$upload" 128 100000 || return 1
        valid_uint_range "$download" 0 100000 || return 1
    ```
  - **Depois:**
    ```sh
    if [ "$enabled" = 1 ]; then
        valid_uint_range "$upload" 0 10000000 || return 1
        valid_uint_range "$download" 0 10000000 || return 1
        [ "$upload" -eq 0 ] || [ "$upload" -ge 128 ] || return 1
        [ "$download" -eq 0 ] || [ "$download" -ge 128 ] || return 1
        [ "$upload" -gt 0 ] || [ "$download" -gt 0 ] || return 1
    ```
  - **Impacto:** Elimina falha tardia no Passo 6 do EZ Setup, corrige falha silenciosa em `wifi.sh:L902` e suporta limites > 100 Mbps.

---

### 43. `feature_json()` (`root/usr/lib/ark/modules/ezsetup.sh:L1159-L1407`) — Nota: **C**
- **O que faz e papel arquitetural:** Serializa em fragmento JSON (`"<key>":{...}`) o estado detalhado (instalado, ativo, oculto, `user_disabled`, `user_removed`, instalável, razão e telemetria específica) de cada recurso do painel, com ramos especializados para `ark`, `zram`, `adblock`, `speedtest`, `speedify`, `zerotier`, `wireguard` e um ramo genérico.
- **Contrato / forma correta de chamar:** `feature_json <key> <package> <installable_bool> [reason]`. Requer `common.sh` (`installed`, `hidden`, `bool`, `json_escape`), `adblock.sh`, `devices.sh`, `speedify.sh`, `vpn.sh`, e a variável global `has_native_hw_queues` definida em `features_payload()` (`L1953`). Sem lock. Imprime fragmento JSON sem vírgula final; retorna `0`.
- **Chamadores reais e ordem:** `ezsetup.sh:L2066-L2088` (`features_payload`). Nota de contrato: na `L2078` é chamada como `feature_json custom_qos custom_qos false` (passando `custom_qos` como nome de pacote fictício), e na `L2086` como `feature_json zram kmod-zram true` (sem `$4`, ok).
- **Auditoria de engenharia:** **Múltiplos defeitos de robustez, escopo e JSON (`L5A-P1-205`, `L5A-P2-201`, `L5A-P2-202`):**
  1. **Vazamento de variáveis globais (`L1166`, `L1254`, `L1334`, `L1379`):** `package`, `active`, `ip` e `wg_bin` **não** estão declaradas em `local` (`L1160-L1165`)!
  2. **JSON quebrado quando `speedify_cli` devolve saída vazia ou erro em stdout (`L1275-L1276`, `L1305`):** `adapters_json="$("$cli" -s show adapters 2>/dev/null || printf '[]')"` — se `$cli` retornar `0` com stdout vazio ou mensagem de texto simples (não-JSON), `"adapters":%s,"settings":%s` emite **JSON inválido** (`"adapters":,"settings":...`) quebrando o carregamento inteiro do painel!
  3. **Erro aritmético em `zram` (`L1175-L1176`, `L1209`, `L1216`):** `local mem_total_kb="$(awk ... || echo 262144)"` (SC2155 — além de mascarar rc, se `/proc/meminfo` não casar `MemTotal:`, `awk` sai `0` com stdout vazio, `|| echo 262144` **não executa**, e `$((mem_total_kb / 1024))` gera erro de sintaxe!). Idem para `swappiness` em `%d` (`L1216`) se `sysctl` retornar vazio.
  4. **Bug multi-peer em `wireguard` client (`L1381-L1384`):** `client_hs="$("$wg_bin" show wgclient latest-handshakes 2>/dev/null | awk '{print $2}' || true)"` — se `wgclient` tiver mais de 1 peer, `$client_hs` contém múltiplas linhas e `[ "$client_hs" -gt 0 ]` falha com erro de expressão inteira!
  5. **Contraste de `speedtest` (`L1228-L1246` vs `L244`):** `feature_json speedtest` reporta `installed: false` quando falta `speedtest-go`, mas `feature-install speedtest` (`L2451`) usa `feature_active speedtest` (`L244`), que retorna `true` por causa de `wget` — ciclo quebrado no botão "Instalar Speedtest" (`L5A-P0-212`).
  6. **Strings PT-BR hardcoded (`L1291`, `L1295`, `L5A-P2-202`)** e dependência implícita na variável não declarada `has_native_hw_queues` (`L1405`, vinda de `features_payload`).
  7. **Falta de `json_escape` no ramo genérico (`L1401-L1403`):** `$key` e `$package` são interpolados sem escape (mitigado por virem de literais internos).
- **Confronto com upstream:** `wg show <iface> latest-handshakes` imprime uma linha `<pubkey>\t<epoch>` por peer (WireGuard `wg(8)`). Em OpenWrt (`https://openwrt.org/docs/guide-user/additional-software/managing_packages`), `apk list -I` (`L1189`) lista todos os pacotes instalados com formato `<nome>-<versao>` (fork pesado; `apk info -e kmod-zram` é O(1) e exato!).
- **Sugestão:** Declarar todas as variáveis em `local`, validar JSON de `adapters_json`/`settings_json` antes de interpolar, usar `apk info -e kmod-zram`, extrair o maior handshake em `wgclient` com `awk` e proteger aritmética em `zram`.
  - **Antes (`L1160`, `L1175-L1176`, `L1189`, `L1275-L1276`, `L1381-L1384`):**
    ```sh
    local key enabled concealed ...
    key="$1" package="$2" installable="$3" reason="$4"
    ...
    local mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 262144)"
    local mem_total_mb=$((mem_total_kb / 1024))
    ...
    apk list -I 2>/dev/null | grep -q kmod-zram
    ...
    $runtime && [ -n "$cli" ] && adapters_json="$("$cli" -s show adapters 2>/dev/null || printf '[]')"
    [ -n "$settings_out" ] && settings_json="$settings_out"
    ...
    client_hs="$("$wg_bin" show wgclient latest-handshakes 2>/dev/null | awk '{print $2}' || true)"
    ```
  - **Depois:**
    ```sh
    local key package active ip wg_bin enabled concealed ...
    key="$1" package="$2" installable="$3" reason="$4"
    ...
    local mem_total_kb mem_total_mb
    mem_total_kb="$(ark_mem_total_kb)"
    [ "$mem_total_kb" -gt 0 ] || mem_total_kb=262144
    mem_total_mb=$((mem_total_kb / 1024))
    ...
    apk info -e kmod-zram >/dev/null 2>&1
    ...
    if $runtime && [ -n "$cli" ]; then
        adapters_json="$("$cli" -s show adapters 2>/dev/null || true)"
        printf '%s' "$adapters_json" | jsonfilter -e '@' >/dev/null 2>&1 || adapters_json='[]'
    fi
    if [ -n "$settings_out" ] && printf '%s' "$settings_out" | jsonfilter -e '@' >/dev/null 2>&1; then
        settings_json="$settings_out"
    fi
    ...
    client_hs="$("$wg_bin" show wgclient latest-handshakes 2>/dev/null | awk 'BEGIN{m=0} $2+0>m{m=$2+0} END{print m}')"
    ```
  - **Impacto:** Impede quebra de JSON do dashboard por saída anômala do `speedify_cli`, corrige `wgclient` multi-peer, elimina globais vazadas e reduz forks no `zram`.

---

### 44. `handle_ezsetup()` (`root/usr/lib/ark/modules/ezsetup.sh:L1409-L2855`) — Nota: **D**
- **O que faz e papel arquitetural:** Dispatcher monolítico de 1.447 linhas que trata todas as 37 ações RPC/CLI do domínio EZ Setup, Gerenciador de Recursos, Self-Update/Manual-Update, Limpeza de Flash, Perfis Operacionais, Aparência/Tema/Idioma e Estado dos Cards.
- **Contrato / forma correta de chamar:** `handle_ezsetup <action> [args...]`. Requer `common.sh`, `logging.sh`, `validation.sh` e os 10 módulos carregados no preâmbulo (`L10-L22`). Ações de escrita exigem `ark_mutation.lock` (adquirido em `root/usr/sbin/equipe-dashboard-control:L271-L278`); ações de leitura devem constar em `ark_is_readonly_action()` (`common.sh:L3442`). Saída: JSON ou `ok`/`started`/`running`/`installed`/`done`/`error`/`idle` em stdout; erros em stderr; exit codes `0`, `1`, `2`, `3`, `4`, `5`, `6`.
- **Chamadores reais e ordem:** Único ponto de entrada em produção: `root/usr/sbin/equipe-dashboard-control:L326-L329` (`ez-setup-*|features|feature-*|self-update-*|manual-update-*|cleanup-*|theme|language|title|profile|appearance|card-state-*|post-upgrade-hygiene`), acionado via LuCI `fs.exec` (ACL em `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L46` e `ark-theme.json:L11`) e scripts de boot (`root/etc/uci-defaults/99-ark-router-theme:L73`).
- **Auditoria de engenharia (visão estrutural da função):**
  - **Ausência de ramo default `*)` (`L5A-P1-208`, `L2853-L2854`):** qualquer subcomando que case com os wildcards de `equipe-dashboard-control:L326` (por exemplo `self-update-apply` e `manual-update-apply`, que aparecem na regex de `src/core/formatters.js:L298`, ou qualquer typo `feature-*`/`ez-setup-*`) cai fora do `case` e retorna **exit 0 silencioso**!
  - **Uso de `exit` em vez de `return` (`L5A-P1-208`):** dezenas de chamadas `exit 0/1/2/3/5` dentro da função matam o processo chamador se `ezsetup.sh` for carregado via `source` direto (no `equipe-dashboard-control`, o `trap 'ark_release_mutation_lock' EXIT` em `L276` mitiga vazamento de lock, mas quebra reutilização modular).
  - **Zero declarações `local` no corpo de 1.447 linhas:** dezenas de variáveis de trabalho e credenciais temporárias (como `state`, `start`, `key`, `value`, `main_key`, `wan1_pass`, `adm_pass`, `target`, `status` e `log`) vazam no escopo global da shell.
  - **Falta de isolamento de lock em polling (`L5A-P1-207`, `L5A-P1-208`):** `ez-setup-install-stage`, `feature-install-missing-stage`, e `profile`/`feature-dev-mode`/`feature-menu-policy` sem `$2` não casam em `ark_is_readonly_action()` (`common.sh:L3464-L3472`), adquirindo `ark_mutation.lock` e invalidando caches a cada chamada de leitura!
  - **Vulnerabilidades críticas nas ações individuais:** Path Traversal em `theme` (`L5A-P0-205`), RCE HTTP sem TLS em `feature-install irqbalance` (`L5A-P0-204`), fail-open SHA-256 em `self-update-start` (`L5A-P0-202`), vazamento de segredos em `/tmp/ark-features.cache` e backup EZ Setup (`L5A-P0-206`, `L5A-P0-207`), validação fraca em `wan2_port` (`L5A-P0-208`), bugs de ordem UCI/serviços em `ez-setup-apply` (`L5A-P0-209`, `L5A-P0-210`) — detalhados individualmente nas 37 sub-fichas abaixo.
- **Confronto com upstream:** Verificado individualmente por sub-ficha contra `uci`, `netifd`, `hostapd`, `dnsmasq`, `sqm-scripts`, `mwan3`, `apk-tools`, `opkg-lede`, `sysupgrade` e `luci`.
- **Sugestão (estrutural):** Adicionar `*) echo "Subcomando ezsetup desconhecido: $1" >&2; return 1 ;;`, substituir `exit` por `return` nos caminhos síncronos, fragmentar os 37 blocos em funções menores por domínio (Wizard, Self-Update, Features, UI/Theme) e registrar `*-stage` e consultas sem `$2` em `ark_is_readonly_action()`.
  - **Antes (`L2853-L2855`):**
    ```sh
    		;;
    	esac
    }
    ```
  - **Depois:**
    ```sh
    		;;
    	*)
    		echo "Acao ezsetup desconhecida: $1" >&2
    		return 1
    		;;
    	esac
    }
    ```
  - **Impacto:** Elimina falso positivo `exit 0` para ações inexistentes e reduz acoplamento/escopo global.

#### Sub-ficha 44.1: Ação `ez-setup-status` (`L1411-L1413`) — Nota: **B**
- **O que faz e papel arquitetural:** Retorna o JSON de estado atual/rascunho do EZ Setup delegando para `ez_json`.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-status` (read-only via `*-status` em `common.sh:L3464`). Chamador real: `src/modules/ezsetup.js:L4`.
- **Auditoria / Upstream:** Sem erros próprios no dispatch, mas herda integralmente os defeitos de `ez_json()` (`L5A-P0-207` — exposição de chaves Wi-Fi e senhas PPPoE em plaintext; fallback errado de `cur_guest_key` em `@wifi-iface[1]`).
- **Sugestão:** Corrigir `ez_json()` conforme ficha #38.
  - **Antes (`L1412`):** `ez_json` (expondo segredos).
  - **Depois:** `ez_json` mascarando senhas (`*_has_password: true/false`).
  - **Impacto:** Elimina tráfego de credenciais em texto claro na abertura do assistente.

#### Sub-ficha 44.2: Ação `ez-setup-reset` (`L1414-L1418`) — Nota: **S**
- **O que faz e papel arquitetural:** Apaga a seção `equipe_dashboard.setup`, faz commit e imprime `ok`.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-reset` (sob `ark_mutation.lock`). Chamador real: `src/modules/ezsetup.js:L713`.
- **Auditoria / Upstream:** POSIX limpo, idempotente (`uci -q delete` quando a seção já não existe não falha o commit em `uci/cli.c`), remove inclusive credenciais temporárias de rascunho. Sem defeitos.

#### Sub-ficha 44.3: Ação `ez-setup-save` (`L1419-L1513`) — Nota: **D**
- **O que faz e papel arquitetural:** Recebe pares `chave=valor` do formulário EZ Setup, valida cada campo, grava em `equipe_dashboard.setup` com `state=draft`/`applied_step=0`, commita e devolve `ez_json`.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-save k1=v1 k2=v2 ...` (sob `ark_mutation.lock`). Chamador real: `src/modules/ezsetup.js:L548-L608`.
- **Auditoria de engenharia:**
  - **Validação fraca em `wan2_port` (`L5A-P0-208`, `L1490-L1491`):** `case "$value" in lan[0-9]*|eth[0-9]*) ;;` aceita `lan1;reboot`, `eth0/../../x` ou qualquer sufixo arbitrário após o primeiro dígito!
  - **Exposição de credenciais em `argv` e em Flash `0644` (`L5A-P0-207`, `L1442-L1479`, `L1509-L1511`):** recebe `admin_password`, `wan1_password`, `wan2_password`, `main_key`, `guest_key` via linha de comando (visíveis em `/proc/<pid>/cmdline` para processos locais) e grava `equipe_dashboard` **sem `chmod 600`**!
  - **Inconsistência de faixa com `ez_apply_guest_limit` (`L5A-P0-216`, `L1450-L1451`):** valida `guest_download_kbps`/`guest_upload_kbps` com `valid_sqm_rate` (`0..100000000`), permitindo valores que derrubam `ez-setup-apply` no Passo 6 (`128..100000`).
  - **Expansão de glob sem proteção (`L5A-P1-209`, `L1463`, `L1485`, `L1501`, `L1506`):** `for server in $val` e `for module in $value` sem `set -f` sofrem pathname expansion caso `$value` contenha `*`/`?`/`[...]`.
  - **Idioma dessincronizado (`L5A-P1-209`, `L1429-L1433`):** altera `equipe_dashboard.main.language` sem sincronizar `luci.main.lang` nem limpar `/tmp/luci-indexcache` (divergindo da ação `language` em `L2324-L2340`).
  - **Higiene POSIX (`L5A-P2-201`, `L1461`, `L1483`, `L1499`):** `tr ',;\t' '  '` tem 3 caracteres em string1 e apenas 2 em string2 (comportamento não especificado em POSIX `tr`); além disso, `L1461`/`L1483` usam `\t` enquanto `L1499` usa TAB literal.
  - **Par sem `=`:** `key="${pair%%=*}"; value="${pair#*=}"` rejeita corretamente strings sem `=` no ramo `*)`.
- **Confronto com upstream:** `https://openwrt.org/docs/guide-user/base-system/uci` confirma que `uci set cfg.sec.opt=val` recebe o valor literal (sem expansão shell, seguro contra injeção de comandos no próprio `uci`), mas `/etc/config/equipe_dashboard` herda `0644` se `chmod 600` não for aplicado após `uci commit`.
- **Sugestão:** Restringir `wan2_port` via regex estrita `^(lan|eth)[0-9]+(\.[0-9]+)?$`, proteger globbing com `set -f`, aplicar `chmod 600 /etc/config/equipe_dashboard` após commit, alinhar faixa de `guest_*_kbps`, corrigir `tr` para 3 espaços e (arquiteturalmente) migrar senhas para envio via stdin JSON em vez de `argv`.
  - **Antes (`L1461`, `L1490-L1491`, `L1505-L1506`, `L1511`):**
    ```sh
    val="$(printf '%s' "$value" | tr ',;\t' '  ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')"
    ...
    wan2_port)
        case "$value" in lan[0-9]*|eth[0-9]*) ;; *) echo 'Porta WAN2 invalida' >&2; exit 2 ;; esac ;;
    ...
    for module in $value; do feature_package "$module" >/dev/null || { echo "Modulo invalido: $module" >&2; exit 2; }; done ;;
    ...
    uci commit equipe_dashboard
    ```
  - **Depois:**
    ```sh
    val="$(printf '%s' "$value" | tr ',;\t' '   ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')"
    ...
    wan2_port)
        printf '%s' "$value" | grep -Eq '^(lan|eth)[0-9]+(\.[0-9]+)?$' || { echo 'Porta WAN2 invalida' >&2; return 2; } ;;
    ...
    set -f
    for module in $value; do feature_package "$module" >/dev/null || { set +f; echo "Modulo invalido: $module" >&2; return 2; }; done
    set +f ;;
    ...
    uci commit equipe_dashboard
    chmod 600 "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
    ```
  - **Impacto:** Bloqueia injeção via `wan2_port`, fecha janela `0644` de senhas em Flash e evita globbing arbitrário.

#### Sub-ficha 44.4: Ação `ez-setup-apply` (`L1514-L1794`) — Nota: **D**
- **O que faz e papel arquitetural:** Executa em 7 etapas retomáveis (`applied_step` 1..7) o provisionamento completo do roteador: (1) backup, (2) senha de admin/título/WPS/país, (3) IPv6 e DNS, (4) Wi-Fi principal e visitantes (QCA e não-QCA), (5) WAN1/WAN2/modem/MTU/firewall/mwan3, (6) SQM e limite visitantes, (7) reinício coordenado de serviços e limpeza de senhas temporárias.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-apply` (sob `ark_mutation.lock`). Chamador real: `src/modules/ezsetup.js:L645`.
- **Auditoria de engenharia (achados graves comprovados por passo):**
  - **Passo 1 (`L1518-L1521`, `L5A-P0-207`):** `ez_backup` copia `/etc/config/equipe_dashboard` (contendo `admin_password`, `wan1_password`, `wan2_password`, `main_key` em plaintext!) para `/tmp/ark-router-ezsetup-backup-*.tar.gz` **sem `umask 077`/`chmod 600`** antes de qualquer limpeza!
  - **Passo 2 (`L1522-L1556`, `L5A-P1-209`):** `printf '%s\n%s\n' "$adm_pass" "$adm_pass" | passwd root >/dev/null 2>&1 || true` engole erro de `passwd` e apaga `admin_password` mesmo se a troca falhou.
  - **Passo 3 (`L1557-L1576`, `L5A-P1-209`):** sobrescreve `dhcp.@dnsmasq[0].noresolv` e apaga `dhcp.@dnsmasq[0].server` sem preservar configuração anterior (`saved_*`), destruindo forwarders customizados/DoH/AdGuardHome; `for server in $servers` sem `set -f`.
  - **Passo 4 (`L1577-L1653`, `L5A-P0-213`, `L5A-P0-214`):**
    1. `L1591`: senha padrão fraca e fixa `"visitante1234"` se visitante ativado sem senha.
    2. `L1643-L1644`: quando visitante está desativado em hardware não-QCA, grava `"${guest_key:-$main_key}"` em `guest_radio0`/`guest_radio1`, **copiando a senha da rede LAN principal para as seções de visitantes**!
    3. `L1636-L1646`: hardware não-QCA ignora `radio6` (6 GHz), ao contrário do ramo QCA (`L1619-L1623`), e herda downgrade para `psk2` de `ez_apply_wifi_iface`.
  - **Passo 5 (`L1654-L1745`, `L5A-P0-209`, `L5A-P1-209`, `L5A-P2-201`):**
    1. `L1695-L1696`: `uci -q set "network.wan2.device=$wan2_port"` e `ifname` executam **antes** de `apply_wan_proto` (`network.sh:L66`) criar a seção `network.wan2=interface` — falha silenciosa em `uci/list.c:L689` na primeira criação de WAN2!
    2. `L1711`: `[ -n "$zone" ] && firewall_zone_has_network "$zone" wan2 || uci -q add_list "firewall.$zone.network=wan2"` — erro de precedência `&& ||`: se `$zone` estiver vazio, executa `uci add_list firewall..network=wan2`!
    3. `L1666,L1668,L1697,L1698`: códigos de erro de `apply_wan_proto` e `apply_wan_modem_access` são ignorados.
    4. `L1670,L1700`: operador POSIX obsoleto `[ ... -a ... ]` (SC2166).
  - **Passo 6 (`L1746-L1768`, `L5A-P0-210`, `L5A-P0-216`):**
    1. `L1753`: `ensure_sqm_section "$section" "$([ "$iface" = wan2 ] && printf '%s' "$(ez_get wan2_port lan1)" || printf wan)"` passa o nome lógico UCI `wan` (ou a porta física sem prefixo `pppoe-`) em vez do Linux netdev real (`pppoe-wan`, `eth0`, `eth0.2`)!
    2. `L1766`: `apply_guest_tc_limit` roda **antes** do Passo 7 (`/etc/init.d/network reload` em `L1770`) — quando a rede visitante acabou de ser criada no Passo 4, `br-guest` ainda não existe no kernel, fazendo `apply_guest_tc_limit` (`sqm.sh:L1347`) falhar silenciosamente!
  - **Passo 7 e pós-aplicação (`L1769-L1793`, `L5A-P0-210`, `L5A-P0-207`):**
    1. `/etc/init.d/network reload` (`L1770`) é assíncrono (`ubus call network reload`) e `sleep 1` é insuficiente para PPPoE subir antes de `sqm restart` (`L1774`) e `mwan3 restart` (`L1777`).
    2. `L1777`: `/etc/init.d/mwan3 restart` roda **incondicionalmente** mesmo quando `wan2_enabled=0` (single-WAN) ou `mwan3` tem `user_disabled=1`, iniciando `mwan3rtmon` e regras de roteamento indevidamente! Analogamente `L1774` reinicia `sqm` mesmo se `sqm_enabled=0` / `user_disabled=1`.
    3. `L1789-L1792`: nunca apaga `main_key`/`main_key_2g`/`main_key_5g`/`guest_key` de `equipe_dashboard.setup`, e não aplica `chmod 600` em `/etc/config/wireless`.
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/uci/master/list.c` (`L689`): `UCI_ASSERT(ctx, ptr->s || (!ptr->option && ptr->section))` prova a falha em `network.wan2.device` antes de `network.wan2=interface`.
  - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/start-sqm` (`L37-L40`): exige `/sys/class/net/${IFACE}` existente.
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/network` (`L32`): `reload_service` chama `ubus call network reload` de forma assíncrona.
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3` (`L28-L45`): `start_service` ativa `mwan3rtmon` e regras mesmo sem `wan2`.
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init` (`L991`, `L1107-L1112`): `noresolv=1` ignora `/tmp/resolv.conf.d/resolv.conf.auto`.
- **Sugestão:** Corrigir ordem de criação de `network.wan2`, corrigir precedência `if [ -n "$zone" ]`, resolver netdev real para SQM, mover `apply_guest_tc_limit` para após `network reload` (aguardando `br-guest`), condicionar `mwan3`/`sqm` restart ao estado habilitado, proteger `ez_backup` com `umask 077` e limpar todas as chaves de `setup`.
  - **Antes (`L1643-L1644`, `L1695-L1697`, `L1711`, `L1753`, `L1766`, `L1774-L1777`):**
    ```sh
    [ -n "$radio2" ] && ez_apply_wifi_iface guest_radio0 "$radio2" guest "$guest2" "${guest_key:-$main_key}" 1
    ...
    uci -q set "network.wan2.device=$wan2_port"
    uci -q set "network.wan2.ifname=$wan2_port"
    apply_wan_proto wan2 "$wan2_proto" ...
    ...
    [ -n "$zone" ] && firewall_zone_has_network "$zone" wan2 || uci -q add_list "firewall.$zone.network=wan2"
    ...
    ensure_sqm_section "$section" "$([ "$iface" = wan2 ] && printf '%s' "$(ez_get wan2_port lan1)" || printf wan)"
    ...
    apply_guest_tc_limit >/dev/null 2>&1 || true
    ...
    [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
    ...
    [ -x /etc/init.d/mwan3 ] && /etc/init.d/mwan3 restart >/dev/null 2>&1 || true
    ```
  - **Depois:**
    ```sh
    # Nao copiar main_key para guest desativado:
    [ -n "$radio2" ] && [ -n "$guest_key" ] && ez_apply_wifi_iface guest_radio0 "$radio2" guest "$guest2" "$guest_key" 1
    ...
    # Criar secao network.wan2 antes de atribuir device/ifname e checar retorno:
    uci -q set network.wan2=interface
    uci -q set "network.wan2.device=$wan2_port"
    uci -q set "network.wan2.ifname=$wan2_port"
    apply_wan_proto wan2 "$wan2_proto" "$wan2_user" "$wan2_pass" "$wan2_ip" "$wan2_mask" "$wan2_gw" "$wan2_dns" "$wan2_mac" || return $?
    ...
    if [ -n "$zone" ] && ! firewall_zone_has_network "$zone" wan2; then
        uci -q add_list "firewall.$zone.network=wan2"
    fi
    ...
    # Resolver netdev real (pppoe-<iface> ou device fisico):
    sqm_proto="$(uci -q get "network.$iface.proto" 2>/dev/null || echo dhcp)"
    if [ "$sqm_proto" = pppoe ]; then
        sqm_dev="pppoe-$iface"
    else
        sqm_dev="$(uci -q get "network.$iface.device" 2>/dev/null || uci -q get "network.$iface.ifname" 2>/dev/null || printf '%s' "$iface")"
    fi
    ensure_sqm_section "$section" "$sqm_dev"
    ...
    # No Passo 7, apos network reload, aguardar br-guest e so entao aplicar tc; reiniciar sqm/mwan3 apenas se ativos:
    /etc/init.d/network reload >/dev/null 2>&1 || true
    sleep 2
    apply_guest_tc_limit >/dev/null 2>&1 || true
    /etc/init.d/firewall restart >/dev/null 2>&1 || true
    /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
    if [ -x /etc/init.d/sqm ] && feature_active sqm; then
        /etc/init.d/sqm restart >/dev/null 2>&1 || true
    fi
    if [ -x /etc/init.d/mwan3 ] && [ "$(ez_get wan2_enabled 0)" = 1 ] && [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null)" != 1 ]; then
        /etc/init.d/mwan3 restart >/dev/null 2>&1 || true
    fi
    # Apagar tambem main_key/guest_key de setup e proteger wireless com chmod 600
    ```
  - **Impacto:** Corrige criação de WAN2, SQM em PPPoE/eth0, limite TC de visitantes na 1ª aplicação, bloqueia subida indevida do `mwan3` em single-WAN e elimina vazamentos de senha.

#### Sub-ficha 44.5: Ação `ez-setup-install-modules` (`L1795-L1844`) — Nota: **C**
- **O que faz e papel arquitetural:** Instala em background os módulos salvos em `equipe_dashboard.setup.install_modules`, atualizando arquivos de status/progresso/log em `/tmp/ark-ezsetup-modules.*`.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-install-modules` (inicia sob `ark_mutation.lock`, mas o subshell em background corre fora do lock). Chamador real: `src/modules/ezsetup.js:L687`.
- **Auditoria de engenharia (`L5A-P1-207`, `L5A-P1-209`, `L5A-P2-201`):**
  1. **TOCTOU e travamento permanente (`L1798`, `L1806`):** não grava arquivo `.pid` (ao contrário de `feature-install`), logo se o processo morrer por OOM/`SIGKILL`, `"running"` em `$status` trava futuras instalações até reboot.
  2. **Sem `ark_ensure_working_distfeeds` (`L1814`):** em OpenWrt 19.07/QSDK, `opkg update` falha com HTTP 503 em `downloads.openwrt.org` sem chamar `ark_ensure_working_distfeeds`.
  3. **Sem `upnp` `fw4` awareness (`L1827-L1828`):** instala apenas `luci-app-upnp` sem especificar `miniupnpd-nftables` em `fw4` (ao contrário de `feature-install:L2535-L2540`).
  4. **Globbing em `for key in $modules` (`L1816`)** sem `set -f`, e `stage_file` sobrescrito sem `mv` atômico (o poll pode ler JSON truncado), além de `echo done` sem aspas (`L1801`, `L1836`, SC1010) e `</dev/null` ausente no subshell em background (`L1842`).
  5. **Limpeza de cache:** esquece de apagar `/tmp/ark-features.cache` ao concluir!
  6. **Ponto positivo (`L1830-L1833`):** para e desativa `mwan3` após instalar para impedir blackhole em roteador single-WAN.
- **Confronto com upstream:** Em OpenWrt 24.10 (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-upnp/Makefile` L10), `luci-app-upnp` depende de `+miniupnpd` (virtual provido por `-iptables` ou `-nftables`).
- **Sugestão:** Adicionar `.pid` com verificação `kill -0`, `mv` atômico para `$stage_file`, `ark_ensure_working_distfeeds`, `miniupnpd-nftables` em `fw4`, `rm -f /tmp/ark-features.cache` e `</dev/null`.
  - **Antes (`L1798`, `L1813-L1816`, `L1842`):**
    ```sh
    [ "$(cat "$status" 2>/dev/null)" != running ] || { echo running; exit 0; }
    ...
    else opkg update || ok=0
    fi
    for key in $modules; do
    ...
    ) >"$log" 2>&1 &
    ```
  - **Depois:**
    ```sh
    pid_file="/tmp/ark-ezsetup-modules.pid"
    if [ "$(cat "$status" 2>/dev/null)" = running ] && [ -f "$pid_file" ] && kill -0 "$(cat "$pid_file" 2>/dev/null)" 2>/dev/null; then
        echo running; return 0
    fi
    ...
    else ark_ensure_working_distfeeds 2>/dev/null || true; opkg update || ok=0
    fi
    set -f
    for key in $modules; do
    ...
        rm -f "$pid_file" /tmp/ark-features.cache 2>/dev/null || true
    ) </dev/null >"$log" 2>&1 &
    echo $! > "$pid_file"
    ```
  - **Impacto:** Elimina deadlock pós-crash, suporta 19.07 QSDK e evita leitura de JSON truncado durante polling.

#### Sub-ficha 44.6: Ação `ez-setup-install-status` (`L1845-L1847`) — Nota: **B**
- **O que faz e papel arquitetural:** Retorna o status atual da instalação de módulos do EZ Setup (`idle`, `running`, `done`, `error`).
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-install-status` (read-only via `*-status`). Chamador real: `src/modules/ezsetup.js:L674,L699`.
- **Auditoria / Upstream:** Diferentemente de `feature-install-status` (`L2600-L2610`), não verifica se o processo em background ainda está vivo (`pid_file`), portanto reporta `running` eternamente caso o worker morra inesperadamente (`L5A-P1-207`).
- **Sugestão:** Checar `kill -0` no `/tmp/ark-ezsetup-modules.pid` quando o status for `running`, marcando `error` se o PID morreu.
  - **Antes (`L1846`):** `cat /tmp/ark-ezsetup-modules.status 2>/dev/null || echo idle`
  - **Depois:** Reutilizar a lógica de liveness check com `.pid` adotada em `feature-install-status`.
  - **Impacto:** Evita spinner infinito no EZ Setup em caso de OOM/crash.

#### Sub-ficha 44.7: Ação `ez-setup-install-log` (`L1848-L1850`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o log de saída da instalação de módulos do EZ Setup.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-install-log` (read-only via `*-log`). Chamador real: `src/modules/ezsetup.js:L673,L698`.
- **Auditoria / Upstream:** Simples e seguro (`cat /tmp/ark-ezsetup-modules.log 2>/dev/null`). Melhoria menor: limitar saída com `tail -n 200` ou `tail -c 32768` para evitar retorno gigante via `ubus`/JSON RPC caso `apk`/`opkg` gere milhares de linhas.
- **Sugestão:** Usar `tail -c 32768 /tmp/ark-ezsetup-modules.log 2>/dev/null || true`.
  - **Antes (`L1849`):** `cat /tmp/ark-ezsetup-modules.log 2>/dev/null`
  - **Depois:** `tail -c 32768 /tmp/ark-ezsetup-modules.log 2>/dev/null || true`
  - **Impacto:** Evita estouro de payload `rpcd`/ubus em instalações grandes.

#### Sub-ficha 44.8: Ação `ez-setup-install-stage` (`L1851-L1853`) — Nota: **B**
- **O que faz e papel arquitetural:** Retorna o JSON de estágio/percentual de progresso da instalação de módulos do EZ Setup.
- **Contrato / chamadores:** `equipe-dashboard-control ez-setup-install-stage`. Chamador real: `src/modules/ezsetup.js:L672,L697`.
- **Auditoria / Upstream (`L5A-P1-207`):** O corpo em si é limpo, **porém `ez-setup-install-stage` NÃO está na lista `ark_is_readonly_action()` (`common.sh:L3464`)**! Como o frontend faz polling a cada 1–2s, cada poll adquire `ark_mutation.lock`, bloqueia outras operações do usuário e chama `ark_invalidate_caches()` ao sair (`common.sh:L3538`)!
- **Sugestão:** Incluir `*-stage` no padrão de `ark_is_readonly_action()` em `common.sh:L3464` (e garantir `mv` atômico na escrita em `ez-setup-install-modules`).
  - **Antes (`common.sh:L3464`):** `...|*-status|*-status-*|*-get|...|*-log|...` (sem `*-stage`).
  - **Depois:** `...|*-status|*-status-*|*-stage|*-get|...|*-log|...`
  - **Impacto:** Elimina contenção de `ark_mutation.lock` e thrashing de caches durante toda a instalação.

#### Sub-ficha 44.9: Ação `features` (`L1854-L2141`) — Nota: **D**
- **O que faz e papel arquitetural:** Serve o catálogo completo de capacidades, tema, hardware, telemetria Starlink e estado dos 23 recursos do roteador em JSON, com cache em `/tmp/ark-features.cache` (TTL 20s) gerado pela função aninhada `features_payload()` (ficha completa #45 abaixo).
- **Contrato / chamadores:** `equipe-dashboard-control features [force]` (read-only via `features` em `common.sh:L3464`). Chamadores reais: `src/modules/lifecycle.js:L34,L57` e `root/etc/init.d/ark-hardware-tune` (warmup).
- **Auditoria de engenharia (`L5A-P0-206`, `L5A-P1-205`, `L5A-P2-206`):**
  1. **Gravação de segredos em `/tmp/ark-features.cache` world-readable (`L2138-L2139`, `L5A-P0-206`):** `printf '%s\n' "$features_out" > "$cache.$$.tmp" && mv -f "$cache.$$.tmp" "$cache"` escreve `starlink_telemetry.email.resend_api_key` e `starlink_telemetry.email.smtp_pass` em texto claro com permissão padrão `0644` em `/tmp`!
  2. **Escrita atômica boa (`mv -f`), mas `exit 0` na `L1861`** em vez de `return 0`, e `date -r "$cache" +%s` (`L1858`) retorna `0` se falhar sem diagnóstico (`L5A-P2-206`).
  3. Demais defeitos do gerador (`features_payload()`) estão detalhados integralmente na **Ficha #45 (`L1864-L2137`)**.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L559-L564`) confirma `DATE` habilitado (suporta `-r <file>` no BusyBox padrão).
- **Sugestão:** Nunca incluir `resend_api_key` e `smtp_pass` no payload `features` (emitir apenas `has_resend_api_key`/`has_smtp_pass`), gravar cache com `umask 077`, e trocar `exit 0` por `return 0`.
  - **Antes (`L2138-L2140`):**
    ```sh
    features_out="$(features_payload)"
    printf '%s\n' "$features_out" > "$cache.$$.tmp" 2>/dev/null && mv -f "$cache.$$.tmp" "$cache" 2>/dev/null || true
    printf '%s\n' "$features_out"
    ```
  - **Depois:**
    ```sh
    features_out="$(features_payload)"
    ( umask 077 && printf '%s\n' "$features_out" > "$cache.$$.tmp" && mv -f "$cache.$$.tmp" "$cache" ) 2>/dev/null || true
    printf '%s\n' "$features_out"
    ```
  - **Impacto:** Fecha exposição local de chaves de API e senhas SMTP no `/tmp`.

#### Sub-ficha 44.10: Ação `self-update-check` (`L2142-L2166`) — Nota: **A**
- **O que faz e papel arquitetural:** Consulta atualizações no GitHub via `ark_update_json()` com cache atômico em `/tmp/ark-router-update-check.json` (TTL 12h quando há update válido sem erro; 5 min caso contrário; ignorável com `--force`/`force`/`1`).
- **Contrato / chamadores:** `equipe-dashboard-control self-update-check [--force|force|1]` (read-only via `*-check` em `common.sh:L3464`). Chamador real: `src/modules/system.js:L487`.
- **Auditoria / Upstream:** Escrita atômica via `.$$.tmp` + `mv -f` (`L2163`) é excelente; boa separação de TTL (43200s vs 300s). Melhoria menor (`L5A-P2-206`): não usa `${ARK_ROOT}` no `cache_file`, e herda as fragilidades de `ark_update_json()` (TLS em `ark_latest_release` e +20s offline em `ark_latest_changelog`).
- **Sugestão:** Respeitar `${ARK_ROOT:-}` no caminho do cache e validar que `$out` não é vazio antes de atualizar o arquivo de cache.
  - **Antes (`L2143`, `L2163`):**
    ```sh
    cache_file="/tmp/ark-router-update-check.json"
    ...
    printf '%s\n' "$out" > "$cache_file.$$.tmp" 2>/dev/null && mv -f "$cache_file.$$.tmp" "$cache_file" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    cache_file="${ARK_ROOT:-}/tmp/ark-router-update-check.json"
    ...
    [ -n "$out" ] && printf '%s\n' "$out" > "$cache_file.$$.tmp" 2>/dev/null && mv -f "$cache_file.$$.tmp" "$cache_file" 2>/dev/null || true
    ```
  - **Impacto:** Evita gravar cache vazio em falha abrupta e respeita sandbox.

#### Sub-ficha 44.11: Ação `self-update-status` (`L2167-L2169`) — Nota: **B**
- **O que faz e papel arquitetural:** Retorna o estado JSON/texto da atualização OTA ou manual (`/tmp/ark-router-self-update.status`), ou `idle` se ausente.
- **Contrato / chamadores:** `equipe-dashboard-control self-update-status` (read-only via `*-status`). Chamador real: `src/modules/system.js:L182`.
- **Auditoria / Upstream (`L5A-P1-204`):** Não realiza verificação de processo vivo via `.pid` — se o subshell de `self-update-start` ou `manual-update-start` morrer por `SIGKILL`/OOM, continua retornando `"state":"running"` até reboot!
- **Sugestão:** Ler `/tmp/ark-router-self-update.pid` quando o status indicar `running` e transicionar para `error` se o PID não existir mais.
  - **Antes (`L2168`):** `cat /tmp/ark-router-self-update.status 2>/dev/null || echo idle`
  - **Depois:** Verificar `kill -0` do PID salvo quando `grep -q '"state":"running"'`, emitindo JSON de erro e limpando o `.pid` se morto.
  - **Impacto:** Destrava a UI e novas tentativas de update após queda abrupta.

#### Sub-ficha 44.12: Ação `self-update-log` (`L2170-L2172`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o log completo da última execução de `self-update-start` ou `manual-update-start`.
- **Contrato / chamadores:** `equipe-dashboard-control self-update-log` (read-only via `*-log`). Chamador real: `src/modules/system.js:L224`.
- **Auditoria / Upstream:** Simples e seguro; melhoria menor: limitar tamanho com `tail -c 32768` para evitar respostas RPC enormes caso `apk`/`opkg` gere saída extensa.
- **Sugestão:** `tail -c 32768 /tmp/ark-router-self-update.log 2>/dev/null || true`.
  - **Antes (`L2171`):** `cat /tmp/ark-router-self-update.log 2>/dev/null`
  - **Depois:** `tail -c 32768 /tmp/ark-router-self-update.log 2>/dev/null || true`
  - **Impacto:** Protege o transporte ubus/JSON de truncamento por excesso de bytes.

#### Sub-ficha 44.13: Ação `self-update-start` (`L2173-L2276`) — Nota: **D**
- **O que faz e papel arquitetural:** Orquestra a atualização OTA assíncrona do ARK Router: consulta `ark_update_json()`, valida espaço, cria backup `sysupgrade -b` (com `umask 077` + `chmod 600` — ponto positivo!), baixa o pacote com `ark_http_download_strict`, tenta checar SHA-256, instala com `ark_install_package_file`, valida versão instalada, limpa caches, dispara `ark-doctor --auto` e recarrega `rpcd`.
- **Contrato / chamadores:** `equipe-dashboard-control self-update-start [--force|force|1]`. Chamador real: `src/modules/system.js:L398` (passa `['self-update-start', 'force']`).
- **Auditoria de engenharia:** **Defeitos críticos de segurança e confiabilidade (`L5A-P0-202`, `L5A-P1-204`, `L5A-P2-207`):**
  1. **SHA-256 fail-open (`L2237-L2250`, `L5A-P0-202`):** se `sha256sums-v$clean_latest.txt` falhar no download (`404`/timeout), se `$asset` não aparecer no arquivo (`exp_sha=""`), se `sha256sum` não existir, ou se `$clean_latest` for vazio (fallback `releases/latest`), o código **prossegue e instala o pacote sem verificar integridade**! Além disso, não há assinatura criptográfica (`usign`/chave pública `apk`), apenas um hash hospedado no mesmo endpoint.
  2. **Corrida sem lock e deadlock pós-crash (`L2176`, `L2201-L2274`, `L5A-P1-204`):** o pai libera `ark_mutation.lock` ao imprimir `started`, e o subshell em background não adquire lock próprio nem grava `.pid`; se morto por OOM/`SIGKILL`, `"state":"running"` trava updates até reboot.
  3. **Vazamento de RAM em `/tmp` (`L2204-L2205`, `L2273`):** `/tmp/ark-router-self-update` é previsível e **nunca é removido** ao final do update (deixando `.apk`/`.ipk` e `sha256sums.txt` na RAM até o próximo reboot).
  4. **Mensagem de erro imprecisa (`L2195-L2198`):** reporta *"Espaco insuficiente na Flash (/overlay)"* mesmo quando a falha de `space_ok=false` foi causada por `tmp_kb < need_tmp_kb` (`L851-L853`)!
  5. **Subshell sem `</dev/null` (`L2274`)**, `status` sobrescrito sem `mv` atômico, e limpeza legada de `speedtest-go` (`L2263-L2265`) só contempla `apk`, ignorando `opkg` (`L5A-P2-207`).
  6. **Ponto positivo (`L2208`, `L2217-L2230`, `L2210-L2211`):** usa `umask 077` + `chmod 600` no backup `sysupgrade -b`, usa `ark_http_download_strict` (sem downgrade TLS) e escapa `safe_asset_json`/`safe_latest_json` antes de emitir JSON.
- **Confronto com upstream:** `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd` (`L117`) evidencia que sem assinatura verificada (usando `--allow-untrusted`), o hash SHA-256 precisa ser **fail-closed** e preferencialmente acompanhado de assinatura `usign` (disponível nativamente no OpenWrt em `/usr/bin/usign`).
- **Sugestão:** Tornar a verificação SHA-256 **fail-closed** (obrigatória — abortar se `sha256sums` falhar ou `$exp_sha` estiver vazio), adicionar verificação `usign`, limpar `$tmp` no `trap EXIT`, usar `mktemp -d` + `.pid` + `</dev/null` e corrigir a mensagem de espaço `/overlay` vs `/tmp`.
  - **Antes (`L2237-L2250`):**
    ```sh
    if [ -n "$clean_latest" ] && command -v sha256sum >/dev/null 2>&1; then
        if ark_http_download_strict "https://github.com/$repo/releases/download/v$clean_latest/sha256sums-v$clean_latest.txt" "$tmp/sha256sums.txt" 15; then
            exp_sha="$(awk -v f="$asset" '$2 == f || $2 == ("*" f) {print $1; exit}' "$tmp/sha256sums.txt" 2>/dev/null || true)"
            if [ -n "$exp_sha" ]; then
                got_sha="$(sha256sum "$tmp/$asset" 2>/dev/null | awk '{print $1}')"
                if [ "$got_sha" != "$exp_sha" ]; then
                    ...
                    exit 6
                fi
            fi
        fi
    fi
    ```
  - **Depois:**
    ```sh
    command -v sha256sum >/dev/null 2>&1 || { echo "BLOQUEIO: sha256sum indisponivel" >&2; exit 6; }
    [ -n "$clean_latest" ] || { echo "BLOQUEIO: versao alvo desconhecida para validar SHA-256" >&2; exit 6; }
    ark_http_download_strict "https://github.com/$repo/releases/download/v$clean_latest/sha256sums-v$clean_latest.txt" "$tmp/sha256sums.txt" 15 \
        || { echo "BLOQUEIO: falha ao baixar sha256sums-v$clean_latest.txt" >&2; rm -f "$tmp/$asset"; exit 6; }
    exp_sha="$(awk -v f="$asset" '$2 == f || $2 == ("*" f) {print $1; exit}' "$tmp/sha256sums.txt" 2>/dev/null || true)"
    printf '%s' "$exp_sha" | grep -Eq '^[0-9a-fA-F]{64}$' || { echo "BLOQUEIO: hash ausente/invalido para $asset" >&2; rm -f "$tmp/$asset"; exit 6; }
    got_sha="$(sha256sum "$tmp/$asset" 2>/dev/null | awk '{print $1}')"
    [ "$got_sha" = "$exp_sha" ] || { echo "BLOQUEIO: SHA-256 divergente" >&2; rm -f "$tmp/$asset"; exit 6; }
    ```
  - **Impacto:** Elimina bypass fail-open de integridade em OTA, evita vazamento de RAM em `/tmp` e impede deadlock pós-crash.

#### Sub-ficha 44.14: Ação `manual-update-start` (`L2277-L2323`) — Nota: **C**
- **O que faz e papel arquitetural:** Instala manualmente um pacote `.apk`/`.ipk` previamente enviado pelo usuário para `/tmp/upload.{apk,ipk}` (ou `/tmp/ark-manual-upload.{apk,ipk}`), criando backup e recarregando caches/serviços em background.
- **Contrato / chamadores:** `equipe-dashboard-control manual-update-start [pkg_path]`. Chamador real: `src/modules/system.js:L614` (passa `targetPath` = `/tmp/upload.apk` ou `/tmp/upload.ipk`).
- **Auditoria de engenharia (`L5A-P0-202`, `L5A-P1-204`):**
  - **Pontos positivos (`L2289-L2293`, `L2300`):** allowlist estrita de caminhos em `/tmp`, checagem `[ ! -L "$pkg_file" ]` contra symlink attack e `umask 077` + `chmod 600` no backup `sysupgrade -b`.
  - **Defeitos reais:**
    1. **Nenhuma validação de espaço livre (`/overlay` e `/tmp`)** antes de instalar (ao contrário de `self-update-start:L2195-L2198`) — se `/overlay` estiver cheio, pode corromper o sistema no meio da instalação!
    2. **Quebra da troca de perfil `lite` <-> `full` (`L2305`):** chama `ark_install_package_file "$pkg_file" "$manager"` **sem `$3`** (`asset_name` vira `upload.apk`/`upload.ipk`), fazendo `ark_remove_opposite_profile()` (`L568-L572`) nunca casar nem remover o perfil anterior!
    3. **Ausência de verificação de identidade/assinatura do pacote:** instala qualquer `.apk`/`.ipk` arbitrário com `--allow-untrusted --force-overwrite` e roda seu `postinst` como `root`.
    4. **Interpolação sem `json_escape` no JSON de status (`L2320`):** `$installed_after` inserido cru em `echo '{"state":"done",..."Versão '"$installed_after"' ativa."}'` (se `/usr/share/ark-router/VERSION` tiver `\n` ou aspas, quebra JSON).
    5. **Mesma corrida/TOCTOU sem `.pid` e sem `</dev/null`** de `self-update-start`.
- **Confronto com upstream:** `apk add --allow-untrusted` (`apk.8.scd:L117`) não verifica origem do pacote; ao menos inspecionar o nome do pacote (`apk info` / `tar` control) garante que se trata de `luci-app-ark-router*`.
- **Sugestão:** Checar espaço livre em `/overlay`/`/tmp`, inspecionar o nome real do pacote dentro do arquivo para passar como `$3` (rejeitando pacotes que não sejam `luci-app-ark-router*`), usar `json_escape "$installed_after"` e adicionar `.pid` + `</dev/null`.
  - **Antes (`L2305`, `L2320`):**
    ```sh
    ark_install_package_file "$pkg_file" "$manager"
    ...
    echo '{"state":"done","percent":100,"message":"Instalação concluída com sucesso! Versão '"$installed_after"' ativa."}' >"$status"
    ```
  - **Depois:**
    ```sh
    [ "$(ark_overlay_avail_kb)" -ge 650 ] || { echo "Espaco insuficiente em /overlay" >&2; exit 5; }
    # Passar asset_name inspecionado (ou nome canônico do pacote) como $3:
    ark_install_package_file "$pkg_file" "$manager" "$detected_asset"
    ...
    safe_ver="$(json_escape "$installed_after")"
    echo '{"state":"done","percent":100,"message":"Instalação concluída com sucesso! Versão '"$safe_ver"' ativa."}' >"$status"
    ```
  - **Impacto:** Restaura troca `lite`<->`full` em upload manual, previne `ENOSPC` e garante JSON válido.

#### Sub-ficha 44.15: Ação `language` (`L2324-L2340`) — Nota: **A**
- **O que faz e papel arquitetural:** Altera o idioma do ARK Router (`pt-br`, `en`, `es`), sincronizando `equipe_dashboard.main.language` e `luci.main.lang`, e invalida caches LuCI e `/tmp/ark-features.cache`.
- **Contrato / chamadores:** `equipe-dashboard-control language <pt-br|en|es>` (sob `ark_mutation.lock`). Chamador real: `src/modules/system.js:L13`.
- **Auditoria / Upstream:** Allowlist estrita (`pt-br|en|es`), sem risco de injeção, sincroniza corretamente `pt-br` -> `pt_br` para o padrão LuCI (`luci.main.lang`). Melhoria menor: usa `exit 2` em vez de `return 2` e caminhos `/tmp/...` sem `${ARK_ROOT:-}`.
- **Sugestão:** Trocar `exit 2` por `return 2` e prefixar `${ARK_ROOT:-}` na limpeza de cache.
  - **Antes (`L2329`, `L2338`):** `*) echo 'Idioma invalido' >&2; exit 2 ;;` / `rm -f /tmp/ark-features.cache`
  - **Depois:** `*) echo 'Idioma invalido' >&2; return 2 ;;` / `rm -f "${ARK_ROOT:-}/tmp/ark-features.cache"`
  - **Impacto:** Higiene de biblioteca e compatibilidade com testes sandboxed.

#### Sub-ficha 44.16: Ação `title` (`L2341-L2350`) — Nota: **A**
- **O que faz e papel arquitetural:** Valida (1..40 chars, sem caracteres de controle) e persiste o nome de exibição do painel em `equipe_dashboard.main.title`, invalidando `/tmp/ark-features.cache`.
- **Contrato / chamadores:** `equipe-dashboard-control title <string>` (sob `ark_mutation.lock`). Chamador real: `src/modules/system.js:L69`.
- **Auditoria / Upstream:** Validação correta contra caracteres de controle (`[[:cntrl:]]` inclui `\n`/`\r`), limite de 40 caracteres e `uci set` seguro; porém `valid_plain "$title" 40` (`validation.sh:L80`) já existe e poderia ser reutilizada para evitar duplicação (além de `grep -q '[[:cntrl:]]'` com `printf '%s'` poder falhar em detectar `\n` em algumas implementações de `grep` linha-a-linha — `valid_plain` checa explicitamente `LF` e `CR` com `case` antes do `grep`!).
- **Sugestão:** Reutilizar `valid_plain "$title" 40` e usar `return 2`.
  - **Antes (`L2343-L2344`):**
    ```sh
    [ -n "$title" ] && [ "${#title}" -le 40 ] || { echo 'O nome deve ter entre 1 e 40 caracteres' >&2; exit 2; }
    printf '%s' "$title" | grep -q '[[:cntrl:]]' && { echo 'O nome contem caracteres de controle invalidos' >&2; exit 2; }
    ```
  - **Depois:**
    ```sh
    [ -n "$title" ] && valid_plain "$title" 40 || { echo 'Nome invalido (1 a 40 caracteres sem controle)' >&2; return 2; }
    ```
  - **Impacto:** Rejeita `\n` (que `grep` linha-a-linha ignora!) e evita duplicação de validador.

#### Sub-ficha 44.17: Ação `profile` (`L2351-L2375`) — Nota: **C**
- **O que faz e papel arquitetural:** Consulta (`status`), restaura (`restore`) ou aplica (`standard`/`gamer`) o perfil operacional via `apply_operation_profile()`.
- **Contrato / chamadores:** `equipe-dashboard-control profile [status|restore|standard|gamer]`. Chamador real: `src/modules/lifecycle.js:L173` (`['profile', targetMode]`).
- **Auditoria de engenharia (`L5A-P1-203`, `L5A-P1-208`):**
  1. **Restauração perigosa de `network`/`wireless` sem reload (`L2358-L2366`):** `tar -xzf /etc/config/ark_last_profile_backup.tar.gz -C /` sobrescreve `/etc/config/network` e `/etc/config/wireless` com o snapshot antigo tirado por `apply_operation_profile` (`L873`), **mas nunca recarrega `network` nem `wifi`** — qualquer alteração de Wi-Fi ou WAN feita depois da troca de perfil é silenciosamente revertida no próximo reboot! Além disso, reinicia `rpcd` sincronamente (`L2364`) **antes** de imprimir o JSON da `L2366` — sob LuCI RPC (`uhttpd` -> `rpcd`), matar/reiniciar o `rpcd` no meio da resposta derruba a chamada HTTP antes do JSON chegar ao navegador!
  2. **Lock indevido sem `$2` (`L5A-P1-208`):** `equipe-dashboard-control profile` (sem `$2`) trata como `status` na `L2353`, mas `ark_is_readonly_action` (`common.sh:L3468`) exige `$sub=status`, adquirindo `ark_mutation.lock` e limpando caches em chamada de leitura.
- **Confronto com upstream:** `rpcd` hospeda o plugin `file.exec` do LuCI; reiniciar `/etc/init.d/rpcd restart` antes do retorno da função interrompe o pipe ubus/rpcd ativo.
- **Sugestão:** Limitar o backup/restore de perfil a `sqm`, `firewall`, `equipe_dashboard`, `equipe_devices` (nunca `network`/`wireless`), remover `/etc/init.d/rpcd restart` síncrono (desnecessário para mudança de `firewall`/`sqm`) e incluir `""` em `ark_is_readonly_action` para `profile`.
  - **Antes (`L2358-L2366`):**
    ```sh
    if [ -f /etc/config/ark_last_profile_backup.tar.gz ]; then
        tar -xzf /etc/config/ark_last_profile_backup.tar.gz -C /
        /etc/init.d/firewall reload >/dev/null 2>&1 || true
        [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
        command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
        command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
        /etc/init.d/rpcd restart >/dev/null 2>&1 || true
        rm -f /tmp/ark-features.cache 2>/dev/null || true
        printf '{"status":"restored","operation_profile":"%s"}\n' "$(ark_operation_profile)"
    ```
  - **Depois:**
    ```sh
    local bk="/etc/ark-router/last_profile_backup.tar.gz"
    [ -f "$bk" ] || bk="/etc/config/ark_last_profile_backup.tar.gz"
    if [ -f "$bk" ]; then
        tar -xzf "$bk" -C / ./etc/config/sqm ./etc/config/firewall ./etc/config/equipe_dashboard ./etc/config/equipe_devices 2>/dev/null || tar -xzf "$bk" -C /
        /etc/init.d/firewall reload >/dev/null 2>&1 || true
        [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
        command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
        command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
        rm -f /tmp/ark-features.cache 2>/dev/null || true
        printf '{"status":"restored","operation_profile":"%s"}\n' "$(ark_operation_profile)"
    ```
  - **Impacto:** Impede reversão silenciosa de WAN/Wi-Fi e evita desconexão do `rpcd` antes do envio da resposta JSON.

#### Sub-ficha 44.18: Ação `appearance` (`L2376-L2388`) — Nota: **A**
- **O que faz e papel arquitetural:** Valida e persiste o modo de aparência (`auto`, `equipe`, `custom`) e as cores hexadecimais primária e secundária (`#RRGGBB`) em `equipe_dashboard.main`.
- **Contrato / chamadores:** `equipe-dashboard-control appearance <auto|equipe|custom> [primary_hex] [secondary_hex]` (sob `ark_mutation.lock`). Chamador real: `src/modules/system.js:L72`.
- **Auditoria / Upstream:** Validação estrita por allowlist e regex `^#[0-9A-Fa-f]{6}$` (protege contra CSS/XSS injection nos estilos inline do tema). Melhoria menor: trocar `exit 2` por `return 2` e usar `${ARK_ROOT:-}/tmp/ark-features.cache`.
- **Sugestão:** Substituir `exit 2` por `return 2` e prefixar `${ARK_ROOT:-}`.
  - **Antes (`L2377-L2380`):** `... exit 2 ;;`
  - **Depois:** `... return 2 ;;`
  - **Impacto:** Consistência modular.

#### Sub-ficha 44.19: Ação `feature-hide` (`L2389-L2397`) — Nota: **A**
- **O que faz e papel arquitetural:** Marca ou desmarca um recurso como oculto na UI (`equipe_dashboard.<key>.hidden=0|1`) e invalida `/tmp/ark-features.cache`.
- **Contrato / chamadores:** `equipe-dashboard-control feature-hide <key> <0|1>` (sob `ark_mutation.lock`). Chamador real: `src/modules/system.js:L83`.
- **Auditoria / Upstream:** Valida `$2` via `feature_package` e `$3` via `0|1` — seguro contra injeção em nomes UCI. Melhoria menor: usar `return 2` em vez de `exit 2` e `${ARK_ROOT:-}/tmp/ark-features.cache`.
- **Sugestão:** Trocar `exit 2` por `return 2` e prefixar `${ARK_ROOT:-}`.
  - **Antes (`L2390-L2395`):** `exit 2` / `rm -f /tmp/ark-features.cache`
  - **Depois:** `return 2` / `rm -f "${ARK_ROOT:-}/tmp/ark-features.cache"`
  - **Impacto:** Higiene de biblioteca e sandbox.

#### Sub-ficha 44.20: Ação `feature-toggle` (`L2398-L2400`) — Nota: **B**
- **O que faz e papel arquitetural:** Encaminha para `ark_feature_toggle_internal "$2" "$3"`, propagando exit code.
- **Contrato / chamadores:** `equipe-dashboard-control feature-toggle <key> <0|1>` (sob `ark_mutation.lock`). Chamadores reais: `src/modules/system.js:L3599,L3618` e `common.sh:L709,L711`.
- **Auditoria / Upstream:** O wrapper é limpo (embora use `exit $?` em vez de `return $?`), mas herda todos os defeitos de `ark_feature_toggle_internal()` (ficha #14: `L5A-P1-202`, `L5A-P0-215`).
- **Sugestão:** Trocar `exit $?` por `return $?` e corrigir `ark_feature_toggle_internal()`.
  - **Antes (`L2399`):** `ark_feature_toggle_internal "$2" "$3" || exit $?`
  - **Depois:** `ark_feature_toggle_internal "$2" "$3" || return $?`
  - **Impacto:** Não encerra shell chamador em sourcing direto.

#### Sub-ficha 44.21: Ação `feature-remove` (`L2401-L2403`) — Nota: **B**
- **O que faz e papel arquitetural:** Encaminha para `ark_feature_remove_internal "$2"`, propagando exit code.
- **Contrato / chamadores:** `equipe-dashboard-control feature-remove <key>` (sob `ark_mutation.lock`). Chamador real: `src/modules/system.js:L3647`.
- **Auditoria / Upstream:** Wrapper simples (com `exit $?`), mas herda os defeitos críticos de `ark_feature_remove_internal()` (ficha #15: `L5A-P0-211` — falso sucesso no `apk` / falha por `DEPENDS` no `opkg`, e `L5A-P0-215`).
- **Sugestão:** Trocar `exit $?` por `return $?` e aplicar as correções da ficha #15.
  - **Antes (`L2402`):** `ark_feature_remove_internal "$2" || exit $?`
  - **Depois:** `ark_feature_remove_internal "$2" || return $?`
  - **Impacto:** Higiene modular (e solução de fundo na ficha #15).

#### Sub-ficha 44.22: Ação `feature-dev-mode` (`L2404-L2418`) — Nota: **B**
- **O que faz e papel arquitetural:** Consulta ou alterna a flag `equipe_dashboard.main.dev_mode` (modo desenvolvedor do painel), retornando JSON.
- **Contrato / chamadores:** `equipe-dashboard-control feature-dev-mode [status|1|0|on|off|true|false|enable|disable]`. Chamador real: `src/modules/system.js:L3470`.
- **Auditoria / Upstream (`L5A-P1-208`):** Validação segura na escrita. Dois defeitos menores/moderados: (1) invocação sem `$2` (leitura) adquire `ark_mutation.lock` e invalida caches porque `ark_is_readonly_action` (`common.sh:L3468`) exige `$sub` não vazio; (2) na `L2408-L2409`, `$(uci -q get ... || echo 0)` dentro de `$(( ... == 1 ))` quebra com erro aritmético caso o valor UCI seja string não numérica (em vez de `[ "$(uci ...)" = "1" ]`).
- **Sugestão:** Trocar comparação aritmética por comparação de string e cobrir `$sub=""` em `ark_is_readonly_action`.
  - **Antes (`L2408-L2409`):**
    ```sh
    "$(bool $(( $(uci -q get equipe_dashboard.main.dev_mode 2>/dev/null || echo 0) == 1 )))"
    ```
  - **Depois:**
    ```sh
    "$(bool "$(uci -q get equipe_dashboard.main.dev_mode 2>/dev/null || echo 0)")"
    ```
  - **Impacto:** Imune a valor UCI não numérico e evita lock indevido em leitura.

#### Sub-ficha 44.23: Ação `feature-menu-policy` (`L2419-L2432`) — Nota: **B**
- **O que faz e papel arquitetural:** Consulta ou alterna `equipe_dashboard.main.show_uninstalled_menus` (exibição de menus de módulos não instalados), retornando JSON.
- **Contrato / chamadores:** `equipe-dashboard-control feature-menu-policy [status|1|0|on|off|true|false|show|hide]`. Chamador real: `src/modules/system.js:L3506`.
- **Auditoria / Upstream (`L5A-P1-208`):** Mesmos dois defeitos de `feature-dev-mode`: `$2` vazio adquire lock em `ark_is_readonly_action` (`common.sh:L3468`), e `$(( $(uci -q get ...) == 1 ))` (`L2423`) falha se UCI contiver string não numérica.
- **Sugestão:** Passar o valor direto a `bool` em vez de expressão aritmética `$(( ... == 1 ))` e permitir `$sub=""` como read-only.
  - **Antes (`L2423`):** `"$(bool $(( $(uci -q get equipe_dashboard.main.show_uninstalled_menus 2>/dev/null || echo 0) == 1 )))"`
  - **Depois:** `"$(bool "$(uci -q get equipe_dashboard.main.show_uninstalled_menus 2>/dev/null || echo 0)")"`
  - **Impacto:** Proteção contra erro aritmético em BusyBox ash e menor contenção de lock.

#### Sub-ficha 44.24: Ação `feature-enforce-policies` (`L2433-L2436`) — Nota: **A**
- **O que faz e papel arquitetural:** Dispara `ark_enforce_saved_feature_policies` e imprime `ok`.
- **Contrato / chamadores:** `equipe-dashboard-control feature-enforce-policies` (sob `ark_mutation.lock`). Chamador real: `root/etc/uci-defaults/99-ark-router-theme:L73`.
- **Auditoria / Upstream:** Dispatcher limpo; herda apenas as observações da ficha #16 (`L5A-P2-204`).
- **Sugestão:** Propagar status de erro se `ark_enforce_saved_feature_policies` falhar (`ark_enforce_saved_feature_policies || return $?`).
  - **Antes (`L2434-L2435`):** `ark_enforce_saved_feature_policies; echo ok`
  - **Depois:** `ark_enforce_saved_feature_policies || return $?; echo ok`
  - **Impacto:** Transparência de erro para callers de boot/diagnóstico.

#### Sub-ficha 44.25: Ação `post-upgrade-hygiene` (`L2437-L2440`) — Nota: **A**
- **O que faz e papel arquitetural:** Invoca `ark_post_upgrade_hygiene` (`common.sh:L693`) no modo `fix` (padrão) ou `check` e imprime `ok`.
- **Contrato / chamadores:** `equipe-dashboard-control post-upgrade-hygiene [fix|check]`. Sem chamador UI direto (CLI/manutenção; `ark-hardware-tune` chama `ark_post_upgrade_hygiene` diretamente via `common.sh`).
- **Auditoria / Upstream:** Nota de contrato: quando chamada como `post-upgrade-hygiene check`, `ark_post_upgrade_hygiene` retorna `1` ou `0` indicando drift, porém `L2438-L2439` ignoram o código de retorno e imprimem `ok` com exit `0`! Além disso, `post-upgrade-hygiene check` não está em `ark_is_readonly_action`.
- **Sugestão:** Validar `${2:-fix}` (`fix|check`) e propagar o exit code de `ark_post_upgrade_hygiene`.
  - **Antes (`L2438-L2439`):**
    ```sh
    ark_post_upgrade_hygiene "${2:-fix}"
    echo ok
    ```
  - **Depois:**
    ```sh
    case "${2:-fix}" in fix|check) ;; *) echo 'Modo invalido' >&2; return 2 ;; esac
    ark_post_upgrade_hygiene "${2:-fix}" || return $?
    echo ok
    ```
  - **Impacto:** Preserva semântica de saída do modo `check`.

#### Sub-ficha 44.26: Ação `feature-install` (`L2441-L2595`) — Nota: **D**
- **O que faz e papel arquitetural:** Instala (ou reativa, se já instalado) um recurso específico em background (`apk`/`opkg` ou rotinas dedicadas `prepare_speedtest`, `speedify_install_auto_safe`, `zerotier_enable`, `ark_migrate_upnp_variant`), gerenciando `.status`, `.log` e `.pid` em `/tmp/equipe-dashboard-install-<key>.*`.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install <key>` (inicia sob `ark_mutation.lock`; worker corre em background). Chamadores reais: `src/modules/system.js:L971` e `src/modules/network.js:L340` (`['feature-install', 'mwan3']`).
- **Auditoria de engenharia:** **Múltiplos defeitos críticos e sérios (`L5A-P0-204`, `L5A-P0-212`, `L5A-P0-215`, `L5A-P1-207`, `L5A-P2-201`):**
  1. **RCE via HTTP sem TLS + arquitetura hardcoded (`L2567-L2569`, `L5A-P0-204`):** no fallback de `irqbalance` em `opkg`, executa:
     `opkg install http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/packages/irqbalance_1.8.0-1_arm_cortex-a7_neon-vfpv4.ipk`
     Sem HTTPS/TLS, sem hash/assinatura e forçando binário ARMv7 19.07.10 em qualquer arquitetura (MIPS, AArch64, x86_64) ou versão OpenWrt 22–24 caso `opkg install irqbalance` falhe por erro transitório de rede!
  2. **`speedtest` nunca instala (`L2451`, `L5A-P0-212`):** `if [ "$key" = speedtest ]; then feature_active "$key" && { echo done >"$status"; echo installed; exit 0; }` — como `feature_active speedtest` (`L244`) dá true sempre que `wget` existe, retorna `installed` imediatamente sem nunca chamar `prepare_speedtest`!
  3. **Risco de perda total do Wi-Fi no `usteer` via `opkg` (`L2529-L2532`, `L5A-P1-207`):** executa `opkg remove wpad-basic-mbedtls wpad-basic --force-depends` **antes** de verificar se `opkg install wpad-mbedtls` terá sucesso (e engole falha com `|| true`!). Se o download falhar ou faltar espaço em `/overlay`, o roteador fica **sem `wpad`/hostapd (Wi-Fi totalmente morto)**!
  4. **Mutação otimista não revertida em falha (`L2443-L2447`, `L5A-P1-207`):** grava `user_removed=0`, `user_disabled=0`, `enabled=1` **antes** de checar se há gerenciador de pacotes ou se a instalação em background terá sucesso (`ok=0`), deixando o recurso marcado como `enabled=1` mesmo após erro de instalação.
  5. **Vazamento de `ARK_ROOT` (`L2448`, `L5A-P0-215`):** `rm -f "${ARK_ROOT}/tmp/ark-features.cache" /tmp/ark-features.cache`.
  6. **Consistência `zram` (`L2483-L2486`, `L5A-P1-207`):** se `zram.ko` existe, retorna `installed` sem ativar swap; se não existe, instala apenas `kmod-zram` (sem `zram-swap`).
  7. **Subshell sem `</dev/null` (`L2592`)** e 10 ocorrências de `echo done` sem aspas (SC1010, `L5A-P2-201`).
  8. **Atenção em `L2467` (`upnp`):** `ark_migrate_upnp_variant` não checa retorno (se falhar, marca `echo done` e `echo installed`).
- **Confronto com upstream:**
  - `https://openwrt.org/docs/guide-user/additional-software/opkg`: `opkg install http://...` baixa sem validação TLS/assinatura.
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/zram-swap/Makefile`: `zram-swap` é o pacote que provê scripts e depende de `kmod-zram`.
- **Sugestão:** Remover o fallback HTTP hardcoded de `irqbalance` (ou restringir estritamente a `19.07` + `armv7*` sobre **HTTPS** com SHA-256 fixado), testar binário `speedtest-go` em `L2451`, pré-baixar `wpad-mbedtls` (`opkg download`) antes de remover `wpad-basic`, verificar retorno de `ark_migrate_upnp_variant`, redirecionar `</dev/null` e limpar `enabled=1` se `ok=0`.
  - **Antes (`L2451`, `L2529-L2532`, `L2567-L2571`, `L2592`):**
    ```sh
    if [ "$key" = speedtest ]; then feature_active "$key" && { echo done >"$status"; echo installed; exit 0; }
    ...
    if opkg list-installed 2>/dev/null | grep -q '^wpad-basic'; then
        opkg remove wpad-basic-mbedtls wpad-basic --force-depends 2>/dev/null || true
        opkg install wpad-mbedtls || true
    fi
    ...
    if [ "$package" = irqbalance ]; then
        opkg install http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/packages/irqbalance_1.8.0-1_arm_cortex-a7_neon-vfpv4.ipk || ok=0
    ...
    ) >"$log" 2>&1 &
    ```
  - **Depois:**
    ```sh
    if [ "$key" = speedtest ]; then
        { [ -x /usr/bin/speedtest-go ] || [ -x /tmp/ark-speedtest/speedtest-go ]; } && { echo 'done' >"$status"; echo installed; return 0; }
    ...
    if opkg list-installed 2>/dev/null | grep -q '^wpad-basic'; then
        local _wtmp; _wtmp="$(mktemp -d /tmp/ark-wpad.XXXXXX)"
        if ( cd "$_wtmp" && opkg download wpad-mbedtls >/dev/null 2>&1 ) && [ -n "$(ls "$_wtmp"/wpad-mbedtls_*.ipk 2>/dev/null)" ]; then
            opkg remove wpad-basic-mbedtls wpad-basic --force-depends 2>/dev/null || true
            opkg install "$_wtmp"/wpad-mbedtls_*.ipk || opkg install wpad-basic-mbedtls || true
        fi
        rm -rf "$_wtmp"
    fi
    ...
    # Remover download HTTP sem TLS/arquitetura fixa; falhar limpo (ok=0) para respeitar feeds/arquitetura nativos:
    opkg install "$package" || ok=0
    ...
    ) </dev/null >"$log" 2>&1 &
    ```
  - **Impacto:** Elimina RCE via MITM HTTP, impede perda de Wi-Fi em upgrade de `wpad`, restaura instalação de `speedtest-go` e evita arquivos de arquitetura incompatível.

#### Sub-ficha 44.27: Ação `feature-install-status` (`L2596-L2612`) — Nota: **B**
- **O que faz e papel arquitetural:** Consulta o estado (`idle`, `running`, `done`, `error`) de uma instalação individual de recurso, reconciliando processos mortos via `.pid`.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install-status <key>` (read-only via `*-status`). Chamador real: `src/modules/system.js:L741`.
- **Auditoria / Upstream (`L5A-P1-207`):** Valida `$2` com `feature_package` (protege contra path traversal em `/tmp/equipe-dashboard-install-$2.*`) e re-verifica `[ "$(cat "$status")" = running ]` na `L2604` (mitigação correta contra corrida de término). **Defeito moderado (`L2608`):** no ramo `else` (quando `$pid_file` ainda não foi criado pelo pai entre `L2502` e `L2593`), `ps w | grep -E "apk|opkg|wget" | grep -vq grep || echo error >"$status"` produz falso `error` quando o instalador usa `curl`, `uclient-fetch`, `prepare_speedtest` ou `speedify`!
- **Sugestão:** Gravar o `pid_file` de dentro do subshell (ou expandir o fallback para incluir `curl|uclient-fetch|speedify|speedtest`).
  - **Antes (`L2608`):** `ps w 2>/dev/null | grep -E "apk|opkg|wget" | grep -vq grep || echo error >"$status"`
  - **Depois:** `ps w 2>/dev/null | grep -E "apk|opkg|wget|curl|uclient-fetch" | grep -vq grep || echo error >"$status"`
  - **Impacto:** Evita falso status `error` durante a janela inicial de instalação com `curl`/`uclient-fetch`.

#### Sub-ficha 44.28: Ação `feature-install-log` (`L2613-L2616`) — Nota: **A**
- **O que faz e papel arquitetural:** Exibe o log de instalação do recurso `$2`.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install-log <key>` (read-only via `*-log`). Chamador real: `src/modules/system.js:L86`.
- **Auditoria / Upstream:** Valida `$2` via `feature_package` (seguro contra path traversal). Melhoria menor: limitar saída com `tail -c 32768` e usar `return 2`.
- **Sugestão:** `tail -c 32768 "/tmp/equipe-dashboard-install-$2.log" 2>/dev/null || true`.
  - **Antes (`L2615`):** `cat "/tmp/equipe-dashboard-install-$2.log" 2>/dev/null`
  - **Depois:** `tail -c 32768 "/tmp/equipe-dashboard-install-$2.log" 2>/dev/null || true`
  - **Impacto:** Protege limite de resposta `rpcd`/ubus.

#### Sub-ficha 44.29: Ação `feature-install-missing` (`L2617-L2697`) — Nota: **B**
- **O que faz e papel arquitetural:** Instala em lote todos os recursos leves faltantes de `bulk_feature_keys()` (`sqm`, `mwan3`, `nlbwmon`, `upnp`) em background com progresso em JSON.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install-missing`. Chamador real: `src/modules/system.js:L929`.
- **Auditoria / Upstream (`L5A-P1-207`, `L5A-P2-201`):**
  - Pontos positivos: usa `.pid` com verificação `kill -0`, trata migração UPnP `fw4`/`fw3` (`L2662-L2674`), desativa `mwan3` pós-instalação (`L2680-L2684`) e limpa `/tmp/ark-features.cache`.
  - Defeitos: (1) não chama `ark_ensure_working_distfeeds` antes de `opkg update` (`L2646`, quebrando em 19.07 QSDK); (2) escreve `stage_file` diretamente sem `mv` atômico (risco de JSON truncado durante poll); (3) limpa `user_removed=0`/`user_disabled=0` antes de confirmar sucesso da instalação (`L2651-L2654`), inclusive sobre recursos que o usuário havia removido intencionalmente; (4) `</dev/null` ausente no subshell (`L2694`) e `echo done` sem aspas (`L2633`, `L2688`, SC1010).
- **Sugestão:** Chamar `ark_ensure_working_distfeeds`, gravar `stage_file` atomicamente (`.tmp` + `mv`), redirecionar `</dev/null` e só limpar `user_removed` quando o pacote realmente instalar.
  - **Antes (`L2646`, `L2694`):**
    ```sh
    else opkg update || ok=0
    ...
    ) >"$log" 2>&1 &
    ```
  - **Depois:**
    ```sh
    else ark_ensure_working_distfeeds 2>/dev/null || true; opkg update || ok=0
    ...
    ) </dev/null >"$log" 2>&1 &
    ```
  - **Impacto:** Compatibilidade com OpenWrt 19.07 QSDK e polling de progresso sem JSON parcial.

#### Sub-ficha 44.30: Ação `feature-install-missing-status` (`L2698-L2713`) — Nota: **B**
- **O que faz e papel arquitetural:** Retorna o status (`idle`, `running`, `done`, `error`) da instalação em lote com checagem de liveness do PID.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install-missing-status` (read-only via `*-status`). Chamador real: `src/modules/system.js:L914,L942`.
- **Auditoria / Upstream (`L5A-P1-207`):** Mesma estrutura e mesma fragilidade do ramo `else` (`L2709`) de `feature-install-status`: `ps w | grep -E "apk|opkg|wget"` não detecta `curl`/`uclient-fetch`.
- **Sugestão:** Incluir `curl|uclient-fetch` no `grep -E` da `L2709`.
  - **Antes (`L2709`):** `ps w 2>/dev/null | grep -E "apk|opkg|wget" | grep -vq grep || echo error >"$status"`
  - **Depois:** `ps w 2>/dev/null | grep -E "apk|opkg|wget|curl|uclient-fetch" | grep -vq grep || echo error >"$status"`
  - **Impacto:** Evita falso status `error` no início do lote.

#### Sub-ficha 44.31: Ação `feature-install-missing-log` (`L2714-L2716`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna o log da instalação em lote de recursos faltantes.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install-missing-log` (read-only via `*-log`). Chamador real: `src/modules/system.js:L907,L913,L941`.
- **Auditoria / Upstream:** Seguro; melhoria menor: limitar com `tail -c 32768`.
- **Sugestão:** `tail -c 32768 "/tmp/equipe-dashboard-install-missing.log" 2>/dev/null || true`.
  - **Antes (`L2715`):** `cat "/tmp/equipe-dashboard-install-missing.log" 2>/dev/null`
  - **Depois:** `tail -c 32768 "/tmp/equipe-dashboard-install-missing.log" 2>/dev/null || true`
  - **Impacto:** Protege tamanho máximo de resposta RPC.

#### Sub-ficha 44.32: Ação `feature-install-missing-stage` (`L2717-L2719`) — Nota: **B**
- **O que faz e papel arquitetural:** Retorna o JSON de estágio/progresso da instalação em lote.
- **Contrato / chamadores:** `equipe-dashboard-control feature-install-missing-stage`. Chamador real: `src/modules/system.js:L912,L940`.
- **Auditoria / Upstream (`L5A-P1-207`):** Mesmo problema de `ez-setup-install-stage`: **não consta em `ark_is_readonly_action()` (`common.sh:L3464`)**, adquirindo `ark_mutation.lock` e invalidando todos os caches do roteador a cada poll da barra de progresso!
- **Sugestão:** Adicionar `*-stage` à allowlist read-only em `common.sh:L3464`.
  - **Antes (`common.sh:L3464`):** Sem `*-stage`.
  - **Depois:** Adicionar `*-stage` ao `case` de `ark_is_readonly_action()`.
  - **Impacto:** Fim da contenção de lock e invalidação de cache em loop durante instalação em lote.

#### Sub-ficha 44.33: Ação `cleanup-status` (`L2720-L2722`) — Nota: **A**
- **O que faz e papel arquitetural:** Delega diretamente a `cleanup_status_json`.
- **Contrato / chamadores:** `equipe-dashboard-control cleanup-status` (read-only via `*-status`). Chamador real: `src/modules/ezsetup.js:L822`.
- **Auditoria / Upstream:** Dispatcher mínimo e limpo (herda os achados das funções `cleanup_*` já documentados nas fichas #4–#10).
- **Sugestão:** Sem alteração necessária no bloco `case`; aplicar as correções das fichas #4–#10.
  - **Antes (`L2721`):** `cleanup_status_json`
  - **Depois:** Manter delegação após corrigir `cleanup_installed_count`/`cleanup_recommended`.
  - **Impacto:** Preserva simplicidade do dispatcher.

#### Sub-ficha 44.34: Ação `cleanup-apply` (`L2723-L2726`) — Nota: **B**
- **O que faz e papel arquitetural:** Remove `$1` (`shift`) e repassa a lista de chaves selecionadas para `cleanup_apply_keys "$@"`.
- **Contrato / chamadores:** `equipe-dashboard-control cleanup-apply <key1> [key2 ...]` (sob `ark_mutation.lock`). Chamador real: `src/modules/ezsetup.js:L845`.
- **Auditoria / Upstream:** Dispatcher correto (`shift` + `"$@"` preserva quoting). Herda os defeitos críticos de `cleanup_speedify_residue` (`L5A-P0-201`), `cleanup_apply_keys` (`L5A-P0-211`, `L5A-P1-212`). Nota menor: não retorna explicitamente o código se houver comandos posteriores, embora sendo último comando do braço o exit status de `cleanup_apply_keys` seja propagado para `$?` do `case`.
- **Sugestão:** Propagar explicitamente `cleanup_apply_keys "$@" || return $?` e aplicar correções das fichas #11 e #12.
  - **Antes (`L2725`):** `cleanup_apply_keys "$@"`
  - **Depois:** `cleanup_apply_keys "$@" || return $?`
  - **Impacto:** Garantia explícita de propagação de código de erro.

#### Sub-ficha 44.35: Ação `theme` (`L2727-L2777`) — Nota: **D**
- **O que faz e papel arquitetural:** Troca o tema ativo do LuCI (`ark`, `bootstrap` ou qualquer outro tema instalado em `/www/luci-static/<target>`), grava `luci.main.mediaurlbase`, marca `theme_customized=1`/`user_theme` e limpa caches do LuCI e de features.
- **Contrato / chamadores:** `equipe-dashboard-control theme <theme_name>` (sob `ark_mutation.lock`). Chamador real: `src/modules/system.js:L1005`.
- **Auditoria de engenharia:** **Vulnerabilidade crítica de Path Traversal (`L5A-P0-205`, `L2759-L2775`):**
  ```sh
  *)
      if [ -n "$target" ] && [ -d "/www/luci-static/$target" ]; then
          uci -q set luci.main.mediaurlbase="/luci-static/$target"
  ```
  `$target` não possui **nenhuma** validação de caracteres nem bloqueio de `/`, `..`, `resources` ou `cgi-bin`!
  - Passar `target="../../../etc"` ou `target=".."` satisfaz `[ -d "/www/luci-static/$target" ]` e grava `luci.main.mediaurlbase="/luci-static/../../../etc"` e `user_theme="../../../etc"` no UCI!
  - Passar `target="resources"` ou `target="cgi-bin"` também passa `[ -d ... ]` (embora `features_payload:L1974` exclua `resources|cgi-bin|*.*` da lista de temas), quebrando a renderização do LuCI!
  - Pior: em `features_payload:L2065`, `current_theme` (derivado de `mediaurlbase`) é inserido **sem `json_escape`** no JSON — um diretório ou `target` com aspas/metacaracteres corrompe o JSON inteiro de `features`!
- **Confronto com upstream:** Em `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/runtime.uc` (`L157-L158`), o LuCI lê `luci.main.mediaurlbase`, extrai `basename(media)` para compilar `themes/<nome>/header` e emite `media` literalmente como base URL dos assets `<link href="...">`. Valores como `resources` ou `../../../etc` quebram a UI do LuCI.
- **Sugestão:** Validar `$target` estritamente como nome simples (`^[A-Za-z0-9_-]+$`), rejeitar `resources|cgi-bin` e verificar existência do template do tema (`/usr/share/ucode/luci/template/themes/$target/header.ut` ou `/usr/lib/lua/luci/view/themes/$target/header.htm`).
  - **Antes (`L2759-L2775`):**
    ```sh
    *)
        if [ -n "$target" ] && [ -d "/www/luci-static/$target" ]; then
            uci -q set luci.main.mediaurlbase="/luci-static/$target"
    ```
  - **Depois:**
    ```sh
    *)
        case "$target" in
            ''|resources|cgi-bin|*[!A-Za-z0-9_-]*)
                echo 'Tema invalido' >&2; return 2 ;;
        esac
        if [ -d "/www/luci-static/$target" ] && { [ -f "/usr/share/ucode/luci/template/themes/$target/header.ut" ] || [ -f "/usr/lib/lua/luci/view/themes/$target/header.htm" ]; }; then
            uci -q set luci.main.mediaurlbase="/luci-static/$target"
    ```
  - **Impacto:** Elimina path traversal em `mediaurlbase` e garante que só temas LuCI reais possam ser selecionados.

#### Sub-ficha 44.36: Ação `card-state-save` (`L2778-L2817`) — Nota: **C**
- **O que faz e papel arquitetural:** Salva o estado expandido/recolhido (`1`/`0`) de um card individual ou de um lote `k1:v1,k2:v2` em `equipe_dashboard.main.card_states`.
- **Contrato / chamadores:** `equipe-dashboard-control card-state-save <card_id> <0|1>` ou `card-state-save <k1:v1,k2:v2>` (sob `ark_mutation.lock`). Chamador real: `src/core/helpers.js:L1389` (`['card-state-save', cardId, val ? '1' : '0']`).
- **Auditoria de engenharia (`L5A-P1-210`):**
  1. **Injeção de valores não numéricos no modo bulk (`L2785-L2786`):** `new_states="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_:,')"` aceita pares como `foo:bar`, `foo:1:2` ou `:1`, que são gravados em UCI e posteriormente fazem `card-state-get` (`L2847`) emitir **JSON malformado** (`{"foo":bar}`)!
  2. **Corrupção quando `card_id` fica vazio após `tr -cd` (`L2788`, `L2805-L2808`):** se `$2` for `"---"` (só caracteres removidos), `card_id=""`, `found=0`, e `L2807` grava `:0` em `card_states`!
  3. **Falta de limite de tamanho** para `card_states` (pode crescer indefinidamente em Flash se receber chaves aleatórias).
- **Confronto com upstream:** `uci set equipe_dashboard.main.card_states=...` armazena string única em `/etc/config/equipe_dashboard` (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão:** Validar cada par `^[A-Za-z0-9_]+:[01]$` no modo bulk, rejeitar `card_id` vazio após sanitização, e impor teto de comprimento (ex.: 2048 bytes).
  - **Antes (`L2785-L2790`):**
    ```sh
    if [ -z "$card_val" ] && [ "${card_id#*:}" != "$card_id" ]; then
        new_states="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_:,')"
    else
        card_id="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_')"
        [ "$card_val" = "1" ] || card_val="0"
    ```
  - **Depois:**
    ```sh
    if [ -z "$card_val" ] && [ "${card_id#*:}" != "$card_id" ]; then
        old_ifs="$IFS"; IFS=','
        for pair in $card_id; do
            k="$(printf '%s' "${pair%%:*}" | tr -cd 'a-zA-Z0-9_')"
            v="${pair#*:}"
            [ -n "$k" ] || continue
            [ "$v" = "1" ] || v="0"
            [ -n "$new_states" ] && new_states="${new_states},"
            new_states="${new_states}${k}:${v}"
        done
        IFS="$old_ifs"
    else
        card_id="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_')"
        [ -n "$card_id" ] || { echo "error: invalid card_id" >&2; return 2; }
        [ "$card_val" = "1" ] || card_val="0"
    ```
  - **Impacto:** Garante invariante `chave:[0|1]` em `card_states` e impede corrupção de JSON em `card-state-get`.

#### Sub-ficha 44.37: Ação `card-state-get` (`L2818-L2853`) — Nota: **B**
- **O que faz e papel arquitetural:** Lê o estado salvo de um card específico (`$2`) ou serializa todos os pares de `equipe_dashboard.main.card_states` como objeto JSON.
- **Contrato / chamadores:** `equipe-dashboard-control card-state-get [card_id]` (read-only via `*-get`). Sem chamador JS ativo localizado (utilitário CLI/API).
- **Auditoria / Upstream (`L5A-P1-210`):** Na `L2847`, `printf '"%s":%s' "$k" "${v:-0}"` emite `$v` sem validação numérica e `$k` sem sanitização — qualquer valor corrompido em `card_states` (inclusive via `card-state-save` bulk `L2786`) produz **JSON inválido** (`{"foo":bar}` ou `{"a\"b":1:2}`), e `for pair in $current_states` na `L2826`/`L2841` sem `set -f` sofre globbing se UCI contiver `*`.
- **Sugestão:** Sanitizar `$k` (`tr -cd 'a-zA-Z0-9_'`), normalizar `$v` para `0|1` e envolver o `for` com `set -f`/`set +f`.
  - **Antes (`L2841-L2849`):**
    ```sh
    for pair in $current_states; do
        k="${pair%%:*}"
        v="${pair#*:}"
        if [ -n "$k" ]; then
            [ "$first" -eq 0 ] && printf ','
            first=0
            printf '"%s":%s' "$k" "${v:-0}"
        fi
    done
    ```
  - **Depois:**
    ```sh
    set -f
    for pair in $current_states; do
        k="$(printf '%s' "${pair%%:*}" | tr -cd 'a-zA-Z0-9_')"
        v="${pair#*:}"; [ "$v" = "1" ] || v="0"
        if [ -n "$k" ]; then
            [ "$first" -eq 0 ] && printf ','
            first=0
            printf '"%s":%s' "$k" "$v"
        fi
    done
    set +f
    ```
  - **Impacto:** Garante JSON estritamente válido independentemente do conteúdo de `card_states`.

---

### 45. `features_payload()` (aninhada em `handle_ezsetup`, `root/usr/lib/ark/modules/ezsetup.sh:L1864-L2137`) — Nota: **D**
- **O que faz e papel arquitetural:** Constrói o payload JSON mestre do painel ARK Router (idioma, título, perfil operacional, modo de rede, tema, todos os 23 recursos via `feature_json`, bypass Speedify, telemetria/e-mail Starlink, perfil de silício/hardware, HTTPS/CA e metadados de update).
- **Contrato / forma correta de chamar:** `features_payload` (sem argumentos; definida e invocada exclusivamente dentro do bloco `features)` de `handle_ezsetup()` na `L2138`). Requer `common.sh`, `feature_json()`, `ark_package_manager()`, `ark_operation_profile()`, `detect_hardware_silicon_profile()` (`system_hardware_leds.sh:L972`), `starlink.sh`, `speedify.sh`, `adblock.sh`, `vpn.sh`. Read-only (exceto cache `/tmp/ark-iw-info.cache`). Imprime objeto JSON completo em stdout; retorna `0`.
- **Chamadores reais e ordem:** Único chamador: `ezsetup.sh:L2138` (dentro de `handle_ezsetup` ação `features`, invocada por `src/modules/lifecycle.js:L34,L57` e warmup `ark-hardware-tune`).
- **Auditoria de engenharia:** **Defeitos críticos e sérios acumulados (`L5A-P0-206`, `L5A-P1-205`, `L5A-P2-201`, `L5A-P2-202`, `L5A-P2-203`, `L5A-P2-207`):**
  1. **Exposição em texto claro de credenciais de e-mail/API (`L2100`, `L2108`, `L2111-L2113`, `L5A-P0-206`):** lê `starlink_telemetry.email.resend_api_key` (`sl_key`) e `starlink_telemetry.email.smtp_pass` (`sl_smtp_pass`) e os serializa em texto claro no JSON de `features` — que é salvo em `/tmp/ark-features.cache` (`0644`, legível por qualquer processo local) e trafega em toda chamada de polling do painel!
  2. **Escopo global massivo — zero `local` (`L5A-P1-205`):** ~75 variáveis de estado e telemetria (incluindo `manager`, `appearance`, `primary`, `secondary`, `title`, `cert`, `key`, `board`, `cpu_cores`, `sl_key`, `sl_smtp_pass` e `has_native_hw_queues`) não têm `local`, vazando inclusive as credenciais `sl_key` e `sl_smtp_pass` para o ambiente da shell após o retorno!
  3. **JSON vulnerável a corrupção por campos não escapados / não validados (`L5A-P1-205`):**
     - `L2065`: `$network_mode`, `$manager`, `$current_theme`, `$avail_themes`, `$appearance`, `$primary`, `$secondary` são emitidos **sem `json_escape`** (em especial `current_theme` via `uci get luci.main.mediaurlbase`, agravado pelo Path Traversal `L5A-P0-205`, e nomes de pastas em `/www/luci-static/*` na `L1977`!).
     - `L2090-L2091`: `bypass="$("$cli" -s show streamingbypass 2>/dev/null || printf '{}')"` — interpolado cru em `,"speedify_bypass":%s`; saída vazia com rc=0 ou erro texto quebra `JSON.parse`.
     - `L2110`: `$(starlink_active_wan_get)` sem `json_escape`.
     - `L2111`: `"max_history_hours":%s` (`$sl_max_h`) e `"email_interval":%s` (`$sl_interval`) emitidos como números JSON crus sem validação numérica!
  4. **Falsos positivos de detecção Wi-Fi (`L1938-L1946`, `L5A-P1-205`):**
     - `L1939`: `grep -qE '11ax|HE' /etc/config/wireless` dá positivo para **qualquer SSID ou senha contendo `HE`** (ex.: `HELLO`, `THE_NET`)!
     - `L1940-L1944`: o `if` interno testa `|| [ "$wifi_be" = true ]`, tornando o bloco tautológico e forçando `wifi_320=true` em qualquer roteador Wi-Fi 7 mesmo dual-band 2.4/5 GHz sem 6 GHz/320 MHz; além disso, `grep -qE '320' /etc/config/wireless` e `grep -qE '160' /etc/config/wireless` (`L1945`) casam números em SSIDs, senhas, MACs ou comentários!
  5. **Escrita não atômica de `/tmp/ark-iw-info.cache` (`L1935-L1937`):** `iw list 2>/dev/null > "$iw_cache"` pode ser lido truncado por chamadas concorrentes de `features` (usar `.$$.tmp` + `mv -f`).
  6. **Duplicação, heurísticas rígidas e variável morta (`L5A-P2-201`, `L5A-P2-203`, `L5A-P2-207`):**
     - `speedtest_installable=true` (`L1866`) é sobrescrita na `L2006` e nunca lida (SC2034).
     - `mem_total_kb` / `mem_total_mb` é computado **duas vezes** (`L1931-L1932` e `L2045-L2046`), duplicando `ark_mem_total_kb()`.
     - Frequência de CPU (`L1883-L1889`) consulta apenas `cpu0/cpufreq/...` e ignora `cpufreq/policy*/scaling_cur_freq` (`AL-ARK-023`).
     - `wifi_maxpower_enabled` (`L2124-L2126`) assume `country=PA` apenas em `radio0`/`radio1` (`L5A-P2-207`).
     - Textos `*_reason` em PT-BR hardcoded (`L1961-L2060`, `L5A-P2-202`).
- **Confronto com upstream:**
  - `https://openwrt.org/docs/guide-user/network/wifi/basic`: no `/etc/config/wireless`, a capacidade de largura/modo reside em `option htmode 'HE160'` / `'EHT320'` (nunca substring solta `HE`/`160`/`320` em qualquer linha do arquivo).
  - `AL-ARK-023` (guardrail ativo do projeto): sysfs de cpufreq em ARM/Filogic modernos também expõe `/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq`.
- **Sugestão:** Mover `features_payload()` para função de topo com declarações `local`, **remover `resend_api_key` e `smtp_pass` do JSON** (emitindo booleanos `has_resend_api_key`/`has_smtp_pass`), escapar todos os campos string com `json_escape`, validar inteiros e JSON do `speedify_cli`, restringir `grep` em `/etc/config/wireless` a `option htmode` e gravar `iw_cache` atomicamente.
  - **Antes (`L1935-L1945`, `L2065`, `L2090-L2091`, `L2100-L2113`):**
    ```sh
    if [ ! -s "$iw_cache" ]; then
        iw list 2>/dev/null > "$iw_cache" || true
    fi
    if grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null || grep -qE '11ax|HE' /etc/config/wireless 2>/dev/null; then wifi_ax=true; fi
    if [ "$wifi_be" = true ] || grep -qE 'Supported Channel Width: 320 MHz|EHT320|HT320' "$iw_cache" 2>/dev/null || grep -qE '320' /etc/config/wireless 2>/dev/null; then
        if grep -qE 'Supported Channel Width: 320 MHz|EHT320|HT320|320' "$iw_cache" 2>/dev/null || grep -qE '320' /etc/config/wireless 2>/dev/null || [ "$wifi_be" = true ]; then
            wifi_320=true
        fi
    fi
    ...
    bypass='{}'; speedify_runtime_running && [ -n "$cli" ] && bypass="$("$cli" -s show streamingbypass 2>/dev/null || printf '{}')"
    ...
    sl_key="$(uci -q get starlink_telemetry.email.resend_api_key || true)"
    sl_smtp_pass="$(uci -q get starlink_telemetry.email.smtp_pass || true)"
    printf '...,"resend_api_key":"%s",...,"smtp_pass":"%s","email_interval":%s}' ... "$(json_escape "$sl_key")" ... "$(json_escape "$sl_smtp_pass")" "$sl_interval"
    ```
  - **Depois:**
    ```sh
    if [ ! -s "$iw_cache" ]; then
        iw list 2>/dev/null > "$iw_cache.$$.tmp" && mv -f "$iw_cache.$$.tmp" "$iw_cache" || rm -f "$iw_cache.$$.tmp"
    fi
    if grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null || grep -qE "option[[:space:]]+htmode[[:space:]]+'?(HE|EHT)" /etc/config/wireless 2>/dev/null; then wifi_ax=true; fi
    if grep -qE 'Supported Channel Width: 320 MHz|EHT320' "$iw_cache" 2>/dev/null || grep -qE "option[[:space:]]+htmode[[:space:]]+'?EHT320" /etc/config/wireless 2>/dev/null; then wifi_320=true; fi
    if grep -qE 'Supported Channel Width: 160 MHz|HE160|VHT160|EHT160' "$iw_cache" 2>/dev/null || grep -qE "option[[:space:]]+htmode[[:space:]]+'?(VHT|HE|EHT)160" /etc/config/wireless 2>/dev/null; then wifi_160=true; fi
    ...
    bypass='{}'
    if speedify_runtime_running && [ -n "$cli" ]; then
        _bp="$("$cli" -s show streamingbypass 2>/dev/null || true)"
        printf '%s' "$_bp" | jsonfilter -e '@' >/dev/null 2>&1 && bypass="$_bp"
    fi
    ...
    sl_has_key=false; [ -n "$(uci -q get starlink_telemetry.email.resend_api_key 2>/dev/null || true)" ] && sl_has_key=true
    sl_has_pass=false; [ -n "$(uci -q get starlink_telemetry.email.smtp_pass 2>/dev/null || true)" ] && sl_has_pass=true
    case "$sl_max_h" in ''|*[!0-9]*) sl_max_h=25 ;; esac
    case "$sl_interval" in ''|*[!0-9]*) sl_interval=24 ;; esac
    # Emitir has_resend_api_key/has_smtp_pass (nunca segredos em plaintext no cache /tmp!) e aplicar json_escape em current_theme/avail_themes/network_mode/appearance/primary/secondary
    ```
  - **Impacto:** Fecha vazamento crítico de credenciais de e-mail/API em `/tmp/ark-features.cache`, elimina corrupção de JSON no painel e corrige detecção de Wi-Fi 6/7 e 160/320 MHz.

---

## Achados

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L5A-P0-201` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L124-L126,L144-L148,L173-L190` | `cleanup_speedify_residue()` remove arquivos diretamente em `/overlay/upper/` com OverlayFS montado (comportamento indefinido no kernel), apaga bibliotecas compartilhadas (`libcrypto.so.3`, `libssl.so.3`, `libstdc++.so.6`, `libpcre2-8.so`, `libcap`, `libbz2`, `libkeyutils`) e metadados `apk` sem checar dependentes, usa glob sem aspas expandido no CWD, e `cleanup_installed_count()`/`cleanup_recommended()` recomendam essa exclusão mesmo sem Speedify instalado. | [Linux `overlayfs.rst` v6.12 (L613-619)](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/filesystems/overlayfs.rst?h=v6.12); [OpenWrt managing_packages](https://openwrt.org/docs/guide-user/additional-software/managing_packages) |
| `L5A-P0-202` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L611-L618,L2237-L2250,L2277-L2306` | `self-update-start` realiza checagem SHA-256 **fail-open** (instala normalmente se `sha256sums-v*.txt` falhar download, omitir o asset ou `clean_latest` for vazio em `--force`), sem assinatura criptográfica (`apk add --allow-untrusted` + hash sem `usign`), e `manual-update-start` não valida assinatura nem identidade do pacote antes de instalar e rodar `postinst` como root. | [apk-tools v3.0.0 `doc/apk.8.scd` (L117)](https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd) |
| `L5A-P0-203` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L602,L639-L733` | Contingência de `ark_install_package_file()` extrai tarball sem proteção contra Zip Slip / path traversal / symlinks maliciosos antes de `cp -a` na raiz, usa diretórios previsíveis em `/tmp`, engole `ENOSPC` com `\|\| true` (`L693`), remove o perfil oposto (`L602`) antes de validar/instalar o novo pacote (deixando o roteador sem o pacote em falha), e `tar` não consegue descompactar pacotes OpenWrt 25.x APKv3 binários (ADB `0x676b6370`). | [OpenWrt `main` `include/package-pack.mk` (L610-615)](https://raw.githubusercontent.com/openwrt/openwrt/main/include/package-pack.mk); [apk-tools v3.0.0 `src/apk_adb.h` (L6)](https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/apk_adb.h) |
| `L5A-P0-204` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L2567-L2569` | Fallback de `feature-install irqbalance` no `opkg` executa `opkg install http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/packages/irqbalance_1.8.0-1_arm_cortex-a7_neon-vfpv4.ipk` via **HTTP em texto claro** (RCE por MITM como root) e com arquitetura/release fixas incompatíveis com MIPS/AArch64/x86_64/OpenWrt 21.02–24.10. | [OpenWrt `opkg` docs](https://openwrt.org/docs/guide-user/additional-software/opkg) |
| `L5A-P0-205` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L2727-L2777` | **Path Traversal** na ação `theme`: `[ -d "/www/luci-static/$target" ]` aceita `../../../etc`, `..`, `resources` ou `cgi-bin`, gravando `luci.main.mediaurlbase="/luci-static/$target"` e `user_theme="$target"`, quebrando a compilação de tema/assets no LuCI e permitindo corromper o JSON de `features` (`current_theme` sem `json_escape`). | [OpenWrt LuCI `openwrt-24.10` `runtime.uc` (L157-158)](https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/runtime.uc) |
| `L5A-P0-206` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L2100-L2113,L2138-L2140` | `features_payload()` serializa em texto claro `starlink_telemetry.email.resend_api_key` e `starlink_telemetry.email.smtp_pass` no payload de polling `features`, e `handle_ezsetup` grava esse JSON em `/tmp/ark-features.cache` sem `umask 077`/`chmod 600` (arquivo `0644` legível por qualquer usuário local em `/tmp`). | [OpenWrt `uci` docs](https://openwrt.org/docs/guide-user/base-system/uci) |
| `L5A-P0-207` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L958-L1055,L1442-L1533,L1519,L1788-L1793` | Exposição/vazamento de senhas no EZ Setup: `ez-setup-save` recebe `admin_password` (root), senhas PPPoE e chaves Wi-Fi via `argv` (`/proc/<pid>/cmdline`) e salva `/etc/config/equipe_dashboard` sem `chmod 600`; `ez-setup-apply` executa `ez_backup` (Passo 1, sem `umask 077`) **antes** de apagar `admin_password`/`wan*_password`, copiando a senha root para `/tmp/ark-router-ezsetup-backup-*.tar.gz` (`0644`); nunca apaga `main_key`/`guest_key` de `setup` nem protege `/etc/config/wireless`; `ez_json()` devolve senhas PPPoE/Wi-Fi em plaintext (e usa fallback `@wifi-iface[1].key` em `cur_guest_key`, vazando senha da 5 GHz). | [OpenWrt `uci` docs](https://openwrt.org/docs/guide-user/base-system/uci); [OpenWrt `wifi/basic`](https://openwrt.org/docs/guide-user/network/wifi/basic) |
| `L5A-P0-208` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L1490-L1491,L1683-L1716` | Validação fraca de `wan2_port` em `ez-setup-save` (`lan[0-9]*\|eth[0-9]*`) permite sufixos arbitrários (espaços, `;`, `/`, `..`, metacaracteres) que propagam para `remove_lan_port`, `add_lan_port`, `network.wan2.device`, `ark_ensure_phys_device_mtu` e `ensure_sqm_section`. | [OpenWrt `uci` docs](https://openwrt.org/docs/guide-user/base-system/uci) |
| `L5A-P0-209` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L1695-L1697,L1711` | Dois bugs reais no Passo 5 (WAN2) de `ez-setup-apply`: (a) `uci set network.wan2.device`/`ifname` roda **antes** de `apply_wan_proto` criar `network.wan2=interface`, falhando silenciosamente na `UCI_ASSERT(ctx, ptr->s \|\| ...)` na primeira configuração de WAN2; (b) erro de precedência `&& \|\|` em `[ -n "$zone" ] && firewall_zone_has_network ... \|\| uci add_list "firewall.$zone.network=wan2"` tenta escrever `firewall..network=wan2` quando `$zone` é vazio. | [OpenWrt `uci` `list.c` (L681-693)](https://raw.githubusercontent.com/openwrt/uci/master/list.c) |
| `L5A-P0-210` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L1747-L1786` | Bugs de interface e ordem de reinício nos Passos 6–7 de `ez-setup-apply`: (a) `ensure_sqm_section` (`L1753`) recebe nome lógico `wan` ou porta bruta em vez do Linux netdev (`pppoe-wan`, `eth0`, `eth0.2`), fazendo `start-sqm` abortar (`[ ! -d /sys/class/net/$IFACE ]`); (b) `apply_guest_tc_limit` (`L1766`) roda antes de `network reload` (`L1770`), falhando antes de `br-guest` existir; (c) `network reload` é assíncrono (`ubus`) e `sleep 1` não aguarda PPPoE; (d) `/etc/init.d/mwan3 restart` (`L1777`) e `sqm restart` (`L1774`) sobem serviços mesmo desativados (`wan2_enabled=0` ou `user_disabled=1`). | [`sqm-scripts` `src/start-sqm` (L37-40)](https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/start-sqm); [OpenWrt `netifd` `etc/init.d/network` (L32)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/network); [OpenWrt `mwan3` `etc/init.d/mwan3` (L28-45)](https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3) |
| `L5A-P0-211` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L88-L94,L128-L138,L202-L206,L404-L455` | Conflito estrutural entre `apk del`/`opkg remove` e `DEPENDS` do `Makefile:L29,L46`: no `apk` (OpenWrt 25.x), `apk del` sem `-r` retorna `0` sem remover dependências de `luci-app-ark-router` (`sqm`, `mwan3`, `nlbwmon`, `upnp`, `irqbalance`, `zerotier`, `updater`, `translations`), gerando falso sucesso e marcando `user_removed=1` com pacotes ainda na Flash; no `opkg`, `opkg remove` falha por dependência reversa. Ademais, `upnp` omite `miniupnpd-iptables` (`L92`, `L410`). | [apk-tools v3.0.0 `src/app_del.c` (L105-185)](https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/app_del.c); [opkg-lede `libopkg/opkg_remove.c` (L43-48,L155)](https://raw.githubusercontent.com/openwrt/opkg-lede/master/libopkg/opkg_remove.c); [OpenWrt `miniupnpd/Makefile` (L42-54)](https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile) |
| `L5A-P0-212` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L60-L65,L244,L2451` | `feature_active speedtest` retorna `0` sempre que `wget` ou `curl` existir (presente em todo OpenWrt), fazendo `feature_missing_installable speedtest` retornar sempre `1` e `feature-install speedtest` (`L2451`) responder `installed` sem jamais invocar `prepare_speedtest`, contradizendo `feature_json speedtest` (`L1228-1246`). | [OpenWrt `uclient-fetch.c`](https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c) |
| `L5A-P0-213` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L1074-L1092,L1591,L1636-L1646` | `ez_apply_wifi_iface()` força `encryption=psk2` em hardware não-QCA, destruindo WPA3 (`sae`/`sae-mixed`), quebrando rádios **6 GHz** (onde `hostapd` proíbe `WPA-PSK`) e criando AP inacessível quando `$key` está vazio; `ez-setup-apply` copia `$main_key` (senha da LAN privada) para `guest_radio0`/`guest_radio1` quando visitante está desativado (`L1643-L1644`) e usa senha fixa fraca `visitante1234` (`L1591`). | [`hostapd` `hostap_2_11` `src/ap/ap_config.c` (L1207-1226)](https://w1.fi/cgit/hostap/plain/src/ap/ap_config.c?h=hostap_2_11); [OpenWrt `openwrt-24.10` `hostapd.sh` (L715-734)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh) |
| `L5A-P0-214` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L1094-L1140` | `ez_apply_guest_network()` usa apenas sintaxe OpenWrt 21.02+ (`config device` + `network.guest.device='br-guest'`), incompatível com **OpenWrt 19.07** (cujo `netifd` ignora `option device` e exige `option type 'bridge'`/`ifname`), não verifica colisão de `192.168.20.1/24` com `network.lan.ipaddr`, e no modo `enabled=0` não desabilita `network.guest`. | [OpenWrt `netifd` `openwrt-19.07` `interface.c` (L55)](https://raw.githubusercontent.com/openwrt/netifd/openwrt-19.07/interface.c); [OpenWrt `netifd` `master` `interface.c` (L84)](https://raw.githubusercontent.com/openwrt/netifd/master/interface.c) |
| `L5A-P0-215` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L336,L347,L400,L453,L579-L592,L2448` | Contaminação de filesystem do host sob sandbox (`ARK_ROOT` definido): múltiplos `rm -f "${ARK_ROOT}/..." /etc/rc.d/... /tmp/...` apagam caminhos reais no host, e `ark_remove_opposite_profile()` opera diretamente em `/etc/config/` ignorando `ARK_ROOT`. | Guardrail de arquitetura `10-spec-driven-governance.md` e `root/usr/sbin/equipe-dashboard-control:L6` |
| `L5A-P0-216` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L1142-L1157,L1450-L1451,L1763` (e chamador `wifi.sh:L902`) | Mismatch de faixa em `ez_apply_guest_limit()` (`upload` `128..100000`, `download` `0..100000`) vs `ez-setup-save` (`valid_sqm_rate` `0..100000000`): valores aceitos no rascunho derrubam `ez-setup-apply` no Passo 6 após modificar Wi-Fi/WAN; além disso, `wifi.sh:L902` chama `ez_apply_guest_limit 1 "${guest_upload:-0}" "${guest_download:-0}"` passando `upload=0` e ignorando o `return 1`. | `root/usr/lib/ark/modules/sqm.sh:L1345-L1366` e `root/usr/lib/ark/modules/wifi.sh:L902` |
| `L5A-P0-217` | P0 | `root/usr/lib/ark/modules/ezsetup.sh:L737-L795` | `ark_http_get()` e `ark_http_download()` usam wrappers `ark_*_tls` que fazem **downgrade silencioso de TLS** (`-k`/`--no-check-certificate`), expondo `ark_latest_release()` a MITM e captive portals HTTP 200; não validam esquema `https://` nem impõem limite de tamanho (risco de OOM em `$(...)`), e `uclient-fetch` na `L756` ignora `$header`. | [OpenWrt `uclient-fetch.c` (L568,L585,L675,L795)](https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c) |
| `L5A-P1-201` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L10-L22` | Carregamento monolítico incondicional de 13 arquivos (22.448 linhas + 2.855 de `ezsetup.sh` = 25.303 linhas) em toda invocação de `ezsetup.sh`, inclusive polls leves (`card-state-get`, `self-update-status`, `features`) e chamadas externas em `devices.sh:L1551,L1737,L2006,L2074`. | Medição real via `wc -l` e arquitetura modular `10-spec-driven-governance.md` |
| `L5A-P1-202` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L257-L402` | `ark_feature_toggle_internal()` viola preservação de estado (`saved_*`) em `hardware_tune` (hardcode de `netdev_max_backlog=1000`/`rps_sock_flow_entries=0`, sem `stop()` no init script) e `wireguard` (`desired=1` ignora `wgclient`), engole erros de ativação (`\|\| true`) retornando `0`, e limpeza `mwan3` (`L337-339`) remove só `ip rule` `2000..2255`, deixando órfãs `1001..1250`, `3001..3250` e IPv6. | [OpenWrt `mwan3.sh` `openwrt-24.10` (L244-251,L530-532,L552)](https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh) |
| `L5A-P1-203` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L863-L954,L2351-L2375` | `apply_operation_profile()` sobrescreve motor SQM (`hfsc_fq_codel`) e opções CAKE sem `saved_*` (com blocos `gamer`/`standard` quase duplicados), grava tarball com `wireless`/`network`/`equipe_dashboard` dentro de `/etc/config/ark_last_profile_backup.tar.gz` e `/tmp` (`0644`, desgaste de Flash e inclusão recursiva em backups), e `profile restore` restaura `network`/`wireless` antigos sem recarregá-los e reinicia `rpcd` sincronamente antes de responder JSON. | [`sqm-scripts` `src/run-openwrt.sh` (L65-70)](https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh); [OpenWrt `sbin/sysupgrade` (L248-324)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade) |
| `L5A-P1-204` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L2167-L2323` | Workers de `self-update-start` e `manual-update-start` correm fora de `ark_mutation.lock` sem `.pid` (deadlock permanente em `"state":"running"` após `SIGKILL`/OOM); `self-update-start` vaza `/tmp/ark-router-self-update` na RAM e reporta erro de `/overlay` quando falta `/tmp`; `manual-update-start` não checa espaço, omite `$3` (quebrando `ark_remove_opposite_profile`) e interpola `$installed_after` sem `json_escape` (`L2320`). | [OpenWrt `apk.8.scd`](https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd) |
| `L5A-P1-205` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L1159-L1407,L1864-L2137` | `features_payload()` (aninhada, ~75 globais sem `local`) e `feature_json()` (vaza `package`/`active`/`ip`/`wg_bin`): saída de `speedify_cli` (`adapters`, `settings`, `bypass`) interpolada crua em JSON, `current_theme`/`avail_themes`/`network_mode`/`sl_max_h`/`sl_interval` sem escape/validação, `grep -qE '11ax\|HE\|160\|320'` sobre `/etc/config/wireless` e `if` tautológico de `wifi_320` geram falsos positivos em SSIDs/senhas, `iw_cache` gravado não-atomicamente e `client_hs` multi-peer quebra `wireguard`. | [OpenWrt `wifi/basic`](https://openwrt.org/docs/guide-user/network/wifi/basic); [OpenWrt `apk.8.scd`](https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd) |
| `L5A-P1-206` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L225-L226,L237` | `feature_active()` marca `nlbwmon`, `upnp` e `history` como ativos pela simples presença de `/etc/config/nlbwmon`, `/etc/config/upnpd` ou `/tmp/equipe-traffic-history.csv`, mascarando daemons parados ou crashed no painel. | [OpenWrt `uci` docs](https://openwrt.org/docs/guide-user/base-system/uci) |
| `L5A-P1-207` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L1795-L1853,L2441-L2719` | Jobs de instalação assíncronos: (a) `ez-setup-install-stage` e `feature-install-missing-stage` ausentes de `ark_is_readonly_action()` (`common.sh:L3464`) adquirem `ark_mutation.lock` e limpam caches a cada poll; (b) `feature-install usteer` em `opkg` (`L2530-2531`) remove `wpad-basic* --force-depends` antes de confirmar `wpad-mbedtls` (risco de ficar sem Wi-Fi); (c) `feature-install` não reverte `enabled=1`/`user_removed=0` em erro; (d) `ez-setup-install-modules` sem `.pid`, sem `ark_ensure_working_distfeeds`, sem `mv` atômico e sem `rm -f /tmp/ark-features.cache`; (e) `zram` instala `kmod-zram` mas remove `zram-swap`; (f) fallback `ps w` em `*-status` omite `curl`/`uclient-fetch`. | [OpenWrt `zram-swap/Makefile` (L15-24)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/zram-swap/Makefile); `root/usr/lib/ark/common.sh:L3464` |
| `L5A-P1-208` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L1409-L2855` | `handle_ezsetup()` não tem ramo default `*)` (comandos roteados por wildcards de `equipe-dashboard-control:L326`, como `self-update-apply`/`manual-update-apply`, retornam `exit 0` silencioso), usa `exit` em vez de `return` em toda a biblioteca, e `profile`/`feature-dev-mode`/`feature-menu-policy` sem `$2` disparam lock de mutação em `ark_is_readonly_action()`. | `root/usr/sbin/equipe-dashboard-control:L326`, `root/usr/lib/ark/common.sh:L3468`, `src/core/formatters.js:L298` |
| `L5A-P1-209` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L1429-L1576,L1666-L1699` | Em `ez-setup-save`/`ez-setup-apply`: (a) `language` no `ez-setup-save` não sincroniza `luci.main.lang`; (b) Passo 2 engole falhas de `passwd` (`\|\| true`) e apaga `admin_password`; (c) Passo 3 sobrescreve/apaga `dnsmasq` `noresolv`/`server` sem `saved_*`; (d) Passo 5 ignora códigos de retorno de `apply_wan_proto` e `apply_wan_modem_access`; (e) loops `for` sem `set -f` em `$val`/`$value`/`$servers`/`$modules`. | [OpenWrt `dnsmasq.init` `openwrt-24.10` (L991,L1107-1112)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init) |
| `L5A-P1-210` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L2778-L2853` | `card-state-save` no modo bulk (`L2786`) aceita valores não numéricos (`foo:bar`, `foo:1:2`), fazendo `card-state-get` (`L2847`) emitir JSON inválido; no modo unitário, `$card_id` esvaziado por `tr -cd` grava `:0` corrompendo `card_states`. | [OpenWrt `uci` docs](https://openwrt.org/docs/guide-user/base-system/uci) |
| `L5A-P1-211` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L542-L550,L564-L593,L811-L859` | `ark_remove_opposite_profile()` preserva só 3 dos 5 `conffiles` do `Makefile` (omite `equipe_perf` e `starlink_telemetry`), vaza `old_pkg` e usa `/tmp` previsível (`0644`); `ark_installed_profile()` força migração `lite`->`full` em ARM64 mesmo quando o usuário escolheu `lite`; `ark_update_json()` usa `need_overlay_kb=650` fixo mesmo migrando para `full`, não valida `repo`, vaza `clean_latest`/`url` e chama `ark_latest_changelog()` mesmo offline (+20s). | `Makefile:L23-L72` |
| `L5A-P1-212` | P1 | `root/usr/lib/ark/modules/ezsetup.sh:L192-L216` | `cleanup_apply_keys()` cria backup `sysupgrade -b` em `/tmp` sem `umask 077`/`chmod 600` (expondo `/etc/shadow` e senhas UCI), mascara falhas de `apk del`/`opkg remove` com `\|\| true` imprimindo `ok`, e dispara reinício de `rpcd`/`uhttpd` em background sem `</dev/null`. | [OpenWrt `sbin/sysupgrade` (L248-324)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade) |
| `L5A-P2-201` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L258,L864,L1175-L1209,L1461,L1483,L1499,L1670,L1700,L1801..L2688` | Higiene POSIX / `shellcheck`: `[ ... -a ... ]` obsoleto (SC2166 em `L1670`/`L1700`), `tr ',;\t' '  '` com comprimentos desiguais (`L1461`/`L1483`/`L1499`), 14 ocorrências de `echo done` sem aspas (SC1010), 7 `local x="$(...)"` (SC2155 em `L1175-1209`), e 9 variáveis não utilizadas (`s`, `dev`, `active_sections`, `network_section`, `sqm_section`, `wan_device`, `wan_count`, `mem_total_kb`, `speedtest_installable`). | Saída real de `shellcheck -s sh -e SC3043 -S warning` |
| `L5A-P2-202` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L100-L122,L1291-L1296,L1961-L2060,L2196` | Textos descritivos/razões enviados no JSON estão hardcoded em PT-BR no backend (`cleanup_label`, `cleanup_desc`, `feature_json`, `features_payload`), ignorando `ark_language()` (`en`/`es`). | Arquitetura i18n tripla (`AGENTS.md`) |
| `L5A-P2-203` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L62,L154-L155,L508-L518,L1175,L1239,L1931,L2045` | Forks redundantes de `df -k /overlay`, `df -k /tmp` e `awk '/MemTotal:/'` em vez de reutilizar `ark_overlay_avail_kb()`, `ark_tmp_avail_kb()` e `ark_mem_total_kb()` (inclusive 2 leituras de `/proc/meminfo` na mesma execução de `features_payload`: `L1931` e `L2045`), e `df -k` sem `-P` nem fallback `/` para imagens `ext4` em `ark_overlay_avail_kb()`. | POSIX `df -kP` |
| `L5A-P2-204` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L457-L468` | `ark_enforce_saved_feature_policies()` duplica lista hardcoded de 20 recursos (omitindo `speedtest`) e não checa `ark_mutation.lock` quando chamada diretamente (guardrail `AL-ARK-021`). | Guardrail `AL-ARK-021` (`.agents/rules/00-aprendizados-ativos.md`) |
| `L5A-P2-205` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L761-L777` | `ark_http_download()` é código morto (zero chamadores no repositório após migração para `ark_http_download_strict`), mantendo superfície insegura de download com downgrade TLS. | Busca `rg -n 'ark_http_download\b' root/ tests/` |
| `L5A-P2-206` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L470-L480,L1858,L2149` | `version_gt()` limita comparação a 4 segmentos numéricos e descarta pré-releases via `normalize_version`; `date -r "$cache" +%s` cai silenciosamente em `0` sem fallback ou aviso se falhar. | [OpenWrt BusyBox `Config-defaults.in` `openwrt-24.10` (L559-564)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in) |
| `L5A-P2-207` | P2 | `root/usr/lib/ark/modules/ezsetup.sh:L1883-L1912,L2124-L2126,L2263-L2265,L2310-L2312` | Heurísticas rígidas: `cpu_freq_mhz` ignora `cpufreq/policy*/scaling_cur_freq` (`AL-ARK-023`), `wifi_maxpower_enabled` testa apenas `radio0`/`radio1` igual a `PA`, e a limpeza pós-update de `speedtest-go` contempla apenas `apk` (omitindo `opkg`). | Guardrail `AL-ARK-023` (`.agents/rules/00-aprendizados-ativos.md`) |

**Resumo quantitativo dos achados:** **17 P0**, **12 P1**, **7 P2** (total: **36 achados**).

---

## Referências consultadas

Todas as URLs abaixo foram abertas e verificadas diretamente (HTTP 200) durante esta auditoria:

1. **Linux Kernel `v6.12` — OverlayFS (`Documentation/filesystems/overlayfs.rst`, L613-L625):**
   https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/filesystems/overlayfs.rst?h=v6.12
2. **Alpine `apk-tools` `v3.0.0` — `doc/apk.8.scd` (`--allow-untrusted`, `--force-overwrite`):**
   https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk.8.scd
3. **Alpine `apk-tools` `v3.0.0` — `doc/apk-del.8.scd` (`--rdepends`):**
   https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk-del.8.scd
4. **Alpine `apk-tools` `v3.0.0` — `doc/apk-package.5.scd`:**
   https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/doc/apk-package.5.scd
5. **Alpine `apk-tools` `v3.0.0` — `src/app_del.c` (L74-L185, comportamento de `apk del` com dependências reversas):**
   https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/app_del.c
6. **Alpine `apk-tools` `v3.0.0` — `src/apk_adb.h` (L6, `ADB_SCHEMA_PACKAGE`):**
   https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.0/src/apk_adb.h
7. **OpenWrt `opkg-lede` `master` — `libopkg/opkg_remove.c` (L43-L48, L152-L156):**
   https://raw.githubusercontent.com/openwrt/opkg-lede/master/libopkg/opkg_remove.c
8. **OpenWrt `uclient` `master` — `uclient-fetch.c` (L395, L568, L585, L675, L795):**
   https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c
9. **OpenWrt `uci` `master` — `list.c` (L681-L706, `uci_set` assert e delete em valor vazio):**
   https://raw.githubusercontent.com/openwrt/uci/master/list.c
10. **OpenWrt `uci` `master` — `cli.c`:**
    https://raw.githubusercontent.com/openwrt/uci/master/cli.c
11. **OpenWrt `openwrt-24.10` — `package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh` (L247-L250, L630-L750):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh
12. **OpenWrt `openwrt-24.10` — `package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh` (L162-L300):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh
13. **`hostap` `hostap_2_11` — `src/ap/ap_config.c` (L1207-L1234, `hostapd_config_check_bss_6g` proibindo `WPA_KEY_MGMT_PSK` em 6 GHz):**
    https://w1.fi/cgit/hostap/plain/src/ap/ap_config.c?h=hostap_2_11
14. **OpenWrt `openwrt-24.10` — `package/network/config/netifd/files/etc/init.d/network` (L32, `ubus call network reload`):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/network
15. **OpenWrt `netifd` `openwrt-19.07` — `interface.c` (L55, apenas `ifname`, sem `device`) e `bridge.c` (`bridge_empty`):**
    https://raw.githubusercontent.com/openwrt/netifd/openwrt-19.07/interface.c
16. **OpenWrt `netifd` `master` — `interface.c` (L84-L86, `device` e `ifname`):**
    https://raw.githubusercontent.com/openwrt/netifd/master/interface.c
17. **OpenWrt `openwrt-19.07` — `package/base-files/files/bin/config_generate` (L64-L120):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/base-files/files/bin/config_generate
18. **OpenWrt `openwrt-24.10` — `package/base-files/files/bin/config_generate` (L90-L145):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/config_generate
19. **OpenWrt `openwrt-24.10` — `package/network/services/dnsmasq/files/dnsmasq.init` (L991, L1107-L1112):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init
20. **OpenWrt `openwrt-24.10` — `package/base-files/files/sbin/sysupgrade` (L248-L324):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade
21. **OpenWrt `openwrt-24.10` — `package/system/zram-swap/Makefile` (L15-L24):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/zram-swap/Makefile
22. **OpenWrt `main` — `include/package-pack.mk` (L610-L615, `apk mkpkg`):**
    https://raw.githubusercontent.com/openwrt/openwrt/main/include/package-pack.mk
23. **OpenWrt `openwrt-24.10` — `package/utils/busybox/Config-defaults.in` (L559-L564):**
    https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in
24. **OpenWrt `packages` `openwrt-24.10` — `net/mwan3/files/etc/init.d/mwan3` (L1-L45):**
    https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3
25. **OpenWrt `packages` `openwrt-24.10` — `net/mwan3/files/lib/mwan3/mwan3.sh` (L244-L251, L530-L553):**
    https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh
26. **OpenWrt `packages` `openwrt-24.10` — `net/miniupnpd/Makefile` (L29-L54):**
    https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile
27. **OpenWrt `luci` `openwrt-24.10` — `modules/luci-base/ucode/runtime.uc` (L154-L160, `mediaurlbase`):**
    https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/runtime.uc
28. **OpenWrt `luci` `openwrt-24.10` — `applications/luci-app-upnp/Makefile` (L10):**
    https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-upnp/Makefile
29. **Upstream `sqm-scripts` `master` — `src/run-openwrt.sh` (L40-L100):**
    https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh
30. **Upstream `sqm-scripts` `master` — `src/start-sqm` (L1-L40):**
    https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/start-sqm
31. **Upstream `sqm-scripts` `master` — `platform/openwrt/sqm-init` (L1-L35):**
    https://raw.githubusercontent.com/tohojo/sqm-scripts/master/platform/openwrt/sqm-init
32. **OpenWrt Docs — UCI, Wi-Fi Basic, OPKG e Managing Packages:**
    - https://openwrt.org/docs/guide-user/base-system/uci
    - https://openwrt.org/docs/guide-user/network/wifi/basic
    - https://openwrt.org/docs/guide-user/additional-software/opkg
    - https://openwrt.org/docs/guide-user/additional-software/managing_packages
