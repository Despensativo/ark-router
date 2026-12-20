#!/usr/bin/env python3
"""
Comprehensive anti-bootloop regression suite for Qualcomm QSDK / Acer Predator Connect T7
(IPQ5332 + QCN9224, QSDK SPF-12.2 / OpenWrt 19.07 / Linux 5.4.213) plus non-T7 parity
checks (MediaTek Filogic, D-Link DGL-5500 swconfig, mac80211 Wi-Fi 7 MLO, x86).
"""
import json
import os
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

from test_harness import RouterSandbox
from test_installer_ipk_qsdk import build_test_ipk

REPO = Path(__file__).resolve().parents[1]
INSTALL_SH = REPO / "scripts" / "install.sh"


class TestQsdkT7BootloopGuards(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def _spy(self, name, body):
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        p.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
        p.chmod(0o755)
        return p

    def _enable_t7_qsdk_env(self, uptime_sec="40.0", with_fw3=True):
        if with_fw3:
            for p in (self.sb.fw4_wrapper, self.sb.nft_wrapper):
                if os.path.exists(p):
                    os.remove(p)
            for tool in ("fw3", "iptables", "ip6tables"):
                self._spy(tool, "exit 0")

        (self.root / "sys" / "module" / "qca_nss_ecm").mkdir(parents=True, exist_ok=True)
        (self.root / "sys" / "module" / "qca_nss_ppe").mkdir(parents=True, exist_ok=True)
        (self.root / "sys" / "kernel" / "debug" / "ecm").mkdir(parents=True, exist_ok=True)
        sysinfo = self.root / "tmp" / "sysinfo"
        sysinfo.mkdir(parents=True, exist_ok=True)
        (sysinfo / "model").write_text("Acer Predator Connect T7\n", encoding="utf-8")
        (sysinfo / "board_name").write_text("acer,predator-connect-t7-ipq5332\n", encoding="utf-8")
        (self.root / "etc" / "version").write_text("T7_1.0.1.5\n", encoding="utf-8")

        proc_dir = self.root / "proc"
        proc_dir.mkdir(parents=True, exist_ok=True)
        (proc_dir / "uptime").write_text(f"{uptime_sec} {uptime_sec}\n", encoding="utf-8")

        wireless_cfg = self.root / "etc" / "config" / "wireless"
        wireless_cfg.write_text(
            "config wifi-globals 'globals'\n"
            "\toption packet_steering '1'\n\n"
            "config wifi-device 'wifi0'\n"
            "\toption type 'qcawificfg80211'\n"
            "\toption band '2g'\n"
            "\toption channel '6'\n"
            "\toption htmode 'HT40'\n"
            "\toption country 'US'\n"
            "\toption disabled '0'\n\n"
            "config wifi-iface 'wifinet0'\n"
            "\toption device 'wifi0'\n"
            "\toption mode 'ap'\n"
            "\toption network 'lan'\n"
            "\toption ssid 'Predator_2G'\n"
            "\toption encryption 'psk2+aes'\n"
            "\toption key 'oldpass123'\n"
            "\toption wnm_sleep_mode '1'\n"
            "\toption disabled '0'\n\n"
            "config wifi-device 'wifi1'\n"
            "\toption type 'qcawificfg80211'\n"
            "\toption band '5g'\n"
            "\toption channel 'auto'\n"
            "\toption htmode 'HT160'\n"
            "\toption country 'US'\n"
            "\toption disabled '0'\n\n"
            "config wifi-iface 'wifinet1'\n"
            "\toption device 'wifi1'\n"
            "\toption mode 'ap'\n"
            "\toption network 'lan'\n"
            "\toption ssid 'Predator_5G'\n"
            "\toption encryption 'psk2+aes'\n"
            "\toption key 'oldpass123'\n"
            "\toption disabled '0'\n\n"
            "config wifi-device 'wifi2'\n"
            "\toption type 'qcawificfg80211'\n"
            "\toption band '6g'\n"
            "\toption channel '37'\n"
            "\toption htmode 'HT320'\n"
            "\toption country 'US'\n"
            "\toption disabled '0'\n\n"
            "config wifi-iface 'wifinet2'\n"
            "\toption device 'wifi2'\n"
            "\toption mode 'ap'\n"
            "\toption network 'lan'\n"
            "\toption ssid 'Predator_6G'\n"
            "\toption encryption 'sae'\n"
            "\toption key 'oldpass123'\n"
            "\toption disabled '0'\n",
            encoding="utf-8",
        )

    def test_01_mlo_bridge_blocks_qca_mld_wifi0_and_zero_mac_but_allows_mac80211_mld0(self):
        script = REPO / "root" / "etc" / "hotplug.d" / "net" / "98-ark-mlo-bridge"
        ip_log = self.root / "tmp" / "ip.log"
        self._spy("ip", f'echo "$*" >> "{ip_log}"; exit 0')
        self._spy("brctl", f'echo "brctl $*" >> "{ip_log}"; exit 0')
        self._spy("logger", "exit 0")

        br = self.root / "sys" / "class" / "net" / "br-lan" / "brif"
        br.mkdir(parents=True, exist_ok=True)

        # Case A: Predator T7 internal dummy mld-wifi0 (MAC 00:00:00:00:00:00) MUST NOT be touched
        self._enable_t7_qsdk_env()
        mld_qca = self.root / "sys" / "class" / "net" / "mld-wifi0"
        mld_qca.mkdir(parents=True, exist_ok=True)
        (mld_qca / "address").write_text("00:00:00:00:00:00\n", encoding="utf-8")

        r_qca = self.sb.run_sh(f'ACTION=add INTERFACE=mld-wifi0 sh "{script}"')
        self.assertEqual(r_qca.returncode, 0, r_qca.stderr)
        self.assertFalse(ip_log.exists(), "98-ark-mlo-bridge must NEVER bring up or bridge mld-wifi0!")

        # Case B: Even mld0 on QCA must be ignored
        mld0 = self.root / "sys" / "class" / "net" / "mld0"
        mld0.mkdir(parents=True, exist_ok=True)
        (mld0 / "address").write_text("aa:bb:cc:dd:ee:01\n", encoding="utf-8")
        r_qca0 = self.sb.run_sh(f'ACTION=add INTERFACE=mld0 sh "{script}"')
        self.assertEqual(r_qca0.returncode, 0, r_qca0.stderr)
        self.assertFalse(ip_log.exists(), "98-ark-mlo-bridge must skip QCA qcawificfg80211 MLD devices!")

        # Case C: Non-QCA mac80211 with zero MAC MUST be ignored
        (self.root / "etc" / "config" / "wireless").write_text(
            "config wifi-device 'radio0'\n\toption type 'mac80211'\n", encoding="utf-8"
        )
        (mld0 / "address").write_text("00:00:00:00:00:00\n", encoding="utf-8")
        r_zero = self.sb.run_sh(f'ACTION=add INTERFACE=mld0 sh "{script}"')
        self.assertEqual(r_zero.returncode, 0, r_zero.stderr)
        self.assertFalse(ip_log.exists(), "98-ark-mlo-bridge must skip zero-MAC dummy MLD netdevs!")

        # Case D: Genuine OpenWrt 24/25 mac80211 mld0 with valid MAC MUST still be bridged
        (mld0 / "address").write_text("aa:bb:cc:dd:ee:01\n", encoding="utf-8")
        r_ok = self.sb.run_sh(f'ACTION=add INTERFACE=mld0 sh "{script}"')
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        log_txt = ip_log.read_text(encoding="utf-8")
        self.assertIn("link set dev mld0 up", log_txt)
        self.assertIn("link set dev mld0 master br-lan", log_txt)

    def test_02_rps_hotplug_and_hw_tune_protect_qcn9224_pcie_irq_iw_and_eth0_eee(self):
        self._enable_t7_qsdk_env()
        iw_log = self.root / "tmp" / "iw.log"
        eth_log = self.root / "tmp" / "ethtool.log"
        self._spy("iw", f'echo "$*" >> "{iw_log}"; exit 0')
        self._spy(
            "ethtool",
            f'echo "$*" >> "{eth_log}"\n'
            'if [ "$1" = "--show-eee" ]; then echo "EEE status: enabled"; fi\n'
            'exit 0',
        )

        # PCIe QCN9224 (vendor 0x17cb, class 0x028000) + ASPM policy + netdev power/control
        aspm_dir = self.root / "sys" / "module" / "pcie_aspm" / "parameters"
        aspm_dir.mkdir(parents=True, exist_ok=True)
        (aspm_dir / "policy").write_text("default\n", encoding="utf-8")

        pci_qcn = self.root / "sys" / "bus" / "pci" / "devices" / "0000:01:00.0"
        (pci_qcn / "power").mkdir(parents=True, exist_ok=True)
        (pci_qcn / "link").mkdir(parents=True, exist_ok=True)
        (pci_qcn / "vendor").write_text("0x17cb\n", encoding="utf-8")
        (pci_qcn / "class").write_text("0x028000\n", encoding="utf-8")
        (pci_qcn / "power" / "control").write_text("auto\n", encoding="utf-8")
        (pci_qcn / "link" / "l1_aspm").write_text("1\n", encoding="utf-8")

        for dev in ("eth0", "eth1", "ath0"):
            d = self.root / "sys" / "class" / "net" / dev / "device" / "power"
            d.mkdir(parents=True, exist_ok=True)
            (d / "control").write_text("auto\n", encoding="utf-8")

        # QSDK EDMA / QCA IRQs in /proc/interrupts + /proc/irq/*/smp_affinity
        (self.root / "proc" / "interrupts").write_text(
            "           CPU0 CPU1 CPU2 CPU3\n"
            " 41:         10   10   10   10   GIC edma_rxdesc_0\n"
            " 42:         10   10   10   10   GIC ath12k_qca\n",
            encoding="utf-8",
        )
        for irq in ("41", "42"):
            id_dir = self.root / "proc" / "irq" / irq
            id_dir.mkdir(parents=True, exist_ok=True)
            (id_dir / "smp_affinity").write_text("f\n", encoding="utf-8")

        # 1. Run 90-ark-rps-tune on ath0 and mld-wifi0
        hp90 = REPO / "root" / "etc" / "hotplug.d" / "net" / "90-ark-rps-tune"
        for iface in ("ath0", "mld-wifi0"):
            r = self.sb.run_sh(f'ACTION=add INTERFACE={iface} sh "{hp90}"')
            self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(iw_log.exists(), "90-ark-rps-tune must NOT invoke iw on QCA Wi-Fi!")
        self.assertEqual((self.root / "sys/class/net/ath0/device/power/control").read_text().strip(), "auto")

        # 2. Run ark_hw_disable_power_saving and ark_hw_tune_irq_affinity on T7
        r_hw = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/hw-tune.sh"\n'
            'ark_hw_disable_power_saving\n'
            'ark_hw_tune_irq_affinity 4\n'
        )
        self.assertEqual(r_hw.returncode, 0, r_hw.stderr)
        self.assertEqual((aspm_dir / "policy").read_text().strip(), "default")
        self.assertEqual((pci_qcn / "power" / "control").read_text().strip(), "auto")
        self.assertEqual((pci_qcn / "link" / "l1_aspm").read_text().strip(), "1")
        self.assertFalse(iw_log.exists(), "ark_hw_disable_power_saving must skip iw on QCA!")
        eth_calls = eth_log.read_text(encoding="utf-8") if eth_log.exists() else ""
        self.assertNotIn("eth0", eth_calls, "T7 DNR-08: must NEVER toggle EEE on eth0 2.5G WAN!")
        self.assertEqual((self.root / "proc/irq/41/smp_affinity").read_text().strip(), "f")
        self.assertEqual((self.root / "proc/irq/42/smp_affinity").read_text().strip(), "f")

        # 3. Verify 98-ark-hardware-tune iface hotplug ignores xlatd (464xlat) and ath0/wifi0/mld-wifi0
        hp98 = REPO / "root" / "etc" / "hotplug.d" / "iface" / "98-ark-hardware-tune"
        for ifc, dev in (("xlatd", "464-xlatd"), ("wan_6_4", "464-wan"), ("lan", "ath0"), ("lan", "mld-wifi0")):
            r_ig = self.sb.run_sh(f'ACTION=ifup INTERFACE={ifc} DEVICE={dev} sh "{hp98}"')
            self.assertEqual(r_ig.returncode, 0, r_ig.stderr)

    def test_03_qsdk_ecm_prevents_dual_offload_and_preserves_filogic_hw_offload(self):
        # Part A: Predator T7 (QSDK ECM + fw3) -> MUST keep flow_offloading=0 and flow_offloading_hw=0
        self._enable_t7_qsdk_env(with_fw3=True)
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")

        # Doctor --fix detects conflict and resets both to 0
        r_doc = self.sb.run_control("doctor-fix")
        self.assertEqual(r_doc.returncode, 0, r_doc.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # Running doctor-fix again keeps them 0 (never re-enables)
        r_doc2 = self.sb.run_control("doctor-fix")
        self.assertEqual(r_doc2.returncode, 0, r_doc2.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # wan-optimize-set flow_offload=1 respects QSDK ECM ownership
        r_net = self.sb.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
        self.assertEqual(r_net.returncode, 0, r_net.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # system-hardware-auto-tune respects QSDK ECM ownership
        r_auto = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(r_auto.returncode, 0, r_auto.stderr)
        auto_json = json.loads(r_auto.stdout)
        self.assertIn("ECM", auto_json.get("offload_reason", ""))
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # Part B: Non-QSDK MediaTek Filogic (fw4 + mtk_ppe) -> STILL enables flow_offloading_hw=1
        sb_mtk = RouterSandbox()
        try:
            mtk_root = Path(sb_mtk.temp_dir)
            (mtk_root / "sys" / "kernel" / "debug" / "mtk_ppe").mkdir(parents=True, exist_ok=True)
            sysinfo = mtk_root / "tmp" / "sysinfo"
            sysinfo.mkdir(parents=True, exist_ok=True)
            (sysinfo / "model").write_text("Cudy WR3000 (MT7981)\n", encoding="utf-8")
            sb_mtk.uci_set("sqm.wan1.enabled=0")
            sb_mtk.uci_set("sqm.wan2.enabled=0")
            sb_mtk.uci_set("mwan3.wan2.enabled=0")
            r_mtk = sb_mtk.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
            self.assertEqual(r_mtk.returncode, 0, r_mtk.stderr)
            self.assertEqual(sb_mtk.uci_get("firewall.@defaults[0].flow_offloading"), "1")
            self.assertEqual(sb_mtk.uci_get("firewall.@defaults[0].flow_offloading_hw"), "1")
        finally:
            sb_mtk.cleanup()

    def test_04_99_ark_router_wifi_coldboot_and_mlo_mbssid_guards(self):
        self._enable_t7_qsdk_env(uptime_sec="35.2")
        cfg_log = self.root / "tmp" / "cfg80211tool.log"
        self._spy("cfg80211tool", f'echo "$*" >> "{cfg_log}"; exit 0')
        (self.root / "sys" / "class" / "net" / "wifi2").mkdir(parents=True, exist_ok=True)
        (self.root / "sys" / "class" / "net" / "ath2").mkdir(parents=True, exist_ok=True)

        # 1. 99-ark-router-wifi must preserve QSDK wireless.globals, country, wnm_sleep_mode, HT160
        u99 = REPO / "root" / "etc" / "uci-defaults" / "99-ark-router-wifi"
        r99 = self.sb.run_sh(f'sh "{u99}"')
        self.assertEqual(r99.returncode, 0, r99.stderr)
        self.assertEqual(self.sb.uci_get("wireless.globals.packet_steering"), "1")
        self.assertEqual(self.sb.uci_get("wireless.wifi0.country"), "US")
        self.assertEqual(self.sb.uci_get("wireless.wifinet0.wnm_sleep_mode"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.wifinet0.iw_qos_map_set"))
        self.assertIsNone(self.sb.uci_get("wireless.wifi1.acs_exclude_dfs"))

        # 2. During QCA coldboot (uptime=35.2s < 95s), ark_qca_coldboot_busy=0 and cfg80211tool is skipped
        r_cb = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/wifi.sh"\n'
            'ark_qca_coldboot_busy || exit 9\n'
            'wifi_qca_apply_roaming_tuning\n'
        )
        self.assertEqual(r_cb.returncode, 0, r_cb.stderr)
        self.assertFalse(cfg_log.exists(), "cfg80211tool must NOT be called during QCA coldboot window!")

        # 3. After coldboot settles (uptime=120.5s >= 95s), ark_qca_coldboot_busy=1
        (self.root / "proc" / "uptime").write_text("120.5 120.5\n", encoding="utf-8")
        r_ready = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; if ark_qca_coldboot_busy; then exit 9; fi')
        self.assertEqual(r_ready.returncode, 0, r_ready.stderr)

        # 4. DNR-05 (mlo_mbssid=0): activating MLO on QCA with 2 active AP VAPs on wifi0 MUST be blocked
        self.sb.uci_set("wireless.guest0=wifi-iface")
        self.sb.uci_set("wireless.guest0.device=wifi0")
        self.sb.uci_set("wireless.guest0.mode=ap")
        self.sb.uci_set("wireless.guest0.network=guest")
        self.sb.uci_set("wireless.guest0.disabled=0")
        r_mlo = self.sb.run_control("wifi-mlo-toggle", "1")
        self.assertNotEqual(r_mlo.returncode, 0, "MLO toggle must block multi-VAP QCA radio (DNR-05)!")
        self.assertIn("mlo_mbssid=0", r_mlo.stderr)

    def test_05_dhcp_sanitize_preserves_t7_eth0_device_and_adds_no_split_gso_while_keeping_dgl5500(self):
        script = REPO / "root" / "etc" / "uci-defaults" / "99-ark-router-dhcp-sanitize"

        # Case A: Predator T7 (switch0 + switch1 + qca_nss_ecm + config device eth0 + SQM)
        self._enable_t7_qsdk_env()
        self._spy("swconfig", "exit 0")
        self.sb.uci_set("network.wan_dev=device")
        self.sb.uci_set("network.wan_dev.name=eth0")
        self.sb.uci_set("network.wan_dev.mtu=1508")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=500000")
        self.sb.uci_set("sqm.wan1.upload=300000")
        self.sb.uci_set("sqm.wan1.iqdisc_opts=diffserv4 nat dual-dsthost wash ingress rtt 100ms")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost wash")

        r_t7 = self.sb.run_sh(f'sh "{script}"')
        self.assertEqual(r_t7.returncode, 0, r_t7.stderr)
        self.assertEqual(self.sb.uci_get("network.wan_dev.name"), "eth0", "T7 eth0 config device must be preserved!")
        self.assertIn("no-split-gso", self.sb.uci_get("sqm.wan1.iqdisc_opts") or "")
        self.assertIn("no-split-gso", self.sb.uci_get("sqm.wan1.eqdisc_opts") or "")

        # Case B: Genuine D-Link DGL-5500 (switch0 ONLY, NO switch1, NO QSDK) -> still cleans eth0 device, no no-split-gso
        sb_dgl = RouterSandbox()
        try:
            p_sw = Path(sb_dgl.bin_dir) / "swconfig"
            p_sw.write_text('#!/bin/sh\n[ "$2" = "switch0" ] && exit 0\nexit 1\n', encoding="utf-8")
            p_sw.chmod(0o755)
            sb_dgl.uci_set("network.wan_dev=device")
            sb_dgl.uci_set("network.wan_dev.name=eth0")
            sb_dgl.uci_set("sqm.wan1=queue")
            sb_dgl.uci_set("sqm.wan1.enabled=1")
            sb_dgl.uci_set("sqm.wan1.download=100000")
            sb_dgl.uci_set("sqm.wan1.upload=50000")
            sb_dgl.uci_set("sqm.wan1.iqdisc_opts=diffserv4 nat dual-dsthost wash ingress rtt 50ms")
            sb_dgl.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost wash rtt 50ms")

            r_dgl = sb_dgl.run_sh(f'sh "{script}"')
            self.assertEqual(r_dgl.returncode, 0, r_dgl.stderr)
            self.assertIsNone(sb_dgl.uci_get("network.wan_dev"), "DGL-5500 legacy switch0 cleanup must remain active!")
            self.assertNotIn("no-split-gso", sb_dgl.uci_get("sqm.wan1.iqdisc_opts") or "")
        finally:
            sb_dgl.cleanup()

    def test_06_ezsetup_qca_t7_reuses_vaps_syncs_admin_and_skips_phantom_lan1(self):
        self._enable_t7_qsdk_env(uptime_sec="40.0")
        (self.root / "etc" / "passwd").write_text(
            "root:x:0:0:root:/root:/bin/ash\nAdmin:x:0:0:Admin:/root:/bin/ash\n",
            encoding="utf-8",
        )
        passwd_log = self.root / "tmp" / "passwd.log"
        wifi_log = self.root / "tmp" / "wifi.log"
        self._spy("passwd", f'echo "$*" >> "{passwd_log}"; exit 0')
        self._spy("wifi", f'echo "$*" >> "{wifi_log}"; exit 0')

        self.sb.uci_set("equipe_dashboard.setup=setup")
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=0")
        self.sb.uci_set("equipe_dashboard.setup.change_admin_password=1")
        self.sb.uci_set("equipe_dashboard.setup.admin_password=SecretT7Pass!")
        self.sb.uci_set("equipe_dashboard.setup.wifi_mode=unified")
        self.sb.uci_set("equipe_dashboard.setup.main_ssid=CasaT7")
        self.sb.uci_set("equipe_dashboard.setup.main_key=SenhaForte123")
        self.sb.uci_set("equipe_dashboard.setup.guest_enabled=0")
        self.sb.uci_set("equipe_dashboard.setup.wan2_enabled=0")

        r = self.sb.run_control("ez-setup-apply")
        self.assertEqual(r.returncode, 0, f"stdout:\n{r.stdout}\nstderr:\n{r.stderr}")

        # 1. Existing T7 VAPs updated in place; NO duplicate default_radio0/1 or guest_radio0 created
        self.assertEqual(self.sb.uci_get("wireless.wifinet0.ssid"), "CasaT7")
        self.assertEqual(self.sb.uci_get("wireless.wifinet1.ssid"), "CasaT7")
        self.assertEqual(self.sb.uci_get("wireless.wifinet2.ssid"), "CasaT7")
        self.assertEqual(self.sb.uci_get("wireless.wifinet2.encryption"), "sae", "6 GHz SAE must be preserved!")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio0"))
        self.assertIsNone(self.sb.uci_get("wireless.default_radio1"))
        self.assertIsNone(self.sb.uci_get("wireless.guest_radio0"))

        # 2. Both root and Admin passwords synced
        pw_calls = passwd_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("root", pw_calls)
        self.assertIn("Admin", pw_calls)

        # 3. Phantom lan1 not injected into br-lan
        lan_cfg = (self.root / "etc" / "config" / "network").read_text(encoding="utf-8")
        self.assertNotIn("lan1", lan_cfg)

        # 4. No wifi reload fired during coldboot window (uptime=40.0s)
        self.assertFalse(wifi_log.exists(), "ez-setup-apply must NOT call wifi reload during QCA coldboot!")

    def test_07_installer_blocks_openwrt_base_abi_overwrite_and_warns_t7_preflight(self):
        with tempfile.TemporaryDirectory(prefix="ark_t7_abi_") as td:
            root_dir = Path(td) / "root"
            bin_dir = Path(td) / "bin"
            tmp_dir = Path(td) / "tmp"
            ipk_path = Path(td) / "luci-app-ark-router.ipk"
            build_test_ipk(str(ipk_path), version="2.2.30")

            for sub in ("etc/opkg", "etc/init.d", "etc/rc.d", "ini/internal", "usr/lib/opkg", "proc", "tmp"):
                (root_dir / sub).mkdir(parents=True, exist_ok=True)
            bin_dir.mkdir(parents=True, exist_ok=True)
            tmp_dir.mkdir(parents=True, exist_ok=True)

            (root_dir / "proc" / "meminfo").write_text("MemTotal:        1048576 kB\n", encoding="utf-8")
            distfeeds = root_dir / "etc" / "opkg" / "distfeeds.conf"
            distfeeds.write_text(
                "src/gz openwrt_core http://downloads.openwrt.org/snapshots/19.07-SNAPSHOT/targets/ipq53xx\n",
                encoding="utf-8",
            )
            (root_dir / "ini" / "internal" / "QCN9224_i.ini").write_text("dp_mlo_reo_rings_map=0x7\n", encoding="utf-8")
            (root_dir / "etc" / "sysctl.conf").write_text("net.ipv4.ip_forward=1\n", encoding="utf-8")
            for daemon in ("lighttpd", "predator_dev"):
                d_init = root_dir / "etc" / "init.d" / daemon
                d_init.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
                d_init.chmod(0o755)
                (root_dir / "etc" / "rc.d" / f"S50{daemon}").write_text("", encoding="utf-8")

            def write_bin(name, body):
                p = bin_dir / name
                p.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
                p.chmod(0o755)

            write_bin("id", 'if [ "${1:-}" = "-u" ]; then echo 0; else /usr/bin/id "$@"; fi')
            write_bin("uname", 'case "${1:-}" in -m) echo "armv7l" ;; -r) echo "5.4.213" ;; *) echo "Linux" ;; esac')
            write_bin("df", 'printf "Filesystem 1024-blocks Used Available Use%% Mounted on\\noverlay 200000 10000 190000 5%% /overlay\\n"')
            write_bin(
                "wget",
                f'dest=""\nwhile [ $# -gt 0 ]; do case "$1" in -O) dest="$2"; shift 2 ;; *) shift ;; esac; done\n'
                f'[ "$dest" = "/dev/null" ] && exit 0\ncp "{ipk_path}" "$dest"\nexit 0',
            )
            write_bin("curl", "exit 1")
            write_bin("uclient-fetch", "exit 1")
            write_bin(
                "opkg",
                f'cmd="$1"; shift || true\n'
                f'case "$cmd" in status) exit 1 ;; update) exit 0 ;; install)\n'
                f'  for a in "$@"; do pkg="$a"; done\n'
                f'  w="{tmp_dir}/wrap"; rm -rf "$w"; mkdir -p "$w"\n'
                f'  tar -xzf "$pkg" -C "$w"; tar -xzf "$w/data.tar.gz" -C "{root_dir}"\n'
                f'  chmod 0755 "{root_dir}/usr/sbin/equipe-dashboard-control"; rm -rf "$w"; exit 0 ;; esac\n',
            )

            env = os.environ.copy()
            env["PATH"] = f"{bin_dir}:/usr/bin:/bin"
            env["ARK_ROOT"] = str(root_dir)
            env["TMPDIR"] = str(tmp_dir)
            env["ARK_ROUTER_PACKAGE_MANAGER"] = "opkg"
            env["ARK_ROUTER_INSTALL_MODE"] = "release"
            env["ARK_ROUTER_PROFILE"] = "auto"

            res = subprocess.run(["/bin/sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, timeout=30)
            self.assertEqual(res.returncode, 0, f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}")

            # 1. openwrt_base MUST be commented out (no active src/gz openwrt_base)
            df_lines = distfeeds.read_text(encoding="utf-8").splitlines()
            active_base = [l for l in df_lines if l.strip().startswith("src/gz openwrt_base")]
            self.assertEqual(active_base, [], f"openwrt_base must be disabled on QSDK to protect ABI! Got: {active_base}")
            self.assertTrue(any(l.startswith("src/gz openwrt_packages ") for l in df_lines))

            # 2. All 4 T7 preflight warnings emitted on stderr
            self.assertIn("dp_mlo_reo_rings_map=0x7", res.stderr)
            self.assertIn("kernel.panic=0", res.stderr)
            self.assertIn("lighttpd", res.stderr)
            self.assertIn("predator_dev", res.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
