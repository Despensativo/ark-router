"""Comprehensive Phase 4 test suite for ark-rrmd-11k.uc (802.11k Table E-4 lazy-loaded module)
and Phase 4 hooks in ark-rrmd.uc (CSA EHT/Puncturing block, lazy-load 0-RAM OFF, AFC watchdog).
"""

from __future__ import annotations

import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
RRMD_PATH = REPO_ROOT / "root" / "usr" / "lib" / "ark" / "ark-rrmd.uc"
MOD11K_PATH = REPO_ROOT / "root" / "usr" / "lib" / "ark" / "ark-rrmd-11k.uc"

NODE_UCODE_RUNNER = r"""
const fs = require("fs");
const vm = require("vm");
const path = require("path");

function transpilePosixRegexLiteral(rxLiteral) {
  const lastSlash = rxLiteral.lastIndexOf("/");
  const body = rxLiteral.slice(1, lastSlash);
  const flags = rxLiteral.slice(lastSlash + 1);
  if (/\(\?/.test(body)) throw new SyntaxError("musl POSIX ERE forbids (?...) in ucode regex: " + rxLiteral);
  if (/\\x00/.test(body)) throw new SyntaxError("ucode POSIX ERE forbids \\x00 in regex: " + rxLiteral);
  const posixMap = {
    "[:space:]": "\\x20\\t\\n\\v\\f\\r", "[:digit:]": "0-9", "[:xdigit:]": "0-9A-Fa-f",
    "[:alpha:]": "A-Za-z", "[:alnum:]": "A-Za-z0-9", "[:upper:]": "A-Z",
    "[:lower:]": "a-z", "[:cntrl:]": "\\x00-\\x1f\\x7f"
  };
  let out = "", i = 0, n = body.length;
  while (i < n) {
    if (body[i] === "\\") { out += body.slice(i, i + 2); i += 2; continue; }
    if (body[i] === "[") {
      out += "["; i++;
      if (i < n && body[i] === "^") { out += "^"; i++; }
      if (i < n && body[i] === "]") { out += "\\]"; i++; }
      while (i < n && body[i] !== "]") {
        if (body.startsWith("[:", i)) {
          const end = body.indexOf(":]", i + 2);
          if (end !== -1) {
            const cls = body.slice(i, end + 2);
            if (!posixMap[cls]) throw new SyntaxError("Unsupported POSIX class " + cls + " in " + rxLiteral);
            out += posixMap[cls]; i = end + 2; continue;
          }
        }
        if (body[i] === "\\") {
          if (body[i + 1] !== "/") throw new SyntaxError("musl POSIX ERE treats \\ escapes literally inside [...]: " + rxLiteral);
          out += "\\/"; i += 2; continue;
        }
        out += body[i++];
      }
      if (i < n && body[i] === "]") { out += "]"; i++; }
      continue;
    }
    out += body[i++];
  }
  return "/" + out + "/" + flags;
}

function transpileUcode(code) {
  code = code.replace(/^#!.*\n/, "");
  let out = "";
  let i = 0;
  const n = code.length;
  let prevTok = "START";
  while (i < n) {
    const ch = code[i];
    if (ch === " " || ch === "\t" || ch === "\r" || ch === "\n") { out += code[i++]; continue; }
    if (code.startsWith("//", i)) {
      while (i < n && code[i] !== "\n") out += code[i++];
      continue;
    }
    if (code.startsWith("/*", i)) {
      out += "/*"; i += 2;
      while (i < n && !code.startsWith("*/", i)) out += code[i++];
      if (i < n) { out += "*/"; i += 2; }
      continue;
    }
    if (ch === '"' || ch === "'") {
      const q = ch;
      out += code[i++];
      while (i < n) {
        const c = code[i++];
        out += c;
        if (c === "\\" && i < n) out += code[i++];
        else if (c === q) break;
      }
      prevTok = "VAL";
      continue;
    }
    if (ch === "/" && (prevTok === "START" || prevTok === "OP" || prevTok === "KW")) {
      const start = i; i++;
      let inCls = false;
      while (i < n) {
        const rc = code[i];
        if (rc === "\\") { i += 2; continue; }
        if (rc === "[" && !inCls) {
          inCls = true; i++;
          if (i < n && code[i] === "^") i++;
          if (i < n && code[i] === "]") i++;
          continue;
        }
        if (inCls && code.startsWith("[:", i)) {
          const endCc = code.indexOf(":]", i + 2);
          if (endCc !== -1) { i = endCc + 2; continue; }
        }
        if (rc === "]" && inCls) { inCls = false; i++; continue; }
        if (rc === "/" && !inCls) { i++; while (i < n && /[A-Za-z]/.test(code[i])) i++; break; }
        i++;
      }
      out += transpilePosixRegexLiteral(code.slice(start, i));
      prevTok = "VAL";
      continue;
    }
    if (code.startsWith("for", i) && (i === 0 || !/[A-Za-z0-9_$]/.test(code[i - 1]))) {
      const slice = code.slice(i);
      const m = slice.match(/^for\s*\(\s*let\s+([A-Za-z_]\w*)(?:\s*,\s*([A-Za-z_]\w*))?\s+in\s+/);
      if (m) {
        let j = i + m[0].length;
        let depth = 1;
        while (j < n && depth > 0) {
          const c = code[j];
          if (c === "(") depth++;
          else if (c === ")") depth--;
          if (depth > 0) j++;
        }
        const expr = transpileUcode(code.slice(i + m[0].length, j));
        out += m[2]
          ? `for (const [${m[1]}, ${m[2]}] of __uc_kv(${expr}))`
          : `for (const ${m[1]} of __uc_it(${expr}))`;
        i = j + 1;
        prevTok = "OP";
        continue;
      }
    }
    if (/[A-Za-z_$]/.test(ch)) {
      const j = i;
      while (i < n && /[A-Za-z0-9_$]/.test(code[i])) out += code[i++];
      const ident = code.slice(j, i);
      prevTok = ["return", "case", "throw", "in", "delete", "typeof", "else"].includes(ident) ? "KW" : "VAL";
      continue;
    }
    if (/[0-9]/.test(ch)) {
      while (i < n && /[A-Za-z0-9_.]/.test(code[i])) out += code[i++];
      prevTok = "VAL";
      continue;
    }
    out += code[i++];
    prevTok = (ch === ")" || ch === "]") ? "VAL" : "OP";
  }
  return out;
}

function fmtSprintf(fmt, ...args) {
  let idx = 0;
  return String(fmt).replace(/%([0-9]*)([JsdifxX%])/g, (_, w, spec) => {
    if (spec === "%") return "%";
    const val = args[idx++];
    if (spec === "J") return JSON.stringify(val);
    if (spec === "d" || spec === "i") return String(Math.trunc(Number(val) || 0));
    if (spec === "f") return String(Number(val) || 0);
    if (spec === "x" || spec === "X") {
      let h = (Math.trunc(Number(val) || 0) >>> 0).toString(16);
      if (spec === "X") h = h.toUpperCase();
      const pad = w.startsWith("0") ? "0" : " ";
      const width = parseInt(w, 10) || 0;
      return width > 0 ? h.padStart(width, pad) : h;
    }
    return String(val ?? "");
  });
}

function makeUcodeContext(cliArgs, opts = {}) {
  let stdoutBuf = "";
  let stderrBuf = "";
  const loadLog = [];
  const popenLog = [];

  const fsMod = {
    readfile(p) { try { return fs.readFileSync(p, "utf8"); } catch { return null; } },
    stat(p) {
      try { const st = fs.statSync(p); return { size: st.size, mode: st.mode, type: st.isDirectory() ? "directory" : "file" }; }
      catch { return null; }
    },
    lstat(p) {
      try { const st = fs.lstatSync(p); return { size: st.size, mode: st.mode, type: st.isSymbolicLink() ? "link" : (st.isDirectory() ? "directory" : "file") }; }
      catch { return null; }
    },
    lsdir(p) {
      try { return fs.readdirSync(p); }
      catch { return null; }
    },
    mkdir(p, mode) { try { fs.mkdirSync(p, { mode: mode || 0o755 }); return true; } catch { return null; } },
    rmdir(p) { try { fs.rmdirSync(p); return true; } catch { return null; } },
    open(p, mode, perm) {
      try {
        fs.mkdirSync(path.dirname(p), { recursive: true });
        const fd = fs.openSync(p, mode === "w" ? "w" : "r", perm || 0o644);
        return {
          write(d) { fs.writeSync(fd, String(d)); },
          read() { return fs.readFileSync(fd, "utf8"); },
          close() { fs.closeSync(fd); }
        };
      } catch { return null; }
    },
    rename(a, b) { try { fs.renameSync(a, b); return true; } catch { return false; } },
    unlink(p) { try { fs.unlinkSync(p); return true; } catch { return false; } },
    popen(cmd) {
      popenLog.push(String(cmd));
      const lp = process.env.ARK_TEST_POPEN_LOG;
      if (lp) fs.appendFileSync(lp, String(cmd) + "\n", "utf8");
      return { read() { return ""; }, close() { return 0; } };
    }
  };

  const ctx = {
    ARGV: cliArgs,
    __uc_it(x) {
      if (Array.isArray(x)) return x;
      if (x && typeof x === "object") return Object.keys(x);
      return [];
    },
    __uc_kv(x) {
      if (Array.isArray(x)) return x.map((v, idx) => [idx, v]);
      if (x && typeof x === "object") return Object.entries(x);
      return [];
    },
    require(name) {
      if (name === "fs") return fsMod;
      if (opts.modules && Object.prototype.hasOwnProperty.call(opts.modules, name)) return opts.modules[name];
      return null;
    },
    loadfile(p, lopts) {
      loadLog.push({ path: p, opts: lopts || null });
      const lp = process.env.ARK_TEST_LOADFILE_LOG;
      if (lp) fs.appendFileSync(lp, String(p) + "\n", "utf8");
      const raw = fs.readFileSync(p, "utf8");
      const compiled = `(function(){\n${transpileUcode(raw)}\n})`;
      return vm.runInContext(compiled, vmCtx, { filename: p });
    },
    getenv(k) { return Object.prototype.hasOwnProperty.call(process.env, k) ? process.env[k] : null; },
    int(x) {
      if (typeof x === "boolean") return x ? 1 : 0;
      const n = Number(x);
      return Number.isFinite(n) ? Math.trunc(n) : 0;
    },
    type(x) {
      if (x === null || x === undefined) return "null";
      if (Array.isArray(x)) return "array";
      if (typeof x === "boolean") return "bool";
      if (typeof x === "function") return "function";
      if (typeof x === "number") return Number.isInteger(x) ? "int" : "double";
      return typeof x;
    },
    length(x) {
      if (x === null || x === undefined) return 0;
      if (typeof x === "string" || Array.isArray(x)) return x.length;
      if (typeof x === "object") return Object.keys(x).length;
      return 0;
    },
    push(arr, ...vals) { arr.push(...vals); return arr.length; },
    keys(obj) { return obj && typeof obj === "object" ? Object.keys(obj) : []; },
    values(obj) { return obj && typeof obj === "object" ? Object.values(obj) : []; },
    filter(arr, fn) { return Array.isArray(arr) ? arr.filter(fn) : []; },
    map(arr, fn) { return Array.isArray(arr) ? arr.map(fn) : []; },
    sort(arr, fn) { return fn ? [...arr].sort(fn) : [...arr].sort(); },
    split(s, sep) { return String(s).split(sep); },
    join(sep, arr) { return arr.join(sep); },
    substr(s, off, ln) {
      const str = String(s);
      const start = off < 0 ? Math.max(0, str.length + off) : off;
      return ln === undefined ? str.slice(start) : str.slice(start, start + ln);
    },
    index(s, sub) { return Array.isArray(s) ? s.indexOf(sub) : String(s).indexOf(String(sub)); },
    replace(s, rx, rep) { return String(s).replace(rx, rep); },
    match(s, rx) { return String(s).match(rx); },
    trim(s) { return String(s).trim(); },
    lc(s) { return String(s).toLowerCase(); },
    uc(s) { return String(s).toUpperCase(); },
    json(s) { return JSON.parse(String(s)); },
    sprintf: fmtSprintf,
    printf(fmt, ...args) { stdoutBuf += fmtSprintf(fmt, ...args); },
    warn(msg) { stderrBuf += String(msg); },
    time() { return opts.now || Math.floor(Date.now() / 1000); },
    localtime(ts) {
      const d = new Date((ts ?? Math.floor(Date.now() / 1000)) * 1000);
      return { sec: d.getSeconds(), min: d.getMinutes(), hour: d.getHours(), mday: d.getDate(), mon: d.getMonth() + 1, year: d.getFullYear(), wday: d.getDay(), yday: 1, isdst: 0 };
    },
    sleep() {},
    exit(code) { throw { __uc_exit: code ?? 0 }; }
  };
  const vmCtx = vm.createContext(ctx);
  return { vmCtx, getStdout: () => stdoutBuf, getStderr: () => stderrBuf, loadLog, popenLog };
}

const mode = process.argv[2];
if (mode === "cli") {
  const scriptPath = process.argv[3];
  const cliArgs = process.argv.slice(4);
  const { vmCtx, getStdout, getStderr } = makeUcodeContext(cliArgs);
  const jsSrc = transpileUcode(fs.readFileSync(scriptPath, "utf8"));
  let rc = 0;
  try {
    vm.runInContext(jsSrc, vmCtx, { filename: scriptPath });
  } catch (err) {
    if (err && Object.prototype.hasOwnProperty.call(err, "__uc_exit")) rc = err.__uc_exit;
    else { process.stderr.write(String(err.stack || err) + "\n"); process.exit(99); }
  }
  if (getStdout()) process.stdout.write(getStdout());
  if (getStderr()) process.stderr.write(getStderr());
  process.exit(rc);
} else if (mode === "eval") {
  const snippetPath = process.argv[3];
  const snippet = fs.readFileSync(snippetPath, "utf8");
  const res = eval(snippet);
  process.stdout.write(JSON.stringify(res));
}
"""


def _run_node_eval(js_snippet: str, env_extra: dict[str, str] | None = None) -> Any:
    with tempfile.TemporaryDirectory(prefix="ark_11k_eval_") as td:
        td_p = Path(td)
        runner = td_p / "runner.js"
        snip = td_p / "snippet.js"
        runner.write_text(NODE_UCODE_RUNNER, encoding="utf-8")
        snip.write_text(js_snippet, encoding="utf-8")
        env = os.environ.copy()
        env.setdefault("ARK_ROOT", str(td_p / "root"))
        env.setdefault("ARK_LIB_DIR", str(REPO_ROOT / "root" / "usr" / "lib" / "ark"))
        if env_extra:
            env.update(env_extra)
        res = subprocess.run(["node", str(runner), "eval", str(snip)], capture_output=True, text=True, env=env, timeout=15)
        assert res.returncode == 0, f"node eval failed:\nSTDOUT:{res.stdout}\nSTDERR:{res.stderr}"
        return json.loads(res.stdout)


def _run_rrmd_cli(
    args: list[str],
    payload: dict[str, Any] | None = None,
    env_extra: dict[str, str] | None = None,
) -> tuple[int, dict[str, Any], str, list[str]]:
    with tempfile.TemporaryDirectory(prefix="ark_11k_cli_") as td:
        td_p = Path(td)
        runner = td_p / "runner.js"
        runner.write_text(NODE_UCODE_RUNNER, encoding="utf-8")
        lf_log = td_p / "loadfile.log"
        cmd_args = list(args)
        if payload is not None:
            inp = td_p / "in.json"
            inp.write_text(json.dumps(payload), encoding="utf-8")
            cmd_args.extend(["--input", str(inp)])
        env = os.environ.copy()
        env["ARK_ROOT"] = str(td_p / "root")
        env["ARK_LIB_DIR"] = str(REPO_ROOT / "root" / "usr" / "lib" / "ark")
        env["ARK_RRMD_STATE_FILE"] = str(td_p / "state.json")
        env["ARK_RRMD_PEERS_FILE"] = str(td_p / "peers.json")
        env["ARK_TEST_LOADFILE_LOG"] = str(lf_log)
        if env_extra:
            env.update(env_extra)
        res = subprocess.run(["node", str(runner), "cli", str(RRMD_PATH), *cmd_args], capture_output=True, text=True, env=env, timeout=15)
        parsed = json.loads(res.stdout.strip()) if res.stdout.strip() else {}
        loaded = lf_log.read_text(encoding="utf-8").splitlines() if lf_log.exists() else []
        return res.returncode, parsed, res.stderr, loaded


# ==============================================================================
# 1. Artifact Integrity, Perms (0755), Size, OpenWrt ucode Guardrails & Selftest
# ==============================================================================


def test_11k_artifact_perms_size_guardrails_and_selftest() -> None:
    assert MOD11K_PATH.is_file(), "ark-rrmd-11k.uc must exist"
    assert RRMD_PATH.is_file(), "ark-rrmd.uc must exist"

    st_11k = MOD11K_PATH.stat()
    st_rrm = RRMD_PATH.stat()
    assert stat.S_IMODE(st_11k.st_mode) == 0o755, "ark-rrmd-11k.uc must be chmod 0755"
    assert stat.S_IMODE(st_rrm.st_mode) == 0o755, "ark-rrmd.uc must be chmod 0755"
    assert st_11k.st_size < 8_500, f"ark-rrmd-11k.uc too large: {st_11k.st_size} B"
    assert st_rrm.st_size < 29_500, f"ark-rrmd.uc must stay < 29.5 KB (got {st_rrm.st_size} B)"

    src11 = MOD11K_PATH.read_text(encoding="utf-8")
    lines11 = src11.splitlines()
    assert 100 <= len(lines11) <= 210, f"Expected ~150-200 lines, got {len(lines11)}"
    assert r"\x00" not in src11
    assert not re.search(r"\bindex\s*\([^,)]+,[^,)]+,[^)]+\)", src11)
    assert not re.search(r"\bub\.subscribe\s*\(", src11), "MUST use ub.subscriber(notify_cb, remove_cb) -> sub.subscribe(), NEVER ub.subscribe()"
    assert "ub.subscriber(" in src11
    assert "rrm_nr_set" not in src11 and "rrm_beacon_report" not in src11, "Must NEVER alter UCI rrm_beacon_report or rrm_nr_set"
    assert not re.search(r"mode\s*:\s*1\b", src11), "Active mode=1 scan is strictly FORBIDDEN"
    for bad_div in ("/2)", "/2,", "/10;", "/10)"):
        assert bad_div not in src11, f"Potential OpenWrt ucode int/int truncation: {bad_div}"
    for js_only in (".push(", ".trim(", ".length", "Object.keys(", "JSON.parse(", "Math."):
        assert js_only not in src11, f"Forbidden JS-only idiom in ucode: {js_only}"

    # Native ucode syntax check if installed
    if shutil.which("ucode"):
        for p in (RRMD_PATH, MOD11K_PATH):
            chk = subprocess.run(["ucode", "-c", str(p)], capture_output=True, text=True, check=False)
            assert chk.returncode == 0, f"ucode -c failed on {p.name}: {chk.stderr}"

    # ark-rrmd.uc selftest with ARK_LIB_DIR pointing to real modules runs 5/5 including 11k_e4!
    rc, data, err, loaded = _run_rrmd_cli(["selftest"])
    assert rc == 0, f"selftest failed: {err} / {data}"
    assert data["ok"] is True and data["passed"] == data["total"] == 5
    names = {c["name"] for c in data["checks"] if c["ok"]}
    assert {"dsatur", "6g_asym", "chd_cam", "btm", "11k_e4"} == names
    assert any(p.endswith("ark-rrmd-11k.uc") for p in loaded)


# ==============================================================================
# 2. IEEE 802.11 Annex E Table E-4 Primary 20 MHz Mapping (Zero 128/129!)
# ==============================================================================


def test_table_e4_operating_classes_strict_20mhz() -> None:
    snippet = f"""
(() => {{
  const {{ vmCtx }} = makeUcodeContext([]);
  const m = vmCtx.loadfile({json.dumps(str(MOD11K_PATH))}, {{ raw_mode: true }})();
  const cases = [
    ["2g", 1, 81], ["2g", 6, 81], ["2g", 11, 81], ["2g", 13, 81], ["2g", 14, 82], ["2g", 0, null], ["2g", 15, null],
    ["5g", 36, 115], ["5g", 40, 115], ["5g", 44, 115], ["5g", 48, 115],
    ["5g", 52, 118], ["5g", 60, 118], ["5g", 64, 118],
    ["5g", 100, 121], ["5g", 116, 121], ["5g", 132, 121], ["5g", 144, 121],
    ["5g", 149, 124], ["5g", 153, 124], ["5g", 157, 124], ["5g", 161, 124],
    ["5g", 165, 125], ["5g", 169, 125], ["5g", 177, 125],
    ["5g", 34, null], ["5g", 68, null], ["5g", 180, null],
    ["6g", 1, 131], ["6g", 5, 131], ["6g", 37, 131], ["6g", 85, 131], ["6g", 165, 131], ["6g", 233, 131], ["6g", 0, null], ["6g", 237, null],
  ];
  const results = cases.map(([b, ch, exp]) => ({{ b, ch, exp, got: m.op_class(b, ch) }}));
  const freqs = [2412, 2437, 2462, 2484, 5180, 5260, 5500, 5745, 5825, 5955, 6135].map(f => ({{ f, info: m.freq_info(f) }}));
  return {{ results, freqs, st: m.selftest() }};
}})()
"""
    res = _run_node_eval(snippet)
    assert res["st"]["ok"] is True and res["st"]["passed"] == 3
    forbidden_wide = {128, 129, 132, 133, 134, 137}
    for row in res["results"]:
        assert row["got"] == row["exp"], f"op_class({row['b']}, {row['ch']}) expected {row['exp']}, got {row['got']}"
        assert row["got"] not in forbidden_wide
    for frow in res["freqs"]:
        assert frow["info"] is not None
        assert frow["info"]["op_class"] not in forbidden_wide
    assert [f["info"]["op_class"] for f in res["freqs"]] == [81, 81, 81, 82, 115, 118, 121, 124, 125, 131, 131]


# ==============================================================================
# 3. sta.rrm[0] Gating, Mode Selection, Cooldowns, reporting_detail & usteer
# ==============================================================================


def test_rrm_gating_reporting_detail_subscriber_reconnect_and_bss_mgmt() -> None:
    snippet = f"""
(() => {{
  const {{ vmCtx }} = makeUcodeContext([]);
  const m = vmCtx.loadfile({json.dumps(str(MOD11K_PATH))}, {{ raw_mode: true }})();

  const calls = [];
  const subs = [];
  let notifyCb = null;
  let removeCb = null;
  let hasRepDetail = true;

  const ub = {{
    subscriber(ncb, rcb) {{
      notifyCb = ncb;
      removeCb = rcb;
      return {{
        subscribe(obj) {{ subs.push(obj); return true; }},
        remove() {{ subs.push("REMOVED"); }}
      }};
    }},
    list(obj) {{
      if (!obj) return ["hostapd.phy1-ap0"];
      if (obj === "hostapd.phy1-ap0") {{
        return {{
          rrm_beacon_req: hasRepDetail ? {{ addr: 3, mode: 5, reporting_detail: 5 }} : {{ addr: 3, mode: 5 }},
          bss_mgmt_enable: {{ beacon_report: 7 }}
        }};
      }}
      if (obj === "hostapd.legacy-1907") return {{ get_clients: {{}} }};
      return null;
    }},
    call(obj, fn, params) {{
      calls.push({{ obj, fn, params }});
      if (fn === "get_status") return {{ ssid: "CasaWiFi", freq: 5745, channel: 149 }};
      return {{}};
    }}
  }};

  const clients = {{
    "AA:BB:CC:00:00:01": {{ rrm: [0x42, 0, 0, 0, 0] }},      // iPad: Table ONLY -> mode=2
    "AA:BB:CC:00:00:02": {{ rrm: [0x73, 16, 145, 0, 4] }},   // S23: Table+Passive+Active -> mode=2 FIRST
    "AA:BB:CC:00:00:03": {{ rrm: [0x12, 0, 0, 0, 0] }},      // Passive-only #1 -> mode=0 when mbps<2
    "AA:BB:CC:00:00:04": {{ rrm: [0x12, 0, 0, 0, 0] }},      // Passive-only #2 -> deferred (max 1 passive/tick!)
    "AA:BB:CC:00:00:05": {{ rrm: [0x00, 0, 0, 0, 0] }},      // IoT -> NEVER queried
    "AA:BB:CC:00:00:06": {{ rrm: [0x20, 0, 0, 0, 0] }},      // Active-only -> NEVER mode=1
    "AA:BB:CC:00:00:07": {{ rrm: [0x02, 0, 0, 0, 0] }},      // NR-only -> NEVER queried
  }};

  const li = {{
    "hostapd.phy1-ap0": {{ ssid: "CasaWiFi", freq: 5180 }},
    "hostapd.legacy-1907": {{ ssid: "CasaWiFi", freq: 2412 }}
  }};
  const ri = {{
    "192.168.1.2#hostapd.phy1-ap0": {{ ssid: "CasaWiFi", freq: 5745 }}  // Peer on 5G ch 149 -> op_class 124 (NOT 128!)
  }};

  // Tick 1: High load (5.0 Mbps) on OpenWrt 25.12.6 (has reporting_detail) WITH usteer up
  const t1 = m.tick({{ ub, now: 1000, mbps: 5.0, local_info: li, remote_info: ri, get_clients: () => ({{ clients }}) }});

  // Tick 2: +30s (inside 60s Table cooldown) + low load (0.8 Mbps) -> ONLY 1 passive STA (#03) sent!
  const t2 = m.tick({{ ub, now: 1030, mbps: 0.8, local_info: li, remote_info: ri, get_clients: () => ({{ clients }}) }});

  // Tick 3: Simulate hostapd reload via remove_cb + switch to 25.12.5 (NO reporting_detail) + +70s (past 60s Table cooldown, inside 300s Passive cooldown)
  removeCb(1);
  hasRepDetail = false;
  const t3 = m.tick({{ ub, now: 1070, mbps: 0.8, local_info: li, remote_info: ri, get_clients: () => ({{ clients }}) }});

  // Notify callback: valid report (float RCPI/RSNI) + invalid reports discarded + TTL/64-cap
  const cbRc1 = notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:01", bssid: "11:22:33:44:55:66", "op-class": 124, channel: 149, "rep-mode": 0, rcpi: 95, rsni: 76 }} }});
  notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:02", bssid: "11:22:33:44:55:67", "op-class": 115, channel: 36, rcpi: 101, rsni: 255 }} }}); // no rep-mode (21.02 compat), rsni=255 -> snr null
  notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:01", bssid: "00:00:00:00:00:00", rcpi: 100 }} }}); // discard zero bssid
  notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:01", bssid: "11:22:33:44:55:68", rcpi: 255 }} }}); // discard rcpi=255
  notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:01", bssid: "11:22:33:44:55:68", rcpi: 0 }} }});   // discard rcpi=0
  notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:01", bssid: "11:22:33:44:55:68", rcpi: 221 }} }}); // discard rcpi>220
  notifyCb({{ type: "beacon-report", data: {{ address: "AA:BB:CC:00:00:01", bssid: "11:22:33:44:55:68", "rep-mode": 2, rcpi: 100 }} }}); // discard rep-mode!=0
  const sumAfterNotify = m.summary(1070, true);

  // Tick 4: usteer NOT running (local_info empty) -> discovers hostapd.phy1-ap0 via ub.list() and calls RAM-only bss_mgmt_enable!
  m.stop();
  const callsBeforeNoUsteer = calls.length;
  const t4 = m.tick({{ ub, now: 2000, mbps: 0.5, local_info: {{}}, remote_info: {{}}, usteer_up: false, get_clients: () => ({{ clients }}) }});
  const noUsteerCalls = calls.slice(callsBeforeNoUsteer);

  // Cache cap (64 max) & TTL (600s)
  for (let i = 0; i < 75; i++) {{
    const hx = i.toString(16).padStart(2, "0");
    m.ingest({{ address: "aa:bb:cc:dd:ee:" + hx, bssid: "11:22:33:44:55:66", "op-class": 115, channel: 36, rcpi: 100, rsni: 50 }}, 3000 + i);
  }}
  const sumCap = m.summary(3075, true);
  const sumExpired = m.summary(3700, true);

  // QSDK & missing ub.subscriber guards
  const tQsdk = m.tick({{ ub, now: 4000, is_qsdk: true }});
  const tNoSub = m.tick({{ ub: {{ list: () => [], call: () => null }}, now: 4000, is_qsdk: false }});

  return {{ t1, t2, t3, t4, subs, cbRc1, sumAfterNotify, noUsteerCalls, allCalls: calls, sumCap, sumExpired, tQsdk, tNoSub }};
}})()
"""
    res = _run_node_eval(snippet)

    # Tick 1 (high load, 25.12.6): ONLY iPad (0x42) & S23 (0x73) sent with mode=2, op_class=124 (ch 149), reporting_detail=0!
    r1 = [x["req"] for x in res["t1"]["requests"]]
    assert len(r1) == 2
    assert {r["addr"] for r in r1} == {"aa:bb:cc:00:00:01", "aa:bb:cc:00:00:02"}
    assert all(
        r["mode"] == 2
        and r["duration"] == 10
        and r["op_class"] == 124
        and r["channel"] == 149
        and r["bssid"] == "ff:ff:ff:ff:ff:ff"
        and r["ssid"] == "CasaWiFi"
        and r["reporting_detail"] == 0
        for r in r1
    )
    # With usteer running, bss_mgmt_enable must NOT be called in Tick 1-3!
    bme_with_usteer = [c for c in res["allCalls"][: len(res["allCalls"]) - len(res["noUsteerCalls"])] if c["fn"] == "bss_mgmt_enable"]
    assert bme_with_usteer == []

    # Tick 2 (+30s, low load <2 Mbps): Table STAs in cooldown; ONLY 1 passive STA (#03) sent with mode=0, duration=50!
    r2 = [x["req"] for x in res["t2"]["requests"]]
    assert len(r2) == 1
    assert r2[0]["addr"] == "aa:bb:cc:00:00:03" and r2[0]["mode"] == 0 and r2[0]["duration"] == 50

    # Tick 3 (after remove_cb + 25.12.5): re-subscribed hostapd.phy1-ap0 (NOT legacy-1907!), reporting_detail OMITTED!
    assert res["subs"].count("hostapd.phy1-ap0") >= 2
    assert "hostapd.legacy-1907" not in res["subs"]
    r3 = [x["req"] for x in res["t3"]["requests"]]
    # Table STAs #01, #02 past 60s cooldown + passive STA #04 (since #03 is in 300s passive cooldown!)
    assert {r["addr"] for r in r3} == {"aa:bb:cc:00:00:01", "aa:bb:cc:00:00:02", "aa:bb:cc:00:00:04"}
    assert all("reporting_detail" not in r for r in r3)
    # NEVER mode=1 Active, NEVER IoT #05, Active-only #06, or NR-only #07
    all_reqs = [c["params"] for c in res["allCalls"] if c["fn"] == "rrm_beacon_req"]
    assert all(r["mode"] in (0, 2) for r in all_reqs)
    assert all(r["addr"] not in {"aa:bb:cc:00:00:05", "aa:bb:cc:00:00:06", "aa:bb:cc:00:00:07"} for r in all_reqs)

    # Notify callback RCPI/RSNI float math & invalid discard
    assert res["cbRc1"] == 0
    assert res["sumAfterNotify"]["count"] == 2
    by_sta = {e["sta"]: e for e in res["sumAfterNotify"]["entries"]}
    assert by_sta["aa:bb:cc:00:00:01"]["rssi_dbm"] == -62.5 and by_sta["aa:bb:cc:00:00:01"]["snr_db"] == 28.0
    assert by_sta["aa:bb:cc:00:00:02"]["rssi_dbm"] == -59.5 and by_sta["aa:bb:cc:00:00:02"]["snr_db"] is None

    # No-usteer mode: RAM-only bss_mgmt_enable({beacon_report: true}) called once!
    bme_no_usteer = [c for c in res["noUsteerCalls"] if c["fn"] == "bss_mgmt_enable"]
    assert len(bme_no_usteer) == 1 and bme_no_usteer[0]["params"] == {"beacon_report": True}

    # Bounded cache: max 64 entries (oldest 11 evicted), expires after 600s TTL
    assert res["sumCap"]["count"] == 64
    assert min(e["ts"] for e in res["sumCap"]["entries"]) == 3011
    assert res["sumExpired"]["count"] == 0

    # QSDK & 19.07 / missing ub.subscriber completely blocked
    assert res["tQsdk"]["sent"] == 0 and res["tQsdk"]["reason"] == "qsdk_unsupported"
    assert res["tNoSub"]["sent"] == 0 and res["tNoSub"]["reason"] == "ubus_subscriber_unavailable"


# ==============================================================================
# 4. Lazy-Load Zero-Overhead When OFF, QSDK Block & Daemon AFC Watchdog Hook
# ==============================================================================


def test_lazy_load_zero_overhead_when_off_and_daemon_afc_watchdog() -> None:
    now = 1_770_000_000
    base_payload = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "manual", "beacon_11k_enabled": "0"},
        "nodes": [],
        "beacon_11k": {
            "reports": [
                {"address": "aa:bb:cc:dd:ee:01", "bssid": "11:22:33:44:55:66", "op-class": 115, "channel": 36, "rep-mode": 0, "rcpi": 95, "rsni": 76}
            ]
        },
    }

    # 1. OFF -> loadfile MUST NEVER be called (0 B RAM overhead!)
    rc0, d0, err0, lf0 = _run_rrmd_cli(["simulate"], base_payload)
    assert rc0 == 0, err0
    assert lf0 == [], f"ark-rrmd-11k.uc must NOT be loaded when OFF! Loaded: {lf0}"
    assert d0["beacon_11k"] == {"enabled": False, "count": 0, "entries": []}

    # 2. ON + QSDK -> loadfile MUST NEVER be called!
    p_qsdk = json.loads(json.dumps(base_payload))
    p_qsdk["config"]["beacon_11k_enabled"] = "1"
    p_qsdk["qsdk"] = True
    rcq, dq, _, lfq = _run_rrmd_cli(["simulate"], p_qsdk)
    assert rcq == 0 and lfq == [] and dq["beacon_11k"]["enabled"] is False

    # 3. ON + mac80211 -> lazy-loads ark-rrmd-11k.uc once & parses RCPI/RSNI float report!
    p_on = json.loads(json.dumps(base_payload))
    p_on["config"]["beacon_11k_enabled"] = "1"
    rc1, d1, err1, lf1 = _run_rrmd_cli(["simulate"], p_on)
    assert rc1 == 0, err1
    assert len(lf1) == 1 and lf1[0].endswith("ark-rrmd-11k.uc")
    assert d1["beacon_11k"]["enabled"] is True and d1["beacon_11k"]["count"] == 1
    assert d1["beacon_11k"]["entries"][0]["rssi_dbm"] == -62.5
    assert d1["beacon_11k"]["entries"][0]["snr_db"] == 28.0

    # 4. Daemon loop tick: verify AFC watchdog (60s cadence, ONLY when afc.enabled=="1") + lazy-load 11k!
    def run_daemon_tick(b11_on: bool, afc_on: bool) -> dict[str, Any]:
        with tempfile.TemporaryDirectory(prefix="ark_daemon_p4_") as td:
            sf = str(Path(td) / "state.json")
            snippet = f"""
(() => {{
  const subs = [];
  const ubusMod = {{
    connect() {{
      return {{
        disconnect() {{}},
        subscriber(ncb, rcb) {{
          return {{ subscribe(o) {{ subs.push(o); return true; }}, remove() {{}} }};
        }},
        list(o) {{
          if (!o) return ["usteer", "hostapd.phy1-ap0"];
          if (o === "hostapd.phy1-ap0") return {{ rrm_beacon_req: {{ addr: 3, mode: 5, reporting_detail: 5 }} }};
          return null;
        }},
        call(o, fn, p) {{
          if (o === "usteer" && fn === "local_info") return {{ "hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5180, load: 10 }} }};
          if (o === "usteer" && fn === "remote_info") return {{}};
          if (o === "usteer" && fn === "get_clients") return {{}};
          if (o === "hostapd.phy1-ap0" && fn === "get_clients") return {{ clients: {{ "aa:bb:cc:00:00:01": {{ signal: -60, rrm: [0x42, 0] }} }} }};
          return {{}};
        }}
      }};
    }}
  }};
  let tickCb = null;
  let stopCb = null;
  const uloopMod = {{
    init() {{}},
    signal(sig, cb) {{ if (sig === "SIGTERM") stopCb = cb; }},
    timer(ms, cb) {{ if (!tickCb) tickCb = cb; return {{ cancel() {{}} }}; }},
    run() {{ if (tickCb) tickCb(); if (stopCb) stopCb(); }},
    end() {{}}
  }};
  const uciMod = {{
    cursor() {{
      return {{
        get_all(ed, sec) {{
          if (sec === "rrm") return {{ enabled: "1", channel_mode: "manual", tpc_mode: "manual", beacon_11k_enabled: {json.dumps("1" if b11_on else "0")} }};
          if (sec === "afc") return {{ enabled: {json.dumps("1" if afc_on else "0")} }};
          return {{}};
        }},
        foreach() {{}}
      }};
    }}
  }};
  const {{ vmCtx, loadLog, popenLog }} = makeUcodeContext(["daemon"], {{
    now: 1770000100,
    modules: {{ ubus: ubusMod, uloop: uloopMod, uci: uciMod }}
  }});
  const jsSrc = transpileUcode(fs.readFileSync({json.dumps(str(RRMD_PATH))}, "utf8"));
  try {{ vm.runInContext(jsSrc, vmCtx, {{ filename: {json.dumps(str(RRMD_PATH))} }}); }}
  catch (e) {{ if (!e || !Object.prototype.hasOwnProperty.call(e, "__uc_exit")) throw e; }}
  const st = JSON.parse(fs.readFileSync({json.dumps(sf)}, "utf8"));
  return {{ loadLog, popenLog, subs, st }};
}})()
"""
            return _run_node_eval(snippet, env_extra={"ARK_RRMD_STATE_FILE": sf})

    d_off = run_daemon_tick(b11_on=False, afc_on=False)
    assert d_off["loadLog"] == [], "Daemon must NOT load ark-rrmd-11k.uc when beacon_11k_enabled=0"
    assert not any("rrm-afc-watchdog" in c for c in d_off["popenLog"])
    assert d_off["st"]["beacon_11k"]["enabled"] is False

    d_on = run_daemon_tick(b11_on=True, afc_on=True)
    assert len(d_on["loadLog"]) == 1 and d_on["loadLog"][0]["path"].endswith("ark-rrmd-11k.uc")
    assert "hostapd.phy1-ap0" in d_on["subs"]
    assert any("handle_rrm rrm-afc-watchdog" in c for c in d_on["popenLog"])
    assert d_on["st"]["beacon_11k"]["enabled"] is True


# ==============================================================================
# 5. CSA EHT / Puncturing Block in ark-rrmd.uc (#73 + #76)
# ==============================================================================


def test_csa_blocked_on_eht_and_puncturing_but_kept_on_he() -> None:
    now = 1_770_000_000

    def sim_5g(htmode: str, extra_radio: dict[str, Any] | None = None, extra_cfg: dict[str, Any] | None = None) -> str:
        rad: dict[str, Any] = {
            "band": "5g",
            "uci_radio": "radio1",
            "ifname": "phy1-ap0",
            "channel": 36,
            "width": 80,
            "htmode": htmode,
            "txpower": 20,
            "survey": {"36": {"u_ext": 0.85, "noise_dbm": -90}, "149": {"u_ext": 0.0, "noise_dbm": -95}},
        }
        if extra_radio:
            rad.update(extra_radio)
        cfg = {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR"}
        if extra_cfg:
            cfg.update(extra_cfg)
        payload = {
            "now": now,
            "force": True,
            "config": cfg,
            "nodes": [{"node_id": "m", "hostname": "AP-M", "role": "master", "ip": "192.168.1.1", "radios": [rad]}],
        }
        rc, res, err, _ = _run_rrmd_cli(["simulate"], payload)
        assert rc == 0, err
        ch = res["changes"][0]
        assert ch["new_channel"] == 149 and ch["new_width"] == 80
        return ch["method"]

    # Wi-Fi 6 HE80 without puncturing -> CSA still allowed!
    assert sim_5g("HE80") == "csa"
    assert sim_5g("HE80", {"hostapd_options": ["punct_acs_threshold=0"]}) == "csa"

    # Wi-Fi 7 EHT80 / EHT160 / EHT320 -> CSA MUST BE BLOCKED (forces reload!)
    assert sim_5g("EHT80") == "reload"

    # Puncturing active via field, hostapd_options, bitmap, or global config -> CSA MUST BE BLOCKED!
    assert sim_5g("HE80", {"punct_acs_threshold": 75}) == "reload"
    assert sim_5g("HE80", {"punct_bitmap": 8}) == "reload"
    assert sim_5g("HE80", {"hostapd_options": ["foo=1", "punct_acs_threshold=75"]}) == "reload"
    assert sim_5g("HE80", {"hostapd_options": ["punct_bitmap=0x8"]}) == "reload"
    assert sim_5g("HE80", extra_cfg={"punct_acs_threshold": "75"}) == "reload"


# ==============================================================================
# 6. Audit #101 Regressions: Satellite/AP Role Detection, Daemon/CLI SF Merge,
#    11k Transient Reload Recovery + Unsubscribe, and Roam-Rebind Heap Pruning
# ==============================================================================


def test_rev101_satellite_role_daemon_state_merge_and_11k_reload_recovery() -> None:
    # 1. [HIGH-1] + [MEDIUM-1] + [LOW-4b]: Satellite/AP role detection (main.network_mode=ap, general.role=hub,
    #    dhcp.lan.ignore=1 + lan.gateway/proto=dhcp), default channel_mode=local_auto, strict abtm,
    #    and daemon SF merge after external CLI apply!
    with tempfile.TemporaryDirectory(prefix="ark_rev101_rrm_") as td:
        sf = str(Path(td) / "state.json")
        snippet = f"""
(() => {{
  function runDaemonScenario(uciData, preDisk, midApplyDisk, hostapdSig) {{
    let nowVal = 1770001000;
    let tickCount = 0;
    let tickCb = null;
    let stopCb = null;
    const btmSent = [];

    const ubusMod = {{
      connect() {{
        return {{
          disconnect() {{}},
          subscriber() {{ return {{ subscribe() {{ return true; }}, remove() {{}} }}; }},
          list(o) {{
            if (o === "hostapd.wlan1") return hostapdSig || {{}};
            return [];
          }},
          call(o, fn, p) {{
            if (o === "usteer" && fn === "local_info") return {{ "hostapd.wlan1": {{ ssid: "Casa", freq: 5180, load: 80 }} }};
            if (o === "usteer" && fn === "remote_info") return {{ "192.168.1.1#hostapd.wlan1": {{ ssid: "Casa", bssid: "aa:bb:cc:00:00:10", freq: 5220, load: 10 }} }};
            if (o === "usteer" && fn === "get_clients") return {{
              "aa:bb:cc:dd:ee:01": {{ "192.168.1.1#hostapd.wlan1": {{ signal: -60 }} }},
              "aa:bb:cc:dd:ee:02": {{}},
              "aa:bb:cc:dd:ee:03": {{}}
            }};
            if (o === "hostapd.wlan1" && fn === "get_clients") return {{
              clients: {{
                "aa:bb:cc:dd:ee:01": {{ signal: -70, extended_capabilities: [0, 0, 8] }},
                "aa:bb:cc:dd:ee:02": {{ signal: -50, extended_capabilities: [0, 0, 8] }},
                "aa:bb:cc:dd:ee:03": {{ signal: -52, extended_capabilities: [0, 0, 8] }}
              }}
            }};
            if (o === "hostapd.wlan1" && fn === "bss_transition_request") btmSent.push(p);
            return {{}};
          }}
        }};
      }}
    }};
    const uloopMod = {{
      init() {{}},
      signal(sig, cb) {{ if (sig === "SIGTERM") stopCb = cb; }},
      timer(ms, cb) {{ if (!tickCb) tickCb = cb; return {{ cancel() {{}} }}; }},
      run() {{
        if (preDisk) fs.writeFileSync({json.dumps(sf)}, JSON.stringify(preDisk));
        tickCount++; tickCb();
        if (midApplyDisk) fs.writeFileSync({json.dumps(sf)}, JSON.stringify(midApplyDisk));
        nowVal += 35;
        tickCount++; tickCb();
        stopCb();
      }},
      end() {{}}
    }};
    const uciMod = {{
      cursor() {{
        return {{
          get_all(pkg, sec) {{ return (uciData[pkg] && uciData[pkg][sec]) || null; }},
          get(pkg, sec, opt) {{ return (uciData[pkg] && uciData[pkg][sec] && uciData[pkg][sec][opt]) ?? null; }},
          foreach() {{}}
        }};
      }}
    }};
    const ctxWrap = makeUcodeContext(["daemon"], {{
      modules: {{ ubus: ubusMod, uloop: uloopMod, uci: uciMod }}
    }});
    ctxWrap.vmCtx.time = () => nowVal;
    const jsSrc = transpileUcode(fs.readFileSync({json.dumps(str(RRMD_PATH))}, "utf8"));
    try {{ vm.runInContext(jsSrc, ctxWrap.vmCtx, {{ filename: {json.dumps(str(RRMD_PATH))} }}); }}
    catch (e) {{ if (!e || !Object.prototype.hasOwnProperty.call(e, "__uc_exit")) throw e; }}
    const finalDisk = JSON.parse(fs.readFileSync({json.dumps(sf)}, "utf8"));
    return {{ popenLog: ctxWrap.popenLog, finalDisk, btmSent }};
  }}

  // A. Real Cudy 73.10 Satellite config: main.network_mode='ap', NO mesh.role, NO rrm.channel_mode
  const satAp = runDaemonScenario({{
    equipe_dashboard: {{ main: {{ network_mode: "ap" }}, rrm: {{ enabled: "1", tpc_mode: "auto_tpc" }} }}
  }});

  // B. Satellite via general.role='hub'
  const satHub = runDaemonScenario({{
    equipe_dashboard: {{ general: {{ role: "hub" }}, rrm: {{ enabled: "1" }} }}
  }});

  // C. Satellite via fallback dhcp.lan.ignore='1' + network.lan.gateway='192.168.73.1'
  const satDhcp = runDaemonScenario({{
    equipe_dashboard: {{ rrm: {{ enabled: "1" }} }},
    dhcp: {{ lan: {{ ignore: "1" }} }},
    network: {{ lan: {{ proto: "static", gateway: "192.168.73.1" }} }}
  }});

  // D. Master router: CLI apply writes last_applied_ts=1770001010 & tpc_history mid-flight -> daemon tick 2 MUST preserve them!
  //    Also verifies [LOW-4b]: hostapd 21.02 legacy bss_mgmt_enable WITHOUT bss_transition_request does NOT send BTM!
  const masterMerge = runDaemonScenario(
    {{ equipe_dashboard: {{ main: {{ network_mode: "router" }}, general: {{ role: "master" }}, rrm: {{ enabled: "1", channel_mode: "manual", tpc_mode: "manual" }} }} }},
    {{ last_applied_ts: 100, btm_sent: 0 }},
    {{
      last_applied_ts: 1770001010,
      last_plan_epoch: 1770001010,
      last_changes: [{{ node_id: "master", uci_radio: "radio0", method: "live_tx" }}],
      tpc_history: {{ "master:radio0": {{ last_reduce_ts: 1770001010, prev_tx: 20, new_tx: 18 }} }}
    }},
    {{ bss_mgmt_enable: {{ bss_transition: 7 }} }} // NO bss_transition_request method!
  );

  return {{ satAp, satHub, satDhcp, masterMerge }};
}})()
"""
        res = _run_node_eval(snippet, env_extra={"ARK_RRMD_STATE_FILE": sf})

        # All 3 real Satellite configurations detected as role="secondary" & channel_mode="local_auto", sending heartbeat!
        for key in ("satAp", "satHub", "satDhcp"):
            sc = res[key]
            assert sc["finalDisk"]["role"] == "secondary", f"{key} failed role detection: {sc['finalDisk']}"
            assert sc["finalDisk"]["channel_mode"] == "local_auto"
            assert any("ark_cluster_send_heartbeat" in c for c in sc["popenLog"]), f"{key} did not send heartbeat!"
            assert not any("collect_local_telemetry" in c for c in sc["popenLog"]), f"{key} must NOT run Master TPC/DSATUR!"

        # Master merged external CLI apply state instead of clobbering it on the next 15s tick + [LOW-4b] strict abtm!
        mm = res["masterMerge"]
        assert mm["finalDisk"]["role"] == "master"
        assert mm["finalDisk"]["last_applied_ts"] == 1770001010
        assert mm["finalDisk"]["last_plan_epoch"] == 1770001010
        assert mm["finalDisk"]["tpc_history"]["master:radio0"]["new_tx"] == 18
        assert len(mm["finalDisk"]["last_changes"]) == 1
        assert mm["btmSent"] == [], "[LOW-4b] Must NOT call bss_transition_request when ubus method is absent!"

    # 2. [MEDIUM-2] + [LOW-3]: ark-rrmd-11k.uc transient reload/CAC recovery, explicit unsubscribe & >=3-AP peer rotation!
    snippet_11k = f"""
(() => {{
  const {{ vmCtx }} = makeUcodeContext([]);
  const m = vmCtx.loadfile({json.dumps(str(MOD11K_PATH))}, {{ raw_mode: true }})();
  const events = [];
  let hostapdReady = false;

  const ub = {{
    subscriber(ncb, rcb) {{
      return {{
        subscribe(o) {{ events.push("SUB:" + o); return true; }},
        unsubscribe(o) {{ events.push("UNSUB:" + o); return true; }},
        remove() {{ events.push("REMOVE"); }}
      }};
    }},
    list(o) {{
      if (o === "hostapd.phy1-ap0") {{
        if (!hostapdReady) return null; // Transient DFS CAC / wifi reload!
        return {{ rrm_beacon_req: {{ addr: 3, mode: 5 }} }};
      }}
      if (o === "hostapd.phy0-guest") return {{ rrm_beacon_req: {{ addr: 3, mode: 5 }} }};
      return null;
    }},
    call(o, fn, p) {{
      if (fn === "rrm_beacon_req") events.push("REQ:" + p.channel);
      return {{}};
    }}
  }};

  const ri3 = {{
    "192.168.1.2#hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5500 }}, // ch 100
    "192.168.1.3#hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5745 }}  // ch 149
  }};
  const getCli = () => ({{ clients: {{ "aa:bb:cc:00:00:01": {{ rrm: [0x42, 0] }} }} }});

  // Tick 1: phy1-ap0 is mid-CAC (ub.list returns null), phy0-guest is ready
  const t1 = m.tick({{
    ub, now: 1000, mbps: 0.5,
    local_info: {{ "hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5180 }}, "hostapd.phy0-guest": {{ ssid: "Guest", freq: 2412 }} }},
    remote_info: ri3, get_clients: getCli
  }});

  // Tick 2: phy1-ap0 finishes CAC (hostapdReady=true), phy0-guest removed -> must UNSUB phy0-guest and SUB phy1-ap0!
  hostapdReady = true;
  const t2 = m.tick({{
    ub, now: 1070, mbps: 0.5,
    local_info: {{ "hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5180 }} }},
    remote_info: ri3, get_clients: getCli
  }});

  // Tick 3: +70s -> must rotate to the 2nd remote peer channel on 5G (100 vs 149)!
  const t3 = m.tick({{
    ub, now: 1140, mbps: 0.5,
    local_info: {{ "hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5180 }} }},
    remote_info: ri3, get_clients: getCli
  }});

  return {{ events, t1, t2, t3 }};
}})()
"""
    r11 = _run_node_eval(snippet_11k)
    assert "SUB:hostapd.phy0-guest" in r11["events"]
    assert "UNSUB:hostapd.phy0-guest" in r11["events"], "[LOW-3] Must call unsubscribe when VAP leaves local_info"
    assert "SUB:hostapd.phy1-ap0" in r11["events"], "[MEDIUM-2] Must NOT permanently negative-cache transient null ub.list during CAC/reload"
    ch_t2 = r11["t2"]["requests"][0]["req"]["channel"]
    ch_t3 = r11["t3"]["requests"][0]["req"]["channel"]
    assert {ch_t2, ch_t3} == {100, 149}, f"[LOW-3] Expected peer rotation across {{100, 149}}, got {ch_t2}, {ch_t3}"


def test_rev101_roam_rebind_heap_pruning_and_56only_peer() -> None:
    rebind_path = REPO_ROOT / "root" / "usr" / "lib" / "ark" / "ark-roam-rebind.uc"
    snippet = f"""
(() => {{
  // 1. Run built-in selftest (now 7/7 including heap_prune_and_56only_peer!)
  const stCtx = makeUcodeContext(["selftest"]);
  const src = transpileUcode(fs.readFileSync({json.dumps(str(rebind_path))}, "utf8"));
  try {{ vm.runInContext(src, stCtx.vmCtx, {{ filename: {json.dumps(str(rebind_path))} }}); }}
  catch (e) {{ if (!e || !Object.prototype.hasOwnProperty.call(e, "__uc_exit")) throw e; }}
  const selftestOut = JSON.parse(stCtx.getStdout().trim());

  // 2. Simulate 40 rotating private-MAC STAs connecting & disconnecting + peer disabling 2.4G while keeping 5G online!
  const simSnippet = src.replace(/let action = ARGV\\[0\\][\\s\\S]*$/, `
    load_state("rot");
    const li = {{ "hostapd.phy0-ap0": {{ ssid: "Casa", freq: 2412 }}, "hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5180 }} }};
    const rh = {{ "192.168.73.1": {{ id: 101 }} }};
    const riBoth = {{
      "192.168.73.1#hostapd.phy0-ap0": {{ ssid: "Casa", freq: 2462, bssid: "aa:bb:cc:00:00:01" }},
      "192.168.73.1#hostapd.phy1-ap0": {{ ssid: "Casa", freq: 5220, bssid: "aa:bb:cc:00:00:02", rrm_nr: ["aa:bb:cc:00:00:02", "Casa", "aabbcc0000028f000000732c09"] }}
    }};
    for (let i = 0; i < 40; i++) {{
      const mac = "02:00:00:00:00:" + i.toString(16).padStart(2, "0");
      const gc = {{}}; gc[mac] = {{ "hostapd.phy0-ap0": {{ connected: true, signal: -78 }}, "192.168.73.1#hostapd.phy0-ap0": {{ connected: false, signal: -58 }} }};
      const h = {{ "phy0-ap0": {{ clients: {{}} }}, "phy1-ap0": {{ clients: {{}} }} }};
      h["phy0-ap0"].clients[mac] = {{ signal: -78, ht: true, bytes: {{ rx: 50, tx: 50 }}, packets: {{ rx: 1, tx: 1 }} }};
      run_tick(2000 + i * 3, {{
        now: 2000 + i * 3, uptime: 600, boot_id: "rot", qsdk: false, mutation_lock: false,
        config: {{ iot_rebind_enabled: "1", local_mode: "0" }}, roaming: {{ profile: "residential" }},
        usteer: {{ get_config: {{ local_mode: false }}, local_info: li, remote_hosts: rh, remote_info: riBoth, get_clients: gc, connected_clients: {{}} }},
        hostapd: h, hostapd_btm: {{ "phy0-ap0": true, "phy1-ap0": true }}, sysfs: {{}}, fdb: [], nl80211: {{}}
      }});
    }}
    // Tick after all 40 STAs disconnect AND peer turns OFF 2.4G (keeping ONLY 5G active) while 1 sticky 5G STA needs steering!
    const ri5Only = {{ "192.168.73.1#hostapd.phy1-ap0": riBoth["192.168.73.1#hostapd.phy1-ap0"] }};
    const sMac = "de:ad:be:ef:99:01";
    const sGc = {{}}; sGc[sMac] = {{ "hostapd.phy1-ap0": {{ connected: true, signal: -84 }}, "192.168.73.1#hostapd.phy1-ap0": {{ connected: false, signal: -64 }} }};
    const sH = {{ "phy0-ap0": {{ clients: {{}} }}, "phy1-ap0": {{ clients: {{}} }} }};
    sH["phy1-ap0"].clients[sMac] = {{ signal: -84, extended_capabilities: [0, 0, 8], bytes: {{ rx: 100, tx: 100 }}, packets: {{ rx: 2, tx: 2 }} }};
    mock_actions = [];
    for (let k = 0; k < 3; k++) {{
      run_tick(2200 + k * 3, {{
        now: 2200 + k * 3, uptime: 800, boot_id: "rot", qsdk: false, mutation_lock: false,
        config: {{ iot_rebind_enabled: "1", local_mode: "0" }}, roaming: {{ profile: "residential" }},
        usteer: {{ get_config: {{ local_mode: false }}, local_info: li, remote_hosts: rh, remote_info: ri5Only, get_clients: sGc, connected_clients: {{}} }},
        hostapd: sH, hostapd_btm: {{ "phy1-ap0": true }}, sysfs: {{}}, fdb: [], nl80211: {{}}
      }});
    }}
    globalThis.__simResult = {{
      tpKeys: keys(traffic_prev),
      saKeys: keys(scen_a_hits),
      peerState: state.peers["192.168.73.1"].state,
      actions: mock_actions
    }};
  `);
  const simCtx = makeUcodeContext([]);
  vm.runInContext(simSnippet, simCtx.vmCtx, {{ filename: "sim-rebind.uc" }});
  return {{ selftestOut, sim: simCtx.vmCtx.__simResult }};
}})()
"""
    with tempfile.TemporaryDirectory(prefix="ark_rev101_rebind_") as td:
        res = _run_node_eval(
            snippet,
            env_extra={
                "ARK_ROOT": str(Path(td) / "root"),
                "ARK_REBIND_STATE_DIR": str(Path(td) / "rebind_state"),
            },
        )
        assert res["selftestOut"]["ok"] is True
        assert res["selftestOut"]["passed"] == res["selftestOut"]["total"] == 7
        # All 40 disconnected private-MAC STAs pruned -> ONLY the 1 currently connected 5G STA remains in traffic_prev, 0 in scen_a_hits!
        assert res["sim"]["tpKeys"] == ["de:ad:be:ef:99:01@phy1-ap0"]
        assert res["sim"]["saKeys"] == []
        # Peer with 2.4G turned off and 5G active stays ONLINE and steers the sticky 5G client via BTM!
        assert res["sim"]["peerState"] == "ONLINE"
        assert len(res["sim"]["actions"]) == 1
        assert res["sim"]["actions"][0]["method"] == "bss_transition_request"



def test_layer_b_apple_rcpi_quirk_and_sticky_soft_btm_flow_aware() -> None:
    """Layer B TDD: Apple RCPI quirk (rsni==0), Sticky Soft BTM flow-aware veto, 11k cache fusion, and exponential backoff."""
    btm_path = REPO_ROOT / "root" / "usr" / "lib" / "ark" / "ark-rrmd-btm.uc"
    assert btm_path.is_file(), "ark-rrmd-btm.uc must exist"
    assert stat.S_IMODE(btm_path.stat().st_mode) == 0o755, "ark-rrmd-btm.uc must be chmod 0755"
    assert btm_path.stat().st_size < 6_000, f"ark-rrmd-btm.uc too large: {btm_path.stat().st_size} B"
    bssid_peer = "80:af:ca:7f:55:b1"
    sta_mac = "aa:bb:cc:4f:b1:2b"
    base_payload = {
        "now": 5000,
        "config": {"channel_mode": "manual", "tpc_mode": "manual", "roaming_profile": "residential", "beacon_11k_enabled": "1"},
        "nodes": [],
        "hostapd_btm": {"phy1-ap1": True},
        "beacon_11k": {
            "reports": [
                {"address": sta_mac, "bssid": bssid_peer, "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 198, "rsni": 0},  # Apple -58 dBm!
                {"address": sta_mac, "bssid": "11:22:33:44:55:66", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 221, "rsni": 0},  # Apple -35 dBm!
            ]
        },
        "btm": {
            "local_bss": [{
                "ifname": "phy1-ap1",
                "ssid": "Casa_Ark_6G",
                "band": "5g",
                "u_busy_pct": 2.0,  # Low utilization (2%!) — old Airtime BTM (>65%) NEVER fired!
                "clients": [{
                    "mac": sta_mac,
                    "signal": -74,
                    "btm": True,
                    "active_flow": True,  # Active gaming/VoIP burst -> MUST veto!
                    "sticky_sec": 35,
                    "peers": [{"bssid": bssid_peer, "ssid": "Casa_Ark_6G", "band": "5g", "channel": 149, "rssi_dbm": None, "u_busy_pct": 3.0}],
                }],
            }],
            "beacon_11k": {"entries": [{"sta": sta_mac, "bssid": bssid_peer, "rssi_dbm": -58.0, "ts": 4990}]},
        },
    }
    rc_v, res_veto, err_v, _ = _run_rrmd_cli(["simulate"], base_payload)
    assert rc_v == 0 and res_veto["ok"] is True, err_v
    # 1. Verify Apple RCPI quirk decoded 198 -> -58.0 dBm and 221 -> -35.0 dBm with snr_db=None
    entries = {e["bssid"]: e for e in res_veto["beacon_11k"]["entries"]}
    assert entries[bssid_peer]["rssi_dbm"] == -58.0 and entries[bssid_peer]["snr_db"] is None
    assert entries["11:22:33:44:55:66"]["rssi_dbm"] == -35.0 and entries["11:22:33:44:55:66"]["snr_db"] is None
    # 2. Active flow/VoIP veto blocks Soft BTM completely
    assert res_veto["btm_actions"] == [], f"active_flow=True must veto Soft BTM: {res_veto['btm_actions']}"

    # 3. Once idle (active_flow=False), Sticky Soft BTM fires via 11k cache with zero kick + 120s backoff
    base_payload["btm"]["local_bss"][0]["clients"][0]["active_flow"] = False
    rc_f, res_fire, err_f, _ = _run_rrmd_cli(["simulate"], base_payload)
    assert rc_f == 0, err_f
    assert len(res_fire["btm_actions"]) == 1, f"Expected 1 sticky Soft BTM: {res_fire['btm_actions']}"
    act = res_fire["btm_actions"][0]
    assert act["reason"] == "sticky_soft_btm"
    assert act["disassociation_imminent"] is False and act["kick"] is False
    assert act["backoff_sec"] == 120
    assert act["target_bssid"] == bssid_peer
    assert len(act["neighbors"][0]) == 26

    # 4. Repeating after cooldown (5000 + 130) escalates exponential backoff 120 -> 300s
    base_payload["now"] = 5130
    base_payload["btm"]["beacon_11k"]["entries"][0]["ts"] = 5120
    base_payload["state"] = {"bsnt": {f"{sta_mac}@phy1-ap1": 5000}, "bbf": {f"{sta_mac}@phy1-ap1": 0}, "bcd": {sta_mac: 5120}}
    rc_b, res_bo, err_b, _ = _run_rrmd_cli(["simulate"], base_payload)
    assert rc_b == 0, err_b
    assert len(res_bo["btm_actions"]) == 1
    assert res_bo["btm_actions"][0]["backoff_sec"] == 300
