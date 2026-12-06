# Auditoria Técnica — Lote 7 (Parte 1): Build, Empacotamento `.apk`/`.ipk`, Bundler Frontend e Revisão/Testes Locais

- **Projeto:** ARK Router (`luci-app-ark-router`)
- **Versão auditada:** `2.2.31` (confirmada sem divergências entre `VERSION`, `root/usr/share/ark-router/VERSION`, `Makefile:L4` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"` e `src/core/header.js:L30` `ARK_BUILD_VERSION = '2.2.31'`)
- **Repositório canônico:** `GitHub/luci-app-ark-router` (`HEAD` = `9ed78c34`, tag `v2.2.31`)
- **Autor:** `lote7` | **Verificador designado:** `verifier-c`
- **Escopo desta Parte 1:** `Makefile` (e cobertura de todos os 126 arquivos versionados em `root/`), `scripts/build-apk-mac.py`, `scripts/build-ipk-mac.py`, `scripts/qos_package_deps.py` (dependência direta dos empacotadores), `scripts/build_frontend_bundle.py`, `scripts/offline-review.sh`, `tests/run_local_tests.sh` e execução real da bateria local/linters.
- **Partes complementares do Lote 7:**
  - `AUDIT_LOTE_7_parte2.md`: `scripts/generate_feature_contracts.py`, `tests/verify_feature_contracts.py` e `tests/feature_contracts.yaml` (contratos `ARK-*`).
  - `AUDIT_LOTE_7_parte3.md`: suíte `tests/` (fichas de cada arquivo de teste e matriz de cobertura contra `root/` e `src/`).

---

## 1. Resumo de Contagem e Comandos Reais

| Arquivo | Linhas | Itens/Funções encontradas | Auditadas | Comando de contagem usado |
| --- | ---: | ---: | ---: | --- |
| `Makefile` | 217 | 19 blocos/alvos/regras (+ 126 arquivos de `root/`) | 19/19 (+ 126/126) | `rg -n '^(define \|Package/\|include \|\$\(eval\|ARK_QOS_\|PKG_)' Makefile` e `git ls-files -s root \| wc -l` |
| `scripts/build-apk-mac.py` | 347 | 3 funções (`build_apk_variant`, `main`, `_safe_copy`) | 3/3 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build-apk-mac.py` |
| `scripts/build-ipk-mac.py` | 431 | 2 funções (`build_ipk_variant`, `main`) | 2/2 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build-ipk-mac.py` |
| `scripts/qos_package_deps.py` | 49 | 2 funções (`qos_dependencies`, `augment_qos_dependencies`) | 2/2 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/qos_package_deps.py` |
| `scripts/build_frontend_bundle.py` | 237 | 5 funções (`find_node`, `assemble_bundle`, `validate_syntax`, `build_i18n_assets`, `main`) | 5/5 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build_frontend_bundle.py` |
| `scripts/offline-review.sh` | 397 | 9 funções (`usage`, `pass`, `warn`, `fail`, `pick_python`, `is_shell_target`, `get_changed_files`, `get_added_lines_for_file`, `run_step`) | 9/9 | `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' scripts/offline-review.sh` |
| `tests/run_local_tests.sh` | 140 | 1 função (`check_node_syntax`) + 5 estágios | 1/1 | `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' tests/run_local_tests.sh` |
| **Total Parte 1** | **1.818** | **22 funções Python/Shell + 19 blocos `Makefile`** | **22/22 + 19/19** | — |

---

## 2. Evidência de Execução Real (Testes e Linters Somente-Leitura)

Verificação de working tree antes e depois de todas as execuções (`git status --short`): nenhum arquivo versionado foi modificado ou gerado. O diretório `dist/minified/` produzido pelo passo `[5/5]` de `tests/run_local_tests.sh` está no `.gitignore:L21`.

1. **`sh scripts/offline-review.sh --full`** (exit code `0`):
   ```text
   Arquivos analisados no diff: 0
     [PASS] Nenhum arquivo alterado no escopo 'working'
   --- Auditoria Determinística Offline Completa ---
     [PASS] build_frontend_bundle.py --check
     [PASS] audit_shell_scripts.py
     [PASS] audit_state_preservation.py --strict
     [PASS] audit_i18n.py --strict
     [PASS] audit_docs.py --strict
     [PASS] generate_code_map.py --check
     [PASS] verify_feature_contracts.py
     [PASS] shellcheck -s sh scripts/ralph-loop.sh & offline-review.sh & .githooks
   Resumo Offline Review: PASS=9 | WARN=0 | FAIL=0
   ```
2. **`bash tests/run_local_tests.sh`** (invocado sem prefixar `.antigravity-tools-env/bin` no `PATH`, conforme guardrail `AL-ARK-019`; exit code `0`):
   - `[1/5]` `scripts/audit_shell_scripts.py`: 9/9 subauditorias aprovadas.
   - `[2/5]` `node --check` em `src/core/*.js`, `src/modules/*.js`, `overview.js`, `telemetry.js`, `ark-theme.js`, `ark-guides.js`; `build_frontend_bundle.py --check` OK; `test_ui_capability_sync.cjs` (14 cenários) OK; `test_card_accordions.mjs` (13 testes) OK; `test_feature_remove_failures.py` (4 cenários) OK.
   - `[3/5]` 33 suítes Python executadas — 100% aprovadas (incluindo `test_wan_matrix.py`, `test_sqm_reliability.py`, `test_hardware_tune.py`, `test_netwatch.py`, `test_realtime_telemetry.py`, `test_offline_review.py` e todas as demais listadas em `tests/run_local_tests.sh:L84-116`).
   - `[4/5]` `verify_feature_contracts.py` (76 contratos, 7/7 negativos), `test_audit_documentation.py` (2 testes), `lab/test_interference_matrix.py` (13 testes), `audit_state_preservation.py --strict` (15 rotinas), `audit_i18n.py --strict` (EN=5460, ES=5460, 2238 strings), `audit_docs.py --strict`, `generate_code_map.py --check` — todos aprovados.
   - `[5/5]` `scripts/build_minified_assets.py` + `node --check` nos minificados `overview.js` e `telemetry.js` — aprovado.
3. **Execução manual dos 2 testes omitidos por `tests/run_local_tests.sh`:**
   - `/Users/user/.antigravity-tools-env/bin/python3 tests/test_port_topology_remap.py` -> `Ran 11 tests in 5.503s — OK` (exit code `0`).
   - `/Users/user/.antigravity-tools-env/bin/python3 tests/test_md_review_report.py` -> `Ran 3 tests in 0.001s — OK` (exit code `0`).
4. **Execução manual de `node --check` nos 8 arquivos JS omitidos por `tests/run_local_tests.sh`:**
   - `src/core/i18n/loader.js`, `root/www/luci-static/resources/protocol/{rmnet,tayga,vxlan,vxlan6}.js`, `root/www/luci-static/resources/view/equipe-dashboard/i18n.{en,es,pt-br}.js` -> 8/8 `OK` (exit code `0`).
5. **`shellcheck` (`0.11.0` em `/opt/homebrew/bin/shellcheck`):**
   - `shellcheck -s sh scripts/offline-review.sh .githooks/pre-commit .githooks/pre-push` -> exit code `0` (0 erros, 0 avisos).
   - `shellcheck -s bash tests/run_local_tests.sh` -> exit code `1` (`SC2034` variável `RED` não usada na L11; 15 avisos `SC2059` de variáveis no formato de `printf`).
   - `shellcheck -s sh tests/run_local_tests.sh` -> aponta `SC3040` (`set -o pipefail`), `SC3028`/`SC3054` (`BASH_SOURCE[0]`), comprovando incompatibilidade caso `is_shell_target()` em `offline-review.sh:L118` o valide como POSIX `sh`.
   - Varredura `shellcheck -s sh -S error` nos 85 scripts shell de `root/` -> `TOTAL=85 ERR=0`; com `-S warning`, 54 de 85 arquivos têm avisos (majoritariamente `SC3043` para `local` e `SC2155`).
   - Prova empírica da falha de severidade em `scripts/offline-review.sh:L237`:
     `printf '#!/bin/sh\n[[ -n "$a" ]]\necho $RANDOM\narr=(1 2)\n' | shellcheck -s sh -S error -` -> **exit code `0`, 0 saídas** (porque `SC3010`, `SC3028` e `SC3030` são severidade `warning`, não `error`).

---

## 3. Auditoria de `Makefile`

**Blocos/alvos/regras encontrados: 19 | Auditados: 19/19** (mais auditoria dos **126/126** arquivos versionados em `root/`).
Comando de enumeração: `rg -n '^(define |Package/|include |\$\(eval|ARK_QOS_|PKG_)' Makefile`.

### 3.1. Cabeçalho `PKG_*` e `include $(INCLUDE_DIR)/package.mk` (`Makefile:L1-L9`) — Nota: B
- **O que faz e papel arquitetural:** Declara metadados globais (`PKG_NAME`, `PKG_VERSION:=2.2.31`, `PKG_RELEASE:=1`, `PKG_MAINTAINER`, `PKG_LICENSE:=MIT`) e inclui `$(TOPDIR)/rules.mk` e `$(INCLUDE_DIR)/package.mk` diretamente, sem usar `$(TOPDIR)/feeds/luci/luci.mk`.
- **Contrato / forma correta de chamar:** Invocado pelo OpenWrt Buildroot / SDK (`make package/luci-app-ark-router/compile`). Variáveis lidas por `include/package.mk` e `include/package-pack.mk` (`24.10`/`25.12`) ou `include/package-ipkg.mk` (`23.05`).
- **Chamadores reais e ordem:** OpenWrt Buildroot/SDK; leitura estática por `scripts/qos_package_deps.py:L15`, `scripts/build-ipk-mac.py:L382-388`, `scripts/bump_version.py:L51-59` e `scripts/audit_shell_scripts.py`.
- **Auditoria de engenharia:** Usar `package.mk` em vez de `luci.mk` é legítimo para empacotar 2 pacotes binários (`luci-app-ark-router` e `luci-app-ark-router-full`) num único Makefile fora de `feeds/luci` (já que `luci.mk` gera 1 pacote principal + `luci-i18n-*` compilando `.po` via `po2lmo`). Entretanto, **`PKG_LICENSE:=MIT` (`L7`) conflita com os 2 arquivos GPLv2 empacotados em `root/usr/lib/lua/luci/controller/mwan3.lua:L3` e `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L5`** (`Licensed to the public under the GNU General Public License v2`). Além disso, não há `PKG_LICENSE_FILES` nem compilação `.po -> .lmo` (o projeto empacota dicionários JS próprios `i18n.{en,es,pt-br}.js`).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/luci.mk` (`L12, L162-168, L235-240, L349-351`): `luci.mk` define `LUCI_DEPENDS`, `LUCI_PKGARCH`, `po2lmo` para `po/*/*.po` e um `postinst` padrão de limpeza de cache LuCI.
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package.mk` (`PKG_LICENSE`, `PKG_LICENSE_FILES`).
  - `https://openwrt.org/docs/guide-developer/packages` (declaração precisa de `PKG_LICENSE` SPDX).
- **Sugestão:** Remover os arquivos GPLv2 sobrepostos de `luci-app-mwan3` (ver `L7-P0-04`) ou declarar licença composta (`PKG_LICENSE:=MIT AND GPL-2.0-only`) e `PKG_LICENSE_FILES:=LICENSE`.
  - **Antes (`Makefile:L7`):**
    ```makefile
    PKG_LICENSE:=MIT
    ```
  - **Depois:**
    ```makefile
    PKG_LICENSE:=MIT AND GPL-2.0-only
    PKG_LICENSE_FILES:=LICENSE
    ```
  - **Impacto:** Conformidade legal/SPDX em feeds OpenWrt e eliminação de divergência de licença.

### 3.2. Declarações `ARK_QOS_BASE_DEPENDS`, `ARK_QOS_CTINFO_DEPENDS`, `ARK_QOS_WITH_CTINFO`, `ARK_QOS_DEPENDS` (`Makefile:L11-L21`) — Nota: S
- **O que faz e papel arquitetural:** Define a fonte canônica única das dependências de QoS/SQM (`+tc-full +sqm-scripts +kmod-ifb +kmod-sched-core +kmod-sched-cake +kmod-sched` e opcionalmente `+kmod-sched-ctinfo`), com validação estrita em tempo de parse (`$(error ...)` se `ARK_QOS_WITH_CTINFO` não for `0` ou `1`).
- **Contrato / forma correta de chamar:** Aceita override via ambiente/CLI `ARK_QOS_WITH_CTINFO=0|1` (default `1`). Lida também por `scripts/qos_package_deps.py:L15-28`.
- **Chamadores reais e ordem:** `Makefile:L29`, `Makefile:L48`, `scripts/qos_package_deps.py:L15-28`, `tests/test_qos_package_deps.py`.
- **Auditoria de engenharia:** Exemplar: falha cedo (`$(error)`) para valores inválidos, sem duplicação de lista entre Lite e Full, e sincronizada com os empacotadores locais via `qos_package_deps.py`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L362-366, L608`) aceita tokens `+pkg` separados por espaço em `DEPENDS`.

### 3.3. `define Package/luci-app-ark-router` e `.../description` (`Makefile:L23-L40`) — Nota: C
- **O que faz e papel arquitetural:** Define metadados e dependências do perfil Lite (`PKGARCH:=all`) voltado a roteadores com < 256 MB RAM.
- **Contrato / forma correta de chamar:** Consumido por `$(eval $(call BuildPackage,luci-app-ark-router))` (`L216`).
- **Chamadores reais e ordem:** OpenWrt Buildroot/SDK (`package.mk` / `package-pack.mk`).
- **Auditoria de engenharia:** Três problemas objetivos:
  1. **Incompatibilidade de `DEPENDS` com OpenWrt 19.07–23.05 (`L7-P1-04`):** `L29` exige incondicionalmente `+luci-app-package-manager`, `+owut` e `+miniupnpd-nftables`. Confirmado via HTTP no upstream: `luci-app-package-manager` (substituto de `luci-app-opkg`) e `owut` retornam **HTTP 404** em `openwrt-23.05` (só existem a partir de `openwrt-24.10`), e `miniupnpd-nftables` só foi introduzido em `openwrt-22.03` (em `19.07`/`21.02` o pacote é `miniupnpd`). O build/instalação falha em OpenWrt <= 23.05 apesar de o projeto declarar suporte `19.07–25.x`.
  2. **Ausência de `CONFLICTS:=luci-app-ark-router-full` (`L7-P1-05`):** Lite e Full instalam os mesmos 125 arquivos em `/`, sem declarar conflito mútuo (`CONFLICTS` / `PROVIDES` versionado).
  3. **Colisão com pacotes oficiais (`L7-P0-04`):** `L29` depende de `+luci-app-mwan3`, enquanto `root/` empacota `/usr/lib/lua/luci/controller/mwan3.lua`, `/usr/lib/lua/luci/view/mwan/status_diagnostics.htm` e `/usr/lib/lua/luci/view/cbi/header.htm` (este último ainda pertence ao `luci-compat` em `openwrt-24.10` e `openwrt-25.12`).
  - Nota positiva: `+luci-base` já traz transitivamente `rpcd`, `rpcd-mod-file`, `rpcd-mod-luci` (`luci-base/Makefile` `openwrt-24.10:L19-31` e `openwrt-25.12:L16-29`), e `PKGARCH:=all` está correto para o Lite (que remove `starlink-dish` na `L88`).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-package-manager/Makefile` (HTTP 200) vs `openwrt-23.05` (HTTP 404).
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/utils/owut/Makefile` (HTTP 200) vs `openwrt-23.05` (HTTP 404).
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-22.03/net/miniupnpd/Makefile` (`L54: define Package/miniupnpd-nftables`) vs `openwrt-19.07`/`21.02` (`L29: define Package/miniupnpd`).
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-compat/luasrc/view/cbi/header.htm` (arquivo existente em 24.10 e 25.12).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L598, L603`).
- **Sugestão:** Tornar dependências de fw4/24.10+ condicionais a `CONFIG_PACKAGE_firewall4` / `CONFIG_USE_APK`, declarar `CONFLICTS:=luci-app-ark-router-full` e remover os 3 arquivos sobrepostos de `luci-compat`/`luci-app-mwan3` (ou isolá-los com `replaces` apenas em targets legados).
  - **Antes (`Makefile:L28-L29`):**
    ```makefile
      PKGARCH:=all
      DEPENDS:=+luci-base ... +luci-app-package-manager +luci-app-attendedsysupgrade +attendedsysupgrade-common +owut ... +miniupnpd-nftables ... $(ARK_QOS_DEPENDS)
    ```
  - **Depois:**
    ```makefile
      PKGARCH:=all
      CONFLICTS:=luci-app-ark-router-full
      DEPENDS:=+luci-base +rpcd +nlbwmon +luci-app-nlbwmon +kmod-sched-act-police +irqbalance \
        +luci-app-sqm +luci-app-mwan3 +luci-app-upnp \
        +PACKAGE_firewall4:miniupnpd-nftables +!PACKAGE_firewall4:miniupnpd \
        +PACKAGE_luci-app-package-manager:luci-app-package-manager \
        +PACKAGE_owut:owut +luci-app-attendedsysupgrade +attendedsysupgrade-common \
        +kmod-tun +iwinfo +curl +luci-i18n-mwan3-pt-br +luci-i18n-nlbwmon-pt-br \
        +luci-i18n-sqm-pt-br +luci-i18n-upnp-pt-br $(ARK_QOS_DEPENDS)
    ```
  - **Impacto:** Restaura instalabilidade em OpenWrt 19.07–23.05 sem quebrar 24.10/25.12 e impede conflito de arquivos entre Lite e Full.

### 3.4. `define Package/luci-app-ark-router-full` e `.../description` (`Makefile:L42-L56`) — Nota: D
- **O que faz e papel arquitetural:** Define o perfil Full (roteadores >= 512 MB RAM), adicionando `+zerotier`, `+kmod-jool-netfilter`, `+jool-tools-netfilter` e empacotando o binário `/usr/bin/starlink-dish`.
- **Contrato / forma correta de chamar:** Consumido por `$(eval $(call BuildPackage,luci-app-ark-router-full))` (`L217`).
- **Chamadores reais e ordem:** OpenWrt Buildroot/SDK.
- **Auditoria de engenharia:** **Defeito crítico `L7-P0-03`**: `L47` declara **`PKGARCH:=all`** (arquitetura independente), mas `Package/luci-app-ark-router-full/install` (`L98`) instala o binário compilado `root/usr/bin/starlink-dish`, verificado via `file`:
  `ELF 64-bit LSB executable, ARM aarch64, version 1 (SYSV), statically linked, stripped` (1.446.064 bytes / ~1,44 MB).
  Em qualquer roteador `mips_24kc`, `mipsel_24kc`, `arm_cortex-a7`, `x86_64` ou `riscv64`, o pacote instala sem aviso de incompatibilidade, ocupa 1,44 MB de flash e falha com `Exec format error` ao executar `starlink-dish`. Adicionalmente, herda `L7-P0-04` (colisão com `luci-compat`/`luci-app-mwan3`), `L7-P1-04` (dependências 24.10+) e `L7-P1-05` (ausência de `CONFLICTS:=luci-app-ark-router`). Nota de documentação: `L55` cita *"speed testing"* na descrição, mas nenhum binário/pacote de speedtest está em `DEPENDS` (baixado sob demanda pelo painel).
- **Confronto com upstream:** `https://openwrt.org/docs/guide-developer/packages` (seção `PKGARCH:=all` — permitido **exclusivamente** quando o pacote não contém binários específicos de arquitetura) e `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L598`: `PKGARCH:=all` emite `arch:noarch` no APK e `Architecture: all` no IPK).
- **Sugestão:** Remover `PKGARCH:=all` do perfil Full (ou condicionar o empacotamento de `starlink-dish` a `ifeq ($(ARCH),aarch64)` / separá-lo num pacote `starlink-dish` dependente de arquitetura `DEPENDS:=@aarch64`), mantendo `luci-app-ark-router-full` verdadeiramente `all`.
  - **Antes (`Makefile:L47, L97-98`):**
    ```makefile
      PKGARCH:=all
    ...
      $(INSTALL_DIR) $(1)/usr/bin
      $(INSTALL_BIN) ./root/usr/bin/starlink-dish $(1)/usr/bin/starlink-dish
    ```
  - **Depois:**
    ```makefile
      PKGARCH:=all
      CONFLICTS:=luci-app-ark-router
      DEPENDS:=... +aarch64:starlink-dish
    # (Remover ./root/usr/bin/starlink-dish do pacote PKGARCH:=all; ou se mantido,
    # remover PKGARCH:=all e adicionar DEPENDS:=@aarch64)
    ```
  - **Impacto:** Elimina desperdício de 1,44 MB de flash e `Exec format error` em arquiteturas não-aarch64.

### 3.5. `define Package/luci-app-ark-router/conffiles` e `.../full/conffiles` (`Makefile:L58-L72`) — Nota: A
- **O que faz e papel arquitetural:** Declara os 5 arquivos UCI preservados entre upgrades e `sysupgrade`: `/etc/config/equipe_dashboard`, `/etc/config/equipe_devices`, `/etc/config/qos_equipe`, `/etc/config/equipe_perf`, `/etc/config/starlink_telemetry`.
- **Contrato / forma correta de chamar:** Sem indentação nas linhas (requisito do OpenWrt). Lido por `BuildPackVariable` (`package-pack.mk:L367`) e `KEEP_$(1)` (`L312`).
- **Chamadores reais e ordem:** `package-pack.mk:L312, L479-489, L574-584` (`24.10`/`25.12`) e `package-ipkg.mk:L253-263` (`23.05`).
- **Auditoria de engenharia:** **Correto e idiomático (sem falso positivo).** Embora `/etc/config/equipe_perf` não exista em `root/etc/config/` (é criado em runtime pelos módulos), `package-pack.mk:L479-489` e `package-ipkg.mk:L253-263` tratam especificamente entradas de `conffiles` ausentes no payload gravando-as em `/lib/upgrade/keep.d/<pkg>`, garantindo preservação no `sysupgrade`. Sem indentação espúria. Melhoria menor (Nota A): duplicação literal entre Lite e Full pode ser consolidada numa variável `ArkCommonConffiles` como feito em `ArkCommonPrerm`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L479-489, L576-584`) e `https://openwrt.org/docs/guide-developer/packages` (seção `conffiles`).
- **Sugestão:** Consolidar em `define ArkCommonConffiles` para evitar deriva futura entre Lite e Full.
  - **Antes (`Makefile:L58-72`):** dois blocos `define` idênticos.
  - **Depois:**
    ```makefile
    define ArkCommonConffiles
    /etc/config/equipe_dashboard
    /etc/config/equipe_devices
    /etc/config/qos_equipe
    /etc/config/equipe_perf
    /etc/config/starlink_telemetry
    endef
    Package/luci-app-ark-router/conffiles = $(ArkCommonConffiles)
    Package/luci-app-ark-router-full/conffiles = $(ArkCommonConffiles)
    ```
  - **Impacto:** Manutenibilidade (zero impacto em runtime).

### 3.6. `define Build/Compile` (`Makefile:L74-L75`) — Nota: S
- **O que faz e papel arquitetural:** Sobrescreve a fase padrão de compilação como no-op (o pacote entrega scripts e assets prontos em `root/`).
- **Contrato / forma correta de chamar:** Invocado por `include/package.mk` na etapa `compile`.
- **Chamadores reais e ordem:** OpenWrt Buildroot (`include/package.mk`).
- **Auditoria de engenharia:** Correto; evita que `Build/Compile/Default` tente rodar `make` sem alvo de compilação.
- **Confronto com upstream:** `https://openwrt.org/docs/guide-developer/packages` (padrão oficial para pacotes no-compile).

### 3.7. `define ArkEnsureExecPerms` (`Makefile:L77-L80`) — Nota: C
- **O que faz e papel arquitetural:** Macro invocada pelos dois blocos `/install` para aplicar `chmod 0755` em executáveis e scripts dentro do diretório staging `$(1)`.
- **Contrato / forma correta de chamar:** `$(call ArkEnsureExecPerms,$(1))` dentro de `Package/*/install`.
- **Chamadores reais e ordem:** `Makefile:L89` (Lite) e `Makefile:L99` (Full).
- **Auditoria de engenharia:**
  1. **Bug crítico `L7-P0-02`**: **Omite `$(1)/lib/netifd/proto/*` (`root/lib/netifd/proto/amneziawg.sh`)!** No Git, `root/lib/netifd/proto/amneziawg.sh` está commitado com modo **`100644`** (verificado via `git ls-files -s root`). Como `$(CP) ./root/* $(1)/` preserva o modo `0644` e `ArkEnsureExecPerms` não inclui `$(1)/lib/netifd/proto/*`, o arquivo é empacotado como `0644`. No `netifd` upstream (`handler.c:L155-160`), `netifd_parse_script_handler()` executa `./amneziawg.sh '' dump` diretamente via `popen(cmd, "r")`, que requer bit executável `+x` — sem ele, `netifd` falha com `Permission denied` e não registra o protocolo `amneziawg`.
  2. **Correto quanto a `AL-ARK-025`**: Inclui `$(1)/etc/ppp/ip-up.d/*`, `$(1)/usr/lib/ark/*.uc` e `$(1)/etc/hotplug.d/firewall/*` (corrigindo os 16 scripts `100644` com shebang no Git, exceto `amneziawg.sh` e `etc/odhcp6c.user.d/10-ark-ipv6-hygiene`, este último confirmado como sourced via `. "$f"` em `dhcpv6.script:L241`).
  3. **Referência morta (`L7-P2-04`)**: `$(1)/usr/lib/ark/ark-control` não existe em `root/` (suprimido por `2>/dev/null || true`).
  4. **Mascaramento de erros**: `2>/dev/null || true` esconde falhas reais caso algum padrão crítico deixe de casar.
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/netifd/master/handler.c` (`L155-160, L233-246`): `sprintf(cmd, "%s '' dump", name); f = popen(cmd, "r");` exige modo executável (`0755`) em `/lib/netifd/proto/*.sh`.
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up` (`L16-19`): `[ -x "$SCRIPT" ] && "$SCRIPT" "$@"` exige `0755` em `/etc/ppp/ip-up.d/*`.
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script` (`L240-242`): `[ -f "$f" ] && (. "$f" "$@")` não exige `+x` em `/etc/odhcp6c.user.d/*`.
- **Sugestão:** Adicionar `$(1)/lib/netifd/proto/*.sh`, remover o caminho morto `ark-control` e garantir `0644` para arquivos não executáveis quando o checkout ocorrer em filesystem permissivo.
  - **Antes (`Makefile:L77-80`):**
    ```makefile
    define ArkEnsureExecPerms
    	chmod 0755 $(1)/usr/sbin/* $(1)/usr/libexec/* $(1)/www/cgi-bin/* $(1)/etc/init.d/* $(1)/etc/uci-defaults/* $(1)/etc/ppp/ip-up.d/* $(1)/usr/lib/ark/ark-control $(1)/usr/lib/ark/*.sh $(1)/usr/lib/ark/*.uc $(1)/usr/lib/ark/modules/*.sh $(1)/usr/lib/sqm/*.qos 2>/dev/null || true
    	chmod 0755 $(1)/etc/hotplug.d/iface/* $(1)/etc/hotplug.d/net/* $(1)/etc/hotplug.d/firewall/* 2>/dev/null || true
    endef
    ```
  - **Depois:**
    ```makefile
    define ArkEnsureExecPerms
    	chmod 0755 $(1)/usr/sbin/* $(1)/usr/libexec/* $(1)/www/cgi-bin/* $(1)/etc/init.d/* $(1)/etc/uci-defaults/* $(1)/etc/ppp/ip-up.d/* $(1)/lib/netifd/proto/*.sh $(1)/usr/lib/ark/*.sh $(1)/usr/lib/ark/*.uc $(1)/usr/lib/ark/modules/*.sh $(1)/usr/lib/sqm/*.qos
    	chmod 0755 $(1)/etc/hotplug.d/iface/* $(1)/etc/hotplug.d/net/* $(1)/etc/hotplug.d/firewall/*
    endef
    ```
  - **Impacto:** Faz o protocolo AmneziaWG funcionar em pacotes compilados via OpenWrt SDK/Buildroot e falha o build imediatamente se um diretório de executáveis quebrar.

### 3.8. `define Package/luci-app-ark-router/install` e `.../full/install` (`Makefile:L82-L100`) — Nota: C
- **O que faz e papel arquitetural:** Copia `./root/*` (e `./dist/minified/*` se presente) para `$(1)/`, remove artefatos proibidos `overview_v2.*`, exclui `/usr/bin/starlink-dish` no Lite (ou instala-o com `$(INSTALL_BIN)` no Full) e chama `ArkEnsureExecPerms`.
- **Contrato / forma correta de chamar:** Invocado por `package-pack.mk:L449` com `$(1) = $(IDIR_<pkg>)`.
- **Chamadores reais e ordem:** `package-pack.mk:L449` / `package-ipkg.mk:L154`.
- **Auditoria de engenharia:**
  - **Cobertura dos 126 arquivos versionados em `root/`:** Conferido por script Python contra `git ls-files -s root` (126 arquivos; 0 dotfiles ocultos em `root/`). Todos os 126 arquivos entram em `$(1)/` no Full e 125 no Lite (removendo apenas `usr/bin/starlink-dish`). Nenhum arquivo fica de fora inadvertidamente.
  - **Problema 1 (`L7-P0-02`):** Herda a omissão de `lib/netifd/proto/amneziawg.sh` (`0644` no Git e ausente em `ArkEnsureExecPerms`).
  - **Problema 2 (`L7-P0-03`):** `L98` copia o binário `aarch64` `./root/usr/bin/starlink-dish` para um pacote `PKGARCH:=all`.
  - **Problema 3 (`L7-P0-04`):** Copia `root/usr/lib/lua/luci/view/cbi/header.htm`, `controller/mwan3.lua` e `view/mwan/status_diagnostics.htm` incondicionalmente, colidindo com `luci-compat` (24.10/25.12) e `luci-app-mwan3` (19.07).
  - **Problema 4 (menor):** Ao contrário de `build-apk-mac.py:L47` e `build-ipk-mac.py:L152`, `Makefile` não remove `._*` nem `.DS_Store` de `$(1)/` (mitigado no Linux buildroot, mas arriscado se o árvore vier de APFS/ExFAT no macOS; `package-pack.mk:L452` só remove `CVS`, `.svn`, `.#*`, `*~`).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L448-452`).
- **Sugestão:** Adicionar limpeza de `._*`/`.DS_Store`, resolver `amneziawg.sh` em `ArkEnsureExecPerms`, separar `starlink-dish` por arquitetura e evitar sobrescrever arquivos de `luci-compat`/`luci-app-mwan3`.
  - **Antes (`Makefile:L83-89`):**
    ```makefile
    	$(CP) ./root/* $(1)/
    	[ ! -d ./dist/minified ] || $(CP) ./dist/minified/* $(1)/
    	rm -f $(1)/www/luci-static/resources/view/equipe-dashboard/overview_v2.*
    	rm -f $(1)/usr/bin/starlink-dish
    	$(call ArkEnsureExecPerms,$(1))
    ```
  - **Depois:**
    ```makefile
    	$(CP) ./root/* $(1)/
    	[ ! -d ./dist/minified ] || $(CP) ./dist/minified/* $(1)/
    	find $(1) \( -name '._*' -o -name '.DS_Store' \) -delete
    	rm -f $(1)/www/luci-static/resources/view/equipe-dashboard/overview_v2.*
    	rm -f $(1)/usr/bin/starlink-dish
    	$(call ArkEnsureExecPerms,$(1))
    ```
  - **Impacto:** Elimina vazamento de metadata AppleDouble em builds feitos a partir de volumes externos macOS.

#### Tabela de Auditoria Completa de Permissões (`root/`: 126 arquivos versionados)
Entre os **126** arquivos versionados em `root/` (`git ls-files -s root`: 73 com modo `100755`, 53 com modo `100644`, 0 symlinks, 0 dotfiles):
- **109 arquivos** têm modo coerente entre Git, `Makefile`, `build-apk-mac.py` e `build-ipk-mac.py` (incluindo todos os assets web/CSS/JS/JSON/UCI/nft/sysctl/Lua como `0644`, `ark_hfsc_fqcodel.qos.help` como `0644` e todos os `usr/sbin/*`, `usr/libexec/*`, `www/cgi-bin/*`, `etc/init.d/*`, `etc/hotplug.d/{iface,net}/*`, `usr/lib/ark/*.sh`, `usr/lib/ark/modules/*.sh`, `usr/lib/sqm/*.qos` como `0755` após `ArkEnsureExecPerms`).
- **17 arquivos** apresentam divergência de modo ou lacuna entre Git, `ArkEnsureExecPerms`, `Makefile postinst` e empacotadores Python:

| Caminho em `root/` | Modo Git | Tipo/Shebang | `Makefile` install | `Makefile` `postinst` | `build-apk`/`ipk-mac.py` payload | Avaliação técnica |
| --- | --- | --- | --- | --- | --- | --- |
| `lib/netifd/proto/amneziawg.sh` | `100644` | `#!/bin/sh` | **`0644` (BUG)** | **omitido** | `0755` (via `.sh`; omitido no `postinst`) | **P0 (`L7-P0-02`)**: `netifd/handler.c:L155-160` executa via `popen`, exige `0755`. Quebra no SDK. |
| `etc/ppp/ip-up.d/99-ark-mtu` | `100644` | `#!/bin/sh` | `0755` | **omitido** | `0755` (e no `postinst`) | **P1 (`L7-P1-03`)**: `ppp-up:L18` exige `[ -x ]`; `Makefile postinst` viola paridade `AL-ARK-025`. |
| `usr/lib/ark/ark-netwatchd.uc` | `100644` | `#!/usr/bin/ucode` | `0755` | **omitido** | `0755` (e no `postinst`) | **P1 (`L7-P1-03`)**: `Makefile postinst` viola paridade `AL-ARK-025` (embora wrappers chamem `exec /usr/bin/ucode`). |
| `usr/lib/ark/ark-pppoe-padt.uc` | `100644` | `#!/usr/bin/ucode` | `0755` | **omitido** | `0755` (e no `postinst`) | **P1 (`L7-P1-03`)**: idem acima. |
| `usr/lib/ark/ark-rainbowd.uc` | `100644` | `#!/usr/bin/ucode` | `0755` | **omitido** | `0755` (e no `postinst`) | **P1 (`L7-P1-03`)**: idem acima. |
| `etc/hotplug.d/firewall/99-ark-doctor` | `100755` | `#!/bin/sh` | `0755` | omitido | `0755` (omitido no `postinst`) | Sem falha funcional (`hotplug-call:L16` faz `. $script`), apenas assimetria em `postinst`. |
| `etc/odhcp6c.user.d/10-ark-ipv6-hygiene` | `100644` | `#!/bin/sh` | `0644` | omitido | `0644` | **Correto**: `dhcpv6.script:L241` usa `[ -f "$f" ] && (. "$f" "$@")`, não exige `+x`. |
| `usr/bin/starlink-dish` | `100755` | ELF `aarch64` | `0755` (só Full) | — | `0755` (só Full) | **P0 (`L7-P0-03`)**: ELF `aarch64` dentro de pacote `PKGARCH:=all`/`noarch`. |
| `etc/uci-defaults/99-ark-router-{dhcp-sanitize,doctor,leds,mwan3,ntp-clock,theme,uhttpd,upnp,wifi}` (9 arquivos) | `100755` | `#!/bin/sh` | `0755` | só executa 5/9 | `0755` (só executa 5/9 no `postinst`) | **P1 (`L7-P1-03`)**: em `build-apk`/`ipk-mac.py` (sem `default_postinst`), 4/9 só rodam no reboot seguinte e os 5 executados não são removidos. |

### 3.9. `define Package/luci-app-ark-router/preinst` e `.../full/preinst` (`Makefile:L102-L125`) — Nota: B
- **O que faz e papel arquitetural:** Verifica espaço disponível em `/overlay` (`>= 3500` KiB para Lite, `>= 35000` KiB para Full) antes de extrair arquivos, abortando (`exit 1`) para evitar corrupção de JFFS2/overlay e LuCI. Pula execução quando `IPKG_INSTROOT` está definido.
- **Contrato / forma correta de chamar:** Executado antes da instalação/upgrade; em OpenWrt `apk` (`package-pack.mk:L316-322, L536-541`), vira `pre-install` e `pre-upgrade`.
- **Chamadores reais e ordem:** `opkg` (`preinst`) e `apk` (`pre-install` / `pre-upgrade`).
- **Auditoria de engenharia:**
  1. **Quebra de linha em `df -k /overlay` sem `-P` (`L7-P1-06`):** `L105` e `L117` usam `df -k /overlay 2>/dev/null | awk 'NR==2{print $$4; exit}'`. Quando o nome do dispositivo é longo (ex.: `overlayfs:/overlay` ou `/dev/ubi0_1` em BusyBox sem `-P`), o `df` quebra a saída em 2 linhas: a linha 2 contém apenas o filesystem e `$$4` fica vazio, desativando silenciosamente o guarda de espaço livre! Usar `df -Pk /overlay` (POSIX portable format) garante linha única.
  2. **Limites de espaço em `upgrade`:** Na atualização in-place (`PKG_UPGRADE=1` em `package-pack.mk:L538`), o pacote já ocupa espaço no `/overlay`; exigir 35 MB livres adicionais no Full pode bloquear upgrades em roteadores com 40–60 MB de overlay já parcialmente ocupado pelo próprio ARK Full.
  3. **`IPKG_INSTROOT` em `apk`:** Em builds de firmware OpenWrt 25.12 (`apk add --root ... --no-scripts`), scripts são pulados ou rodam com `IPKG_INSTROOT` vazio sob chroot; a guarda `[ -n "$${IPKG_INSTROOT}" ] && exit 0` funciona bem em `opkg` offline e é inofensiva em `apk`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L316-323, L536-541`); POSIX `df -P` (IEEE Std 1003.1).
- **Sugestão:** Trocar `df -k` por `df -Pk` (ou `awk 'END{print $(NF-2)}'`) e relaxar o piso quando `PKG_UPGRADE=1`.
  - **Antes (`Makefile:L105`):**
    ```sh
    avail=$$(df -k /overlay 2>/dev/null | awk 'NR==2{print $$4; exit}')
    ```
  - **Depois:**
    ```sh
    avail=$$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $$4; exit}')
    ```
  - **Impacto:** Impede bypass silencioso da proteção contra lotação de `/overlay` em sistemas com nomes de dispositivos longos.

### 3.10. `define Package/luci-app-ark-router/postinst` e `.../full/postinst` (`Makefile:L127-L177`) — Nota: C
- **O que faz e papel arquitetural:** Script pós-instalação (`postinst-pkg`) empacotado após `default_postinst` pelo OpenWrt `package-pack.mk` / `package-ipkg.mk`. Ajusta permissões `+x`, remove symlinks legados (`K98ark-safe-shutdown`, `S22ark-firewall-guard`), habilita 8 serviços `init.d`, tenta rodar 5 `uci-defaults`, aplica `feature-enforce-policies`, recarrega `rpcd` e limpa caches em `/tmp`.
- **Contrato / forma correta de chamar:** Em OpenWrt Buildroot (`package-pack.mk:L369, L524-534`), salvo como `postinst-pkg` e executado **após** `default_postinst`.
- **Chamadores reais e ordem:** `package-pack.mk:L533` (`apk`) e `functions.sh:L395-398` (`opkg`).
- **Auditoria de engenharia:**
  1. **Duplicação completa entre Lite (`L127-151`) e Full (`L153-177`):** 25 linhas idênticas copiadas sem macro compartilhada (diferente de `ArkCommonPrerm`/`ArkCommonPostrm`).
  2. **Omissões no `chmod +x` (`L130, L156`, `L7-P0-02` e `L7-P1-03`):** Omite `/lib/netifd/proto/amneziawg.sh`, `/usr/lib/ark/*.uc` (violando `AL-ARK-025`), `/etc/ppp/ip-up.d/*` (violando `AL-ARK-025`) e `/etc/hotplug.d/firewall/*`, além de citar o caminho morto `/usr/lib/ark/ark-control`.
  3. **Ordem invertida e redundância com `default_postinst`:** Como o `package-pack.mk:L532-533` e `functions.sh:L384-398` rodam `default_postinst` **antes** de `postinst-pkg`, os 9 `/etc/uci-defaults/*` já foram executados e apagados pelo `default_postinst` quando `L140-144` / `L166-170` rodam — tornando esses 5 comandos código morto no SDK, mas perpetuando a lista incompleta (que foi copiada para `build-apk-mac.py` e `build-ipk-mac.py` onde `default_postinst` **não** existe!).
  4. **Inconsistência de `init.d` habilitados:** `default_postinst` (`functions.sh:L400-410`) já habilita e inicia **todos** os `/etc/init.d/*` listados em `.list` — inclusive `ark-autowan` (que só deveria habilitar se `network.autowan.enabled=1`), `ark-rainbowd`, `ark-speedify`, `starlink-telemetry`! Em `L132-139`, o `postinst` habilita 8 serviços explicitamente e omite `ark-clock-preserver`.
  5. **Limpeza de cache `luci-indexcache` (`L147, L173`):** Remove `/tmp/luci-indexcache` sem wildcard `.*`, enquanto OpenWrt moderno gera `/tmp/luci-indexcache.<lang>.json` (coberto pelo `default_postinst` na `functions.sh:L392` `rm -f /tmp/luci-indexcache.*`, mas falho se copiado para `build-apk-mac.py:L126` / `build-ipk-mac.py:L54`!).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L369, L500-505, L524-534`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh` (`L354-410`).
- **Sugestão:** Consolidar numa única macro `ArkCommonPostinst`, adicionar `/lib/netifd/proto/*.sh`, `/usr/lib/ark/*.uc`, `/etc/ppp/ip-up.d/*`, `/etc/hotplug.d/firewall/*` e corrigir `/tmp/luci-indexcache*`.
  - **Antes (`Makefile:L130, L147`):**
    ```sh
    chmod +x ... /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/modules/*.sh ... /etc/hotplug.d/iface/* /etc/hotplug.d/net/* ... 2>/dev/null || true
    ...
    rm -f /tmp/luci-indexcache /tmp/ark-*.cache ...
    ```
  - **Depois:**
    ```sh
    chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* /lib/netifd/proto/*.sh /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /etc/init.d/equipe-traffic-history /etc/init.d/ark-* /etc/init.d/starlink-* /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export 2>/dev/null || true
    ...
    rm -f /tmp/luci-indexcache* /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
    ```
  - **Impacto:** Garante paridade `AL-ARK-025`, corrige limpeza de cache LuCI em idiomas e remove duplicação de 25 linhas.

### 3.11. `define ArkCommonPrerm` e atribuições `Package/*/prerm` (`Makefile:L179-L200, L211-L212`) — Nota: D
- **O que faz e papel arquitetural:** Para e desabilita daemons ARK, restaura `luci.main.mediaurlbase` para `/luci-static/bootstrap`, remove `luci.themes.ARK` e remove seções `firewall.ark_upnp_resync` e `firewall.ark_fw3_resync` antes da remoção do pacote.
- **Contrato / forma correta de chamar:** Atribuído a `Package/luci-app-ark-router/prerm` e `Package/luci-app-ark-router-full/prerm` (`L211-212`). No build OpenWrt, empacotado como `prerm-pkg` (`package-pack.mk:L370`, `package-ipkg.mk:L147`).
- **Chamadores reais e ordem:** `opkg`: `prerm` chama `default_prerm $0 $@` -> `( . "$root/usr/lib/opkg/info/${pkgname}.prerm-pkg" )` (`functions.sh:L220` em 24.10 / `L231` em 25.12). `apk`: `pre-deinstall` executa `default_prerm` e depois concatena `prerm-pkg` (`package-pack.mk:L549-556`).
- **Auditoria de engenharia:**
  1. **BUG CRÍTICO `L7-P0-01` (quebra total em `opkg upgrade`!):**
     `Makefile:L182` escreve: `case "$${1:-remove}" in upgrade) exit 0 ;; esac`.
     Porém, no empacotamento oficial do OpenWrt (`package-ipkg.mk:L247` em `23.05`, `package-pack.mk:L510` em `24.10`/`25.12`), o script `prerm` invoca `default_prerm $0 $@`. Dentro de `default_prerm()`, `$1` é `$0` (`/usr/lib/opkg/info/luci-app-ark-router.prerm`) e `$2` é `upgrade` (com `PKG_UPGRADE=1` no ambiente). Quando `default_prerm()` faz `. "$root/usr/lib/opkg/info/${pkgname}.prerm-pkg"`, o POSIX `sh` preserva os parâmetros posicionais da função chamadora (verificado empiricamente: `sh -c 'f() { . /dev/stdin; }; printf "echo 1=\$1 2=\$2\n" | f /usr/lib/opkg/info/pkg.prerm upgrade'` -> `1=/usr/lib/opkg/info/pkg.prerm 2=upgrade`). Consequentemente, **`$${1:-remove}` NUNCA é `"upgrade"`!** Em todo `opkg upgrade` de pacote gerado pelo `Makefile`, o `prerm` **para e desabilita todos os 11 daemons, reseta o tema do usuário para `bootstrap`, apaga `luci.themes.ARK` e apaga `firewall.ark_upnp_resync`/`ark_fw3_resync`**.
  2. **Serviços omitidos na remoção real (`L183`, `L7-P1-03`):** O loop `for svc in ...` lista 11 serviços de `/etc/init.d/`, mas **omite `ark-clock-preserver` e `ark-speedify`** (que existem em `root/etc/init.d/`). Em uma desinstalação completa sem `default_prerm` (e nos scripts copiados em `build-apk-mac.py`/`build-ipk-mac.py`), `ark-speedify` permanece rodando e os symlinks `rc.d` de ambos ficam órfãos!
  3. **Regras UCI criadas por `uci-defaults` não limpas:** `firewall.ark_ntp_intercept` (criada por `99-ark-router-ntp-clock`) e entrada cron `/usr/sbin/ark-doctor --auto` (criada por `99-ark-router-doctor`) não são removidas no `prerm` (ponto operacional a ponderar com o usuário).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/include/package-ipkg.mk` (`L147, L243-248`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L370, L506-511, L549-556`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions.sh` (`L212-236`) e `openwrt-25.12` (`L219-248`).
- **Sugestão:** Checar `PKG_UPGRADE`, `$1` e `$2` para o guarda de upgrade, e incluir `ark-clock-preserver` e `ark-speedify` na lista `for svc`.
  - **Antes (`Makefile:L182-183`):**
    ```sh
    case "$${1:-remove}" in upgrade) exit 0 ;; esac
    for svc in ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch; do
    ```
  - **Depois:**
    ```sh
    [ "$${PKG_UPGRADE:-0}" = "1" ] && exit 0
    case "$${1:-}:$${2:-}" in upgrade:*|*:upgrade) exit 0 ;; esac
    for svc in ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch ark-clock-preserver ark-speedify; do
    ```
  - **Impacto:** Impede desativação de todos os daemons e destruição da configuração de tema/firewall durante `opkg upgrade`, e evita daemons/symlinks órfãos na remoção real.

### 3.12. `define ArkCommonPostrm`, atribuições `Package/*/postrm` e `$(eval $(call BuildPackage,...))` (`Makefile:L202-L217`) — Nota: A
- **O que faz e papel arquitetural:** Limpa caches de LuCI/ARK em `/tmp` e recarrega `rpcd` após desinstalação (`postrm` / `post-deinstall`); registra ambos os pacotes via `BuildPackage`.
- **Contrato / forma correta de chamar:** Atribuído em `L213-214`; `BuildPackage` chamado em `L216-217`.
- **Chamadores reais e ordem:** `opkg` (`postrm`), `apk` (`post-deinstall` via `package-pack.mk:L326-328, L558`).
- **Auditoria de engenharia:** Guarda `[ -n "$${IPKG_INSTROOT}" ] && exit 0` presente e correta. Unico defeito menor: `L205` faz `rm -f /tmp/luci-indexcache` sem wildcard `.*`, deixando `/tmp/luci-indexcache.<lang>.json` para trás em OpenWrt 23.05–25.12.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh` (`L392`: `rm -f /tmp/luci-indexcache.*`).
- **Sugestão:** Trocar `/tmp/luci-indexcache` por `/tmp/luci-indexcache*`.
  - **Antes (`Makefile:L205`):**
    ```sh
    rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    rm -f /tmp/luci-indexcache* /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
    ```
  - **Impacto:** Garante invalidação imediata do menu LuCI pós-remoção sem precisar reiniciar `uhttpd`/roteador.

---

## 4. Auditoria de `scripts/build-apk-mac.py`

**Funções encontradas: 3 | Funções auditadas: 3/3** (mais bloco top-level `L1-L15`).
Comando de enumeração: `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build-apk-mac.py`.
```text
17:def build_apk_variant(pkg_name, pkg_version, depends, description, is_full=False):
279:def main():
318:    def _safe_copy(src, dst):
```

### 4.0. Constantes top-level `LITE_DEPENDS` e `FULL_DEPENDS` (`scripts/build-apk-mac.py:L1-L15`) — Nota: C
- **O que faz e papel arquitetural:** Importa módulos padrão (inclui `tarfile`, `time`, `io` não utilizados — `L7-P2-02`) e `augment_qos_dependencies` (`L8`); declara as listas base de dependências APK para Lite (`L14`) e Full (`L15`).
- **Auditoria de engenharia:** **Divergência silenciosa com `Makefile:L29, L48` (`L7-P1-04`):** `LITE_DEPENDS` e `FULL_DEPENDS` adicionam `luci-app-uhttpd` e `luci-i18n-uhttpd-pt-br` (ausentes no `Makefile`), mas **omitem `curl`** (presente no `Makefile:L29, L48` e usado pelos módulos shell para HTTP/HTTPS/Starlink/updates). Como o `apk` no OpenWrt 25.12 instala exatamente o que está em `depends:`, roteadores instalados via `.apk` gerado no Mac podem ficar sem `curl`.
- **Confronto com upstream:** `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-package.5.scd` (`L174-177`: `depends`).
- **Sugestão:** Derivar `LITE_DEPENDS` e `FULL_DEPENDS` diretamente do `Makefile` (assim como `qos_package_deps.py` já faz para `ARK_QOS_*`) ou incluir `curl` e sincronizar com o `Makefile`.
  - **Antes (`scripts/build-apk-mac.py:L14`):** `"... nlbwmon owut rpcd tc-full"` (sem `curl`).
  - **Depois:** `"... curl ... nlbwmon owut rpcd tc-full"` (idealmente lido de fonte única canônica).
  - **Impacto:** Elimina falhas em runtime por falta de `curl` no OpenWrt 25.12.

### 4.1. `build_apk_variant()` (`scripts/build-apk-mac.py:L17-L277`) — Nota: D
- **O que faz e papel arquitetural:** Monta árvore temporária a partir de `root/` (+ `dist/minified/`), gera scripts `pre-install`/`post-install`/`pre-deinstall`/`post-deinstall`, ajusta permissões, invoca `apk mkpkg --xattrs=no` para gerar pacote nativo ADB v3, tenta normalizar `root:root` por patch binário no bloco ADB 0 e executa `apk verify --allow-untrusted`.
- **Contrato / forma correta de chamar:** `build_apk_variant(pkg_name, pkg_version, depends, description, is_full=False) -> str (out_file)`. Lê env `ARK_PACKAGE_OUTPUT_DIR` e `ARK_QOS_WITH_CTINFO` (via `augment_qos_dependencies`). Exige binário `apk-tools` 3.x (`apk mkpkg`).
- **Chamadores reais e ordem:** `scripts/build-apk-mac.py:L316` (Lite) e `L331` (Full). Referenciado em testes estáticos `tests/test_senior_audit_fixes.py:L190` e `tests/test_super_manual_p1_fixes.py:L27`.
- **Auditoria de engenharia:** Múltiplos defeitos graves comprovados contra `apk-tools v3.0.8` e OpenWrt 25.12:
  1. **`arch:noarch` com binário ELF `aarch64` no perfil Full (`L54-56, L228`, `L7-P0-03`):** Empacota `root/usr/bin/starlink-dish` (`aarch64` ELF) com `arch:noarch`.
  2. **Colisão de arquivos com `luci-compat` sem `replaces:` (`L224-243`, `L7-P0-04`):** Envia `/usr/lib/lua/luci/view/cbi/header.htm` (pertencente a `luci-compat` em 24.10/25.12) sem `-I replaces:luci-compat`. Em `apk`, conflito de arquivo aborta `apk add`.
  3. **Subshell background `apk add` em `post-install`/`post-upgrade` (`L135-151`, `L7-P0-06`):** Dispara `( sleep 6; ... apk add kmod-tcp-bbr ethtool ...; apk add ucode-mod-socket ... ) >/dev/null 2>&1 &` durante instalação/upgrade. Causa corrida pelo lock `/lib/apk/db/lock` em `apk add` em lote, faz downloads não autorizados, não fecha `stdin` (`</dev/null`), e não tem o guarda QSDK ABI (`qca_nss_ecm`) que `build-ipk-mac.py:L71` possui.
  4. **Patch binário ad-hoc no bloco ADB 0 para `root:root` (`L249-275`, `L7-P1-01`):**
     - Descomprime `ADBd` (`zlib.decompress(raw_apk[4:], -15)`), busca `bytes([len(u_name)]) + u_name + bytes([len(g_name)]) + g_name` no bloco 0 e substitui por `\x04root\x00...\x04root\x00...` **somente** se `blk0.count(pair) == 1 and len(u_name) >= 4 and len(g_name) >= 4`.
     - Pela implementação real de `apk-tools v3.0.8` (`src/adb.c:L671-704`, `adb_w_data()`), o bloco 0 usa uma tabela hash única de deduplicação para **todos** os blobs (metadados, diretórios, nomes de arquivo e usuários/grupos ACL). Portanto: (i) qualquer usuário/grupo macOS com < 4 caracteres (ex.: `dev`, `mac`, `ana`, `bob`) pula o patch **silenciosamente**, gerando APK com `uid/gid` do host; (ii) se `u_tok` já tiver sido deduplicado antes de `g_tok` no bloco 0 (ex.: nome do usuário aparece na URL/descrição/arquivo), `u_tok + g_tok` não ficam contíguos (`count == 0`), pulando silenciosamente; (iii) se o nome do usuário coincidir com um nome de diretório/arquivo deduplicado no bloco 0, o patch corrompe o nome desse diretório/arquivo para `"root"`; (iv) se o `apk` gerar compressão zstd (`ADBc`), `raw_apk.startswith(b"ADBd")` pula silenciosamente; (v) o pacote sai sem assinatura (`--sign-key` ausente), exigindo `--allow-untrusted` em produção.
  5. **Ausência de `/lib/apk/packages/<pkg>.{list,conffiles,conffiles_static}` e `/lib/upgrade/keep.d/<pkg>` (`L17-277`, `L7-P1-02`):** OpenWrt `package-pack.mk:L479-489, L566-584` injeta esses arquivos no payload para `sysupgrade` (`sysupgrade:L147-236`) e `default_postinst`/`default_prerm` (`functions.sh:L224, L358`). Sem `.list`, `sysupgrade -c`/`-o` não filtra os 126 arquivos do pacote e empacota todo o ARK (inclusive `overview.js` e `starlink-dish`) no backup; sem `.conffiles_static`, `sysupgrade -u` não reconhece os conffiles do ARK.
  6. **Ciclo de vida divergente e falhas no tratamento `.apk-new` (`L67-187`, `L7-P1-03`):**
     - `post-install` não chama `default_postinst`, executa apenas 5 dos 9 `/etc/uci-defaults/*` (omitindo `doctor`, `mwan3`, `ntp-clock`, `wifi`), não apaga os 5 executados, não executa `/etc/init.d/sysctl restart` para `99-ark-conntrack.conf`, não habilita `ark-clock-preserver`, e limpa `/tmp/luci-indexcache` sem wildcard `.*` (`L126`).
     - `pre-install` (`L74`) e `post-install` (`L87-91`) tratam `.apk-new` apenas para `*ark*` e `equipe-*`: **omitem `30-wireguard-wan.apk-new`, `starlink-telemetry.apk-new`, `/etc/ppp/ip-up.d/*.apk-new`, `/etc/odhcp6c.user.d/*.apk-new`, `/etc/sysctl.d/*.apk-new` e `/etc/nginx/conf.d/*.apk-new`**!
     - `pre-deinstall` (`L159`) omite `ark-clock-preserver` e `ark-speedify`.
     - `post-install` (`L98`) omite `/etc/hotplug.d/firewall/*` e `/lib/netifd/proto/*` no `chmod +x` (embora o payload tar/ADB já leve `0755` via `L206, L209`).
  7. **`provides:luci-app-ark-router-any` sem versão não gera conflito mútuo (`L233`, `L7-P1-05`):** Documentado em `apk-package.5.scd:L205-215`: `provides` não versionado permite instalar Lite e Full simultaneamente.
  8. **Ausência de guarda de espaço `/overlay` em `pre-install` + `/tmp/ark-cfg-preserve` previsível (`L67-76`, `L7-P1-06`):** Sem checagem de espaço livre em `/overlay`; uso de caminho fixo em `/tmp/ark-cfg-preserve` sem `mktemp -d`.
  9. **Portabilidade e duplicações (`L45-51, L57-64, L193-197, L221`, `L7-P2-01`):** Caminho hardcoded `/Users/user/.antigravity-tools-env/bin/apk` (`L61`); chamada `subprocess.run(["xattr", "-cr", payload_dir])` na `L221` **sem** o guarda `sys.platform == "darwin" and shutil.which("xattr")` (que já existe na `L57` — quebra com `FileNotFoundError` em Linux); filtro `._*`/`.DS_Store` duplicado em `L45-51` e `L193-197`; caminho morto `usr/lib/ark/ark-control` em `L94, L208`.
  - Pontos corretos: `--xattrs=no` e `COPYFILE_DISABLE=1` respeitam `AL-ARK-015`, `is_exec` (`L199-212`) aplica `0755` corretamente a `ip-up.d/*`, `*.uc`, `*.sh`, `*.qos` e `hotplug.d/*` (`AL-ARK-025`), e `apk verify --allow-untrusted` (`L274`) valida a integridade estrutural do ADB gerado.
- **Confronto com upstream:**
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/app_mkpkg.c` (`L139, L179-181, L339-342, L369-388`).
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/adb.c` (`L671-704` `adb_w_data`, `L767-770` `adb_w_blob`).
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/adb.h` (`L20-85`).
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/database.c` (`L3182-3265`).
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-package.5.scd` (`L188-221`).
  - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-mkpkg.8.scd` (`L1-52`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L479-489, L524-612`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/sysupgrade` (`L139-236`).
- **Sugestão:**
  - Usar `fakeroot` (ou container Linux/OpenWrt SDK com `fakeroot` + `--sign-key`, como `package-pack.mk:L593`) em vez de patch binário no ADB; gerar `/lib/apk/packages/<pkg>.{list,conffiles,conffiles_static}` e `/lib/upgrade/keep.d/<pkg>`; usar `provides:luci-app-ark-router-any=1` (versionado) para exclusão mútua; remover o subshell background `apk add`; alinhar `uci-defaults`/`init.d`/`pre-install` espaço `/overlay`; remover a linha duplicada `L221`.
  - **Antes (`scripts/build-apk-mac.py:L221, L233, L264`):**
    ```python
    subprocess.run(["xattr", "-cr", payload_dir], capture_output=True)
    ...
    "-I", "provides:luci-app-ark-router-any",
    ...
    if blk0.count(pair) == 1 and len(u_name) >= 4 and len(g_name) >= 4:
    ```
  - **Depois:**
    ```python
    # 1. Remover chamada duplicada L221 (ja executada com guarda na L57-59)
    # 2. Gerar /lib/apk/packages/<pkg>.{list,conffiles,conffiles_static} antes de mkpkg
    # 3. Usar provides versionado para conflito mutuo real:
    "-I", "provides:luci-app-ark-router-any=1",
    # 4. Invocar sob fakeroot (se disponivel) ou falhar explicitamente se ownership != root:root
    if shutil.which("fakeroot"):
        cmd = ["fakeroot", "--"] + cmd
    ```
  - **Impacto:** Elimina corrupção silenciosa de ownership/metadados ADB, corrige backup `sysupgrade -c/-o/-u`, evita corridas de lock `apk` e impede conflito Lite vs Full.

### 4.2. `main()` (`scripts/build-apk-mac.py:L279-L345`) — Nota: B
- **O que faz e papel arquitetural:** Lê `VERSION` (com opção explícita `--bump` / `ARK_BUMP=1` delegando para `bump_version.bump_and_sync`), constrói Lite e Full via `build_apk_variant()`, e cria 7 arquivos alias no diretório de saída (`dist/sdk/`).
- **Contrato / forma correta de chamar:** `python3 scripts/build-apk-mac.py [--bump [--note "..."]] [--no-bump]`. Lê envs `ARK_BUMP`, `ARK_NO_BUMP`, `ARK_PKG_RELEASE`, `ARK_PACKAGE_OUTPUT_DIR`.
- **Chamadores reais e ordem:** Invocado manualmente pelo desenvolvedor no macOS (`__main__`, `L346-347`).
- **Auditoria de engenharia:**
  1. **Versão de alias diverge do metadado ADB (`L303-305, L325, L334`, `L7-P2-02`):** Quando `ARK_PKG_RELEASE` não está definida, `pkg_version` é `"2.2.31"` (sem `-r1`), porém `L325` e `L334` copiam esse mesmo `.apk` para `luci-app-ark-router-2.2.31-r1.apk` e `luci-app-ark-router-full-2.2.31-r1.apk`. O nome do arquivo afirma `-r1` enquanto o cabeçalho ADB declara `2.2.31` (sem `-r1`; conforme `apk-package.5.scd:L52`, `-r#` é parte formal da especificação de versão APK e altera a comparação de versão em `apk_version_compare`, onde `2.2.31-r1 > 2.2.31`!).
  2. **Não lê `PKG_RELEASE` do `Makefile`:** Diferente de `build-ipk-mac.py:L381-394`, que lê `PKG_RELEASE` do `Makefile` e constrói `{version}-r{pkg_release}`, `build-apk-mac.py` ignora `PKG_RELEASE` salvo se `ARK_PKG_RELEASE` for passada.
  - Ponto positivo: `--bump` é estritamente opt-in (`L285`), protegendo o working tree contra mutações acidentais.
- **Confronto com upstream:** `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-package.5.scd` (`L47-53`) e `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk` (`L308, L595`: `$(1)-$(VERSION).apk`, onde `VERSION` inclui `-r$(PKG_RELEASE)`).
- **Sugestão:** Alinhar `pkg_version` com `Makefile` (`{version}-r{pkg_release}`) para que o nome do arquivo e o metadado ADB coincidam com o padrão do OpenWrt 25.12.
  - **Antes (`scripts/build-apk-mac.py:L303-305, L325`):**
    ```python
    pkg_version = version
    if os.environ.get("ARK_PKG_RELEASE"):
        pkg_version = f"{version}-r{os.environ.get('ARK_PKG_RELEASE')}"
    ...
    _safe_copy(lite_file, os.path.join(out_dir, f"luci-app-ark-router-{version}-r1.apk"))
    ```
  - **Depois:**
    ```python
    pkg_release = os.environ.get("ARK_PKG_RELEASE", "1")
    pkg_version = f"{version}-r{pkg_release}"
    ```
  - **Impacto:** Consistência de versionamento entre `apk list -I`, `Makefile` e nomes de artefatos.

### 4.3. `_safe_copy()` (`scripts/build-apk-mac.py:L318-L320`) — Nota: S
- **O que faz e papel arquitetural:** Helper aninhado em `main()` que evita `shutil.SameFileError` ao copiar o `.apk` gerado para aliases (ex.: quando `ARK_PKG_RELEASE=1` faz `lite_file` coincidir com `...-{version}-r1.apk`).
- **Contrato / forma correta de chamar:** `_safe_copy(src, dst)` com caminhos de arquivo válidos.
- **Chamadores reais e ordem:** `scripts/build-apk-mac.py:L323-327, L334-335`.
- **Auditoria de engenharia:** Correto e limpo (`os.path.abspath(src) != os.path.abspath(dst)` antes de `shutil.copyfile`).
- **Confronto com upstream:** Python stdlib `shutil.copyfile` (lança `SameFileError` quando origem e destino são o mesmo arquivo).

---

## 5. Auditoria de `scripts/build-ipk-mac.py`

**Funções encontradas: 2 | Funções auditadas: 2/2** (mais constantes de scripts de controle `L14-L114`).
Comando de enumeração: `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build-ipk-mac.py`.
```text
116:def build_ipk_variant(pkg_name, pkg_version, depends, description, is_full=False):
373:def main():
```

### 5.0. Scripts embutidos `POSTINST_SCRIPT`, `PRERM_SCRIPT`, `POSTRM_SCRIPT`, `CONFFILES_CONTENT` (`scripts/build-ipk-mac.py:L14-L114`) — Nota: D
- **O que faz e papel arquitetural:** Define os 4 arquivos de controle embutidos em `control.tar.gz` (`./postinst`, `./prerm`, `./postrm`, `./conffiles`).
- **Auditoria de engenharia:**
  1. **BUG CRÍTICO `L7-P0-05` (ausência de `[ -n "${IPKG_INSTROOT}" ] && exit 0`!):**
     `POSTINST_SCRIPT` (`L15`) checa apenas `[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0`, omitindo `[ -n "${IPKG_INSTROOT}" ] && exit 0`. `PRERM_SCRIPT` (`L81-100`) e `POSTRM_SCRIPT` (`L102-107`) não checam nem `IPKG_INSTROOT` nem `IPKG_NO_SCRIPT`. Em instalações offline (`opkg --offline-root` / OpenWrt ImageBuilder), `opkg` define `IPKG_INSTROOT` e executa esses scripts — sem a guarda, eles aplicam `chmod`, `uci`, `/etc/init.d/* start/stop` e `opkg install` no `/` da máquina host!
  2. **Subshell background `opkg install` em `POSTINST_SCRIPT` (`L63-77`, `L7-P0-06`):** Dispara `( sleep 6; ... opkg install ... ) >/dev/null 2>&1 &`, criando corrida pelo `/var/lock/opkg.lock` em instalações em lote e falta de `</dev/null`. Além disso, `L74` (`[ -x /usr/bin/ucode ] && opkg install ucode-mod-socket`) ficou **fora** do bloco de proteção QSDK ABI (`L71-73`)!
  3. **Desalinhamento de ciclo de vida (`L14-114`, `L7-P1-03`):** Não chama `default_postinst` (diferente do `Makefile`/SDK): omite 4/9 `uci-defaults` (`doctor`, `mwan3`, `ntp-clock`, `wifi`), não apaga os 5 executados, não roda `/etc/init.d/sysctl restart`, não habilita `ark-clock-preserver`, omite `ark-clock-preserver` e `ark-speedify` de `PRERM_SCRIPT` (`L83`), omite `/etc/hotplug.d/firewall/*` e `/lib/netifd/proto/*` no `chmod +x` (`L21-26`), limpa `/tmp/luci-indexcache` sem `.*` (`L54, L103`), e inclui caminho morto `/usr/lib/ark/ark-control` (`L21`).
  4. **`CONFFILES_CONTENT` (`L109-114`):** Lista `/etc/config/equipe_perf` (ausente em `data.tar.gz`) sem gerar `/lib/upgrade/keep.d/<pkg>` (que `package-pack.mk:L479-489` cria automaticamente no SDK).
  - Nota positiva: em `PRERM_SCRIPT:L82` (como não passa por `default_prerm`), `$1` é de fato `"upgrade"` quando o `opkg` faz upgrade direto deste `.ipk` (porém adicionar `[ "${PKG_UPGRADE:-0}" = "1" ]` torna-o imune a wrappers).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk` (`L479-515`) e `https://openwrt.org/docs/guide-developer/packages` (guarda obrigatório `[ -n "$IPKG_INSTROOT" ]`).
- **Sugestão:** Inserir `[ -n "${IPKG_INSTROOT}" ] && exit 0` no topo de `POSTINST_SCRIPT`, `PRERM_SCRIPT` e `POSTRM_SCRIPT`, remover o subshell background `opkg install`, alinhar todos os `uci-defaults` (removendo após `exit 0`) e `init.d`.
  - **Antes (`scripts/build-ipk-mac.py:L14-15, L81-82, L102-103`):**
    ```sh
    #!/bin/sh
    [ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
    ```
  - **Depois:**
    ```sh
    #!/bin/sh
    [ -n "${IPKG_INSTROOT}" ] && exit 0
    [ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
    ```
  - **Impacto:** Impede mutação do sistema operacional host em ImageBuilder / `opkg --offline-root` e elimina corridas de lock do `opkg`.

### 5.1. `build_ipk_variant()` (`scripts/build-ipk-mac.py:L116-L371`) — Nota: C
- **O que faz e papel arquitetural:** Monta o payload de `root/` (+ `dist/minified/`), gera `data.tar.gz` e `control.tar.gz` em memória com Python `tarfile` (`GNU_FORMAT`, `uid=0`, `gid=0`, `uname=root`, `gname=root`, `pax_headers={}`), empacota `./debian-binary`, `./data.tar.gz` e `./control.tar.gz` no container `.ipk` (formato `tar.gz` nativo do OpenWrt `ipkg-build`).
- **Contrato / forma correta de chamar:** `build_ipk_variant(pkg_name, pkg_version, depends, description, is_full=False) -> str (out_file)`. Lê env `ARK_PACKAGE_OUTPUT_DIR` e `ARK_QOS_WITH_CTINFO`.
- **Chamadores reais e ordem:** `scripts/build-ipk-mac.py:L407` (Lite) e `L416` (Full). Referenciado em `tests/test_senior_audit_fixes.py:L194`.
- **Auditoria de engenharia:**
  - **Conformidade validada (sem falso positivo):** O container externo em `tar.gz` (`L333-368`) com `GNU_FORMAT` e membros `./debian-binary` (`"2.0\n"`), `./data.tar.gz`, `./control.tar.gz` **é exatamente o formato oficial do OpenWrt `scripts/ipkg-build:L182-195`** (OpenWrt não usa `ar` desde o Attitude Adjustment; usa `tar --format=gnu --numeric-owner --sort=name ... | gzip -n`). O uso de Python `tarfile.GNU_FORMAT` com `uid=0`, `gid=0`, `uname="root"`, `gname="root"` e `pax_headers={}` também evita completamente vazamento de `uid=501` e xattrs APFS (`AL-ARK-015`, sem depender de `COPYFILE_DISABLE` do BSD tar).
  - **Defeitos reais encontrados:**
    1. **`Architecture: all` com ELF `aarch64` no Full (`L166-168, L242`, `L7-P0-03`):** Empacota `root/usr/bin/starlink-dish` (`aarch64`) num `.ipk` `Architecture: all`.
    2. **Colisão de arquivos com `luci-compat`/`luci-app-mwan3` (`L129-130`, `L7-P0-04`):** Mesma colisão de `cbi/header.htm`, `mwan3.lua`, `status_diagnostics.htm`.
    3. **Ausência total de `./preinst` (`L248-326`, `L7-P1-06`):** Não empacota o guarda de espaço livre em `/overlay` (`>= 3.5 MB` Lite / `>= 35 MB` Full do `Makefile:L102-125`). Em roteadores de 16 MB flash com `opkg`, o Full pode lotar JFFS2 e corromper o sistema.
    4. **Ausência de `Conflicts:` no `./control` (`L238-246`, `L7-P1-05`):** Permite colisão entre Lite e Full.
    5. **Ausência de `Installed-Size:` no `./control` (`L238-246`, `L7-P2-03`):** OpenWrt `scripts/ipkg-build:L184-186` calcula `Installed-Size` (tamanho descomprimido de `data.tar.gz`) para que `opkg` valide espaço livre em flash antes da extração e exiba o tamanho em `opkg info`.
    6. **Fragilidade para symlinks e reprodutibilidade (`L122, L172, L208-233`, `L7-P2-03`):** `L232-233` abre todo arquivo com `open(file_path, "rb")` sem checar `f_info.issym()` (falharia se `root/` vier a ter symlink — hoje há 0); `mtime = int(time.time())` e `mode="w:gz"` (sem `gzip.GzipFile(mtime=...)` / `SOURCE_DATE_EPOCH`) geram `.ipk` não reprodutíveis byte-a-byte (diferente do `gzip -n` e `--mtime="$TIMESTAMP"` de `ipkg-build:L182, L195`).
    7. **Permissões `is_exec` (`L216-230`):** Aplica corretamente `0755` a `ip-up.d/*`, `*.uc`, `*.sh` (inclusive `lib/netifd/proto/amneziawg.sh`), `*.qos` e `hotplug.d/*`, mas mantém caminho morto `./usr/lib/ark/ark-control` (`L225`).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/scripts/ipkg-build` (`L17-24, L182-196`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk` (`L433-434, L479-515`).
- **Sugestão:** Adicionar `./preinst`, campo `Installed-Size` e `Conflicts` em `./control`, respeitar `SOURCE_DATE_EPOCH` com `gzip.GzipFile(mtime=0)`, e guardar `f_info.issym()`.
  - **Antes (`scripts/build-ipk-mac.py:L238-246`):**
    ```python
    control_content = f"""Package: {pkg_name}
    Version: {pkg_version}
    Depends: {depends}
    Section: luci
    Architecture: all
    Maintainer: ARK Router contributors
    License: MIT
    Description: {description}
    """
    ```
  - **Depois:**
    ```python
    import gzip
    installed_size = len(gzip.decompress(data_bytes))
    conflicts_pkg = "luci-app-ark-router" if is_full else "luci-app-ark-router-full"
    control_content = f"""Package: {pkg_name}
    Version: {pkg_version}
    Depends: {depends}
    Conflicts: {conflicts_pkg}
    Section: luci
    Architecture: {"aarch64_generic" if is_full else "all"}
    Installed-Size: {installed_size}
    Maintainer: ARK Router contributors
    License: MIT
    Description: {description}
    """
    ```
  - **Impacto:** Habilita checagem nativa de espaço do `opkg` antes de gravar em flash, impede colisão Lite/Full e corrige arquitetura do perfil Full.

### 5.2. `main()` (`scripts/build-ipk-mac.py:L373-L429`) — Nota: C
- **O que faz e papel arquitetural:** Lê `VERSION` e `PKG_RELEASE` do `Makefile` (com override por `ARK_PKG_RELEASE` ou `sys.argv[1]`), monta `pkg_version = f"{version}-r{pkg_release}"` e gera pacotes `.ipk` Lite e Full + aliases em `dist/sdk/`.
- **Contrato / forma correta de chamar:** `python3 scripts/build-ipk-mac.py [release_num]`. Lê envs `ARK_PKG_RELEASE`, `ARK_PACKAGE_OUTPUT_DIR`.
- **Chamadores reais e ordem:** Invocado manualmente no macOS (`__main__`, `L430-431`).
- **Auditoria de engenharia:**
  1. **`lite_depends == full_depends` drasticamente reduzidas (`L402-403`, `L7-P1-04`):** Ambos definem apenas `"luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci"` (mais QoS via `augment_qos_dependencies`). Embora a redução provavelmente vise evitar falhas em OpenWrt 19.07/QSDK (onde `owut`/`miniupnpd-nftables`/`luci-app-package-manager` não existem), ela remove **inclusive** dependências que existem em todas as versões (`nlbwmon`, `luci-app-nlbwmon`, `luci-app-sqm`, `luci-app-mwan3`, `luci-app-upnp`, `iwinfo`, `curl`, `kmod-tun`) e não diferencia Lite de Full (`zerotier`, `jool`). Um usuário que instale `luci-app-ark-router-full.ipk` em OpenWrt 24.10 não recebe `zerotier`, `jool`, `nlbwmon`, `mwan3` nem `curl`!
  2. **Cópia de alias sem `_safe_copy` (`L410-412, L419`):** Seguro aqui porque `lite_file` é `luci-app-ark-router-{pkg_version}.ipk` e nenhum alias tem esse exato nome.
  - Ponto positivo: lê `PKG_RELEASE` do `Makefile` (`L381-388`) de forma coerente.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk` (`L306`: nome canônico `${pkg}_${version}_${arch}.ipk`; note que `build-ipk-mac.py` usa hífen `${pkg}-${version}.ipk`, que o `opkg install ./arquivo.ipk` aceita normalmente, porém diverge do padrão de feed `opkg-make-index`).
- **Sugestão:** Introduzir flag `--profile=legacy|modern` (ou separar `lite_depends`/`full_depends` reais para OpenWrt 24.10 e perfil `--qsdk-minimal` explícito para QSDK/19.07) para que Full e Lite em OpenWrt padrão tragam suas dependências reais.
  - **Antes (`scripts/build-ipk-mac.py:L402-403`):**
    ```python
    lite_depends = "luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci"
    full_depends = "luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci"
    ```
  - **Depois:**
    ```python
    lite_depends = "luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci, nlbwmon, luci-app-nlbwmon, kmod-sched-act-police, irqbalance, luci-app-sqm, luci-app-mwan3, luci-app-upnp, kmod-tun, iwinfo, curl"
    full_depends = lite_depends + ", zerotier, kmod-jool-netfilter, jool-tools-netfilter"
    # (Com flag --minimal-deps para QSDK/19.07 mantendo apenas luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci)
    ```
  - **Impacto:** Garante paridade funcional entre `.ipk` local e `Makefile` em OpenWrt 22.03–24.10 sem quebrar QSDK.

---

## 6. Auditoria de `scripts/qos_package_deps.py`

**Funções encontradas: 2 | Funções auditadas: 2/2** (mais bloco CLI `L41-L49`).
Comando de enumeração: `rg -n '^\s*(async\s+)?def\s+\w+' scripts/qos_package_deps.py`.
```text
11:def qos_dependencies(with_ctinfo=None):
32:def augment_qos_dependencies(base, package_format=None):
```

### 6.1. `qos_dependencies()` (`scripts/qos_package_deps.py:L11-L29`) — Nota: A
- **O que faz e papel arquitetural:** Faz parse de `ARK_QOS_BASE_DEPENDS` e (se `with_ctinfo == "1"`) `ARK_QOS_CTINFO_DEPENDS` diretamente do `Makefile` canônico, validando cada token com regex estrita `^\+[a-z0-9][a-z0-9+_.-]*$`.
- **Contrato / forma correta de chamar:** `qos_dependencies(with_ctinfo=None) -> list[str]`. Lê `ARK_QOS_WITH_CTINFO` (default `"1"`). Lança `ValueError` em escolha inválida ou declaração malformada.
- **Chamadores reais e ordem:** `scripts/qos_package_deps.py:L35` (`augment_qos_dependencies`), `tests/test_qos_package_deps.py`.
- **Auditoria de engenharia:** Boa validação fail-closed (`re.fullmatch`). Três melhorias menores (`L7-P2-05`): (a) `(REPO / "Makefile").read_text()` (`L15`) sem `encoding="utf-8"` (pode falhar em locale Windows/C); (b) regex `r"^" + name + r":=(.+)$"` (`L21`) não tolera espaços ao redor de `:=` nem continuação de linha `\`; (c) comentário/nome de arquivo aceita `+` no corpo mas rejeita letras maiúsculas se um dia um pacote tiver.
- **Confronto com upstream:** `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-package.5.scd` (`L44`: nomes de pacote permitem `[a-zA-Z0-9._+-]`).
- **Sugestão:** Passar `encoding="utf-8"` em `read_text()` e permitir espaços ao redor de `:=`.
  - **Antes (`scripts/qos_package_deps.py:L15, L21`):**
    ```python
    source = (REPO / "Makefile").read_text()
    ...
    match = re.search(r"^" + name + r":=(.+)$", source, re.MULTILINE)
    ```
  - **Depois:**
    ```python
    source = (REPO / "Makefile").read_text(encoding="utf-8")
    ...
    match = re.search(r"^" + name + r"\s*:=\s*(.+)$", source, re.MULTILINE)
    ```
  - **Impacto:** Portabilidade em ambientes com locale não-UTF-8 e resiliência a formatação do `Makefile`.

### 6.2. `augment_qos_dependencies()` e bloco CLI (`scripts/qos_package_deps.py:L32-L49`) — Nota: A
- **O que faz e papel arquitetural:** Adiciona as dependências QoS de `qos_dependencies()` a uma string `base` sem duplicatas, formatada com `", "` (`opkg`) ou `" "` (`apk`); bloco CLI expõe `--format` e `--base`.
- **Contrato / forma correta de chamar:** `augment_qos_dependencies(base, package_format=None) -> str`. CLI: `python3 scripts/qos_package_deps.py --format {opkg|apk} [--base "..."]`.
- **Chamadores reais e ordem:** `scripts/build-apk-mac.py:L18`, `scripts/build-ipk-mac.py:L117`, `scripts/build-apk-manual-wsl.sh:L116`, `tests/test_qos_package_deps.py`.
- **Auditoria de engenharia:** Funcional e bem testado (`test_qos_package_deps.py`). Defeito menor (`L7-P2-05`): não aceita parâmetro opcional `with_ctinfo=None` para repassar a `qos_dependencies(with_ctinfo)` (forçando mutação de `os.environ["ARK_QOS_WITH_CTINFO"]` em chamadores Python).
- **Confronto com upstream:** Formato `Depends:` separado por vírgula em `opkg` (`package-pack.mk:L364`) e separado por espaço em `apk mkpkg` (`package-pack.mk:L608`).
- **Sugestão:** Adicionar parâmetro opcional `with_ctinfo=None` e repassá-lo a `qos_dependencies(with_ctinfo)`.
  - **Antes (`scripts/qos_package_deps.py:L32, L35`):**
    ```python
    def augment_qos_dependencies(base, package_format=None):
        ...
        for dependency in qos_dependencies():
    ```
  - **Depois:**
    ```python
    def augment_qos_dependencies(base, package_format=None, with_ctinfo=None):
        ...
        for dependency in qos_dependencies(with_ctinfo=with_ctinfo):
    ```
  - **Impacto:** API limpa e testável sem depender de variável global de ambiente.

---

## 7. Auditoria de `scripts/build_frontend_bundle.py`

**Funções encontradas: 5 | Funções auditadas: 5/5.**
Comando de enumeração: `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build_frontend_bundle.py`.
```text
48:def find_node():
54:def assemble_bundle(src_base_dir=None, is_v2=False):
98:def validate_syntax(file_path):
115:def build_i18n_assets(version_val):
180:def main():
```

### 7.1. `find_node()` (`scripts/build_frontend_bundle.py:L48-L52`) — Nota: A
- **O que faz e papel arquitetural:** Procura o executável Node.js (`node`, `node.exe`, `/mnt/c/Program Files/nodejs/node.exe`) via `shutil.which`.
- **Contrato / forma correta de chamar:** `find_node() -> str | None`.
- **Chamadores reais e ordem:** `validate_syntax()` (`L99`).
- **Auditoria de engenharia:** Correto; cobre macOS, Linux, Windows e WSL. Melhoria menor: `shutil.which("/mnt/c/Program Files/nodejs/node.exe")` funciona se o arquivo tiver bit executável, mas `os.path.isfile` com fallback seria mais explícito em WSL sem `+x` no NTFS.
- **Confronto com upstream:** Python stdlib `shutil.which`.
- **Sugestão:** Checar `os.access(cmd, os.X_OK)` ou `os.path.isfile(cmd)` para caminhos absolutos em WSL.
  - **Antes (`scripts/build_frontend_bundle.py:L49-51`):** `if shutil.which(cmd): return cmd`
  - **Depois:** `found = shutil.which(cmd); if found: return found`
  - **Impacto:** Retorna o caminho resolvido real em vez do nome curto.

### 7.2. `assemble_bundle()` (`scripts/build_frontend_bundle.py:L54-L96`) — Nota: B
- **O que faz e papel arquitetural:** Concatena ordenadamente os 7 arquivos de `src/core/` (`CORE_FILES`) e os 16 módulos de `src/modules/` (`MODULE_FILES`), injeta `ARK_BUILD_VERSION` em `header.js` e anexa `return view.extend(Object.assign({}, ...));`.
- **Contrato / forma correta de chamar:** `assemble_bundle(src_base_dir=None, is_v2=False) -> str`. Lança `FileNotFoundError` se algum arquivo listado faltar.
- **Chamadores reais e ordem:** `main()` (`L197`).
- **Auditoria de engenharia:**
  1. **Fonte de versão não canônica (`L58-62`, `L7-P2-04`):** Lê `root/usr/share/ark-router/VERSION` em vez do `VERSION` da raiz do repositório, com fallback obsoleto `"2.2.1"` (`L59`).
  2. **Substituição silenciosa de versão (`L73`):** `re.sub(r"const ARK_BUILD_VERSION = '[^']+';", ...)` não usa `re.subn` para verificar `count == 1`; se `header.js` mudar aspas ou formato, a versão fica silenciosamente congelada.
  3. **Ramo legado `is_v2` (`L74-75`, `L7-P2-04`):** Mantém suporte a `overview_v2.css`, artefato proibido pela regra de governança (`10-spec-driven-governance.md`) e bloqueado por `offline-review.sh:L192-194`.
  4. **Detecção de arquivos órfãos em `src/`:** Como `CORE_FILES` e `MODULE_FILES` são listas manuais (`L19-46`), um arquivo `.js` novo criado em `src/core/` ou `src/modules/` e esquecido nessas listas é silenciosamente ignorado sem aviso.
- **Confronto com upstream:** LuCI view module pattern (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/view.js`, `view.extend(...)`).
- **Sugestão:** Ler o `VERSION` da raiz (falhando se ausente), validar `count == 1` com `re.subn` e remover o ramo `is_v2`.
  - **Antes (`scripts/build_frontend_bundle.py:L58-62, L73`):**
    ```python
    version_file = os.path.join(REPO_DIR, "root", "usr", "share", "ark-router", "VERSION")
    version_val = "2.2.1"
    ...
    content = re.sub(r"const ARK_BUILD_VERSION = '[^']+';", f"const ARK_BUILD_VERSION = '{version_val}';", content)
    ```
  - **Depois:**
    ```python
    version_file = os.path.join(REPO_DIR, "VERSION")
    with open(version_file, "r", encoding="utf-8") as vf:
        version_val = vf.read().strip()
    ...
    content, n_subs = re.subn(r"const ARK_BUILD_VERSION = '[^']+';", f"const ARK_BUILD_VERSION = '{version_val}';", content)
    if n_subs != 1:
        raise ValueError("ARK_BUILD_VERSION placeholder not found in src/core/header.js")
    ```
  - **Impacto:** Evita dessincronia silenciosa de versão no frontend.

### 7.3. `validate_syntax()` (`scripts/build_frontend_bundle.py:L98-L113`) — Nota: B
- **O que faz e papel arquitetural:** Valida a sintaxe JavaScript de um arquivo gerado executando `node --check <path>` (com tradução `wslpath -w` quando roda `node.exe` sob WSL).
- **Contrato / forma correta de chamar:** `validate_syntax(file_path) -> bool`.
- **Chamadores reais e ordem:** `build_i18n_assets()` (`L150`, `L176` — **retorno descartado!**) e `main()` (`L228`).
- **Auditoria de engenharia:** **Silenciosamente aprova sem Node (`L100-101`, `L7-P1-07`)**: se `find_node()` retornar `None`, retorna `True` sem sequer emitir aviso em `stderr`, criando falso positivo de validação de sintaxe em ambientes sem Node.js.
- **Confronto com upstream:** Node.js CLI `--check` (verifica sintaxe sem executar).
- **Sugestão:** Emitir aviso explícito (ou falhar por padrão, permitindo opt-out `--allow-no-node`).
  - **Antes (`scripts/build_frontend_bundle.py:L100-101`):**
    ```python
    if not node:
        return True
    ```
  - **Depois:**
    ```python
    if not node:
        print("ERRO: Node.js não encontrado para validar sintaxe JS.", file=sys.stderr)
        return False
    ```
  - **Impacto:** Elimina falso positivo de validação sintática no pipeline de build.

### 7.4. `build_i18n_assets()` (`scripts/build_frontend_bundle.py:L115-L178`) — Nota: C
- **O que faz e papel arquitetural:** Converte `po/{en,es}/ark.po` nos arquivos JS `root/www/luci-static/resources/view/equipe-dashboard/i18n.{en,es}.js` e emite um stub leve para `i18n.pt-br.js` (economizando ~451 KB em `/overlay` porque PT-BR é nativo no `overview.js`).
- **Contrato / forma correta de chamar:** `build_i18n_assets(version_val) -> list[str]`.
- **Chamadores reais e ordem:** `main()` (`L226`, somente quando `not args.v2`).
- **Auditoria de engenharia:**
  1. **BUG REAL de parsing/unescaping `.po` (`L158-170`, `L7-P1-07`):**
     `current_id = line[7:-1].replace('\\"', '"').replace('\\n', '\n')`
     `current_str = line[8:-1].replace('\\"', '"').replace('\\n', '\n')`
     **Efeito real comprovado no repositório atual:** em `po/en/ark.po:L2937-2938` e `po/es/ark.po:L2937-2938`, há entradas com `\\"` (`Clique em \\"+ Nova Regra\\"`). O `.replace('\\"', '"')` substitui apenas o segundo `\"`, deixando uma barra invertida literal `\"` que `json.dumps` serializa em `i18n.en.js` como:
     `No custom rules configured. Click \\\"+ New Rule\\\" to route specific ports or devices.`
     Além de exibir `\"` na UI, a chave `msgid` gerada não casa com a string real de `src/modules/render.js:L2331` (`Clique em "+ Nova Regra"`). Ademais, o parser não trata entradas GNU gettext multi-linha (`msgid ""\n"..."`), não desescapa `\\` nem `\t`, e aceita linhas inválidas de `.po` com aspas não escapadas (como `po/en/ark.po:L9049-9050`) que quebrariam `msgfmt`/`po2lmo`.
  2. **Retorno de `validate_syntax()` descartado (`L150, L176`, `L7-P1-07`):** Chama `validate_syntax(dst_p)` sem checar o retorno booleano — se um dicionário JS gerado tiver erro de sintaxe, o build continua e retorna `exit 0`.
  3. **Injeção não escapada de `version_val` (`L144, L172`):** Interpola `{version_val}` direto em string JS single-quoted em vez de `json.dumps(version_val)`.
- **Confronto com upstream:** GNU gettext PO File format (`https://www.gnu.org/software/gettext/manual/html_node/PO-Files.html`: regras de strings C multi-linha e sequências de escape `\"`, `\\`, `\n`, `\t`).
- **Sugestão:** Usar decodificador de strings C/PO completo (suportando continuação `"..."` e escapes `\\`, `\"`, `\n`, `\t`), checar o retorno de `validate_syntax(dst_p)` e levantar exceção/sair com código `1` se falhar.
  - **Antes (`scripts/build_frontend_bundle.py:L162-177`):**
    ```python
    if line.startswith('msgid "'):
        current_id = line[7:-1].replace('\\"', '"').replace('\\n', '\n')
    elif line.startswith('msgstr "') and current_id is not None:
        current_str = line[8:-1].replace('\\"', '"').replace('\\n', '\n')
        ...
    validate_syntax(dst_p)
    ```
  - **Depois:**
    ```python
    # Usar parser PO com suporte a continuacoes "..." e unescape sequencial por regex:
    _PO_ESC = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}
    def _unescape_po(s):
        return re.sub(r'\\([ntr"\\])', lambda m: _PO_ESC[m.group(1)], s)
    ...
    if not validate_syntax(dst_p):
        raise RuntimeError(f"Erro de sintaxe JS em {dst_p}")
    ```
  - **Impacto:** Corrige traduções quebradas com aspas em EN/ES, alinha ao padrão GNU gettext e impede empacotamento de dicionário JS com erro de sintaxe.

### 7.5. `main()` (`scripts/build_frontend_bundle.py:L180-L236`) — Nota: C
- **O que faz e papel arquitetural:** CLI principal com flags `--v2`, `--check` e `--quiet`; gera ou verifica `overview.js` e (fora de `--v2`) regera `i18n.{en,es,pt-br}.js`.
- **Contrato / forma correta de chamar:** `python3 scripts/build_frontend_bundle.py [--check] [--quiet] [--v2]`. Exit code `0` em sucesso, `1` em dessincronia ou erro de sintaxe.
- **Chamadores reais e ordem:** `tests/run_local_tests.sh:L76` (`--check`), `scripts/offline-review.sh:L305, L360` (`--check`), `scripts/ralph-loop.sh:L216` (`--check`), `tests/deploy_to_vm.ps1:L18`.
- **Auditoria de engenharia:**
  1. **`--check` cego para `i18n.*.js` e sintaxe (`L199-214`, `L7-P1-07`):** O modo `--check` compara apenas `overview.js` contra `assemble_bundle()`. Se alguém editar `po/en/ark.po` ou `po/es/ark.po` sem regerar `i18n.en.js` / `i18n.es.js`, `--check` retorna `0` (`[OK] Bundle frontend em sincronia perfeita!`). Além disso, `--check` não chama `validate_syntax(target_output)`.
  2. **Flag obsoleta `--v2` (`L182, L193-224`, `L7-P2-04`):** Cria arquivos `overview_v2.js` e `overview_v2.css` expressamente proibidos pela governança do projeto (`AUD-010`).
  3. **Duplicação da leitura de `VERSION` (`L187-191`):** Repete exatamente `L58-62` de `assemble_bundle()`.
- **Confronto com upstream:** `scripts/offline-review.sh:L192-194` (proíbe `overview_v2.*`) e `.agents/rules/10-spec-driven-governance.md`.
- **Sugestão:** Estender `--check` para comparar também o conteúdo esperado de `i18n.{en,es,pt-br}.js` em memória e remover `--v2`.
  - **Antes (`scripts/build_frontend_bundle.py:L199-214`):** valida apenas `current_content != bundle_content` para `overview.js`.
  - **Depois:** extrair função pura `render_i18n_assets(version_val) -> dict[path, content]` e em `args.check` comparar todos os 4 artefatos (`overview.js` + `i18n.{en,es,pt-br}.js`) além de chamar `validate_syntax(target_output)`.
  - **Impacto:** Impede deploy de `.po` atualizado com `i18n.*.js` defasado em CI e pre-push.

---

## 8. Auditoria de `scripts/offline-review.sh`

**Funções encontradas: 9 | Funções auditadas: 9/9** (mais parsing de flags `L46-80` e pipeline principal `L165-397`).
Comando de enumeração: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' scripts/offline-review.sh`.
```text
29:usage() {
82:pass() {
87:warn() {
92:fail() {
97:pick_python() {
115:is_shell_target() {
136:get_changed_files() {
150:get_added_lines_for_file() {
351:		run_step() {
```

### 8.1. `usage()` (`scripts/offline-review.sh:L29-L44`) — Nota: S
- **O que faz e papel arquitetural:** Imprime a documentação CLI das opções `--staged`, `--working`, `--range`, `--full`, `--with-tests`, `--help`.
- **Contrato / forma correta de chamar:** Sem argumentos; saída em `stdout` (ou redirecionada para `stderr` na `L76`).
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L71, L76`.
- **Auditoria de engenharia:** POSIX puro (`cat <<'EOF'`), sem expansão indesejada, consistente com todas as flags tratadas no loop `L46-80`.
- **Confronto com upstream:** POSIX `sh` here-doc com delimitador citado (`shellcheck -s sh` limpo).

### 8.2. `pass()` (`scripts/offline-review.sh:L82-L85`) — Nota: S
- **O que faz e papel arquitetural:** Incrementa contador global `PASSES` e imprime `[PASS] <mensagem>`.
- **Contrato / forma correta de chamar:** `pass "<mensagem>"`. Usa `$PASSES`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L334, L339, L342, L355, L384`.
- **Auditoria de engenharia:** POSIX puro (`$((PASSES + 1))`, `printf '%s\n'`), seguro contra format string.
- **Confronto com upstream:** POSIX `sh` (`shellcheck -s sh` limpo).

### 8.3. `warn()` (`scripts/offline-review.sh:L87-L90`) — Nota: S
- **O que faz e papel arquitetural:** Incrementa contador global `WARNS` e imprime `[WARN] <mensagem>` sem causar falha no exit code final.
- **Contrato / forma correta de chamar:** `warn "<mensagem>"`. Usa `$WARNS`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L295`.
- **Auditoria de engenharia:** POSIX puro, `printf` seguro.
- **Confronto com upstream:** POSIX `sh` (`shellcheck -s sh` limpo).

### 8.4. `fail()` (`scripts/offline-review.sh:L92-L95`) — Nota: S
- **O que faz e papel arquitetural:** Incrementa contador global `FAILS` (fazendo o script sair com código `1` na `L397`) e imprime `[FAIL] <mensagem>` em `stderr`.
- **Contrato / forma correta de chamar:** `fail "<mensagem>"`. Usa `$FAILS`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L190, L193, L215, L218, L221, L229, L233, L238, L243, L246, L252, L266, L272, L284, L306, L332, L349, L357, L379, L386`.
- **Auditoria de engenharia:** POSIX puro, direciona falhas para `stderr`.
- **Confronto com upstream:** POSIX `sh` (`shellcheck -s sh` limpo).

### 8.5. `pick_python()` (`scripts/offline-review.sh:L97-L111`) — Nota: B
- **O que faz e papel arquitetural:** Seleciona o interpretador Python 3 priorizando `ARK_PYTHON_CMD`, depois `/Users/user/.antigravity-tools-env/bin/python3`, depois `python3` no `PATH`.
- **Contrato / forma correta de chamar:** `PYTHON_BIN="$(pick_python)"`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L113`.
- **Auditoria de engenharia:** Contém caminho pessoal hardcoded `/Users/user/.antigravity-tools-env/bin/python3` (`L102-104`, `L7-P2-01`). Deve usar `"${HOME}/.antigravity-tools-env/bin/python3"` para portabilidade entre máquinas/usuários.
- **Confronto com upstream:** POSIX `sh` (`command -v`, `$HOME`).
- **Sugestão:** Substituir `/Users/user` por `${HOME}`.
  - **Antes (`scripts/offline-review.sh:L102-104`):**
    ```sh
    if [ -x "/Users/user/.antigravity-tools-env/bin/python3" ]; then
    	printf '%s\n' "/Users/user/.antigravity-tools-env/bin/python3"
    ```
  - **Depois:**
    ```sh
    if [ -n "${HOME:-}" ] && [ -x "$HOME/.antigravity-tools-env/bin/python3" ]; then
    	printf '%s\n' "$HOME/.antigravity-tools-env/bin/python3"
    ```
  - **Impacto:** Portabilidade em qualquer workstation ou CI sem expor nome de usuário local.

### 8.6. `is_shell_target()` (`scripts/offline-review.sh:L115-L134`) — Nota: C
- **O que faz e papel arquitetural:** Decide se um arquivo alterado deve passar pelas checagens POSIX (`sh -n`, `dash -n`, `shellcheck -s sh`).
- **Contrato / forma correta de chamar:** `is_shell_target "<caminho_relativo>"` -> exit code `0` (sim) ou `1` (não). Usa globais `REPO_DIR`, `_target`, `_first`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L226`.
- **Auditoria de engenharia:** **Defeito real (`L7-P1-08`):** `L118` retorna `0` imediatamente para qualquer `*.sh` **antes** de inspecionar o shebang (`L125-132`). Consequência: scripts intencionalmente Bash (`#!/usr/bin/env bash` ou `#!/bin/bash`), como `tests/run_local_tests.sh` e `scripts/build-apk-manual-wsl.sh` (se usarem `pipefail`/`BASH_SOURCE`), são classificados como POSIX `sh` e submetidos a `sh -n`/`dash -n`/`shellcheck -s sh`, gerando falsos positivos se modificados! Em `L121`, `.uc` (ucode) também não está na lista explícita de exclusão (salvo apenas porque o shebang `#!/usr/bin/ucode` não casa `L128`).
- **Confronto com upstream:** POSIX `sh` vs Bash shebang (`#!/usr/bin/env bash` em `tests/run_local_tests.sh:L1`).
- **Sugestão:** Checar primeiro se o shebang é `bash`; somente classificar como alvo POSIX `sh` scripts sem shebang `bash`.
  - **Antes (`scripts/offline-review.sh:L117-120`):**
    ```sh
    case "$_target" in
    	*.sh|*.qos|.githooks/pre-commit|.githooks/pre-push)
    		return 0
    		;;
    ```
  - **Depois:**
    ```sh
    if [ -f "$REPO_DIR/$_target" ]; then
    	_first="$(head -n 1 "$REPO_DIR/$_target" 2>/dev/null || true)"
    	case "$_first" in
    		'#!/bin/bash'*|'#!/usr/bin/env bash'*) return 1 ;;
    	esac
    fi
    case "$_target" in
    	*.sh|*.qos|.githooks/pre-commit|.githooks/pre-push)
    		return 0
    		;;
    ```
  - **Impacto:** Evita bloqueio indevido no pre-commit/pre-push ao editar `tests/run_local_tests.sh` ou scripts bash de tooling.

### 8.7. `get_changed_files()` (`scripts/offline-review.sh:L136-L148`) — Nota: B
- **O que faz e papel arquitetural:** Lista arquivos adicionados/modificados/copiados/renomeados (`--diff-filter=ACMR`) para o modo selecionado (`staged`, `range` ou `working`).
- **Contrato / forma correta de chamar:** `get_changed_files > "$TMP_LIST"`. Lê `MODE`, `REPO_DIR`, `RANGE_SPEC`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L171`.
- **Auditoria de engenharia:** No modo `working` (`L145`, padrão do CLI e fallback do `.githooks/pre-push:L10`), `git diff --name-only` vê **apenas** alterações unstaged em arquivos já rastreados: ignora alterações staged (`git diff --cached`) e arquivos novos untracked (ex.: um arquivo `.env` ou `.key` novo ainda não adicionado ao Git passa invisível em `--working`, embora seja barrado em `--staged` no commit). Além disso, `|| true` em `L142` oculta um `RANGE_SPEC` inválido (ex.: ref inexistente resulta em `0 arquivos analisados` e `[PASS]`!).
- **Confronto com upstream:** `git diff` / `git ls-files --others --exclude-standard`.
- **Sugestão:** No modo `range`, falhar explicitamente se `git rev-parse` / `git diff` retornar erro; no modo `working`, combinar `git diff HEAD` (staged + unstaged) e `git ls-files --others --exclude-standard`.
  - **Antes (`scripts/offline-review.sh:L141-146`):**
    ```sh
    range)
    	git -C "$REPO_DIR" diff --name-only --diff-filter=ACMR "$RANGE_SPEC" 2>/dev/null || true
    	;;
    working)
    	git -C "$REPO_DIR" diff --name-only --diff-filter=ACMR 2>/dev/null || true
    	;;
    ```
  - **Depois:**
    ```sh
    range)
    	git -C "$REPO_DIR" diff --name-only --diff-filter=ACMR "$RANGE_SPEC"
    	;;
    working)
    	{
    		git -C "$REPO_DIR" diff HEAD --name-only --diff-filter=ACMR 2>/dev/null || true
    		git -C "$REPO_DIR" ls-files --others --exclude-standard 2>/dev/null || true
    	} | sort -u
    	;;
    ```
  - **Impacto:** Elimina falsos positivos `[PASS]` com `--range` inválido e cobre staged/untracked em `--working`.

### 8.8. `get_added_lines_for_file()` (`scripts/offline-review.sh:L150-L163`) — Nota: A
- **O que faz e papel arquitetural:** Extrai exclusivamente as linhas adicionadas (`+`, excluindo cabeçalho `+++`) do diff Git de um arquivo específico para varredura de segredos e regressões.
- **Contrato / forma correta de chamar:** `added="$(get_added_lines_for_file "$rel")"`. Lê `MODE`, `REPO_DIR`, `RANGE_SPEC`.
- **Chamadores reais e ordem:** `scripts/offline-review.sh:L205`.
- **Auditoria de engenharia:** Correto e bem protegido contra `set -eu` com `|| true` quando um arquivo não tem linhas adicionadas (ex.: deleção pura ou rename sem alteração). Em conjunto com `get_changed_files`, caso `working` passe a incluir arquivos untracked, deve ler o arquivo inteiro quando ele não estiver no índice Git.
- **Confronto com upstream:** `git diff -U0`, `grep -E '^\+[^+]'`.
- **Sugestão:** Em `working`, se `git ls-files --error-unmatch` falhar (arquivo untracked), ler o arquivo com `sed 's/^/+/'`.
  - **Antes (`scripts/offline-review.sh:L160`):** `git -C "$REPO_DIR" diff -U0 -- "$_f" 2>/dev/null | grep -E '^\+[^+]' || true`
  - **Depois:** usar `git -C "$REPO_DIR" diff HEAD -U0 -- "$_f"` com fallback `sed 's/^/+/' "$REPO_DIR/$_f"` se untracked.
  - **Impacto:** Varre segredos e padrões proibidos também em arquivos novos não commitados.

### 8.9. `run_step()` e Pipeline Principal (`scripts/offline-review.sh:L165-L397`, `run_step` em `L351-L359`) — Nota: C
- **O que faz e papel arquitetural:** `run_step()` executa cada auditoria determinística do modo `--full` registrando `pass`/`fail`; o pipeline principal aplica 10 blocos de revisão (arquivos proibidos, segredos, POSIX/ShellCheck/guardrails, JS/prompt-alert, duplicação em `footer.*`, aviso Spec-Driven `>= 300` linhas, sincronia `src/` <-> `overview.js`, orçamento gzip `< 60 KiB` do tema, `--full` e `--with-tests`).
- **Contrato / forma correta de chamar:** `run_step "<label>" <cmd> [args...]`. Definida apenas dentro de `if [ "$RUN_FULL" -eq 1 ]`.
- **Chamadores reais e ordem:** `.githooks/pre-commit:L7` (`--staged`), `.githooks/pre-push:L8, L10` (`--range ... --full` / `--working --full`), `tests/test_offline_review.py` e execução manual.
- **Auditoria de engenharia:**
  1. **BUG REAL de severidade no ShellCheck (`L236-240`, `L7-P1-08`):** Executa `shellcheck -s sh -S error "$abs"`. Comprovado empiricamente com ShellCheck 0.11.0: bashismos proibidos pela governança (`[[ ]]` -> `SC3010`, `$RANDOM` -> `SC3028`, arrays `arr=(1 2)` -> `SC3030`, `${var//}` -> `SC3060`) têm severidade **`warning`**, NÃO `error`! Portanto, `shellcheck -s sh -S error` **deixa passar todos os bashismos** (apenas `RANDOM` é barrado separadamente pelo `grep` da `L242`; `[[ ]]`, arrays e `${var//}` passam livremente no pre-commit!).
  2. **Escopo cego em `--full` (`L312-336, L346-373`, `L7-P1-08`):** Quando `sh scripts/offline-review.sh --full` roda sem diff pendente (`FILE_COUNT=0`), o bloco de orçamento gzip `< 60 KiB` do tema (`L312`) é pulado porque está dentro de `if [ "$FILE_COUNT" -gt 0 ]` e condicionado a `TOUCHED_THEME -eq 1`. Além disso, `L368-370` só executa `shellcheck -s sh` em 4 scripts de tooling (`ralph-loop.sh`, `offline-review.sh`, `.githooks/pre-commit`, `.githooks/pre-push`), nunca nos 85 scripts de `root/`.
  3. **Ocultação de diagnósticos em `run_step()` (`L354-358`):** `if "$@" >/dev/null 2>&1` descarta completamente a mensagem de erro quando um passo falha (dificultando diagnóstico no pre-push).
  4. **Orçamento do tema inconsistente com e sem `dist/minified` (`L319-329`):** Com `dist/minified`, exige `< 61440` B (`60 KiB`); sem `dist/minified`, afrouxa para `< 65536` B (`64 KiB`) no bruto.
  5. **`--with-tests` cobre só 3 de 35+ suítes (`L381`):** Executa apenas `test_audit_wave1_wave2.py`, `test_audit_wave3.py` e `test_offline_review.py` (documentado em `L41`, aceitável como teste rápido, mas não substitui `run_local_tests.sh`).
  - Pontos corretos validados: `grep -Eq '[$]RANDOM\b'` (`L242`) e `\bcurl\b` (`L251`) funcionam no BSD `grep` do macOS (verificado empiricamente); `src/*.js` (`L199`) casa subdiretórios em POSIX `case`; `trap 'rm -f "$TMP_LIST"' EXIT INT TERM HUP` (`L170`) limpa o temporário com segurança; o próprio `offline-review.sh` passa `shellcheck -s sh` com 0 avisos!
- **Confronto com upstream:** ShellCheck wiki (`https://www.shellcheck.net/wiki/SC3010` — `SC3010` e demais `SC3xxx` de portabilidade POSIX são severidade `warning`).
- **Sugestão:** No `L237`, ativar checagem explícita dos códigos POSIX `SC3xxx` (ou `-S warning -e SC3043` já que BusyBox ash suporta `local`), mover o check de orçamento do tema para rodar também em `--full`, e exibir as últimas linhas de erro em `run_step()` quando falhar.
  - **Antes (`scripts/offline-review.sh:L236-240, L354-358`):**
    ```sh
    if ! shellcheck -s sh -S error "$abs" >/dev/null 2>&1; then
    	fail "ShellCheck (-s sh -S error) falhou em $rel"
    fi
    ...
    if "$@" >/dev/null 2>&1; then
    ```
  - **Depois:**
    ```sh
    # Bloqueia erros e bashismos POSIX reais (mantendo SC3043 'local' permitido no BusyBox ash)
    if ! shellcheck -s sh -S error "$abs" >/dev/null 2>&1 || \
       ! shellcheck -s sh -i SC3010,SC3028,SC3030,SC3040,SC3054,SC3060 "$abs" >/dev/null 2>&1; then
    	fail "ShellCheck POSIX (-s sh / bashisms) falhou em $rel"
    fi
    ```
  - **Impacto:** Fecha a brecha real que permitia `[[ ]]`, arrays e `${var//}` entrarem em commits via hook `pre-commit`.

---

## 9. Auditoria de `tests/run_local_tests.sh`

**Funções encontradas: 1 | Funções auditadas: 1/1** (mais os 5 estágios do script `L1-L52, L66-L140`).
Comando de enumeração: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' tests/run_local_tests.sh`.
```text
53:check_node_syntax() {
```

### 9.1. `check_node_syntax()` (`tests/run_local_tests.sh:L53-L64`) — Nota: B
- **O que faz e papel arquitetural:** Executa `node --check` sobre um arquivo JS, convertendo caminho `/mnt/<drive>/...` para `<DRIVE>:/...` via inline Python quando invocado em WSL com `node.exe`.
- **Contrato / forma correta de chamar:** `check_node_syntax "<caminho_arquivo>"`. Usa globais `$NODE_CMD` e `$PYTHON_CMD`.
- **Chamadores reais e ordem:** `tests/run_local_tests.sh:L70, L72, L73, L74, L75, L133, L134`.
- **Auditoria de engenharia:** Na `L58`, interpola `'$NODE_CMD'` diretamente dentro de código Python passado a `python -c`, em vez de passá-lo como `sys.argv[1]` (frágil a aspas simples em `NODE_CMD`). Também retorna `0` silenciosamente se `[ ! -f "$f" ]` (`L55`) — se um arquivo obrigatório como `overview.js` ou `ark-theme.js` sumir, `check_node_syntax` aprova silenciosamente!
- **Confronto com upstream:** `shellcheck -s bash` + boas práticas de passagem segura via `argv`.
- **Sugestão:** Passar `$NODE_CMD` via `argv` e falhar se um arquivo esperado explicitamente não existir.
  - **Antes (`tests/run_local_tests.sh:L55-59`):**
    ```bash
    [ -f "$f" ] || return 0
    case "$f" in
    	/mnt/[a-zA-Z]/*)
    		"$PYTHON_CMD" -c "import subprocess, sys; p = sys.argv[1]; p = p[5].upper() + ':/' + p[7:]; res = subprocess.run(['$NODE_CMD', '--check', p], capture_output=True, text=True); sys.stdout.write(res.stdout); sys.stderr.write(res.stderr); sys.exit(res.returncode)" "$f"
    		;;
    ```
  - **Depois:**
    ```bash
    [ -f "$f" ] || { printf 'ERRO: arquivo JS ausente: %s\n' "$f" >&2; return 1; }
    case "$f" in
    	/mnt/[a-zA-Z]/*)
    		"$PYTHON_CMD" -c "import subprocess, sys; p = sys.argv[2]; p = p[5].upper() + ':/' + p[7:]; res = subprocess.run([sys.argv[1], '--check', p], capture_output=True, text=True); sys.stdout.write(res.stdout); sys.stderr.write(res.stderr); sys.exit(res.returncode)" "$NODE_CMD" "$f"
    		;;
    ```
  - **Impacto:** Elimina falso positivo por arquivo JS ausente e remove interpolação direta em código Python.

### 9.2. Pipeline dos 5 Estágios (`tests/run_local_tests.sh:L1-L52, L66-L140`) — Nota: C
- **O que faz e papel arquitetural:** Orquestrador principal da bateria local sem roteador em 5 fases: (1) auditoria shell/colisões; (2) sintaxe JS + bundle + UI JS tests; (3) matriz de 33 testes Python; (4) contratos, docs, interferência, preservação de estado, i18n, `CODE_MAP`; (5) minificação e checagem de sintaxe pós-minificação.
- **Contrato / forma correta de chamar:** `bash tests/run_local_tests.sh` (sem prefixar `.antigravity-tools-env/bin` no `PATH`, conforme guardrail `AL-ARK-019`). Respeita `PYTHON_CMD`, `ARK_PYTHON_CMD` e `ANTIGRAVITY_PYTHON_TIMEOUT` (default `180`).
- **Chamadores reais e ordem:** `scripts/ralph-loop.sh:L148`, `docs/I18N_TRANSLATION_GUIDE.md:L129`, execuções manuais de validação.
- **Auditoria de engenharia:**
  1. **Suítes funcionais omitidas da execução (`L84-116`, `L7-P1-09`):** A lista manual de 33 testes em `L84-116` **esqueceu dois arquivos `tests/test_*.py` existentes e funcionais**:
     - `tests/test_port_topology_remap.py` (831 linhas, **11 testes comportamentais** de remapeamento físico WAN/LAN DSA/swconfig, anti-lockout e VLAN 100 — todos passam em 5,5s!);
     - `tests/test_md_review_report.py` (56 linhas, **3 testes** — todos passam em 0,001s!).
     Com lista manual, novos testes adicionados em `tests/` correm risco recorrente de nunca rodar.
  2. **Arquivos JS omitidos do `node --check` (`L68-75, L133-134`, `L7-P1-09`):**
     - `for js_file in "$REPO_DIR"/src/core/*.js` (`L68`) não recursa em `src/core/i18n/loader.js`!
     - Não verifica `root/www/luci-static/resources/protocol/{rmnet,tayga,vxlan,vxlan6}.js` nem `root/www/luci-static/resources/view/equipe-dashboard/i18n.{en,es,pt-br}.js`.
     - No passo `[5/5]` (`L133-134`), checa apenas os minificados `overview.js` e `telemetry.js`, omitindo os minificados `ark-theme.js` e `ark-guides.js`.
  3. **Caminho pessoal hardcoded (`L32`, `L7-P2-01`):** `elif [ -x "/Users/user/.antigravity-tools-env/bin/python3" ]` deve usar `$HOME`.
  4. **Avisos `shellcheck -s bash` (`L11, L16-140`, `L7-P2-04`):** Variável `RED` declarada na `L11` e nunca usada (`SC2034`); 15 chamadas `printf "${YELLOW}...${NC}\n"` com variáveis no formato (`SC2059`).
  5. **Efeito colateral controlado (`L8, L132`):** `L8` apaga arquivos `._*` (não versionados); `L132` regera `dist/minified/` (ignorado em `.gitignore:L21`). Nenhum arquivo versionado é alterado.
- **Confronto com upstream:** `shellcheck -s bash` (`SC2034`, `SC2059`) e descoberta automática de testes Python (`unittest discover`).
- **Sugestão:** Incluir `test_port_topology_remap.py` e `test_md_review_report.py` (ou validar ao final que todo `tests/test_*.py` exceto `test_harness.py` foi listado/executado), estender `node --check` para `src/core/i18n/loader.js`, `protocol/*.js`, `i18n.*.js` e `dist/minified/.../ark-{theme,guides}.js`, e trocar `/Users/user` por `$HOME`.
  - **Antes (`tests/run_local_tests.sh:L68-75, L115-116`):**
    ```bash
    for js_file in "$REPO_DIR"/src/core/*.js "$REPO_DIR"/src/modules/*.js; do
    	[ -f "$js_file" ] || continue
    	check_node_syntax "$js_file"
    done
    ...
    "$PYTHON_CMD" "$SCRIPT_DIR/test_netwatch.py"
    "$PYTHON_CMD" "$SCRIPT_DIR/test_realtime_telemetry.py"
    ```
  - **Depois:**
    ```bash
    for js_file in "$REPO_DIR"/src/core/*.js "$REPO_DIR"/src/core/i18n/*.js "$REPO_DIR"/src/modules/*.js \
                   "$REPO_DIR"/root/www/luci-static/resources/protocol/*.js \
                   "$REPO_DIR"/root/www/luci-static/resources/view/equipe-dashboard/i18n.*.js; do
    	[ -f "$js_file" ] || continue
    	check_node_syntax "$js_file"
    done
    ...
    "$PYTHON_CMD" "$SCRIPT_DIR/test_netwatch.py"
    "$PYTHON_CMD" "$SCRIPT_DIR/test_realtime_telemetry.py"
    "$PYTHON_CMD" "$SCRIPT_DIR/test_port_topology_remap.py"
    "$PYTHON_CMD" "$SCRIPT_DIR/test_md_review_report.py"
    ```
  - **Impacto:** Passa a executar 14 testes comportamentais/documentais que estavam silenciosamente órfãos e elimina pontos cegos de sintaxe JS.

---

## 10. Achados da Parte 1

| ID | Sev | `arquivo:linhas` | Resumo | Referência primária |
| --- | --- | --- | --- | --- |
| `L7-P0-01` | **P0** | `Makefile:L179-200` (esp. `L182`) | `ArkCommonPrerm` checa `$1 = upgrade`, mas `default_prerm $0 $@` no build OpenWrt passa `$1 = $0` e `$2 = upgrade`; todo `opkg upgrade` para/desabilita 11 daemons e destrói tema e regras firewall resync. | `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L506-511`, `package/base-files/files/lib/functions.sh:L219-233` |
| `L7-P0-02` | **P0** | `Makefile:L77-80, L130, L156` | `root/lib/netifd/proto/amneziawg.sh` está `100644` no Git e foi omitido de `ArkEnsureExecPerms` e `postinst`; `netifd` executa `./amneziawg.sh '' dump` via `popen` exigindo `+x`, quebrando AmneziaWG em builds SDK. | `openwrt/netifd` (`master`) `handler.c:L155-160, L233-246` |
| `L7-P0-03` | **P0** | `Makefile:L47, L98`; `scripts/build-apk-mac.py:L228, L331`; `scripts/build-ipk-mac.py:L242, L416` | Perfil `luci-app-ark-router-full` declara `PKGARCH:=all` / `arch:noarch` / `Architecture: all`, mas embute o binário ELF `aarch64` `root/usr/bin/starlink-dish` (1,44 MB), causando `Exec format error` em qualquer alvo não-aarch64. | `openwrt.org/docs/guide-developer/packages`; `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L598` |
| `L7-P0-04` | **P0** | `Makefile:L7, L29, L48, L83, L93`; `scripts/build-apk-mac.py:L224-243`; `scripts/build-ipk-mac.py:L129-130, L244` | Empacota `/usr/lib/lua/luci/view/cbi/header.htm` (colide com `luci-compat` em 24.10/25.12) e `mwan3.lua`/`status_diagnostics.htm` (colidem com `luci-app-mwan3` em 19.07) sem `replaces:` no APK, além de embarcar código GPLv2 sob declaração `MIT`. | `openwrt/luci` (`openwrt-25.12`) `modules/luci-compat/luasrc/view/cbi/header.htm`; `apk-tools` (`v3.0.8`) `doc/apk-package.5.scd:L217-221` |
| `L7-P0-05` | **P0** | `scripts/build-ipk-mac.py:L14-107` | `POSTINST_SCRIPT` omite `[ -n "${IPKG_INSTROOT}" ] && exit 0` (e `PRERM_SCRIPT`/`POSTRM_SCRIPT` omitem ambos os guardas), executando `chmod`, `uci`, `init.d` e `opkg` no host durante builds offline/ImageBuilder. | `openwrt.org/docs/guide-developer/packages`; `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L500-511` |
| `L7-P0-06` | **P0** | `scripts/build-apk-mac.py:L135-151`; `scripts/build-ipk-mac.py:L63-77` | `post-install`/`post-upgrade` e `POSTINST_SCRIPT` lançam subshell background `( sleep 6; apk add / opkg install ... ) &` sem fechar `stdin`, gerando corrida pelo lock do gerenciador de pacotes e instalações de kmod sem guarda QSDK ABI no APK (e `ucode-mod-socket` fora do guarda no IPK). | `apk-tools` (`v3.0.8`) `src/database.c:L3182-3265` |
| `L7-P1-01` | **P1** | `scripts/build-apk-mac.py:L249-275` | Patch binário ad-hoc no bloco ADB 0 para `root:root` falha silenciosamente se usuário/grupo tiver < 4 chars, se `adb_w_data()` deduplicar/separar blobs ou se compressão != `ADBd`; pode corromper nomes coincidentes no pool único de blobs; APK sai não assinado. | `apk-tools` (`v3.0.8`) `src/adb.c:L671-704`, `src/app_mkpkg.c:L339-388`; `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L593` |
| `L7-P1-02` | **P1** | `scripts/build-apk-mac.py:L17-277` | Omite `/lib/apk/packages/<pkg>.{list,conffiles,conffiles_static}` e `/lib/upgrade/keep.d/<pkg>`, quebrando filtragem em `sysupgrade -c/-o` (faz backup dos 126 arquivos do pacote) e rastreio de hash em `sysupgrade -u`. | `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L479-489, L566-584`, `package/base-files/files/sbin/sysupgrade:L139-236` |
| `L7-P1-03` | **P1** | `Makefile:L127-200`; `scripts/build-apk-mac.py:L67-187`; `scripts/build-ipk-mac.py:L14-107` | Desalinhamento de ciclo de vida: `build-apk`/`ipk-mac.py` não rodam `default_postinst`, omitem 4/9 `uci-defaults` e `sysctl restart`, não removem os 5 executados; `Makefile postinst` omite `*.uc` e `ip-up.d/*` (`AL-ARK-025`); todos omitem `ark-clock-preserver` e `ark-speedify` no `prerm`; tratamento `.apk-new` omite `30-wireguard-wan`, `starlink-telemetry`, `ip-up.d`, `odhcp6c.user.d`, `sysctl.d`, `nginx/conf.d`. | `openwrt/openwrt` (`openwrt-25.12`) `package/base-files/files/lib/functions.sh:L354-410`; `ppp-up:L16-19` |
| `L7-P1-04` | **P1** | `Makefile:L29, L48`; `scripts/build-apk-mac.py:L14-15`; `scripts/build-ipk-mac.py:L402-403` | Três listas de `DEPENDS` divergentes: `Makefile` exige `luci-app-package-manager`/`owut`/`miniupnpd-nftables` (inexistentes em 19.07–23.05); `build-apk-mac.py` omite `curl`; `build-ipk-mac.py` usa stub mínimo idêntico em Lite e Full (sem `nlbwmon`, `mwan3`, `upnp`, `curl`, `zerotier`, `jool`). | `openwrt/luci` (`openwrt-23.05` vs `24.10`), `openwrt/packages` (`openwrt-19.07`..`25.12`) |
| `L7-P1-05` | **P1** | `Makefile:L23-50`; `scripts/build-apk-mac.py:L233`; `scripts/build-ipk-mac.py:L238-246` | Falta de exclusão mútua entre Lite e Full: sem `CONFLICTS` em `Makefile`/`build-ipk-mac.py`, e `provides:luci-app-ark-router-any` sem versão em `build-apk-mac.py` não cria conflito no `apk`. | `apk-tools` (`v3.0.8`) `doc/apk-package.5.scd:L188-215` |
| `L7-P1-06` | **P1** | `Makefile:L105, L117`; `scripts/build-apk-mac.py:L67-76`; `scripts/build-ipk-mac.py:L248-326` | Empacotadores macOS omitem `preinst` de guarda de espaço livre em `/overlay`; `build-apk-mac.py` usa `/tmp/ark-cfg-preserve` previsível; `Makefile` usa `df -k` sem `-P`, podendo quebrar linha e deixar `$avail` vazio. | `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L316-322` |
| `L7-P1-07` | **P1** | `scripts/build_frontend_bundle.py:L100-101, L150, L158-176, L199-214` | Parser `.po` corrompe `\\"` (comprovado em `po/en/ark.po:L2937` -> `i18n.en.js`), ignora multi-linha, descarta retorno de `validate_syntax()`, `--check` ignora dessincronia de `i18n.*.js`, e `validate_syntax()` retorna `True` se `node` faltar. | GNU gettext PO specification (`gnu.org/software/gettext/manual/html_node/PO-Files.html`) |
| `L7-P1-08` | **P1** | `scripts/offline-review.sh:L118, L145, L237, L312-336, L368-370` | `shellcheck -s sh -S error` deixa passar todos os bashismos (`SC3010`/`SC3028`/`SC3030` são `warning`); `is_shell_target()` trata `*.sh` bash como POSIX `sh`; `--full` com diff vazio pula orçamento de tema e `shellcheck` de `root/`; `--working` ignora staged/untracked. | ShellCheck wiki (`shellcheck.net/wiki/SC3010`) |
| `L7-P1-09` | **P1** | `tests/run_local_tests.sh:L68-75, L84-116, L133-134` | Omite 2 suítes funcionais (`test_port_topology_remap.py` com 11 testes e `test_md_review_report.py` com 3 testes) e 8 arquivos JS do `node --check` (`src/core/i18n/loader.js`, `protocol/*.js`, `i18n.*.js`, além de `ark-theme.js`/`ark-guides.js` minificados). | Verificado localmente via execução direta dos arquivos omitidos |
| `L7-P2-01` | **P2** | `scripts/build-apk-mac.py:L57-61, L221`; `scripts/offline-review.sh:L102-104`; `tests/run_local_tests.sh:L32` | Caminhos pessoais hardcoded `/Users/user/.antigravity-tools-env/...` e chamada duplicada não-guardada `xattr -cr` em `build-apk-mac.py:L221` (`FileNotFoundError` em Linux). | POSIX `$HOME` / portabilidade cross-platform |
| `L7-P2-02` | **P2** | `scripts/build-apk-mac.py:L3-7, L45-51, L193-197, L303-335` | Alias `*-2.2.31-r1.apk` tem versão interna ADB `2.2.31` (sem `-r1`) quando `ARK_PKG_RELEASE` não é definida; limpeza `._*` duplicada e imports `tarfile`/`time`/`io` mortos. | `apk-tools` (`v3.0.8`) `doc/apk-package.5.scd:L47-53` |
| `L7-P2-03` | **P2** | `scripts/build-ipk-mac.py:L122, L172, L208-246` | Falta `Installed-Size` em `./control`, sem suporte a symlinks em `tar.addfile`, timestamps não reprodutíveis (`time.time()` sem `SOURCE_DATE_EPOCH` / `gzip mtime=0`). | `openwrt/openwrt` (`openwrt-24.10`) `scripts/ipkg-build:L17-24, L182-195` |
| `L7-P2-04` | **P2** | `Makefile:L78, L130, L156`; `scripts/build-apk-mac.py:L94, L208`; `scripts/build-ipk-mac.py:L21, L225`; `scripts/build_frontend_bundle.py:L58, L182, L187`; `tests/run_local_tests.sh:L11, L16-140` | Referência morta `/usr/lib/ark/ark-control` nos 3 empacotadores; flag proibida `--v2` e leitura de `VERSION` secundário (`fallback 2.2.1`) em `build_frontend_bundle.py`; avisos `SC2034`/`SC2059` em `run_local_tests.sh`. | `.agents/rules/10-spec-driven-governance.md`; `shellcheck -s bash` |
| `L7-P2-05` | **P2** | `scripts/qos_package_deps.py:L15, L21, L32-35` | `read_text()` sem `encoding="utf-8"`, regex `:=` sem tolerância a espaços e `augment_qos_dependencies()` sem parâmetro `with_ctinfo`. | Python stdlib `pathlib.Path.read_text` |

**Totais da Parte 1:** **6 P0**, **9 P1**, **5 P2** (20 achados verificados).

---

## 11. Referências Consultadas (Verificadas)

1. OpenWrt Developer Guide — Creating packages (`PKGARCH`, `conffiles`, `postinst`, `prerm`, `IPKG_INSTROOT`): `https://openwrt.org/docs/guide-developer/packages`
2. OpenWrt User Guide — OPKG to APK Cheat Sheet (transição OpenWrt 25.12): `https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`
3. OpenWrt User Guide — APK Package Manager: `https://openwrt.org/docs/guide-user/additional-software/apk`
4. OpenWrt `luci.mk` (`openwrt-24.10` e `openwrt-25.12`):
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/luci.mk`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/luci.mk`
5. OpenWrt `include/package.mk`, `include/package-pack.mk` e `include/package-ipkg.mk`:
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/include/package-ipkg.mk`
6. OpenWrt `scripts/ipkg-build` (`openwrt-24.10`, formato `.ipk` `tar.gz`, `Installed-Size`, `conffiles`, `SOURCE_DATE_EPOCH`):
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/scripts/ipkg-build`
7. OpenWrt `base-files` (`lib/functions.sh`, `sbin/sysupgrade`, `sbin/hotplug-call`, `package/base-files/Makefile`, `keep.d/base-files-essential`):
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/sysupgrade`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/upgrade/keep.d/base-files-essential`
8. OpenWrt `netifd`, `ppp` e `odhcp6c` (modos de execução em `/lib/netifd/proto/*.sh`, `/etc/ppp/ip-up.d/*`, `/etc/odhcp6c.user.d/*`):
   - `https://raw.githubusercontent.com/openwrt/netifd/master/handler.c`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`
9. OpenWrt `luci` & `packages` (existência e colisões de `luci-compat`, `luci-base`, `luci-app-mwan3`, `luci-app-package-manager`, `owut`, `miniupnpd`):
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-compat/luasrc/view/cbi/header.htm`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-compat/luasrc/view/cbi/header.htm`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-19.07/applications/luci-app-mwan3/luasrc/controller/mwan3.lua`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-mwan3/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/applications/luci-app-mwan3/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-package-manager/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/utils/owut/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-19.07/net/miniupnpd/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-22.03/net/miniupnpd/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/apk/Makefile`
10. `apk-tools` v3.0.8 upstream (`gitlab.alpinelinux.org/alpine/apk-tools`, tag `v3.0.8`):
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/app_mkpkg.c`
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/adb.c`
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/adb.h`
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/database.c`
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/version.c`
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-mkpkg.8.scd`
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-package.5.scd`
11. GNU gettext PO Files specification: `https://www.gnu.org/software/gettext/manual/html_node/PO-Files.html`
12. ShellCheck Wiki (`SC3010` — POSIX `[[ ]]` warning): `https://www.shellcheck.net/wiki/SC3010`
