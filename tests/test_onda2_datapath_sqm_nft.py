#!/usr/bin/env python3
"""TDD regression suite for Onda 2 Datapath Kernel / SQM / CAKE / Flowtable / NFTables / Core P0 fixes.

Covers:
- L1-P0-105: equipe-dashboard-control fast-path system-perf-status MemFree fallback & numeric guard
- L1-P0-205: ark_calculate_rps_mask() 32-bit comma-grouped bitmasks (>32 cores) & zero duplication
- L1-P0-207: ark_migrate_upnp_variant() feed validation, ARK_ROOT guard, error propagation, backup & state preservation
- L1-P0-302: ark_probe_path_mtu() timeout rejection & Linux ping -M do primary DF probe
- L1-P0-304: zerotier_ram_compress() binary existence + tar/ENOSPC guards before rm -f
- L2-P0-101: ark_sync_hybrid_flow_offload() real limit_enabled/limit_down/limit_up keys (fw4 + fw3)
- L2-P0-102: ark-hardware-tune valid fw3 iptables + ip6tables chains with RETURN & fw3-resync.sh integration
- L2-P0-103: nf_flowtable_udp_timeout=60 (< nf_conntrack_udp_timeout_stream=120) & nf_flowtable_tcp_timeout=300
- L2-P0-201: CAKE Turbo mode emits explicit nonat; Full mode restores nat
- L2-P0-202: apply_guest_tc_limit() burst >= 128kb + GRO off & br-guest protection in lan selective offload
- L2-P0-203: ark_gaming_ports (fw4) dynamic LAN detection excluding promoted WAN2 DSA ports (no "lan*")
- L2-P0-204: ark_sync_lan_selective_offload() preserves root mq on multi-queue LAN NICs
- L2-P0-205: sync_sqm_flow_offload() reloads fw4 for @ft and never aborts before ECM/LAN offload on -EBUSY
- L2-P0-207: ark_sync_sqm_gaming_dns() state preservation (opt-in only, saved_* snapshot/restore, allservers='0')
- L2-P0-208: exact token match for split-gso/no-split-gso and ack-filter/no-ack-filter (no grep -qw hyphen bug)
- L2-P0-209: cake_mq handle==0 fallback (0:2) + ingress ffff:/mirred self-heal
- L2-P0-301..305: 15-ark-dscp-priority.nft fast-return, no ark_cone_nat, surgical ports, nft 1.0.2 compat, flowtable coord
"""

import json
import os
import re
import stat
import time
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parent.parent


def _write_exec(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


class Onda2DatapathSqmNftTests(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.mock_bin = self.root / "mock_extra_bin"
        self.mock_bin.mkdir(parents=True, exist_ok=True)

    def tearDown(self):
        self.sb.cleanup()

    def _run_with_mock_bin(self, cmd: str, extra_env=None):
        env_prefix = f'PATH="{self.mock_bin}:$PATH"; export PATH; '
        if extra_env:
            for k, v in extra_env.items():
                env_prefix += f'{k}="{v}"; export {k}; '
        return self.sb.run_sh(env_prefix + cmd)

    # --- L1-P0-105 ---
    def test_l1_p0_105_system_perf_status_fastpath_memfree_and_numeric_guard(self):
        tmp_dir = self.root / "tmp"
        proc_dir = self.root / "proc"
        nf_dir = proc_dir / "sys" / "net" / "netfilter"
        nf_dir.mkdir(parents=True, exist_ok=True)
        (nf_dir / "nf_conntrack_count").write_text("412\n", encoding="utf-8")
        (tmp_dir / "ark-perf-cache.json").write_text(
            '{"ok":true,"conntrack_count":1,"mem_avail_kb":999}\n', encoding="utf-8"
        )
        (tmp_dir / "ark-perf-cache.ts").write_text(f"{int(time.time())}\n", encoding="utf-8")

        # 1. MemAvailable absent -> must fall back to MemFree
        (proc_dir / "meminfo").write_text(
            "MemTotal:       262144 kB\nMemFree:         54321 kB\n", encoding="utf-8"
        )
        r1 = self.sb.run_control("system-perf-status")
        self.assertEqual(r1.returncode, 0, r1.stderr)
        data1 = json.loads(r1.stdout)
        self.assertEqual(data1["conntrack_count"], 412)
        self.assertEqual(data1["mem_avail_kb"], 54321)

        # 2. Both MemAvailable (corrupt) and MemFree absent -> must emit numeric 0, valid JSON
        (proc_dir / "meminfo").write_text("MemTotal:       262144 kB\nMemAvailable:   bad\n", encoding="utf-8")
        r2 = self.sb.run_control("system-perf-status")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertNotIn('"mem_avail_kb":,', r2.stdout)
        data2 = json.loads(r2.stdout)
        self.assertEqual(data2["mem_avail_kb"], 0)

    # --- L1-P0-205 ---
    def test_l1_p0_205_rps_mask_32bit_comma_groups_and_dedup(self):
        cases = {
            "1": "1",
            "2": "3",
            "4": "f",
            "8": "ff",
            "16": "ffff",
            "32": "ffffffff",
            "33": "1,ffffffff",
            "36": "f,ffffffff",
            "48": "ffff,ffffffff",
            "64": "ffffffff,ffffffff",
            "96": "ffffffff,ffffffff,ffffffff",
            "0": "1",
            "invalid": "1",
        }
        for cores, expected in cases.items():
            r = self.sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"; ark_calculate_rps_mask "{cores}"')
            self.assertEqual(r.returncode, 0, r.stderr)
            got = r.stdout.strip()
            self.assertEqual(got, expected, f"cores={cores}: got {got!r} != {expected!r}")
            for chunk in got.split(","):
                self.assertLessEqual(len(chunk), 8, f"chunk >32 bits causes -EOVERFLOW: {got}")

        init_txt = (REPO / "root/etc/init.d/ark-hardware-tune").read_text(encoding="utf-8")
        self.assertIsNone(
            re.search(r"^\s*ark_calculate_rps_mask\s*\(\)", init_txt, re.MULTILINE),
            "ark-hardware-tune must reuse ark_calculate_rps_mask from common.sh without duplicating it",
        )
        common_lines = len((REPO / "root/usr/lib/ark/common.sh").read_text(encoding="utf-8").splitlines())
        self.assertLess(common_lines, 4000, f"common.sh exceeded 4000 lines ({common_lines})")

    # --- L1-P0-207 ---
    def test_l1_p0_207_migrate_upnp_validates_feed_ark_root_backup_and_disabled(self):
        opkg_info = self.root / "usr/lib/opkg/info"
        opkg_info.mkdir(parents=True, exist_ok=True)
        (opkg_info / "miniupnpd-iptables.control").write_text("Package: miniupnpd-iptables\n", encoding="utf-8")
        upnp_cfg = self.root / "etc/config/upnpd"
        upnp_cfg.parent.mkdir(parents=True, exist_ok=True)
        orig_cfg = "config upnpd 'config'\n\toption enabled '0'\n\toption uuid 'user-custom-uuid'\n"
        upnp_cfg.write_text(orig_cfg, encoding="utf-8")
        opkg_log = self.root / "tmp/opkg.log"
        init_log = self.root / "tmp/upnp_init.log"
        _write_exec(
            self.root / "etc/init.d/miniupnpd",
            f'#!/bin/sh\necho "$1" >> "{init_log}"\nexit 0\n',
        )
        _write_exec(
            self.mock_bin / "opkg",
            f"""#!/bin/sh
echo "$*" >> "{opkg_log}"
case "$1" in
  update) [ "${{MOCK_OPKG_OFFLINE:-0}}" = "1" ] && exit 1; exit 0 ;;
  remove) rm -f "{opkg_info}/miniupnpd-iptables.control"; exit 0 ;;
  install)
    [ "${{MOCK_OPKG_FAIL_INST:-0}}" = "1" ] && exit 1
    printf "config upnpd 'config'\\n\\toption enabled '1'\\n\\toption uuid 'default-pkg-uuid'\\n" > "{upnp_cfg}"
    echo "Package: miniupnpd-nftables" > "{opkg_info}/miniupnpd-nftables.control"
    exit 0
    ;;
esac
exit 0
""",
        )

        # A. Under ARK_ROOT without test flag -> no-op, never calls opkg
        r_guard = self._run_with_mock_bin('. "$ARK_LIB_DIR/common.sh"; ark_migrate_upnp_variant')
        self.assertEqual(r_guard.returncode, 0, r_guard.stderr)
        self.assertFalse(opkg_log.exists(), "ARK_ROOT must guard ark_migrate_upnp_variant from touching host packages")

        # B. Offline feed -> fails BEFORE calling remove; package stays installed
        r_off = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; ark_migrate_upnp_variant',
            {"ARK_UPNP_MIGRATE_TEST": "1", "MOCK_OPKG_OFFLINE": "1"},
        )
        self.assertNotEqual(r_off.returncode, 0, "Offline feed must return non-zero")
        self.assertNotIn("remove", opkg_log.read_text(encoding="utf-8"))
        self.assertTrue((opkg_info / "miniupnpd-iptables.control").is_file())

        # C. Install failure -> returns non-zero (not masked by || true) & restores backup
        opkg_log.unlink()
        r_fail = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; ark_migrate_upnp_variant',
            {"ARK_UPNP_MIGRATE_TEST": "1", "MOCK_OPKG_FAIL_INST": "1"},
        )
        self.assertNotEqual(r_fail.returncode, 0, "Install failure must NOT be masked with || true")
        self.assertIn("user-custom-uuid", upnp_cfg.read_text(encoding="utf-8"))

        # D. Install succeeds while user had enabled=0 -> preserves user config over non-empty default & does NOT enable/start
        (opkg_info / "miniupnpd-iptables.control").write_text("Package: miniupnpd-iptables\n", encoding="utf-8")
        (opkg_info / "miniupnpd-nftables.control").unlink(missing_ok=True)
        init_log.unlink(missing_ok=True)
        r_ok = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; ark_migrate_upnp_variant',
            {"ARK_UPNP_MIGRATE_TEST": "1"},
        )
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertIn("user-custom-uuid", upnp_cfg.read_text(encoding="utf-8"))
        init_calls = init_log.read_text(encoding="utf-8").splitlines() if init_log.exists() else []
        self.assertNotIn("enable", init_calls, "Must not re-enable disabled miniupnpd service")
        self.assertNotIn("start", init_calls, "Must not start disabled miniupnpd service")

    # --- L1-P0-302 ---
    def test_l1_p0_302_probe_path_mtu_rejects_timeout_and_prefers_ping_df(self):
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=eth1")
        eth1_dir = self.root / "sys/class/net/eth1"
        eth1_dir.mkdir(parents=True, exist_ok=True)
        (eth1_dir / "mtu").write_text("1500\n", encoding="utf-8")

        # A. BusyBox ping (no -M do) + traceroute blackhole: 1500/1492/1480/1460 timeout (" 1  *"), 1428 gets !F, 1420 replies with ms
        _write_exec(self.mock_bin / "ping", "#!/bin/sh\nexit 1\n")
        _write_exec(
            self.mock_bin / "traceroute",
            """#!/bin/sh
sz=""
for a in "$@"; do sz="$a"; done
case "$sz" in
  64) printf " 1  10.0.0.1  1.10 ms\\n"; exit 0 ;;
  1500|1492|1480|1460) printf "traceroute to 1.1.1.1\\n 1  *\\n 2  *\\n"; exit 0 ;;
  1428) printf " 1  10.0.0.1  2.00 ms !F\\n"; exit 0 ;;
  1420) printf " 1  10.0.0.1  2.35 ms\\n"; exit 0 ;;
esac
printf " 1  *\\n"
exit 0
""",
        )
        r_tr = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; ark_probe_path_mtu wan 1.1.1.1',
            {"ARK_MTU_PROBE_TEST": "1"},
        )
        self.assertEqual(r_tr.returncode, 0, r_tr.stderr)
        self.assertEqual(r_tr.stdout.strip(), "1420", "Must reject timeout ' 1  *' lines and find 1420")

        # B. Linux iputils ping -4 -M do primary real DF probe: accepts payload <= 1452 (MTU 1480)
        _write_exec(
            self.mock_bin / "ping",
            """#!/bin/sh
sz=0
prev=""
for a in "$@"; do
  if [ "$prev" = "-s" ]; then sz="$a"; fi
  prev="$a"
done
case " $* " in
  *" -M do "*)
    [ "$sz" -le 1452 ] && exit 0
    exit 1
    ;;
esac
exit 1
""",
        )
        r_ping = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; ark_probe_path_mtu wan 1.1.1.1',
            {"ARK_MTU_PROBE_TEST": "1"},
        )
        self.assertEqual(r_ping.returncode, 0, r_ping.stderr)
        self.assertEqual(r_ping.stdout.strip(), "1480", "Must use ping -4 -M do as primary real DF probe")

    # --- L1-P0-304 ---
    def test_l1_p0_304_zerotier_ram_compress_guards_missing_binary_and_tar_enospc(self):
        usr_lib = self.root / "usr/lib/libstdc++.so.6.0.32"
        zt_bin = self.root / "usr/bin/zerotier-one"
        usr_lib.parent.mkdir(parents=True, exist_ok=True)
        zt_bin.parent.mkdir(parents=True, exist_ok=True)
        usr_lib.write_bytes(b"ELF-LIBSTDCXX-DATA")

        # A. Without zerotier-one installed -> must NEVER touch or delete libstdc++
        r_nozt = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; zerotier_ram_compress',
            {"ARK_ZT_TEST_OVERLAY_KB": "8192"},
        )
        self.assertEqual(r_nozt.returncode, 0, r_nozt.stderr)
        self.assertTrue(usr_lib.is_file() and not usr_lib.is_symlink(), "libstdc++ deleted without zerotier-one!")

        # B. With zerotier-one present + tar failing (ENOSPC) -> must return 1 and preserve BOTH binaries
        zt_bin.write_bytes(b"ELF-ZEROTIER-DATA")
        _write_exec(self.mock_bin / "tar", "#!/bin/sh\nexit 1\n")
        r_enospc = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; zerotier_ram_compress',
            {"ARK_ZT_TEST_OVERLAY_KB": "8192"},
        )
        self.assertNotEqual(r_enospc.returncode, 0, "ENOSPC tar failure must return non-zero")
        self.assertTrue(usr_lib.is_file() and not usr_lib.is_symlink(), "libstdc++ destroyed after tar failure!")
        self.assertTrue(zt_bin.is_file() and not zt_bin.is_symlink(), "zerotier-one destroyed after tar failure!")
        self.assertFalse((self.root / "etc/ark-router/zerotier-pkg.tar.gz").exists())

        # C. With real tar succeeding -> atomic pkg created and symlinks valid
        (self.mock_bin / "tar").unlink()
        r_ok = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/common.sh"; zerotier_ram_compress',
            {"ARK_ZT_TEST_OVERLAY_KB": "8192"},
        )
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertTrue((self.root / "etc/ark-router/zerotier-pkg.tar.gz").is_file())
        self.assertTrue(usr_lib.is_symlink() and usr_lib.exists())
        self.assertTrue(zt_bin.is_symlink() and zt_bin.exists())

    # --- L2-P0-101 ---
    def test_l2_p0_101_hybrid_flow_offload_uses_real_device_limits_fw4_and_fw3(self):
        (self.root / "sys/class/net/eth1").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/class/net/br-lan/brif").mkdir(parents=True, exist_ok=True)
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("equipe_perf.settings=perf")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=2")

        # 1. Cross-section non-active limits (dev1 enabled=0 with rate; dev2 enabled=1 with 0 rate) -> offload ALLOWED
        self.sb.uci_set("equipe_devices.dev1=device")
        self.sb.uci_set("equipe_devices.dev1.limit_enabled=0")
        self.sb.uci_set("equipe_devices.dev1.limit_down=50000")
        self.sb.uci_set("equipe_devices.dev2=device")
        self.sb.uci_set("equipe_devices.dev2.limit_enabled=1")
        self.sb.uci_set("equipe_devices.dev2.limit_down=0")
        self.sb.uci_set("equipe_devices.dev2.limit_up=0")

        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        nft_file = self.root / "tmp/ark-hybrid-offload.nft"
        self.assertTrue(nft_file.is_file(), "Should allow hybrid offload when no device has active >0 limit")

        # 2. Real active limit (limit_enabled=1 + limit_up=10000, NO dl_kbps/ul_kbps) -> fw4 MUST disable hybrid offload
        self.sb.uci_set("equipe_devices.dev2.limit_up=10000")
        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertFalse(nft_file.exists(), "L2-P0-101: active limit_enabled/limit_up must disable fw4 hybrid offload")

        # 3. fw3 branch parity: active limit disables ark-hybrid-offload-fw3.sh; disabled allows it
        r3 = self.sb.run_sh(
            'ARK_TEST_FW3_FLOWOFFLOAD=1; export ARK_TEST_FW3_FLOWOFFLOAD; '
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'is_fw4() { return 1; }; is_fw3() { return 0; }; ark_sync_hybrid_flow_offload'
        )
        self.assertEqual(r3.returncode, 0, r3.stderr)
        fw3_sh = self.root / "tmp/ark-hybrid-offload-fw3.sh"
        self.assertFalse(fw3_sh.exists(), "L2-P0-101: active limit must disable fw3 hybrid offload")

        self.sb.uci_set("equipe_devices.dev2.limit_enabled=0")
        r4 = self.sb.run_sh(
            'ARK_TEST_FW3_FLOWOFFLOAD=1; export ARK_TEST_FW3_FLOWOFFLOAD; '
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'is_fw4() { return 1; }; is_fw3() { return 0; }; ark_sync_hybrid_flow_offload'
        )
        self.assertEqual(r4.returncode, 0, r4.stderr)
        self.assertTrue(fw3_sh.is_file(), "fw3 hybrid offload should activate when no active device limits exist")

    # --- L2-P0-102 ---
    def test_l2_p0_102_fw3_dscp_valid_iptables_ip6tables_and_resync(self):
        aht_txt = (REPO / "root/etc/init.d/ark-hardware-tune").read_text(encoding="utf-8")
        self.assertNotIn("! -i br-lan ! -i lo", aht_txt)
        self.assertNotIn("! --dport 53 ! --dport 443", aht_txt)
        resync_txt = (REPO / "root/usr/lib/ark/fw3-resync.sh").read_text(encoding="utf-8")
        self.assertIn("ark-dscp-fw3.sh", resync_txt)

        # Generate ark-dscp-fw3.sh from ark-hardware-tune fw3 branch and validate every iptables/ip6tables invocation
        ipt_log = self.root / "tmp/ipt_validate.log"
        validator_script = f"""#!/bin/sh
bin="$(basename "$0")"
ic=0; dc=0
for arg in "$@"; do
  [ "$arg" = "-i" ] && ic=$((ic + 1))
  [ "$arg" = "--dport" ] && dc=$((dc + 1))
done
if [ "$ic" -gt 1 ] || [ "$dc" -gt 1 ]; then
  echo "INVALID_SYNTAX:$bin $*" >&2
  exit 2
fi
echo "$bin $*" >> "{ipt_log}"
exit 0
"""
        _write_exec(self.mock_bin / "iptables", validator_script)
        _write_exec(self.mock_bin / "ip6tables", validator_script)

        # Extract the embedded ark-dscp-fw3.sh generator cleanly by running ark_hardware_tune_apply in mock fw3 mode
        # Stub external commands not needed for fw3 DSCP generation
        dscp_fw3 = self.root / "tmp/ark-dscp-fw3.sh"
        m = re.search(r"cat << 'EOF' > \"\$_dscp_new\"\n(.*?)\nEOF", aht_txt, re.DOTALL)
        self.assertIsNotNone(m, "ark-dscp-fw3.sh heredoc must exist in ark-hardware-tune")
        _write_exec(dscp_fw3, m.group(1) + "\n")

        # Simulate a true fw3 host (no fw4 binary in sandbox bin_dir or sbin)
        for fw4_p in (self.root / "bin/fw4", self.root / "sbin/fw4", Path(self.sb.bin_dir) / "fw4"):
            fw4_p.unlink(missing_ok=True)
        # Run generated script with strict syntax-checking iptables/ip6tables mocks
        r = self._run_with_mock_bin(f'/bin/sh -n "{dscp_fw3}" && /bin/sh "{dscp_fw3}"')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(ipt_log.is_file(), "ark-dscp-fw3.sh must invoke iptables/ip6tables on fw3")
        log_txt = ipt_log.read_text(encoding="utf-8")
        self.assertIn("iptables -t mangle -A ARK_WAN_WASH -i br-+ -j RETURN", log_txt)
        self.assertIn("iptables -t mangle -A ARK_WAN_WASH -i lo -j RETURN", log_txt)
        self.assertIn("ip6tables -t mangle -A ARK_WAN_WASH -i br-+ -j RETURN", log_txt)
        self.assertIn("ip6tables -t mangle -A ARK_UDP_LOWLAT -p udp --dport 53 -j RETURN", log_txt)
        self.assertIn("ip6tables -t mangle -A ARK_UDP_LOWLAT -p udp --dport 443 -j RETURN", log_txt)
        self.assertIn("ip6tables -t mangle -A ARK_DSCP_PRERO -p icmpv6", log_txt)

    # --- L2-P0-103 ---
    def test_l2_p0_103_flowtable_conntrack_timeout_consistency(self):
        aht_txt = (REPO / "root/etc/init.d/ark-hardware-tune").read_text(encoding="utf-8")
        ct_txt = (REPO / "root/etc/sysctl.d/99-ark-conntrack.conf").read_text(encoding="utf-8")

        m_udp_ct = re.search(r"net\.netfilter\.nf_conntrack_udp_timeout_stream=(\d+)", ct_txt)
        m_udp_ft_ct = re.search(r"net\.netfilter\.nf_flowtable_udp_timeout=(\d+)", ct_txt)
        m_tcp_ft_ct = re.search(r"net\.netfilter\.nf_flowtable_tcp_timeout=(\d+)", ct_txt)
        m_udp_ft_aht = re.search(r"net\.netfilter\.nf_flowtable_udp_timeout=(\d+)", aht_txt)
        m_tcp_ft_aht = re.search(r"net\.netfilter\.nf_flowtable_tcp_timeout=(\d+)", aht_txt)

        self.assertIsNotNone(m_udp_ct)
        self.assertIsNotNone(m_udp_ft_ct)
        self.assertIsNotNone(m_tcp_ft_ct)
        self.assertIsNotNone(m_udp_ft_aht)
        self.assertIsNotNone(m_tcp_ft_aht)

        udp_stream = int(m_udp_ct.group(1))
        self.assertEqual(udp_stream, 120)
        self.assertLessEqual(int(m_udp_ft_ct.group(1)), 60)
        self.assertLess(int(m_udp_ft_ct.group(1)), udp_stream)
        self.assertLessEqual(int(m_udp_ft_aht.group(1)), 60)
        self.assertLess(int(m_udp_ft_aht.group(1)), udp_stream)
        self.assertLessEqual(int(m_tcp_ft_ct.group(1)), 300)
        self.assertLessEqual(int(m_tcp_ft_aht.group(1)), 300)

    # --- L2-P0-201 & L2-P0-208 ---
    def test_l2_p0_201_208_turbo_nonat_and_exact_token_matching(self):
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        # 1. Turbo mode via sqm-save-v2 (waveform_aplus=1) -> must emit explicit nonat, no nat token
        r1 = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|800000|600000|ethernet|34",
            "waveform_aplus=1",
            "cake_ingress_mode=turbo",
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        iq_toks = (self.sb.uci_get("sqm.wan1.iqdisc_opts") or "").split()
        self.assertIn("besteffort", iq_toks)
        self.assertIn("flows", iq_toks)
        self.assertIn("nonat", iq_toks)
        self.assertNotIn("nat", iq_toks)

        # 2. Switch to Full mode -> swaps nonat back to nat
        r2 = self.sb.run_control("sqm-cake-ingress-mode", "full")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        iq_full = (self.sb.uci_get("sqm.wan1.iqdisc_opts") or "").split()
        self.assertIn("diffserv4", iq_full)
        self.assertIn("nat", iq_full)
        self.assertNotIn("nonat", iq_full)

        # 3. L2-P0-208: QSDK ECM must NEVER leave split-gso and no-split-gso together, and must set iq_changed=1
        ecm_dir = self.root / "sys/kernel/debug/ecm"
        ecm_dir.mkdir(parents=True, exist_ok=True)
        self.sb.uci_set("sqm.wan1.iqdisc_opts=diffserv4 nat dual-dsthost wash split-gso no-split-gso rtt 100ms ingress memlimit 4M")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost wash no-ack-filter split-gso memlimit 4M")
        r3 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ensure_sqm_section wan1 pppoe-wan')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        iq_ecm = (self.sb.uci_get("sqm.wan1.iqdisc_opts") or "").split()
        eq_ecm = (self.sb.uci_get("sqm.wan1.eqdisc_opts") or "").split()
        self.assertIn("no-split-gso", iq_ecm)
        self.assertNotIn("split-gso", iq_ecm, "split-gso must be stripped under QSDK ECM (iq_changed=1)")
        self.assertIn("no-split-gso", eq_ecm)
        self.assertNotIn("split-gso", eq_ecm)

        # Also test sqm-save-v2 custom iqdisc_opts with split-gso under QSDK ECM + Turbo mode
        r4 = self.sb.run_control(
            "sqm-save-v2",
            "cake_ingress_mode=turbo",
            "wan=wan1|wan|pppoe-wan|1|800000|600000|ethernet|34|diffserv4 nat dual-srchost ack-filter split-gso|diffserv4 nat dual-dsthost split-gso wash rtt 20ms",
        )
        self.assertEqual(r4.returncode, 0, r4.stderr)
        iq_s2 = (self.sb.uci_get("sqm.wan1.iqdisc_opts") or "").split()
        eq_s2 = (self.sb.uci_get("sqm.wan1.eqdisc_opts") or "").split()
        self.assertIn("nonat", iq_s2)
        self.assertNotIn("nat", iq_s2)
        self.assertIn("no-split-gso", iq_s2)
        self.assertNotIn("split-gso", iq_s2)
        self.assertIn("no-ack-filter", eq_s2)
        self.assertNotIn("ack-filter", eq_s2)

    # --- L2-P0-202 & L2-P0-204 ---
    def test_l2_p0_202_204_guest_tc_limit_gro_off_and_lan_preserve_root_mq(self):
        tc_log = self.root / "tmp/tc_calls.log"
        eth_log = self.root / "tmp/ethtool_calls.log"
        _write_exec(
            self.mock_bin / "tc",
            f"""#!/bin/sh
echo "$*" >> "{tc_log}"
if [ "$1" = "qdisc" ] && [ "$2" = "show" ] && [ "$4" = "lan1" ]; then
  echo "qdisc mq 1: root"
  exit 0
fi
exit 0
""",
        )
        _write_exec(
            self.mock_bin / "ethtool",
            f'#!/bin/sh\necho "$*" >> "{eth_log}"\nexit 0\n',
        )
        self.sb.uci_set("qos_equipe.guest=guest_limit")
        self.sb.uci_set("qos_equipe.guest.enabled=1")
        self.sb.uci_set("qos_equipe.guest.download_kbps=20000")
        self.sb.uci_set("qos_equipe.guest.upload_kbps=10000")

        r_guest = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/modules/sqm.sh"; guest_l3_device() { echo br-guest; }; apply_guest_tc_limit',
            {"ARK_SQM_TEST_TC": "1"},
        )
        self.assertEqual(r_guest.returncode, 0, r_guest.stderr)
        tc_txt = tc_log.read_text(encoding="utf-8")
        eth_txt = eth_log.read_text(encoding="utf-8")
        self.assertNotIn("burst 64kbit", tc_txt)
        self.assertIn("protocol all", tc_txt)
        self.assertIn("burst 128kb", tc_txt)
        self.assertIn("-K br-guest gro off", eth_txt)

        # Now test ark_sync_lan_selective_offload: br-guest keeps gro off; multi-queue lan1 preserves root mq
        tc_log.unlink()
        eth_log.unlink()
        (self.root / "sys/class/net/br-lan").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/class/net/br-guest").mkdir(parents=True, exist_ok=True)
        lan1 = self.root / "sys/class/net/lan1"
        for q in ("tx-0", "tx-1", "tx-2", "tx-3"):
            (lan1 / "queues" / q).mkdir(parents=True, exist_ok=True)
        os.symlink(str(self.root / "sys/class/net/br-lan"), str(lan1 / "master"))

        r_lan = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/modules/sqm.sh"; guest_l3_device() { echo br-guest; }; ark_sync_lan_selective_offload',
            {"ARK_SQM_TEST_TC": "1"},
        )
        self.assertEqual(r_lan.returncode, 0, r_lan.stderr)
        tc_lan = tc_log.read_text(encoding="utf-8")
        eth_lan = eth_log.read_text(encoding="utf-8")
        self.assertNotIn("-K br-guest gro on", eth_lan)
        self.assertIn("-K br-guest gro off", eth_lan)
        self.assertIn("-K br-lan gro on", eth_lan)
        self.assertNotIn("replace dev lan1 root fq_codel", tc_lan, "L2-P0-204: must NEVER destroy root mq on multi-queue NIC!")
        self.assertIn("replace dev lan1 parent 1:1 fq_codel", tc_lan)
        self.assertIn("replace dev lan1 parent 1:4 fq_codel", tc_lan)

    # --- L2-P0-203 ---
    def test_l2_p0_203_gaming_ports_fw4_excludes_promoted_wan2_dsa_port(self):
        (self.root / "sys/class/net/br-lan").mkdir(parents=True, exist_ok=True)
        self.sb.uci_set("network.lan.device=br-lan")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan2=interface")
        self.sb.uci_set("network.wan2.proto=dhcp")
        self.sb.uci_set("network.wan2.device=lan4")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("equipe_dashboard.settings=dashboard")
        self.sb.uci_set("equipe_dashboard.settings.sqm_gaming_ports=1")

        r = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_gaming_ports_and_bql',
            {"ARK_SQM_TEST_GAMING_NFT": "1"},
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        nft_file = self.root / "tmp/ark_gaming_ports.nft"
        self.assertTrue(nft_file.is_file(), "ark_gaming_ports.nft must be generated")
        txt = nft_file.read_text(encoding="utf-8")
        self.assertNotIn('"lan*"', txt, "Must not use generic lan* wildcard")
        self.assertNotIn('"lan4"', txt, "Promoted wan2 DSA port lan4 must be excluded")
        self.assertIn('iifname != "br-lan"', txt)
        self.assertNotIn("17000-41640", txt)
        self.assertNotIn("chain ark_gaming_forward", txt)
        # No wildcards inside anonymous sets { ... }
        for line in txt.splitlines():
            for grp in re.findall(r"\{([^}]*)\}", line):
                self.assertNotIn("*", grp, f"Wildcard in anonymous set breaks nft 1.0.2: {line}")

    # --- L2-P0-205 ---
    def test_l2_p0_205_sync_sqm_flow_offload_handles_ft_ebusy_and_disables_ecm(self):
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        ecm_dir = self.root / "sys/kernel/debug/ecm"
        (ecm_dir / "ecm_db").mkdir(parents=True, exist_ok=True)
        v4_stop = ecm_dir / "front_end_ipv4_stop"
        defunct = ecm_dir / "ecm_db/defunct_all"
        v4_stop.write_text("0\n", encoding="utf-8")
        defunct.write_text("0\n", encoding="utf-8")

        fw_log = self.root / "tmp/fw_reload.log"
        _write_exec(self.root / "etc/init.d/firewall", f'#!/bin/sh\necho "$1" >> "{fw_log}"\nexit 0\n')
        _write_exec(
            self.mock_bin / "nft",
            """#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "flowtable" ]; then exit 0; fi
if [ "$1" = "delete" ] && [ "$2" = "flowtable" ]; then echo "Error: Device or resource busy" >&2; exit 1; fi
exit 0
""",
        )

        r = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/modules/sqm.sh"; sync_sqm_flow_offload',
            {"ARK_SQM_TEST_NFT": "1"},
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("reload", fw_log.read_text(encoding="utf-8"), "Must reload fw4 to drop @ft reference")
        self.assertEqual(v4_stop.read_text(encoding="utf-8").strip(), "1", "Must still disable QSDK ECM after -EBUSY")
        self.assertEqual(defunct.read_text(encoding="utf-8").strip(), "1", "Must still flush ECM defunct_all")

    # --- L2-P0-207 ---
    def test_l2_p0_207_sqm_gaming_dns_never_kills_doh_without_optin_and_restores(self):
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.dns_doh_enabled=1")
        self.sb.uci_set("dhcp.@dnsmasq[0].server=127.0.0.1#5053")
        self.sb.uci_set("dhcp.@dnsmasq[0].allservers=0")
        self.sb.uci_set("equipe_dashboard.settings=dashboard")
        self.sb.uci_set("equipe_dashboard.settings.sqm_gaming_ports=1")

        # Without explicit sqm_gaming_dns_bypass=1, Dual-DoH MUST remain untouched
        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_sqm_gaming_dns')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.dns_doh_enabled"), "1")
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].server"), "127.0.0.1#5053")
        self.assertIsNone(self.sb.uci_get("equipe_perf.sqm_dns_snapshot"))

        # With explicit opt-in, applies Anycast with allservers='0' and saves reversible snapshot
        self.sb.uci_set("equipe_perf.settings.sqm_gaming_dns_bypass=1")
        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_sqm_gaming_dns')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.dns_doh_enabled"), "0")
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].allservers"), "0")
        self.assertEqual(self.sb.uci_get("equipe_perf.sqm_dns_snapshot.ready"), "1")

        # Turning off opt-in or disabling SQM restores exact original DoH + server list
        self.sb.uci_set("equipe_perf.settings.sqm_gaming_dns_bypass=0")
        r3 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_sqm_gaming_dns')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.dns_doh_enabled"), "1")
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].server"), "127.0.0.1#5053")
        self.assertIsNone(self.sb.uci_get("equipe_perf.sqm_dns_snapshot"))

    # --- L2-P0-209 ---
    def test_l2_p0_209_cake_mq_handle_zero_and_ingress_mirred_selfheal(self):
        (self.root / "sys/class/net/eth1").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/class/net/ifb4eth1").mkdir(parents=True, exist_ok=True)
        tc_log = self.root / "tmp/tc_mq.log"
        # Mock tc: ifb4eth1 has cake_mq 8001:, eth1 initially lacks ingress qdisc & mirred filter
        _write_exec(
            self.mock_bin / "tc",
            f"""#!/bin/sh
echo "$*" >> "{tc_log}"
if [ "$1" = "qdisc" ] && [ "$2" = "show" ] && [ "$4" = "ifb4eth1" ]; then
  echo "qdisc cake_mq 8001: root refcnt 5 bandwidth 500Mbit besteffort"
  exit 0
fi
if [ "$1" = "qdisc" ] && [ "$2" = "show" ] && [ "$4" = "eth1" ]; then
  echo "qdisc fq_codel 0: root"
  exit 0
fi
if [ "$1" = "filter" ] && [ "$2" = "show" ]; then
  exit 0
fi
exit 0
""",
        )
        r = self._run_with_mock_bin(
            '. "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters eth1',
            {"ARK_SQM_TEST_TC": "1"},
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        log_lines = tc_log.read_text(encoding="utf-8").splitlines()
        ingress_idx = next((i for i, l in enumerate(log_lines) if "qdisc add dev eth1 handle ffff: ingress" in l), -1)
        skbedit_idx = next((i for i, l in enumerate(log_lines) if "skbedit priority 0:2" in l), -1)
        mirred_idx = next((i for i, l in enumerate(log_lines) if "mirred egress redirect dev ifb4eth1" in l), -1)
        self.assertGreaterEqual(ingress_idx, 0, "Must self-heal missing ingress ffff: qdisc")
        self.assertGreaterEqual(skbedit_idx, 0, "cake_mq must use 0:2 (sub-qdisc handle==0), never 8001:2")
        self.assertLess(ingress_idx, skbedit_idx, "ingress ffff: must be created BEFORE ingress policy filters")
        self.assertGreaterEqual(mirred_idx, 0, "Must self-heal missing mirred redirect to ifb4eth1")
        self.assertFalse(any("skbedit priority 8001:2" in l for l in log_lines))

    # --- L2-P0-301..305 ---
    def test_l2_p0_301_to_305_nftables_dscp_invariants(self):
        nft_txt = (REPO / "root/etc/nftables.d/15-ark-dscp-priority.nft").read_text(encoding="utf-8")
        non_comment_lines = [l.strip() for l in nft_txt.splitlines() if l.strip() and not l.strip().startswith("#")]

        # L2-P0-301: Unconditional fast-return for classified/evicted flows (no meta length > 256 ping-pong!)
        self.assertIn(
            'ct mark & 0x00000080 != 0 return comment "ARK: Fast-path already-classified Conntrack flow"',
            nft_txt,
        )
        self.assertNotIn("ct mark & 0x00000080 != 0 meta l4proto { tcp, udp } meta length > 256", nft_txt)

        # L2-P0-302: No chain ark_cone_nat hijacking srcnat - 5
        self.assertFalse(any("chain ark_cone_nat" in l for l in non_comment_lines))
        self.assertFalse(any("masquerade persistent" in l for l in non_comment_lines))

        # L2-P0-303: Surgical gaming UDP ports — no ephemeral ranges (32768-60999 / 49152-65535), no IPsec 500/4500
        gaming_udp_lines = [l for l in non_comment_lines if "Competitive Gaming Ports IPv4" in l]
        self.assertEqual(len(gaming_udp_lines), 1)
        m_ports = re.search(r"udp dport \{([^}]+)\}", gaming_udp_lines[0])
        self.assertIsNotNone(m_ports)
        captured_ports = set()
        for tok in m_ports.group(1).split(","):
            tok = tok.strip()
            if "-" in tok:
                lo, hi = map(int, tok.split("-"))
                captured_ports.update(range(lo, hi + 1))
            else:
                captured_ports.add(int(tok))
        for forbidden in (500, 4500, 1194, 41641, 51413, 51820, 32768, 49152, 60999, 65535):
            self.assertNotIn(forbidden, captured_ports, f"Forbidden port {forbidden} captured by Gaming UDP rule!")
        self.assertLess(len(captured_ports), 5000, f"Gaming UDP set too broad: {len(captured_ports)} ports")
        for expected_game in (3074, 3659, 6112, 9987, 19132, 27015):
            self.assertIn(expected_game, captured_ports)

        # L2-P0-304: ZERO wildcards inside anonymous sets { ... } for nftables 1.0.2 (OpenWrt 22.03) compatibility
        for line in non_comment_lines:
            for grp in re.findall(r"\{([^}]*)\}", line):
                self.assertNotIn("*", grp, f"L2-P0-304 violation: wildcard in anonymous set: {line}")

        # L2-P0-305: Wash sets 0x40 on unclassified/evicted WAN-dirty flows to block premature ark_hybrid_ft NF_STOLEN
        self.assertIn("ct mark & 0x0000007f == 0 ip dscp != cs0 ip dscp set cs0 ct mark set ct mark | 0x00000040", nft_txt)
        self.assertIn("ct mark & 0x0000007f == 0 ip6 dscp != cs0 ip6 dscp set cs0 ct mark set ct mark | 0x00000040", nft_txt)
        # Dynamic bulk sets include inet_proto to prevent TCP/UDP collision
        self.assertIn("type ipv4_addr . ipv4_addr . inet_proto . inet_service . inet_service", nft_txt)
        self.assertIn("type ipv6_addr . ipv6_addr . inet_proto . inet_service . inet_service", nft_txt)


if __name__ == "__main__":
    unittest.main()
