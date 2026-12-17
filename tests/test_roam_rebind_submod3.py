#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ARK Router TDD Suite — Sub-module 3 of ark-roam-rebind.uc
(Peer-Verified 5/6 GHz Sticky Client Safety Net) + Packaging & Postinst Verification
for Smart RRM artifacts across Makefile, build-apk-mac.py, and build-ipk-mac.py.
"""
import importlib.util
import io
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
REBIND_UC = REPO_DIR / "root" / "usr" / "lib" / "ark" / "ark-roam-rebind.uc"
REBIND_INIT = REPO_DIR / "root" / "etc" / "init.d" / "ark-roam-rebind"
MAKEFILE = REPO_DIR / "Makefile"
BUILD_APK = REPO_DIR / "scripts" / "build-apk-mac.py"
BUILD_IPK = REPO_DIR / "scripts" / "build-ipk-mac.py"
SCRIPTS_DIR = REPO_DIR / "scripts"

NODE_UC_HARNESS = r"""
const assert = require('node:assert/strict');
const nodeFs = require('node:fs');
const nodeOs = require('node:os');
const nodePath = require('node:path');
const vm = require('node:vm');

const UC_PATH = process.argv[1];
const RAW_SRC = nodeFs.readFileSync(UC_PATH, 'utf8');

function transpilePosixRegexLiteral(rxLiteral) {
    const lastSlash = rxLiteral.lastIndexOf('/');
    const body = rxLiteral.slice(1, lastSlash);
    const flags = rxLiteral.slice(lastSlash + 1);
    if (/\(\?/.test(body)) throw new SyntaxError('musl POSIX ERE forbids (?...) in ucode regex: ' + rxLiteral);
    if (/\\x00/.test(body)) throw new SyntaxError('ucode POSIX ERE forbids \\x00 in regex: ' + rxLiteral);
    const posixMap = {
        '[:space:]': '\\x20\\t\\n\\v\\f\\r', '[:digit:]': '0-9', '[:xdigit:]': '0-9A-Fa-f',
        '[:alpha:]': 'A-Za-z', '[:alnum:]': 'A-Za-z0-9', '[:upper:]': 'A-Z',
        '[:lower:]': 'a-z', '[:cntrl:]': '\\x00-\\x1f\\x7f'
    };
    let out = '', i = 0, n = body.length;
    while (i < n) {
        if (body[i] === '\\') { out += body.slice(i, i + 2); i += 2; continue; }
        if (body[i] === '[') {
            out += '['; i++;
            if (i < n && body[i] === '^') { out += '^'; i++; }
            if (i < n && body[i] === ']') { out += '\\]'; i++; }
            while (i < n && body[i] !== ']') {
                if (body.startsWith('[:', i)) {
                    const end = body.indexOf(':]', i + 2);
                    if (end !== -1) {
                        const cls = body.slice(i, end + 2);
                        if (!posixMap[cls]) throw new SyntaxError('Unsupported POSIX class ' + cls + ' in ' + rxLiteral);
                        out += posixMap[cls]; i = end + 2; continue;
                    }
                }
                if (body[i] === '\\') {
                    if (body[i + 1] !== '/') throw new SyntaxError('musl POSIX ERE treats \\ escapes literally inside [...]: ' + rxLiteral);
                    out += '\\/'; i += 2; continue;
                }
                out += body[i++];
            }
            if (i < n && body[i] === ']') { out += ']'; i++; }
            continue;
        }
        out += body[i++];
    }
    return '/' + out + '/' + flags;
}

function transpileUcode(src) {
    let code = src.replace(/^#!.*\n/, '');
    let out = '', i = 0, n = code.length, prevTok = 'START';
    while (i < n) {
        const ch = code[i];
        if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n') { out += code[i++]; continue; }
        if (code.startsWith('//', i)) { while (i < n && code[i] !== '\n') out += code[i++]; continue; }
        if (code.startsWith('/*', i)) {
            out += '/*'; i += 2;
            while (i < n && !code.startsWith('*/', i)) out += code[i++];
            if (i < n) { out += '*/'; i += 2; }
            continue;
        }
        if (ch === '"' || ch === "'") {
            const q = ch; out += code[i++];
            while (i < n) {
                const c = code[i++]; out += c;
                if (c === '\\' && i < n) out += code[i++];
                else if (c === q) break;
            }
            prevTok = 'VAL'; continue;
        }
        if (ch === '/' && (prevTok === 'START' || prevTok === 'OP' || prevTok === 'KW')) {
            const start = i; i++; let inCls = false;
            while (i < n) {
                const rc = code[i];
                if (rc === '\\') { i += 2; continue; }
                if (rc === '[' && !inCls) {
                    inCls = true; i++;
                    if (i < n && code[i] === '^') i++;
                    if (i < n && code[i] === ']') i++;
                    continue;
                }
                if (inCls && code.startsWith('[:', i)) {
                    const endCc = code.indexOf(':]', i + 2);
                    if (endCc !== -1) { i = endCc + 2; continue; }
                }
                if (rc === ']' && inCls) { inCls = false; i++; continue; }
                if (rc === '/' && !inCls) { i++; while (i < n && /[A-Za-z]/.test(code[i])) i++; break; }
                i++;
            }
            out += transpilePosixRegexLiteral(code.slice(start, i));
            prevTok = 'VAL'; continue;
        }
        if (code.startsWith('for', i) && (i === 0 || !/[A-Za-z0-9_$]/.test(code[i - 1]))) {
            const slice = code.slice(i);
            const m = slice.match(/^for\s*\(\s*let\s+([A-Za-z_]\w*)(?:\s*,\s*([A-Za-z_]\w*))?\s+in\s+/);
            if (m) {
                let j = i + m[0].length, depth = 1;
                while (j < n && depth > 0) {
                    const c = code[j];
                    if (c === '(') depth++;
                    else if (c === ')') depth--;
                    if (depth > 0) j++;
                }
                const expr = transpileUcode(code.slice(i + m[0].length, j));
                out += m[2]
                    ? `for (let [${m[1]}, ${m[2]}] of __uc_kv(${expr}))`
                    : `for (let ${m[1]} of __uc_iter(${expr}))`;
                i = j + 1; prevTok = 'OP'; continue;
            }
        }
        if (/[A-Za-z_$]/.test(ch)) {
            const j = i;
            while (i < n && /[A-Za-z0-9_$]/.test(code[i])) out += code[i++];
            const ident = code.slice(j, i);
            prevTok = ['return', 'case', 'throw', 'in', 'delete', 'typeof', 'else'].includes(ident) ? 'KW' : 'VAL';
            continue;
        }
        if (/[0-9]/.test(ch)) {
            while (i < n && /[A-Za-z0-9_.]/.test(code[i])) out += code[i++];
            prevTok = 'VAL'; continue;
        }
        out += code[i++];
        prevTok = (ch === ')' || ch === ']') ? 'VAL' : 'OP';
    }
    return out;
}

const JS_SRC = transpileUcode(RAW_SRC);

function formatSprintf(fmt, args) {
    let idx = 0;
    return String(fmt).replace(/%(0?\d*)([Jdsx])/g, (_, pad, spec) => {
        const v = args[idx++];
        if (spec === 'J') return JSON.stringify(v);
        if (spec === 'd') return String(Math.trunc(Number(v) || 0));
        if (spec === 'x') {
            let h = (Math.trunc(Number(v) || 0) >>> 0).toString(16);
            if (pad && pad.startsWith('0')) h = h.padStart(parseInt(pad, 10), '0');
            return h;
        }
        return String(v ?? '');
    });
}

function runUc(argv, envMap) {
    class UcExit { constructor(code) { this.code = code; } }
    let stdout = '';
    const env = Object.assign({}, envMap || {});

    const ucFs = {
        readfile(p) { try { return nodeFs.readFileSync(p, 'utf8'); } catch (e) { return null; } },
        stat(p) { try { const st = nodeFs.statSync(p); return { type: st.isDirectory() ? 'directory' : 'file', size: st.size }; } catch (e) { return null; } },
        lstat(p) { try { const st = nodeFs.lstatSync(p); return { type: st.isSymbolicLink() ? 'link' : (st.isDirectory() ? 'directory' : 'file') }; } catch (e) { return null; } },
        readlink(p) { try { return nodeFs.readlinkSync(p); } catch (e) { return null; } },
        mkdir(p, m) { try { nodeFs.mkdirSync(p, { mode: m || 0o700 }); return true; } catch (e) { return false; } },
        unlink(p) { try { nodeFs.unlinkSync(p); return true; } catch (e) { return false; } },
        rmdir(p) { try { nodeFs.rmdirSync(p); return true; } catch (e) { return false; } },
        lsdir(p) { try { return nodeFs.readdirSync(p); } catch (e) { return null; } },
        rename(a, b) { try { nodeFs.renameSync(a, b); return true; } catch (e) { return false; } },
        open(p, mode, perm) {
            let buf = '';
            return {
                write(t) { buf += String(t); },
                close() { nodeFs.writeFileSync(p, buf, { mode: perm || 0o600 }); }
            };
        },
        popen() { return null; }
    };

    const ctx = {
        ARGV: argv,
        require(m) {
            if (m === 'fs') return ucFs;
            throw new Error('module unavailable: ' + m);
        },
        getenv(k) { return env[k] !== undefined ? env[k] : null; },
        replace(s, pat, rep) { return String(s ?? '').replace(pat, rep); },
        int(v) { const n = parseInt(v, 10); return Number.isNaN(n) ? 0 : n; },
        split(s, sep) { return String(s ?? '').split(sep); },
        type(v) {
            if (v === null || v === undefined) return null;
            if (Array.isArray(v)) return 'array';
            if (typeof v === 'number') return Number.isInteger(v) ? 'int' : 'double';
            if (typeof v === 'boolean') return 'bool';
            if (typeof v === 'string') return 'string';
            if (typeof v === 'object') return 'object';
            return typeof v;
        },
        match(s, rx) { return String(s ?? '').match(rx); },
        trim(s) { return String(s ?? '').trim(); },
        lc(s) { return String(s ?? '').toLowerCase(); },
        substr(s, a, b) { return b === undefined ? String(s ?? '').slice(a) : String(s ?? '').slice(a, a + b); },
        index(s, sub) { return String(s ?? '').indexOf(sub); },
        time() { return Math.floor(Date.now() / 1000); },
        push(arr, v) { arr.push(v); return arr.length; },
        length(v) { return v == null ? 0 : (Array.isArray(v) || typeof v === 'string' ? v.length : Object.keys(v).length); },
        keys(o) { return o && typeof o === 'object' ? Object.keys(o) : []; },
        sort(a) { return [...a].sort(); },
        slice(a, n) { return a.slice(n); },
        filter(a, fn) { return a.filter(fn); },
        ord(s, i) { return String(s).charCodeAt(i || 0); },
        hex(s) { return parseInt(String(s), 16) || 0; },
        sprintf(fmt, ...args) { return formatSprintf(fmt, args); },
        printf(fmt, ...args) { stdout += formatSprintf(fmt, args); },
        json(s) { return JSON.parse(s); },
        warn() {},
        exit(code) { throw new UcExit(code); },
        __uc_kv(o) {
            if (!o || typeof o !== 'object') return [];
            if (Array.isArray(o)) return o.map((v, i) => [i, v]);
            return Object.entries(o);
        },
        __uc_iter(v) {
            if (!v) return [];
            if (Array.isArray(v)) return v;
            if (typeof v === 'object') return Object.keys(v);
            return [];
        }
    };

    let code = 0;
    try {
        vm.runInNewContext(JS_SRC, ctx, { filename: 'ark-roam-rebind.uc' });
    } catch (e) {
        if (e instanceof UcExit) code = e.code;
        else throw e;
    }
    return { code, stdout };
}

const cmd = process.argv[2];
if (cmd === 'selftest') {
    const r = runUc(['selftest'], {});
    process.stdout.write(r.stdout);
    process.exit(r.code);
}
const specPath = process.argv[3];
const stateDir = process.argv[4];
nodeFs.mkdirSync(stateDir, { recursive: true });
const r = runUc(['tick'], { ARK_REBIND_STATE_DIR: stateDir, ARK_REBIND_MOCK_JSON: specPath });
process.stdout.write(r.stdout);
process.exit(r.code);
"""


def _find_apk_bin():
    return shutil.which("apk") or (
        "/Users/user/.antigravity-tools-env/bin/apk"
        if os.path.isfile("/Users/user/.antigravity-tools-env/bin/apk")
        else None
    )


def _parse_adbdump_modes(dump_text):
    modes = {}
    cur_section = None
    cur_dir = None
    cur_file = None
    in_file_acl = False
    for raw in dump_text.splitlines():
        line = raw.rstrip("\r\n")
        if not line or line.startswith("#"):
            continue
        if not line.startswith(" "):
            cur_section = line.split(":", 1)[0].strip()
            cur_dir = None
            cur_file = None
            in_file_acl = False
            continue
        if cur_section != "paths":
            continue
        if line.startswith("  - "):
            cur_file = None
            in_file_acl = False
            m_dir = re.match(r"^\s{2}-\s+name:\s*(.+)$", line)
            cur_dir = m_dir.group(1).strip().strip("/") if m_dir else ""
        elif line.startswith("      - name:"):
            fname = line.split("name:", 1)[1].strip()
            cur_file = f"{cur_dir}/{fname}" if cur_dir else fname
            modes[cur_file] = "0644"  # ADB default mode for regular files when acl.mode is omitted
            in_file_acl = False
        elif re.match(r"^\s{8}acl:\s*$", line):
            in_file_acl = True
        elif in_file_acl and cur_file is not None:
            m_kv = re.match(r"^\s{10}([a-z]+):\s*(.+)$", line)
            if m_kv:
                if m_kv.group(1) == "mode":
                    modes[cur_file] = m_kv.group(2).strip()
            elif not line.startswith("          "):
                in_file_acl = False
    return modes


def _load_py_module(path: Path, name: str):
    if str(SCRIPTS_DIR) not in sys.path:
        sys.path.insert(0, str(SCRIPTS_DIR))
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _make_exec(path: Path, body: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


class TestRoamRebindSubmod3(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="ark_s3_"))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _base_tick(self, t, **overrides):
        sysfs = {
            "phy0-ap0": {"master": "br-lan", "ifindex": 11},
            "phy1-ap0": {"master": "br-lan", "ifindex": 12},
            "phy2-ap0": {"master": "br-lan", "ifindex": 13},
            "lan3": {"master": "br-lan", "ifindex": 5},
        }
        li = {
            "hostapd.phy0-ap0": {"ssid": "CASA_ARK", "freq": 2412},
            "hostapd.phy1-ap0": {"ssid": "Casa_Ark_5G", "freq": 5180},
            "hostapd.phy2-ap0": {"ssid": "Casa_Ark_6G", "freq": 6135},
        }
        rh = {"192.168.73.1": {"id": 1001}}
        ri = {
            "192.168.73.1#hostapd.phy0-ap0": {
                "ssid": "CASA_ARK", "freq": 2462, "bssid": "aa:bb:cc:dd:ee:01",
                "max_assoc": 0, "n_assoc": 1,
            },
            "192.168.73.1#hostapd.phy1-ap0": {
                "ssid": "Casa_Ark_5G", "freq": 5745, "bssid": "aa:bb:cc:dd:ee:02",
                "max_assoc": 0, "n_assoc": 2,
                "rrm_nr": ["aa:bb:cc:dd:ee:02", "Casa_Ark_5G", "aabbccddee02ef1900007c9509"],
            },
            "192.168.73.1#hostapd.phy2-ap0": {
                "ssid": "Casa_Ark_6G", "freq": 6295, "bssid": "aa:bb:cc:dd:ee:03",
                "max_assoc": 0, "n_assoc": 1,
            },
        }
        usteer = {
            "get_config": {"local_mode": False},
            "local_info": li,
            "remote_hosts": rh,
            "remote_info": ri,
            "get_clients": {},
            "connected_clients": {},
        }
        if "usteer" in overrides:
            usteer.update(overrides.pop("usteer"))
        tick = {
            "now": t,
            "uptime": 500,
            "boot_id": "boot-s3-1",
            "qsdk": False,
            "mutation_lock": False,
            "config": {"iot_rebind_enabled": "1", "local_mode": "0"},
            "usteer": usteer,
            "hostapd": {},
            "hostapd_btm": {"phy0-ap0": True, "phy1-ap0": True, "phy2-ap0": True},
            "sysfs": sysfs,
            "fdb": [],
            "nl80211": {},
        }
        tick.update(overrides)
        return tick

    def _run_ticks(self, name, ticks, state_dir=None):
        sdir = Path(state_dir) if state_dir else (self.tmp / name)
        sdir.mkdir(parents=True, exist_ok=True)
        spec_path = sdir / "mock.json"
        spec_path.write_text(json.dumps({"ticks": ticks}), encoding="utf-8")

        ucode_bin = shutil.which("ucode")
        if ucode_bin:
            env = os.environ.copy()
            env["ARK_REBIND_STATE_DIR"] = str(sdir)
            env["ARK_REBIND_MOCK_JSON"] = str(spec_path)
            r = subprocess.run([ucode_bin, str(REBIND_UC), "tick"], capture_output=True, text=True, env=env, timeout=15)
        else:
            r = subprocess.run(
                ["node", "-e", NODE_UC_HARNESS, str(REBIND_UC), "tick", str(spec_path), str(sdir)],
                capture_output=True, text=True, timeout=15,
            )
        self.assertEqual(r.returncode, 0, f"{name} failed:\nstdout={r.stdout}\nstderr={r.stderr}")
        out = json.loads(r.stdout)
        state_json = json.loads((sdir / "state.json").read_text(encoding="utf-8")) if (sdir / "state.json").is_file() else {}
        status_json = json.loads((sdir / "status.json").read_text(encoding="utf-8")) if (sdir / "status.json").is_file() else {}
        return out, status_json, state_json, sdir

    # ------------------------------------------------------------------
    # 1. Conservative profile = OFF (0 actions in 5/6 GHz)
    # ------------------------------------------------------------------
    def test_01_conservative_profile_disables_submod3_while_preserving_submod1_and_2(self):
        mac5 = "aa:11:22:33:44:01"
        mac6 = "aa:11:22:33:44:02"
        mac2 = "aa:11:22:33:44:03"
        gc = {
            mac5: {"hostapd.phy1-ap0": {"connected": True, "signal": -88}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -58}},
            mac6: {"hostapd.phy2-ap0": {"connected": True, "signal": -89}, "192.168.73.1#hostapd.phy2-ap0": {"connected": False, "signal": -60}},
            mac2: {"hostapd.phy0-ap0": {"connected": True, "signal": -76}, "192.168.73.1#hostapd.phy0-ap0": {"connected": False, "signal": -60}},
        }
        hostapd = {
            "phy0-ap0": {"clients": {mac2: {"signal": -76, "ht": True, "vht": False, "he": False, "extended_capabilities": [], "bytes": {"rx": 100, "tx": 100}, "packets": {"rx": 2, "tx": 2}}}},
            "phy1-ap0": {"clients": {mac5: {"signal": -88, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10, "tx": 10}, "packets": {"rx": 1, "tx": 1}}}},
            "phy2-ap0": {"clients": {mac6: {"signal": -89, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10, "tx": 10}, "packets": {"rx": 1, "tx": 1}}}},
        }
        nl = {"phy0-ap0": {mac2: {"inactive_time": 1000, "connected_time": 200}}}
        ticks = [
            self._base_tick(1000 + i * 3, roaming={"profile": "conservative"}, usteer={"get_clients": gc}, hostapd=hostapd, nl80211=nl)
            for i in range(5)
        ]
        out, status_j, state_j, _ = self._run_ticks("conservative_off", ticks)

        # Zero actions for 5/6 GHz clients
        s56_acts = [a for a in out["actions"] if a["addr"] in (mac5, mac6)]
        self.assertEqual(s56_acts, [], f"conservative must perform 0 actions in 5/6 GHz: {s56_acts}")
        self.assertEqual(status_j["roaming_profile"], "conservative")
        self.assertEqual(status_j["sticky56_btm_sent"], 0)
        self.assertEqual(status_j["sticky56_rebinds"], 0)
        self.assertEqual(state_j.get("sticky56_rebinds", 0), 0)

        # Sub-module 2 (2.4 GHz IoT rebind) still operated untouched
        iot_acts = [a for a in out["actions"] if a["addr"] == mac2]
        self.assertEqual(len(iot_acts), 1, "Sub-module 2 2.4 GHz IoT rebind must remain intact in conservative")
        self.assertEqual(iot_acts[0]["ban_time"], 6000)

    # ------------------------------------------------------------------
    # 2. Residential profile (-82 / -72 / +10 dB, 3 consecutive cycles) + 6 GHz
    # ------------------------------------------------------------------
    def test_02_residential_thresholds_3_cycles_hysteresis_and_6ghz(self):
        mac = "bb:11:22:33:44:01"
        h_cli = lambda sig: {"phy1-ap0": {"clients": {mac: {"signal": sig, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10, "tx": 10}, "packets": {"rx": 1, "tx": 1}}}}}
        gc_cli = lambda lsig, psig: {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": lsig}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": psig}}}

        # Boundary checks: -82 exact (NOT < -82) and peer -73 (NOT >= -72) -> 0 actions
        ticks_bound = [
            self._base_tick(2000 + i * 3, usteer={"get_clients": gc_cli(-82, -65)}, hostapd=h_cli(-82))
            for i in range(4)
        ] + [
            self._base_tick(2020 + i * 3, usteer={"get_clients": gc_cli(-85, -73)}, hostapd=h_cli(-85))
            for i in range(4)
        ]
        out_b, _, _, _ = self._run_ticks("res_bounds", ticks_bound)
        self.assertEqual(out_b["actions"], [], f"Residential boundary violations must produce 0 actions: {out_b['actions']}")

        # Hysteresis reset: 2 weak ticks (-83), 1 strong tick (-79), then 2 weak ticks -> still 0; 3rd consecutive weak tick -> Firm BTM!
        ticks_hyst = [
            self._base_tick(2100, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),  # hit 1
            self._base_tick(2103, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),  # hit 2
            self._base_tick(2106, usteer={"get_clients": gc_cli(-79, -65)}, hostapd=h_cli(-79)),  # reset -> 0
            self._base_tick(2109, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),  # hit 1
            self._base_tick(2112, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),  # hit 2 (still 0 actions)
        ]
        out_h2, _, _, sdir = self._run_ticks("res_hyst", ticks_hyst)
        self.assertEqual(out_h2["actions"], [], "Must wait for 3 consecutive weak ticks (9s)")

        # Full 3 consecutive ticks (-83 local, -72 peer, delta=11 >= 10) -> Firm BTM on tick 3
        ticks_3 = [
            self._base_tick(2200, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),
            self._base_tick(2203, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),
            self._base_tick(2206, usteer={"get_clients": gc_cli(-83, -72)}, hostapd=h_cli(-83)),
        ]
        out_3, st_3, _, _ = self._run_ticks("res_3ticks", ticks_3)
        self.assertEqual(len(out_3["actions"]), 1)
        self.assertEqual(out_3["actions"][0]["ts"], 2206)
        self.assertEqual(out_3["actions"][0]["method"], "bss_transition_request")
        self.assertEqual(st_3["roaming_profile"], "residential")
        self.assertEqual(st_3["sticky56_btm_sent"], 1)

        # 6 GHz (freq 6135 MHz) with synthesized RRM NR (remote_info has bssid/freq without pre-built rrm_nr)
        mac6 = "bb:11:22:33:44:06"
        gc6 = {mac6: {"hostapd.phy2-ap0": {"connected": True, "signal": -84}, "192.168.73.1#hostapd.phy2-ap0": {"connected": False, "signal": -68}}}
        h6 = {"phy2-ap0": {"clients": {mac6: {"signal": -84, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10, "tx": 10}, "packets": {"rx": 1, "tx": 1}}}}}
        ticks_6 = [self._base_tick(2300 + i * 3, usteer={"get_clients": gc6}, hostapd=h6) for i in range(3)]
        out_6, _, _, _ = self._run_ticks("res_6ghz", ticks_6)
        self.assertEqual(len(out_6["actions"]), 1)
        act6 = out_6["actions"][0]
        self.assertEqual(act6["method"], "bss_transition_request")
        self.assertEqual(act6["iface"], "phy2-ap0")
        self.assertEqual(len(act6["neighbors"]), 1)
        self.assertRegex(act6["neighbors"][0], r"^aabbccddee03[0-9a-f]{14}$")

    # ------------------------------------------------------------------
    # 3. Dense profile (-78 / -70 / +8 dB, 3 consecutive cycles)
    # ------------------------------------------------------------------
    def test_03_dense_profile_thresholds(self):
        mac = "cc:11:22:33:44:01"
        h_cli = lambda sig: {"phy1-ap0": {"clients": {mac: {"signal": sig, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10, "tx": 10}, "packets": {"rx": 1, "tx": 1}}}}}
        gc_cli = lambda lsig, psig: {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": lsig}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": psig}}}

        # -79 local / -70 peer -> 0 actions in residential, fires on tick 3 in dense!
        ticks_res = [self._base_tick(3000 + i * 3, roaming={"profile": "residential"}, usteer={"get_clients": gc_cli(-79, -70)}, hostapd=h_cli(-79)) for i in range(4)]
        out_res, _, _, _ = self._run_ticks("dense_vs_res", ticks_res)
        self.assertEqual(out_res["actions"], [], "-79 dBm must NOT trigger under residential (< -82)")

        # Dense boundary checks: -78 exact (NOT < -78) and peer -71 (NOT >= -70) -> 0 actions
        ticks_db = [
            self._base_tick(3100 + i * 3, roaming={"profile": "dense"}, usteer={"get_clients": gc_cli(-78, -65)}, hostapd=h_cli(-78))
            for i in range(4)
        ] + [
            self._base_tick(3120 + i * 3, roaming={"profile": "dense"}, usteer={"get_clients": gc_cli(-80, -71)}, hostapd=h_cli(-80))
            for i in range(4)
        ]
        out_db, _, _, _ = self._run_ticks("dense_bounds", ticks_db)
        self.assertEqual(out_db["actions"], [], f"Dense boundary violations must produce 0 actions: {out_db['actions']}")

        # Dense trigger: -79 local, -70 peer (delta=9 >= 8), 3 consecutive ticks
        ticks_ok = [self._base_tick(3200 + i * 3, roaming={"profile": "dense"}, usteer={"get_clients": gc_cli(-79, -70)}, hostapd=h_cli(-79)) for i in range(3)]
        out_ok, st_ok, _, _ = self._run_ticks("dense_fire", ticks_ok)
        self.assertEqual(len(out_ok["actions"]), 1)
        self.assertEqual(out_ok["actions"][0]["method"], "bss_transition_request")
        self.assertEqual(out_ok["actions"][0]["ts"], 3206)
        self.assertEqual(st_ok["roaming_profile"], "dense")

    # ------------------------------------------------------------------
    # 4. Golden rule: isolated edge client (0 peers or peer < floor) -> NEVER kicks
    # ------------------------------------------------------------------
    def test_04_isolated_edge_client_never_disconnected(self):
        mac_iso = "dd:11:22:33:44:01"
        mac_weakpeer = "dd:11:22:33:44:02"
        mac_diffssid = "dd:11:22:33:44:03"
        ri_extra = {
            "192.168.73.1#hostapd.phy1-ap0": {"ssid": "Casa_Ark_5G", "freq": 5745, "bssid": "aa:bb:cc:dd:ee:02", "max_assoc": 0, "n_assoc": 1},
            "192.168.73.1#hostapd.phy1-ap1": {"ssid": "Other_SSID", "freq": 5745, "bssid": "aa:bb:cc:dd:ee:09", "max_assoc": 0, "n_assoc": 1},
        }
        gc = {
            mac_iso: {"hostapd.phy1-ap0": {"connected": True, "signal": -89}},
            mac_weakpeer: {"hostapd.phy1-ap0": {"connected": True, "signal": -89}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -75}},
            mac_diffssid: {"hostapd.phy1-ap0": {"connected": True, "signal": -89}, "192.168.73.1#hostapd.phy1-ap1": {"connected": False, "signal": -55}},
        }
        hostapd = {
            "phy1-ap0": {
                "clients": {
                    mac_iso: {"signal": -89, "extended_capabilities": [0, 0, 8]},
                    mac_weakpeer: {"signal": -89, "extended_capabilities": [0, 0, 8]},
                    mac_diffssid: {"signal": -89, "extended_capabilities": [0, 0, 8]},
                }
            }
        }
        for prof in ("residential", "dense"):
            ticks = [
                self._base_tick(4000 + i * 3, roaming={"profile": prof}, usteer={"remote_info": ri_extra, "get_clients": gc}, hostapd=hostapd)
                for i in range(6)
            ]
            out, st, _, _ = self._run_ticks(f"isolated_{prof}", ticks)
            self.assertEqual(out["actions"], [], f"Isolated/weak-peer/other-SSID clients must NEVER be kicked ({prof}): {out['actions']}")
            self.assertEqual(st["sticky56_btm_sent"], 0)
            self.assertEqual(st["sticky56_rebinds"], 0)

    # ------------------------------------------------------------------
    # 5. VoIP / Interactive Burst Gate vetoes rebind during active calls
    # ------------------------------------------------------------------
    def test_05_voip_gate_vetoes_during_voice_call_and_resumes_after(self):
        mac = "ee:11:22:33:44:01"
        gc = {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": -85}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -62}}}

        # Case A: Classic RTP VoIP (40 pps, 160 B/pkt -> 19200 B / 120 pkts per 3s tick)
        voip_ticks = []
        for i in range(6):
            rx_b = i * 9600
            tx_b = i * 9600
            rx_p = i * 60
            tx_p = i * 60
            h = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": rx_b, "tx": tx_b}, "packets": {"rx": rx_p, "tx": tx_p}}}}}
            nl = {"phy1-ap0": {mac: {"inactive_time": 20, "connected_time": 300 + i * 3}}}
            voip_ticks.append(self._base_tick(5000 + i * 3, usteer={"get_clients": gc}, hostapd=h, nl80211=nl))
        # Call ends: 3 quiet ticks (1 pps) -> should steer cleanly on 3rd quiet tick
        base_b, base_p = 5 * 9600, 5 * 60
        for j in range(1, 4):
            h = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": base_b + j * 100, "tx": base_b + j * 100}, "packets": {"rx": base_p + j, "tx": base_p + j}}}}}
            nl = {"phy1-ap0": {mac: {"inactive_time": 900, "connected_time": 320 + j * 3}}}
            voip_ticks.append(self._base_tick(5015 + j * 3, usteer={"get_clients": gc}, hostapd=h, nl80211=nl))

        out_a, _, _, _ = self._run_ticks("voip_rtp", voip_ticks)
        self.assertEqual(len(out_a["actions"]), 1, f"Must veto all VoIP ticks and act only after call ends: {out_a['actions']}")
        self.assertEqual(out_a["actions"][0]["ts"], 5024)
        self.assertEqual(out_a["actions"][0]["method"], "bss_transition_request")

        # Case B: Lower-cadence DTX voice (20 pps, 150 B/pkt, inactive_time=100ms < 500ms) -> VETO
        dtx_ticks = []
        for i in range(5):
            h = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": i * 4500, "tx": i * 4500}, "packets": {"rx": i * 30, "tx": i * 30}}}}}
            nl = {"phy1-ap0": {mac: {"inactive_time": 100, "connected_time": 300 + i * 3}}}
            dtx_ticks.append(self._base_tick(5200 + i * 3, usteer={"get_clients": gc}, hostapd=h, nl80211=nl))
        out_b, _, _, _ = self._run_ticks("voip_dtx", dtx_ticks)
        self.assertEqual(out_b["actions"], [], f"Active DTX voice (<500ms inactive + 20 pps small pkts) must be vetoed: {out_b['actions']}")

        # Case C: Bulk download (100 pps, 1400 B/pkt >= 350 B) -> NOT VoIP, steers normally
        bulk_ticks = []
        for i in range(4):
            h = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": i * 420000, "tx": 0}, "packets": {"rx": i * 300, "tx": 0}}}}}
            nl = {"phy1-ap0": {mac: {"inactive_time": 10, "connected_time": 300 + i * 3}}}
            bulk_ticks.append(self._base_tick(5300 + i * 3, usteer={"get_clients": gc}, hostapd=h, nl80211=nl))
        out_c, _, _, _ = self._run_ticks("voip_not_bulk", bulk_ticks)
        self.assertGreaterEqual(len(out_c["actions"]), 1, "Large-packet bulk download must not false-positive VoIP gate")
        self.assertEqual(out_c["actions"][0]["method"], "bss_transition_request")

        # Case D: VoIP starts right after Firm BTM was sent -> vetoes fallback del_client!
        h_idle = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 100, "tx": 100}, "packets": {"rx": 2, "tx": 2}}}}}
        h_call = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10100, "tx": 10100}, "packets": {"rx": 62, "tx": 62}}}}}
        ticks_d = [
            self._base_tick(5400, usteer={"get_clients": gc}, hostapd=h_idle),
            self._base_tick(5403, usteer={"get_clients": gc}, hostapd=h_idle),
            self._base_tick(5406, usteer={"get_clients": gc}, hostapd=h_idle),  # Firm BTM sent
            self._base_tick(5409, usteer={"get_clients": gc}, hostapd=h_call, nl80211={"phy1-ap0": {mac: {"inactive_time": 15}}}),  # VoIP starts -> NO del_client
        ]
        out_d, st_d, _, _ = self._run_ticks("voip_cancels_fallback", ticks_d)
        self.assertEqual(len(out_d["actions"]), 1)
        self.assertEqual(out_d["actions"][0]["method"], "bss_transition_request")
        self.assertEqual(st_d["sticky56_rebinds"], 0)

    # ------------------------------------------------------------------
    # 6. Firm BTM success vs fallback del_client(5000) + 24h quarantine / 15m cooldown
    # ------------------------------------------------------------------
    def test_06_firm_btm_success_and_fallback_del_client_with_quarantine_and_cooldown(self):
        mac = "ff:11:22:33:44:01"
        gc_stuck = {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": -85}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -64}}}
        gc_moved = {mac: {"192.168.73.1#hostapd.phy1-ap0": {"connected": True, "signal": -62}}}
        h_stuck = {"phy1-ap0": {"clients": {mac: {"signal": -85, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 50, "tx": 50}, "packets": {"rx": 1, "tx": 1}}}}}
        h_empty = {"phy1-ap0": {"clients": {}}}

        # Path A: Client obeys Firm BTM within 1 cycle (3s) -> sticky56_btm_success=1, 0 del_client!
        ticks_ok = [
            self._base_tick(6000, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6003, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6006, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # Firm BTM
            self._base_tick(6009, usteer={"get_clients": gc_moved}, hostapd=h_empty),  # Migrated!
        ]
        out_ok, st_ok, state_ok, _ = self._run_ticks("btm_success", ticks_ok)
        self.assertEqual(len(out_ok["actions"]), 1)
        btm = out_ok["actions"][0]
        self.assertEqual(btm["method"], "bss_transition_request")
        self.assertIs(btm["disassociation_imminent"], True)
        self.assertIs(btm["abridged"], True)
        self.assertEqual(btm["disassociation_timer"], 100)
        self.assertNotIn("disassoc_imminent", btm)
        self.assertNotIn("disassoc_timer", btm)
        self.assertEqual(btm["neighbors"], ["aabbccddee02ef1900007c9509"])
        self.assertEqual(st_ok["sticky56_btm_sent"], 1)
        self.assertEqual(st_ok["sticky56_btm_success"], 1)
        self.assertEqual(st_ok["sticky56_rebinds"], 0)
        self.assertEqual(state_ok["sticky56_btm_sent"], 1)
        self.assertEqual(state_ok["sticky56_btm_success"], 1)
        self.assertEqual(st_ok["cooldown_count"], 1)
        ev_kinds = [e["kind"] for e in st_ok["recent_events"]]
        self.assertIn("sticky56_btm", ev_kinds)
        self.assertIn("sticky56_btm_ok", ev_kinds)

        # Path B: Client ignores Firm BTM -> NO premature kick at +3s/+6s -> fallback at +10s (s56_btm_wait=10)
        #         -> client returns to same AP after >=8s -> 24h quarantine blocks any further kicks!
        ticks_fb = [
            self._base_tick(6100, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6103, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6106, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # Firm BTM (timer=100 ~10.2s)
            self._base_tick(6109, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # +3s: still waiting (NO premature kick!)
            self._base_tick(6112, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # +6s: still waiting
            self._base_tick(6116, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # +10s: Ignored -> del_client(5000)
            self._base_tick(6125, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # Returned (+9s >= 8s) -> 24h quarantine
            self._base_tick(6128, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6131, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6134, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
        ]
        out_fb, st_fb, state_fb, _ = self._run_ticks("btm_fallback_quar", ticks_fb)
        self.assertEqual(len(out_fb["actions"]), 2, f"Expected exactly 1 Firm BTM + 1 fallback del_client: {out_fb['actions']}")
        self.assertEqual(out_fb["actions"][0]["method"], "bss_transition_request")
        self.assertEqual(out_fb["actions"][1]["reason"], 5)
        self.assertIs(out_fb["actions"][1]["deauth"], True)
        self.assertEqual(out_fb["actions"][1]["ban_time"], 5000)
        self.assertEqual(st_fb["sticky56_btm_sent"], 1)
        self.assertEqual(st_fb["sticky56_rebinds"], 1)
        self.assertEqual(state_fb["sticky56_btm_sent"], 1)
        self.assertEqual(state_fb["sticky56_rebinds"], 1)
        self.assertEqual(st_fb["quarantined_count"], 1)
        self.assertEqual(state_fb["quarantine"][f"{mac}@phy1-ap0"], 6125 + 86400)
        fb_kinds = [e["kind"] for e in st_fb["recent_events"]]
        self.assertIn("sticky56_btm", fb_kinds)
        self.assertIn("sticky56_rebind", fb_kinds)
        self.assertIn("quarantined_24h", fb_kinds)

        # Path C: Fallback del_client succeeds -> client appears on peer -> 15m cooldown (not quarantined)
        ticks_cd = [
            self._base_tick(6200, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6203, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),
            self._base_tick(6206, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # Firm BTM
            self._base_tick(6216, usteer={"get_clients": gc_stuck}, hostapd=h_stuck),  # +10s -> del_client(5000)
            self._base_tick(6225, usteer={"get_clients": gc_moved}, hostapd=h_empty),  # On peer -> 15m cooldown
        ]
        _, st_cd, state_cd, _ = self._run_ticks("btm_fallback_cooldown", ticks_cd)
        self.assertEqual(st_cd["quarantined_count"], 0)
        self.assertEqual(st_cd["cooldown_count"], 1)
        self.assertEqual(state_cd["cooldown"][f"{mac}@phy1-ap0"], 6225 + 900)

    # ------------------------------------------------------------------
    # 7. wpad-basic (!ap_has_btm) & non-BTM client NEVER call bss_transition_request
    # ------------------------------------------------------------------
    def test_07_wpad_basic_and_non_btm_client_never_call_bss_transition_request(self):
        mac = "12:34:56:78:9a:bc"
        gc = {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": -86}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -65}}}

        # A) wpad-basic: ap_has_btm=False, client HAS BTM -> NEVER calls bss_transition_request
        h_btm_cli = {"phy1-ap0": {"clients": {mac: {"signal": -86, "extended_capabilities": [0, 0, 8]}}}}
        ticks_wb = [
            self._base_tick(7000 + i * 3, usteer={"get_clients": gc}, hostapd=h_btm_cli, hostapd_btm={"phy1-ap0": False})
            for i in range(3)
        ] + [
            self._base_tick(7016, usteer={"get_clients": gc}, hostapd=h_btm_cli, hostapd_btm={"phy1-ap0": False})
        ]
        out_wb, st_wb, _, _ = self._run_ticks("wpad_basic", ticks_wb)
        self.assertFalse(any(a.get("method") == "bss_transition_request" for a in out_wb["actions"]), f"wpad-basic must NEVER call bss_transition_request: {out_wb['actions']}")
        self.assertEqual(len(out_wb["actions"]), 1)
        self.assertEqual(out_wb["actions"][0]["reason"], 5)
        self.assertEqual(out_wb["actions"][0]["ban_time"], 5000)
        self.assertEqual(st_wb["sticky56_btm_sent"], 0)
        self.assertEqual(st_wb["sticky56_rebinds"], 1)
        self.assertEqual(st_wb["quarantined_count"], 1)

        # B) ap_has_btm=True, client lacks BTM bit -> NEVER calls bss_transition_request
        h_nobtm_cli = {"phy1-ap0": {"clients": {mac: {"signal": -86, "extended_capabilities": [0, 0, 0]}}}}
        ticks_nb = [
            self._base_tick(7100 + i * 3, usteer={"get_clients": gc}, hostapd=h_nobtm_cli, hostapd_btm={"phy1-ap0": True})
            for i in range(3)
        ]
        out_nb, st_nb, _, _ = self._run_ticks("client_no_btm", ticks_nb)
        self.assertFalse(any(a.get("method") == "bss_transition_request" for a in out_nb["actions"]))
        self.assertEqual(len(out_nb["actions"]), 1)
        self.assertEqual(out_nb["actions"][0]["ban_time"], 5000)
        self.assertEqual(st_nb["sticky56_btm_sent"], 0)
        self.assertEqual(st_nb["sticky56_rebinds"], 1)

    # ------------------------------------------------------------------
    # 8. init.d/ark-roam-rebind triggers, 0755 perms, ucode guardrails & selftest
    # ------------------------------------------------------------------
    def test_08_init_triggers_perms_ucode_guardrails_and_selftest(self):
        self.assertTrue(os.stat(REBIND_UC).st_mode & stat.S_IXUSR, "ark-roam-rebind.uc must be 0755")
        self.assertTrue(os.stat(REBIND_INIT).st_mode & stat.S_IXUSR, "init.d/ark-roam-rebind must be 0755")

        uc_src = REBIND_UC.read_text(encoding="utf-8")
        self.assertNotIn(r"\x00", uc_src, "AL-ARK-030: no \\x00 in ucode regex")

        init_src = REBIND_INIT.read_text(encoding="utf-8")
        m_trig = re.search(r"service_triggers\(\)\s*\{(.*?)\}", init_src, re.S)
        self.assertIsNotNone(m_trig)
        self.assertIn('procd_add_reload_trigger "usteer" "wireless"', m_trig.group(1))
        self.assertNotIn('"equipe_dashboard"', m_trig.group(1), "Must avoid restarting on unrelated equipe_dashboard UI commits")

        sh_chk = subprocess.run(["sh", "-n", str(REBIND_INIT)], capture_output=True, text=True)
        self.assertEqual(sh_chk.returncode, 0, sh_chk.stderr)
        if shutil.which("shellcheck"):
            sc = subprocess.run(["shellcheck", "-s", "sh", "-S", "error", str(REBIND_INIT)], capture_output=True, text=True)
            self.assertEqual(sc.returncode, 0, sc.stdout + sc.stderr)

        # Built-in selftest passes (includes Sub-module 1, 2, and 3 checks)
        r_st = subprocess.run(["node", "-e", NODE_UC_HARNESS, str(REBIND_UC), "selftest"], capture_output=True, text=True, timeout=15)
        self.assertEqual(r_st.returncode, 0, r_st.stdout + r_st.stderr)
        st_j = json.loads(r_st.stdout)
        self.assertTrue(st_j["ok"], st_j)
        self.assertGreaterEqual(st_j["total"], 6)
        self.assertEqual(st_j["passed"], st_j["total"])

    # ------------------------------------------------------------------
    # 9. Packaging perms (0755 execs / 0644 rrm.sh) & safe ark-rrmd postinst
    # ------------------------------------------------------------------
    def test_09_packaging_permissions_and_safe_ark_rrmd_postinst(self):
        # A) Execute Makefile ArkEnsureExecPerms in real /bin/sh on staged tree with all 4 RRM artifacts
        mk_txt = MAKEFILE.read_text(encoding="utf-8")
        m_ep = re.search(r"define ArkEnsureExecPerms\n(.*?)endef", mk_txt, re.S)
        self.assertIsNotNone(m_ep, "Missing ArkEnsureExecPerms in Makefile")
        stage = self.tmp / "mk_stage"
        targets = {
            "usr/lib/ark/ark-rrmd.uc": 0o755,
            "usr/lib/ark/ark-rrmd-11k.uc": 0o755,
            "etc/init.d/ark-rrmd": 0o755,
            "www/cgi-bin/ark-cluster-api": 0o755,
            "usr/lib/ark/modules/rrm.sh": 0o644,
            "usr/lib/ark/modules/rrm_adv.sh": 0o644,
        }
        for rel in targets:
            p = stage / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("#!/bin/sh\n", encoding="utf-8")
            p.chmod(0o600)
        ep_sh = m_ep.group(1).replace("$(1)", str(stage))
        r_ep = subprocess.run(["sh", "-c", ep_sh], capture_output=True, text=True)
        self.assertEqual(r_ep.returncode, 0, r_ep.stderr)
        for rel, exp_mode in targets.items():
            got = stat.S_IMODE(os.stat(stage / rel).st_mode)
            self.assertEqual(got, exp_mode, f"Makefile ArkEnsureExecPerms {rel}: expected {oct(exp_mode)}, got {oct(got)}")

        # B) Build real IPK & APK for all 3 flavors (lite/full/ap) from a staging repo containing all Phase 1-4 artifacts
        fake_repo = self.tmp / "fake_repo"
        for rel in (
            "usr/lib/ark/ark-rrmd.uc",
            "usr/lib/ark/ark-rrmd-11k.uc",
            "etc/init.d/ark-rrmd",
            "www/cgi-bin/ark-cluster-api",
            "usr/lib/ark/modules/rrm.sh",
            "usr/lib/ark/modules/rrm_adv.sh",
            "lib/netifd/proto/amneziawg.sh",
        ):
            p = fake_repo / "root" / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            p.chmod(0o600)  # Deliberately non-exec to prove builders enforce exact 0755 vs 0644
        (fake_repo / "VERSION").write_text("2.2.38\n", encoding="utf-8")

        out_dir = self.tmp / "pkg_out"
        out_dir.mkdir()
        old_out = os.environ.get("ARK_PACKAGE_OUTPUT_DIR")
        os.environ["ARK_PACKAGE_OUTPUT_DIR"] = str(out_dir)
        extracted_postinsts = {}
        try:
            ipk_mod = _load_py_module(BUILD_IPK, "test_build_ipk_s3")
            ipk_mod.REPO_DIR = str(fake_repo)
            for pkg_name, deps, is_full, is_ap in (
                ("luci-app-ark-router", "luci-base, rpcd", False, False),
                ("luci-app-ark-router-full", "luci-base, rpcd", True, False),
                ("luci-app-ark-router-ap", "luci-base, rpcd, iwinfo", False, True),
            ):
                ipk_path = Path(ipk_mod.build_ipk_variant(pkg_name, "2.2.38-r1", deps, "test", is_full=is_full, is_ap=is_ap))
                with tarfile.open(ipk_path, "r:gz") as outer:
                    data_raw = outer.extractfile("./data.tar.gz").read()
                    ctrl_raw = outer.extractfile("./control.tar.gz").read()
                modes = {}
                with tarfile.open(fileobj=io.BytesIO(data_raw), mode="r:gz") as dtar:
                    for m in dtar.getmembers():
                        modes[m.name.lstrip("./")] = m.mode & 0o777
                for rel, exp_mode in targets.items():
                    self.assertEqual(modes.get(rel), exp_mode, f"IPK {pkg_name} {rel}: expected {oct(exp_mode)}, got {oct(modes.get(rel, 0))}")
                with tarfile.open(fileobj=io.BytesIO(ctrl_raw), mode="r:gz") as ctar:
                    ctrl_txt = ctar.extractfile("./control").read().decode("utf-8")
                    for forb in ("afcd", "libcurl"):
                        self.assertNotIn(forb, ctrl_txt, f"IPK {pkg_name} control must NEVER pull {forb}")
                    extracted_postinsts[f"ipk:{pkg_name}"] = ctar.extractfile("./postinst").read().decode("utf-8")
                    prerm_txt = ctar.extractfile("./prerm").read().decode("utf-8")
                    self.assertIn("ark-rrmd", prerm_txt)

            apk_bin = _find_apk_bin()
            if apk_bin:
                apk_mod = _load_py_module(BUILD_APK, "test_build_apk_s3")
                apk_mod.REPO_DIR = str(fake_repo)
                for pkg_name, deps, is_full, is_ap in (
                    ("luci-app-ark-router", apk_mod.LITE_DEPENDS, False, False),
                    ("luci-app-ark-router-full", apk_mod.FULL_DEPENDS, True, False),
                    ("luci-app-ark-router-ap", apk_mod.AP_DEPENDS, False, True),
                ):
                    apk_path = Path(apk_mod.build_apk_variant(pkg_name, "2.2.38", deps, "test", is_full=is_full, is_ap=is_ap))
                    dump = subprocess.run([apk_bin, "adbdump", str(apk_path)], capture_output=True, text=True)
                    self.assertEqual(dump.returncode, 0, dump.stderr)
                    amodes = _parse_adbdump_modes(dump.stdout)
                    for rel, exp_mode in targets.items():
                        exp_str = f"{exp_mode:04o}"
                        self.assertEqual(amodes.get(rel), exp_str, f"APK {pkg_name} {rel}: expected {exp_str}, got {amodes.get(rel)}")
                    m_deps = re.search(r"  depends:.*?\n((?:    - .*\n)+)", dump.stdout)
                    self.assertIsNotNone(m_deps)
                    for forb in ("afcd", "libcurl"):
                        self.assertNotIn(forb, m_deps.group(1), f"APK {pkg_name} depends must NEVER pull {forb}")
        finally:
            if old_out is None:
                os.environ.pop("ARK_PACKAGE_OUTPUT_DIR", None)
            else:
                os.environ["ARK_PACKAGE_OUTPUT_DIR"] = old_out

        # C) Collect postinst from Makefile (3 flavors) and build-apk-mac.py (template + _filter_ap_postinst)
        for pkg in ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap"):
            m_post = re.search(rf"define Package/{re.escape(pkg)}/postinst\n(.*?)endef", mk_txt, re.S)
            self.assertIsNotNone(m_post, f"Missing Makefile {pkg}/postinst")
            extracted_postinsts[f"makefile:{pkg}"] = m_post.group(1).replace("$$", "$")
        m_prerm = re.search(r"define ArkCommonPrerm\n(.*?)endef", mk_txt, re.S)
        self.assertIsNotNone(m_prerm)
        self.assertIn("ark-rrmd", m_prerm.group(1))

        apk_src = BUILD_APK.read_text(encoding="utf-8")
        m_apk_post = re.search(r'post_install_body\s*=\s*"""(.*?)"""', apk_src, re.S)
        self.assertIsNotNone(m_apk_post)
        apk_mod_helper = _load_py_module(BUILD_APK, "test_build_apk_helper_s3")
        extracted_postinsts["apk:lite_full"] = m_apk_post.group(1)
        extracted_postinsts["apk:ap"] = apk_mod_helper._filter_ap_postinst(m_apk_post.group(1))
        self.assertIn("ark-rrmd", apk_src)

        # D) Syntax-check EVERY full postinst and execute the ark-rrmd guard block in real /bin/sh across all 5 cases
        for label, script in extracted_postinsts.items():
            p_sh = self.tmp / f"post_{label.replace(':', '_')}.sh"
            p_sh.write_text(script, encoding="utf-8")
            chk = subprocess.run(["sh", "-n", str(p_sh)], capture_output=True, text=True)
            self.assertEqual(chk.returncode, 0, f"sh -n failed for {label}:\n{chk.stderr}")
            self.assertIn("/usr/lib/ark/ark-rrmd.uc", script, f"{label} missing ark-rrmd.uc chmod")
            self.assertIn("/usr/lib/ark/ark-rrmd-11k.uc", script, f"{label} missing ark-rrmd-11k.uc chmod")
            self.assertIn("/etc/init.d/ark-rrmd", script, f"{label} missing init.d/ark-rrmd chmod")
            self.assertIn("/www/cgi-bin/ark-cluster-api", script, f"{label} missing ark-cluster-api chmod")
            self.assertIn("chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh", script, f"{label} missing rrm.sh/rrm_adv.sh 0644")

        # Verify Makefile DEPENDS across all 3 flavors never include afcd or libcurl
        for pkg in ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap"):
            m_pkg = re.search(rf"define Package/{re.escape(pkg)}\n(.*?)endef", mk_txt, re.S)
            self.assertIsNotNone(m_pkg)
            for forb in ("afcd", "libcurl"):
                self.assertNotIn(forb, m_pkg.group(1), f"Makefile {pkg} must NEVER pull {forb}")

        # Execute the real extracted ark-rrmd guard block from Makefile, IPK, and APK across all 6 guard scenarios
        for label in (
            "makefile:luci-app-ark-router",
            "makefile:luci-app-ark-router-full",
            "makefile:luci-app-ark-router-ap",
            "ipk:luci-app-ark-router",
            "ipk:luci-app-ark-router-full",
            "ipk:luci-app-ark-router-ap",
            "apk:lite_full",
            "apk:ap",
        ):
            script = extracted_postinsts[label]
            m_blk = re.search(r'(_rrm_rp="\$\{ARK_ROOT:-\}".*?^\t*fi\n^\t*fi)', script, re.S | re.M)
            self.assertIsNotNone(m_blk, f"Could not extract ark-rrmd guard block from {label}")
            guard_code = "#!/bin/sh\n" + m_blk.group(1) + "\n"

            cases = [
                ("eligible_256mb", True, False, 262144, "0", "1", True),
                ("no_ucode", False, False, 262144, "0", "1", False),
                ("qca_wifi", True, True, 524288, "0", "1", False),
                ("low_ram_128mb", True, False, 131072, "0", "1", False),
                ("user_disabled", True, False, 524288, "1", "1", False),
                ("rrm_disabled", True, False, 524288, "0", "0", False),
            ]
            for cname, has_ucode, is_qca, mem_kb, udis, en, expect_run in cases:
                cdir = self.tmp / f"guard_{label.replace(':', '_')}_{cname}"
                froot = cdir / "root"
                fbin = cdir / "bin"
                logf = cdir / "rrmd.log"
                (froot / "proc").mkdir(parents=True)
                (froot / "etc" / "config").mkdir(parents=True)
                (froot / "proc" / "meminfo").write_text(f"MemTotal:       {mem_kb} kB\n", encoding="utf-8")
                (froot / "etc" / "config" / "wireless").write_text(
                    "config wifi-device 'wifi0'\n\toption type 'qcawificfg80211'\n" if is_qca else "config wifi-device 'radio0'\n\toption type 'mac80211'\n",
                    encoding="utf-8",
                )
                _make_exec(froot / "etc" / "init.d" / "ark-rrmd", f'#!/bin/sh\necho "$1" >> "{logf}"\n')
                fbin.mkdir(parents=True)
                if has_ucode:
                    _make_exec(fbin / "ucode", "#!/bin/sh\nexit 0\n")
                _make_exec(
                    fbin / "uci",
                    "#!/bin/sh\n"
                    'case "$*" in\n'
                    f'  *equipe_dashboard.rrm.user_disabled*) echo "{udis}"; exit 0 ;;\n'
                    f'  *equipe_dashboard.rrm.enabled*) echo "{en}"; exit 0 ;;\n'
                    'esac\nexit 1\n',
                )
                gfile = cdir / "guard.sh"
                _make_exec(gfile, guard_code)
                env = {
                    "PATH": f"{fbin}:/usr/bin:/bin",
                    "ARK_ROOT": str(froot),
                }
                res = subprocess.run(["/bin/sh", str(gfile)], env=env, capture_output=True, text=True)
                self.assertEqual(res.returncode, 0, f"{label}/{cname} stderr={res.stderr}")
                calls = logf.read_text(encoding="utf-8").splitlines() if logf.is_file() else []
                if expect_run:
                    self.assertEqual(calls, ["enable", "restart"], f"{label}/{cname}: expected enable+restart, got {calls}")
                else:
                    self.assertEqual(calls, [], f"{label}/{cname}: expected 0 calls, got {calls}")

    # ------------------------------------------------------------------
    # 10. [AL-ARK-032] musl POSIX ERE regex scan + exclude split + lazy_iw
    # ------------------------------------------------------------------
    def test_10_al_ark_032_musl_posix_ere_guardrails_exclude_split_and_lazy_iw(self):
        def extract_regexes(src: str):
            out = []
            i, n, line, prev = 0, len(src), 1, "START"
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
                    prev = "VAL"
                    continue
                if c == "/" and prev in ("START", "OP", "KW"):
                    start, sline = i, line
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
                            out.append((sline, src[start:i]))
                            break
                        i += 1
                    prev = "VAL"
                    continue
                if c.isalpha() or c in "_$":
                    j = i
                    while i < n and (src[i].isalnum() or src[i] in "_$"):
                        i += 1
                    prev = "KW" if src[j:i] in ("return", "case", "throw", "in", "delete", "typeof", "else") else "VAL"
                    continue
                if c.isdigit():
                    while i < n and (src[i].isalnum() or src[i] in "_."):
                        i += 1
                    prev = "VAL"
                    continue
                prev = "VAL" if c in (")", "]") else "OP"
                i += 1
            return out

        for rel in (
            "root/usr/lib/ark/ark-rrmd.uc",
            "root/usr/lib/ark/ark-rrmd-11k.uc",
            "root/usr/lib/ark/ark-roam-rebind.uc",
        ):
            uc_p = REPO_DIR / rel
            rxs = extract_regexes(uc_p.read_text(encoding="utf-8"))
            self.assertGreater(len(rxs), 0, f"No regexes parsed from {rel}")
            for ln, rx in rxs:
                body = rx[1 : rx.rfind("/")]
                self.assertIsNone(
                    re.search(r"\(\?[:=!<>]|\(\?", body),
                    f"{rel}:{ln} uses non-POSIX (?...) group: {rx}",
                )
                self.assertNotIn(r"\x00", body, f"{rel}:{ln} uses \\x00 in regex: {rx}")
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
                        bad = [e for e in re.findall(r"\\(.)", cls_body) if e != "/"]
                        self.assertEqual(bad, [], f"{rel}:{ln} uses escape {bad} inside [...]: {rx}")
                        k = j + 1
                        continue
                    k += 1

        # Behavioral test 1: iot_rebind_exclude string separated by comma, spaces, tabs, newlines
        mac_ex1 = "aa:11:22:33:44:e1"
        mac_ex2 = "bb:11:22:33:44:e2"
        mac_ok = "cc:11:22:33:44:e3"
        gc = {
            m: {"hostapd.phy1-ap0": {"connected": True, "signal": -86}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -62}}
            for m in (mac_ex1, mac_ex2, mac_ok)
        }
        hostapd = {
            "phy1-ap0": {
                "clients": {
                    m: {"signal": -86, "extended_capabilities": [0, 0, 8], "bytes": {"rx": 10, "tx": 10}, "packets": {"rx": 1, "tx": 1}}
                    for m in (mac_ex1, mac_ex2, mac_ok)
                }
            }
        }
        exclude_str = f"  {mac_ex1.upper()}, \t{mac_ex2}\n"
        ticks = [
            self._base_tick(
                8000 + i * 3,
                config={"iot_rebind_enabled": "1", "local_mode": "0", "iot_rebind_exclude": exclude_str},
                usteer={"get_clients": gc},
                hostapd=hostapd,
            )
            for i in range(3)
        ]
        out_ex, _, _, _ = self._run_ticks("exclude_posix_space", ticks)
        acted_macs = [a["addr"] for a in out_ex["actions"]]
        self.assertEqual(acted_macs, [mac_ok], f"Excluded MACs must be skipped cleanly via /[[:space:],]+/: {out_ex['actions']}")

        # Behavioral test 2: lazy_iw() parsing floating-point and integer `tx bitrate:` lines from real `iw` output
        lazy_iw_Probe = NODE_UC_HARNESS.replace(
            "popen() { return null; }",
            """popen(cmd) {
                if (String(cmd).includes("aa:bb:cc:dd:ee:01")) {
                    return {
                        read() {
                            return "Station aa:bb:cc:dd:ee:01 (on phy1-ap0)\\n\\tinactive time:\\t120 ms\\n\\tconnected time:\\t450 seconds\\n\\ttx packets:\\t1000\\n\\ttx failed:\\t12\\n\\ttx bitrate:\\t866.7 MBit/s 80MHz HE-MCS 9 HE-NSS 2\\n";
                        },
                        close() {}
                    };
                }
                return {
                    read() {
                        return "Station aa:bb:cc:dd:ee:02 (on phy0-ap0)\\n\\tinactive time: 80 ms\\n\\tconnected time: 90 seconds\\n\\ttx packets: 200\\n\\ttx failed: 3\\n\\ttx bitrate: 24 MBit/s\\n";
                    },
                    close() {}
                };
            }""",
        ).replace(
            "const cmd = process.argv[2];",
            """if (process.argv[2] === 'lazy_iw_test') {
                const probeSrc = JS_SRC.replace(/let action = ARGV\\[0\\][\\s\\S]*$/, `
                    const s1 = lazy_iw("phy1-ap0", "aa:bb:cc:dd:ee:01", null);
                    const s2 = lazy_iw("phy0-ap0", "aa:bb:cc:dd:ee:02", null);
                    printf("%J", { s1, s2 });
                    exit(0);
                `);
                let out = '';
                const ctx = {
                    ARGV: [], require(m) { if (m === 'fs') return { popen: (c) => ({
                        read: () => String(c).includes('ee:01')
                            ? 'Station aa:bb:cc:dd:ee:01 (on phy1-ap0)\\n\\tinactive time:\\t120 ms\\n\\tconnected time:\\t450 seconds\\n\\ttx packets:\\t1000\\n\\ttx failed:\\t12\\n\\ttx bitrate:\\t866.7 MBit/s 80MHz HE-MCS 9\\n'
                            : 'Station aa:bb:cc:dd:ee:02 (on phy0-ap0)\\n\\tinactive time: 80 ms\\n\\tconnected time: 90 seconds\\n\\ttx packets: 200\\n\\ttx failed: 3\\n\\ttx bitrate: 24 MBit/s\\n',
                        close() {}
                    }), readfile() { return null; } }; throw new Error(m); },
                    getenv() { return null; }, replace(s, p, r) { return String(s ?? '').replace(p, r); },
                    int(v) { return parseInt(v, 10) || 0; }, split(s, p) { return String(s ?? '').split(p); },
                    type(v) { return typeof v; }, match(s, rx) { return String(s ?? '').match(rx); },
                    trim(s) { return String(s ?? '').trim(); }, lc(s) { return String(s ?? '').toLowerCase(); },
                    substr(s, a, b) { return b === undefined ? String(s ?? '').slice(a) : String(s ?? '').slice(a, a + b); },
                    index(s, sub) { return String(s ?? '').indexOf(sub); }, time() { return 1000; },
                    push(a, v) { a.push(v); return a.length; }, length(v) { return v ? v.length : 0; },
                    keys(o) { return Object.keys(o || {}); }, sort(a) { return [...a].sort(); },
                    slice(a, n) { return a.slice(n); }, filter(a, f) { return a.filter(f); },
                    ord(s, i) { return String(s).charCodeAt(i || 0); }, hex(s) { return parseInt(s, 16) || 0; },
                    sprintf(f, ...a) { return formatSprintf(f, a); }, printf(f, ...a) { out += formatSprintf(f, a); },
                    json(s) { return JSON.parse(s); }, warn() {}, exit() { throw { __done: true }; },
                    __uc_kv: Object.entries, __uc_iter: (v) => Array.isArray(v) ? v : Object.keys(v || {})
                };
                try { vm.runInNewContext(probeSrc, ctx); } catch (e) { if (!e.__done) throw e; }
                process.stdout.write(out);
                process.exit(0);
            }
            const cmd = process.argv[2];""",
        )
        r_iw = subprocess.run(
            ["node", "-e", lazy_iw_Probe, str(REBIND_UC), "lazy_iw_test"],
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(r_iw.returncode, 0, r_iw.stderr)
        iw_res = json.loads(r_iw.stdout)
        self.assertEqual(iw_res["s1"]["tx_rate_kbps"], 866700)
        self.assertEqual(iw_res["s1"]["inactive_time"], 120)
        self.assertEqual(iw_res["s1"]["tx_failed"], 12)
        self.assertEqual(iw_res["s2"]["tx_rate_kbps"], 24000)

    # ------------------------------------------------------------------
    # 11. Nightly regressions: no 5G->2.4G downgrade & skip del_client when peer already connected
    # ------------------------------------------------------------------
    def test_11_submod3_never_downgrades_to_24g_and_skips_fallback_when_peer_connected(self):
        mac = "02:15:bf:f9:7a:21"
        ri_with_24 = {
            "192.168.73.1#hostapd.phy0-ap1": {"ssid": "Casa_Ark_5G", "freq": 2412, "bssid": "02:af:ca:7f:55:af", "max_assoc": 0, "n_assoc": 1},
            "192.168.73.1#hostapd.phy1-ap0": {"ssid": "Casa_Ark_5G", "freq": 5745, "bssid": "aa:bb:cc:dd:ee:02", "max_assoc": 0, "n_assoc": 1},
        }
        gc_only_24 = {
            mac: {
                "hostapd.phy1-ap0": {"connected": True, "signal": -84},
                "192.168.73.1#hostapd.phy0-ap1": {"connected": False, "signal": -58},
                "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -78},
            }
        }
        h_s23 = {"phy1-ap0": {"clients": {mac: {"signal": -84, "extended_capabilities": [0, 0, 8]}}}}
        ticks_24 = [
            self._base_tick(9000 + i * 3, usteer={"remote_info": ri_with_24, "get_clients": gc_only_24}, hostapd=h_s23)
            for i in range(6)
        ]
        out_24, st_24, _, _ = self._run_ticks("no_24g_downgrade", ticks_24)
        self.assertEqual(out_24["actions"], [], f"Sub-mod 3 must NEVER steer 5G client onto 2.4G peer: {out_24['actions']}")
        self.assertEqual(st_24["sticky56_btm_sent"], 0)
        self.assertEqual(st_24["sticky56_rebinds"], 0)

        # Client already associated on peer in usteer get_clients before local hostapd clears entry -> 0 del_client
        gc_pre = {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": -84}, "192.168.73.1#hostapd.phy1-ap0": {"connected": False, "signal": -62}}}
        gc_peer_up = {mac: {"hostapd.phy1-ap0": {"connected": True, "signal": -84}, "192.168.73.1#hostapd.phy1-ap0": {"connected": True, "signal": -62}}}
        ticks_race = [
            self._base_tick(9100, usteer={"remote_info": ri_with_24, "get_clients": gc_pre}, hostapd=h_s23),
            self._base_tick(9103, usteer={"remote_info": ri_with_24, "get_clients": gc_pre}, hostapd=h_s23),
            self._base_tick(9106, usteer={"remote_info": ri_with_24, "get_clients": gc_pre}, hostapd=h_s23),
            self._base_tick(9109, usteer={"remote_info": ri_with_24, "get_clients": gc_peer_up}, hostapd=h_s23),
        ]
        out_race, st_race, _, _ = self._run_ticks("peer_connected_no_kick", ticks_race)
        self.assertEqual(len(out_race["actions"]), 1, f"Must send ONLY 1 BTM and ZERO del_client when peer is already connected: {out_race['actions']}")
        self.assertEqual(out_race["actions"][0]["method"], "bss_transition_request")
        self.assertEqual(st_race["sticky56_btm_success"], 1)
        self.assertEqual(st_race["sticky56_rebinds"], 0)

    def test_12_scenario_a_high_tx_fail_edge_iot_vs_healthy_minus68(self):
        mac = "02:80:55:e5:7a:c1"
        gc = {
            mac: {
                "hostapd.phy0-ap0": {"connected": True, "signal": -68},
                "192.168.73.1#hostapd.phy0-ap0": {"connected": False, "signal": -25},
            }
        }
        h_iot = {
            "phy0-ap0": {
                "clients": {
                    mac: {
                        "signal": -68, "ht": False, "vht": False, "he": False,
                        "extended_capabilities": [], "bytes": {"rx": 1000, "tx": 2000},
                        "packets": {"rx": 10, "tx": 20},
                    }
                }
            }
        }

        # 1) Healthy -68 dBm IoT (1% TX fail) with -25 dBm peer must NOT trigger Scenario-A
        nl_ok = {"phy0-ap0": {mac: {"signal": -68, "tx_packets": 4000, "tx_failed": 40, "inactive_time": 100, "connected_time": 600}}}
        ticks_ok = [self._base_tick(9200 + i * 3, usteer={"get_clients": gc}, hostapd=h_iot, nl80211=nl_ok) for i in range(5)]
        out_ok, st_ok, _, _ = self._run_ticks("iot_healthy_m68", ticks_ok)
        self.assertEqual(out_ok["actions"], [])
        self.assertEqual(st_ok["iot_rebinds"], 0)

        # 2) Degraded -68 dBm IoT (19.4% TX fail) with >= -55 dBm & +20 dB stronger peer triggers Scenario-A after 3 ticks
        nl_fail = {"phy0-ap0": {mac: {"signal": -68, "tx_packets": 4317, "tx_failed": 839, "inactive_time": 100, "connected_time": 600}}}
        ticks_fail = [self._base_tick(9300 + i * 3, usteer={"get_clients": gc}, hostapd=h_iot, nl80211=nl_fail) for i in range(4)]
        out_fail, st_fail, state_fail, _ = self._run_ticks("iot_high_fail_m68", ticks_fail)
        iot_acts = [a for a in out_fail["actions"] if a["addr"] == mac]
        self.assertEqual(len(iot_acts), 1, f"High TX-fail -68 dBm IoT near -25 dBm peer must trigger Scenario-A: {out_fail}")
        self.assertEqual(iot_acts[0]["ban_time"], 6000)
        self.assertIs(iot_acts[0]["deauth"], True)
        self.assertEqual(st_fail["iot_rebinds"], 1)
        self.assertEqual(state_fail["verifying"][f"{mac}@phy0-ap0"]["mode"], "Scenario-A")


if __name__ == "__main__":
    unittest.main(verbosity=2)
