#!/usr/bin/env python3
"""
ARK Router: Frontend Source Bundler
Assembles modular source files from src/ into the production LuCI view file
root/www/luci-static/resources/view/equipe-dashboard/overview.js
and compiles PO translation files into i18n.{en,es,pt-br}.js dictionaries.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
SRC_DIR = os.path.join(REPO_DIR, "src")
OUTPUT_FILE = os.path.join(REPO_DIR, "root", "www", "luci-static", "resources", "view", "equipe-dashboard", "overview.js")

CORE_FILES = [
    "header.js",
    "rpc.js",
    "i18n/loader.js",
    "constants.js",
    "notifications.js",
    "formatters.js",
    "helpers.js",
    "lazy_loader.js"
]

MODULE_FILES = [
    ("lifecycle.js", "lifecycleMethods"),
    ("devices.js", "devicesMethods"),
    ("network.js", "networkMethods"),
    ("network_modals.js", "networkModalsMethods"),
    ("wifi.js", "wifiMethods"),
    ("rrm.js", "rrmMethods"),
    ("rrm_adv.js", "rrmAdvMethods"),
    ("vpn.js", "vpnMethods"),
    ("adblock.js", "adblockMethods"),
    ("speedify.js", "speedifyMethods"),
    ("starlink.js", "starlinkMethods"),
    ("speedtest.js", "speedtestMethods"),
    ("system.js", "systemMethods"),
    ("kernel_ota.js", "kernelOtaMethods"),
    ("ezsetup.js", "ezsetupMethods"),
    ("doctor_perf.js", "doctorPerfMethods"),
    ("storage_wol.js", "storageWolMethods"),
    ("netwatch.js", "netwatchMethods"),
    ("render.js", "renderMethods"),
    ("render_tabs.js", "renderTabsMethods"),
]

_PO_UNESCAPE_MAP = {
    "n": "\n",
    "t": "\t",
    "r": "\r",
    '"': '"',
    "\\": "\\",
}

_FALLBACK_I18N_RE = re.compile(
    r"Total recebido|Total enviado|Pico |amostra|até agora|conectado|neste ponto|na rede|"
    r"no Wi-Fi|Canal |automático|manual|ocupação|Ruído:|visitantes| ATIVA|Ligado|Desligado|"
    r"canais definidos|escolhe os canais|LIGADA|DESLIGADA|Recolher|Expandir|PADRÃO|Ativo|"
    r"Desativado|Cliente VPN|Túnel Cliente|limites|Visitantes com|ATIVO \(LOCAL\)|otimizaç|"
    r"Controles de estabilidade|conexões ativas|Controla a tabela|Tabela dimensionada|"
    r"Expande a tabela|lista aberta|lista recolhida|modo econômico|modo turbo|sessão de|"
    r"Encendido hace|em uso|livre |Flash Interna|CRÍTICO PARA|RECOMENDADO PARA|"
    r"ROTEADORES <=|Resolução local|A distribuição já"
)


def read_canonical_version():
    for candidate in (
        os.path.join(REPO_DIR, "VERSION"),
        os.path.join(REPO_DIR, "root", "usr", "share", "ark-router", "VERSION"),
    ):
        if os.path.isfile(candidate):
            with open(candidate, "r", encoding="utf-8") as vf:
                val = vf.read().strip()
                if val:
                    return val
    return "2.2.31"


def find_node():
    for cmd in ["node", "node.exe", "/mnt/c/Program Files/nodejs/node.exe"]:
        if shutil.which(cmd):
            return cmd
    return None


def unescape_po_string(raw):
    """Unescape GNU gettext / C PO string escape sequences (\", \\, \n, \t, \r) in a single pass."""
    return re.sub(r'\\([ntr"\\])', lambda m: _PO_UNESCAPE_MAP[m.group(1)], raw)


def _extract_po_quoted(text):
    """Extract and unescape the inner text of a PO quoted string literal."""
    s = text.strip()
    if len(s) >= 2 and s.startswith('"') and s.endswith('"'):
        return unescape_po_string(s[1:-1])
    return ""


def parse_po_content(po_text):
    """Parse GNU gettext PO content into an ordered dict of {msgid: msgstr}, supporting multiline continuations."""
    entries = {}
    current_id = None
    current_str = None
    state = None

    def flush():
        nonlocal current_id, current_str, state
        if current_id is not None and current_str is not None:
            if current_id and current_str:
                entries[current_id] = current_str
        current_id = None
        current_str = None
        state = None

    for raw_line in po_text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            if state == "msgstr":
                flush()
            continue
        if line.startswith('msgid "'):
            flush()
            current_id = _extract_po_quoted(line[6:])
            current_str = None
            state = "msgid"
        elif line.startswith('msgstr "') and current_id is not None:
            current_str = _extract_po_quoted(line[7:])
            state = "msgstr"
        elif line.startswith('"') and line.endswith('"') and len(line) >= 2:
            chunk = _extract_po_quoted(line)
            if state == "msgid" and current_id is not None:
                current_id += chunk
            elif state == "msgstr" and current_str is not None:
                current_str += chunk
        else:
            if state == "msgstr":
                flush()
    flush()
    return entries


def assemble_bundle(src_base_dir=None, is_v2=False):
    parts = []
    base_dir = src_base_dir if src_base_dir else SRC_DIR
    version_val = read_canonical_version()

    # 1. Append Core files
    for f_name in CORE_FILES:
        path = os.path.join(base_dir, "core", f_name)
        if not os.path.isfile(path):
            raise FileNotFoundError(f"Missing core file: {path}")
        with open(path, "r", encoding="utf-8") as f:
            content = f.read().strip()
            if f_name == "header.js":
                content = re.sub(r"const ARK_BUILD_VERSION = '[^']+';", f"const ARK_BUILD_VERSION = '{version_val}';", content)
                if is_v2:
                    content = content.replace("overview.css", "overview_v2.css")
            parts.append(content)

    # 2. Append Modules
    for f_name, _ in MODULE_FILES:
        path = os.path.join(base_dir, "modules", f_name)
        if not os.path.isfile(path):
            raise FileNotFoundError(f"Missing module file: {path}")
        with open(path, "r", encoding="utf-8") as f:
            parts.append(f.read().strip())

    # 3. Assemble view.extend with Object.assign
    method_vars = [var_name for _, var_name in MODULE_FILES]
    extend_block = (
        "\nreturn view.extend(Object.assign(\n"
        "\t{},\n"
        + ",\n".join(f"\t{v}" for v in method_vars)
        + "\n));\n"
    )
    parts.append(extend_block)

    return "\n\n".join(parts) + "\n"


def validate_syntax(file_path):
    node = find_node()
    if not node:
        if os.environ.get("ARK_ALLOW_NO_NODE") == "1":
            return True
        print(f"ERRO: Node.js não encontrado para validar sintaxe JS de {file_path}.", file=sys.stderr)
        return False

    check_path = file_path
    if sys.platform != "win32" and node.endswith(".exe"):
        wslpath = subprocess.run(["wslpath", "-w", file_path], capture_output=True, text=True)
        if wslpath.returncode == 0:
            check_path = wslpath.stdout.strip()

    res = subprocess.run([node, "--check", check_path], capture_output=True, text=True)
    if res.returncode != 0:
        print(f"ERRO de sintaxe JavaScript em {file_path}:\n{res.stderr}", file=sys.stderr)
        return False
    return True


def render_i18n_assets(version_val):
    """Render expected content of i18n.{en,es,pt-br}.js in memory without writing to disk."""
    po_dir = os.path.join(REPO_DIR, "po")
    out_dir = os.path.join(REPO_DIR, "root", "www", "luci-static", "resources", "view", "equipe-dashboard")
    rendered = {}
    safe_ver = json.dumps(str(version_val))

    for lang in ["en", "es", "pt-br"]:
        src_p = os.path.join(po_dir, lang, "ark.po")
        dst_p = os.path.join(out_dir, f"i18n.{lang}.js")

        if lang == "pt-br":
            # PT-BR is native in overview.js (translateText returns s immediately for pt-br).
            # Emit a lightweight stub for deploy/file-list compatibility without wasting ~451 KB in /overlay.
            rendered[dst_p] = (
                f"// ARK Router i18n PT-BR Stub (Native strings embedded in overview.js)\n"
                f"(function(){{\n"
                f"\tconst ARK_I18N_VERSION = {safe_ver};\n"
                f"\twindow.ARK_I18N_PT_BR = {{}};\n"
                f"}})();\n"
            )
            continue

        if os.path.isfile(src_p):
            with open(src_p, "r", encoding="utf-8") as sf:
                raw_entries = parse_po_content(sf.read())

            entries = {}
            for k, v in raw_entries.items():
                if k != v or _FALLBACK_I18N_RE.search(k):
                    entries[k] = v

            json_str = json.dumps(entries, ensure_ascii=False, separators=(",", ":"))
            rendered[dst_p] = (
                f"// ARK Router i18n {lang.upper()} Dictionary (Auto-generated from .po)\n"
                f"(function(){{\n"
                f"\tconst ARK_I18N_VERSION = {safe_ver};\n"
                f"\tif (typeof window.ARK_BUILD_VERSION !== 'undefined' && window.ARK_BUILD_VERSION !== ARK_I18N_VERSION) {{\n"
                f"\t\tconsole.warn('[ARK Router] i18n.{lang}.js version mismatch (' + ARK_I18N_VERSION + ' vs ' + window.ARK_BUILD_VERSION + ')');\n"
                f"\t}}\n"
                f"\twindow.ARK_I18N_{lang.upper().replace('-', '_')} = {json_str};\n"
                f"}})();\n"
            )
    return rendered


def build_i18n_assets(version_val):
    out_dir = os.path.join(REPO_DIR, "root", "www", "luci-static", "resources", "view", "equipe-dashboard")
    os.makedirs(out_dir, exist_ok=True)
    generated = []
    for dst_p, content in render_i18n_assets(version_val).items():
        with open(dst_p, "w", encoding="utf-8") as df:
            df.write(content)
        if not validate_syntax(dst_p):
            raise RuntimeError(f"Erro de sintaxe JS no dicionário i18n gerado: {dst_p}")
        generated.append(dst_p)
    return generated


def main():
    parser = argparse.ArgumentParser(description="ARK Router Frontend Bundler")
    parser.add_argument("--v2", action="store_true", help="Build V2 staging bundle from src/ into overview_v2.js")
    parser.add_argument("--check", action="store_true", help="Verify if target overview.js and i18n assets match sources")
    parser.add_argument("--quiet", action="store_true", help="Quiet output")
    args = parser.parse_args()

    version_val = read_canonical_version()
    v2_override_dir = os.path.join(SRC_DIR, "v2")
    target_src = v2_override_dir if (args.v2 and os.path.isdir(v2_override_dir)) else SRC_DIR
    target_output = os.path.join(REPO_DIR, "root", "www", "luci-static", "resources", "view", "equipe-dashboard", "overview_v2.js" if args.v2 else "overview.js")

    bundle_content = assemble_bundle(target_src, is_v2=args.v2)

    if args.check:
        if not os.path.isfile(target_output):
            print(f"ERRO: Arquivo alvo {target_output} não existe!", file=sys.stderr)
            sys.exit(1)
        with open(target_output, "r", encoding="utf-8") as f:
            current_content = f.read()
        if current_content != bundle_content:
            label = "root/.../overview_v2.js está desatualizado em relação a src/!" if args.v2 else "root/.../overview.js está desatualizado em relação a src/!"
            print(f"ERRO: O arquivo {label}", file=sys.stderr)
            flag = " --v2" if args.v2 else ""
            print(f"Execute: python3 scripts/build_frontend_bundle.py{flag}", file=sys.stderr)
            sys.exit(1)
        if not validate_syntax(target_output):
            sys.exit(1)
        if not args.v2:
            for dst_p, expected_i18n in render_i18n_assets(version_val).items():
                if not os.path.isfile(dst_p):
                    print(f"ERRO: Dicionário i18n ausente: {dst_p}", file=sys.stderr)
                    sys.exit(1)
                with open(dst_p, "r", encoding="utf-8") as df:
                    if df.read() != expected_i18n:
                        print(f"ERRO: Dicionário i18n desatualizado: {dst_p}", file=sys.stderr)
                        print("Execute: python3 scripts/build_frontend_bundle.py", file=sys.stderr)
                        sys.exit(1)
                if not validate_syntax(dst_p):
                    sys.exit(1)
        if not args.quiet:
            prefix = "[OK] Bundle V2 (staging)" if args.v2 else "[OK] Bundle frontend e i18n"
            print(f"{prefix} em sincronia perfeita com as fontes!")
        return

    os.makedirs(os.path.dirname(target_output), exist_ok=True)
    with open(target_output, "w", encoding="utf-8") as f:
        f.write(bundle_content)

    css_v1 = os.path.join(os.path.dirname(target_output), "overview.css")
    css_v2 = os.path.join(os.path.dirname(target_output), "overview_v2.css")
    if args.v2 and os.path.isfile(css_v1):
        shutil.copyfile(css_v1, css_v2)

    if not args.v2:
        try:
            build_i18n_assets(version_val)
        except RuntimeError as exc:
            print(f"ERRO: {exc}", file=sys.stderr)
            sys.exit(1)

    if not validate_syntax(target_output):
        sys.exit(1)

    if not args.quiet:
        label = "Bundle V2 (Staging)" if args.v2 else "Bundle frontend oficial"
        print(f"[OK] {label} gerado com sucesso em: {target_output}")
        print(f"     Tamanho: {len(bundle_content)/1024:.1f} KB ({bundle_content.count(chr(10))} linhas)")


if __name__ == "__main__":
    main()
