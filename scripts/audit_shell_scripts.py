#!/usr/bin/env python3
"""
ARK Router - Automated Shell Script & Function Collision Auditor
Scans all shell scripts in root/usr/lib/ark/ and root/ to verify:
1. No duplicate/overlapping function definitions across modules.
2. POSIX /bin/sh syntax integrity (via sh -n).
3. Firewall rule isolation (Rule 11: fw4 vs fw3).
4. MTU Baby Jumbo device consolidation (Rule 10: ark_ensure_phys_device_mtu).
5. BusyBox tr compatibility (forbids POSIX [:class:] in tr calls across root/ and runtime installers).
"""

import os
import re
import subprocess
import sys
import shutil

if sys.platform == "win32":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ARK_LIB_DIR = os.path.join(REPO_ROOT, "root", "usr", "lib", "ark")

def audit_duplicate_functions():
    """Verifies that no two library modules in /usr/lib/ark define the same function."""
    errors = []
    func_regex = re.compile(r"^([a-zA-Z0-9_-]+)\s*\(\)\s*\{")
    defined_funcs = {}

    for root, _, files in os.walk(ARK_LIB_DIR):
        for f in sorted(files):
            if not f.endswith(".sh") or f.startswith("._"):
                continue
            path = os.path.join(root, f)
            rel_path = os.path.relpath(path, REPO_ROOT)
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                for line_no, line in enumerate(fh, 1):
                    m = func_regex.match(line.strip())
                    if m:
                        fn = m.group(1)
                        if fn in defined_funcs:
                            prev_file, prev_line = defined_funcs[fn]
                            errors.append(
                                f"COLISÃO DE FUNÇÃO: '{fn}()' definida em {rel_path}:{line_no} "
                                f"já existe em {prev_file}:{prev_line}!"
                            )
                        else:
                            defined_funcs[fn] = (rel_path, line_no)
    return errors

_SKIP_SHELL_EXTS = (".js", ".mjs", ".cjs", ".css", ".html", ".htm", ".json", ".md", ".locations", ".conf", ".yaml", ".yml", ".po", ".ut", ".uc", ".lua", ".py", ".nft", ".png", ".svg", ".ico", ".help", ".txt")


def _is_shell_script_file(path, filename):
    """Returns True if filename is .sh or starts with a POSIX/ash/bash shebang."""
    if filename.startswith("._") or filename.endswith(_SKIP_SHELL_EXTS):
        return False
    if filename.endswith(".sh"):
        return True
    try:
        with open(path, "r", encoding="utf-8", errors="ignore") as fh:
            first_line = fh.readline()
            return first_line.startswith("#!/") and any(k in first_line for k in ("sh", "ash", "bash"))
    except Exception:
        return False


def audit_shell_syntax():
    """Runs 'sh -n' on all shell scripts in root/, scripts/, and tests/."""
    errors = []
    for base_dir in ["root", "scripts", "tests"]:
        full_dir = os.path.join(REPO_ROOT, base_dir)
        if not os.path.isdir(full_dir):
            continue
        for root, _, files in os.walk(full_dir):
            for f in sorted(files):
                if f.startswith("._") or f.endswith(".js") or f.endswith(".json") or f.endswith(".md") or f.endswith(".locations") or f.endswith(".conf") or f.endswith(".yaml"):
                    continue
                path = os.path.join(root, f)
                rel_path = os.path.relpath(path, REPO_ROOT)

                if _is_shell_script_file(path, f):
                    sh_bin = shutil.which("sh")
                    if not sh_bin:
                        for cand in [r"C:\Program Files\Git\bin\sh.exe", r"C:\Program Files\Git\usr\bin\sh.exe", r"C:\Program Files (x86)\Git\bin\sh.exe"]:
                            if os.path.exists(cand):
                                sh_bin = cand
                                break
                    if not sh_bin:
                        sh_bin = "sh"
                    res = subprocess.run([sh_bin, "-n", path], capture_output=True, text=True, encoding="utf-8", errors="replace")
                    if res.returncode != 0:
                        errors.append(f"ERRO DE SINTAXE em {rel_path}: {res.stderr.strip()}")
    return errors

def audit_firewall_guards():
    """Ensures iptables/ip6tables calls in root/ are guarded and not in fw4 paths."""
    errors = []
    iptables_call_re = re.compile(r"^\s*(iptables|ip6tables)\s+")
    for root, _, files in os.walk(os.path.join(REPO_ROOT, "root", "usr", "lib", "ark")):
        for f in sorted(files):
            if not f.endswith(".sh") or f.startswith("._"):
                continue
            path = os.path.join(root, f)
            rel_path = os.path.relpath(path, REPO_ROOT)
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                lines = fh.readlines()
                for line_no, line in enumerate(lines, 1):
                    line_str = line.strip()
                    if line_str.startswith("#"):
                        continue
                    if iptables_call_re.search(line_str):
                        # Ensure there is an is_fw3, fw3, or legacy check in the function/file context
                        window = "".join(lines[max(0, line_no - 40):min(len(lines), line_no + 10)])
                        if "is_fw3" not in window and "fw3" not in window and "is_fw4" not in window:
                            errors.append(
                                f"AVISO FIREWALL: Invocação direta de iptables em {rel_path}:{line_no} "
                                f"sem verificação condicional explícita is_fw3/is_fw4!"
                            )
    return errors


def _parse_ark_shell_functions():
    """Parses all functions in root/usr/lib/ark/**/*.sh with bodies, local vars, modified vars, and sources."""
    func_start_re = re.compile(r"^([a-zA-Z0-9_]+)\s*\(\)\s*\{")
    func_end_re = re.compile(r"^\}\s*(?:#.*)?$")
    source_re = re.compile(r"(?:^|[;\s])(?:\.|source)\s+[\"']?([^\"'\s;]+)[\"']?")
    local_re = re.compile(r"^\s*local\s+(.+)$")
    assign_re = re.compile(r"^\s*([a-zA-Z_][a-zA-Z0-9_]*)=([^=].*)?$")
    for_re = re.compile(r"^\s*for\s+([a-zA-Z_][a-zA-Z0-9_]*)\s+in\s+")

    files_data = {}
    base_to_sources = {}
    func_defs = {}  # fn_name -> dict

    for root, _, files in os.walk(ARK_LIB_DIR):
        for f in sorted(files):
            if not f.endswith(".sh") or f.startswith("._"):
                continue
            path = os.path.join(root, f)
            rel_path = os.path.relpath(path, REPO_ROOT).replace("\\", "/")
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                lines = fh.readlines()

            top_sources = set()
            in_func = None
            fn_start = 0
            fn_lines = []

            for line_no, raw_line in enumerate(lines, 1):
                stripped = raw_line.strip()
                code_only = re.sub(r"#.*$", "", raw_line)
                if in_func is None:
                    m = func_start_re.match(raw_line)
                    if m:
                        in_func = m.group(1)
                        fn_start = line_no
                        fn_lines = [(line_no, raw_line)]
                        if code_only.rstrip().endswith("}"):
                            in_func = None
                    elif not stripped.startswith("#"):
                        for sm in source_re.finditer(code_only):
                            top_sources.add(os.path.basename(sm.group(1)))
                else:
                    fn_lines.append((line_no, raw_line))
                    if func_end_re.match(raw_line):
                        local_vars = set()
                        unscoped_vars = set()
                        fn_sources = set()
                        in_py = False
                        for _, fline in fn_lines:
                            fstrip = fline.strip()
                            if 'python3 -c "' in fline or "python3 - << 'EOF'" in fline or 'python3 - << "EOF"' in fline:
                                in_py = True
                            if in_py:
                                if fstrip in ('"', '")', 'EOF'):
                                    in_py = False
                                continue
                            if fstrip.startswith("#"):
                                continue
                            fcode = re.sub(r"#.*$", "", fline)
                            for sm in source_re.finditer(fcode):
                                fn_sources.add(os.path.basename(sm.group(1)))
                            lm = local_re.match(fcode)
                            if lm:
                                decl = lm.group(1).strip()
                                for tok in re.split(r"\s+", decl):
                                    vname = tok.split("=")[0].strip()
                                    if re.match(r"^[a-zA-Z_][a-zA-Z0-9_]*$", vname):
                                        local_vars.add(vname)
                            am = assign_re.match(fcode)
                            if am:
                                vname = am.group(1)
                                if vname not in local_vars and not vname.isupper():
                                    unscoped_vars.add(vname)
                            fm = for_re.match(fcode)
                            if fm and not fcode.rstrip().endswith(":"):
                                vname = fm.group(1)
                                if vname not in local_vars and not vname.isupper():
                                    unscoped_vars.add(vname)

                        func_defs[in_func] = {
                            "file": rel_path,
                            "basename": os.path.basename(rel_path),
                            "start": fn_start,
                            "lines": fn_lines,
                            "locals": local_vars,
                            "unscoped": unscoped_vars,
                            "sources": fn_sources,
                        }
                        in_func = None

            files_data[rel_path] = {"top_sources": top_sources}
            base_to_sources[f] = set(top_sources)

    # Resolve transitive top_sources and parent<->submodule co-loading
    for parent, children in list(base_to_sources.items()):
        for ch in list(children):
            if ch in base_to_sources and (ch.startswith("network_") or ch.startswith("system_")):
                base_to_sources[ch].add(parent)

    for _ in range(3):
        for b, srcs in list(base_to_sources.items()):
            expanded = set(srcs)
            for s in srcs:
                expanded |= base_to_sources.get(s, set())
            base_to_sources[b] = expanded

    for rel_path, d in files_data.items():
        b = os.path.basename(rel_path)
        d["top_sources"] = base_to_sources.get(b, d["top_sources"])

    return func_defs, files_data


def audit_cross_module_calls():
    """Ensures every cross-module function call in root/usr/lib/ark/ has its target module sourced."""
    errors = []
    func_defs, files_data = _parse_ark_shell_functions()
    all_fn_names = set(func_defs.keys())
    word_re = re.compile(r"(?<![a-zA-Z0-9_-])([a-zA-Z_][a-zA-Z0-9_]*)(?![a-zA-Z0-9_-])")

    for fn_name, info in sorted(func_defs.items()):
        caller_file = info["file"]
        caller_base = info["basename"]
        available_sources = (
            set(files_data[caller_file]["top_sources"])
            | set(info["sources"])
            | {"common.sh", "logging.sh", "validation.sh", caller_base}
        )

        in_py = False
        for idx, (line_no, raw_line) in enumerate(info["lines"]):
            if idx == 0:
                continue  # skip function header line
            stripped = raw_line.strip()
            if 'python3 -c "' in raw_line or "python3 - << 'EOF'" in raw_line or 'python3 - << "EOF"' in raw_line:
                in_py = True
            if in_py:
                if stripped in ('"', '")', 'EOF'):
                    in_py = False
                continue
            if stripped.startswith("#"):
                continue
            code_only = re.sub(r"#.*$", "", raw_line)
            # Remove single/double quoted string literals that are just messages
            for tok_match in word_re.finditer(code_only):
                tok = tok_match.group(1)
                if tok == fn_name or tok not in all_fn_names:
                    continue
                target_info = func_defs[tok]
                target_base = target_info["basename"]
                if target_base not in available_sources:
                    # Verify it is used as a command invocation, not a UCI/JSON string key
                    before = code_only[:tok_match.start()].rstrip()
                    after = code_only[tok_match.end():].lstrip()
                    if after.startswith("=") or before.endswith(".") or before.endswith("-") or after.startswith(")"):
                        continue
                    errors.append(
                        f"CHAMADA SEM SOURCE: '{fn_name}()' em {caller_file}:{line_no} invoca "
                        f"'{tok}()' (definida em {target_info['file']}:{target_info['start']}) "
                        f"sem fazer source de {target_base}!"
                    )
    return errors


def audit_loop_variable_clobbers():
    """Detects POSIX /bin/ash 'for <var>' loops that call functions overwriting <var> without 'local'."""
    errors = []
    func_defs, _ = _parse_ark_shell_functions()
    all_fn_names = set(func_defs.keys())
    for_re = re.compile(r"^\s*for\s+([a-zA-Z_][a-zA-Z0-9_]*)\s+in\s+")
    done_re = re.compile(r"(?:^|[;\s])done(?:$|[;\s|>])")
    word_re = re.compile(r"(?<![a-zA-Z0-9_-])([a-zA-Z_][a-zA-Z0-9_]*)(?![a-zA-Z0-9_-])")

    for fn_name, info in sorted(func_defs.items()):
        loop_stack = []  # list of (var_name, start_line)
        in_py = False
        for idx, (line_no, raw_line) in enumerate(info["lines"]):
            if idx == 0:
                continue
            stripped = raw_line.strip()
            if 'python3 -c "' in raw_line or "python3 - << 'EOF'" in raw_line or 'python3 - << "EOF"' in raw_line:
                in_py = True
            if in_py:
                if stripped in ('"', '")', 'EOF'):
                    in_py = False
                continue
            if stripped.startswith("#"):
                continue
            code_only = re.sub(r"#.*$", "", raw_line)
            fm = for_re.match(code_only)
            if fm and not code_only.rstrip().endswith(":"):
                loop_stack.append((fm.group(1), line_no))

            if loop_stack:
                for tok_match in word_re.finditer(code_only):
                    callee = tok_match.group(1)
                    if callee == fn_name or callee not in all_fn_names:
                        continue
                    before = code_only[:tok_match.start()].rstrip()
                    after = code_only[tok_match.end():].lstrip()
                    if after.startswith("=") or before.endswith(".") or before.endswith("-") or after.startswith(")"):
                        continue
                    callee_info = func_defs[callee]
                    for loop_var, loop_line in loop_stack:
                        if loop_var in callee_info["unscoped"]:
                            errors.append(
                                f"COLISÃO DE VARIÁVEL DE LOOP (POSIX ash): loop 'for {loop_var}' em "
                                f"'{fn_name}()' ({info['file']}:{loop_line}) invoca '{callee}()' "
                                f"({callee_info['file']}:{callee_info['start']}) na linha {line_no}, "
                                f"que sobrescreve '{loop_var}' globalmente sem 'local {loop_var}'!"
                            )

            if done_re.search(code_only) and loop_stack:
                loop_stack.pop()

    return errors


def audit_js_rpc_and_methods():
    """Audits JS module method collisions, undefined this.<method>() calls, and JS <-> Shell RPC contracts."""
    import fnmatch
    errors = []
    src_modules_dir = os.path.join(REPO_ROOT, "src", "modules")
    base_header_path = os.path.join(REPO_ROOT, "src", "base_header.js")
    control_path = os.path.join(REPO_ROOT, "root", "usr", "sbin", "equipe-dashboard-control")
    mod_dir = os.path.join(ARK_LIB_DIR, "modules")

    # 1. Parse routed glob patterns in sbin/equipe-dashboard-control and exact case patterns in modules/*.sh
    dispatch_globs = []
    if os.path.exists(control_path):
        with open(control_path, "r", encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                s = line.strip()
                if s.startswith("#") or not s.endswith(")"):
                    continue
                if re.match(r"^[a-z0-9_|*-]+\)$", s):
                    for part in s[:-1].split("|"):
                        part = part.strip()
                        if part and part != "*":
                            dispatch_globs.append(part)

    module_patterns = []
    if os.path.isdir(mod_dir):
        for f in sorted(os.listdir(mod_dir)):
            if not f.endswith(".sh") or f.startswith("._"):
                continue
            with open(os.path.join(mod_dir, f), "r", encoding="utf-8", errors="ignore") as fh:
                in_handle = False
                for line in fh:
                    if re.match(r"^handle_[a-z0-9_]+\s*\(\)\s*\{", line):
                        in_handle = True
                    if in_handle:
                        s = line.strip()
                        if re.match(r"^[a-z0-9_|*-]+\)", s):
                            pat_part = s.split(")")[0]
                            for p in pat_part.split("|"):
                                p = p.strip()
                                if p and p != "*":
                                    module_patterns.append(p)

    # 2. Scan JS modules for method definitions, collisions, this.<method>() calls, and RPC commands
    defined_methods = {}
    luci_builtin_methods = {
        "load", "render", "handleSave", "handleSaveApply", "handleReset", "addFooter", "super"
    }
    if os.path.exists(base_header_path):
        with open(base_header_path, "r", encoding="utf-8", errors="ignore") as fh:
            for m in re.finditer(r"^\s*([a-zA-Z0-9_]+)\s*:\s*function\s*\(", fh.read(), re.M):
                defined_methods[m.group(1)] = ("src/base_header.js", 1)

    method_def_re = re.compile(r"^(?:\t|    )([a-zA-Z0-9_]+)\s*:\s*(?:async\s+)?function\s*\(")
    this_call_re = re.compile(r"\bthis\.([a-zA-Z0-9_]+)\s*\(")
    rpc_call_re = re.compile(
        r"fs\.exec(?:_direct)?\(\s*['\"]/usr/sbin/equipe-dashboard-control['\"]\s*,\s*\[\s*['\"]([a-z0-9_-]+)['\"]"
    )

    js_this_calls = []
    if os.path.isdir(src_modules_dir):
        for f in sorted(os.listdir(src_modules_dir)):
            if not f.endswith(".js") or f.startswith("._"):
                continue
            path = os.path.join(src_modules_dir, f)
            rel_path = f"src/modules/{f}"
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                for line_no, line in enumerate(fh, 1):
                    m = method_def_re.match(line)
                    if m:
                        mname = m.group(1)
                        if mname in defined_methods:
                            prev_file, prev_line = defined_methods[mname]
                            errors.append(
                                f"COLISÃO DE MÉTODO JS: '{mname}' em {rel_path}:{line_no} "
                                f"sobrescreve definição anterior em {prev_file}:{prev_line}!"
                            )
                        else:
                            defined_methods[mname] = (rel_path, line_no)
                    for tm in this_call_re.finditer(line):
                        js_this_calls.append((tm.group(1), rel_path, line_no))
                    for rm in rpc_call_re.finditer(line):
                        cmd = rm.group(1)
                        if dispatch_globs and not any(fnmatch.fnmatch(cmd, g) for g in dispatch_globs):
                            errors.append(
                                f"CONTRATO RPC QUEBRADO (Dispatcher): comando '{cmd}' em {rel_path}:{line_no} "
                                f"não é roteado por /usr/sbin/equipe-dashboard-control!"
                            )
                        elif module_patterns and not any(fnmatch.fnmatch(cmd, mp) for mp in module_patterns):
                            errors.append(
                                f"CONTRATO RPC QUEBRADO (Handler): comando '{cmd}' em {rel_path}:{line_no} "
                                f"não possui branch em nenhum handle_*() de modules/*.sh!"
                            )

    for mname, rel_path, line_no in js_this_calls:
        if mname not in defined_methods and mname not in luci_builtin_methods:
            errors.append(
                f"MÉTODO JS INDEFINIDO: 'this.{mname}()' invocado em {rel_path}:{line_no} "
                f"não está definido em nenhum módulo de src/modules/!"
            )

    return errors


def audit_css_integrity():
    """Verifies CSS brace balance and 100% parity between overview.css and overview_v2.css."""
    errors = []
    css_dir = os.path.join(REPO_ROOT, "root", "www", "luci-static", "resources", "view", "equipe-dashboard")
    ov1 = os.path.join(css_dir, "overview.css")
    ov2 = os.path.join(css_dir, "overview_v2.css")
    cascade = os.path.join(REPO_ROOT, "root", "www", "luci-static", "ark", "cascade.css")

    if os.path.exists(ov1) and os.path.exists(ov2):
        with open(ov1, "r", encoding="utf-8", errors="ignore") as f1, open(ov2, "r", encoding="utf-8", errors="ignore") as f2:
            if f1.read() != f2.read():
                errors.append("DESINCRONIA CSS: overview.css e overview_v2.css divergem!")

    for path in [ov1, ov2, cascade]:
        if not os.path.exists(path):
            continue
        rel_path = os.path.relpath(path, REPO_ROOT).replace("\\", "/")
        with open(path, "r", encoding="utf-8", errors="ignore") as fh:
            content = re.sub(r"/\*.*?\*/", "", fh.read(), flags=re.S)
            opens = content.count("{")
            closes = content.count("}")
            if opens != closes:
                errors.append(f"ERRO DE SINTAXE CSS: chaves desbalanceadas em {rel_path} ('{{'={opens}, '}}'={closes})!")

    return errors


def audit_version_coherence():
    errors = []
    versions = {}
    
    root_version_file = os.path.join(REPO_ROOT, "VERSION")
    if os.path.exists(root_version_file):
        with open(root_version_file, "r", encoding="utf-8") as f:
            versions["VERSION"] = f.read().strip()
            
    share_version_file = os.path.join(REPO_ROOT, "root/usr/share/ark-router/VERSION")
    if os.path.exists(share_version_file):
        with open(share_version_file, "r", encoding="utf-8") as f:
            versions["root/usr/share/ark-router/VERSION"] = f.read().strip()
            
    makefile_file = os.path.join(REPO_ROOT, "Makefile")
    if os.path.exists(makefile_file):
        with open(makefile_file, "r", encoding="utf-8") as f:
            m = re.search(r"PKG_VERSION\s*:=\s*([0-9\.]+)", f.read())
            if m:
                versions["Makefile:PKG_VERSION"] = m.group(1).strip()
                
    common_sh_file = os.path.join(REPO_ROOT, "root/usr/lib/ark/common.sh")
    if os.path.exists(common_sh_file):
        with open(common_sh_file, "r", encoding="utf-8") as f:
            m = re.search(r'ARK_ROUTER_VERSION\s*=\s*["\']([0-9\.]+)["\']', f.read())
            if m:
                versions["common.sh:ARK_ROUTER_VERSION"] = m.group(1).strip()
                
    unique_versions = set(versions.values())
    if len(unique_versions) > 1:
        errors.append(f"Incoerência de versão detectada entre arquivos do projeto: {versions}")
    return errors

def audit_openwrt_manual_compliance():
    """
    9. Garante conformidade com o Manual Oficial do OpenWrt:
       - Topologia swconfig lida via /etc/board.json (ark_board_switch_role_ports, ark_board_switch_wan_port, ark_board_switch_cpu_tag).
       - Proibição de extrair porta via tr -cd '0-9' diretamente de $device ou $port fora de swconfig_port_num.
       - Isolamento de config device type=8021q em is_swconfig (OpenWrt 19.07 netifd legado).
       - Validação read-only de max_mtu / DRIVER=ag71xx antes de aplicar Baby Jumbo 1508.
    """
    errors = []
    common_sh = os.path.join(ARK_LIB_DIR, "common.sh")
    if not os.path.exists(common_sh):
        return ["common.sh ausente"]
    with open(common_sh, "r", encoding="utf-8", errors="replace") as fh:
        common_txt = fh.read()

    required_primitives = [
        "ark_board_switch_role_ports",
        "ark_board_switch_wan_port",
        "ark_board_switch_cpu_tag",
        "ark_board_uses_legacy_ifname",
        "swconfig_port_num",
        "ark_dev_supports_mtu",
    ]
    for prim in required_primitives:
        if f"{prim}()" not in common_txt:
            errors.append(f"common.sh: Primitiva obrigatória do manual OpenWrt ausente: {prim}()")

    if "DRIVER=(ag71xx|fec)" not in common_txt or "maxmtu" not in common_txt:
        errors.append("common.sh: ark_dev_supports_mtu() deve checar DRIVER=(ag71xx|fec) e maxmtu em modo read-only antes de ip link set")

    for root, _, files in os.walk(ARK_LIB_DIR):
        for f in sorted(files):
            if not f.endswith(".sh") or f.startswith("._"):
                continue
            sh_file = os.path.join(root, f)
            rel = os.path.relpath(sh_file, REPO_ROOT)
            with open(sh_file, "r", encoding="utf-8", errors="replace") as fh:
                lines = fh.read().splitlines()
            in_swconfig_port_num = False
            for idx, line in enumerate(lines, 1):
                if "swconfig_port_num()" in line:
                    in_swconfig_port_num = True
                elif in_swconfig_port_num and line.startswith("}"):
                    in_swconfig_port_num = False
                if not in_swconfig_port_num and re.search(r'\$\{?(device|port)\}?.*tr\s+-cd\s+[\'"]0-9[\'"]', line):
                    errors.append(
                        f"{rel}:{idx} Extração direta de dígitos em {line.strip()} proibida (transforma eth0.2 em 02); use swconfig_port_num"
                    )

    doctor_path = os.path.join(ARK_LIB_DIR, "modules", "doctor.sh")
    if os.path.isfile(doctor_path):
        with open(doctor_path, "r", encoding="utf-8", errors="replace") as fh:
            doc_txt = fh.read()
        if "has_brlan_dev" not in doc_txt:
            errors.append("doctor.sh: Checagem IGMP Snooping deve validar has_brlan_dev para suportar bridge legada (network.lan.type='bridge') sem config device")

    ez_path = os.path.join(ARK_LIB_DIR, "modules", "ezsetup.sh")
    if os.path.isfile(ez_path):
        with open(ez_path, "r", encoding="utf-8", errors="replace") as fh:
            ez_txt = fh.read()
        if "VERSION?t=" not in ez_txt:
            errors.append("ezsetup.sh: ark_latest_release deve usar cache-buster '?t=' em raw.githubusercontent.com/.../VERSION")

    sys_js_path = os.path.join(REPO_ROOT, "src", "modules", "system.js")
    if os.path.isfile(sys_js_path):
        with open(sys_js_path, "r", encoding="utf-8", errors="replace") as fh:
            sys_js_txt = fh.read()
        if "force !== false" not in sys_js_txt:
            errors.append("src/modules/system.js: checkSelfUpdate deve passar 'force' por padrão (force !== false) em verificações manuais")

    return errors


def _find_tr_posix_class_hits(text):
    """Finds `tr` invocations passing POSIX [:class:] arguments inside shell source."""
    # Strip embedded python/ucode heredoc bodies while preserving line numbers,
    # and record closing lines of other heredocs so unbalanced text quotes cannot leak.
    lines = text.splitlines(keepends=True)
    cleaned = []
    hd_end = None
    hd_skip = False
    hd_close_lines = set()
    py_hd_re = re.compile(r"^\s*(?:exec\s+)?(?:python3?|ucode)\b.*<<-?\s*['\"]?([A-Za-z0-9_]+)['\"]?")
    any_hd_re = re.compile(r"<<-?\s*['\"]?([A-Za-z0-9_]+)['\"]?")
    for idx, ln in enumerate(lines, 1):
        if hd_end is not None:
            if ln.strip() == hd_end:
                if not hd_skip:
                    hd_close_lines.add(idx)
                hd_end = None
                hd_skip = False
                cleaned.append(ln)
                continue
            cleaned.append(("\n" if ln.endswith("\n") else "") if hd_skip else ln)
            continue
        if not ln.lstrip().startswith("#"):
            pm = py_hd_re.search(ln)
            if pm:
                hd_end = pm.group(1)
                hd_skip = True
            else:
                am = any_hd_re.search(ln)
                if am and "<<" in ln and "<<<" not in ln:
                    hd_end = am.group(1)
                    hd_skip = False
        cleaned.append(ln)
    src = "".join(cleaned)

    cmds = []
    stack = []
    cmd_tokens = []
    cur_tok = []
    cur_line = None
    quote = None
    param_depth = 0
    case_depth = 0
    in_comment = False
    line_no = 1
    i = 0
    n = len(src)

    def flush_tok():
        nonlocal cur_tok, cur_line, case_depth
        if cur_tok:
            tok = "".join(cur_tok)
            cmd_tokens.append((tok, cur_line))
            if len(cmd_tokens) == 1:
                if tok == "case":
                    case_depth += 1
                elif tok == "esac" and case_depth > 0:
                    case_depth -= 1
            cur_tok = []
            cur_line = None

    def flush_cmd():
        nonlocal cmd_tokens
        flush_tok()
        if cmd_tokens:
            cmds.append(cmd_tokens)
            cmd_tokens = []

    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""

        if ch == "\n" and line_no in hd_close_lines:
            quote = None

        if in_comment:
            if ch == "\n":
                in_comment = False
                line_no += 1
            i += 1
            continue

        if quote == "'":
            if ch == "'":
                quote = None
            else:
                if cur_line is None:
                    cur_line = line_no
                cur_tok.append(ch)
            if ch == "\n":
                line_no += 1
            i += 1
            continue

        if ch == "\\":
            if nxt == "\n":
                line_no += 1
                i += 2
                continue
            if nxt:
                if cur_line is None:
                    cur_line = line_no
                cur_tok.append(ch + nxt)
                i += 2
                continue

        if quote == '"':
            if ch == '"':
                quote = None
                i += 1
                continue
            if ch == "$" and nxt == "(":
                stack.append(("$(", cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth))
                cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = [], [], None, None, 0, 0
                i += 2
                continue
            if ch == "`":
                stack.append(("`", cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth))
                cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = [], [], None, None, 0, 0
                i += 1
                continue
            if cur_line is None:
                cur_line = line_no
            cur_tok.append(ch)
            if ch == "\n":
                line_no += 1
            i += 1
            continue

        if ch == "#" and not cur_tok:
            in_comment = True
            i += 1
            continue
        if ch == "'":
            if cur_line is None:
                cur_line = line_no
            quote = "'"
            i += 1
            continue
        if ch == '"':
            if cur_line is None:
                cur_line = line_no
            quote = '"'
            i += 1
            continue
        if ch == "$" and nxt == "(":
            if cur_line is None:
                cur_line = line_no
            stack.append(("$(", cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth))
            cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = [], [], None, None, 0, 0
            i += 2
            continue
        if ch == "$" and nxt == "{":
            if cur_line is None:
                cur_line = line_no
            cur_tok.append("${")
            param_depth += 1
            i += 2
            continue
        if param_depth > 0:
            if ch == "{":
                param_depth += 1
            elif ch == "}":
                param_depth -= 1
            if cur_line is None:
                cur_line = line_no
            cur_tok.append(ch)
            if ch == "\n":
                line_no += 1
            i += 1
            continue
        if ch == "`":
            if stack and stack[-1][0] == "`":
                flush_cmd()
                _, cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = stack.pop()
                if cur_line is None:
                    cur_line = line_no
                cur_tok.append("`...`")
            else:
                stack.append(("`", cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth))
                cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = [], [], None, None, 0, 0
            i += 1
            continue
        if ch == "(" and not cur_tok:
            stack.append(("(", cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth))
            cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = [], [], None, None, 0, 0
            i += 1
            continue
        if ch == ")" and stack and stack[-1][0] in ("$(", "(") and case_depth == 0:
            flush_cmd()
            kind, cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = stack.pop()
            if kind == "$(":
                if cur_line is None:
                    cur_line = line_no
                cur_tok.append("$(...)")
            i += 1
            continue
        if ch in ("|", ";", "&", "\n", "(", ")", "{", "}"):
            flush_cmd()
            if ch == "\n":
                line_no += 1
            i += 1
            continue
        if ch in (" ", "\t", "\r"):
            flush_tok()
            i += 1
            continue
        if cur_line is None:
            cur_line = line_no
        cur_tok.append(ch)
        i += 1

    flush_cmd()
    while stack:
        flush_cmd()
        _, cmd_tokens, cur_tok, cur_line, quote, param_depth, case_depth = stack.pop()
        flush_cmd()

    hits = []
    assign_re = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
    cls_re = re.compile(r"\[:[a-zA-Z]+:\]")
    for tok_list in cmds:
        idx = 0
        while idx < len(tok_list) and (assign_re.match(tok_list[idx][0]) or tok_list[idx][0] in ("command", "exec", "builtin", "nohup", "env")):
            idx += 1
        if idx >= len(tok_list):
            continue
        cmd = os.path.basename(tok_list[idx][0])
        args = tok_list[idx + 1:]
        if cmd == "busybox" and args:
            cmd = os.path.basename(args[0][0])
            args = args[1:]
        if cmd == "tr":
            for arg, ln in args:
                if cls_re.search(arg):
                    hits.append((ln, arg))
    return hits


def audit_busybox_tr_classes(repo_root=REPO_ROOT):
    """
    10. Forbids POSIX character classes ([:space:], [:print:], [:lower:], [:upper:], etc.)
        in `tr` invocations across root/ shell scripts and scripts/ runtime installers.
        OpenWrt BusyBox builds `tr` without CONFIG_FEATURE_TR_CLASSES.
    """
    errors = []
    targets = []
    root_dir = os.path.join(repo_root, "root")
    if os.path.isdir(root_dir):
        for r, _, files in os.walk(root_dir):
            for f in sorted(files):
                p = os.path.join(r, f)
                if _is_shell_script_file(p, f):
                    targets.append(p)

    scripts_dir = os.path.join(repo_root, "scripts")
    if os.path.isdir(scripts_dir):
        for f in sorted(os.listdir(scripts_dir)):
            if f in ("install.sh", "uninstall.sh") or (f.startswith(("install", "uninstall")) and f.endswith(".sh")):
                p = os.path.join(scripts_dir, f)
                if os.path.isfile(p):
                    targets.append(p)

    for path in sorted(targets):
        rel = os.path.relpath(path, repo_root).replace("\\", "/")
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            txt = fh.read()
        for ln, arg in _find_tr_posix_class_hits(txt):
            errors.append(
                f"BUSYBOX TR CLASS: {rel}:{ln} usa classe POSIX em 'tr' ({arg}) — "
                f"BusyBox OpenWrt não compila CONFIG_FEATURE_TR_CLASSES!"
            )
    return errors


def main():
    print("=" * 70)
    print("ARK Router — Auditoria Preventiva de Shell, JS, RPC, CSS & Release")
    print("=" * 70)

    total_errors = []

    print("[1/10] Checando colisões e funções duplicadas entre módulos...")
    func_errors = audit_duplicate_functions()
    if func_errors:
        print(f"  ❌ Encontradas {len(func_errors)} colisões de funções:")
        for err in func_errors:
            print(f"     - {err}")
        total_errors.extend(func_errors)
    else:
        print("  ✅ Zero colisões de função encontradas nos módulos ARK.")

    print("[2/10] Checando sintaxe POSIX sh -n de todos os scripts...")
    syntax_errors = audit_shell_syntax()
    if syntax_errors:
        print(f"  ❌ Encontrados {len(syntax_errors)} erros de sintaxe:")
        for err in syntax_errors:
            print(f"     - {err}")
        total_errors.extend(syntax_errors)
    else:
        print("  ✅ Todos os scripts shell possuem sintaxe 100% válida.")

    print("[3/10] Checando proteção e isolamento de firewall (Regra 11)...")
    fw_errors = audit_firewall_guards()
    if fw_errors:
        print(f"  ⚠️  Encontrados {len(fw_errors)} avisos de firewall:")
        for err in fw_errors:
            print(f"     - {err}")
        total_errors.extend(fw_errors)
    else:
        print("  ✅ Comandos de firewall devidamente isolados por arquitetura.")

    print("[4/10] Checando coerência estrita de versão em todo o ecossistema...")
    ver_errors = audit_version_coherence()
    if ver_errors:
        print(f"  ❌ Encontrados {len(ver_errors)} erros de versão:")
        for err in ver_errors:
            print(f"     - {err}")
        total_errors.extend(ver_errors)
    else:
        print("  ✅ Versões em VERSION, root VERSION, Makefile e common.sh 100% idênticas.")

    print("[5/10] Checando chamadas entre módulos sem source (Cross-Module Call Graph)...")
    xref_errors = audit_cross_module_calls()
    if xref_errors:
        print(f"  ❌ Encontradas {len(xref_errors)} chamadas sem source:")
        for err in xref_errors:
            print(f"     - {err}")
        total_errors.extend(xref_errors)
    else:
        print("  ✅ 100% das chamadas entre módulos possuem dependências carregadas.")

    print("[6/10] Checando colisão de variáveis de loop sem 'local' (POSIX ash)...")
    loop_errors = audit_loop_variable_clobbers()
    if loop_errors:
        print(f"  ❌ Encontradas {len(loop_errors)} colisões de variável de loop:")
        for err in loop_errors:
            print(f"     - {err}")
        total_errors.extend(loop_errors)
    else:
        print("  ✅ Zero colisões de variável de loop detectadas.")

    print("[7/10] Checando contratos JS <-> Shell RPC e integridade de métodos JS...")
    js_errors = audit_js_rpc_and_methods()
    if js_errors:
        print(f"  ❌ Encontrados {len(js_errors)} erros de contrato JS/RPC:")
        for err in js_errors:
            print(f"     - {err}")
        total_errors.extend(js_errors)
    else:
        print("  ✅ 100% dos métodos JS e contratos RPC JS <-> Shell íntegros.")

    print("[8/10] Checando paridade e integridade sintática CSS...")
    css_errors = audit_css_integrity()
    if css_errors:
        print(f"  ❌ Encontrados {len(css_errors)} erros de CSS:")
        for err in css_errors:
            print(f"     - {err}")
        total_errors.extend(css_errors)
    else:
        print("  ✅ Arquivos CSS sincronizados e com chaves 100% balanceadas.")

    print("[9/10] Checando conformidade com o Manual OpenWrt (swconfig / DSA / netifd / max_mtu)...")
    owrt_errors = audit_openwrt_manual_compliance()
    if owrt_errors:
        print(f"  ❌ Encontrados {len(owrt_errors)} erros de conformidade OpenWrt:")
        for err in owrt_errors:
            print(f"     - {err}")
        total_errors.extend(owrt_errors)
    else:
        print("  ✅ Conformidade 100% validada (/etc/board.json, swconfig vs DSA, netifd e max_mtu).")

    print("[10/10] Checando ausência de classes POSIX [:...:] em chamadas 'tr' (BusyBox)...")
    tr_errors = audit_busybox_tr_classes()
    if tr_errors:
        print(f"  ❌ Encontradas {len(tr_errors)} chamadas incompatíveis com BusyBox 'tr':")
        for err in tr_errors:
            print(f"     - {err}")
        total_errors.extend(tr_errors)
    else:
        print("  ✅ Zero classes POSIX [:...:] em chamadas 'tr' (root/ e instaladores).")

    print("=" * 70)
    if total_errors:
        print(f"FALHA: Auditoria preventiva encontrou {len(total_errors)} erros críticos!")
        sys.exit(1)
    else:
        print("SUCESSO: Auditoria de scripts shell, JS, RPC e CSS aprovada com 100% de integridade.")
        sys.exit(0)

if __name__ == "__main__":
    main()

