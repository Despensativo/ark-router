#!/usr/bin/env python3
"""
ARK UI v3 Turbo — Code-Splitting Production Builder & i18n Tree-Shaker.

Splits dashboard-v2.2.48-lab/src/ into:
  - <out>/overview.js                 (CORE_FILES + eager modules + lazy stubs, minified)
  - <out>/chunks/chunk-system.js      (system.js, kernel_ota.js, doctor_perf.js)
  - <out>/chunks/chunk-wan-adv.js     (network_modals.js, netwatch.js, starlink.js, speedtest.js, ezsetup.js)
  - <out>/chunks/chunk-wifi-adv.js    (rrm.js, rrm_adv.js)
  - <out>/chunks/chunk-extras.js      (adblock.js, vpn.js, storage_wol.js, speedify.js)
  - <out>/i18n.en.js                  (tree-shaken, minified)
  - <out>/i18n.es.js                  (tree-shaken, minified)

100% LuCI AMD-compatible, zero npm runtime dependencies.
"""

from __future__ import annotations

import argparse
import ast
import gzip
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
REPO_DIR = SCRIPT_DIR.parent
SRC_DIR = REPO_DIR / "src"
ARK_SHAPER_ROOT = REPO_DIR / "root"
ARK_LAB_ROOT = REPO_DIR
WORKSPACE_ROOT = REPO_DIR.parent.parent

DEFAULT_OUT_DIR = REPO_DIR / "dist" / "minified" / "www" / "luci-static" / "resources" / "view" / "equipe-dashboard"
DEFAULT_I18N_SRC_DIR = REPO_DIR / "root" / "www" / "luci-static" / "resources" / "view" / "equipe-dashboard"

ESBUILD_CANDIDATES = [
    pathlib.Path("/home/user/.local/bin/esbuild"),
    pathlib.Path("/Users/user/Desktop/FEITOS COM IA/Repertorio/node_modules/.bin/esbuild"),
    pathlib.Path("/Users/user/.npm/_npx/beb367dfa21eb3f5/node_modules/.bin/esbuild"),
]

CORE_FILES = [
    "header.js",
    "rpc.js",
    "i18n/loader.js",
    "constants.js",
    "notifications.js",
    "formatters.js",
    "helpers.js",
    "lazy_loader.js",
]

EAGER_MODULES = [
    ("lifecycle.js", "lifecycleMethods"),
    ("render.js", "renderMethods"),
    ("render_tabs.js", "renderTabsMethods"),
    ("network.js", "networkMethods"),
    ("wifi.js", "wifiMethods"),
    ("devices.js", "devicesMethods"),
]

LAZY_CHUNKS: dict[str, list[tuple[str, str]]] = {
    "chunk-system": [
        ("system.js", "systemMethods"),
        ("kernel_ota.js", "kernelOtaMethods"),
        ("doctor_perf.js", "doctorPerfMethods"),
    ],
    "chunk-wan-adv": [
        ("network_modals.js", "networkModalsMethods"),
        ("netwatch.js", "netwatchMethods"),
        ("starlink.js", "starlinkMethods"),
        ("speedtest.js", "speedtestMethods"),
        ("ezsetup.js", "ezsetupMethods"),
    ],
    "chunk-wifi-adv": [
        ("rrm.js", "rrmMethods"),
        ("rrm_adv.js", "rrmAdvMethods"),
    ],
    "chunk-extras": [
        ("adblock.js", "adblockMethods"),
        ("vpn.js", "vpnMethods"),
        ("storage_wol.js", "storageWolMethods"),
        ("speedify.js", "speedifyMethods"),
    ],
}

LUCI_AMD_DIRECTIVES = [
    "'use strict';",
    "'require view';",
    "'require dom';",
    "'require rpc';",
    "'require poll';",
    "'require fs';",
    "'require ui';",
]

LUCI_SHARED_NAMES = ["view", "dom", "rpc", "poll", "fs", "ui", "E", "L"]

_STR_LIT_RE = re.compile(
    r"'((?:\\.|[^'\\\n])*)'|\"((?:\\.|[^\"\\\n])*)\"|`((?:\\.|[^`\\])*)`"
)


def find_esbuild() -> str:
    for cand in ESBUILD_CANDIDATES:
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    found = shutil.which("esbuild")
    if found:
        return found
    raise RuntimeError("esbuild binary not found in known locations or PATH")


def read_canonical_version() -> str:
    for cand in (
        REPO_DIR / "VERSION",
        ARK_SHAPER_ROOT / "usr" / "share" / "ark-router" / "VERSION",
    ):
        if cand.is_file():
            val = cand.read_text(encoding="utf-8").strip()
            if val:
                return val
    return "3.0.0"


def strip_leading_luci_directives(code: str) -> str:
    lines = code.splitlines()
    out = []
    skipping = True
    for ln in lines:
        s = ln.strip()
        if skipping and (
            not s
            or s == "'use strict';"
            or re.match(r"^'require\s+[^']+';$", s)
        ):
            continue
        skipping = False
        out.append(ln)
    return "\n".join(out)


_REGEX_PREV_KEYWORDS = {
    "return", "case", "throw", "typeof", "void", "delete",
    "in", "instanceof", "of", "new", "else", "do", "yield", "await",
}


def _is_regex_start(src: str, slash_idx: int) -> bool:
    """Heuristic (accurate for ES2018+) to detect regex literal vs division '/'."""
    j = slash_idx - 1
    while j >= 0 and src[j] in " \t\r\n":
        j -= 1
    if j < 0:
        return True
    ch = src[j]
    if ch in "=(,:;[{!?&|~^+-*%<>":
        return True
    if ch.isalpha() or ch in ("_", "$"):
        k = j
        while k >= 0 and (src[k].isalnum() or src[k] in ("_", "$")):
            k -= 1
        word = src[k + 1 : j + 1]
        if word in _REGEX_PREV_KEYWORDS:
            return True
    return False


def _skip_js_regex(src: str, i: int) -> int:
    i += 1  # skip opening '/'
    n = len(src)
    in_class = False
    while i < n:
        ch = src[i]
        if ch == "\\":
            i += 2
            continue
        if ch == "\n":
            return i  # unterminated
        if ch == "[":
            in_class = True
        elif ch == "]":
            in_class = False
        elif ch == "/" and not in_class:
            i += 1
            while i < n and src[i].isalpha():
                i += 1
            return i
        i += 1
    return n


def _skip_js_string(src: str, i: int) -> int:
    q = src[i]
    i += 1
    n = len(src)
    while i < n:
        ch = src[i]
        if ch == "\\":
            i += 2
            continue
        if q == "`" and ch == "$" and i + 1 < n and src[i + 1] == "{":
            i += 2
            depth = 1
            while i < n and depth > 0:
                c = src[i]
                if c in ("'", '"', "`"):
                    i = _skip_js_string(src, i)
                    continue
                if c == "/" and i + 1 < n and src[i + 1] == "/":
                    nl = src.find("\n", i + 2)
                    i = n if nl == -1 else nl + 1
                    continue
                if c == "/" and i + 1 < n and src[i + 1] == "*":
                    end = src.find("*/", i + 2)
                    i = n if end == -1 else end + 2
                    continue
                if c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                i += 1
            continue
        if ch == q:
            return i + 1
        i += 1
    return n


def parse_top_level_core_symbols(core_sources: list[tuple[str, str]]) -> tuple[list[str], set[str]]:
    """
    Scan CORE_FILES at brace depth 0 to enumerate all top-level declared symbols.
    Returns (ordered_symbols, mutable_let_symbols).
    """
    ordered: list[str] = []
    seen: set[str] = set()
    mutable_lets: set[str] = set()

    def add(name: str, is_let: bool = False) -> None:
        if not name or not re.match(r"^[A-Za-z_$][A-Za-z0-9_$]*$", name):
            return
        if is_let:
            mutable_lets.add(name)
        if name not in seen:
            seen.add(name)
            ordered.append(name)

    def parse_decl_list(decl_text: str, is_let: bool) -> None:
        # Split by commas at paren/brace/bracket depth 0
        depth = 0
        i = 0
        start = 0
        n = len(decl_text)
        parts = []
        while i < n:
            ch = decl_text[i]
            if ch in ("'", '"', "`"):
                i = _skip_js_string(decl_text, i)
                continue
            if ch in "([{":
                depth += 1
            elif ch in ")]}":
                depth = max(0, depth - 1)
            elif ch == "," and depth == 0:
                parts.append(decl_text[start:i])
                start = i + 1
            i += 1
        parts.append(decl_text[start:])
        for p in parts:
            m = re.match(r"\s*([A-Za-z_$][A-Za-z0-9_$]*)", p)
            if m:
                add(m.group(1), is_let=is_let)

    for _fname, raw in core_sources:
        code = raw
        n = len(code)
        i = 0
        depth = 0
        paren_depth = 0
        bracket_depth = 0
        line_start = True

        while i < n:
            ch = code[i]
            nxt = code[i + 1] if i + 1 < n else ""
            if ch == "/" and nxt == "/":
                nl = code.find("\n", i + 2)
                i = n if nl == -1 else nl + 1
                line_start = True
                continue
            if ch == "/" and nxt == "*":
                end = code.find("*/", i + 2)
                i = n if end == -1 else end + 2
                continue
            if ch == "/" and _is_regex_start(code, i):
                i = _skip_js_regex(code, i)
                line_start = False
                continue
            if ch in ("'", '"', "`"):
                i = _skip_js_string(code, i)
                line_start = False
                continue

            if depth == 0 and paren_depth == 0 and bracket_depth == 0 and line_start:
                rest = code[i:]
                m_fn = re.match(r"^(?:async\s+)?function\s*\*?\s*([A-Za-z_$][A-Za-z0-9_$]*)\s*\(", rest)
                if m_fn:
                    add(m_fn.group(1))
                    i += m_fn.end() - 1
                    line_start = False
                    continue
                m_cls = re.match(r"^class\s+([A-Za-z_$][A-Za-z0-9_$]*)\b", rest)
                if m_cls:
                    add(m_cls.group(1))
                    i += m_cls.end()
                    line_start = False
                    continue
                m_var = re.match(r"^(const|let|var)\s+", rest)
                if m_var:
                    kw = m_var.group(1)
                    # Collect until top-level semicolon or newline ending statement
                    j = i + m_var.end()
                    d_br = d_pa = d_bk = 0
                    while j < n:
                        c = code[j]
                        nx = code[j + 1] if j + 1 < n else ""
                        if c == "/" and nx == "/":
                            nl = code.find("\n", j + 2)
                            j = n if nl == -1 else nl + 1
                            continue
                        if c == "/" and nx == "*":
                            end = code.find("*/", j + 2)
                            j = n if end == -1 else end + 2
                            continue
                        if c == "/" and _is_regex_start(code, j):
                            j = _skip_js_regex(code, j)
                            continue
                        if c in ("'", '"', "`"):
                            j = _skip_js_string(code, j)
                            continue
                        if c == "{":
                            d_br += 1
                        elif c == "}":
                            d_br -= 1
                        elif c == "(":
                            d_pa += 1
                        elif c == ")":
                            d_pa -= 1
                        elif c == "[":
                            d_bk += 1
                        elif c == "]":
                            d_bk -= 1
                        elif c == ";" and d_br == 0 and d_pa == 0 and d_bk == 0:
                            break
                        j += 1
                    parse_decl_list(code[i + m_var.end() : j], is_let=(kw == "let"))
                    i = j + 1
                    line_start = True
                    continue

            if ch == "{":
                depth += 1
                line_start = False
            elif ch == "}":
                depth = max(0, depth - 1)
                line_start = False
            elif ch == "(":
                paren_depth += 1
                line_start = False
            elif ch == ")":
                paren_depth = max(0, paren_depth - 1)
                line_start = False
            elif ch == "[":
                bracket_depth += 1
                line_start = False
            elif ch == "]":
                bracket_depth = max(0, bracket_depth - 1)
                line_start = False
            elif ch == "\n":
                line_start = True
            elif ch not in " \t\r":
                line_start = False
            i += 1

    # Cross-check against column-0 declarations so regex/string quirks can never silently drop a core symbol
    for _fname, raw in core_sources:
        for m in re.finditer(r"^(?:const|let|var|async\s+function|function|class)\s+([A-Za-z_$][A-Za-z0-9_$]*)", raw, re.M):
            sym = m.group(1)
            if sym not in seen:
                raise RuntimeError(f"Core symbol '{sym}' in {_fname} was missed by parser!")
    return ordered, mutable_lets


def rewrite_mutable_core_refs(code: str, mutable_names: set[str]) -> str:
    """
    Safely rewrite bare identifier references to mutable core `let` bindings
    (e.g., dashboardLanguage) to `__ARK_CORE__.<name>` inside chunks,
    skipping strings, comments, regex-safe property accesses, and object keys.
    """
    if not mutable_names:
        return code
    pat = re.compile(r"\b(" + "|".join(sorted(re.escape(n) for n in mutable_names)) + r")\b")
    if not pat.search(code):
        return code

    out: list[str] = []
    n = len(code)
    i = 0
    while i < n:
        ch = code[i]
        nxt = code[i + 1] if i + 1 < n else ""
        if ch == "/" and nxt == "/":
            nl = code.find("\n", i + 2)
            end = n if nl == -1 else nl + 1
            out.append(code[i:end])
            i = end
            continue
        if ch == "/" and nxt == "*":
            end = code.find("*/", i + 2)
            end = n if end == -1 else end + 2
            out.append(code[i:end])
            i = end
            continue
        if ch == "/" and _is_regex_start(code, i):
            end = _skip_js_regex(code, i)
            out.append(code[i:end])
            i = end
            continue
        if ch in ("'", '"', "`"):
            end = _skip_js_string(code, i)
            out.append(code[i:end])
            i = end
            continue
        if ch.isalpha() or ch in ("_", "$"):
            j = i + 1
            while j < n and (code[j].isalnum() or code[j] in ("_", "$")):
                j += 1
            ident = code[i:j]
            if ident in mutable_names:
                # Look back ignoring whitespace for '.' (member access)
                b = i - 1
                while b >= 0 and code[b] in " \t":
                    b -= 1
                prev_ch = code[b] if b >= 0 else ""
                # Look ahead ignoring whitespace for ':' (object property key)
                f = j
                while f < n and code[f] in " \t":
                    f += 1
                next_ch = code[f] if f < n else ""
                if prev_ch != "." and not (next_ch == ":" and prev_ch in ("{", ",")):
                    out.append(f"__ARK_CORE__.{ident}")
                    i = j
                    continue
            out.append(ident)
            i = j
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def extract_chunk_method_names(chunk_files: list[tuple[str, str]]) -> list[str]:
    """Use Node VM with a Proxy sandbox to extract exact Object.keys(*Methods)."""
    script_parts = [
        "const fs = require('fs');",
        "const vm = require('vm');",
        "const dummy = new Proxy(function(){ return dummy; }, { get: () => dummy, apply: () => dummy });",
        "const makeCtx = () => vm.createContext(new Proxy({ Object, Array, String, Number, Boolean, RegExp, Math, Date, JSON, Promise, Map, Set, console, window: {}, document: {}, navigator: {}, _t: x => x, E: dummy, L: dummy, ui: dummy, fs: dummy, rpc: dummy, poll: dummy, dom: dummy, view: dummy }, { has: () => true, get: (t, p) => p in t ? t[p] : dummy }));",
        "const out = [];",
    ]
    for fn, varname in chunk_files:
        fpath = str((SRC_DIR / "modules" / fn).resolve())
        script_parts.append(
            f"{{ const code = fs.readFileSync({json.dumps(fpath)}, 'utf8'); "
            f"const keys = vm.runInContext(code + '\\n;typeof {varname} !== \"undefined\" ? Object.keys({varname}) : [];', makeCtx()); "
            f"out.push(...keys); }}"
        )
    script_parts.append("console.log(JSON.stringify(out));")
    res = subprocess.run(
        ["node", "-e", "\n".join(script_parts)],
        capture_output=True,
        text=True,
        check=True,
    )
    keys = json.loads(res.stdout.strip())
    # Deduplicate preserving order
    seen: set[str] = set()
    uniq: list[str] = []
    for k in keys:
        if k not in seen:
            seen.add(k)
            uniq.append(k)
    return uniq


def minify_with_esbuild(esbuild_bin: str, js_code: str, label: str) -> str:
    with tempfile.NamedTemporaryFile(mode="w", suffix=".js", encoding="utf-8", delete=False) as tf:
        tf.write(js_code)
        tmp_path = tf.name
    try:
        res = subprocess.run(
            [
                esbuild_bin,
                tmp_path,
                "--minify",
                "--target=es2018",
                "--charset=utf8",
                "--legal-comments=none",
            ],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            raise RuntimeError(f"esbuild failed on {label}:\n{res.stderr}")
        return res.stdout
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass


def validate_js_syntax(path: pathlib.Path) -> None:
    res = subprocess.run(["node", "--check", str(path)], capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"node --check failed on {path}:\n{res.stderr}")


def load_i18n_preserve_rules() -> tuple[re.Pattern[str], set[str]]:
    # Import _FALLBACK_I18N_RE from build_frontend_bundle.py
    sys.path.insert(0, str(SCRIPT_DIR))
    import build_frontend_bundle as bfb  # type: ignore

    fallback_re = bfb._FALLBACK_I18N_RE

    req_keys: set[str] = {
        "ARK Shaper v2",
        "ARK Shaper v2 (Ativo)",
        "ARK Shaper v2 nao instalado neste roteador",
        "ATIVO • ARK Shaper v2",
        "SQM / QoS (ARK Shaper v2 eBPF)",
        "⚙️ Escolha o Motor de QoS (3 Opções Inteligentes):",
        "⚙️ Motor de QoS (Escolha entre as 3 Opções):",
        "⚡ Fibra Gigabit+ / PPPoE Multi-Core: Use ARK Shaper v2",
        "⚡ Motor ARK Shaper v2 (eBPF + Multi-Core) ativado! Pacing EDT em microssegundos, VIP Full-MTU, Escudo Anti-Torrent e cake_mq 4 filas em operação.",
        "⚡ Opção 3: ARK Shaper v2 (eBPF + Multi-Core)",
        "✅ MODELO ATIVO: ARK Shaper v2 (eBPF + Multi-Core)",
        "✅ SELECIONADO: ARK Shaper v2 (eBPF + Multi-Core)",
        "🎛️ Painel Avançado ARK Shaper (ms & Autorate)",
        "🛡️ Anti-Torrent Swarm",
        "🧠 EDT + VIP Full-MTU",
        "ARK Cone v1 eBPF (NAT1 Blindado)",
        "1:1 jogos/Discord + Escudo Anti-Scan + BTF=n",
        "ARK Cone v1.0 eBPF (NAT1 + Escudo Anti-Scan)",
        "ARK Cone UDP Blindado (Recomendado)",
        "Motor próprio ultra-leve em Rust + eBPF (BTF=n, compatível até com roteadores 16 MB). Preserva portas 1:1 para consoles, WhatsApp e Discord (1024–65535), sincroniza UPnP/NAT-PMP em tempo real, protege câmeras/portas sensíveis e bloqueia varredura reversa (Anti-Port-Sweep).",
    }
    return fallback_re, req_keys


def _unescape_js_literal(s: str) -> str:
    return re.sub(
        r"\\(.)",
        lambda m: {
            "n": "\n",
            "r": "\r",
            "t": "\t",
            "\\": "\\",
            "'": "'",
            '"': '"',
            "`": "`",
            "0": "\0",
        }.get(m.group(1), m.group(1)),
        s,
    )


def collect_i18n_literals() -> tuple[set[str], list[str]]:
    scan_dirs = [
        SRC_DIR,
        ARK_SHAPER_ROOT / "usr" / "lib" / "ark",
        REPO_DIR / "root" / "usr" / "sbin",
    ]
    literals: set[str] = set()
    tmpl_literals: list[str] = []
    for d in scan_dirs:
        if not d.is_dir():
            continue
        for fp in d.rglob("*"):
            if not fp.is_file() or fp.suffix not in (".js", ".sh", ".uc"):
                continue
            txt = fp.read_text(encoding="utf-8", errors="ignore")
            for m in _STR_LIT_RE.finditer(txt):
                raw = (
                    m.group(1)
                    if m.group(1) is not None
                    else (m.group(2) if m.group(2) is not None else m.group(3))
                )
                if not raw:
                    continue
                literals.add(raw)
                u = _unescape_js_literal(raw)
                literals.add(u)
                literals.add(u.strip())
                if "%s" in u:
                    tmpl_literals.append(u)
    return literals, tmpl_literals


def build_tree_shaken_i18n(
    i18n_src_dir: pathlib.Path,
    out_dir: pathlib.Path,
    version_val: str,
) -> dict[str, dict[str, int]]:
    fallback_re, req_keys = load_i18n_preserve_rules()
    literals, tmpl_literals = collect_i18n_literals()
    stats: dict[str, dict[str, int]] = {}
    safe_ver = json.dumps(version_val)

    for lang in ("en", "es"):
        src_p = i18n_src_dir / f"i18n.{lang}.js"
        if not src_p.is_file():
            raise FileNotFoundError(f"Missing source dictionary: {src_p}")
        global_var = f"ARK_I18N_{lang.upper()}"
        probe = (
            f"global.window={{}}; require({json.dumps(str(src_p.resolve()))}); "
            f"console.log(JSON.stringify(window.{global_var}||{{}}));"
        )
        raw_json = subprocess.check_output(["node", "-e", probe], text=True)
        orig_dict: dict[str, str] = json.loads(raw_json)

        kept: dict[str, str] = {}
        for k, v in orig_dict.items():
            ks = k.strip()
            if (
                k in literals
                or ks in literals
                or k in req_keys
                or fallback_re.search(k)
                or (len(ks) >= 3 and any(ks in t for t in tmpl_literals))
            ):
                kept[k] = v

        # Double-check all REQUIRED_3ENGINE_PTBR_KEYS present if in original dict
        missing_req = [rk for rk in req_keys if rk in orig_dict and rk not in kept]
        if missing_req:
            raise RuntimeError(f"Tree-shaker dropped required {lang} keys: {missing_req}")

        compact_json = json.dumps(kept, ensure_ascii=False, separators=(",", ":"))
        out_js = (
            f"(function(){{const e={safe_ver};"
            f'typeof window.ARK_BUILD_VERSION<"u"&&window.ARK_BUILD_VERSION!==e&&'
            f'console.warn("[ARK Router] i18n.{lang}.js version mismatch ("+e+" vs "+window.ARK_BUILD_VERSION+")"),'
            f"window.{global_var}={compact_json}}})();\n"
        )
        for stale in ("2.2.48", "2.2.49"):
            if stale in out_js:
                raise RuntimeError(f"Stale '{stale}' detected in generated i18n.{lang}.js")

        dst_p = out_dir / f"i18n.{lang}.js"
        dst_p.write_text(out_js, encoding="utf-8")
        validate_js_syntax(dst_p)
        raw_bytes = dst_p.read_bytes()
        gz_bytes = len(gzip.compress(raw_bytes, 6))
        stats[f"i18n.{lang}.js"] = {
            "orig_keys": len(orig_dict),
            "kept_keys": len(kept),
            "pruned_keys": len(orig_dict) - len(kept),
            "raw": len(raw_bytes),
            "gz": gz_bytes,
        }
    return stats


def build_split_bundle(
    out_dir: pathlib.Path,
    i18n_src_dir: pathlib.Path,
    version_val: str,
    skip_i18n: bool = False,
) -> dict[str, Any]:
    esbuild_bin = find_esbuild()
    chunks_dir = out_dir / "chunks"
    out_dir.mkdir(parents=True, exist_ok=True)
    chunks_dir.mkdir(parents=True, exist_ok=True)

    # 1. Extract exact chunk manifests using Node VM
    manifest: dict[str, list[str]] = {}
    all_chunk_methods_seen: dict[str, str] = {}
    for chunk_name, files in LAZY_CHUNKS.items():
        methods = extract_chunk_method_names(files)
        for m in methods:
            if m in all_chunk_methods_seen:
                raise RuntimeError(
                    f"Duplicate lazy method '{m}' in {chunk_name} and {all_chunk_methods_seen[m]}"
                )
            all_chunk_methods_seen[m] = chunk_name
        manifest[chunk_name] = methods

    # 2. Load CORE_FILES & strip LuCI AMD directives from header.js (re-prepended verbatim)
    core_sources: list[tuple[str, str]] = []
    for f_name in CORE_FILES:
        p = SRC_DIR / "core" / f_name
        if not p.is_file():
            raise FileNotFoundError(f"Missing core file: {p}")
        content = p.read_text(encoding="utf-8")
        if f_name == "header.js":
            content = re.sub(
                r"const ARK_BUILD_VERSION = '[^']+';",
                f"const ARK_BUILD_VERSION = '{version_val}';",
                content,
            )
            content = strip_leading_luci_directives(content)
        elif f_name == "lazy_loader.js":
            content = content.replace(
                "/*__ARK_CHUNK_MANIFEST__*/{}",
                json.dumps(manifest, separators=(",", ":")),
            )
            content = content.replace(
                "/*__ARK_CHUNK_VER__*/(typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : (typeof window !== 'undefined' && window.ARK_BUILD_VERSION ? window.ARK_BUILD_VERSION : '3.0.0'))",
                json.dumps(version_val),
            )
        core_sources.append((f_name, content.strip()))

    # 3. Dynamically enumerate all top-level core symbols for window.__ARK_CORE__
    core_symbols, mutable_lets = parse_top_level_core_symbols(core_sources)
    shared_export_entries: list[str] = []
    shared_export_seen: set[str] = set()

    for sym in LUCI_SHARED_NAMES:
        shared_export_seen.add(sym)
        if sym in ("E", "L"):
            shared_export_entries.append(
                f"{sym}: typeof {sym} !== 'undefined' ? {sym} : (typeof window !== 'undefined' ? window.{sym} : undefined)"
            )
        else:
            shared_export_entries.append(
                f"{sym}: typeof {sym} !== 'undefined' ? {sym} : undefined"
            )

    mutable_descriptors: list[str] = []
    for sym in core_symbols:
        if sym in shared_export_seen:
            continue
        shared_export_seen.add(sym)
        if sym in mutable_lets:
            mutable_descriptors.append(
                f"Object.defineProperty(_arkCoreObj, {json.dumps(sym)}, {{"
                f"enumerable: true, configurable: true, "
                f"get: function() {{ return {sym}; }}, "
                f"set: function(v) {{ {sym} = v; if ({json.dumps(sym)} === 'dashboardLanguage' && typeof window !== 'undefined') window.dashboardLanguage = v; }}"
                f"}});"
            )
        else:
            shared_export_entries.append(f"{sym}: {sym}")

    # Destructure list for chunks (exclude mutable let bindings, rewritten to __ARK_CORE__.<name>)
    chunk_destruct_names = [
        sym for sym in (LUCI_SHARED_NAMES + core_symbols) if sym not in mutable_lets
    ]
    # Deduplicate preserving order
    _cd_seen: set[str] = set()
    chunk_destruct_uniq: list[str] = []
    for sym in chunk_destruct_names:
        if sym not in _cd_seen:
            _cd_seen.add(sym)
            chunk_destruct_uniq.append(sym)

    ark_core_export_js = (
        "const _arkCoreObj = {\n\t"
        + ",\n\t".join(shared_export_entries)
        + "\n};\n"
        + "\n".join(mutable_descriptors)
        + "\nif (typeof window !== 'undefined') { window.__ARK_CORE__ = _arkCoreObj; }"
    )

    # 4. Assemble eager core overview.js
    eager_parts = [content for _, content in core_sources]
    eager_parts.append(ark_core_export_js)

    for f_name, _varname in EAGER_MODULES:
        p = SRC_DIR / "modules" / f_name
        if not p.is_file():
            raise FileNotFoundError(f"Missing eager module: {p}")
        eager_parts.append(p.read_text(encoding="utf-8").strip())

    eager_vars = [v for _, v in EAGER_MODULES]
    extend_block = (
        "const _arkLazyStubs = (typeof window !== 'undefined' && typeof window.createArkLazyStubMethods === 'function') "
        "? window.createArkLazyStubMethods() : {};\n"
        "const _arkViewClass = view.extend(Object.assign(\n"
        "\t{},\n"
        "\t_arkLazyStubs,\n"
        + ",\n".join(f"\t{v}" for v in eager_vars)
        + "\n));\n"
        "if (typeof window !== 'undefined' && typeof window.installArkLazyViewHooks === 'function') {\n"
        "\twindow.installArkLazyViewHooks(_arkViewClass);\n"
        "}\n"
        "return _arkViewClass;"
    )
    eager_parts.append(extend_block)

    # Wrap in a function solely for esbuild parsing of top-level `return`?
    # Note: LuCI executes view files inside a function wrapper, so bare `return _arkViewClass;`
    # is rejected by esbuild as a script unless we use a tiny marker or strip wrapper.
    marker_ret = "__ARK_RETURN_SENTINEL__("
    raw_core_body = "\n\n".join(eager_parts)
    raw_core_body = re.sub(
        r"return\s+_arkViewClass;\s*$",
        f"{marker_ret}_arkViewClass);",
        raw_core_body,
    )
    min_core_body = minify_with_esbuild(esbuild_bin, raw_core_body, "overview.js")
    # Convert sentinel back to `return _arkViewClass;`
    if "__ARK_RETURN_SENTINEL__(" not in min_core_body:
        raise RuntimeError("esbuild dropped __ARK_RETURN_SENTINEL__ in overview.js")
    # Handle minified form `__ARK_RETURN_SENTINEL__(X);` or `,__ARK_RETURN_SENTINEL__(X)`
    min_core_body = min_core_body.replace("__ARK_RETURN_SENTINEL__(", "return(")

    # Safety check: esbuild must never leave bare `return(` inside a comma expression.
    # Let's wrap cleanly with `return (() => { ... })()` or replace carefully!
    # Actually, let's verify with node --check inside a function wrapper AND test directly.
    overview_final = "\n".join(LUCI_AMD_DIRECTIVES) + "\n" + min_core_body
    # Clean any stale 2.2.48 occurrences if somehow present
    for stale in ("2.2.48", "2.2.49"):
        if stale in overview_final:
            raise RuntimeError(f"Stale '{stale}' detected in generated overview.js")

    overview_path = out_dir / "overview.js"
    # Test valid JS inside LuCI AMD function wrapper (since `return` at top-level is LuCI AMD convention)
    # Wait: `node --check` rejects top-level `return`? Let's check how LuCI views are checked in audit_ark_lab.py!
    # audit_ark_lab.py runs `node --check` directly on overview.js, which means Node's CommonJS wrapper allows top-level `return`!
    # Even better: verify `return(` is NOT preceded by `,`!
    overview_path.write_text(overview_final, encoding="utf-8")
    try:
        validate_js_syntax(overview_path)
    except RuntimeError:
        # Fallback: replace sentinel using exact AST-safe wrapper (no comma-return bug)
        raw_core_wrapped = "\n\n".join(eager_parts)
        raw_core_wrapped = "(function(){" + raw_core_wrapped + "})();"
        min_wrapped = minify_with_esbuild(esbuild_bin, raw_core_wrapped, "overview.js(wrapped)")
        overview_final = (
            "\n".join(LUCI_AMD_DIRECTIVES)
            + "\nreturn "
            + min_wrapped.strip()
            + "\n"
        )
        overview_path.write_text(overview_final, encoding="utf-8")
        validate_js_syntax(overview_path)

    file_stats: dict[str, dict[str, Any]] = {}
    ov_bytes = overview_path.read_bytes()
    file_stats["overview.js"] = {
        "raw": len(ov_bytes),
        "gz": len(gzip.compress(ov_bytes, 6)),
        "core_symbols": len(core_symbols),
        "mutable_lets": sorted(mutable_lets),
    }

    # 5. Build each lazy chunk
    for chunk_name, files in LAZY_CHUNKS.items():
        chunk_body_parts: list[str] = []
        assign_vars: list[str] = []
        for f_name, varname in files:
            p = SRC_DIR / "modules" / f_name
            if not p.is_file():
                raise FileNotFoundError(f"Missing chunk module: {p}")
            mod_code = p.read_text(encoding="utf-8").strip()
            mod_code = rewrite_mutable_core_refs(mod_code, mutable_lets)
            chunk_body_parts.append(mod_code)
            assign_vars.append(varname)

        destruct_line = "const {" + ", ".join(chunk_destruct_uniq) + "} = __ARK_CORE__;"
        register_line = (
            f"if (typeof window !== 'undefined' && typeof window.__ARK_REGISTER_CHUNK__ === 'function') {{\n"
            f"\twindow.__ARK_REGISTER_CHUNK__({json.dumps(chunk_name)}, Object.assign({{}}, {', '.join(assign_vars)}));\n"
            f"}}"
        )
        raw_chunk = (
            "(function(__ARK_CORE__){\n"
            "'use strict';\n"
            + destruct_line
            + "\n\n"
            + "\n\n".join(chunk_body_parts)
            + "\n\n"
            + register_line
            + "\n})(typeof window !== 'undefined' ? window.__ARK_CORE__ : {});\n"
        )
        min_chunk = minify_with_esbuild(esbuild_bin, raw_chunk, f"{chunk_name}.js")
        for stale in ("2.2.48", "2.2.49"):
            if stale in min_chunk:
                raise RuntimeError(f"Stale '{stale}' detected in generated {chunk_name}.js")

        chunk_path = chunks_dir / f"{chunk_name}.js"
        chunk_path.write_text(min_chunk, encoding="utf-8")
        validate_js_syntax(chunk_path)
        cb = chunk_path.read_bytes()
        file_stats[f"chunks/{chunk_name}.js"] = {
            "raw": len(cb),
            "gz": len(gzip.compress(cb, 6)),
            "methods": len(manifest[chunk_name]),
            "files": [fn for fn, _ in files],
        }

    # 6. Tree-shake i18n.{en,es}.js
    i18n_stats: dict[str, dict[str, int]] = {}
    if not skip_i18n:
        i18n_stats = build_tree_shaken_i18n(i18n_src_dir, out_dir, version_val)

    return {
        "version": version_val,
        "out_dir": str(out_dir),
        "manifest": manifest,
        "core_symbols_count": len(core_symbols),
        "mutable_lets": sorted(mutable_lets),
        "files": file_stats,
        "i18n": i18n_stats,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="ARK UI v3 Turbo Code-Splitting Builder")
    parser.add_argument("--out-dir", type=pathlib.Path, default=DEFAULT_OUT_DIR)
    parser.add_argument("--i18n-src-dir", type=pathlib.Path, default=DEFAULT_I18N_SRC_DIR)
    parser.add_argument("--version", type=str, default=read_canonical_version())
    parser.add_argument("--skip-i18n", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()

    result = build_split_bundle(
        out_dir=args.out_dir.resolve(),
        i18n_src_dir=args.i18n_src_dir.resolve(),
        version_val=args.version,
        skip_i18n=args.skip_i18n,
    )
    if args.json:
        print(json.dumps(result, indent=2))
        return

    print(f"[OK] ARK UI v{result['version']} split bundle built -> {result['out_dir']}")
    print(
        f"     Shared __ARK_CORE__ symbols: {result['core_symbols_count']} "
        f"(mutable lets: {', '.join(result['mutable_lets']) or 'none'})"
    )
    total_raw = 0
    total_gz = 0
    for name, info in result["files"].items():
        total_raw += info["raw"]
        total_gz += info["gz"]
        extra = f" | {info['methods']} methods" if "methods" in info else ""
        print(f"  - {name:<26} raw={info['raw']:>9,} B ({info['raw']/1024:>6.1f} KB) | gz={info['gz']:>8,} B ({info['gz']/1024:>5.1f} KB){extra}")
    print(f"  = ALL JS (core+4 chunks)   raw={total_raw:>9,} B ({total_raw/1024:>6.1f} KB) | gz={total_gz:>8,} B ({total_gz/1024:>5.1f} KB)")
    for name, info in result["i18n"].items():
        print(
            f"  - {name:<26} raw={info['raw']:>9,} B ({info['raw']/1024:>6.1f} KB) | gz={info['gz']:>8,} B ({info['gz']/1024:>5.1f} KB) "
            f"| {info['orig_keys']} -> {info['kept_keys']} keys (-{info['pruned_keys']})"
        )


if __name__ == "__main__":
    main()
