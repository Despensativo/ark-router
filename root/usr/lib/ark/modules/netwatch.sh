#!/bin/sh
# /usr/lib/ark/modules/netwatch.sh - ARK Router Continuous Ping ICMP/UDP, Jitter & Outage Forensics
# 100% POSIX /bin/sh (BusyBox ash) compliant for OpenWrt 19.07 to 25.x+.

[ -z "${_ARK_NETWATCH_SH_LOADED:-}" ] || return 0
_ARK_NETWATCH_SH_LOADED=1

_NETWATCH_DEFAULT_TARGETS='1.1.1.1|Cloudflare|both|53;8.8.8.8|Google DNS|both|53'

_netwatch_now() {
	if [ -n "${ARK_NETWATCH_NOW_EPOCH:-}" ]; then
		printf '%s' "$ARK_NETWATCH_NOW_EPOCH"
	else
		date +%s
	fi
}

_netwatch_sys_uptime_sec() {
	local up=""
	if [ -n "${ARK_NETWATCH_UPTIME_SEC:-}" ]; then
		up="$ARK_NETWATCH_UPTIME_SEC"
	elif [ -n "${ARK_ROOT:-}" ]; then
		up="9999"
	elif [ -r /proc/uptime ]; then
		up="$(awk '{print int($1)}' /proc/uptime 2>/dev/null || printf '9999')"
	fi
	case "$up" in ''|*[!0-9]*) up="9999" ;; esac
	printf '%s' "$up"
}

_netwatch_fmt_ts() {
	local epoch="$1"
	local fmt="${2:-%Y-%m-%d %H:%M:%S}"
	if [ -n "$epoch" ] && [ "$epoch" -gt 0 ] 2>/dev/null; then
		date -d "@$epoch" +"$fmt" 2>/dev/null || date -r "$epoch" +"$fmt" 2>/dev/null || printf '%s' "$epoch"
	else
		printf '%s' "—"
	fi
}

_netwatch_tz_offset() {
	local z tz_sign tz_h tz_m tz_off=0
	z="$(date +%z 2>/dev/null || printf '+0000')"
	case "$z" in
		[+-][0-9][0-9][0-9][0-9])
			tz_sign="${z%????}"
			tz_h="${z#?}"; tz_h="${tz_h%??}"
			tz_m="${z#???}"
			tz_h="${tz_h#0}"; [ -n "$tz_h" ] || tz_h=0
			tz_m="${tz_m#0}"; [ -n "$tz_m" ] || tz_m=0
			tz_off=$(( (tz_h * 3600) + (tz_m * 60) ))
			[ "$tz_sign" = "-" ] && tz_off=$((0 - tz_off))
			;;
	esac
	printf '%s' "$tz_off"
}

_netwatch_ram_dir() {
	printf '%s/tmp/ark-netwatch' "${ARK_ROOT:-}"
}

_netwatch_invalidate_env_cache() {
	rm -f "$(_netwatch_ram_dir)/state/tick_env.cache" 2>/dev/null || true
}

_netwatch_uci_get() {
	local key="$1"
	local def="${2:-}"
	local val
	val="$(uci -q get "equipe_dashboard.netwatch.${key}" 2>/dev/null || true)"
	if [ -n "$val" ]; then
		printf '%s' "$val"
	else
		printf '%s' "$def"
	fi
}

_netwatch_uci_set() {
	local key="$1"
	local val="$2"
	uci -q set "equipe_dashboard.netwatch.${key}=${val}" 2>/dev/null || true
}

netwatch_ensure_config() {
	local cfg_file="${ARK_ROOT:-}/etc/config/equipe_dashboard"
	local cur
	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	if [ ! -f "$cfg_file" ]; then
		: > "$cfg_file"
	fi
	if ! uci -q get equipe_dashboard.netwatch >/dev/null 2>&1; then
		uci -q set equipe_dashboard.netwatch=netwatch 2>/dev/null || true
		_netwatch_uci_set enabled '0'
		_netwatch_uci_set mode 'continuous'
		_netwatch_uci_set duration_value '60'
		_netwatch_uci_set interval_sec '1'
		_netwatch_uci_set probe_mode 'both'
		_netwatch_uci_set wan_iface 'auto'
		_netwatch_uci_set auto_gateway '1'
		_netwatch_uci_set on_drop_traceroute '1'
		_netwatch_uci_set storage_policy 'auto'
		_netwatch_uci_set started_at '0'
		_netwatch_uci_set stop_at '0'
		_netwatch_uci_set targets "$_NETWATCH_DEFAULT_TARGETS"
		uci -q commit equipe_dashboard 2>/dev/null || true
		return 0
	fi
	cur="$(_netwatch_uci_get targets '')"
	if [ -z "$cur" ]; then
		_netwatch_uci_set targets "$_NETWATCH_DEFAULT_TARGETS"
		uci -q commit equipe_dashboard 2>/dev/null || true
	fi
	cur="$(_netwatch_uci_get probe_mode '')"
	if [ -z "$cur" ]; then
		_netwatch_uci_set probe_mode 'both'
		uci -q commit equipe_dashboard 2>/dev/null || true
	fi
	cur="$(_netwatch_uci_get interval_sec '')"
	if [ "$cur" != "1" ]; then
		_netwatch_uci_set interval_sec '1'
		uci -q commit equipe_dashboard 2>/dev/null || true
	fi
}

_netwatch_is_safe_usb_partition() {
	local dev="$1"
	local bname sys_path mp
	[ -n "$dev" ] || return 1
	case "$dev" in
		/dev/sd[a-z][0-9]*|/dev/nvme[0-9]*n[0-9]*p[0-9]*|/dev/mmcblk[0-9]*p[0-9]*) ;;
		*) return 1 ;;
	esac
	bname="${dev#/dev/}"
	case "$bname" in
		''|*/*|*..*|*[!A-Za-z0-9_-]*) return 1 ;;
	esac
	if [ -e "${ARK_ROOT:-}/sys/class/block/$bname" ] || [ -e "/sys/class/block/$bname" ]; then
		sys_path="$(readlink -f "${ARK_ROOT:-}/sys/class/block/$bname" 2>/dev/null || readlink -f "/sys/class/block/$bname" 2>/dev/null || true)"
		case "$sys_path" in
			*mtd*|*ubi*|*rom*|*boot*|*kernel*|*rootfs*|*zram*|*loop*) return 1 ;;
		esac
	fi
	if [ -r "${ARK_ROOT:-}/proc/mounts" ] || [ -r /proc/mounts ]; then
		mp="$(awk -v d="$dev" '$1 == d {print $2; exit}' "${ARK_ROOT:-}/proc/mounts" /proc/mounts 2>/dev/null || true)"
		case "$mp" in
			/|/rom|/overlay|/boot|/etc|/usr|/var|/tmp) return 1 ;;
		esac
	fi
	return 0
}

_netwatch_find_usb_dir() {
	local mnt_dir dev mp cand
	if [ -n "${ARK_NETWATCH_USB_DIR:-}" ] && [ -d "${ARK_NETWATCH_USB_DIR}" ] && [ -w "${ARK_NETWATCH_USB_DIR}" ]; then
		printf '%s/ark-netwatch' "${ARK_NETWATCH_USB_DIR%/}"
		return 0
	fi
	if [ -r "${ARK_ROOT:-}/proc/mounts" ]; then
		while read -r dev mp _; do
			case "$mp" in
				/mnt/*)
					if _netwatch_is_safe_usb_partition "$dev" && [ -d "${ARK_ROOT:-}$mp" ] && [ -w "${ARK_ROOT:-}$mp" ]; then
						printf '%s/ark-netwatch' "${ARK_ROOT:-}$mp"
						return 0
					fi
					;;
			esac
		done < "${ARK_ROOT:-}/proc/mounts"
	fi
	for cand in "${ARK_ROOT:-}/mnt"/*; do
		[ -d "$cand" ] && [ -w "$cand" ] || continue
		mnt_dir="${cand#${ARK_ROOT:-}}"
		if [ -r /proc/mounts ]; then
			dev="$(awk -v m="$mnt_dir" '$2 == m {print $1; exit}' /proc/mounts 2>/dev/null || true)"
			if [ -n "$dev" ] && _netwatch_is_safe_usb_partition "$dev"; then
				printf '%s/ark-netwatch' "$cand"
				return 0
			fi
		fi
	done
	return 1
}

netwatch_detect_storage_tier() {
	local policy mem_kb overlay_kb usb_dir tier label persist_dir fine_max min_max evt_max can_persist
	policy="$(_netwatch_uci_get storage_policy 'auto')"
	mem_kb="${ARK_NETWATCH_MEM_KB:-}"
	if [ -z "$mem_kb" ] && [ -r "${ARK_ROOT:-}/proc/meminfo" ]; then
		mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' "${ARK_ROOT:-}/proc/meminfo" 2>/dev/null || true)"
	fi
	if [ -z "$mem_kb" ] && [ -r /proc/meminfo ]; then
		mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || true)"
	fi
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=131072 ;; esac

	overlay_kb="${ARK_NETWATCH_OVERLAY_KB:-}"
	if [ -z "$overlay_kb" ]; then
		overlay_kb="$(df -k "${ARK_ROOT:-}/overlay" 2>/dev/null | awk 'NR==2 {print $4; exit}')"
	fi
	if [ -z "$overlay_kb" ] && [ -z "${ARK_ROOT:-}" ]; then
		overlay_kb="$(df -k / 2>/dev/null | awk 'NR==2 {print $4; exit}')"
	fi
	case "$overlay_kb" in ''|*[!0-9]*) overlay_kb=4096 ;; esac

	usb_dir=""
	usb_dir="$(_netwatch_find_usb_dir 2>/dev/null || true)"

	tier="compact"
	label="RAM Circular (Compacto)"
	persist_dir=""
	fine_max=600
	min_max=1440
	evt_max=200
	can_persist=0

	if [ "$policy" != "ram" ]; then
		if [ -n "$usb_dir" ]; then
			tier="usb"
			label="RAM + USB Externo (30 dias)"
			persist_dir="$usb_dir"
			fine_max=3600
			min_max=43200
			evt_max=5000
			can_persist=1
		elif [ "$mem_kb" -ge 450000 ] && [ "$overlay_kb" -ge 10240 ]; then
			tier="high"
			label="RAM + Flash Compactada (7 dias)"
			persist_dir="${ARK_ROOT:-}/etc/ark_netwatch"
			fine_max=3600
			min_max=10080
			evt_max=2000
			can_persist=1
		elif [ "$mem_kb" -ge 200000 ] && [ "$overlay_kb" -gt 4096 ]; then
			tier="mid"
			label="RAM + Snapshot Seguro (48h)"
			persist_dir="${ARK_ROOT:-}/etc/ark_netwatch"
			fine_max=1800
			min_max=2880
			evt_max=800
			can_persist=1
		fi
	fi

	printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
		"$tier" "$label" "$persist_dir" "$fine_max" "$min_max" "$evt_max" "$can_persist" "$mem_kb" "$overlay_kb"
}

_netwatch_valid_host() {
	local host="$1"
	[ -n "$host" ] || return 1
	[ "${#host}" -le 96 ] || return 1
	printf '%s' "$host" | grep -Eq '^[A-Za-z0-9.:_-]+$' || return 1
	case "$host" in
		-*|*..*|*__*|0.0.0.0|::|0:0:0:0:0:0:0:0) return 1 ;;
	esac
	if valid_ip "$host"; then
		return 0
	fi
	printf '%s' "$host" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$'
}

_netwatch_sanitize_label() {
	local lbl="$1"
	local cleaned
	cleaned="$(printf '%s' "$lbl" | tr '|;\r\n\t"' '     ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-36)"
	printf '%s' "$cleaned"
}

_netwatch_validate_targets() {
	local raw="$1"
	local old_ifs entry host label proto port out count
	count=0
	out=""
	old_ifs="$IFS"
	IFS=';'
	for entry in $raw; do
		[ -n "$entry" ] || continue
		count=$((count + 1))
		[ "$count" -le 8 ] || { IFS="$old_ifs"; return 1; }
		host="$(printf '%s' "$entry" | cut -d'|' -f1 | tr -d ' \t\r\n')"
		label="$(printf '%s' "$entry" | cut -d'|' -f2)"
		proto="$(printf '%s' "$entry" | cut -d'|' -f3 | tr 'A-Z' 'a-z' | tr -d ' \t\r\n')"
		port="$(printf '%s' "$entry" | cut -d'|' -f4 | tr -d ' \t\r\n')"
		_netwatch_valid_host "$host" || { IFS="$old_ifs"; return 1; }
		label="$(_netwatch_sanitize_label "$label")"
		[ -n "$label" ] || label="$host"
		case "$proto" in
			both|icmp|udp) ;;
			'') proto="both" ;;
			*) IFS="$old_ifs"; return 1 ;;
		esac
		[ -n "$port" ] || port="53"
		valid_uint_range "$port" 1 65535 || { IFS="$old_ifs"; return 1; }
		out="${out:+${out};}${host}|${label}|${proto}|${port}"
	done
	IFS="$old_ifs"
	[ "$count" -ge 1 ] || return 1
	printf '%s' "$out"
}

_netwatch_resolve_wan() {
	local req_iface="$1"
	local nw_wan_iface="" nw_l3_dev="" nw_phys_dev="" nw_wan_ip="" nw_wan_uptime="0" nw_gw_ip=""
	local ubus_json cand dev
	if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
		. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
		printf '%s|%s|%s|%s|%s|%s\n' \
			"${nw_wan_iface-wan}" "${nw_l3_dev-eth1}" "${nw_phys_dev-eth1}" \
			"${nw_wan_ip-198.51.100.2}" "${nw_wan_uptime-120}" "${nw_gw_ip-192.168.18.1}"
		return 0
	fi

	nw_wan_iface="$req_iface"
	if [ -z "$nw_wan_iface" ] || [ "$nw_wan_iface" = "auto" ]; then
		for cand in wan wan2 wan3; do
			ubus_json="$(ubus call "network.interface.${cand}" status 2>/dev/null || true)"
			if [ -n "$ubus_json" ] && printf '%s' "$ubus_json" | jsonfilter -e '@.up' 2>/dev/null | grep -qx 'true'; then
				nw_wan_iface="$cand"
				break
			fi
		done
		if [ -z "$nw_wan_iface" ] || [ "$nw_wan_iface" = "auto" ]; then
			if command -v ip >/dev/null 2>&1; then
				local def_line
				def_line="$(ip -4 route show default 2>/dev/null | head -n 1)"
				if [ -n "$def_line" ]; then
					nw_gw_ip="$(printf '%s' "$def_line" | awk '{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')"
					nw_l3_dev="$(printf '%s' "$def_line" | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
					nw_phys_dev="$nw_l3_dev"
				fi
			fi
			nw_wan_iface="wan"
		fi
	fi

	ubus_json="$(ubus call "network.interface.${nw_wan_iface}" status 2>/dev/null || true)"
	if [ -n "$ubus_json" ] && printf '%s' "$ubus_json" | jsonfilter -e '@.up' 2>/dev/null | grep -qx 'true'; then
		nw_l3_dev="$(printf '%s' "$ubus_json" | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
		[ -n "$nw_l3_dev" ] || nw_l3_dev="$(printf '%s' "$ubus_json" | jsonfilter -e '@.device' 2>/dev/null || true)"
		nw_wan_ip="$(printf '%s' "$ubus_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
		nw_wan_uptime="$(printf '%s' "$ubus_json" | jsonfilter -e '@.uptime' 2>/dev/null || printf '0')"
		nw_gw_ip="$(printf '%s' "$ubus_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
	fi
	[ -n "$nw_l3_dev" ] || nw_l3_dev="$(uci -q get "network.${nw_wan_iface}.device" 2>/dev/null || uci -q get "network.${nw_wan_iface}.ifname" 2>/dev/null || true)"
	[ -n "$nw_l3_dev" ] || nw_l3_dev="$(get_active_online_wan_dev 2>/dev/null || true)"
	[ -n "$nw_l3_dev" ] || nw_l3_dev="$(get_primary_wan_dev 2>/dev/null || true)"
	[ -n "$nw_phys_dev" ] || nw_phys_dev="$(uci -q get "network.${nw_wan_iface}.device" 2>/dev/null || uci -q get "network.${nw_wan_iface}.ifname" 2>/dev/null || true)"
	[ -n "$nw_phys_dev" ] || nw_phys_dev="$nw_l3_dev"
	if command -v ark_wan_base_phys_dev >/dev/null 2>&1 && [ -n "$nw_phys_dev" ]; then
		local _base_phys
		_base_phys="$(ark_wan_base_phys_dev "$nw_phys_dev" 2>/dev/null || true)"
		[ -n "$_base_phys" ] && nw_phys_dev="$_base_phys"
	fi
	if [ -z "$nw_gw_ip" ] && [ -n "$nw_l3_dev" ] && command -v ip >/dev/null 2>&1; then
		nw_gw_ip="$(ip -4 route show default dev "$nw_l3_dev" 2>/dev/null | awk '/via/ {for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')"
	fi
	if [ -z "$nw_gw_ip" ] && command -v ip >/dev/null 2>&1; then
		nw_gw_ip="$(ip -4 route show default 2>/dev/null | awk '/via/ {for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')"
	fi
	case "$nw_gw_ip" in 0.0.0.0|::|0:0:0:0:0:0:0:0) nw_gw_ip="" ;; esac
	case "$nw_wan_uptime" in ''|*[!0-9]*) nw_wan_uptime=0 ;; esac
	printf '%s|%s|%s|%s|%s|%s\n' \
		"$nw_wan_iface" "$nw_l3_dev" "$nw_phys_dev" "$nw_wan_ip" "$nw_wan_uptime" "$nw_gw_ip"
}

_netwatch_probe_icmp() {
	local host="$1"
	local bind_dev="$2"
	local out rtt ttl
	if [ -x "${ARK_ROOT:-}/tmp/ark_mock_icmp_probe" ]; then
		"${ARK_ROOT:-}/tmp/ark_mock_icmp_probe" "$host" "$bind_dev"
		return $?
	fi
	if [ -n "$bind_dev" ] && { [ -n "${ARK_ROOT:-}" ] || [ -d "/sys/class/net/$bind_dev" ]; }; then
		out="$(ping -c 1 -W 1 -I "$bind_dev" "$host" 2>/dev/null || true)"
	else
		out="$(ping -c 1 -W 1 "$host" 2>/dev/null || true)"
	fi
	if printf '%s' "$out" | grep -Eq '(icmp_seq=|seq=)'; then
		rtt="$(printf '%s' "$out" | sed -n 's/.*time=\([0-9.]*\).*/\1/p' | head -n 1)"
		ttl="$(printf '%s' "$out" | sed -n 's/.*ttl=\([0-9]*\).*/\1/p' | head -n 1)"
		[ -n "$rtt" ] || rtt="1.0"
		[ -n "$ttl" ] || ttl="0"
		printf 'OK|%s|%s\n' "$rtt" "$ttl"
		return 0
	fi
	printf 'DOWN|0|0\n'
	return 1
}

_netwatch_now_ms() {
	if [ -z "${ARK_ROOT:-}" ] && command -v ucode >/dev/null 2>&1; then
		ucode -e 'let t = clock(true); printf("%.0f\n", t[0] * 1000 + t[1] / 1000000);' 2>/dev/null && return 0
	fi
	if [ -r /proc/uptime ]; then
		awk '{printf "%.0f\n", $1 * 1000}' /proc/uptime 2>/dev/null
	else
		printf '%s000\n' "$(_netwatch_now)"
	fi
}

_netwatch_probe_udp() {
	local host="$1"
	local port="$2"
	local bind_dev="$3"
	local uc_res out t0 t1 ms rtt tr_line
	if [ -x "${ARK_ROOT:-}/tmp/ark_mock_udp_probe" ]; then
		"${ARK_ROOT:-}/tmp/ark_mock_udp_probe" "$host" "$port" "$bind_dev"
		return $?
	fi

	# Path 1: ucode native socket (or bounded 900ms uloop nslookup on port 53 to prevent retry masking)
	if [ -z "${ARK_ROOT:-}" ] && command -v ucode >/dev/null 2>&1; then
		uc_res="$(ucode -e '
			let socket = null;
			try { socket = require("socket"); } catch(e) {}
			let host = ARGV[0], port = int(ARGV[1]), dev = ARGV[2] || "";
			if (!socket) {
				if (port == 53) {
					let fs = require("fs"), uloop = require("uloop");
					if (!match(host, /^[A-Za-z0-9.:_-]+$/)) exit(1);
					let t0 = clock(true);
					let safe_h = replace(host, /[^A-Za-z0-9._-]/g, "_");
					let out_f = "/tmp/nw_u53_" + safe_h + "_" + t0[0] + "_" + t0[1] + ".tmp";
					let timed_out = false;
					uloop.init();
					let proc = uloop.process("/bin/sh", ["-c", "exec nslookup -type=A cloudflare.com " + host + " >" + out_f + " 2>&1"], null, (rc) => {
						uloop.end();
					});
					let c_pid = (proc && type(proc.pid) == "function") ? proc.pid() : 0;
					let tmr = uloop.timer(900, () => {
						timed_out = true;
						if (c_pid > 0) system("kill -9 " + c_pid + " 2>/dev/null");
						if (proc) proc.delete();
						uloop.end();
					});
					uloop.run();
					tmr.cancel();
					let t1 = clock(true);
					let ms = ((t1[0] - t0[0]) * 1000.0) + ((t1[1] - t0[1]) / 1000000.0);
					let out = fs.readfile(out_f) || "";
					fs.unlink(out_f);
					if (ms < 0.5) ms = 0.5;
					if (timed_out || ms >= 900.0) { printf("DOWN|0|TIMEOUT\n"); exit(1); }
					if (match(out, /SERVFAIL|REFUSED/)) { printf("OK|%.1f|SERVER_ERR\n", ms); exit(0); }
					if (index(out, "Name:") >= 0 || length(match(out, /^Address/gm) || []) >= 2) { printf("OK|%.1f|OK\n", ms); exit(0); }
					printf("DOWN|0|TIMEOUT\n");
					exit(1);
				}
				exit(42);
			}
			let addrs = socket.addrinfo(host, "" + port, { family: socket.AF_INET, socktype: socket.SOCK_DGRAM });
			if (!addrs || !length(addrs)) { printf("DOWN|0|DNS_ERR\n"); exit(1); }
			let s = socket.create(socket.AF_INET, socket.SOCK_DGRAM);
			if (!s) { printf("DOWN|0|SOCK_ERR\n"); exit(1); }
			if (dev && socket.SOL_SOCKET && socket.SO_BINDTODEVICE) {
				try { s.setopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, dev); } catch(e) {}
			}
			let t0 = clock(true);
			if (s.connect(addrs[0]) != true) { s.close(); printf("DOWN|0|CONN_ERR\n"); exit(1); }
			let pkt = "";
			if (port == 53) {
				let tx = (t0[1] >> 8) & 65535;
				pkt = chr((tx >> 8) & 255) + chr(tx & 255) + "\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00" +
					"\x0a" + "cloudflare" + "\x03" + "com" + "\x00\x00\x01\x00\x01";
			} else if (port == 123) {
				pkt = "\x1b" + sprintf("%47s", "");
				pkt = replace(pkt, / /g, "\x00");
			} else if (port == 3478 || port == 19302) {
				pkt = "\x00\x01\x00\x00\x21\x12\xa4\x42" + "ARKNETWTCH01";
			} else {
				pkt = "ARK_PROBE|" + t0[0] + "|" + t0[1];
			}
			s.send(pkt);
			let ready = socket.poll([[s, socket.POLLIN]], 900);
			let t1 = clock(true);
			let ms = ((t1[0] - t0[0]) * 1000.0) + ((t1[1] - t0[1]) / 1000000.0);
			if (ms < 0.2) ms = 0.2;
			if (!ready || !length(ready)) {
				s.close();
				printf("DOWN|0|TIMEOUT\n");
				exit(1);
			}
			let resp = s.recv(512);
			let err = s.error();
			s.close();
			if (resp && length(resp) > 0) {
				if (port == 53 && length(resp) >= 4) {
					let rcode = ord(resp, 3) & 15;
					if (rcode == 2 || rcode == 5) {
						printf("OK|%.1f|SERVER_ERR\n", ms);
						exit(0);
					}
				}
				printf("OK|%.1f|OK\n", ms);
				exit(0);
			}
			if (err && (index("" + err, "refused") >= 0 || index("" + err, "ECONNREFUSED") >= 0)) {
				printf("OK|%.1f|ICMP_UNREACH\n", ms);
				exit(0);
			}
			printf("DOWN|0|TIMEOUT\n");
			exit(1);
		' "$host" "$port" "$bind_dev" 2>/dev/null)"
		if [ "$?" -ne 42 ] && [ -n "$uc_res" ]; then
			printf '%s\n' "$uc_res"
			case "$uc_res" in OK\|*) return 0 ;; *) return 1 ;; esac
		fi
	fi

	# Path 2: Universal OpenWrt 19.07-25.x fallback
	if [ "$port" = "53" ]; then
		local addr_cnt=0
		t0="$(_netwatch_now_ms)"
		if command -v timeout >/dev/null 2>&1; then
			out="$(timeout 1 nslookup cloudflare.com "$host" 2>&1 || true)"
		else
			out="$(nslookup cloudflare.com "$host" 2>&1 || true)"
		fi
		t1="$(_netwatch_now_ms)"
		ms=$((t1 - t0))
		[ "$ms" -lt 1 ] && ms=1
		if [ "$ms" -ge 950 ]; then
			printf 'DOWN|0|TIMEOUT\n'
			return 1
		fi
		if printf '%s' "$out" | grep -Eq 'SERVFAIL|REFUSED'; then
			printf 'OK|%s.0|SERVER_ERR\n' "$ms"
			return 0
		fi
		addr_cnt="$(printf '%s\n' "$out" | grep -c '^Address' 2>/dev/null || true)"
		case "$addr_cnt" in ''|*[!0-9]*) addr_cnt=0 ;; esac
		if printf '%s\n' "$out" | grep -q 'Name:' || [ "$addr_cnt" -ge 2 ]; then
			printf 'OK|%s.0|OK\n' "$ms"
			return 0
		fi
		printf 'DOWN|0|TIMEOUT\n'
		return 1
	fi

	if command -v traceroute >/dev/null 2>&1; then
		if [ -n "$bind_dev" ]; then
			out="$(traceroute -4 -n -q 1 -w 1 -m 20 -i "$bind_dev" -p "$port" "$host" 2>&1 || true)"
		else
			out="$(traceroute -4 -n -q 1 -w 1 -m 20 -p "$port" "$host" 2>&1 || true)"
		fi
		tr_line="$(printf '%s\n' "$out" | grep -F "$host" | tail -n 1)"
		if [ -n "$tr_line" ] && printf '%s' "$tr_line" | grep -Eq '[0-9.]+\s+ms'; then
			rtt="$(printf '%s' "$tr_line" | sed -n 's/.* \([0-9][0-9.]*\) ms.*/\1/p' | head -n 1)"
			[ -n "$rtt" ] || rtt="5.0"
			if printf '%s' "$tr_line" | grep -q '!P'; then
				printf 'OK|%s|ICMP_UNREACH\n' "$rtt"
			else
				printf 'OK|%s|OK\n' "$rtt"
			fi
			return 0
		fi
	fi
	printf 'DOWN|0|TIMEOUT\n'
	return 1
}

_netwatch_read_wan_counters() {
	local l3_dev="$1"
	local phys_dev="$2"
	local rx=0 tx=0 car=1 car_chg=0 crc=0 drop=0 spd=1000
	local d
	if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
		local nw_rx_bytes nw_tx_bytes nw_carrier nw_carrier_changes nw_rx_crc_errors nw_rx_dropped nw_link_speed
		. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
		printf '%s|%s|%s|%s|%s|%s|%s\n' \
			"${nw_rx_bytes:-0}" "${nw_tx_bytes:-0}" "${nw_carrier:-1}" \
			"${nw_carrier_changes:-0}" "${nw_rx_crc_errors:-0}" "${nw_rx_dropped:-0}" "${nw_link_speed:-1000}"
		return 0
	fi
	d="${ARK_ROOT:-}/sys/class/net/${l3_dev}"
	if [ -n "$l3_dev" ] && [ -d "$d" ]; then
		rx="$(cat "$d/statistics/rx_bytes" 2>/dev/null || printf '0')"
		tx="$(cat "$d/statistics/tx_bytes" 2>/dev/null || printf '0')"
		drop="$(cat "$d/statistics/rx_dropped" 2>/dev/null || printf '0')"
	fi
	d="${ARK_ROOT:-}/sys/class/net/${phys_dev:-$l3_dev}"
	if [ -n "${phys_dev:-$l3_dev}" ] && [ -d "$d" ]; then
		car="$(cat "$d/carrier" 2>/dev/null || printf '1')"
		car_chg="$(cat "$d/carrier_changes" 2>/dev/null || printf '0')"
		crc="$(cat "$d/statistics/rx_crc_errors" 2>/dev/null || printf '0')"
		spd="$(cat "$d/speed" 2>/dev/null || printf '1000')"
	fi
	case "$rx" in ''|*[!0-9]*) rx=0 ;; esac
	case "$tx" in ''|*[!0-9]*) tx=0 ;; esac
	case "$car" in ''|*[!0-9]*) car=1 ;; esac
	case "$car_chg" in ''|*[!0-9]*) car_chg=0 ;; esac
	case "$crc" in ''|*[!0-9]*) crc=0 ;; esac
	case "$drop" in ''|*[!0-9]*) drop=0 ;; esac
	case "$spd" in ''|*[!0-9]*) spd=1000 ;; esac
	printf '%s|%s|%s|%s|%s|%s|%s\n' "$rx" "$tx" "$car" "$car_chg" "$crc" "$drop" "$spd"
}

_netwatch_sqm_limits_kbps() {
	local wan_iface="$1"
	local dl=0 ul=0 sec en iface_cfg
	if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
		local nw_sqm_dl_kbps nw_sqm_ul_kbps
		. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
		printf '%s|%s\n' "${nw_sqm_dl_kbps:-0}" "${nw_sqm_ul_kbps:-0}"
		return 0
	fi
	for sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		en="$(uci -q get "sqm.${sec}.enabled" 2>/dev/null || printf '0')"
		[ "$en" = "1" ] || continue
		iface_cfg="$(uci -q get "sqm.${sec}.interface" 2>/dev/null || true)"
		dl="$(uci -q get "sqm.${sec}.download" 2>/dev/null || printf '0')"
		ul="$(uci -q get "sqm.${sec}.upload" 2>/dev/null || printf '0')"
		[ -n "$iface_cfg" ] && break
	done
	case "$dl" in ''|*[!0-9]*) dl=0 ;; esac
	case "$ul" in ''|*[!0-9]*) ul=0 ;; esac
	printf '%s|%s\n' "$dl" "$ul"
}

_netwatch_target_key() {
	printf '%s' "$1" | tr -c 'A-Za-z0-9_' '_' | cut -c1-48
}

_netwatch_update_p95() {
	local win_file="$1"
	local val="$2"
	local tmp_f="${win_file}.tmp.$$"
	printf '%s\n' "$val" >> "$win_file"
	tail -n 30 "$win_file" > "$tmp_f" 2>/dev/null && mv "$tmp_f" "$win_file" 2>/dev/null || true
	awk '{a[NR]=$1} END {
		if (NR==0) { printf "0.0"; exit }
		for (i=1; i<=NR; i++) for (j=i+1; j<=NR; j++) if (a[i]>a[j]) { t=a[i]; a[i]=a[j]; a[j]=t }
		idx = int(NR * 0.95); if (idx < 1) idx = 1; if (idx > NR) idx = NR;
		printf "%.1f", a[idx]
	}' "$win_file" 2>/dev/null || printf '%.1f' "$val"
}

_netwatch_run_ondrop_trace() {
	local host="$1"
	local bind_dev="$2"
	local ram_dir="$3"
	local out_file="${ram_dir}/last_trace.txt"
	local out last_hop
	if [ -x "${ARK_ROOT:-}/tmp/ark_mock_traceroute" ]; then
		out="$("${ARK_ROOT:-}/tmp/ark_mock_traceroute" "$host" "$bind_dev" 2>/dev/null || true)"
		printf '%s\n' "$out" | head -c 240 > "$out_file"
		return 0
	fi
	command -v traceroute >/dev/null 2>&1 || return 0
	if [ -n "$bind_dev" ]; then
		out="$(traceroute -4 -n -q 1 -w 1 -m 10 -i "$bind_dev" "$host" 2>/dev/null || true)"
	else
		out="$(traceroute -4 -n -q 1 -w 1 -m 10 "$host" 2>/dev/null || true)"
	fi
	last_hop="$(printf '%s\n' "$out" | awk '/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+\./ {line=$1 " (" $2 ")"} END {print line}')"
	if [ -n "$last_hop" ]; then
		printf 'Último salto responsivo até %s: salto %s\n' "$host" "$last_hop" > "$out_file"
	else
		printf 'Sem resposta nos saltos iniciais até %s\n' "$host" > "$out_file"
	fi
}

_netwatch_append_minute() {
	local ram_dir="$1"
	local min_max="$2"
	local now="$3"
	local code="$4"
	local icmp_ms="$5"
	local udp_ms="$6"
	local jit_ms="$7"
	local loss_pct="$8"
	local icmp2_ms="${9:-0}"
	local minute_file="${ram_dir}/minute.csv"
	local bucket last last_b out_row tmp_f

	bucket=$(( (now / 60) * 60 ))
	if [ -s "$minute_file" ]; then
		last="$(tail -n 1 "$minute_file" 2>/dev/null || true)"
		last_b="${last%%,*}"
		if [ "$last_b" = "$bucket" ]; then
			out_row="$(awk -F',' -v b="$bucket" -v code="$code" -v i1="${icmp_ms:-0}" -v ud="${udp_ms:-0}" -v jt="${jit_ms:-0}" -v ls="${loss_pct:-0}" -v i2="${icmp2_ms:-0}" '
			function sev(c) {
				if (c == "ISP_OUTAGE" || c == "ONT_GATEWAY_DOWN" || c == "LOCAL_LINK_FLAP" || c == "PPPOE_SESSION_RESET") return 3;
				if (c != "HEALTHY" && c != "IDLE") return 2;
				return 1;
			}
			NR == 1 {
				pc = ($8 + 0 > 0) ? ($8 + 0) : 1;
				pd = ($9 + 0 >= 0 && NF >= 9) ? ($9 + 0) : (($6 + 0 > 0) ? 1 : 0);
				nc = pc + 1;
				is_drp = ((ls + 0) > 0) ? 1 : 0;
				nd = pd + is_drp;
				w_code = (sev(code) >= sev($2)) ? code : $2;

				# Positive-only running average for latency so 1 timeout does not zero whole minute
				pi1_ok = ($3 + 0 > 0) ? (pc - pd > 0 ? pc - pd : 1) : 0;
				if ((i1 + 0) > 0) {
					ai1 = (pi1_ok > 0) ? (($3 * pi1_ok + i1) / (pi1_ok + 1)) : (i1 + 0);
				} else {
					ai1 = $3 + 0;
				}
				pi2_ok = ($7 + 0 > 0 && NF >= 7) ? (pc - pd > 0 ? pc - pd : 1) : 0;
				if ((i2 + 0) > 0) {
					ai2 = (pi2_ok > 0) ? (($7 * pi2_ok + i2) / (pi2_ok + 1)) : (i2 + 0);
				} else {
					ai2 = (NF >= 7 ? $7 + 0 : 0);
				}
				pud_ok = ($4 + 0 > 0) ? (pc - pd > 0 ? pc - pd : 1) : 0;
				if ((ud + 0) > 0) {
					aud = (pud_ok > 0) ? (($4 * pud_ok + ud) / (pud_ok + 1)) : (ud + 0);
				} else {
					aud = $4 + 0;
				}

				mjt = ($5 + 0 > jt + 0) ? ($5 + 0) : (jt + 0);
				als = (($6 + 0) * pc + (ls + 0)) / nc;
				printf "%s,%s,%.1f,%.1f,%.1f,%.1f,%.1f,%d,%d", b, w_code, ai1, aud, mjt, als, ai2, nc, nd;
			}' <<EOF
$last
EOF
			)"
			sed '$d' "$minute_file" > "${minute_file}.tmp.$$" 2>/dev/null || : > "${minute_file}.tmp.$$"
			mv "${minute_file}.tmp.$$" "$minute_file" 2>/dev/null || true
			printf '%s\n' "$out_row" >> "$minute_file"
			tmp_f="${minute_file}.trim.$$"
			tail -n "$min_max" "$minute_file" > "$tmp_f" 2>/dev/null && mv "$tmp_f" "$minute_file" 2>/dev/null || true
			return 0
		fi
	fi
	local init_drp=0
	[ "$(awk -v l="${loss_pct:-0}" 'BEGIN{print (l>0)?1:0}')" = "1" ] && init_drp=1
	printf '%s,%s,%s,%s,%s,%s,%s,1,%s\n' "$bucket" "$code" "${icmp_ms:-0}" "${udp_ms:-0}" "${jit_ms:-0}" "${loss_pct:-0}" "${icmp2_ms:-0}" "$init_drp" >> "$minute_file"
	tmp_f="${minute_file}.trim.$$"
	tail -n "$min_max" "$minute_file" > "$tmp_f" 2>/dev/null && mv "$tmp_f" "$minute_file" 2>/dev/null || true
}

_netwatch_write_status_json() {
	local ram_dir="$1"
	local tier_info="$2"
	local now="$3"
	local running="$4"
	local completed="$5"
	local verdict_code="$6"
	local verdict_text="$7"
	local wan_iface="$8"
	local wan_rx_mbps="$9"
	local wan_tx_mbps="${10}"
	local targets_json="${11}"
	local trace_hint="${12}"
	local state_dir="${ram_dir}/state"
	local status_file="${ram_dir}/status.json"
	local events_file="${ram_dir}/events.tsv"
	local open_file="${state_dir}/open_incident.state"

	local tier label persist_dir fine_max min_max evt_max can_persist mem_kb overlay_kb
	tier="$(printf '%s' "$tier_info" | cut -d'|' -f1)"
	label="$(printf '%s' "$tier_info" | cut -d'|' -f2)"
	persist_dir="$(printf '%s' "$tier_info" | cut -d'|' -f3)"
	fine_max="$(printf '%s' "$tier_info" | cut -d'|' -f4)"
	min_max="$(printf '%s' "$tier_info" | cut -d'|' -f5)"
	evt_max="$(printf '%s' "$tier_info" | cut -d'|' -f6)"
	can_persist="$(printf '%s' "$tier_info" | cut -d'|' -f7)"
	mem_kb="$(printf '%s' "$tier_info" | cut -d'|' -f8)"
	overlay_kb="$(printf '%s' "$tier_info" | cut -d'|' -f9)"

	local enabled mode dur_val int_sec probe_mode auto_gw on_drop_tr storage_pol started_at stop_at targets_cfg rem_sec
	enabled="$(_netwatch_uci_get enabled '0')"
	mode="$(_netwatch_uci_get mode 'continuous')"
	dur_val="$(_netwatch_uci_get duration_value '60')"
	int_sec="1"
	probe_mode="$(_netwatch_uci_get probe_mode 'both')"
	auto_gw="$(_netwatch_uci_get auto_gateway '1')"
	on_drop_tr="$(_netwatch_uci_get on_drop_traceroute '1')"
	storage_pol="$(_netwatch_uci_get storage_policy 'auto')"
	started_at="$(_netwatch_uci_get started_at '0')"
	stop_at="$(_netwatch_uci_get stop_at '0')"
	targets_cfg="$(_netwatch_uci_get targets "$_NETWATCH_DEFAULT_TARGETS")"
	rem_sec=0
	if [ "$running" = "1" ] && [ "$stop_at" -gt 0 ] 2>/dev/null; then
		rem_sec=$((stop_at - now))
		[ "$rem_sec" -lt 0 ] && rem_sec=0
	fi

	local ram_bytes=0 total_samples=0 total_incidents=0 worst_gap=0 avg_jit="0.0"
	ram_bytes="$(du -sk "$ram_dir" 2>/dev/null | awk '{print $1 * 1024}')"
	case "$ram_bytes" in ''|*[!0-9]*) ram_bytes=0 ;; esac
	if [ -f "${ram_dir}/fine.csv" ]; then
		total_samples="$(wc -l < "${ram_dir}/fine.csv" | tr -d ' ')"
	fi
	if [ -f "$events_file" ]; then
		total_incidents="$(wc -l < "$events_file" | tr -d ' ')"
	fi
	if [ -f "${state_dir}/global.stats" ]; then
		worst_gap="$(awk -F'|' '{print $1}' "${state_dir}/global.stats" 2>/dev/null || printf '0')"
		avg_jit="$(awk -F'|' '{print $2}' "${state_dir}/global.stats" 2>/dev/null || printf '0.0')"
	fi

	local events_json="" first_ev=1
	if [ -s "$open_file" ]; then
		local o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr o_dur
		IFS='|' read -r o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr < "$open_file"
		o_dur=$((now - o_start + int_sec))
		events_json="$(printf '{"start_ts":%s,"end_ts":%s,"start_iso":"%s","end_iso":"%s","duration_sec":%s,"code":"%s","affected":"%s","proto":"%s","loss_pct":%s,"peak_ms":%s,"max_jitter_ms":%s,"wan_mbps":"%s","summary":"%s","trace_hint":"%s","ongoing":true}' \
			"${o_start:-0}" "$now" "$(_netwatch_fmt_ts "${o_start:-0}" "%H:%M:%S")" "$(_netwatch_fmt_ts "$now" "%H:%M:%S")" \
			"$o_dur" "$(json_escape "$o_code")" "$(json_escape "$o_aff")" "$(json_escape "$o_proto")" \
			"${o_loss:-0}" "${o_peak:-0}" "${o_jit:-0}" "$(json_escape "$o_wan")" "$(json_escape "$o_sum")" "$(json_escape "$o_tr")")"
		first_ev=0
		total_incidents=$((total_incidents + 1))
	fi
	if [ -s "$events_file" ]; then
		local line s_ts e_ts dur e_code aff proto e_loss e_peak e_jit e_wan e_sum e_tr item
		local rev_tmp="${state_dir}/ev_rev.$$"
		tail -n 30 "$events_file" | awk '{a[NR]=$0} END {for(i=NR;i>=1;i--) print a[i]}' > "$rev_tmp" 2>/dev/null || true
		while IFS="$(printf '\t')" read -r s_ts e_ts dur e_code aff proto e_loss e_peak e_jit e_wan e_sum e_tr; do
			[ -n "$s_ts" ] || continue
			item="$(printf '{"start_ts":%s,"end_ts":%s,"start_iso":"%s","end_iso":"%s","duration_sec":%s,"code":"%s","affected":"%s","proto":"%s","loss_pct":%s,"peak_ms":%s,"max_jitter_ms":%s,"wan_mbps":"%s","summary":"%s","trace_hint":"%s","ongoing":false}' \
				"$s_ts" "$e_ts" "$(_netwatch_fmt_ts "$s_ts" "%H:%M:%S")" "$(_netwatch_fmt_ts "$e_ts" "%H:%M:%S")" \
				"$dur" "$(json_escape "$e_code")" "$(json_escape "$aff")" "$(json_escape "$proto")" \
				"${e_loss:-0}" "${e_peak:-0}" "${e_jit:-0}" "$(json_escape "$e_wan")" "$(json_escape "$e_sum")" "$(json_escape "$e_tr")")"
			if [ "$first_ev" = "1" ]; then
				events_json="$item"
				first_ev=0
			else
				events_json="${events_json},${item}"
			fi
		done < "$rev_tmp"
		rm -f "$rev_tmp" 2>/dev/null || true
	fi

	cat << EOF > "${status_file}.tmp.$$"
{
  "enabled": $(json_bool_value "$enabled"),
  "running": $(json_bool_value "$running"),
  "completed": $(json_bool_value "$completed"),
  "timestamp": ${now},
  "mode": "$(json_escape "$mode")",
  "duration_value": ${dur_val:-60},
  "interval_sec": ${int_sec:-1},
  "probe_mode": "$(json_escape "$probe_mode")",
  "wan_iface": "$(json_escape "$wan_iface")",
  "auto_gateway": $(json_bool_value "$auto_gw"),
  "on_drop_traceroute": $(json_bool_value "$on_drop_tr"),
  "storage_policy": "$(json_escape "$storage_pol")",
  "started_at": ${started_at:-0},
  "stop_at": ${stop_at:-0},
  "remaining_sec": ${rem_sec},
  "targets_raw": "$(json_escape "$targets_cfg")",
  "hardware": {
    "tier": "$(json_escape "$tier")",
    "label": "$(json_escape "$label")",
    "persist_dir": "$(json_escape "$persist_dir")",
    "can_persist": $(json_bool_value "$can_persist"),
    "mem_kb": ${mem_kb},
    "overlay_kb": ${overlay_kb},
    "ram_bytes": ${ram_bytes},
    "fine_max": ${fine_max},
    "minute_max": ${min_max},
    "events_max": ${evt_max}
  },
  "verdict": {
    "code": "$(json_escape "$verdict_code")",
    "text": "$(json_escape "$verdict_text")",
    "wan_rx_mbps": ${wan_rx_mbps:-0},
    "wan_tx_mbps": ${wan_tx_mbps:-0},
    "trace_hint": "$(json_escape "$trace_hint")"
  },
  "summary": {
    "total_samples": ${total_samples},
    "total_incidents": ${total_incidents},
    "worst_gap_sec": ${worst_gap:-0},
    "avg_jitter_ms": ${avg_jit:-0.0}
  },
  "targets": [${targets_json}],
  "incidents": [${events_json}]
}
EOF
	mv "${status_file}.tmp.$$" "$status_file" 2>/dev/null || true
}

netwatch_collect_tick() {
	netwatch_ensure_config
	local ram_dir state_dir tier_info fine_max min_max evt_max
	local now enabled mode stop_at int_sec probe_mode wan_req auto_gw on_drop_tr targets_raw
	local wan_info wan_iface l3_dev phys_dev wan_ip wan_uptime gw_ip
	local cnt_info rx_bytes tx_bytes car car_chg crc_err rx_drop link_speed
	local wan_rx_mbps="0.0" wan_tx_mbps="0.0" wan_saturated="0"
	local prev_wan_file prev_ts prev_rx prev_tx prev_ip prev_chg prev_crc prev_up dt
	local sqm_info sqm_dl sqm_ul phy_flap="0" pppoe_reset="0"
	local all_list entry host label proto port is_gw eff_proto
	local targets_json="" first_t=1
	local anchor_total=0 anchor_down=0 custom_down=0 gw_down=0 udp_only_issue=0 route_shift_tick=0 any_issue=0
	local affected_list="" proto_affected="" udp_affected_list="" udp_proto_affected="" tick_peak_ms="0.0" tick_max_jit="0.0" tick_loss_pct="0"
	local primary_icmp="0.0" secondary_icmp="0.0" primary_udp="0.0" primary_jit="0.0"
	local ext_count=0 ext_loss_sum=0
	local verdict_code="HEALTHY" verdict_text="Internet Estável • Sem quedas ou oscilações relevantes"
	local running="0" completed="0" trace_hint=""

	ram_dir="$(_netwatch_ram_dir)"
	state_dir="${ram_dir}/state"
	mkdir -p "$ram_dir" "$state_dir" 2>/dev/null || true

	now="$(_netwatch_now)"
	local env_cache="${state_dir}/tick_env.cache"
	local env_loaded=0 _tab _t1 _t2 _t3 _trest
	_tab="$(printf '\t')"
	int_sec="1"

	if { [ -z "${ARK_ROOT:-}" ] || [ "${ARK_NETWATCH_TEST_ENV_CACHE:-0}" = "1" ]; } && [ -s "$env_cache" ]; then
		local cache_ts=0 c_en c_md c_sa c_pm c_wr c_ag c_ot c_fm c_mm c_em c_wi c_l3 c_ph c_ip c_up c_gw c_dl c_ul c_tr c_ti
		{
			IFS="$_tab" read -r cache_ts c_en c_md c_sa c_pm c_wr c_ag c_ot c_fm c_mm c_em c_wi c_l3 c_ph c_ip c_up c_gw c_dl c_ul
			IFS= read -r c_tr
			IFS= read -r c_ti
		} < "$env_cache" 2>/dev/null || cache_ts=0
		case "$cache_ts" in ''|*[!0-9]*) cache_ts=0 ;; esac
		if [ "$cache_ts" -gt 0 ] && [ $((now - cache_ts)) -lt 15 ] && [ $((now - cache_ts)) -ge 0 ] && [ -n "$c_tr" ] && [ -n "$c_ti" ] && [ -n "$c_l3" ] && { [ -n "$c_ip" ] || [ -n "$c_gw" ]; }; then
			enabled="$c_en"; mode="$c_md"; stop_at="$c_sa"; probe_mode="$c_pm"
			wan_req="$c_wr"; auto_gw="$c_ag"; on_drop_tr="$c_ot"
			fine_max="$c_fm"; min_max="$c_mm"; evt_max="$c_em"
			wan_iface="$c_wi"; l3_dev="$c_l3"; phys_dev="$c_ph"; wan_ip="$c_ip"; wan_uptime="$c_up"; gw_ip="$c_gw"
			sqm_dl="$c_dl"; sqm_ul="$c_ul"
			targets_raw="$c_tr"; tier_info="$c_ti"
			env_loaded=1
		fi
	fi

	if [ "$env_loaded" = "0" ]; then
		enabled="$(_netwatch_uci_get enabled '0')"
		mode="$(_netwatch_uci_get mode 'continuous')"
		stop_at="$(_netwatch_uci_get stop_at '0')"
		probe_mode="$(_netwatch_uci_get probe_mode 'both')"
		case "$probe_mode" in both|icmp) ;; *) probe_mode="both" ;; esac
		wan_req="$(_netwatch_uci_get wan_iface 'auto')"
		auto_gw="$(_netwatch_uci_get auto_gateway '1')"
		on_drop_tr="$(_netwatch_uci_get on_drop_traceroute '1')"
		targets_raw="$(_netwatch_uci_get targets "$_NETWATCH_DEFAULT_TARGETS")"

		tier_info="$(netwatch_detect_storage_tier)"
		IFS='|' read -r _t1 _t2 _t3 fine_max min_max evt_max _trest <<EOF
$tier_info
EOF

		wan_info="$(_netwatch_resolve_wan "$wan_req")"
		IFS='|' read -r wan_iface l3_dev phys_dev wan_ip wan_uptime gw_ip <<EOF
$wan_info
EOF

		local sys_up
		sys_up="$(_netwatch_sys_uptime_sec)"
		if [ "$sys_up" -lt 90 ] && [ -z "$wan_ip" ] && [ -z "$gw_ip" ]; then
			_netwatch_invalidate_env_cache
			if [ "$enabled" = "1" ] || _netwatch_daemon_running; then
				running="1"
			fi
			if [ ! -s "${ram_dir}/status.json" ]; then
				_netwatch_write_status_json "$ram_dir" "$tier_info" "$now" "$running" "0" "IDLE" \
					"Aguardando conexão inicial da WAN (PPPoE/DHCP) pós-boot..." "$wan_iface" "0.00" "0.00" "" ""
			fi
			return 0
		fi

		sqm_info="$(_netwatch_sqm_limits_kbps "$wan_iface")"
		IFS='|' read -r sqm_dl sqm_ul <<EOF
$sqm_info
EOF

		if { [ -z "${ARK_ROOT:-}" ] || [ "${ARK_NETWATCH_TEST_ENV_CACHE:-0}" = "1" ]; } && [ -n "$l3_dev" ] && { [ -n "$wan_ip" ] || [ -n "$gw_ip" ]; }; then
			{
				printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
					"$now" "$enabled" "$mode" "$stop_at" "$probe_mode" "$wan_req" "$auto_gw" "$on_drop_tr" \
					"$fine_max" "$min_max" "$evt_max" "$wan_iface" "$l3_dev" "$phys_dev" "$wan_ip" "$wan_uptime" "$gw_ip" \
					"$sqm_dl" "$sqm_ul"
				printf '%s\n' "$targets_raw"
				printf '%s\n' "$tier_info"
			} > "${env_cache}.tmp.$$" 2>/dev/null && mv "${env_cache}.tmp.$$" "$env_cache" 2>/dev/null || true
		fi
	fi

	if [ "$enabled" = "1" ] || _netwatch_daemon_running; then
		running="1"
	fi

	cnt_info="$(_netwatch_read_wan_counters "$l3_dev" "$phys_dev")"
	IFS='|' read -r rx_bytes tx_bytes car car_chg crc_err rx_drop link_speed <<EOF
$cnt_info
EOF

	prev_wan_file="${state_dir}/wan.prev"
	if [ -s "$prev_wan_file" ]; then
		IFS='|' read -r prev_ts prev_rx prev_tx prev_ip prev_chg prev_crc prev_up < "$prev_wan_file"
		dt=$((now - prev_ts))
		if [ "$dt" -ge 1 ] && [ "$dt" -le 60 ] && [ "$rx_bytes" -ge "${prev_rx:-0}" ] 2>/dev/null && [ "$tx_bytes" -ge "${prev_tx:-0}" ] 2>/dev/null; then
			wan_rx_mbps="$(awk -v d="$((rx_bytes - prev_rx))" -v s="$dt" 'BEGIN{printf "%.2f", (d*8)/(s*1000000)}')"
			wan_tx_mbps="$(awk -v d="$((tx_bytes - prev_tx))" -v s="$dt" 'BEGIN{printf "%.2f", (d*8)/(s*1000000)}')"
		fi
		local _wan_proto _is_pppoe_wan=0
		_wan_proto="$(uci -q get "network.${wan_iface}.proto" 2>/dev/null || true)"
		case "${_wan_proto}:${l3_dev}" in
			pppoe:*|*:pppoe-*) _is_pppoe_wan=1 ;;
		esac
		if [ "$_is_pppoe_wan" = "1" ]; then
			if [ -n "$prev_ip" ] && [ -n "$wan_ip" ] && [ "$prev_ip" != "$wan_ip" ]; then
				pppoe_reset=1
			fi
			if [ "${prev_up:-0}" -ge 30 ] 2>/dev/null && [ "${wan_uptime:-0}" -lt 15 ] 2>/dev/null; then
				pppoe_reset=1
			fi
		fi
		if [ "$car_chg" -gt "${prev_chg:-0}" ] 2>/dev/null || [ "$crc_err" -gt "${prev_crc:-0}" ] 2>/dev/null; then
			phy_flap=1
		fi
	fi
	[ "$car" = "0" ] && phy_flap=1
	printf '%s|%s|%s|%s|%s|%s|%s\n' "$now" "$rx_bytes" "$tx_bytes" "$wan_ip" "$car_chg" "$crc_err" "$wan_uptime" > "$prev_wan_file"

	wan_saturated="$(awk -v rx="$wan_rx_mbps" -v tx="$wan_tx_mbps" -v sdl="$sqm_dl" -v sul="$sqm_ul" 'BEGIN {
		if (sdl > 0 && (rx * 1000) >= (sdl * 0.80)) { print 1; exit }
		if (sul > 0 && (tx * 1000) >= (sul * 0.80)) { print 1; exit }
		if (sdl == 0 && (rx >= 150.0 || tx >= 150.0)) { print 1; exit }
		print 0
	}')"

	all_list="$targets_raw"
	if [ "$auto_gw" = "1" ] && [ -n "$gw_ip" ] && _netwatch_valid_host "$gw_ip"; then
		case ";$all_list;" in
			*";${gw_ip}|"*) ;;
			*) all_list="${all_list};${gw_ip}|Gateway / ONT|icmp|53" ;;
		esac
	fi

	# Parallel simultaneous probing across all configured targets & protocols
	rm -f "${state_dir}/p_"*.icmp "${state_dir}/p_"*.udp 2>/dev/null || true
	local old_ifs="$IFS"
	local p_idx=0 p_pids="" p_host p_lbl p_proto p_port
	IFS=';'
	for entry in $all_list; do
		[ -n "$entry" ] || continue
		p_idx=$((p_idx + 1))
		IFS='|' read -r p_host p_lbl p_proto p_port <<EOF
$entry
EOF
		[ "$probe_mode" = "icmp" ] && p_proto="icmp"
		(
			local _pi="" _pu=""
			if [ "$p_proto" = "both" ] || [ "$p_proto" = "icmp" ]; then
				(_netwatch_probe_icmp "$p_host" "$l3_dev" || true) > "${state_dir}/p_${p_idx}.icmp" &
				_pi=$!
			fi
			if [ "$p_proto" = "both" ] || [ "$p_proto" = "udp" ]; then
				(_netwatch_probe_udp "$p_host" "$p_port" "$l3_dev" || true) > "${state_dir}/p_${p_idx}.udp" &
				_pu=$!
			fi
			[ -n "$_pi" ] && wait "$_pi" 2>/dev/null || true
			[ -n "$_pu" ] && wait "$_pu" 2>/dev/null || true
		) &
		p_pids="${p_pids} $!"
		IFS=';'
	done
	IFS="$old_ifs"
	local _wpid
	for _wpid in $p_pids; do
		wait "$_wpid" 2>/dev/null || true
	done

	local t_count=0 t_loss_sum=0 t_jit_sum="0.0" a_idx=0
	IFS=';'
	for entry in $all_list; do
		[ -n "$entry" ] || continue
		a_idx=$((a_idx + 1))
		IFS='|' read -r host label proto port <<EOF
$entry
EOF
		eff_proto="$proto"
		[ "$probe_mode" = "icmp" ] && eff_proto="icmp"
		is_gw=0
		[ -n "$gw_ip" ] && [ "$host" = "$gw_ip" ] && is_gw=1
		local is_anchor=0
		if [ "$is_gw" = "0" ]; then
			case "$host" in
				1.1.1.1|8.8.8.8|9.9.9.9|1.0.0.1|8.8.4.4) is_anchor=1 ;;
			esac
		fi

		local tkey st_file win_file
		tkey="$(_netwatch_target_key "${host}_${port}")"
		st_file="${state_dir}/t_${tkey}.state"
		win_file="${state_dir}/t_${tkey}.win"

		local s_total=0 s_icmp_ok=0 s_icmp_fail=0 s_udp_ok=0 s_udp_fail=0 s_streak=0 s_max_streak=0
		local s_last_rtt="0.0" s_jit="0.0" s_last_ttl="0" s_ttl_shifts=0 s_sum_rtt="0.0" s_rwin=""
		if [ -s "$st_file" ]; then
			IFS='|' read -r s_total s_icmp_ok s_icmp_fail s_udp_ok s_udp_fail s_streak s_max_streak s_last_rtt s_jit s_last_ttl s_ttl_shifts s_sum_rtt s_rwin < "$st_file"
		fi
		case "$s_rwin" in *[!0123]*) s_rwin="" ;; esac
		s_total=$((s_total + 1))

		local icmp_st="SKIP" icmp_ms="0.0" ttl="0"
		local udp_st="SKIP" udp_ms="0.0" udp_detail="SKIP"
		local tick_failed=0 tick_ttl_chg=0

		if [ "$eff_proto" = "both" ] || [ "$eff_proto" = "icmp" ]; then
			if [ -s "${state_dir}/p_${a_idx}.icmp" ]; then
				IFS='|' read -r icmp_st icmp_ms ttl < "${state_dir}/p_${a_idx}.icmp"
			else
				icmp_st="DOWN"; icmp_ms="0"; ttl="0"
			fi
			rm -f "${state_dir}/p_${a_idx}.icmp" 2>/dev/null || true
			if [ "$icmp_st" = "OK" ]; then
				s_icmp_ok=$((s_icmp_ok + 1))
				if [ "${ttl:-0}" -gt 0 ] 2>/dev/null && [ "${s_last_ttl:-0}" -gt 0 ] 2>/dev/null; then
					local ttl_diff=$((ttl - s_last_ttl))
					[ "$ttl_diff" -lt 0 ] && ttl_diff=$((0 - ttl_diff))
					if [ "$ttl_diff" -ge 2 ]; then
						s_ttl_shifts=$((s_ttl_shifts + 1))
						tick_ttl_chg=1
						route_shift_tick=1
					fi
				fi
				[ "${ttl:-0}" -gt 0 ] 2>/dev/null && s_last_ttl="$ttl"
				if [ "$s_icmp_ok" -gt 1 ]; then
					s_jit="$(awk -v j="${s_jit:-0}" -v r="$icmp_ms" -v p="${s_last_rtt:-$icmp_ms}" 'BEGIN {
						d = r - p; if (d < 0) d = -d;
						nj = j + (d - j) / 16.0;
						printf "%.2f", nj
					}')"
				fi
				s_last_rtt="$icmp_ms"
				s_sum_rtt="$(awk -v s="${s_sum_rtt:-0}" -v r="$icmp_ms" 'BEGIN{printf "%.2f", s + r}')"
			else
				s_icmp_fail=$((s_icmp_fail + 1))
				tick_failed=1
			fi
		fi

		if [ "$eff_proto" = "both" ] || [ "$eff_proto" = "udp" ]; then
			if [ -s "${state_dir}/p_${a_idx}.udp" ]; then
				IFS='|' read -r udp_st udp_ms udp_detail < "${state_dir}/p_${a_idx}.udp"
			else
				udp_st="DOWN"; udp_ms="0"; udp_detail="TIMEOUT"
			fi
			rm -f "${state_dir}/p_${a_idx}.udp" 2>/dev/null || true
			if [ "$udp_st" = "OK" ]; then
				s_udp_ok=$((s_udp_ok + 1))
				if [ "$eff_proto" = "udp" ]; then
					if [ "$s_udp_ok" -gt 1 ]; then
						s_jit="$(awk -v j="${s_jit:-0}" -v r="$udp_ms" -v p="${s_last_rtt:-$udp_ms}" 'BEGIN {
							d = r - p; if (d < 0) d = -d;
							printf "%.2f", j + (d - j) / 16.0
						}')"
					fi
					s_last_rtt="$udp_ms"
					s_sum_rtt="$(awk -v s="${s_sum_rtt:-0}" -v r="$udp_ms" 'BEGIN{printf "%.2f", s + r}')"
				fi
			else
				s_udp_fail=$((s_udp_fail + 1))
				if [ "$eff_proto" = "udp" ]; then
					tick_failed=1
				elif [ "$icmp_st" = "OK" ]; then
					udp_only_issue=1
					any_issue=1
					udp_affected_list="${udp_affected_list:+${udp_affected_list}, }${label}"
					[ -z "$udp_proto_affected" ] && udp_proto_affected="UDP:${port}"
				fi
			fi
		fi

		if [ "$tick_failed" = "1" ]; then
			s_streak=$((s_streak + 1))
			[ "$s_streak" -gt "$s_max_streak" ] && s_max_streak="$s_streak"
			any_issue=1
			affected_list="${affected_list:+${affected_list}, }${label}"
			[ -z "$proto_affected" ] && proto_affected="$(printf '%s' "$eff_proto" | tr 'a-z' 'A-Z')"
			[ "$is_gw" = "1" ] && gw_down=1
			if [ "$is_anchor" = "1" ]; then
				anchor_total=$((anchor_total + 1))
				anchor_down=$((anchor_down + 1))
			elif [ "$is_gw" = "0" ]; then
				custom_down=$((custom_down + 1))
			fi
		else
			s_streak=0
			[ "$is_anchor" = "1" ] && anchor_total=$((anchor_total + 1))
		fi

		local ref_ms="$icmp_ms"
		[ "$eff_proto" = "udp" ] && ref_ms="$udp_ms"
		local p95_ms="0.0"
		if [ "$tick_failed" = "0" ] && [ "$(awk -v v="$ref_ms" 'BEGIN{print (v>0)?1:0}')" = "1" ]; then
			p95_ms="$(_netwatch_update_p95 "$win_file" "$ref_ms")"
		elif [ -s "$win_file" ]; then
			p95_ms="$(_netwatch_update_p95 "$win_file" "0")"
		fi

		local icmp_loss_pct=0 udp_loss_pct=0 t_loss=0
		if [ $((s_icmp_ok + s_icmp_fail)) -gt 0 ]; then
			icmp_loss_pct="$(awk -v f="$s_icmp_fail" -v t="$((s_icmp_ok + s_icmp_fail))" 'BEGIN{printf "%.1f", (f*100.0)/t}')"
		fi
		if [ $((s_udp_ok + s_udp_fail)) -gt 0 ]; then
			udp_loss_pct="$(awk -v f="$s_udp_fail" -v t="$((s_udp_ok + s_udp_fail))" 'BEGIN{printf "%.1f", (f*100.0)/t}')"
		fi
		t_loss="$icmp_loss_pct"
		[ "$eff_proto" = "udp" ] && t_loss="$udp_loss_pct"
		local max_gap_sec=$((s_max_streak * int_sec))

		# High latency / jitter spike detection even with 0% packet loss
		if [ "$tick_failed" = "0" ] && [ "$(awk -v r="$ref_ms" -v j="$s_jit" 'BEGIN{print (r>=120.0 || j>=25.0)?1:0}')" = "1" ]; then
			any_issue=1
			[ -z "$affected_list" ] && affected_list="$label"
			[ -z "$proto_affected" ] && proto_affected="$(printf '%s' "$eff_proto" | tr 'a-z' 'A-Z')"
		fi

		if [ "$is_gw" = "0" ]; then
			ext_count=$((ext_count + 1))
			if [ "$tick_failed" = "1" ]; then
				ext_loss_sum=$((ext_loss_sum + 100))
			elif [ "$udp_st" = "DOWN" ]; then
				ext_loss_sum=$((ext_loss_sum + 50))
			fi
			if [ "$ext_count" = "1" ]; then
				primary_icmp="$icmp_ms"
				primary_udp="$udp_ms"
				primary_jit="$s_jit"
			elif [ "$ext_count" = "2" ]; then
				secondary_icmp="$icmp_ms"
			fi
		elif [ "$first_t" = "1" ]; then
			primary_icmp="$icmp_ms"
			primary_udp="$udp_ms"
			primary_jit="$s_jit"
		fi
		tick_peak_ms="$(awk -v a="$tick_peak_ms" -v b="$ref_ms" -v c="$udp_ms" 'BEGIN{m=a; if(b>m)m=b; if(c>m)m=c; printf "%.1f", m}')"
		tick_max_jit="$(awk -v a="$tick_max_jit" -v b="$s_jit" 'BEGIN{printf "%.1f", (b>a?b:a)}')"
		t_count=$((t_count + 1))
		[ "$tick_failed" = "1" ] && t_loss_sum=$((t_loss_sum + 100))
		t_jit_sum="$(awk -v a="$t_jit_sum" -v b="$s_jit" 'BEGIN{printf "%.2f", a+b}')"

		local r_ch="0"
		if [ "$tick_failed" = "1" ] && [ "$udp_st" = "DOWN" ]; then
			r_ch="3"
		elif [ "$tick_failed" = "1" ]; then
			r_ch="1"
		elif [ "$udp_st" = "DOWN" ]; then
			r_ch="2"
		fi
		local rwin_stats recent_samples=0 recent_drops=0 recent_loss_pct="0.0"
		rwin_stats="$(awk -v w="${s_rwin}${r_ch}" 'BEGIN {
			n = length(w);
			if (n > 60) { w = substr(w, n - 59); n = 60 }
			d = 0;
			for (i = 1; i <= n; i++) {
				c = substr(w, i, 1);
				if (c != "0") d++;
			}
			pct = (n > 0) ? ((d * 100.0) / n) : 0.0;
			printf "%s|%d|%d|%.1f", w, n, d, pct
		}')"
		IFS='|' read -r s_rwin recent_samples recent_drops recent_loss_pct <<EOF
$rwin_stats
EOF

		printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
			"$s_total" "$s_icmp_ok" "$s_icmp_fail" "$s_udp_ok" "$s_udp_fail" \
			"$s_streak" "$s_max_streak" "$s_last_rtt" "$s_jit" "$s_last_ttl" "$s_ttl_shifts" "$s_sum_rtt" "$s_rwin" > "$st_file"

		local t_state="online"
		if [ "$tick_failed" = "1" ]; then
			t_state="down"
		elif [ "$udp_st" = "DOWN" ] || [ "$(awk -v r="$ref_ms" -v j="$s_jit" 'BEGIN{print (r>=120.0 || j>=25.0)?1:0}')" = "1" ]; then
			t_state="degraded"
		fi

		local t_item
		t_item="$(printf '{"host":"%s","label":"%s","proto":"%s","port":%s,"is_gateway":%s,"is_anchor":%s,"state":"%s","icmp_ms":%s,"udp_ms":%s,"udp_detail":"%s","jitter_ms":%s,"p95_ms":%s,"icmp_loss_pct":%s,"udp_loss_pct":%s,"ttl":%s,"ttl_shifts":%s,"max_gap_sec":%s,"samples":%s,"recent_loss_pct":%s,"recent_drops":%s,"recent_samples":%s,"streak":%s}' \
			"$(json_escape "$host")" "$(json_escape "$label")" "$(json_escape "$eff_proto")" "$port" \
			"$(json_bool_value "$is_gw")" "$(json_bool_value "$is_anchor")" "$t_state" \
			"${icmp_ms:-0}" "${udp_ms:-0}" "$(json_escape "$udp_detail")" "${s_jit:-0}" "${p95_ms:-0}" \
			"$icmp_loss_pct" "$udp_loss_pct" "${ttl:-0}" "$s_ttl_shifts" "$max_gap_sec" "$s_total" \
			"${recent_loss_pct:-0}" "${recent_drops:-0}" "${recent_samples:-0}" "${s_streak:-0}")"
		if [ "$first_t" = "1" ]; then
			targets_json="$t_item"
			first_t=0
		else
			targets_json="${targets_json},${t_item}"
		fi
		IFS=';'
	done
	IFS="$old_ifs"

	if [ "$ext_count" -gt 0 ]; then
		tick_loss_pct=$((ext_loss_sum / ext_count))
	elif [ "$t_count" -gt 0 ]; then
		tick_loss_pct=$((t_loss_sum / t_count))
	fi
	[ "$gw_down" = "1" ] && [ "$anchor_down" -gt 0 ] && tick_loss_pct=100
	local avg_jit="0.0"
	[ "$t_count" -gt 0 ] && avg_jit="$(awk -v s="$t_jit_sum" -v c="$t_count" 'BEGIN{printf "%.1f", s/c}')"

	# Forensic root-cause classification
	if [ "$phy_flap" = "1" ]; then
		verdict_code="LOCAL_LINK_FLAP"
		verdict_text="Queda Física na Porta WAN/Cabo (link oscilou ou erro CRC=${crc_err})"
	elif [ "$pppoe_reset" = "1" ]; then
		verdict_code="PPPOE_SESSION_RESET"
		verdict_text="Operadora derrubou ou renovou sessão WAN/PPPoE (IP atual: ${wan_ip:-—})"
	elif [ "$gw_down" = "1" ] && [ "$anchor_down" -gt 0 ]; then
		verdict_code="ONT_GATEWAY_DOWN"
		verdict_text="Queda Local / ONT / Modem (${gw_ip} e internet externa indisponíveis juntos)"
	elif [ "$anchor_total" -gt 0 ] && [ "$anchor_down" -eq "$anchor_total" ]; then
		verdict_code="ISP_OUTAGE"
		verdict_text="Queda ou Perda na Operadora (ISP) — múltiplos alvos externos falharam juntos"
	elif [ "$udp_only_issue" = "1" ] && [ "$anchor_down" -eq 0 ] && [ "$wan_saturated" != "1" ]; then
		verdict_code="UDP_THROTTLE_CGNAT"
		verdict_text="Gargalo ou Bloqueio UDP/CGNAT (ICMP passou, mas UDP sofreu perda)"
		affected_list="$udp_affected_list"
		proto_affected="${udp_proto_affected:-UDP}"
	elif [ "$any_issue" = "1" ] && [ "$wan_saturated" = "1" ]; then
		verdict_code="LOCAL_BUFFERBLOAT"
		verdict_text="Oscilação por Saturação Local de Banda (RX ${wan_rx_mbps} / TX ${wan_tx_mbps} Mbps)"
		[ -z "$affected_list" ] && affected_list="$udp_affected_list"
		[ -z "$proto_affected" ] && proto_affected="$udp_proto_affected"
	elif [ "$any_issue" = "1" ] && [ "$route_shift_tick" = "1" ]; then
		verdict_code="ROUTE_SHIFT"
		verdict_text="Desvio de Rota na Operadora detectado (alteração de saltos TTL durante oscilação)"
	elif [ "$custom_down" -gt 0 ] && [ "$anchor_down" -eq 0 ]; then
		verdict_code="TARGET_ONLY"
		verdict_text="Sua Internet está OK • Perda isolada apenas no servidor (${affected_list})"
	elif [ "$any_issue" = "1" ]; then
		verdict_code="DEGRADED"
		[ -z "$affected_list" ] && affected_list="$udp_affected_list"
		[ -z "$proto_affected" ] && proto_affected="$udp_proto_affected"
		verdict_text="Oscilação ou perda parcial detectada (${affected_list:-latência elevada})"
	fi

	local open_file="${state_dir}/open_incident.state"
	local events_file="${ram_dir}/events.tsv"
	if [ "$verdict_code" = "ISP_OUTAGE" ] && [ -s "$open_file" ]; then
		local _chk_s _chk_l _chk_code _chk_a _chk_p _chk_lo _chk_pk _chk_j _chk_w _chk_sum _chk_tr
		IFS='|' read -r _chk_s _chk_l _chk_code _chk_a _chk_p _chk_lo _chk_pk _chk_j _chk_w _chk_sum _chk_tr < "$open_file"
		if [ "$_chk_code" = "PPPOE_SESSION_RESET" ] && { [ -z "$wan_ip" ] || [ "${wan_uptime:-0}" = "0" ]; }; then
			verdict_code="PPPOE_SESSION_RESET"
			[ -n "$_chk_sum" ] && verdict_text="$_chk_sum"
		fi
	fi

	# Fine series (7 cols) & mathematically accurate minute aggregation (9 cols)
	local fine_file="${ram_dir}/fine.csv"
	local tmp_f="${fine_file}.tmp.$$"
	printf '%s,%s,%s,%s,%s,%s,%s\n' "$now" "$verdict_code" "$primary_icmp" "$primary_udp" "$primary_jit" "$tick_loss_pct" "$secondary_icmp" >> "$fine_file"
	tail -n "$fine_max" "$fine_file" > "$tmp_f" 2>/dev/null && mv "$tmp_f" "$fine_file" 2>/dev/null || true
	_netwatch_append_minute "$ram_dir" "$min_max" "$now" "$verdict_code" "$primary_icmp" "$primary_udp" "$primary_jit" "$tick_loss_pct" "$secondary_icmp"

	# Update global stats (worst_gap_sec | avg_jitter_ms)
	local prev_worst=0
	[ -s "${state_dir}/global.stats" ] && prev_worst="$(awk -F'|' '{print $1}' "${state_dir}/global.stats" 2>/dev/null || printf '0')"
	case "$prev_worst" in ''|*[!0-9]*) prev_worst=0 ;; esac
	[ -f "${ram_dir}/last_trace.txt" ] && trace_hint="$(cat "${ram_dir}/last_trace.txt" 2>/dev/null || true)"

	if [ "$verdict_code" != "HEALTHY" ]; then
		_netwatch_invalidate_env_cache
		local wan_snap="↓${wan_rx_mbps} / ↑${wan_tx_mbps} Mbps"
		if [ -s "$open_file" ]; then
			local o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr
			IFS='|' read -r o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr < "$open_file"
			local cur_dur=$((now - o_start + int_sec))
			[ "$cur_dur" -gt "$prev_worst" ] && prev_worst="$cur_dur"
			o_peak="$(awk -v a="${o_peak:-0}" -v b="$tick_peak_ms" 'BEGIN{printf "%.1f", (b>a?b:a)}')"
			o_jit="$(awk -v a="${o_jit:-0}" -v b="$tick_max_jit" 'BEGIN{printf "%.1f", (b>a?b:a)}')"
			[ "$tick_loss_pct" -gt "${o_loss:-0}" ] 2>/dev/null && o_loss="$tick_loss_pct"
			# Smart On-Drop Traceroute (cooldown 10 min)
			if [ "$on_drop_tr" = "1" ] && [ "$cur_dur" -ge "$((int_sec * 2))" ]; then
				case "$verdict_code" in
					ISP_OUTAGE|TARGET_ONLY|UDP_THROTTLE_CGNAT|ROUTE_SHIFT|DEGRADED)
						local last_tr_ts=0 tr_target
						[ -s "${state_dir}/last_trace.ts" ] && read -r last_tr_ts < "${state_dir}/last_trace.ts" || last_tr_ts=0
						case "$last_tr_ts" in ''|*[!0-9]*) last_tr_ts=0 ;; esac
						if [ $((now - last_tr_ts)) -ge 600 ]; then
							printf '%s\n' "$now" > "${state_dir}/last_trace.ts"
							tr_target="$(printf '%s' "$targets_raw" | cut -d';' -f1 | cut -d'|' -f1)"
							if [ -x "${ARK_ROOT:-}/tmp/ark_mock_traceroute" ]; then
								_netwatch_run_ondrop_trace "$tr_target" "$l3_dev" "$ram_dir"
							else
								(_netwatch_run_ondrop_trace "$tr_target" "$l3_dev" "$ram_dir") </dev/null >/dev/null 2>&1 &
							fi
							[ -f "${ram_dir}/last_trace.txt" ] && trace_hint="$(cat "${ram_dir}/last_trace.txt" 2>/dev/null || true)"
						fi
						;;
				esac
			fi
			printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
				"$o_start" "$now" "$verdict_code" "${affected_list:-$o_aff}" "${proto_affected:-$o_proto}" \
				"${o_loss:-0}" "$o_peak" "$o_jit" "$wan_snap" "$verdict_text" "$trace_hint" > "$open_file"
		else
			[ "$int_sec" -gt "$prev_worst" ] && prev_worst="$int_sec"
			printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
				"$now" "$now" "$verdict_code" "${affected_list:-—}" "${proto_affected:-ICMP}" \
				"$tick_loss_pct" "$tick_peak_ms" "$tick_max_jit" "$wan_snap" "$verdict_text" "$trace_hint" > "$open_file"
		fi
	else
		if [ -s "$open_file" ]; then
			local o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr o_dur
			IFS='|' read -r o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr < "$open_file"
			o_dur=$((now - o_start))
			[ "$o_dur" -lt "$int_sec" ] && o_dur="$int_sec"
			[ "$o_dur" -gt "$prev_worst" ] && prev_worst="$o_dur"
			[ -z "$o_tr" ] && [ -f "${ram_dir}/last_trace.txt" ] && o_tr="$(cat "${ram_dir}/last_trace.txt" 2>/dev/null || true)"
			printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
				"$o_start" "$now" "$o_dur" "$o_code" "$o_aff" "$o_proto" \
				"${o_loss:-0}" "${o_peak:-0}" "${o_jit:-0}" "$o_wan" "$o_sum" "$o_tr" >> "$events_file"
			tail -n "$evt_max" "$events_file" > "${events_file}.tmp.$$" 2>/dev/null && mv "${events_file}.tmp.$$" "$events_file" 2>/dev/null || true
			rm -f "$open_file" 2>/dev/null || true
		fi
	fi
	printf '%s|%s\n' "$prev_worst" "$avg_jit" > "${state_dir}/global.stats"

	case "$l3_dev" in
		pppoe-*)
			if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_NETWATCH_PASSIVE_PMTUD:-0}" = "1" ]; then
				local _pmtud_ts_file="${state_dir}/pmtud_passive.ts" _last_pmtud=0
				[ -s "$_pmtud_ts_file" ] && read -r _last_pmtud < "$_pmtud_ts_file" 2>/dev/null || _last_pmtud=0
				case "$_last_pmtud" in ''|*[!0-9]*) _last_pmtud=0 ;; esac
				if [ "$_last_pmtud" = "0" ] || [ $((now - _last_pmtud)) -ge 15 ]; then
					printf '%s\n' "$now" > "$_pmtud_ts_file" 2>/dev/null || true
					if ! command -v ark_pppoe_passive_mtu_heal >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/pppoe-turbo.sh" ]; then
						. "${ARK_LIB_DIR:-/usr/lib/ark}/pppoe-turbo.sh"
					fi
					command -v ark_pppoe_passive_mtu_heal >/dev/null 2>&1 && ark_pppoe_passive_mtu_heal "$wan_iface" >/dev/null 2>&1 || true
				fi
			fi
			;;
	esac

	# Check timed expiration (seconds / hours)
	if [ "$enabled" = "1" ] && [ "$stop_at" -gt 0 ] 2>/dev/null && [ "$now" -ge "$stop_at" ]; then
		_netwatch_uci_set enabled '0'
		_netwatch_uci_set stop_at '0'
		uci -q commit equipe_dashboard 2>/dev/null || true
		running="0"
		completed="1"
		if [ -s "$open_file" ]; then
			local o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr o_dur
			IFS='|' read -r o_start o_last o_code o_aff o_proto o_loss o_peak o_jit o_wan o_sum o_tr < "$open_file"
			o_dur=$((now - o_start + int_sec))
			printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
				"$o_start" "$now" "$o_dur" "$o_code" "$o_aff" "$o_proto" \
				"${o_loss:-0}" "${o_peak:-0}" "${o_jit:-0}" "$o_wan" "$o_sum" "$o_tr" >> "$events_file"
			rm -f "$open_file" 2>/dev/null || true
		fi
		netwatch_flush_persist >/dev/null 2>&1 || true
	fi

	_netwatch_write_status_json "$ram_dir" "$tier_info" "$now" "$running" "$completed" \
		"$verdict_code" "$verdict_text" "$wan_iface" "$wan_rx_mbps" "$wan_tx_mbps" "$targets_json" "$trace_hint"
}

netwatch_flush_persist() {
	netwatch_ensure_config
	local ram_dir tier_info tier persist_dir can_persist overlay_kb
	ram_dir="$(_netwatch_ram_dir)"
	tier_info="$(netwatch_detect_storage_tier)"
	tier="$(printf '%s' "$tier_info" | cut -d'|' -f1)"
	persist_dir="$(printf '%s' "$tier_info" | cut -d'|' -f3)"
	can_persist="$(printf '%s' "$tier_info" | cut -d'|' -f7)"
	overlay_kb="$(printf '%s' "$tier_info" | cut -d'|' -f9)"

	[ "$can_persist" = "1" ] && [ -n "$persist_dir" ] || return 0
	if [ "$tier" != "usb" ] && [ "${overlay_kb:-0}" -le 2048 ] 2>/dev/null; then
		return 0
	fi
	[ -d "$ram_dir" ] || return 0
	mkdir -p "$persist_dir" 2>/dev/null || return 0
	COPYFILE_DISABLE=1 tar -czf "${persist_dir}/snapshot.tar.gz.tmp" -C "$ram_dir" \
		$(for f in minute.csv fine.csv events.tsv status.json; do [ -f "$ram_dir/$f" ] && printf '%s ' "$f"; done) 2>/dev/null || true
	if [ -s "${persist_dir}/snapshot.tar.gz.tmp" ]; then
		mv "${persist_dir}/snapshot.tar.gz.tmp" "${persist_dir}/snapshot.tar.gz" 2>/dev/null || true
	else
		rm -f "${persist_dir}/snapshot.tar.gz.tmp" 2>/dev/null || true
	fi
}

netwatch_restore_persist() {
	local ram_dir tier_info persist_dir can_persist
	ram_dir="$(_netwatch_ram_dir)"
	mkdir -p "$ram_dir" "${ram_dir}/state" 2>/dev/null || true
	[ -s "${ram_dir}/minute.csv" ] && return 0
	tier_info="$(netwatch_detect_storage_tier)"
	persist_dir="$(printf '%s' "$tier_info" | cut -d'|' -f3)"
	can_persist="$(printf '%s' "$tier_info" | cut -d'|' -f7)"
	if [ "$can_persist" = "1" ] && [ -n "$persist_dir" ] && [ -s "${persist_dir}/snapshot.tar.gz" ]; then
		tar -xzf "${persist_dir}/snapshot.tar.gz" -C "$ram_dir" 2>/dev/null || true
	fi
}

_netwatch_daemon_running() {
	local pid_file pid
	pid_file="${ARK_ROOT:-}/tmp/ark-netwatch/daemon.pid"
	[ -f "$pid_file" ] || pid_file="/var/run/ark-netwatchd.pid"
	if [ -r "$pid_file" ]; then
		read -r pid < "$pid_file" 2>/dev/null || pid=""
		case "$pid" in ''|*[!0-9]*) return 1 ;; esac
		kill -0 "$pid" 2>/dev/null && return 0
	fi
	return 1
}

netwatch_status_json() {
	netwatch_ensure_config
	local ram_dir status_file
	ram_dir="$(_netwatch_ram_dir)"
	status_file="${ram_dir}/status.json"
	if [ -s "$status_file" ]; then
		cat "$status_file"
		return 0
	fi
	netwatch_restore_persist
	if [ -s "$status_file" ]; then
		cat "$status_file"
		return 0
	fi
	local tier_info now enabled wan_req running="0"
	tier_info="$(netwatch_detect_storage_tier)"
	now="$(_netwatch_now)"
	enabled="$(_netwatch_uci_get enabled '0')"
	wan_req="$(_netwatch_uci_get wan_iface 'auto')"
	_netwatch_daemon_running && running="1"
	mkdir -p "$ram_dir" "${ram_dir}/state" 2>/dev/null || true
	_netwatch_write_status_json "$ram_dir" "$tier_info" "$now" "$running" "0" \
		"IDLE" "Aguardando início ou primeira sonda" "$wan_req" "0.0" "0.0" "" ""
	cat "$status_file"
}

netwatch_history_json() {
	netwatch_ensure_config
	local window="${1:-5m}"
	local ram_dir now win_sec num_slots slot_sec win_start lbl_mode src_file
	local tz_off=0 points_json="" outages_json="" events_arr_json="" first_p=1 first_o=1
	local total_active_samples=0 total_window_drops=0
	local ev_file open_file ev_arg="" op_arg=""
	ram_dir="$(_netwatch_ram_dir)"
	now="$(_netwatch_now)"
	case "$window" in
		5m)  win_sec=300;    num_slots=150; lbl_mode="hms"; src_file="${ram_dir}/fine.csv" ;;
		15m) win_sec=900;    num_slots=180; lbl_mode="hms"; src_file="${ram_dir}/fine.csv" ;;
		1h)  win_sec=3600;   num_slots=120; lbl_mode="hm";  src_file="${ram_dir}/fine.csv" ;;
		6h)  win_sec=21600;  num_slots=120; lbl_mode="hm";  src_file="${ram_dir}/minute.csv" ;;
		24h) win_sec=86400;  num_slots=120; lbl_mode="hm";  src_file="${ram_dir}/minute.csv" ;;
		7d)  win_sec=604800; num_slots=168; lbl_mode="hm";  src_file="${ram_dir}/minute.csv" ;;
		*)   window="5m"; win_sec=300; num_slots=150; lbl_mode="hms"; src_file="${ram_dir}/fine.csv" ;;
	esac
	if [ ! -s "$src_file" ]; then
		case "$window" in
			5m|15m|1h) [ -s "${ram_dir}/minute.csv" ] && src_file="${ram_dir}/minute.csv" ;;
			*) [ -s "${ram_dir}/fine.csv" ] && src_file="${ram_dir}/fine.csv" ;;
		esac
	fi
	slot_sec=$((win_sec / num_slots))
	win_start=$((now - win_sec))

	tz_off="$(_netwatch_tz_offset)"

	if [ -s "$src_file" ]; then
		local sampled="${ram_dir}/hist_sample.$$"
		awk -F',' -v ws="$win_start" -v ss="$slot_sec" -v ns="$num_slots" -v tzo="$tz_off" -v lm="$lbl_mode" '
		function sev(code) {
			if (code == "ISP_OUTAGE" || code == "ONT_GATEWAY_DOWN" || code == "LOCAL_LINK_FLAP" || code == "PPPOE_SESSION_RESET") return 3;
			if (code != "HEALTHY" && code != "IDLE" && code != "NO_DATA") return 2;
			return 1;
		}
		function fmt_lbl(t,    tod, hh, mm, sec) {
			tod = (t + tzo) % 86400;
			if (tod < 0) tod += 86400;
			hh = int(tod / 3600);
			mm = int((tod % 3600) / 60);
			sec = tod % 60;
			if (lm == "hms") return sprintf("%02d:%02d:%02d", hh, mm, sec);
			return sprintf("%02d:%02d", hh, mm);
		}
		$1 >= ws {
			ts = $1 + 0;
			s = int((ts - ws) / ss);
			if (s < 0) s = 0;
			if (s >= ns) s = ns - 1;
			code = $2;
			i1 = $3 + 0;
			ud = $4 + 0;
			jt = $5 + 0;
			ls = $6 + 0;
			i2 = (NF >= 7 ? $7 + 0 : 0);
			cnt = (NF >= 8 && ($8 + 0) > 0) ? ($8 + 0) : 1;
			drp = (NF >= 9) ? ($9 + 0) : ((ls > 0) ? 1 : 0);
			rk = sev(code);

			s_cnt[s] += cnt;
			s_drp[s] += drp;
			s_lsum[s] += ls * cnt;
			if (i1 > 0) { ok1 = (cnt - drp > 0 ? cnt - drp : 1); s_i1sum[s] += i1 * ok1; s_i1w[s] += ok1; }
			if (i2 > 0) { ok2 = (cnt - drp > 0 ? cnt - drp : 1); s_i2sum[s] += i2 * ok2; s_i2w[s] += ok2; }
			if (ud > 0) { oku = (cnt - drp > 0 ? cnt - drp : 1); s_udsum[s] += ud * oku; s_udw[s] += oku; }
			if (!(s in s_jit) || jt > s_jit[s]) s_jit[s] = jt;

			if (!(s in s_rk) || rk > s_rk[s] || (rk == s_rk[s] && (drp > 0 || ls > s_maxls[s]))) {
				s_rk[s] = rk;
				s_code[s] = code;
				s_ts[s] = ts;
				s_maxls[s] = ls;
			}
			has_any = 1;
		}
		END {
			if (!has_any) exit;
			for (s = 0; s < ns; s++) {
				if (s_cnt[s] > 0) {
					ots = s_ts[s];
					ocode = s_code[s];
					ai1 = (s_i1w[s] > 0) ? (s_i1sum[s] / s_i1w[s]) : 0;
					ai2 = (s_i2w[s] > 0) ? (s_i2sum[s] / s_i2w[s]) : 0;
					aud = (s_udw[s] > 0) ? (s_udsum[s] / s_udw[s]) : 0;
					als = s_lsum[s] / s_cnt[s];
					mjt = s_jit[s] + 0;
					printf "%d,%s,%s,%.1f,%.1f,%.1f,%.1f,%.1f,%d,%d\n", ots, fmt_lbl(ots), ocode, ai1, ai2, aud, mjt, als, s_cnt[s], s_drp[s];
				} else {
					sts = ws + int((s + 0.5) * ss);
					printf "%d,%s,NO_DATA,0,0,0,0,0,0,0\n", sts, fmt_lbl(sts);
				}
			}
		}' "$src_file" > "$sampled" 2>/dev/null || true
		local ts lbl code icmp_ms icmp2_ms udp_ms jit_ms loss_pct scnt sdrp p_item o_item
		while IFS=',' read -r ts lbl code icmp_ms icmp2_ms udp_ms jit_ms loss_pct scnt sdrp; do
			[ -n "$ts" ] || continue
			total_active_samples=$((total_active_samples + ${scnt:-0}))
			total_window_drops=$((total_window_drops + ${sdrp:-0}))
			p_item="$(printf '{"ts":%s,"label":"%s","code":"%s","icmp_ms":%s,"icmp2_ms":%s,"udp_ms":%s,"jitter_ms":%s,"loss_pct":%s,"samples":%s,"drops":%s}' \
				"$ts" "$(json_escape "$lbl")" "$(json_escape "$code")" \
				"${icmp_ms:-0}" "${icmp2_ms:-0}" "${udp_ms:-0}" "${jit_ms:-0}" "${loss_pct:-0}" "${scnt:-0}" "${sdrp:-0}")"
			if [ "$first_p" = "1" ]; then points_json="$p_item"; first_p=0; else points_json="${points_json},${p_item}"; fi
			if [ "$code" != "HEALTHY" ] && [ "$code" != "NO_DATA" ] && [ "${scnt:-0}" -gt 0 ]; then
				o_item="$(printf '{"ts":%s,"label":"%s","code":"%s","loss_pct":%s,"drops":%s}' "$ts" "$(json_escape "$lbl")" "$(json_escape "$code")" "${loss_pct:-0}" "${sdrp:-0}")"
				if [ "$first_o" = "1" ]; then outages_json="$o_item"; first_o=0; else outages_json="${outages_json},${o_item}"; fi
			fi
		done < "$sampled"
		rm -f "$sampled" 2>/dev/null || true
	fi
	ev_file="${ram_dir}/events.tsv"
	open_file="${ram_dir}/state/open_incident"
	[ -s "$ev_file" ] && ev_arg="$ev_file"
	[ -s "$open_file" ] && op_arg="$open_file"
	if [ -n "$ev_arg" ] || [ -n "$op_arg" ]; then
		events_arr_json="$(LC_ALL=C awk -v ws="$win_start" -v now_ts="$now" -v ev_file="$ev_arg" -v op_file="$op_arg" '
		function ev_type(c) {
			if (c == "ISP_OUTAGE" || c == "ONT_GATEWAY_DOWN" || c == "LOCAL_LINK_FLAP" || c == "PPPOE_SESSION_RESET") return "I";
			return "W";
		}
		BEGIN {
			cnt = 0;
			if (ev_file != "") {
				while ((getline line < ev_file) > 0) {
					n = split(line, f, "\t");
					if (n < 4) continue;
					sts = f[1] + 0; ets = f[2] + 0; dur = f[3] + 0;
					if (sts <= 0 || ets < ws || sts > now_ts) continue;
					if (dur < 1) dur = 1;
					cnt++;
					items[cnt] = sprintf("[%d,%d,\"%s\"]", sts, dur, ev_type(f[4]));
				}
				close(ev_file);
			}
			if (op_file != "") {
				if ((getline line < op_file) > 0) {
					n = split(line, f, "|");
					if (n >= 3) {
						sts = f[1] + 0;
						dur = (now_ts - sts + 1);
						if (dur < 1) dur = 1;
						if (sts > 0 && now_ts >= ws && sts <= now_ts) {
							cnt++;
							items[cnt] = sprintf("[%d,%d,\"%s\"]", sts, dur, ev_type(f[3]));
						}
					}
				}
				close(op_file);
			}
			start_i = (cnt > 2000) ? (cnt - 2000 + 1) : 1;
			for (i = start_i; i <= cnt; i++) {
				printf "%s%s", (i == start_i ? "" : ","), items[i];
			}
		}' </dev/null 2>/dev/null || true)"
	fi
	printf '{"window":"%s","window_sec":%s,"slot_sec":%s,"active_samples":%s,"total_drops":%s,"timestamp":%s,"points":[%s],"outages":[%s],"events":[%s]}\n' \
		"$(json_escape "$window")" "$win_sec" "$slot_sec" "$total_active_samples" "$total_window_drops" "$now" "$points_json" "$outages_json" "$events_arr_json"
}

netwatch_config_set() {
	netwatch_ensure_config
	local kv k v val_targets
	for kv in "$@"; do
		k="${kv%%=*}"
		v="${kv#*=}"
		case "$k" in
			mode)
				case "$v" in
					seconds|hours|continuous) _netwatch_uci_set mode "$v" ;;
					*) echo "Modo inválido: $v" >&2; return 2 ;;
				esac
				;;
			duration_value)
				valid_uint_range "$v" 5 604800 || { echo "Duração inválida: $v" >&2; return 2; }
				_netwatch_uci_set duration_value "$v"
				;;
			interval_sec)
				case "$v" in
					1|2|5|10) _netwatch_uci_set interval_sec "1" ;;
					*) echo "Intervalo inválido (cadência fixa de 1s): $v" >&2; return 2 ;;
				esac
				;;
			probe_mode)
				case "$v" in
					both|icmp) _netwatch_uci_set probe_mode "$v" ;;
					*) echo "Modo de sonda inválido (use both ou icmp): $v" >&2; return 2 ;;
				esac
				;;
			wan_iface)
				printf '%s' "$v" | grep -Eq '^[A-Za-z0-9_.-]{1,24}$' || { echo "Interface WAN inválida" >&2; return 2; }
				_netwatch_uci_set wan_iface "$v"
				;;
			auto_gateway)
				case "$v" in 0|1) _netwatch_uci_set auto_gateway "$v" ;; *) return 2 ;; esac
				;;
			on_drop_traceroute)
				case "$v" in 0|1) _netwatch_uci_set on_drop_traceroute "$v" ;; *) return 2 ;; esac
				;;
			storage_policy)
				case "$v" in auto|ram|persist) _netwatch_uci_set storage_policy "$v" ;; *) return 2 ;; esac
				;;
			targets)
				val_targets="$(_netwatch_validate_targets "$v")" || { echo "Lista de endereços inválida" >&2; return 2; }
				_netwatch_uci_set targets "$val_targets"
				;;
		esac
	done

	_netwatch_uci_set interval_sec '1'
	uci -q commit equipe_dashboard 2>/dev/null || true
	_netwatch_invalidate_env_cache

	local ram_dir status_file
	ram_dir="$(_netwatch_ram_dir)"
	status_file="${ram_dir}/status.json"
	if [ -s "$status_file" ]; then
		local md dv pm ag ot sp tr
		md="$(_netwatch_uci_get mode 'continuous')"
		dv="$(_netwatch_uci_get duration_value '60')"
		pm="$(_netwatch_uci_get probe_mode 'both')"
		ag="$(json_bool_value "$(_netwatch_uci_get auto_gateway '1')")"
		ot="$(json_bool_value "$(_netwatch_uci_get on_drop_traceroute '1')")"
		sp="$(_netwatch_uci_get storage_policy 'auto')"
		tr="$(_netwatch_uci_get targets "$_NETWATCH_DEFAULT_TARGETS")"
		awk -v md="$md" -v dv="$dv" -v pm="$pm" -v ag="$ag" -v ot="$ot" -v sp="$sp" -v tr="$(json_escape "$tr")" '
		/^[[:space:]]*"mode":/ { print "  \"mode\": \"" md "\","; next }
		/^[[:space:]]*"duration_value":/ { print "  \"duration_value\": " dv ","; next }
		/^[[:space:]]*"probe_mode":/ { next }
		/^[[:space:]]*"interval_sec":/ { print "  \"interval_sec\": 1,"; print "  \"probe_mode\": \"" pm "\","; next }
		/^[[:space:]]*"auto_gateway":/ { print "  \"auto_gateway\": " ag ","; next }
		/^[[:space:]]*"on_drop_traceroute":/ { print "  \"on_drop_traceroute\": " ot ","; next }
		/^[[:space:]]*"storage_policy":/ { print "  \"storage_policy\": \"" sp "\","; next }
		/^[[:space:]]*"targets_raw":/ { print "  \"targets_raw\": \"" tr "\","; next }
		{ print }
		' "$status_file" > "${status_file}.tmp.$$" 2>/dev/null && mv "${status_file}.tmp.$$" "$status_file" 2>/dev/null || true
	fi

	if [ -z "${ARK_ROOT:-}" ] && [ "$(_netwatch_uci_get enabled '0')" = "1" ] && [ -x /etc/init.d/ark-netwatch ]; then
		/etc/init.d/ark-netwatch restart >/dev/null 2>&1 || true
	fi
	netwatch_status_json
}

netwatch_start() {
	netwatch_ensure_config
	local now mode dur_val stop_at
	now="$(_netwatch_now)"
	[ -n "${1:-}" ] && _netwatch_uci_set mode "$1"
	[ -n "${2:-}" ] && _netwatch_uci_set duration_value "$2"
	_netwatch_uci_set interval_sec '1'
	[ -n "${4:-}" ] && _netwatch_uci_set wan_iface "$4"
	if [ "${5:-}" = "both" ] || [ "${5:-}" = "icmp" ]; then
		_netwatch_uci_set probe_mode "$5"
	fi

	mode="$(_netwatch_uci_get mode 'continuous')"
	dur_val="$(_netwatch_uci_get duration_value '60')"
	case "$mode" in
		seconds)
			valid_uint_range "$dur_val" 5 604800 || dur_val=60
			stop_at=$((now + dur_val))
			;;
		hours)
			valid_uint_range "$dur_val" 1 720 || dur_val=1
			stop_at=$((now + dur_val * 3600))
			;;
		*)
			mode="continuous"
			stop_at=0
			;;
	esac
	_netwatch_uci_set mode "$mode"
	_netwatch_uci_set enabled '1'
	_netwatch_uci_set started_at "$now"
	_netwatch_uci_set stop_at "$stop_at"
	uci -q commit equipe_dashboard 2>/dev/null || true
	_netwatch_invalidate_env_cache

	netwatch_collect_tick
	if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-netwatch ]; then
		/etc/init.d/ark-netwatch enable >/dev/null 2>&1 || true
		/etc/init.d/ark-netwatch restart >/dev/null 2>&1 || true
	fi
	netwatch_status_json
}

netwatch_stop() {
	netwatch_ensure_config
	local ram_dir tier_info now wan_req
	_netwatch_uci_set enabled '0'
	_netwatch_uci_set stop_at '0'
	uci -q commit equipe_dashboard 2>/dev/null || true
	_netwatch_invalidate_env_cache
	if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-netwatch ]; then
		/etc/init.d/ark-netwatch stop >/dev/null 2>&1 || true
	fi
	netwatch_flush_persist >/dev/null 2>&1 || true
	ram_dir="$(_netwatch_ram_dir)"
	tier_info="$(netwatch_detect_storage_tier)"
	now="$(_netwatch_now)"
	wan_req="$(_netwatch_uci_get wan_iface 'auto')"
	if [ -s "${ram_dir}/status.json" ] && command -v sed >/dev/null 2>&1; then
		sed -e 's/"enabled": true/"enabled": false/' -e 's/"running": true/"running": false/' "${ram_dir}/status.json" > "${ram_dir}/status.json.tmp.$$" 2>/dev/null && mv "${ram_dir}/status.json.tmp.$$" "${ram_dir}/status.json" 2>/dev/null || true
	else
		_netwatch_write_status_json "$ram_dir" "$tier_info" "$now" "0" "0" "IDLE" "Monitoramento pausado" "$wan_req" "0.0" "0.0" "" ""
	fi
	netwatch_status_json
}

netwatch_clear() {
	netwatch_ensure_config
	local ram_dir tier_info persist_dir
	ram_dir="$(_netwatch_ram_dir)"
	rm -f "${ram_dir}/fine.csv" "${ram_dir}/minute.csv" "${ram_dir}/events.tsv" "${ram_dir}/status.json" "${ram_dir}/last_trace.txt" 2>/dev/null || true
	rm -rf "${ram_dir}/state" 2>/dev/null || true
	mkdir -p "${ram_dir}/state" 2>/dev/null || true
	tier_info="$(netwatch_detect_storage_tier)"
	persist_dir="$(printf '%s' "$tier_info" | cut -d'|' -f3)"
	if [ -n "$persist_dir" ] && [ -f "${persist_dir}/snapshot.tar.gz" ]; then
		rm -f "${persist_dir}/snapshot.tar.gz" 2>/dev/null || true
	fi
	netwatch_status_json
}

netwatch_export_csv() {
	local ram_dir events_file fine_file now_fmt tz_off max_bytes ev_arg="" fn_arg=""
	ram_dir="$(_netwatch_ram_dir)"
	events_file="${ram_dir}/events.tsv"
	fine_file="${ram_dir}/fine.csv"
	[ -s "$events_file" ] && ev_arg="$events_file"
	[ -s "$fine_file" ] && fn_arg="$fine_file"
	now_fmt="$(_netwatch_fmt_ts "$(_netwatch_now)" "%Y-%m-%d %H:%M:%S")"
	tz_off="$(_netwatch_tz_offset)"
	max_bytes="${ARK_NETWATCH_EXPORT_MAX_BYTES:-200000}"
	case "$max_bytes" in
		''|*[!0-9]*) max_bytes=200000 ;;
		*) [ "$max_bytes" -gt 0 ] 2>/dev/null || max_bytes=200000 ;;
	esac

	LC_ALL=C awk \
		-v ev_file="$ev_arg" \
		-v fn_file="$fn_arg" \
		-v tzo="$tz_off" \
		-v now_fmt="$now_fmt" \
		-v max_bytes="$max_bytes" '
	function fmt_hms(t,    v, tod, hh, mm, sec) {
		v = t + 0;
		if (v <= 0) return "—";
		tod = (v + tzo) % 86400;
		if (tod < 0) tod += 86400;
		hh = int(tod / 3600);
		mm = int((tod % 3600) / 60);
		sec = tod % 60;
		return sprintf("%02d:%02d:%02d", hh, mm, sec);
	}
	function csv_q(s) {
		gsub(/"/, "\"\"", s);
		return "\"" s "\"";
	}
	BEGIN {
		ev_n = 0; ev_total = 0;
		if (ev_file != "") {
			while ((getline line < ev_file) > 0) {
				n = split(line, f, "\t");
				if (n < 1 || f[1] == "") continue;
				row = f[1] "," (n >= 2 ? f[2] : "") "," fmt_hms(f[1]) "," fmt_hms(n >= 2 ? f[2] : 0) "," \
					(n >= 3 ? f[3] : "") "," (n >= 4 ? f[4] : "") "," csv_q(n >= 5 ? f[5] : "") "," \
					(n >= 6 ? f[6] : "") "," (n >= 7 ? f[7] : "") "," (n >= 8 ? f[8] : "") "," (n >= 9 ? f[9] : "") "," \
					csv_q(n >= 10 ? f[10] : "") "," csv_q(n >= 11 ? f[11] : "") "," csv_q(n >= 12 ? f[12] : "");
				ev_n++;
				ev_rows[ev_n] = row;
				ev_total += length(row) + 1;
			}
			close(ev_file);
		}
		fn_n = 0; fn_total = 0;
		if (fn_file != "") {
			while ((getline line < fn_file) > 0) {
				n = split(line, f, ",");
				if (n < 1 || f[1] == "") continue;
				i2 = (n >= 7 && f[7] != "") ? f[7] : "0";
				row = f[1] "," fmt_hms(f[1]) "," (n >= 2 ? f[2] : "") "," (n >= 3 ? f[3] : "") "," \
					i2 "," (n >= 4 ? f[4] : "") "," (n >= 5 ? f[5] : "") "," (n >= 6 ? f[6] : "");
				fn_n++;
				fn_rows[fn_n] = row;
				fn_total += length(row) + 1;
			}
			close(fn_file);
		}
		avail = max_bytes - 1024;
		if (avail < 2048) avail = 2048;
		ev_budget = int(avail * 0.50);
		fn_budget = avail - ev_budget;
		if (ev_total < ev_budget) {
			fn_budget += (ev_budget - ev_total);
			ev_budget = ev_total;
		} else if (fn_total < fn_budget) {
			ev_budget += (fn_budget - fn_total);
			fn_budget = fn_total;
		}
		ev_start = ev_n + 1; used = 0;
		for (i = ev_n; i >= 1; i--) {
			sz = length(ev_rows[i]) + 1;
			if (used + sz > ev_budget) break;
			used += sz;
			ev_start = i;
		}
		fn_start = fn_n + 1; used = 0;
		for (i = fn_n; i >= 1; i--) {
			sz = length(fn_rows[i]) + 1;
			if (used + sz > fn_budget) break;
			used += sz;
			fn_start = i;
		}
		printf "# ARK Router NetWatch Forensic Export (%s)\n", now_fmt;
		if (ev_n > 0 && ev_start > 1) {
			printf "# === INCIDENTES DE QUEDA E OSCILACAO (ultimos %d de %d) ===\n", (ev_n - ev_start + 1), ev_n;
		} else {
			printf "# === INCIDENTES DE QUEDA E OSCILACAO ===\n";
		}
		printf "inicio_epoch,fim_epoch,inicio_hora,fim_hora,duracao_seg,codigo,alvos_afetados,protocolo,perda_pct,pico_ms,jitter_ms,trafego_wan,diagnostico,traceroute\n";
		for (i = ev_start; i <= ev_n; i++) {
			print ev_rows[i];
		}
		if (fn_n > 0 && fn_start > 1) {
			printf "# === SERIE TEMPORAL RECENTE (ultimos %d de %d) ===\n", (fn_n - fn_start + 1), fn_n;
		} else {
			printf "# === SERIE TEMPORAL RECENTE ===\n";
		}
		printf "epoch,hora,estado,icmp_ms,icmp2_ms,udp_ms,jitter_ms,perda_pct\n";
		for (i = fn_start; i <= fn_n; i++) {
			print fn_rows[i];
		}
	}' </dev/null
}

handle_netwatch() {
	local cmd="$1"
	shift || true
	case "$cmd" in
		netwatch-status)
			netwatch_status_json
			;;
		netwatch-history)
			netwatch_history_json "${1:-1h}"
			;;
		netwatch-config-set)
			netwatch_config_set "$@"
			;;
		netwatch-start)
			netwatch_start "$@"
			;;
		netwatch-stop)
			netwatch_stop
			;;
		netwatch-probe-once)
			netwatch_collect_tick
			netwatch_status_json
			;;
		netwatch-clear)
			netwatch_clear
			;;
		netwatch-export)
			netwatch_export_csv
			;;
		netwatch-flush)
			netwatch_flush_persist
			echo '{"ok":true}'
			;;
		*)
			echo "Comando netwatch desconhecido: $cmd" >&2
			return 1
			;;
	esac
}
