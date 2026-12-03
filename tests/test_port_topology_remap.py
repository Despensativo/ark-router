#!/usr/bin/env python3
"""
ARK Router Automated Test Suite - Universal Port Topology, Speed Telemetry & Atomic WAN1 Remapping
Validates DSA (dedicated WAN / all-switch), Multi-NIC (10G/2.5G/1G), swconfig, 802.1Q exclusion,
deterministic port ordering, WAN1<->LAN atomic swap, All-LAN mode, anti-lockout guards and HUB/AP preservation.
"""
import json
import os
import shutil
import unittest
from test_harness import RouterSandbox


def _reset_sys_net(sb, devs):
    for name in list(os.listdir(sb.sys_net)):
        p = os.path.join(sb.sys_net, name)
        if os.path.isdir(p) or os.path.islink(p):
            shutil.rmtree(p, ignore_errors=True)
    for dev, info in devs.items():
        dpath = os.path.join(sb.sys_net, dev)
        os.makedirs(dpath, exist_ok=True)
        with open(os.path.join(dpath, "mtu"), "w") as f:
            f.write(f"{info.get('mtu', 1500)}\n")
        with open(os.path.join(dpath, "carrier"), "w") as f:
            f.write(f"{info.get('carrier', 0)}\n")
        with open(os.path.join(dpath, "speed"), "w") as f:
            f.write(f"{info.get('speed', '')}\n")
        with open(os.path.join(dpath, "duplex"), "w") as f:
            f.write(f"{info.get('duplex', 'unknown')}\n")
        if info.get("supported_modes"):
            with open(os.path.join(dpath, "supported_modes"), "w") as f:
                f.write(info["supported_modes"].strip() + "\n")
        if info.get("dsa"):
            os.makedirs(os.path.join(dpath, "dsa"), exist_ok=True)
        for low in info.get("lower", []):
            low_dir = os.path.join(dpath, f"lower_{low}")
            os.makedirs(low_dir, exist_ok=True)


def _write_board_json(sb, data):
    etc_dir = os.path.join(sb.temp_dir, "etc")
    os.makedirs(etc_dir, exist_ok=True)
    with open(os.path.join(etc_dir, "board.json"), "w") as f:
        json.dump(data, f, indent=2)


def _invalidate_hw_cache(sb):
    for f in ("ark-hw-cache.json", "ark-hw-cache.ts", "ark-features.cache"):
        p = os.path.join(sb.temp_dir, "tmp", f)
        if os.path.exists(p):
            os.remove(p)


class TestPortTopologyAndRemap(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_dsa_dedicated_excludes_conduit_and_vlan(self):
        """DSA WAN dedicada: exclui conduit CPU eth0 (lower_eth0) e eth1.10; preserva eth1 2.5G e lan1..4"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "2500baseT/Full"},
            "eth1": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "1000baseT/Full 2500baseT/Full"},
            "eth1.10": {"carrier": 1, "speed": 2500, "duplex": "full"},
            "lan1": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"], "supported_modes": "1000baseT/Full"},
            "lan2": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"], "supported_modes": "1000baseT/Full"},
            "lan3": {"carrier": 0, "speed": -1, "duplex": "unknown", "dsa": True, "lower": ["eth0"], "supported_modes": "1000baseT/Full"},
            "lan4": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"], "supported_modes": "1000baseT/Full"},
            "br-lan": {"carrier": 1, "speed": 1000},
            "pppoe-wan": {"carrier": 1, "speed": ""},
        })
        _write_board_json(self.sb, {
            "network": {
                "lan": {"ports": ["lan1", "lan2", "lan3", "lan4"]},
                "wan": {"device": "eth1"},
            }
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'
\tlist ports 'lan3'

config device 'wan_vlan_10'
\toption type '8021q'
\toption ifname 'eth1'
\toption vid '10'
\toption name 'eth1.10'

config interface 'wan'
\toption device 'eth1.10'
\toption ark_phys_port 'eth1'
\toption ark_vlan '10'
\toption proto 'pppoe'
\toption metric '10'

config interface 'wan2'
\toption device 'lan4'
\toption proto 'dhcp'
\toption metric '20'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        _invalidate_hw_cache(self.sb)
        res = self.sb.run_control("system-hardware-info")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        ports = data["ports"]
        topo = data["port_topology"]

        self.assertNotIn("eth0", ports, "Conduto DSA eth0 nao deve aparecer como porta externa!")
        self.assertNotIn("eth1.10", ports, "Subinterface VLAN 802.1Q nao deve aparecer como porta fisica!")
        self.assertEqual(topo["arch"], "dsa")
        self.assertEqual(topo["native_wan_dev"], "eth1")
        self.assertEqual(topo["active_wan1_dev"], "eth1")
        self.assertFalse(topo["wan1_disabled"])
        self.assertEqual(ports["eth1"]["max_speed"], "2.5G")
        self.assertEqual(ports["eth1"]["current_role"], "wan1")
        self.assertEqual(ports["lan4"]["current_role"], "wan2")
        self.assertEqual(ports["lan3"]["speed_mbps"], 0, "speed=-1 desconectado deve ser sanitizado para 0!")
        self.assertEqual(ports["lan3"]["speed"], "")
        self.assertEqual(topo["ordered_ports"][:2], ["eth1", "lan4"])

    def test_02_dsa_all_switch_and_multinic_speed_accuracy_and_ordering(self):
        """Multi-NIC 10G/2.5G/1G: 10G nao pode cair em 2.5G, degraded=True quando ativo < max, ordenacao natural lan2 < lan10"""
        # Part A: DSA all-switch (wan named literally 'wan')
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500, "supported_modes": "2500baseT/Full"},
            "wan": {"carrier": 1, "speed": 2500, "duplex": "full", "dsa": True, "lower": ["eth0"], "supported_modes": "2500baseT/Full"},
            "lan1": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan10": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {
                "lan": {"ports": ["lan1", "lan2", "lan10"]},
                "wan": {"device": "wan"},
            }
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'
\tlist ports 'lan10'

config interface 'wan'
\toption device 'wan'
\toption proto 'dhcp'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        _invalidate_hw_cache(self.sb)
        res = self.sb.run_control("system-hardware-info")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["port_topology"]["native_wan_dev"], "wan")
        self.assertEqual(data["port_topology"]["ordered_ports"], ["wan", "lan1", "lan2", "lan10"])

        # Part B: Multi-NIC x86/ARM with 10G degraded at 2500 Mbps + 2.5G + 1G (65535 down)
        _reset_sys_net(self.sb, {
            "enp1s0": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "1000baseT/Full 2500baseT/Full 10000baseT/Full"},
            "enp2s0": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "1000baseT/Full 2500baseT/Full"},
            "enp3s0": {"carrier": 0, "speed": 65535, "duplex": "unknown", "supported_modes": "1000baseT/Full"},
        })
        _write_board_json(self.sb, {
            "network": {
                "lan": {"ports": ["enp2s0", "enp3s0"]},
                "wan": {"device": "enp1s0"},
            }
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'enp2s0'
\tlist ports 'enp3s0'

config interface 'wan'
\toption device 'enp1s0'
\toption proto 'dhcp'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        _invalidate_hw_cache(self.sb)
        res2 = self.sb.run_control("system-hardware-info")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        data2 = json.loads(res2.stdout)
        p2 = data2["ports"]
        self.assertEqual(data2["port_topology"]["arch"], "multinic")
        self.assertEqual(p2["enp1s0"]["max_speed"], "10G")
        self.assertEqual(p2["enp1s0"]["max_speed_mbps"], 10000)
        self.assertEqual(p2["enp1s0"]["speed_mbps"], 2500)
        self.assertTrue(p2["enp1s0"]["link_degraded"], "10G rodando em 2.5G deve marcar link_degraded=True!")
        self.assertEqual(p2["enp2s0"]["max_speed"], "2.5G")
        self.assertFalse(p2["enp2s0"]["link_degraded"])
        self.assertEqual(p2["enp3s0"]["speed_mbps"], 0, "65535 desconectado deve ser sanitizado para 0!")

    def test_03_atomic_wan1_swap_dsa_preserves_pppoe_vlan_mac_wan6_sqm_and_restores(self):
        """Swap atomico WAN1 (eth1 2.5G) <-> LAN2 (1G) com PPPoE, VLAN 100, MAC, ONU IP, wan6 e SQM + restauracao"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "eth1": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "2500baseT/Full"},
            "lan1": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan3": {"carrier": 0, "speed": 0, "duplex": "unknown", "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {"lan": {"ports": ["lan1", "lan2", "lan3"]}, "wan": {"device": "eth1"}}
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'
\tlist ports 'lan3'

config interface 'wan'
\toption device 'eth1'
\toption proto 'pppoe'
\toption username 'fibra@isp'
\toption password 'segredo'
\toption metric '10'

config interface 'wan6'
\toption device 'eth1'
\toption proto 'dhcpv6'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        # Seed stale hw cache to verify invalidation
        cache_json = os.path.join(self.sb.temp_dir, "tmp", "ark-hw-cache.json")
        with open(cache_json, "w") as f:
            f.write('{"stale":true}')

        res = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=lan2", "proto=pppoe",
            "username=fibra@isp", "password=segredo", "vlan=100", "metric=10",
            "macaddr=AA:BB:CC:DD:EE:11", "modem_ip=192.168.18.1"
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertFalse(os.path.exists(cache_json), "ark-hw-cache deve ser invalidado apos remapeamento!")

        self.assertEqual(self.sb.uci_get("network.wan.device"), "lan2.100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "lan2")
        self.assertEqual(self.sb.uci_get("network.wan.username"), "fibra@isp")
        self.assertEqual(self.sb.uci_get("network.wan.macaddr"), "AA:BB:CC:DD:EE:11")
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "lan2.100")
        self.assertEqual(self.sb.uci_get("network.ark_ports.saved_native_wan_dev"), "eth1")
        self.assertEqual(self.sb.uci_get("network.ark_ports.wan1_remapped"), "1")
        self.assertEqual(self.sb.uci_get("sqm.wan1.interface"), "pppoe-wan")

        br_ports = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("eth1", br_ports, "Antiga WAN 2.5G eth1 deve entrar na br-lan!")
        self.assertNotIn("lan2", br_ports, "Nova WAN lan2 deve sair da br-lan!")

        # Check hardware-info sees swap accurately
        hw_res = self.sb.run_control("system-hardware-info")
        self.assertEqual(hw_res.returncode, 0, hw_res.stderr)
        hw = json.loads(hw_res.stdout)
        self.assertEqual(hw["port_topology"]["native_wan_dev"], "eth1")
        self.assertEqual(hw["port_topology"]["active_wan1_dev"], "lan2")
        self.assertEqual(hw["ports"]["eth1"]["current_role"], "lan")
        self.assertTrue(hw["ports"]["eth1"]["remapped"])
        self.assertEqual(hw["ports"]["lan2"]["current_role"], "wan1")
        self.assertTrue(hw["ports"]["lan2"]["remapped"])

        # Restore back to eth1 preserving PPPoE & clearing VLAN when omitted vs restoring
        res2 = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=pppoe",
            "username=fibra@isp", "password=segredo", "vlan=", "metric=10"
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "eth1")
        self.assertEqual(self.sb.uci_get("network.ark_ports.wan1_remapped"), "0")
        br_ports_restored = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertNotIn("eth1", br_ports_restored)
        self.assertIn("lan2", br_ports_restored)

    def test_04_dsa_all_switch_wan_literally_named_wan_can_enter_br_lan(self):
        """DSA all-switch (porta fisica chamada literalmente 'wan'): swap para lan2 move 'wan' para br-lan"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "wan": {"carrier": 1, "speed": 2500, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan1": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {"lan": {"ports": ["lan1", "lan2"]}, "wan": {"device": "wan"}}
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'

config interface 'wan'
\toption device 'wan'
\toption proto 'dhcp'
\toption metric '10'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        res = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=lan2", "proto=dhcp", "metric=10")
        self.assertEqual(res.returncode, 0, res.stderr)
        br_ports = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("wan", br_ports, "Em DSA all-switch, porta fisica 'wan' deve entrar em br-lan!")
        self.assertNotIn("lan2", br_ports)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "lan2")
        self.assertEqual(self.sb.uci_get("network.ark_ports.saved_native_wan_dev"), "wan")

        # Swap back to 'wan' removes 'wan' from br-lan
        res2 = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=wan", "proto=dhcp", "metric=10")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        br_ports2 = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertNotIn("wan", br_ports2)
        self.assertIn("lan2", br_ports2)

    def test_05_swconfig_swap_port5_to_port2_and_back(self):
        """Legacy swconfig: trocar porta WAN nativa (5) para LAN2 (2) atualiza switch_vlan 1 e 2 e topology"""
        sw_bin = os.path.join(self.sb.bin_dir, "swconfig")
        with open(sw_bin, "w") as f:
            f.write("""#!/bin/sh
if [ "$1" = "dev" ] && [ "$2" = "switch0" ] && [ "$3" = "show" ]; then
    echo "Global attributes: enable_vlan=1"
    exit 0
fi
if [ "$3" = "port" ] && [ "$6" = "link" ]; then
    echo "port:$4 link:up speed:1000baseT full-duplex"
    exit 0
fi
exit 0
""")
        os.chmod(sw_bin, 0o755)
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 1000},
            "eth0.1": {"carrier": 1, "speed": 1000},
            "eth0.2": {"carrier": 1, "speed": 1000},
        })
        _write_board_json(self.sb, {
            "switch": {
                "switch0": {
                    "enable_vlan": True,
                    "ports": [
                        {"num": 0, "role": "cpu"},
                        {"num": 1, "role": "lan"},
                        {"num": 2, "role": "lan"},
                        {"num": 3, "role": "lan"},
                        {"num": 4, "role": "lan"},
                        {"num": 5, "role": "wan"},
                    ],
                    "roles": [
                        {"role": "lan", "ports": "1 2 3 4 0t"},
                        {"role": "wan", "ports": "5 0t"},
                    ],
                }
            }
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config switch
\toption name 'switch0'
\toption reset '1'
\toption enable_vlan '1'

config switch_vlan
\toption device 'switch0'
\toption vlan '1'
\toption ports '1 2 3 4 0t'

config switch_vlan
\toption device 'switch0'
\toption vlan '2'
\toption ports '5 0t'

config interface 'wan'
\toption ifname 'eth0.2'
\toption proto 'dhcp'
\toption metric '10'

config interface 'lan'
\toption ifname 'eth0.1'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        res = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=lan2", "proto=dhcp", "metric=10")
        self.assertEqual(res.returncode, 0, res.stderr)
        v1_ports = (self.sb.uci_get("network.@switch_vlan[0].ports") or "").split()
        v2_ports = (self.sb.uci_get("network.@switch_vlan[1].ports") or "").split()
        self.assertIn("5", v1_ports, "Porta 5 WAN fisica deve entrar na VLAN 1 (LAN)!")
        self.assertNotIn("2", v1_ports, "Porta 2 (LAN2) deve sair da VLAN 1!")
        self.assertEqual(v2_ports, ["2", "0t"], "VLAN 2 (WAN) deve ficar exclusiva na porta 2!")
        self.assertEqual(self.sb.uci_get("network.ark_ports.wan1_remapped"), "1")

        _invalidate_hw_cache(self.sb)
        hw_res = self.sb.run_control("system-hardware-info")
        self.assertEqual(hw_res.returncode, 0, hw_res.stderr)
        hw = json.loads(hw_res.stdout)
        self.assertEqual(hw["port_topology"]["arch"], "swconfig")
        self.assertEqual(hw["port_topology"]["active_wan1_dev"], "lan2")
        self.assertEqual(hw["ports"]["lan2"]["current_role"], "wan1")
        self.assertEqual(hw["ports"]["wan"]["current_role"], "lan")

    def test_06_all_lan_mode_without_autowan_and_reenable(self):
        """Modo all_lan sem Auto-WAN coloca todas as portas na LAN, preserva PPPoE e reativa em lan3"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "eth1": {"carrier": 1, "speed": 2500, "duplex": "full"},
            "lan1": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
            "lan3": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {"lan": {"ports": ["lan1", "lan2", "lan3"]}, "wan": {"device": "eth1"}}
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'
\tlist ports 'lan3'

config interface 'wan'
\toption device 'eth1'
\toption proto 'pppoe'
\toption username 'cliente@provedor'
\toption password 'senha_top'
\toption metric '10'

config interface 'wan6'
\toption device '@wan'
\toption proto 'dhcpv6'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        # Auto-WAN is NOT enabled; must succeed anyway
        res = self.sb.run_control("wan-save", "iface=wan", "mode=all_lan")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("network.ark_ports.wan1_disabled"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "0")
        self.assertEqual(self.sb.uci_get("network.wan.username"), "cliente@provedor", "Credenciais devem ser preservadas!")
        br_ports = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("eth1", br_ports)

        _invalidate_hw_cache(self.sb)
        hw = json.loads(self.sb.run_control("system-hardware-info").stdout)
        self.assertTrue(hw["port_topology"]["wan1_disabled"])
        self.assertEqual(hw["ports"]["eth1"]["current_role"], "lan")

        # Re-enable WAN1 on lan3
        res2 = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=lan3", "proto=pppoe",
            "username=cliente@provedor", "password=senha_top", "metric=10"
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertIsNone(self.sb.uci_get("network.ark_ports.wan1_disabled"))
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.device"), "lan3")
        br_ports2 = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("eth1", br_ports2)
        self.assertNotIn("lan3", br_ports2)

    def test_07_anti_lockout_conduit_and_wan_conflict_guards(self):
        """Rejeita selecionar conduto DSA eth0, porta ocupada por WAN2 e deixar 0 LANs sem Wi-Fi"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "eth1": {"carrier": 1, "speed": 2500},
            "lan1": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
            "lan4": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {"lan": {"ports": ["lan1", "lan4"]}, "wan": {"device": "eth1"}}
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'

config interface 'wan'
\toption device 'eth1'
\toption proto 'dhcp'
\toption metric '10'

config interface 'wan2'
\toption device 'lan4'
\toption proto 'dhcp'
\toption metric '20'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        with open(os.path.join(self.sb.etc_config, "wireless"), "w") as f:
            f.write("""
config wifi-iface 'default_radio0'
\toption disabled '1'
""")
        # 1. Conduit eth0 rejected
        r_conduit = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth0", "proto=dhcp", "metric=10")
        self.assertNotEqual(r_conduit.returncode, 0, "Deve rejeitar conduto CPU eth0!")

        # 2. Port used by wan2 rejected for wan1
        r_conflict = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=lan4", "proto=dhcp", "metric=10")
        self.assertNotEqual(r_conflict.returncode, 0, "Deve rejeitar porta ja ocupada pela wan2!")

        # 3. Anti-lockout when all_lan -> re-enable on ONLY remaining LAN port while wifi is disabled (no old_phys returning!)
        self.sb.run_control("wan-save", "iface=wan", "mode=all_lan")
        # Remove eth1 from br-lan manually so lan1 is the sole remaining LAN port and wan1 was disabled
        self.sb.run_sh("uci -q del_list network.br_lan.ports=eth1 && uci commit network")
        r_lockout = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=lan1", "proto=dhcp", "metric=10")
        self.assertNotEqual(r_lockout.returncode, 0, "Anti-lockout deve impedir ficar com 0 portas LAN e Wi-Fi desligado!")

    def test_08_hub_mode_roundtrip_preserves_remapped_wan1_port(self):
        """Ciclo Router -> Modo HUB -> Router preserva a WAN1 remapeada em lan2"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "eth1": {"carrier": 1, "speed": 2500},
            "lan1": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {"lan": {"ports": ["lan1", "lan2"]}, "wan": {"device": "eth1"}}
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'

config interface 'wan'
\toption device 'eth1'
\toption proto 'dhcp'
\toption metric '10'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        # Remap WAN1 -> lan2
        res = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=lan2", "proto=dhcp", "metric=10")
        self.assertEqual(res.returncode, 0, res.stderr)

        # Switch to HUB mode: both lan2 and eth1 must be in br-lan
        r_hub = self.sb.run_control("system-network-mode-set", "hub", "192.168.73.2", "192.168.73.1")
        self.assertEqual(r_hub.returncode, 0, r_hub.stderr)
        br_hub = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("lan2", br_hub)
        self.assertIn("eth1", br_hub)

        # Switch back to Router mode: lan2 stays WAN1, eth1 stays in LAN!
        r_rtr = self.sb.run_control("system-network-mode-set", "router")
        self.assertEqual(r_rtr.returncode, 0, r_rtr.stderr)
        br_rtr = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertNotIn("lan2", br_rtr, "Apos voltar do HUB, lan2 remapeada deve sair da br-lan!")
        self.assertIn("eth1", br_rtr, "Apos voltar do HUB, eth1 deve continuar em br-lan!")

    def test_09_intranet_no_sqm_orphan_and_wan_discovery_after_swap(self):
        """Apos swap WAN1->lan2 e all_lan: SQM migra para lan2, hw-tune remove eth1 de WAN e lan2/eth1 mantem helper de purga"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "eth1": {"carrier": 1, "speed": 2500, "duplex": "full"},
            "lan1": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {"lan": {"ports": ["lan1", "lan2"]}, "wan": {"device": "eth1"}}
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'

config interface 'wan'
\toption device 'eth1'
\toption proto 'dhcp'
\toption metric '10'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")
        with open(os.path.join(self.sb.etc_config, "sqm"), "w") as f:
            f.write("""
config queue 'wan1'
\toption enabled '1'
\toption interface 'eth1'
\toption download '500000'
\toption upload '250000'
\toption qdisc 'cake'
\toption script 'piece_of_cake.qos'
""")
        # 1. Swap WAN1 -> lan2: SQM must move to lan2, hw-tune WAN list must list lan2 (NOT eth1!)
        r_swap = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=lan2", "proto=dhcp", "metric=10")
        self.assertEqual(r_swap.returncode, 0, r_swap.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.interface"), "lan2")
        r_hw = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh" && ark_hw_list_wan_phys_devs')
        self.assertEqual(r_hw.returncode, 0, r_hw.stderr)
        wlist = r_hw.stdout.strip().split()
        self.assertIn("lan2", wlist)
        self.assertNotIn("eth1", wlist, "eth1 em LAN nao pode ser listada como WAN no hw-tune!")

        # 2. Verify ark_sqm_purge_dev_runtime is loaded and callable cleanly
        r_purge = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh" && command -v ark_sqm_purge_dev_runtime')
        self.assertEqual(r_purge.returncode, 0, "ark_sqm_purge_dev_runtime deve existir em sqm.sh")

        # 3. Switch to all_lan: hw-tune WAN list must exclude disabled wan1 ('lan2') AND save/pause sqm.wan1
        r_all = self.sb.run_control("wan-save", "iface=wan", "mode=all_lan")
        self.assertEqual(r_all.returncode, 0, r_all.stderr)
        self.assertEqual(self.sb.uci_get("network.ark_ports.saved_wan1_sqm_enabled"), "1")
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "0", "all_lan deve pausar SQM da WAN1 para evitar cake orfao em LAN!")
        r_hw2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh" && ark_hw_list_wan_phys_devs')
        self.assertEqual(r_hw2.returncode, 0, r_hw2.stderr)
        self.assertEqual(r_hw2.stdout.strip().split(), [], "Em all_lan, nenhuma porta WAN1 deve aparecer como ativa no hw-tune!")

        # 4. Re-enable WAN1 on eth1: sqm.wan1.enabled='1' and interface='eth1' are restored cleanly
        r_reen = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10")
        self.assertEqual(r_reen.returncode, 0, r_reen.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "1")
        self.assertEqual(self.sb.uci_get("sqm.wan1.interface"), "eth1")

    def test_10_linux66_bridge_lower_eth0_does_not_hide_lan_eth0(self):
        """Kernel 6.6+: br-lan/lower_eth0 e phys_switch_id vazio nao podem esconder porta fisica eth0 nem marca-la como dsa"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 1000, "duplex": "full"},
            "eth1": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "2500baseT/Full"},
            "br-lan": {"carrier": 1, "speed": 1000, "lower": ["eth0"]},
        })
        # Simulate Linux 6.6 unreadable/empty phys_switch_id file on virtio/PCIe NICs
        for d in ("eth0", "eth1"):
            with open(os.path.join(self.sb.sys_net, d, "phys_switch_id"), "w") as f:
                f.write("")
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'eth0'

config interface 'wan'
\toption device 'eth1'
\toption proto 'dhcp'
\toption metric '10'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.1.1'
""")
        _invalidate_hw_cache(self.sb)
        res = self.sb.run_control("system-hardware-info")
        self.assertEqual(res.returncode, 0, res.stderr)
        hw = json.loads(res.stdout)
        self.assertIn("eth0", hw["ports"], "eth0 escrava de br-lan nao pode ser confundida com conduto CPU DSA!")
        self.assertNotEqual(hw["ports"]["eth1"]["bus"], "dsa", "virtio/PCIe com phys_switch_id vazio nao pode ser classificada como dsa!")

    def test_11_swap_wan1_with_vlan100_and_cloned_mac_preserves_and_cleans_up(self):
        """W6x real case: eth1.100 PPPoE + MAC clonado + wan_modem -> lan2.100 (inclusive sem vlan= explicito) -> limpa VLAN sem voltar para eth1 -> all_lan -> eth1"""
        _reset_sys_net(self.sb, {
            "eth0": {"carrier": 1, "speed": 2500},
            "eth1": {"carrier": 1, "speed": 2500, "duplex": "full", "supported_modes": "2500baseT/Full"},
            "eth1.100": {"carrier": 1, "speed": 2500, "lower": ["eth1"]},
            "lan1": {"carrier": 0, "speed": -1, "dsa": True, "lower": ["eth0"]},
            "lan2": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
            "lan3": {"carrier": 1, "speed": 1000, "duplex": "full", "dsa": True, "lower": ["eth0"]},
        })
        _write_board_json(self.sb, {
            "network": {
                "lan": {"ports": ["lan1", "lan2", "lan3"], "macaddr": "70:5a:6f:50:61:75"},
                "wan": {"device": "eth1", "macaddr": "70:5a:6f:50:61:74"},
            }
        })
        with open(os.path.join(self.sb.etc_config, "network"), "w") as f:
            f.write("""
config device 'br_lan'
\toption name 'br-lan'
\toption type 'bridge'
\tlist ports 'lan1'
\tlist ports 'lan2'
\tlist ports 'lan3'

config device 'dev_eth1'
\toption name 'eth1'
\toption macaddr 'E4:C0:E2:DF:62:D5'

config device 'dev_eth1_100'
\toption type '8021q'
\toption ifname 'eth1'
\toption vid '100'
\toption name 'eth1.100'
\toption ark_managed '1'
\toption ark_owner 'wan'
\toption macaddr 'E4:C0:E2:DF:62:D5'

config interface 'wan'
\toption device 'eth1.100'
\toption ifname 'eth1.100'
\toption ark_phys_port 'eth1'
\toption saved_vlan_base_dev 'eth1'
\toption ark_vlan '100'
\toption ark_vlan_device 'eth1.100'
\toption ark_vlan_created '1'
\toption proto 'pppoe'
\toption username 'fibra@isp'
\toption password 'segredo'
\toption macaddr 'E4:C0:E2:DF:62:D5'
\toption modem_ip '192.168.1.1'
\toption metric '10'

config interface 'wan_modem'
\toption proto 'static'
\toption device 'eth1.100'
\toption ifname 'eth1.100'
\toption ipaddr '192.168.1.254'
\toption netmask '255.255.255.0'

config interface 'lan'
\toption device 'br-lan'
\toption proto 'static'
\toption ipaddr '192.168.73.1'
""")

        def _mac_for_device(dev_name):
            out = self.sb.run_sh(
                f"for s in $(uci -q show network | grep '=device$' | cut -d. -f2 | cut -d= -f1); do "
                f"[ \"$(uci -q get network.$s.name)\" = '{dev_name}' ] && uci -q get network.$s.macaddr; done"
            )
            return [ln.strip() for ln in out.stdout.splitlines() if ln.strip()]

        def _has_8021q(dev_name):
            out = self.sb.run_sh(
                f"for s in $(uci -q show network | grep '=device$' | cut -d. -f2 | cut -d= -f1); do "
                f"[ \"$(uci -q get network.$s.type)\" = '8021q' ] && [ \"$(uci -q get network.$s.name)\" = '{dev_name}' ] && echo $s; done"
            )
            return [ln.strip() for ln in out.stdout.splitlines() if ln.strip()]

        # 1. Swap eth1 -> lan2 WITHOUT passing vlan= explicitly: must preserve VLAN 100 on lan2.100, move wan_modem & cloned MAC, clean eth1 & eth1.100
        r1 = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=lan2", "proto=pppoe",
            "username=fibra@isp", "password=segredo", "macaddr=E4:C0:E2:DF:62:D5",
            "modem_ip=192.168.1.1", "metric=10"
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "lan2.100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "lan2")
        self.assertEqual(self.sb.uci_get("network.wan.saved_vlan_base_dev"), "lan2")
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan"), "100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan_device"), "lan2.100")
        self.assertEqual(self.sb.uci_get("network.wan_modem.device"), "lan2.100")
        self.assertEqual(_has_8021q("eth1.100"), [], "Antiga eth1.100 gerenciada deve ser removida no swap!")
        self.assertEqual(len(_has_8021q("lan2.100")), 1, "Nova lan2.100 deve existir!")
        self.assertEqual(_mac_for_device("eth1"), [], "eth1 que voltou para LAN nao pode manter MAC clonado da WAN!")
        self.assertEqual(_mac_for_device("lan2"), ["E4:C0:E2:DF:62:D5"], "lan2 fisica deve receber MAC clonado junto com lan2.100!")
        self.assertEqual(_mac_for_device("lan2.100"), ["E4:C0:E2:DF:62:D5"])

        # 2. Clear VLAN while still passing device=lan2.100: must stay on lan2 (NOT revert to stale eth1!)
        r2 = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=lan2.100", "proto=pppoe",
            "username=fibra@isp", "password=segredo", "vlan=", "macaddr=E4:C0:E2:DF:62:D5", "metric=10"
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "lan2")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "lan2")
        self.assertEqual(_has_8021q("lan2.100"), [])

        # 3. Switch to all_lan: cloned MAC on lan2 is cleared and wan1_disabled=1 is active
        r3 = self.sb.run_control("wan-save", "iface=wan", "mode=all_lan")
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertEqual(self.sb.uci_get("network.ark_ports.wan1_disabled"), "1")
        self.assertEqual(_mac_for_device("lan2"), [], "Em all_lan, MAC clonado da porta devolvida para LAN deve ser limpo!")
        r_active = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh" && get_active_online_wan_dev')
        self.assertEqual(r_active.returncode, 0)
        self.assertEqual(r_active.stdout.strip(), "", "Em all_lan sem outra WAN, get_active_online_wan_dev deve retornar vazio!")

        # 4. Re-enable WAN1 on eth1 with VLAN 100
        r4 = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=pppoe",
            "username=fibra@isp", "password=segredo", "vlan=100", "macaddr=E4:C0:E2:DF:62:D5", "metric=10"
        )
        self.assertEqual(r4.returncode, 0, r4.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1.100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "eth1")
        self.assertEqual(self.sb.uci_get("network.ark_ports.wan1_remapped"), "0")



if __name__ == "__main__":
    unittest.main(verbosity=2)
