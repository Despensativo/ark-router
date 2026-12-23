#!/usr/bin/env python3
"""Test suite for ARK UI v3 Turbo ucode fast-path telemetry & uhttpd concurrency."""

import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.join(os.path.dirname(SCRIPT_DIR), "root")

TURBO_CLI = os.path.join(ROOT_DIR, "usr", "sbin", "ark-turbo-telemetry")
RPCD_UCODE = os.path.join(ROOT_DIR, "usr", "share", "rpcd", "ucode", "ark.turbo")
ACL_JSON = os.path.join(ROOT_DIR, "usr", "share", "rpcd", "acl.d", "luci-app-ark-shaper.json")
CONTROLLER = os.path.join(ROOT_DIR, "usr", "sbin", "equipe-dashboard-control")
UHTTPD_DEFAULT = os.path.join(ROOT_DIR, "etc", "uci-defaults", "99-ark-uhttpd-turbo")


def check_mode(path, expected_oct):
    actual = stat.S_IMODE(os.stat(path).st_mode)
    assert actual == expected_oct, f"{path}: mode {oct(actual)} != expected {oct(expected_oct)}"


def test_file_layout_and_modes():
    assert os.path.isfile(TURBO_CLI), "missing ark-turbo-telemetry"
    assert os.path.isfile(RPCD_UCODE), "missing rpcd/ucode/ark.turbo"
    assert not RPCD_UCODE.endswith(".uc"), "ark.turbo must NOT have .uc suffix"
    assert not os.path.exists(RPCD_UCODE + ".uc"), "ark.turbo.uc must not exist"
    assert os.path.isfile(ACL_JSON), "missing ACL json"
    assert os.path.isfile(CONTROLLER), "missing equipe-dashboard-control"
    assert os.path.isfile(UHTTPD_DEFAULT), "missing 99-ark-uhttpd-turbo"

    check_mode(TURBO_CLI, 0o755)
    check_mode(RPCD_UCODE, 0o644)
    check_mode(ACL_JSON, 0o644)
    check_mode(CONTROLLER, 0o755)
    check_mode(UHTTPD_DEFAULT, 0o755)
    print("[PASS] file layout & permissions")


def test_acl_json():
    with open(ACL_JSON, "r", encoding="utf-8") as f:
        data = json.load(f)
    acl = data["luci-app-ark-shaper"]
    read = acl["read"]
    assert read["ubus"]["ark.turbo"] == ["hw_info", "perf_status", "fast_poll"], (
        f"unexpected ark.turbo ACL: {read['ubus'].get('ark.turbo')}"
    )
    assert read["file"]["/usr/sbin/ark-turbo-telemetry"] == ["exec"], (
        f"unexpected turbo CLI ACL: {read['file'].get('/usr/sbin/ark-turbo-telemetry')}"
    )
    assert read["file"]["/usr/sbin/ark-shaper-ui-ctl"] == ["exec"]
    print("[PASS] ACL JSON schema")


def test_ucode_guardrails():
    for path in (TURBO_CLI, RPCD_UCODE):
        with open(path, "r", encoding="utf-8") as f:
            src = f.read()
        assert "\\x00" not in src, f"{path}: forbidden \\x00"
        assert "(?:" not in src, f"{path}: forbidden non-capturing group (?:...)"
        assert re.search(r"\[[^\]]*\\s[^\]]*\]", src) is None, f"{path}: forbidden [\\s] in regex bracket"
        assert "getpid(" not in src, f"{path}: getpid() is not a ucode builtin"
        assert "fs.statvfs" in src, f"{path}: expected fs.statvfs usage"

    with open(TURBO_CLI, "r", encoding="utf-8") as f:
        cli_src = f.read()
    assert cli_src.startswith("#!/usr/bin/ucode\n"), "ark-turbo-telemetry shebang must be #!/usr/bin/ucode"
    assert "df_k_fallback" in cli_src, "missing df fallback if statvfs unavailable"
    for sub in ("hw-info", "perf-status", "fast-poll"):
        assert f"'{sub}'" in cli_src, f"missing subcommand {sub}"
    assert "ark-hw-static-v3.json" in cli_src
    assert "ark-cpu-usage.prev" in cli_src

    with open(RPCD_UCODE, "r", encoding="utf-8") as f:
        rpcd_src = f.read()
    assert "return { 'ark.turbo': methods };" in rpcd_src, "ark.turbo must export { 'ark.turbo': methods }"
    for m in ("hw_info", "perf_status", "fast_poll"):
        assert f"{m}:" in rpcd_src, f"missing method {m} in ark.turbo"
    print("[PASS] ucode guardrails [AL-ARK-025..041]")


def test_shell_syntax_and_lint():
    for path in (CONTROLLER, UHTTPD_DEFAULT):
        subprocess.run(["sh", "-n", path], check=True)
        if shutil.which("shellcheck"):
            subprocess.run(["shellcheck", "-s", "sh", "-S", "error", path], check=True)
    print("[PASS] sh -n & shellcheck -s sh -S error")


def test_controller_dispatch_guards():
    with open(CONTROLLER, "r", encoding="utf-8") as f:
        src = f.read()
    assert "--seed-hw-static|--raw-hw-seed" in src
    assert "--seed-perf-static|--raw-perf-seed" in src
    assert "ARK_TURBO_BYPASS=1" in src
    assert 'if [ -z "${ARK_ROOT:-}" ] && [ "${ARK_TURBO_BYPASS:-0}" != "1" ] && [ -x /usr/sbin/ark-turbo-telemetry ]; then' in src
    assert "/usr/sbin/ark-turbo-telemetry hw-info" in src
    assert "/usr/sbin/ark-turbo-telemetry perf-status" in src
    assert "get_system_hardware_info_raw" in src
    assert "system_perf_status_raw" in src
    # Ensure seed flag handling appears BEFORE ark_is_readonly_action
    assert src.index("--seed-hw-static") < src.index("ark_is_readonly_action")
    assert src.index("ARK_TURBO_BYPASS=1") < src.index("/usr/sbin/ark-turbo-telemetry hw-info")
    print("[PASS] controller turbo dispatch & anti-recursion guards")


def test_uhttpd_uci_defaults():
    with tempfile.TemporaryDirectory() as tmp:
        bin_dir = os.path.join(tmp, "bin")
        os.makedirs(bin_dir)
        log_file = os.path.join(tmp, "uci.log")
        mock_uci = os.path.join(bin_dir, "uci")
        with open(mock_uci, "w", encoding="utf-8") as f:
            f.write(
                f"#!/bin/sh\n"
                f"echo \"uci $*\" >> '{log_file}'\n"
                f"if [ \"$1\" = '-q' ] && [ \"$2\" = 'get' ] && [ \"$3\" = 'uhttpd.main' ]; then\n"
                f"  echo uhttpd; exit 0\n"
                f"fi\n"
                f"exit 0\n"
            )
        os.chmod(mock_uci, 0o755)
        env = dict(os.environ)
        env["PATH"] = f"{bin_dir}:{env.get('PATH', '')}"
        res = subprocess.run(["sh", UHTTPD_DEFAULT], env=env, capture_output=True, text=True)
        assert res.returncode == 0, f"99-ark-uhttpd-turbo failed: {res.stderr}"
        with open(log_file, "r", encoding="utf-8") as f:
            calls = f.read()
        assert "uci set uhttpd.main.max_requests=16" in calls, calls
        assert "uci set uhttpd.main.http_keepalive=20" in calls, calls
        assert "uci commit uhttpd" in calls, calls
    print("[PASS] 99-ark-uhttpd-turbo mock UCI execution")


def run_live_router_check(ip):
    ssh_opts = [
        "-o", "BatchMode=yes",
        "-o", "StrictHostKeyChecking=no",
        "-o", "ConnectTimeout=5",
        "-o", "LogLevel=ERROR",
    ]
    probe = subprocess.run(
        ["ssh", *ssh_opts, f"root@{ip}", "echo OK"],
        capture_output=True,
        text=True,
    )
    if probe.returncode != 0 or "OK" not in probe.stdout:
        print(f"[SKIP] live check {ip} unreachable via BatchMode SSH")
        return

    remote_dir = "/tmp/ark-turbo-test-suite"
    try:
        subprocess.run(
            ["ssh", *ssh_opts, f"root@{ip}", f"rm -rf {remote_dir} && mkdir -p {remote_dir}/tmp"],
            check=True,
        )
        subprocess.run(
            ["scp", "-q", *ssh_opts, TURBO_CLI, RPCD_UCODE, CONTROLLER, f"root@{ip}:{remote_dir}/"],
            check=True,
        )
        remote_script = f"""
set -e
chmod 0755 {remote_dir}/ark-turbo-telemetry {remote_dir}/equipe-dashboard-control
ucode -S -c {remote_dir}/ark-turbo-telemetry
ucode -S -c {remote_dir}/ark.turbo

# Verify rpcd module export
ucode -e '
  let m = loadfile("{remote_dir}/ark.turbo")();
  if (!m["ark.turbo"] || !m["ark.turbo"].hw_info || !m["ark.turbo"].perf_status || !m["ark.turbo"].fast_poll)
    exit(1);
'

# Compare live schema using isolated static caches (zero persistent changes)
/usr/sbin/equipe-dashboard-control system-hardware-info > {remote_dir}/orig_hw.json
/usr/sbin/equipe-dashboard-control system-perf-status > {remote_dir}/orig_perf.json

export ARK_ROOT={remote_dir}
export ARK_TURBO_HW_SEED_CMD="env -u ARK_ROOT {remote_dir}/equipe-dashboard-control --seed-hw-static"
export ARK_TURBO_PERF_SEED_CMD="env -u ARK_ROOT {remote_dir}/equipe-dashboard-control --seed-perf-static"

{remote_dir}/ark-turbo-telemetry hw-info > {remote_dir}/turbo_hw.json
{remote_dir}/ark-turbo-telemetry perf-status > {remote_dir}/turbo_perf.json
{remote_dir}/ark-turbo-telemetry fast-poll > {remote_dir}/turbo_fast.json

# Also benchmark rpcd in-process (real root, ephemeral cache cleaned in finally)
cp {remote_dir}/tmp/ark-hw-static-v3.json /tmp/ark-hw-static-v3.json
cp {remote_dir}/tmp/ark-perf-static-v3.json /tmp/ark-perf-static-v3.json
cp {remote_dir}/tmp/ark-perf-cache.ts /tmp/ark-perf-cache.ts

ucode -e '
  import {{ readfile, unlink }} from "fs";
  function cmp(a, b, p) {{
    let errs = [];
    if (type(a) != type(b)) {{ push(errs, p + ": type " + type(a) + " != " + type(b)); return errs; }}
    if (type(a) == "object") {{
      let ka = sort(keys(a)), kb = sort(keys(b));
      if (join(",", ka) != join(",", kb)) {{ push(errs, p + ": keys mismatch"); return errs; }}
      for (let k in ka) for (let e in cmp(a[k], b[k], p + "." + k)) push(errs, e);
    }} else if (type(a) == "array") {{
      if (length(a) != length(b)) {{ push(errs, p + ": len " + length(a) + " != " + length(b)); return errs; }}
      for (let i = 0; i < length(a); i++) for (let e in cmp(a[i], b[i], p + "[" + i + "]")) push(errs, e);
    }}
    return errs;
  }}
  let e1 = cmp(json(readfile("{remote_dir}/orig_hw.json")), json(readfile("{remote_dir}/turbo_hw.json")), "hw");
  let e2 = cmp(json(readfile("{remote_dir}/orig_perf.json")), json(readfile("{remote_dir}/turbo_perf.json")), "perf");
  if (length(e1) > 0) {{ print("HW_ERRS=", e1, "\\n"); exit(2); }}
  if (length(e2) > 0) {{ print("PERF_ERRS=", e2, "\\n"); exit(3); }}
  let fp = json(readfile("{remote_dir}/turbo_fast.json"));
  let fpk = join(",", sort(keys(fp)));
  if (fpk != "doctorLast,hardwareInfo,perfStatus,thermalTemp") {{ print("FP_KEYS=", fpk, "\\n"); exit(4); }}
  if (type(fp.thermalTemp) != "int") {{ print("FP_TEMP_TYPE=", type(fp.thermalTemp), "\\n"); exit(5); }}
  let prev = readfile("{remote_dir}/tmp/ark-cpu-usage.prev");
  if (!match(prev, /^cpu [0-9]+ [0-9]+\\ncpu0 [0-9]+ [0-9]+/)) {{ print("BAD_CPU_PREV\\n"); exit(6); }}

  let mod = loadfile("{remote_dir}/ark.turbo")()["ark.turbo"];
  // Warm caches inside rpcd module
  mod.hw_info.call();
  mod.perf_status.call();
  mod.fast_poll.call();

  let res_str = "";
  for (let name in ["hw_info", "perf_status", "fast_poll"]) {{
    let tot = 0.0;
    for (let i = 0; i < 10; i++) {{
      let t0 = clock();
      let r = mod[name].call();
      let t1 = clock();
      if (r == null || r.error != null) exit(7);
      tot += ((t1[0] - t0[0]) * 1000.0) + ((t1[1] - t0[1]) / 1000000.0);
    }}
    res_str += sprintf("%s=%.2fms ", name, tot / 10.0);
  }}
  print("LIVE_OK " + res_str + "\\n");
'
rm -f /tmp/ark-hw-static-v3.json /tmp/ark-perf-static-v3.json
"""
        res = subprocess.run(
            ["ssh", *ssh_opts, f"root@{ip}", remote_script],
            capture_output=True,
            text=True,
            check=True,
        )
        print(f"[PASS] live {ip}: {res.stdout.strip()}")
    finally:
        subprocess.run(
            ["ssh", *ssh_opts, f"root@{ip}", f"rm -rf {remote_dir} /tmp/ark-hw-static-v3.json /tmp/ark-perf-static-v3.json"],
            capture_output=True,
        )


def main():
    test_file_layout_and_modes()
    test_acl_json()
    test_ucode_guardrails()
    test_shell_syntax_and_lint()
    test_controller_dispatch_guards()
    test_uhttpd_uci_defaults()

    if "--live" in sys.argv:
        for ip in ("192.168.73.1", "192.168.73.10"):
            run_live_router_check(ip)
    print("ALL TURBO RPC TESTS PASSED")


if __name__ == "__main__":
    main()
