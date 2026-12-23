#!/usr/bin/env python3
"""
ARK Router v3.0.0 — ASU Removal & Kernel OTA Shield Contract Tests.
In v3.0.0, Attended Sysupgrade / owut are removed from all flavors to protect custom ARK Kernels:
  - asu-check-status reports disabled by default
  - asu-check-toggle 1 fails closed when attendedsysupgrade is absent
  - asu-check-toggle 0 is idempotent (ok) without creating /etc/config/attendedsysupgrade
  - selfUpdatePanel renders without legacy Attended Sysupgrade toggle
"""
import json
import os
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_harness import RouterSandbox


class TestAsuRemovalAndShield(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_asu_check_status_default(self):
        res = self.sb.run_control("asu-check-status")
        self.assertEqual(res.returncode, 0, f"asu-check-status failed: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertFalse(data.get("enabled"))
        self.assertEqual(data.get("status"), "disabled")

    def test_02_asu_check_toggle_blocked_without_package(self):
        r1 = self.sb.run_control("asu-check-toggle", "1")
        self.assertNotEqual(r1.returncode, 0, "asu-check-toggle 1 must fail closed without attendedsysupgrade")
        self.assertIn("removido", r1.stderr.lower())
        self.assertFalse((Path(self.sb.etc_config) / "attendedsysupgrade").exists())

        r0 = self.sb.run_control("asu-check-toggle", "0")
        self.assertEqual(r0.returncode, 0, f"asu-check-toggle 0 should succeed idempotently: {r0.stderr}")
        self.assertEqual(r0.stdout.strip(), "ok")
        self.assertFalse((Path(self.sb.etc_config) / "attendedsysupgrade").exists())

    def test_03_asu_check_toggle_invalid_input(self):
        res = self.sb.run_control("asu-check-toggle", "invalid")
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(res.returncode, 2)

    def test_04_frontend_self_update_panel_without_legacy_asu_toggle(self):
        node_bin = shutil.which("node")
        if not node_bin:
            self.skipTest("Node.js unavailable")

        repo_dir = Path(__file__).resolve().parent.parent
        bundle_path = repo_dir / "root/www/luci-static/resources/view/equipe-dashboard/overview.js"
        bundle_content = bundle_path.read_text(encoding="utf-8")

        test_js = """
        const fs = require('fs');
        const code = fs.readFileSync(0, 'utf8');
        function createEl(tag, attrs, children) {
            return {
                tag,
                attrs: attrs || {},
                children: Array.isArray(children) ? children : (children != null ? [children] : []),
                appendChild(c) { this.children.push(c); return c; },
                addEventListener() {},
                setAttribute(k, v) { this.attrs[k] = v; },
                getAttribute(k) { return this.attrs[k]; },
                classList: { add() {}, remove() {}, toggle() {} },
                style: {},
                toString() {
                    const childStr = this.children.map(c => typeof c === 'object' ? (c ? c.toString() : '') : String(c)).join(' ');
                    return `<${tag}>${childStr}</${tag}>`;
                }
            };
        }
        const headMock = createEl('head', {}, []);
        const bodyMock = createEl('body', {}, []);
        const sandbox = {
            window: { ARK_VERSION: '3.0.0', addEventListener: () => {} },
            document: {
                head: headMock, body: bodyMock,
                getElementById: () => null,
                querySelector: (sel) => sel === 'head' ? headMock : createEl('div', {}, []),
                querySelectorAll: () => []
            },
            E: createEl,
            L: { bind: (fn, ctx, ...args) => fn.bind(ctx, ...args), resource: (p) => '/' + p, url: (p) => '/' + p },
            rpc: { declare: () => () => Promise.resolve({}) },
            ui: { showModal: () => {}, addNotification: () => {} },
            fs: { exec: () => Promise.resolve({ code: 0 }) },
            view: { extend: function(obj) { return function() { Object.assign(this, obj); }; } },
            baseclass: { extend: function(obj) { return function() { Object.assign(this, obj); }; } }
        };
        const ViewClass = new Function('sandbox', 'with(sandbox) { ' + code + '\\n }')(sandbox);
        const v = new ViewClass();
        v.capabilities = { update: { asu_check: false, manager: 'apk', current: '3.0.0' } };
        const html = v.selfUpdatePanel().toString();
        if (!html.includes('Attended Sysupgrade / owut removidos')) throw new Error('Missing ASU removal notice in selfUpdatePanel: ' + html);
        if (html.includes('Verificação do OpenWrt Base')) throw new Error('Legacy ASU toggle leaked into selfUpdatePanel');
        console.log('OK_ASU_REMOVED_V3');
        """
        proc = subprocess.run([node_bin, "-e", test_js], input=bundle_content, capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("OK_ASU_REMOVED_V3", proc.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
