#!/bin/sh
# /usr/lib/ark/modules/port_topology.sh - ARK Router Universal Port Topology & Speed Telemetry
# Pure POSIX BusyBox ash module for hardware-agnostic physical port discovery,
# bus/speed classification (max vs active link), deterministic ordering and WAN/LAN role ownership.

[ -z "${_ARK_PORT_TOPOLOGY_SH_LOADED:-}" ] || return 0
_ARK_PORT_TOPOLOGY_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"

_ark_pt_board_file() {
	local bfile="${ARK_ROOT:-}/etc/board.json"
	if [ -f "$bfile" ]; then
		printf '%s' "$bfile"
	elif [ -z "${ARK_ROOT:-}" ] && [ -f "/etc/board.json" ]; then
		printf '%s' "/etc/board.json"
	fi
}

_ark_pt_sys_net_dir() {
	if [ -n "${ARK_ROOT:-}" ]; then
		printf '%s/sys/class/net' "${ARK_ROOT}"
	else
		printf '%s' '/sys/class/net'
	fi
}

_ark_pt_strip_vlan() {
	local dev="$1"
	case "$dev" in
		*.*) printf '%s' "${dev%%.*}" ;;
		*) printf '%s' "$dev" ;;
	esac
}

_ark_pt_resolve_base_phys() {
	local dev_name="$1" ds d_name d_type d_ifname
	[ -n "$dev_name" ] || return 0
	if ! is_swconfig; then
		case "$dev_name" in
			*.*)
				for ds in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
					d_name="$(uci -q get "network.$ds.name" || true)"
					d_type="$(uci -q get "network.$ds.type" || true)"
					if [ "$d_name" = "$dev_name" ] && [ "$d_type" = "8021q" ]; then
						d_ifname="$(uci -q get "network.$ds.ifname" || true)"
						if [ -n "$d_ifname" ]; then
							printf '%s' "$d_ifname"
							return 0
						fi
					fi
				done
				printf '%s' "${dev_name%%.*}"
				return 0
				;;
		esac
	fi
	printf '%s' "$dev_name"
}

ark_port_format_max_speed_label() {
	local mbps="${1:-1000}"
	case "$mbps" in ''|*[!0-9]*) mbps=1000 ;; esac
	if [ "$mbps" -ge 100000 ]; then
		printf '100G'
	elif [ "$mbps" -ge 40000 ]; then
		printf '40G'
	elif [ "$mbps" -ge 25000 ]; then
		printf '25G'
	elif [ "$mbps" -ge 10000 ]; then
		printf '10G'
	elif [ "$mbps" -ge 5000 ]; then
		printf '5G'
	elif [ "$mbps" -ge 2500 ]; then
		printf '2.5G'
	elif [ "$mbps" -ge 1000 ]; then
		printf '1G'
	elif [ "$mbps" -ge 100 ]; then
		printf '100M'
	elif [ "$mbps" -ge 10 ]; then
		printf '10M'
	else
		printf '1G'
	fi
}

ark_port_sanitize_speed_mbps() {
	local raw="$1"
	case "$raw" in
		''|*[!0-9]*) printf '0'; return 0 ;;
	esac
	if [ "$raw" -ge 10 ] && [ "$raw" -le 400000 ]; then
		printf '%s' "$raw"
	else
		printf '0'
	fi
}

ark_port_parse_max_speed_mbps() {
	local dev="$1" active_raw="$2" ubus_json="$3" ethtool_out="$4" sw_link="$5"
	local active_mbps max_mbps=0 combined="" modes_block=""

	active_mbps="$(ark_port_sanitize_speed_mbps "$active_raw")"

	# Extract advertised/supported link modes carefully to avoid matching unrelated lines
	if [ -n "$ethtool_out" ]; then
		modes_block="$(printf '%s\n' "$ethtool_out" | awk '
			/Supported link modes:|Advertised link modes:/ { cap=1; print; next }
			cap && /^[[:space:]]+[0-9]/ { print; next }
			cap && /^[^[:space:]]/ { cap=0 }
		')"
		[ -n "$modes_block" ] || modes_block="$ethtool_out"
	fi
	combined="${ubus_json} ${modes_block} ${sw_link}"

	# Evaluate strictly in DESCENDING order so 10000base never matches 1000base/2500base first
	case "$combined" in
		*100000base*|*100000F*|*100000full*) max_mbps=100000 ;;
		*40000base*|*40000F*|*40000full*)    max_mbps=40000 ;;
		*25000base*|*25000F*|*25000full*)    max_mbps=25000 ;;
		*10000base*|*10000F*|*10000full*)    max_mbps=10000 ;;
		*5000base*|*5000F*|*5000full*)       max_mbps=5000 ;;
		*2500base*|*2500F*|*2500full*)       max_mbps=2500 ;;
		*1000base*|*1000F*|*1000full*)       max_mbps=1000 ;;
		*100base*|*100F*|*100full*)          max_mbps=100 ;;
		*10base*|*10F*|*10full*)             max_mbps=10 ;;
	esac

	if [ "$active_mbps" -gt "$max_mbps" ]; then
		max_mbps="$active_mbps"
	fi
	[ "$max_mbps" -gt 0 ] || max_mbps=1000
	printf '%s' "$max_mbps"
}

_ark_pt_bridge_ports() {
	local br
	br="$(lan_bridge_section 2>/dev/null || true)"
	if [ -n "$br" ]; then
		uci -q get "network.$br.ports" 2>/dev/null || true
	fi
	uci -q get network.lan.ifname 2>/dev/null || true
}

_ark_pt_list_contains() {
	local haystack="$1" needle="$2" item
	for item in $haystack; do
		[ "$item" = "$needle" ] && return 0
	done
	return 1
}

ark_port_is_dsa_conduit() {
	local dev="$1" net_dir match parent_dir parent_name sw_id bfile br_ports b_lan b_wan w_dev
	[ -n "$dev" ] || return 1
	net_dir="$(_ark_pt_sys_net_dir)"

	# Canonical kernel DSA indicator: a DSA switch slave port has lower_<conduit>, NOT a bridge (br-lan/lower_<port>)!
	for match in "${net_dir}"/*/lower_"${dev}"; do
		[ -e "$match" ] || [ -L "$match" ] || continue
		parent_dir="${match%/lower_*}"
		parent_name="${parent_dir##*/}"
		case "$parent_name" in
			br-*|bond*|*.*) continue ;;
		esac
		sw_id="$(cat "${parent_dir}/phys_switch_id" 2>/dev/null || true)"
		if [ -d "${parent_dir}/dsa" ] || [ -n "$sw_id" ]; then
			return 0
		fi
		case "$parent_name" in
			lan[0-9]*|wan|port[0-9]*) return 0 ;;
		esac
	done

	# Sandbox / board fallback when eth0 serves as CPU conduit next to DSA lan1..N
	if [ "$dev" = "eth0" ]; then
		if [ -d "${net_dir}/lan1" ] && { [ -d "${net_dir}/wan" ] || [ -d "${net_dir}/eth1" ] || [ -d "${net_dir}/lan2" ]; }; then
			br_ports="$(_ark_pt_bridge_ports)"
			_ark_pt_list_contains "$br_ports" "eth0" && return 1
			w_dev="$(_ark_pt_strip_vlan "$(uci -q get network.wan.ark_phys_port || uci -q get network.wan.device || uci -q get network.wan.ifname || true)")"
			[ "$w_dev" = "eth0" ] && return 1
			bfile="$(_ark_pt_board_file)"
			if [ -n "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
				b_wan="$(jsonfilter -i "$bfile" -e '@.network.wan.device' 2>/dev/null || jsonfilter -i "$bfile" -e '@.network.wan.ports[0]' 2>/dev/null || true)"
				b_lan="$(jsonfilter -i "$bfile" -e '@.network.lan.ports[*]' 2>/dev/null || jsonfilter -i "$bfile" -e '@.network.lan.device' 2>/dev/null || true)"
				[ "$b_wan" = "eth0" ] && return 1
				_ark_pt_list_contains "$b_lan" "eth0" && return 1
			fi
			return 0
		fi
	fi
	return 1
}

ark_port_is_8021q_subdev() {
	local dev="$1" br_ports ds d_name d_type base proc_vlan
	case "$dev" in
		*.*) ;;
		*) return 1 ;;
	esac

	# Partitioned switch VLAN ports attached directly to br-lan (e.g. Qualcomm IPQ eth1.1, eth1.2)
	br_ports="$(_ark_pt_bridge_ports)"
	if _ark_pt_list_contains "$br_ports" "$dev"; then
		return 1
	fi

	# If an explicit 8021q UCI device section exists for this sub-interface, it is virtual VLAN, not physical port
	for ds in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		d_name="$(uci -q get "network.$ds.name" || true)"
		d_type="$(uci -q get "network.$ds.type" || true)"
		if [ "$d_name" = "$dev" ] && [ "$d_type" = "8021q" ]; then
			return 0
		fi
	done

	proc_vlan="${ARK_ROOT:-}/proc/net/vlan/$dev"
	if [ -f "$proc_vlan" ]; then
		return 0
	fi

	# Treat <phys>.<vid> on DSA/Multi-NIC as virtual VLAN sub-interface unless declared as swconfig eth0.<vid>
	if ! is_swconfig; then
		base="${dev%%.*}"
		case "$base" in
			lan*|wan*|eth*|enp*|eno*|ens*|enx*|em*|sfp*|port*|usb*)
				return 0
				;;
		esac
	fi
	return 1
}

ark_port_is_physical_candidate() {
	local dev="$1" br_ports p net_dir
	[ -n "$dev" ] || return 1
	case "$dev" in
		lo|br-*|ifb*|wlan*|phy*|ra[0-9]*|rai[0-9]*|apcli*|mesh*|wg*|tun*|tap*|zt*|tailscale*|docker*|veth*|sit*|gre*|ip6tnl*|pppoe-*|teql*|miireg|bonding_masters|erspan*|bond*)
			return 1
			;;
	esac
	case "$dev" in
		wan|wan[0-9]*|lan[0-9]*|port[0-9]*|eth[0-9]*|enp*|eno*|ens*|enx*|em[0-9]*|sfp*|usb[0-9]*)
			;;
		*)
			return 1
			;;
	esac

	ark_port_is_dsa_conduit "$dev" && return 1
	ark_port_is_8021q_subdev "$dev" && return 1

	# Parent trunk of partitioned switch VLANs (e.g. eth1 having eth1.1 / eth1.2 in br-lan or sysfs)
	br_ports="$(_ark_pt_bridge_ports)"
	net_dir="$(_ark_pt_sys_net_dir)"
	for p in $br_ports; do
		case "$p" in
			"${dev}."[0-9]*) return 1 ;;
		esac
	done
	for p in "${net_dir}/${dev}."*; do
		if [ -d "$p" ]; then
			local b_sub
			b_sub="$(basename "$p")"
			if _ark_pt_list_contains "$br_ports" "$b_sub"; then
				return 1
			fi
		fi
	done

	return 0
}

ark_port_detect_bus() {
	local dev="$1" ethtool_out="$2" net_dir sys_dev real_dev sw_id lower_p lower_name
	net_dir="$(_ark_pt_sys_net_dir)"
	if is_swconfig; then
		printf 'swconfig'
		return 0
	fi
	case "$dev:$ethtool_out" in
		sfp*:*|*:*FIBRE*|*:*SFP*)
			printf 'sfp'
			return 0
			;;
	esac
	sw_id="$(cat "${net_dir}/${dev}/phys_switch_id" 2>/dev/null || true)"
	if [ -d "${net_dir}/${dev}/dsa" ] || [ -n "$sw_id" ]; then
		printf 'dsa'
		return 0
	fi
	for lower_p in "${net_dir}/${dev}/lower_"*; do
		[ -e "$lower_p" ] || [ -L "$lower_p" ] || continue
		lower_name="${lower_p##*/lower_}"
		[ "$lower_name" != "$dev" ] || continue
		case "$dev" in
			lan[0-9]*|wan|port[0-9]*) printf 'dsa'; return 0 ;;
		esac
	done
	sys_dev="${net_dir}/${dev}/device"
	if [ -e "$sys_dev" ] || [ -L "$sys_dev" ]; then
		real_dev="$(readlink -f "$sys_dev" 2>/dev/null || readlink "$sys_dev" 2>/dev/null || true)"
		case "$real_dev" in
			*/usb*) printf 'usb'; return 0 ;;
			*/pci*|*/virtio*) printf 'pcie'; return 0 ;;
		esac
	fi
	case "$dev" in
		usb*) printf 'usb'; return 0 ;;
		lan*) [ -d "${net_dir}/lan1" ] && { printf 'dsa'; return 0; } ;;
	esac
	printf 'ethernet'
}

ark_port_native_wan_dev() {
	local saved bfile board_wan uci_wan net_dir cand
	saved="$(uci -q get network.ark_ports.saved_native_wan_dev || true)"
	if [ -n "$saved" ]; then
		printf '%s' "$saved"
		return 0
	fi

	if is_swconfig; then
		ark_board_switch_wan_port
		return 0
	fi

	bfile="$(_ark_pt_board_file)"
	if [ -n "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
		board_wan="$(jsonfilter -i "$bfile" -e '@.network.wan.device' 2>/dev/null || jsonfilter -i "$bfile" -e '@.network.wan.ports[0]' 2>/dev/null || jsonfilter -i "$bfile" -e '@.network.wan.ifname' 2>/dev/null || true)"
		board_wan="$(_ark_pt_strip_vlan "$board_wan")"
		if [ -n "$board_wan" ]; then
			printf '%s' "$board_wan"
			return 0
		fi
	fi

	uci_wan="$(uci -q get network.wan.ark_phys_port || uci -q get network.wan.saved_vlan_base_dev || uci -q get network.wan.device || uci -q get network.wan.ifname || true)"
	uci_wan="$(_ark_pt_strip_vlan "$uci_wan")"
	case "$uci_wan" in
		''|lan[1-9]*)
			net_dir="$(_ark_pt_sys_net_dir)"
			for cand in eth1 wan lan5 port5 eth2 enp1s0; do
				if [ -d "${net_dir}/${cand}" ] && ! ark_port_is_dsa_conduit "$cand"; then
					printf '%s' "$cand"
					return 0
				fi
			done
			printf '%s' "${uci_wan:-eth1}"
			;;
		*)
			printf '%s' "$uci_wan"
			;;
	esac
}

ark_port_native_wan_name() {
	local native
	native="$(ark_port_native_wan_dev)"
	if is_swconfig; then
		printf 'wan'
	else
		printf '%s' "$native"
	fi
}

ark_port_owner_wan() {
	local target="$1" norm_target w w_proto w_auto w_raw norm_w wan1_dis
	[ -n "$target" ] || return 1
	if is_swconfig; then
		norm_target="$(swconfig_port_num "$target" 2>/dev/null || printf '%s' "$target")"
	else
		norm_target="$(_ark_pt_strip_vlan "$target")"
	fi
	wan1_dis="$(uci -q get network.ark_ports.wan1_disabled || echo 0)"

	for w in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
		case "$w" in
			wan6|*_6|*6)
				[ "$w" = "wan" ] || continue
				;;
		esac
		w_proto="$(uci -q get "network.$w.proto" || true)"
		[ -n "$w_proto" ] && [ "$w_proto" != "none" ] && [ "$w_proto" != "dhcpv6" ] || continue
		if [ "$w" = "wan" ]; then
			w_auto="$(uci -q get network.wan.auto || echo 1)"
			[ "$wan1_dis" = "1" ] && continue
			[ "$w_auto" = "0" ] && [ "$(uci -q get network.autowan.wan_to_lan || echo 0)" = "1" ] && [ "$(uci -q get network.autowan.wan_promoted || echo 0)" != "1" ] && continue
		fi
		w_raw="$(uci -q get "network.$w.ark_phys_port" || uci -q get "network.$w.saved_vlan_base_dev" || uci -q get "network.$w.device" || uci -q get "network.$w.ifname" || true)"
		case "$w_raw" in ''|@*) continue ;; esac
		if is_swconfig; then
			norm_w="$(swconfig_port_num "$w_raw" 2>/dev/null || printf '%s' "$w_raw")"
			if [ "$w" = "wan" ] && [ "$norm_w" = "$w_raw" ]; then
				case "$w_raw" in
					eth0.2) norm_w="$(ark_board_switch_wan_port)" ;;
				esac
			fi
		else
			norm_w="$(_ark_pt_resolve_base_phys "$w_raw")"
			[ "$norm_w" = "wan" ] && [ ! -d "$(_ark_pt_sys_net_dir)/wan" ] && [ -d "$(_ark_pt_sys_net_dir)/eth1" ] && norm_w="eth1"
		fi
		if [ "$norm_w" = "$norm_target" ]; then
			printf '%s' "$w"
			return 0
		fi
	done
	return 1
}

ark_port_capture_baseline() {
	local saved native cur_auto wan_p
	saved="$(uci -q get network.ark_ports.saved_native_wan_dev || true)"
	[ -n "$saved" ] && return 0

	uci -q set network.ark_ports=ark_ports
	native="$(ark_port_native_wan_dev)"
	if is_swconfig; then
		wan_p="$(ark_board_switch_wan_port)"
		uci -q set "network.ark_ports.saved_native_wan_dev=$wan_p"
		uci -q set "network.ark_ports.saved_swconfig_wan_port=$wan_p"
	else
		uci -q set "network.ark_ports.saved_native_wan_dev=$native"
	fi
	cur_auto="$(uci -q get network.wan.auto || echo 1)"
	uci -q set "network.ark_ports.saved_wan_auto=$cur_auto"
}

_ark_pt_nat_key() {
	printf '%s' "$1" | awk '{
		s=$0; out="";
		while (match(s, /[0-9]+/)) {
			pre = substr(s, 1, RSTART-1);
			num = substr(s, RSTART, RLENGTH);
			out = out pre sprintf("%05d", num + 0);
			s = substr(s, RSTART + RLENGTH);
		}
		print out s;
	}'
}

ark_port_discover_all() {
	local net_dir seen=" " list="" bfile ppath pname p num_p wan_p lan_ports w w_raw w_base item
	net_dir="$(_ark_pt_sys_net_dir)"

	if is_swconfig; then
		bfile="$(_ark_pt_board_file)"
		wan_p="$(ark_board_switch_wan_port)"
		if [ -n "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
			for num_p in $(jsonfilter -i "$bfile" -e '@.switch.*.ports[*].num' 2>/dev/null || true); do
				case "$num_p" in ''|*[!0-9]*) continue ;; esac
				[ "$num_p" = "0" ] && [ "$wan_p" != "0" ] && continue
				if [ "$num_p" = "$wan_p" ]; then
					pname="wan"
				else
					pname="lan${num_p}"
				fi
				case " $seen " in
					*" $pname "*) ;;
					*) seen="$seen$pname "; list="$list $pname" ;;
				esac
			done
		fi
		if [ -z "$list" ]; then
			list="lan1 lan2 lan3 lan4 wan"
		fi
		for item in $list; do printf '%s\n' "$item"; done
		return 0
	fi

	# 1. Live / simulated sysfs netdevs
	for ppath in "${net_dir}"/*; do
		[ -d "$ppath" ] || continue
		pname="$(basename "$ppath")"
		ark_port_is_physical_candidate "$pname" || continue
		case " $seen " in
			*" $pname "*) ;;
			*) seen="$seen$pname "; list="$list $pname" ;;
		esac
	done

	# 2. Merge ports declared in board.json (e.g. DSA ports before driver/carrier or sandbox)
	bfile="$(_ark_pt_board_file)"
	if [ -n "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
		for pname in $(jsonfilter -i "$bfile" -e '@.network.lan.ports[*]' -e '@.network.wan.device' -e '@.network.wan.ports[0]' 2>/dev/null || true); do
			pname="$(_ark_pt_strip_vlan "$pname")"
			ark_port_is_physical_candidate "$pname" || continue
			case " $seen " in
				*" $pname "*) ;;
				*) seen="$seen$pname "; list="$list $pname" ;;
			esac
		done
	fi

	# 3. Merge br-lan ports from UCI
	lan_ports="$(_ark_pt_bridge_ports)"
	for pname in $lan_ports; do
		ark_port_is_physical_candidate "$pname" || continue
		case " $seen " in
			*" $pname "*) ;;
			*) seen="$seen$pname "; list="$list $pname" ;;
		esac
	done

	# 4. Merge active WAN physical ports from UCI
	for w in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
		case "$w" in wan6|*_6|*6) [ "$w" = "wan" ] || continue ;; esac
		w_raw="$(uci -q get "network.$w.ark_phys_port" || uci -q get "network.$w.saved_vlan_base_dev" || uci -q get "network.$w.device" || uci -q get "network.$w.ifname" || true)"
		case "$w_raw" in ''|@*) continue ;; esac
		w_base="$(_ark_pt_resolve_base_phys "$w_raw")"
		ark_port_is_physical_candidate "$w_base" || continue
		case " $seen " in
			*" $w_base "*) ;;
			*) seen="$seen$w_base "; list="$list $w_base" ;;
		esac
	done

	[ -n "$list" ] && for item in $list; do printf '%s\n' "$item"; done
}

ark_port_order_list() {
	local native_name dev owner rank nat_key wan_num
	native_name="$(ark_port_native_wan_name)"

	while IFS= read -r dev; do
		[ -n "$dev" ] || continue
		owner="$(ark_port_owner_wan "$dev" 2>/dev/null || true)"
		if [ "$owner" = "wan" ]; then
			rank="00"
		elif [ -n "$owner" ]; then
			wan_num="$(printf '%s' "$owner" | tr -cd '0-9')"
			[ -n "$wan_num" ] || wan_num=2
			rank="$(printf '%02d' "$wan_num")"
		elif [ "$dev" = "$native_name" ]; then
			rank="10"
		else
			case "$dev" in
				lan*|port*) rank="20" ;;
				eth*|enp*|eno*|ens*|enx*|em*) rank="30" ;;
				sfp*) rank="40" ;;
				usb*) rank="50" ;;
				*) rank="60" ;;
			esac
		fi
		nat_key="$(_ark_pt_nat_key "$dev")"
		printf '%s:%s:%s\n' "$rank" "$nat_key" "$dev"
	done | LC_ALL=C sort | cut -d: -f3-
}

ark_port_label_for_dev() {
	local dev="$1" native_name="$2" cur_role="$3" n
	if [ "$dev" = "$native_name" ] || [ "$dev" = "wan" ]; then
		if [ "$cur_role" = "lan" ]; then
			printf 'Porta WAN (em LAN)'
		else
			printf 'Porta WAN Física'
		fi
		return 0
	fi
	case "$dev" in
		eth1.1) printf 'LAN 1' ;;
		eth1.2) printf 'LAN 2' ;;
		lan[0-9]*)
			n="${dev#lan}"
			printf 'LAN %s' "$n"
			;;
		port[0-9]*)
			n="${dev#port}"
			printf 'Porta %s' "$n"
			;;
		sfp*)
			n="$(printf '%s' "$dev" | tr -cd '0-9')"
			if [ -n "$n" ]; then printf 'SFP %s' "$n"; else printf '%s' "$dev" | tr '[:lower:]' '[:upper:]'; fi
			;;
		usb*)
			n="$(printf '%s' "$dev" | tr -cd '0-9')"
			if [ -n "$n" ]; then printf 'USB %s' "$n"; else printf '%s' "$dev" | tr '[:lower:]' '[:upper:]'; fi
			;;
		*)
			printf '%s' "$dev" | tr '[:lower:]' '[:upper:]'
			;;
	esac
}

_ark_pt_read_port_telemetry() {
	# Outputs globals: _PT_CARRIER _PT_SPEED_MBPS _PT_DUPLEX _PT_MAX_MBPS _PT_MAX_LABEL _PT_BUS _PT_DEGRADED
	local dev="$1" net_dir ppath raw_speed sw_link sw_p dev_status="" dev_eth=""
	net_dir="$(_ark_pt_sys_net_dir)"
	ppath="${net_dir}/${dev}"
	_PT_CARRIER=0
	_PT_SPEED_MBPS=0
	_PT_DUPLEX=""
	_PT_MAX_MBPS=1000
	_PT_MAX_LABEL="1G"
	_PT_BUS=""
	_PT_DEGRADED="false"
	sw_link=""

	if is_swconfig; then
		sw_p="$(swconfig_port_num "$dev" 2>/dev/null || true)"
		if [ -z "$sw_p" ] && [ "$dev" = "wan" ]; then
			sw_p="$(ark_board_switch_wan_port)"
		fi
		case "$dev" in
			eth1.1) sw_link="$(swconfig dev switch1 port 1 get link 2>/dev/null || swconfig dev switch0 port 1 get link 2>/dev/null || true)" ;;
			eth1.2) sw_link="$(swconfig dev switch1 port 2 get link 2>/dev/null || swconfig dev switch0 port 2 get link 2>/dev/null || true)" ;;
			*)
				if [ -n "$sw_p" ]; then
					sw_link="$(swconfig dev switch0 port "$sw_p" get link 2>/dev/null || true)"
				fi
				;;
		esac
		if [ -n "$sw_link" ]; then
			if printf '%s' "$sw_link" | grep -q 'link:up'; then
				_PT_CARRIER=1
				case "$sw_link" in
					*10000base*) _PT_SPEED_MBPS=10000 ;;
					*5000base*)  _PT_SPEED_MBPS=5000 ;;
					*2500base*)  _PT_SPEED_MBPS=2500 ;;
					*1000base*)  _PT_SPEED_MBPS=1000 ;;
					*100base*)   _PT_SPEED_MBPS=100 ;;
					*10base*)    _PT_SPEED_MBPS=10 ;;
					*)           _PT_SPEED_MBPS=1000 ;;
				esac
				if printf '%s' "$sw_link" | grep -q 'full-duplex'; then
					_PT_DUPLEX="Full duplex"
				else
					_PT_DUPLEX="Half duplex"
				fi
			fi
		fi
	fi

	if [ -d "$ppath" ] && [ -z "$sw_link" ]; then
		[ -r "$ppath/carrier" ] && _PT_CARRIER="$(cat "$ppath/carrier" 2>/dev/null || echo 0)"
		case "$_PT_CARRIER" in 1) _PT_CARRIER=1 ;; *) _PT_CARRIER=0 ;; esac
		[ -r "$ppath/speed" ] && raw_speed="$(cat "$ppath/speed" 2>/dev/null || echo 0)" || raw_speed=0
		[ -r "$ppath/duplex" ] && _PT_DUPLEX="$(cat "$ppath/duplex" 2>/dev/null || echo '')" || _PT_DUPLEX=""
		_PT_SPEED_MBPS="$(ark_port_sanitize_speed_mbps "$raw_speed")"
		[ "$_PT_CARRIER" = "0" ] && _PT_SPEED_MBPS=0
		if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_ALLOW_PORT_TOOLS_IN_SANDBOX:-0}" = "1" ]; then
			command -v ubus >/dev/null 2>&1 && dev_status="$(ubus call network.device status "{\"name\":\"$dev\"}" 2>/dev/null || true)"
			command -v ethtool >/dev/null 2>&1 && dev_eth="$(ethtool "$dev" 2>/dev/null || true)"
		elif command -v ethtool >/dev/null 2>&1; then
			dev_eth="$(ethtool "$dev" 2>/dev/null || true)"
		fi
	elif [ -n "$sw_link" ]; then
		if [ "$_PT_CARRIER" = "1" ] && [ "$_PT_SPEED_MBPS" -gt 0 ]; then
			dev_eth="$sw_link"
		fi
	fi

	# Optional per-port supported speed override in sandbox or sysfs mock
	if [ -r "$ppath/supported_modes" ]; then
		dev_eth="${dev_eth}
$(cat "$ppath/supported_modes" 2>/dev/null || true)"
	fi

	_PT_MAX_MBPS="$(ark_port_parse_max_speed_mbps "$dev" "$_PT_SPEED_MBPS" "$dev_status" "$dev_eth" "$sw_link")"
	_PT_MAX_LABEL="$(ark_port_format_max_speed_label "$_PT_MAX_MBPS")"
	_PT_BUS="$(ark_port_detect_bus "$dev" "$dev_eth")"

	if [ "$_PT_CARRIER" = "1" ] && [ "$_PT_SPEED_MBPS" -gt 0 ] && [ "$_PT_MAX_MBPS" -gt 0 ] && [ "$_PT_SPEED_MBPS" -lt "$_PT_MAX_MBPS" ]; then
		_PT_DEGRADED="true"
	fi
}

ark_port_emit_hardware_json() {
	local arch="dsa" native_name wan1_dis ordered_ports dev
	local owner native_role cur_role label remapped idx=0 first_p=1
	local active_wan1_dev="" speed_out ordered_json="" dis_bool="false"

	if is_swconfig; then
		arch="swconfig"
	elif [ ! -d "$(_ark_pt_sys_net_dir)/lan1" ] && [ ! -d "$(_ark_pt_sys_net_dir)/lan2" ]; then
		arch="multinic"
	fi

	native_name="$(ark_port_native_wan_name)"
	wan1_dis="$(uci -q get network.ark_ports.wan1_disabled || echo 0)"
	if [ "$wan1_dis" != "1" ] && [ "$(uci -q get network.autowan.wan_to_lan || echo 0)" = "1" ] && [ "$(uci -q get network.autowan.wan_promoted || echo 0)" != "1" ]; then
		wan1_dis="1"
	fi

	ordered_ports="$(ark_port_discover_all | ark_port_order_list)"

	printf '"ports":{'
	for dev in $ordered_ports; do
		idx=$((idx + 1))
		_ark_pt_read_port_telemetry "$dev"
		owner="$(ark_port_owner_wan "$dev" 2>/dev/null || true)"
		if [ "$dev" = "$native_name" ]; then
			native_role="wan"
		else
			native_role="lan"
		fi
		if [ "$owner" = "wan" ]; then
			cur_role="wan1"
			active_wan1_dev="$dev"
		elif [ -n "$owner" ]; then
			cur_role="$owner"
		else
			cur_role="lan"
		fi
		if [ "$cur_role" != "$native_role" ] && ! { [ "$cur_role" = "wan1" ] && [ "$native_role" = "wan" ]; }; then
			remapped="true"
		else
			remapped="false"
		fi
		label="$(ark_port_label_for_dev "$dev" "$native_name" "$cur_role")"
		if [ "$_PT_SPEED_MBPS" -gt 0 ]; then
			speed_out="$_PT_SPEED_MBPS"
		else
			speed_out=""
		fi

		[ "$first_p" = 1 ] && first_p=0 || printf ','
		printf '"%s":{"speed":"%s","speed_mbps":%s,"carrier":%s,"duplex":"%s","max_speed":"%s","max_speed_mbps":%s,"link_degraded":%s,"native_role":"%s","current_role":"%s","wan_iface":"%s","bus":"%s","order":%s,"label":"%s","remapped":%s}' \
			"$(json_escape "$dev")" "$(json_escape "$speed_out")" "$_PT_SPEED_MBPS" "$_PT_CARRIER" \
			"$(json_escape "$_PT_DUPLEX")" "$(json_escape "$_PT_MAX_LABEL")" "$_PT_MAX_MBPS" "$_PT_DEGRADED" \
			"$(json_escape "$native_role")" "$(json_escape "$cur_role")" "$(json_escape "$owner")" \
			"$(json_escape "$_PT_BUS")" "$idx" "$(json_escape "$label")" "$remapped"

		[ -n "$ordered_json" ] && ordered_json="${ordered_json},"
		ordered_json="${ordered_json}\"$(json_escape "$dev")\""
	done

	[ "$wan1_dis" = "1" ] && dis_bool="true"
	printf '},"port_topology":{"arch":"%s","native_wan_dev":"%s","active_wan1_dev":"%s","wan1_disabled":%s,"ordered_ports":[%s]}' \
		"$(json_escape "$arch")" "$(json_escape "$native_name")" "$(json_escape "$active_wan1_dev")" "$dis_bool" "$ordered_json"
}
