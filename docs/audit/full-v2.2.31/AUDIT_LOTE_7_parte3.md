# Auditoria Profunda — Lote 7 (Parte 3): Suíte de Testes (`tests/` e `tests/lab/`) & Matriz de Cobertura

- **Versão auditada:** `v2.2.31` (commit `9ed78c34e4504e76ad5ebee0672c1e3e7c5ef25b`, `2026-12-06`)
- **Escopo exato:** Todos os arquivos sob `tests/` e `tests/lab/` (excluindo `__pycache__/`), **exceto** `tests/feature_contracts.yaml` e `tests/verify_feature_contracts.py` (auditados em `l7-contracts`) e `tests/run_local_tests.sh` (auditado por `lote7`, lido aqui apenas para cruzamento de execução em CI/runner).
- **Modo de auditoria:** Somente-leitura no código-fonte e nos testes (`git status --short` sem alterações em arquivos versionados; nenhuma VM/roteador físico tocado; `overview.js` e `po/*` não lidos).
- **Data da auditoria:** `2026-12-06`

---

## Inventário Real e Comandos de Contagem

```sh
# 1. Total de arquivos em tests/ (excluindo __pycache__ e os 3 arquivos fora do escopo)
find tests -type f ! -path '*/__pycache__/*' \
  ! -path 'tests/feature_contracts.yaml' \
  ! -path 'tests/verify_feature_contracts.py' \
  ! -path 'tests/run_local_tests.sh' | sort | wc -l
# Saída: 57

# 2. Contagem bruta via regex literal exigida no protocolo (atenção a falsos positivos!)
rg -c 'def test_|it\(|test\(' <cada um dos 57 arquivos>
# Soma bruta: 532 ocorrências

# 3. Contagem real de métodos Python unittest (^\s*def test_)
rg -c '^\s*def test_' <cada um dos 57 arquivos>
# Soma Python def test_: 416 métodos (em 38 arquivos .py)
```

| Métrica | Valor verificado | Observação |
|---|---:|---|
| **Arquivos no escopo** | **57** | 60 em `tests/` (sem `__pycache__`) − 3 (`feature_contracts.yaml`, `verify_feature_contracts.py`, `run_local_tests.sh`) |
| **Arquivos auditados** | **57/57 (100%)** | Leitura linha a linha de todos os 57 arquivos |
| **Executados por `tests/run_local_tests.sh`** | **38/57** | 36 arquivos Python + 2 arquivos Node (`test_card_accordions.mjs`, `test_ui_capability_sync.cjs`) |
| **Fora de `tests/run_local_tests.sh`** | **19/57** | 5 infra/mock/fixtures (`test_harness.py`, `mock_uci.py`, `mock_jsonfilter.py` importados; 2 ferramentas standalone) + 12 scripts de VM/lab + **2 suítes órfãs** (`test_port_topology_remap.py` e `test_md_review_report.py`) |
| **Contagem bruta `rg -c 'def test_\|it\(\|test\('`** | **532** | Inflada em **+116 falsos positivos** porque `it\(` casa `sys.exit(`, `.split(`, `init(`, `edit(`, `commit(`, `audit(`, `limit(`, `wait(` (ex.: `mock_uci.py` marca `37` tendo `0` testes) |
| **Casos determinísticos reais (total)** | **447** | `416` `def test_*` (Python) + `4` cenários em `test_feature_remove_failures.py` + `14` em `test_ui_capability_sync.cjs` + `13` em `test_card_accordions.mjs` (sendo `432` no runner, `14` em 2 suítes órfãs e `1` em `lab/test_vm_matrix_validation.py`) |
| **Arquivos de produção na Matriz de Cobertura** | **105/105** | `root/usr/lib/ark/**/*.sh` (28) + `*.uc` (3) + `root/usr/sbin/*` (13) + `root/usr/share/ucode/**` (2) + `root/etc/init.d/*` (13) + `root/etc/hotplug.d/**` (14) + `root/etc/uci-defaults/*` (9) + `src/core/**/*.js` (7) + `src/modules/*.js` (16) |

### Execuções Reais de Verificação (Somente-Leitura)

| Comando executado | Resultado real | Tempo |
|---|---|---:|
| `python3 tests/test_port_topology_remap.py` | `Ran 11 tests ... OK` (órfão fora do runner!) | `14.768s` |
| `python3 tests/test_md_review_report.py` | `Ran 3 tests ... OK` (órfão fora do runner!) | `0.002s` |
| `python3 tests/lab/test_interference_matrix.py -v` | `Ran 13 tests ... OK` (incluindo 2 testes tautológicos/vazios `test_04` e `test_05`) | `7.015s` |
| `python3 tests/test_senior_audit_fixes.py -v` | `Ran 8 tests ... OK` (incluindo asserção sempre verdadeira em `L66`) | `2.815s` |
| `python3 tests/test_harness.py` | Exit `0`, imprimiu JSON de `wan-optimize-status iface=wan2` | `<1s` |
| `node tests/test_ui_capability_sync.cjs` | Exit `0`, `14 scenarios passed` | `<1s` |
| `node tests/test_card_accordions.mjs` | Exit `0`, `>>> ALL 13 CARD ACCORDION TESTS PASSED! <<<` | `<1s` |
| `python3 tests/test_feature_remove_failures.py` | Exit `0`, `4 failure/success scenarios passed` | `<1s` |
| `python3 tests/test_doctor_safety.py` | `Ran 22 tests ... OK` | `4.813s` |
| `python3 tests/test_fw3_1907_parity.py` | `Ran 5 tests ... OK` | `0.514s` |
| `python3 tests/test_qsdk_t7_bootloop_guards.py` | `Ran 7 tests ... OK` | `7.794s` |
| `python3 tests/test_asu_toggle.py` | `Ran 4 tests ... OK` | `0.443s` |
| `python3 tests/test_lite_vs_full_scenarios.py` | `Ran 4 tests ... OK` | `0.452s` |
| `python3 tests/test_loop_prevention.py` | `Ran 6 tests ... OK` (100% grep-estático) | `0.031s` |
| `python3 tests/test_audit_wave3.py` | `Ran 5 tests ... OK` | `2.222s` |
| Repro `RouterSandbox().uci_get("firewall.@zone[1].network")` | Retornou `None` (confirma tautologia de `test_interference_matrix.py:L76-L78`) | `<0.2s` |
| Repro `unittest.TestSuite` após `import test_harness` | `ran setUpClass: []`, `testsRun: 4` (confirma quebra de fixtures de classe/módulo) | `<0.2s` |

> **Observação sobre CI remoto (`.github/workflows/lint.yml:L5-L7,L34`):** o workflow `lint.yml` tem gatilho exclusivo `workflow_dispatch` (não roda automaticamente em `push` ou `pull_request`), invoca `ARK_PYTHON_CMD=python3 bash tests/run_local_tests.sh` (com comentário desatualizado `"31 Python suites"`) e, portanto, herda integralmente todas as omissões do `run_local_tests.sh` (como `test_port_topology_remap.py`).

---

## 1. Fichas Individuais dos 57 Arquivos de Teste

> **Critério de Notas:**
> - **S**: Comportamental real, isolado, sem mocks disfarçados, sem tautologias, sem pulos silenciosos, integrado ao runner.
> - **A**: Majoritariamente comportamental sólido com pontos menores (ex.: poucos asserts estáticos auxiliares, risco menor de fragilidade ou ausência de caso negativo).
> - **B**: Misto comportamental/estático com lacunas relevantes, scripts de lab funcionais porém restritos/manuais, ou suíte boa porém órfã fora do runner.
> - **C**: Forte dependência de grep-estático, mock/stub com baixa fidelidade, pulo silencioso ou falsa sensação de segurança.
> - **D**: Quebrado em runtime, asserção tautológica/impossível de falhar, ou destrutivo/perigoso.

---

### 1A. Infraestrutura, Mocks e Fixtures (Arquivos 01–05)

#### 01. `tests/test_harness.py` — Nota: **C**
- **Linhas:** `766` | **`rg -c` bruto:** `1` (`L751` falso positivo `.split(` / `test`) | **Casos reais:** `0` (biblioteca de sandbox + `__main__` smoke em `L761-L766`) | **No `run_local_tests.sh`/CI:** Não (importado por 25 suítes).
- **Tipo:** `INFRA/MOCK` (`L1-L760`) + smoke CLI (`L761-L766`).
- **O que exercita / cobre:** Provê `RouterSandbox` (`L197-L696`): servidor Unix socket para `mock_uci.py` (`L286-L320`), acelerador C compilado em runtime (`try_fast_uci_get` em `L27-L195`), diretórios sintéticos `etc/config`, `etc/init.d`, `bin/` com wrappers (`uci`, `jsonfilter`, `ip`, `tc`, `iw`, `ubus`, `fw4`, `nft`, `iptables`, `iptables-save`, `sysctl`, `ethtool`, `opkg`, `apk`, `curl`, `ping`, `flock`, `logger`, `logread`, `service`), `run_control()` (`L640-L664`) e `run_sh()` (`L666-L685`). Ao ser importado, aplica monkey-patch global em `unittest.TestSuite.run` (`L698-L759`).
- **Pulados:** Nenhum.
- **Defeitos críticos e mocks disfarçados:**
  1. **`L7-P0-32` (`tests/test_harness.py:L698-L759`) — Monkey-patch global de `unittest.TestSuite.run` viola a semântica de `unittest` e introduz corridas de processo:** `_parallel_suite_run` achata todos os `TestCase` e invoca `tc.run(sub_res)` dentro de `ThreadPoolExecutor(max_workers=8)` (`L732-L738`), **nunca** chamando `_handleModuleFixture` nem `_handleClassSetUp` (comparar com CPython `Lib/unittest/suite.py:L102-L135`). Reprodução real confirmou `setUpClass` nunca executado (`ran setUpClass: []` em classe com 4 testes — obrigando `test_wifi_hostapd_safety.py:L14-L22` a duplicar `setUpClass` em `setUp`). Além disso, `L740-L744` agrega apenas `testsRun`, `failures`, `errors` e `skipped`, **descartando silenciosamente** `expectedFailures` e `unexpectedSuccesses`. A execução em threads dentro do mesmo processo Python provoca data races em `os.environ["ARK_TEST_ARCH"]` (`test_hardware_tune.py:L389-L480`, `test_sqm_reliability.py:L854-L889`) e colisão em arquivos no `/tmp` do host (`test_sqm_reliability.py:L676,L691` com `ARK_ROOT=""`, `test_wan_matrix.py:L280,L289`).
  2. **`L7-P1-30` (`tests/test_harness.py:L469-L470,L499-L518`) — Stubs silenciosos de firewall e `sysctl`:** `fw4`, `nft`, `iptables`, `iptables-save` (`L499-L518`) são `#!/bin/sh\nexit 0` — nunca validam sintaxe nftables/iptables nem argumentos inválidos; `sysctl -n` (`L469-L470`) retorna hardcoded `8388608` para qualquer chave consultada; `init_configs` (`L586-L596`) cria apenas `firewall.@zone[0]` (`wan`) sem `@zone[1]` (`lan`).
  3. **`tests/test_harness.py:L124-L188` (`try_fast_uci_get` em C):** só implementa `get` e `commit`, remove aspas de borda de forma simplista (`L133,L166`) e diverge do parser real em listas multi-valor.
- **Antes / Depois (`L7-P0-32`):**
  ```python
  # ANTES (tests/test_harness.py:L732-L759)
  with concurrent.futures.ThreadPoolExecutor(max_workers=max_workers) as executor:
      futures = [executor.submit(_run_single, tc) for tc in cases]
      ...
  unittest.TestSuite.run = _parallel_suite_run

  # DEPOIS: remover o monkey-patch global em import-time; usar paralelismo por processo
  # (pytest-xdist ou multiprocessing por classe/arquivo no runner) preservando
  # setUpClass/tearDownClass/setUpModule/tearDownModule e isolamento de os.environ.
  ```

#### 02. `tests/mock_uci.py` — Nota: **C**
- **Linhas:** `345` | **`rg -c` bruto:** `37` (todos falsos positivos em `sys.exit(` e `.split(`) | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (executado como binário `uci` dentro do `RouterSandbox`).
- **Tipo:** `INFRA/MOCK`.
- **O que exercita / cobre:** Emula o CLI `uci` do OpenWrt (`get`, `set`, `delete`, `add`, `add_list`, `del_list`, `show`, `commit`) sobre `/etc/config/<pkg>` no `ARK_ROOT`, em modo CLI direto ou servidor daemon socket (`--daemon`).
- **Pulados:** Nenhum.
- **Defeitos críticos (`L7-P1-30`):**
  1. **Ausência de delta staging (`/tmp/.uci`) e subcomandos silenciados (`L194-L342`):** `set`, `delete`, `add_list` e `del_list` persistem imediatamente no arquivo de configuração (`save_config`), e **`L342`** encerra com `exit 0` silencioso para qualquer outro comando (`revert`, `batch`, `reorder`, `export`, `changes`, `rename`). Em produção, há **7** chamadas `uci -q revert sqm` em `sqm.sh:L1948,1997,2077,2088,2096,2103,2115`, **1** em `devices.sh:L1756`, **25** `uci -q reorder` em `network_ipv6_mwan.sh:L1914-L1957`, **5** `uci batch` (`adblock.sh:L310`, `speedify.sh:L401,L408`, `wifi.sh:L1426`, `99-ark-router-wifi:L217`) e **1** `uci export` (`network.sh:L1596`). No sandbox, todos viram **no-ops com exit 0**!
  2. **Divergência no retorno de `uci add` (`L259`):** imprime `@type[idx]` em vez do nome anônimo real `cfg%02x%04x` gerado por `uci/list.c:L179` (`uci_fixup_section`).
  3. **Divergência no formato de `uci show` para listas (`L272-L274,L283-L285`):** emite 1 linha por item (`pkg.sec.opt='v1'\npkg.sec.opt='v2'`), enquanto o `uci` real (`uci/cli.c:L229-L237`, `uci_show_value`) emite **uma única linha** com valores separados por espaço (`pkg.sec.opt='v1' 'v2'`).
- **Antes / Depois (`L7-P1-30`):**
  ```python
  # ANTES (tests/mock_uci.py:L340-L342)
  # commit e qualquer comando nao mapeado (revert, batch, reorder, export) retornam 0 silenciosamente
  return 0

  # DEPOIS: manter staging em $ARK_ROOT/tmp/.uci/<pkg> até `commit`, implementar
  # `revert` (descartar delta), `batch` (ler stdin linha a linha), `reorder` e `export`,
  # formatar listas no `show` em linha única `'a' 'b'` e falhar com exit 1 para subcomando desconhecido.
  ```

#### 03. `tests/mock_jsonfilter.py` — Nota: **C**
- **Linhas:** `64` | **`rg -c` bruto:** `2` (falsos positivos em `sys.exit(`) | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (invocado como `jsonfilter` pelo `RouterSandbox`).
- **Tipo:** `INFRA/MOCK`.
- **O que exercita / cobre:** Emula minimamente o utilitário OpenWrt `jsonfilter` consumindo stdin JSON com `-e <expr>`.
- **Pulados:** Nenhum.
- **Defeitos críticos (`L7-P1-31`):**
  1. **Stub hardcoded para apenas 5 padrões (`L40-L60`):** trata apenas `@.l3_device`, `ipv4-address`+`address`, `route`+`nexthop`, `@.up` e `dns-server`, com fallback ingênuo `.strip()` (`L58-L60`) incapaz de navegar paths aninhados ou predicados `[@.target='0.0.0.0']`.
  2. **Ignora flags reais do OpenWrt `jsonfilter` (`L8-L24`):** não implementa `-s <json_str>`, `-t <expr>`, `-l <limit>`, `-a`, múltiplos `-e`, nem atribuição shell `-e 'VAR=@.x'` (verificados no histórico oficial `git.openwrt.org/project/jsonpath/`).
  3. **Engole JSON inválido com `exit 0` (`L34-L35`):** `except Exception: sys.exit(0)` mascara saídas corrompidas de `ubus`/`equipe-dashboard-control` em vez de retornar código não-zero como o binário real.
- **Antes / Depois (`L7-P1-31`):**
  ```python
  # ANTES (tests/mock_jsonfilter.py:L32-L35)
  try:
      data = json.loads(raw)
  except Exception:
      sys.exit(0)

  # DEPOIS: retornar sys.exit(1) em JSON inválido ou expressão sintaticamente inválida,
  # suportar -s, -l, -t, múltiplos -e e atribuições VAR=@.path, além de avaliador JSONPath genérico.
  ```

#### 04. `tests/capture_feature_toggle_fixture.py` — Nota: **B**
- **Linhas:** `208` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (utilitário gerador de fixture visual/Playwright).
- **Tipo:** `INFRA/FIXTURE`.
- **O que exercita / cobre:** Extrai trechos de `src/modules/system.js`, `src/modules/adblock.js` e `root/www/luci-static/resources/view/equipe-dashboard/overview.js` para gerar página HTML estática + screenshots Playwright de toggles de features.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Não executa assertions automáticas nem entra no runner; além disso, injeta HTML sintético em vez de delegar a `scripts/visual_capture.py --mode offline --strict`.
  ```text
  ANTES: utilitário isolado fora do pipeline de captura oficial sem asserts.
  DEPOIS: mover para scripts/ ou integrar ao scripts/visual_capture.py com asserções de estado DOM.
  ```

#### 05. `tests/inspect_qos_packages.py` — Nota: **B**
- **Linhas:** `42` | **`rg -c` bruto:** `1` (`L35` falso positivo) | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (script manual de diagnóstico de pacotes QoS).
- **Tipo:** `INFRA/FIXTURE` (diagnóstico ad-hoc).
- **O que exercita / cobre:** Importa/inspeciona `root/usr/lib/ark/qos-resources.sh` e `scripts/qos_package_deps.py` para imprimir lista de pacotes QoS no stdout.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Script exploratório sem `unittest` nem código de erro para divergência.
  ```text
  ANTES: script print-only dentro de tests/ confundindo contagem de suítes.
  DEPOIS: mover para scripts/ ou converter em caso dentro de tests/test_qos_package_deps.py.
  ```

---

### 1B. Scripts de VM, Provisionamento e Lab (Arquivos 06–17)

> **Resumo de execução em CI:** Dos 12 arquivos abaixo, **0/12** rodam em `tests/run_local_tests.sh` ou `.github/workflows/lint.yml`. Os scripts `.ps1` dependem de Windows + VirtualBox (`C:\Program Files\Oracle\VirtualBox\VBoxManage.exe`) e não funcionam no macOS/Linux CI.

#### 06. `tests/connect_routers_lan.ps1` — Nota: **C**
- **Linhas:** `133` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (script manual Windows/VirtualBox).
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Conecta duas VMs VirtualBox OpenWrt na mesma `intnet`, aguarda SSH na rede LAN e valida comunicação entre roteadores (sem acionar diretamente arquivos específicos de `root/` ou `src/`).
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-32`):**
  - `L94-L104`: loop `while ($retries -gt 0)` só decrementa `$retries` no ramo `catch`; se `ssh` retornar stdout não-vazio sem erro de exceção mas sem casar o padrão esperado, o loop pode girar indefinidamente.
  - Hardcode de caminho Windows (`VBoxManage.exe`) e IPs fixos de lab.
- **Antes / Depois:**
  ```powershell
  # ANTES (tests/connect_routers_lan.ps1:L94-L104): $retries-- apenas no catch
  # DEPOIS: decrementar $retries em toda iteração falha (fora do catch) e parametrizar VBoxManage/IPs.
  ```

#### 07. `tests/deploy_to_vm.ps1` — Nota: **D**
- **Linhas:** `58` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (script manual Windows).
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Empacota payload de `root/` em tarball e tenta enviar via `scp`/`ssh` para VM OpenWrt (`192.168.56.101`) aplicando `chmod +x` em alguns caminhos e reiniciando serviços.
- **Pulados:** Nenhum.
- **Defeitos críticos (`L7-P0-34`):**
  1. **`tests/deploy_to_vm.ps1:L10,L15` — Crash imediato garantido (`$distDir` indefinida):** `$ErrorActionPreference = "Stop"` (`L10`) seguido de `$tarPath = Join-Path $distDir "ark_payload_$version.tar.gz"` (`L15`) sem que `$distDir` jamais seja atribuída ou recebida como parâmetro — `Join-Path` falha com `ParameterBindingValidationException` (`Path` nulo) segundo a documentação oficial da Microsoft (`Join-Path`).
  2. **`L27,L39,L53`:** uso de `Invoke-Expression` para executar `scp`/`ssh` com strings interpoladas (risco de quebra com espaços/caracteres especiais e injeção).
  3. **`L45`:** aplica `chmod +x` apenas em `/usr/sbin/*` e `/etc/init.d/*`, **omitindo** `/etc/ppp/ip-up.d/*`, `/etc/hotplug.d/*/*`, `/etc/uci-defaults/*` e `/usr/lib/ark/*.uc` (violando a exigência de `0755` documentada para `ip-up.d` e scripts `.uc`).
- **Antes / Depois (`L7-P0-34`):**
  ```powershell
  # ANTES (tests/deploy_to_vm.ps1:L15,L27,L45)
  $tarPath = Join-Path $distDir "ark_payload_$version.tar.gz"
  Invoke-Expression $scpCmd
  # ... chmod +x /usr/sbin/equipe-* /etc/init.d/ark-*

  # DEPOIS:
  param([string]$DistDir = (Join-Path $PSScriptRoot "..\dist"), [string]$VmHost = "root@192.168.56.101")
  $tarPath = Join-Path $DistDir "ark_payload_$version.tar.gz"
  & scp @scpArgs $tarPath "${VmHost}:/tmp/"
  # + chmod +x /etc/ppp/ip-up.d/* /etc/hotplug.d/*/* /etc/uci-defaults/* /usr/lib/ark/*.uc
  ```

#### 08. `tests/setup_virtualbox_openwrt19.ps1` — Nota: **C**
- **Linhas:** `236` | **`rg -c` bruto:** `1` (falso positivo `edit(`/`test(` em texto) | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Baixa imagem OpenWrt 19.07.10 x86, cria VM VirtualBox com 3 NICs (NAT + HostOnly + IntNet), provisiona rede/SSH e prepara ambiente de validação de legado `fw3`/19.07.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-32`):** Caminhos Windows fixos (`C:\Program Files\Oracle\VirtualBox\VBoxManage.exe`, `C:\Users\User\VirtualBox VMs`), senha de lab em texto puro hardcoded em `L186` e `L194` (deveria ler de variável de ambiente como `ARK_LAB_PASSWORD`), e download de imagem sem validação SHA-256.
- **Antes / Depois:**
  ```powershell
  # ANTES (tests/setup_virtualbox_openwrt19.ps1:L186,L194): senha hardcoded no script
  # DEPOIS: ler de $env:ARK_LAB_PASSWORD (com erro explícito se vazia) e validar SHA-256 da imagem baixada.
  ```

#### 09. `tests/setup_virtualbox_vm.ps1` — Nota: **C**
- **Linhas:** `81` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Cria VM VirtualBox genérica OpenWrt x86_64 com adaptadores de rede para testes manuais (sem acionar testes automatizados).
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-32`):** Caminho fixo de VirtualBox no Windows (`C:\Program Files\Oracle\VirtualBox\VBoxManage.exe`), sem verificação de checksum do disco `.vdi`/`.img`, sem integração com `mac_vm.sh` (UTM/QEMU no macOS).
- **Antes / Depois:**
  ```powershell
  # ANTES: caminhos fixos do host Windows e sem validação de pré-requisitos.
  # DEPOIS: resolver VBoxManage via Get-Command e parametrizar diretório de VMs.
  ```

#### 10. `tests/setup_vm_mocks.sh` — Nota: **C**
- **Linhas:** `126` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não (executado manualmente dentro de VM OpenWrt).
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Cria mocks dentro de uma VM OpenWrt real (radios Wi-Fi simulados em UCI `wireless`, clientes, interfaces virtuais e `iw`/`ubus` sintéticos) para testar UI/backend em VM sem hardware Wi-Fi.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-32`):** Contém chave/senha Wi-Fi de lab hardcoded em `L49,L67,L85` e modifica `/etc/config/wireless` da VM sem backup prévio nem flag de reversão/idempotência limpa.
- **Antes / Depois:**
  ```sh
  # ANTES (tests/setup_vm_mocks.sh:L49,L67,L85): senha Wi-Fi literal hardcoded sem backup de /etc/config/wireless
  # DEPOIS: ler ${ARK_MOCK_WIFI_KEY:?definir ARK_MOCK_WIFI_KEY} e salvar /etc/config/wireless.pre-mock.bak.
  ```

#### 11. `tests/start_vm.ps1` — Nota: **B**
- **Linhas:** `17` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Inicia VM VirtualBox `OpenWrt-ARK` em modo headless via `VBoxManage startvm`.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Caminho `VBoxManage.exe` hardcoded em `C:\Program Files\Oracle\VirtualBox\`; trocar por resolução via `PATH` + parâmetro `-VmName`.

#### 12. `tests/stop_vm.ps1` — Nota: **B**
- **Linhas:** `16` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Desliga VM VirtualBox `OpenWrt-ARK` via `VBoxManage controlvm poweroff`.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Usa `poweroff` abrupto (risco de corrupção de overlayfs na VM) em vez de tentar `acpipowerbutton` antes; caminho Windows hardcoded.

#### 13. `tests/lab/run_vm_all_tests.sh` — Nota: **D**
- **Linhas:** `314` | **`rg -c` bruto:** `0` | **Casos reais:** `0` (contém dezenas de chamadas imperativas `equipe-dashboard-control` dentro da VM) | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT` (bateria E2E in-VM).
- **O que exercita / cobre:** Roda dentro de uma VM OpenWrt exercitando `root/usr/sbin/equipe-dashboard-control` (múltiplas ações de rede, Wi-Fi, SQM, AdGuard, VPN, Starlink, LEDs, storage, failover) e contabiliza total de testes passados/falhos.
- **Pulados:** Nenhum explícito, mas `set -e` (`L2`) aborta no meio em qualquer falha inesperada deixando o sistema modificado.
- **Defeitos críticos (`L7-P1-35`):**
  1. **`tests/lab/run_vm_all_tests.sh:L257` — Destrutivo para o LuCI da VM:** o mock `/etc/init.d/adguardhome` `stop()` executa `killall -9 adguardhome uhttpd` — **mata o processo real `uhttpd` (LuCI) da VM** sem reiniciá-lo!
  2. **`L2,L150-L163` — Substituição sem `trap` de `/bin/opkg`:** move `/bin/opkg` para `/bin/opkg.real` e instala stub que retorna `exit 7`, com `set -e` ativo na `L2` e **sem `trap ... EXIT`** — se qualquer comando intermediário falhar, a VM fica com `opkg` permanentemente quebrado.
  3. **`L61-L78` — Acoplamento exclusivo a `opkg`:** lê `/usr/lib/opkg/status` diretamente, quebrando integralmente em OpenWrt 25.12 (`apk`).
  4. **`L185,L202,L211,L223,L234,L296`:** IP literal `64.226.122.113` hardcoded como destino de `openwrt.org`.
- **Antes / Depois (`L7-P1-35`):**
  ```sh
  # ANTES (tests/lab/run_vm_all_tests.sh:L150-L163,L257)
  mv /bin/opkg /bin/opkg.real ...
  # ... no mock adguardhome:
  stop() { killall -9 adguardhome uhttpd 2>/dev/null || true; }

  # DEPOIS: usar trap 'cleanup_vm_mocks' EXIT INT TERM para restaurar /bin/opkg (ou PATH isolado
  # sem tocar em /bin/opkg), remover uhttpd do killall, suportar `apk info` além de opkg,
  # e remover IPs externos hardcoded.
  ```

#### 14. `tests/lab/setup_lab_vm.ps1` — Nota: **C**
- **Linhas:** `86` | **`rg -c` bruto:** `0` | **Casos reais:** `0` | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Provisiona VM VirtualBox para o laboratório de testes (`OpenWrt-Lab`), configurando adaptadores de rede e redirecionamento de portas.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-32`):** Exclusivo Windows/VirtualBox, caminhos fixos, não participa de CI nem integra com QEMU/UTM.
- **Antes / Depois:** Parametrizar `VBoxManage` e documentar equivalência com o fluxo QEMU/UTM (`mac_vm.sh`).

#### 15. `tests/lab/test_persistence_reboot.sh` — Nota: **C**
- **Linhas:** `117` | **`rg -c` bruto:** `0` | **Casos reais:** `0` (verificações shell pós-reboot em VM) | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Executado dentro da VM após reboot para verificar persistência de UCI (`network`, `sqm`, `firewall`, `equipe_dashboard`, `wireless`) e se serviços essenciais (`uhttpd`, `dnsmasq`, `dropbear`, `firewall`) voltaram ativos.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-32`):**
  - `L85`: usa `ps -w | grep -q "$svc"` sem excluir o próprio `grep` (`grep -v grep` ou padrão `[a]rk-...`) nem ancorar nome do processo, podendo gerar falso positivo por auto-match ou substring.
  - Não executa em CI/local runner.
- **Antes / Depois:**
  ```sh
  # ANTES (tests/lab/test_persistence_reboot.sh:L85): ps -w | grep -q "$svc"
  # DEPOIS: pgrep -x "$svc" >/dev/null 2>&1 || pidof "$svc" >/dev/null 2>&1
  ```

#### 16. `tests/lab/test_vm_matrix_validation.py` — Nota: **C**
- **Linhas:** `87` | **`rg -c` bruto:** `1` (`L74`) | **Casos reais:** `1` (`test_run_full_vm_battery` `L74-L83`) | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT` / `COMPORTAMENTAL (manual in-VM)`.
- **O que exercita / cobre:** Conecta via console serial QEMU (`/tmp/qemu_serial.sock`) e SSH (`192.168.1.2`) a uma VM externa pré-inicializada, envia `/tmp/run_vm_all_tests.sh` e valida stdout.
- **Pulados:** Nenhum (falha se VM QEMU não estiver rodando).
- **Defeitos (`L7-P1-35`):**
  - `L18-L20`: hardcode de `/tmp/run_vm_all_tests.sh`, `/tmp/qemu_serial.sock` e `192.168.1.2`.
  - `L82`: asserção extremamente frágil contra a string literal `"Total de Testes Executados: 226"` — qualquer adição/remoção de teste em `run_vm_all_tests.sh` quebra a validação ou obriga manter número mágico.
- **Antes / Depois:**
  ```python
  # ANTES (tests/lab/test_vm_matrix_validation.py:L82)
  self.assertIn("Total de Testes Executados: 226", output)

  # DEPOIS: emitir resumo estruturado JSON/key=value em run_vm_all_tests.sh
  # (ex.: TOTAL>=1 e FAILED==0) e parametrizar VM_HOST / SERIAL_SOCK via env.
  ```

#### 17. `tests/lab/validate_topology.sh` — Nota: **B**
- **Linhas:** `124` | **`rg -c` bruto:** `0` | **Casos reais:** `0` (checks imperativos em VM) | **No `run_local_tests.sh`/CI:** Não.
- **Tipo:** `VM-SCRIPT`.
- **O que exercita / cobre:** Valida topologia de rede dentro da VM (interfaces `wan`/`wan2`/`lan`, tabela de rotas, `mwan3`, e chamadas de status em `root/usr/sbin/equipe-dashboard-control`).
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Não roda em CI; não valida código de saída de todos os subcomandos `uci`/`ip` intermediários e assume nomes fixos de interface (`eth0`/`eth1`). Parametrizar nomes de interface e emitir exit code consolidado em qualquer divergência.

---

### 1C. Suítes Automatizadas de Teste (Arquivos 18–57)

#### 18. `tests/lab/test_interference_matrix.py` — Nota: **D**
- **Linhas:** `212` | **`rg -c` bruto:** `13` | **Casos reais:** `13` (`def test_01`..`test_13`) | **No `run_local_tests.sh`/CI:** Sim (`run_local_tests.sh` executa).
- **Tipo:** `COMPORTAMENTAL` (`L26-L68`, `L93-L209`: 11 casos via `RouterSandbox.run_control`) + **2 casos tautológicos/sem execução de produção** (`L70-L91`).
- **O que exercita / cobre:** Isolamento entre subsistemas no `equipe-dashboard-control`: ações `wan-save`, `mwan`, `mwan3-ensure`, `mwan-status-fast`, `device-save`, `starlink-active-wan-set`, `doctor-fix`, `ark-doctor`, `profile`, `wan-optimize-set`, `dns-turbo-status`, `system-hardware-auto-tune`, `wol-target-save`, cobrindo `root/usr/lib/ark/modules/{network,network_ipv6_mwan,devices,starlink,doctor,ezsetup,system,storage_wol}.sh` e `root/usr/sbin/ark-doctor`.
- **Pulados:** Nenhum.
- **Defeitos críticos (`L7-P0-30`):**
  1. **`tests/lab/test_interference_matrix.py:L70-L78` (`test_04_firewall_device_block_preserves_forwarding`) — Asserção tautológica impossível de falhar:** consulta `wan_networks = self.sandbox.uci_get("firewall.@zone[1].network")` (`L76`), que é **sempre `None`** em `RouterSandbox` (pois `test_harness.py:L586-L596` define apenas `firewall.@zone[0]` = `wan`), e então avalia `self.assertIn("wan", wan_networks if wan_networks else "wan")` (`L77`), literalmente `assertIn("wan", "wan")`. Mesmo que `device-save` destrua todo `/etc/config/firewall`, o teste continua verde.
  2. **`tests/lab/test_interference_matrix.py:L80-L91` (`test_05_qos_per_device_does_not_overwrite_main_sqm`) — Zero código de produção executado:** nunca invoca `run_control` nem qualquer script de `root/`; apenas grava chaves em `sqm` e `qos_equipe` via `self.sandbox.uci_set(...)` e verifica que o próprio `mock_uci` preservou `sqm`.
- **Antes / Depois (`L7-P0-30`):**
  ```python
  # ANTES (tests/lab/test_interference_matrix.py:L76-L91)
  wan_networks = self.sandbox.uci_get("firewall.@zone[1].network")
  self.assertIn("wan", wan_networks if wan_networks else "wan")
  # e test_05 apenas faz uci_set("qos_equipe...") sem chamar device-save!

  # DEPOIS: inicializar explicitamente firewall.@zone[0] (lan) e firewall.@zone[1] (wan)
  # no setUp/teste, remover o fallback `else "wan"` e chamar self.sandbox.run_control("device-save", ...)
  # em test_05 validando que sqm.wan1.* permanece inalterado após aplicar limite por dispositivo.
  ```

#### 19. `tests/test_amneziawg_and_mlo.py` — Nota: **A**
- **Linhas:** `105` | **`rg -c` bruto:** `3` | **Casos reais:** `3` (`test_01`..`test_03`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (`L27-L101`: `sh -n` em `L27-L32`; `run_control` em `L34-L101`).
- **O que exercita / cobre:** Sintaxe POSIX de `root/lib/netifd/proto/amneziawg.sh`, importação/status de cliente AmneziaWG (`wireguard-client-import`, `wireguard-client-status` em `root/usr/lib/ark/modules/vpn.sh`), e status/toggle Wi-Fi 7 MLO (`wifi-mlo-status`, `wifi-mlo-toggle` em `root/usr/lib/ark/modules/wifi.sh`).
- **Pulados:** Nenhum.
- **Lacunas / Antes / Depois:** `test_01` valida apenas `sh -n` (não exercita execução das funções `proto_amneziawg_setup`/`teardown` de `root/lib/netifd/proto/amneziawg.sh`); faltam cenários negativos para parâmetros AmneziaWG (`Jc`/`Jmin`/`Jmax`/`H1..H4`) malformados.
  ```text
  ANTES: apenas `sh -n` no proto script + caminho feliz de import.
  DEPOIS: adicionar execução simulada de proto_amneziawg_setup com mock `awg`/`ip` e testes negativos de validação Jc/Jmin/Jmax.
  ```

#### 20. `tests/test_asu_toggle.py` — Nota: **A**
- **Linhas:** `145` | **`rg -c` bruto:** `4` | **Casos reais:** `4` (`test_01`..`test_04`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (`L22-L58` via `run_control`) + `MISTO` (`L60-L142`: lê `overview.js` e executa `selfUpdatePanel` em `node`).
- **O que exercita / cobre:** `asu-check-status` e `asu-check-toggle` em `root/usr/lib/ark/modules/system.sh` (default, enable/disable, entrada inválida) e renderização do painel ASU no bundle `overview.js` (originado de `src/modules/system.js`).
- **Pulados:** 2 `skipTest` explícitos e corretos: `L67` (`Node.js não disponível`) e `L72` (`Bundle overview.js não encontrado`).
- **Observações / Antes / Depois:** `test_04` depende do bundle compilado `overview.js` (se `src/modules/system.js` mudar sem rebuild, o teste valida o artefato antigo). Importar/avaliar diretamente `src/modules/system.js` ou validar frescor do bundle antes do teste.

#### 21. `tests/test_audit_documentation.py` — Nota: **A**
- **Linhas:** `38` | **`rg -c` bruto:** `2` | **Casos reais:** `2` (`L15-L20`, `L22-L34`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (`L15-L34`: executa `scripts/generate_feature_audit_md.py` via subprocess e `importlib`, validando saída gerada em tempdir).
- **O que exercita / cobre:** Governança de geração de documentação em `scripts/generate_feature_audit_md.py` e proteção contra sobrescrita de `docs/FEATURE_AUDIT_AND_REBOOT.md` (não cobre `root/` nem `src/`).
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Escopo enxuto e limpo; nota A (não S) apenas por não testar a flag explícita `--overwrite` em caminho temporário para validar o caminho positivo de geração CLI.

#### 22. `tests/test_audit_wave1_wave2.py` — Nota: **C**
- **Linhas:** `294` | **`rg -c` bruto:** `7` (2 falsos positivos) | **Casos reais:** `5` (`L135-L290`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` (`L135-L177` comportamental; `L179-L209` misto; `L211-L218` trecho sintético copiado; `L220-L283` shellcheck filtrado; `L285-L290` grep-estático puro em `led.sh`).
- **O que exercita / cobre:** `ark_mesh_export` (`root/usr/lib/ark/modules/network.sh`), whitelist `adblock.sh` (`root/usr/lib/ark/modules/adblock.sh`), sintaxe/check em `root/usr/lib/ark/**/*.sh` e ordem de detecção em `root/usr/lib/ark/led.sh`.
- **Pulados:** Nenhum.
- **Defeitos críticos (`L7-P1-32`):**
  1. **`tests/test_audit_wave1_wave2.py:L247-L256` (`test_shellcheck_zero_errors_on_root_and_no_sc2221_sc2222`) — Nome enganoso oculta alertas ShellCheck:** invoca `shellcheck -s sh -i SC1072,SC1073,SC1087,SC2045,SC2144,SC3028`. Pela documentação oficial do ShellCheck (`shellcheck.1.md:L46-L51`), `-i` / `--include` restringe o analisador **exclusivamente** aos 6 códigos listados — suprimindo dezenas de códigos de erro de sintaxe, bashismos (`SC3001`–`SC3060` exceto `SC3028`), quoting (`SC2086`) e até os próprios `SC2221`/`SC2222` (que só são verificados por um check textual parcial separado).
  2. **`tests/test_audit_wave1_wave2.py:L211-L218` (`test_reboot_prepare_token_without_random_or_urandom`) — Código copiado em vez de produção:** executa uma string inline contendo a lógica de geração de token em vez de carregar e invocar a função real de `root/usr/lib/ark/modules/devices.sh` (`reboot-prepare`).
  3. **`L285-L290`:** `test_white_internet_led_precedes_generic_internet` é 100% grep de índice de string em `led.sh`.
- **Antes / Depois (`L7-P1-32`):**
  ```python
  # ANTES (tests/test_audit_wave1_wave2.py:L211-L218, L247-L256)
  # 1) roda snippet copiado de token ao invés de devices.sh
  # 2) shellcheck -s sh -i SC1072,SC1073,SC1087,SC2045,SC2144,SC3028 ...

  # DEPOIS:
  # 1) invocar `self.sb.run_control("reboot-prepare")` com /dev/urandom indisponível no mock;
  # 2) rodar `shellcheck -s sh -S error` (e `-S warning` com lista curta e justificada de `-e`,
  #    nunca `-i` com apenas 6 códigos) sobre todo root/.
  ```

#### 23. `tests/test_audit_wave3.py` — Nota: **C**
- **Linhas:** `203` | **`rg -c` bruto:** `5` | **Casos reais:** `5` (`L76-L199`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `GREP-ESTÁTICO` em 3/5 casos (`L76-L89`, `L130-L139`, `L141-L153`), `COMPORTAMENTAL` em 1/5 (`L91-L128`), `MISTO` em 1/5 (`L155-L199`).
- **O que exercita / cobre:** `ark_http_download_strict` / flags TLS em `root/usr/lib/ark/common.sh` e `root/usr/lib/ark/modules/{devices,ezsetup,speedify,system}.sh` + `starlink-telemetry-mailer` + `init.d/starlink-telemetry`, ausência de `prompt(` em `src/`, limpeza de `overview_v2` no `Makefile`, unificação e orçamento `< 60 KB` de `ark-theme.js`/`cascade.css`/`mobile.css`/`footer.ut`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):**
  - `L130-L139` (`test_aud007_no_blocking_prompt_in_frontend`): busca apenas `prompt(`, **deixando passar `alert(` e `confirm(`** igualmente proibidos pela regra de governança do SPA (`10-spec-driven-governance.md`).
  - `L76-L89`: grep textual contra flags `-k`/`--insecure` pode ser contornado por variável ou concatenação.
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_audit_wave3.py:L134): regex apenas para \bprompt\s*\(
  # DEPOIS: verificar \b(alert|confirm|prompt)\s*\( (excluindo comentários/strings) em src/ e ark-theme.js.
  ```

#### 24. `tests/test_card_accordions.mjs` — Nota: **B**
- **Linhas:** `466` | **`rg -c` bruto:** `5` (falsos positivos em `.test(`/`init(`) | **Casos reais:** `13` blocos numerados (Test 1..13) | **No `run_local_tests.sh`/CI:** Sim (`node tests/test_card_accordions.mjs`).
- **Tipo:** `MISTO` — Tests 1–2 (`L18-L62`) são `GREP-ESTÁTICO` em `overview.js` e `cascade.css`; Tests 3–13 (`L240-L466`) são `COMPORTAMENTAL` sobre `setupCardAccordion` extraído de `src/core/helpers.js` com mock DOM/localStorage/cookie/UCI.
- **O que exercita / cobre:** `src/core/helpers.js` (`setupCardAccordion`, `readCardCookie`, persistência `localStorage` + fallback cookie + UCI), registros de cards em `overview.js` e classes CSS em `root/www/luci-static/ark/cascade.css`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):**
  - Usa script imperativo top-level sem `node:test` (`test()`/`it()`), ficando invisível a descoberta automática (`node --test`) e interrompendo no primeiro `assert` que falhar sem relatório por caso.
  - Testa contra DOM sintético manual (`L70-L235`) e grep contra o bundle `overview.js` em vez de importar módulos ES/CJS limpos.
- **Antes / Depois:**
  ```js
  // ANTES (tests/test_card_accordions.mjs): bloco imperativo top-level com assert direto
  // DEPOIS: estruturar com `import test from 'node:test'` (Node 22 nativo já usado em lint.yml)
  // com 13 subtestes isolados reportados individualmente.
  ```

#### 25. `tests/test_device_stations.py` — Nota: **C**
- **Linhas:** `174` | **`rg -c` bruto:** `8` (4 falsos positivos) | **Casos reais:** `4` (`test_01`..`test_04`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (`L14-L25`, `L104-L140`) + `MISTO` (`L142-L171`) + **MOCK DISFARÇADO EM PRODUÇÃO** (`L27-L102`).
- **O que exercita / cobre:** `device-stations` (`root/usr/lib/ark/modules/devices.sh`), topologia Wi-Fi LAN/Guest (`src/core/helpers.js` + `devices.sh`) e descoberta IPv6-only SLAAC com `ark-doctor` (`root/usr/sbin/ark-doctor`, `root/usr/lib/ark/modules/doctor.sh`).
- **Pulados:** Nenhum.
- **Defeito crítico (`L7-P1-33`):**
  - **`tests/test_device_stations.py:L27-L102` (`test_02_device_stations_mock_file`) + `root/usr/lib/ark/modules/devices.sh:L93-L99`:** o código de produção em `devices.sh:L93-L99` contém um backdoor de teste **incondicional** (sem checar `ARK_ROOT` nem modo de teste): se `/tmp/ark_mock_stations.json` existir no roteador real, `device-stations` simplesmente faz `cat /tmp/ark_mock_stations.json` e retorna `0`! `test_02` grava um JSON nesse arquivo e valida que `device-stations` devolveu exatamente o JSON gravado — **exercitando 0 linhas da lógica real de parsing** (`iw station dump`, `hostapd`, tabela ARP, DHCP leases, `ip -6 neigh`).
- **Antes / Depois (`L7-P1-33`):**
  ```sh
  # ANTES (root/usr/lib/ark/modules/devices.sh:L93-L99)
  if [ -f "${ARK_ROOT:-}/tmp/ark_mock_stations.json" ]; then
      cat "${ARK_ROOT:-}/tmp/ark_mock_stations.json"; return 0
  fi

  # DEPOIS: remover o bypass de arquivo mock em produção (ou exigir explicitamente ARK_ROOT não-vazio)
  # e em test_device_stations.py mockar `iw`, `ip neigh`, `/tmp/dhcp.leases` e `ubus` no RouterSandbox
  # para testar o parser real de estações Wi-Fi e cabeadas.
  ```

#### 26. `tests/test_dns_optimization.py` — Nota: **B**
- **Linhas:** `273` | **`rg -c` bruto:** `7` | **Casos reais:** `7` (`test_01`..`test_07`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` em 5/7 (`L48-L145`, `L165-L269`) + `GREP-ESTÁTICO` em 2/7 (`L26-L46`, `L147-L163`).
- **O que exercita / cobre:** `dns-turbo-save`, `dns-turbo-benchmark` (`root/usr/lib/ark/modules/system.sh`), auditoria/cura DNS no `ark-doctor` (`root/usr/lib/ark/modules/doctor.sh`), template YAML AdGuard (`root/usr/lib/ark/modules/adblock.sh`) e `sync_adguard_ipv6` (`root/usr/lib/ark/common.sh`).
- **Pulados:** Nenhum.
- **Defeito (`L7-P2-30`):**
  - **`tests/test_dns_optimization.py:L147-L163` (`test_05_sync_adguard_ipv6_keeps_upstream_dns_encrypted`):** constrói uma fixture completa de `adguardhome.yaml` em disco e **nunca chama `sync_adguard_ipv6`** sobre ela — em vez disso, apenas abre `common.sh` e faz `assertIn` textual!
  - `L26-L46` (`test_01`): grep-estático puro em `adblock.sh`.
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_dns_optimization.py:L147-L163): grava fixture YAML mas só faz grep em common.sh
  # DEPOIS: executar `self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; sync_adguard_ipv6')`
  # contra o adguardhome.yaml da sandbox e inspecionar o YAML resultante (sem upstream plaintext).
  ```

#### 27. `tests/test_doctor_safety.py` — Nota: **S**
- **Linhas:** `239` | **`rg -c` bruto:** `28` (6 falsos positivos em `audit(`/`edit(`) | **Casos reais:** `22` (`L38-L235`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (22/22 casos executam `ark-doctor`, `equipe-dashboard-control`, `ark-web-watchdog`, `init.d/ark-firewall-guard`, `common.sh` locks, `sqm.sh` e `ezsetup.sh` em `RouterSandbox`).
- **O que exercita / cobre:** Segurança somente-leitura do `ark-doctor`, bloqueio de flags `--auto` para reparos, coalescing de rajadas, proteção contra clock futuro, não-execução de wrappers `iptables` sob `fw4`, contagem de severidades, limpeza low-flash segura, locks de mutação (`ark_acquire_mutation_lock`, PID vivo vs morto, sinal TERM, liberação preservando outro dono), verificação de permissão de escrita em executáveis, `root/usr/sbin/ark-web-watchdog`, `root/etc/init.d/ark-firewall-guard`, `feature-toggle` inválido e `sqm` disable/stop failure.
- **Pulados:** Nenhum.
- **Mocks disfarçados / fraquezas:** Nenhum defeito relevante; referência de qualidade comportamental na suíte (observação única: herda o monkey-patch de `test_harness.py`).

#### 28. `tests/test_feature_remove_failures.py` — Nota: **B**
- **Linhas:** `67` | **`rg -c` bruto:** `0` | **Casos reais:** `4` cenários imperativos em `main()` (`L15-L64`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (executa a função `ark_remove_packages` extraída de `root/usr/lib/ark/modules/ezsetup.sh` em `/bin/sh` com stubs `opkg`/`apk`).
- **O que exercita / cobre:** `ark_remove_packages` em `root/usr/lib/ark/modules/ezsetup.sh` (falha de remoção, sucesso parcial, remoção limpa, `apk` vs `opkg`).
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):**
  - `L11-L13`: extrai o corpo da função via fatiamento frágil de string (`ezsetup.split("ark_remove_packages() {")` + `.split("\n}\n")`) em vez de dar `. "$ARK_LIB_DIR/modules/ezsetup.sh"` no sandbox.
  - `0` métodos `def test_` (usa `main()` + `assert`), invisível ao `unittest discover` / `pytest`.
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_feature_remove_failures.py:L11-L13): recorte por string de ezsetup.sh em main()
  # DEPOIS: converter para unittest.TestCase e fazer source de common.sh + ezsetup.sh no RouterSandbox.
  ```

#### 29. `tests/test_firewall_engine.py` — Nota: **B**
- **Linhas:** `438` | **`rg -c` bruto:** `14` | **Casos reais:** `14` (`test_01`..`test_14`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — majoritariamente `COMPORTAMENTAL` (`L23-L433` executam `ark-doctor`, `sync-ipv6-firewall`, `upnp-save`, `upnp-status`, `nat-status`, `nat-fullcone-set`, `nat-stun-probe`, `fw4-upnp-resync.sh`), com asserts parciais estáticos/existência (`L69-L75`, `L233`) e 1 caso incompleto (`L130-L165`).
- **O que exercita / cobre:** `ark_firewall_engine`, `is_fw4`, `is_fw3` (`root/usr/lib/ark/common.sh`), `root/usr/lib/ark/fw4-upnp-resync.sh`, `root/usr/lib/ark/modules/{doctor,network,system,ezsetup}.sh`, existência de `root/etc/hotplug.d/iface/55-ark-upnp-resync`.
- **Pulados:** Nenhum explícito, mas há guarda condicional silenciosa em `L69-L75`.
- **Defeitos (`L7-P2-30`):**
  1. **`tests/test_firewall_engine.py:L130-L165` (`test_07_upnp_settings_save_and_leases_lifecycle`):** a docstring promete testar `upnp-delete-lease` e `upnp-clear-leases`, mas o corpo do teste **nunca invoca nenhuma das duas ações** (só chama `upnp-save` e `upnp-status`).
  2. **`L69-L75` (`test_03`):** `if os.path.isdir(ark_dir):` pula silenciosamente as asserções sobre arquivos nft gerados caso o diretório não tenha sido criado.
  3. **`L233`:** `self.assertTrue(os.path.isfile(... "55-ark-upnp-resync"))` só verifica se o arquivo existe, nunca executa o hotplug `55-ark-upnp-resync`.
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_firewall_engine.py:L69-L75, L130-L165, L233)
  if os.path.isdir(ark_dir): ...
  # test_07 não chama upnp-delete-lease / upnp-clear-leases
  # DEPOIS: exigir assertTrue(os.path.isdir(ark_dir)) quando aplicável, invocar
  # upnp-delete-lease e upnp-clear-leases em test_07 e executar 55-ark-upnp-resync no sandbox.
  ```

#### 30. `tests/test_fw3_1907_parity.py` — Nota: **A**
- **Linhas:** `210` | **`rg -c` bruto:** `5` | **Casos reais:** `5` (`test_01`..`test_05`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` (5/5 executam shell real em `RouterSandbox`, mas `test_03:L117` apenas checa presença textual de `fw3-resync.sh` sem executá-lo).
- **O que exercita / cobre:** `ark_archive_1907_distfeeds` (`common.sh`), limites por dispositivo e prioridade mangle/DSCP/CONNMARK em `fw3` (`root/usr/lib/ark/modules/devices.sh`), offload híbrido `fw3`/QSDK ECM (`root/usr/lib/ark/hw-tune.sh`), e `ark-pppoe-padt` POSIX sem `ucode`/`python3` (`root/usr/sbin/ark-pppoe-padt`).
- **Pulados:** Nenhum.
- **Lacuna / Antes / Depois:** `L117` apenas lê/valida existência de `root/usr/lib/ark/fw3-resync.sh` sem executá-lo sob mock `iptables` — deixando `fw3-resync.sh` com 0 execução comportamental em toda a suíte. Adicionar caso que execute `/bin/sh root/usr/lib/ark/fw3-resync.sh` em `RouterSandbox` verificando os comandos emitidos ao wrapper `iptables`.

#### 31. `tests/test_hardware_tune.py` — Nota: **C**
- **Linhas:** `1710` | **`rg -c` bruto:** `37` (2 falsos positivos) | **Casos reais:** `35` (`test_01`..`test_34`, incluindo dois `test_12_*`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 33 casos comportamentais via `RouterSandbox` (cobrindo `hw-tune.sh`, `init.d/ark-hardware-tune`, `hotplug.d/iface/05-ark-pppoe-babyjumbo`, `98-ark-hardware-tune`, `hotplug.d/net/90-ark-rps-tune`, `sqm.sh`, `wifi.sh`, `network.sh`, `system_hardware_leds.sh`, `ark-doctor`) + **1 caso 100% tautológico** (`L141-L165`) + **1 caso 100% grep-estático** (`L167-L188`).
- **O que exercita / cobre:** `root/usr/lib/ark/hw-tune.sh`, `root/etc/init.d/ark-hardware-tune`, `root/etc/hotplug.d/iface/{05-ark-pppoe-babyjumbo,98-ark-hardware-tune}`, `root/etc/hotplug.d/net/90-ark-rps-tune`, ações `system-hardware-info`, `system-hardware-auto-tune`, `system-hardware-sqm-audit`, `sqm-*`, `wifi-wed-toggle`, `wan-optimize-set`, `profile`, `ark-doctor`.
- **Pulados:** Nenhum.
- **Defeitos críticos:**
  1. **`L7-P0-33` (`tests/test_hardware_tune.py:L141-L165`, `test_07_rps_mask_calculation_for_all_cores`) — Teste 100% tautológico:** faz `import subprocess` (`L143`), verifica apenas `os.path.isfile(tune_script)` (`L145`), e **nunca chama `ark-hardware-tune` nem `ark_calculate_rps_mask`**! Implementa a fórmula em Python nas linhas `L161-L164` e compara Python com o próprio dicionário Python.
  2. **`L7-P0-32` (`L389-L480`) — Data race em `os.environ["ARK_TEST_ARCH"]`:** muta `os.environ` global do processo sob o `ThreadPoolExecutor(8)` de `test_harness.py`, podendo contaminar outros testes em paralelo.
  3. **`L167-L188` (`test_08`):** 100% grep-estático sobre `ark-hardware-tune` e `hw-tune.sh`.
  4. **`L7-P2-30` (`L1649-L1650`):** testa que `98-ark-hardware-tune` ignora `guest` apenas validando `returncode == 0`, sem spy que comprove que `ark-hardware-tune` não foi invocado.
- **Antes / Depois (`L7-P0-33`):**
  ```python
  # ANTES (tests/test_hardware_tune.py:L160-L165)
  for cores, exp_mask in expected_masks.items():
      calc_mask = pfx + ("f" * full_f)
      self.assertEqual(calc_mask, exp_mask)

  # DEPOIS: invocar a função real do shell no RouterSandbox:
  res = self.sb.run_sh(f'. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_cpu_mask {cores}')
  self.assertEqual(res.stdout.strip(), exp_mask)
  # E passar ARK_TEST_ARCH via argumento `env=` do subprocesso, nunca mutando os.environ global.
  ```

#### 32. `tests/test_installer_ipk_qsdk.py` — Nota: **A**
- **Linhas:** `369` | **`rg -c` bruto:** `6` | **Casos reais:** `6` (`test_01`..`test_06`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 5/6 comportamentais (`L162-L341`: executam `scripts/install-router.sh` e `ark_install_package_file` em `ezsetup.sh`) + 1/6 grep-estático de documentação (`L343-L365`).
- **O que exercita / cobre:** `scripts/install-router.sh` (fallback extração atômica `.ipk`, preservação de configs, `postinst`, proteção MIPS 19.07 distfeeds, fail-closed em payload `adbd` inválido), `ark_install_package_file` em `root/usr/lib/ark/modules/ezsetup.sh`, referências a `ark-netwatch`/`equipe-dashboard-control`.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Excelente cobertura de regressões do instalador QSDK/IPK; `test_06` (`L343-L365`) é grep de READMEs e não cobre caminho `apk` (OpenWrt 25.12) do `install-router.sh` — adicionar caso comportamental de instalação/rollback via `apk`.

#### 33. `tests/test_led_hal.py` — Nota: **A**
- **Linhas:** `355` | **`rg -c` bruto:** `10` | **Casos reais:** `10` (`test_01`..`test_10`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (10/10 executam `run_control` e daemons shell `ark-port-ledd` / `ark-rainbowd` em sysfs sintético).
- **O que exercita / cobre:** `root/usr/lib/ark/led.sh`, `root/usr/lib/ark/modules/system_hardware_leds.sh`, `root/usr/lib/ark/modules/system.sh`, `root/usr/sbin/ark-port-ledd`, `root/usr/sbin/ark-rainbowd`, `root/etc/init.d/{ark-port-ledd,ark-rainbowd}` via ações `get-led-hardware-info`, `led-detect-topology`, `led-calibrate-curves`, `set-led-effect`, `set-led-preset`, `set-led-rgb-color`, `set-led-speed`.
- **Pulados:** Nenhum.
- **Lacunas / Antes / Depois:** Não exercita `root/usr/lib/ark/ark-rainbowd.uc` (backend ucode de LEDs, 0 referências na suíte inteira) e depende de hooks de teste (`ARK_TEST_LED_ONE_SHOT`) nos daemons shell. Adicionar cenário que valide `ark-rainbowd.uc` (quando `ucode` disponível, ou syntax/exec em sandbox).

#### 34. `tests/test_led_service_lifecycle.py` — Nota: **S**
- **Linhas:** `42` | **`rg -c` bruto:** `1` | **Casos reais:** `1` (`L15-L38`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (executa ambos `root/etc/init.d/ark-port-ledd` e `root/etc/init.d/ark-rainbowd` sob stub `rc.common` + armadilha `killall`/`pkill` que envia `SIGTERM` ao `$PPID`).
- **O que exercita / cobre:** `stop_service` em `root/etc/init.d/ark-port-ledd` e `root/etc/init.d/ark-rainbowd` (regressão real do Acer W6x onde `killall` encerrava o próprio shell antes de `procd_kill`).
- **Pulados:** Nenhum.
- **Observações:** Teste cirúrgico, rápido, determinístico e sem falsos positivos.

#### 35. `tests/test_lite_vs_full_scenarios.py` — Nota: **B**
- **Linhas:** `381` | **`rg -c` bruto:** `4` | **Casos reais:** `4` (`test_01`..`test_04`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (`L39-L51` via `run_control`; `L53-L378` renderiza `overview.js` em `node` simulando perfis Full e Lite).
- **O que exercita / cobre:** `profile` (`ezsetup.sh`), `wan-optimize-status` (`network.sh`) e renderização Full vs Lite do SPA (`overview.js`, cobrindo `speedifyCard` e `adblockCard`).
- **Pulados:** 2 `skipTest` explícitos e corretos: `L57` e `L235` (`Node.js não encontrado no ambiente`).
- **Defeito (`L7-P2-30`):**
  - **`tests/test_lite_vs_full_scenarios.py:L46-L51` (`test_02_backend_features_dispatch`):** a docstring e o nome afirmam testar o dispatch de `features`, mas a linha `L48` chama `self.sb.run_control("wan-optimize-status", "iface=wan2")` em vez de `"features"`!
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_lite_vs_full_scenarios.py:L46-L51)
  def test_02_backend_features_dispatch(self):
      res = self.sb.run_control("wan-optimize-status", "iface=wan2")

  # DEPOIS: chamar `self.sb.run_control("features")` validando diferença real entre perfil lite e full.
  ```

#### 36. `tests/test_loop_prevention.py` — Nota: **C**
- **Linhas:** `133` | **`rg -c` bruto:** `6` | **Casos reais:** `6` (`test_01`..`test_06`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `GREP-ESTÁTICO` (**6/6 casos — 100% leitura de arquivos e `assertIn`/regex**, nenhuma execução de código).
- **O que exercita / cobre (apenas estaticamente):** `root/usr/lib/ark/qos-ingress.sh`, `root/usr/share/ucode/luci/template/themes/ark/header.ut`, `src/core/formatters.js`, `src/core/i18n/loader.js`, `root/usr/lib/ark/modules/{network_ipv6_mwan,adblock,system}.sh`, `root/usr/lib/ark/common.sh`, `root/www/luci-static/ark/{mobile.css,ark-theme.js}`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):** 100% acoplado a substrings literais do código-fonte — não executa `qos-ingress.sh`, `mwan3` counting nem a máquina de estados de modal do tema; qualquer refatoração equivalente quebra o teste enquanto bugs semânticos passam despercebidos.
- **Antes / Depois:**
  ```text
  ANTES: 6 métodos usando apenas Path.read_text() + assertIn().
  DEPOIS: manter apenas invariantes estruturais estritamente estáticos (ex.: ausência de `table netdev`)
  e migrar contagem de WANs mwan3, circuit breaker AdGuard e estado de modais para testes comportamentais.
  ```

#### 37. `tests/test_md_review_report.py` — Nota: **C**
- **Linhas:** `56` | **`rg -c` bruto:** `3` | **Casos reais:** `3` (`L21-L52`) | **No `run_local_tests.sh`/CI:** **Não (órfão fora do runner)**.
- **Tipo:** `GREP-ESTÁTICO` (**3/3 casos — 100% leitura de documento Markdown** `docs/REVISAO_CRITICA_DOCS_MD.md`).
- **O que exercita / cobre:** Apenas existência, tamanho e títulos obrigatórios em `docs/REVISAO_CRITICA_DOCS_MD.md` (0 arquivos de `root/` ou `src/`).
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):** Suíte pontual de documentação esquecida fora de `run_local_tests.sh`; valida apenas presença de seções em um relatório estático histórico.
- **Antes / Depois:** Integrar em `test_audit_documentation.py` (se ainda relevante como invariante) ou remover se era validação transitória de entrega antiga.

#### 38. `tests/test_multicore_optimization.py` — Nota: **A**
- **Linhas:** `187` | **`rg -c` bruto:** `14` (3 falsos positivos) | **Casos reais:** `11` (`L32-L182`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (11/11 executam `serialized-job.sh`, `equipe-dashboard-control` fast-path e `ark-doctor` com contenção real de processos paralelos).
- **O que exercita / cobre:** `root/usr/lib/ark/serialized-job.sh` (coalescing, limpeza de lock em erro/TERM, proteção contra roubo de lock com filhos ativos), `root/usr/sbin/equipe-dashboard-control` (cache quente sem carregar módulos, classificador readonly, TTL expirado/futuro, escrita concorrente atômica de cache), `root/usr/sbin/ark-doctor`, `root/usr/lib/ark/common.sh` e `root/usr/lib/ark/modules/devices.sh`.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** `L168` recorta função de cache via fatiamento de string; `L161-L162` (`test_station_mock_is_not_hidden_by_cache`) valida que o backdoor `/tmp/ark_mock_stations.json` (`L7-P1-33`) ignora cache — após remover o backdoor de produção, atualizar esse caso para testar invalidação legítima por alteração de estado real.

#### 39. `tests/test_multiwan_speedtest_prompt.py` — Nota: **A**
- **Linhas:** `196` | **`rg -c` bruto:** `8` (7 falsos positivos em `test(`/`edit(`) | **Casos reais:** `1` (`L16-L193`, cobrindo 3 fluxos JS internos) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (carrega `overview.js` em `node` com mock DOM e exercita `openFastCom` para 1 WAN ativa, 2+ WANs ativas e seleção interativa).
- **O que exercita / cobre:** Fluxo `openFastCom` / `promptSelectWanForSpeedtest` / `showEmbedSpeedtest` (originado em `src/modules/speedtest.js`, carregado via bundle `overview.js`).
- **Pulados:** Nenhum (se `node` faltar, falha com erro de execução em vez de `skipTest` explícito).
- **Observações / Antes / Depois:** Quebrar os 3 fluxos em 3 `def test_*` independentes e importar diretamente `src/modules/speedtest.js` em vez de depender exclusivamente do bundle compilado `overview.js`.

#### 40. `tests/test_netwatch.py` — Nota: **B**
- **Linhas:** `1155` | **`rg -c` bruto:** `27` (8 falsos positivos) | **Casos reais:** `19` (`test_01`..`test_19`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 18 casos comportamentais/mistos (executando `netwatch.sh`, `ark-netwatchd` em modo fallback POSIX `ARK_NETWATCH_FORCE_SH=1`, `ark-doctor`, `wan-optimize-set` e funções JS em `node`) + `test_19` (`L1113-L1151`) apenas grep-estático sobre `ark-netwatchd.uc` (nunca executa o daemon ucode).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/netwatch.sh`, `root/usr/sbin/ark-netwatchd`, `root/etc/init.d/ark-netwatch` (referência), `root/usr/lib/ark/validation.sh`, `root/usr/lib/ark/common.sh`, `root/usr/sbin/ark-doctor`, `src/modules/netwatch.js`, `src/core/formatters.js` e grep em `root/usr/lib/ark/ark-netwatchd.uc`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P1-34`, `L7-P2-31`):**
  - `L1113-L1151` (`test_19`): nunca executa `root/usr/lib/ark/ark-netwatchd.uc` em `ucode` — valida apenas o fallback POSIX e strings no `.uc`.
  - `L396-L400` e `L625-L627`: extrai trechos de `src/modules/netwatch.js` por fatiamento frágil de string (`.index()`/`.split()`).
  - Depende do hook de produção `${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh` em `root/usr/lib/ark/modules/netwatch.sh` (similar a `L7-P1-33`; ao menos em `netwatch.sh` usa `ARK_ROOT`, mas deve exigir `[ -n "$ARK_ROOT" ]`).
- **Antes / Depois:** Restringir `ark_netwatch_mock_env.sh` estritamente a `[ -n "${ARK_ROOT:-}" ]`, adicionar execução condicional de `ark-netwatchd.uc` quando `ucode` estiver presente (ou em CI Docker OpenWrt) e exportar funções puras de `src/modules/netwatch.js` sem fatiamento por string.

#### 41. `tests/test_offline_review.py` — Nota: **S**
- **Linhas:** `123` | **`rg -c` bruto:** `4` | **Casos reais:** `4` (`L40-L119`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (4/4 criam repositórios Git temporários reais, injetam regressões reais — segredos, `overview_v2`, `prompt(`, TLS inseguro, Jool — e executam `scripts/offline-review.sh` e `shellcheck -s sh` nos hooks `.githooks/{pre-commit,pre-push}`).
- **O que exercita / cobre:** `scripts/offline-review.sh`, `.githooks/pre-commit`, `.githooks/pre-push` e verificação de tema em `root/usr/share/ucode/luci/template/themes/ark/footer.ut` (não cobre runtime do roteador em `root/`).
- **Pulados:** Nenhum.
- **Observações:** Suíte de alta qualidade, isolada e sem falsos positivos.

#### 42. `tests/test_port_topology_remap.py` — Nota: **B** *(qualidade interna **A**, rebaixada a **B** por estar órfã fora do CI/runner — `L7-P0-35`)*
- **Linhas:** `831` | **`rg -c` bruto:** `23` (12 falsos positivos em `.split(`/`init(`) | **Casos reais:** `11` (`test_01`..`test_11`, `L61-L826`) | **No `run_local_tests.sh`/CI:** **NÃO (ÓRFÃ — `L7-P0-35`)**.
- **Tipo:** `COMPORTAMENTAL` (11/11 executam `system-hardware-info`, `system-network-mode-set`, `wan-save` em `RouterSandbox` com sysfs DSA, swconfig, multi-NIC, Linux 6.6 `lower_eth0`, PPPoE+VLAN100+MAC clonado, `all_lan` e guardas anti-lockout).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/port_topology.sh` (é a **única** suíte comportamental do repositório para `port_topology.sh`!), `root/usr/lib/ark/modules/network.sh`, `root/usr/lib/ark/modules/system_hardware_leds.sh`, `root/usr/lib/ark/modules/sqm.sh`, `root/usr/lib/ark/hw-tune.sh`, `root/usr/lib/ark/common.sh`.
- **Pulados:** Nenhum (executada nesta auditoria: `11 tests in 14.768s — OK`).
- **Defeito crítico (`L7-P0-35`):**
  - Apesar de ser uma das melhores suítes do projeto (831 linhas, 11 testes comportamentais end-to-end cobrindo risco alto de lockout em remapeamento de porta WAN1), **não está listada em `tests/run_local_tests.sh`** nem em `.github/workflows/lint.yml` — qualquer regressão em `port_topology.sh` passa 100% invisível no runner padrão!
- **Antes / Depois (`L7-P0-35`):**
  ```sh
  # ANTES (tests/run_local_tests.sh): omite tests/test_port_topology_remap.py
  # DEPOIS: incluir `tests/test_port_topology_remap.py` na lista obrigatória de suítes
  # executadas em tests/run_local_tests.sh (e verificar descoberta automática de tests/test_*.py
  # para impedir novas suítes órfãs no futuro).
  ```

#### 43. `tests/test_post_upgrade_safeguards.py` — Nota: **A**
- **Linhas:** `273` | **`rg -c` bruto:** `7` | **Casos reais:** `7` (`test_01`..`test_07`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (7/7 via `RouterSandbox.run_control`: `post-upgrade-hygiene`, `feature-enforce-policies`, `ark-doctor`, `sqm-toggle`, `upnp-toggle`).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/ezsetup.sh`, `root/usr/lib/ark/common.sh`, `root/usr/lib/ark/modules/sqm.sh`, `root/usr/lib/ark/modules/system.sh`, `root/usr/sbin/ark-doctor` (drift de política após sysupgrade, limpeza de controlador Lua órfão em ucode puro, circuit breaker AdGuardHome, limpeza seletiva de `.apk-new`/resíduos `opkg`, preservação de serviços ativos e de `sqm-toggle`).
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Suíte sólida; adicionar teste de concorrência real com `ark_mutation.lock` ativo durante `post-upgrade-hygiene` (sem apenas simular arquivo estático).

#### 44. `tests/test_qos_benchmark.py` — Nota: **S**
- **Linhas:** `177` | **`rg -c` bruto:** `13` | **Casos reais:** `13` (`L17-L173`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (13/13 exercitam diretamente funções e coletor de `scripts/qos_benchmark.py` com fixtures temporárias e mocks de subprocesso/EOF).
- **O que exercita / cobre:** `scripts/qos_benchmark.py` (parsing de telemetria qdisc/HFSC/CAKE, contagem de perda, CPU guest/softnet, atomicidade JSON, rejeição de injeção shell em interface/label, truncamento em interrupção, `networkQuality` exit 0 com erro no corpo, encerramento de carga ao perder monitor e EOF SSH inesperado). Não cobre `root/` nem `src/`.
- **Pulados:** Nenhum.
- **Observações:** Excelente cobertura de regressões e casos de borda do coletor local.

#### 45. `tests/test_qos_ingress.py` — Nota: **S**
- **Linhas:** `100` | **`rg -c` bruto:** `7` | **Casos reais:** `7` (`L36-L96`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (7/7 carregam `root/usr/lib/ark/qos-ingress.sh` em `RouterSandbox` com spy `tc` gravando comandos e flag `SILENT`).
- **O que exercita / cobre:** `ark_qos_ingress_policy` em `root/usr/lib/ark/qos-ingress.sh` (ordem sanitização antes de `ctinfo` sem clobber de mark/ECN, degradação sem `act_ctinfo`/`act_pedit`/`act_csum`, falha parcial por família IPv4/IPv6, falha de guarda, guarda HFSC `55:2`, idempotência de limpeza de prefs próprias e flag `SILENT`).
- **Pulados:** Nenhum.
- **Observações:** Referência de teste unitário Shell bem desenhado com fronteira clara.

#### 46. `tests/test_qos_package_deps.py` — Nota: **S**
- **Linhas:** `78` | **`rg -c` bruto:** `13` (6 falsos positivos em `exit(`/outros) | **Casos reais:** `7` (`L15-L74`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (7/7 executam `scripts/qos_package_deps.py` e validam paridade com `Makefile` para variantes Lite/Full, `opkg` e `apk`).
- **O que exercita / cobre:** `scripts/qos_package_deps.py` e `Makefile` (0 arquivos de runtime em `root/` ou `src/`).
- **Pulados:** Nenhum.
- **Observações:** Conciso, claro e com testes negativos (`ValueError` para flags inválidas / injeção `'1;echo'`).

#### 47. `tests/test_qos_resources.py` — Nota: **S**
- **Linhas:** `394` | **`rg -c` bruto:** `25` | **Casos reais:** `25` (`L34-L390`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (25/25 executam funções reais de `qos-resources.sh`, `common.sh` e `sqm.sh` em `RouterSandbox`).
- **O que exercita / cobre:** `root/usr/lib/ark/qos-resources.sh`, `root/usr/lib/ark/common.sh` e `root/usr/lib/ark/modules/sqm.sh` (orçamento de memória CAKE single/multi-WAN, fallback RAM inválida, reserva multi-queue/promovida, rebalanceamento preservando opções externas, detecção `kmod-sched-ctinfo`/`cake_mq.ko`, limiares `ark_sqm_ifb_cake_mq_min_kbps`, cutoff `diffserv` por arquitetura/núcleos e modos `auto`/`turbo`/`full`).
- **Pulados:** Nenhum.
- **Observações:** Alta densidade comportamental e isolamento limpo.

#### 48. `tests/test_qsdk_t7_bootloop_guards.py` — Nota: **B**
- **Linhas:** `491` | **`rg -c` bruto:** `7` | **Casos reais:** `7` (`test_01`..`test_07`, `L111-L487`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (7/7 executam scripts reais de hotplug, `uci-defaults`, `init.d`, `equipe-dashboard-control` e `install-router.sh` em `RouterSandbox`).
- **O que exercita / cobre:** `root/etc/hotplug.d/net/{98-ark-mlo-bridge,90-ark-rps-tune}`, `root/etc/hotplug.d/iface/98-ark-hardware-tune`, `root/etc/init.d/ark-hardware-tune`, `root/usr/lib/ark/hw-tune.sh`, `root/etc/uci-defaults/{99-ark-router-wifi,99-ark-router-dhcp-sanitize}`, `root/usr/lib/ark/modules/{ezsetup,doctor,wifi,network}.sh`, `root/usr/lib/ark/common.sh` e `scripts/install-router.sh`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P1-30`, `L7-P2-30`):**
  1. `L224-L227` (`test_02`): valida que `98-ark-hardware-tune` ignora `ath0`/`xlatd` apenas por `self.assertEqual(r.returncode, 0)`, sem spy para provar que `ark-hardware-tune` não foi disparado.
  2. `L281-L321` (`test_04`): executa `root/etc/uci-defaults/99-ark-router-wifi`, que na linha `L217` utiliza `uci -q batch <<-EOF` — silenciosamente descartado como no-op pelo `tests/mock_uci.py:L342` (`L7-P1-30`), reduzindo a fidelidade do teste de coldboot Wi-Fi.
- **Antes / Depois:** Adicionar spy de invocação em `/etc/init.d/ark-hardware-tune` para comprovar 0 chamadas em `ath0`/`xlatd` e implementar `uci batch` em `mock_uci.py`.

#### 49. `tests/test_realtime_telemetry.py` — Nota: **C**
- **Linhas:** `440` | **`rg -c` bruto:** `9` (1 falso positivo) | **Casos reais:** `8` (`test_01`..`test_08`, `L22-L436`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 2 grep-estáticos (`test_01:L22-L54`, `test_07:L315-L322`), 3 comportamentais sólidos (`test_05:L156-L237`, `test_06:L239-L313`, `test_08:L324-L436`), 3 mistos com falhas (`test_02`, `test_03`, `test_04`).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/system_hardware_leds.sh` (`system-hardware-info`), `root/usr/lib/ark/modules/network.sh` (`lan-status`, `lan-igmp-toggle`), `root/usr/sbin/equipe-traffic-history`, `root/etc/init.d/equipe-traffic-history` (referência), `src/modules/lifecycle.js`, `src/modules/render.js`, ACLs `rpcd` (`root/usr/share/rpcd/acl.d/`).
- **Pulados:** Nenhum explícito, mas `L68-L69` tem loop vazio silencioso.
- **Defeitos (`L7-P2-30`):**
  1. **`tests/test_realtime_telemetry.py:L68-L69` (`test_02_thermal_sensor_path_field_and_hw_info_json`) — Loop vazio silencioso:** executa `for s in hw.get("thermal_sensors", []):` sem asserção prévia de que a lista não é vazia; no `RouterSandbox` (sem sensores sintéticos criados nesse teste), `thermal_sensors` é `[]` e todas as asserções dentro do `for` **nunca executam**!
  2. **`tests/test_realtime_telemetry.py:L114-L130` (`test_04`) — Código morto:** constrói uma variável `script = f"""..."""` completa que nunca é passada a nenhum subprocesso.
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_realtime_telemetry.py:L68-L69)
  for s in hw.get("thermal_sensors", []):
      self.assertIn("path", s)

  # DEPOIS: criar fixture sysfs thermal_zone0/temp no RouterSandbox, exigir
  # self.assertGreaterEqual(len(hw.get("thermal_sensors", [])), 1) antes do loop,
  # e remover (ou executar) o bloco morto `script` de L114-L130.
  ```

#### 50. `tests/test_satellite_shield.py` — Nota: **A**
- **Linhas:** `112` | **`rg -c` bruto:** `4` | **Casos reais:** `4` (`test_01`..`test_04`, `L18-L109`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (4/4 via `RouterSandbox.run_control`).
- **O que exercita / cobre:** `system-network-mode-get`, `system-network-mode-set`, `wan-optimize-set` (`root/usr/lib/ark/modules/network.sh`), `speedify-power` (`root/usr/lib/ark/modules/speedify.sh` — **única** chamada comportamental a `speedify.sh` em toda a suíte, apenas verificando recusa com exit 2 no modo satélite) e `ark-doctor` (`root/usr/sbin/ark-doctor`).
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:** Bom teste do escudo satélite/hub; como nota de melhoria, validar também a restauração completa de estado (`saved_*`) ao retornar do modo `hub`/`satellite` para `router`.

#### 51. `tests/test_senior_audit_fixes.py` — Nota: **D**
- **Linhas:** `207` | **`rg -c` bruto:** `9` (1 falso positivo) | **Casos reais:** `8` (`test_01`..`test_08`, `L24-L203`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 3 comportamentais (`test_01`, `test_03`, `test_04`), 4 mistos (`test_02`, `test_05`, `test_07`, `test_08`), 1 grep-estático puro (`test_06:L152-L162`).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/vpn.sh` (`wireguard-client-*`, `wireguard-peer-delete`, `wireguard-peer-qr`), `root/usr/lib/ark/validation.sh` (`valid_plain`), `root/usr/lib/ark/modules/starlink.sh` (`starlink-telemetry-config-set`), `root/usr/lib/ark/modules/ezsetup.sh` (`manual-update-start`), `root/usr/lib/ark/modules/sqm.sh` / `system.sh` (`system-hardware-auto-tune`), `root/usr/sbin/{ark-port-ledd,equipe-traffic-history}`, `src/core/formatters.js` e `ark-theme.js`.
- **Pulados:** Nenhum.
- **Defeito crítico (`L7-P0-31`):**
  - **`tests/test_senior_audit_fixes.py:L66` (`test_01_wgclient_4_granular_access_modes_isolated_from_wg0`) — Asserção sempre verdadeira (bug de igualdade de elemento vs substring):**
    ```python
    self.assertNotIn(".dest='lan'", [ln for ln in fw_show.splitlines() if "wgclient" in ln or "@forwarding" in ln])
    ```
    Em Python, `elem not in list_of_lines` testa **igualdade exata** com cada linha inteira (ex.: `"firewall.@forwarding[0].dest='lan'" == ".dest='lan'"` é sempre `False`!). Logo, mesmo se `wireguard-client-import` no modo `admin` vazar um forwarding irrestrito para a zona `lan`, essa asserção **sempre passa**!
  - `L152-L162` (`test_06`): 100% grep-estático em `ark-port-ledd`, `equipe-traffic-history` e `storage_wol.sh`.
- **Antes / Depois (`L7-P0-31`):**
  ```python
  # ANTES (tests/test_senior_audit_fixes.py:L66)
  self.assertNotIn(".dest='lan'", [ln for ln in fw_show.splitlines() if "wgclient" in ln or "@forwarding" in ln])

  # DEPOIS: verificar substring em cada linha filtrada:
  wg_fw_lines = [ln for ln in fw_show.splitlines() if "wgclient" in ln or "@forwarding" in ln]
  self.assertFalse(
      any(".dest='lan'" in ln for ln in wg_fw_lines),
      f"Modo admin vazou forwarding para LAN: {wg_fw_lines}",
  )
  ```

#### 52. `tests/test_sqm_reliability.py` — Nota: **B**
- **Linhas:** `989` | **`rg -c` bruto:** `56` (4 falsos positivos) | **Casos reais:** `52` (`L31-L986`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (52/52 executam `sqm.sh`, `hw-tune.sh`, `common.sh`, `ezsetup.sh`, `network.sh` e `ark_hfsc_fqcodel.qos` em `RouterSandbox`).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/sqm.sh`, `root/usr/lib/ark/hw-tune.sh`, `root/usr/lib/ark/common.sh`, `root/usr/lib/ark/modules/{ezsetup,network}.sh`, `root/usr/lib/sqm/ark_hfsc_fqcodel.qos`, `root/etc/init.d/ark-hardware-tune` (snapshots de offload/ECM, rollback de serviço, verificação de árvore qdisc CAKE/HFSC, `sqm-autorate-step` + blackout shield 93s, `sqm-waveform-aplus`, `ack-filter`, `cake_mq`, BQL, pause frames, MTU/RFC9096, Wi-Fi AQL, DoH bypass).
- **Pulados:** Nenhum.
- **Defeitos (`L7-P0-32`, `L7-P1-30`):**
  1. **`L854-L889`:** muta `os.environ["ARK_TEST_ARCH"]` globalmente no processo sob `ThreadPoolExecutor(8)` de `test_harness.py` (data race entre threads).
  2. **`L676,L691`:** executa `ARK_ROOT=''` escrevendo em `/tmp/ark_sqm_cake_mq.state` no filesystem real do host — risco de colisão paralela entre testes/execuções simultâneas.
  3. **`L7-P1-30`:** caminhos de `sqm.sh:L1948,1997,2077,2088,2096,2103,2115` que chamam `uci -q revert sqm` são no-ops silenciosos no `mock_uci.py`.
- **Antes / Depois:** Passar `ARK_TEST_ARCH` via `env=` do subprocesso, manter `ARK_ROOT` sempre apontando para `self.sb.temp_dir` em `L676,L691` (nunca `/tmp` do host) e implementar delta/revert real em `mock_uci.py`.

#### 53. `tests/test_super_manual_p0_fixes.py` — Nota: **C**
- **Linhas:** `550` | **`rg -c` bruto:** `22` (5 falsos positivos) | **Casos reais:** `17` (`test_01`..`test_17`, `L29-L546`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 4 grep-estáticos puros (`test_02:L54-L58`, `test_03:L60-L65`, `test_09:L212-L229`, `test_10:L231-L240`), 1 teste de `sed` inline copiado (`test_11:L242-L253`), e 12 comportamentais/mistos (`test_01,04,05,06,07,08,12,13,14,15,16,17`).
- **O que exercita / cobre:** `root/www/cgi-bin/starlink-telemetry`, `root/usr/lib/ark/modules/{storage_wol,network_ipv6_mwan,devices,sqm,wifi,adblock,vpn,doctor}.sh`, `root/usr/sbin/{ark-probe-disconnect,ark-pppoe-padt,ark-doctor}`, `root/etc/hotplug.d/iface/{05-ark-pppoe-babyjumbo,15-ark-ipv6-hygiene}`, `root/etc/ppp/ip-up.d/95-ark-pppoe-mtu`, `root/etc/uci-defaults/99-ark-router-dhcp-sanitize`; e apenas por grep: `starlink.sh`, `starlink-telemetry-daemon`, `ark-wireguard-wan-sync`, `ark-pppoe-padt.uc`, `init.d/{ark-safe-shutdown,starlink-telemetry,ark-hardware-tune}`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P1-34`, `L7-P2-31`):**
  1. **`tests/test_super_manual_p0_fixes.py:L252` (`test_11`):** executa `printf 'diffserv4 memlimit 512K ingress' | sed 's/memlimit [0-9]*[kKmMgGbB]*/memlimit 4M/g'` inline — testa uma cópia do `sed` no teste, não a função real de `sqm.sh`!
  2. **`L396-L481` (`test_16`):** testa `ark-pppoe-padt` via fallback Python/POSIX, mas **nunca executa `root/usr/lib/ark/ark-pppoe-padt.uc` em `ucode`** (apenas grep textual).
  3. 4 testes (`test_02`, `test_03`, `test_09`, `test_10`) são 100% grep-estático.
- **Antes / Depois:** Substituir o `sed` copiado em `test_11` por chamada real à função de sanitização de `sqm.sh`, e migrar `test_03` (DNAT Starlink) e `test_09` (DSCP/Cone NAT) para execução real no `RouterSandbox`.

#### 54. `tests/test_super_manual_p1_fixes.py` — Nota: **C**
- **Linhas:** `235` | **`rg -c` bruto:** `10` | **Casos reais:** `10` (`test_01`..`test_10`, `L25-L231`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` com alto peso estático — 4 casos 100% `GREP-ESTÁTICO` (`test_02:L57-L63`, `test_04:L89-L96`, `test_07:L141-L149`, `test_10:L209-L231`) e 6 casos `MISTO` (`test_01,03,05,06,08,09`) que combinam `assertIn` em arquivos-fonte com chamadas pontuais de `run_sh`/`run_control`.
- **O que exercita / cobre:** Parcialmente comportamental em `common.sh` (lock PID guard), `system.sh` (speedtest fallback), `network_ipv6_mwan.sh` (DoH/NAT64), `devices.sh` (parental), `wifi.sh` (`wifi-mlo-toggle`), `adblock.sh`; apenas grep-estático em `init.d/{ark-safe-shutdown,ark-firewall-guard,ark-hardware-tune,ark-zerotier-ram,equipe-traffic-history,starlink-telemetry}`, `uci-defaults/{99-ark-router-leds,99-ark-router-theme,99-ark-router-uhttpd}`, `starlink-telemetry-{daemon,mailer}`, `speedify.sh`, `vpn.sh`, `hw-tune.sh`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):** 40% dos casos são verificações literais de substring/regex sobre código de produção (inclusive agrupando 4 subsistemas não relacionados em um único `test_10` grep-only).
- **Antes / Depois:** Desmembrar `test_02`, `test_04`, `test_07` e `test_10` em testes comportamentais direcionados nas suítes de domínio (`test_hardware_tune.py`, `test_wan_matrix.py`, suíte dedicada de `speedify`/`vpn`/`starlink`).

#### 55. `tests/test_ui_capability_sync.cjs` — Nota: **B**
- **Linhas:** `188` | **`rg -c` bruto:** `0` | **Casos reais:** `14` cenários runtime em `main()` (`L130-L186`) | **No `run_local_tests.sh`/CI:** Sim (`node tests/test_ui_capability_sync.cjs`).
- **Tipo:** `COMPORTAMENTAL` (executa funções reais extraídas de `src/modules/lifecycle.js` e `src/core/formatters.js` em 14 cenários de sincronização de capacidades e transações pendentes).
- **O que exercita / cobre:** `src/modules/lifecycle.js` e `src/core/formatters.js`.
- **Pulados:** Nenhum.
- **Defeitos (`L7-P2-31`):**
  - `L124`: recorta código-fonte JS via `.indexOf()` / string slicing em vez de importar módulos ES/CJS.
  - `0` marcadores `test(`/`it(` (invisível a `node --test`).
- **Antes / Depois:** Adotar `node:test` com 14 `test(...)` nomeados e exportar helpers testáveis de `src/modules/lifecycle.js` / `src/core/formatters.js` (ou carregá-los via `vm.Script` com módulo inteiro).

#### 56. `tests/test_wan_matrix.py` — Nota: **B**
- **Linhas:** `2072` | **`rg -c` bruto:** `53` (7 falsos positivos) | **Casos reais:** `46` (`test_01`..`test_46`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `COMPORTAMENTAL` (46/46 executam `RouterSandbox.run_control` — 43 ações distintas — além de `node` em `test_07` e `pppoe-turbo.sh`).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/{network,network_ipv6_mwan,sqm,wifi,devices,doctor,ezsetup,system,storage_wol,adblock}.sh`, `root/usr/lib/ark/pppoe-turbo.sh`, `root/usr/lib/ark/common.sh`, `root/usr/sbin/{ark-doctor,equipe-dashboard-control}`, `src/core/helpers.js` (`wifiConfig` via `node` em `L107-L162`), e referência a `init.d/ark-safe-shutdown`.
- **Pulados:** **1 pulo silencioso (`L7-P2-30`):** `tests/test_wan_matrix.py:L112-L113` (`if not node_bin or not os.path.exists(str(node_bin)): return`) retorna sem chamar `self.skipTest(...)`, reportando PASS falso quando `node` está ausente!
- **Defeitos (`L7-P0-32`, `L7-P2-30`):**
  1. `L112-L113`: `return` silencioso em vez de `self.skipTest("Node.js não disponível")`.
  2. `L280,L289`: referencia `/tmp/equipe-dashboard-install-missing.stage` diretamente no `/tmp` do host em vez de sob `self.sb.temp_dir`, vulnerável a colisão sob `ThreadPoolExecutor(8)`.
  3. Arquivo monolítico (2072 linhas) misturando 10 domínios não relacionados (WAN, Wi-Fi, KSMBD, Transmission, WoL, IPv6/NAT64/Jool, DoH, IoT, lock transacional), dificultando manutenção e isolamento.
- **Antes / Depois:**
  ```python
  # ANTES (tests/test_wan_matrix.py:L112-L113)
  if not node_bin or not os.path.exists(str(node_bin)):
      return

  # DEPOIS:
  if not node_bin or not os.path.exists(str(node_bin)):
      self.skipTest("Node.js não disponível para validar wifiConfig")
  # E isolar arquivos .stage sob Path(self.sb.temp_dir) / "tmp/..."
  ```

#### 57. `tests/test_wifi_hostapd_safety.py` — Nota: **B**
- **Linhas:** `485` | **`rg -c` bruto:** `10` (1 falso positivo) | **Casos reais:** `9` (`test_01`..`test_09`, `L24-L481`) | **No `run_local_tests.sh`/CI:** Sim.
- **Tipo:** `MISTO` — 4 casos 100% `GREP-ESTÁTICO` (`test_01:L24-L43`, `test_02:L45-L53`, `test_03:L55-L62`, `test_05:L134-L141`) + 5 casos `COMPORTAMENTAL` robustos (`test_04:L64-L132`, `test_06:L166-L294`, `test_07:L296-L352`, `test_08:L354-L423`, `test_09:L425-L481`).
- **O que exercita / cobre:** `root/usr/lib/ark/modules/wifi.sh` (`channels`, `wifi-add`, `wifi-delete`, `wifi-settings`, `wifi-width`, `wifi-wifi6-status`, `usteer` `ssid_list`, exclusão de SSID banda única em `local_mode=1`), `root/usr/lib/ark/modules/doctor.sh` (`doctor-run`, `doctor-fix`) e `root/usr/lib/ark/common.sh`.
- **Pulados:** Nenhum.
- **Observações / Antes / Depois:**
  - `L14-L22`: sintoma direto de `L7-P0-32` — o autor precisou duplicar o setup de `setUpClass` dentro de `setUp` porque `test_harness.py` ignora `setUpClass`!
  - `test_01/02/03/05` são puramente grep-estáticos sobre `wifi.sh` e `doctor.sh`; migrar ao menos `test_05` (validação 6 GHz standalone) e `test_03` (auditoria de mesh órfão no Doctor) para execução comportamental no `RouterSandbox`.

---

## 2. Matriz Completa de Cobertura de Produção (105 arquivos)

### Comando exato utilizado para gerar a lista canônica

```sh
{
  find root/usr/lib/ark -type f -name '*.sh'
  find root/usr/lib/ark -type f -name '*.uc'
  find root/usr/sbin -maxdepth 1 -type f
  find root/usr/share/ucode -type f
  find root/etc/init.d -maxdepth 1 -type f
  find root/etc/hotplug.d -type f
  find root/etc/uci-defaults -maxdepth 1 -type f
  find src/core -type f -name '*.js'
  find src/modules -type f -name '*.js'
} | sort | wc -l
# Saída: 105
```

> **Critério de classificação:** Varreduras globais de lint/sintaxe (`sh -n`, `shellcheck -i` de `test_audit_wave1_wave2.py` ou busca de `prompt(` sobre `src/` em `test_audit_wave3.py`) **não** elevam um arquivo para `Comportamental`. Só entra como **Comportamental** o arquivo cujas funções/fluxos são efetivamente executados por pelo menos uma suíte automatizada com asserção de saída/efeito.

### Resumo Quantitativo da Matriz (105 arquivos)

| Categoria | Total | Comportamental (no runner) | Comportamental (órfão) | Só grep-estático | Sem teste |
|---|---:|---:|---:|---:|---:|
| `root/usr/lib/ark/**/*.sh` | 28 | 24 *(4 parciais/mín.)* | 1 | 1 | 2 |
| `root/usr/lib/ark/*.uc` | 3 | 0 | 0 | 2 | 1 |
| `root/usr/sbin/*` | 13 | 9 | 0 | 3 | 1 |
| `root/usr/share/ucode/**` | 2 | 0 | 0 | 2 | 0 |
| `root/etc/init.d/*` | 13 | 4 | 0 | 3 | 6 |
| `root/etc/hotplug.d/**` | 14 | 5 | 0 | 1 | 8 |
| `root/etc/uci-defaults/*` | 9 | 2 | 0 | 3 | 4 |
| `src/core/**/*.js` | 7 | 2 | 0 | 1 | 4 |
| `src/modules/*.js` | 16 | 7 *(4 só via bundle)* | 0 | 1 | 8 |
| **TOTAL** | **105** | **53** | **1** | **17** | **34** |

### 2.1 `root/usr/lib/ark/**/*.sh` (28 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 1 | `root/usr/lib/ark/common.sh` | **Comportamental** *(parcial)* | 20 suítes (`test_doctor_safety.py`, `test_firewall_engine.py`, `test_qos_resources.py`, `test_sqm_reliability.py`, `test_wan_matrix.py`, `test_post_upgrade_safeguards.py`, `test_fw3_1907_parity.py`, `test_audit_wave3.py`); **95/139 funções sem referência direta** em testes |
| 2 | `root/usr/lib/ark/dhcp_fingerprint.sh` | **Sem teste** | 0 referências em toda `tests/` |
| 3 | `root/usr/lib/ark/fw3-resync.sh` | **Só grep-estático** | `test_fw3_1907_parity.py:L117` apenas inspeciona existência/conteúdo, nunca executa |
| 4 | `root/usr/lib/ark/fw4-upnp-resync.sh` | **Comportamental** | `test_firewall_engine.py:test_13,test_14` |
| 5 | `root/usr/lib/ark/hw-tune.sh` | **Comportamental** | `test_hardware_tune.py`, `test_sqm_reliability.py`, `test_qsdk_t7_bootloop_guards.py`, `test_fw3_1907_parity.py`, `test_port_topology_remap.py` (órfão) |
| 6 | `root/usr/lib/ark/led.sh` | **Comportamental** | Indireto via `test_led_hal.py` (`system_hardware_leds.sh`); grep em `test_audit_wave1_wave2.py:L285` |
| 7 | `root/usr/lib/ark/logging.sh` | **Sem teste** | Carregado por `equipe-dashboard-control:L264`, porém **0/5 funções** (`ark_mask_sensitive`, `ark_log`, `ark_warn`, `ark_err`, `ark_audit`) possuem qualquer teste ou asserção |
| 8 | `root/usr/lib/ark/pppoe-turbo.sh` | **Comportamental** | `test_wan_matrix.py:test_44` |
| 9 | `root/usr/lib/ark/qos-ingress.sh` | **Comportamental** | `test_qos_ingress.py` (7/7); grep em `test_loop_prevention.py:test_01` |
| 10 | `root/usr/lib/ark/qos-resources.sh` | **Comportamental** | `test_qos_resources.py` (25/25) |
| 11 | `root/usr/lib/ark/serialized-job.sh` | **Comportamental** | `test_multicore_optimization.py` |
| 12 | `root/usr/lib/ark/validation.sh` | **Comportamental** *(mínimo)* | Só `valid_plain` testado diretamente (`test_senior_audit_fixes.py:L107`); **18/19 validadores** sem testes unitários próprios |
| 13 | `root/usr/lib/ark/modules/adblock.sh` | **Comportamental** | `test_wan_matrix.py`, `test_audit_wave1_wave2.py`, `test_super_manual_p0_fixes.py`, `test_super_manual_p1_fixes.py`; grep em `test_dns_optimization.py:test_01` |
| 14 | `root/usr/lib/ark/modules/devices.sh` | **Comportamental** *(com falha)* | `test_wan_matrix.py`, `test_fw3_1907_parity.py`, `test_super_manual_p0_fixes.py`, `test_super_manual_p1_fixes.py`, `test_interference_matrix.py` (`test_04` tautológico); `test_device_stations.py:test_02` usa backdoor `/tmp/ark_mock_stations.json` (`L7-P1-33`) |
| 15 | `root/usr/lib/ark/modules/doctor.sh` | **Comportamental** | `test_doctor_safety.py`, `test_dns_optimization.py`, `test_firewall_engine.py`, `test_wifi_hostapd_safety.py`, `test_wan_matrix.py`, `test_qsdk_t7_bootloop_guards.py`, `test_interference_matrix.py` |
| 16 | `root/usr/lib/ark/modules/ezsetup.sh` | **Comportamental** | `test_wan_matrix.py`, `test_post_upgrade_safeguards.py`, `test_qsdk_t7_bootloop_guards.py`, `test_feature_remove_failures.py`, `test_installer_ipk_qsdk.py`, `test_sqm_reliability.py`, `test_senior_audit_fixes.py`, `test_lite_vs_full_scenarios.py`, `test_interference_matrix.py` |
| 17 | `root/usr/lib/ark/modules/netwatch.sh` | **Comportamental** | `test_netwatch.py` |
| 18 | `root/usr/lib/ark/modules/network.sh` | **Comportamental** | `test_wan_matrix.py`, `test_interference_matrix.py`, `test_hardware_tune.py`, `test_satellite_shield.py`, `test_realtime_telemetry.py`, `test_firewall_engine.py`, `test_sqm_reliability.py`, `test_audit_wave1_wave2.py`, `test_port_topology_remap.py` (órfão) |
| 19 | `root/usr/lib/ark/modules/network_ipv6_mwan.sh` | **Comportamental** | `test_wan_matrix.py`, `test_super_manual_p0_fixes.py`, `test_super_manual_p1_fixes.py`, `test_interference_matrix.py` (25 `uci reorder mwan3.*` são no-op no mock) |
| 20 | `root/usr/lib/ark/modules/port_topology.sh` | **Comportamental (órfão fora do runner)** | Coberto **exclusivamente** por `test_port_topology_remap.py`, que **não** roda em `tests/run_local_tests.sh` (`L7-P0-35`) |
| 21 | `root/usr/lib/ark/modules/speedify.sh` | **Comportamental** *(mínimo)* | Apenas `test_satellite_shield.py:L27-34` (`speedify-power` bloqueado em satélite com exit 2); **0/54 funções** de instalação/conexão/bonding/bypass/watchdog testadas; grep em `test_audit_wave3.py` e `test_super_manual_p1_fixes.py` |
| 22 | `root/usr/lib/ark/modules/sqm.sh` | **Comportamental** | `test_sqm_reliability.py`, `test_hardware_tune.py`, `test_qos_resources.py`, `test_wan_matrix.py`, `test_post_upgrade_safeguards.py`, `test_super_manual_p0_fixes.py` (7 `uci revert sqm` são no-op no mock) |
| 23 | `root/usr/lib/ark/modules/starlink.sh` | **Comportamental** *(mínimo)* | Apenas `starlink-active-wan-set` (`test_interference_matrix.py:test_06`) e rejeição de `starlink-telemetry-config-set` (`test_senior_audit_fixes.py:test_03`); DNAT/policy routing apenas grep em `test_super_manual_p0_fixes.py:L60-65` |
| 24 | `root/usr/lib/ark/modules/storage_wol.sh` | **Comportamental** | `test_wan_matrix.py`, `test_super_manual_p0_fixes.py:test_04`, `test_interference_matrix.py:test_13` |
| 25 | `root/usr/lib/ark/modules/system.sh` | **Comportamental** | `test_asu_toggle.py`, `test_dns_optimization.py`, `test_firewall_engine.py`, `test_wan_matrix.py`, `test_post_upgrade_safeguards.py`, `test_super_manual_p1_fixes.py` |
| 26 | `root/usr/lib/ark/modules/system_hardware_leds.sh` | **Comportamental** | `test_led_hal.py`, `test_hardware_tune.py`, `test_realtime_telemetry.py`, `test_qsdk_t7_bootloop_guards.py`, `test_senior_audit_fixes.py`, `test_interference_matrix.py`, `test_port_topology_remap.py` (órfão) |
| 27 | `root/usr/lib/ark/modules/vpn.sh` | **Comportamental** *(parcial)* | `test_amneziawg_and_mlo.py` e `test_senior_audit_fixes.py` (com `L66` tautológico `L7-P0-31`): só cliente WG/AmneziaWG e path traversal peer; **0 testes para ZeroTier (13 funções) e servidor WireGuard** |
| 28 | `root/usr/lib/ark/modules/wifi.sh` | **Comportamental** | `test_wifi_hostapd_safety.py`, `test_amneziawg_and_mlo.py`, `test_wan_matrix.py`, `test_hardware_tune.py`, `test_qsdk_t7_bootloop_guards.py`, `test_super_manual_p0_fixes.py`, `test_super_manual_p1_fixes.py` |

### 2.2 `root/usr/lib/ark/*.uc` (3 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 29 | `root/usr/lib/ark/ark-netwatchd.uc` | **Só grep-estático** | `test_netwatch.py:L1113-L1151` lê texto; `test_installer_ipk_qsdk.py` usa stub dummy; nunca executado em `ucode` |
| 30 | `root/usr/lib/ark/ark-pppoe-padt.uc` | **Só grep-estático** | `test_super_manual_p0_fixes.py:L398` lê texto; nunca executado em `ucode` |
| 31 | `root/usr/lib/ark/ark-rainbowd.uc` | **Sem teste** | 0 referências em toda `tests/` |

### 2.3 `root/usr/sbin/*` (13 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 32 | `root/usr/sbin/ark-autowan-daemon` | **Sem teste** | 0 referências em toda `tests/` |
| 33 | `root/usr/sbin/ark-doctor` | **Comportamental** | 12 suítes (`test_doctor_safety.py`, `test_wan_matrix.py`, `test_dns_optimization.py`, `test_firewall_engine.py`, `test_hardware_tune.py`, `test_post_upgrade_safeguards.py`, `test_satellite_shield.py`, `test_device_stations.py`, `test_netwatch.py`, `test_multicore_optimization.py`, `test_super_manual_p0_fixes.py`, `test_interference_matrix.py`) |
| 34 | `root/usr/sbin/ark-netwatchd` | **Comportamental** | `test_netwatch.py` (apenas fallback POSIX `ARK_NETWATCH_FORCE_SH=1`) |
| 35 | `root/usr/sbin/ark-port-ledd` | **Comportamental** | `test_led_hal.py:test_07`; grep em `test_senior_audit_fixes.py:L153` |
| 36 | `root/usr/sbin/ark-pppoe-padt` | **Comportamental** | `test_fw3_1907_parity.py:test_05`, `test_super_manual_p0_fixes.py:test_16` (fallbacks Python/POSIX) |
| 37 | `root/usr/sbin/ark-probe-disconnect` | **Comportamental** | `test_super_manual_p0_fixes.py:test_05` |
| 38 | `root/usr/sbin/ark-rainbowd` | **Comportamental** | `test_led_hal.py:test_09` |
| 39 | `root/usr/sbin/ark-web-watchdog` | **Comportamental** | `test_doctor_safety.py:L178-L186` |
| 40 | `root/usr/sbin/ark-wireguard-wan-sync` | **Só grep-estático** | `test_super_manual_p0_fixes.py:L390` |
| 41 | `root/usr/sbin/equipe-dashboard-control` | **Comportamental** | 23+ suítes via `RouterSandbox.run_control` + `test_multicore_optimization.py` + `test_realtime_telemetry.py:test_08` |
| 42 | `root/usr/sbin/equipe-traffic-history` | **Comportamental** | `test_realtime_telemetry.py:test_04`; grep em `test_senior_audit_fixes.py:L157` e `test_super_manual_p1_fixes.py:L84` |
| 43 | `root/usr/sbin/starlink-telemetry-daemon` | **Só grep-estático** | `test_super_manual_p0_fixes.py:L368`, `test_super_manual_p1_fixes.py:L210` |
| 44 | `root/usr/sbin/starlink-telemetry-mailer` | **Só grep-estático** | `test_audit_wave3.py:L19`, `test_super_manual_p1_fixes.py:L213` |

### 2.4 `root/usr/share/ucode/**` (2 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 45 | `root/usr/share/ucode/luci/template/themes/ark/footer.ut` | **Só grep-estático** | `test_audit_wave3.py:L32,L155-L199`, `test_offline_review.py:L94` |
| 46 | `root/usr/share/ucode/luci/template/themes/ark/header.ut` | **Só grep-estático** | `test_loop_prevention.py:L41-L45` |

### 2.5 `root/etc/init.d/*` (13 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 47 | `root/etc/init.d/ark-autowan` | **Sem teste** | 0 referências em toda `tests/` |
| 48 | `root/etc/init.d/ark-clock-preserver` | **Sem teste** | 0 referências em toda `tests/` |
| 49 | `root/etc/init.d/ark-firewall-guard` | **Comportamental** | `test_doctor_safety.py:L188-L197`; grep em `test_super_manual_p1_fixes.py:L62` |
| 50 | `root/etc/init.d/ark-hardware-tune` | **Comportamental** | `test_hardware_tune.py`, `test_sqm_reliability.py:L143,L151` |
| 51 | `root/etc/init.d/ark-netwatch` | **Sem teste** | Nunca executado (ocorrências em `test_netwatch.py` são da pasta `/tmp/ark-netwatch`) |
| 52 | `root/etc/init.d/ark-port-ledd` | **Comportamental** | `test_led_service_lifecycle.py:L32` |
| 53 | `root/etc/init.d/ark-pppoe-early` | **Sem teste** | 0 referências em toda `tests/` |
| 54 | `root/etc/init.d/ark-rainbowd` | **Comportamental** | `test_led_service_lifecycle.py:L32` |
| 55 | `root/etc/init.d/ark-safe-shutdown` | **Só grep-estático** | `test_super_manual_p0_fixes.py:L383`, `test_super_manual_p1_fixes.py:L33,L57`, `test_wan_matrix.py:L249-L250` (`isfile`) |
| 56 | `root/etc/init.d/ark-speedify` | **Sem teste** | 0 referências em toda `tests/` |
| 57 | `root/etc/init.d/ark-zerotier-ram` | **Só grep-estático** | `test_super_manual_p1_fixes.py:L34,L224` |
| 58 | `root/etc/init.d/equipe-traffic-history` | **Só grep-estático** | `test_super_manual_p1_fixes.py:L37` (lista `postinst`) |
| 59 | `root/etc/init.d/starlink-telemetry` | **Sem teste** | Nunca executado nem inspecionado diretamente |

### 2.6 `root/etc/hotplug.d/**` (14 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 60 | `root/etc/hotplug.d/firewall/99-ark-doctor` | **Sem teste** | 0 referências em toda `tests/` |
| 61 | `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo` | **Comportamental** | `test_hardware_tune.py:test_18`, `test_super_manual_p0_fixes.py:test_17` |
| 62 | `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene` | **Comportamental** | `test_super_manual_p0_fixes.py:test_17` |
| 63 | `root/etc/hotplug.d/iface/30-wireguard-wan` | **Sem teste** | 0 referências em toda `tests/` |
| 64 | `root/etc/hotplug.d/iface/55-ark-upnp-resync` | **Só grep-estático** | `test_firewall_engine.py:L232-L233` apenas `os.path.isfile` |
| 65 | `root/etc/hotplug.d/iface/95-ark-cache-invalidate` | **Sem teste** | 0 referências em toda `tests/` |
| 66 | `root/etc/hotplug.d/iface/98-ark-hardware-tune` | **Comportamental** | `test_hardware_tune.py:test_26,test_33`, `test_qsdk_t7_bootloop_guards.py:test_02` |
| 67 | `root/etc/hotplug.d/iface/99-ark-doctor` | **Sem teste** | 0 referências em toda `tests/` |
| 68 | `root/etc/hotplug.d/iface/99-ark-led-wan` | **Sem teste** | 0 referências em toda `tests/` |
| 69 | `root/etc/hotplug.d/net/90-ark-rps-tune` | **Comportamental** | `test_hardware_tune.py:test_29`, `test_qsdk_t7_bootloop_guards.py:test_02` |
| 70 | `root/etc/hotplug.d/net/95-ark-cache-invalidate` | **Sem teste** | 0 referências em toda `tests/` |
| 71 | `root/etc/hotplug.d/net/98-ark-mlo-bridge` | **Comportamental** | `test_qsdk_t7_bootloop_guards.py:test_01` |
| 72 | `root/etc/hotplug.d/net/99-ark-doctor` | **Sem teste** | 0 referências em toda `tests/` |
| 73 | `root/etc/hotplug.d/net/99-ark-led-wan` | **Sem teste** | 0 referências em toda `tests/` |

### 2.7 `root/etc/uci-defaults/*` (9 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 74 | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize` | **Comportamental** | `test_qsdk_t7_bootloop_guards.py:test_05`; grep em `test_super_manual_p0_fixes.py`, `test_super_manual_p1_fixes.py` |
| 75 | `root/etc/uci-defaults/99-ark-router-doctor` | **Sem teste** | 0 referências em toda `tests/` |
| 76 | `root/etc/uci-defaults/99-ark-router-leds` | **Só grep-estático** | `test_super_manual_p1_fixes.py:L30` (lista `postinst`) |
| 77 | `root/etc/uci-defaults/99-ark-router-mwan3` | **Sem teste** | 0 referências em toda `tests/` |
| 78 | `root/etc/uci-defaults/99-ark-router-ntp-clock` | **Sem teste** | 0 referências em toda `tests/` |
| 79 | `root/etc/uci-defaults/99-ark-router-theme` | **Só grep-estático** | `test_super_manual_p1_fixes.py:L29` (lista `postinst`) |
| 80 | `root/etc/uci-defaults/99-ark-router-uhttpd` | **Só grep-estático** | `test_super_manual_p1_fixes.py:L31` (lista `postinst`) |
| 81 | `root/etc/uci-defaults/99-ark-router-upnp` | **Sem teste** | 0 referências em toda `tests/` |
| 82 | `root/etc/uci-defaults/99-ark-router-wifi` | **Comportamental** *(degradado)* | `test_qsdk_t7_bootloop_guards.py:test_04`, mas `L217` usa `uci -q batch` descartado pelo `mock_uci.py` |

### 2.8 `src/core/**/*.js` (7 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 83 | `src/core/constants.js` | **Sem teste** | 0 referências em `tests/` |
| 84 | `src/core/formatters.js` | **Comportamental** | `test_ui_capability_sync.cjs`, `test_netwatch.py`, `test_senior_audit_fixes.py:test_07`; grep em `test_loop_prevention.py` |
| 85 | `src/core/header.js` | **Sem teste** | 0 referências em `tests/` |
| 86 | `src/core/helpers.js` | **Comportamental** | `test_card_accordions.mjs`, `test_wan_matrix.py:test_07` (com pulo silencioso se faltar `node`), `test_device_stations.py:test_03` |
| 87 | `src/core/i18n/loader.js` | **Só grep-estático** | `test_loop_prevention.py:test_02` |
| 88 | `src/core/notifications.js` | **Sem teste** | 0 referências em `tests/` |
| 89 | `src/core/rpc.js` | **Sem teste** | 0 referências em `tests/` |

### 2.9 `src/modules/*.js` (16 arquivos)

| # | Arquivo de produção | Cobertura | Suítes que o cobrem e observações |
|---:|---|---|---|
| 90 | `src/modules/adblock.js` | **Comportamental** *(só via bundle)* | `test_lite_vs_full_scenarios.py` renderiza `adblockCard` em `overview.js` (`capture_feature_toggle_fixture.py` sem asserts) |
| 91 | `src/modules/devices.js` | **Sem teste** | 0 testes comportamentais |
| 92 | `src/modules/doctor_perf.js` | **Só grep-estático** | `test_audit_wave3.py:L130-L139` (varredura `prompt(`) |
| 93 | `src/modules/ezsetup.js` | **Sem teste** | 0 testes comportamentais |
| 94 | `src/modules/lifecycle.js` | **Comportamental** | `test_ui_capability_sync.cjs`, `test_realtime_telemetry.py:test_06` |
| 95 | `src/modules/netwatch.js` | **Comportamental** | `test_netwatch.py:test_11,test_13` |
| 96 | `src/modules/network.js` | **Sem teste** | 0 testes comportamentais |
| 97 | `src/modules/network_modals.js` | **Sem teste** | 0 testes comportamentais |
| 98 | `src/modules/render.js` | **Comportamental** | `test_realtime_telemetry.py:test_05`; grep em `test_07` |
| 99 | `src/modules/speedify.js` | **Comportamental** *(só via bundle)* | `test_lite_vs_full_scenarios.py` renderiza `speedifyCard` em `overview.js` |
| 100 | `src/modules/speedtest.js` | **Comportamental** *(só via bundle)* | `test_multiwan_speedtest_prompt.py` executa `openFastCom` em `overview.js` |
| 101 | `src/modules/starlink.js` | **Sem teste** | 0 testes comportamentais |
| 102 | `src/modules/storage_wol.js` | **Sem teste** | 0 testes comportamentais |
| 103 | `src/modules/system.js` | **Comportamental** *(só via bundle)* | `test_asu_toggle.py:test_04` executa `selfUpdatePanel` em `overview.js` |
| 104 | `src/modules/vpn.js` | **Sem teste** | 0 testes comportamentais |
| 105 | `src/modules/wifi.js` | **Sem teste** | 0 testes comportamentais |

---

### Lacunas Críticas de Cobertura (`L7-P1-34`)

1. **Funções centrais de infraestrutura sem teste unitário:**
   - `root/usr/lib/ark/common.sh`: **95 de 139 funções** nunca são referenciadas diretamente por testes — incluindo helpers de backup/rollback (`ez_backup`, `cleanup_backup`), locks genéricos (`ark_acquire_lock`, `ark_release_lock`), migração UPnP (`ark_migrate_upnp_variant`), reload seguro (`ark_fw4_reload_preserving_upnp`), `zerotier_ram_compress` e `configure_uhttpd_listeners`.
   - `root/usr/lib/ark/validation.sh`: **18 de 19 validadores** (`valid_mac`, `valid_mac_anycase`, `valid_ipv4`, `valid_ipv6`, `valid_ip`, `valid_lan_dhcp_range`, `validate_dns_list`, `valid_cidr4_or_ipv4`, `valid_cidr6_or_ipv6`, `valid_wifi_password`, `valid_ssid`, `valid_uint_range`, `valid_sqm_rate`, `valid_net_device`, `device_suffix`, `ipv4_prefix24`, `ipv4_host`, `lan_dhcp_dns_values`) não têm suíte unitária dedicada com entradas maliciosas/fronteiras.
   - `root/usr/lib/ark/logging.sh`: **5 de 5 funções** sem qualquer teste — inclusive `ark_mask_sensitive`, que é a barreira primária contra vazamento de senhas PPPoE/Wi-Fi/SMTP/chaves WireGuard nos logs!
2. **Firewall & Rollback mascarados por stubs:**
   - `fw4`, `nft`, `iptables`, `iptables-save` no `RouterSandbox` (`test_harness.py:L499-L518`) retornam `exit 0` sem validar sintaxe nftables/iptables.
   - `root/usr/lib/ark/fw3-resync.sh` nunca é executado; `upnp-delete-lease` e `upnp-clear-leases` nunca são invocados (`test_firewall_engine.py:test_07`); `root/etc/hotplug.d/iface/55-ark-upnp-resync` só passa por `os.path.isfile`.
   - Todas as 8 chamadas de rollback `uci -q revert` (`sqm.sh:L1948,1997,2077,2088,2096,2103,2115` e `devices.sh:L1756`), as 25 `uci reorder mwan3.*` (`network_ipv6_mwan.sh:L1914-L1957`) e as 5 `uci batch` são silenciosamente ignoradas por `mock_uci.py:L342`.
3. **Zero execução local dos 3 backends `ucode` (`*.uc`):**
   - `ark-netwatchd.uc`, `ark-pppoe-padt.uc` e `ark-rainbowd.uc` **nunca rodam sob `ucode`** nos testes locais — regressões específicas de `ucode-mod-socket` (`AF_PACKET`, `socket.poll`, `SO_BINDTODEVICE`/`ifindex`) só são descobertas em roteador físico/VM.
4. **Subsistema de Portas/AutoWAN, Speedify, ZeroTier/WG-Server e Starlink praticamente descobertos:**
   - `port_topology.sh` tem 0 execução no `run_local_tests.sh` (`test_port_topology_remap.py` órfão) e `ark-autowan-daemon` + `init.d/ark-autowan` têm 0 testes.
   - `speedify.sh` (54 funções) e `init.d/ark-speedify`: 0 testes para instalação, login/conexão, bonding, bypass ou watchdog.
   - `vpn.sh`: 0 testes para ZeroTier (13 funções) e servidor WireGuard (`wireguard_server_setup`, `wireguard_peer_add`, `wireguard_enable/disable`), além do `L66` tautológico em `test_senior_audit_fixes.py` no isolamento `wgclient`.
   - `starlink.sh`, `starlink-telemetry-daemon`, `starlink-telemetry-mailer` e `init.d/starlink-telemetry`: policy routing, DNAT local, coleta e envio SMTP nunca executados em teste.
5. **Scripts de ciclo de vida do sistema (`init.d`, `hotplug.d`, `uci-defaults`):**
   - **9/13 `init.d`**, **9/14 `hotplug.d`** (incluindo `30-wireguard-wan`, `95-ark-cache-invalidate`, `99-ark-doctor`, `99-ark-led-wan`, `55-ark-upnp-resync`) e **7/9 `uci-defaults`** (incluindo `99-ark-router-mwan3`, `99-ark-router-uhttpd`, `99-ark-router-upnp`, `99-ark-router-ntp-clock`, `99-ark-router-doctor`) nunca são executados.
6. **Frontend SPA (`src/`):**
   - **4/7** arquivos de `src/core/` (`rpc.js`, `notifications.js`, `header.js`, `constants.js`) e **9/16** arquivos de `src/modules/` (`devices.js`, `doctor_perf.js`, `ezsetup.js`, `network.js`, `network_modals.js`, `starlink.js`, `storage_wol.js`, `vpn.js`, `wifi.js`) não possuem nenhum teste comportamental JS.

---

## Achados da parte 3

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L7-P0-30` | **P0** | `tests/lab/test_interference_matrix.py:L70-L91` | `test_04` consulta `firewall.@zone[1].network` (sempre `None` no sandbox) com fallback `else "wan"` (tautologia `assertIn("wan", "wan")`); `test_05` nunca chama `run_control` nem código de produção, testando só `mock_uci`. | https://docs.python.org/3/library/unittest.html (`TestCase.assertIn`) |
| `L7-P0-31` | **P0** | `tests/test_senior_audit_fixes.py:L66` | `assertNotIn(".dest='lan'", [ln for ln in ...])` compara igualdade exata com linhas completas de `uci show` em vez de substring — sempre passa mesmo se `wgclient` modo `admin` vazar forwarding irrestrito para `lan`. | https://docs.python.org/3/library/unittest.html (`TestCase.assertNotIn`) |
| `L7-P0-32` | **P0** | `tests/test_harness.py:L698-L759`; `tests/test_hardware_tune.py:L389-L480`; `tests/test_sqm_reliability.py:L676,L691,L854-L889`; `tests/test_wan_matrix.py:L280,L289` | Monkey-patch global de `unittest.TestSuite.run` com `ThreadPoolExecutor(8)` pula silenciosamente `setUpClass`/`tearDownClass`/`setUpModule`/`tearDownModule`, descarta `expectedFailures`/`unexpectedSuccesses`, gera data races em `os.environ["ARK_TEST_ARCH"]` e colisão em arquivos `/tmp` do host. | https://raw.githubusercontent.com/python/cpython/v3.12.0/Lib/unittest/suite.py (`TestSuite.run` L102-L135) |
| `L7-P0-33` | **P0** | `tests/test_hardware_tune.py:L141-L165` | `test_07_rps_mask_calculation_for_all_cores` importa `subprocess` mas nunca executa `ark-hardware-tune` nem `ark_calculate_rps_mask`; calcula a máscara em Python (`L161-L164`) e compara consigo mesmo (100% tautológico). | https://docs.python.org/3/library/unittest.html |
| `L7-P0-34` | **P0** | `tests/deploy_to_vm.ps1:L10,L15,L27,L39,L45,L53` | `$distDir` nunca é definida sob `$ErrorActionPreference = "Stop"`, causando crash garantido em `Join-Path $distDir ...` (`L15`); usa `Invoke-Expression` (`L27,L39,L53`) e omite `chmod +x` em `ip-up.d/*`, `hotplug.d/*/*`, `uci-defaults/*` e `*.uc` (`L45`). | https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/join-path |
| `L7-P0-35` | **P0** | `tests/test_port_topology_remap.py:L1-L831` (omisso em `tests/run_local_tests.sh` e `.github/workflows/lint.yml`) | Única suíte comportamental de `port_topology.sh` (11 testes, 14,8s, 100% verdes) está órfã e nunca é executada pelo runner local nem pelo CI — regressões de lockout em remapeamento WAN1 passam despercebidas. | https://docs.python.org/3/library/unittest.html (`unittest discover`) |
| `L7-P1-30` | **P1** | `tests/mock_uci.py:L194-L342`; `tests/test_harness.py:L124-L188,L469-L470,L499-L518` | `mock_uci.py` grava sem delta `/tmp/.uci`, transforma `revert` (8x em produção), `batch` (5x), `reorder` (25x) e `export` (1x) em no-ops `exit 0`, diverge em `uci add` (`@type[idx]` vs `cfg%02x%04x`) e `uci show` de listas; `fw4`/`nft`/`iptables` no harness são `exit 0` e `sysctl -n` devolve `8388608` fixo. | https://raw.githubusercontent.com/openwrt/uci/master/cli.c (L215-L244,L440-L467); https://raw.githubusercontent.com/openwrt/uci/master/list.c (L144-L180); https://raw.githubusercontent.com/openwrt/uci/master/delta.c |
| `L7-P1-31` | **P1** | `tests/mock_jsonfilter.py:L8-L62` | Stub hardcoded para 5 padrões, ignora `-s`/`-t`/`-l`/`-a`/múltiplos `-e`/`VAR=@.x` e retorna `sys.exit(0)` em JSON inválido (`L34-L35`), mascarando saídas corrompidas. | https://git.openwrt.org/project/jsonpath/ ; https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/jsonfilter/Makefile |
| `L7-P1-32` | **P1** | `tests/test_audit_wave1_wave2.py:L211-L218,L247-L256` | `test_shellcheck_zero_errors_on_root_and_no_sc2221_sc2222` usa `-i` com apenas 6 códigos (`SC1072,SC1073,SC1087,SC2045,SC2144,SC3028`), suprimindo todos os demais erros/bashismos do ShellCheck; `L211-L218` testa snippet copiado em vez de `devices.sh:reboot-prepare`. | https://raw.githubusercontent.com/koalaman/shellcheck/master/shellcheck.1.md (L46-L52, `-i`/`--include`) |
| `L7-P1-33` | **P1** | `tests/test_device_stations.py:L27-L102` + `root/usr/lib/ark/modules/devices.sh:L93-L99` | Backdoor de produção incondicional `/tmp/ark_mock_stations.json` em `devices.sh:L93-L99` torna `test_02` tautológico (só devolve o JSON escrito pelo próprio teste sem exercitar `iw`/`hostapd`/ARP/DHCP leases). | https://openwrt.org/docs/guide-user/base-system/uci |
| `L7-P1-34` | **P1** | Matriz 105 arquivos: `logging.sh` (0/5), `validation.sh` (18/19), `common.sh` (95/139), `dhcp_fingerprint.sh`, `fw3-resync.sh`, `*.uc` (3/3), `speedify.sh`, `vpn.sh` (ZeroTier/WG-server), `starlink.sh`, 9/13 `init.d`, 9/14 `hotplug.d`, 7/9 `uci-defaults`, 13/23 `src/` | 34/105 arquivos de produção sem nenhum teste e 17/105 apenas com grep-estático; ausência crítica em redação de segredos (`ark_mask_sensitive`), validação de entrada, rollback, execução real de `ucode`, daemons auxiliares e módulos SPA. | https://openwrt.org/docs/guide-developer/jshn ; https://nodejs.org/api/test.html |
| `L7-P1-35` | **P1** | `tests/lab/run_vm_all_tests.sh:L2,L61-L78,L150-L163,L185-L296,L257`; `tests/lab/test_vm_matrix_validation.py:L18-L20,L82` | Mock `adguardhome stop()` executa `killall -9 adguardhome uhttpd` matando o LuCI real da VM (`L257`); sobrescreve `/bin/opkg` sem `trap` sob `set -e` (`L150-L163`); acoplado a `opkg` (quebra em 25.12 `apk`) + IP externo fixo + asserção mágica `"Total de Testes Executados: 226"`. | https://openwrt.org/docs/guide-user/base-system/uci |
| `L7-P2-30` | **P2** | `tests/test_wan_matrix.py:L112-L113`; `tests/test_dns_optimization.py:L147-L163`; `tests/test_realtime_telemetry.py:L68-L69,L114-L130`; `tests/test_lite_vs_full_scenarios.py:L46-L51`; `tests/test_firewall_engine.py:L69-L75,L130-L165`; `tests/test_hardware_tune.py:L1649-L1650`; `tests/test_qsdk_t7_bootloop_guards.py:L224-L227` | Pulo silencioso (`return` sem `skipTest` se faltar `node`), loop vazio (`thermal_sensors=[]`), código morto, `test_05` criando fixture YAML sem chamar `sync_adguard_ipv6`, `test_02` chamando `wan-optimize-status` em vez de `features`, `test_07` omitindo `upnp-delete-lease`/`upnp-clear-leases`, e hotplug ignorado validado só por `returncode==0`. | https://docs.python.org/3/library/unittest.html (`TestCase.skipTest`) |
| `L7-P2-31` | **P2** | `tests/test_loop_prevention.py:L1-L133`; `tests/test_md_review_report.py:L1-L56`; `tests/test_audit_wave3.py:L130-L139`; `tests/test_super_manual_p0_fixes.py:L252`; `tests/test_super_manual_p1_fixes.py:L57-L231`; `tests/test_feature_remove_failures.py:L11-L13`; `tests/test_card_accordions.mjs`; `tests/test_ui_capability_sync.cjs:L124`; `tests/test_netwatch.py:L396-L400,L625-L627` | Suítes 100% grep-estáticas ou com alto peso estático, `sed` copiado inline (`p0_fixes:L252`), `aud007` checando só `prompt(` (ignora `alert`/`confirm`), extração frágil de código por `.split()`/`.indexOf()` e scripts JS/Py fora do padrão `node:test`/`unittest` (invisíveis a `discover`). | https://nodejs.org/api/test.html ; https://docs.python.org/3/library/unittest.html |
| `L7-P2-32` | **P2** | `tests/connect_routers_lan.ps1:L94-L104`; `tests/setup_virtualbox_openwrt19.ps1:L186,L194`; `tests/setup_virtualbox_vm.ps1`; `tests/setup_vm_mocks.sh:L49,L67,L85`; `tests/lab/setup_lab_vm.ps1`; `tests/lab/test_persistence_reboot.sh:L85`; `.github/workflows/lint.yml:L5-L7,L34` | Scripts de VM presos a VirtualBox/Windows (0/12 em CI), credenciais de lab hardcoded, retry sem decremento fora do `catch` (`connect_routers_lan.ps1:L94-L104`), `ps -w \| grep -q` sujeito a auto-match (`test_persistence_reboot.sh:L85`), e workflow `lint.yml` apenas `workflow_dispatch`. | https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/join-path |

---

## Referências consultadas

Todas as URLs primárias abaixo foram efetivamente abertas e inspecionadas nesta sessão (`HTTP 200`):

1. **OpenWrt UCI — CLI (`uci_show_value`, `uci_do_add`, subcomandos `revert`/`batch`/`reorder`/`export`):**
   `https://raw.githubusercontent.com/openwrt/uci/master/cli.c` (branch `master`, linhas `L39-L55`, `L215-L244`, `L440-L467`, `L506-L535`)
2. **OpenWrt UCI — Geração de seções anônimas (`uci_fixup_section`, formato `cfg%02x%04x`):**
   `https://raw.githubusercontent.com/openwrt/uci/master/list.c` (branch `master`, linhas `L144-L180`, `L533-L548`)
3. **OpenWrt UCI — Delta staging (`/tmp/.uci` para `revert`/`changes`/`commit`):**
   `https://raw.githubusercontent.com/openwrt/uci/master/delta.c` (branch `master`)
4. **OpenWrt UCI — Documentação oficial de usuário:**
   `https://openwrt.org/docs/guide-user/base-system/uci`
5. **OpenWrt `jsonfilter` / `jsonpath` — Makefile oficial (`openwrt-24.10`) e repositório cgit upstream (`main: fix multiple -e/-t`, `exit 1 on getopt() errors`):**
   `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/jsonfilter/Makefile`
   `https://git.openwrt.org/project/jsonpath/`
6. **OpenWrt `jshn` — Documentação oficial de desenvolvedor:**
   `https://openwrt.org/docs/guide-developer/jshn`
7. **CPython `unittest.TestSuite.run` — Semântica oficial de `_handleModuleFixture`, `_handleClassSetUp` e `TestResult`:**
   `https://raw.githubusercontent.com/python/cpython/v3.12.0/Lib/unittest/suite.py` (tag `v3.12.0`, linhas `L102-L135`)
   `https://docs.python.org/3/library/unittest.html`
8. **ShellCheck — Manual oficial (semântica da flag `-i` / `--include`):**
   `https://raw.githubusercontent.com/koalaman/shellcheck/master/shellcheck.1.md` (branch `master`, linhas `L46-L52`)
9. **Microsoft PowerShell — Documentação oficial de `Join-Path` (validação de `-Path` nulo):**
   `https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/join-path`
10. **Node.js — Documentação oficial do test runner nativo `node:test`:**
    `https://nodejs.org/api/test.html`
