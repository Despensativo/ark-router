#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# ARK Shaper 4-Way Benchmark & Live Control-Plane Verification Harness (VM port 22242)
#
# Compares across a simulated 500 Mbps bottleneck with a 50 ms bloated ONT buffer:
#   1. noqueue      (unshaped baseline bufferbloat)
#   2. tbf_fq_codel (500 Mbps tbf + fq_codel, overhead 24 / 1538B wire)
#   3. sch_cake     (500 Mbps cake diffserv4 split-gso, overhead 38 / 1538B wire)
#   4. ark_shaper   (ark_shaper_tc.bpf.o + mq/sch_fq + ark-shaperd, 500 Mbps, overhead 24)
#
# Also validates:
#   - Live `set-rate` dynamic step (500 -> 250 -> 500 Mbps)
#   - Live `autorate` closed-loop telemetry adaptation (--json)
#   - ECN CE marking (`bpf_skb_ecn_set_ce`) under `tcp_ecn=1`
#   - Coupled 4-TXQ lockless `pppoe-wan` (`ARK-Lab/01-pppoe-multicore`) + `ark-shaper` (`l2_mode=l3_ppp`, `qdisc=mq+fq`)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
LAB_DIR="$(cd "${ROOT_DIR}/.." && pwd)"
HARNESS="${LAB_DIR}/vm-lab/vm_harness.sh"
BUILD_DIR="${ROOT_DIR}/build"
RESULTS_DIR="${ROOT_DIR}/results"
PPPOE_BUILD_DIR="${LAB_DIR}/01-pppoe-multicore/build"

VM_ID="shaper"
VM_PORT="22242"
REPS="${ARK_BENCH_REPS:-3}"

mkdir -p "${RESULTS_DIR}"

if [ ! -x "${BUILD_DIR}/ark-shaperd" ] || [ ! -f "${BUILD_DIR}/ark_shaper_tc.bpf.o" ] || [ ! -x "${BUILD_DIR}/udp_probe60" ]; then
  echo "[prep] Building artifacts first..."
  bash "${SCRIPT_DIR}/build.sh"
fi

cleanup() {
  echo "[cleanup] Stopping VM '${VM_ID}' (port ${VM_PORT})..."
  bash "${HARNESS}" stop "${VM_ID}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Fresh VM boot on dedicated port 22242 for clean tainted=0 & deterministic memory state
bash "${HARNESS}" stop "${VM_ID}" >/dev/null 2>&1 || true
bash "${HARNESS}" start "${VM_ID}" "${VM_PORT}"

echo "[upload] Deploying ark-shaperd, ark_shaper_tc.bpf.o, and udp_probe60..."
bash "${HARNESS}" scp_to "${VM_ID}" "${BUILD_DIR}/ark-shaperd" /root/ark-shaperd
bash "${HARNESS}" scp_to "${VM_ID}" "${BUILD_DIR}/ark_shaper_tc.bpf.o" /root/ark_shaper_tc.bpf.o
bash "${HARNESS}" scp_to "${VM_ID}" "${BUILD_DIR}/udp_probe60" /root/udp_probe60

HAS_PPPOE_4Q=0
if [ -f "${PPPOE_BUILD_DIR}/ppp_generic.ko" ] && [ -f "${PPPOE_BUILD_DIR}/pppoe.ko" ] && [ -f "${PPPOE_BUILD_DIR}/ark_pppoe_pair" ]; then
  echo "[upload] Deploying Frente B 4-TXQ lockless PPPoE artifacts (read-only copy)..."
  bash "${HARNESS}" scp_to "${VM_ID}" "${PPPOE_BUILD_DIR}/ppp_generic.ko" /root/ppp_generic_4q.ko
  bash "${HARNESS}" scp_to "${VM_ID}" "${PPPOE_BUILD_DIR}/pppoe.ko" /root/pppoe_4q.ko
  bash "${HARNESS}" scp_to "${VM_ID}" "${PPPOE_BUILD_DIR}/ark_pppoe_pair" /root/ark_pppoe_pair
  HAS_PPPOE_4Q=1
fi

# Generate in-VM runner script
cat > /tmp/ark_vm_bench_runner.sh <<'EOF'
#!/bin/sh
set -eu

REPS="${1:-3}"
HAS_PPPOE_4Q="${2:-0}"
OUT_DIR="/tmp/ark_bench_raw"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

chmod 0755 /root/ark-shaperd /root/udp_probe60
[ -f /root/ark_pppoe_pair ] && chmod 0755 /root/ark_pppoe_pair

uname -a > "$OUT_DIR/uname.txt"
cat /proc/sys/kernel/tainted > "$OUT_DIR/tainted_pre.txt"
wc -c < /root/ark-shaperd | tr -d ' ' > "$OUT_DIR/ark_shaperd_bytes.txt"
wc -c < /root/ark_shaper_tc.bpf.o | tr -d ' ' > "$OUT_DIR/ark_bpf_obj_bytes.txt"

UDP_SRV_PID=""
stop_bg_servers() {
  [ -n "$UDP_SRV_PID" ] && kill "$UDP_SRV_PID" 2>/dev/null || true
  UDP_SRV_PID=""
  for p in $(pidof iperf3 udp_probe60 2>/dev/null || true); do
    kill "$p" 2>/dev/null || true
  done
}

modprobe veth sch_cake sch_tbf sch_netem

# Build 3-hop topology:
#   ns_lan (10.200.1.2/24) <-> DUT router (lan0 10.200.1.1 -> wan0 10.200.2.1, 4 TXQ)
#   <-> ns_ont (L2 bridge br_ont -> ont_out: 500 Mbps TBF + 50 ms bloated buffer)
#   <-> ns_wan (10.200.2.2/24: iperf3 -s + udp_probe60 server 9960)
setup_topology() {
  stop_bg_servers
  /etc/init.d/firewall stop 2>/dev/null || true
  nft flush ruleset 2>/dev/null || true
  ip netns del ns_lan 2>/dev/null || true
  ip netns del ns_ont 2>/dev/null || true
  ip netns del ns_wan 2>/dev/null || true
  ip link del lan0 2>/dev/null || true
  ip link del wan0 2>/dev/null || true

  ip netns add ns_lan
  ip netns add ns_ont
  ip netns add ns_wan

  ip link add lan0 numtxqueues 4 numrxqueues 4 type veth peer name c_lan0 numtxqueues 4 numrxqueues 4
  ip link set c_lan0 netns ns_lan

  ip link add wan0 numtxqueues 4 numrxqueues 4 type veth peer name ont_in numtxqueues 4 numrxqueues 4
  ip link set ont_in netns ns_ont

  ip link add ont_out numtxqueues 4 numrxqueues 4 type veth peer name srv0 numtxqueues 4 numrxqueues 4
  ip link set ont_out netns ns_ont
  ip link set srv0 netns ns_wan

  # Configure DUT Router (root netns)
  ip addr add 10.200.1.1/24 dev lan0
  ip addr add 10.200.2.1/24 dev wan0
  ip link set lan0 up
  ip link set wan0 up
  echo 1 > /proc/sys/net/ipv4/ip_forward
  for rpf in /proc/sys/net/ipv4/conf/*/rp_filter; do
    [ -f "$rpf" ] && echo 0 > "$rpf" || true
  done

  # Configure ns_lan client (with broadband TCP send buffers capable of filling 50 ms @ 500 Mbps)
  ip netns exec ns_lan ip link set lo up
  ip netns exec ns_lan ip addr add 10.200.1.2/24 dev c_lan0
  ip netns exec ns_lan ip link set c_lan0 up
  ip netns exec ns_lan ip route add default via 10.200.1.1
  ip netns exec ns_lan sh -c 'echo "4096 524288 16777216" > /proc/sys/net/ipv4/tcp_wmem'
  ip netns exec ns_wan sh -c 'echo "4096 524288 16777216" > /proc/sys/net/ipv4/tcp_rmem'

  # Configure ns_ont L2 bridge + 500 Mbps / 50 ms bloated ONT FIFO
  ip netns exec ns_ont ip link set lo up
  ip netns exec ns_ont ip link add br_ont type bridge
  ip netns exec ns_ont ip link set ont_in master br_ont
  ip netns exec ns_ont ip link set ont_out master br_ont
  ip netns exec ns_ont ip link set ont_in up
  ip netns exec ns_ont ip link set ont_out up
  ip netns exec ns_ont ip link set br_ont up
  ip netns exec ns_ont tc qdisc replace dev ont_out root tbf rate 500mbit burst 64kb latency 50ms

  # Configure ns_wan server
  ip netns exec ns_wan ip link set lo up
  ip netns exec ns_wan ip addr add 10.200.2.2/24 dev srv0
  ip netns exec ns_wan ip link set srv0 up
  ip netns exec ns_wan ip route add default via 10.200.2.1

  # Enable 4-CPU RPS across veth RX queues
  for rxq in /sys/class/net/lan0/queues/rx-*/rps_cpus /sys/class/net/wan0/queues/rx-*/rps_cpus; do
    [ -f "$rxq" ] && echo f > "$rxq" || true
  done
  ip netns exec ns_ont sh -c 'for f in /sys/class/net/ont_in/queues/rx-*/rps_cpus /sys/class/net/ont_out/queues/rx-*/rps_cpus; do [ -f "$f" ] && echo f > "$f" || true; done'
  ip netns exec ns_wan sh -c 'for f in /sys/class/net/srv0/queues/rx-*/rps_cpus; do [ -f "$f" ] && echo f > "$f" || true; done'
  ip netns exec ns_lan sh -c 'for f in /sys/class/net/c_lan0/queues/rx-*/rps_cpus; do [ -f "$f" ] && echo f > "$f" || true; done'

  # Start server daemons in ns_wan
  ip netns exec ns_wan iperf3 -s -D
  ip netns exec ns_wan /root/udp_probe60 server 9960 >/dev/null 2>&1 &
  UDP_SRV_PID=$!
  sleep 1
  # Fast-fail connectivity gate across DUT router + ONT bridge
  ip netns exec ns_lan ping -c 2 -W 2 10.200.2.2 >/dev/null
}

configure_mode() {
  mode="$1"
  /root/ark-shaperd detach --iface wan0 --json >/dev/null 2>&1 || true
  tc qdisc del dev wan0 root 2>/dev/null || true
  ip link set dev wan0 gso_max_size 65536 2>/dev/null || true

  case "$mode" in
    noqueue)
      # Unshaped wan0: full traffic slams into ns_ont's 500 Mbps / 50 ms FIFO
      tc qdisc replace dev wan0 root fq_codel
      ;;
    tbf_fq_codel)
      tc qdisc replace dev wan0 root handle 1: tbf rate 500mbit burst 32kb latency 50ms overhead 24 mpu 64
      tc qdisc replace dev wan0 parent 1:1 handle 10: fq_codel target 5ms interval 100ms quantum 1514 ecn
      ;;
    sch_cake)
      tc qdisc replace dev wan0 root cake bandwidth 500mbit diffserv4 nat wash split-gso overhead 38 mpu 64
      ;;
    ark_shaper)
      /root/ark-shaperd attach --iface wan0 --rate-mbps 500 --overhead 24 --target-ms 5 --max-ms 25 --bpf-obj /root/ark_shaper_tc.bpf.o > "$OUT_DIR/ark_attach_verifier.txt"
      ;;
  esac
}

setup_topology

echo "[bench] Measuring unloaded idle RTT baseline..."
ip netns exec ns_lan /root/udp_probe60 icmp 10.200.2.2 40 3 > "$OUT_DIR/idle_icmp.json"
ip netns exec ns_lan /root/udp_probe60 client 10.200.2.2 9960 3 > "$OUT_DIR/idle_udp60.json"

for mode in noqueue tbf_fq_codel sch_cake ark_shaper; do
  rep=1
  while [ "$rep" -le "$REPS" ]; do
    echo "[bench] Mode=${mode} rep=${rep}/${REPS}..."
    configure_mode "$mode"
    sleep 1

    tag="${mode}_r${rep}"
    ip netns exec ns_lan iperf3 -c 10.200.2.2 -P 16 -t 10 -J > "$OUT_DIR/${tag}_iperf.json" 2>&1 &
    IPERF_PID=$!

    # Wait 1.0s for TCP slow-start to saturate the 500 Mbps bottleneck
    sleep 1

    grep -E '^cpu' /proc/stat > "$OUT_DIR/${tag}_stat_pre.txt"
    grep -E 'NET_TX|NET_RX|HRTIMER' /proc/softirqs > "$OUT_DIR/${tag}_sirq_pre.txt"

    ip netns exec ns_lan /root/udp_probe60 icmp 10.200.2.2 25 8 > "$OUT_DIR/${tag}_icmp.json" &
    P_ICMP=$!
    ip netns exec ns_lan /root/udp_probe60 client 10.200.2.2 9960 8 > "$OUT_DIR/${tag}_udp60.json" &
    P_UDP=$!

    wait "$P_ICMP"
    wait "$P_UDP"

    grep -E '^cpu' /proc/stat > "$OUT_DIR/${tag}_stat_post.txt"
    grep -E 'NET_TX|NET_RX|HRTIMER' /proc/softirqs > "$OUT_DIR/${tag}_sirq_post.txt"

    wait "$IPERF_PID" || true

    tc -s qdisc show dev wan0 > "$OUT_DIR/${tag}_qdisc_wan0.txt"
    ip netns exec ns_ont tc -s qdisc show dev ont_out > "$OUT_DIR/${tag}_qdisc_ont.txt"
    if [ "$mode" = "ark_shaper" ]; then
      /root/ark-shaperd status --iface wan0 --json > "$OUT_DIR/${tag}_ark_status.json"
    fi
    rep=$((rep + 1))
  done
done

echo "[ctrl] Testing live set-rate (500 -> 250 -> 500 Mbps) + status --json..."
configure_mode ark_shaper
/root/ark-shaperd set-rate --iface wan0 --rate-mbps 250 --json > "$OUT_DIR/ctrl_set_rate_250.json"
ip netns exec ns_lan iperf3 -c 10.200.2.2 -P 8 -t 4 -J > "$OUT_DIR/ctrl_set_rate_250_iperf.json" 2>&1 &
P_SR=$!
sleep 1
ip netns exec ns_lan /root/udp_probe60 client 10.200.2.2 9960 2 > "$OUT_DIR/ctrl_set_rate_250_udp60.json"
wait "$P_SR" || true
/root/ark-shaperd status --iface wan0 --json > "$OUT_DIR/ctrl_set_rate_250_status.json"
/root/ark-shaperd set-rate --iface wan0 --rate-mbps 500 --json > "$OUT_DIR/ctrl_set_rate_500.json"

echo "[ctrl] Testing ECN CE marking (bpf_skb_ecn_set_ce under tcp_ecn=1)..."
configure_mode ark_shaper
ip netns exec ns_lan sh -c 'echo 1 > /proc/sys/net/ipv4/tcp_ecn'
ip netns exec ns_wan sh -c 'echo 1 > /proc/sys/net/ipv4/tcp_ecn'
ip netns exec ns_lan iperf3 -c 10.200.2.2 -P 16 -t 4 -J > "$OUT_DIR/ctrl_ecn_iperf.json" 2>&1 || true
/root/ark-shaperd status --iface wan0 --json > "$OUT_DIR/ctrl_ecn_status.json"
ip netns exec ns_lan sh -c 'echo 2 > /proc/sys/net/ipv4/tcp_ecn'
ip netns exec ns_wan sh -c 'echo 2 > /proc/sys/net/ipv4/tcp_ecn'

echo "[ctrl] Testing closed-loop autorate (probe_up under load -> step_down -> decay_base)..."
configure_mode ark_shaper
/root/ark-shaperd set-rate --iface wan0 --rate-mbps 240 --json >/dev/null
ip netns exec ns_lan iperf3 -c 10.200.2.2 -P 2 -t 3 -J > "$OUT_DIR/ctrl_autorate_iperf.json" 2>&1 &
P_AR=$!
/root/ark-shaperd autorate --iface wan0 --min-mbps 180 --base-mbps 320 --max-mbps 490 --ticks 20 --interval-ms 250 --json > "$OUT_DIR/ctrl_autorate.json"
wait "$P_AR" || true
/root/ark-shaperd detach --iface wan0 --json > "$OUT_DIR/ctrl_detach.json"
cat /proc/sys/kernel/tainted > "$OUT_DIR/tainted_after_ebpf.txt"

# Teardown Ethernet topology before optional coupled 4-TXQ PPPoE test
stop_bg_servers
ip netns del ns_lan 2>/dev/null || true
ip netns del ns_ont 2>/dev/null || true
ip netns del ns_wan 2>/dev/null || true
ip link del lan0 2>/dev/null || true
ip link del wan0 2>/dev/null || true

if [ "$HAS_PPPOE_4Q" = "1" ]; then
  echo "[pppoe-4q] Running coupled ark-shaper (l3_ppp + mq+fq) over Frente B 4-TXQ lockless pppoe-wan..."
  for pass in 1 2 3 4; do
    for mod in $(awk '/^(ppp|pptp|l2tp_ppp|slhc)/ {print $1}' /proc/modules); do
      rmmod "$mod" 2>/dev/null || true
    done
  done
  modprobe slhc 2>/dev/null || true
  insmod /root/ppp_generic_4q.ko tx_queues=4 fast_xmit=1
  modprobe pppox 2>/dev/null || true
  insmod /root/pppoe_4q.ko
  /root/ark_pppoe_pair --mode newlink --wan-if pppoe-wan --ac-ns ac --queues 4 --lcp-echo-ms 200 --daemon
  sleep 1

  # Add simulated 500 Mbps / 50 ms bloated ONT queue on underlying veth-wan!
  tc qdisc replace dev veth-wan root tbf rate 500mbit burst 64kb latency 50ms

  # Attach ark-shaper directly onto 4-TXQ pure-L3 pppoe-wan (overhead 40 = PPPoE 8 + Eth 32)
  /root/ark-shaperd attach --iface pppoe-wan --rate-mbps 500 --overhead 40 --target-ms 5 --max-ms 25 --bpf-obj /root/ark_shaper_tc.bpf.o --json > "$OUT_DIR/pppoe4q_attach.json"
  tc qdisc show dev pppoe-wan > "$OUT_DIR/pppoe4q_qdisc.txt"

  ip netns exec ac iperf3 -s -D
  ip netns exec ac /root/udp_probe60 server 9961 >/dev/null 2>&1 &
  UDP_SRV_PID=$!
  sleep 1

  iperf3 -c 10.200.1.2 -P 16 -t 7 -J > "$OUT_DIR/pppoe4q_iperf.json" 2>&1 &
  P_PP=$!
  sleep 1
  /root/udp_probe60 icmp 10.200.1.2 25 5 > "$OUT_DIR/pppoe4q_icmp.json" &
  P_PI=$!
  /root/udp_probe60 client 10.200.1.2 9961 5 > "$OUT_DIR/pppoe4q_udp60.json" &
  P_PU=$!
  wait "$P_PI"
  wait "$P_PU"
  wait "$P_PP" || true

  /root/ark-shaperd status --iface pppoe-wan --json > "$OUT_DIR/pppoe4q_status.json"
  tc -s qdisc show dev pppoe-wan > "$OUT_DIR/pppoe4q_qdisc_stats.txt"
  cat /sys/module/ppp_generic/parameters/fast_xmit_packets > "$OUT_DIR/pppoe4q_fast_pkts.txt" 2>/dev/null || true
  cat /sys/module/ppp_generic/parameters/slow_xmit_packets > "$OUT_DIR/pppoe4q_slow_pkts.txt" 2>/dev/null || true

  /root/ark-shaperd detach --iface pppoe-wan --json >/dev/null
  if [ -f /tmp/ark_pppoe_pair.pid ]; then
    kill "$(cat /tmp/ark_pppoe_pair.pid)" 2>/dev/null || true
  fi
  stop_bg_servers
  ip netns del ac 2>/dev/null || true
  ip link del veth-wan 2>/dev/null || true
fi

cat /proc/sys/kernel/tainted > "$OUT_DIR/tainted_post.txt"
dmesg | grep -iE 'BUG:|Oops|WARNING:|Call trace|panic' > "$OUT_DIR/dmesg_errors.txt" || true

tar -czf /tmp/ark_bench_raw.tar.gz -C /tmp ark_bench_raw
echo "[vm] Benchmark suite completed cleanly."
EOF

bash "${HARNESS}" scp_to "${VM_ID}" /tmp/ark_vm_bench_runner.sh /root/ark_vm_bench_runner.sh
bash "${HARNESS}" ssh "${VM_ID}" "chmod 0755 /root/ark_vm_bench_runner.sh && /root/ark_vm_bench_runner.sh ${REPS} ${HAS_PPPOE_4Q}"

RAW_EXTRACT="/tmp/ark_shaper_host_extract_$$"
rm -rf "${RAW_EXTRACT}"
mkdir -p "${RAW_EXTRACT}"
bash "${HARNESS}" scp_from "${VM_ID}" /tmp/ark_bench_raw.tar.gz "${RAW_EXTRACT}/ark_bench_raw.tar.gz"
tar -xzf "${RAW_EXTRACT}/ark_bench_raw.tar.gz" -C "${RAW_EXTRACT}"

/usr/bin/python3 - "${RAW_EXTRACT}/ark_bench_raw" "${RESULTS_DIR}/ark_shaper_benchmark.json" "${REPS}" <<'PY'
import json
import os
import statistics
import sys

raw_dir = sys.argv[1]
out_json = sys.argv[2]
reps = int(sys.argv[3])

def read_txt(name):
    p = os.path.join(raw_dir, name)
    return open(p).read().strip() if os.path.exists(p) else ""

def read_json(name):
    p = os.path.join(raw_dir, name)
    return json.loads(open(p).read()) if os.path.exists(p) else None

def parse_iperf_mbps(path):
    data = json.loads(open(path).read())
    end = data.get("end", {})
    bps = (
        end.get("sum_received", {}).get("bits_per_second")
        or end.get("sum_sent", {}).get("bits_per_second")
        or 0.0
    )
    retrans = end.get("sum_sent", {}).get("retransmits", 0)
    return float(bps) / 1e6, int(retrans)

def parse_proc_stat(pre_path, post_path):
    def load(p):
        out = {}
        for line in open(p):
            parts = line.split()
            if parts and parts[0].startswith("cpu"):
                out[parts[0]] = [int(x) for x in parts[1:9]]
        return out
    a, b = load(pre_path), load(post_path)
    # Aggregate across cpu0..cpu3 (4 vCPUs, 0..100% cluster scale and 0..400% core-sum scale)
    d = [b["cpu"][i] - a["cpu"][i] for i in range(8)]
    tot = sum(d) or 1
    # user=0, nice=1, system=2, idle=3, iowait=4, irq=5, softirq=6, steal=7
    busy = tot - d[3] - d[4]
    kernel_dp = d[2] + d[5] + d[6]
    softirq_only = d[6]
    ncores = sum(1 for k in a if k != "cpu") or 4
    cluster_busy_pct = 100.0 * busy / tot
    cores_busy_pct = cluster_busy_pct * ncores
    cluster_dp_pct = 100.0 * kernel_dp / tot
    cores_dp_pct = cluster_dp_pct * ncores
    per_core = []
    for c in range(ncores):
        k = f"cpu{c}"
        if k in a and k in b:
            cd = [b[k][i] - a[k][i] for i in range(8)]
            ct = sum(cd) or 1
            per_core.append(round(100.0 * (ct - cd[3] - cd[4]) / ct, 2))
    return {
        "cluster_busy_pct_100": round(cluster_busy_pct, 2),
        "sum_4vcpu_busy_pct_400": round(cores_busy_pct, 2),
        "cluster_kernel_datapath_pct_100": round(cluster_dp_pct, 2),
        "sum_4vcpu_kernel_datapath_pct_400": round(cores_dp_pct, 2),
        "cluster_softirq_pct_100": round(100.0 * softirq_only / tot, 2),
        "per_vcpu_busy_pct": per_core,
    }

def parse_softirqs(pre_path, post_path, dur_s=8.0):
    def load(p):
        out = {}
        for line in open(p):
            parts = line.replace(":", " ").split()
            if parts:
                out[parts[0]] = sum(int(x) for x in parts[1:])
        return out
    a, b = load(pre_path), load(post_path)
    res = {}
    for k in ("NET_TX", "NET_RX", "HRTIMER"):
        if k in a and k in b:
            res[f"{k.lower()}_per_s"] = round((b[k] - a[k]) / dur_s, 1)
    return res

modes = ["noqueue", "tbf_fq_codel", "sch_cake", "ark_shaper"]
matrix = {}

for mode in modes:
    runs = []
    for r in range(1, reps + 1):
        tag = f"{mode}_r{r}"
        mbps, retrans = parse_iperf_mbps(os.path.join(raw_dir, f"{tag}_iperf.json"))
        cpu = parse_proc_stat(
            os.path.join(raw_dir, f"{tag}_stat_pre.txt"),
            os.path.join(raw_dir, f"{tag}_stat_post.txt"),
        )
        sirq = parse_softirqs(
            os.path.join(raw_dir, f"{tag}_sirq_pre.txt"),
            os.path.join(raw_dir, f"{tag}_sirq_post.txt"),
            8.0,
        )
        icmp = read_json(f"{tag}_icmp.json")
        udp60 = read_json(f"{tag}_udp60.json")
        gbps = max(mbps / 1000.0, 0.001)
        run_obj = {
            "rep": r,
            "throughput_mbps": round(mbps, 2),
            "tcp_retransmits": retrans,
            "icmp_25hz": icmp,
            "udp_60hz": udp60,
            "cpu": cpu,
            "cpu_pct_per_gbps_cluster100": round(cpu["cluster_busy_pct_100"] / gbps, 2),
            "kernel_datapath_cpu_pct_per_gbps_cluster100": round(
                cpu["cluster_kernel_datapath_pct_100"] / gbps, 2
            ),
            "softirqs": sirq,
        }
        if mode == "ark_shaper":
            run_obj["ark_telemetry"] = read_json(f"{tag}_ark_status.json")
        runs.append(run_obj)

    mean_mbps = statistics.mean(x["throughput_mbps"] for x in runs)
    mean_gbps = max(mean_mbps / 1000.0, 0.001)
    mean_cpu = statistics.mean(x["cpu"]["cluster_busy_pct_100"] for x in runs)
    mean_dp_cpu = statistics.mean(x["cpu"]["cluster_kernel_datapath_pct_100"] for x in runs)
    matrix[mode] = {
        "summary": {
            "throughput_mbps": round(mean_mbps, 2),
            "tcp_retransmits_avg": round(statistics.mean(x["tcp_retransmits"] for x in runs), 1),
            "icmp_avg_ms": round(statistics.mean(x["icmp_25hz"]["avg_ms"] for x in runs), 3),
            "icmp_p95_ms": round(statistics.mean(x["icmp_25hz"]["p95_ms"] for x in runs), 3),
            "icmp_p99_ms": round(statistics.mean(x["icmp_25hz"]["p99_ms"] for x in runs), 3),
            "icmp_loss_pct": round(statistics.mean(x["icmp_25hz"]["loss_pct"] for x in runs), 3),
            "udp60_avg_ms": round(statistics.mean(x["udp_60hz"]["avg_ms"] for x in runs), 3),
            "udp60_p95_ms": round(statistics.mean(x["udp_60hz"]["p95_ms"] for x in runs), 3),
            "udp60_p99_ms": round(statistics.mean(x["udp_60hz"]["p99_ms"] for x in runs), 3),
            "udp60_loss_pct": round(statistics.mean(x["udp_60hz"]["loss_pct"] for x in runs), 3),
            "cpu_total_cluster_pct_100": round(mean_cpu, 2),
            "cpu_total_4vcpu_pct_400": round(mean_cpu * 4.0, 2),
            "cpu_kernel_datapath_cluster_pct_100": round(mean_dp_cpu, 2),
            "cpu_total_pct_per_gbps": round(mean_cpu / mean_gbps, 2),
            "cpu_kernel_datapath_pct_per_gbps": round(mean_dp_cpu / mean_gbps, 2),
            "net_tx_softirqs_per_s": round(
                statistics.mean(x["softirqs"].get("net_tx_per_s", 0.0) for x in runs), 1
            ),
            "hrtimer_softirqs_per_s": round(
                statistics.mean(x["softirqs"].get("hrtimer_per_s", 0.0) for x in runs), 1
            ),
        },
        "runs": runs,
    }

sr250_mbps, _ = parse_iperf_mbps(os.path.join(raw_dir, "ctrl_set_rate_250_iperf.json"))

pppoe4q_block = None
if os.path.exists(os.path.join(raw_dir, "pppoe4q_attach.json")):
    pp_mbps, pp_ret = parse_iperf_mbps(os.path.join(raw_dir, "pppoe4q_iperf.json"))
    pppoe4q_block = {
        "attach": read_json("pppoe4q_attach.json"),
        "throughput_mbps": round(pp_mbps, 2),
        "tcp_retransmits": pp_ret,
        "icmp_25hz": read_json("pppoe4q_icmp.json"),
        "udp_60hz": read_json("pppoe4q_udp60.json"),
        "status": read_json("pppoe4q_status.json"),
        "fast_xmit_packets": int(read_txt("pppoe4q_fast_pkts.txt") or "0"),
        "slow_xmit_packets": int(read_txt("pppoe4q_slow_pkts.txt") or "0"),
        "qdisc_layout": read_txt("pppoe4q_qdisc.txt"),
    }

report = {
    "environment": {
        "kernel": read_txt("uname.txt"),
        "vcpus": 4,
        "ram_mib": 1024,
        "vm_ssh_port": 22242,
        "simulated_bottleneck_mbps": 500,
        "simulated_ont_buffer_ms": 50,
        "parallel_tcp_streams": 16,
        "repetitions_per_mode": reps,
        "tainted_pre": int(read_txt("tainted_pre.txt") or "0"),
        "tainted_after_ark_shaper_ebpf": int(read_txt("tainted_after_ebpf.txt") or "0"),
        "tainted_post_after_oot_pppoe4q_ko": int(read_txt("tainted_post.txt") or "0"),
        "dmesg_errors": read_txt("dmesg_errors.txt"),
    },
    "artifacts": {
        "ark_shaperd_static_bytes": int(read_txt("ark_shaperd_bytes.txt") or "0"),
        "ark_shaperd_under_400kb_gate": int(read_txt("ark_shaperd_bytes.txt") or "0") < 409600,
        "ark_shaper_tc_bpf_o_bytes": int(read_txt("ark_bpf_obj_bytes.txt") or "0"),
        "bpf_verifier_proof": read_txt("ark_attach_verifier.txt"),
    },
    "idle_baseline": {
        "icmp_40hz": read_json("idle_icmp.json"),
        "udp_60hz": read_json("idle_udp60.json"),
    },
    "four_way_benchmark": matrix,
    "control_plane_validation": {
        "set_rate_step_250mbps": {
            "cmd_output": read_json("ctrl_set_rate_250.json"),
            "achieved_throughput_mbps": round(sr250_mbps, 2),
            "udp_60hz": read_json("ctrl_set_rate_250_udp60.json"),
            "status_after": read_json("ctrl_set_rate_250_status.json"),
            "restore_500mbps": read_json("ctrl_set_rate_500.json"),
        },
        "ecn_ce_marking_test": {
            "status": read_json("ctrl_ecn_status.json"),
        },
        "autorate_closed_loop": read_json("ctrl_autorate.json"),
        "detach": read_json("ctrl_detach.json"),
    },
    "coupled_pppoe_4q_frente_b": pppoe4q_block,
}

with open(out_json, "w") as f:
    json.dump(report, f, indent=2)

print("=== 4-WAY BENCHMARK SUMMARY (500 Mbps + 50 ms ONT, 16x TCP, mean of", reps, "reps) ===")
print(f"{'Mode':<15} {'Mbps':>8} {'ICMP avg/p95/p99':>22} {'UDP60 avg/p95/p99':>22} {'CPU%':>7} {'DP-CPU%':>8} {'DP%/Gbps':>9}")
for m in modes:
    s = matrix[m]["summary"]
    ic = f"{s['icmp_avg_ms']:.2f}/{s['icmp_p95_ms']:.2f}/{s['icmp_p99_ms']:.2f}"
    ud = f"{s['udp60_avg_ms']:.2f}/{s['udp60_p95_ms']:.2f}/{s['udp60_p99_ms']:.2f}"
    print(f"{m:<15} {s['throughput_mbps']:>8.2f} {ic:>22} {ud:>22} {s['cpu_total_cluster_pct_100']:>6.2f}% {s['cpu_kernel_datapath_cluster_pct_100']:>7.2f}% {s['cpu_kernel_datapath_pct_per_gbps']:>9.2f}")

if pppoe4q_block:
    print("\n=== COUPLED 4-TXQ LOCKLESS PPPoE + ARK-SHAPER (l3_ppp + mq+fq) ===")
    print(
        f"Throughput: {pppoe4q_block['throughput_mbps']:.2f} Mbps | "
        f"ICMP avg/p99: {pppoe4q_block['icmp_25hz']['avg_ms']:.2f}/{pppoe4q_block['icmp_25hz']['p99_ms']:.2f} ms | "
        f"UDP60 avg/p99: {pppoe4q_block['udp_60hz']['avg_ms']:.2f}/{pppoe4q_block['udp_60hz']['p99_ms']:.2f} ms | "
        f"fast_xmit={pppoe4q_block['fast_xmit_packets']} slow_xmit={pppoe4q_block['slow_xmit_packets']}"
    )
PY

rm -rf "${RAW_EXTRACT}"
echo "[done] Saved full JSON report to ${RESULTS_DIR}/ark_shaper_benchmark.json"
