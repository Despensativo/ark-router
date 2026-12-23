#!/usr/bin/env python3
"""
Onda 3 — Contracts, Test Suite Integrity (L7-P0-21..35) & Build/Packaging P1 (F0-P1-05, L7-P1-05, L7-P1-07).

Behavioral and regression suite covering:
- L7-P0-21: scripts/generate_feature_contracts.py imports sys and respects --force guard cleanly
- L7-P0-22: tests/verify_feature_contracts.py parse_contracts_yaml_fallback() full YAML parity
            (single-quoted multiline + '' escapes, double-quoted escapes, null, 4-space lists/continuations)
- L7-P0-23: Reconciliation of 5 orphan contracts (ARK-SYS-008, ARK-WAN-011, ARK-PERF-006,
            ARK-WIFI-010, ARK-WIFI-011) + real action/RPC/path validation in verify_feature_contracts.py
- L7-P0-30: tests/lab/test_interference_matrix.py eliminates tautological fallback and runs real production code
- L7-P0-31: tests/test_senior_audit_fixes.py substring leak detection for .dest='lan'
- L7-P0-32: tests/test_harness.py preserves standard unittest.TestSuite.run lifecycle
            (setUpClass/tearDownClass/setUpModule/tearDownModule/expectedFailure) & no os.environ or /tmp races
- L7-P0-33: ark_calculate_rps_mask real shell execution across 1..64 cores + edge cases
- L7-P0-34: tests/deploy_to_vm.ps1 defines $distDir, removes Invoke-Expression, chmod +x all required paths
- L7-P0-35: tests/run_local_tests.sh and .github/workflows/lint.yml integrate test_port_topology_remap.py
            and the 3 Onda 3 suites
- L7-P1-07: scripts/build_frontend_bundle.py full C/gettext PO unescape (\", \\, \n, \t, \r) + multiline PO
- F0-P1-05 & L7-P1-05: Makefile, build-ipk-mac.py and build-apk-mac.py Lite/Full mutual exclusion (CONFLICTS /
            provides=1 / replaces) and all 9 uci-defaults executed in clean alphabetical order without duplication
"""

import importlib.util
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
TESTS_DIR = REPO / "tests"
SCRIPTS_DIR = REPO / "scripts"
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import test_harness  # noqa: E402
import verify_feature_contracts as vfc  # noqa: E402
import build_frontend_bundle as bfb  # noqa: E402

try:
    import yaml
except ImportError:
    yaml = None

EXPECTED_9_UCI_DEFAULTS = [
    "99-ark-cone-rom",
    "99-ark-router-dhcp-sanitize",
    "99-ark-router-doctor",
    "99-ark-router-leds",
    "99-ark-router-mwan3",
    "99-ark-router-ntp-clock",
    "99-ark-router-theme",
    "99-ark-router-uhttpd",
    "99-ark-router-upnp",
    "99-ark-router-wifi",
    "99-ark-shaper-rom",
    "99-ark-uhttpd-turbo",
]


def _find_apk_bin():
    return shutil.which("apk") or (
        "/Users/user/.antigravity-tools-env/bin/apk"
        if os.path.isfile("/Users/user/.antigravity-tools-env/bin/apk")
        else None
    )


class TestOnda3ContractsAndP1(unittest.TestCase):
    def test_01_l7_p0_21_generate_feature_contracts_imports_sys_and_guards_force(self):
        """L7-P0-21: generate_feature_contracts.py must import sys and exit 1 cleanly without --force (no NameError)."""
        gen_path = REPO / "scripts" / "generate_feature_contracts.py"
        res = subprocess.run(
            [sys.executable, str(gen_path)],
            cwd=str(REPO),
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(res.returncode, 1, f"Expected exit 1 without --force, got {res.returncode}")
        self.assertNotIn("NameError", res.stderr, f"NameError detected:\n{res.stderr}")
        self.assertIn("--force", res.stdout)

        # Load module and confirm all 5 reconciled contracts are present in FEATURES
        spec = importlib.util.spec_from_file_location("gen_fc_mod", gen_path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        gen_by_id = {f["id"]: f for f in mod.FEATURES}
        self.assertEqual(len(gen_by_id), 76, "Generator FEATURES must contain all 76 contracts")
        for fid in ("ARK-SYS-008", "ARK-WAN-011", "ARK-PERF-006", "ARK-WIFI-010", "ARK-WIFI-011"):
            self.assertIn(fid, gen_by_id, f"{fid} missing from generate_feature_contracts.py")

    def test_02_l7_p0_22_yaml_fallback_parity_and_edge_cases(self):
        """L7-P0-22: parse_contracts_yaml_fallback matches PyYAML 100% and handles multiline, escapes, null, 4-space lists."""
        raw = (REPO / "tests" / "feature_contracts.yaml").read_text(encoding="utf-8")
        fallback_data = vfc.parse_contracts_yaml_fallback(raw)
        if yaml is not None:
            pyyaml_data = yaml.safe_load(raw)
            self.assertEqual(
                fallback_data,
                pyyaml_data,
                "parse_contracts_yaml_fallback() diverged from yaml.safe_load() on tests/feature_contracts.yaml",
            )

        # Verify the 5 previously corrupted contracts specifically
        by_id = {f["id"]: f for f in fallback_data["features"]}
        self.assertEqual(
            by_id["ARK-SYS-001"]["purpose"],
            "Atribuir apelidos customizados (ex: 'TV Sala', 'Celular João') aos endereços MAC para fácil identificação visual em todo o sistema.",
        )
        self.assertFalse(by_id["ARK-WAN-008"]["purpose"].startswith("'"))
        self.assertFalse(by_id["ARK-LAN-001"]["purpose"].startswith("'"))
        self.assertFalse(by_id["ARK-WIFI-006"]["hw_limitations"].startswith("'"))
        self.assertFalse(by_id["ARK-SYS-004"]["purpose"].startswith("'"))

        # Verify edge cases: null, ~, negative int, double-quoted escapes, 4-space list + continuation, inline comment
        synthetic = (
            "metadata:\n"
            "  version: 2.2.31  # comment\n"
            "  total_features: 1\n"
            "  empty_a: null\n"
            "  empty_b: ~\n"
            "  neg_num: -42\n"
            "features:\n"
            "- id: ARK-SYN-001\n"
            "  purpose: 'Single ''quoted'' line one\n"
            "    and line two'\n"
            "  dq_val: \"Line1\\n\\t\\\"quote\\\" and \\\\ backslash and ''two-single''\"\n"
            "  files:\n"
            "    - root/usr/lib/ark/common.sh\n"
            "    - multi line\n"
            "      item value\n"
            "  uci_configs:\n"
            "    - package: equipe_perf\n"
            "      sections: []\n"
            "  real_hw_required: false\n"
        )
        parsed = vfc.parse_contracts_yaml_fallback(synthetic)
        self.assertEqual(parsed["metadata"]["version"], "2.2.31")
        self.assertIsNone(parsed["metadata"]["empty_a"])
        self.assertIsNone(parsed["metadata"]["empty_b"])
        self.assertEqual(parsed["metadata"]["neg_num"], -42)
        f0 = parsed["features"][0]
        self.assertEqual(f0["purpose"], "Single 'quoted' line one and line two")
        self.assertEqual(f0["dq_val"], "Line1\n\t\"quote\" and \\ backslash and ''two-single''")
        self.assertEqual(f0["files"], ["root/usr/lib/ark/common.sh", "multi line item value"])
        self.assertEqual(f0["uci_configs"], [{"package": "equipe_perf", "sections": []}])

        # Empty YAML file must raise ValueError cleanly in load_contracts_data
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False, encoding="utf-8") as tf:
            tf.write("# only comment\n")
            empty_yaml = tf.name
        try:
            if yaml is not None:
                with self.assertRaises(ValueError):
                    vfc.load_contracts_data(empty_yaml)
        finally:
            os.unlink(empty_yaml)

    def test_03_l7_p0_23_reconciled_contracts_and_real_symbol_validation(self):
        """L7-P0-23: 5 orphan contracts reconciled to real code & validator catches orphan actions/RPCs/paths."""
        contracts = vfc.load_contracts_data(str(REPO / "tests" / "feature_contracts.yaml"))
        acl_pkgs = vfc.load_acl_packages()
        symbols = vfc.load_real_codebase_symbols(str(REPO))
        doc_content = (REPO / "docs" / "FEATURE_AUDIT_AND_REBOOT.md").read_text(encoding="utf-8")

        seen_ids, errors, _ = vfc.validate_contract_objects(
            contracts, acl_pkgs, doc_content, codebase_symbols=symbols
        )
        self.assertEqual(len(seen_ids), 76)
        self.assertEqual(errors, [], f"Contract errors found: {errors}")

        by_id = {f["id"]: f for f in contracts["features"]}
        # ARK-SYS-008
        sys8 = by_id["ARK-SYS-008"]
        self.assertIn("ntp-sync-browser", sys8["actions"])
        self.assertIn("ntp-configure-smart", sys8["actions"])
        self.assertNotIn("ntp-sync", sys8["actions"])
        self.assertNotIn("ntp-save", sys8["actions"])
        self.assertIn("/etc/ark-clock.epoch", sys8["persistent_data"])
        self.assertNotIn("/etc/ark-clock-epoch", sys8["persistent_data"])
        self.assertIn("START=01", sys8["boot_behavior"])

        # ARK-WAN-011
        wan11 = by_id["ARK-WAN-011"]
        self.assertIn("ipv6-mode-set nptv6", wan11["actions"])
        self.assertNotIn("ipv6-npt-status", wan11["actions"])
        self.assertNotIn("ipv6-npt-set", wan11["actions"])
        self.assertNotIn("/usr/sbin/equipe-dashboard-control ipv6-npt-*", wan11["rpc_endpoints"])

        # ARK-PERF-006
        perf6 = by_id["ARK-PERF-006"]
        self.assertIn("dns-turbo-save", perf6["actions"])
        self.assertNotIn("dns-cache-set", perf6["actions"])
        perf_uci = {u["package"]: u["sections"] for u in perf6["uci_configs"]}
        self.assertIn("equipe_perf", perf_uci)
        self.assertIn("settings", perf_uci["equipe_perf"])

        # ARK-WIFI-010
        wifi10 = by_id["ARK-WIFI-010"]
        self.assertIn("wifi-roaming-toggle", wifi10["actions"])
        self.assertNotIn("wifi-roaming-set", wifi10["actions"])

        # ARK-WIFI-011
        wifi11 = by_id["ARK-WIFI-011"]
        self.assertIn("wifi-enhancer-status", wifi11["actions"])
        self.assertIn("wifi-enhancer-upgrade", wifi11["actions"])
        self.assertNotIn("wifi-smart-enhance", wifi11["actions"])
        self.assertIn("/tmp/ark_wifi_enhancer.status", wifi11["temp_data"])
        self.assertNotIn("/tmp/ark_wifi_enhance.status", wifi11["temp_data"])

        # Negative test: verifier must reject orphan actions, orphan RPCs, and path traversal
        neg_ok, neg_msg = vfc.run_negative_self_tests(acl_pkgs, codebase_symbols=symbols)
        self.assertTrue(neg_ok, neg_msg)

    def test_04_l7_p0_30_and_31_no_tautologies_in_interference_and_senior_audit(self):
        """L7-P0-30 & L7-P0-31: interference matrix and senior audit fixes have real assertions, not tautologies."""
        interf_src = (REPO / "tests" / "lab" / "test_interference_matrix.py").read_text(encoding="utf-8")
        self.assertNotIn('else "wan"', interf_src, "Tautological fallback else 'wan' must not exist in test_04")
        m_t5 = re.search(r"def test_05_qos_per_device_does_not_overwrite_main_sqm\(self\):(.*?)def test_06_", interf_src, re.S)
        self.assertIsNotNone(m_t5)
        self.assertIn("self.sb.run_control(", m_t5.group(1), "test_05 must execute production code via run_control")

        senior_src = (REPO / "tests" / "test_senior_audit_fixes.py").read_text(encoding="utf-8")
        self.assertNotIn('assertNotIn(".dest=\'lan\'", [', senior_src)
        self.assertIn('any(".dest=\'lan\'" in ln for ln in', senior_src)

        # Behavioral proof that substring check catches a leaked forwarding line
        leaked_fw = "firewall.@forwarding[0].src='wgclient_vpn'\nfirewall.@forwarding[0].dest='lan'\n"
        wg_lines = [
            ln for ln in leaked_fw.splitlines()
            if ("forwarding" in ln or "wgclient" in ln or ".dest=" in ln) and "Allow-WGClient" not in ln
        ]
        self.assertTrue(any(".dest='lan'" in ln for ln in wg_lines), "Substring check must detect .dest='lan' leak")

    def test_05_l7_p0_32_unittest_suite_not_monkeypatched_and_lifecycle_intact(self):
        """L7-P0-32: test_harness does NOT monkey-patch unittest.TestSuite.run; class fixtures & expectedFailure work."""
        self.assertEqual(
            unittest.TestSuite.run.__module__,
            "unittest.suite",
            f"unittest.TestSuite.run was monkey-patched to {unittest.TestSuite.run.__module__}",
        )
        harness_src = (REPO / "tests" / "test_harness.py").read_text(encoding="utf-8")
        self.assertNotIn("unittest.TestSuite.run =", harness_src)

        # Verify setUpClass, tearDownClass, and expectedFailure execute properly with >= 6 tests
        events = []

        class _LifecycleProbe(unittest.TestCase):
            @classmethod
            def setUpClass(cls):
                events.append("setUpClass")

            @classmethod
            def tearDownClass(cls):
                events.append("tearDownClass")

            def test_a(self):
                events.append("a")

            def test_b(self):
                events.append("b")

            def test_c(self):
                events.append("c")

            def test_d(self):
                events.append("d")

            def test_e(self):
                events.append("e")

            @unittest.expectedFailure
            def test_f_expected_fail(self):
                events.append("f")
                self.fail("intentional expectedFailure")

        suite = unittest.defaultTestLoader.loadTestsFromTestCase(_LifecycleProbe)
        res = unittest.TestResult()
        suite.run(res)
        self.assertEqual(res.testsRun, 6)
        self.assertEqual(len(res.expectedFailures), 1)
        self.assertEqual(events[0], "setUpClass")
        self.assertEqual(events[-1], "tearDownClass")

        # Verify no global os.environ['ARK_TEST_ARCH'] mutation or host /tmp collisions in test suites
        hw_src = (REPO / "tests" / "test_hardware_tune.py").read_text(encoding="utf-8")
        sqm_src = (REPO / "tests" / "test_sqm_reliability.py").read_text(encoding="utf-8")
        wan_src = (REPO / "tests" / "test_wan_matrix.py").read_text(encoding="utf-8")
        self.assertNotIn('os.environ["ARK_TEST_ARCH"]', hw_src)
        self.assertNotIn("os.environ['ARK_TEST_ARCH']", sqm_src)
        self.assertNotIn("Path('/tmp/ark_sqm_cake_mq.state')", sqm_src)
        self.assertNotIn("> /tmp/equipe-dashboard-install-missing.stage", wan_src)

    def test_06_l7_p0_33_rps_mask_real_shell_execution(self):
        """L7-P0-33: ark_calculate_rps_mask in common.sh executed directly via /bin/sh for 1..64 cores & edge cases."""
        hw_src = (REPO / "tests" / "test_hardware_tune.py").read_text(encoding="utf-8")
        m_t7 = re.search(r"def test_07_rps_mask_calculation_for_all_cores\(self\):(.*?)def test_08_", hw_src, re.S)
        self.assertIsNotNone(m_t7)
        self.assertIn("ark_calculate_rps_mask", m_t7.group(1))
        self.assertIn("self.sb.run_sh(", m_t7.group(1))

        sb = test_harness.RouterSandbox()
        try:
            cases = {
                1: "1",
                2: "3",
                3: "7",
                4: "f",
                8: "ff",
                16: "ffff",
                32: "ffffffff",
                36: "f,ffffffff",
                48: "ffff,ffffffff",
                64: "ffffffff,ffffffff",
            }
            for cores, expected in cases.items():
                r = sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"; ark_calculate_rps_mask {cores}')
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(r.stdout.strip(), expected, f"Mismatch for {cores} cores")
        finally:
            sb.cleanup()

    def test_07_l7_p0_34_deploy_to_vm_ps1_hardened(self):
        """L7-P0-34: deploy_to_vm.ps1 defines $distDir, eliminates Invoke-Expression, and chmod +x all required paths."""
        ps1 = (REPO / "tests" / "deploy_to_vm.ps1").read_text(encoding="utf-8")
        self.assertRegex(ps1, r"\$distDir\s*=", "$distDir must be explicitly defined before Join-Path")
        self.assertNotIn("Invoke-Expression", ps1, "Invoke-Expression must not be used in deploy_to_vm.ps1")
        for safe_call in ("& tar ", "& scp ", "& ssh "):
            self.assertIn(safe_call, ps1, f"Expected safe call operator '{safe_call.strip()}' in deploy_to_vm.ps1")
        for req_path in (
            "/etc/ppp/ip-up.d/*",
            "/etc/hotplug.d/*/*",
            "/etc/uci-defaults/*",
            "/usr/lib/ark/*.uc",
            "/lib/netifd/proto/*.sh",
        ):
            self.assertIn(req_path, ps1, f"deploy_to_vm.ps1 missing chmod +x target '{req_path}'")

    def test_08_l7_p0_35_runner_and_ci_integrate_port_topology_and_onda3_suites(self):
        """L7-P0-35: run_local_tests.sh and .github/workflows/lint.yml run port_topology_remap + all 3 Onda 3 suites."""
        runner = (REPO / "tests" / "run_local_tests.sh").read_text(encoding="utf-8")
        lint_yml = (REPO / ".github" / "workflows" / "lint.yml").read_text(encoding="utf-8")
        required_suites = (
            "test_port_topology_remap.py",
            "test_onda3_contracts_p1.py",
            "test_onda3_boot_datapath_p1.py",
            "test_onda3_sec_wifi_spa_p1.mjs",
        )
        for suite in required_suites:
            self.assertIn(suite, runner, f"{suite} missing from tests/run_local_tests.sh")
            self.assertIn(suite, lint_yml, f"{suite} missing from .github/workflows/lint.yml")

        # Syntax check run_local_tests.sh with bash -n
        chk = subprocess.run(["bash", "-n", str(REPO / "tests" / "run_local_tests.sh")], capture_output=True, text=True)
        self.assertEqual(chk.returncode, 0, chk.stderr)

    def test_09_l7_p1_07_po_unescape_multiline_and_validate_syntax_guard(self):
        """L7-P1-07: build_frontend_bundle.py unescapes C/gettext escapes cleanly in one pass and parses multiline PO."""
        # Single-pass C/gettext unescape: \\n must become literal \n (backslash + n), NOT newline!
        self.assertEqual(bfb.unescape_po_string(r'Clique em \"+ Nova Regra\"'), 'Clique em "+ Nova Regra"')
        self.assertEqual(bfb.unescape_po_string(r'Path C:\\temp\\file'), r'Path C:\temp\file')
        self.assertEqual(bfb.unescape_po_string(r'Line1\nLine2\tIndented\rEnd'), "Line1\nLine2\tIndented\rEnd")
        self.assertEqual(bfb.unescape_po_string(r'Literal \\n not newline'), r'Literal \n not newline')
        self.assertEqual(bfb.unescape_po_string(r'Escaped \\\"quote\\\"'), r'Escaped \"quote\"')

        po_sample = (
            'msgid ""\n'
            'msgstr ""\n'
            '"Content-Type: text/plain; charset=UTF-8\\n"\n\n'
            'msgid "Clique em \\"+ Nova Regra\\""\n'
            'msgstr "Click \\"+ New Rule\\""\n\n'
            'msgid ""\n'
            '"Linha 1\\n"\n'
            '"Linha 2\\tFim"\n'
            'msgstr ""\n'
            '"Line 1\\n"\n'
            '"Line 2\\tEnd"\n'
        )
        parsed = bfb.parse_po_content(po_sample)
        self.assertNotIn("", parsed, "PO header must be skipped")
        self.assertEqual(parsed['Clique em "+ Nova Regra"'], 'Click "+ New Rule"')
        self.assertEqual(parsed["Linha 1\nLinha 2\tFim"], "Line 1\nLine 2\tEnd")

        # Validate syntax rejects bad JS file
        with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as tf:
            tf.write("function broken( { return 1;\n")
            bad_js = tf.name
        try:
            self.assertFalse(bfb.validate_syntax(bad_js), "validate_syntax must fail on invalid JS")
        finally:
            os.unlink(bad_js)

    def test_10_f0_p1_05_and_l7_p1_05_makefile_conflicts_and_9_uci_defaults(self):
        """F0-P1-05 & L7-P1-05: Makefile declares triple Lite/Full/AP CONFLICTS and runs all 9 uci-defaults alphabetically."""
        mk = (REPO / "Makefile").read_text(encoding="utf-8")
        all_pkgs = ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap")
        for pkg in all_pkgs:
            m_pkg = re.search(rf"define Package/{re.escape(pkg)}\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_pkg, f"Missing Package/{pkg} block in Makefile")
            m_conf = re.search(r"CONFLICTS:=(.+)", m_pkg.group(1))
            self.assertIsNotNone(m_conf, f"Missing CONFLICTS in Package/{pkg}")
            declared = set(m_conf.group(1).split())
            expected = set(all_pkgs) - {pkg}
            self.assertEqual(declared, expected, f"Package/{pkg} CONFLICTS mismatch: {declared} != {expected}")

        # Check actual root/etc/uci-defaults directory matches EXPECTED_9_UCI_DEFAULTS exactly
        actual_ucid = sorted(p.name for p in (REPO / "root" / "etc" / "uci-defaults").iterdir() if not p.name.startswith("."))
        self.assertEqual(actual_ucid, EXPECTED_9_UCI_DEFAULTS)

        for pkg in all_pkgs:
            m_post = re.search(rf"define Package/{re.escape(pkg)}/postinst\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_post)
            post_body = m_post.group(1)
            positions = [post_body.find(name) for name in EXPECTED_9_UCI_DEFAULTS]
            self.assertTrue(all(pos >= 0 for pos in positions), f"{pkg}/postinst missing uci-defaults: {positions}")
            self.assertEqual(positions, sorted(positions), f"{pkg}/postinst uci-defaults must be in alphabetical order")
            self.assertIn("rm -f", post_body, f"{pkg}/postinst must remove executed uci-defaults to avoid duplication")

    def test_11_f0_p1_05_and_l7_p1_05_real_ipk_and_apk_conflicts_and_postinst(self):
        """F0-P1-05 & L7-P1-05: Real IPK and APK builds emit triple Lite/Full/AP CONFLICTS and 9 alphabetical uci-defaults."""
        with tempfile.TemporaryDirectory(prefix="ark_o3_pkg_") as td:
            env = os.environ.copy()
            env["COPYFILE_DISABLE"] = "1"
            env["ARK_PACKAGE_OUTPUT_DIR"] = td

            # 1. Real IPK build
            r_ipk = subprocess.run(
                [sys.executable, str(REPO / "scripts" / "build-ipk-mac.py"), "--no-bump"],
                cwd=str(REPO),
                env=env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(r_ipk.returncode, 0, f"build-ipk-mac.py failed:\n{r_ipk.stderr}")

            for alias, expected_others in (
                ("luci-app-ark-router.ipk", ("luci-app-ark-router-full", "luci-app-ark-router-ap")),
                ("luci-app-ark-router-full.ipk", ("luci-app-ark-router", "luci-app-ark-router-ap")),
                ("luci-app-ark-router-ap.ipk", ("luci-app-ark-router", "luci-app-ark-router-full")),
            ):
                with tarfile.open(Path(td) / alias, "r:gz") as outer:
                    ctrl_raw = outer.extractfile("./control.tar.gz").read()
                with tarfile.open(fileobj=io.BytesIO(ctrl_raw), mode="r:gz") as ctar:
                    ctrl_txt = ctar.extractfile("./control").read().decode("utf-8")
                    postinst_txt = ctar.extractfile("./postinst").read().decode("utf-8")
                ctrl_lines = {line.split(":", 1)[0]: line.split(":", 1)[1].strip() for line in ctrl_txt.splitlines() if ":" in line}
                conflicts_set = {p.strip() for p in ctrl_lines.get("Conflicts", "").split(",") if p.strip()}
                replaces_set = {p.strip() for p in ctrl_lines.get("Replaces", "").split(",") if p.strip()}
                self.assertEqual(conflicts_set, set(expected_others), f"{alias} control Conflicts mismatch: {conflicts_set}")
                self.assertEqual(replaces_set, set(expected_others), f"{alias} control Replaces mismatch: {replaces_set}")
                positions = [postinst_txt.find(name) for name in EXPECTED_9_UCI_DEFAULTS]
                self.assertTrue(all(pos >= 0 for pos in positions), f"{alias} postinst missing uci-defaults")
                self.assertEqual(positions, sorted(positions), f"{alias} postinst uci-defaults out of alphabetical order")
                self.assertIn('rm -f "/etc/uci-defaults/$_ucid"', postinst_txt)

            # 2. Real APK build (when apk binary is available)
            apk_bin = _find_apk_bin()
            if apk_bin:
                r_apk = subprocess.run(
                    [sys.executable, str(REPO / "scripts" / "build-apk-mac.py"), "--no-bump"],
                    cwd=str(REPO),
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=60,
                )
                self.assertEqual(r_apk.returncode, 0, f"build-apk-mac.py failed:\n{r_apk.stderr}")

                for alias, expected_others in (
                    ("luci-app-ark-router.apk", ("luci-app-ark-router-full", "luci-app-ark-router-ap")),
                    ("luci-app-ark-router-full.apk", ("luci-app-ark-router", "luci-app-ark-router-ap")),
                    ("luci-app-ark-router-ap.apk", ("luci-app-ark-router", "luci-app-ark-router-full")),
                ):
                    pkg_path = Path(td) / alias
                    ver = subprocess.run(
                        [apk_bin, "verify", "--allow-untrusted", str(pkg_path)],
                        capture_output=True,
                        text=True,
                        env=env,
                    )
                    self.assertEqual(ver.returncode, 0, ver.stderr)
                    dump = subprocess.run(
                        [apk_bin, "adbdump", str(pkg_path)],
                        capture_output=True,
                        text=True,
                        env=env,
                    )
                    self.assertEqual(dump.returncode, 0, dump.stderr)
                    for other_pkg in expected_others:
                        self.assertIn(f"'!{other_pkg}'", dump.stdout, f"{alias} missing negative dep !{other_pkg}")
                        self.assertIn(f"- {other_pkg}", dump.stdout, f"{alias} missing replaces {other_pkg}")
                    self.assertIn("luci-app-ark-router-any=1", dump.stdout, f"{alias} missing versioned provides=1")

                apk_src = (REPO / "scripts" / "build-apk-mac.py").read_text(encoding="utf-8")
                positions = [apk_src.find(name) for name in EXPECTED_9_UCI_DEFAULTS]
                self.assertTrue(all(pos >= 0 for pos in positions), "build-apk-mac.py missing uci-defaults")
                self.assertEqual(positions, sorted(positions), "build-apk-mac.py uci-defaults out of alphabetical order")


if __name__ == "__main__":
    unittest.main()
