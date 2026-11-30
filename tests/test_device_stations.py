#!/usr/bin/env python3
import unittest
import json
import os
from test_harness import RouterSandbox

class TestDeviceStations(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_device_stations_returns_valid_json(self):
        res = self.sb.run_control("device-stations")
        self.assertEqual(res.returncode, 0, f"device-stations falhou: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertIn("main_wifi_count", data)
        self.assertIn("guest_wifi_count", data)
        self.assertIn("total_wifi_count", data)
        self.assertIn("total_wired_count", data)
        self.assertIn("stations", data)
        self.assertIn("wired", data)
        self.assertIsInstance(data["stations"], list)
        self.assertIsInstance(data["wired"], list)

    def test_02_device_stations_mock_file(self):
        mock_data = {
            "main_wifi_count": 3,
            "guest_wifi_count": 1,
            "total_wifi_count": 4,
            "total_wired_count": 2,
            "stations": [
                {
                    "mac": "AA:BB:CC:DD:EE:11",
                    "ip": "192.168.1.101",
                    "name": "iPhone-User",
                    "ifname": "wlan0",
                    "ssid": "CASA_ARK",
                    "band": "5g",
                    "band_label": "5 GHz",
                    "signal": -48,
                    "is_guest": False
                },
                {
                    "mac": "AA:BB:CC:DD:EE:22",
                    "ip": "192.168.1.102",
                    "name": "Smart-TV",
                    "ifname": "wlan0",
                    "ssid": "CASA_ARK",
                    "band": "5g",
                    "band_label": "5 GHz",
                    "signal": -52,
                    "is_guest": False
                },
                {
                    "mac": "AA:BB:CC:DD:EE:33",
                    "ip": "192.168.1.103",
                    "name": "ESP32-Lampada",
                    "ifname": "wlan1",
                    "ssid": "CASA_ARK",
                    "band": "2g",
                    "band_label": "2,4 GHz",
                    "signal": -60,
                    "is_guest": False
                },
                {
                    "mac": "AA:BB:CC:DD:EE:44",
                    "ip": "192.168.1.201",
                    "name": "Visitante-1",
                    "ifname": "wlan0-1",
                    "ssid": "EQUIPE-X-VISITANTES",
                    "band": "5g",
                    "band_label": "5 GHz",
                    "signal": -65,
                    "is_guest": True
                }
            ],
            "wired": [
                {
                    "mac": "11:22:33:44:55:66",
                    "ip": "192.168.1.50",
                    "name": "Desktop-PC",
                    "device": "lan1",
                    "is_guest": False
                }
            ]
        }
        mock_path = os.path.join(self.sb.temp_dir, "tmp", "ark_mock_stations.json")
        os.makedirs(os.path.dirname(mock_path), exist_ok=True)
        with open(mock_path, "w", encoding="utf-8") as f:
            json.dump(mock_data, f)

        res = self.sb.run_control("device-stations")
        self.assertEqual(res.returncode, 0, f"device-stations falhou com mock: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertEqual(data["main_wifi_count"], 3)
        self.assertEqual(data["guest_wifi_count"], 1)
        self.assertEqual(data["total_wifi_count"], 4)
        self.assertEqual(len(data["stations"]), 4)
        self.assertEqual(data["stations"][0]["ssid"], "CASA_ARK")
        self.assertEqual(data["stations"][3]["ssid"], "EQUIPE-X-VISITANTES")

    def test_03_wifi_topology_extra_lan_ssid_phy0_ap1_never_leaks_into_guest(self):
        import subprocess
        from pathlib import Path
        repo = Path(__file__).resolve().parents[1]
        helpers_js = repo / "src/core/helpers.js"
        node_code = (
            "const fs = require('fs'), vm = require('vm');\n"
            f"const code = fs.readFileSync({json.dumps(str(helpers_js))}, 'utf8');\n"
            "const ctx = { E: () => ({}), _t: (s) => s, translateText: (s) => s };\n"
            "vm.runInNewContext(code, ctx);\n"
            "const wirelessUci = { values: {\n"
            "  radio0: { '.type': 'wifi-device', '.name': 'radio0', band: '2g', disabled: '0' },\n"
            "  radio1: { '.type': 'wifi-device', '.name': 'radio1', band: '5g', disabled: '0' },\n"
            "  default_radio0: { '.type': 'wifi-iface', '.name': 'default_radio0', device: 'radio0', mode: 'ap', network: 'lan', ssid: 'CASA_ARK', disabled: '0' },\n"
            "  pessoal_radio0: { '.type': 'wifi-iface', '.name': 'pessoal_radio0', device: 'radio0', mode: 'ap', network: 'lan', ssid: 'Casa_Ark_6G', disabled: '0' },\n"
            "  default_radio1: { '.type': 'wifi-iface', '.name': 'default_radio1', device: 'radio1', mode: 'ap', network: 'lan', ssid: 'CASA_ARK', disabled: '0' },\n"
            "  guest_radio1: { '.type': 'wifi-iface', '.name': 'guest_radio1', device: 'radio1', mode: 'ap', network: 'guest', ssid: 'Tv casa', disabled: '0' }\n"
            "}};\n"
            "// Simula boot onde radio0 (phy0-ap0 + phy0-ap1) ja subiu mas radio1 (5 GHz) ainda esta em CAC sem ifname\n"
            "const bootStatus = {\n"
            "  radio0: { up: true, config: { band: '2g' }, interfaces: [\n"
            "    { section: 'default_radio0', ifname: 'phy0-ap0', config: { network: ['lan'], ssid: 'CASA_ARK' } },\n"
            "    { section: 'pessoal_radio0', ifname: 'phy0-ap1', config: { network: ['lan'], ssid: 'Casa_Ark_6G' } }\n"
            "  ]},\n"
            "  radio1: { up: false, config: { band: '5g' }, interfaces: [] }\n"
            "};\n"
            "const topo = ctx.wifiTopology(bootStatus, wirelessUci);\n"
            "if (topo.guestIfnames.includes('phy0-ap1')) { console.error('phy0-ap1 leaked to guestIfnames:', topo); process.exit(1); }\n"
            "if (!topo.mainIfnames.includes('phy0-ap1')) { console.error('phy0-ap1 missing from mainIfnames:', topo); process.exit(1); }\n"
            "if (topo.ifaceMeta['phy0-ap1'].isGuest) { console.error('phy0-ap1 marked isGuest:', topo.ifaceMeta['phy0-ap1']); process.exit(1); }\n"
            "const protoMap = ctx.deviceIpProtocolMap({ values: {} }, 'dual_stack', { values: {\n"
            "  ark_ipad: { '.type': 'host', mac: '00:E0:4C:68:0B:D5', name: 'iPadCristianArk-lan', tag: 'ark_v6only' }\n"
            "}});\n"
            "if (protoMap['00:E0:4C:68:0B:D5'] !== 'ipv6_only') { console.error('ark_v6only not mapped:', protoMap); process.exit(1); }\n"
        )
        p = subprocess.run(["node", "-e", node_code], capture_output=True, text=True, timeout=5)
        self.assertEqual(p.returncode, 0, p.stderr)

    def test_04_ipv6_only_slaac_wired_discovery_and_doctor_reconcile(self):
        self.sb.uci_set("dhcp.ark_00e04c680bd5=host")
        self.sb.uci_set("dhcp.ark_00e04c680bd5.name=iPadCristianArk-lan")
        self.sb.uci_set("dhcp.ark_00e04c680bd5.mac=00:E0:4C:68:0B:D5")
        self.sb.uci_set("dhcp.ark_00e04c680bd5.tag=ark_v6only")
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")

        ip6_mock = os.path.join(self.sb.temp_dir, "tmp", "ark_mock_ip6neigh.txt")
        with open(ip6_mock, "w", encoding="utf-8") as f:
            f.write(
                "fe80::c48:fb3f:c858:8a2d lladdr 00:e0:4c:68:0b:d5 STALE\n"
                "2804:c88:cafe:df14:7163:fb7e:f9ad:8b3 lladdr 00:e0:4c:68:0b:d5 REACHABLE\n"
                "2804:c88:cafe:895f::99 lladdr aa:bb:cc:dd:ee:99 FAILED\n"
            )

        res = self.sb.run_control("device-stations")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        wired_by_mac = {w["mac"]: w for w in data["wired"]}
        self.assertIn("00:E0:4C:68:0B:D5", wired_by_mac)
        self.assertEqual(wired_by_mac["00:E0:4C:68:0B:D5"]["ip"], "2804:c88:cafe:df14:7163:fb7e:f9ad:8b3")
        self.assertEqual(wired_by_mac["00:E0:4C:68:0B:D5"]["name"], "iPadCristianArk-lan")
        self.assertNotIn("AA:BB:CC:DD:EE:99", wired_by_mac, "FAILED neighbors must never appear as online")

        # Reconciliacao automatica do drift dhcp.ark_v6only -> equipe_devices no Ark Doctor --fix
        doc_res = self.sb.run_control("ark-doctor", "--fix")
        self.assertEqual(doc_res.returncode, 0, doc_res.stderr)
        self.assertEqual(self.sb.uci_get("equipe_devices.device_00E04C680BD5.ip_protocol"), "ipv6_only")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_00E04C680BD5.name"), "iPadCristianArk-lan")

if __name__ == "__main__":
    unittest.main()
