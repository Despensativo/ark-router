#!/usr/bin/env python3
"""
Onda 1 — Sub-Lote 1D Packaging + SPA/CSS Regression & TDD Suite.

Covers:
- L6A-P0-70: Removal of colliding vxlan.js / vxlan6.js stubs
- L6A-P0-72: Removal of colliding cbi/header.htm + equivalent CSS rule in cascade.css (< 60 KiB gzip)
- L6A-P0-73: Removal of legacy colliding controller/mwan3.lua + view/mwan/status_diagnostics.htm
- L7-P0-02: Executable permissions (0755) for lib/netifd/proto/*.sh (amneziawg.sh) across Makefile, APK, IPK, deploy_direct.py
- L7-P0-03: Strictly noarch/all Lite & Full packages without embedding aarch64 ELF usr/bin/starlink-dish (keeping Git asset intact)
- L7-P0-04: Zero LuCI file collisions in generated .ipk and .apk packages
- L7-P0-06: Closed stdin (</dev/null), QSDK ABI guard for both apk/opkg + ucode-mod-socket, and package lock wait in postinst
- L6B-P0-203: classifyArkMutation() read-only whitelist for *-stage actions
- L6B-P0-306: classifyArkMutation() read-only whitelist for ksmbd-disk-action format-prepare + storage_wol.js format token race guard & retry renewal
"""

import gzip
import io
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]

COLLIDING_REL_PATHS = (
    "www/luci-static/resources/protocol/vxlan.js",
    "www/luci-static/resources/protocol/vxlan6.js",
    "usr/lib/lua/luci/view/cbi/header.htm",
    "usr/lib/lua/luci/controller/mwan3.lua",
    "usr/lib/lua/luci/view/mwan/status_diagnostics.htm",
)


def _find_apk_bin():
    return shutil.which("apk") or (
        "/Users/user/.antigravity-tools-env/bin/apk"
        if os.path.isfile("/Users/user/.antigravity-tools-env/bin/apk")
        else None
    )


def _parse_adbdump(dump_text):
    """Parse `apk adbdump` structured output into info dict, file map {rel: acl}, and all acl user/group pairs."""
    info = {}
    files = {}
    owners = []
    cur_section = None
    cur_dir = None
    cur_file = None
    in_file_acl = False
    in_dir_acl = False

    for raw in dump_text.splitlines():
        line = raw.rstrip("\r\n")
        if not line or line.startswith("#"):
            continue
        if not line.startswith(" "):
            cur_section = line.split(":", 1)[0].strip()
            cur_dir = None
            cur_file = None
            in_file_acl = False
            in_dir_acl = False
            continue

        if cur_section == "info":
            m = re.match(r"^\s{2}([A-Za-z0-9_-]+):\s*(.*)$", line)
            if m:
                info[m.group(1)] = m.group(2).strip()
        elif cur_section == "paths":
            if line.startswith("  - "):
                cur_file = None
                in_file_acl = False
                in_dir_acl = False
                m_dir = re.match(r"^\s{2}-\s+name:\s*(.+)$", line)
                cur_dir = m_dir.group(1).strip() if m_dir else ""
                if line.strip() == "- acl:":
                    in_dir_acl = True
            elif re.match(r"^\s{4}acl:\s*$", line):
                in_dir_acl = True
                in_file_acl = False
            elif re.match(r"^\s{4}files:", line):
                in_dir_acl = False
                in_file_acl = False
            elif line.startswith("      - name:"):
                fname = line.split("name:", 1)[1].strip()
                rel = f"{cur_dir}/{fname}" if cur_dir else fname
                cur_file = rel
                files[rel] = {}
                in_file_acl = False
            elif re.match(r"^\s{8}acl:\s*$", line):
                in_file_acl = True
            elif in_file_acl and cur_file is not None:
                m_kv = re.match(r"^\s{10}([a-z]+):\s*(.+)$", line)
                if m_kv:
                    files[cur_file][m_kv.group(1)] = m_kv.group(2).strip()
                    if m_kv.group(1) in ("user", "group"):
                        owners.append((cur_file, m_kv.group(1), m_kv.group(2).strip()))
                elif not line.startswith("          "):
                    in_file_acl = False
            elif in_dir_acl:
                m_kv = re.match(r"^\s{6}([a-z]+):\s*(.+)$", line)
                if m_kv and m_kv.group(1) in ("user", "group"):
                    owners.append((cur_dir or ".", m_kv.group(1), m_kv.group(2).strip()))
                elif not line.startswith("      "):
                    in_dir_acl = False

    return info, files, owners


def _assert_postinst_l7_p0_06_hardened(testcase, script_text, label):
    """Validate shell syntax, amneziawg chmod, </dev/null, QSDK ABI guard for apk & opkg + ucode-mod-socket, and lock wait."""
    with tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False, encoding="utf-8") as tf:
        tf.write(script_text)
        tmp_path = tf.name
    try:
        chk = subprocess.run(["sh", "-n", tmp_path], capture_output=True, text=True)
        testcase.assertEqual(chk.returncode, 0, f"{label} failed sh -n:\n{chk.stderr}")
    finally:
        os.unlink(tmp_path)

    # L7-P0-02: proto scripts executable
    testcase.assertIn("/lib/netifd/proto/*.sh", script_text, f"{label} missing /lib/netifd/proto/*.sh chmod")

    # L7-P0-06: close stdin in background subshell
    testcase.assertIn("</dev/null", script_text, f"{label} background subshell missing </dev/null")

    # L7-P0-06: QSDK ABI guards present and gating BOTH apk and opkg (including ucode-mod-socket)
    for token in ("qca_nss_ecm", "qcawificfg80211", "QSDK ABI protection"):
        testcase.assertIn(token, script_text, f"{label} missing QSDK ABI guard token '{token}'")

    # Ensure QSDK ABI guard is evaluated BEFORE both apk add and opkg install (and ucode-mod-socket)
    qsdk_pos = script_text.find("qca_nss_ecm")
    apk_add_pos = script_text.find("apk add")
    opkg_inst_pos = script_text.find("opkg install")
    ucode_pos = script_text.find("ucode-mod-socket")
    testcase.assertGreater(qsdk_pos, -1)
    testcase.assertGreater(apk_add_pos, qsdk_pos, f"{label}: apk add must be guarded by QSDK ABI check")
    testcase.assertGreater(opkg_inst_pos, qsdk_pos, f"{label}: opkg install must be guarded by QSDK ABI check")
    testcase.assertGreater(ucode_pos, qsdk_pos, f"{label}: ucode-mod-socket must be guarded by QSDK ABI check")

    # Ensure there is NO unconditional ucode-mod-socket install outside the QSDK guard block
    # i.e. QSDK check gates the entire optional install block (both apk and opkg)
    testcase.assertRegex(
        script_text[qsdk_pos:],
        r"(/var/lock/opkg\.lock|/lib/apk/db/lock)",
        f"{label} must wait on package manager lock before installing optionals",
    )
    testcase.assertIn("/var/lock/opkg.lock", script_text, f"{label} missing opkg lock check")
    testcase.assertIn("/lib/apk/db/lock", script_text, f"{label} missing apk db lock check")


class TestOnda1PkgUi(unittest.TestCase):
    def test_01_colliding_luci_files_removed_and_deploy_direct_synced(self):
        """L6A-P0-70, L6A-P0-72, L6A-P0-73, L7-P0-02, L7-P0-03, L7-P0-04."""
        for rel in COLLIDING_REL_PATHS:
            p = REPO / "root" / rel
            self.assertFalse(p.exists(), f"Colliding LuCI file must be removed: root/{rel}")

        # Option A (L7-P0-03): starlink-dish stays intact in Git as release asset for feature_contracts.yaml
        starlink_git = REPO / "root" / "usr" / "bin" / "starlink-dish"
        self.assertTrue(starlink_git.is_file(), "root/usr/bin/starlink-dish must remain intact in Git repo")

        # deploy_direct.py must upload & chmod lib/netifd/proto and never reference removed files
        deploy_txt = (REPO / "scripts" / "deploy_direct.py").read_text(encoding="utf-8")
        for removed_name in ("vxlan.js", "vxlan6.js", "cbi/header.htm", "controller/mwan3.lua", "status_diagnostics.htm"):
            self.assertNotIn(removed_name, deploy_txt, f"deploy_direct.py still references removed file {removed_name}")
        self.assertIn("lib/netifd/proto", deploy_txt, "deploy_direct.py must include lib/netifd/proto in auto_dir / chmod")
        self.assertIn("/lib/netifd/proto/*.sh", deploy_txt, "deploy_direct.py must chmod +x /lib/netifd/proto/*.sh")

    def test_02_cascade_css_replaces_cbi_header_and_respects_theme_budget(self):
        """L6A-P0-72: equivalent CSS rule in cascade.css and core theme gzip < 60 KiB."""
        css = (REPO / "root" / "www" / "luci-static" / "ark" / "cascade.css").read_text(encoding="utf-8")
        m = re.search(
            r'form\[name="cbi"\]\s+input\[type="submit"\]\.hidden\s*\{([^}]*)\}',
            css,
            re.S,
        )
        self.assertIsNotNone(m, 'cascade.css missing rule for form[name="cbi"] input[type="submit"].hidden')
        body = m.group(1)
        for decl in (
            r"display\s*:\s*none\s*!important",
            r"position\s*:\s*absolute",
            r"left\s*:\s*-99999px",
            r"width\s*:\s*0",
            r"height\s*:\s*0",
            r"opacity\s*:\s*0",
            r"pointer-events\s*:\s*none",
        ):
            self.assertRegex(body, decl, f"Missing CSS declaration matching {decl} in hidden CBI submit rule")

        min_dir = REPO / "dist" / "minified" / "www" / "luci-static" / "ark"
        src_dir = REPO / "root" / "www" / "luci-static" / "ark"
        names = ("ark-theme.js", "cascade.css", "mobile.css")
        base_dir = min_dir if all((min_dir / n).is_file() for n in names) else src_dir
        gz_total = sum(len(gzip.compress((base_dir / n).read_bytes(), compresslevel=6)) for n in names)
        self.assertLess(gz_total, 60 * 1024, f"Theme core gzip ({gz_total} B) exceeded 60 KiB budget")

    def test_02b_cascade_css_supports_luci_ifacebox_descr(self):
        """LuCI 26.339 (commit f47fdd4): .ifacebox-descr estilizada no tema ARK com truncamento seguro."""
        css = (REPO / "root" / "www" / "luci-static" / "ark" / "cascade.css").read_text(encoding="utf-8")
        m = re.search(r"\.ifacebox-descr\s*\{([^}]*)\}", css, re.S)
        self.assertIsNotNone(m, "cascade.css precisa declarar .ifacebox-descr para compatibilidade com LuCI 26.339+")
        body = m.group(1)
        for decl in (
            r"display\s*:\s*block",
            r"overflow\s*:\s*hidden",
            r"white-space\s*:\s*nowrap",
            r"text-overflow\s*:\s*ellipsis",
            r"min-width\s*:\s*0",
        ):
            self.assertRegex(body, decl, f".ifacebox-descr sem declaracao esperada: {decl}")

    def test_03_makefile_perms_and_noarch_starlink_policy(self):
        """L7-P0-02 & L7-P0-03 in Makefile."""
        mk = (REPO / "Makefile").read_text(encoding="utf-8")

        m_perms = re.search(r"define ArkEnsureExecPerms(.*?)endef", mk, re.S)
        self.assertIsNotNone(m_perms)
        self.assertIn("$(1)/lib/netifd/proto/*.sh", m_perms.group(1), "ArkEnsureExecPerms missing lib/netifd/proto/*.sh")

        for pkg in ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap"):
            m_pkg = re.search(rf"define Package/{re.escape(pkg)}\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_pkg)
            self.assertIn("PKGARCH:=all", m_pkg.group(1), f"{pkg} must keep PKGARCH:=all")

            m_inst = re.search(rf"define Package/{re.escape(pkg)}/install\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_inst)
            self.assertIn("rm -f $(1)/usr/bin/starlink-dish", m_inst.group(1), f"{pkg}/install must remove starlink-dish ELF")
            self.assertNotIn("$(INSTALL_BIN) ./root/usr/bin/starlink-dish", m_inst.group(1), f"{pkg}/install must not embed starlink-dish ELF")

            m_post = re.search(rf"define Package/{re.escape(pkg)}/postinst\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_post)
            self.assertIn("/lib/netifd/proto/*.sh", m_post.group(1), f"{pkg}/postinst missing /lib/netifd/proto/*.sh")
            if pkg == "luci-app-ark-router-ap":
                for skipped in ("ark-pppoe-early", "ark-zerotier-ram", "ark-firewall-guard"):
                    self.assertNotIn(f"/etc/init.d/{skipped} enable", m_post.group(1), f"{pkg}/postinst must not enable {skipped}")

        m_full_pre = re.search(r"define Package/luci-app-ark-router-full/preinst\n(.*?)endef", mk, re.S)
        self.assertIsNotNone(m_full_pre)
        self.assertNotIn("starlink-dish", m_full_pre.group(1), "Full preinst message must not claim starlink-dish is embedded")

        m_ap_pre = re.search(r"define Package/luci-app-ark-router-ap/preinst\n(.*?)endef", mk, re.S)
        self.assertIsNotNone(m_ap_pre)
        self.assertIn("-lt 1500", m_ap_pre.group(1), "AP preinst must enforce >= 1500 KB free /overlay")

    def test_04_build_ipk_mac_real_packages_hardened(self):
        """Real .ipk build (Lite & Full): 0 collisions, 0 starlink-dish ELF, amneziawg.sh 0755, uid=0/gid=0, 0 ._*, hardened postinst."""
        with tempfile.TemporaryDirectory(prefix="ark_test_ipk_") as td:
            env = os.environ.copy()
            env["COPYFILE_DISABLE"] = "1"
            env["ARK_PACKAGE_OUTPUT_DIR"] = td
            res = subprocess.run(
                [sys.executable, str(REPO / "scripts" / "build-ipk-mac.py"), "--no-bump"],
                cwd=str(REPO),
                env=env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(res.returncode, 0, f"build-ipk-mac.py failed:\n{res.stdout}\n{res.stderr}")

            for alias in ("luci-app-ark-router.ipk", "luci-app-ark-router-full.ipk", "luci-app-ark-router-ap.ipk"):
                pkg_path = Path(td) / alias
                self.assertTrue(pkg_path.is_file(), f"Missing generated IPK {alias}")

                with tarfile.open(pkg_path, "r:gz") as outer:
                    outer_members = outer.getmembers()
                    for m in outer_members:
                        base = os.path.basename(m.name)
                        self.assertFalse(base.startswith("._") or base == ".DS_Store", f"macOS artifact in outer {alias}: {m.name}")
                        self.assertEqual((m.uid, m.gid, m.uname, m.gname), (0, 0, "root", "root"), f"Bad owner in outer {alias}: {m.name}")

                    data_raw = outer.extractfile("./data.tar.gz").read()
                    ctrl_raw = outer.extractfile("./control.tar.gz").read()

                # Inspect data.tar.gz
                data_modes = {}
                with tarfile.open(fileobj=io.BytesIO(data_raw), mode="r:gz") as dtar:
                    for m in dtar.getmembers():
                        base = os.path.basename(m.name)
                        self.assertFalse(base.startswith("._") or base == ".DS_Store", f"macOS artifact in data {alias}: {m.name}")
                        self.assertEqual((m.uid, m.gid, m.uname, m.gname), (0, 0, "root", "root"), f"Bad owner in data {alias}: {m.name}")
                        norm = m.name.lstrip("./")
                        data_modes[norm] = m.mode

                for col in COLLIDING_REL_PATHS:
                    self.assertNotIn(col, data_modes, f"Colliding file {col} present in {alias}")
                self.assertNotIn("usr/bin/starlink-dish", data_modes, f"ELF aarch64 starlink-dish embedded in noarch {alias}")
                self.assertIn("lib/netifd/proto/amneziawg.sh", data_modes, f"amneziawg.sh missing in {alias}")
                self.assertEqual(data_modes["lib/netifd/proto/amneziawg.sh"] & 0o777, 0o755, f"amneziawg.sh not 0755 in {alias}")

                # Inspect control.tar.gz
                with tarfile.open(fileobj=io.BytesIO(ctrl_raw), mode="r:gz") as ctar:
                    for m in ctar.getmembers():
                        base = os.path.basename(m.name)
                        self.assertFalse(base.startswith("._") or base == ".DS_Store", f"macOS artifact in control {alias}: {m.name}")
                        self.assertEqual((m.uid, m.gid, m.uname, m.gname), (0, 0, "root", "root"), f"Bad owner in control {alias}: {m.name}")
                    control_txt = ctar.extractfile("./control").read().decode("utf-8")
                    postinst_txt = ctar.extractfile("./postinst").read().decode("utf-8")

                self.assertIn("Architecture: all", control_txt, f"{alias} must be Architecture: all")
                _assert_postinst_l7_p0_06_hardened(self, postinst_txt, f"{alias}:postinst")

    def test_05_build_apk_mac_real_packages_hardened(self):
        """Real .apk build (Lite & Full): apk verify, 0 collisions, 0 starlink-dish ELF, amneziawg.sh 0755, root:root, 0 ._*, hardened post-install."""
        apk_bin = _find_apk_bin()
        if not apk_bin:
            self.skipTest("apk binary not available on this host")

        with tempfile.TemporaryDirectory(prefix="ark_test_apk_") as td:
            env = os.environ.copy()
            env["COPYFILE_DISABLE"] = "1"
            env["ARK_PACKAGE_OUTPUT_DIR"] = td
            res = subprocess.run(
                [sys.executable, str(REPO / "scripts" / "build-apk-mac.py"), "--no-bump"],
                cwd=str(REPO),
                env=env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(res.returncode, 0, f"build-apk-mac.py failed:\n{res.stdout}\n{res.stderr}")

            # Validate post-install script embedded in build-apk-mac.py
            apk_src = (REPO / "scripts" / "build-apk-mac.py").read_text(encoding="utf-8")
            m_post = re.search(r'post_install_body\s*=\s*"""(.*?)"""', apk_src, re.S)
            if not m_post:
                m_post = re.search(r'with open\(post_install, "w", encoding="utf-8"\) as f:\s*f\.write\("""(.*?)"""\)', apk_src, re.S)
            self.assertIsNotNone(m_post, "post_install template not found in build-apk-mac.py")
            _assert_postinst_l7_p0_06_hardened(self, m_post.group(1), "build-apk-mac.py:post-install")

            installed_sizes = {}
            for alias in ("luci-app-ark-router.apk", "luci-app-ark-router-full.apk", "luci-app-ark-router-ap.apk"):
                pkg_path = Path(td) / alias
                self.assertTrue(pkg_path.is_file(), f"Missing generated APK {alias}")

                ver = subprocess.run(
                    [apk_bin, "verify", "--allow-untrusted", str(pkg_path)],
                    capture_output=True,
                    text=True,
                    env=env,
                )
                self.assertEqual(ver.returncode, 0, f"apk verify failed for {alias}:\n{ver.stderr}")

                dump = subprocess.run(
                    [apk_bin, "adbdump", str(pkg_path)],
                    capture_output=True,
                    text=True,
                    env=env,
                )
                self.assertEqual(dump.returncode, 0, f"apk adbdump failed for {alias}:\n{dump.stderr}")
                info, files, owners = _parse_adbdump(dump.stdout)

                self.assertEqual(info.get("arch"), "noarch", f"{alias} arch must be noarch")
                self.assertNotIn("starlink-dish", dump.stdout, f"ELF aarch64 starlink-dish referenced in {alias} adbdump")
                for rel_file in files:
                    base = os.path.basename(rel_file)
                    self.assertFalse(base.startswith("._") or base == ".DS_Store", f"macOS artifact in {alias}: {rel_file}")
                for col in COLLIDING_REL_PATHS:
                    self.assertNotIn(col, files, f"Colliding file {col} present in {alias}")
                self.assertNotIn("usr/bin/starlink-dish", files, f"ELF aarch64 starlink-dish present in noarch {alias}")
                self.assertIn("lib/netifd/proto/amneziawg.sh", files, f"amneziawg.sh missing in {alias}")
                self.assertEqual(files["lib/netifd/proto/amneziawg.sh"].get("mode"), "0755", f"amneziawg.sh mode != 0755 in {alias}")
                self.assertTrue(owners, f"No ACL owners parsed from adbdump for {alias}")
                bad_owners = [o for o in owners if o[2] != "root"]
                self.assertEqual(bad_owners, [], f"Non-root ACL owner(s) in {alias}: {bad_owners[:5]}")
                installed_sizes[alias] = int(info.get("installed-size", "0"))

            self.assertGreater(installed_sizes["luci-app-ark-router.apk"], 0)
            self.assertEqual(
                installed_sizes["luci-app-ark-router.apk"],
                installed_sizes["luci-app-ark-router-full.apk"],
                f"Full APK installed-size must match Lite without embedded ELF: {installed_sizes}",
            )
            self.assertEqual(
                installed_sizes["luci-app-ark-router.apk"],
                installed_sizes["luci-app-ark-router-ap.apk"],
                f"AP APK installed-size must match Lite without embedded ELF: {installed_sizes}",
            )

    def test_06_spa_classify_ark_mutation_stage_and_format_prepare(self):
        """L6B-P0-203 & L6B-P0-306: *-stage and ksmbd-disk-action format-prepare classified as readOnly."""
        fmt_js = str(REPO / "src" / "core" / "formatters.js")
        node_script = f"""
const fs = require('fs');
const vm = require('vm');
const code = fs.readFileSync({fmt_js!r}, 'utf8');
const ctx = {{ window: {{}}, document: {{}}, console }};
vm.runInNewContext(code, ctx);
const classify = ctx.classifyArkMutation;
if (typeof classify !== 'function') throw new Error('classifyArkMutation missing');

const mustBeReadOnly = [
  ['feature-install-missing-stage'],
  ['ez-setup-install-stage'],
  ['custom-progress-stage'],
  ['ksmbd-disk-action', 'format-prepare', '/dev/sda1'],
];
for (const args of mustBeReadOnly) {{
  const r = classify('/usr/sbin/equipe-dashboard-control', args);
  if (!r || r.readOnly !== true) {{
    throw new Error('Expected readOnly=true for ' + JSON.stringify(args) + ', got ' + JSON.stringify(r));
  }}
}}

const mustBeMutating = [
  ['feature-install-missing', 'sqm'],
  ['ez-setup-install', 'full'],
  ['ksmbd-disk-action', 'format', '/dev/sda1', 'exfat', 'ARK_USB', 'tok123'],
  ['ksmbd-disk-action', 'mount', '/dev/sda1'],
];
for (const args of mustBeMutating) {{
  const r = classify('/usr/sbin/equipe-dashboard-control', args);
  if (!r || r.readOnly !== false) {{
    throw new Error('Expected readOnly=false for ' + JSON.stringify(args) + ', got ' + JSON.stringify(r));
  }}
}}
console.log('CLASSIFY_OK');
"""
        proc = subprocess.run(["node", "-e", node_script], capture_output=True, text=True, timeout=15)
        self.assertEqual(proc.returncode, 0, f"Node test failed:\n{proc.stderr}\n{proc.stdout}")
        self.assertIn("CLASSIFY_OK", proc.stdout)

    def test_07_spa_storage_wol_format_modal_token_guard_and_retry(self):
        """L6B-P0-306: formatBtn waits for formatToken + 'SIM', shows preparing state, and re-requests token on retry after error."""
        fmt_js = str(REPO / "src" / "core" / "formatters.js")
        sw_js = str(REPO / "src" / "modules" / "storage_wol.js")
        node_script = f"""
const fs = require('fs');
const vm = require('vm');

function makeDeferred() {{
  let resolve, reject;
  const promise = new Promise((res, rej) => {{ resolve = res; reject = rej; }});
  return {{ promise, resolve, reject }};
}}

function flush() {{
  return new Promise((r) => setTimeout(r, 0));
}}

function createEl(tag, attrs, children) {{
  const el = {{
    tag,
    attrs: Object.assign({{}}, attrs || {{}}),
    children: Array.isArray(children) ? children.slice() : (children != null ? [children] : []),
    listeners: {{}},
    style: {{}},
    value: (attrs && attrs.value != null) ? String(attrs.value) : '',
    disabled: !!(attrs && attrs.disabled),
    textContent: (Array.isArray(children) && children.length === 1 && typeof children[0] === 'string') ? children[0] : '',
    addEventListener(ev, fn) {{
      (this.listeners[ev] = this.listeners[ev] || []).push(fn);
    }},
    dispatch(ev) {{
      for (const fn of (this.listeners[ev] || [])) fn({{ target: this }});
    }},
    click() {{
      if (this.disabled) return;
      if (typeof this.attrs.click === 'function') this.attrs.click({{ target: this }});
      this.dispatch('click');
    }},
    forceClickRaw() {{
      if (typeof this.attrs.click === 'function') this.attrs.click({{ target: this }});
    }},
    findAll(pred, out = []) {{
      if (pred(this)) out.push(this);
      for (const c of this.children) {{
        if (c && typeof c === 'object' && typeof c.findAll === 'function') c.findAll(pred, out);
      }}
      return out;
    }},
    allText() {{
      let t = this.textContent || '';
      for (const c of this.children) {{
        if (typeof c === 'string') t += ' ' + c;
        else if (c && typeof c.allText === 'function') t += ' ' + c.allText();
      }}
      return t;
    }}
  }};
  return el;
}}

const fmtCode = fs.readFileSync({fmt_js!r}, 'utf8');
const swCode = fs.readFileSync({sw_js!r}, 'utf8');

const execCalls = [];
const deferredQueue = [];
const notifications = [];
let modalRoot = null;
let ksmbdModalReopened = 0;

const ctx = {{
  console,
  setTimeout,
  clearTimeout,
  Promise,
  JSON,
  Error,
  String,
  Array,
  Object,
  window: {{ setTimeout: () => 1, clearTimeout: () => {{}} }},
  document: {{ getElementById: () => null }},
  E: createEl,
  _t: (s) => s,
  ui: {{
    showModal(title, body) {{
      modalRoot = createEl('div', {{ title }}, body);
    }},
    hideModal() {{}},
    addNotification(_t, msg, level) {{
      notifications.push({{ text: msg && msg.allText ? msg.allText() : String(msg), level }});
    }}
  }},
  fs: {{
    exec(cmd, args) {{
      const d = makeDeferred();
      execCalls.push({{ cmd, args: args.slice(), deferred: d }});
      deferredQueue.push(d);
      return d.promise;
    }}
  }}
}};

vm.runInNewContext(fmtCode + '\\n' + swCode + '\\nthis.__mod = storageWolMethods;', ctx);
const mod = Object.assign({{}}, ctx.__mod, {{
  openKsmbdModal() {{ ksmbdModalReopened++; }}
}});

(async () => {{
  // === Scenario 1: Race condition before token arrives ===
  mod.openKsmbdFormatConfirmModal({{ device: '/dev/sda1', label: 'DATA', name: 'sda1', size: '32 GB' }});
  if (execCalls.length !== 1 || execCalls[0].args[1] !== 'format-prepare') {{
    throw new Error('Expected initial format-prepare call, got ' + JSON.stringify(execCalls.map(c => c.args)));
  }}
  // format-prepare is read-only so it must NOT acquire the global UI mutation lock!
  if (ctx.window._arkTxState && ctx.window._arkTxState.activeCount > 0) {{
    throw new Error('L6B-P0-306 regression: format-prepare triggered global UI mutation lock!');
  }}
  const inputs = modalRoot.findAll((el) => el.tag === 'input');
  const confirmInput = inputs.find((el) => (el.attrs.placeholder || '').includes('SIM'));
  const buttons = modalRoot.findAll((el) => el.tag === 'button');
  const formatBtn = buttons.find((el) => (el.attrs.class || '').includes('cbi-button-negative'));
  if (!confirmInput || !formatBtn) throw new Error('Could not find confirmInput or formatBtn');

  // Initial state: disabled and indicates preparing token
  if (!formatBtn.disabled) throw new Error('formatBtn must start disabled');
  const initText = (modalRoot.allText() + ' ' + formatBtn.textContent).toLowerCase();
  if (!/preparando|token|aguarde/.test(initText)) {{
    throw new Error('Modal/button must show token preparation indicator before token arrives; got: ' + initText);
  }}

  // User types SIM before format-prepare resolves -> MUST stay disabled!
  confirmInput.value = 'SIM';
  confirmInput.dispatch('input');
  if (!formatBtn.disabled) {{
    throw new Error('L6B-P0-306 regression: formatBtn enabled after typing SIM while formatToken is still empty!');
  }}
  // Even calling raw handler must NOT fire format without token
  formatBtn.forceClickRaw();
  if (execCalls.length !== 1) {{
    throw new Error('L6B-P0-306 regression: format RPC fired without formatToken!');
  }}

  // Resolve format-prepare #1 -> formatBtn must unlock automatically because SIM is already typed
  execCalls[0].deferred.resolve({{ code: 0, stdout: JSON.stringify({{ status: 'ok', token: 'TOK_FIRST_111' }}) }});
  await flush();
  if (formatBtn.disabled) {{
    throw new Error('formatBtn must become enabled once formatToken arrives and input is SIM');
  }}

  // === Scenario 2: Click format -> backend error -> automatic format-prepare renewal for retry ===
  formatBtn.click();
  if (execCalls.length !== 2) throw new Error('Expected format RPC call #2');
  const fmtArgs1 = execCalls[1].args;
  if (fmtArgs1[1] !== 'format' || fmtArgs1[5] !== 'TOK_FIRST_111') {{
    throw new Error('Expected format with TOK_FIRST_111, got ' + JSON.stringify(fmtArgs1));
  }}

  // Simulate recoverable format failure (token was consumed on backend)
  execCalls[1].deferred.resolve({{ code: 3, stderr: 'Device busy' }});
  await flush();

  // Must immediately request a NEW format-prepare token and keep formatBtn disabled until it arrives
  if (execCalls.length !== 3 || execCalls[2].args[1] !== 'format-prepare') {{
    throw new Error('L6B-P0-306 regression: must re-request format-prepare in .catch() for retry! Calls: ' + JSON.stringify(execCalls.map(c => c.args)));
  }}
  if (!formatBtn.disabled) {{
    throw new Error('formatBtn must remain disabled while renewal format-prepare is in flight');
  }}

  // Resolve renewal format-prepare with TOK_SECOND_222
  execCalls[2].deferred.resolve({{ code: 0, stdout: JSON.stringify({{ status: 'ok', token: 'TOK_SECOND_222' }}) }});
  await flush();
  if (formatBtn.disabled) {{
    throw new Error('formatBtn must re-enable after renewal token arrives with SIM still typed');
  }}

  // Retry click must send NEW token TOK_SECOND_222
  formatBtn.click();
  if (execCalls.length !== 4) throw new Error('Expected retry format RPC call #4');
  const fmtArgs2 = execCalls[3].args;
  if (fmtArgs2[1] !== 'format' || fmtArgs2[5] !== 'TOK_SECOND_222') {{
    throw new Error('Retry must use refreshed token TOK_SECOND_222, got ' + JSON.stringify(fmtArgs2));
  }}

  execCalls[3].deferred.resolve({{ code: 0, stdout: '{{}}' }});
  await flush();
  if (ksmbdModalReopened !== 1) throw new Error('Expected openKsmbdModal() after successful retry');

  // === Scenario 3: format-prepare fails -> formatBtn stays disabled even with SIM ===
  mod.openKsmbdFormatConfirmModal({{ device: '/dev/sdb1', label: 'USB', name: 'sdb1', size: '16 GB' }});
  const inputs3 = modalRoot.findAll((el) => el.tag === 'input');
  const confirm3 = inputs3.find((el) => (el.attrs.placeholder || '').includes('SIM'));
  const btn3 = modalRoot.findAll((el) => el.tag === 'button').find((el) => (el.attrs.class || '').includes('cbi-button-negative'));
  execCalls[4].deferred.resolve({{ code: 1, stderr: 'token error' }});
  await flush();
  confirm3.value = 'SIM';
  confirm3.dispatch('input');
  if (!btn3.disabled) throw new Error('formatBtn must stay disabled when format-prepare fails');

  console.log('STORAGE_WOL_TOKEN_OK');
}})().catch((err) => {{
  console.error(err && err.stack ? err.stack : String(err));
  process.exit(1);
}});
"""
        proc = subprocess.run(["node", "-e", node_script], capture_output=True, text=True, timeout=15)
        self.assertEqual(proc.returncode, 0, f"Node test failed:\n{proc.stderr}\n{proc.stdout}")
        self.assertIn("STORAGE_WOL_TOKEN_OK", proc.stdout)

    def test_08_run_local_tests_registers_all_four_onda1_suites(self):
        """All 4 Onda 1 test suites must be registered in tests/run_local_tests.sh."""
        runner = (REPO / "tests" / "run_local_tests.sh").read_text(encoding="utf-8")
        for suite in (
            "test_onda1_locks_concurrency_flash.py",
            "test_onda1_ipv6_doctor_wifi.py",
            "test_onda1_apps_vpn_compat.py",
            "test_onda1_pkg_ui.py",
        ):
            self.assertIn(suite, runner, f"tests/run_local_tests.sh missing {suite}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
