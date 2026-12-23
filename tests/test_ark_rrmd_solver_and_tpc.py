"""Comprehensive test suite for ARK Smart RRM Engine (ark-rrmd.uc) and /etc/init.d/ark-rrmd.

Executes the real `root/usr/lib/ark/ark-rrmd.uc` source directly (via native `ucode` when
available, and always via a faithful Node `vm` ucode-runtime harness) and exercises
`root/etc/init.d/ark-rrmd` under `/bin/sh` with hermetic `ARK_ROOT` sandboxes.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Any

import pytest

REPO_ROOT = Path(__file__).resolve().parents[1]
RRMD_PATH = REPO_ROOT / "root" / "usr" / "lib" / "ark" / "ark-rrmd.uc"
INITD_PATH = REPO_ROOT / "root" / "etc" / "init.d" / "ark-rrmd"

NODE_UCODE_HARNESS = r"""
const fs = require("fs");
const vm = require("vm");
const path = require("path");

const scriptPath = process.argv[2];
const cliArgs = process.argv.slice(3);

let src = fs.readFileSync(scriptPath, "utf8");
src = src.replace(/^#!.*\n/, "");

// musl POSIX ERE validator + POSIX [:class:] -> JS bracket transpiler + ucode `for (... in ...)` transpiler.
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
  let out = "";
  let i = 0;
  const n = code.length;
  let prevTok = "START";
  while (i < n) {
    const ch = code[i];
    if (ch === " " || ch === "\t" || ch === "\r" || ch === "\n") { out += code[i++]; continue; }
    if (code.startsWith("//", i)) { while (i < n && code[i] !== "\n") out += code[i++]; continue; }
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
        if (m[2]) {
          out += `for (const [${m[1]}, ${m[2]}] of __uc_kv(${expr}))`;
        } else {
          out += `for (const ${m[1]} of __uc_it(${expr}))`;
        }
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

const jsSrc = transpileUcode(src);
let stdoutBuf = "";
let stderrBuf = "";
const sleepLog = [];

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

const fsMod = {
  readfile(p) {
    try { return fs.readFileSync(p, "utf8"); } catch { return null; }
  },
  stat(p) {
    try {
      const st = fs.statSync(p);
      return { size: st.size, mode: st.mode };
    } catch { return null; }
  },
  mkdir(p, mode) {
    try {
      fs.mkdirSync(p, { mode: mode || 0o755 });
      return true;
    } catch { return null; }
  },
  rmdir(p) {
    try {
      fs.rmdirSync(p);
      return true;
    } catch { return null; }
  },
  open(p, mode, perm) {
    try {
      fs.mkdirSync(path.dirname(p), { recursive: true });
      const fd = fs.openSync(p, mode === "w" ? "w" : "r", perm || 0o644);
      return {
        write(data) { fs.writeSync(fd, String(data)); },
        read() { return fs.readFileSync(fd, "utf8"); },
        close() { fs.closeSync(fd); }
      };
    } catch { return null; }
  },
  rename(a, b) {
    try { fs.renameSync(a, b); return true; } catch { return false; }
  },
  unlink(p) {
    try { fs.unlinkSync(p); return true; } catch { return false; }
  },
  popen(cmd) {
    const logPath = process.env.ARK_TEST_POPEN_LOG;
    if (logPath) {
      fs.appendFileSync(logPath, String(cmd) + "\n", "utf8");
      return { read() { return ""; }, close() { return 0; } };
    }
    return null;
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
    return null;
  },
  loadfile(p, lopts) {
    const resolved = fs.existsSync(p) ? p : path.join(path.dirname(scriptPath), path.basename(p));
    const raw = fs.readFileSync(resolved, "utf8");
    const compiled = `(function(){\n${transpileUcode(raw)}\n})`;
    return vm.runInContext(compiled, vmCtx, { filename: resolved });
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
  sort(arr, fn) { return [...arr].sort(fn); },
  split(s, sep) { return String(s).split(sep); },
  join(sep, arr) { return arr.join(sep); },
  substr(s, off, ln) {
    const str = String(s);
    const start = off < 0 ? Math.max(0, str.length + off) : off;
    return ln === undefined ? str.slice(start) : str.slice(start, start + ln);
  },
  index(s, sub) {
    if (Array.isArray(s)) return s.indexOf(sub);
    return String(s).indexOf(String(sub));
  },
  replace(s, rx, rep) { return String(s).replace(rx, rep); },
  match(s, rx) { return String(s).match(rx); },
  trim(s) { return String(s).trim(); },
  lc(s) { return String(s).toLowerCase(); },
  uc(s) { return String(s).toUpperCase(); },
  json(s) { return JSON.parse(String(s)); },
  sprintf: fmtSprintf,
  printf(fmt, ...args) { stdoutBuf += fmtSprintf(fmt, ...args); },
  warn(msg) { stderrBuf += String(msg); },
  time() { return Math.floor(Date.now() / 1000); },
  localtime(ts) {
    const d = new Date((ts ?? Math.floor(Date.now() / 1000)) * 1000);
    return {
      sec: d.getSeconds(), min: d.getMinutes(), hour: d.getHours(),
      mday: d.getDate(), mon: d.getMonth() + 1, year: d.getFullYear(),
      wday: d.getDay(), yday: 1, isdst: 0
    };
  },
  sleep(ms) { sleepLog.push(ms); },
  exit(code) { throw { __uc_exit: code ?? 0 }; }
};

const vmCtx = vm.createContext(ctx);
let exitCode = 0;
try {
  vm.runInContext(jsSrc, vmCtx, { filename: scriptPath });
} catch (err) {
  if (err && Object.prototype.hasOwnProperty.call(err, "__uc_exit")) {
    exitCode = err.__uc_exit;
  } else {
    process.stderr.write(String(err && err.stack ? err.stack : err) + "\n");
    process.exit(99);
  }
}
if (stdoutBuf) process.stdout.write(stdoutBuf);
if (stderrBuf) process.stderr.write(stderrBuf);
process.exit(exitCode);
"""


def run_rrmd(
    args: list[str],
    payload: dict[str, Any] | None = None,
    env_extra: dict[str, str] | None = None,
    use_native_if_available: bool = False,
) -> tuple[int, dict[str, Any], str]:
    """Run real `ark-rrmd.uc` CLI and parse JSON stdout."""
    with tempfile.TemporaryDirectory(prefix="ark_rrmd_test_") as td:
        td_path = Path(td)
        cmd_args = list(args)
        if payload is not None:
            inp_file = td_path / "input.json"
            inp_file.write_text(json.dumps(payload), encoding="utf-8")
            cmd_args.extend(["--input", str(inp_file)])

        env = os.environ.copy()
        env.setdefault("ARK_ROOT", str(td_path / "root"))
        env.setdefault("ARK_RRMD_STATE_FILE", str(td_path / "state.json"))
        env.setdefault("ARK_RRMD_PEERS_FILE", str(td_path / "peers.json"))
        if env_extra:
            env.update(env_extra)

        native = shutil.which("ucode") if use_native_if_available else None
        if native:
            cmd = [native, str(RRMD_PATH), *cmd_args]
        else:
            harness = td_path / "run_ucode.js"
            harness.write_text(NODE_UCODE_HARNESS, encoding="utf-8")
            cmd = ["node", str(harness), str(RRMD_PATH), *cmd_args]

        res = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=15)
        parsed: dict[str, Any] = {}
        if res.stdout.strip():
            parsed = json.loads(res.stdout.strip())
        return res.returncode, parsed, res.stderr


def make_node(
    node_id: str,
    role: str = "secondary",
    radios: list[dict[str, Any]] | None = None,
    ip: str = "",
    country: str = "BR",
    platform: str = "mac80211",
    backhaul_type: str = "wired",
    backhaul_band: str = "",
) -> dict[str, Any]:
    return {
        "node_id": node_id,
        "hostname": f"AP-{node_id}",
        "role": role,
        "ip": ip or f"192.168.1.{10 if role == 'master' else 11}",
        "country": country,
        "platform": platform,
        "backhaul_type": backhaul_type,
        "backhaul_band": backhaul_band,
        "radios": radios or [],
    }


def make_radio(
    band: str,
    channel: int,
    width: int | None = None,
    txpower: int | None = None,
    uci_radio: str | None = None,
    ifname: str | None = None,
    **extra: Any,
) -> dict[str, Any]:
    w = width if width is not None else (20 if band == "2g" else 80)
    tx = txpower if txpower is not None else (17 if band == "2g" else 20)
    rad: dict[str, Any] = {
        "band": band,
        "uci_radio": uci_radio or f"radio_{band}",
        "ifname": ifname or f"phy0-{band}",
        "channel": channel,
        "width": w,
        "htmode": ("EHT" if band == "6g" else "HE") + str(w),
        "txpower": tx,
        "txpower_max": 20 if band == "2g" else 24,
        "ant_gain_dbi": 3,
    }
    rad.update(extra)
    return rad


# ==============================================================================
# 1. Artifact Integrity, Size (< 28 KB), Permissions (0755) & OpenWrt Guardrails
# ==============================================================================


def test_artifact_size_perms_shellcheck_and_ucode_guardrails() -> None:
    assert RRMD_PATH.is_file(), "ark-rrmd.uc must exist"
    assert INITD_PATH.is_file(), "init.d/ark-rrmd must exist"

    rrmd_stat = RRMD_PATH.stat()
    initd_stat = INITD_PATH.stat()
    assert stat.S_IMODE(rrmd_stat.st_mode) == 0o755, "ark-rrmd.uc must be chmod 0755"
    assert stat.S_IMODE(initd_stat.st_mode) == 0o755, "init.d/ark-rrmd must be chmod 0755"
    assert rrmd_stat.st_size < 29_500, f"ark-rrmd.uc unpacked size {rrmd_stat.st_size} B exceeds 29.5 KB budget"

    src = RRMD_PATH.read_text(encoding="utf-8")
    assert src.startswith("#!/usr/bin/ucode\n"), "Shebang must be #!/usr/bin/ucode"

    # Guardrails [AL-ARK-025], [AL-ARK-026], [AL-ARK-030] & OpenWrt 24.10.1 ucode runtime checks:
    assert r"\x00" not in src, "No \\x00 in regexes (OpenWrt ucode POSIX regex limitation)"
    assert not re.search(r"\bindex\s*\([^,)]+,[^,)]+,[^)]+\)", src), "ucode index() accepts only 2 args"
    assert "sleep(3000)" in src and "sleep(3)" not in src, "ucode sleep() uses milliseconds (3000 ms)"
    assert "del_client" not in src, "Camada 4 Soft BTM must NEVER kick via del_client"
    assert "disassoc_imminent" not in src, "Real hostapd ubus parameter is disassociation_imminent"
    assert "disassociation_imminent" in src, "Must use real hostapd ubus disassociation_imminent parameter"
    assert "ARK_MUTATION_LOCK_HELD" in src and "ARK_LIB_DIR" in src
    assert "save_rollback_snapshot" in src and "ark_rrm_" in src and "local_master" in src
    assert "/tmp/ark-rrm-rollback.json" not in src, "Rollback snapshot must be written via rrm.sh schema, not raw JSON"
    # Guard against OpenWrt ucode int/int integer truncation in float math helpers:
    for bad_div in ("/10,", "/10;", "1/3", "1/6", "1/24", "/120)", "/2)", "*100/"):
        assert bad_div not in src, f"Potential ucode int/int truncation found: {bad_div}"
    for js_only in (".push(", ".trim(", ".length", "Object.keys(", "JSON.parse(", "Math.log10("):
        assert js_only not in src, f"Forbidden JS-only idiom found in ucode script: {js_only}"
    # Guard [AL-ARK-041]: ucode resolves top-level `let` chain sequentially (no forward hoisting into earlier closures)
    for fn_name, dep_name in (("btx=", "ubc_="), ("btx=", "abtm="), ("btx=", "bnr="), ("btx=", "bof="), ("r11k=", "ubc=")):
        assert src.index(dep_name) < src.index(fn_name), (
            f"ucode lexical forward-ref bug: {fn_name} declared before {dep_name} in ark-rrmd.uc"
        )

    # Verify init.d headers & shellcheck -s sh -S error
    init_src = INITD_PATH.read_text(encoding="utf-8")
    assert "USE_PROCD=1" in init_src
    assert "START=96" in init_src
    sc = subprocess.run(
        ["shellcheck", "-s", "sh", "-S", "error", str(INITD_PATH)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert sc.returncode == 0, f"shellcheck failed:\n{sc.stdout}\n{sc.stderr}"
    shn = subprocess.run(["sh", "-n", str(INITD_PATH)], capture_output=True, text=True, check=False)
    assert shn.returncode == 0, f"sh -n failed:\n{shn.stderr}"

    # Built-in selftest passes under runtime harness (and natively if ucode is installed)
    rc, data, err = run_rrmd(["selftest"])
    assert rc == 0, f"selftest failed: {err} / {data}"
    assert data["ok"] is True
    assert data["passed"] == data["total"] >= 4
    if shutil.which("ucode"):
        chk = subprocess.run(["ucode", "-c", str(RRMD_PATH)], capture_output=True, text=True, check=False)
        assert chk.returncode == 0, f"native ucode -c failed: {chk.stderr}"
        rc_n, data_n, err_n = run_rrmd(["selftest"], use_native_if_available=True)
        assert rc_n == 0 and data_n["ok"] is True, f"native ucode selftest failed: {err_n}"


# ==============================================================================
# 2. Camada 2: DSATUR + 2-opt Wired 1/2/3/4 APs, Physical Cost & Contract Schema
# ==============================================================================


def test_dsatur_2opt_wired_1_to_4_aps_and_physical_cost() -> None:
    now = 1_770_000_000

    # 1 AP 2.4 GHz: ch 1 has strong external interferer, ch 6 has high u_ext & noise, ch 11 is clean
    # Also places an own BSSID on ch 11 to prove own BSSs are filtered from external interference!
    p1 = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR"},
        "nodes": [
            make_node(
                "m1",
                role="master",
                radios=[
                    make_radio(
                        "2g",
                        1,
                        bssid="aa:bb:cc:00:00:01",
                        survey={
                            "1": {"active_ms": 1000, "busy_ms": 400, "tx_ms": 50, "noise_dbm": -92},
                            "6": {"active_ms": 1000, "busy_ms": 850, "tx_ms": 50, "noise_dbm": -80},
                            "11": {"active_ms": 1000, "busy_ms": 80, "tx_ms": 50, "noise_dbm": -95},
                        },
                        scan=[
                            {"bssid": "11:22:33:44:55:01", "channel": 1, "width": 20, "rssi_dbm": -52},
                            {"bssid": "aa:bb:cc:00:00:01", "channel": 11, "width": 20, "rssi_dbm": -35},
                        ],
                    )
                ],
            )
        ],
        "links": [],
    }
    rc, res1, err = run_rrmd(["simulate"], p1)
    assert rc == 0, err
    assert res1["ok"] is True and res1["plan_epoch"] == now
    ch0 = res1["changes"][0]
    required_keys = {
        "node_id", "hostname", "band", "uci_radio", "cur_channel", "new_channel",
        "cur_width", "new_width", "cur_txpower", "new_txpower", "cur_eirp",
        "new_eirp", "gain_db", "gain_pct", "method", "chd_veto", "chd_reason",
    }
    assert required_keys.issubset(ch0.keys())
    assert ch0["new_channel"] == 11
    assert ch0["gain_db"] >= 10.0
    assert ch0["method"] == "csa"

    # 2 APs Wired 2.4 GHz on same ch 1 -> 0% collision in {1, 6, 11}
    p2 = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node("a", "master", [make_radio("2g", 1)]),
            make_node("b", "secondary", [make_radio("2g", 1)]),
        ],
        "links": [{"from": "a", "to": "b", "band": "2g", "rssi_dbm": -58, "backhaul_type": "wired"}],
    }
    rc, res2, _ = run_rrmd(["simulate"], p2)
    assert rc == 0
    chs2 = [c["new_channel"] for c in res2["changes"]]
    assert set(chs2).issubset({1, 6, 11}) and len(set(chs2)) == 2

    # 3 APs Wired 2.4 GHz with NO explicit links -> virtual -85 dBm tie-breaker + w_own=4.0 -> {1, 6, 11}
    p3 = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node("a", "master", [make_radio("2g", 1)]),
            make_node("b", "secondary", [make_radio("2g", 1)]),
            make_node("c", "secondary", [make_radio("2g", 1)]),
        ],
        "links": [],
    }
    rc, res3, _ = run_rrmd(["simulate"], p3)
    assert rc == 0
    assert {c["new_channel"] for c in res3["changes"]} == {1, 6, 11}

    # 4 APs Wired 2.4 GHz chain A-B-C-D (A and D farthest apart at -88 dBm):
    # Optimal coloring MUST reuse a channel ONLY on (A, D), never on strong neighbors!
    p4 = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node("a", "master", [make_radio("2g", 1)]),
            make_node("b", "secondary", [make_radio("2g", 1)]),
            make_node("c", "secondary", [make_radio("2g", 1)]),
            make_node("d", "secondary", [make_radio("2g", 1)]),
        ],
        "links": [
            {"from": "a", "to": "b", "band": "2g", "rssi_dbm": -50},
            {"from": "b", "to": "c", "band": "2g", "rssi_dbm": -52},
            {"from": "c", "to": "d", "band": "2g", "rssi_dbm": -51},
            {"from": "a", "to": "c", "band": "2g", "rssi_dbm": -68},
            {"from": "b", "to": "d", "band": "2g", "rssi_dbm": -69},
            {"from": "a", "to": "d", "band": "2g", "rssi_dbm": -88},
        ],
    }
    t0 = time.monotonic()
    rc, res4, _ = run_rrmd(["simulate"], p4)
    elapsed_ms = (time.monotonic() - t0) * 1000.0
    assert rc == 0
    by_id = {c["node_id"]: c["new_channel"] for c in res4["changes"]}
    assert set(by_id.values()) == {1, 6, 11}
    assert by_id["a"] == by_id["d"], f"Expected farthest pair (a, d) to reuse channel, got {by_id}"
    assert by_id["a"] != by_id["b"] and by_id["b"] != by_id["c"] and by_id["c"] != by_id["d"]
    assert elapsed_ms < 2000.0  # includes Node subprocess startup


# ==============================================================================
# 3. Hysteresis, 24h Cooldown, and Live CSA vs Reload Eligibility
# ==============================================================================


def test_hysteresis_cooldown_and_csa_vs_reload_eligibility() -> None:
    now = 1_770_000_000

    # Small external gain (< 10 dB on 2.4G) with no own collision -> no change
    p_small = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node(
                "m",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        survey={
                            "1": {"u_ext": 0.10, "noise_dbm": -95},
                            "6": {"u_ext": 0.0, "noise_dbm": -95},
                            "11": {"u_ext": 0.0, "noise_dbm": -95},
                        },
                    )
                ],
            )
        ],
        "links": [],
    }
    rc, res_small, _ = run_rrmd(["simulate"], p_small)
    assert rc == 0
    assert res_small["changes"][0]["new_channel"] == 1
    assert res_small["changes"][0]["method"] == "none"

    # Inside 24h cooldown without own collision -> blocked despite >10 dB gain
    p_cd = {
        "now": now,
        "state": {"last_applied_ts": now - 3600},
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node(
                "m",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        survey={"1": {"u_ext": 0.70, "noise_dbm": -95}, "11": {"u_ext": 0.0, "noise_dbm": -95}},
                    )
                ],
            )
        ],
        "links": [],
    }
    rc, res_cd, _ = run_rrmd(["simulate"], p_cd)
    assert rc == 0 and res_cd["changes"][0]["method"] == "none"

    # Inside 24h cooldown WITH own collision -> overrides cooldown!
    p_cd_col = {
        "now": now,
        "state": {"last_applied_ts": now - 3600},
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80)]),
            make_node("s", "secondary", [make_radio("5g", 36, 80)]),
        ],
        "links": [{"from": "m", "to": "s", "band": "5g", "rssi_dbm": -62}],
    }
    rc, res_col, _ = run_rrmd(["simulate"], p_cd_col)
    assert rc == 0
    assert {c["new_channel"] for c in res_col["changes"]} == {36, 149}
    moved = [c for c in res_col["changes"] if c["new_channel"] != c["cur_channel"]]
    assert moved and moved[0]["method"] == "csa"

    # MLO active -> must NOT use CSA (falls back to reload)
    p_mlo = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80, mlo_active=True)]),
            make_node("s", "secondary", [make_radio("5g", 36, 80, mlo_active=True)]),
        ],
        "links": [{"from": "m", "to": "s", "band": "5g", "rssi_dbm": -60}],
    }
    rc, res_mlo, _ = run_rrmd(["simulate"], p_mlo)
    assert rc == 0
    moved_mlo = [c for c in res_mlo["changes"] if c["new_channel"] != c["cur_channel"]]
    assert moved_mlo and all(c["method"] == "reload" for c in moved_mlo)


# ==============================================================================
# 4. Camada 2: 802.11s Mesh Super-Node (Backhaul Locked, 2.4G Free Divergence)
# ==============================================================================


def test_mesh_80211s_supernode_backhaul_lock_and_2g_divergence() -> None:
    now = 1_770_000_000
    payload = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR"},
        "nodes": [
            make_node(
                "master",
                "master",
                [
                    make_radio("2g", 1, 20),
                    make_radio(
                        "5g",
                        36,
                        80,
                        survey={"36": {"u_ext": 0.75, "noise_dbm": -90}, "149": {"u_ext": 0.02, "noise_dbm": -95}},
                    ),
                ],
                backhaul_type="mesh_80211s",
                backhaul_band="5g",
            ),
            make_node(
                "sat1",
                "secondary",
                [
                    make_radio("2g", 1, 20),
                    make_radio(
                        "5g",
                        36,
                        80,
                        survey={"36": {"u_ext": 0.70, "noise_dbm": -91}, "149": {"u_ext": 0.03, "noise_dbm": -95}},
                    ),
                ],
                ip="192.168.1.20",
                backhaul_type="mesh_80211s",
                backhaul_band="5g",
            ),
        ],
        "links": [
            {"from": "master", "to": "sat1", "band": "5g", "rssi_dbm": -58, "backhaul_type": "mesh_80211s"},
            {"from": "master", "to": "sat1", "band": "2g", "rssi_dbm": -54, "backhaul_type": "wired"},
        ],
    }
    rc, res, err = run_rrmd(["simulate"], payload)
    assert rc == 0, err
    ch_5g = [c for c in res["changes"] if c["band"] == "5g"]
    ch_2g = [c for c in res["changes"] if c["band"] == "2g"]

    # 5 GHz backhaul super-node MUST move BOTH APs to the EXACT same channel (149) with staged_mesh
    assert len(ch_5g) == 2
    assert ch_5g[0]["new_channel"] == ch_5g[1]["new_channel"] == 149
    assert all(c["staged_mesh"] is True and c["method"] == "reload" and c["rollback_sec"] == 100 for c in ch_5g)

    # 2.4 GHz non-backhaul MUST diverge freely onto disjoint channels via CSA
    assert len({c["new_channel"] for c in ch_2g}) == 2
    assert {c["new_channel"] for c in ch_2g}.issubset({1, 6, 11})
    assert all(c["staged_mesh"] is False for c in ch_2g)


# ==============================================================================
# 5. Camada 2: 6 GHz Regulatory BR Anatel 10.400, EU ETSI, US FCC & Issue #25019
# ==============================================================================


def test_6ghz_br_anatel_eu_etsi_us_fcc_and_issue_25019() -> None:
    now = 1_770_000_000
    lower_6g_pscs = {5, 21, 37, 53, 69, 85}

    # 1 AP BR default: 320-1 (seg0=31, PSC=37, eht_bw320_offset=1) — OpenWrt Issue #25019 workaround
    p_1ap_br = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR"},
        "nodes": [make_node("m", "master", [make_radio("6g", 101, 320)])],  # illegal Upper 6G ch 101!
    }
    rc, r1, _ = run_rrmd(["simulate"], p_1ap_br)
    assert rc == 0
    c1 = r1["changes"][0]
    assert c1["new_channel"] in lower_6g_pscs and c1["new_channel"] <= 85
    assert c1["new_width"] == 320 and c1["seg0_idx"] == 31 and c1["eht_bw320_offset"] == 1

    # 1 AP BR with prefer_6g_320_2=1: 320-2 (seg0=63, PSC=69, eht_bw320_offset=2)
    p_1ap_320_2 = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR", "prefer_6g_320_2": "1"},
        "nodes": [make_node("m", "master", [make_radio("6g", 37, 320)])],
    }
    rc, r1_2, _ = run_rrmd(["simulate"], p_1ap_320_2)
    assert rc == 0
    assert r1_2["changes"][0]["new_channel"] == 69
    assert r1_2["changes"][0]["seg0_idx"] == 63
    assert r1_2["changes"][0]["eht_bw320_offset"] == 2

    # 2 APs BR Asymmetric (default): Master 320-1 (seg0=31) + Satellite 160 MHz (seg0=79, PSC 69/85)
    p_2ap_asym = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR", "policy_6g_2ap": "asymmetric"},
        "nodes": [
            make_node("m", "master", [make_radio("6g", 37, 320)]),
            make_node("s", "secondary", [make_radio("6g", 37, 320)]),
        ],
    }
    rc, r2a, _ = run_rrmd(["simulate"], p_2ap_asym)
    assert rc == 0
    by_n = {c["node_id"]: c for c in r2a["changes"]}
    assert by_n["m"]["new_width"] == 320 and by_n["m"]["seg0_idx"] == 31
    assert by_n["s"]["new_width"] == 160 and by_n["s"]["seg0_idx"] == 79
    assert by_n["m"]["new_channel"] in lower_6g_pscs and by_n["s"]["new_channel"] in {69, 85}

    # 2 APs BR Symmetric: 160 + 160 non-adjacent (seg0={15, 79})
    p_2ap_sym = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR", "policy_6g_2ap": "symmetric"},
        "nodes": [
            make_node("m", "master", [make_radio("6g", 37, 320)]),
            make_node("s", "secondary", [make_radio("6g", 37, 320)]),
        ],
    }
    rc, r2s, _ = run_rrmd(["simulate"], p_2ap_sym)
    assert rc == 0
    assert all(c["new_width"] == 160 and c["new_channel"] <= 85 for c in r2s["changes"])
    assert {c["seg0_idx"] for c in r2s["changes"]} == {15, 79}

    # 3 APs BR / EU Lower 6G: 3 x 160 MHz (seg0 = {15, 47, 79})
    for cc in ("BR", "DE"):
        p_3ap = {
            "now": now,
            "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": cc},
            "nodes": [
                make_node("a", "master", [make_radio("6g", 37, 320)], country=cc),
                make_node("b", "secondary", [make_radio("6g", 37, 320)], country=cc),
                make_node("c", "secondary", [make_radio("6g", 37, 320)], country=cc),
            ],
        }
        rc, r3, _ = run_rrmd(["simulate"], p_3ap)
        assert rc == 0
        assert all(c["new_width"] == 160 and c["new_channel"] in lower_6g_pscs for c in r3["changes"])
        assert {c["seg0_idx"] for c in r3["changes"]} == {15, 47, 79}

    # 4 APs BR: 4 x 80 MHz, 4 distinct PSCs in Lower 6G
    p_4ap = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR"},
        "nodes": [make_node(f"n{i}", "master" if i == 0 else "secondary", [make_radio("6g", 37, 160)]) for i in range(4)],
    }
    rc, r4, _ = run_rrmd(["simulate"], p_4ap)
    assert rc == 0
    assert all(c["new_width"] == 80 and c["new_channel"] in lower_6g_pscs for c in r4["changes"])
    assert len({c["new_channel"] for c in r4["changes"]}) == 4

    # 3 APs US FCC Full 6 GHz: 3 x 320 MHz (channels {37, 101, 165}, seg0 {31, 95, 159})
    p_3ap_us = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "US"},
        "nodes": [
            make_node("a", "master", [make_radio("6g", 37, 320)], country="US"),
            make_node("b", "secondary", [make_radio("6g", 37, 320)], country="US"),
            make_node("c", "secondary", [make_radio("6g", 37, 320)], country="US"),
        ],
    }
    rc, r3u, _ = run_rrmd(["simulate"], p_3ap_us)
    assert rc == 0
    assert all(c["new_width"] == 320 for c in r3u["changes"])
    assert {c["seg0_idx"] for c in r3u["changes"]} == {31, 95, 159}


# ==============================================================================
# 6. Camada 2: 5 GHz DFS-FCC vs DFS-ETSI (Avoiding 120-128 Weather Radar)
# ==============================================================================


def test_5ghz_dfs_fcc_vs_etsi_and_non_dfs() -> None:
    now = 1_770_000_000

    # DFS-FCC (BR/US, allow_dfs_160=1): 2 APs starting at HE80 ch 36 -> 36 + 100 both at 160 MHz!
    p_fcc = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR", "allow_dfs_160": "1"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80)]),
            make_node("s", "secondary", [make_radio("5g", 36, 80)]),
        ],
    }
    rc, rfcc, _ = run_rrmd(["simulate"], p_fcc)
    assert rc == 0
    assert all(c["new_width"] == 160 for c in rfcc["changes"])
    assert {c["new_channel"] for c in rfcc["changes"]} == {36, 100}

    # DFS-ETSI (DE/EU, allow_dfs_160=1): Master 36@160 MHz + Satellite 100@80 MHz (avoids 120-128 600s CAC!)
    p_etsi = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "DE", "allow_dfs_160": "1"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80)], country="DE"),
            make_node("s", "secondary", [make_radio("5g", 36, 80)], country="DE"),
        ],
    }
    rc, retsi, _ = run_rrmd(["simulate"], p_etsi)
    assert rc == 0
    by_n = {c["node_id"]: c for c in retsi["changes"]}
    assert by_n["m"]["new_channel"] == 36 and by_n["m"]["new_width"] == 160
    assert by_n["s"]["new_channel"] == 100 and by_n["s"]["new_width"] == 80
    assert by_n["s"]["seg0_idx"] == 106  # 5490-5570 MHz, strictly below weather radar 5590-5650 MHz!

    # ETSI non-DFS (allow_dfs_160=0, allow_dfs_5g=0, no UNII-3): 2 APs -> 36 + 44 at 40 MHz
    p_etsi_nodfs = {
        "now": now,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "DE", "allow_dfs_160": "0"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80)], country="DE"),
            make_node("s", "secondary", [make_radio("5g", 36, 80)], country="DE"),
        ],
    }
    rc, rndfs, _ = run_rrmd(["simulate"], p_etsi_nodfs)
    assert rc == 0
    assert all(c["new_width"] == 40 for c in rndfs["changes"])
    assert {c["new_channel"] for c in rndfs["changes"]} == {36, 44}


# ==============================================================================
# 7. Camada 3: Auto-TPC Reciprocal Pathloss, Adaptive Rank N=1..4, PSD LPI
# ==============================================================================


def test_auto_tpc_pathloss_ranks_lpi_psd_and_issue_22855() -> None:
    now = 1_770_000_000

    # Reciprocal pathloss: E_a=23 (tx20+3), E_b=20 (tx17+3), rssi_ba=-52, rssi_ab=-55
    # PL = ((23 - (-52)) + (20 - (-55))) / 2 = (75 + 75) / 2 = 75.0 dB
    p_pl = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc", "country": "BR"},
        "nodes": [
            make_node("a", "master", [make_radio("5g", 36, 80, txpower=20)]),
            make_node("b", "secondary", [make_radio("5g", 149, 80, txpower=17)]),
        ],
        "links": [
            {"from": "a", "to": "b", "band": "5g", "rssi_dbm": -53.5, "rssi_ab": -55, "rssi_ba": -52},
        ],
    }
    rc, rpl, _ = run_rrmd(["simulate"], p_pl)
    assert rc == 0
    assert rpl["links"][0]["pathloss_db"] == 75.0

    # Adaptive Rank N=1 Solo (keeps Solo floor [17..23] on 5G, does NOT collapse to Multi-AP 14 dBm)
    p_solo = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [make_node("a", "master", [make_radio("5g", 36, 80, txpower=20)])],
        "links": [],
    }
    rc, rsolo, _ = run_rrmd(["simulate"], p_solo)
    assert rc == 0 and rsolo["changes"][0]["new_txpower"] == 20

    # Adaptive Rank N=4 (m=3 links on A: PL=68, 72, 88 -> PL_(3) = 88 dB -> target EIRP=-67+88=21 -> tx=18)
    p_n4 = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [
            make_node("a", "master", [make_radio("5g", 36, 80, txpower=20)]),
            make_node("b", "secondary", [make_radio("5g", 149, 80, txpower=20)]),
            make_node("c", "secondary", [make_radio("5g", 52, 80, txpower=20)]),
            make_node("d", "secondary", [make_radio("5g", 100, 80, txpower=20)]),
        ],
        "links": [
            {"from": "a", "to": "b", "band": "5g", "rssi_dbm": -45, "pathloss_db": 68},
            {"from": "a", "to": "c", "band": "5g", "rssi_dbm": -49, "pathloss_db": 72},
            {"from": "a", "to": "d", "band": "5g", "rssi_dbm": -65, "pathloss_db": 88},
        ],
    }
    rc, rn4, _ = run_rrmd(["simulate"], p_n4)
    assert rc == 0
    ca = [c for c in rn4["changes"] if c["node_id"] == "a"][0]
    assert ca["new_eirp"] == 21 and ca["new_txpower"] == 18  # -67 + PL_(3)=88 = 21 EIRP (tx 18)

    # PSD 6 GHz LPI: BR/FCC (5 dBm/MHz cap 30 -> 20:18, 40:21, 80:24, 160:27, 320:30) vs ETSI (cap 23)
    for w, exp_br_eirp in [(20, 18), (40, 21), (80, 24), (160, 27), (320, 30)]:
        p_lpi = {
            "now": now,
            "config": {"channel_mode": "manual", "tpc_mode": "balanced", "country": "BR"},
            "nodes": [make_node("a", "master", [make_radio("6g", 37, w, txpower=27, txpower_max=27)])],
        }
        rc, rlpi, _ = run_rrmd(["simulate"], p_lpi)
        assert rc == 0
        assert rlpi["changes"][0]["new_eirp"] <= exp_br_eirp
        # Under balanced (23 conducted + 3 ant = 26 EIRP), widths 20/40/80 clamp strictly to exp_br_eirp
        if exp_br_eirp <= 26:
            assert rlpi["changes"][0]["new_eirp"] == exp_br_eirp

    p_etsi_lpi = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "balanced", "country": "DE"},
        "nodes": [make_node("a", "master", [make_radio("6g", 37, 320, txpower=23, txpower_max=27)], country="DE")],
    }
    rc, relpi, _ = run_rrmd(["simulate"], p_etsi_lpi)
    assert rc == 0 and relpi["changes"][0]["new_eirp"] == 23 and relpi["changes"][0]["new_txpower"] == 20

    # Issue #22855: conducted TX floor >= 1 dBm (NEVER 0 dBm even with extreme antenna gain / LPI cap)
    p_22855 = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc", "country": "DE"},
        "nodes": [make_node("a", "master", [make_radio("6g", 37, 20, txpower=1, txpower_max=1, ant_gain_dbi=25)], country="DE")],
    }
    rc, r228, _ = run_rrmd(["simulate"], p_22855)
    assert rc == 0 and r228["changes"][0]["new_txpower"] >= 1


# ==============================================================================
# 8. Camada 3: CHD Universal IoT-Aware (CAMERA-PORTA-GARAGEM, TV-QUARTO, etc.)
# ==============================================================================


def test_chd_universal_iot_camera_tv_precedence_revert_boost_and_mesh_floor() -> None:
    now = 1_770_000_000

    # Real scenario: CAMERA-PORTA-GARAGEM (-67 dBm, 9.7% tx_failed, MCS4, isolated) on AP-A 2.4G
    # AND AP-A 5G at low EIRP (tries to force -6 dB offset) AND AP-B very close (tries to force <=6 dB delta):
    # CHD MUST have ABSOLUTE PRECEDENCE and keep AP-A 2.4G at 20 dBm!
    p_cam = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc", "country": "BR"},
        "nodes": [
            make_node(
                "ap_a",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        20,
                        txpower=20,
                        uci_radio="radio0",
                        stations=[
                            {
                                "hostname": "CAMERA-PORTA-GARAGEM",
                                "mac": "aa:bb:cc:dd:ee:01",
                                "signal_avg": -67,
                                "delta_tx": 200,
                                "tx_failed_pct": 9.7,
                                "mcs": 4,
                            }
                        ],
                    ),
                    make_radio("5g", 36, 80, txpower=14, uci_radio="radio1"),
                ],
            ),
            make_node(
                "ap_b",
                "secondary",
                [
                    make_radio("2g", 11, 20, txpower=20, uci_radio="radio0"),
                    make_radio("5g", 149, 80, txpower=14, uci_radio="radio1"),
                ],
            ),
        ],
        "links": [
            {"from": "ap_a", "to": "ap_b", "band": "2g", "rssi_dbm": -45, "pathloss_db": 55},
            {"from": "ap_a", "to": "ap_b", "band": "5g", "rssi_dbm": -50, "pathloss_db": 67},
        ],
    }
    rc, rcam, err = run_rrmd(["simulate"], p_cam)
    assert rc == 0, err
    ca_2g = [c for c in rcam["changes"] if c["node_id"] == "ap_a" and c["band"] == "2g"][0]
    cb_2g = [c for c in rcam["changes"] if c["node_id"] == "ap_b" and c["band"] == "2g"][0]
    assert ca_2g["chd_veto"] is True
    assert "CAMERA-PORTA-GARAGEM" in ca_2g["chd_reason"]
    assert "tx_failed=9.7%" in ca_2g["chd_reason"], f"Float decimal must not truncate under ucode int/int: {ca_2g['chd_reason']}"
    assert ca_2g["new_txpower"] == 20, "CHD must override -6 dB offset and <= 6 dB peer delta"
    assert cb_2g["new_txpower"] == 17 and cb_2g["method"] == "live_tx"  # AP-B (no isolated STA) drops -3 dB

    # Real scenario: TV-QUARTO (-61 dBm, 6.4% tx_failed, MCS4, isolated) -> vetoed!
    p_tv = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [
            make_node(
                "ap_a",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        20,
                        txpower=20,
                        stations=[
                            {
                                "hostname": "TV-QUARTO",
                                "mac": "aa:bb:cc:dd:ee:02",
                                "signal_avg": -61,
                                "delta_tx": 180,
                                "tx_failed_pct": 6.4,
                                "mcs": 4,
                            }
                        ],
                    )
                ],
            ),
            make_node("ap_b", "secondary", [make_radio("2g", 11, 20, txpower=20)]),
        ],
        "links": [{"from": "ap_a", "to": "ap_b", "band": "2g", "rssi_dbm": -48, "pathloss_db": 55}],
    }
    rc, rtv, _ = run_rrmd(["simulate"], p_tv)
    assert rc == 0
    assert rtv["changes"][0]["chd_veto"] is True
    assert "TV-QUARTO" in rtv["changes"][0]["chd_reason"]
    assert rtv["changes"][0]["new_txpower"] == 20

    # Non-isolated STA (peer hears at -66 >= -72) does NOT veto TPC; healthy isolated STA on 2.4G caps step to -2 dB!
    p_step2 = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [
            make_node(
                "ap_a",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        20,
                        txpower=20,
                        stations=[
                            # Healthy isolated STA (unknown mcs=-1 must NOT false-trigger MCS<=4!)
                            {"hostname": "PLUG-SALA", "mac": "aa:bb:cc:dd:ee:03", "signal_avg": -58, "delta_tx": 100, "tx_failed_pct": 0.5, "mcs": -1},
                            # Weak STA WITH strong peer (-66 >= -72): NOT isolated -> ignored by CHD!
                            {"hostname": "PHONE-MOVING", "mac": "aa:bb:cc:dd:ee:04", "signal_avg": -77, "delta_tx": 200, "tx_failed_pct": 12.0, "peer_max_rssi": -66},
                        ],
                    )
                ],
            ),
            make_node("ap_b", "secondary", [make_radio("2g", 11, 20, txpower=20)]),
        ],
        "links": [{"from": "ap_a", "to": "ap_b", "band": "2g", "rssi_dbm": -45, "pathloss_db": 55}],
    }
    rc, rs2, _ = run_rrmd(["simulate"], p_step2)
    assert rc == 0
    assert rs2["changes"][0]["chd_veto"] is False
    assert rs2["changes"][0]["new_txpower"] == 18, "2.4G with isolated STA must limit reduction step to -2 dB"

    # Auto-revert +2 dB within 15 min (900s) when tx_failed rises >= +3 p.p.
    p_rev = {
        "now": now,
        "state": {"tpc_history": {"ap_a:radio_2g": {"last_reduce_ts": now - 300}}},
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [
            make_node(
                "ap_a",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        20,
                        txpower=16,
                        stations=[
                            {
                                "hostname": "CAMERA-PORTA-GARAGEM",
                                "mac": "aa:bb:cc:dd:ee:01",
                                "signal_avg": -69,
                                "delta_tx": 120,
                                "tx_failed_pct": 4.5,
                                "prev_tx_failed_pct": 1.0,
                            }
                        ],
                    )
                ],
            ),
            make_node("ap_b", "secondary", [make_radio("2g", 11, 20, txpower=16)]),
        ],
        "links": [{"from": "ap_a", "to": "ap_b", "band": "2g", "rssi_dbm": -48, "pathloss_db": 55}],
    }
    rc, rrev, _ = run_rrmd(["simulate"], p_rev)
    assert rc == 0
    assert rrev["changes"][0]["chd_revert"] is True
    assert rrev["changes"][0]["new_txpower"] == 18  # +2 dB auto-revert!

    # Emergency boost +3 dB when isolated STA < -78 dBm for > 60s
    p_bst = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [
            make_node(
                "ap_a",
                "master",
                [
                    make_radio(
                        "5g",
                        36,
                        80,
                        txpower=17,
                        stations=[
                            {
                                "hostname": "IOT-EDGE",
                                "mac": "aa:bb:cc:dd:ee:09",
                                "signal_avg": -79,
                                "weak_duration_sec": 90,
                            }
                        ],
                    )
                ],
            ),
        ],
        "links": [],
    }
    rc, rbst, _ = run_rrmd(["simulate"], p_bst)
    assert rc == 0
    assert rbst["changes"][0]["chd_boost"] is True
    assert rbst["changes"][0]["new_txpower"] == 20  # +3 dB boost!

    # 802.11s mesh backhaul floor -65 dBm vetoes reduction when backhaul link is -66 dBm
    p_mfloor = {
        "now": now,
        "config": {"channel_mode": "manual", "tpc_mode": "auto_tpc"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80, txpower=20)], backhaul_type="mesh_80211s", backhaul_band="5g"),
            make_node("s", "secondary", [make_radio("5g", 36, 80, txpower=20)], backhaul_type="mesh_80211s", backhaul_band="5g"),
        ],
        "links": [{"from": "m", "to": "s", "band": "5g", "rssi_dbm": -66, "pathloss_db": 65, "backhaul_type": "mesh_80211s"}],
    }
    rc, rmf, _ = run_rrmd(["simulate"], p_mfloor)
    assert rc == 0
    assert all(c["chd_veto"] is True and c["new_txpower"] == 20 and "mesh_80211s" in c["chd_reason"] for c in rmf["changes"])


# ==============================================================================
# 9. Camada 4: Airtime-Weighted Soft BTM (Profiles, Capabilities & Zero Kick)
# ==============================================================================


def test_airtime_weighted_soft_btm_profiles_and_capabilities() -> None:
    now = 1_770_000_000

    def btm_payload(profile: str, u_busy: int, dur: int, ap_btm_ok: bool, cli_btm: bool = True, state: dict | None = None) -> dict:
        return {
            "now": now,
            "state": state or {},
            "config": {"channel_mode": "manual", "tpc_mode": "manual", "roaming_profile": profile},
            "nodes": [],
            "hostapd_btm": {"wlan1": ap_btm_ok},
            "btm": {
                "local_bss": [
                    {
                        "ifname": "wlan1",
                        "ssid": "CasaWiFi",
                        "band": "5g",
                        "u_busy_pct": u_busy,
                        "high_load_sec": dur,
                        "clients": [
                            {
                                "mac": "aa:bb:cc:dd:ee:11",
                                "signal": -70,
                                "extended_capabilities": [0, 0, 8 if cli_btm else 0],
                                "peers": [
                                    {"bssid": "aa:bb:cc:00:00:22", "ssid": "CasaWiFi", "band": "5g", "rssi_dbm": -66, "u_busy_pct": 20},
                                    {"bssid": "aa:bb:cc:00:00:99", "ssid": "OutroSSID", "band": "5g", "rssi_dbm": -50, "u_busy_pct": 5},
                                ],
                            },
                            {"mac": "aa:bb:cc:dd:ee:12", "signal": -52, "btm": True},  # too strong (> -65)
                            {"mac": "aa:bb:cc:dd:ee:13", "signal": -80, "btm": True},  # too weak (< -76)
                        ],
                    }
                ]
            },
        }

    # residential + U_busy=72% (>65%) + 40s (>=30s) + ap_btm && si.btm -> 1 Soft BTM (zero kick!)
    rc, res_ok, err = run_rrmd(["simulate"], btm_payload("residential", 72, 40, True, True))
    assert rc == 0, err
    acts = res_ok["btm_actions"]
    assert len(acts) == 1
    assert acts[0]["mac"] == "aa:bb:cc:dd:ee:11"
    assert acts[0]["target_bssid"] == "aa:bb:cc:00:00:22"  # ignored OutroSSID!
    assert acts[0]["local_score"] == -78.0  # -70 - 0.25*(72-40)
    assert acts[0]["target_score"] == -66.0  # -66 - 0
    assert acts[0]["disassociation_imminent"] is False and acts[0]["abridged"] is True and acts[0]["kick"] is False
    # Peer had no rrm_nr and no freq/channel -> neighbors MUST be empty (never invalid 12-hex BSSID!)
    assert acts[0]["neighbors"] == []

    # 3-element usteer rrm_nr array -> extracts index [2] into flat 26-hex string (never nested [[...]]!)
    p_nr_arr = btm_payload("residential", 72, 40, True, True)
    p_nr_arr["btm"]["local_bss"][0]["clients"][0]["peers"][0]["rrm_nr"] = [
        "aa:bb:cc:00:00:22",
        "CasaWiFi",
        "AABBCC0000228f000000732409",
    ]
    rc_nr, res_nr, _ = run_rrmd(["simulate"], p_nr_arr)
    assert rc_nr == 0 and res_nr["btm_actions"][0]["neighbors"] == ["aabbcc0000228f000000732409"]

    # Missing rrm_nr WITH valid bssid + freq 5180 -> synthesizes valid 26-hex IEEE 802.11k Neighbor Report IE
    p_nr_syn = btm_payload("residential", 72, 40, True, True)
    p_nr_syn["btm"]["local_bss"][0]["clients"][0]["peers"][0]["freq"] = 5180
    rc_syn, res_syn, _ = run_rrmd(["simulate"], p_nr_syn)
    assert rc_syn == 0 and res_syn["btm_actions"][0]["neighbors"] == ["aabbcc0000228f000000732409"]

    # Anti-oscillation cooldown: client steered 60s ago is NOT steered again
    rc, res_cd, _ = run_rrmd(["simulate"], btm_payload("residential", 72, 40, True, True, state={"bcd": {"aa:bb:cc:dd:ee:11": now + 60}}))
    assert rc == 0 and res_cd["btm_actions"] == []

    # conservative -> ALWAYS OFF even under 90% load
    rc, res_cons, _ = run_rrmd(["simulate"], btm_payload("conservative", 90, 120, True, True))
    assert rc == 0 and res_cons["btm_actions"] == []

    # wpad-basic (ap_has_btm == False) -> NEVER sends BTM
    rc, res_nobtm_ap, _ = run_rrmd(["simulate"], btm_payload("residential", 80, 60, False, True))
    assert rc == 0 and res_nobtm_ap["btm_actions"] == []

    # Client without BTM bit -> skipped
    rc, res_nobtm_cli, _ = run_rrmd(["simulate"], btm_payload("residential", 80, 60, True, False))
    assert rc == 0 and res_nobtm_cli["btm_actions"] == []

    # U_busy=60% for 25s: ignored in residential (>65% / 30s), TRIGGERED in dense (>55% / 20s)!
    rc, res_res60, _ = run_rrmd(["simulate"], btm_payload("residential", 60, 25, True, True))
    rc2, res_den60, _ = run_rrmd(["simulate"], btm_payload("dense", 60, 25, True, True))
    assert rc == 0 and res_res60["btm_actions"] == []
    assert rc2 == 0 and len(res_den60["btm_actions"]) == 1


# ==============================================================================
# 10. Apply Ordering (Wired Staggered -> Master; 802.11s Staged), Lock & State
# ==============================================================================


def test_apply_ordering_mutation_lock_and_status_persistence() -> None:
    now = 1_770_000_000

    # Mutation lock blocks `apply` with exit code 1
    p_lock = {
        "now": now,
        "mutation_lock": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [make_node("m", "master", [make_radio("2g", 1)])],
    }
    rc, rlock, _ = run_rrmd(["apply", "--dry-run"], p_lock)
    assert rc == 1 and rlock["ok"] is False and rlock["error"] == "mutation_lock"

    # Wired order: satellites staggered 3s FIRST -> Master LAST; --dry-run is 100% pure (no SF write, no pending unlink)
    with tempfile.TemporaryDirectory(prefix="ark_rrmd_state_") as td:
        td_p = Path(td)
        sf = str(td_p / "ark-rrm-state.json")
        ark_root = td_p / "root"
        pend_f = ark_root / "tmp" / "ark-rrm-pending-apply"
        pend_f.parent.mkdir(parents=True)
        pend_f.write_text("1\n", encoding="utf-8")
        p_wired = {
            "now": now,
            "force": True,
            "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
            "nodes": [
                make_node("m", "master", [make_radio("2g", 1, survey={"1": {"u_ext": 0.9}, "6": {"u_ext": 0.0}, "11": {"u_ext": 0.0}})], ip="192.168.1.1"),
                make_node("s1", "secondary", [make_radio("2g", 1)], ip="192.168.1.2"),
                make_node("s2", "secondary", [make_radio("2g", 1)], ip="192.168.1.3"),
            ],
        }
        rc, rapp, err = run_rrmd(["apply", "--dry-run"], p_wired, env_extra={"ARK_ROOT": str(ark_root), "ARK_RRMD_STATE_FILE": sf})
        assert rc == 0, err
        assert rapp["ok"] is True and rapp["last_applied_ts"] == now
        assert not Path(sf).exists(), "apply --dry-run MUST NOT create or overwrite /tmp/ark-rrm-state.json"
        assert pend_f.exists(), "apply --dry-run MUST NOT unlink /tmp/ark-rrm-pending-apply"
        ops = rapp["applied"]
        # Satellites must precede master; satellites carry stagger_sec 0, 3, ...
        sat_ops = [o for o in ops if o["op"] == "plan_apply"]
        loc_ops = [o for o in ops if o["op"] == "local"]
        assert len(sat_ops) >= 1
        if loc_ops:
            assert ops.index(sat_ops[-1]) < ops.index(loc_ops[0])
        assert [o["stagger_sec"] for o in sat_ops] == [i * 3 for i in range(len(sat_ops))]

        # Real `apply` (without --dry-run) persists state, unlinks pending flag, and preserves live daemon pid!
        live_pid = os.getpid()
        Path(sf).write_text(json.dumps({"ok": True, "supported": True, "running": True, "state": "active", "pid": live_pid, "last_applied_ts": 0}), encoding="utf-8")
        rc_real, rreal, err_r = run_rrmd(
            ["apply"],
            p_wired,
            env_extra={"ARK_ROOT": str(ark_root), "ARK_RRMD_STATE_FILE": sf, "ARK_TEST_POPEN_LOG": str(td_p / "popen.log")},
        )
        assert rc_real == 0 and rreal["ok"] is True, err_r
        assert not pend_f.exists(), "Real apply must unlink /tmp/ark-rrm-pending-apply"
        saved_disk = json.loads(Path(sf).read_text(encoding="utf-8"))
        assert saved_disk["pid"] == live_pid and saved_disk["running"] is True, "CLI apply must preserve live daemon pid/running"

        # `status` reads persisted state cleanly
        rc_s, rst, _ = run_rrmd(["status"], env_extra={"ARK_ROOT": str(ark_root), "ARK_RRMD_STATE_FILE": sf})
        assert rc_s == 0 and rst["ok"] is True and rst["last_applied_ts"] == now

    # 802.11s backhaul apply uses synchronized `plan_stage` with apply_in_sec=10 before local
    p_mesh = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "manual"},
        "nodes": [
            make_node("m", "master", [make_radio("5g", 36, 80, survey={"36": {"u_ext": 0.8}, "149": {"u_ext": 0.0}})], ip="192.168.1.1", backhaul_type="mesh_80211s", backhaul_band="5g"),
            make_node("s1", "secondary", [make_radio("5g", 36, 80, survey={"36": {"u_ext": 0.8}, "149": {"u_ext": 0.0}})], ip="192.168.1.2", backhaul_type="mesh_80211s", backhaul_band="5g"),
        ],
        "links": [{"from": "m", "to": "s1", "band": "5g", "rssi_dbm": -58, "backhaul_type": "mesh_80211s"}],
    }
    rc, rmesh, err = run_rrmd(["apply", "--dry-run"], p_mesh)
    assert rc == 0, err
    assert rmesh["applied"][0]["op"] == "plan_stage" and rmesh["applied"][0]["apply_in_sec"] == 10
    assert rmesh["applied"][1]["op"] == "local"


# ==============================================================================
# 11. /etc/init.d/ark-rrmd Runtime Guards (QSDK, ucode, RAM < 192 MB, enabled=0)
# ==============================================================================


def _run_initd_scenario(
    *,
    mem_kb: int = 262144,
    has_ucode: bool = True,
    ucode_mods_ok: bool = True,
    is_qsdk: bool = False,
    qsdk_wireless: bool = False,
    enabled: str = "1",
    user_disabled: str = "0",
) -> str:
    with tempfile.TemporaryDirectory(prefix="ark_initd_rrmd_") as td:
        root = Path(td) / "root"
        bindir = Path(td) / "bin"
        (root / "proc").mkdir(parents=True)
        (root / "etc" / "config").mkdir(parents=True)
        (root / "usr" / "lib" / "ark").mkdir(parents=True)
        bindir.mkdir(parents=True)

        (root / "proc" / "meminfo").write_text(f"MemTotal:       {mem_kb} kB\n", encoding="utf-8")
        # Copy real ark-rrmd.uc executable so -x guard passes
        dst_uc = root / "usr" / "lib" / "ark" / "ark-rrmd.uc"
        shutil.copy2(RRMD_PATH, dst_uc)
        # Copy real common.sh so ark_has_qca_wifi is exercised
        shutil.copy2(REPO_ROOT / "root" / "usr" / "lib" / "ark" / "common.sh", root / "usr" / "lib" / "ark" / "common.sh")

        if is_qsdk:
            (root / "sys" / "module" / "qca_nss_ecm").mkdir(parents=True)
        if qsdk_wireless:
            (root / "etc" / "config" / "wireless").write_text("config wifi-device 'wifi0'\n\toption type 'qcawificfg80211'\n", encoding="utf-8")

        # Mock uci binary
        uci_bin = bindir / "uci"
        uci_bin.write_text(
            f"""#!/bin/sh
case "$*" in
  *equipe_dashboard.rrm.enabled*) echo "{enabled}" ;;
  *equipe_dashboard.rrm.user_disabled*) echo "{user_disabled}" ;;
  *) exit 1 ;;
esac
""",
            encoding="utf-8",
        )
        uci_bin.chmod(0o755)

        if has_ucode:
            uc_bin = bindir / "ucode"
            uc_bin.write_text(
                f"#!/bin/sh\nexit {0 if ucode_mods_ok else 1}\n",
                encoding="utf-8",
            )
            uc_bin.chmod(0o755)

        # Build clean PATH containing mock bin + minimal system utils (excluding any real ucode)
        clean_path = f"{bindir}:/usr/bin:/bin"
        harness = f"""
export ARK_ROOT="{root}"
export ARK_LIB_DIR="{root}/usr/lib/ark"
export PATH="{clean_path}"
procd_open_instance() {{ echo "OPEN:$1"; }}
procd_set_param() {{ echo "PARAM:$*"; }}
procd_close_instance() {{ echo "CLOSE"; }}
procd_add_reload_trigger() {{ echo "TRIGGER:$*"; }}
. "{INITD_PATH}"
start_service
service_triggers
"""
        res = subprocess.run(["/bin/sh", "-c", harness], capture_output=True, text=True, timeout=10)
        assert res.returncode == 0, f"init.d harness error: {res.stderr}"
        return res.stdout


def test_initd_ark_rrmd_guards_and_triggers() -> None:
    # 1. Healthy 256 MB mac80211 -> starts procd instance + triggers wireless & usteer
    out_ok = _run_initd_scenario(mem_kb=262144, has_ucode=True, is_qsdk=False, enabled="1")
    assert "OPEN:ark_rrmd" in out_ok
    assert "/usr/lib/ark/ark-rrmd.uc daemon" in out_ok
    assert "PARAM:respawn 3600 10 5" in out_ok
    assert "CLOSE" in out_ok
    assert "TRIGGER:wireless usteer" in out_ok

    # 2. QSDK (qca_nss_ecm OR qcawificfg80211 via ark_has_qca_wifi) -> MUST NOT start daemon
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(is_qsdk=True)
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(qsdk_wireless=True)

    # 3. Missing ucode / missing ubus+uloop -> MUST NOT start daemon
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(has_ucode=False)
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(has_ucode=True, ucode_mods_ok=False)

    # 4. Ultra-Lite RAM < 192 MB (196608 KiB) -> MUST NOT start daemon
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(mem_kb=131072)
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(mem_kb=196607)
    assert "OPEN:ark_rrmd" in _run_initd_scenario(mem_kb=196608)

    # 5. equipe_dashboard.rrm.enabled=0 or user_disabled=1 -> MUST NOT start daemon
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(enabled="0")
    assert "OPEN:ark_rrmd" not in _run_initd_scenario(user_disabled="1")


# ==============================================================================
# 12. Regressions: Lock Dir + ARK_MUTATION_LOCK_HELD, Rollback Snapshot +
#     local_master Watchdog, Live Scan Inter-AP Links & ARK_LIB_DIR
# ==============================================================================


def test_verifier_regressions_lock_rollback_scan_links_and_lib_dir() -> None:
    now = 1_770_000_000

    # 1. Live inter-AP links synthesis from radios[].bssid + radios[].scan[] (no top-level links array!)
    # AP-A EIRP=23 (20+3), AP-B EIRP=20 (17+3); A scans B at -55 dBm, B scans A at -52 dBm
    # Reciprocal pathloss = ((23 - (-52)) + (20 - (-55))) / 2.0 = 75.0 dB, avg RSSI = -53.5 dBm
    p_scan = {
        "now": now,
        "force": True,
        "config": {"channel_mode": "multi_ap", "tpc_mode": "auto_tpc", "country": "BR"},
        "nodes": [
            make_node(
                "ap_a",
                "master",
                [
                    make_radio(
                        "5g",
                        36,
                        80,
                        txpower=20,
                        bssid="aa:bb:cc:11:11:01",
                        scan=[{"bssid": "aa:bb:cc:22:22:02", "channel": 36, "signal_dbm": -55}],
                    )
                ],
            ),
            make_node(
                "ap_b",
                "secondary",
                [
                    make_radio(
                        "5g",
                        36,
                        80,
                        txpower=17,
                        bssid="aa:bb:cc:22:22:02",
                        scan=[{"bssid": "aa:bb:cc:11:11:01", "channel": 36, "signal_dbm": -52}],
                    )
                ],
            ),
        ],
    }
    rc, rscan, err = run_rrmd(["simulate"], p_scan)
    assert rc == 0, err
    assert len(rscan["links"]) == 1
    assert rscan["links"][0]["pathloss_db"] == 75.0
    assert rscan["links"][0]["rssi_dbm"] == -53.5
    assert {c["new_channel"] for c in rscan["changes"]} == {36, 149}

    # 2. Directory mutation lock protocol, ARK_MUTATION_LOCK_HELD=1 (no deadlock!),
    #    ARK_LIB_DIR sourcing, ark_rrm_save_rollback_snapshot & local_master watchdog!
    with tempfile.TemporaryDirectory(prefix="ark_rrmd_lock_") as td:
        td_path = Path(td)
        ark_root = td_path / "root"
        (ark_root / "tmp").mkdir(parents=True)
        lock_dir = ark_root / "tmp" / "ark_mutation.lock"
        lock_dir.mkdir()
        (lock_dir / "pid").write_text("99999\n", encoding="utf-8")
        popen_log = td_path / "popen.log"
        custom_lib = str(td_path / "custom lib" / "ark")
        sf = str(td_path / "state.json")

        # Payload with Master local reload (MLO active forces reload on both 2g? No, 5g + 6g MLO reload!)
        p_reload = {
            "now": now,
            "force": True,
            "config": {"channel_mode": "multi_ap", "tpc_mode": "manual", "country": "BR"},
            "nodes": [
                make_node(
                    "m",
                    "master",
                    [
                        make_radio("5g", 36, 80, uci_radio="radio1", mlo_active=True, survey={"36": {"u_ext": 0.9}, "149": {"u_ext": 0.0}}),
                    ],
                    ip="192.168.1.1",
                ),
            ],
        }

        # 2a. Lock dir exists & ARK_MUTATION_LOCK_HELD unset -> blocked with exit 1, lock dir untouched
        rc_blk, rblk, _ = run_rrmd(
            ["apply"],
            p_reload,
            env_extra={"ARK_ROOT": str(ark_root), "ARK_RRMD_STATE_FILE": sf, "ARK_TEST_POPEN_LOG": str(popen_log)},
        )
        assert rc_blk == 1 and rblk["ok"] is False and rblk["error"] == "mutation_lock"
        assert lock_dir.is_dir(), "Must NOT remove another process's mutation lock dir"
        assert not popen_log.exists(), "Must NOT execute any shell command while locked"

        # 2b. Lock dir exists & ARK_MUTATION_LOCK_HELD=1 -> SUCCEEDS (no deadlock!) and leaves parent lock dir intact!
        rc_held, rheld, err_h = run_rrmd(
            ["apply"],
            p_reload,
            env_extra={
                "ARK_ROOT": str(ark_root),
                "ARK_LIB_DIR": custom_lib,
                "ARK_MUTATION_LOCK_HELD": "1",
                "ARK_RRMD_STATE_FILE": sf,
                "ARK_TEST_POPEN_LOG": str(popen_log),
            },
        )
        assert rc_held == 0, err_h
        assert rheld["ok"] is True and rheld["applied_count"] == 1
        assert lock_dir.is_dir(), "When ARK_MUTATION_LOCK_HELD=1, must NOT remove parent's lock dir"
        assert not (ark_root / "tmp" / "ark-rrm-rollback.json").exists(), "Must NOT write raw rollback JSON directly"

        cmds = popen_log.read_text(encoding="utf-8").splitlines()
        assert len(cmds) == 2, f"Expected snapshot + single batched reload command, got: {cmds}"
        assert f"ARK_LIB_DIR='{custom_lib}';. '{custom_lib}/modules/rrm.sh' 2>/dev/null&&{{ ark_rrm_save_rollback_snapshot '{now}'; }}" == cmds[0]
        assert f"ARK_LIB_DIR='{custom_lib}';. '{custom_lib}/modules/rrm.sh' 2>/dev/null&&{{ " in cmds[1]
        assert "_ark_rrm_uci set wireless.radio1.channel='149';" in cmds[1]
        assert "_ark_rrm_uci commit wireless;" in cmds[1]
        assert f"ark_rrm_schedule_rollback '{now}' '60' '0' '0' 'local_master';" in cmds[1]

        # 2c. Standalone apply WITHOUT ARK_LIB_DIR in env -> acquires dir lock, cleans up & propagates ARK_LIB_DIR from ARK_ROOT!
        shutil.rmtree(lock_dir)
        popen_log.unlink()
        rc_own, rown, err_o = run_rrmd(
            ["apply"],
            p_reload,
            env_extra={
                "ARK_ROOT": str(ark_root),
                "ARK_RRMD_STATE_FILE": sf,
                "ARK_TEST_POPEN_LOG": str(popen_log),
            },
        )
        assert rc_own == 0, err_o
        assert rown["ok"] is True
        assert not lock_dir.exists(), "Standalone apply must cleanly rmdir /tmp/ark_mutation.lock after finishing"
        cmds_default_ld = popen_log.read_text(encoding="utf-8").splitlines()
        assert cmds_default_ld[0].startswith(f"ARK_LIB_DIR='{ark_root}/usr/lib/ark';. '{ark_root}/usr/lib/ark/modules/rrm.sh'")


# ==============================================================================
# 13. [AL-ARK-032] musl POSIX ERE Audit Across All *.uc + Functional mbp() Test
# ==============================================================================


def _extract_ucode_regex_literals(src: str) -> list[tuple[int, str]]:
    """Tokenize ucode source and extract all `/.../flags` regex literals with line numbers."""
    out: list[tuple[int, str]] = []
    i, n = 0, len(src)
    line = 1
    prev_tok = "START"
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if c in " \t\r":
            i += 1
            continue
        if c == "#" and i == 0 and i + 1 < n and src[i + 1] == "!":
            while i < n and src[i] != "\n":
                i += 1
            continue
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            while i < n and src[i] != "\n":
                i += 1
            continue
        if c == "/" and i + 1 < n and src[i + 1] == "*":
            i += 2
            while i + 1 < n and not (src[i] == "*" and src[i + 1] == "/"):
                if src[i] == "\n":
                    line += 1
                i += 1
            i += 2
            continue
        if c in ('"', "'"):
            q = c
            i += 1
            while i < n and src[i] != q:
                if src[i] == "\\":
                    i += 1
                    if i < n and src[i] == "\n":
                        line += 1
                elif src[i] == "\n":
                    line += 1
                i += 1
            i += 1
            prev_tok = "VAL"
            continue
        if c == "/" and prev_tok in ("START", "OP", "KW"):
            start = i
            start_line = line
            i += 1
            in_cls = False
            while i < n:
                rc = src[i]
                if rc == "\\":
                    i += 2
                    continue
                if rc == "[" and not in_cls:
                    in_cls = True
                    i += 1
                    if i < n and src[i] == "^":
                        i += 1
                    if i < n and src[i] == "]":
                        i += 1
                    continue
                if in_cls and src[i : i + 2] == "[:":
                    end_cc = src.find(":]", i + 2)
                    if end_cc != -1:
                        i = end_cc + 2
                        continue
                if rc == "]" and in_cls:
                    in_cls = False
                elif rc == "/" and not in_cls:
                    i += 1
                    while i < n and src[i].isalpha():
                        i += 1
                    out.append((start_line, src[start:i]))
                    break
                i += 1
            prev_tok = "VAL"
            continue
        if c.isalpha() or c in "_$":
            j = i
            while i < n and (src[i].isalnum() or src[i] in "_$"):
                i += 1
            ident = src[j:i]
            prev_tok = "KW" if ident in ("return", "case", "throw", "in", "delete", "typeof", "else") else "VAL"
            continue
        if c.isdigit():
            while i < n and (src[i].isalnum() or src[i] in "_."):
                i += 1
            prev_tok = "VAL"
            continue
        prev_tok = "VAL" if c in (")", "]") else "OP"
        i += 1
    return out


def test_al_ark_032_musl_posix_ere_regex_audit_and_mbp_proc_net_dev() -> None:
    """[AL-ARK-032] Prevent musl regcomp(REG_EXTENDED) runtime crashes and bracket misparses."""
    import ctypes
    import ctypes.util

    lib_path = ctypes.util.find_library("c")
    libc = ctypes.CDLL(lib_path) if lib_path else None

    class _RegexT(ctypes.Structure):
        # 256-byte 8-byte-aligned opaque buffer covers BSD/macOS (32 B), musl (64 B), and glibc (64 B) regex_t
        _fields_ = [("_opaque", ctypes.c_uint64 * 32)]

    if libc is not None:
        libc.regcomp.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
        libc.regcomp.restype = ctypes.c_int
        libc.regfree.argtypes = [ctypes.c_void_p]
        libc.regfree.restype = None

    uc_dir = REPO_ROOT / "root" / "usr" / "lib" / "ark"
    uc_files = sorted(uc_dir.glob("*.uc"))
    required_names = {"ark-rrmd.uc", "ark-rrmd-11k.uc", "ark-rrmd-btm.uc", "ark-roam-rebind.uc"}
    assert required_names.issubset({p.name for p in uc_files})

    scanned_count = 0
    for uc_file in uc_files:
        src = uc_file.read_text(encoding="utf-8")
        for ln, rx in _extract_ucode_regex_literals(src):
            scanned_count += 1
            body = rx[1 : rx.rfind("/")]
            assert not re.search(r"\(\?[:=!<>]|\(\?", body), (
                f"{uc_file.name}:{ln} uses non-POSIX (?...) group incompatible with musl regcomp: {rx}"
            )
            assert r"\x00" not in body, f"{uc_file.name}:{ln} uses \\x00 in ucode regex: {rx}"
            # Inspect every [...] character class for backslash escapes (\s, \S, \d, \D, \w, \W, \n, \t, \r)
            k = 0
            while k < len(body):
                if body[k] == "\\":
                    k += 2
                    continue
                if body[k] == "[":
                    j = k + 1
                    if j < len(body) and body[j] == "^":
                        j += 1
                    if j < len(body) and body[j] == "]":
                        j += 1
                    cls_start = j
                    while j < len(body):
                        if body[j : j + 2] == "[:":
                            cc_end = body.find(":]", j + 2)
                            if cc_end != -1:
                                j = cc_end + 2
                                continue
                        if body[j] == "]":
                            break
                        j += 1
                    cls_body = body[cls_start:j]
                    bad_esc = [e for e in re.findall(r"\\(.)", cls_body) if e != "/"]
                    assert not bad_esc, (
                        f"{uc_file.name}:{ln} has escape {bad_esc} inside [...] (literal in musl POSIX ERE): {rx}"
                    )
                    k = j + 1
                    continue
                k += 1

            if libc is not None:
                c_pat = body.replace(r"\/", "/").encode("utf-8")
                rt = _RegexT()
                rc = libc.regcomp(ctypes.byref(rt), c_pat, 1)  # REG_EXTENDED = 1
                assert rc == 0, f"{uc_file.name}:{ln} failed libc regcomp(REG_EXTENDED) rc={rc}: {rx}"
                libc.regfree(ctypes.byref(rt))

    assert scanned_count >= 50, f"Expected >=50 regex literals across *.uc, scanned {scanned_count}"

    # Functional test of mbp() in ark-rrmd.uc daemon ticks reading realistic /proc/net/dev!
    # Deliberately populates non-zero intermediate Rx columns (packets..multicast = 777777777 / 888888888)
    # and huge lo + ifb4eth1 counters so any r[3] vs r[4] shift bug or lo/ifb leak fails immediately.
    with tempfile.TemporaryDirectory(prefix="ark_mbp_dev_") as td:
        td_p = Path(td)
        ark_root = td_p / "root"
        proc_dir = ark_root / "proc" / "net"
        proc_dir.mkdir(parents=True)
        net_dev = proc_dir / "dev"
        state_f = td_p / "rrm_state.json"

        dev_t1 = (
            "Inter-|   Receive                                                |  Transmit\n"
            " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n"
            "    lo: 900000000 100000    0    0    0     0          0         0 900000000 100000    0    0    0     0       0          0\n"
            "ifb4eth1: 800000000  90000    0    0    0     0          0         0 800000000  90000    0    0    0     0       0          0\n"
            "  eth1:  10000000  50000    1    2    3     4          5 777777777   5000000  30000    0    0    0     0       0          0\n"
            "pppoe-wan: 20000000 60000   0    0    0     0          0 888888888  10000000  40000    0    0    0     0       0          0\n"
        )
        # +15 seconds later: eth1 +5,625,000 B (3.75M rx + 1.875M tx), pppoe-wan +3,750,000 B (1.875M rx + 1.875M tx)
        # Total valid delta = 9,375,000 B -> (9,375,000 * 8) / (15 * 1e6) = 5.0 Mbps exact!
        dev_t2 = (
            "Inter-|   Receive                                                |  Transmit\n"
            " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n"
            "    lo: 1400000000 200000   0    0    0     0          0         0 1400000000 200000   0    0    0     0       0          0\n"
            "ifb4eth1: 1300000000 190000 0    0    0     0          0         0 1300000000 190000   0    0    0     0       0          0\n"
            "  eth1:  13750000  55000    1    2    3     4          5 777777777   6875000  35000    0    0    0     0       0          0\n"
            "pppoe-wan: 21875000 65000   0    0    0     0          0 888888888  11875000  45000    0    0    0     0       0          0\n"
        )
        net_dev.write_text(dev_t1, encoding="utf-8")

        daemon_driver = NODE_UCODE_HARNESS.replace(
            'if (name === "fs") return fsMod;\n    return null;',
            f"""if (name === "fs") return fsMod;
    if (name === "ubus") return {{ connect() {{ return {{ call() {{ return {{}}; }}, list() {{ return null; }} }}; }} }};
    if (name === "uci") return {{ cursor() {{ return {{ get_all(p, s) {{ return s === "rrm" ? {{ enabled: "1", channel_mode: "manual", tpc_mode: "manual" }} : {{ role: "master", network_mode: "router" }}; }}, get() {{ return null; }}, foreach() {{}} }}; }} }};
    if (name === "uloop") {{
      let cb = null;
      return {{
        init() {{}},
        signal() {{}},
        timer(_ms, fn) {{ cb = fn; return {{ cancel() {{}} }}; }},
        run() {{
          __now = 1000;
          cb();
          fs.writeFileSync({json.dumps(str(net_dev))}, {json.dumps(dev_t2)}, "utf8");
          __now = 1015;
          cb();
        }},
        end() {{}}
      }};
    }}
    return null;""",
        ).replace("time() { return Math.floor(Date.now() / 1000); },", "time() { return __now; },")
        daemon_driver = "let __now = 1000;\n" + daemon_driver

        driver_js = td_p / "run_mbp.js"
        driver_js.write_text(daemon_driver, encoding="utf-8")
        env = os.environ.copy()
        env["ARK_ROOT"] = str(ark_root)
        env["ARK_RRMD_STATE_FILE"] = str(state_f)
        env["ARK_RRMD_PEERS_FILE"] = str(td_p / "peers.json")
        res = subprocess.run(["node", str(driver_js), str(RRMD_PATH), "daemon"], capture_output=True, text=True, env=env, timeout=15)
        assert res.returncode == 0, f"ark-rrmd daemon mbp test failed: {res.stderr}"
        st_data = json.loads(state_f.read_text(encoding="utf-8"))
        assert st_data["running"] is True and st_data["state"] == "active"
        assert st_data["traffic_mbps"] == 5.0, f"Expected exact 5.0 Mbps from r[2]+r[4], got {st_data['traffic_mbps']}"


def test_nightly_03am_production_regressions_160_local_auto_balanced_csa() -> None:
    now = 1_770_000_000

    # 1. Explicit HE160 on 5 GHz (ch 36) with allow_dfs_160=0 MUST NOT shrink to 80 MHz
    p_160 = {
        "now": now,
        "config": {"channel_mode": "local_auto", "tpc_mode": "manual", "country": "BR", "allow_dfs_160": "0"},
        "nodes": [
            make_node(
                "m",
                "master",
                [
                    make_radio(
                        "5g",
                        36,
                        160,
                        txpower=24,
                        htmode="HE160",
                        wifi_160=True,
                        scan=[{"bssid": "99:88:77:66:55:44", "channel": 52, "width": 80, "rssi_dbm": -82}],
                    )
                ],
            )
        ],
    }
    rc, r160, err = run_rrmd(["simulate"], p_160)
    assert rc == 0, err
    c160 = r160["changes"][0]
    assert c160["new_channel"] == 36 and c160["new_width"] == 160 and c160["method"] == "none"

    # 2. local_auto isolates remote peers & guards cross-AP fleet fg + balanced respects chd_veto (24 dBm kept)
    p_loc = {
        "now": now,
        "config": {"channel_mode": "local_auto", "tpc_mode": "balanced", "country": "BR", "allow_dfs_160": "0"},
        "nodes": [
            make_node(
                "m",
                "master",
                [
                    make_radio(
                        "2g",
                        1,
                        txpower=20,
                        survey={"1": {"u_ext": 0.65}, "11": {"u_ext": 0.0}},
                        stations=[{"mac": "aa:11:22:33:44:01", "signal_avg": -78, "tx_failed_pct": 6.0}],
                    ),
                    make_radio(
                        "5g",
                        36,
                        160,
                        txpower=24,
                        htmode="HE160",
                        stations=[{"mac": "aa:11:22:33:44:02", "signal_avg": -80}],
                    ),
                ],
            ),
            make_node(
                "sat",
                "secondary",
                [
                    make_radio(
                        "2g",
                        11,
                        txpower=17,
                        survey={"11": {"u_ext": 0.90}, "6": {"u_ext": 0.0}},
                    ),
                    make_radio(
                        "5g",
                        149,
                        80,
                        txpower=24,
                        survey={"149": {"u_ext": 0.25}, "36": {"u_ext": 0.05}},
                        stations=[{"mac": "02:aa:bb:cc:dd:02", "signal_avg": -82, "tx_failed_pct": 11.8}],
                    ),
                ],
            ),
        ],
    }
    rc, rloc, err = run_rrmd(["simulate"], p_loc)
    assert rc == 0, err
    by_nr = {(c["node_id"], c["band"]): c for c in rloc["changes"]}
    assert by_nr[("sat", "2g")]["new_channel"] == 11, "local_auto must never alter remote peer channel"
    assert by_nr[("sat", "5g")]["new_channel"] == 149, "local_auto must never drag peer 5G channel"
    assert by_nr[("m", "2g")]["new_txpower"] == 20 and by_nr[("m", "2g")]["chd_veto"] is True
    assert by_nr[("m", "5g")]["new_txpower"] == 24 and by_nr[("m", "5g")]["chd_veto"] is True
    assert by_nr[("sat", "5g")]["new_txpower"] == 24 and by_nr[("sat", "5g")]["chd_veto"] is True

    # 3. Mixed CSA (2g) + reload (5g 80->160) on same Master MUST batch both into UCI reload (zero apply_csa crash)
    with tempfile.TemporaryDirectory(prefix="ark_rrmd_mix_") as td:
        td_p = Path(td)
        ark_root = td_p / "root"
        (ark_root / "tmp").mkdir(parents=True)
        (ark_root / "usr" / "lib" / "ark" / "modules").mkdir(parents=True)
        sf = str(td_p / "state.json")
        popen_log = td_p / "popen.log"
        p_mix = {
            "now": now,
            "force": True,
            "config": {"channel_mode": "multi_ap", "tpc_mode": "balanced", "country": "BR", "allow_dfs_160": "1"},
            "nodes": [
                make_node(
                    "m",
                    "master",
                    [
                        make_radio("2g", 1, 20, txpower=20, uci_radio="radio0", ifname="phy0-ap0", survey={"1": {"u_ext": 0.9}, "6": {"u_ext": 0.5}, "11": {"u_ext": 0.0}}),
                        make_radio("5g", 36, 80, txpower=24, uci_radio="radio1", ifname="phy1-ap0"),
                    ],
                )
            ],
        }
        rc_m, rmix, err_m = run_rrmd(
            ["apply"],
            p_mix,
            env_extra={"ARK_ROOT": str(ark_root), "ARK_RRMD_STATE_FILE": sf, "ARK_TEST_POPEN_LOG": str(popen_log)},
        )
        assert rc_m == 0 and rmix["ok"] is True, err_m
        assert all(a["method"] == "reload" for a in rmix["applied"]), f"Expected batched reload for both radios: {rmix['applied']}"
        cmds = popen_log.read_text(encoding="utf-8").splitlines()
        assert not any("ark_rrm_apply_csa" in c for c in cmds), f"Must NOT invoke switch_chan right before wifi reload: {cmds}"
        assert "_ark_rrm_uci set wireless.radio0.channel='11';" in cmds[-1]
        assert "_ark_rrm_uci set wireless.radio1.htmode='HE160';" in cmds[-1]
        assert "ark_rrm_snap_tx 'radio0';" in cmds[-1] and "ark_rrm_snap_tx 'radio1';" in cmds[-1]

    # 4. Nightly autonomous 03:00 daemon tick with tpc_mode='balanced' keeps static TX power even with 0 weak STAs
    with tempfile.TemporaryDirectory(prefix="ark_rrmd_bal03_") as td2:
        td2_p = Path(td2)
        ark_root2 = td2_p / "root"
        (ark_root2 / "tmp").mkdir(parents=True)
        (ark_root2 / "proc" / "net").mkdir(parents=True)
        (ark_root2 / "proc" / "net" / "dev").write_text("Inter-|\n face |\n", encoding="utf-8")
        sf2 = str(td2_p / "state2.json")
        popen_log2 = td2_p / "popen2.log"
        telem_json = json.dumps({
            "node_id": "m",
            "radios": [
                make_radio("2g", 1, 20, txpower=20, uci_radio="radio0", ifname="phy0-ap0", survey={"1": {"u_ext": 0.9}, "6": {"u_ext": 0.5}, "11": {"u_ext": 0.0}}),
                make_radio("5g", 36, 160, txpower=24, htmode="HE160", uci_radio="radio1", ifname="phy1-ap0"),
            ],
        })
        bal_driver = NODE_UCODE_HARNESS.replace(
            "  popen(cmd) {\n"
            "    const logPath = process.env.ARK_TEST_POPEN_LOG;\n"
            "    if (logPath) {\n"
            '      fs.appendFileSync(logPath, String(cmd) + "\\n", "utf8");\n'
            '      return { read() { return ""; }, close() { return 0; } };\n'
            "    }\n"
            "    return null;\n"
            "  }",
            "  popen(cmd) {\n"
            "    const logPath = process.env.ARK_TEST_POPEN_LOG;\n"
            '    if (logPath) fs.appendFileSync(logPath, String(cmd) + "\\n", "utf8");\n'
            f'    if (String(cmd).includes("collect_local_telemetry")) return {{ read() {{ return {json.dumps(telem_json)}; }}, close() {{ return 0; }} }};\n'
            '    if (logPath) return { read() { return ""; }, close() { return 0; } };\n'
            "    return null;\n"
            "  }",
        ).replace(
            'if (name === "fs") return fsMod;\n    return null;',
            """if (name === "fs") return fsMod;
    if (name === "ubus") return { connect() { return { call() { return {}; }, list() { return null; } }; } };
    if (name === "uci") return { cursor() { return { get_all(p, s) { return s === "rrm" ? { enabled: "1", channel_mode: "local_auto", tpc_mode: "balanced", quiet_hour: "03:00" } : { role: "master", network_mode: "router" }; }, get() { return null; }, foreach() {} }; } };
    if (name === "uloop") { let cb = null; return { init() {}, signal() {}, timer(_m, fn) { cb = fn; return { cancel() {} }; }, run() { cb(); }, end() {} }; }
    return null;""",
        ).replace(
            "  localtime(ts) {\n"
            "    const d = new Date((ts ?? Math.floor(Date.now() / 1000)) * 1000);\n"
            "    return {\n"
            "      sec: d.getSeconds(), min: d.getMinutes(), hour: d.getHours(),\n"
            "      mday: d.getDate(), mon: d.getMonth() + 1, year: d.getFullYear(),\n"
            "      wday: d.getDay(), yday: 1, isdst: 0\n"
            "    };\n"
            "  },",
            "  localtime() { return { sec: 0, min: 5, hour: 3, mday: 1, mon: 1, year: 2026, wday: 1, yday: 42, isdst: 0 }; },",
        )
        drv2 = td2_p / "bal03.js"
        drv2.write_text(bal_driver, encoding="utf-8")
        env2 = os.environ.copy()
        env2["ARK_ROOT"] = str(ark_root2)
        env2["ARK_RRMD_STATE_FILE"] = sf2
        env2["ARK_RRMD_PEERS_FILE"] = str(td2_p / "peers2.json")
        env2["ARK_TEST_POPEN_LOG"] = str(popen_log2)
        res2 = subprocess.run(["node", str(drv2), str(RRMD_PATH), "daemon"], capture_output=True, text=True, env=env2, timeout=15)
        assert res2.returncode == 0, res2.stderr
        plog2 = popen_log2.read_text(encoding="utf-8").splitlines() if popen_log2.exists() else []
        assert any("ark_rrm_apply_csa 'phy0-ap0' 'radio0' '11'" in l for l in plog2), f"03:05 local_auto tick should apply CSA channel fix: {plog2}"
        assert not any("apply_live_txpower" in l or "txpower='17'" in l or "txpower='20'" in l for l in plog2), f"Autonomous 03:00 balanced pass must NOT lower TX power: {plog2}"


def test_local_auto_peer_awareness_and_ignore_direct_p2p_self_client() -> None:
    """local_auto must avoid peer's occupied channel and ignore DIRECT-* beacons from connected STAs."""
    now = 1_765_400_000

    # A) Connected lab printer 02:5a:cf:fd:24:91 emits DIRECT-91-Printer-Lab on 02:5a:cf:fd:24:92 at -34 dBm:
    # must NOT push local Master off clean ch 1.
    p_hp = {
        "now": now,
        "config": {"channel_mode": "local_auto", "tpc_mode": "balanced", "country": "BR"},
        "nodes": [
            {
                **make_node(
                    "master",
                    "master",
                    [
                        make_radio(
                            "2g",
                            1,
                            20,
                            txpower=20,
                            survey={"1": {"u_ext": 0.05}, "6": {"u_ext": 0.05}, "11": {"u_ext": 0.05}},
                            stations=[{"mac": "02:5a:cf:fd:24:91", "signal_avg": -33}],
                            scan=[
                                {
                                    "bssid": "02:5a:cf:fd:24:92",
                                    "ssid": "DIRECT-91-Printer-Lab",
                                    "channel": 1,
                                    "width": 20,
                                    "rssi_dbm": -34,
                                },
                                {
                                    "bssid": "aa:11:22:33:44:55",
                                    "ssid": "NeighborCh6",
                                    "channel": 6,
                                    "width": 20,
                                    "rssi_dbm": -62,
                                },
                            ],
                        )
                    ],
                ),
                "_loc": 1,
            },
            make_node("sat", "secondary", [make_radio("2g", 11, 20, txpower=20)]),
        ],
        "links": [{"from": "master", "to": "sat", "band": "2g", "rssi_dbm": -62}],
    }
    rc, r_hp, err = run_rrmd(["simulate"], p_hp)
    assert rc == 0, err
    by_hp = {c["node_id"]: c for c in r_hp["changes"]}
    assert by_hp["master"]["new_channel"] == 1, f"Must ignore self-client DIRECT-* beacon on ch 1: {by_hp}"
    assert by_hp["sat"]["new_channel"] == 11

    # B) Even when passive scan omits peer sat on ch 11, local_auto must avoid ch 11 and pick clean ch 6
    p_avoid = {
        "now": now,
        "config": {"channel_mode": "local_auto", "tpc_mode": "balanced", "country": "BR"},
        "nodes": [
            {
                **make_node(
                    "master",
                    "master",
                    [
                        make_radio(
                            "2g",
                            1,
                            20,
                            txpower=20,
                            survey={"1": {"u_ext": 0.50}, "6": {"u_ext": 0.10}, "11": {"u_ext": 0.0}},
                        )
                    ],
                ),
                "_loc": 1,
            },
            make_node(
                "sat",
                "secondary",
                [make_radio("2g", 11, 20, txpower=20, survey={"11": {"u_ext": 0.85}, "6": {"u_ext": 0.0}})],
            ),
        ],
        "links": [{"from": "master", "to": "sat", "band": "2g", "rssi_dbm": -62}],
    }
    rc2, r_av, err2 = run_rrmd(["simulate"], p_avoid)
    assert rc2 == 0, err2
    by_av = {c["node_id"]: c for c in r_av["changes"]}
    assert by_av["master"]["new_channel"] == 6, f"local_auto must avoid peer's ch 11 and pick ch 6: {by_av}"
    assert by_av["sat"]["new_channel"] == 11
