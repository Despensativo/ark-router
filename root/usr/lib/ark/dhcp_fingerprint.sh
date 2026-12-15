#!/bin/sh
# /usr/lib/ark/dhcp_fingerprint.sh - ARK Router DHCP Passive Fingerprint Hook
# Sourced by /usr/lib/dnsmasq/dhcp-script.sh on lease creation, update and expiration.
# NEVER call `exit` at top-level or inside helpers: this file is sourced via `.`
# before OpenWrt runs `ubus call hotplug.{dhcp,neigh,tftp}`.
# Strict POSIX BusyBox ash compliant.

_ark_dhcp_fp_run() {
	local action mac ip hostname clean_mac lower_mac rest tail ch fp_dir target_file legacy_file tmp_file vendor_class opt55 client_id ts
	action="$1"
	mac="$2"
	ip="$3"
	hostname="$4"

	# Strict MAC validation + UPPERCASE/lowercase normalization via pure POSIX shell builtins
	# (WIF-09 + OpenWrt 25.12 dnsmasq ujail: avoids external `tr`, zero subshell forks)
	case "$mac" in
		[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f])
			rest="$mac"
			clean_mac=""
			lower_mac=""
			while [ -n "$rest" ]; do
				tail="${rest#?}"
				ch="${rest%"$tail"}"
				rest="$tail"
				case "$ch" in
					a|A) clean_mac="${clean_mac}A"; lower_mac="${lower_mac}a" ;;
					b|B) clean_mac="${clean_mac}B"; lower_mac="${lower_mac}b" ;;
					c|C) clean_mac="${clean_mac}C"; lower_mac="${lower_mac}c" ;;
					d|D) clean_mac="${clean_mac}D"; lower_mac="${lower_mac}d" ;;
					e|E) clean_mac="${clean_mac}E"; lower_mac="${lower_mac}e" ;;
					f|F) clean_mac="${clean_mac}F"; lower_mac="${lower_mac}f" ;;
					*)   clean_mac="${clean_mac}${ch}"; lower_mac="${lower_mac}${ch}" ;;
				esac
			done
			;;
		*)
			return 0
			;;
	esac

	fp_dir="${ARK_FP_DIR:-/tmp/ark_fp}"

	case "$action" in
		del)
			if [ -d "$fp_dir" ] && [ ! -L "$fp_dir" ]; then
				target_file="${fp_dir}/${clean_mac}"
				[ ! -L "$target_file" ] && rm -f "$target_file" 2>/dev/null || true
				if [ "$lower_mac" != "$clean_mac" ]; then
					legacy_file="${fp_dir}/${lower_mac}"
					[ ! -L "$legacy_file" ] && rm -f "$legacy_file" 2>/dev/null || true
				fi
			fi
			rm -f /tmp/ark-fp-cache.ts /tmp/ark-stations-cache.ts 2>/dev/null || true
			return 0
			;;
		add|old)
			[ -L "$fp_dir" ] && return 0
			[ -d "$fp_dir" ] || mkdir -p "$fp_dir" 2>/dev/null || return 0
			[ -w "$fp_dir" ] || return 0
			target_file="${fp_dir}/${clean_mac}"
			[ -L "$target_file" ] && return 0
			if [ "$lower_mac" != "$clean_mac" ]; then
				legacy_file="${fp_dir}/${lower_mac}"
				[ ! -L "$legacy_file" ] && rm -f "$legacy_file" 2>/dev/null || true
			fi
			tmp_file="${target_file}.tmp.$$"
			[ -L "$tmp_file" ] && return 0

			vendor_class="${DNSMASQ_VENDOR_CLASS:-}"
			opt55="${DNSMASQ_REQUESTED_OPTIONS:-}"
			client_id="${DNSMASQ_CLIENT_ID:-}"
			ts="$(date +%s 2>/dev/null || echo 0)"

			{
				printf 'mac=%s\n' "$clean_mac"
				printf 'ip=%s\n' "$ip"
				printf 'hostname=%s\n' "$hostname"
				printf 'vendor_class=%s\n' "$vendor_class"
				printf 'opt55=%s\n' "$opt55"
				printf 'client_id=%s\n' "$client_id"
				printf 'ts=%s\n' "$ts"
			} > "$tmp_file" 2>/dev/null && mv -f "$tmp_file" "$target_file" 2>/dev/null || rm -f "$tmp_file" 2>/dev/null
			rm -f /tmp/ark-fp-cache.ts /tmp/ark-stations-cache.ts 2>/dev/null || true
			;;
	esac
	return 0
}

_ark_dhcp_fp_run "$@"
