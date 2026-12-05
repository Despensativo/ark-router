#!/bin/sh
# /usr/lib/ark/fw3-resync.sh
# Firewall3 (iptables/ip6tables) reload hook for OpenWrt 19.07-21.02 / QSDK.
# Re-applies active ARK Gaming Ports, MAC Priority CONNMARK, and Hybrid Flow Offload chains.

[ -x /sbin/fw4 ] && exit 0
command -v fw4 >/dev/null 2>&1 && exit 0
command -v iptables >/dev/null 2>&1 || exit 0

_ark_fw3_resync_run() {
	local f
	for f in /tmp/ark_gaming_ports_fw3.sh /tmp/ark-prio-devices-fw3.sh /tmp/ark-hybrid-offload-fw3.sh; do
		if [ -s "$f" ]; then
			/bin/sh "$f" >/dev/null 2>&1 || true
		fi
	done
	return 0
}

_ark_fw3_resync_run || true
