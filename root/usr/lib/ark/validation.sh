#!/bin/sh
# /usr/lib/ark/validation.sh - ARK Router Input & Syntax Validation Library
# Strict POSIX BusyBox ash compliant validation for networking, IPs, MACs and rates.

[ -z "${_ARK_VALIDATION_SH_LOADED:-}" ] || return 0
_ARK_VALIDATION_SH_LOADED=1

_ARK_VAL_LF='
'
_ARK_VAL_CR="$(printf '\r')"

_ark_val_no_crlf() {
	case "$1" in
		*"$_ARK_VAL_LF"*|*"$_ARK_VAL_CR"*) return 1 ;;
	esac
	return 0
}

valid_mac() {
	_ark_val_no_crlf "$1" || return 1
	printf '%s\n' "$1" | awk 'NR>1 { ok=0; exit 1 } /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/ { ok=1 } END { exit (ok ? 0 : 1) }'
}

valid_mac_anycase() {
	_ark_val_no_crlf "$1" || return 1
	printf '%s\n' "$1" | awk 'NR>1 { ok=0; exit 1 } /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/ { ok=1 } END { exit (ok ? 0 : 1) }'
}

device_suffix() {
	printf '%s' "$1" | tr -d ':' | tr 'A-F' 'a-f'
}

valid_ipv4() {
	_ark_val_no_crlf "$1" || return 1
	[ -n "$1" ] || return 1
	printf '%s\n' "$1" | awk -F. '
		BEGIN { ok = 0 }
		NR > 1 { ok = 0; exit 1 }
		NF == 4 {
			for (i = 1; i <= 4; i++) {
				if ($i !~ /^[0-9]+$/) exit 1
				if (length($i) > 1 && substr($i, 1, 1) == "0") exit 1
				if ($i + 0 < 0 || $i + 0 > 255) exit 1
			}
			ok = 1
		}
		END { exit (ok ? 0 : 1) }
	'
}

valid_ipv6() {
	_ark_val_no_crlf "$1" || return 1
	[ -n "$1" ] || return 1
	printf '%s\n' "$1" | awk '
		BEGIN { ok = 0 }
		function is_hex(g) { return g ~ /^[0-9A-Fa-f]{1,4}$/ }
		function is_v4(s,  a, n, i) {
			n = split(s, a, ".")
			if (n != 4) return 0
			for (i = 1; i <= 4; i++) {
				if (a[i] !~ /^[0-9]+$/) return 0
				if (length(a[i]) > 1 && substr(a[i], 1, 1) == "0") return 0
				if (a[i] + 0 < 0 || a[i] + 0 > 255) return 0
			}
			return 1
		}
		NR > 1 { ok = 0; exit 1 }
		{
			s = $0
			if (s == "" || index(s, ":::") > 0) exit 1
			c = index(s, "::")
			if (c > 0) {
				left = substr(s, 1, c - 1)
				right = substr(s, c + 2)
				if (index(right, "::") > 0) exit 1
				if (left != "" && (substr(left, 1, 1) == ":" || substr(left, length(left), 1) == ":")) exit 1
				if (right != "" && (substr(right, 1, 1) == ":" || substr(right, length(right), 1) == ":")) exit 1
				nl = (left == "") ? 0 : split(left, la, ":")
				nr = (right == "") ? 0 : split(right, ra, ":")
				for (i = 1; i <= nl; i++) if (!is_hex(la[i])) exit 1
				total = nl
				for (i = 1; i <= nr; i++) {
					if (i == nr && index(ra[i], ".") > 0) {
						if (!is_v4(ra[i])) exit 1
						total += 2
					} else {
						if (!is_hex(ra[i])) exit 1
						total += 1
					}
				}
				if (total > 7) exit 1
				ok = 1
			} else {
				if (substr(s, 1, 1) == ":" || substr(s, length(s), 1) == ":") exit 1
				n = split(s, a, ":")
				total = 0
				for (i = 1; i <= n; i++) {
					if (i == n && index(a[i], ".") > 0) {
						if (!is_v4(a[i])) exit 1
						total += 2
					} else {
						if (!is_hex(a[i])) exit 1
						total += 1
					}
				}
				if (total != 8) exit 1
				ok = 1
			}
		}
		END { exit (ok ? 0 : 1) }
	'
}

valid_ip() {
	valid_ipv4 "$1" || valid_ipv6 "$1"
}

ipv4_prefix24() {
	printf '%s\n' "$1" | awk -F. 'NF == 4 { printf "%s.%s.%s", $1, $2, $3 }'
}

ipv4_host() {
	printf '%s\n' "$1" | awk -F. 'NF == 4 { print $4 }'
}

valid_lan_dhcp_range() {
	local router_ip netmask start_ip end_ip router_prefix start_prefix end_prefix router_host start_host end_host
	router_ip="$1"; netmask="$2"; start_ip="$3"; end_ip="$4"
	valid_ipv4 "$router_ip" && valid_ipv4 "$netmask" && valid_ipv4 "$start_ip" && valid_ipv4 "$end_ip" || return 1
	[ "$netmask" = 255.255.255.0 ] || return 1
	router_prefix="$(ipv4_prefix24 "$router_ip")"; start_prefix="$(ipv4_prefix24 "$start_ip")"; end_prefix="$(ipv4_prefix24 "$end_ip")"
	[ "$router_prefix" = "$start_prefix" ] && [ "$router_prefix" = "$end_prefix" ] || return 1
	router_host="$(ipv4_host "$router_ip")"; start_host="$(ipv4_host "$start_ip")"; end_host="$(ipv4_host "$end_ip")"
	[ "$router_host" -ge 1 ] && [ "$router_host" -le 254 ] || return 1
	[ "$start_host" -ge 2 ] && [ "$start_host" -le 254 ] || return 1
	[ "$end_host" -ge 2 ] && [ "$end_host" -le 254 ] || return 1
	[ "$start_host" -le "$end_host" ] || return 1
	[ "$router_host" -lt "$start_host" ] || [ "$router_host" -gt "$end_host" ] || return 1
	return 0
}

lan_dhcp_dns_values() {
	local opt
	for opt in $(uci -q get dhcp.lan.dhcp_option 2>/dev/null); do
		case "$opt" in
			6,*) printf '%s\n' "$opt" | cut -d, -f2- | tr ',' '\n' ;;
		esac
	done
}

validate_dns_list() {
	local count server
	count=0
	for server in $1; do
		valid_ipv4 "$server" || return 1
		count=$((count + 1))
		[ "$count" -le 3 ] || return 1
	done
	return 0
}

valid_plain() {
	local value max
	value="$1"; max="$2"
	[ "${#value}" -le "$max" ] || return 1
	_ark_val_no_crlf "$value" || return 1
	! printf '%s' "$value" | grep -q '[[:cntrl:]]'
}

valid_cidr4_or_ipv4() {
	local val ip mask
	val="$1"
	_ark_val_no_crlf "$val" || return 1
	case "$val" in
		*/*/*) return 1 ;;
		*/*)
			ip="${val%/*}"
			mask="${val#*/}"
			valid_ipv4 "$ip" && valid_uint_range "$mask" 1 32
			;;
		*)
			valid_ipv4 "$val"
			;;
	esac
}

valid_cidr6_or_ipv6() {
	local val ip mask
	val="$1"
	_ark_val_no_crlf "$val" || return 1
	case "$val" in
		*/*/*) return 1 ;;
		*/*)
			ip="${val%/*}"
			mask="${val#*/}"
			valid_ipv6 "$ip" && valid_uint_range "$mask" 1 128
			;;
		*)
			valid_ipv6 "$val"
			;;
	esac
}

valid_wifi_password() {
	local length
	length="${#1}"
	[ "$length" -ge 8 ] && [ "$length" -le 63 ] && valid_plain "$1" 63
}

valid_ssid() {
	local length
	length="${#1}"
	[ "$length" -ge 1 ] && [ "$length" -le 32 ] && valid_plain "$1" 32
}

valid_uint_range() {
	_ark_val_no_crlf "$1" || return 1
	case "$1" in
		''|*[!0-9]*) return 1 ;;
	esac
	[ "${#1}" -le 18 ] || return 1
	[ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

valid_int_range() {
	local _v="$1" _body
	_ark_val_no_crlf "$_v" || return 1
	case "$_v" in
		-*) _body="${_v#-}" ;;
		*) _body="$_v" ;;
	esac
	case "$_body" in
		''|*[!0-9]*) return 1 ;;
	esac
	[ "${#_body}" -le 10 ] || return 1
	[ "$_v" -ge "$2" ] && [ "$_v" -le "$3" ]
}

valid_theme_name() {
	_ark_val_no_crlf "$1" || return 1
	case "$1" in
		''|.|..|resources|cgi-bin|*[!A-Za-z0-9_-]*) return 1 ;;
	esac
	[ "${#1}" -le 64 ]
}

valid_wan_port() {
	_ark_val_no_crlf "$1" || return 1
	case "$1" in
		lan[0-9]|lan[0-9][0-9]|eth[0-9]|eth[0-9][0-9]) return 0 ;;
		*) return 1 ;;
	esac
}

valid_sqm_opts() {
	_ark_val_no_crlf "$1" || return 1
	[ "${#1}" -le 256 ] || return 1
	case "$1" in
		'') return 0 ;;
		*[!A-Za-z0-9_.:' '-]*) return 1 ;;
	esac
	return 0
}

valid_sqm_rate() {
	valid_uint_range "$1" 0 100000000
}

valid_net_device() {
	_ark_val_no_crlf "$1" || return 1
	case "$1" in
		''|*/*|*..*|*[!A-Za-z0-9_.:-]*) return 1 ;;
	esac
	if [ "$1" = wan ] || [ -d "${ARK_ROOT}/sys/class/net/$1" ] || [ -d "/sys/class/net/$1" ]; then
		return 0
	fi
	case "$1" in
		pppoe-*) return 0 ;;
		*.*)
			local base_dev="${1%%.*}"
			local vlan_id="${1#*.}"
			case "$vlan_id" in
				''|*[!0-9]*) ;;
				*)
					if [ "$vlan_id" -ge 1 ] && [ "$vlan_id" -le 4094 ] 2>/dev/null; then
						if [ "$base_dev" = wan ] || [ -d "${ARK_ROOT}/sys/class/net/$base_dev" ] || [ -d "/sys/class/net/$base_dev" ]; then
							return 0
						fi
					fi
					;;
			esac
			;;
	esac
	if command -v is_swconfig >/dev/null 2>&1 && is_swconfig; then
		case "$1" in
			lan[0-9]*|port[0-9]*|[0-9]*|eth0.[0-9]*) return 0 ;;
		esac
	fi
	return 1
}
