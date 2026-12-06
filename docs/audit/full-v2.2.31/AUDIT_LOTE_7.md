# Auditoria Técnica Completa — LOTE 7: Build, Empacotamento `.apk`/`.ipk`, Contratos `ARK-*` e Cobertura da Suíte `tests/`

- **Projeto:** ARK Router (`luci-app-ark-router`)
- **Versão auditada:** `2.2.31` (confirmada sem divergência entre `VERSION`, `root/usr/share/ark-router/VERSION`, `Makefile:L4` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"`, `src/core/header.js:L30` `ARK_BUILD_VERSION = '2.2.31'` e cabeçalho `tests/feature_contracts.yaml:L2` `version: 2.2.31` — com 64/76 contratos individuais congelados em `1.5.2`)
- **Repositório canônico:** `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router` (`HEAD` = `9ed78c34`, tag `v2.2.31`)
- **Autor / Integrador:** `lote7` (com helpers encerrados `l7-contracts` e `l7-tests`)
- **Verificador designado:** `verifier-c`
- **Integridade do working tree:** Somente leitura sobre o código versionado (`git status --short` idêntico antes e depois de todas as execuções de testes e linters; nenhum arquivo versionado alterado).

---

## 1. Estrutura do Relatório e Cobertura Total do Lote 7

O relatório do Lote 7 está organizado em **3 partes detalhadas** + este **índice consolidado**:

1. **[`AUDIT_LOTE_7_parte1.md`](AUDIT_LOTE_7_parte1.md)** — `Makefile` (19 blocos/alvos/regras + auditoria de permissões de todos os **126/126** arquivos versionados em `root/`), `scripts/build-apk-mac.py`, `scripts/build-ipk-mac.py`, `scripts/qos_package_deps.py`, `scripts/build_frontend_bundle.py`, `scripts/offline-review.sh`, `tests/run_local_tests.sh` e execução real dos testes/linters locais.
2. **[`AUDIT_LOTE_7_parte2.md`](AUDIT_LOTE_7_parte2.md)** — `scripts/generate_feature_contracts.py`, `tests/verify_feature_contracts.py` e cruzamento completo dos **76/76** contratos de `tests/feature_contracts.yaml` contra **301** ações reais (`root/usr/sbin/equipe-dashboard-control` + 13 módulos) e **143** arquivos de código (`root/` + `src/`).
3. **[`AUDIT_LOTE_7_parte3.md`](AUDIT_LOTE_7_parte3.md)** — Fichas individuais dos **57/57** arquivos restantes sob `tests/` e `tests/lab/` (38 no `run_local_tests.sh`, 5 infra/mock/fixtures, 12 scripts de VM/lab, 2 suítes órfãs) e Matriz de Cobertura completa de **105/105** arquivos de produção (`root/` + `src/`).

### Tabela Consolidada de Contagem (`Encontradas | Auditadas`)

| Parte | Arquivo / Escopo | Linhas | Encontradas | Auditadas | Comando de contagem usado |
| --- | --- | ---: | --- | --- | --- |
| Parte 1 | `Makefile` | 217 | 19 blocos/alvos + 126 arquivos `root/` | 19/19 + 126/126 | `rg -n '^(define \|Package/\|include \|\$\(eval\|ARK_QOS_\|PKG_)' Makefile` e `git ls-files -s root \| wc -l` |
| Parte 1 | `scripts/build-apk-mac.py` | 347 | 3 funções (`build_apk_variant`, `main`, `_safe_copy`) | 3/3 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build-apk-mac.py` |
| Parte 1 | `scripts/build-ipk-mac.py` | 431 | 2 funções (`build_ipk_variant`, `main`) | 2/2 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build-ipk-mac.py` |
| Parte 1 | `scripts/qos_package_deps.py` | 49 | 2 funções (`qos_dependencies`, `augment_qos_dependencies`) | 2/2 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/qos_package_deps.py` |
| Parte 1 | `scripts/build_frontend_bundle.py` | 237 | 5 funções (`find_node`, `assemble_bundle`, `validate_syntax`, `build_i18n_assets`, `main`) | 5/5 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/build_frontend_bundle.py` |
| Parte 1 | `scripts/offline-review.sh` | 397 | 9 funções (`usage`, `pass`, `warn`, `fail`, `pick_python`, `is_shell_target`, `get_changed_files`, `get_added_lines_for_file`, `run_step`) | 9/9 | `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' scripts/offline-review.sh` |
| Parte 1 | `tests/run_local_tests.sh` | 140 | 1 função (`check_node_syntax`) + 5 estágios | 1/1 | `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' tests/run_local_tests.sh` |
| Parte 2 | `scripts/generate_feature_contracts.py` | 1.800 | 1 função (`main`) + 15 blocos `FEATURES` (69 itens) | 1/1 + 15/15 | `rg -n '^\s*(async\s+)?def\s+\w+' scripts/generate_feature_contracts.py` |
| Parte 2 | `tests/verify_feature_contracts.py` | 336 | 7 funções (`load_acl_packages`, `parse_contracts_yaml_fallback`, `parse_scalar`, `load_contracts_data`, `validate_contract_objects`, `run_negative_self_tests`, `verify_contracts`) | 7/7 | `rg -n '^\s*(async\s+)?def\s+\w+' tests/verify_feature_contracts.py` |
| Parte 2 | `tests/feature_contracts.yaml` | 3.733 | 76 contratos `ARK-*` | 76/76 | `grep -c '^- id:' tests/feature_contracts.yaml` |
| Parte 3 | Suíte `tests/` + `tests/lab/` (exceto os 3 acima) | 18.013 | 57 arquivos (447 casos determinísticos reais; 532 hits brutos de `rg -c 'def test_\|it\(\|test\('`) + 105 arquivos na Matriz de Cobertura | 57/57 + 105/105 | `find tests -type f ! -path '*/__pycache__/*' ! -path 'tests/feature_contracts.yaml' ! -path 'tests/verify_feature_contracts.py' ! -path 'tests/run_local_tests.sh' \| sort \| wc -l` |
| **TOTAL** | **Todo o escopo do Lote 7** | **25.700** | **30 funções Python/Shell + 19 blocos `Makefile` + 76 contratos + 57 arquivos de teste + 126/105 matrizes** | **100% (0 omissões)** | — |

---

## 2. Comandos Executados e Saídas Reais (Verificáveis)

1. **`bash tests/run_local_tests.sh`** (sem prefixar `.antigravity-tools-env/bin` no `PATH`, guardrail `AL-ARK-019`):
   - **Exit code:** `0` (`PARABÉNS: 100% DOS TESTES LOCAIS PASSARAM COM SUCESSO!`).
   - Executou 5/5 estágios: `audit_shell_scripts.py` (9/9 OK), `node --check` + `build_frontend_bundle.py --check` + 3 testes UI/JS, 33 suítes Python, `verify_feature_contracts.py` (76 contratos, 7/7 negativos) + `test_audit_documentation.py` + `lab/test_interference_matrix.py` + `audit_state_preservation.py --strict` + `audit_i18n.py --strict` + `audit_docs.py --strict` + `generate_code_map.py --check`, e minificação `build_minified_assets.py`.
   - **Lacunas comprovadas no próprio runner:** omitiu `tests/test_port_topology_remap.py` (11 testes comportamentais, executados manualmente: `Ran 11 tests in 5.503s — OK`), `tests/test_md_review_report.py` (`Ran 3 tests in 0.001s — OK`) e 8 arquivos JS no `node --check` (`src/core/i18n/loader.js`, `root/www/luci-static/resources/protocol/{rmnet,tayga,vxlan,vxlan6}.js`, `i18n.{en,es,pt-br}.js` — todos `OK` quando testados manualmente).
2. **`sh scripts/offline-review.sh --full`**:
   - **Exit code:** `0` (`Resumo Offline Review: PASS=9 | WARN=0 | FAIL=0`).
   - **Prova empírica de brecha no gate (`L7-P1-08`):** `printf '#!/bin/sh\n[[ -n "$a" ]]\necho $RANDOM\narr=(1 2)\n' | shellcheck -s sh -S error -` retornou **exit code `0` e 0 saídas** (ShellCheck `0.11.0` classifica `SC3010`/`SC3028`/`SC3030` como `warning`, não `error`).
3. **`shellcheck -s sh`**:
   - `shellcheck -s sh scripts/offline-review.sh .githooks/pre-commit .githooks/pre-push` -> exit `0`.
   - `shellcheck -s sh -S error` nos 85 scripts shell de `root/` -> `TOTAL=85 ERR=0` (54/85 com warnings `SC3043`/`SC2155` sob `-S warning`).
   - `shellcheck -s bash tests/run_local_tests.sh` -> exit `1` (`SC2034` variável `RED` não usada, 15 `SC2059`).
4. **`python3 tests/verify_feature_contracts.py`**:
   - **Exit code:** `0` (tanto com PyYAML quanto forçando o fallback zero-dep `vfc.yaml = None`).
   - **Comparação direta `yaml.safe_load` vs `parse_contracts_yaml_fallback`:** `diffs: 5` (`ARK-WAN-008`, `ARK-LAN-001`, `ARK-WIFI-006`, `ARK-SYS-001`, `ARK-SYS-004` corrompidos pelo fallback — `L7-P0-22`).
5. **`python3 scripts/generate_feature_contracts.py`** (sem `--force`, somente leitura):
   - **Exit code:** `1` (`NameError: name 'sys' is not defined` na `L1772` — `L7-P0-21`). Diff simulado em scratch contra `tests/feature_contracts.yaml`: `+88/-604` linhas (69 vs 76 contratos; 7 exclusivos no YAML, 16 divergentes).

---

## 3. Resumo Executivo por Eixo

- **Empacotamento OpenWrt (`Makefile` / `.apk` / `.ipk`):** Há defeitos críticos de produção comprovados contra upstream (`openwrt-24.10`/`25.12` e `apk-tools v3.0.8`): (1) `ArkCommonPrerm` no `Makefile:L182` quebra todo `opkg upgrade` porque `default_prerm $0 $@` desloca `"upgrade"` para `$2` (`L7-P0-01`); (2) `lib/netifd/proto/amneziawg.sh` (`100644` no Git) fica não executável em builds SDK e `netifd` exige `+x` (`L7-P0-02`); (3) `luci-app-ark-router-full` anuncia `PKGARCH:=all`/`arch:noarch` carregando um binário ELF `aarch64` de 1,44 MB (`L7-P0-03`); (4) colisão de arquivos com `luci-compat` (`cbi/header.htm`, 24.10/25.12) e `luci-app-mwan3` (19.07) sem `replaces:` + código GPLv2 sob `MIT` (`L7-P0-04`); (5) `build-ipk-mac.py` não checa `IPKG_INSTROOT` (`L7-P0-05`); (6) `post-install`/`POSTINST_SCRIPT` disparam `apk add`/`opkg install` em background com corrida de lock (`L7-P0-06`); (7) patch binário ad-hoc no bloco ADB 0 (`L7-P1-01`) e ausência de `/lib/apk/packages/<pkg>.{list,conffiles,conffiles_static}` (`L7-P1-02`).
- **Contratos `ARK-*`:** O gerador `generate_feature_contracts.py` está quebrado (`NameError: sys`, `L7-P0-21`) e severamente dessincronizado (69 vs 76 contratos, `L7-P1-24`); o parser YAML fallback corrompe 5 contratos reais (`L7-P0-22`); **5 contratos órfãos** com 8 ações inexistentes passam com 0 erros (`L7-P0-23`), enquanto **72 ações reais** (incluindo todo `storage_wol.sh`) e **50 arquivos de código** não têm contrato (`L7-P1-23`).
- **Suíte `tests/` e Cobertura:** De 105 arquivos de produção mapeados, **53** têm teste comportamental no runner (com lacunas de fidelidade por mocks), **1** (`port_topology.sh`) é comportamental órfão fora do runner/CI (`L7-P0-35` / `L7-P1-09`), **17** são cobertos apenas por grep estático e **34** não têm nenhum teste (incluindo `logging.sh` 0/5 com `ark_mask_sensitive`, `validation.sh` 18/19, 3/3 `*.uc`, 9/13 `init.d`, 9/14 `hotplug.d`, 7/9 `uci-defaults`, 13/23 `src/`). Há 3 testes tautológicos comprovados (`L7-P0-30`, `L7-P0-31`, `L7-P0-33`), monkey-patch de `unittest.TestSuite.run` que pula `setUpClass` e cria data races (`L7-P0-32`), e `deploy_to_vm.ps1` quebrado por `$distDir` indefinida (`L7-P0-34`).

---

## Achados do Lote

> **Totais consolidados do Lote 7:** **15 P0**, **20 P1**, **11 P2** (**46 achados**; nota: `L7-P1-09` na Parte 1 e `L7-P0-35` na Parte 3 convergem sobre a omissão de `tests/test_port_topology_remap.py` em `tests/run_local_tests.sh`, sendo `L7-P1-09` mais amplo por incluir `test_md_review_report.py` e 8 arquivos JS no `node --check`).

| ID | Sev | `arquivo:linhas` | Resumo | Referência |
| --- | --- | --- | --- | --- |
| `L7-P0-01` | **P0** | `Makefile:L179-200` (`L182`) | `ArkCommonPrerm` checa `$1 = upgrade`, mas `default_prerm $0 $@` no build OpenWrt passa `$1 = $0` e `$2 = upgrade`; todo `opkg upgrade` para/desabilita 11 daemons e destrói tema e firewall resync. | `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L506-511`, `lib/functions.sh:L219-233` |
| `L7-P0-02` | **P0** | `Makefile:L77-80, L130, L156` | `root/lib/netifd/proto/amneziawg.sh` (`100644` no Git) é omitido de `ArkEnsureExecPerms` e `postinst`; `netifd` executa `./amneziawg.sh '' dump` via `popen` exigindo `+x`, quebrando AmneziaWG em builds SDK. | `openwrt/netifd` (`master`) `handler.c:L155-160, L233-246` |
| `L7-P0-03` | **P0** | `Makefile:L47, L98`; `scripts/build-apk-mac.py:L228, L331`; `scripts/build-ipk-mac.py:L242, L416` | `luci-app-ark-router-full` declara `PKGARCH:=all` / `arch:noarch` / `Architecture: all`, mas embute o ELF `aarch64` `root/usr/bin/starlink-dish` (1,44 MB), causando `Exec format error` em arquiteturas não-aarch64. | `openwrt.org/docs/guide-developer/packages`; `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L598` |
| `L7-P0-04` | **P0** | `Makefile:L7, L29, L48, L83, L93`; `scripts/build-apk-mac.py:L224-243`; `scripts/build-ipk-mac.py:L129-130, L244` | Colisão de arquivos com `luci-compat` (`cbi/header.htm`, 24.10/25.12) e `luci-app-mwan3` (`mwan3.lua`/`status_diagnostics.htm`, 19.07) sem `replaces:` no APK, além de embarcar código GPLv2 sob licença declarada `MIT`. | `openwrt/luci` (`openwrt-25.12`) `modules/luci-compat/luasrc/view/cbi/header.htm`; `apk-tools` (`v3.0.8`) `doc/apk-package.5.scd:L217-221` |
| `L7-P0-05` | **P0** | `scripts/build-ipk-mac.py:L14-107` | `POSTINST_SCRIPT` omite `[ -n "${IPKG_INSTROOT}" ] && exit 0` (e `PRERM_SCRIPT`/`POSTRM_SCRIPT` omitem ambos os guardas), executando `chmod`, `uci`, `init.d` e `opkg` sobre o `/` do host em ImageBuilder/`--offline-root`. | `openwrt.org/docs/guide-developer/packages`; `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L500-511` |
| `L7-P0-06` | **P0** | `scripts/build-apk-mac.py:L135-151`; `scripts/build-ipk-mac.py:L63-77` | `post-install`/`post-upgrade` e `POSTINST_SCRIPT` disparam `( sleep 6; apk add / opkg install ... ) &` sem fechar `stdin`, causando corrida pelo lock de pacotes e instalação de kmod sem guarda QSDK ABI no APK (`ucode-mod-socket` fora do guarda no IPK). | `apk-tools` (`v3.0.8`) `src/database.c:L3182-3265` |
| `L7-P0-21` | **P0** | `scripts/generate_feature_contracts.py:L8-L9, L1772, L1775` | `import sys` ausente causa `NameError` imediato em `main()` ao acessar `sys.argv` e `sys.exit(1)`, quebrando inclusive a proteção `--force`. | Python 3 `sys` (`https://docs.python.org/3/library/sys.html`) |
| `L7-P0-22` | **P0** | `tests/verify_feature_contracts.py:L55-L138` | `parse_contracts_yaml_fallback()` corrompe 5 contratos reais (`ARK-WAN-008`, `ARK-LAN-001`, `ARK-WIFI-006`, `ARK-SYS-001`, `ARK-SYS-004`) em escalares single-quoted multilinha, descarta listas de 4 espaços/continuação, ignora `null` e corrompe escapes double-quoted. | YAML 1.2.2 (`https://yaml.org/spec/1.2.2/`); PyYAML `scanner.py`/`resolver.py` |
| `L7-P0-23` | **P0** | `tests/feature_contracts.yaml:L3483-L3733` | 5 contratos órfãos (`ARK-SYS-008`, `ARK-WAN-011`, `ARK-PERF-006`, `ARK-WIFI-010`, `ARK-WIFI-011`) declaram 8 ações inexistentes, 3 RPCs órfãos e caminhos/`START`/UCI errados, passando com 0 erros em `verify_feature_contracts.py`. | Cruzamento real contra `equipe-dashboard-control`, `system.sh`, `network.sh`, `wifi.sh`, `ark-clock-preserver` |
| `L7-P0-30` | **P0** | `tests/lab/test_interference_matrix.py:L70-L91` | `test_04` consulta `firewall.@zone[1].network` (sempre `None` no sandbox) com fallback `else "wan"` (tautologia `assertIn("wan", "wan")`); `test_05` nunca chama `run_control` nem código de produção. | `https://docs.python.org/3/library/unittest.html` (`TestCase.assertIn`) |
| `L7-P0-31` | **P0** | `tests/test_senior_audit_fixes.py:L66` | `assertNotIn(".dest='lan'", [ln for ln in ...])` compara igualdade exata com linhas completas de `uci show` em vez de substring — sempre passa mesmo se `wgclient` modo `admin` vazar forwarding para `lan`. | `https://docs.python.org/3/library/unittest.html` (`TestCase.assertNotIn`) |
| `L7-P0-32` | **P0** | `tests/test_harness.py:L698-L759`; `tests/test_hardware_tune.py:L389-L480`; `tests/test_sqm_reliability.py:L676,L691,L854-L889`; `tests/test_wan_matrix.py:L280,L289` | Monkey-patch global de `unittest.TestSuite.run` com `ThreadPoolExecutor(8)` pula `setUpClass`/`tearDownClass`/`setUpModule`/`tearDownModule`, descarta `expectedFailures`/`unexpectedSuccesses`, gera data races em `os.environ` e colisão em `/tmp`. | CPython `v3.12.0` `Lib/unittest/suite.py:L102-L135` |
| `L7-P0-33` | **P0** | `tests/test_hardware_tune.py:L141-L165` | `test_07_rps_mask_calculation_for_all_cores` importa `subprocess` mas nunca executa `ark-hardware-tune` nem `ark_calculate_rps_mask`; calcula a máscara em Python e compara consigo mesmo (100% tautológico). | `https://docs.python.org/3/library/unittest.html` |
| `L7-P0-34` | **P0** | `tests/deploy_to_vm.ps1:L10,L15,L27,L39,L45,L53` | `$distDir` nunca é definida sob `$ErrorActionPreference = "Stop"`, causando crash garantido em `Join-Path $distDir ...` (`L15`); usa `Invoke-Expression` e omite `chmod +x` em `ip-up.d/*`, `hotplug.d/*/*`, `uci-defaults/*`, `*.uc`. | Microsoft PowerShell `Join-Path` docs |
| `L7-P0-35` | **P0** | `tests/test_port_topology_remap.py:L1-L831` (omisso em `tests/run_local_tests.sh` e `.github/workflows/lint.yml`) | Única suíte comportamental de `port_topology.sh` (11 testes, 100% verdes) está órfã fora do runner local e do CI — regressões de anti-lockout em remapeamento WAN1 passam despercebidas (converge com `L7-P1-09`). | `https://docs.python.org/3/library/unittest.html` (`unittest discover`) |
| `L7-P1-01` | **P1** | `scripts/build-apk-mac.py:L249-275` | Patch binário ad-hoc no bloco ADB 0 para `root:root` falha silenciosamente se usuário/grupo < 4 chars, se `adb_w_data()` deduplicar/separar blobs ou se compressão != `ADBd`; pode corromper nomes coincidentes no pool único de blobs; APK não assinado. | `apk-tools` (`v3.0.8`) `src/adb.c:L671-704`, `src/app_mkpkg.c:L339-388`; `package-pack.mk:L593` |
| `L7-P1-02` | **P1** | `scripts/build-apk-mac.py:L17-277` | Omite `/lib/apk/packages/<pkg>.{list,conffiles,conffiles_static}` e `/lib/upgrade/keep.d/<pkg>`, quebrando filtragem em `sysupgrade -c/-o` (backup de todos os 126 arquivos do pacote) e hash em `sysupgrade -u`. | `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L479-489, L566-584`, `sbin/sysupgrade:L139-236` |
| `L7-P1-03` | **P1** | `Makefile:L127-200`; `scripts/build-apk-mac.py:L67-187`; `scripts/build-ipk-mac.py:L14-107` | Desalinhamento de ciclo de vida: `build-apk`/`ipk-mac.py` não rodam `default_postinst`, omitem 4/9 `uci-defaults` e `sysctl restart`, não removem os 5 executados; `Makefile postinst` omite `*.uc` e `ip-up.d/*` (`AL-ARK-025`); todos omitem `ark-clock-preserver` e `ark-speedify` no `prerm`; `.apk-new` omite `30-wireguard-wan`, `starlink-telemetry`, `ip-up.d`, `odhcp6c.user.d`, `sysctl.d`, `nginx/conf.d`. | `openwrt/openwrt` (`openwrt-25.12`) `lib/functions.sh:L354-410`; `ppp-up:L16-19` |
| `L7-P1-04` | **P1** | `Makefile:L29, L48`; `scripts/build-apk-mac.py:L14-15`; `scripts/build-ipk-mac.py:L402-403` | Três listas de `DEPENDS` divergentes: `Makefile` exige `luci-app-package-manager`/`owut`/`miniupnpd-nftables` (inexistentes em 19.07–23.05); `build-apk-mac.py` omite `curl`; `build-ipk-mac.py` usa stub mínimo idêntico em Lite e Full. | `openwrt/luci` (`openwrt-23.05` vs `24.10`), `openwrt/packages` (`openwrt-19.07`..`25.12`) |
| `L7-P1-05` | **P1** | `Makefile:L23-50`; `scripts/build-apk-mac.py:L233`; `scripts/build-ipk-mac.py:L238-246` | Falta de exclusão mútua entre Lite e Full: sem `CONFLICTS` em `Makefile`/`build-ipk-mac.py`, e `provides:luci-app-ark-router-any` sem versão em `build-apk-mac.py` permite instalação simultânea no `apk`. | `apk-tools` (`v3.0.8`) `doc/apk-package.5.scd:L188-215` |
| `L7-P1-06` | **P1** | `Makefile:L105, L117`; `scripts/build-apk-mac.py:L67-76`; `scripts/build-ipk-mac.py:L248-326` | Empacotadores macOS omitem `preinst` de guarda de espaço livre em `/overlay`; `build-apk-mac.py` usa `/tmp/ark-cfg-preserve` previsível; `Makefile` usa `df -k` sem `-P`, podendo quebrar linha e anular `$avail`. | `openwrt/openwrt` (`openwrt-25.12`) `include/package-pack.mk:L316-322` |
| `L7-P1-07` | **P1** | `scripts/build_frontend_bundle.py:L100-101, L150, L158-176, L199-214` | Parser `.po` corrompe `\\"` (comprovado em `po/en/ark.po:L2937` -> `i18n.en.js`), ignora multi-linha, descarta retorno de `validate_syntax()`, `--check` ignora `i18n.*.js`, e `validate_syntax()` retorna `True` sem `node`. | GNU gettext PO specification (`gnu.org/software/gettext/manual/html_node/PO-Files.html`) |
| `L7-P1-08` | **P1** | `scripts/offline-review.sh:L118, L145, L237, L312-336, L368-370` | `shellcheck -s sh -S error` deixa passar todos os bashismos (`SC3010`/`SC3028`/`SC3030` são `warning`); `is_shell_target()` trata `*.sh` bash como POSIX `sh`; `--full` com diff vazio pula orçamento de tema e `shellcheck` de `root/`; `--working` ignora staged/untracked. | ShellCheck wiki (`https://www.shellcheck.net/wiki/SC3010`) |
| `L7-P1-09` | **P1** | `tests/run_local_tests.sh:L68-75, L84-116, L133-134` | Omite 2 suítes funcionais (`test_port_topology_remap.py` [ver `L7-P0-35`] e `test_md_review_report.py`) e 8 arquivos JS do `node --check` (`src/core/i18n/loader.js`, `protocol/*.js`, `i18n.*.js`, e minificados `ark-theme.js`/`ark-guides.js`). | Verificado via execução direta dos arquivos omitidos |
| `L7-P1-21` | **P1** | `tests/verify_feature_contracts.py:L149-L222` | `validate_contract_objects()` é meramente estrutural: nunca valida `actions`, `rpc_endpoints`, `tests`, `acls`, `services` nem `temp_data`/`persistent_data`; aceita `ARK-*` por substring grep em `AUDIT_DOC`, pula se ausente e crasha com `TypeError` em `null`. | Python `os.path` (`https://docs.python.org/3/library/os.path.html`) |
| `L7-P1-22` | **P1** | `tests/verify_feature_contracts.py:L42-L53, L211-L216` | `load_acl_packages()` ignora `ark-theme.json`, funde permissões UCI `read` e `write`, ignora `ubus`/`file`, silencia ausência da ACL e rebaixa divergências UCI a `warnings` com whitelist redundante (`"system"`). | OpenWrt `rpcd` `session.c`/`uci.c` (`master`) e `luci-base.json` (`openwrt-24.10`/`25.12`) |
| `L7-P1-23` | **P1** | `tests/feature_contracts.yaml:L1-L3733` | 72 ações reais de `equipe-dashboard-control` (incl. todo `storage_wol.sh` [11], `dns-turbo-*`, `zram-*`, `system-network-mode-*`, `feature-install*`, `transmission-*`, `safe-storage-reboot`, `asu-check-*`, `device-fingerprints`) e 50 arquivos de código (incl. `validation.sh`, `logging.sh`, `led.sh`, `ark-rainbowd.uc`, `ark-theme-ro`, `ark-theme.json`, `ark-mesh-export`, `amneziawg.sh`) sem contrato; outras 54 só via wildcard. | Cruzamento real contra `root/` e `src/` (143 arquivos, 301 ações) |
| `L7-P1-24` | **P1** | `scripts/generate_feature_contracts.py:L1-L1800` | Dessincronização severa com `tests/feature_contracts.yaml` (69 vs 76 contratos; 7 só no YAML, 16 divergentes, diff `+88/-604` linhas) e sem opção `--output`; `--force` destruiria 7 contratos e reverteria 16. | Diff real em scratch + `docs/audit/STATUS.md:L69` |
| `L7-P1-25` | **P1** | `tests/feature_contracts.yaml:L7-L3733` | Descolamento semântico generalizado: 42/71 citações a `test_wan_matrix.py` sem referência real; 11 contratos com `temp_data`/`persistent_data` errados; `ARK-SQM-002` erra `sqm_up`/`sqm_down` vs `sqm_upload`/`sqm_download`; `ARK-UI-001` cita `rpc.js poll()` inexistente; `ARK-LAN-002` lista funções internas em `actions`; `ARK-BLOCK-002` erra caminho das listas adblock. | Cruzamento real contra `network.sh`, `rpc.js`, `adblock.sh`, `devices.sh`, `ezsetup.sh`, `vpn.sh`, `starlink-telemetry-*` |
| `L7-P1-30` | **P1** | `tests/mock_uci.py:L194-L342`; `tests/test_harness.py:L124-L188, L469-L470, L499-L518` | `mock_uci.py` grava sem delta `/tmp/.uci`, transforma `revert` (8x), `batch` (5x), `reorder` (25x) e `export` (1x) em no-ops `exit 0`, diverge em `uci add` e `uci show` de listas; `fw4`/`nft`/`iptables` no harness são `exit 0` e `sysctl -n` devolve `8388608` fixo. | `openwrt/uci` (`master`) `cli.c`, `list.c`, `delta.c` |
| `L7-P1-31` | **P1** | `tests/mock_jsonfilter.py:L8-L62` | Stub hardcoded para 5 padrões, ignora `-s`/`-t`/`-l`/`-a`/múltiplos `-e`/`VAR=@.x` e retorna `sys.exit(0)` em JSON inválido (`L34-L35`), mascarando saídas corrompidas. | `https://git.openwrt.org/project/jsonpath/` ; `openwrt/openwrt` (`openwrt-24.10`) `package/utils/jsonfilter/Makefile` |
| `L7-P1-32` | **P1** | `tests/test_audit_wave1_wave2.py:L211-L218, L247-L256` | `test_shellcheck_zero_errors_on_root_and_no_sc2221_sc2222` usa `-i` com apenas 6 códigos (`SC1072,SC1073,SC1087,SC2045,SC2144,SC3028`), suprimindo todos os demais erros/bashismos do ShellCheck; `L211-L218` testa snippet copiado em vez de `devices.sh:reboot-prepare`. | `koalaman/shellcheck` `shellcheck.1.md:L46-L52` |
| `L7-P1-33` | **P1** | `tests/test_device_stations.py:L27-L102`; `root/usr/lib/ark/modules/devices.sh:L93-L99` | Backdoor de produção incondicional `/tmp/ark_mock_stations.json` em `devices.sh:L93-L99` torna `test_02` tautológico (devolve o JSON escrito pelo próprio teste sem exercitar `iw`/`hostapd`/ARP/DHCP leases). | `https://openwrt.org/docs/guide-user/base-system/uci` |
| `L7-P1-34` | **P1** | Matriz 105 arquivos: `logging.sh` (0/5), `validation.sh` (18/19), `common.sh` (95/139), `*.uc` (3/3), `speedify.sh`, `vpn.sh` (ZeroTier/WG-server), `starlink.sh`, 9/13 `init.d`, 9/14 `hotplug.d`, 7/9 `uci-defaults`, 13/23 `src/` | 34/105 arquivos de produção sem nenhum teste e 17/105 só com grep estático; ausência crítica em redação de segredos (`ark_mask_sensitive`), validação de entrada, rollback, execução real `ucode`, daemons e módulos SPA. | `https://openwrt.org/docs/guide-developer/jshn` ; `https://nodejs.org/api/test.html` |
| `L7-P1-35` | **P1** | `tests/lab/run_vm_all_tests.sh:L2, L61-L78, L150-L163, L185-L296`; `tests/lab/test_vm_matrix_validation.py:L18-L20, L82` | Mock `adguardhome stop()` executa `killall -9 adguardhome uhttpd` matando o LuCI real da VM (`L257`); sobrescreve `/bin/opkg` sem `trap` sob `set -e` (`L150-L163`); acoplado a `opkg` (quebra em 25.12 `apk`) + IP externo fixo + asserção mágica `"Total de Testes Executados: 226"`. | `https://openwrt.org/docs/guide-user/base-system/uci` |
| `L7-P2-01` | **P2** | `scripts/build-apk-mac.py:L57-61, L221`; `scripts/offline-review.sh:L102-104`; `tests/run_local_tests.sh:L32` | Caminhos pessoais hardcoded `/Users/user/.antigravity-tools-env/...` e chamada duplicada não-guardada `xattr -cr` em `build-apk-mac.py:L221` (`FileNotFoundError` em Linux). | POSIX `$HOME` / portabilidade cross-platform |
| `L7-P2-02` | **P2** | `scripts/build-apk-mac.py:L3-7, L45-51, L193-197, L303-335` | Alias `*-2.2.31-r1.apk` tem versão interna ADB `2.2.31` (sem `-r1`) quando `ARK_PKG_RELEASE` não é definida; limpeza `._*` duplicada e imports `tarfile`/`time`/`io` mortos. | `apk-tools` (`v3.0.8`) `doc/apk-package.5.scd:L47-53` |
| `L7-P2-03` | **P2** | `scripts/build-ipk-mac.py:L122, L172, L208-246` | Falta `Installed-Size` em `./control`, sem suporte a symlinks em `tar.addfile`, timestamps não reprodutíveis (`time.time()` sem `SOURCE_DATE_EPOCH` / `gzip mtime=0`). | `openwrt/openwrt` (`openwrt-24.10`) `scripts/ipkg-build:L17-24, L182-195` |
| `L7-P2-04` | **P2** | `Makefile:L78, L130, L156`; `scripts/build-apk-mac.py:L94, L208`; `scripts/build-ipk-mac.py:L21, L225`; `scripts/build_frontend_bundle.py:L58, L182, L187`; `tests/run_local_tests.sh:L11, L16-140` | Referência morta `/usr/lib/ark/ark-control` nos 3 empacotadores; flag proibida `--v2` e leitura de `VERSION` secundário (`fallback 2.2.1`) em `build_frontend_bundle.py`; avisos `SC2034`/`SC2059` em `run_local_tests.sh`. | `.agents/rules/10-spec-driven-governance.md`; `shellcheck -s bash` |
| `L7-P2-05` | **P2** | `scripts/qos_package_deps.py:L15, L21, L32-35` | `read_text()` sem `encoding="utf-8"`, regex `:=` sem tolerância a espaços e `augment_qos_dependencies()` sem parâmetro `with_ctinfo`. | Python stdlib `pathlib.Path.read_text` |
| `L7-P2-21` | **P2** | `tests/verify_feature_contracts.py:L141-L146, L158, L204-L209, L225-L268, L286, L318` | `yaml.safe_load("")` -> `None` causa `AttributeError` em `L286`; `os.path.exists` aceita diretórios e não previne traversal; `canonical_repo` não detecta `/home/`, `/root/` ou `C:\`; `warnings[:10]` trunca silenciosamente; `run_negative_self_tests()` omite 5 ramos e o fallback parser. | PyYAML `__init__.py` e Python `os.path` |
| `L7-P2-22` | **P2** | `scripts/generate_feature_contracts.py:L1-L1800` | 1.800 linhas em CRLF (`\r\n`), docstring em `L4` afirma "70" mas há 69 itens (`ARK-VPN-005` ausente), usa `yaml.dump` em vez de `safe_dump` e fallback de versão `1.5.17` obsoleto. | PyYAML `__init__.py` (`safe_dump`) |
| `L7-P2-23` | **P2** | `tests/feature_contracts.yaml:L1-L3733` | 64/76 contratos congelados em `version: 1.5.2`, lacunas de IDs (`ARK-VPN-005`, `ARK-PERF-001..005`), 77 relações assimétricas, `ARK-WIFI-006`/`ARK-WIFI-009` presos em `state: simulado` apesar de MLO/WED implementados, e `ARK-DIAG-005` listando `/proc/*` em `rpc_endpoints`. | `tests/feature_contracts.yaml` e `wifi.sh:L1493, L2595-L2598` |
| `L7-P2-30` | **P2** | `tests/test_wan_matrix.py:L112-L113`; `tests/test_dns_optimization.py:L147-L163`; `tests/test_realtime_telemetry.py:L68-L69, L114-L130`; `tests/test_lite_vs_full_scenarios.py:L46-L51`; `tests/test_firewall_engine.py:L69-L75, L130-L165`; `tests/test_hardware_tune.py:L1649-L1650`; `tests/test_qsdk_t7_bootloop_guards.py:L224-L227` | Pulo silencioso (`return` sem `skipTest` sem `node`), loop vazio (`thermal_sensors=[]`), código morto, `test_05` criando fixture sem chamar `sync_adguard_ipv6`, `test_02` chamando ação errada, `test_07` omitindo `upnp-delete-lease`/`clear-leases`, hotplug validado só por `returncode==0`. | `https://docs.python.org/3/library/unittest.html` (`TestCase.skipTest`) |
| `L7-P2-31` | **P2** | `tests/test_loop_prevention.py`; `tests/test_md_review_report.py`; `tests/test_audit_wave3.py:L130-L139`; `tests/test_super_manual_p0_fixes.py:L252`; `tests/test_super_manual_p1_fixes.py:L57-L231`; `tests/test_feature_remove_failures.py`; `tests/test_card_accordions.mjs`; `tests/test_ui_capability_sync.cjs:L124`; `tests/test_netwatch.py:L396-L400, L625-L627` | Suítes 100% grep-estáticas ou de alto peso estático, `sed` inline copiado, `aud007` checando só `prompt(` (ignora `alert`/`confirm`), extração frágil de código por `.split()`/`.indexOf()` e scripts fora do padrão `node:test`/`unittest`. | `https://nodejs.org/api/test.html` ; `https://docs.python.org/3/library/unittest.html` |
| `L7-P2-32` | **P2** | `tests/connect_routers_lan.ps1:L94-L104`; `tests/setup_virtualbox_openwrt19.ps1:L186, L194`; `tests/setup_virtualbox_vm.ps1`; `tests/setup_vm_mocks.sh:L49, L67, L85`; `tests/lab/setup_lab_vm.ps1`; `tests/lab/test_persistence_reboot.sh:L85`; `.github/workflows/lint.yml:L5-L7, L34` | Scripts de VM presos a VirtualBox/Windows (0/12 em CI), credenciais de lab hardcoded, retry sem decremento fora do `catch`, `ps -w \| grep -q` sujeito a auto-match, e `lint.yml` apenas `workflow_dispatch`. | Microsoft PowerShell `Join-Path` docs |

---

## Referências consultadas

Todas as URLs primárias listadas abaixo foram efetivamente abertas e verificadas (`HTTP 200`) durante a auditoria das Partes 1, 2 e 3:

1. **OpenWrt Packaging & Transição `opkg` -> `apk` (OpenWrt 19.07–25.12):**
   - `https://openwrt.org/docs/guide-developer/packages`
   - `https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`
   - `https://openwrt.org/docs/guide-user/additional-software/apk`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/luci.mk`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/luci.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/include/package-ipkg.mk`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/scripts/ipkg-build`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/apk/Makefile`
2. **OpenWrt Runtime (`base-files`, `netifd`, `ppp`, `odhcp6c`, `rpcd`, `uci`, `jsonfilter`, `jshn`, `luci` & `packages`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/sysupgrade`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/upgrade/keep.d/base-files-essential`
   - `https://raw.githubusercontent.com/openwrt/netifd/master/handler.c`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`
   - `https://raw.githubusercontent.com/openwrt/rpcd/master/session.c`
   - `https://raw.githubusercontent.com/openwrt/rpcd/master/uci.c`
   - `https://raw.githubusercontent.com/openwrt/uci/master/cli.c`
   - `https://raw.githubusercontent.com/openwrt/uci/master/list.c`
   - `https://raw.githubusercontent.com/openwrt/uci/master/delta.c`
   - `https://openwrt.org/docs/guide-user/base-system/uci`
   - `https://openwrt.org/docs/guide-developer/jshn`
   - `https://git.openwrt.org/project/jsonpath/`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/jsonfilter/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-compat/luasrc/view/cbi/header.htm`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-compat/luasrc/view/cbi/header.htm`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-19.07/applications/luci-app-mwan3/luasrc/controller/mwan3.lua`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-mwan3/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/applications/luci-app-mwan3/Makefile`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-package-manager/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/utils/owut/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-19.07/net/miniupnpd/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-22.03/net/miniupnpd/Makefile`
3. **`apk-tools` v3.0.8 (`gitlab.alpinelinux.org/alpine/apk-tools`, tag `v3.0.8`):**
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/app_mkpkg.c`
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/adb.c`
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/adb.h`
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/database.c`
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/src/version.c`
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-mkpkg.8.scd`
   - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/v3.0.8/doc/apk-package.5.scd`
4. **Python, YAML, GNU gettext, ShellCheck, Node.js e PowerShell:**
   - `https://docs.python.org/3/library/sys.html`
   - `https://docs.python.org/3/library/os.path.html`
   - `https://docs.python.org/3/library/unittest.html`
   - `https://raw.githubusercontent.com/python/cpython/v3.12.0/Lib/unittest/suite.py`
   - `https://yaml.org/spec/1.2.2/`
   - `https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py`
   - `https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/resolver.py`
   - `https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/scanner.py`
   - `https://www.gnu.org/software/gettext/manual/html_node/PO-Files.html`
   - `https://www.shellcheck.net/wiki/SC3010`
   - `https://raw.githubusercontent.com/koalaman/shellcheck/master/shellcheck.1.md`
   - `https://nodejs.org/api/test.html`
   - `https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/join-path`
