# Auditoria Completa ARK Router v2.2.31 — LOTE 7 (Parte 2: Contratos Funcionais, Verificador e Gerador)

- **Escopo (L7 Parte 2 — `l7-contracts`)**:
  1. `scripts/generate_feature_contracts.py` (1.800 linhas; 1 função Python + 15 blocos lógicos de dados em `FEATURES`)
  2. `tests/verify_feature_contracts.py` (336 linhas; 7 funções Python, incluindo 1 função interna aninhada)
  3. `tests/feature_contracts.yaml` (3.733 linhas; 76 contratos `ARK-*`)
- **Repositório canônico**: `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router` (`HEAD` = `9ed78c34`, tag `v2.2.31`)
- **Confirmação de versão**: `VERSION` = `2.2.31` | `Makefile:L4` `PKG_VERSION:=2.2.31` | `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"` | `tests/feature_contracts.yaml:L2` `version: 2.2.31` (sem divergência no cabeçalho de versão; porém 64 de 76 entradas individuais em `tests/feature_contracts.yaml` e 67 de 69 em `scripts/generate_feature_contracts.py` permanecem congeladas em `1.5.2`).
- **Modo de execução**: Somente leitura sobre o código versionado (`git status --short tests scripts` limpo antes e depois).

## Contagem oficial (comandos reais)

```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router" && \
rg -n '^\s*(async\s+)?def\s+\w+' scripts/generate_feature_contracts.py tests/verify_feature_contracts.py && \
wc -l scripts/generate_feature_contracts.py tests/verify_feature_contracts.py tests/feature_contracts.yaml && \
grep -c '^- id:' tests/feature_contracts.yaml && \
tr -d '\r' < scripts/generate_feature_contracts.py | grep -c '"id": "ARK-'
```

Saída obtida:
```text
tests/verify_feature_contracts.py
42:def load_acl_packages():
55:def parse_contracts_yaml_fallback(text):
64:    def parse_scalar(val):
141:def load_contracts_data(path):
149:def validate_contract_objects(contracts, acl_packages, doc_content=""):
225:def run_negative_self_tests(acl_packages):
271:def verify_contracts():

scripts/generate_feature_contracts.py
1771:def main():
    1800 scripts/generate_feature_contracts.py
     336 tests/verify_feature_contracts.py
    3733 tests/feature_contracts.yaml
    5869 total
76
69
```

| Arquivo | Linhas | Funções / Itens encontrados | Auditados |
|---|---:|---:|---:|
| `scripts/generate_feature_contracts.py` | 1.800 | 1 `def` + 15 blocos lógicos (69 itens em `FEATURES`) | 1/1 + 15/15 |
| `tests/verify_feature_contracts.py` | 336 | 7 `def` (6 de topo + 1 aninhada `parse_scalar`) | 7/7 |
| `tests/feature_contracts.yaml` | 3.733 | 76 contratos `ARK-*` | 76/76 |

---

## 1. Arquivo `scripts/generate_feature_contracts.py`

> **Funções encontradas: 1 | Funções auditadas: 1/1** (contagem via `rg -n '^\s*(async\s+)?def\s+\w+' scripts/generate_feature_contracts.py` -> `1771:def main():`).
> **Blocos lógicos / famílias de dados encontradas: 15 (69 dicionários em `FEATURES`, L14–L1769) | Auditadas: 15/15**.

### Bloco de módulo e estrutura de dados `FEATURES` (`scripts/generate_feature_contracts.py:L1-L1769`) — Nota: D

- **O que faz e papel arquitetural:** Declara metadados do gerador, constantes `REPO_DIR` (`L11`) e `OUTPUT_FILE` (`L12`), e uma lista literal `FEATURES` (`L14-L1769`) contendo 69 dicionários de contratos funcionais organizados em 15 famílias (`ARK-UI` a `ARK-SYS`), originalmente concebida para gerar `tests/feature_contracts.yaml`.
- **Contrato / forma correta de chamar:** Carregado como script CLI (`python3 scripts/generate_feature_contracts.py [--force]`) ou importado para inspecionar `FEATURES`; depende de `os`, `yaml` (`PyYAML` obrigatório, sem fallback) e `sys` (este último **não importado**). Não aceita flag de saída alternativa (`--output`).
- **Chamadores reais e ordem:** Nenhum script de CI/build o chama automaticamente (`rg -n generate_feature_contracts` retorna apenas documentação em `docs/audit/STATUS.md:L69` e `docs/audit/batches/000-bootstrap.md:L25`).
- **Auditoria de engenharia:**
  - **Quebra em runtime (`L7-P0-21`):** `L8-L9` importam apenas `os` e `yaml`, omitindo `import sys`, embora `main()` use `sys.argv` (`L1772`) e `sys.exit(1)` (`L1775`).
  - **Dessincronização severa (`L7-P1-24`):** O docstring em `L4` afirma `"with 70 enumerated functionalities"`, mas `len(FEATURES) == 69` (porque `ARK-VPN-005` foi pulado entre `ARK-VPN-004` em `L1362` e `ARK-VPN-006` em `L1387`). Enquanto isso, `tests/feature_contracts.yaml` evoluiu manualmente para **76 contratos** (+7 exclusivos do YAML, 16 divergentes nos campos, apenas 53 idênticos; diff real `+88/-604` linhas).
  - **Terminações de linha e versões congeladas (`L7-P2-22`):** Todas as 1.800 linhas usam CRLF (`CRLF=1800, LF-only=0`), incompatível com execução direta via shebang `#!/usr/bin/env python3\r` em Linux/OpenWrt (`bad interpreter`). Em `FEATURES`, 67 de 69 itens têm `"version": "1.5.2"` hardcoded (somente `ARK-FW-001` e `ARK-FW-005` foram atualizados para `"2.2.20"`).
  - **Mapeamento integral dos 15 blocos lógicos de `FEATURES`:**
    1. `Family 1: ARK-UI` (`L15-L91`, 3 itens: `ARK-UI-001..003`): `ARK-UI-001` diverge do YAML em 4 campos (`files`, `actions`, `boot_behavior`, `tests`) — faltam 7 arquivos de `src/`/`root/` e ações `features`/`feature-*`.
    2. `Family 2: ARK-WAN` (`L92-L343`, 10 itens: `ARK-WAN-001..010`): `ARK-WAN-001` (12 campos), `ARK-WAN-002` (7 campos), `ARK-WAN-003` (5 campos) e `ARK-WAN-005` (2 campos) divergem do YAML; `ARK-WAN-011` ausente.
    3. `Family 3: ARK-LAN` (`L344-L470`, 5 itens: `ARK-LAN-001..005`): idênticos ao YAML (carregam a imprecisão de `ARK-LAN-002` listar funções shell internas em `actions`).
    4. `Family 4: ARK-IPV6` (`L471-L547`, 3 itens: `ARK-IPV6-001..003`): `ARK-IPV6-001` diverge do YAML em 10 campos (falta `network_ipv6_mwan.sh` e cobertura NAT64/Jool).
    5. `Family 5: ARK-FW` (`L548-L699`, 6 itens: `ARK-FW-001..006`): `ARK-FW-001` e `ARK-FW-005` estão em `2.2.20` e sincronizados; `ARK-FW-006` diverge em 8 campos (gerador ainda descreve quarentena/kill removida do `ark-firewall-guard`).
    6. `Family 6: ARK-SQM` (`L700-L801`, 4 itens: `ARK-SQM-001..004`): `ARK-SQM-001` diverge em 15 campos (gerador ignora `qos-resources.sh`, `qos-ingress.sh`, `cake_mq`, `ark_hfsc_fqcodel.qos`); `ARK-SQM-004` diverge em 2 campos (`files`, `tests`).
    7. `Family 7: ARK-QOS` (`L802-L828`, 1 item: `ARK-QOS-001`): diverge em `dependencies`.
    8. `Family 8: ARK-WIFI` (`L829-L1055`, 9 itens: `ARK-WIFI-001..009`): idênticos ao YAML (`ARK-WIFI-006` e `ARK-WIFI-009` em `state: "simulado"`); `ARK-WIFI-010` e `ARK-WIFI-011` ausentes.
    9. `Family 9: ARK-HW` (`L1056-L1182`, 5 itens: `ARK-HW-001..005`): `ARK-HW-002` diverge em 3 campos (`files`, `services`, `tests` — gerador omite `ark-rainbowd` e `ark-port-ledd`).
    10. `Family 10: ARK-STAR` (`L1183-L1284`, 4 itens: `ARK-STAR-001..004`): idênticos ao YAML (carregam caminhos `temp_data`/`persistent_data` divergentes do daemon real).
    11. `Family 11: ARK-VPN` (`L1285-L1436`, 6 itens: `ARK-VPN-001..004, ARK-VPN-006..007`, pulando `ARK-VPN-005`): idênticos ao YAML (`ARK-VPN-002` declara `/tmp/wg_peer_*.png` inexistente).
    12. `Family 12: ARK-BLOCK` (`L1437-L1488`, 2 itens: `ARK-BLOCK-001..002`): `ARK-BLOCK-001` diverge em 4 campos (`actions`, `uci_configs`, `persistent_data`, `tests`).
    13. `Family 13: ARK-HIST` (`L1489-L1515`, 1 item: `ARK-HIST-001`): idêntico ao YAML.
    14. `Family 14: ARK-DIAG` (`L1516-L1592`, 3 itens: `ARK-DIAG-001..003`): `ARK-DIAG-001` diverge em 11 campos (gerador mantém `state: "funcional"` e modelo antigo de auto-reparo); `ARK-DIAG-004` (NetWatch) e `ARK-DIAG-005` (Telemetria Tempo Real) ausentes.
    15. `Family 15: ARK-SYS` (`L1593-L1769`, 7 itens: `ARK-SYS-001..007`): `ARK-SYS-005` (3 campos), `ARK-SYS-006` (1 campo) e `ARK-SYS-007` (4 campos) divergem; `ARK-SYS-008` e família `ARK-PERF` (`ARK-PERF-006`) ausentes.
- **Confronto com upstream:** Python 3 `sys` precisa ser explicitamente importado antes de acessar `sys.argv`/`sys.exit` (`https://docs.python.org/3/library/sys.html`); `yaml.dump` usa `Dumper` completo em vez de `yaml.safe_dump` (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py` L248–L256).
- **Sugestão:** Como `tests/feature_contracts.yaml` é explicitamente a fonte curada de verdade (`L1773`), decidir arquiteturalmente entre (a) aposentar `generate_feature_contracts.py` como script histórico e mover para `docs/archive/`, ou (b) convertê-lo em gerador/normalizador derivado do próprio YAML ou mantido sincronizado por teste de CI; no mínimo, corrigir `import sys`, normalizar para LF e aceitar `--output` (ver ficha de `main()`).

### `main()` (`scripts/generate_feature_contracts.py:L1771-L1798`) — Nota: D

- **O que faz e papel arquitetural:** Ponto de entrada do gerador de contratos; protege `tests/feature_contracts.yaml` contra sobrescrita acidental sem `--force`, lê `VERSION` e serializa `metadata` + `FEATURES` em YAML via `yaml.dump`.
- **Contrato / forma correta de chamar:** Invocada sem argumentos via `if __name__ == "__main__": main()` (`L1799-L1800`). Lê `sys.argv` (espera `--force`), constantes globais `OUTPUT_FILE`, `REPO_DIR`, `FEATURES` e arquivo `VERSION`. Exit code pretendido: `1` se `OUTPUT_FILE` existir sem `--force`, `0` após escrita bem-sucedida.
- **Chamadores reais e ordem:** Apenas o bloco `__main__` em `scripts/generate_feature_contracts.py:L1799-L1800`. Nenhum outro script chama `main()`.
- **Auditoria de engenharia:**
  - **Bug P0 comprovado (`L7-P0-21`):** `L1772` referencia `sys.argv` e `L1775` referencia `sys.exit(1)` sem `import sys` no arquivo. Ao rodar `python3 scripts/generate_feature_contracts.py`, aborta imediatamente com `NameError: name 'sys' is not defined` (evidência na Seção 5).
  - **Risco destrutivo (`L7-P1-24`):** Se `import sys` for adicionado e `--force` for passado, `L1794-L1795` sobrescrevem diretamente `tests/feature_contracts.yaml` sem backup nem flag `--output`, destruindo 7 contratos curados (`ARK-DIAG-004`, `ARK-DIAG-005`, `ARK-SYS-008`, `ARK-WAN-011`, `ARK-PERF-006`, `ARK-WIFI-010`, `ARK-WIFI-011`) e revertendo 16 contratos editados.
  - **Outros defeitos (`L7-P2-22`):** Usa `yaml.dump` (`Dumper`) em vez de `yaml.safe_dump`; não faz escrita atômica (escreve direto sobre `OUTPUT_FILE`); fallback de versão `active_ver = "1.5.17"` (`L1778`) obsoleto.
- **Confronto com upstream:** Python 3 `sys.argv`/`sys.exit` (`https://docs.python.org/3/library/sys.html`) e PyYAML `safe_dump` (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py` L248–L266).
- **Sugestão:**
  - Problema: `NameError` por falta de `import sys`, ausência de `--output`, escrita não atômica e `yaml.dump` não-safe.
  - Antes (`scripts/generate_feature_contracts.py:L8-L12,L1771-L1796`):
    ```python
    import os
    import yaml

    def main():
        if os.path.exists(OUTPUT_FILE) and "--force" not in sys.argv:
            ...
            sys.exit(1)
        ...
        with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
            yaml.dump(data, f, allow_unicode=True, sort_keys=False, indent=2, width=120)
    ```
  - Depois:
    ```python
    import argparse
    import os
    import sys
    import yaml

    def main(argv=None):
        ap = argparse.ArgumentParser()
        ap.add_argument("--force", action="store_true")
        ap.add_argument("-o", "--output", default=OUTPUT_FILE)
        args = ap.parse_args(argv)
        if os.path.exists(args.output) and not args.force:
            print(f"[PROTEÇÃO LOTE 001] {args.output} já existe e possui curadoria manual.")
            print("Use '--force' ou '-o <caminho>' explicitamente.")
            sys.exit(1)
        ...
        tmp_path = args.output + ".tmp"
        with open(tmp_path, "w", encoding="utf-8", newline="\n") as f:
            yaml.safe_dump(data, f, allow_unicode=True, sort_keys=False, indent=2, width=120)
        os.replace(tmp_path, args.output)
    ```
  - Impacto: Elimina crash imediato (`NameError`), permite geração segura para comparação/CI sem risco de corromper `tests/feature_contracts.yaml` e garante LF consistente.

---

## 2. Arquivo `tests/verify_feature_contracts.py`

> **Funções encontradas: 7 | Funções auditadas: 7/7** (contagem via `rg -n '^\s*(async\s+)?def\s+\w+' tests/verify_feature_contracts.py`).

### `load_acl_packages()` (`tests/verify_feature_contracts.py:L42-L53`) — Nota: C

- **O que faz e papel arquitetural:** Carrega o JSON de ACL `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json` e devolve um `set` com os nomes de pacotes UCI listados em `read.uci` e `write.uci`.
- **Contrato / forma correta de chamar:** Sem parâmetros; lê global `ACL_FILE` (`L20`). Retorna `set[str]` (ou `set()` vazio se `ACL_FILE` não existir). Pode levantar `json.JSONDecodeError` ou `OSError` se o JSON estiver corrompido.
- **Chamadores reais e ordem:** Chamada apenas por `verify_contracts()` em `tests/verify_feature_contracts.py:L290`, cujo resultado é repassado a `validate_contract_objects()` (`L296`) e `run_negative_self_tests()` (`L297`).
- **Auditoria de engenharia (`L7-P1-22`):**
  - **Fusão `read`/`write`:** O loop `for section in ["read", "write"]` (`L49-L52`) colapsa permissões de leitura e escrita num único conjunto; um pacote liberado apenas para `read` passa silenciosamente mesmo que o contrato declare `can_modify` sobre esse pacote.
  - **Ignora outras ACLs e escopos:** Lê somente `luci-app-equipe-dashboard.json` e somente a chave `uci`, ignorando completamente `root/usr/share/rpcd/acl.d/ark-theme.json` (`luci-access` -> `/usr/libexec/ark-theme-ro` e `/usr/sbin/equipe-dashboard-control`), bem como os escopos `ubus` e `file` (onde residem todos os `rpc_endpoints` ubus e o executável `equipe-dashboard-control`).
  - **Falha silenciosa:** Se `ACL_FILE` desaparecer (`L43-L44`), retorna `set()` sem erro, degradando a ausência total de ACL para simples avisos informativos.
- **Confronto com upstream:** Em `openwrt/rpcd` (`master`), `rpc_login_setup_acl_file` (`https://raw.githubusercontent.com/openwrt/rpcd/master/session.c` L1050–L1070) carrega **todos** os arquivos de `/usr/share/rpcd/acl.d/*.json`, e `rpc_login_setup_acl_scope` (`session.c` L993–L1047) concede permissões separadas por escopo (`uci`, `ubus`, `file`) e operação (`read` vs `write`, sendo que `write` implica `read` em `L986-L987`, nunca o inverso). No backend UCI (`https://raw.githubusercontent.com/openwrt/rpcd/master/uci.c` L330–L349, L1508–L1509), mutações exigem `rpc_session_access(sid, "uci", config, "write")` e retornam `UBUS_STATUS_PERMISSION_DENIED` se houver apenas `read`. Ver também schema canônico em `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json` (paridade verificada com HTTP 200 em `openwrt-25.12`).
- **Sugestão:**
  - Problema: Não carrega todos os `acl.d/*.json`, não separa `read`/`write` nem extrai `ubus`/`file`, e silencia ausência do arquivo.
  - Antes (`tests/verify_feature_contracts.py:L42-L53`):
    ```python
    def load_acl_packages():
        if not os.path.isfile(ACL_FILE):
            return set()
        ...
        for section in ["read", "write"]:
            for p in app_data.get(section, {}).get("uci", []):
                pkgs.add(p)
        return pkgs
    ```
  - Depois:
    ```python
    def load_acl_inventory(acl_dir=os.path.dirname(ACL_FILE)):
        inv = {"files": {}, "uci_read": set(), "uci_write": set(), "ubus": {}, "file_exec": set()}
        for fn in sorted(os.listdir(acl_dir)):
            if not fn.endswith(".json"):
                continue
            data = json.load(open(os.path.join(acl_dir, fn), encoding="utf-8"))
            inv["files"][fn[:-5]] = data
            for grp in data.values():
                if not isinstance(grp, dict):
                    continue
                for perm in ("read", "write"):
                    sec = grp.get(perm, {})
                    for p in sec.get("uci", []):
                        inv[f"uci_{perm}"].add(p)
                        if perm == "write":
                            inv["uci_read"].add(p)
                    for obj, meths in sec.get("ubus", {}).items():
                        inv["ubus"].setdefault(obj, set()).update(meths)
                    for fp, ops in sec.get("file", {}).items():
                        if "exec" in ops:
                            inv["file_exec"].add(fp)
        return inv
    ```
  - Impacto: Permite validar `acls`, `rpc_endpoints` (ubus + `file.exec`) e permissão `write` para `can_modify` em conformidade real com o `rpcd` upstream.

### `parse_contracts_yaml_fallback(text)` (`tests/verify_feature_contracts.py:L55-L138`) — Nota: D

- **O que faz e papel arquitetural:** Parser YAML manual sem dependências externas usado como fallback quando `PyYAML` não está instalado, destinado a produzir a mesma estrutura `{"metadata": {...}, "features": [...]}` que `yaml.safe_load`.
- **Contrato / forma correta de chamar:** Recebe `text: str` (conteúdo completo de `tests/feature_contracts.yaml`). Retorna `dict` com chaves `"metadata"` e `"features"`. Não lê globais nem faz I/O.
- **Chamadores reais e ordem:** Chamada por `load_contracts_data()` (`tests/verify_feature_contracts.py:L146`) quando `yaml is None`. Indiretamente consumida por `verify_contracts()` (`L281`) e por `scripts/generate_feature_audit_md.py:L17,L23` (`from verify_feature_contracts import load_contracts_data`), que regenera `docs/FEATURE_AUDIT_AND_REBOOT.md`.
- **Auditoria de engenharia (`L7-P0-22`):**
  - **Corrupção comprovada de 5 contratos reais no YAML atual:** Ao comparar `yaml.safe_load(raw)` vs `parse_contracts_yaml_fallback(raw)` sobre o `tests/feature_contracts.yaml` atual, **5 campos divergem silenciosamente**:
    1. `ARK-WAN-008.purpose` (`L578-L580`)
    2. `ARK-LAN-001.purpose` (`L715-L717`)
    3. `ARK-WIFI-006.hw_limitations` (`L1925-L1927`)
    4. `ARK-SYS-001.purpose` (`L3161-L3163`)
    5. `ARK-SYS-004.purpose` (`L3297-L3299`)
    Causa-raiz: quando um texto contém `: ` e excede `width=120`, o PyYAML serializa o escalar entre aspas simples quebrado em múltiplas linhas (`'...\n    ...'`, com apóstrofos internos escapados como `''`). Na 1ª linha (`L112`), `parse_scalar(v_str)` vê `'` no início mas não no fim, portanto **não remove as aspas nem converte `''` -> `'`**. Nas linhas seguintes (`L132-L133`), `cur_feat[cur_key] = cur_feat[cur_key] + " " + sub` apenas concatena o texto bruto, deixando aspas simples externas e `''` duplicados no valor final (ex.: `"'Atribuir apelidos customizados (ex: ''TV Sala'', ''Celular João'')...'"`). Se `scripts/generate_feature_audit_md.py` rodar sem PyYAML, essa corrupção é gravada diretamente em `docs/FEATURE_AUDIT_AND_REBOOT.md`.
  - **Descarte silencioso de listas indentadas a 4 espaços e continuações de item de lista:** `L113` só reconhece `line.startswith("  - ")` (2 espaços). Se um editor ou formatador YAML gerar listas padrão com 4 espaços (`    - item`), o fluxo cai em `L125` (`elif line.startswith("    "):`), que só trata `cur_key == "uci_configs"` ou `isinstance(..., str)` — todos os itens da lista são **silenciosamente ignorados**. O mesmo ocorre se qualquer item longo de lista (`can_modify`, `cannot_modify`, `files`) quebrar em duas linhas (`    continuação`): como `cur_feat[cur_key]` é `list`, `L132` é falso e a 2ª linha desaparece.
  - **Fragilidade estrutural adicional:** `L82` e `L85` exigem `line == "metadata:"` e `line == "features:"` sem espaços à direita; se `uci_configs` tiver `sections: []` inline (`L128`), `sub == "sections:"` não casa e nada trata `sections: []` (funciona por acidente só porque `cur_uci` já inicia com `[]`).
- **Confronto com upstream:** Na especificação YAML 1.2.2 (`https://yaml.org/spec/1.2.2/` §7.3.2 Single-Quoted Style) e no scanner oficial do PyYAML (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/scanner.py` L1134–L1247, `scan_flow_scalar` / `scan_flow_scalar_non_spaces` / `scan_flow_scalar_spaces`), escalares com aspas simples podem abranger múltiplas linhas com dobramento de quebra de linha em espaço (`L1245-L1246`) e desescape de `''` -> `'` (`L1196-L1198`) somente após localizar a aspa de fechamento.
- **Sugestão:**
  - Problema: Concatenação cega sem fechar/desescapar escalares multilinha entre aspas e descarte silencioso de listas indentadas/quebradas.
  - Antes (`tests/verify_feature_contracts.py:L109-L134`):
    ```python
    if v_str == "":
        cur_feat[k] = []
    else:
        cur_feat[k] = parse_scalar(v_str)
    ...
    elif line.startswith("    "):
        sub = line.strip()
        ...
        elif cur_key and isinstance(cur_feat.get(cur_key), str):
            cur_feat[cur_key] = cur_feat[cur_key] + " " + sub
    ```
  - Depois: acumular o escalar bruto (sem aplicar `parse_scalar` prematuramente quando começar com `'`/`"` sem fechar) e finalizar via `parse_scalar()` ao mudar de chave/item ou ao final do arquivo; além disso, aceitar `sub.startswith("- ")` em `L125` para listas genéricas quando `isinstance(cur_feat.get(cur_key), list)` e concatenar continuações no último elemento `cur_feat[cur_key][-1]` quando `sub` não começar com `- `. Adicionar teste de paridade `parse_contracts_yaml_fallback(raw) == yaml.safe_load(raw)` na suíte local.
  - Impacto: Elimina corrupção silenciosa em 5 contratos reais e evita perda silenciosa de dados quando PyYAML não está instalado.

### `parse_scalar(val)` (`tests/verify_feature_contracts.py:L64-L76`, aninhada em `parse_contracts_yaml_fallback`) — Nota: C

- **O que faz e papel arquitetural:** Converte um fragmento textual YAML de linha única para tipos básicos Python (`list` vazia `[]`, `bool`, `str` sem aspas ou `int`).
- **Contrato / forma correta de chamar:** Recebe `val: str`; retorna `list | bool | str | int`. Usada internamente em `L92`, `L99`, `L112`, `L116`, `L124`, `L131`.
- **Chamadores reais e ordem:** Exclusivamente `parse_contracts_yaml_fallback()` em 6 pontos (`L92`, `L99`, `L112`, `L116`, `L124`, `L131`).
- **Auditoria de engenharia (`L7-P0-22`):**
  - `L72-L73`: `if (val.startswith("'") and val.endswith("'")) or (val.startswith('"') and val.endswith('"')): return val[1:-1].replace("''", "'")` possui três bugs: (1) para `val == "'"` (1 caractere), retorna `""` por falta de `len(val) >= 2`; (2) em strings com aspas duplas (`"..."`), aplica `.replace("''", "'")` indevidamente (corrompendo `''` literal dentro de aspas duplas) e **não** desescapa `\"`, `\\`, `\n`, `\t`; (3) não remove comentários inline (`# ...`) em escalares sem aspas.
  - Não trata `null`/`~`/`Null`/`NULL` (retorna string `"null"`), nem inteiros negativos (`-1`), floats (`1.0`) ou booleanos YAML 1.1 (`TRUE`/`FALSE`/`yes`/`no`/`on`/`off`).
- **Confronto com upstream:** `yaml/pyyaml` `lib/yaml/resolver.py` (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/resolver.py` L171–L204) resolve `bool` (`yes|no|true|false|on|off` case variants) e `null` (`~|null|Null|NULL|""`), e `lib/yaml/scanner.py` (`L1196-L1206`) separa estritamente regras de escape entre aspas simples (`''`) e duplas (`\`).
- **Sugestão:**
  - Problema: Tratamento incorreto de aspas duplas, string de 1 caractere, `null` e escapes.
  - Antes (`tests/verify_feature_contracts.py:L72-L76`):
    ```python
    if (val.startswith("'") and val.endswith("'")) or (val.startswith('"') and val.endswith('"')):
        return val[1:-1].replace("''", "'")
    if val.isdigit():
        return int(val)
    return val
    ```
  - Depois:
    ```python
    if val in ("null", "Null", "NULL", "~"):
        return None
    if len(val) >= 2 and val.startswith("'") and val.endswith("'"):
        return val[1:-1].replace("''", "'")
    if len(val) >= 2 and val.startswith('"') and val.endswith('"'):
        return json.loads(val)
    if re.fullmatch(r"-?[0-9]+", val):
        return int(val)
    return val
    ```
  - Impacto: Garante desescape correto de strings double-quoted (reutilizando `json.loads`, já importado no arquivo), trata `null` e evita erro em tokens de 1 caractere.

### `load_contracts_data(path)` (`tests/verify_feature_contracts.py:L141-L146`) — Nota: B

- **O que faz e papel arquitetural:** Lê o arquivo YAML em UTF-8 e despacha o parsing para `yaml.safe_load` (quando PyYAML está disponível) ou para `parse_contracts_yaml_fallback`.
- **Contrato / forma correta de chamar:** Recebe `path: str`. Retorna `dict` (ou `None`/escalar se o YAML for vazio/malformado com PyYAML!). Lê global `yaml` (`L13-L15`).
- **Chamadores reais e ordem:** Chamada por `verify_contracts()` (`tests/verify_feature_contracts.py:L281`) e importada diretamente por `scripts/generate_feature_audit_md.py:L17,L23`.
- **Auditoria de engenharia (`L7-P2-21`):**
  - Se `path` estiver vazio ou contiver apenas comentários, `yaml.safe_load(raw)` retorna `None` (diferente do fallback, que retorna `{"metadata": {}, "features": []}`). `load_contracts_data` não valida `isinstance(data, dict)`, fazendo com que `verify_contracts()` falhe com `AttributeError: 'NoneType' object has no attribute 'get'` em `L286` (fora do `try/except` de `L280-L284`).
- **Confronto com upstream:** `yaml.safe_load` em PyYAML (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py` L117–L125) delega para `load(stream, SafeLoader)` e retorna `None` para streams vazios (documentado pela especificação YAML para documento vazio).
- **Sugestão:**
  - Problema: Retorno `None` ou não-`dict` não tratado causa exceção não capturada nos chamadores.
  - Antes (`tests/verify_feature_contracts.py:L141-L146`):
    ```python
    def load_contracts_data(path):
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read()
        if yaml is not None:
            return yaml.safe_load(raw)
        return parse_contracts_yaml_fallback(raw)
    ```
  - Depois:
    ```python
    def load_contracts_data(path):
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read()
        data = yaml.safe_load(raw) if yaml is not None else parse_contracts_yaml_fallback(raw)
        if not isinstance(data, dict):
            raise ValueError(f"Raiz YAML inválida em {path}: esperado mapeamento, obtido {type(data).__name__}")
        return data
    ```
  - Impacto: Converte crash não tratado (`AttributeError`) em erro fatal limpo capturado em `verify_contracts():L282`.

### `validate_contract_objects(contracts, acl_packages, doc_content="")` (`tests/verify_feature_contracts.py:L149-L222`) — Nota: C

- **O que faz e papel arquitetural:** Núcleo de validação do catálogo de contratos: checa metadados (`canonical_repo`, `total_features`), unicidade de IDs, presença das 23 chaves obrigatórias, estado permitido, tipos de 3 campos (`files`, `profiles`, `real_hw_required`), integridade referencial de `relations`, existência de `files`, cobertura UCI na ACL e menção do ID em `docs/FEATURE_AUDIT_AND_REBOOT.md`.
- **Contrato / forma correta de chamar:** Recebe `contracts: dict`, `acl_packages: set[str]`, `doc_content: str = ""`. Lê globais `REQUIRED_KEYS`, `VALID_STATES`, `REPO_DIR`, `AUDIT_DOC`. Retorna tupla `(seen_ids: set[str], errors: list[str], warnings: list[str])`.
- **Chamadores reais e ordem:** Chamada em `verify_contracts()` (`L296`) com os contratos reais e em `run_negative_self_tests()` (`L255`) com um contrato sintético inválido (`doc_content=""`).
- **Auditoria de engenharia (`L7-P1-21`, `L7-P1-22`, `L7-P2-21`):**
  - **Cegueira funcional completa (aprova contratos órfãos):**
    1. **Nunca valida `actions` nem `rpc_endpoints`** contra `root/usr/sbin/equipe-dashboard-control`, `root/usr/lib/ark/modules/*.sh` ou escopos `ubus`/`file` das ACLs — permitindo que os 5 contratos órfãos (`ARK-SYS-008`, `ARK-WAN-011`, `ARK-PERF-006`, `ARK-WIFI-010`, `ARK-WIFI-011`) passem com **0 erros e 0 avisos** (`L7-P0-23`).
    2. **Nunca verifica se os arquivos listados em `tests` existem** (nem se citam o módulo/ação do contrato), nem valida `acls`, `services`, `temp_data`, `persistent_data` ou `version`.
    3. **Checagem de documentação por mero substring grep (`L219`):** `if doc_content and f_id not in doc_content:` é satisfeita se o ID aparecer apenas como referência cruzada em outra ficha, e é **pulada silenciosamente** se `docs/FEATURE_AUDIT_AND_REBOOT.md` não existir (`doc_content == ""`).
    4. **Validação de tipos incompleta e crashes com `None`:** Apenas 3 das 23 chaves têm tipo verificado (`files`, `profiles`, `real_hw_required`). Se `relations:` ou `uci_configs:` estiverem como `null` no YAML (sem `[]`), `feat.get("relations", [])` retorna `None` (pois a chave existe) e estoura `TypeError: 'NoneType' object is not iterable` em `L199` ou `L212`. Se `declared_total` for texto não-numérico, `int(declared_total)` em `L161` gera `ValueError` não capturado.
    5. **Existência de arquivo frágil (`L204-L209`):** Usa `os.path.exists()` (aceita diretórios, não apenas arquivos regulares), aplica fallback implícito para `root/<rel_file>` e não valida contenção dentro de `REPO_DIR` (`../../etc/passwd` passaria).
    6. **Heurística incompleta de `canonical_repo` (`L158`):** Checa `":/" in canon_repo or canon_repo.startswith("/Users/")`, mas deixa passar caminhos de máquina Linux (`/home/...`, `/root/...`) e Windows com contrabarra (`C:\Users\...`).
    7. **Whitelist UCI desatualizada e permissiva (`L214-L216`):** Só emite `warning` (nunca falha o exit code) e exclui `["system", "uhttpd", "nlbwmon", "upnpd", "adblock", "zerotier", "usteer"]`, sendo que `"system"` já consta na ACL `luci-app-equipe-dashboard.json` (`read.uci` e `write.uci`).
    8. **Auto-relação não bloqueada (`L199-L201`):** `rel_id == f_id` é aceito porque `f_id in seen_ids`.
- **Confronto com upstream:** Python 3 `os.path.isfile` e `os.path.commonpath`/`os.path.realpath` (`https://docs.python.org/3/library/os.path.html`); `openwrt/rpcd` ACL enforcement (`https://raw.githubusercontent.com/openwrt/rpcd/master/uci.c` L330–L349, L1508–L1509).
- **Sugestão:**
  - Problema: Validação estrutural rasa que não detecta ações/RPCs/testes órfãos, aceita diretórios/traversal em `files`, quebra em campos `null` e usa whitelist UCI redundante.
  - Antes (`tests/verify_feature_contracts.py:L157-L162,L199-L217`):
    ```python
    if ":/" in canon_repo or canon_repo.startswith("/Users/"):
        ...
    for rel_id in feat.get("relations", []):
        if rel_id not in seen_ids: ...
    for rel_file in feat.get("files", []) if isinstance(files_list, list) else []:
        full_path = os.path.join(REPO_DIR, rel_file)
        if not os.path.exists(full_path): ...
    ```
  - Depois: validar contenção com `os.path.realpath()` + `os.path.isfile()`, proteger `feat.get("relations") or []` e `feat.get("uci_configs") or []`, bloquear `rel_id == f_id`, verificar `os.path.isfile()` de cada entrada em `tests`, e cruzar ações/RPCs `equipe-dashboard-control` contra o extrator real do dispatcher + `handle_*()` (elevando ação/RPC inexistente a **erro fatal**).
  - Impacto: Bloqueia automaticamente no CI (`tests/run_local_tests.sh` e `scripts/offline-review.sh`) todos os 5 contratos órfãos atuais e impede novas divergências silenciosas entre catálogo e código.

### `run_negative_self_tests(acl_packages)` (`tests/verify_feature_contracts.py:L225-L268`) — Nota: B

- **O que faz e papel arquitetural:** Constrói um contrato deliberadamente inválido (`ARK-BAD-001`) e verifica se `validate_contract_objects()` dispara 7 gatilhos de rejeição (`canonical_repo`, `total_features`, `Estado inválido`, `profiles`, `real_hw_required`, `Relação órfã`, `Arquivo não encontrado`).
- **Contrato / forma correta de chamar:** Recebe `acl_packages: set[str]`. Retorna `(ok: bool, msg: str)`.
- **Chamadores reais e ordem:** Chamada por `verify_contracts()` em `tests/verify_feature_contracts.py:L297` após validar os contratos reais.
- **Auditoria de engenharia (`L7-P2-21`):**
  - Cobertura parcial das próprias regras do validador: não exercita chave obrigatória ausente (`L179-L181`), ID duplicado (`L169-L170`), `files: []` vazio (`L190-L191`), `doc_content` sem ID (`L219-L220`), nem validação de `parse_contracts_yaml_fallback()`.
  - Casamento por substring frouxo (`L266`: `any(trig in e for e in neg_errors)`) onde `"profiles"` ou `"total_features"` casaria qualquer texto que contenha essas palavras.
  - Por não testar o fallback parser com escalar single-quoted multilinha, nunca pegou o bug `L7-P0-22`.
- **Confronto com upstream:** Boas práticas de testes negativos em Python (`unittest`/`pytest`); sem API upstream específica envolvida além de `validate_contract_objects()`.
- **Sugestão:**
  - Problema: Self-test omite 5 ramos reais de `validate_contract_objects()` e não testa o parser fallback.
  - Antes (`tests/verify_feature_contracts.py:L256-L264`): lista fixa de 7 substrings sobre um único objeto `bad_contract`.
  - Depois: acrescentar casos negativos para chave ausente, ID duplicado, `files: []`, ID ausente em `doc_content`, ação RPC órfã e um teste de round-trip do `parse_contracts_yaml_fallback()` com string single-quoted multilinha e apóstrofo escapado (`''`).
  - Impacto: Impede regressões no próprio verificador e no parser fallback zero-dep.

### `verify_contracts()` (`tests/verify_feature_contracts.py:L271-L332`) — Nota: B

- **O que faz e papel arquitetural:** Orquestrador CLI do verificador: carrega `tests/feature_contracts.yaml`, `ACL_FILE` e `docs/FEATURE_AUDIT_AND_REBOOT.md`, executa `validate_contract_objects()` + `run_negative_self_tests()`, imprime relatório em 4 etapas e retorna `True`/`False` para `sys.exit(0 if success else 1)`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê globais `CONTRACTS_FILE`, `AUDIT_DOC`, `yaml`. Retorna `bool`. Executada via `if __name__ == "__main__"` (`L334-L336`).
- **Chamadores reais e ordem:**
  - `tests/run_local_tests.sh:L121`: `"$PYTHON_CMD" "$SCRIPT_DIR/verify_feature_contracts.py"` (gate de testes locais).
  - `scripts/offline-review.sh:L366`: `run_step "verify_feature_contracts.py" "$PYTHON_BIN" "$REPO_DIR/tests/verify_feature_contracts.py"` (gate offline).
- **Auditoria de engenharia (`L7-P2-21`):**
  - `L286`: `features = contracts.get("features", [])` fica fora do `try/except` (`L280-L284`), estourando `AttributeError` não tratado se `CONTRACTS_FILE` for vazio (`yaml.safe_load` retorna `None`).
  - `L291-L294` e `L324-L327`: Se `docs/FEATURE_AUDIT_AND_REBOOT.md` não existir, imprime apenas `[INFO] ... será sincronizada na etapa seguinte` e retorna `True` (exit 0), permitindo CI verde sem documentação viva.
  - `L318-L319`: `for w in warnings[:10]:` oculta silenciosamente avisos além do 10º sem imprimir `... e mais N avisos` (diferente de `L306-L307` que avisa sobre erros truncados).
  - `L321`: Imprime `"Zero divergências entre código, ACLs e catálogo!"` mesmo quando 5 contratos têm ações/RPCs órfãos e 72 ações reais não possuem contrato — criando falsa sensação de cobertura no CI.
- **Confronto com upstream:** `yaml.safe_load` retornando `None` em documento vazio (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py` L117–L125).
- **Sugestão:**
  - Problema: Crash em YAML vazio, silêncio na ausência de `AUDIT_DOC`, truncamento silencioso de `warnings` e mensagem superestimada em `[3/4]`.
  - Antes (`tests/verify_feature_contracts.py:L291-L294,L318-L328`):
    ```python
    if os.path.isfile(AUDIT_DOC):
        with open(AUDIT_DOC, "r", encoding="utf-8") as df:
            doc_content = df.read()
    ...
    for w in warnings[:10]:
        print(f"    - {w}")
    ```
  - Depois: tratar ausência de `AUDIT_DOC` como erro (ou requerer flag `--allow-missing-doc`), informar `... e mais {len(warnings) - 10} avisos` quando `len(warnings) > 10`, e renomear a mensagem `[3/4]` para refletir exatamente o que foi verificado.
  - Impacto: Elimina falso positivo de CI quando a documentação some e torna a saída honesta e completa.

---

## 3. Cruzamento Completo de `tests/feature_contracts.yaml` (76/76 Contratos)

> **Contratos encontrados: 76 | Contratos auditados: 76/76** (contagem via `grep -c '^- id:' tests/feature_contracts.yaml` -> `76`).

### 3.1. Tipo de verificação real (grep estático vs comportamento)

1. **No próprio `tests/verify_feature_contracts.py`:** **100% estrutural / estático** (verifica apenas chaves do YAML, existência de caminhos em `files`, presença de substring `ARK-*` em `docs/FEATURE_AUDIT_AND_REBOOT.md` e pacote UCI na ACL como aviso). **Não executa nenhum código shell/JS/ucode e não valida `actions`, `rpc_endpoints`, `services`, `tests`, `temp_data` nem `persistent_data`.**
2. **Nos 22 arquivos listados no campo `tests:` dos 76 contratos:**
   - **71 de 76 contratos (93,4%)** citam `tests/test_wan_matrix.py` (2.072 linhas, 46 `def test_*`, híbrido com `subprocess` + leitura estática). Porém, em **42 desses 71 contratos**, `tests/test_wan_matrix.py` **não contém referência a nenhuma ação nem módulo específico do contrato** — o campo `tests:` foi preenchido em massa como placeholder no gerador original (`v1.5.2`).
   - Classificação real dos 22 arquivos citados em `tests:` (todos existem no disco):
     - **Comportamental / híbrido com `subprocess` (8 arquivos Python):** `tests/test_wan_matrix.py` (46 `def test_`, 5 `subprocess`, citado 71×), `tests/test_sqm_reliability.py` (52 `def test_`, 2 `subprocess`, 2×), `tests/test_netwatch.py` (19 `def test_`, 5 `subprocess`, 2×), `tests/test_super_manual_p0_fixes.py` (17 `def test_`, 1 `subprocess`, 2×), `tests/test_multicore_optimization.py` (11 `def test_`, 5 `subprocess`, 2×), `tests/test_realtime_telemetry.py` (8 `def test_`, 6 `subprocess`, 1×), `tests/test_qos_package_deps.py` (7 `def test_`, 2 `subprocess`, 1×), `tests/test_led_service_lifecycle.py` (1 `def test_`, 1 `subprocess`, 1×), `tests/test_feature_remove_failures.py` (script procedural sem `def test_`, 2 `subprocess`, 1×) -> 9 arquivos com `subprocess`.
     - **Unitário Python / estático sem `subprocess` (11 arquivos Python):** `tests/test_qos_resources.py` (25 `def test_`, 1×), `tests/test_doctor_safety.py` (22 `def test_`, 4×), `tests/test_firewall_engine.py` (14 `def test_`, 3×), `tests/test_qos_benchmark.py` (13 `def test_`, 1×), `tests/test_port_topology_remap.py` (11 `def test_`, 1×), `tests/test_post_upgrade_safeguards.py` (7 `def test_`, 2×), `tests/test_qos_ingress.py` (7 `def test_`, 1×), `scripts/qa_visual_matrix.py` (0 `def test_`, 1×), `scripts/verify_led_ui.py` (0 `def test_`, 2×), `scripts/verify_theme_overview.py` (0 `def test_`, 1×), `tests/capture_feature_toggle_fixture.py` (0 `def test_`, 2× — utilitário de captura de fixture, não é teste com asserções).
     - **JS / Node runtime / DOM (2 arquivos):** `scripts/verify_dom_progressive.mjs` (1×), `tests/test_ui_capability_sync.cjs` (1×).

### 3.2. Contratos órfãos (apontam para ações, RPCs ou símbolos inexistentes no código real)

Todos os **5 contratos órfãos** abaixo residem em `tests/feature_contracts.yaml:L3483-L3733` (exclusivos do YAML, ausentes do gerador) e passaram em `verify_feature_contracts.py` com **0 erros e 0 avisos** (`L7-P0-23`):

1. **`ARK-SYS-008`** (`tests/feature_contracts.yaml:L3483-L3531`):
   - Ações órfãs: `ntp-sync` (`L3494`) e `ntp-save` (`L3495`) **não existem** em `handle_system()`. As ações reais em `root/usr/lib/ark/modules/system.sh:L2240-L2254` são `ntp-status`, `ntp-sync-browser`, `ntp-configure-smart`, `ntp-intercept-toggle`, `time-save-clock|clock-save`.
   - Caminho persistente órfão: `persistent_data`/`can_modify` declaram `/etc/ark-clock-epoch` (`L3512,L3517`), mas `root/etc/init.d/ark-clock-preserver:L11` usa `EPOCH_FILE="/etc/ark-clock.epoch"` (com ponto).
   - Comportamento de boot incorreto: `boot_behavior` (`L3514`) afirma `START=11`, mas `root/etc/init.d/ark-clock-preserver:L7` define `START=01`.
2. **`ARK-WAN-011`** (`tests/feature_contracts.yaml:L3532-L3583`):
   - Ações órfãs: `ipv6-npt-status` (`L3542`) e `ipv6-npt-set` (`L3543`) **não existem** no repositório.
   - RPC endpoint órfão: `/usr/sbin/equipe-dashboard-control ipv6-npt-*` (`L3545`) não casa com nenhum ramo em `handle_network()`. As ações reais de IPv6 em `root/usr/lib/ark/modules/network.sh:L2789-L2807` são `sync-ipv6-firewall`, `ipv6-status`, `ipv6-mode-set`, `ipv6-relay-toggle`, `ipv6-device-toggle`, `ipv6-disable-full`.
3. **`ARK-PERF-006`** (`tests/feature_contracts.yaml:L3584-L3630`):
   - Ação e RPC endpoint órfãos: `dns-cache-set` (`L3592`) e `/usr/sbin/equipe-dashboard-control dns-cache-set` (`L3595`) **não existem** nem no dispatcher `root/usr/sbin/equipe-dashboard-control:L280-L343` nem em `root/usr/lib/ark/modules/system.sh`. O ajuste real de `cachesize` reside em `dns-turbo-save` (`system.sh:L1199,L2087`) e `network-capacity-save` (`system.sh:L1486,L2104`).
   - UCI incorreto: `uci_configs` (`L3604-L3606`) cita `equipe_dashboard.state`, mas `system.sh:L1199,L1486` persiste `equipe_perf.settings.saved_dns_cachesize`.
4. **`ARK-WIFI-010`** (`tests/feature_contracts.yaml:L3631-L3681`):
   - Ação órfã: `wifi-roaming-set` (`L3640`) **não existe** em `root/usr/lib/ark/modules/wifi.sh` (as ações reais são `wifi-roaming-status` em `L1620` e `wifi-roaming-toggle` em `L1651`).
   - Wildcard superabrangente: `rpc_endpoints` (`L3643`) usa `/usr/sbin/equipe-dashboard-control wifi-*`, mascarando 11 ações Wi-Fi sem contrato explícito.
5. **`ARK-WIFI-011`** (`tests/feature_contracts.yaml:L3682-L3733`):
   - Ações e RPC endpoint órfãos: `wifi-smart-enhance` (`L3691`), `wifi-smart-enhance-status` (`L3692`) e `/usr/sbin/equipe-dashboard-control wifi-smart-enhance*` (`L3694`) **não existem** em `wifi.sh`. As ações reais em `root/usr/lib/ark/modules/wifi.sh:L2588-L2591` são `wifi-enhancer-status` e `wifi-enhancer-upgrade`.
   - `temp_data` órfão: declara `/tmp/ark_wifi_enhance.status` e `/tmp/ark_wifi_enhance.log` (`L3713-L3714`), mas `wifi.sh:L241,L358-L359` usa `/tmp/ark_wifi_enhancer.status` e `/tmp/ark_wifi_enhancer.lock`.

**Descolamentos semânticos adicionais (contratos parcialmente divergentes, `L7-P1-25`):**
- **`ARK-UI-001`** (`L7-L82`): `actions` cita `rpc.js poll()`, mas `src/core/rpc.js` (16 linhas) só declara constantes `rpc.declare(...)` e **não possui função `poll()`**.
- **`ARK-SQM-002`** (`L1488-L1530`): `actions` cita `wan-optimize-set sqm_up=... sqm_down=...`, mas `root/usr/lib/ark/modules/network.sh:L2066-L2067` só aceita `sqm_upload` e `sqm_download` (ignorando silenciosamente `sqm_up`/`sqm_down`).
- **`ARK-LAN-002`** (`L764-L811`): `actions` lista `autowan_can_convert`, `add_lan_port` e `remove_lan_port`, que não são ações CLI e sequer residem no único arquivo listado (`network.sh`): pertencem a `network_ipv6_mwan.sh:L16` e `common.sh`.
- **`ARK-BLOCK-002`** (`L2787-L2829`): declara `persistent_data: [/etc/adblock/adblock.whitelist, /etc/adblock/adblock.blacklist]`, enquanto `root/usr/lib/ark/modules/adblock.sh:L152-L153` usa `equipe_perf.settings.custom_whitelist` e `equipe_perf.settings.custom_blacklist`.
- **9 contratos adicionais com `temp_data`/`persistent_data` inexistentes no código:** `ARK-WAN-009` (`/etc/sysctl.d/99-ark-tcp-turbo.conf` vs real `/etc/sysctl.d/99-ark-performance.conf` em `network.sh:L1986,L2119`), `ARK-STAR-001` (`/tmp/starlink_telemetry/latest.json` vs `active_<hora>.csv`), `ARK-STAR-002` (`/tmp/starlink_telemetry/buffer.json` e `/etc/starlink_history/history.tar.gz` vs `active_*.csv` e `*.csv.gz` em `starlink-telemetry-daemon:L168-L177,L280`), `ARK-STAR-004` (`/tmp/starlink_email_payload.json` vs `/tmp/starlink_report.$$.{eml,html}` em `starlink-telemetry-mailer:L11-L12`), `ARK-VPN-002` (`/tmp/wg_peer_*.png` vs SVG inline em `vpn.sh:L1077,L1155`), `ARK-DIAG-003` (`/tmp/speedtest_result.json` e `/tmp/speedtest.pid` vs `/tmp/ark-speedtest-<wan>-*.json` em `devices.sh:L1771,L1810`), `ARK-SYS-002` (`/tmp/ark_reboot.token` vs `/tmp/ark-router-reboot-token` em `devices.sh:L2296`), `ARK-SYS-003` (`/tmp/ez_setup.state` vs `/tmp/ark-ezsetup-modules.{status,log,stage}` em `ezsetup.sh:L1796-L1797`) e `ARK-SYS-005` (`/tmp/ark_update.ipk` e `/tmp/ark_update.log` vs `/tmp/ark-router-self-update.{status,log}` em `ezsetup.sh:L2174-L2175`).
- **Estados obsoletos (`L7-P2-23`):** `ARK-WIFI-006` e `ARK-WIFI-009` ainda estão como `state: simulado`, embora `wifi-wed-toggle` (`wifi.sh:L1493`), `wifi-mlo-status` (`L2595`), `wifi-mlo-toggle` (`L2598`) e `root/etc/hotplug.d/net/98-ark-mlo-bridge` estejam implementados no código.

### 3.3. Matriz completa dos 76 contratos (`tests/feature_contracts.yaml`, 76/76)

Legenda de `Sync`: `SYNC` = idêntico ao gerador; `DIFF(n)` = diverge em `n` chaves do gerador; `SO_YAML` = ausente de `scripts/generate_feature_contracts.py`. Todos os arquivos listados em `files` existem no repositório (0 arquivos ausentes em 76 contratos).

| # | ID | Linhas | Estado | Ver. | Sync | Arq/Ações/RPC | Testes citados | Resultado do cruzamento com código real |
|---:|---|---|---|---|---|---:|---|---|
| 1 | `ARK-UI-001` | L7-L82 | funcional | 1.5.2 | DIFF(4) | 11/6/6 | `test_multicore_optimization.py`, `test_wan_matrix.py`, `test_ui_capability_sync.cjs`, `test_feature_remove_failures.py`, `capture_feature_toggle_fixture.py`, `verify_dom_progressive.mjs` | **Divergência:** ação cita `rpc.js poll()`, mas `src/core/rpc.js` não define `poll()`; todos os 6 ubus existem na ACL |
| 2 | `ARK-UI-002` | L83-L136 | funcional | 1.5.2 | SYNC | 6/2/2 | `verify_theme_overview.py`, `qa_visual_matrix.py` | OK estrutural (omite `ark-theme.json`, `ark-theme-ro`, `footer.ut`, `footer.htm`) |
| 3 | `ARK-UI-003` | L137-L186 | funcional | 1.5.2 | SYNC | 3/2/2 | `test_wan_matrix.py` | `test_wan_matrix.py` não referencia ações/módulos de `ARK-UI-003` |
| 4 | `ARK-WAN-001` | L187-L249 | funcional | 2.2.24 | DIFF(12) | 7/2/3 | `test_wan_matrix.py`, `test_port_topology_remap.py` | OK estrutural e comportamental |
| 5 | `ARK-WAN-002` | L250-L313 | funcional | 2.2.25 | DIFF(7) | 6/5/1 | `test_wan_matrix.py`, `test_super_manual_p0_fixes.py`, `test_netwatch.py` | OK estrutural e comportamental (inclui `ark-pppoe-padt.uc`, `pppoe-turbo.sh`) |
| 6 | `ARK-WAN-003` | L314-L369 | funcional | 2.2.25 | DIFF(5) | 6/2/1 | `test_wan_matrix.py`, `test_super_manual_p0_fixes.py`, `test_sqm_reliability.py` | OK estrutural e comportamental (omite ação `wan-probe-mtu`) |
| 7 | `ARK-WAN-004` | L370-L426 | funcional | 1.5.2 | SYNC | 3/4/1 | `test_wan_matrix.py` | `test_wan_matrix.py` sem ref. direta; `autowan-can-convert-wan`/`autowan-policy-get` só via wildcard |
| 8 | `ARK-WAN-005` | L427-L483 | corrigido | 1.5.2 | DIFF(2) | 3/3/2 | `test_wan_matrix.py` | OK estrutural (`mwan-rule-*`, `mwan-torrent-toggle`, `mwan-status*`, `ensure_mwan3_ark_config` sem contrato) |
| 9 | `ARK-WAN-006` | L484-L529 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | `mwan failover` e `rpc-disconnect-test` existem; `test_wan_matrix.py` sem ref. direta |
| 10 | `ARK-WAN-007` | L530-L575 | funcional | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | OK estrutural (`mwan balanced` e `mwan balanced_devices` existem em `network.sh:L1325-L1340`) |
| 11 | `ARK-WAN-008` | L576-L624 | funcional | 1.5.2 | SYNC | 1/1/1 | `test_wan_matrix.py` | OK estrutural (**corrompido no fallback YAML parser**: `purpose` multilinha) |
| 12 | `ARK-WAN-009` | L625-L669 | funcional | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | **Caminho errado:** cita `/etc/sysctl.d/99-ark-tcp-turbo.conf` (real: `99-ark-performance.conf`) |
| 13 | `ARK-WAN-010` | L670-L712 | funcional | 1.5.2 | SYNC | 2/2/2 | `test_wan_matrix.py` | OK estrutural e comportamental |
| 14 | `ARK-LAN-001` | L713-L763 | funcional | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | OK estrutural (**corrompido no fallback YAML parser**: `purpose` multilinha) |
| 15 | `ARK-LAN-002` | L764-L811 | funcional | 1.5.2 | SYNC | 1/3/1 | `test_wan_matrix.py` | **Semântica:** 3 `actions` são funções internas (`network_ipv6_mwan.sh`/`common.sh`), não CLI; teste sem ref. |
| 16 | `ARK-LAN-003` | L812-L855 | funcional | 1.5.2 | SYNC | 1/1/0 | `test_wan_matrix.py` | Script `99-ark-router-dhcp-sanitize` existe; `test_wan_matrix.py` sem ref. direta |
| 17 | `ARK-LAN-004` | L856-L898 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | OK estrutural (omite `device-reserve-iot`, `device-reserve-quick`) |
| 18 | `ARK-LAN-005` | L899-L937 | funcional | 1.5.2 | SYNC | 1/1/1 | `test_wan_matrix.py` | Ação `flush-stale-leases` existe; `test_wan_matrix.py` sem ref. direta |
| 19 | `ARK-IPV6-001` | L938-L1008 | funcional | 1.5.2 | DIFF(10) | 4/5/1 | `test_wan_matrix.py` | OK estrutural e comportamental (omite `15-ark-ipv6-hygiene` e `10-ark-ipv6-hygiene`) |
| 20 | `ARK-IPV6-002` | L1009-L1051 | funcional | 1.5.2 | SYNC | 1/1/1 | `test_wan_matrix.py` | OK estrutural e comportamental |
| 21 | `ARK-IPV6-003` | L1052-L1101 | funcional | 1.5.2 | SYNC | 1/1/1 | `test_wan_matrix.py` | Ação `ipv6-relay-toggle` existe; `test_wan_matrix.py` sem ref. direta |
| 22 | `ARK-FW-001` | L1102-L1169 | funcional | 2.2.20 | SYNC | 6/5/4 | `test_wan_matrix.py`, `test_firewall_engine.py` | OK via `test_firewall_engine.py`; `test_wan_matrix.py` sem ref.; omite `fw3-resync.sh` |
| 23 | `ARK-FW-002` | L1170-L1211 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | OK estrutural e comportamental (`device-save blocked=1/0` existe) |
| 24 | `ARK-FW-003` | L1212-L1252 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | OK estrutural e comportamental |
| 25 | `ARK-FW-004` | L1253-L1295 | funcional | 1.5.2 | SYNC | 2/1/1 | `test_wan_matrix.py` | `https-redirect` existe; UCI `uhttpd` fora da ACL (whitelist); teste sem ref. |
| 26 | `ARK-FW-005` | L1296-L1344 | funcional | 2.2.20 | SYNC | 4/4/3 | `test_wan_matrix.py`, `test_firewall_engine.py` | OK via `test_firewall_engine.py`; UCI `upnpd` fora da ACL; omite `upnp-delete-lease`/`upnp-clear-leases`/`upnp-restart`/`fw4-upnp-resync.sh` |
| 27 | `ARK-FW-006` | L1345-L1392 | implementado | 1.5.2 | DIFF(8) | 1/1/0 | `test_wan_matrix.py`, `test_doctor_safety.py` | OK via `test_doctor_safety.py`; `test_wan_matrix.py` sem ref. direta |
| 28 | `ARK-SQM-001` | L1393-L1487 | funcional | 1.5.2 | DIFF(15) | 13/13/1 | `test_wan_matrix.py`, `test_doctor_safety.py`, `test_sqm_reliability.py`, `test_qos_resources.py`, `test_qos_ingress.py`, `test_qos_benchmark.py`, `test_qos_package_deps.py` | OK estrutural e comportamental (contrato mais completo do catálogo) |
| 29 | `ARK-SQM-002` | L1488-L1530 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | **Divergência de parâmetro:** cita `sqm_up`/`sqm_down`, mas `network.sh:L2066-L2067` usa `sqm_upload`/`sqm_download` |
| 30 | `ARK-SQM-003` | L1531-L1574 | funcional | 1.5.2 | SYNC | 2/1/1 | `test_wan_matrix.py` | OK estrutural e comportamental |
| 31 | `ARK-SQM-004` | L1575-L1618 | funcional | 1.5.2 | DIFF(2) | 3/1/1 | `test_multicore_optimization.py`, `test_wan_matrix.py` | OK via `test_multicore_optimization.py`; `test_wan_matrix.py` sem ref. direta |
| 32 | `ARK-QOS-001` | L1619-L1660 | funcional | 1.5.2 | DIFF(1) | 2/2/1 | `test_wan_matrix.py` | Ações `device-limits-*` existem (`test_28` em `test_wan_matrix.py` testa via `device-save`, não nomeia `device-limits-*`) |
| 33 | `ARK-WIFI-001` | L1661-L1714 | funcional | 1.5.2 | SYNC | 3/6/1 | `test_wan_matrix.py` | OK estrutural; usa wildcard amplo `wifi*` |
| 34 | `ARK-WIFI-002` | L1715-L1760 | funcional | 1.5.2 | SYNC | 2/3/2 | `test_wan_matrix.py` | OK estrutural e comportamental |
| 35 | `ARK-WIFI-003` | L1761-L1803 | funcional | 1.5.2 | SYNC | 2/1/1 | `test_wan_matrix.py` | Ação `wifi-guest-toggle` existe; `test_wan_matrix.py` sem ref. direta |
| 36 | `ARK-WIFI-004` | L1804-L1846 | funcional | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | Ações `wifi-roaming-status`/`toggle` existem; `test_wan_matrix.py` sem ref. direta |
| 37 | `ARK-WIFI-005` | L1847-L1888 | funcional | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | Ações existem; UCI `usteer` fora da ACL (whitelist); teste sem ref. |
| 38 | `ARK-WIFI-006` | L1889-L1932 | simulado | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | Estado `simulado` obsoleto; omite `wifi-mlo-status`/`toggle` e `98-ark-mlo-bridge`; **corrompido no fallback parser**; teste sem ref. |
| 39 | `ARK-WIFI-007` | L1933-L1975 | funcional | 1.5.2 | SYNC | 1/4/1 | `test_wan_matrix.py` | Ações existem (omite `ark-mesh-export`, `wifi-mesh-pair-open`, `wifi-mesh-satellite-pull-master`); teste sem ref. |
| 40 | `ARK-WIFI-008` | L1976-L2015 | funcional | 1.5.2 | SYNC | 1/3/1 | `test_wan_matrix.py` | Ações `wifi-wps-*` existem; `test_wan_matrix.py` sem ref. direta |
| 41 | `ARK-WIFI-009` | L2016-L2056 | simulado | 1.5.2 | SYNC | 1/1/1 | `test_wan_matrix.py` | Ação `wifi-wed-toggle` existe (`wifi.sh:L1493`); estado `simulado` desatualizado; teste sem ref. |
| 42 | `ARK-HW-001` | L2057-L2100 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | OK estrutural (omite `hardware-tune`, `system-hardware-auto-tune`, `98-ark-hardware-tune`) |
| 43 | `ARK-HW-002` | L2101-L2152 | funcional | 1.5.2 | DIFF(3) | 4/5/2 | `verify_led_ui.py`, `test_led_service_lifecycle.py` | OK estrutural (omite `led.sh`, `ark-rainbowd.uc`, `ark-rainbowd`, `ark-port-ledd`, `led-detect-topology`, `led-calibrate-curves`) |
| 44 | `ARK-HW-003` | L2153-L2194 | funcional | 1.5.2 | SYNC | 3/2/1 | `verify_led_ui.py` | OK estrutural (`verify_led_ui.py` é estático, 0 `def test_`) |
| 45 | `ARK-HW-004` | L2195-L2231 | funcional | 1.5.2 | SYNC | 1/2/1 | `test_wan_matrix.py` | Ações existem; `test_wan_matrix.py` sem ref. direta |
| 46 | `ARK-HW-005` | L2232-L2275 | funcional | 1.5.2 | SYNC | 2/3/1 | `test_wan_matrix.py` | Ações existem; `test_wan_matrix.py` sem ref. direta; cita `/tmp/apk-cache/` não usado no código |
| 47 | `ARK-STAR-001` | L2276-L2322 | funcional | 1.5.2 | SYNC | 4/2/1 | `test_wan_matrix.py` | **Caminho errado:** `/tmp/starlink_telemetry/latest.json` (real: `active_<hora>.csv`); teste sem ref. |
| 48 | `ARK-STAR-002` | L2323-L2366 | funcional | 1.5.2 | SYNC | 2/2/1 | `test_wan_matrix.py` | **Caminhos errados:** `buffer.json` e `history.tar.gz` (real: `active_*.csv` e `*.csv.gz`); omite `init.d/starlink-telemetry`; teste sem ref. |
| 49 | `ARK-STAR-003` | L2367-L2407 | funcional | 1.5.2 | SYNC | 3/2/1 | `test_wan_matrix.py` | Ações existem; omite `root/www/starlink/index.html` e `root/usr/libexec/ark-starlink-telemetry`; teste sem ref. |
| 50 | `ARK-STAR-004` | L2408-L2452 | funcional | 1.5.2 | SYNC | 2/3/2 | `test_wan_matrix.py` | **Caminho errado:** `/tmp/starlink_email_payload.json` (real: `/tmp/starlink_report.$$.{eml,html}`); teste sem ref. |
| 51 | `ARK-VPN-001` | L2453-L2504 | funcional | 1.5.2 | SYNC | 2/4/1 | `test_wan_matrix.py` | Ações existem; omite `lib/netifd/proto/amneziawg.sh`; teste sem ref. |
| 52 | `ARK-VPN-002` | L2505-L2548 | funcional | 1.5.2 | SYNC | 2/3/1 | `test_wan_matrix.py` | **Caminho errado:** `/tmp/wg_peer_*.png` (`vpn.sh:L1077,L1155` gera SVG inline, sem PNG); teste sem ref. |
| 53 | `ARK-VPN-003` | L2549-L2595 | funcional | 1.5.2 | SYNC | 1/4/1 | `test_wan_matrix.py` | Ações existem; `test_wan_matrix.py` sem ref. direta |
| 54 | `ARK-VPN-004` | L2596-L2632 | funcional | 1.5.2 | SYNC | 2/1/0 | `test_wan_matrix.py` | Script `ark-wireguard-wan-sync` e hotplug existem; teste sem ref. |
| 55 | `ARK-VPN-006` | L2633-L2682 | funcional | 1.5.2 | SYNC | 2/5/1 | `test_wan_matrix.py` | Ações existem; UCI `zerotier` fora da ACL (whitelist); teste sem ref. |
| 56 | `ARK-VPN-007` | L2683-L2731 | funcional | 1.5.2 | SYNC | 3/5/1 | `test_wan_matrix.py` | 13 ações Speedify extras só cobertas pelo wildcard `speedify*`; teste sem ref. |
| 57 | `ARK-BLOCK-001` | L2732-L2786 | funcional | 1.5.2 | DIFF(4) | 2/6/1 | `test_wan_matrix.py`, `capture_feature_toggle_fixture.py` | OK estrutural; UCI `adblock` fora da ACL (whitelist); `sso-login`/`uninstall` sem contrato explícito |
| 58 | `ARK-BLOCK-002` | L2787-L2829 | funcional | 1.5.2 | SYNC | 1/4/1 | `test_wan_matrix.py` | **Caminhos errados:** `/etc/adblock/adblock.{white,black}list` (real: `equipe_perf.settings.custom_*`); UCI `adblock` fora da ACL; teste sem ref. |
| 59 | `ARK-HIST-001` | L2830-L2875 | funcional | 1.5.2 | SYNC | 3/1/2 | `test_wan_matrix.py` | Daemon existe; UCI `nlbwmon` fora da ACL (whitelist); `rpc_endpoints` lista CSVs `/tmp/*`; teste sem ref. |
| 60 | `ARK-DIAG-001` | L2876-L2944 | parcial | 1.5.2 | DIFF(11) | 3/7/2 | `test_wan_matrix.py`, `test_doctor_safety.py`, `test_firewall_engine.py`, `test_post_upgrade_safeguards.py` | OK estrutural (omite 3 hotplugs `99-ark-doctor` e `99-ark-router-doctor`) |
| 61 | `ARK-DIAG-002` | L2945-L2979 | funcional | 1.5.2 | SYNC | 1/1/1 | `test_wan_matrix.py` | Binário `ark-probe-disconnect` existe; teste sem ref. |
| 62 | `ARK-DIAG-003` | L2980-L3024 | funcional | 1.5.2 | SYNC | 2/4/1 | `test_wan_matrix.py` | **Caminhos errados:** `/tmp/speedtest_result.json` e `speedtest.pid` (real: `/tmp/ark-speedtest-<wan>-*.json`); teste sem ref. |
| 63 | `ARK-DIAG-004` | L3025-L3090 | funcional | 2.2.18 | SO_YAML | 9/9/1 | `test_netwatch.py` | OK estrutural e comportamental (9/9 ações batem com `netwatch.sh:L2096-L2127`) |
| 64 | `ARK-DIAG-005` | L3091-L3158 | funcional | 2.2.21 | SO_YAML | 8/3/7 | `test_realtime_telemetry.py` | OK estrutural e comportamental (`rpc_endpoints` lista 6 caminhos `/proc/*` em vez de `file/read`) |
| 65 | `ARK-SYS-001` | L3159-L3201 | funcional | 1.5.2 | SYNC | 2/2/2 | `test_wan_matrix.py` | OK estrutural (**corrompido no fallback YAML parser**: `purpose` multilinha com `''`) |
| 66 | `ARK-SYS-002` | L3202-L3240 | funcional | 1.5.2 | SYNC | 2/2/2 | `test_wan_matrix.py` | **Caminho errado:** `/tmp/ark_reboot.token` (real: `/tmp/ark-router-reboot-token`); teste sem ref. |
| 67 | `ARK-SYS-003` | L3241-L3294 | funcional | 1.5.2 | SYNC | 2/4/1 | `test_wan_matrix.py` | **Caminho errado:** `/tmp/ez_setup.state` (real: `/tmp/ark-ezsetup-modules.{status,log,stage}`) |
| 68 | `ARK-SYS-004` | L3295-L3340 | funcional | 1.5.2 | SYNC | 2/3/3 | `test_wan_matrix.py` | OK estrutural (**corrompido no fallback YAML parser**: `purpose` multilinha) |
| 69 | `ARK-SYS-005` | L3341-L3389 | funcional | 1.5.2 | DIFF(3) | 1/5/3 | `test_wan_matrix.py`, `test_post_upgrade_safeguards.py` | **Caminhos errados:** `/tmp/ark_update.{ipk,log}` (real: `/tmp/ark-router-self-update.{status,log}`); `test_wan_matrix.py` sem ref. |
| 70 | `ARK-SYS-006` | L3390-L3437 | funcional | 1.5.2 | DIFF(1) | 3/2/2 | `test_wan_matrix.py` | Ações `language`/`title` existem; `test_wan_matrix.py` sem ref. direta |
| 71 | `ARK-SYS-007` | L3438-L3482 | implementado | 1.5.2 | DIFF(4) | 2/1/1 | `test_wan_matrix.py`, `test_doctor_safety.py` | OK via `test_doctor_safety.py`; UCI `uhttpd` fora da ACL (whitelist); `test_wan_matrix.py` sem ref. |
| 72 | `ARK-SYS-008` | L3483-L3531 | funcional | 1.5.13 | SO_YAML | 4/3/1 | `test_wan_matrix.py` | **ÓRFÃO (`L7-P0-23`):** ações `ntp-sync`/`ntp-save` inexistentes; `/etc/ark-clock-epoch` errado (real: `.epoch`); `START=11` errado (real: `01`); teste sem ref. |
| 73 | `ARK-WAN-011` | L3532-L3583 | funcional | 1.5.13 | SO_YAML | 4/2/1 | `test_wan_matrix.py` | **ÓRFÃO (`L7-P0-23`):** ações `ipv6-npt-status`/`ipv6-npt-set` e RPC `ipv6-npt-*` inexistentes no código |
| 74 | `ARK-PERF-006` | L3584-L3630 | funcional | 1.5.14 | SO_YAML | 2/2/1 | `test_wan_matrix.py` | **ÓRFÃO (`L7-P0-23`):** ação e RPC `dns-cache-set` inexistentes; UCI `equipe_dashboard.state` errado (real: `equipe_perf.settings`) |
| 75 | `ARK-WIFI-010` | L3631-L3681 | funcional | 1.5.17 | SO_YAML | 3/2/1 | `test_wan_matrix.py` | **ÓRFÃO (`L7-P0-23`):** ação `wifi-roaming-set` inexistente (real: `wifi-roaming-toggle`); UCI `usteer` fora da ACL |
| 76 | `ARK-WIFI-011` | L3682-L3733 | funcional | 1.5.17 | SO_YAML | 3/2/1 | `test_wan_matrix.py` | **ÓRFÃO (`L7-P0-23`):** ações `wifi-smart-enhance`/`-status` e RPC `wifi-smart-enhance*` inexistentes (real: `wifi-enhancer-*`); `/tmp/ark_wifi_enhance.*` errado (real: `enhancer`); teste sem ref. |

---

## 4. Funções, Módulos, Handlers e RPCs Críticos sem Contrato (`L7-P1-23`)

### 4.1. Comandos reais utilizados para gerar o inventário completo

```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router" && \
python3 docs/audit/full-v2.2.31/scratch/l7-contracts/deep_audit.py && \
python3 docs/audit/full-v2.2.31/scratch/l7-contracts/full_verify.py && \
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' \
  root/usr/lib/ark/modules/storage_wol.sh root/usr/lib/ark/dhcp_fingerprint.sh \
  root/usr/lib/ark/fw3-resync.sh root/usr/lib/ark/fw4-upnp-resync.sh \
  root/usr/lib/ark/led.sh root/usr/lib/ark/logging.sh root/usr/lib/ark/validation.sh \
  root/lib/netifd/proto/amneziawg.sh root/usr/sbin/ark-port-ledd root/usr/sbin/ark-rainbowd && \
rg -n '^\s*(function\s+\w+|let\s+\w+\s*=\s*function|\w+\s*:\s*function)' \
  root/usr/lib/ark/*.uc root/usr/share/ucode/luci/template/themes/ark/*
```

### 4.2. Resumo quantitativo das ações reais de `root/usr/sbin/equipe-dashboard-control`

De **301 ações reais** (298 ramos de `handle_*()` em 13 módulos + fast-path `system-processes-telemetry` + aliases de topo `audit-system`/`ark-doctor`):
- **175 ações (58,1%)** possuem menção literal exata em `tests/feature_contracts.yaml`.
- **54 ações (17,9%)** casam **somente via wildcard genérico** (`wifi*`, `wifi-*`, `speedify*`, `ntp-*`, `starlink-*`, `adblock-*`, `ez-setup-*`, `self-update-*`, `autowan-*`, `lan-*`, `set-led-*`, `wireguard-*`, `zerotier-*`).
- **72 ações (23,9%)** não possuem **nenhuma** menção (nem literal, nem wildcard) em nenhum dos 76 contratos.

### 4.3. Todas as 72 ações de `equipe-dashboard-control` sem contrato (por módulo, com linha exata)

1. **`root/usr/lib/ark/modules/storage_wol.sh` — 11/11 ações (MÓDULO INTEIRO SEM CONTRATO):**
   `ksmbd-toggle` (`L433`), `ksmbd-status` (`L441`), `ksmbd-control` (`L444`), `ksmbd-config-save` (`L497`), `ksmbd-interface-access` (`L527`), `ksmbd-user-action` (`L563`), `ksmbd-disk-action` (`L623`), `wol-status` (`L796`), `wol-wake` (`L799`), `wol-target-save` (`L828`), `wol-target-delete` (`L859`).
   - Funções internas sem contrato (9): `is_safe_usb_partition` (`L12`), `ksmbd_ensure_config` (`L54`), `ksmbd_get_user_perm` (`L79`), `ksmbd_set_user_perm` (`L92`), `ksmbd_sync_shares` (`L107`), `ksmbd_sync_firewall` (`L168`), `ksmbd_status_json` (`L194`), `wol_status_json` (`L326`), `handle_storage_wol` (`L429`).
2. **`root/usr/lib/ark/modules/system.sh` — 23 ações sem contrato:**
   - **UPnP granular:** `upnp-delete-lease` (`L2055`), `upnp-clear-leases` (`L2059`), `upnp-restart` (`L2062`).
   - **ZRAM:** `zram-status` (`L2077`), `zram-toggle` (`L2080`).
   - **DNS Turbo / DoH:** `dns-turbo-status` (`L2084`), `dns-turbo-save` (`L2087`), `dns-turbo-doh` (`L2092`), `dns-turbo-benchmark` (`L2097`).
   - **Capacidade de rede / Conntrack:** `network-capacity-status` (`L2101`), `network-capacity-save` (`L2104`).
   - **Hardware tune e targets rápidos:** `hardware-tune` (`L2118`), `fast-targets` (`L2124`), `system-hardware-auto-tune` (`L2209`).
   - **Attended Sysupgrade check:** `asu-check-status` (`L2161`), `asu-check-toggle` (`L2168`).
   - **LED topologia e curvas:** `led-detect-topology` (`L2193`), `led-calibrate-curves` (`L2196`).
   - **Transmission hardening e safe reboot:** `transmission-harden` (`L2218`), `transmission-audit` (`L2222`), `safe-storage-reboot` (`L2236`).
   - **Persistência de relógio:** `time-save-clock` (`L2252`), `clock-save` (`L2252`).
3. **`root/usr/lib/ark/modules/ezsetup.sh` — 12 ações sem contrato:**
   - **Políticas e modo dev:** `feature-dev-mode` (`L2404`), `feature-menu-policy` (`L2419`), `feature-enforce-policies` (`L2433`).
   - **Instalador de pacotes (`opkg`/`apk`) por módulo:** `feature-install` (`L2441`), `feature-install-status` (`L2596`), `feature-install-log` (`L2613`), `feature-install-missing` (`L2617`), `feature-install-missing-status` (`L2698`), `feature-install-missing-log` (`L2714`), `feature-install-missing-stage` (`L2717`).
   - **Estado dos cards do dashboard:** `card-state-save` (`L2778`), `card-state-get` (`L2818`).
4. **`root/usr/lib/ark/modules/network.sh` — 10 ações sem contrato:**
   - **Multi-WAN regras/status/torrent:** `mwan-status-fast` (`L521`), `mwan-status` (`L521`), `mwan-rule-add` (`L1398`), `mwan-rule-delete` (`L1464`), `mwan-rule-toggle` (`L1477`), `mwan-torrent-toggle` (`L1490`), `ensure_mwan3_ark_config` (`L1587`).
   - **Modo de rede Router vs Dumb AP (mutação topológica crítica):** `system-network-mode-get` (`L1924`), `system-network-mode-set` (`L1927`).
   - **Sonda MTU:** `wan-probe-mtu` (`L1932`).
5. **`root/usr/lib/ark/modules/devices.sh` — 10 ações sem contrato:**
   - **DHCP Fingerprinting:** `device-fingerprints` (`L1724`), `device-fingerprint-setup` (`L1731`), `device-fingerprints-setup` (`L1731`), `setup-dhcp-fingerprint` (`L1731`), `setup-fingerprint-hook` (`L1731`).
   - **Sincronização de leases de satélite:** `device-sync-master-leases` (`L1727`), `satellite-sync-leases` (`L1727`).
   - **Reserva rápida / IoT:** `device-reserve-iot` (`L1898`), `device-reserve-quick` (`L1898`).
   - **Estações:** `device-stations` (`L2315`).
6. **`root/usr/lib/ark/modules/adblock.sh` — 2 ações alias sem contrato explícito:**
   `sso-login` (`L1580`, alias de `adblock-sso-login`) e `uninstall` (`L1617`, alias de `adblock-uninstall`).
7. **`root/usr/lib/ark/modules/doctor.sh` — 4 subcomandos sem contrato explícito:**
   `status` (`L3068`), `log` (`L3072`), `run` (`L3076`), `fix-run` (`L3080`) — invocáveis via `equipe-dashboard-control ark-doctor <subcmd>` ou `audit-system <subcmd>` após o `shift` em `equipe-dashboard-control:L284`.

### 4.4. Todas as 54 ações cobertas apenas incidentalmente por wildcard (sem nomeação explícita)

- **`adblock.sh` (2):** `adblock-sso-login` (`L1580`), `adblock-uninstall` (`L1617`) — via `adblock-*`.
- **`devices.sh` (2):** `wifi-mesh-satellite-sync-leases` (`L1727`), `wifi-stations` (`L2315`) — via `wifi*`/`wifi-*`.
- **`ezsetup.sh` (5):** `ez-setup-install-modules` (`L1795`), `ez-setup-install-status` (`L1845`), `ez-setup-install-log` (`L1848`), `ez-setup-install-stage` (`L1851`), `self-update-log` (`L2170`) — via `ez-setup-*`/`self-update-*`.
- **`network.sh` (3):** `lan-igmp-toggle` (`L1192`), `autowan-policy-get` (`L1710`), `autowan-can-convert-wan` (`L1753`) — via `lan-*`/`autowan-*`.
- **`speedify.sh` (13):** `speedify-bypass-service` (`L1017`), `speedify-bypass-master` (`L1026`), `speedify-adapter-priority` (`L1034`), `speedify-adapter-rate` (`L1040`), `speedify-install-mode` (`L1070`), `speedify-save-config` (`L1086`), `speedify-uninstall` (`L1098`), `speedify-autostart-run` (`L1101`), `speedify-pairing` (`L1104`), `speedify-user` (`L1107`), `speedify` (`L1110`), `speedify-connect` (`L1113`), `speedify-disconnect` (`L1113`) — via `speedify*`.
- **`starlink.sh` (6):** `starlink-public-list` (`L212`), `starlink-active-wan-get` (`L219`), `starlink-active-wan-set` (`L222`), `starlink-telemetry-toggle` (`L239`), `starlink-always-show-toggle` (`L260`), `starlink-telemetry-config-get` (`L270`) — via `starlink-*`.
- **`system.sh` (6):** `set-led-color` (`L2187`), `set-led-effect` (`L2200`), `set-led-speed` (`L2203`), `ntp-sync-browser` (`L2243`), `ntp-configure-smart` (`L2246`), `ntp-intercept-toggle` (`L2249`) — via `set-led-*`/`ntp-*`.
- **`vpn.sh` (6):** `zerotier-prepare-firewall` (`L1581`), `zerotier-configure-access` (`L1585`), `zerotier-autostart-toggle` (`L1595`), `wireguard-autostart-toggle` (`L1610`), `wireguard-client-access-set` (`L1625`), `wireguard-client-conf-get` (`L1628`) — via `zerotier-*`/`wireguard-*`.
- **`wifi.sh` (11):** `wifi-txpower` (`L1310`), `wifi-txpower-set` (`L1310`), `wifi-maxpower-toggle` (`L1471`), `wifi-mesh-pair-open` (`L1901`), `wifi-cleanup-mesh` (`L1941`), `wifi-mesh-cleanup` (`L1941`), `wifi-mesh-satellite-pull-master` (`L2033`), `wifi-enhancer-status` (`L2588`), `wifi-enhancer-upgrade` (`L2591`), `wifi-mlo-status` (`L2595`), `wifi-mlo-toggle` (`L2598`) — via `wifi*`/`wifi-*`.

### 4.5. Todos os 50 arquivos de código de `root/` e `src/` (de 143) sem nenhum contrato (incluindo handlers ucode, CGI, ACL e libs críticas)

- **Módulo de domínio (1/16):** `root/usr/lib/ark/modules/storage_wol.sh` (9 funções).
- **Bibliotecas centrais `root/usr/lib/ark/*.sh` (6/12):**
  - `root/usr/lib/ark/validation.sh` — **19 funções críticas de validação/anti-injeção** (`valid_mac`, `valid_mac_anycase`, `device_suffix`, `valid_ipv4`, `valid_ipv6`, `valid_ip`, `ipv4_prefix24`, `ipv4_host`, `valid_lan_dhcp_range`, `lan_dhcp_dns_values`, `validate_dns_list`, `valid_plain`, `valid_cidr4_or_ipv4`, `valid_cidr6_or_ipv6`, `valid_wifi_password`, `valid_ssid`, `valid_uint_range`, `valid_sqm_rate`, `valid_net_device`).
  - `root/usr/lib/ark/logging.sh` — **5 funções de log e mascaramento de segredos** (`ark_mask_sensitive`, `ark_log`, `ark_warn`, `ark_err`, `ark_audit`).
  - `root/usr/lib/ark/led.sh` — **12 funções de controle de LEDs** (`_get_led_sys`, `_get_net_sys`, `ark_led_normalize_hex`, `ark_led_detect_topology`, `ark_led_calibrate_curves`, `ark_led_set_speed`, `ark_led_start_rainbow`, `ark_led_stop_rainbow`, `ark_led_set_effect`, `ark_led_apply_preset`, `ark_led_sync_runtime`, `ark_led_update_wan_status`).
  - `root/usr/lib/ark/fw4-upnp-resync.sh` — **2 funções** (`ark_fw4_upnp_resync_hook`, `ark_fw4_gaming_ports_resync_hook`).
  - `root/usr/lib/ark/fw3-resync.sh` — **1 função** (`_ark_fw3_resync_run`).
  - `root/usr/lib/ark/dhcp_fingerprint.sh` — script de hook de fingerprinting DHCP (sem função nomeada).
- **Handlers e daemons `ucode` (`root/usr/lib/ark/*.uc` e `root/usr/share/ucode/**`):**
  - `root/usr/lib/ark/ark-rainbowd.uc` — **SEM CONTRATO** (2 funções: `write_step` `L72`, `check_uci_config` `L121`).
  - `root/usr/share/ucode/luci/template/themes/ark/footer.ut` — **SEM CONTRATO** (apenas `header.ut` é citado em `ARK-UI-002`).
  - *(Para contraste: `ark-pppoe-padt.uc` [24 funções] está coberto em `ARK-WAN-002` e `ark-netwatchd.uc` [26 funções] está coberto em `ARK-DIAG-004`.)*
- **Endpoints CGI, wrappers de segurança `rpcd` e ACLs sem contrato (4):**
  - `root/usr/libexec/ark-theme-ro` (wrapper somente-leitura anti-escalação `P0-SEC-02`: expõe `system-processes-telemetry`, `system-hardware-info`, `get-led-hardware-info`).
  - `root/usr/share/rpcd/acl.d/ark-theme.json` (ACL `luci-access` que governa `/usr/libexec/ark-theme-ro` e `/usr/sbin/equipe-dashboard-control` — ausente de todos os 76 contratos e ignorado por `verify_feature_contracts.py`).
  - `root/www/cgi-bin/ark-mesh-export` (endpoint CGI HTTP que exporta credenciais Wi-Fi/802.11r/Mesh para satélites LAN; função `client_is_lan_subnet`).
  - `root/usr/libexec/ark-starlink-telemetry` (helper de telemetria Starlink).
- **Protocolo netifd VPN sem contrato (1):**
  - `root/lib/netifd/proto/amneziawg.sh` — **6 funções** (`proto_amneziawg_init_config`, `proto_amneziawg_is_kernel_mode`, `proto_amneziawg_setup_peer`, `ensure_key_is_generated`, `proto_amneziawg_setup`, `proto_amneziawg_teardown`).
- **Daemons `root/usr/sbin/` (2/13):** `root/usr/sbin/ark-port-ledd` (3 funções: `_get_led_sys`, `_get_net_sys`, `get_link_state`), `root/usr/sbin/ark-rainbowd` (2 funções: `_get_led_sys`, `_sleep_step`).
- **Serviços `root/etc/init.d/` (3/13):** `root/etc/init.d/ark-pppoe-early`, `root/etc/init.d/ark-safe-shutdown`, `root/etc/init.d/starlink-telemetry`.
- **Hooks `root/etc/hotplug.d/` (8/14) e `odhcp6c.user.d` (1/1):** `firewall/99-ark-doctor`, `iface/15-ark-ipv6-hygiene`, `iface/95-ark-cache-invalidate`, `iface/98-ark-hardware-tune`, `iface/99-ark-doctor`, `net/95-ark-cache-invalidate`, `net/98-ark-mlo-bridge`, `net/99-ark-doctor`, `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene`.
- **Scripts `root/etc/uci-defaults/` (2/9):** `99-ark-router-doctor`, `99-ark-router-theme`.
- **Configurações padrão e arquivos estáticos/Lua/SQM em `root/` (10):** `root/etc/config/equipe_devices`, `root/etc/config/qos_equipe`, `root/etc/config/starlink_telemetry`, `root/usr/lib/lua/luci/controller/mwan3.lua`, `root/usr/lib/lua/luci/view/cbi/header.htm`, `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm`, `root/usr/lib/lua/luci/view/themes/ark/footer.htm`, `root/usr/lib/sqm/ark_hfsc_fqcodel.qos.help`, `root/usr/share/ark-router/VERSION`, `root/www/luci-static/resources/view/equipe-dashboard/overview.css`, `root/www/starlink/index.html` (11 arquivos).
- **Protocolos LuCI JS (4/4):** `root/www/luci-static/resources/protocol/rmnet.js`, `tayga.js`, `vxlan.js`, `vxlan6.js`.
- **Frontend SPA `src/` (5/23):** `src/core/constants.js`, `src/core/header.js`, `src/core/notifications.js`, `src/modules/ezsetup.js`, `src/modules/network_modals.js`.

---

## 5. Execução Real do Verificador e Checagem de Sincronismo com o Gerador

### 5.1. Execução de `tests/verify_feature_contracts.py` (PyYAML e Fallback Zero-Dep)

Comando 1 (Python do sistema — `/opt/homebrew/bin/python3` 3.15.2 com `PyYAML 6.0.4`, e também confirmado em `/Users/user/.antigravity-tools-env/bin/python3` com `PyYAML 6.0.3`):
```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router" && \
python3 tests/verify_feature_contracts.py; echo "rc=$?"
```

Saída real:
```text
============================================================
      ARK ROUTER: AUDITORIA DE CONTRATOS E DIVERGÊNCIAS      
============================================================
Total de funcionalidades registradas: 76 (Parser: PyYAML)

[1/4] Validação de Estrutura e Semântica: 76 IDs verificados.
  [OK] Todos os 76 contratos possuem as 23 propriedades, tipos válidos e relações íntegras!

[2/4] Testes Negativos de Esquema (Lote 001):
  [OK] 7/7 gatilhos de rejeição (estado, tipos, relação órfã, caminho de máquina e arquivo ausente) validados!

[3/4] Auditoria de Divergências e Orfandade:
  [OK] Zero divergências entre código, ACLs e catálogo!

[4/4] Sincronismo com a Documentação Viva:
  [OK] Todos os 76 IDs estão formalmente documentados em docs/FEATURE_AUDIT_AND_REBOOT.md!
============================================================
      CONTRATOS AUDITADOS E VALIDADOS COM SUCESSO!           
============================================================
rc=0
```

Comando 2 (Comparação direta `yaml.safe_load` vs `parse_contracts_yaml_fallback` em memória):
```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router" && \
python3 -c '
import sys, yaml
sys.path.insert(0, "tests")
import verify_feature_contracts as vfc
raw = open("tests/feature_contracts.yaml", encoding="utf-8").read()
py = yaml.safe_load(raw); fb = vfc.parse_contracts_yaml_fallback(raw)
diffs = [(p["id"], k) for p, f in zip(py["features"], fb["features"]) for k in set(p)|set(f) if p.get(k) != f.get(k)]
print("diffs:", len(diffs), diffs)
'
```
Saída real: `diffs: 5 [('ARK-WAN-008', 'purpose'), ('ARK-LAN-001', 'purpose'), ('ARK-WIFI-006', 'hw_limitations'), ('ARK-SYS-001', 'purpose'), ('ARK-SYS-004', 'purpose')]`. Mesmo assim, forçando `vfc.yaml = None; vfc.verify_contracts()`, o verificador retorna `True` (`Parser: Fallback Nativo Zero-Dep`) sem detectar a corrupção.

### 5.2. Checagem de sincronismo com `scripts/generate_feature_contracts.py`

Comando 3 (Execução segura sem `--force` — não sobrescreve o YAML):
```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router" && \
python3 scripts/generate_feature_contracts.py 2>&1; echo "rc=$?"
```
Saída real:
```text
Traceback (most recent call last):
  File "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router/scripts/generate_feature_contracts.py", line 1800, in <module>
    main()
    ~~~~^^
  File "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router/scripts/generate_feature_contracts.py", line 1772, in main
    if os.path.exists(OUTPUT_FILE) and "--force" not in sys.argv:
                                                        ^^^
NameError: name 'sys' is not defined. Did you forget to import 'sys'?
rc=1
```

Simulação em scratch (importando `FEATURES` em memória e despejando para `docs/audit/full-v2.2.31/scratch/l7-contracts/generated_from_script.yaml`, sem tocar `tests/feature_contracts.yaml`):
- `scripts/generate_feature_contracts.py` **não possui flag de saída alternativa** (`OUTPUT_FILE` fixo em `L12`).
- **Resultado do diff (`tests/feature_contracts.yaml` vs saída gerada em scratch):**
  - Linhas: `3.733` (versionado) vs `3.217` (gerador) — diff unificado de **`+88 / -604` linhas**.
  - Contratos: **76** (versionado) vs **69** (gerador).
  - **7 contratos exclusivos do YAML** (perdidos se rodar `--force`): `ARK-DIAG-004`, `ARK-DIAG-005`, `ARK-SYS-008`, `ARK-WAN-011`, `ARK-PERF-006`, `ARK-WIFI-010`, `ARK-WIFI-011`.
  - **16 contratos divergentes** em campos entre gerador e YAML: `ARK-UI-001` (4), `ARK-WAN-001` (12), `ARK-WAN-002` (7), `ARK-WAN-003` (5), `ARK-WAN-005` (2), `ARK-IPV6-001` (10), `ARK-FW-006` (8), `ARK-SQM-001` (15), `ARK-SQM-004` (2), `ARK-QOS-001` (1), `ARK-HW-002` (3), `ARK-BLOCK-001` (4), `ARK-DIAG-001` (11), `ARK-SYS-005` (3), `ARK-SYS-006` (1), `ARK-SYS-007` (4).
  - **Apenas 53 de 76 contratos (69,7%)** estão sincronizados entre gerador e YAML.
  - Integridade do repositório confirmada após todos os testes: `git status --short tests/feature_contracts.yaml scripts/generate_feature_contracts.py` retornou saída vazia.

---

## Achados da parte 2

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L7-P0-21` | P0 | `scripts/generate_feature_contracts.py:L8-L9,L1772,L1775` | `import sys` ausente causa `NameError` imediato em `main()` ao acessar `sys.argv` e `sys.exit(1)`, quebrando inclusive a proteção `--force`. | Python 3 `sys` (`https://docs.python.org/3/library/sys.html`) |
| `L7-P0-22` | P0 | `tests/verify_feature_contracts.py:L55-L138` | `parse_contracts_yaml_fallback()` corrompe 5 contratos reais (`ARK-WAN-008`, `ARK-LAN-001`, `ARK-WIFI-006`, `ARK-SYS-001`, `ARK-SYS-004`) em escalares single-quoted multilinha (retém `'` e `''`), descarta listas com indentação de 4 espaços ou continuação de item, não trata `null` e corrompe escapes em aspas duplas (propagando corrupção para `generate_feature_audit_md.py`). | YAML 1.2.2 (`https://yaml.org/spec/1.2.2/`) e PyYAML `scanner.py`/`resolver.py` (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/scanner.py`) |
| `L7-P0-23` | P0 | `tests/feature_contracts.yaml:L3483-L3733` | 5 contratos órfãos (`ARK-SYS-008`, `ARK-WAN-011`, `ARK-PERF-006`, `ARK-WIFI-010`, `ARK-WIFI-011`) declaram 8 ações inexistentes (`ntp-sync`, `ntp-save`, `ipv6-npt-status`, `ipv6-npt-set`, `dns-cache-set`, `wifi-roaming-set`, `wifi-smart-enhance`, `wifi-smart-enhance-status`), 3 RPCs órfãos e caminhos/START/UCI errados, passando com 0 erros no verificador. | Cruzamento real contra `equipe-dashboard-control`, `system.sh`, `network.sh`, `wifi.sh`, `ark-clock-preserver` |
| `L7-P1-21` | P1 | `tests/verify_feature_contracts.py:L149-L222` | `validate_contract_objects()` é meramente estrutural: nunca valida existência de `actions`, `rpc_endpoints`, `tests`, `acls`, `services` nem `temp_data`/`persistent_data`; aceita `ARK-*` por substring grep em `AUDIT_DOC`, pula a checagem se `AUDIT_DOC` sumir e falha com `TypeError` se `relations`/`uci_configs` forem `null`. | Python `os.path` (`https://docs.python.org/3/library/os.path.html`) e governança `.agents/rules/10-spec-driven-governance.md` |
| `L7-P1-22` | P1 | `tests/verify_feature_contracts.py:L42-L53,L211-L216` | `load_acl_packages()` ignora `ark-theme.json`, funde permissões UCI `read` e `write` (contrariando `rpcd`), ignora escopos `ubus` e `file`, silencia ausência do arquivo ACL e rebaixa divergências UCI a `warnings` com whitelist contendo `"system"` redundante. | OpenWrt `rpcd` `session.c`/`uci.c` (`https://raw.githubusercontent.com/openwrt/rpcd/master/uci.c`) e `luci-base.json` (`openwrt-24.10`/`25.12`) |
| `L7-P1-23` | P1 | `tests/feature_contracts.yaml:L1-L3733` | 72 ações reais de `equipe-dashboard-control` (incluindo todo `storage_wol.sh` [11], `dns-turbo-*`, `zram-*`, `system-network-mode-*`, `feature-install*`, `transmission-*`, `safe-storage-reboot`, `asu-check-*`, `device-fingerprints`) e 50 arquivos de código (incl. `validation.sh`, `logging.sh`, `led.sh`, `ark-rainbowd.uc`, `ark-theme-ro`, `ark-theme.json`, `ark-mesh-export`, `amneziawg.sh`, 8 hotplugs, 4 protocolos LuCI) não têm contrato; outras 54 ações só casam por wildcard genérico. | Cruzamento real contra `root/` e `src/` (143 arquivos, 301 ações) |
| `L7-P1-24` | P1 | `scripts/generate_feature_contracts.py:L1-L1800` | Dessincronização severa com `tests/feature_contracts.yaml` (69 vs 76 contratos; 7 só no YAML, 16 divergentes, diff `+88/-604` linhas) e sem opção `--output`; executar com `--force` destruiria 7 contratos e reverteria 16 contratos curados. | Diff real em scratch + `docs/audit/STATUS.md:L69` |
| `L7-P1-25` | P1 | `tests/feature_contracts.yaml:L7-L3733` | Descolamento semântico generalizado: 42/71 contratos que citam `tests/test_wan_matrix.py` não são referenciados nele; 11 contratos citam caminhos `temp_data`/`persistent_data` inexistentes no código; `ARK-SQM-002` erra parâmetros (`sqm_up`/`sqm_down` vs `sqm_upload`/`sqm_download`); `ARK-UI-001` cita `rpc.js poll()` inexistente; `ARK-LAN-002` mistura funções internas de outros arquivos em `actions`; `ARK-BLOCK-002` cita `/etc/adblock/adblock.{white,black}list` em vez de `equipe_perf.settings.custom_*`. | Cruzamento real contra `network.sh`, `rpc.js`, `adblock.sh`, `devices.sh`, `ezsetup.sh`, `vpn.sh`, `starlink-telemetry-*` |
| `L7-P2-21` | P2 | `tests/verify_feature_contracts.py:L141-L146,L158,L204-L209,L225-L268,L286,L318` | Fragilidades do verificador: `yaml.safe_load("")` -> `None` causa `AttributeError` em `L286`; `os.path.exists` aceita diretórios e não previne traversal; `canonical_repo` não detecta `/home/`, `/root/` ou `C:\`; `warnings[:10]` trunca silenciosamente; `run_negative_self_tests()` omite 5 ramos de erro e o parser fallback. | PyYAML `__init__.py` (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py`) e Python `os.path` (`https://docs.python.org/3/library/os.path.html`) |
| `L7-P2-22` | P2 | `scripts/generate_feature_contracts.py:L1-L1800` | Todas as 1.800 linhas com CRLF (`\r\n`), docstring em `L4` afirma "70" mas há 69 itens (lacuna `ARK-VPN-005`), usa `yaml.dump` (`Dumper`) em vez de `safe_dump` e fallback de versão `1.5.17` obsoleto em `L1778`. | PyYAML `__init__.py` (`https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py`) |
| `L7-P2-23` | P2 | `tests/feature_contracts.yaml:L1-L3733` | 64/76 contratos congelados em `version: 1.5.2`, lacunas de IDs (`ARK-VPN-005`, `ARK-PERF-001..005`), 77 relações assimétricas, `ARK-WIFI-006`/`ARK-WIFI-009` presos em `state: simulado` apesar de MLO/WED implementados em `wifi.sh`, e `ARK-DIAG-005` listando `/proc/*` em `rpc_endpoints`. | `tests/feature_contracts.yaml` e `root/usr/lib/ark/modules/wifi.sh:L1493,L2595-L2598` |

---

## Referências consultadas

1. **PyYAML (`yaml/pyyaml`, branch `main`) — `safe_load`, `dump` e `safe_dump`**:
   `https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/__init__.py` (L117–L135, L215–L266)
2. **PyYAML (`yaml/pyyaml`, branch `main`) — `Resolver` (regras YAML 1.1 `bool` e `null`)**:
   `https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/resolver.py` (L171–L204)
3. **PyYAML (`yaml/pyyaml`, branch `main`) — `Scanner` (`scan_flow_scalar`, aspas simples/duplas e dobramento multilinha)**:
   `https://raw.githubusercontent.com/yaml/pyyaml/main/lib/yaml/scanner.py` (L1134–L1272)
4. **Especificação YAML 1.2.2 (Seções 7.3.1, 7.3.2 e 8.2.1)**:
   `https://yaml.org/spec/1.2.2/`
5. **OpenWrt `rpcd` (`openwrt/rpcd`, branch `master`) — Carregamento de `/usr/share/rpcd/acl.d/*.json` e escopos `read`/`write`**:
   `https://raw.githubusercontent.com/openwrt/rpcd/master/session.c` (L985–L1070)
6. **OpenWrt `rpcd` (`openwrt/rpcd`, branch `master`) — Aplicação separada de ACL UCI `read` vs `write`**:
   `https://raw.githubusercontent.com/openwrt/rpcd/master/uci.c` (L329–L349, L1285–L1288, L1507–L1510)
7. **OpenWrt LuCI (`openwrt/luci`, branches `openwrt-24.10` e `openwrt-25.12`) — Estrutura canônica de ACL `luci-base.json`**:
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json`
8. **Python 3 Standard Library — Módulo `sys` (`sys.argv`, `sys.exit`)**:
   `https://docs.python.org/3/library/sys.html`
9. **Python 3 Standard Library — Módulo `os.path` (`exists`, `isfile`, `realpath`, `commonpath`)**:
   `https://docs.python.org/3/library/os.path.html`
