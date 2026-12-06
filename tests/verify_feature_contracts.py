#!/usr/bin/env python3
"""
ARK Router: Feature Contract and Living Audit Verifier
Validates tests/feature_contracts.yaml, detects divergences, orphans,
missing ACLs, invalid CLI actions/RPCs, and verifies documentation synchronization
in docs/FEATURE_AUDIT_AND_REBOOT.md.
Strictly POSIX and embedded compliant. Max file size < 4000 lines.
"""

import fnmatch
import glob
import json
import os
import re
import sys

try:
    import yaml
except ImportError:
    yaml = None

REPO_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
CONTRACTS_FILE = os.path.join(REPO_DIR, "tests", "feature_contracts.yaml")
AUDIT_DOC = os.path.join(REPO_DIR, "docs", "FEATURE_AUDIT_AND_REBOOT.md")
ACL_FILE = os.path.join(REPO_DIR, "root", "usr", "share", "rpcd", "acl.d", "luci-app-equipe-dashboard.json")

try:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass

REQUIRED_KEYS = [
    "id", "name", "purpose", "state", "files", "actions",
    "rpc_endpoints", "acls", "dependencies", "uci_configs",
    "services", "persistent_data", "temp_data", "boot_behavior",
    "can_modify", "cannot_modify", "relations", "hw_limitations",
    "openwrt_limitations", "profiles", "version", "tests", "real_hw_required"
]

VALID_STATES = [
    "planejado", "implementado", "experimental", "funcional",
    "parcial", "corrigido", "obsoleto", "removido", "simulado",
    "dependente de hardware real"
]

_YAML_DQ_ESC = {
    "0": "\0",
    "a": "\a",
    "b": "\b",
    "t": "\t",
    "n": "\n",
    "v": "\v",
    "f": "\f",
    "r": "\r",
    "e": "\x1b",
    " ": " ",
    '"': '"',
    "/": "/",
    "\\": "\\",
    "'": "'",
}

_NON_CLI_ACTION_MARKERS = (
    "()", " execution", " boot()", " start()", " reload",
    " init()", " render()", " daemon ", " run",
)
_SYSTEM_COMMANDS = {"firewall"}


def load_acl_packages():
    if not os.path.isfile(ACL_FILE):
        return set()
    with open(ACL_FILE, "r", encoding="utf-8") as f:
        data = json.load(f)
    pkgs = set()
    app_data = data.get("luci-app-equipe-dashboard", {})
    for section in ["read", "write"]:
        uci_list = app_data.get(section, {}).get("uci", [])
        for p in uci_list:
            pkgs.add(p)
    return pkgs


def load_real_codebase_symbols(repo_dir=REPO_DIR):
    """Extract real CLI actions, shell functions and executable basenames from the repository."""
    actions = {"audit-system", "ark-doctor", "system-processes-telemetry"}
    shell_funcs = set()
    binaries = set()

    # 1. Extract top-level case labels from handle_*() in root/usr/lib/ark/modules/*.sh
    mod_glob = os.path.join(repo_dir, "root", "usr", "lib", "ark", "modules", "*.sh")
    for path in sorted(glob.glob(mod_glob)):
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            txt = fh.read().replace("\r\n", "\n")
        for fn in re.findall(r"^[ \t]*([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{?", txt, re.M):
            shell_funcs.add(fn)
        m = re.search(r"^handle_\w+\s*\(\)\s*\{(.*)", txt, re.M | re.S)
        if not m:
            continue
        body = m.group(1)
        end_fn = re.search(r"^\}", body, re.M)
        fn_body = body[:end_fn.start()] if end_fn else body

        in_main = False
        depth = 0
        main_indent = 0
        for line in fn_body.splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            if not in_main:
                cm = re.match(r"^(\t+)case\s+\"\$(?:1|action|cmd|subcmd)\"\s+in\b", line)
                if cm:
                    in_main = True
                    main_indent = len(cm.group(1))
                    depth = 1
                continue
            code = re.sub(r"(?:^|\s)#.*$", "", line)
            opens = len(re.findall(r"(?:^|[;\t (])case\s+", code))
            closes = len(re.findall(r"(?:^|[;\t ])esac(?:\b|[;\t )])", code))
            if depth == 1 and opens == 0 and closes == 0:
                lm = re.match(r"^(\t+)([a-zA-Z0-9_.*|-]+)\)\s*(?:#.*)?$", line)
                if lm and len(lm.group(1)) <= main_indent + 1:
                    for pat in lm.group(2).split("|"):
                        pat = pat.strip()
                        if pat and pat != "*":
                            actions.add(pat)
            depth += opens - closes
            if depth <= 0:
                break

    # 2. Extract shared shell function names in root/usr/lib/ark/*.sh
    lib_glob = os.path.join(repo_dir, "root", "usr", "lib", "ark", "*.sh")
    for path in sorted(glob.glob(lib_glob)):
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            txt = fh.read()
        for fn in re.findall(r"^[ \t]*([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{?", txt, re.M):
            shell_funcs.add(fn)

    # 3. Extract executable/script basenames under root/
    for rel_sub in (
        ("root", "usr", "bin"),
        ("root", "usr", "sbin"),
        ("root", "usr", "libexec"),
        ("root", "etc", "init.d"),
        ("root", "etc", "uci-defaults"),
    ):
        dpath = os.path.join(repo_dir, *rel_sub)
        if os.path.isdir(dpath):
            for entry in os.listdir(dpath):
                if not entry.startswith("."):
                    binaries.add(entry)

    return {
        "actions": actions,
        "shell_funcs": shell_funcs,
        "binaries": binaries,
    }


def _strip_unquoted_comment(val):
    """Strip inline YAML `# ...` comments from unquoted scalars."""
    if not val:
        return val
    if val[0] in ("'", '"'):
        return val
    m = re.search(r"\s+#.*$", val)
    return val[:m.start()].rstrip() if m else val


def _decode_double_quoted(val):
    """Decode YAML double-quoted scalar with full C/YAML escapes."""
    inner = val[1:-1]
    try:
        return json.loads(val)
    except Exception:
        def _repl(m):
            esc = m.group(1)
            if esc.startswith("x") and len(esc) == 3:
                return chr(int(esc[1:], 16))
            if esc.startswith("u") and len(esc) == 5:
                return chr(int(esc[1:], 16))
            return _YAML_DQ_ESC.get(esc, "\\" + esc)
        return re.sub(r"\\(x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|.)", _repl, inner)


def parse_contracts_yaml_fallback(text):
    """Zero-dependency YAML subset parser for tests/feature_contracts.yaml when PyYAML is absent.

    Supports YAML 1.2.2 single-quoted multiline scalars (folding newlines and unescaping '' -> '),
    double-quoted scalars with escape sequences, null/~, negative ints, inline [],
    both 2-space and 4-space indented lists, and multiline list-item continuations.
    """
    metadata = {}
    features = []
    mode = None
    cur_feat = None
    cur_key = None
    cur_uci = None
    # Pending scalar accumulator: [setter_fn, raw_str]
    pending = None

    def parse_scalar(val):
        val = val.strip()
        val = _strip_unquoted_comment(val)
        if val == "[]":
            return []
        if val in ("null", "Null", "NULL", "~"):
            return None
        if val in ("true", "True", "TRUE"):
            return True
        if val in ("false", "False", "FALSE"):
            return False
        if len(val) >= 2 and val.startswith("'") and val.endswith("'"):
            return val[1:-1].replace("''", "'")
        if len(val) >= 2 and val.startswith('"') and val.endswith('"'):
            return _decode_double_quoted(val)
        if re.fullmatch(r"-?[0-9]+", val):
            return int(val)
        return val

    def flush_pending():
        nonlocal pending
        if pending is not None:
            setter, raw_val = pending
            setter(parse_scalar(raw_val))
            pending = None

    def set_pending(setter, raw_val):
        nonlocal pending
        flush_pending()
        pending = [setter, raw_val]

    def _split_kv(s):
        idx = s.find(":")
        if idx == -1:
            return None, None
        return s[:idx].strip(), s[idx + 1:].strip()

    def _is_quoted_open(raw_str):
        s = raw_str.strip()
        if not s:
            return False
        if s.startswith("'"):
            if len(s) < 2:
                return True
            # Count trailing consecutive single quotes after the opening quote
            body = s[1:]
            # Walk single-quoted string: '' is escaped quote, single ' closes
            i = 0
            while i < len(body):
                if body[i] == "'":
                    if i + 1 < len(body) and body[i + 1] == "'":
                        i += 2
                        continue
                    return i != len(body) - 1
                i += 1
            return True
        if s.startswith('"'):
            if len(s) < 2:
                return True
            escaped = False
            for idx_c in range(1, len(s)):
                ch = s[idx_c]
                if escaped:
                    escaped = False
                    continue
                if ch == "\\":
                    escaped = True
                    continue
                if ch == '"':
                    return idx_c != len(s) - 1
            return True
        return False

    for raw_line in text.splitlines():
        line = raw_line.rstrip("\r")
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.startswith("#") and (pending is None or not _is_quoted_open(pending[1])):
            continue

        indent = len(line) - len(line.lstrip(" "))

        if indent == 0 and stripped == "metadata:":
            flush_pending()
            mode = "metadata"
            continue
        if indent == 0 and stripped == "features:":
            flush_pending()
            mode = "features"
            continue

        if mode == "metadata":
            if indent >= 2 and ":" in stripped and (pending is None or not _is_quoted_open(pending[1])):
                k, v = _split_kv(stripped)
                if k:
                    set_pending(lambda val, key=k: metadata.__setitem__(key, val), v)
            elif indent >= 4 and pending is not None:
                pending[1] = pending[1] + " " + stripped
            continue

        if mode == "features":
            # New feature item at indent 0: "- id: ..."
            if indent == 0 and line.startswith("- id:"):
                flush_pending()
                if cur_feat is not None:
                    features.append(cur_feat)
                cur_feat = {}
                cur_key = "id"
                cur_uci = None
                _, v = _split_kv(line[2:])
                set_pending(lambda val, f=cur_feat: f.__setitem__("id", val), v)
                continue

            if cur_feat is None:
                continue

            # Inside an open quoted multiline scalar: treat any deeper line as continuation
            if pending is not None and _is_quoted_open(pending[1]) and indent >= 2:
                pending[1] = pending[1] + " " + stripped
                continue

            # Feature-level key at indent 2 (not a list item)
            if indent == 2 and not stripped.startswith("- "):
                flush_pending()
                k, v = _split_kv(stripped)
                if k is not None:
                    cur_key = k
                    cur_uci = None
                    if v == "":
                        cur_feat[k] = []
                    else:
                        set_pending(lambda val, f=cur_feat, key=k: f.__setitem__(key, val), v)
                continue

            # List item at indent 2 ("  - ...")
            if indent == 2 and stripped.startswith("- "):
                flush_pending()
                item_str = stripped[2:].strip()
                if cur_key == "uci_configs" and item_str.startswith("package:"):
                    _, pkg_v = _split_kv(item_str)
                    cur_uci = {"package": None, "sections": []}
                    if not isinstance(cur_feat.get(cur_key), list):
                        cur_feat[cur_key] = []
                    cur_feat[cur_key].append(cur_uci)
                    set_pending(lambda val, u=cur_uci: u.__setitem__("package", val), pkg_v)
                else:
                    if not isinstance(cur_feat.get(cur_key), list):
                        cur_feat[cur_key] = []
                    lst = cur_feat[cur_key]
                    lst.append(None)
                    pos = len(lst) - 1
                    set_pending(lambda val, target=lst, i=pos: target.__setitem__(i, val), item_str)
                continue

            # Indented >= 4 lines: nested uci_configs, 4-space lists, or multiline continuations
            if indent >= 4:
                if cur_key == "uci_configs":
                    if stripped.startswith("- package:"):
                        flush_pending()
                        _, pkg_v = _split_kv(stripped[2:].strip())
                        cur_uci = {"package": None, "sections": []}
                        if not isinstance(cur_feat.get(cur_key), list):
                            cur_feat[cur_key] = []
                        cur_feat[cur_key].append(cur_uci)
                        set_pending(lambda val, u=cur_uci: u.__setitem__("package", val), pkg_v)
                        continue
                    if cur_uci is not None:
                        if stripped == "sections:" or stripped == "sections: []":
                            flush_pending()
                            cur_uci["sections"] = []
                            continue
                        if stripped.startswith("- "):
                            flush_pending()
                            sec_list = cur_uci["sections"]
                            sec_list.append(None)
                            pos = len(sec_list) - 1
                            set_pending(lambda val, target=sec_list, i=pos: target.__setitem__(i, val), stripped[2:].strip())
                            continue

                # 4-space list item for standard list keys (e.g. "    - item")
                if stripped.startswith("- ") and isinstance(cur_feat.get(cur_key), list):
                    flush_pending()
                    lst = cur_feat[cur_key]
                    lst.append(None)
                    pos = len(lst) - 1
                    set_pending(lambda val, target=lst, i=pos: target.__setitem__(i, val), stripped[2:].strip())
                    continue

                # Continuation line for multiline scalar or multiline list item
                if pending is not None:
                    pending[1] = pending[1] + " " + stripped
                    continue

    flush_pending()
    if cur_feat is not None:
        features.append(cur_feat)

    return {"metadata": metadata, "features": features}


def load_contracts_data(path):
    with open(path, "r", encoding="utf-8") as f:
        raw = f.read()
    data = yaml.safe_load(raw) if yaml is not None else parse_contracts_yaml_fallback(raw)
    if not isinstance(data, dict):
        raise ValueError(f"Raiz YAML inválida em {path}: esperado mapeamento, obtido {type(data).__name__}")
    return data


def _resolve_repo_file(rel_path, allow_root_fallback=True):
    """Verify rel_path resolves to a regular file strictly inside REPO_DIR."""
    if not isinstance(rel_path, str) or not rel_path.strip():
        return False
    repo_real = os.path.realpath(REPO_DIR)
    candidates = [os.path.join(REPO_DIR, rel_path)]
    if allow_root_fallback:
        candidates.append(os.path.join(REPO_DIR, "root", rel_path))
    for cand in candidates:
        cand_real = os.path.realpath(cand)
        try:
            inside = os.path.commonpath([repo_real, cand_real]) == repo_real
        except ValueError:
            inside = False
        if inside and os.path.isfile(cand_real):
            return True
    return False


def _matches_action(token, real_actions):
    if token in real_actions:
        return True
    if any(ch in token for ch in ("*", "?", "[")):
        return any(fnmatch.fnmatch(act, token) for act in real_actions)
    return False


def validate_contract_objects(contracts, acl_packages, doc_content="", codebase_symbols=None):
    errors = []
    warnings = []
    seen_ids = set()

    if codebase_symbols is None:
        codebase_symbols = load_real_codebase_symbols(REPO_DIR)
    real_actions = codebase_symbols.get("actions", set())
    shell_funcs = codebase_symbols.get("shell_funcs", set())
    binaries = codebase_symbols.get("binaries", set())

    meta = contracts.get("metadata") or {}
    features = contracts.get("features") or []

    canon_repo = str(meta.get("canonical_repo", ""))
    if (
        ":/" in canon_repo
        or ":\\" in canon_repo
        or canon_repo.startswith(("/Users/", "/home/", "/root/"))
    ):
        errors.append(f"[metadata] canonical_repo contém caminho absoluto de máquina: '{canon_repo}'")

    declared_total = meta.get("total_features")
    if declared_total is not None:
        try:
            if int(declared_total) != len(features):
                errors.append(f"[metadata] total_features ({declared_total}) diverge de len(features) ({len(features)}).")
        except (TypeError, ValueError):
            errors.append(f"[metadata] total_features inválido: '{declared_total}'.")

    for idx, feat in enumerate(features, 1):
        if not isinstance(feat, dict):
            errors.append(f"[Item {idx}] Entrada de funcionalidade inválida (esperado mapeamento).")
            continue
        f_id = feat.get("id")
        if not f_id:
            errors.append(f"[Item {idx}] Funcionalidade sem 'id'.")
            continue
        if f_id in seen_ids:
            errors.append(f"[{f_id}] ID duplicado no catálogo.")
        seen_ids.add(f_id)

    for feat in features:
        if not isinstance(feat, dict):
            continue
        f_id = feat.get("id")
        if not f_id:
            continue

        # 1. Checar todas as 23 chaves obrigatórias
        for key in REQUIRED_KEYS:
            if key not in feat:
                errors.append(f"[{f_id}] Chave obrigatória ausente: '{key}'.")

        # 2. Checar estado permitido
        state = feat.get("state")
        if state not in VALID_STATES:
            errors.append(f"[{f_id}] Estado inválido '{state}'. Deve ser um dos: {VALID_STATES}")

        # 2b. Semântica de tipos e listas não vazias (Lote 001)
        files_list = feat.get("files")
        if not isinstance(files_list, list) or len(files_list) == 0:
            errors.append(f"[{f_id}] Propriedade 'files' deve ser uma lista não vazia.")
        profiles_list = feat.get("profiles")
        if not isinstance(profiles_list, list) or not profiles_list or not set(profiles_list).issubset({"lite", "full"}):
            errors.append(f"[{f_id}] Propriedade 'profiles' inválida: {profiles_list}")
        if not isinstance(feat.get("real_hw_required"), bool):
            errors.append(f"[{f_id}] Propriedade 'real_hw_required' deve ser booleana.")

        # 2c. Integridade relacional (relations devem apontar para IDs existentes e nunca para si mesmo)
        relations_list = feat.get("relations")
        if relations_list is None:
            relations_list = []
        elif not isinstance(relations_list, list):
            errors.append(f"[{f_id}] Propriedade 'relations' deve ser uma lista.")
            relations_list = []
        for rel_id in relations_list:
            if rel_id == f_id:
                errors.append(f"[{f_id}] Auto-relação inválida apontando para si mesmo: '{rel_id}'.")
            elif rel_id not in seen_ids:
                errors.append(f"[{f_id}] Relação órfã aponta para ID inexistente: '{rel_id}'.")

        # 3. Checar existência dos arquivos no repositório (contenção + arquivo regular)
        for rel_file in files_list if isinstance(files_list, list) else []:
            if not _resolve_repo_file(rel_file, allow_root_fallback=True):
                errors.append(f"[{f_id}] Arquivo não encontrado no repositório: {rel_file}")

        # 3b. Checar existência dos testes referenciados no repositório
        tests_list = feat.get("tests")
        if tests_list is not None and not isinstance(tests_list, list):
            errors.append(f"[{f_id}] Propriedade 'tests' deve ser uma lista.")
        else:
            for rel_test in tests_list or []:
                if not _resolve_repo_file(rel_test, allow_root_fallback=False):
                    errors.append(f"[{f_id}] Arquivo de teste não encontrado no repositório: {rel_test}")

        # 3c. Validar ações CLI e rpc_endpoints de equipe-dashboard-control contra o código real (L7-P0-23)
        actions_list = feat.get("actions")
        if actions_list is not None and not isinstance(actions_list, list):
            errors.append(f"[{f_id}] Propriedade 'actions' deve ser uma lista.")
        else:
            for act in actions_list or []:
                if not isinstance(act, str) or not act.strip():
                    continue
                if any(marker in act for marker in _NON_CLI_ACTION_MARKERS):
                    continue
                tok = act.split()[0]
                if tok in _SYSTEM_COMMANDS or tok in binaries or tok in shell_funcs:
                    continue
                if not _matches_action(tok, real_actions):
                    errors.append(f"[{f_id}] Ação órfã inexistente no código real: '{act}' (token '{tok}').")

        rpc_list = feat.get("rpc_endpoints")
        if rpc_list is not None and not isinstance(rpc_list, list):
            errors.append(f"[{f_id}] Propriedade 'rpc_endpoints' deve ser uma lista.")
        else:
            for rpc in rpc_list or []:
                if not isinstance(rpc, str) or not rpc.strip():
                    continue
                if rpc.startswith("/usr/sbin/equipe-dashboard-control "):
                    parts = rpc.split()
                    if len(parts) < 2 or not _matches_action(parts[1], real_actions):
                        errors.append(f"[{f_id}] RPC órfão inexistente no código real: '{rpc}'.")

        # 4. Checar pacotes UCI declarados contra ACL do rpcd
        uci_list = feat.get("uci_configs")
        if uci_list is None:
            uci_list = []
        elif not isinstance(uci_list, list):
            errors.append(f"[{f_id}] Propriedade 'uci_configs' deve ser uma lista.")
            uci_list = []
        for uci_item in uci_list:
            pkg = uci_item.get("package") if isinstance(uci_item, dict) else uci_item
            if pkg and pkg not in acl_packages:
                if pkg not in ["uhttpd", "nlbwmon", "upnpd", "adblock", "zerotier", "usteer"]:
                    warnings.append(f"[{f_id}] Pacote UCI '{pkg}' não listado na ACL luci-app-equipe-dashboard.")

        # 5. Checar presença no documento Markdown
        if doc_content and f_id not in doc_content:
            errors.append(f"[{f_id}] Funcionalidade ausente no documento {AUDIT_DOC}.")

    return seen_ids, errors, warnings


def run_negative_self_tests(acl_packages, codebase_symbols=None):
    """Testes negativos de esquema e fallback YAML (Lote 001 + L7-P0-22/23)."""
    bad_contract = {
        "metadata": {"version": "2.2.31", "total_features": 2, "canonical_repo": "C:/Users/Test"},
        "features": [{
            "id": "ARK-BAD-001",
            "name": "Contrato Inválido",
            "purpose": "Teste negativo",
            "state": "estado_inexistente",
            "files": ["arquivo/inexistente.sh"],
            "actions": ["acao-fantasma-inexistente"],
            "rpc_endpoints": ["/usr/sbin/equipe-dashboard-control rpc-fantasma-*"],
            "acls": [],
            "dependencies": [],
            "uci_configs": [],
            "services": [],
            "persistent_data": [],
            "temp_data": [],
            "boot_behavior": "N/A",
            "can_modify": [],
            "cannot_modify": [],
            "relations": ["ARK-GHOST-999"],
            "hw_limitations": "N/A",
            "openwrt_limitations": "N/A",
            "profiles": ["invalid_profile"],
            "version": "2.2.31",
            "tests": ["tests/inexistente_fantasma.py"],
            "real_hw_required": "nao_booleano"
        }]
    }
    _, neg_errors, _ = validate_contract_objects(
        bad_contract, acl_packages, "", codebase_symbols=codebase_symbols
    )
    expected_triggers = [
        "canonical_repo",
        "total_features",
        "Estado inválido",
        "profiles",
        "real_hw_required",
        "Relação órfã",
        "Arquivo não encontrado",
        "Arquivo de teste não encontrado",
        "Ação órfã",
        "RPC órfão",
    ]
    for trig in expected_triggers:
        if not any(trig in e for e in neg_errors):
            return False, f"Teste negativo falhou em detectar '{trig}'"

    # Self-test do fallback parser YAML zero-dep (L7-P0-22)
    sample_yaml = (
        "metadata:\n"
        "  version: 2.2.31\n"
        "  total_features: 1\n"
        "  optional: null\n"
        "features:\n"
        "- id: ARK-TEST-001\n"
        "  purpose: 'Texto com ''aspas simples'' e quebra\n"
        "    na segunda linha.'\n"
        "  escaped: \"Linha 1\\n\\t\\\"citada\\\" e barra \\\\ e ''dupla''\"\n"
        "  files:\n"
        "    - root/usr/lib/ark/common.sh\n"
        "    - linha longa\n"
        "      continuada\n"
        "  real_hw_required: false\n"
    )
    parsed = parse_contracts_yaml_fallback(sample_yaml)
    if parsed["metadata"].get("optional") is not None:
        return False, "Fallback YAML falhou em converter 'null' para None"
    f0 = parsed["features"][0]
    if f0.get("purpose") != "Texto com 'aspas simples' e quebra na segunda linha.":
        return False, f"Fallback YAML corrompeu single-quoted multilinha: {f0.get('purpose')!r}"
    if f0.get("escaped") != "Linha 1\n\t\"citada\" e barra \\ e ''dupla''":
        return False, f"Fallback YAML corrompeu escapes double-quoted: {f0.get('escaped')!r}"
    if f0.get("files") != ["root/usr/lib/ark/common.sh", "linha longa continuada"]:
        return False, f"Fallback YAML falhou em lista 4 espaços/continuação: {f0.get('files')!r}"

    return True, "OK"


def verify_contracts():
    print("============================================================")
    print("      ARK ROUTER: AUDITORIA DE CONTRATOS E DIVERGÊNCIAS      ")
    print("============================================================")

    if not os.path.isfile(CONTRACTS_FILE):
        print(f"[ERRO FATAL] Arquivo de contratos não encontrado: {CONTRACTS_FILE}", file=sys.stderr)
        return False

    try:
        contracts = load_contracts_data(CONTRACTS_FILE)
    except Exception as e:
        print(f"[ERRO FATAL] Erro ao carregar YAML: {e}", file=sys.stderr)
        return False

    features = contracts.get("features", [])
    parser_mode = "PyYAML" if yaml is not None else "Fallback Nativo Zero-Dep"
    print(f"Total de funcionalidades registradas: {len(features)} (Parser: {parser_mode})")

    acl_packages = load_acl_packages()
    codebase_symbols = load_real_codebase_symbols(REPO_DIR)
    doc_content = ""
    if os.path.isfile(AUDIT_DOC):
        with open(AUDIT_DOC, "r", encoding="utf-8") as df:
            doc_content = df.read()

    seen_ids, errors, warnings = validate_contract_objects(
        contracts, acl_packages, doc_content, codebase_symbols=codebase_symbols
    )
    neg_ok, neg_msg = run_negative_self_tests(acl_packages, codebase_symbols=codebase_symbols)
    if not neg_ok:
        errors.append(f"[SELF-TEST LOTE 001/L7] {neg_msg}")

    print(f"\n[1/4] Validação de Estrutura, Ações, RPCs e Semântica: {len(seen_ids)} IDs verificados.")
    if errors:
        print(f"\n[FALHA] Encontrados {len(errors)} erros nos contratos:")
        for err in errors[:20]:
            print(f"  [FAIL] {err}")
        if len(errors) > 20:
            print(f"  ... e mais {len(errors) - 20} erros.")
        return False
    else:
        print(f"  [OK] Todos os {len(seen_ids)} contratos possuem as 23 propriedades, ações/RPCs reais, tipos válidos e relações íntegras!")

    print("\n[2/4] Testes Negativos de Esquema & Fallback YAML (Lote 001 / L7-P0-22..23):")
    print("  [OK] 10/10 gatilhos de rejeição + round-trip fallback YAML validados!")

    print("\n[3/4] Auditoria de Divergências UCI / ACL:")
    if warnings:
        print(f"  [INFO] {len(warnings)} avisos informativos:")
        for w in warnings[:10]:
            print(f"    - {w}")
        if len(warnings) > 10:
            print(f"    ... e mais {len(warnings) - 10} avisos.")
    else:
        print("  [OK] Zero divergências estruturais entre contratos, ações/RPCs reais e ACLs!")

    print("\n[4/4] Sincronismo com a Documentação Viva:")
    if doc_content:
        print(f"  [OK] Todos os {len(seen_ids)} IDs estão formalmente documentados em docs/FEATURE_AUDIT_AND_REBOOT.md!")
    else:
        print("  [INFO] Documentação docs/FEATURE_AUDIT_AND_REBOOT.md será sincronizada na etapa seguinte.")

    print("============================================================")
    print("      CONTRATOS AUDITADOS E VALIDADOS COM SUCESSO!           ")
    print("============================================================")
    return True


if __name__ == "__main__":
    success = verify_contracts()
    sys.exit(0 if success else 1)
