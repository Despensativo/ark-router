#!/bin/sh
# /usr/lib/ark/fw4-upnp-resync.sh
# Sourced by fw4 run_includes() after start/reload/restart.
# Never call exit at top-level or source /lib/functions.sh (fw4 poisons config()).

ark_fw4_upnp_resync_hook() {
	local lease_f="/var/run/miniupnpd.leases" now_ts=0 lock_d="/tmp/ark_fw4_upnp_resync.lock" old_ts=0
	[ -x /etc/init.d/miniupnpd ] || return 0
	pidof miniupnpd >/dev/null 2>&1 || return 0
	command -v nft >/dev/null 2>&1 || return 0

	[ -s "$lease_f" ] || lease_f="/tmp/upnp.leases"
	[ -s "$lease_f" ] || return 0

	now_ts="$(date +%s 2>/dev/null || echo 0)"
	case "$now_ts" in ''|*[!0-9]*) now_ts=0 ;; esac
	awk -F: -v now="$now_ts" 'NF>=5 && ($5==0 || $5>now) {c++} END {exit !(c>0)}' "$lease_f" 2>/dev/null || return 0

	nft list chain inet fw4 upnp_prerouting 2>/dev/null | grep -q 'dnat' && return 0

	if [ -d "$lock_d" ] && [ -r "$lock_d/ts" ]; then
		read -r old_ts < "$lock_d/ts" 2>/dev/null || old_ts=0
		case "$old_ts" in ''|*[!0-9]*) old_ts=0 ;; esac
		if [ "$now_ts" -gt 0 ] && [ $((now_ts - old_ts)) -gt 20 ]; then
			rm -rf "$lock_d" 2>/dev/null || true
		fi
	fi

	if mkdir "$lock_d" 2>/dev/null; then
		printf '%s\n' "$now_ts" > "$lock_d/ts" 2>/dev/null || true
		(
			sleep 4
			rm -rf "$lock_d" 2>/dev/null || true
			if pidof miniupnpd >/dev/null 2>&1 && ! nft list chain inet fw4 upnp_prerouting 2>/dev/null | grep -q 'dnat'; then
				/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
			fi
		) </dev/null >/dev/null 2>&1 &
	fi
	return 0
}

ark_fw4_gaming_ports_resync_hook() {
	local nft_f="${ARK_ROOT:-}/tmp/ark_gaming_ports.nft" state_f="${ARK_ROOT:-}/tmp/ark_sqm_gaming_ports.state"
	[ -s "$nft_f" ] || return 0
	[ -f "$state_f" ] || return 0
	command -v nft >/dev/null 2>&1 || return 0
	nft list table inet fw4 >/dev/null 2>&1 || return 0
	nft list chain inet fw4 ark_gaming_ports 2>/dev/null | grep -q '0x000000a0' && return 0
	nft flush chain inet fw4 ark_gaming_ports 2>/dev/null || true
	nft delete chain inet fw4 ark_gaming_ports 2>/dev/null || true
	nft flush chain inet fw4 ark_gaming_forward 2>/dev/null || true
	nft delete chain inet fw4 ark_gaming_forward 2>/dev/null || true
	nft -f "$nft_f" 2>/dev/null || true
	return 0
}

ark_fw4_gaming_ports_resync_hook || true
ark_fw4_upnp_resync_hook || true
