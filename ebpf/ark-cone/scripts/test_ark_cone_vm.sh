#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# ARK Cone v1.0 — 10-Test Real-Packet & Security Verification Harness (VM port 22243)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
LAB_DIR="$(cd "${ROOT_DIR}/.." && pwd)"
HARNESS="${LAB_DIR}/vm-lab/vm_harness.sh"
SHAPER_DIR="${LAB_DIR}/02-ark-shaper-ebpf-rust"

VM_ID="cone"
VM_PORT="22243"

if [ ! -x "${ROOT_DIR}/build/ark-coned" ]; then
  bash "${SCRIPT_DIR}/build.sh"
fi

echo "[prep] Compiling static cone_vm_tests helper..."
docker run --rm \
  -v ark-kernel-work-vol:/work_ro:ro \
  -v "${ROOT_DIR}":/src \
  ark-lab-builder:local bash -lc '
    set -euo pipefail
    mkdir -p /src/build
    STAGING_DIR="/work_ro/openwrt-v25.12.7/staging_dir/target-aarch64_generic_musl" \
      /work_ro/openwrt-v25.12.7/staging_dir/toolchain-aarch64_generic_gcc-14.3.0_musl/bin/aarch64-openwrt-linux-musl-gcc \
      -O2 -static -s -Wall -Wextra -Werror \
      /src/scripts/cone_vm_tests.c -o /src/build/cone_vm_tests
  '

cleanup() {
  echo "[cleanup] Stopping VM '${VM_ID}' (port ${VM_PORT})..."
  bash "${HARNESS}" stop "${VM_ID}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

bash "${HARNESS}" stop "${VM_ID}" >/dev/null 2>&1 || true
bash "${HARNESS}" start "${VM_ID}" "${VM_PORT}"

echo "[upload] Deploying ark-coned, cone_vm_tests, and ark-shaperd..."
bash "${HARNESS}" scp_to "${VM_ID}" "${ROOT_DIR}/build/ark-coned" /root/ark-coned
bash "${HARNESS}" scp_to "${VM_ID}" "${ROOT_DIR}/build/cone_vm_tests" /root/cone_vm_tests
if [ -x "${SHAPER_DIR}/build/ark-shaperd" ]; then
  bash "${HARNESS}" scp_to "${VM_ID}" "${SHAPER_DIR}/build/ark-shaperd" /root/ark-shaperd
fi

cat > /tmp/ark_cone_vm_runner.sh <<'EOF'
#!/bin/sh
set -eu
chmod 0755 /root/ark-coned /root/cone_vm_tests
[ -f /root/ark-shaperd ] && chmod 0755 /root/ark-shaperd

PASS_CNT=0
pass() { PASS_CNT=$((PASS_CNT + 1)); echo "PASS [$PASS_CNT/10]: $1"; }
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "=== [0] Kernel & Verifier self-test ==="
uname -a
TAINT_PRE="$(cat /proc/sys/kernel/tainted)"
/root/ark-coned self-test

echo "=== [1] Setup 4-netns topology (lan1, lan2, cam, wan) ==="
/etc/init.d/firewall stop 2>/dev/null || true
nft flush ruleset 2>/dev/null || true
for ns in ns_lan1 ns_lan2 ns_cam ns_wan; do ip netns del "$ns" 2>/dev/null || true; done
ip link del br_lan 2>/dev/null || true
ip link del wan0 2>/dev/null || true

ip netns add ns_lan1
ip netns add ns_lan2
ip netns add ns_cam
ip netns add ns_wan

ip link add br_lan type bridge
ip addr add 10.200.1.1/24 dev br_lan
ip link set br_lan up

for n in lan1 lan2 cam; do
  ip link add "v_${n}" type veth peer name "c_${n}"
  ip link set "v_${n}" master br_lan
  ip link set "v_${n}" up
  ip link set "c_${n}" netns "ns_${n}"
done

ip netns exec ns_lan1 sh -c 'ip addr add 10.200.1.2/24 dev c_lan1; ip link set c_lan1 up; ip link set lo up; ip route add default via 10.200.1.1; ethtool -K c_lan1 tx off rx off tso off gso off 2>/dev/null || true'
ip netns exec ns_lan2 sh -c 'ip addr add 10.200.1.3/24 dev c_lan2; ip link set c_lan2 up; ip link set lo up; ip route add default via 10.200.1.1; ethtool -K c_lan2 tx off rx off tso off gso off 2>/dev/null || true'
ip netns exec ns_cam  sh -c 'ip addr add 10.200.1.220/24 dev c_cam; ip link set c_cam up; ip link set lo up; ip route add default via 10.200.1.1; ethtool -K c_cam tx off rx off tso off gso off 2>/dev/null || true'

# MTU 1492 simulates PPPoE payload ceiling for fragmentation test
ip link add wan0 mtu 1492 type veth peer name srv0 mtu 1492
ip addr add 198.51.100.1/24 dev wan0
ip link set wan0 up
ethtool -K wan0 tx off rx off tso off gso off 2>/dev/null || true

ip link set srv0 netns ns_wan
ip netns exec ns_wan sh -c '
  ip link set lo up
  ip link set srv0 up
  ethtool -K srv0 tx off rx off tso off gso off 2>/dev/null || true
  ip addr add 198.51.100.10/24 dev srv0
  ip addr add 203.0.113.20/32 dev lo
  ip addr add 203.0.113.55/32 dev lo
  ip addr add 192.0.2.99/32 dev lo
  ip route add default via 198.51.100.1
  ip route add 10.200.1.0/24 via 198.51.100.1 dev srv0
'
ip route add 203.0.113.0/24 via 198.51.100.10 dev wan0
ip route add 192.0.2.0/24 via 198.51.100.10 dev wan0

sysctl -q -w net.ipv4.ip_forward=1
sysctl -q -w net.ipv4.conf.all.rp_filter=0
sysctl -q -w net.ipv4.conf.default.rp_filter=0
sysctl -q -w net.ipv4.conf.wan0.rp_filter=0

cat > /tmp/test_cone.nft <<'NFTEOF'
table inet fw4 {
  chain input {
    type filter hook input priority filter; policy drop;
    ct state established,related accept
    iifname "lo" accept
    iifname "br_lan" accept
  }
  chain forward {
    type filter hook forward priority filter; policy drop;
    ct state established,related accept
    iifname "br_lan" oifname "wan0" accept
    iifname "wan0" meta l4proto udp ip daddr 10.200.1.220 ct status != dnat drop
    iifname "wan0" meta l4proto udp udp dport { 53, 67, 68, 123, 137-139, 161, 162, 500, 554, 1900, 3702, 4500, 5353, 37777 } ct status != dnat drop
    iifname "wan0" meta l4proto udp ip daddr 10.200.1.0/24 accept
  }
  chain prerouting_nat {
    type nat hook prerouting priority dstnat; policy accept;
    iifname "wan0" udp dport 34602 dnat ip to 10.200.1.2:34602
  }
  chain postrouting_nat {
    type nat hook postrouting priority srcnat; policy accept;
    oifname "wan0" ip saddr 10.200.1.220 masquerade
    oifname "wan0" meta l4proto udp udp sport { 53, 67, 68, 123, 137-139, 161, 162, 500, 554, 1900, 3702, 4500, 5353, 37777 } masquerade
    oifname "wan0" meta l4proto udp udp dport { 53, 67, 68, 123, 137-139, 161, 162, 500, 554, 1900, 3702, 4500, 5353, 37777 } masquerade
    oifname "wan0" meta l4proto udp ip saddr 10.200.1.0/24 accept
    oifname "wan0" masquerade
  }
}
NFTEOF
nft -f /tmp/test_cone.nft

: > /tmp/test_upnp.leases

# Attach ark-shaperd FIRST so TCX_EGRESS order is ark_shaper_tc -> ark_cone_egress
if [ -x /root/ark-shaperd ]; then
  /root/ark-shaperd attach --iface wan0 --rate-mbps 500 --overhead 14 >/tmp/shaper_attach.json
  echo "coupled shaper: $(cat /tmp/shaper_attach.json)"
fi

/root/ark-coned daemon \
  --iface wan0 \
  --lan-cidr 10.200.1.0/24 \
  --lease-file /tmp/test_upnp.leases \
  --udp-ttl 120 \
  --anti-sweep 1 \
  --sweep-threshold 6 \
  --sweep-window 10 \
  --sweep-ban 60 \
  >/tmp/ark_coned.log 2>&1 &
CONED_PID=$!
sleep 2
kill -0 "$CONED_PID" || { cat /tmp/ark_coned.log; fail "ark-coned died"; }

# --- TEST 1: 1:1 Port Preservation & EIM ---
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3478 2000 A >/tmp/t1a.out &
P_A=$!
ip netns exec ns_wan /root/cone_vm_tests echo_once 203.0.113.20 9000 2000 B >/tmp/t1b.out &
P_B=$!
sleep 1
R1A="$(ip netns exec ns_lan1 /root/cone_vm_tests send_wait 10.200.1.2 3074 198.51.100.10 3478 HELLO_A 1500)"
R1B="$(ip netns exec ns_lan1 /root/cone_vm_tests send_wait 10.200.1.2 3074 203.0.113.20 9000 HELLO_B 1500)"
wait "$P_A" "$P_B"
echo "$R1A" | grep -q "A:198.51.100.1:3074" || fail "T1A expected 198.51.100.1:3074, got: $R1A"
echo "$R1B" | grep -q "B:198.51.100.1:3074" || fail "T1B expected 198.51.100.1:3074, got: $R1B"
pass "1:1 Port Preservation & EIM (3074 -> 198.51.100.1:3074 on both servers)"

# --- TEST 2: True Full Cone EIF (Uncontacted Stranger Peer C) ---
ip netns exec ns_lan1 /root/cone_vm_tests echo_once 10.200.1.2 3074 2000 LAN1 >/tmp/t2_lan.out &
P_L=$!
sleep 1
R2="$(ip netns exec ns_wan /root/cone_vm_tests send_wait 203.0.113.55 44444 198.51.100.1 3074 STRANGER 1500)"
wait "$P_L"
echo "$R2" | grep -q "from=198.51.100.1:3074" || fail "T2 reply src mismatch: $R2"
grep -q "from=203.0.113.55:44444" /tmp/t2_lan.out || fail "T2 lan rx mismatch: $(cat /tmp/t2_lan.out)"
pass "True Full Cone EIF (uncontacted 203.0.113.55 -> :3074 delivered & replied)"

# --- TEST 3: Multi-Console 3074 Collision ---
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3479 2000 C2 >/tmp/t3.out &
P_C2=$!
sleep 1
R3="$(ip netns exec ns_lan2 /root/cone_vm_tests send_wait 10.200.1.3 3074 198.51.100.10 3479 CONSOLE2 1500)"
wait "$P_C2"
C2_EXT="$(echo "$R3" | sed -n 's/.*C2:198.51.100.1:\([0-9]*\).*/\1/p')"
[ -n "$C2_EXT" ] && [ "$C2_EXT" != "3074" ] || fail "T3 Console 2 collided or failed: $R3"
# Verify EIF on Console 2's remapped port
ip netns exec ns_lan2 /root/cone_vm_tests echo_once 10.200.1.3 3074 2000 LAN2 >/tmp/t3_eif.out &
P_L2=$!
sleep 1
R3E="$(ip netns exec ns_wan /root/cone_vm_tests send_wait 203.0.113.55 44445 198.51.100.1 "$C2_EXT" TO_C2 1500)"
wait "$P_L2"
echo "$R3E" | grep -q "from=198.51.100.1:${C2_EXT}" || fail "T3 EIF failed: $R3E"
pass "Multi-Console 3074 Collision (C1=3074, C2=${C2_EXT}, both EIM+EIF)"

# --- TEST 4: WhatsApp / Discord High Range (50000-65535) ---
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3480 2000 WA >/tmp/t4a.out &
PA=$!
ip netns exec ns_wan /root/cone_vm_tests echo_once 203.0.113.20 9001 2000 DC >/tmp/t4b.out &
PB=$!
sleep 1
R4A="$(ip netns exec ns_lan1 /root/cone_vm_tests send_wait 10.200.1.2 54321 198.51.100.10 3480 WHATSAPP 1500)"
R4B="$(ip netns exec ns_lan1 /root/cone_vm_tests send_wait 10.200.1.2 64800 203.0.113.20 9001 DISCORD 1500)"
wait "$PA" "$PB"
echo "$R4A" | grep -q "WA:198.51.100.1:54321" || fail "T4A failed: $R4A"
echo "$R4B" | grep -q "DC:198.51.100.1:64800" || fail "T4B failed: $R4B"
pass "WhatsApp/Discord High Range 1:1 Preservation (54321, 64800)"

# --- TEST 5: Live Dynamic miniupnpd.leases Coexistence (UDP 34602 fix!) ---
NOW_EPOCH="$(date +%s)"
EXP_EPOCH="$((NOW_EPOCH + 3600))"
echo "UDP:34602:10.200.1.2:34602:${EXP_EPOCH}:NAT-PMP 34602 UDP" > /tmp/test_upnp.leases
sleep 2
# Passive inbound BEFORE any outbound from 10.200.1.2:34602
ip netns exec ns_lan1 /root/cone_vm_tests echo_once 10.200.1.2 34602 2000 UPNP_LAN1 >/tmp/t5.out &
PU=$!
sleep 1
R5="$(ip netns exec ns_wan /root/cone_vm_tests send_wait 203.0.113.55 44446 198.51.100.1 34602 PASSIVE_UPNP 1500)"
wait "$PU"
echo "$R5" | grep -q "UPNP_LAN1" || fail "T5 passive UPnP reply failed: $R5"
# Console 2 trying to use 34602 must be deflected away from 34602
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3481 2000 DEF >/tmp/t5d.out &
PD=$!
sleep 1
R5D="$(ip netns exec ns_lan2 /root/cone_vm_tests send_wait 10.200.1.3 34602 198.51.100.10 3481 LAN2_TRY 1500)"
wait "$PD"
D_EXT="$(echo "$R5D" | sed -n 's/.*DEF:198.51.100.1:\([0-9]*\).*/\1/p')"
[ -n "$D_EXT" ] && [ "$D_EXT" != "34602" ] || fail "T5 deflection failed: $R5D"
pass "Live Dynamic miniupnpd.leases Coexistence (UDP 34602 passive delivered, LAN2 deflected -> ${D_EXT})"

# --- TEST 6: Router Local Ephemeral Socket Isolation ---
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3482 2000 RTR >/tmp/t6.out &
PR=$!
sleep 1
R6="$(/root/cone_vm_tests send_wait 198.51.100.1 41234 198.51.100.10 3482 ROUTER_DNS 1500)"
wait "$PR"
echo "$R6" | grep -q "RTR:198.51.100.1:41234" || fail "T6 router self-NAT broken: $R6"
# Stranger probing router port 41234 must be blocked by fw4 input drop
/root/cone_vm_tests recv_only 198.51.100.1 41234 700 >/tmp/t6_str.out &
PS=$!
sleep 1
ip netns exec ns_wan /root/cone_vm_tests send_wait 203.0.113.55 44447 198.51.100.1 41234 PROBE_RTR 300 >/dev/null 2>&1 || true
if wait "$PS"; then fail "T6 stranger reached router socket 41234!"; fi
pass "Router Local Ephemeral Socket Isolation (41234 no self-SNAT, stranger blocked)"

# --- TEST 7: Camera/IoT IP Exclusion & Sensitive Port (3702 ONVIF) Protection ---
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3483 2000 CAM >/tmp/t7c.out &
PC=$!
ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3484 2000 ONV >/tmp/t7o.out &
PO=$!
sleep 1
R7C="$(ip netns exec ns_cam /root/cone_vm_tests send_wait 10.200.1.220 8000 198.51.100.10 3483 CAM_CLOUD 1500)"
R7O="$(ip netns exec ns_lan1 /root/cone_vm_tests send_wait 10.200.1.2 3702 198.51.100.10 3484 ONVIF_OUT 1500)"
wait "$PC" "$PO"
CAM_EXT="$(echo "$R7C" | sed -n 's/.*CAM:198.51.100.1:\([0-9]*\).*/\1/p')"
ONV_EXT="$(echo "$R7O" | sed -n 's/.*ONV:198.51.100.1:\([0-9]*\).*/\1/p')"
[ -n "$CAM_EXT" ] && [ -n "$ONV_EXT" ] || fail "T7 outbound cloud failed: $R7C / $R7O"
# Uncontacted stranger MUST NOT reach excluded camera or sensitive port 3702
ip netns exec ns_cam /root/cone_vm_tests recv_only 10.200.1.220 8000 600 >/tmp/t7cs.out &
PCS=$!
ip netns exec ns_lan1 /root/cone_vm_tests recv_only 10.200.1.2 3702 600 >/tmp/t7os.out &
POS=$!
sleep 1
ip netns exec ns_wan /root/cone_vm_tests raw_udp 203.0.113.55 44448 198.51.100.1 "$CAM_EXT" HI_CAM 0
ip netns exec ns_wan /root/cone_vm_tests raw_udp 203.0.113.55 44449 198.51.100.1 "$ONV_EXT" HI_ONV 0
if wait "$PCS"; then fail "T7 stranger breached excluded Camera IP!"; fi
if wait "$POS"; then fail "T7 stranger breached sensitive port 3702!"; fi
pass "Camera/IoT IP Exclusion & Sensitive Port (3702 ONVIF) Restricted NAT"

# --- TEST 8: Anti-Port-Sweep Reverse-Scan Shield + Outbound Whitelist ---
# Scanner 192.0.2.99 hits 6 distinct closed ports (40001..40006), then probes open 3074
ip netns exec ns_wan /root/cone_vm_tests sweep 192.0.2.99 198.51.100.1 40001 6
ip netns exec ns_lan1 /root/cone_vm_tests recv_only 10.200.1.2 3074 600 >/tmp/t8_scan.out &
PSCAN=$!
sleep 1
ip netns exec ns_wan /root/cone_vm_tests raw_udp 192.0.2.99 45555 198.51.100.1 3074 EVIL_PROBE 0
if wait "$PSCAN"; then fail "T8 quarantined scanner reached open port 3074!"; fi
# Whitelisted Server A (198.51.100.10) hits 10 closed ports, MUST STILL reach 3074!
ip netns exec ns_wan /root/cone_vm_tests sweep 198.51.100.10 198.51.100.1 41001 10
ip netns exec ns_lan1 /root/cone_vm_tests echo_once 10.200.1.2 3074 1500 WL_OK >/tmp/t8_wl.out &
PWL=$!
sleep 1
R8WL="$(ip netns exec ns_wan /root/cone_vm_tests send_wait 198.51.100.10 45556 198.51.100.1 3074 LEGIT_PEER 1200)"
wait "$PWL"
echo "$R8WL" | grep -q "WL_OK" || fail "T8 whitelisted server was wrongly quarantined: $R8WL"
pass "Anti-Port-Sweep Shield (scanner blocked on 3074, contacted Server A whitelisted)"

# --- TEST 9: Direct-to-LAN Wire Spoofing Drop ---
ip netns exec ns_lan1 /root/cone_vm_tests recv_only 10.200.1.2 3074 600 >/tmp/t9.out &
P9=$!
sleep 1
ip netns exec ns_wan /root/cone_vm_tests raw_udp 203.0.113.55 44450 10.200.1.2 3074 SPOOF 0
if wait "$P9"; then fail "T9 direct-to-LAN spoof reached LAN1!"; fi
pass "Direct-to-LAN Wire Spoofing Dropped at TCX_INGRESS"

# --- TEST 10: Checksum=0, Fragmented 1900B UDP (MTU 1492), Coupled Shaper & tainted=0 ---
ip netns exec ns_lan1 /root/cone_vm_tests recv_only 10.200.1.2 3074 1500 >/tmp/t10z.out &
P10Z=$!
sleep 1
ip netns exec ns_wan /root/cone_vm_tests raw_udp 203.0.113.55 44451 198.51.100.1 3074 ZERO_CSUM 1
wait "$P10Z" || fail "T10 zero-checksum UDP dropped!"

ip netns exec ns_wan /root/cone_vm_tests echo_once 198.51.100.10 3485 2000 FRAG_OK >/tmp/t10f.out &
P10F=$!
sleep 1
R10F="$(ip netns exec ns_lan1 /root/cone_vm_tests send_big 10.200.1.2 3074 198.51.100.10 3485 1900 1500)"
wait "$P10F"
echo "$R10F" | grep -q "FRAG_OK:198.51.100.1:3074" || fail "T10 frag failed: $R10F"

STATUS_JSON="$(/root/ark-coned status --iface wan0 --json)"
echo "final_status=${STATUS_JSON}"
echo "$STATUS_JSON" | grep -q '"scanner_quarantines":[1-9]' || fail "scanner_quarantines == 0"
echo "$STATUS_JSON" | grep -q '"scanner_drops":[1-9]' || fail "scanner_drops == 0"
echo "$STATUS_JSON" | grep -q '"spoof_drops":[1-9]' || fail "spoof_drops == 0"
echo "$STATUS_JSON" | grep -q '"csum_zero_pkts":[1-9]' || fail "csum_zero_pkts == 0"
echo "$STATUS_JSON" | grep -q '"frag_pkts":[1-9]' || fail "frag_pkts == 0"

TAINT_POST="$(cat /proc/sys/kernel/tainted)"
[ "$TAINT_POST" = "$TAINT_PRE" ] || fail "kernel tainted changed: ${TAINT_PRE} -> ${TAINT_POST}"
pass "RFC768 csum=0, 1900B fragmented UDP (MTU 1492), coupled Shaper+Cone, tainted=${TAINT_POST}"

# Clean shutdown
/root/ark-coned detach --iface wan0 >/dev/null
kill "$CONED_PID" 2>/dev/null || true
if [ -x /root/ark-shaperd ]; then
  /root/ark-shaperd detach --iface wan0 >/dev/null 2>&1 || true
fi
echo "=== ALL ${PASS_CNT}/10 ARK CONE VM TESTS PASSED ==="
EOF

bash "${HARNESS}" ssh "${VM_ID}" "sh -s" < /tmp/ark_cone_vm_runner.sh
