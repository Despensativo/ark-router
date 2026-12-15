#!/bin/sh
# /lib/netifd/proto/amneziawg.sh - ARK Router AmneziaWG Netifd Protocol Handler
# Incorporates AmneziaWG Anti-DPI obfuscation (Jc, Jmin, Jmax, S1, S2, H1..H4)
# 100% POSIX /bin/ash compliant for OpenWrt 25.12 to 19.07.

# shellcheck disable=SC1091,SC3003,SC3043

if [ -z "${WG:-}" ]; then
	WG=/usr/bin/awg
	[ -x "$WG" ] || WG=/usr/bin/wg
fi

[ -n "$INCLUDE_ONLY" ] || {
	. /lib/functions.sh
	. ../netifd-proto.sh
	init_proto "$@"
}

proto_amneziawg_init_config() {
	proto_config_add_string "private_key"
	proto_config_add_int "listen_port"
	proto_config_add_int "mtu"
	proto_config_add_string "fwmark"
	proto_config_add_int "awg_jc"
	proto_config_add_int "awg_jmin"
	proto_config_add_int "awg_jmax"
	proto_config_add_int "awg_s1"
	proto_config_add_int "awg_s2"
	proto_config_add_string "awg_h1"
	proto_config_add_string "awg_h2"
	proto_config_add_string "awg_h3"
	proto_config_add_string "awg_h4"
	available=1
	no_proto_task=1
}

proto_amneziawg_is_kernel_mode() {
	if [ ! -e /sys/module/amneziawg ]; then
		modprobe amneziawg >/dev/null 2>&1 || true
		if [ -e /sys/module/amneziawg ]; then
			return 0
		else
			if command -v "${WG_QUICK_USERSPACE_IMPLEMENTATION:-amneziawg-go}" >/dev/null 2>&1; then
				return 1
			elif [ -e /sys/module/wireguard ]; then
				# Fallback defensivo para modulo wireguard padrao
				return 0
			else
				modprobe wireguard >/dev/null 2>&1 || true
				[ -e /sys/module/wireguard ] && return 0
				return 1
			fi
		fi
	else
		return 0
	fi
}

proto_amneziawg_setup_peer() {
	local peer_config="$1"
	local disabled public_key preshared_key allowed_ips route_allowed_ips
	local endpoint_host endpoint_port persistent_keepalive endpoint allowed_ip

	config_get_bool disabled "${peer_config}" "disabled" 0
	config_get public_key "${peer_config}" "public_key"
	config_get preshared_key "${peer_config}" "preshared_key"
	config_get allowed_ips "${peer_config}" "allowed_ips"
	config_get_bool route_allowed_ips "${peer_config}" "route_allowed_ips" 0
	config_get endpoint_host "${peer_config}" "endpoint_host"
	config_get endpoint_port "${peer_config}" "endpoint_port"
	config_get persistent_keepalive "${peer_config}" "persistent_keepalive"

	[ "${disabled}" -eq 1 ] && return 0
	[ -z "$public_key" ] && return 0

	printf '[Peer]\nPublicKey=%s\n' "${public_key}" >> "${wg_cfg}"
	[ -n "${preshared_key}" ] && printf 'PresharedKey=%s\n' "${preshared_key}" >> "${wg_cfg}"

	for allowed_ip in $allowed_ips; do
		printf 'AllowedIPs=%s\n' "${allowed_ip}" >> "${wg_cfg}"
	done

	if [ -n "${endpoint_host}" ]; then
		case "${endpoint_host}" in
			*:*) endpoint="[${endpoint_host}]" ;;
			*) endpoint="${endpoint_host}" ;;
		esac
		if [ -n "${endpoint_port}" ]; then
			endpoint="${endpoint}:${endpoint_port}"
		else
			endpoint="${endpoint}:51820"
		fi
		printf 'Endpoint=%s\n' "${endpoint}" >> "${wg_cfg}"
	fi

	[ -n "${persistent_keepalive}" ] && printf 'PersistentKeepalive=%s\n' "${persistent_keepalive}" >> "${wg_cfg}"

	if [ "${route_allowed_ips}" -ne 0 ]; then
		for allowed_ip in ${allowed_ips}; do
			case "${allowed_ip}" in
				*:*/*) proto_add_ipv6_route "${allowed_ip%%/*}" "${allowed_ip##*/}" ;;
				*.*/*) proto_add_ipv4_route "${allowed_ip%%/*}" "${allowed_ip##*/}" ;;
				*:*) proto_add_ipv6_route "${allowed_ip%%/*}" "128" ;;
				*.*) proto_add_ipv4_route "${allowed_ip%%/*}" "32" ;;
			esac
		done
	fi
}

ensure_key_is_generated() {
	local private_key oldmask ucitmp
	private_key="$(uci -q get network."$1".private_key || true)"
	if [ "$private_key" = "generate" ]; then
		oldmask="$(umask)"
		umask 077
		ucitmp="$(mktemp -d)"
		private_key="$("${WG}" genkey 2>/dev/null || true)"
		if [ -n "$private_key" ]; then
			uci -q -t "$ucitmp" set network."$1".private_key="$private_key" && \
				uci -q -t "$ucitmp" commit network
		fi
		rm -rf "$ucitmp"
		umask "$oldmask"
	fi
}

_proto_amneziawg_kill_userspace() {
	local config="$1"
	local impl="${WG_QUICK_USERSPACE_IMPLEMENTATION:-amneziawg-go}"
	local impl_base="${impl##*/}"
	local pids="" p pid comm idx is_sh has_impl has_cfg tok cmd_bin alive _i

	[ -n "$config" ] || return 0

	if [ -d /proc ]; then
		for p in /proc/[0-9]*/cmdline; do
			[ -r "$p" ] || continue
			pid="${p#/proc/}"
			pid="${pid%/cmdline}"
			[ "$pid" = "$$" ] && continue
			comm=""
			[ -r "/proc/${pid}/comm" ] && IFS= read -r comm < "/proc/${pid}/comm" 2>/dev/null || true
			case "$comm" in
				amneziawg-go|wireguard-go|sh|ash|dash|bash) ;;
				*)
					case "$impl_base" in
						"${comm}"*) [ -n "$comm" ] || continue ;;
						*) continue ;;
					esac
					;;
			esac
			idx=0
			is_sh=0
			has_impl=0
			has_cfg=0
			while IFS= read -r tok; do
				[ -n "$tok" ] || continue
				idx=$((idx + 1))
				cmd_bin="${tok##*/}"
				if [ "$idx" -eq 1 ]; then
					case "$cmd_bin" in
						amneziawg-go|wireguard-go|"$impl_base") has_impl=1 ;;
						sh|ash|dash|bash) is_sh=1 ;;
						*) break ;;
					esac
				elif [ "$idx" -eq 2 ] && [ "$is_sh" -eq 1 ] && [ "$has_impl" -eq 0 ]; then
					case "$cmd_bin" in
						amneziawg-go|wireguard-go|"$impl_base") has_impl=1 ;;
						*) break ;;
					esac
				elif [ "$has_impl" -eq 1 ] && [ "$tok" = "$config" ]; then
					has_cfg=1
				fi
			done <<EOF
$(tr '\0' '\n' < "$p" 2>/dev/null)
EOF
			if [ "$has_impl" -eq 1 ] && [ "$has_cfg" -eq 1 ]; then
				pids="${pids:+${pids} }${pid}"
			fi
		done
	else
		pids="$(ps -eo pid=,args= 2>/dev/null | awk -v cfg="$config" -v ib="$impl_base" -v self="$$" '
			$1 == self { next }
			{
				b1 = $2; sub(/^.*\//, "", b1)
				has_impl = 0; arg_start = 3
				if (b1 == "amneziawg-go" || b1 == "wireguard-go" || b1 == ib) {
					has_impl = 1
				} else if ((b1 == "sh" || b1 == "ash" || b1 == "dash" || b1 == "bash") && NF >= 3) {
					b2 = $3; sub(/^.*\//, "", b2)
					if (b2 == "amneziawg-go" || b2 == "wireguard-go" || b2 == ib) {
						has_impl = 1
						arg_start = 4
					}
				}
				if (!has_impl) next
				for (i = arg_start; i <= NF; i++) {
					if ($i == cfg) { print $1; break }
				}
			}
		' | tr '\n' ' ')"
	fi

	[ -n "$pids" ] || return 0
	for pid in $pids; do
		kill -TERM "$pid" 2>/dev/null || true
	done
	_i=0
	while [ "$_i" -lt 3 ]; do
		alive=0
		for pid in $pids; do
			if kill -0 "$pid" 2>/dev/null; then
				alive=1
				break
			fi
		done
		[ "$alive" -eq 0 ] && break
		sleep 1
		_i=$((_i + 1))
	done
	for pid in $pids; do
		kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
	done
}

proto_amneziawg_setup() {
	local config="$1"
	local wg_dir="${ARK_ROOT:-}/tmp/wireguard"
	local wg_cfg="${wg_dir}/${config}"
	local private_key listen_port addresses mtu fwmark ip6prefix nohostroute tunlink
	local awg_jc awg_jmin awg_jmax awg_s1 awg_s2 awg_h1 awg_h2 awg_h3 awg_h4
	local dev_type WG_RETURN address prefix is_awg_tool=0 has_awg_params=0

	ensure_key_is_generated "${config}"

	config_load network
	config_get private_key "${config}" "private_key"
	config_get listen_port "${config}" "listen_port"
	config_get addresses "${config}" "addresses"
	config_get mtu "${config}" "mtu"
	config_get fwmark "${config}" "fwmark"
	config_get ip6prefix "${config}" "ip6prefix"
	config_get nohostroute "${config}" "nohostroute"
	config_get tunlink "${config}" "tunlink"

	config_get awg_jc "${config}" "awg_jc"
	config_get awg_jmin "${config}" "awg_jmin"
	config_get awg_jmax "${config}" "awg_jmax"
	config_get awg_s1 "${config}" "awg_s1"
	config_get awg_s2 "${config}" "awg_s2"
	config_get awg_h1 "${config}" "awg_h1"
	config_get awg_h2 "${config}" "awg_h2"
	config_get awg_h3 "${config}" "awg_h3"
	config_get awg_h4 "${config}" "awg_h4"

	case "${WG}" in
		*/awg|awg)
			if [ -x "${WG}" ] || command -v "${WG}" >/dev/null 2>&1; then
				is_awg_tool=1
			fi
			;;
	esac
	if [ -n "${awg_jc}" ] || [ -n "${awg_jmin}" ] || [ -n "${awg_jmax}" ] || \
	   [ -n "${awg_s1}" ] || [ -n "${awg_s2}" ] || \
	   [ -n "${awg_h1}" ] || [ -n "${awg_h2}" ] || [ -n "${awg_h3}" ] || [ -n "${awg_h4}" ]; then
		has_awg_params=1
	fi

	# L5A-P0-13: /usr/bin/wg nao aceita Jc/Jmin/Jmax/S1/S2/H1..H4. Se ofuscacao AWG estiver configurada sem awg, falhar explicitamente sem criar netdev orfao.
	if [ "${has_awg_params}" -eq 1 ] && [ "${is_awg_tool}" -eq 0 ]; then
		logger -t "amneziawg" "error: AmneziaWG obfuscation configured on ${config}, but awg binary is missing (WG=${WG})"
		command -v proto_notify_error >/dev/null 2>&1 && proto_notify_error "${config}" "AMNEZIAWG_BINARY_MISSING"
		proto_setup_failed "${config}"
		return 1
	fi

	if proto_amneziawg_is_kernel_mode; then
		dev_type="amneziawg"
		[ -e /sys/module/amneziawg ] || dev_type="wireguard"
		logger -t "amneziawg" "info: using kernel-space module ($dev_type) for ${WG}"
		ip link del dev "${config}" 2>/dev/null || true
		ip link add dev "${config}" type "$dev_type" 2>/dev/null || ip link add dev "${config}" type wireguard 2>/dev/null || true
	else
		logger -t "amneziawg" "info: using user-space implementation for ${WG}"
		_proto_amneziawg_kill_userspace "${config}"
		rm -f "${ARK_ROOT:-}/var/run/amneziawg/${config}.sock" "${ARK_ROOT:-}/var/run/wireguard/${config}.sock"
		if command -v "${WG_QUICK_USERSPACE_IMPLEMENTATION:-amneziawg-go}" >/dev/null 2>&1; then
			"${WG_QUICK_USERSPACE_IMPLEMENTATION:-amneziawg-go}" "${config}"
		else
			wireguard-go "${config}" 2>/dev/null || true
		fi
	fi

	[ -n "${mtu}" ] && ip link set mtu "${mtu}" dev "${config}" 2>/dev/null || true
	proto_init_update "${config}" 1

	umask 077
	mkdir -p "${wg_dir}"
	printf '[Interface]\nPrivateKey=%s\n' "${private_key}" > "${wg_cfg}"
	[ -n "${listen_port}" ] && printf 'ListenPort=%s\n' "${listen_port}" >> "${wg_cfg}"
	[ -n "${fwmark}" ] && printf 'FwMark=%s\n' "${fwmark}" >> "${wg_cfg}"

	# Parâmetros de Ofuscação Anti-DPI (AmneziaWG) — somente emitidos quando usando binario awg
	if [ "${is_awg_tool}" -eq 1 ]; then
		[ -n "${awg_jc}" ] && printf 'Jc = %s\n' "${awg_jc}" >> "${wg_cfg}"
		[ -n "${awg_jmin}" ] && printf 'Jmin = %s\n' "${awg_jmin}" >> "${wg_cfg}"
		[ -n "${awg_jmax}" ] && printf 'Jmax = %s\n' "${awg_jmax}" >> "${wg_cfg}"
		[ -n "${awg_s1}" ] && printf 'S1 = %s\n' "${awg_s1}" >> "${wg_cfg}"
		[ -n "${awg_s2}" ] && printf 'S2 = %s\n' "${awg_s2}" >> "${wg_cfg}"
		[ -n "${awg_h1}" ] && printf 'H1 = %s\n' "${awg_h1}" >> "${wg_cfg}"
		[ -n "${awg_h2}" ] && printf 'H2 = %s\n' "${awg_h2}" >> "${wg_cfg}"
		[ -n "${awg_h3}" ] && printf 'H3 = %s\n' "${awg_h3}" >> "${wg_cfg}"
		[ -n "${awg_h4}" ] && printf 'H4 = %s\n' "${awg_h4}" >> "${wg_cfg}"
	fi

	config_foreach proto_amneziawg_setup_peer "amneziawg_${config}"
	config_foreach proto_amneziawg_setup_peer "wireguard_${config}"

	# Aplica configuração via awg (ou wg em fallback sem parametros AWG)
	"${WG}" setconf "${config}" "${wg_cfg}"
	WG_RETURN=$?
	rm -f "${wg_cfg}"

	if [ "${WG_RETURN}" -ne 0 ]; then
		_proto_amneziawg_kill_userspace "${config}"
		ip link del dev "${config}" >/dev/null 2>&1 || true
		rm -f "${ARK_ROOT:-}/var/run/amneziawg/${config}.sock" "${ARK_ROOT:-}/var/run/wireguard/${config}.sock" 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && sleep 2
		proto_setup_failed "${config}"
		return 1
	fi

	for address in ${addresses}; do
		case "${address}" in
			*:*/*) proto_add_ipv6_address "${address%%/*}" "${address##*/}" ;;
			*.*/*) proto_add_ipv4_address "${address%%/*}" "${address##*/}" ;;
			*:*) proto_add_ipv6_address "${address%%/*}" "128" ;;
			*.*) proto_add_ipv4_address "${address%%/*}" "32" ;;
		esac
	done

	for prefix in ${ip6prefix}; do
		proto_add_ipv6_prefix "$prefix"
	done

	if [ "${nohostroute}" != "1" ]; then
		${WG} show "${config}" endpoints 2>/dev/null | \
		sed -E 's/\[?([0-9.:a-f]+)\]?:([0-9]+)/\1 \2/' | \
		while read -r _key address port; do
			[ -n "${port}" ] || continue
			proto_add_host_dependency "${config}" "${address}" "${tunlink}"
		done
	fi

	proto_send_update "${config}"
}

proto_amneziawg_teardown() {
	local config="$1"
	_proto_amneziawg_kill_userspace "${config}"
	rm -f "${ARK_ROOT:-}/var/run/amneziawg/${config}.sock" "${ARK_ROOT:-}/var/run/wireguard/${config}.sock" 2>/dev/null || true
	ip link del dev "${config}" >/dev/null 2>&1 || true
}

[ -n "$INCLUDE_ONLY" ] || {
	add_protocol amneziawg
}
