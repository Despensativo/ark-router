#!/bin/sh
# /usr/lib/ark/fw3-resync.sh
# Firewall3 (iptables/ip6tables) reload hook for OpenWrt 19.07-21.02 / QSDK.
# Re-applies active ARK Gaming Ports, MAC Priority CONNMARK, and Hybrid Flow Offload chains.

[ -x /sbin/fw4 ] && exit 0
command -v fw4 >/dev/null 2>&1 && exit 0
command -v iptables >/dev/null 2>&1 || exit 0

_ark_fw3_safe_file() {
	local f="$1" mode
	[ -f "$f" ] && [ ! -L "$f" ] && [ -O "$f" ] && [ -s "$f" ] || return 1
	mode="$(ls -ld "$f" 2>/dev/null | awk '{print $1}')"
	case "$mode" in
		-????w????*|-???????w?*) return 1 ;;
		-*) return 0 ;;
		*) return 1 ;;
	esac
}

_ark_fw3_resync_run() {
	local fw_dir f
	if [ -n "${ARK_ROOT:-}" ]; then
		fw_dir="${ARK_ROOT}/tmp"
	else
		fw_dir="/var/run/ark-fw"
	fi
	[ -d "$fw_dir" ] && [ ! -L "$fw_dir" ] && [ -O "$fw_dir" ] || return 0
	for f in "$fw_dir/ark-dscp-fw3.sh" "$fw_dir/ark_gaming_ports_fw3.sh" "$fw_dir/ark-prio-devices-fw3.sh" "$fw_dir/ark-hybrid-offload-fw3.sh"; do
		if _ark_fw3_safe_file "$f"; then
			/bin/sh "$f" >/dev/null 2>&1 || true
		fi
	done
	return 0
}

_ark_fw3_resync_run || true
