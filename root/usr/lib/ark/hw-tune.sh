#!/bin/sh
# /usr/lib/ark/hw-tune.sh — Shared Hardware-Adaptive Topology, Latency, CPUFreq & Offload Helper
# Pure POSIX /bin/sh (BusyBox ash). Supports ARK_ROOT for deterministic sandbox testing.

# -----------------------------------------------------------------------------
# Bitmask Helpers (safe up to 64 CPUs on 32-bit BusyBox awk)
# -----------------------------------------------------------------------------

# Print hex CPU affinity bitmask with a single bit set for cpu_idx (0..63)
ark_hw_cpu_bitmask() {
	local idx="$1"
	case "$idx" in ''|*[!0-9]*) idx=0 ;; esac
	awk -v idx="$idx" 'BEGIN {
		if (idx < 0) idx = 0;
		if (idx > 63) idx = 63;
		nib = int(idx / 4);
		bit = idx % 4;
		val = 1;
		for (i = 0; i < bit; i++) val *= 2;
		hex = sprintf("%x", val);
		for (i = 0; i < nib; i++) hex = hex "0";
		print hex;
	}' 2>/dev/null || echo "1"
}

# Print hex CPU bitmask from a space-separated list of CPU indices (0..63)
ark_hw_cpus_to_bitmask() {
	local list="$1"
	awk -v list="$list" 'BEGIN {
		n = split(list, arr, /[ \t,]+/);
		max_nib = -1;
		for (i = 1; i <= n; i++) {
			if (arr[i] == "" || arr[i] ~ /[^0-9]/) continue;
			idx = arr[i] + 0;
			if (idx < 0 || idx > 63) continue;
			nib = int(idx / 4);
			bit = idx % 4;
			v = 1;
			for (b = 0; b < bit; b++) v *= 2;
			if (int(nibble[nib] / v) % 2 == 0) nibble[nib] += v;
			if (nib > max_nib) max_nib = nib;
		}
		if (max_nib < 0) {
			print "0";
			exit;
		}
		out = "";
		for (k = max_nib; k >= 0; k--) {
			out = out sprintf("%x", nibble[k] + 0);
		}
		sub(/^0+/, "", out);
		if (out == "") out = "0";
		print out;
	}' 2>/dev/null || echo "0"
}

# -----------------------------------------------------------------------------
# Hardware & WAN Device Discovery
# -----------------------------------------------------------------------------

_ark_hw_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@"
	else
		uci -q "$@"
	fi
}

# Resolve a logical/VLAN/PPPoE device name to its underlying physical netdev
ark_hw_resolve_phys_dev() {
	local dev="$1"
	local root_prefix="${ARK_ROOT:-}"
	local uci_iface="" parent="" s=""

	[ -n "$dev" ] || return 0

	case "$dev" in
		pppoe-*)
			uci_iface="${dev#pppoe-}"
			dev="$(_ark_hw_uci get "network.${uci_iface}.device" || _ark_hw_uci get "network.${uci_iface}.ifname" || echo '')"
			[ -n "$dev" ] || return 0
			;;
	esac

	# Strip 802.1Q VLAN suffix (e.g. eth1.10 -> eth1)
	case "$dev" in
		*.*) parent="${dev%%.*}" ;;
	esac

	# Check named @device UCI section if no dot suffix
	if [ -z "$parent" ]; then
		for s in $(_ark_hw_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
			if [ "$(_ark_hw_uci get "network.$s.name" || echo '')" = "$dev" ]; then
				parent="$(_ark_hw_uci get "network.$s.ifname" || _ark_hw_uci get "network.$s.device" || echo '')"
				case "$parent" in *.*) parent="${parent%%.*}" ;; esac
				break
			fi
		done
	fi

	printf '%s\n' "${parent:-$dev}"
}

# Return space-separated deduplicated list of WAN devices (both VLAN and physical parent)
# Supports IPv4 WANs, tunnels (dslite/map/464xlat/6rd/6in4 via tunlink), cellular (wwan*) and IPv6-only wan6.
ark_hw_list_wan_phys_devs() {
	local sec dev phys out="" item found sec_proto sec_auto sec_dis wan1_dis tl has_v4_wan=0
	wan1_dis="$(_ark_hw_uci get network.ark_ports.wan1_disabled || echo 0)"
	for sec in $(_ark_hw_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p'); do
		case "$sec" in
			*_modem|*_mgmt|wan6|wan_6|wan[0-9]*6|wan[0-9]*_6) continue ;;
			wan|wan[0-9]*|wan_4|wan[0-9]*_4|wwan|wwan[0-9]*)
				sec_proto="$(_ark_hw_uci get "network.$sec.proto" || echo '')"
				[ -n "$sec_proto" ] && [ "$sec_proto" != "none" ] || continue
				sec_auto="$(_ark_hw_uci get "network.$sec.auto" || echo 1)"
				[ "$sec_auto" = "0" ] && continue
				sec_dis="$(_ark_hw_uci get "network.$sec.disabled" || echo 0)"
				[ "$sec_dis" = "1" ] && continue
				[ "$sec" = "wan" ] && [ "$wan1_dis" = "1" ] && continue
				has_v4_wan=1
				case "$sec_proto" in
					dslite|map|464xlat|6rd|6in4)
						tl="$(_ark_hw_uci get "network.$sec.tunlink" || echo wan6)"
						dev="$(_ark_hw_uci get "network.$tl.device" || _ark_hw_uci get "network.$tl.ifname" || echo '')"
						case "$dev" in
							@*) dev="$(_ark_hw_uci get "network.${dev#@}.device" || _ark_hw_uci get "network.${dev#@}.ifname" || echo '')" ;;
						esac
						[ -n "$dev" ] || dev="$(_ark_hw_uci get "network.$sec.ark_phys_port" || _ark_hw_uci get "network.$sec.device" || echo '')"
						;;
					qmi|mbim|ncm|modemmanager|wwan|3g)
						dev="$(ubus call "network.interface.$sec" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
						[ -n "$dev" ] || dev="$(_ark_hw_uci get "network.$sec.device" || _ark_hw_uci get "network.$sec.ifname" || echo '')"
						case "$dev" in
							/dev/*)
								if [ -d "${ARK_ROOT:-}/sys/class/net/wwan0" ]; then dev="wwan0"
								elif [ -d "${ARK_ROOT:-}/sys/class/net/usb0" ]; then dev="usb0"
								else dev=""; fi
								;;
						esac
						;;
					*)
						dev="$(_ark_hw_uci get "network.$sec.device" || _ark_hw_uci get "network.$sec.ifname" || echo '')"
						case "$dev" in
							@*) dev="$(_ark_hw_uci get "network.${dev#@}.device" || _ark_hw_uci get "network.${dev#@}.ifname" || echo '')" ;;
						esac
						;;
				esac
				[ -n "$dev" ] || continue
				case "$dev" in @*|/dev/*|lo|br-*|pppoe-*|wg*|tun*|tap*|ds-*|map-*|464-*|6rd-*|6in4-*) continue ;; esac
				phys="$(ark_hw_resolve_phys_dev "$dev")"
				for item in "$dev" "$phys"; do
					[ -n "$item" ] || continue
					found=0
					case " $out " in *" $item "*) found=1 ;; esac
					[ "$found" -eq 0 ] && out="${out:+$out }$item"
				done
				;;
		esac
	done
	# IPv6-only fallback (ex: wan6 direto em eth1 sem WAN IPv4)
	if [ "$has_v4_wan" -eq 0 ] || [ -z "$out" ]; then
		sec_proto="$(_ark_hw_uci get network.wan6.proto || echo '')"
		sec_auto="$(_ark_hw_uci get network.wan6.auto || echo 1)"
		sec_dis="$(_ark_hw_uci get network.wan6.disabled || echo 0)"
		if [ -n "$sec_proto" ] && [ "$sec_proto" != "none" ] && [ "$sec_auto" != "0" ] && [ "$sec_dis" != "1" ]; then
			dev="$(_ark_hw_uci get network.wan6.device || _ark_hw_uci get network.wan6.ifname || echo '')"
			case "$dev" in
				@*) dev="$(_ark_hw_uci get "network.${dev#@}.device" || _ark_hw_uci get "network.${dev#@}.ifname" || echo '')" ;;
			esac
			case "$dev" in
				''|@*|/dev/*|lo|br-*|pppoe-*|wg*|tun*|tap*) ;;
				*)
					phys="$(ark_hw_resolve_phys_dev "$dev")"
					for item in "$dev" "$phys"; do
						[ -n "$item" ] || continue
						found=0
						case " $out " in *" $item "*) found=1 ;; esac
						[ "$found" -eq 0 ] && out="${out:+$out }$item"
					done
					;;
			esac
		fi
	fi
	printf '%s\n' "$out"
}

# Count RX hardware queues exposed in sysfs for an interface
ark_hw_netdev_rx_queues() {
	local iface="$1"
	local root_prefix="${ARK_ROOT:-}"
	local q count=0
	for q in "${root_prefix}/sys/class/net/${iface}"/queues/rx-*; do
		[ -d "$q" ] && count=$((count + 1))
	done
	printf '%s\n' "$count"
}

# Count TX queues exposed in sysfs for an interface
ark_hw_netdev_tx_queues() {
	local iface="$1"
	local root_prefix="${ARK_ROOT:-}"
	local q count=0
	for q in "${root_prefix}/sys/class/net/${iface}"/queues/tx-*; do
		[ -d "$q" ] && count=$((count + 1))
	done
	printf '%s\n' "$count"
}

# Returns 0 if the physical/VLAN device backs an active/configured PPPoE WAN interface
ark_hw_is_pppoe_wan_dev() {
	local target="$1"
	local sec proto wdev wphys
	[ -n "$target" ] || return 1
	for sec in $(_ark_hw_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p'); do
		case "$sec" in
			wan|wan[0-9]*|wwan*) ;;
			*) continue ;;
		esac
		proto="$(_ark_hw_uci get "network.${sec}.proto" || echo '')"
		[ "$proto" = "pppoe" ] || continue
		wdev="$(_ark_hw_uci get "network.${sec}.device" || _ark_hw_uci get "network.${sec}.ifname" || echo '')"
		[ -n "$wdev" ] || continue
		wphys="$(ark_hw_resolve_phys_dev "$wdev")"
		if [ "$target" = "$wdev" ] || [ "$target" = "$wphys" ]; then
			return 0
		fi
	done
	return 1
}

# Return space-separated physical worker CPUs in CCD0/L3 domain on >= 8-core multi-CCD/SMT systems
ark_hw_ccd0_worker_cpus() {
	local cores="$1"
	local wifi_active="${2:-0}"
	local root_prefix="${ARK_ROOT:-}"
	local l3_file l3_raw l3_cpus l3_cnt=0 phys_l3="" phys_cnt=0 cand_cpus="" c sib_f prim out=""

	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -ge 8 ] || return 0

	l3_file="${root_prefix}/sys/devices/system/cpu/cpu0/cache/index3/shared_cpu_list"
	[ -r "$l3_file" ] || return 0
	l3_raw="$(cat "$l3_file" 2>/dev/null || echo '')"
	[ -n "$l3_raw" ] || return 0

	l3_cpus="$(awk -v raw="$l3_raw" 'BEGIN {
		n = split(raw, parts, /,/);
		out = "";
		for (i = 1; i <= n; i++) {
			gsub(/^[ \t]+|[ \t]+$/, "", parts[i]);
			if (parts[i] ~ /^[0-9]+-[0-9]+$/) {
				split(parts[i], r, /-/);
				a = r[1] + 0; b = r[2] + 0;
				for (k = a; k <= b; k++) out = (out == "" ? k : out " " k);
			} else if (parts[i] ~ /^[0-9]+$/) {
				out = (out == "" ? (parts[i] + 0) : out " " (parts[i] + 0));
			}
		}
		print out;
	}' 2>/dev/null || echo '')"
	[ -n "$l3_cpus" ] || return 0

	for c in $l3_cpus; do
		l3_cnt=$((l3_cnt + 1))
	done
	[ "$l3_cnt" -lt "$cores" ] || return 0

	for c in $l3_cpus; do
		sib_f="${root_prefix}/sys/devices/system/cpu/cpu${c}/topology/thread_siblings_list"
		if [ -r "$sib_f" ]; then
			prim="$(awk -F'[-,]' '{print $1+0; exit}' "$sib_f" 2>/dev/null || echo '')"
			if [ -n "$prim" ] && [ "$c" -eq "$prim" ] 2>/dev/null; then
				phys_l3="${phys_l3:+$phys_l3 }$c"
				phys_cnt=$((phys_cnt + 1))
			fi
		fi
	done

	if [ "$phys_cnt" -ge 4 ]; then
		cand_cpus="$phys_l3"
	else
		cand_cpus="$l3_cpus"
	fi

	for c in $cand_cpus; do
		[ "$c" -eq 1 ] && continue
		[ "$c" -eq 2 ] && continue
		if [ "$wifi_active" -eq 1 ] && [ "$c" -eq 3 ]; then
			continue
		fi
		out="${out:+$out }$c"
	done
	[ -n "$out" ] && printf '%s\n' "$out"
}

# Detect whether a Wi-Fi subsystem is actively present/enabled (returns 0=active, 1=absent/disabled)
ark_hw_detect_wifi_active() {
	local root_prefix="${ARK_ROOT:-}"
	local d state has_up_netdev=0 has_any_netdev=0 has_irq=0 has_uci_radio=0 has_enabled_radio=0 r dis

	for d in "${root_prefix}/sys/class/net"/phy* "${root_prefix}/sys/class/net"/wlan* "${root_prefix}/sys/class/net"/ath* "${root_prefix}/sys/class/net"/ra*; do
		[ -d "$d" ] || continue
		has_any_netdev=1
		state="$(cat "$d/operstate" 2>/dev/null || echo 'up')"
		[ "$state" != "down" ] && has_up_netdev=1
	done

	if grep -qE 'mt76|mt79|ath|qca|rtw|rtl|brcm|wifi|wlan' "${root_prefix}/proc/interrupts" 2>/dev/null; then
		has_irq=1
	fi

	for r in $(_ark_hw_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		has_uci_radio=1
		dis="$(_ark_hw_uci get "wireless.$r.disabled" || echo '0')"
		[ "$dis" != "1" ] && has_enabled_radio=1
	done

	# Active Wi-Fi netdev always wins
	[ "$has_up_netdev" -eq 1 ] && return 0

	# If UCI explicitly configures radios and ALL of them are disabled, treat Wi-Fi as off
	if [ "$has_uci_radio" -eq 1 ] && [ "$has_enabled_radio" -eq 0 ]; then
		return 1
	fi

	# Otherwise active if Wi-Fi IRQ or netdev is present
	[ "$has_irq" -eq 1 ] || [ "$has_any_netdev" -eq 1 ]
}

# -----------------------------------------------------------------------------
# Unified Latency / NAPI / GRO / GSO Profile (Single Source of Truth)
# -----------------------------------------------------------------------------

# Returns 0 if any enabled SQM queue actively shapes ingress (download > 0), else 1
ark_hw_has_ingress_sqm() {
	local sec en dl
	for sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		en="$(_ark_hw_uci get "sqm.${sec}.enabled" || echo '0')"
		[ "$en" = "1" ] || continue
		dl="$(_ark_hw_uci get "sqm.${sec}.download" || echo '0')"
		case "$dl" in ''|*[!0-9]*) dl=0 ;; esac
		[ "$dl" -gt 0 ] 2>/dev/null && return 0
	done
	return 1
}

# Prints 1-based slot and returns 0 when target_iface runs single-queue ingress SQM (ifb4* single TX queue)
_ark_hw_singleq_ingress_slot() {
	local target_iface="$1"
	local root_prefix="${ARK_ROOT:-}"
	local sec en dl sq_if net_dev slot=0 matched=0
	for sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		en="$(_ark_hw_uci get "sqm.${sec}.enabled" || echo '0')"
		[ "$en" = "1" ] || continue
		dl="$(_ark_hw_uci get "sqm.${sec}.download" || echo '0')"
		case "$dl" in ''|*[!0-9]*) dl=0 ;; esac
		[ "$dl" -gt 0 ] 2>/dev/null || continue
		slot=$((slot + 1))
		sq_if="$(_ark_hw_uci get "sqm.${sec}.interface" || true)"
		if [ "$sq_if" = "$target_iface" ] || [ "pppoe-${sq_if}" = "$target_iface" ]; then
			matched=1
		elif [ -z "$sq_if" ] && { [ "$sec" = "$target_iface" ] || [ "pppoe-$sec" = "$target_iface" ] || { [ "$sec" = "wan1" ] && [ "$target_iface" = "pppoe-wan" ]; }; }; then
			matched=1
		elif [ -n "$sq_if" ]; then
			net_dev="$(_ark_hw_uci get "network.${sq_if}.device" 2>/dev/null || _ark_hw_uci get "network.${sq_if}.ifname" 2>/dev/null || true)"
			[ "$net_dev" = "$target_iface" ] && matched=1
		fi
		if [ "$matched" -eq 1 ]; then
			if [ -d "${root_prefix}/sys/class/net/ifb4${target_iface}/queues/tx-1" ] || \
			   grep -Fqx "ifb4${target_iface}" "${root_prefix}/tmp/ark_sqm_cake_mq.state" 2>/dev/null; then
				return 1
			fi
			printf '%s\n' "$slot"
			return 0
		fi
	done
	return 1
}

# Returns 0 when any enabled SQM queue shapes egress (upload > 0) through a single-queue root qdisc
_ark_hw_has_singleq_egress_sqm() {
	local root_prefix="${ARK_ROOT:-}"
	local sec en ul sq_if qd
	for sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		en="$(_ark_hw_uci get "sqm.${sec}.enabled" || echo '0')"
		[ "$en" = "1" ] || continue
		ul="$(_ark_hw_uci get "sqm.${sec}.upload" || echo '0')"
		case "$ul" in ''|*[!0-9]*) ul=0 ;; esac
		[ "$ul" -gt 0 ] 2>/dev/null || continue
		sq_if="$(_ark_hw_uci get "sqm.${sec}.interface" || true)"
		case "$sq_if" in
			''|pppoe*|ppp*|*.*) return 0 ;;
		esac
		[ -d "${root_prefix}/sys/class/net/${sq_if}/queues/tx-1" ] || return 0
		grep -Fqx "$sq_if" "${root_prefix}/tmp/ark_sqm_cake_mq.state" 2>/dev/null && continue
		qd="$(_ark_hw_uci get "sqm.${sec}.qdisc" || echo cake)"
		[ "$qd" = "cake_mq" ] && continue
		return 0
	done
	return 1
}

# Computes ARK_LAT_MODE, ARK_GRO_CAP, ARK_GSO_CAP, ARK_GRO_TO, ARK_NAPI_DEF, ARK_BUDGET_USECS
ark_hw_latency_profile() {
	local sqm_on=0 hw_offload_on=0 max_dl=0 max_ul=0 s_sec s_en s_dl s_ul

	if _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		sqm_on=1
		for s_sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
			s_en="$(_ark_hw_uci get "sqm.${s_sec}.enabled" || echo '0')"
			[ "$s_en" = "1" ] || continue
			s_dl="$(_ark_hw_uci get "sqm.${s_sec}.download" || echo '0')"
			case "$s_dl" in ''|*[!0-9]*) s_dl=0 ;; esac
			[ "$s_dl" -gt "$max_dl" ] 2>/dev/null && max_dl="$s_dl"
			s_ul="$(_ark_hw_uci get "sqm.${s_sec}.upload" || echo '0')"
			case "$s_ul" in ''|*[!0-9]*) s_ul=0 ;; esac
			[ "$s_ul" -gt "$max_ul" ] 2>/dev/null && max_ul="$s_ul"
		done
	fi
	if [ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading_hw || echo '0')" = "1" ]; then
		hw_offload_on=1
	fi

	if [ "$sqm_on" -eq 1 ]; then
		ARK_LAT_MODE="sqm"
		if [ "$max_dl" -ge 1200000 ] 2>/dev/null; then
			ARK_GRO_CAP=32768
		elif [ "$max_dl" -ge 300000 ] 2>/dev/null; then
			ARK_GRO_CAP=16384
		else
			ARK_GRO_CAP=8192
		fi
		if [ "$max_ul" -gt 0 ] 2>/dev/null; then
			if [ "$max_ul" -ge 1200000 ] 2>/dev/null; then
				ARK_GSO_CAP=32768
			elif [ "$max_ul" -ge 300000 ] 2>/dev/null; then
				ARK_GSO_CAP=16384
			else
				ARK_GSO_CAP=8192
			fi
		else
			ARK_GSO_CAP="$ARK_GRO_CAP"
		fi
		# Respect explicit manual gso_max_bytes configured in ARK Shaper v2 (do not clobber back to 16384/8192)
		if [ "$(_ark_hw_uci get ark_shaper.main.enabled || echo '0')" = "1" ]; then
			local _as_eng _as_gso
			_as_eng="$(_ark_hw_uci get ark_shaper.main.engine || echo 'ark_shaper')"
			if [ -z "$_as_eng" ] || [ "$_as_eng" = "ark_shaper" ]; then
				_as_gso="$(_ark_hw_uci get ark_shaper.main.gso_max_bytes || echo '0')"
				case "$_as_gso" in ''|*[!0-9]*) _as_gso=0 ;; esac
				if [ "$_as_gso" -ge 1500 ] 2>/dev/null && [ "$_as_gso" -le 65536 ] 2>/dev/null; then
					ARK_GSO_CAP="$_as_gso"
				fi
			fi
		fi
		ARK_GRO_TO=20000
		ARK_NAPI_DEF=2
		ARK_BUDGET_USECS=4000
	elif [ "$hw_offload_on" -eq 1 ]; then
		ARK_LAT_MODE="hw_offload"
		ARK_GRO_CAP=65536
		ARK_GSO_CAP=65536
		ARK_GRO_TO=20000
		ARK_NAPI_DEF=2
		ARK_BUDGET_USECS=8000
	else
		ARK_LAT_MODE="cpu_only"
		ARK_GRO_CAP=65536
		ARK_GSO_CAP=65536
		ARK_GRO_TO=50000
		ARK_NAPI_DEF=4
		ARK_BUDGET_USECS=8000
	fi
}

# Apply net.core.netdev_budget_usecs respecting kernel CONFIG_HZ minimum floor
# (e.g. HZ=1000 -> >=2000us, HZ=250 -> >=8000us, OpenWrt ARM HZ=100 -> >=20000us)
ark_hw_apply_budget_usecs() {
	local target="${1:-8000}"
	local root_prefix="${ARK_ROOT:-}"
	local cand

	if [ -n "$root_prefix" ]; then
		printf '%s\n' "$target"
		return 0
	fi

	for cand in "$target" 8000 10000 20000; do
		[ "$cand" -lt "$target" ] 2>/dev/null && continue
		if sysctl -q -w "net.core.netdev_budget_usecs=$cand" 2>/dev/null; then
			printf '%s\n' "$cand"
			return 0
		fi
	done
	sysctl -n net.core.netdev_budget_usecs 2>/dev/null || printf '%s\n' "$target"
}

# F0-P1-09: Apply Gaming Ports NAPI weight/budget strictly on High/Ultra tiers (> 512 MiB RAM, >= 2 cores)
# so Low-Spec / Mid-Spec dev_weight=64 / netdev_budget=300 calibrated by ark-hardware-tune are never clobbered.
ark_hw_apply_gaming_napi_budget() {
	local root_prefix="${ARK_ROOT:-}"
	local mem_kb cores
	if [ -r "${root_prefix}/proc/meminfo" ]; then
		mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' "${root_prefix}/proc/meminfo" 2>/dev/null || echo 0)"
	else
		mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	fi
	if [ -r "${root_prefix}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${root_prefix}/proc/cpuinfo" 2>/dev/null || echo 1)"
	else
		cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	fi
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	if [ "$mem_kb" -gt 524288 ] && [ "$cores" -ge 2 ]; then
		if [ -z "$root_prefix" ] || [ "${ARK_SQM_TEST_BQL:-0}" = "1" ]; then
			sysctl -w net.core.dev_weight=64 net.core.netdev_budget=300 >/dev/null 2>&1 || true
		fi
		return 0
	fi
	return 1
}

# Apply txqueuelen, GSO, and GRO size caps via independent ip link calls
# so kernels <= 6.2 without gro_ipv4_max_size/gso_ipv4_max_size never abort gso_max_size or txqueuelen.
# Usage: ark_hw_apply_gso_gro_caps <dev> [gro_sz] [gso_sz] [txq]
ark_hw_apply_gso_gro_caps() {
	local dev="$1"
	local gro_sz="${2:-}"
	local gso_sz="${3:-}"
	local txq="${4:-}"
	local allow_ip=0

	[ -n "$dev" ] || return 0
	command -v ip >/dev/null 2>&1 || return 0
	if [ -z "${ARK_ROOT:-}" ]; then
		allow_ip=1
	else
		case "$(command -v ip 2>/dev/null)" in
			"${ARK_ROOT}"*|/tmp/*|/var/folders/*) allow_ip=1 ;;
		esac
	fi
	[ "$allow_ip" -eq 1 ] || return 0

	if [ -n "$txq" ]; then
		ip link set dev "$dev" txqueuelen "$txq" 2>/dev/null || true
	fi
	if [ -n "$gso_sz" ]; then
		ip link set dev "$dev" gso_max_size "$gso_sz" 2>/dev/null || true
		ip link set dev "$dev" gso_ipv4_max_size "$gso_sz" 2>/dev/null || true
	fi
	if [ -n "$gro_sz" ]; then
		ip link set dev "$dev" gro_max_size "$gro_sz" 2>/dev/null || true
		ip link set dev "$dev" gro_ipv4_max_size "$gro_sz" 2>/dev/null || true
	fi
}

# Apply unified GRO/GSO/NAPI settings to a single interface without cross-script clobbering
ark_hw_apply_iface_latency() {
	local iface="$1"
	local root_prefix="${ARK_ROOT:-}"
	local iface_dir="${root_prefix}/sys/class/net/${iface}"
	local eff_gro eff_gso

	[ -d "$iface_dir" ] || return 0
	[ -n "${ARK_GRO_CAP:-}" ] || ark_hw_latency_profile

	eff_gro="$ARK_GRO_CAP"
	eff_gso="${ARK_GSO_CAP:-$ARK_GRO_CAP}"
	if [ "${ARK_LAT_MODE:-}" = "sqm" ] && ! ark_hw_has_ingress_sqm; then
		# Keep TX GSO capped by upload profile for smooth egress shaping, while allowing 64KB RX GRO when ingress SQM is off
		eff_gro=65536
	fi

	case "$iface" in
		pppoe*)
			# Virtual PPPoE tunnel has no hardware NAPI poll loop: always zero flush/defer
			[ -w "$iface_dir/gro_flush_timeout" ] && echo 0 > "$iface_dir/gro_flush_timeout" 2>/dev/null || true
			[ -w "$iface_dir/napi_defer_hard_irqs" ] && echo 0 > "$iface_dir/napi_defer_hard_irqs" 2>/dev/null || true
			ark_hw_apply_gso_gro_caps "$iface" "" "$eff_gso" 128
			;;
		ifb*)
			if [ -z "$root_prefix" ]; then
				ethtool -K "$iface" rx-gro-list off 2>/dev/null || true
			fi
			ark_hw_apply_gso_gro_caps "$iface" "$ARK_GRO_CAP" "$ARK_GRO_CAP" 1000
			;;
		eth*|lan*|en*|igb*|ixgbe*|i40e*|igc*|wan*|sfp*)
			# Bridge-enslaved LAN ports keep 64KB GRO/GSO for intranet wire speed unless single-queue egress SQM < 1.2G caps bursts
			if [ -e "${iface_dir}/master" ]; then
				if [ "${ARK_LAT_MODE:-}" = "sqm" ] && [ "${ARK_GSO_CAP:-65536}" -lt 65536 ] 2>/dev/null && _ark_hw_has_singleq_egress_sqm; then
					eff_gro="$ARK_GSO_CAP"
					eff_gso="$ARK_GSO_CAP"
				else
					eff_gro=65536
					eff_gso=65536
				fi
			fi
			[ -w "$iface_dir/gro_flush_timeout" ] && echo "$ARK_GRO_TO" > "$iface_dir/gro_flush_timeout" 2>/dev/null || true
			[ -w "$iface_dir/napi_defer_hard_irqs" ] && echo "$ARK_NAPI_DEF" > "$iface_dir/napi_defer_hard_irqs" 2>/dev/null || true
			if [ -z "$root_prefix" ]; then
				ethtool -K "$iface" gro on gso on 2>/dev/null || true
				ethtool -K "$iface" rx-gro-list off 2>/dev/null || true
				ethtool -K "$iface" rx-udp-gro-forwarding on 2>/dev/null || true
			fi
			ark_hw_apply_gso_gro_caps "$iface" "$eff_gro" "$eff_gso" 1000
			;;
	esac
}

# -----------------------------------------------------------------------------
# Decoupled CPU-Topology RPS & IRQ Affinity Calculation
# -----------------------------------------------------------------------------

# Compute optimal RPS hex bitmask for an interface strictly from CPU topology (independent of RAM tier)
ark_hw_compute_rps_target() {
	local iface="$1"
	local cpu_cores="$2"
	local wifi_active="$3"
	local wan_phys_list="${4:-}"
	local root_prefix="${ARK_ROOT:-}"
	local rx_q cpu_list c is_ipoe_wan=0 ccd_cpus ipoe_sw_boost=0 orig_iface="$iface" _ing_slot="" _lan_spread=""

	case "$cpu_cores" in ''|*[!0-9]*) cpu_cores=1 ;; esac
	if [ "$cpu_cores" -le 1 ]; then
		printf '0\n'
		return 0
	fi

	# Virtual tunnels, bridges, loopbacks and IFBs never take software RPS
	case "$iface" in
		lo|ifb*|br-*|wg*|tailscale*|zt*|tun*|tap*|sit*|gre*|veth*|teql*)
			printf '0\n'
			return 0
			;;
	esac

	# Hardware multi-queue RSS NICs (rx_queues > 1) keep rps=0 to preserve native RSS cache locality
	rx_q="$(ark_hw_netdev_rx_queues "$iface")"
	if [ "$rx_q" -gt 1 ] 2>/dev/null; then
		printf '0\n'
		return 0
	fi

	# PPPoE/VLAN WAN stays at rps=0 (avoids double-RPS); IPoE/DHCP single-queue WAN gets worker RPS to decouple IFB/CAKE
	case " $wan_phys_list " in
		*" $iface "*)
			if ark_hw_is_pppoe_wan_dev "$iface"; then
				printf '0\n'
				return 0
			fi
			case "$iface" in
				*.*)
					printf '0\n'
					return 0
					;;
			esac
			is_ipoe_wan=1
			;;
	esac

	if [ "$is_ipoe_wan" -eq 1 ]; then
		if [ "$cpu_cores" -ge 4 ] && \
		   ! _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'" && \
		   [ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)" != "1" ]; then
			ipoe_sw_boost=1
		fi
		iface="pppoe-ipoe"
	fi

	case "$iface" in
		pppoe*)
			if [ "$cpu_cores" -eq 2 ]; then
				if [ -d "${root_prefix}/sys/class/net/ifb4${orig_iface}/queues/tx-1" ]; then
					# V-P1-6: Multi-queue IFB (cake_mq) on 2-core: spread across CPU0+CPU1 (0x3) so XPS tx-1 is not starved
					printf '3\n'
				else
					# Offload PPPoE/IPoE L3/SQM to CPU0 while Eth+Wi-Fi IRQs stay on CPU1
					printf '1\n'
				fi
			elif [ "$cpu_cores" -eq 3 ]; then
				printf '3\n'
			elif [ "$cpu_cores" -eq 4 ]; then
				if [ "$ipoe_sw_boost" -eq 1 ]; then
					# 4-core IPoE sem SQM e sem PPE HW: expande para CPU0..2 (0x7) evitando gargalo em 2 nucleos
					printf '7\n'
				elif _ing_slot="$(_ark_hw_singleq_ingress_slot "$orig_iface")"; then
					# Single-queue ifb4* (CAKE/HFSC) serializes on 1 root_lock + 1 ri_tasklet:
					# pin WAN RPS to 1 dedicated worker core (CPU1 with Wi-Fi, CPU2 when wired-only;
					# secondary Multi-WAN -> CPU0) to eliminate root_lock bouncing and CPU0 mt76-tx RT contention.
					if [ "$_ing_slot" -ge 2 ] 2>/dev/null; then
						printf '1\n'
					elif [ "$wifi_active" -eq 1 ]; then
						printf '2\n'
					else
						printf '4\n'
					fi
				elif [ "$wifi_active" -eq 1 ]; then
					if [ -d "${root_prefix}/sys/class/net/ifb4${orig_iface}/queues/tx-1" ]; then
						if _ark_hw_has_singleq_egress_sqm; then
							# Single-queue egress SQM (e.g. PPPoE) pins UL to CPU0: keep DL cake_mq on CPU1,3 (0xa), isolating CPU0 (UL) and CPU2 (Wi-Fi IRQ)
							printf 'a\n'
						else
							# Multi-queue IFB (cake_mq) on 4-core + Wi-Fi: spread across CPU0,1,3 (0xb) isolating CPU2 for Wi-Fi IRQ
							printf 'b\n'
						fi
					else
						# Non-SQM (or upload-only): CPU0..1 (0x3) isolates CPU2 (Wi-Fi) and CPU3 (Eth DMA RX)
						printf '3\n'
					fi
				elif [ -d "${root_prefix}/sys/class/net/ifb4${orig_iface}/queues/tx-1" ] && _ark_hw_has_singleq_egress_sqm; then
					# Wired-only 4-core + single-queue egress SQM + multi-queue IFB (cake_mq): spread DL across CPU1..3 (0xe), keeping CPU0 for UL
					printf 'e\n'
				else
					# Wired-only 4-core (or Wi-Fi disabled): unlock CPU2 -> CPU0..2 (0x7)
					printf '7\n'
				fi
			elif [ "$cpu_cores" -ge 8 ]; then
				ccd_cpus="$(ark_hw_ccd0_worker_cpus "$cpu_cores" "$wifi_active")"
				if [ -n "$ccd_cpus" ]; then
					ark_hw_cpus_to_bitmask "$ccd_cpus"
				else
					# 8+ cores: CPU0 + dedicated worker cores CPU4..N-1 (plus CPU3 if no Wi-Fi)
					cpu_list="0"
					[ "$wifi_active" -eq 0 ] && cpu_list="$cpu_list 3"
					c=4
					while [ "$c" -lt "$cpu_cores" ]; do
						cpu_list="$cpu_list $c"
						c=$((c + 1))
					done
					ark_hw_cpus_to_bitmask "$cpu_list"
				fi
			else
				# 5..7 cores: CPU0,1 + CPU4..N-1 (plus CPU2 if no Wi-Fi or IPoE SW boost; skips CPU3 Eth RX)
				cpu_list="0 1"
				if [ "$wifi_active" -eq 0 ] || [ "$ipoe_sw_boost" -eq 1 ]; then
					cpu_list="$cpu_list 2"
				fi
				c=4
				while [ "$c" -lt "$cpu_cores" ]; do
					cpu_list="$cpu_list $c"
					c=$((c + 1))
				done
				ark_hw_cpus_to_bitmask "$cpu_list"
			fi
			;;
		lan[0-9]*)
			if [ "$cpu_cores" -le 2 ]; then
				if [ "$cpu_cores" -eq 2 ] && _ark_hw_is_2c_router_sqm "$cpu_cores"; then
					if [ "$wifi_active" -eq 0 ] && _ark_hw_is_2c_ipoe_cake_mq "$cpu_cores"; then
						# T1 (wired-only dual-core IPoE + cake_mq): Eth IRQs dividem CPU0/CPU1, LAN upload vai para CPU0
						printf '1\n'
					else
						# C (dual-core router SQM, DHCP e PPPoE): Eth IRQs/NAPI + DL CAKE em CPU0 (zero IPI), LAN upload CAKE em CPU1
						printf '2\n'
					fi
				else
					printf '0\n'
				fi
			elif [ "$cpu_cores" -eq 3 ]; then
				printf '3\n'
			elif [ "$cpu_cores" -eq 4 ]; then
				_lan_spread="$(_ark_hw_uci get equipe_perf.settings.lan_rps_spread 2>/dev/null || echo auto)"
				if [ "$_lan_spread" = "0" ]; then
					printf '1\n'
				elif [ "$_lan_spread" = "1" ]; then
					if [ "$wifi_active" -eq 1 ]; then
						printf '3\n'
					else
						printf '7\n'
					fi
				elif _ark_hw_has_singleq_egress_sqm; then
					# Pin LAN upload RPS onto CPU0 (0x1) to avoid egress CAKE root_lock bouncing and decouple from CPU1/CPU2 ingress SQM
					printf '1\n'
				elif [ "$wifi_active" -eq 1 ]; then
					# 4-Core: isolate CPU2 (Wi-Fi IRQ + napi/phy*) when Wi-Fi is active; unlock CPU0..2 (0x7) when wired-only
					printf '3\n'
				else
					printf '7\n'
				fi
			elif [ "$cpu_cores" -ge 8 ]; then
				ccd_cpus="$(ark_hw_ccd0_worker_cpus "$cpu_cores" "$wifi_active")"
				if [ -n "$ccd_cpus" ]; then
					ark_hw_cpus_to_bitmask "$ccd_cpus"
				else
					cpu_list="0"
					[ "$wifi_active" -eq 0 ] && cpu_list="$cpu_list 3"
					c=4
					while [ "$c" -lt "$cpu_cores" ]; do
						cpu_list="$cpu_list $c"
						c=$((c + 1))
					done
					ark_hw_cpus_to_bitmask "$cpu_list"
				fi
			else
				cpu_list="0 1 2"
				c=4
				while [ "$c" -lt "$cpu_cores" ]; do
					cpu_list="$cpu_list $c"
					c=$((c + 1))
				done
				ark_hw_cpus_to_bitmask "$cpu_list"
			fi
			;;
		phy*|wlan*|ath*|ra*)
			if [ "$cpu_cores" -le 2 ]; then
				printf '0\n'
			elif [ "$cpu_cores" -eq 3 ]; then
				printf '1\n'
			elif [ "$cpu_cores" -eq 4 ]; then
				if _ark_hw_has_singleq_egress_sqm; then
					# Pin Wi-Fi upload RPS onto CPU0 (0x1) to avoid egress CAKE root_lock bouncing and keep CPU1 free for ingress SQM
					printf '1\n'
				else
					# CPU0..1 (0x3): offloads Wi-Fi RX away from CPU2 (Wi-Fi IRQ/tasklet) and CPU3 (Eth RX)
					printf '3\n'
				fi
			elif [ "$cpu_cores" -ge 8 ]; then
				ccd_cpus="$(ark_hw_ccd0_worker_cpus "$cpu_cores" "$wifi_active")"
				if [ -n "$ccd_cpus" ]; then
					ark_hw_cpus_to_bitmask "$ccd_cpus"
				else
					# Avoids CPU1/CPU2 (Eth) and CPU3 (Wi-Fi IRQ)
					cpu_list="0"
					c=4
					while [ "$c" -lt "$cpu_cores" ]; do
						cpu_list="$cpu_list $c"
						c=$((c + 1))
					done
					ark_hw_cpus_to_bitmask "$cpu_list"
				fi
			else
				cpu_list="0 1"
				c=4
				while [ "$c" -lt "$cpu_cores" ]; do
					cpu_list="$cpu_list $c"
					c=$((c + 1))
				done
				ark_hw_cpus_to_bitmask "$cpu_list"
			fi
			;;
		eth*|en*)
			if [ -d "${root_prefix}/sys/class/net/${iface}/brport" ] || [ -e "${root_prefix}/sys/class/net/${iface}/master" ]; then
				if [ "$cpu_cores" -le 2 ]; then
					printf '0\n'
				elif [ "$cpu_cores" -eq 3 ]; then
					printf '3\n'
				elif [ "$cpu_cores" -eq 4 ]; then
					if _ark_hw_has_singleq_egress_sqm; then
						printf '1\n'
					elif [ "$wifi_active" -eq 1 ]; then
						printf '3\n'
					else
						printf '7\n'
					fi
				elif [ "$cpu_cores" -ge 8 ]; then
					ccd_cpus="$(ark_hw_ccd0_worker_cpus "$cpu_cores" "$wifi_active")"
					if [ -n "$ccd_cpus" ]; then
						ark_hw_cpus_to_bitmask "$ccd_cpus"
					else
						cpu_list="0"
						[ "$wifi_active" -eq 0 ] && cpu_list="$cpu_list 3"
						c=4
						while [ "$c" -lt "$cpu_cores" ]; do
							cpu_list="$cpu_list $c"
							c=$((c + 1))
						done
						ark_hw_cpus_to_bitmask "$cpu_list"
					fi
				else
					cpu_list="0 1 2"
					c=4
					while [ "$c" -lt "$cpu_cores" ]; do
						cpu_list="$cpu_list $c"
						c=$((c + 1))
					done
					ark_hw_cpus_to_bitmask "$cpu_list"
				fi
			else
				# Raw physical conduit ethernet (e.g. DSA master) stays at rps=0
				printf '0\n'
			fi
			;;
		*)
			# Other interfaces stay at rps=0
			printf '0\n'
			;;
	esac
}

# Detects whether dual-core runs router mode with active SQM (DHCP/IPoE or PPPoE -> Profile C)
_ark_hw_is_2c_router_sqm() {
	local cores="${1:-1}"
	[ "$cores" -eq 2 ] 2>/dev/null || return 1
	_ark_hw_is_ap_mode && return 1
	_ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'" || return 1
	return 0
}

# Detects whether dual-core runs router IPoE/DHCP with active SQM (non-PPPoE)
_ark_hw_is_2c_ipoe_sqm() {
	local cores="${1:-1}" root_prefix="${ARK_ROOT:-}" p
	_ark_hw_is_2c_router_sqm "$cores" || return 1
	for p in "${root_prefix}/sys/class/net"/pppoe*; do
		[ -e "$p" ] && return 1
	done
	if _ark_hw_uci show network 2>/dev/null | grep -qE "^network\.wan[^.]*\.proto='pppoe'"; then
		return 1
	fi
	return 0
}

# Detects whether dual-core runs router IPoE/DHCP with multi-queue cake_mq IFB (eligible for T1/W3 split)
_ark_hw_is_2c_ipoe_cake_mq() {
	local cores="${1:-1}" root_prefix="${ARK_ROOT:-}" p _ifb_n
	_ark_hw_is_2c_ipoe_sqm "$cores" || return 1
	for p in "${root_prefix}/sys/class/net"/ifb4*/queues/tx-1; do
		[ -d "$p" ] || continue
		_ifb_n="${p#${root_prefix}/sys/class/net/}"
		_ifb_n="${_ifb_n%%/queues/tx-1}"
		case "$_ifb_n" in
			ifb4pppoe*) continue ;;
		esac
		return 0
	done
	return 1
}

# Detects whether dual-core CPU0 is actively reserved for PPPoE/SQM L3 workload (router mode)
_ark_hw_has_pppoe_or_sqm() {
	local root_prefix="${ARK_ROOT:-}"
	local p
	if _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		return 0
	fi
	# Em Modo AP/Bridge puro (sem SQM), CPU0 nao processa PPPoE/NAT mesmo se restar secao wan legada no UCI
	if _ark_hw_is_ap_mode; then
		return 1
	fi
	for p in "${root_prefix}/sys/class/net"/pppoe*; do
		[ -e "$p" ] && return 0
	done
	if _ark_hw_uci show network 2>/dev/null | grep -qE "^network\.wan[^.]*\.proto='pppoe'"; then
		return 0
	fi
	return 1
}

# Detects whether this node operates as an L2 Access Point / HUB / Satellite (no local NAT gateway)
_ark_hw_is_ap_mode() {
	local nm role dhcp_ig lan_gw lan_proto
	nm="$(_ark_hw_uci get equipe_dashboard.main.network_mode 2>/dev/null || _ark_hw_uci get equipe_dashboard.general.network_mode 2>/dev/null || true)"
	case "$nm" in
		ap|hub|satellite|secondary) return 0 ;;
	esac
	role="$(_ark_hw_uci get equipe_dashboard.general.role 2>/dev/null || _ark_hw_uci get equipe_dashboard.mesh.role 2>/dev/null || true)"
	case "$role" in
		ap|hub|satellite|secondary) return 0 ;;
		master|primary|gateway) return 1 ;;
	esac
	[ "$nm" = "router" ] && return 1
	dhcp_ig="$(_ark_hw_uci get dhcp.lan.ignore 2>/dev/null || echo '0')"
	lan_gw="$(_ark_hw_uci get network.lan.gateway 2>/dev/null || true)"
	lan_proto="$(_ark_hw_uci get network.lan.proto 2>/dev/null || true)"
	[ "$dhcp_ig" = "1" ] && { [ -n "$lan_gw" ] || [ "$lan_proto" = "dhcp" ]; } && return 0
	return 1
}

# Canonical RAM-tier sysctl parameters shared by ark-hardware-tune and system_hardware_auto_tune (SYS-20)
ark_hw_compute_ram_tier_params() {
	local mem_kb="${1:-262144}" cores="${2:-1}" tier_ov="${3:-}" tier=""
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=262144 ;; esac
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	if [ -n "$tier_ov" ]; then
		tier="$tier_ov"
	elif [ "$mem_kb" -lt 114688 ]; then
		tier="ultra_low"
	elif [ "$mem_kb" -le 196608 ] || [ "$cores" -le 1 ]; then
		tier="low"
	elif [ "$mem_kb" -le 393216 ]; then
		tier="standard"
	elif [ "$mem_kb" -le 1572864 ]; then
		tier="high"
	else
		tier="extreme"
	fi
	ARK_RAM_TIER="$tier"
	ARK_RPS_ENTRIES=0
	case "$tier" in
		ultra_low)
			ARK_CT_MAX=16384; ARK_TCP_BUF=524288; ARK_BACKLOG=1000; ARK_MIN_FREE=4096
			ARK_BUDGET=300; ARK_DEV_WEIGHT=64; ARK_UHTTPD_CONNS=30
			ARK_QDISC_MEM="2Mb"; ARK_QDISC_LIMIT=1024; ARK_QDISC_ECN="noecn"
			ARK_VFS_CACHE=150; ARK_DIRTY=10; ARK_DIRTY_BG=5; ARK_DNS_CACHE=150
			;;
		low)
			ARK_CT_MAX=32768; ARK_TCP_BUF=1048576; ARK_BACKLOG=2000; ARK_MIN_FREE=4096
			ARK_BUDGET=300; ARK_DEV_WEIGHT=64; ARK_UHTTPD_CONNS=30
			ARK_QDISC_MEM="2Mb"; ARK_QDISC_LIMIT=1024; ARK_QDISC_ECN="noecn"
			ARK_VFS_CACHE=120; ARK_DIRTY=15; ARK_DIRTY_BG=7; ARK_DNS_CACHE=500
			;;
		standard|mid)
			ARK_RAM_TIER="standard"
			ARK_CT_MAX=65536; ARK_TCP_BUF=4194304; ARK_BACKLOG=5000; ARK_MIN_FREE=16384
			ARK_BUDGET=300; ARK_DEV_WEIGHT=64; ARK_UHTTPD_CONNS=80
			ARK_QDISC_MEM="16Mb"; ARK_QDISC_LIMIT=10240; ARK_QDISC_ECN="ecn"
			ARK_VFS_CACHE=100; ARK_DIRTY=20; ARK_DIRTY_BG=10; ARK_DNS_CACHE=1000
			;;
		high)
			ARK_CT_MAX=131072; ARK_TCP_BUF=16777216; ARK_BACKLOG=10000; ARK_MIN_FREE=65536
			if [ "$mem_kb" -le 550000 ] || { command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; }; then
				ARK_MIN_FREE=16384
			fi
			ARK_BUDGET=1200; ARK_DEV_WEIGHT=256; ARK_UHTTPD_CONNS=150
			ARK_QDISC_MEM="64Mb"; ARK_QDISC_LIMIT=10240; ARK_QDISC_ECN="ecn"
			ARK_VFS_CACHE=100; ARK_DIRTY=20; ARK_DIRTY_BG=10; ARK_DNS_CACHE=2500
			;;
		extreme|ultra|*)
			ARK_RAM_TIER="extreme"
			ARK_CT_MAX=262144; ARK_TCP_BUF=16777216; ARK_BACKLOG=25000; ARK_MIN_FREE=131072
			ARK_BUDGET=1200; ARK_DEV_WEIGHT=256; ARK_UHTTPD_CONNS=150
			ARK_QDISC_MEM="64Mb"; ARK_QDISC_LIMIT=10240; ARK_QDISC_ECN="ecn"
			ARK_VFS_CACHE=100; ARK_DIRTY=20; ARK_DIRTY_BG=10; ARK_DNS_CACHE=5000
			if [ "$mem_kb" -ge 3670016 ]; then
				ARK_TCP_BUF=33554432; ARK_QDISC_LIMIT=20480; ARK_BACKLOG=50000
			fi
			;;
	esac
}

# Ensures bridger never blacklists a bridged uplink port (e.g. "wan" inside br-lan on Dumb APs)
ark_hw_bridger_ensure_uplink() {
	local root_prefix="${ARK_ROOT:-}"
	local br_cfg="${root_prefix}/etc/config/bridger"
	local br_sec="" dirty=0
	[ -f "$br_cfg" ] || return 0
	if [ -d "${root_prefix}/sys/class/net/br-lan/brif/wan" ] || \
	   _ark_hw_uci show network 2>/dev/null | grep -qE "ports=.*'wan'"; then
		for br_sec in $(_ark_hw_uci show bridger 2>/dev/null | sed -n 's/^bridger\.\([^.=]*\)=defaults$/\1/p'); do
			[ -n "$br_sec" ] || continue
			if _ark_hw_uci get "bridger.${br_sec}.blacklist" 2>/dev/null | grep -qw "wan"; then
				_ark_hw_uci del_list "bridger.${br_sec}.blacklist=wan" >/dev/null 2>&1 || true
				dirty=1
			fi
		done
		[ "$dirty" = "1" ] && _ark_hw_uci commit bridger >/dev/null 2>&1 || true
	fi
	return 0
}

# Distribute hardware IRQs (and NAPI kthreads on live systems) respecting multi-queue RSS NICs
ark_hw_tune_irq_affinity() {
	local cores="$1"
	local scope="${2:-all}"
	local root_prefix="${ARK_ROOT:-}"
	local proc_int="${root_prefix}/proc/interrupts"
	local proc_irq="${root_prefix}/proc/irq"
	local wifi_active=0 eth_mask=2 eth_alt_mask=2 wifi_mask=2 wifi_cpu=-1
	local eth_irq_count=0 eth_idx=0 irq name target_mask
	local rss_cpus="" rss_count=0 c slot chosen_cpu has_rx_rss=0 _qrx

	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -ge 2 ] || return 0

	ark_hw_detect_wifi_active && wifi_active=1

	if [ "$cores" -ge 8 ]; then
		eth_mask=2
		eth_alt_mask=4
		wifi_mask=8
		wifi_cpu=3
	elif [ "$cores" -ge 4 ]; then
		eth_mask=2
		eth_alt_mask=8
		wifi_mask=4
		wifi_cpu=2
	elif [ "$cores" -eq 3 ]; then
		eth_mask=2
		eth_alt_mask=2
		wifi_mask=4
		wifi_cpu=2
	else
		# Dual-core (e.g., MediaTek MT7981 / IPQ5018 / x86 2-core):
		# - Router mode with PPPoE or SQM keeps CPU0 dedicated to PPPoE/L3/CAKE (rps=1) and Eth+Wi-Fi on CPU1.
		# - AP/Bridge mode (or non-PPPoE without SQM) splits Ethernet onto CPU0 and Wi-Fi onto CPU1
		#   instead of leaving CPU0 completely idle while CPU1 saturates at 100%.
		if _ark_hw_is_2c_router_sqm "$cores"; then
			if [ "$wifi_active" -eq 0 ] && _ark_hw_is_2c_ipoe_cake_mq "$cores"; then
				# T1 (wired-only dual-core IPoE/DHCP + cake_mq): divide Eth IRQs entre CPU0/CPU1 (+21-33% bidir)
				eth_mask=1
				eth_alt_mask=2
			else
				# C (dual-core router SQM, DHCP e PPPoE): Eth IRQs/NAPI + DL CAKE em CPU0 (zero IPI); UL CAKE + Wi-Fi em CPU1
				eth_mask=1
				eth_alt_mask=1
			fi
			wifi_mask=2
			wifi_cpu=1
		elif _ark_hw_has_pppoe_or_sqm; then
			eth_mask=2
			eth_alt_mask=2
			wifi_mask=2
			wifi_cpu=1
		elif [ "$wifi_active" -eq 1 ]; then
			eth_mask=1
			eth_alt_mask=1
			wifi_mask=2
			wifi_cpu=1
		else
			eth_mask=1
			eth_alt_mask=2
			wifi_mask=2
			wifi_cpu=1
		fi
	fi

	# Detect PCI BDFs of active USB Ethernet NICs (e.g. USB 2.5GbE r8152/ax88179 behind xhci_hcd)
	local usb_nic_bdfs="" _ndev _ndev_link _bdf
	if [ "$scope" != "wifi" ]; then
		for _ndev in "${root_prefix}/sys/class/net"/*; do
			[ -e "$_ndev/device" ] || [ -L "$_ndev/device" ] || continue
			[ -d "$_ndev/wireless" ] || [ -d "$_ndev/phy80211" ] && continue
			_ndev_link="$(readlink -f "$_ndev/device" 2>/dev/null || true)"
			case "$_ndev_link" in
				*usb*) ;;
				*) _ndev_link="$(readlink "$_ndev/device" 2>/dev/null || true)" ;;
			esac
			case "$_ndev_link" in
				*usb*)
					_bdf="$(printf '%s\n' "$_ndev_link" | sed -n 's|.*/\([0-9a-fA-F]\{4\}:[0-9a-fA-F]\{2\}:[0-9a-fA-F]\{2\}\.[0-9]\)/usb.*|\1|p')"
					if [ -n "$_bdf" ]; then
						case "|${usb_nic_bdfs}|" in
							*"|${_bdf}|"*) ;;
							*) usb_nic_bdfs="${usb_nic_bdfs:+${usb_nic_bdfs}|}${_bdf}" ;;
						esac
					fi
					;;
			esac
		done
	fi

	# Blindagem Qualcomm QSDK / NSS / ECM (IPQ5332 / Acer Predator T7):
	# Preserva a afinidade nativa EDMA/NSS/PPE-DS/QCN9224 do kernel QSDK; concentrar todas as IRQs
	# ath*/qca* em 1 unico core (CPU2) pode causar starvation de aneis MHI/REO ou soft-lockup sob boot/carga.
	if command -v ark_has_qsdk_ecm >/dev/null 2>&1; then
		ark_has_qsdk_ecm && return 0
	elif [ -d "${root_prefix}/sys/module/qca_nss_ecm" ] || [ -d "${root_prefix}/sys/kernel/debug/ecm" ] || \
	     grep -q "qcawificfg80211" "${root_prefix}/etc/config/wireless" 2>/dev/null; then
		return 0
	fi

	if [ -f "$proc_int" ] && [ -d "$proc_irq" ]; then
		if [ "$scope" != "wifi" ]; then
			# Count Ethernet IRQs to detect true Multi-Queue RSS NICs (>=4 queues or >2 with sysfs rx-1)
			eth_irq_count="$(awk -v ubdf="$usb_nic_bdfs" '
				/ethernet|mtk_eth|edma|nss|igb|igc|i225|ixgbe|i40e|e1000|r8169|r8125|r8126|virtio|mlx|bnxt|sfc/ || $NF ~ /^(eth|enp|eno|ens)[0-9]/ { c++; next }
				ubdf != "" && /xhci_hcd/ && $0 ~ ubdf { c++ }
				END { print c+0 }
			' "$proc_int" 2>/dev/null || echo 0)"

			for _qrx in "${root_prefix}/sys/class/net"/*/queues/rx-1; do
				[ -d "$_qrx" ] && { has_rx_rss=1; break; }
			done

			# Build round-robin CPU list ONLY for true Multi-Queue RSS NICs (avoids colliding 3-IRQ single-RX mtk_eth onto CPU2)
			if [ "$cores" -ge 4 ] && { [ "$eth_irq_count" -ge 4 ] || { [ "$eth_irq_count" -gt 2 ] && [ "$has_rx_rss" -eq 1 ]; }; }; then
				c=1
				while [ "$c" -lt "$cores" ]; do
					if [ "$wifi_active" -eq 1 ] && [ "$c" -eq "$wifi_cpu" ]; then
						c=$((c + 1))
						continue
					fi
					rss_cpus="${rss_cpus:+$rss_cpus }$c"
					rss_count=$((rss_count + 1))
					c=$((c + 1))
				done
				# Append CPU0 as final RSS slot for 1:1 wired-only mapping, or on 4-core Wi-Fi+RSS (>=4 ETH IRQs)
				# so 4 RX rings spread across 3 cores (CPU1, CPU3, CPU0) instead of folding onto 2 while keeping CPU2 for Wi-Fi.
				if { [ "$wifi_active" -eq 0 ] && [ "$eth_irq_count" -ge "$cores" ]; } || \
				   { [ "$cores" -eq 4 ] && [ "$wifi_active" -eq 1 ] && [ "$has_rx_rss" -eq 1 ] && [ "$eth_irq_count" -ge 4 ]; }; then
					rss_cpus="${rss_cpus:+$rss_cpus }0"
					rss_count=$((rss_count + 1))
				fi
			fi
		fi

		awk -v ubdf="$usb_nic_bdfs" '
			/ethernet|mtk_eth|edma|nss|igb|igc|i225|ixgbe|i40e|e1000|r8169|r8125|r8126|virtio|mlx|bnxt|sfc|mt76|mt79|ath|qca|rtw|rtl|brcm|wifi|wlan/ || $NF ~ /^(eth|enp|eno|ens)[0-9]/ { sub(/:/, "", $1); print $1, $NF; next }
			ubdf != "" && /xhci_hcd/ && $0 ~ ubdf { sub(/:/, "", $1); print $1, "usb_eth_xhci" }
		' "$proc_int" 2>/dev/null | while read -r irq name; do
			[ -n "$irq" ] && [ -f "${proc_irq}/${irq}/smp_affinity" ] || continue
			case "$name" in
				usb_eth_xhci|*ethernet*|mtk_eth|*eth*|enp*|eno*|ens*|*edma*|*nss*|*igb*|*igc*|*i225*|*ixgbe*|*i40e*|*e1000*|*r8169*|*r8125*|*r8126*|*virtio*|*mlx*|*bnxt*|*sfc*)
					[ "$scope" = "wifi" ] && continue
					if [ "$rss_count" -gt 0 ]; then
						slot=$(( (eth_idx % rss_count) + 1 ))
						chosen_cpu="$(printf '%s\n' "$rss_cpus" | awk -v s="$slot" '{print $s}')"
						target_mask="$(ark_hw_cpu_bitmask "$chosen_cpu")"
						echo "$target_mask" > "${proc_irq}/${irq}/smp_affinity" 2>/dev/null || true
					elif [ "$((eth_idx % 2))" -eq 0 ]; then
						echo "$eth_mask" > "${proc_irq}/${irq}/smp_affinity" 2>/dev/null || true
					else
						echo "$eth_alt_mask" > "${proc_irq}/${irq}/smp_affinity" 2>/dev/null || true
					fi
					eth_idx=$((eth_idx + 1))
					;;
				mt76*|mt79*|ath*|qca*|rtw*|rtl*|brcm*|*wifi*|*wlan*)
					echo "$wifi_mask" > "${proc_irq}/${irq}/smp_affinity" 2>/dev/null || true
					;;
			esac
		done
		# Keep SPI1 (leds_ws2812b) IRQ off CPU0 on 4+ core routers to avoid starvation timeouts under upload softirq load
		if [ "$cores" -ge 4 ] && [ "$scope" != "wifi" ] && { [ -d "${root_prefix}/sys/module/leds_ws2812b" ] || grep -q "1100b00" "$proc_int" 2>/dev/null; }; then
			awk '/1100b00|spi1/ { sub(/:/, "", $1); print $1 }' "$proc_int" 2>/dev/null | while read -r irq; do
				[ -n "$irq" ] && [ -w "${proc_irq}/${irq}/smp_affinity" ] || continue
				echo "$wifi_mask" > "${proc_irq}/${irq}/smp_affinity" 2>/dev/null || true
			done
		fi
	fi

	# Pin threaded NAPI & mt76-tx kthreads on live systems (or when ARK_HW_TEST_TASKSET=1)
	if [ -z "$root_prefix" ] || [ "${ARK_HW_TEST_TASKSET:-0}" = "1" ]; then
		if [ -z "$root_prefix" ] && [ "$scope" != "wifi" ]; then
			[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" ] && ! command -v ark_kernel_mtk_sysfs_sync >/dev/null 2>&1 && . "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" 2>/dev/null || true
			command -v ark_kernel_mtk_sysfs_sync >/dev/null 2>&1 && ark_kernel_mtk_sysfs_sync
		fi
		if command -v taskset >/dev/null 2>&1; then
			local napi_eth_idx=0 npid nname
			# Sort deterministically by NAPI ID suffix (e.g. napi/mtk_eth-5 TX before -6 RX), falling back to PID
			ps -w 2>/dev/null | awk '/\[napi\/|\[mt76-tx/ {
				pid=$1; sub(/^[^[]*\[/, "[");
				key=pid;
				if (match($0, /-[0-9]+\]$/)) key=substr($0, RSTART + 1, RLENGTH - 2) + 0;
				printf "%010d %s %s\n", key, pid, $0
			}' | sort -n | cut -d' ' -f2- | while read -r npid nname; do
				[ -n "$npid" ] || continue
				case "$nname" in
					*mtk_eth*|*eth*|*edma*|*nss*|*igb*|*igc*|*ixgbe*)
						[ "$scope" = "wifi" ] && continue
						if [ "$rss_count" -gt 0 ]; then
							slot=$(( (napi_eth_idx % rss_count) + 1 ))
							chosen_cpu="$(printf '%s\n' "$rss_cpus" | awk -v s="$slot" '{print $s}')"
							target_mask="$(ark_hw_cpu_bitmask "$chosen_cpu")"
							taskset -p "$target_mask" "$npid" >/dev/null 2>&1 || true
						elif [ "$((napi_eth_idx % 2))" -eq 0 ]; then
							taskset -p "$eth_mask" "$npid" >/dev/null 2>&1 || true
						else
							taskset -p "$eth_alt_mask" "$npid" >/dev/null 2>&1 || true
						fi
						napi_eth_idx=$((napi_eth_idx + 1))
						;;
					*mt76-tx*)
						# Decouple SCHED_FIFO RT [mt76-tx phy*] from CFS [napi/phy*] RX on 4+ core routers (pin RT TX to CPU0)
						if [ "$cores" -ge 4 ]; then
							taskset -p 1 "$npid" >/dev/null 2>&1 || true
						else
							taskset -p "$wifi_mask" "$npid" >/dev/null 2>&1 || true
						fi
						;;
					*phy*|*mt76*|*ath*|*wlan*|*wifi*)
						taskset -p "$wifi_mask" "$npid" >/dev/null 2>&1 || true
						;;
				esac
			done
		fi
		[ -z "$root_prefix" ] && logger -t ark-hardware-tune "Afinidade de IRQ/NAPI (${cores} cores, scope=${scope}, eth_irqs=${eth_irq_count}, wifi=${wifi_active}): Eth(0x${eth_mask}/0x${eth_alt_mask}, rss=${rss_count}), Wi-Fi(0x${wifi_mask})."
	fi
	return 0
}

# -----------------------------------------------------------------------------
# Adaptive CPUFreq Governor with Thermal Safety Guard
# -----------------------------------------------------------------------------

# Reads max CPU/SoC thermal temp in millidegrees Celsius (thermal_zone + x86 hwmon k10temp/coretemp)
ark_hw_max_thermal_mc() {
	local root_prefix="${ARK_ROOT:-}"
	local z h hn tf t max_t=0
	for z in "${root_prefix}/sys/class/thermal"/thermal_zone*/temp; do
		[ -r "$z" ] || continue
		t="$(cat "$z" 2>/dev/null || echo 0)"
		case "$t" in ''|*[!0-9]*) continue ;; esac
		[ "$t" -gt "$max_t" ] && max_t="$t"
	done
	for h in "${root_prefix}/sys/class/hwmon"/hwmon*; do
		[ -d "$h" ] || continue
		hn="$(cat "$h/name" 2>/dev/null || echo '')"
		case "$hn" in
			k10temp|coretemp|zenpower|cpu_thermal|acpitz)
				for tf in "$h"/temp*_input; do
					[ -r "$tf" ] || continue
					t="$(cat "$tf" 2>/dev/null || echo 0)"
					case "$t" in ''|*[!0-9]*) continue ;; esac
					[ "$t" -gt "$max_t" ] && max_t="$t"
				done
				;;
		esac
	done
	printf '%s\n' "$max_t"
}

# Tunes USB 2.5GbE/5GbE NICs (e.g. Realtek r8152/RTL8156) RX ring & coalescing on >= 512 MB RAM hosts
ark_hw_tune_usb_nic() {
	local mem_kb="${1:-0}" root_prefix="${ARK_ROOT:-}"
	local ndev ifname drv_link drv cur_rx cur_usecs
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
	[ "$mem_kb" -ge 524288 ] || return 0
	command -v ethtool >/dev/null 2>&1 || return 0

	for ndev in "${root_prefix}/sys/class/net"/*; do
		[ -e "$ndev/device/driver" ] || [ -L "$ndev/device/driver" ] || continue
		ifname="${ndev##*/}"
		drv_link="$(readlink "$ndev/device/driver" 2>/dev/null || true)"
		drv="${drv_link##*/}"
		case "$drv" in
			r8152)
				cur_rx="$(ethtool -g "$ifname" 2>/dev/null | awk '/Current hardware settings:/{f=1;next} f && /^RX:/{print $2; exit}')"
				if [ -n "$cur_rx" ] && [ "$cur_rx" -lt 512 ] 2>/dev/null; then
					ethtool -G "$ifname" rx 512 >/dev/null 2>&1 || true
				fi
				cur_usecs="$(ethtool -c "$ifname" 2>/dev/null | awk '/^rx-usecs:/{print $2; exit}')"
				if [ -n "$cur_usecs" ] && [ "$cur_usecs" -gt 500 ] 2>/dev/null; then
					ethtool -C "$ifname" rx-usecs 250 >/dev/null 2>&1 || true
				fi
				;;
		esac
	done
	return 0
}

# Disables latency-inducing power-saving modes by default across PCIe/Wi-Fi/USB-NIC/EEE
# (opt-out via equipe_dashboard.tuning.power_save='1'; preserves USB mass-storage drives for hd-idle)
ark_hw_disable_power_saving() {
	local root_prefix="${ARK_ROOT:-}"
	local ps_cfg pci_d pci_cls pci_ven ndev ifn udev bclass sub is_mass is_usb_net mod_file
	local _is_qsdk_ecm=0 _is_qca_wifi=0 _is_t7=0 _is_w6x=0

	ps_cfg="$(_ark_hw_uci get equipe_dashboard.tuning.power_save || echo '0')"
	[ "$ps_cfg" = "1" ] && return 0

	if command -v ark_has_qsdk_ecm >/dev/null 2>&1; then
		ark_has_qsdk_ecm && _is_qsdk_ecm=1
	elif [ -d "${root_prefix}/sys/module/qca_nss_ecm" ] || [ -d "${root_prefix}/sys/kernel/debug/ecm" ] || \
	     grep -q "qcawificfg80211" "${root_prefix}/etc/config/wireless" 2>/dev/null; then
		_is_qsdk_ecm=1
	fi
	if command -v ark_has_qca_wifi >/dev/null 2>&1; then
		ark_has_qca_wifi && _is_qca_wifi=1
	elif grep -q "qcawificfg80211" "${root_prefix}/etc/config/wireless" 2>/dev/null || [ -x "${root_prefix}/usr/sbin/cfg80211tool" ]; then
		_is_qca_wifi=1
	fi
	if command -v ark_is_predator_t7 >/dev/null 2>&1; then
		ark_is_predator_t7 && _is_t7=1
	elif grep -qiE 'predator[- ]connect[- ]t7|predator.*t7' "${root_prefix}/tmp/sysinfo/model" "${root_prefix}/tmp/sysinfo/board_name" "${root_prefix}/tmp/model" 2>/dev/null || \
	     grep -q '^T7_' "${root_prefix}/etc/version" 2>/dev/null; then
		_is_t7=1
	fi
	if grep -qiE 'acer,predator-w6x|predator[- ]connect[- ]w6x|predator.*w6x' "${root_prefix}/tmp/sysinfo/board_name" "${root_prefix}/tmp/sysinfo/model" "${root_prefix}/tmp/model" 2>/dev/null; then
		_is_w6x=1
	fi

	# 1. PCIe ASPM policy & runtime PM for Network/Wireless PCI functions (0x02*)
	# Blindagem Qualcomm QCN9224/QSDK: alterar ASPM/power/control durante handshake MHI/WCSS causa Fatal Error / Kernel Panic.
	if [ "$_is_qsdk_ecm" != "1" ] && [ -w "${root_prefix}/sys/module/pcie_aspm/parameters/policy" ]; then
		echo performance > "${root_prefix}/sys/module/pcie_aspm/parameters/policy" 2>/dev/null || true
	fi
	for pci_d in "${root_prefix}/sys/bus/pci/devices"/*; do
		[ -d "$pci_d" ] || continue
		pci_cls="$(cat "$pci_d/class" 2>/dev/null || echo '')"
		pci_ven="$(cat "$pci_d/vendor" 2>/dev/null || echo '')"
		case "$pci_ven" in
			0x17cb|0x17CB) continue ;;
		esac
		[ "$_is_qsdk_ecm" = "1" ] && continue
		case "$pci_cls" in
			0x02*)
				[ -w "$pci_d/power/control" ] && echo on > "$pci_d/power/control" 2>/dev/null || true
				[ -w "$pci_d/link/l1_aspm" ] && echo 0 > "$pci_d/link/l1_aspm" 2>/dev/null || true
				;;
		esac
	done

	# 2. Runtime PM off on physical network & Wi-Fi netdevs
	if [ "$_is_qsdk_ecm" != "1" ]; then
		for ndev in "${root_prefix}/sys/class/net"/*; do
			[ -d "$ndev" ] || continue
			ifn="${ndev##*/}"
			case "$ifn" in lo|br-*|ifb*|veth*) continue ;; esac
			[ -w "$ndev/device/power/control" ] && echo on > "$ndev/device/power/control" 2>/dev/null || true
		done
	fi

	# 3. USB autosuspend off for host controllers, hubs (09), and USB NIC/Wi-Fi adapters
	for udev in "${root_prefix}/sys/bus/usb/devices"/*; do
		[ -d "$udev" ] || continue
		case "${udev##*/}" in *:*) continue ;; esac
		bclass="$(cat "$udev/bDeviceClass" 2>/dev/null || echo '')"
		[ "$bclass" = "08" ] && continue
		is_mass=0
		for sub in "$udev"/*:*; do
			[ -d "$sub" ] || continue
			if [ "$(cat "$sub/bInterfaceClass" 2>/dev/null || echo '')" = "08" ]; then
				is_mass=1
				break
			fi
		done
		[ "$is_mass" = "1" ] && continue

		is_usb_net=0
		case "${udev##*/}" in usb*) is_usb_net=1 ;; esac
		[ "$bclass" = "09" ] && is_usb_net=1
		if [ "$is_usb_net" = "0" ]; then
			for sub in "$udev"/net/* "$udev"/*/net/* "$udev"/*/ieee80211/* "$udev"/ieee80211/*; do
				if [ -e "$sub" ]; then
					is_usb_net=1
					break
				fi
			done
		fi
		[ "$is_usb_net" = "1" ] || continue
		[ -w "$udev/power/control" ] && echo on > "$udev/power/control" 2>/dev/null || true
		[ -w "$udev/power/autosuspend_delay_ms" ] && echo -1 > "$udev/power/autosuspend_delay_ms" 2>/dev/null || true
	done

	# 4. Wi-Fi nl80211 power_save off + Intel iwlwifi/iwlmvm low-latency kmodloader persistence
	# Em Qualcomm QSDK (qcawificfg80211), pular iw dev set power_save off para evitar deadlock State D no coldboot (DNR-03).
	if [ "$_is_qca_wifi" != "1" ] && command -v iw >/dev/null 2>&1; then
		for ndev in "${root_prefix}/sys/class/net"/*; do
			[ -d "$ndev" ] || continue
			ifn="${ndev##*/}"
			case "$ifn" in
				phy*|wlan*|ath*|ra*)
					iw dev "$ifn" set power_save off >/dev/null 2>&1 || true
					;;
				*)
					if [ -d "$ndev/wireless" ] || [ -d "$ndev/phy80211" ]; then
						iw dev "$ifn" set power_save off >/dev/null 2>&1 || true
					fi
					;;
			esac
		done
	fi

	mod_file="${root_prefix}/etc/modules.d/iwlwifi"
	if [ -f "$mod_file" ]; then
		rm -f "${root_prefix}/etc/modules.d/99-ark-iwlmvm-lowlat"
		if ! grep -q '^iwlmvm power_scheme=1$' "$mod_file" 2>/dev/null || ! grep -q '^iwlwifi power_save=0$' "$mod_file" 2>/dev/null; then
			printf 'iwlwifi power_save=0\niwlmvm power_scheme=1\niwldvm\niwlmld\n' > "${mod_file}.tmp" && \
			mv "${mod_file}.tmp" "$mod_file"
		fi
	fi

	# 5. Disable IEEE 802.3az Energy Efficient Ethernet (EEE) only when currently enabled
	# Blindagem Acer Predator Connect T7 (DNR-08): a PHY 2.5G dedicada da WAN (eth0) nao suporta toggle EEE via ethtool.
	# Blindagem Acer Predator Connect W6x: a PHY 2.5G Maxlinear GPY211C da WAN (eth1) gera kern.warn em ethtool ioctl sem netlink.
	if command -v ethtool >/dev/null 2>&1; then
		for ndev in "${root_prefix}/sys/class/net"/*; do
			[ -d "$ndev" ] || continue
			ifn="${ndev##*/}"
			[ "$_is_t7" = "1" ] && [ "$ifn" = "eth0" ] && continue
			[ "$_is_w6x" = "1" ] && [ "$ifn" = "eth1" ] && continue
			case "$ifn" in
				eth*|lan*|en*|igb*|igc*|ixgbe*)
					if ethtool --show-eee "$ifn" 2>/dev/null | grep -q "EEE status: enabled"; then
						ethtool --set-eee "$ifn" eee off >/dev/null 2>&1 || true
					fi
					;;
			esac
		done
	fi

	return 0
}

# Configures cpufreq governor on DVFS-capable SoCs (no-op on fixed-PLL SoCs like MT7986/MT7981)
ark_hw_tune_cpufreq() {
	local root_prefix="${ARK_ROOT:-}"
	local cfg_gov max_temp_mc target_gov avail pol policies="" epp_val=""

	cfg_gov="$(_ark_hw_uci get equipe_dashboard.tuning.cpu_governor || echo 'auto')"
	[ "$cfg_gov" = "default" ] && return 0

	for pol in "${root_prefix}/sys/devices/system/cpu/cpufreq"/policy*; do
		[ -f "$pol/scaling_governor" ] && policies="${policies:+$policies }$pol"
	done
	if [ -z "$policies" ]; then
		for pol in "${root_prefix}/sys/devices/system/cpu"/cpu*/cpufreq; do
			[ -f "$pol/scaling_governor" ] && policies="${policies:+$policies }$pol"
		done
	fi
	# Fixed-PLL SoC (no cpufreq): clean no-op
	[ -n "$policies" ] || return 0

	max_temp_mc="$(ark_hw_max_thermal_mc)"

	for pol in $policies; do
		[ -w "$pol/scaling_governor" ] || continue
		avail="$(cat "$pol/scaling_available_governors" 2>/dev/null || echo '')"
		target_gov=""
		epp_val=""

		if [ "$cfg_gov" = "auto" ]; then
			# Thermal safety guard: only lock performance below 75 C
			if [ "$max_temp_mc" -ge 75000 ] 2>/dev/null; then
				case " $avail " in
					*" schedutil "*) target_gov="schedutil"; epp_val="balance_performance" ;;
					*" ondemand "*) target_gov="ondemand"; epp_val="balance_performance" ;;
					*" powersave "*) target_gov="powersave"; epp_val="balance_performance" ;;
				esac
			else
				case " $avail " in
					*" performance "*) target_gov="performance"; epp_val="performance" ;;
					*" schedutil "*) target_gov="schedutil"; epp_val="balance_performance" ;;
				esac
			fi
		else
			# Explicit override still enforces critical 90 C thermal guard against forcing performance
			if [ "$cfg_gov" = "performance" ] && [ "$max_temp_mc" -ge 90000 ] 2>/dev/null; then
				case " $avail " in
					*" schedutil "*) target_gov="schedutil"; epp_val="balance_performance" ;;
					*" ondemand "*) target_gov="ondemand"; epp_val="balance_performance" ;;
					*" powersave "*) target_gov="powersave"; epp_val="balance_performance" ;;
				esac
			else
				case " $avail " in
					*" $cfg_gov "*)
						target_gov="$cfg_gov"
						[ "$cfg_gov" = "performance" ] && epp_val="performance" || epp_val="balance_performance"
						;;
				esac
			fi
		fi

		if [ -n "$target_gov" ]; then
			echo "$target_gov" > "$pol/scaling_governor" 2>/dev/null || true
			if [ -n "$epp_val" ] && [ -w "$pol/energy_performance_preference" ]; then
				echo "$epp_val" > "$pol/energy_performance_preference" 2>/dev/null || true
			fi
		fi
	done

	if [ -z "$root_prefix" ] && [ -n "${target_gov:-}" ]; then
		logger -t ark-hardware-tune "CPUFreq calibrado: mode=${cfg_gov}, governor=${target_gov}, max_temp=$((max_temp_mc / 1000))C."
	fi
}

# -----------------------------------------------------------------------------
# Real Kernel Offload Telemetry (PPE + WED runtime vs configured + conflicts)
# -----------------------------------------------------------------------------

# Returns 0 on MediaTek Filogic 820 (MT7981*) SoCs where WED v2.1 WO RRO in AP/0-BND
# mode stalls Wi-Fi RX (upload) and should default to wed_enable=N + bridger eBPF JIT.
ark_hw_is_mt7981_soc() {
	local root_prefix="${ARK_ROOT:-}"
	grep -qiE 'mt7981|filogic-820|wr3000' \
		"${root_prefix}/tmp/sysinfo/board_name" \
		"${root_prefix}/tmp/sysinfo/model" \
		"${root_prefix}/proc/device-tree/compatible" 2>/dev/null
}

# Cleanly disables MediaTek WED (wed_enable=N) across /etc/modules.conf and /etc/modules.d/*
# without touching bridger or other user configs, and invalidates hardware/feature caches.
ark_hw_wed_set_disabled() {
	local root_p="${ARK_ROOT:-}"
	local mod_d="${root_p}/etc/modules.d"
	local mod_conf="${root_p}/etc/modules.conf"
	local mod
	mkdir -p "$mod_d"
	touch "$mod_conf"
	for mod in mt7915e mt7996e mt7921e; do
		if grep -qE "options[[:space:]]+${mod}[[:space:]].*wed_enable" "$mod_conf" 2>/dev/null; then
			grep -vE "options[[:space:]]+${mod}[[:space:]].*wed_enable" "$mod_conf" > "${mod_conf}.tmp" 2>/dev/null || : > "${mod_conf}.tmp"
			mv -f "${mod_conf}.tmp" "$mod_conf"
		fi
		if [ "$mod" = "mt7921e" ]; then
			if [ -f "${mod_d}/$mod" ] && grep -q 'wed_enable=' "${mod_d}/$mod" 2>/dev/null; then
				sed 's/ wed_enable=[YN01]//g' "${mod_d}/$mod" > "${mod_d}/${mod}.tmp" 2>/dev/null && mv -f "${mod_d}/${mod}.tmp" "${mod_d}/$mod" || true
			fi
		elif [ -e "${root_p}/sys/module/${mod}/parameters/wed_enable" ] || [ -f "${mod_d}/$mod" ]; then
			if [ -s "${mod_d}/$mod" ]; then
				awk -v m="$mod" '
					$1 == m {
						out = m " wed_enable=N"
						for (i = 2; i <= NF; i++) if ($i !~ /^wed_enable=/) out = out " " $i
						print out; done = 1; next
					}
					{ print }
					END { if (!done) print m " wed_enable=N" }
				' "${mod_d}/$mod" > "${mod_d}/${mod}.tmp" 2>/dev/null && mv -f "${mod_d}/${mod}.tmp" "${mod_d}/$mod" || echo "$mod wed_enable=N" > "${mod_d}/$mod"
			else
				echo "$mod wed_enable=N" > "${mod_d}/$mod"
			fi
		fi
	done
	rm -f "${root_p}/tmp/ark-features.cache" "${root_p}/tmp/ark-router-features.json" "${root_p}/tmp/ark-hw-cache.json" "${root_p}/tmp/ark-hw-cache.ts"
}

# Sets:
#   ARK_WED_SUPPORTED, ARK_WED_RUNTIME_ENABLED, ARK_WED_CONFIGURED_ENABLED,
#   ARK_WED_REBOOT_REQUIRED, ARK_WED_DEBUG_PRESENT,
#   ARK_PPE_PRESENT, ARK_PPE_BOUND_FLOWS, ARK_PPE_UNBOUND_FLOWS,
#   ARK_HW_OFFLOAD_ENABLED, ARK_SW_OFFLOAD_ENABLED, ARK_SQM_ACTIVE,
#   ARK_WED_CONFLICT_SQM, ARK_WED_MISSING_HW_OFFLOAD,
#   ARK_BRIDGER_INSTALLED, ARK_BRIDGER_ACTIVE, ARK_WED_MISSING_BRIDGER,
#   ARK_WED_WO_RRO_BOUNCE, ARK_WED_WO_RRO_RISK
ark_hw_collect_offload_telemetry() {
	local root_prefix="${ARK_ROOT:-}"
	local mod ppe_dir bnd unb val cfg_hit=0 is_ap=0

	ARK_WED_SUPPORTED=false
	ARK_WED_RUNTIME_ENABLED=false
	ARK_WED_CONFIGURED_ENABLED=false
	ARK_WED_REBOOT_REQUIRED=false
	ARK_WED_DEBUG_PRESENT=false
	ARK_PPE_PRESENT=false
	ARK_PPE_BOUND_FLOWS=0
	ARK_PPE_UNBOUND_FLOWS=0
	ARK_HW_OFFLOAD_ENABLED=false
	ARK_SW_OFFLOAD_ENABLED=false
	ARK_SQM_ACTIVE=false
	ARK_WED_CONFLICT_SQM=false
	ARK_WED_MISSING_HW_OFFLOAD=false
	ARK_BRIDGER_INSTALLED=false
	ARK_BRIDGER_ACTIVE=false
	ARK_WED_MISSING_BRIDGER=false
	ARK_WED_WO_RRO_BOUNCE=false
	ARK_WED_WO_RRO_RISK=false

	for mod in mt7915e mt7996e mt7921e; do
		if [ -e "${root_prefix}/sys/module/${mod}/parameters/wed_enable" ]; then
			ARK_WED_SUPPORTED=true
			val="$(cat "${root_prefix}/sys/module/${mod}/parameters/wed_enable" 2>/dev/null || echo 'N')"
			[ "$val" = "Y" ] || [ "$val" = "1" ] && ARK_WED_RUNTIME_ENABLED=true
		fi
		if [ -f "${root_prefix}/etc/modules.d/${mod}" ]; then
			if grep -qE "wed_enable=(Y|1)" "${root_prefix}/etc/modules.d/${mod}" 2>/dev/null; then
				ARK_WED_CONFIGURED_ENABLED=true
				cfg_hit=1
			elif grep -qE "wed_enable=(N|0)" "${root_prefix}/etc/modules.d/${mod}" 2>/dev/null; then
				cfg_hit=1
			fi
		fi
		if [ "$cfg_hit" -eq 0 ] && [ -f "${root_prefix}/etc/modules.conf" ]; then
			if grep -qE "options[[:space:]]+${mod}[[:space:]].*wed_enable=(Y|1)" "${root_prefix}/etc/modules.conf" 2>/dev/null; then
				ARK_WED_CONFIGURED_ENABLED=true
				cfg_hit=1
			elif grep -qE "options[[:space:]]+${mod}[[:space:]].*wed_enable=(N|0)" "${root_prefix}/etc/modules.conf" 2>/dev/null; then
				cfg_hit=1
			fi
		fi
	done

	# If no explicit config file exists yet, configured matches runtime
	if [ "$cfg_hit" -eq 0 ]; then
		ARK_WED_CONFIGURED_ENABLED="$ARK_WED_RUNTIME_ENABLED"
	fi

	if [ "$ARK_WED_SUPPORTED" = "true" ] && [ "$ARK_WED_RUNTIME_ENABLED" != "$ARK_WED_CONFIGURED_ENABLED" ]; then
		ARK_WED_REBOOT_REQUIRED=true
	fi

	for ppe_dir in "${root_prefix}/sys/kernel/debug"/wed*; do
		[ -r "$ppe_dir/txinfo" ] && ARK_WED_DEBUG_PRESENT=true
		if [ -r "$ppe_dir/rxinfo" ]; then
			if awk '
				/^WED_RTQM_R2Q_MIB/ { if ($2 ~ /[1-9a-fA-F]/) r2q=1 }
				/^WED_RTQM_Q2B_MIB/ { if ($2 ~ /[1-9a-fA-F]/) q2b=1 }
				END { if (r2q && !q2b) exit 0; exit 1 }
			' "$ppe_dir/rxinfo" 2>/dev/null; then
				ARK_WED_WO_RRO_BOUNCE=true
			fi
		fi
	done

	for ppe_dir in "${root_prefix}/sys/kernel/debug"/ppe* "${root_prefix}/sys/kernel/debug/mtk_ppe"; do
		[ -r "$ppe_dir/entries" ] || continue
		ARK_PPE_PRESENT=true
		bnd="$(grep -c "BND" "$ppe_dir/entries" 2>/dev/null || echo 0)"
		unb="$(grep -c "UNB" "$ppe_dir/entries" 2>/dev/null || echo 0)"
		case "$bnd" in ''|*[!0-9]*) bnd=0 ;; esac
		case "$unb" in ''|*[!0-9]*) unb=0 ;; esac
		ARK_PPE_BOUND_FLOWS=$((ARK_PPE_BOUND_FLOWS + bnd))
		ARK_PPE_UNBOUND_FLOWS=$((ARK_PPE_UNBOUND_FLOWS + unb))
	done

	[ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading || echo '0')" = "1" ] && ARK_SW_OFFLOAD_ENABLED=true
	[ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading_hw || echo '0')" = "1" ] && ARK_HW_OFFLOAD_ENABLED=true
	if _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		ARK_SQM_ACTIVE=true
	fi

	if [ -x "${root_prefix}/usr/sbin/bridger" ] || [ -f "${root_prefix}/etc/init.d/bridger" ]; then
		ARK_BRIDGER_INSTALLED=true
		if [ -z "$root_prefix" ]; then
			if pidof bridger >/dev/null 2>&1 || pgrep -x bridger >/dev/null 2>&1; then
				ARK_BRIDGER_ACTIVE=true
			fi
		else
			if ls -1 "${root_prefix}/etc/rc.d"/S[0-9][0-9]bridger >/dev/null 2>&1 || [ -f "${root_prefix}/state/bridger_running" ]; then
				ARK_BRIDGER_ACTIVE=true
			fi
		fi
	fi

	_ark_hw_is_ap_mode && is_ap=1

	if [ "$ARK_WED_RUNTIME_ENABLED" = "true" ] || [ "$ARK_WED_CONFIGURED_ENABLED" = "true" ]; then
		[ "$ARK_SQM_ACTIVE" = "true" ] && ARK_WED_CONFLICT_SQM=true
		if [ "$ARK_PPE_BOUND_FLOWS" -gt 0 ] 2>/dev/null; then
			ARK_WED_WO_RRO_BOUNCE=false
		fi
		if [ "$ARK_WED_WO_RRO_BOUNCE" = "true" ] || [ "$ARK_WED_CONFLICT_SQM" = "true" ]; then
			ARK_WED_WO_RRO_RISK=true
		fi
		if [ "$is_ap" -eq 1 ]; then
			# In L2 Bridge/AP mode, bridger (not fw4 L3 flow_offloading_hw) drives PPE+WED
			[ "$ARK_BRIDGER_ACTIVE" != "true" ] && ARK_WED_MISSING_BRIDGER=true
			# MT7981B (Filogic 820) AP with WED=Y triggers WO RRO RX stall (~12 Mbps upload)
			ark_hw_is_mt7981_soc && ARK_WED_WO_RRO_RISK=true
		else
			[ "$ARK_HW_OFFLOAD_ENABLED" != "true" ] && ARK_WED_MISSING_HW_OFFLOAD=true
		fi
	else
		ARK_WED_WO_RRO_BOUNCE=false
	fi
}

# Evaluates MediaTek WED safety for Doctor (both AP L2 and Main Router modes).
# Sets ARK_WED_DOCTOR_NAME, ARK_WED_DOCTOR_STATUS, ARK_WED_DOCTOR_MSG, ARK_WED_DOCTOR_FIXED.
ark_hw_doctor_audit_wed() {
	local is_ap="${1:-0}" auto_fix="${2:-0}" br_udis
	ARK_WED_DOCTOR_NAME=""; ARK_WED_DOCTOR_STATUS=""; ARK_WED_DOCTOR_MSG=""; ARK_WED_DOCTOR_FIXED=0
	ark_hw_collect_offload_telemetry
	if [ "${ARK_WED_SUPPORTED:-false}" != "true" ]; then
		return 0
	fi
	if [ "${ARK_WED_RUNTIME_ENABLED:-false}" != "true" ] && [ "${ARK_WED_CONFIGURED_ENABLED:-false}" != "true" ]; then
		return 0
	fi
	if [ "$is_ap" = "1" ]; then
		ARK_WED_DOCTOR_NAME="Blindagem AP: WED + Bridger"
		if [ "${ARK_WED_WO_RRO_RISK:-false}" = "true" ]; then
			if [ "$auto_fix" = "1" ]; then
				ark_hw_wed_set_disabled
				ARK_WED_DOCTOR_FIXED=1
				ARK_WED_DOCTOR_STATUS="FIXED"
				ARK_WED_DOCTOR_MSG="MediaTek WED desativado (wed_enable=N) para eliminar o gargalo WED WO RRO no upload Wi-Fi (bridger eBPF JIT mantido ativo). Reinicie para aplicar no driver."
			else
				ARK_WED_DOCTOR_STATUS="WARN"
				ARK_WED_DOCTOR_MSG="MediaTek WED ativo com risco WED WO RRO em modo AP (sem PPE BND). Em Filogic 820 (MT7981) limita upload Wi-Fi (~12 Mbps) e gera picos — desative o WED (wed_enable=N) mantendo apenas bridger."
			fi
		elif [ "${ARK_BRIDGER_ACTIVE:-false}" = "true" ]; then
			ARK_WED_DOCTOR_STATUS="OK"
			ARK_WED_DOCTOR_MSG="MediaTek WED ativo com acelerador bridger operacional na bridge L2 (PPE + WED acelerando Wi-Fi sem sobrecarregar a CPU)."
		elif [ "${ARK_BRIDGER_INSTALLED:-false}" = "true" ]; then
			br_udis="$(_ark_hw_uci get equipe_dashboard.bridger.user_disabled || echo 0)"
			if [ "$br_udis" = "1" ]; then
				ARK_WED_DOCTOR_STATUS="WARN"
				ARK_WED_DOCTOR_MSG="MediaTek WED ativo em modo AP, mas bridger foi desativado manualmente pelo usuario (preservado)."
			elif [ "$auto_fix" = "1" ]; then
				ark_hw_bridger_ensure_uplink 2>/dev/null || true
				command -v ark_clear_feature_user_disabled >/dev/null 2>&1 && ark_clear_feature_user_disabled bridger 2>/dev/null || true
				if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/bridger ]; then
					/etc/init.d/bridger enable >/dev/null 2>&1 || true
					/etc/init.d/bridger restart >/dev/null 2>&1 || true
				fi
				ARK_WED_DOCTOR_FIXED=1
				ARK_WED_DOCTOR_STATUS="FIXED"
				ARK_WED_DOCTOR_MSG="Servico bridger reativado no Ponto de Acesso para acompanhar o MediaTek WED na bridge L2."
			else
				ARK_WED_DOCTOR_STATUS="WARN"
				ARK_WED_DOCTOR_MSG="MediaTek WED ativo em modo AP, mas o servico bridger esta parado. Ative o bridger na Central de Recursos para evitar queda ou travamento de upload."
			fi
		else
			ARK_WED_DOCTOR_STATUS="WARN"
			ARK_WED_DOCTOR_MSG="MediaTek WED ativo em modo AP sem o pacote bridger (~200 KB). Sem bridger, a bridge L2 nao descarrega para o PPE e pode engasgar o upload — instale bridger na Central de Recursos (OpenWrt 23.05+) ou desative o WED."
		fi
	elif [ "${ARK_WED_CONFLICT_SQM:-false}" = "true" ] || [ "${ARK_WED_WO_RRO_BOUNCE:-false}" = "true" ]; then
		ARK_WED_DOCTOR_NAME="Aceleracao MediaTek WED + SQM"
		if [ "$auto_fix" = "1" ]; then
			ark_hw_wed_set_disabled
			ARK_WED_DOCTOR_FIXED=1
			ARK_WED_DOCTOR_STATUS="FIXED"
			ARK_WED_DOCTOR_MSG="MediaTek WED desativado (wed_enable=N): com SQM ativo (0 fluxos PPE BND), o WED nao acelera trafego e gera bate-volta WO RRO no RX Wi-Fi. Reinicie para aplicar no driver."
		else
			ARK_WED_DOCTOR_STATUS="WARN"
			ARK_WED_DOCTOR_MSG="MediaTek WED ativo junto com SQM ou bate-volta WO RRO (0 fluxos PPE BND): 0% de aceleracao real e risco de picos no upload Wi-Fi. Recomenda-se desativar o WED (wed_enable=N)."
		fi
	fi
}

# Returns 0 (enabled, default) unless user explicitly disabled sqm_packet_steering in UCI
ark_is_packet_steering_enabled() {
	local ps
	ps="$(_ark_hw_uci get equipe_dashboard.settings.sqm_packet_steering 2>/dev/null || echo '')"
	if [ "$ps" = "0" ]; then
		return 1
	elif [ "$ps" = "1" ]; then
		return 0
	fi
	if _ark_hw_uci show sqm 2>/dev/null | grep -q "\.packet_steering='0'"; then
		return 1
	fi
	return 0
}

# Applies 1:1 XPS (Transmit Packet Steering) across multi-queue physical and IFB interfaces
ark_hw_apply_xps_all() {
	local root_prefix="${ARK_ROOT:-}"
	local net_base="${root_prefix}/sys/class/net"
	local cores ps_on=0 ifd ifn tx_q q_dir q_idx xps_m c cpu_list

	[ -d "$net_base" ] || return 0
	if [ -f "${root_prefix}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${root_prefix}/proc/cpuinfo" 2>/dev/null || echo 1)"
	else
		cores=2
	fi
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac

	if [ "$cores" -gt 1 ] && ark_is_packet_steering_enabled; then
		ps_on=1
	fi

	for ifd in "$net_base"/*; do
		[ -d "$ifd" ] || continue
		ifn="${ifd##*/}"
		[ "$ifn" = "lo" ] && continue

		if [ "$ps_on" = "0" ]; then
			for q_dir in "$ifd"/queues/tx-*/xps_cpus; do
				[ -w "$q_dir" ] && echo 0 > "$q_dir" 2>/dev/null || true
			done
			continue
		fi

		case "$ifn" in
			lo|br-*|pppoe*|wg*|tailscale*|zt*|tun*|tap*|sit*|gre*|veth*|teql*|wlan*|phy*|ath*|ra*)
				for q_dir in "$ifd"/queues/tx-*/xps_cpus; do
					[ -w "$q_dir" ] && echo 0 > "$q_dir" 2>/dev/null || true
				done
				continue
				;;
			eth*|lan*|en*|igb*|ixgbe*|i40e*|igc*|wan*|sfp*|ifb*)
				tx_q="$(ark_hw_netdev_tx_queues "$ifn")"
				if [ "$tx_q" -le 1 ] 2>/dev/null; then
					for q_dir in "$ifd"/queues/tx-*/xps_cpus; do
						[ -w "$q_dir" ] && echo 0 > "$q_dir" 2>/dev/null || true
					done
					continue
				fi
				for q_dir in "$ifd"/queues/tx-*; do
					[ -d "$q_dir" ] || continue
					[ -w "$q_dir/xps_cpus" ] || continue
					q_idx="${q_dir##*tx-}"
					case "$q_idx" in ''|*[!0-9]*) continue ;; esac
					if [ "$tx_q" -ge "$cores" ]; then
						if [ "$q_idx" -lt "$cores" ]; then
							xps_m="$(ark_hw_cpu_bitmask "$q_idx")"
						else
							xps_m="0"
						fi
					else
						cpu_list=""
						c=0
						while [ "$c" -lt "$cores" ]; do
							if [ "$((c % tx_q))" -eq "$q_idx" ]; then
								cpu_list="${cpu_list:+$cpu_list }$c"
							fi
							c=$((c + 1))
						done
						xps_m="$(ark_hw_cpus_to_bitmask "$cpu_list")"
					fi
					echo "$xps_m" > "$q_dir/xps_cpus" 2>/dev/null || true
				done
				;;
		esac
	done
}

# Applies the unified CPU-topology RPS bitmasks across all interfaces (zeroing eth*/ifb* cleanly)
ark_hw_apply_rps_all() {
	local root_prefix="${ARK_ROOT:-}"
	local net_base="${root_prefix}/sys/class/net"
	local cores wifi_on=0 wan_devs="" ps_on=0 ipoe_2c_mq=0 ifd ifn rps_v q _qi _qm

	[ -d "$net_base" ] || return 0
	if [ -f "${root_prefix}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${root_prefix}/proc/cpuinfo" 2>/dev/null || echo 1)"
	else
		cores=2
	fi
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac

	if [ "$cores" -gt 1 ] && ark_is_packet_steering_enabled; then
		ps_on=1
		ark_hw_detect_wifi_active && wifi_on=1
		wan_devs="$(ark_hw_list_wan_phys_devs)"
		_ark_hw_is_2c_ipoe_cake_mq "$cores" && ipoe_2c_mq=1
	fi

	for ifd in "$net_base"/*; do
		[ -d "$ifd" ] || continue
		ifn="${ifd##*/}"
		[ "$ifn" = "lo" ] && continue
		if [ "$ps_on" = "1" ] && [ "$ipoe_2c_mq" = "1" ] && [ -d "$ifd/queues/tx-1" ]; then
			case "$ifn" in
				ifb4pppoe*) ;;
				ifb4*)
					for q in "$ifd"/queues/rx-*/rps_cpus; do
						[ -w "$q" ] || continue
						_qi="${q%/*}"
						_qi="${_qi##*rx-}"
						case "$_qi" in ''|*[!0-9]*) continue ;; esac
						_qm="$(ark_hw_cpu_bitmask $((_qi % cores)))"
						echo "$_qm" > "$q" 2>/dev/null || true
					done
					continue
					;;
			esac
		fi
		if [ "$ps_on" = "1" ]; then
			rps_v="$(ark_hw_compute_rps_target "$ifn" "$cores" "$wifi_on" "$wan_devs")"
		else
			rps_v="0"
		fi
		for q in "$ifd"/queues/rx-*/rps_cpus; do
			[ -w "$q" ] && echo "$rps_v" > "$q" 2>/dev/null || true
		done
	done

	ark_hw_apply_xps_all
	ark_hw_sync_pppoe_parent_rxhash
}

# Disable hardware rxhash on physical PPPoE parents when pppoe-* uses software RPS
# so stale outer L2/PPPoE NIC hashes never collapse inner IPv4/IPv6 flows onto 1 CPU.
ark_hw_sync_pppoe_parent_rxhash() {
	local root_prefix="${ARK_ROOT:-}"
	local allow_eth=0 sec proto auto_val wan1_dis wdev phys_dev
	local ppp_dev rq rv has_rps=0 active_devs=" " feat_line sf

	command -v ethtool >/dev/null 2>&1 || return 0
	if [ -z "$root_prefix" ]; then
		allow_eth=1
	else
		case "$(command -v ethtool 2>/dev/null)" in
			"${root_prefix}"*|/tmp/*|/var/folders/*) allow_eth=1 ;;
		esac
	fi
	[ "$allow_eth" -eq 1 ] || return 0

	wan1_dis="$(_ark_hw_uci get network.ark_ports.wan1_disabled || echo 0)"
	for sec in $(_ark_hw_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p'); do
		case "$sec" in
			wan|wan[0-9]*|wwan*) ;;
			*) continue ;;
		esac
		proto="$(_ark_hw_uci get "network.${sec}.proto" || echo '')"
		[ "$proto" = "pppoe" ] || continue
		auto_val="$(_ark_hw_uci get "network.${sec}.auto" || echo 1)"
		[ "$auto_val" = "0" ] && continue
		[ "$sec" = "wan" ] && [ "$wan1_dis" = "1" ] && continue

		ppp_dev="pppoe-${sec}"
		[ -d "${root_prefix}/sys/class/net/${ppp_dev}" ] || continue
		has_rps=0
		for rq in "${root_prefix}/sys/class/net/${ppp_dev}"/queues/rx-*/rps_cpus; do
			[ -r "$rq" ] || continue
			rv="$(cat "$rq" 2>/dev/null | tr -d '0,\n\r ')"
			if [ -n "$rv" ]; then
				has_rps=1
				break
			fi
		done
		[ "$has_rps" -eq 1 ] || continue

		wdev="$(_ark_hw_uci get "network.${sec}.device" || _ark_hw_uci get "network.${sec}.ifname" || echo '')"
		[ -n "$wdev" ] || continue
		phys_dev="$(ark_hw_resolve_phys_dev "$wdev")"
		[ -n "$phys_dev" ] && [ -d "${root_prefix}/sys/class/net/${phys_dev}" ] || continue
		# Preserve hardware rxhash on true multi-queue RSS parent NICs (rx-1+)
		if [ "$(ark_hw_netdev_rx_queues "$phys_dev")" -gt 1 ] 2>/dev/null; then
			continue
		fi

		case "$active_devs" in
			*" $phys_dev "*) ;;
			*) active_devs="${active_devs}${phys_dev} " ;;
		esac

		feat_line="$(ethtool -k "$phys_dev" 2>/dev/null | grep -E '^[[:space:]]*receive-hashing:' | head -n 1 || true)"
		case "$feat_line" in
			*receive-hashing:*on*)
				case "$feat_line" in
					*"[fixed]"*) ;;
					*)
						mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
						printf 'on\n' > "${root_prefix}/tmp/ark_rxhash_${phys_dev}.saved"
						ethtool -K "$phys_dev" rxhash off >/dev/null 2>&1 || true
						;;
				esac
				;;
		esac
	done

	for sf in "${root_prefix}/tmp"/ark_rxhash_*.saved; do
		[ -f "$sf" ] || continue
		phys_dev="${sf##*/}"
		phys_dev="${phys_dev#ark_rxhash_}"
		phys_dev="${phys_dev%.saved}"
		[ -n "$phys_dev" ] || continue
		case "$active_devs" in
			*" $phys_dev "*) continue ;;
		esac
		if [ -d "${root_prefix}/sys/class/net/${phys_dev}" ]; then
			ethtool -K "$phys_dev" rxhash on >/dev/null 2>&1 || true
		fi
		rm -f "$sf" 2>/dev/null || true
	done
}

# Synchronizes network.globals.packet_steering and /etc/init.d/packet_steering with user preference
ark_sync_packet_steering() {
	local root_prefix="${ARK_ROOT:-}"
	local cores ps_want=0 cur_ps q eth_d ark_ht_manages_rps=0
	if [ -f "${root_prefix}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${root_prefix}/proc/cpuinfo" 2>/dev/null || echo 1)"
	else
		cores=2
	fi
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	if [ "$cores" -gt 1 ] && ark_is_packet_steering_enabled; then
		ps_want=1
	fi
	if [ -x "${root_prefix}/etc/init.d/ark-hardware-tune" ] && \
	   [ "$(_ark_hw_uci get equipe_dashboard.hardware_tune.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
		ark_ht_manages_rps=1
	fi
	cur_ps="$(_ark_hw_uci get network.globals.packet_steering 2>/dev/null || echo '')"
	if [ "$ps_want" = "1" ]; then
		if [ "$ark_ht_manages_rps" = "1" ]; then
			# F0-P0-04: Quando ark-hardware-tune gerencia RPS/NAPI, manter packet_steering=0 no UCI
			# e S25packet_steering desabilitado para impedir packet-steering.uc (24.10/25.12) de sobrescrever RPS.
			if [ "$cur_ps" != "0" ]; then
				_ark_hw_uci set network.globals=globals 2>/dev/null || true
				_ark_hw_uci set "network.globals.packet_steering=0"
				_ark_hw_uci commit network 2>/dev/null || true
			fi
			if [ -x "${root_prefix}/etc/init.d/packet_steering" ]; then
				if "${root_prefix}/etc/init.d/packet_steering" enabled >/dev/null 2>&1 || [ -L "${root_prefix}/etc/rc.d/S25packet_steering" ] || [ -f "${root_prefix}/etc/rc.d/S25packet_steering" ]; then
					"${root_prefix}/etc/init.d/packet_steering" stop >/dev/null 2>&1 || true
					"${root_prefix}/etc/init.d/packet_steering" disable >/dev/null 2>&1 || true
				fi
			fi
			rm -f "${root_prefix}/etc/rc.d"/S[0-9][0-9]packet_steering 2>/dev/null || true
		else
			if [ "$cur_ps" != "1" ]; then
				_ark_hw_uci set network.globals=globals 2>/dev/null || true
				_ark_hw_uci set "network.globals.packet_steering=$ps_want"
				_ark_hw_uci commit network 2>/dev/null || true
			fi
			if [ -z "$root_prefix" ] && [ -x /etc/init.d/packet_steering ]; then
				/etc/init.d/packet_steering enable >/dev/null 2>&1 || true
				/etc/init.d/packet_steering reload >/dev/null 2>&1 || /etc/init.d/packet_steering restart >/dev/null 2>&1 || true
			fi
		fi
		ark_hw_apply_rps_all
	else
		if [ "$cur_ps" != "0" ]; then
			_ark_hw_uci set network.globals=globals 2>/dev/null || true
			_ark_hw_uci set "network.globals.packet_steering=$ps_want"
			_ark_hw_uci commit network 2>/dev/null || true
		fi
		if [ -x "${root_prefix}/etc/init.d/packet_steering" ]; then
			if "${root_prefix}/etc/init.d/packet_steering" enabled >/dev/null 2>&1 || [ -L "${root_prefix}/etc/rc.d/S25packet_steering" ] || [ -f "${root_prefix}/etc/rc.d/S25packet_steering" ]; then
				"${root_prefix}/etc/init.d/packet_steering" stop >/dev/null 2>&1 || true
				"${root_prefix}/etc/init.d/packet_steering" disable >/dev/null 2>&1 || true
			fi
		fi
		rm -f "${root_prefix}/etc/rc.d"/S[0-9][0-9]packet_steering 2>/dev/null || true
		if [ -z "$root_prefix" ]; then
			for eth_d in /sys/class/net/eth*; do
				[ -d "$eth_d" ] || continue
				for q in "$eth_d"/queues/rx-*/rps_cpus; do
					[ -w "$q" ] && echo 0 > "$q" 2>/dev/null || true
				done
			done
		fi
		ark_hw_apply_rps_all
	fi
}

_ark_write_hybrid_ft_nft() {
	local nft_file="$1" devs_str="$2" allow_dl="${3:-1}" allow_ul="${4:-0}" wifi_sqm="${5:-0}" ct_bytes_thr="${6:-262144}" ft_proto="${7:-both}" nft_devs="" d rules_str="" wifi_ct_chain="" wifi_skip_rule="" proto_expr="{ tcp, udp }"
	case "$ct_bytes_thr" in ''|*[!0-9]*) ct_bytes_thr=262144 ;; esac
	[ "$ft_proto" = "tcp" ] && proto_expr="tcp"
	for d in $devs_str; do
		nft_devs="${nft_devs:+${nft_devs}, }\"${d}\""
	done
	if [ "$wifi_sqm" = "1" ]; then
		wifi_ct_chain="
	chain ark_wifi_ct_tag {
		type filter hook prerouting priority mangle - 7; policy accept;
		meta mark & 0x02000000 != 0 ct mark & 0x01000000 == 0 ct mark set ct mark | 0x01000000
	}
"
		wifi_skip_rule="		ct mark & 0x01000000 != 0 return
"
	fi
	if [ "$allow_dl" -eq 1 ]; then
		rules_str="		meta l4proto ${proto_expr} ct reply bytes > ${ct_bytes_thr} ct reply avgpkt > 700 counter flow add @ark_ft"
	fi
	if [ "$allow_ul" -eq 1 ]; then
		rules_str="${rules_str:+${rules_str}
}		meta l4proto ${proto_expr} ct original bytes > ${ct_bytes_thr} ct original avgpkt > 700 counter flow add @ark_ft"
	fi
	cat > "$nft_file" <<EOF
table inet ark_hybrid_ft
delete table inet ark_hybrid_ft
table inet ark_hybrid_ft {
	flowtable ark_ft {
		hook ingress priority 0;
		devices = { ${nft_devs} };
		counter;
	}
${wifi_ct_chain}
	chain ark_selective_offload {
		type filter hook forward priority filter + 5; policy accept;
		# Coordenacao com 15-ark-dscp-priority.nft (L2-P0-305):
		# - ct mark & 0xff == 0x40/0xc0 (WAN DSCP lavado) ou 0xa0/0xa2/0x88 (QoS Voice/Video/Bulk)
		#   nunca entram em @ark_ft, evitando NF_STOLEN prematuro antes de wash/classificacao/eviccao.
		ct state != established return
${wifi_skip_rule}		ct mark & 0x000000ff != 0x00000000 ct mark & 0x000000ff != 0x00000080 return
		ip dscp != cs0 return
		ip6 dscp != cs0 return
		tcp flags & (syn | fin | rst) != 0 return
${rules_str}
	}
}
EOF
}

_ark_write_egress_wash_nft() {
	local nft_file="$1" lan_devs_str="$2" nft_lan_devs="" d
	for d in $lan_devs_str; do
		nft_lan_devs="${nft_lan_devs:+${nft_lan_devs}, }\"${d}\""
	done
	[ -n "$nft_lan_devs" ] || return 1
	cat > "$nft_file" <<EOF
table netdev ark_egress_wash
delete table netdev ark_egress_wash
table netdev ark_egress_wash {
	chain wash_untrusted_wan_dscp {
		type filter hook egress devices = { ${nft_lan_devs} } priority 0; policy accept;
		meta mark & 0x01000000 == 0 ip dscp != cs0 counter ip dscp set cs0
		meta mark & 0x01000000 == 0 ip6 dscp != cs0 counter ip6 dscp set cs0
	}
}
EOF
}

_ark_clear_egress_wash_tc() {
	local root_prefix="${ARK_ROOT:-}" state_f="${ARK_ROOT:-}/tmp/ark-egress-wash-tc.devs" d
	[ -f "$state_f" ] || return 0
	if [ -z "$root_prefix" ] && command -v tc >/dev/null 2>&1; then
		for d in $(cat "$state_f" 2>/dev/null || true); do
			[ -n "$d" ] || continue
			tc filter del dev "$d" egress pref 49150 2>/dev/null || true
			tc filter del dev "$d" egress pref 49151 2>/dev/null || true
		done
	fi
	rm -f "$state_f" 2>/dev/null || true
}

_ark_sync_egress_wash() {
	local mode="$1" dev_list="${2:-}" wan_devs="${3:-}" allow_nft="${4:-0}"
	local root_prefix="${ARK_ROOT:-}"
	local wash_file="${root_prefix}/tmp/ark-egress-wash.nft"
	local wash_new="${wash_file}.new"
	local tc_state="${root_prefix}/tmp/ark-egress-wash-tc.devs"
	local lan_devs="" d _wash_wan_excl _live_wash="" _wash_all=1

	if [ "$mode" != "enable" ]; then
		rm -f "$wash_file" "$wash_new" 2>/dev/null || true
		if [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1; then
			nft delete table netdev ark_egress_wash 2>/dev/null || true
		fi
		_ark_clear_egress_wash_tc
		return 0
	fi

	_wash_wan_excl="$wan_devs $(ark_hw_list_wan_phys_devs)"
	for d in $dev_list; do
		case " $_wash_wan_excl " in
			*" $d "*) continue ;;
		esac
		case " $lan_devs " in
			*" $d "*) ;;
			*) lan_devs="${lan_devs:+$lan_devs }$d" ;;
		esac
	done
	if [ -z "$lan_devs" ]; then
		_ark_sync_egress_wash disable
		return 0
	fi

	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
	_ark_write_egress_wash_nft "$wash_new" "$lan_devs" || return 0
	if [ "$allow_nft" -eq 1 ]; then
		if [ -f "$wash_file" ] && cmp -s "$wash_new" "$wash_file" 2>/dev/null; then
			_live_wash="$(nft list table netdev ark_egress_wash 2>/dev/null || true)"
			if [ -n "$_live_wash" ]; then
				_wash_all=1
				for d in $lan_devs; do
					case "$_live_wash" in
						*"\"$d\""*|*" $d "*|*" $d,"*|*" $d;"*|*" $d}"*|*"{$d "*|*"{$d,"*|*"{$d}"*) ;;
						*) _wash_all=0; break ;;
					esac
				done
				if [ "$_wash_all" -eq 1 ]; then
					rm -f "$wash_new" 2>/dev/null || true
					return 0
				fi
			fi
		fi
		if nft -c -f "$wash_new" >/dev/null 2>&1; then
			_ark_clear_egress_wash_tc
			mv -f "$wash_new" "$wash_file" 2>/dev/null || true
			nft -f "$wash_file" 2>/dev/null || {
				nft delete table netdev ark_egress_wash 2>/dev/null || true
				nft -f "$wash_file" 2>/dev/null || true
			}
		else
			rm -f "$wash_new" "$wash_file" 2>/dev/null || true
			nft delete table netdev ark_egress_wash 2>/dev/null || true
			# Fallback for older kernels (< 5.16) without CONFIG_NETFILTER_EGRESS
			if command -v tc >/dev/null 2>&1 && [ -d /sys/class/net/br-lan ]; then
				_ark_clear_egress_wash_tc
				tc qdisc add dev br-lan clsact 2>/dev/null || true
				if tc filter add dev br-lan egress protocol ip pref 49150 u32 match mark 0x0 0x01000000 action pedit ex munge ip dsfield set 0x0 retain 0xfc pipe action csum ip4h 2>/dev/null; then
					tc filter add dev br-lan egress protocol ipv6 pref 49151 u32 match mark 0x0 0x01000000 action pedit ex munge ip6 traffic_class set 0x0 retain 0xfc 2>/dev/null || true
					printf 'br-lan\n' > "$tc_state"
				fi
			fi
		fi
	else
		if [ -f "$wash_file" ] && cmp -s "$wash_new" "$wash_file" 2>/dev/null; then
			rm -f "$wash_new" 2>/dev/null || true
		else
			mv -f "$wash_new" "$wash_file" 2>/dev/null || true
		fi
	fi
	return 0
}

_ark_write_wifi_tag_nft() {
	local nft_file="$1" wifi_devs_str="$2" nft_wifi_devs="" d
	for d in $wifi_devs_str; do
		nft_wifi_devs="${nft_wifi_devs:+${nft_wifi_devs}, }\"${d}\""
	done
	[ -n "$nft_wifi_devs" ] || return 1
	cat > "$nft_file" <<EOF
table netdev ark_wifi_tag
delete table netdev ark_wifi_tag
table netdev ark_wifi_tag {
	chain tag_wifi_ingress {
		type filter hook ingress devices = { ${nft_wifi_devs} } priority -100; policy accept;
		meta mark set meta mark | 0x02000000
	}
}
EOF
}

_ark_sync_wifi_tag() {
	local mode="$1" wifi_devs="${2:-}" allow_nft="${3:-0}"
	local root_prefix="${ARK_ROOT:-}"
	local tag_file="${root_prefix}/tmp/ark-wifi-tag.nft"
	local tag_new="${tag_file}.new"
	local live_tbl="" all_present=1 d

	if [ "$mode" != "enable" ]; then
		rm -f "$tag_file" "$tag_new" 2>/dev/null || true
		if [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1; then
			nft delete table netdev ark_wifi_tag 2>/dev/null || true
		fi
		return 0
	fi
	if [ -z "$wifi_devs" ]; then
		rm -f "$tag_file" "$tag_new" 2>/dev/null || true
		if [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1; then
			nft delete table netdev ark_wifi_tag 2>/dev/null || true
		fi
		return 1
	fi

	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
	_ark_write_wifi_tag_nft "$tag_new" "$wifi_devs" || return 1
	if [ "$allow_nft" -eq 1 ]; then
		if [ "${ARK_FORCE_WIFI_TAG_RELOAD:-0}" != "1" ] && [ -f "$tag_file" ] && cmp -s "$tag_new" "$tag_file" 2>/dev/null; then
			live_tbl="$(nft list table netdev ark_wifi_tag 2>/dev/null || true)"
			if [ -n "$live_tbl" ]; then
				all_present=1
				for d in $wifi_devs; do
					case "$live_tbl" in
						*"\"$d\""*|*" $d "*|*" $d,"*|*" $d;"*) ;;
						*) all_present=0; break ;;
					esac
				done
				if [ "$all_present" -eq 1 ]; then
					rm -f "$tag_new" 2>/dev/null || true
					return 0
				fi
			fi
		fi
		if nft -c -f "$tag_new" >/dev/null 2>&1; then
			mv -f "$tag_new" "$tag_file" 2>/dev/null || true
			nft -f "$tag_file" 2>/dev/null || {
				nft delete table netdev ark_wifi_tag 2>/dev/null || true
				nft -f "$tag_file" 2>/dev/null || return 1
			}
			return 0
		fi
		rm -f "$tag_new" "$tag_file" 2>/dev/null || true
		nft delete table netdev ark_wifi_tag 2>/dev/null || true
		return 1
	fi

	if [ -f "$tag_file" ] && cmp -s "$tag_new" "$tag_file" 2>/dev/null; then
		rm -f "$tag_new" 2>/dev/null || true
	else
		mv -f "$tag_new" "$tag_file" 2>/dev/null || true
	fi
	return 0
}

# Zero-bloat dedicated Wi-Fi WAN download shaper rate sync on existing ifb4<wan> CAKE qdisc.
# Only overrides ifb4<wan> when ark_hybrid_ft (download) AND ark_wifi_tag are both active so wired
# bulk downloads stay on @ark_ft while Wi-Fi WAN downloads use the optional custom Wi-Fi rate.
ark_sync_hybrid_wifi_cake_rate() {
	local root_prefix="${ARK_ROOT:-}"
	local state_file="${root_prefix}/tmp/ark_hybrid_wifi_cake.state"
	local allow_tc=0 wifi_mode wifi_dl hybrid_wifi_active=0
	local sqm_sec sqm_en sqm_dl iface want_dl qinfo qkind cur_kbps new_state=""

	if command -v tc >/dev/null 2>&1; then
		if [ -z "$root_prefix" ]; then
			allow_tc=1
		else
			case "$(command -v tc 2>/dev/null)" in
				"${root_prefix}"*|/tmp/*|/var/folders/*) allow_tc=1 ;;
			esac
		fi
	fi

	wifi_mode="$(_ark_hw_uci get equipe_perf.settings.hybrid_wifi_mode || echo fast)"
	wifi_dl="$(_ark_hw_uci get equipe_perf.settings.hybrid_wifi_dl_kbps || echo 0)"
	case "$wifi_dl" in ''|*[!0-9]*) wifi_dl=0 ;; esac

	if [ -f "${root_prefix}/tmp/ark-hybrid-sfo-post-ifb.active" ]; then
		hybrid_wifi_active=0
	elif [ -z "$root_prefix" ]; then
		if command -v nft >/dev/null 2>&1 && \
		   nft list table inet ark_hybrid_ft 2>/dev/null | grep -q 'ct reply bytes' && \
		   nft list table netdev ark_wifi_tag >/dev/null 2>&1; then
			hybrid_wifi_active=1
		fi
	else
		if [ -f "${root_prefix}/tmp/ark-hybrid-offload.nft" ] && \
		   grep -q 'ct reply bytes' "${root_prefix}/tmp/ark-hybrid-offload.nft" 2>/dev/null && \
		   [ -f "${root_prefix}/tmp/ark-wifi-tag.nft" ]; then
			hybrid_wifi_active=1
		fi
	fi

	for sqm_sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		sqm_en="$(_ark_hw_uci get "sqm.${sqm_sec}.enabled" || echo 0)"
		[ "$sqm_en" = "1" ] || continue
		sqm_dl="$(_ark_hw_uci get "sqm.${sqm_sec}.download" || echo 0)"
		case "$sqm_dl" in ''|*[!0-9]*) sqm_dl=0 ;; esac
		[ "$sqm_dl" -gt 0 ] 2>/dev/null || continue
		iface="$(_ark_hw_uci get "sqm.${sqm_sec}.interface" || true)"
		[ -n "$iface" ] || continue

		if [ "$wifi_mode" = "sqm" ] && [ "$wifi_dl" -gt 0 ] 2>/dev/null && [ "$hybrid_wifi_active" -eq 1 ]; then
			want_dl="$wifi_dl"
			new_state="${new_state}${iface}|${want_dl}
"
		else
			want_dl="$sqm_dl"
		fi

		if [ "$allow_tc" -eq 1 ] && [ -d "${root_prefix}/sys/class/net/ifb4${iface}" ]; then
			qinfo="$(tc qdisc show dev "ifb4${iface}" 2>/dev/null | awk '
				/^qdisc (cake|cake_mq) / {
					qk = $2; kbps = ""
					for (i = 1; i <= NF; i++) {
						if ($i == "bandwidth" && i < NF) {
							v = $(i + 1)
							if (v ~ /Gbit$/) { sub(/Gbit$/, "", v); kbps = int(v * 1000000 + 0.5) }
							else if (v ~ /Mbit$/) { sub(/Mbit$/, "", v); kbps = int(v * 1000 + 0.5) }
							else if (v ~ /Kbit$/) { sub(/Kbit$/, "", v); kbps = int(v + 0.5) }
							else if (v ~ /bit$/) { sub(/bit$/, "", v); kbps = int(v / 1000 + 0.5) }
							break
						}
					}
					print qk " " kbps
					exit
				}
			')"
			qkind="${qinfo%% *}"
			cur_kbps=""
			[ "$qinfo" != "$qkind" ] && cur_kbps="${qinfo#* }"
			if [ -n "$qkind" ]; then
				if [ "$want_dl" != "$sqm_dl" ] || [ -f "$state_file" ] || { [ -n "$cur_kbps" ] && [ "$cur_kbps" != "$want_dl" ]; }; then
					if [ -z "$cur_kbps" ] || [ "$cur_kbps" != "$want_dl" ]; then
						tc qdisc change dev "ifb4${iface}" root "$qkind" bandwidth "${want_dl}Kbit" >/dev/null 2>&1 || true
					fi
				fi
			fi
		fi
	done

	if [ -n "$new_state" ]; then
		mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
		printf '%s' "$new_state" > "$state_file" 2>/dev/null || true
	else
		rm -f "$state_file" 2>/dev/null || true
	fi
	return 0
}

# Return CPU-based SQM ingress bandwidth cutoff (kbps) above which selective hybrid flowtable offload activates automatically.
ark_sqm_hybrid_cutoff_kbps() {
	local root_prefix="${ARK_ROOT:-}" override arch cores=1 cpu_part=""
	override="$(_ark_hw_uci get equipe_perf.settings.hybrid_cutoff_kbps 2>/dev/null || true)"
	case "$override" in
		''|*[!0-9]*) ;;
		*) [ "$override" -gt 0 ] 2>/dev/null && { printf '%s\n' "$override"; return 0; } ;;
	esac
	arch="${ARK_TEST_ARCH:-$(uname -m 2>/dev/null || echo unknown)}"
	case "$arch" in
		x86_64|amd64) printf '2000000\n'; return 0 ;;
	esac
	if [ -r "${root_prefix}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${root_prefix}/proc/cpuinfo" 2>/dev/null || true)"
		cpu_part="$(awk -F': ' '/^CPU part[[:space:]]*:/ {print tolower($2); exit}' "${root_prefix}/proc/cpuinfo" 2>/dev/null | tr -d ' \t\r' || true)"
	fi
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -ge 1 ] 2>/dev/null || cores=1
	if [ "$cores" -ge 8 ] 2>/dev/null; then
		printf '2000000\n'
		return 0
	fi
	case "$arch" in
		mips*)
			if [ "$cores" -le 1 ] 2>/dev/null; then
				printf '60000\n'
			else
				printf '150000\n'
			fi
			;;
		aarch64|arm64)
			if [ "$cores" -le 2 ] 2>/dev/null; then
				printf '250000\n'
			else
				case "$cpu_part" in
					0xd07|0xd08|0xd09|0xd0a|0xd0b|0xd0d|0xd4*) printf '850000\n' ;;
					*) printf '400000\n' ;;
				esac
			fi
			;;
		arm*)
			if [ "$cores" -le 1 ] 2>/dev/null; then
				printf '80000\n'
			elif [ "$cores" -le 2 ] 2>/dev/null; then
				printf '200000\n'
			else
				printf '250000\n'
			fi
			;;
		*)
			printf '400000\n'
			;;
	esac
}

# Ensure fw3 firewall include for persisting ARK fw3 chains across /etc/init.d/firewall reload.
_ark_ensure_fw3_resync_include() {
	local root_prefix="${ARK_ROOT:-}"
	local fw_cfg="${root_prefix}/etc/config/firewall"
	[ -f "$fw_cfg" ] || { [ -z "$root_prefix" ] && [ -f /etc/config/firewall ]; } || return 0
	if [ "$(_ark_hw_uci get firewall.ark_fw3_resync.path || true)" != "/usr/lib/ark/fw3-resync.sh" ]; then
		_ark_hw_uci set firewall.ark_fw3_resync='include'
		_ark_hw_uci set firewall.ark_fw3_resync.type='script'
		_ark_hw_uci set firewall.ark_fw3_resync.path='/usr/lib/ark/fw3-resync.sh'
		_ark_hw_uci set firewall.ark_fw3_resync.reload='1'
		_ark_hw_uci commit firewall 2>/dev/null || true
	fi
	return 0
}

# Selective hybrid bulk flow offload for fw3 (OpenWrt 19.07-21.02) using xt_FLOWOFFLOAD + xt_connbytes + xt_connmark.
# Strictly skips Qualcomm QSDK ECM targets so it never collides with qca-nss-ecm datapaths.
_ark_sync_hybrid_flow_offload_fw3() {
	local hybrid_allow="${1:-0}"
	local hybrid_dl="${2:-1}"
	local hybrid_ul="${3:-1}"
	local root_prefix="${ARK_ROOT:-}"
	local fw_dir
	fw_dir="$(ark_fw_runtime_dir)"
	local fw3_sh="${fw_dir}/ark-hybrid-offload-fw3.sh"
	local fw3_new="${fw3_sh}.new"
	local mwan_cnt=0 msec fullcone_on=0 fc_mode fz dev_limits=0 qsdk_ecm=0 offload_ok=0 _t

	if command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; then
		qsdk_ecm=1
	elif [ -d "${root_prefix}/sys/kernel/debug/ecm" ] || [ -d "${root_prefix}/sys/module/qca_nss_ecm" ] || [ -d "${root_prefix}/sys/module/ecm" ]; then
		qsdk_ecm=1
	elif [ -z "$root_prefix" ] && { [ -d /sys/kernel/debug/ecm ] || [ -d /sys/module/qca_nss_ecm ] || [ -d /sys/module/ecm ] || lsmod 2>/dev/null | grep -Eqw 'qca_nss_ecm|ecm'; }; then
		qsdk_ecm=1
	fi

	# xt_FLOWOFFLOAD e bidirecional (--connbytes-dir both): incompativel com Upload-Only (dl=1, ul=0)
	if [ "$qsdk_ecm" -eq 0 ] && [ "$hybrid_allow" -eq 1 ] && [ "$hybrid_ul" -eq 1 ] && \
	   _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		if [ -f "${root_prefix}/etc/config/mwan3" ] || { [ -z "$root_prefix" ] && [ -f /etc/config/mwan3 ]; }; then
			for msec in $(_ark_hw_uci show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([^.=]*\)=interface$/\1/p'); do
				[ "$(_ark_hw_uci get "mwan3.${msec}.enabled" || echo 0)" = "1" ] && mwan_cnt=$((mwan_cnt + 1))
			done
		fi
		fc_mode="$(_ark_hw_uci get firewall.@defaults[0].fullcone || echo 0)"
		case "$fc_mode" in 1|2) fullcone_on=1 ;; esac
		if [ "$fullcone_on" -eq 0 ]; then
			for fz in $(_ark_hw_uci show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=zone$/\1/p'); do
				case "$(_ark_hw_uci get "firewall.${fz}.fullcone" 2>/dev/null || echo 0)" in 1|2) fullcone_on=1; break ;; esac
			done
		fi
		if command -v ark_has_active_device_limits >/dev/null 2>&1; then
			ark_has_active_device_limits && dev_limits=1
		else
			local _dsec _den _ddl _dul
			for _dsec in $(_ark_hw_uci show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
				_den="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_enabled" || echo 0)"
				[ "$_den" = "1" ] || continue
				_ddl="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_down" || echo 0)"
				_dul="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_up" || echo 0)"
				case "$_ddl" in ''|*[!0-9]*) _ddl=0 ;; esac
				case "$_dul" in ''|*[!0-9]*) _dul=0 ;; esac
				if [ "$_ddl" -gt 0 ] || [ "$_dul" -gt 0 ]; then
					dev_limits=1
					break
				fi
			done
		fi
		if [ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading || echo 0)" = "1" ] || \
		   [ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading_hw || echo 0)" = "1" ]; then
			dev_limits=1
		fi
		if command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
			dev_limits=1
		fi

		if [ "$mwan_cnt" -lt 2 ] && [ "$fullcone_on" -eq 0 ] && [ "$dev_limits" -eq 0 ]; then
			if [ "$(_ark_hw_uci get equipe_perf.settings.hybrid_wifi_mode || echo fast)" = "sqm" ]; then
				offload_ok=0
			elif [ "${ARK_TEST_FW3_FLOWOFFLOAD:-0}" = "1" ]; then
				offload_ok=1
			elif [ -z "$root_prefix" ] && command -v iptables >/dev/null 2>&1 && \
			     iptables -j FLOWOFFLOAD -h >/dev/null 2>&1 && iptables -m connbytes -h >/dev/null 2>&1; then
				offload_ok=1
			fi
		fi
	fi

	if [ "$offload_ok" -eq 1 ]; then
		mkdir -p "$fw_dir" 2>/dev/null || true
		(umask 077; cat << 'EOF' > "$fw3_new"
#!/bin/sh
# ARK Router - Selective Hybrid Bulk Flow Offload (fw3 / xt_FLOWOFFLOAD)
[ -x /sbin/fw4 ] && exit 0
command -v iptables >/dev/null 2>&1 || exit 0
for _t in iptables ip6tables; do
	command -v "$_t" >/dev/null 2>&1 || continue
	"$_t" -D forwarding_rule -j ARK_HYBRID_FT 2>/dev/null || true
	"$_t" -D FORWARD -j ARK_HYBRID_FT 2>/dev/null || true
	"$_t" -N ARK_HYBRID_FT 2>/dev/null || "$_t" -F ARK_HYBRID_FT 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -m conntrack ! --ctstate ESTABLISHED,RELATED -j RETURN 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -m connmark ! --mark 0x0/0x00000080 -j RETURN 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -p udp -m multiport --dports 53,123,9993,41641,51820 -j RETURN 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -p tcp -m multiport --dports 53,853 -j RETURN 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -m connbytes --connbytes 0:262143 --connbytes-dir both --connbytes-mode bytes -j RETURN 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -p tcp -m connbytes --connbytes 262144: --connbytes-dir both --connbytes-mode bytes -j FLOWOFFLOAD 2>/dev/null || true
	"$_t" -A ARK_HYBRID_FT -p udp -m connbytes --connbytes 262144: --connbytes-dir both --connbytes-mode bytes -j FLOWOFFLOAD 2>/dev/null || true
	if "$_t" -L forwarding_rule >/dev/null 2>&1; then
		"$_t" -I forwarding_rule 1 -j ARK_HYBRID_FT 2>/dev/null || true
	else
		"$_t" -I FORWARD 1 -j ARK_HYBRID_FT 2>/dev/null || true
	fi
done
EOF
		)
		chmod 0700 "$fw3_new" 2>/dev/null || true
		mv -f "$fw3_new" "$fw3_sh" 2>/dev/null || true
		_ark_ensure_fw3_resync_include
		[ -z "$root_prefix" ] && /bin/sh "$fw3_sh" >/dev/null 2>&1 || true
		return 0
	fi

	rm -f "$fw3_sh" "$fw3_new" 2>/dev/null || true
	if [ -z "$root_prefix" ] && is_fw3; then
		for _t in iptables ip6tables; do
			command -v "$_t" >/dev/null 2>&1 || continue
			"$_t" -D forwarding_rule -j ARK_HYBRID_FT 2>/dev/null || true
			"$_t" -D FORWARD -j ARK_HYBRID_FT 2>/dev/null || true
			"$_t" -F ARK_HYBRID_FT 2>/dev/null || true
			"$_t" -X ARK_HYBRID_FT 2>/dev/null || true
		done
	fi
	return 0
}

# Sync per-device MAC priority rules into iptables/ip6tables mangle PREROUTING (fw3 parity with fw4).
_ark_sync_priority_devices_fw3() {
	local root_prefix="${ARK_ROOT:-}"
	local fw_dir
	fw_dir="$(ark_fw_runtime_dir)"
	local fw3_sh="${fw_dir}/ark-prio-devices-fw3.sh"
	local fw3_new="${fw3_sh}.new"
	local psec pen pmac pdscp dscp_cls ct_mark has_rules=0 _t

	mkdir -p "$fw_dir" 2>/dev/null || true
	(umask 077; cat << 'EOF' > "$fw3_new"
#!/bin/sh
# ARK Router - Per-Device MAC Priority DSCP + CONNMARK (fw3 / iptables & ip6tables)
[ -x /sbin/fw4 ] && exit 0
command -v iptables >/dev/null 2>&1 || exit 0
for _t in iptables ip6tables; do
	command -v "$_t" >/dev/null 2>&1 || continue
	"$_t" -t mangle -D PREROUTING -j ARK_PRIO_DEVICES 2>/dev/null || true
	"$_t" -t mangle -N ARK_PRIO_DEVICES 2>/dev/null || "$_t" -t mangle -F ARK_PRIO_DEVICES 2>/dev/null || true
	"$_t" -t mangle -I PREROUTING 1 -j ARK_PRIO_DEVICES 2>/dev/null || true
done
EOF
	)

	for psec in $(_ark_hw_uci show firewall 2>/dev/null | sed -n 's/^firewall\.\(ark_priority_[^.=]*\)=rule$/\1/p'); do
		pen="$(_ark_hw_uci get "firewall.${psec}.enabled" || echo 1)"
		[ "$pen" = "0" ] && continue
		pmac="$(_ark_hw_uci get "firewall.${psec}.src_mac" || true)"
		printf '%s' "$pmac" | grep -Eq '^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$' || continue
		pmac="$(printf '%s' "$pmac" | tr 'A-F' 'a-f')"
		pdscp="$(_ark_hw_uci get "firewall.${psec}.set_dscp" || echo 'AF41')"
		case "$(printf '%s' "$pdscp" | tr 'a-z' 'A-Z')" in
			EF|CS4|CS5|CS6) dscp_cls="CS4"; ct_mark="0x000000a0" ;;
			CS1) dscp_cls="CS1"; ct_mark="0x00000088" ;;
			*) dscp_cls="AF41"; ct_mark="0x000000a2" ;;
		esac
		cat << EOF >> "$fw3_new"
for _t in iptables ip6tables; do
	command -v "\$_t" >/dev/null 2>&1 || continue
	"\$_t" -t mangle -A ARK_PRIO_DEVICES -i br-+ -m mac --mac-source ${pmac} -m connmark --mark 0x0/0x00000080 -j DSCP --set-dscp-class ${dscp_cls} 2>/dev/null || true
	"\$_t" -t mangle -A ARK_PRIO_DEVICES -i br-+ -m mac --mac-source ${pmac} -m connmark --mark 0x0/0x00000080 -j CONNMARK --set-xmark ${ct_mark}/0x000000ff 2>/dev/null || true
done
EOF
		has_rules=1
	done

	if [ "$has_rules" -eq 1 ]; then
		chmod 0755 "$fw3_new" 2>/dev/null || true
		mv -f "$fw3_new" "$fw3_sh" 2>/dev/null || true
		_ark_ensure_fw3_resync_include
		[ -z "$root_prefix" ] && /bin/sh "$fw3_sh" >/dev/null 2>&1 || true
		return 0
	fi

	rm -f "$fw3_sh" "$fw3_new" 2>/dev/null || true
	if [ -z "$root_prefix" ] && is_fw3; then
		for _t in iptables ip6tables; do
			command -v "$_t" >/dev/null 2>&1 || continue
			"$_t" -t mangle -D PREROUTING -j ARK_PRIO_DEVICES 2>/dev/null || true
			"$_t" -t mangle -F ARK_PRIO_DEVICES 2>/dev/null || true
			"$_t" -t mangle -X ARK_PRIO_DEVICES 2>/dev/null || true
		done
	fi
	return 0
}

_ark_hw_mark_ootb_done() {
	local root_prefix="${ARK_ROOT:-}"
	[ -f "${root_prefix}/etc/config/equipe_dashboard" ] || touch "${root_prefix}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_hw_uci set equipe_dashboard.main=settings 2>/dev/null || true
	_ark_hw_uci set equipe_dashboard.main.ootb_offload_applied='1'
	_ark_hw_uci delete equipe_dashboard.main.ootb_offload_deferred 2>/dev/null || true
	_ark_hw_uci commit equipe_dashboard 2>/dev/null || true
}

_ark_hw_mark_ootb_deferred() {
	local root_prefix="${ARK_ROOT:-}"
	[ -f "${root_prefix}/etc/config/equipe_dashboard" ] || touch "${root_prefix}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_hw_uci set equipe_dashboard.main=settings 2>/dev/null || true
	_ark_hw_uci set equipe_dashboard.main.ootb_offload_deferred='1'
	_ark_hw_uci commit equipe_dashboard 2>/dev/null || true
}

# One-shot safe OOTB Flow Offloading / Hardware PPE auto-enable (first boot only).
# Respects every safety guard (SQM, mwan3, device limits, Full Cone, NAT64, QSDK ECM, AP/HUB, WAN tunnels, manual toggle).
ark_hw_maybe_enable_ootb_offload() {
	local root_prefix="${ARK_ROOT:-}"
	local lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
	local mwan_cnt=0 msec fc_mode cur_fo cur_fo_hw dsec den ddl dul
	[ -f "${root_prefix}/etc/config/firewall" ] || return 0

	if [ -f "${lib_dir}/common.sh" ] && { ! command -v ark_has_tunnel_wan >/dev/null 2>&1 || ! command -v ark_has_ppe_offload >/dev/null 2>&1; }; then
		. "${lib_dir}/common.sh" 2>/dev/null || true
	fi

	# Executa apenas 1 vez por instalacao; jamais sobrescreve toggle manual posterior
	if [ "$(_ark_hw_uci get equipe_dashboard.main.ootb_offload_applied 2>/dev/null || echo 0)" = "1" ]; then
		return 0
	fi

	# Guard 1: toggle manual explicito do usuario (decisao permanente)
	if [ "$(_ark_hw_uci get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)" = "1" ]; then
		_ark_hw_mark_ootb_done
		return 0
	fi
	# Guard 2: modo AP / HUB / Satelite (guarda transitorio)
	if _ark_hw_is_ap_mode || \
	   { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode; } || \
	   { command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; }; then
		_ark_hw_mark_ootb_deferred
		return 0
	fi
	# Guard 3: SQM ativo (inclusive Upload-Only — PPE e bidirecional e anula CAKE!)
	if _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		_ark_hw_mark_ootb_deferred
		return 0
	fi
	# Guard 4: Multi-WAN (mwan3 >= 2 WANs)
	if [ -f "${root_prefix}/etc/config/mwan3" ]; then
		for msec in $(_ark_hw_uci show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([^.=]*\)=interface$/\1/p'); do
			[ "$(_ark_hw_uci get "mwan3.${msec}.enabled" || echo 0)" = "1" ] && mwan_cnt=$((mwan_cnt + 1))
		done
		if [ "$mwan_cnt" -ge 2 ]; then
			_ark_hw_mark_ootb_deferred
			return 0
		fi
	fi
	# Guard 5: Limites de banda por dispositivo
	if command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits; then
		_ark_hw_mark_ootb_deferred
		return 0
	fi
	for dsec in $(_ark_hw_uci show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
		den="$(_ark_hw_uci get "equipe_devices.${dsec}.limit_enabled" || echo 0)"
		[ "$den" = "1" ] || continue
		ddl="$(_ark_hw_uci get "equipe_devices.${dsec}.limit_down" || echo 0)"
		dul="$(_ark_hw_uci get "equipe_devices.${dsec}.limit_up" || echo 0)"
		case "$ddl" in ''|*[!0-9]*) ddl=0 ;; esac
		case "$dul" in ''|*[!0-9]*) dul=0 ;; esac
		if [ "$ddl" -gt 0 ] || [ "$dul" -gt 0 ]; then
			_ark_hw_mark_ootb_deferred
			return 0
		fi
	done
	# Guard 6: Full Cone NAT (einat / nft_fullcone)
	fc_mode="$(_ark_hw_uci get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)"
	case "$fc_mode" in
		1|2) _ark_hw_mark_ootb_deferred; return 0 ;;
	esac
	if { command -v ark_einat_active >/dev/null 2>&1 && ark_einat_active; } || \
	   [ "$(_ark_hw_uci get einat.global.enabled 2>/dev/null || echo 0)" = "1" ]; then
		_ark_hw_mark_ootb_deferred
		return 0
	fi
	# Guard 7: NAT64 Jool / IPv6-only
	if [ "$(_ark_hw_uci get equipe_dashboard.ipv6.mode 2>/dev/null || true)" = "ipv6_only" ] || \
	   { command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running 2>/dev/null; }; then
		_ark_hw_mark_ootb_deferred
		return 0
	fi
	# Guard 8: Qualcomm QSDK ECM nativo (decisao permanente — ECM gerencia o offload)
	if { command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; } || \
	   { command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; }; then
		_ark_hw_mark_ootb_done
		return 0
	fi
	# Guard 9: Tuneis WAN incompativeis com PPE (DS-Lite, MAP-E/T, 464XLAT, 6rd, 6in4, WireGuard default-route)
	if command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
		_ark_hw_mark_ootb_deferred
		return 0
	fi

	# Todos os guards passaram: salva snapshot previo e ativa flow_offloading (+ _hw se silicio PPE)
	cur_fo="$(_ark_hw_uci get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)"
	cur_fo_hw="$(_ark_hw_uci get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)"
	[ -f "${root_prefix}/etc/config/equipe_perf" ] || touch "${root_prefix}/etc/config/equipe_perf" 2>/dev/null || true
	if [ -z "$(_ark_hw_uci get equipe_perf.ootb_offload_snapshot.saved_flow_offloading 2>/dev/null || true)" ]; then
		_ark_hw_uci set equipe_perf.ootb_offload_snapshot=snapshot 2>/dev/null || true
		_ark_hw_uci set "equipe_perf.ootb_offload_snapshot.saved_flow_offloading=$cur_fo"
		_ark_hw_uci set "equipe_perf.ootb_offload_snapshot.saved_flow_offloading_hw=$cur_fo_hw"
		_ark_hw_uci commit equipe_perf 2>/dev/null || true
	fi
	_ark_hw_uci set firewall.@defaults[0].flow_offloading='1'
	if command -v ark_has_ppe_offload >/dev/null 2>&1 && ark_has_ppe_offload; then
		_ark_hw_uci set firewall.@defaults[0].flow_offloading_hw='1'
	else
		_ark_hw_uci set firewall.@defaults[0].flow_offloading_hw='0'
	fi
	_ark_hw_uci commit firewall 2>/dev/null || true
	_ark_hw_mark_ootb_done
	[ -z "$root_prefix" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	return 0
}

# Sync selective hybrid software flowtable for bulk elephant flows alongside SQM/CAKE.
ark_sync_hybrid_flow_offload() {
	local root_prefix="${ARK_ROOT:-}"
	local nft_file="${root_prefix}/tmp/ark-hybrid-offload.nft"
	local lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
	local fw4_ok=1 hybrid_en hybrid_allow=0 hybrid_dl=0 hybrid_ul=0 max_sqm_dl=0 max_sqm_ul=0 sqm_sec sqm_en sqm_dl sqm_ul has_en_sqm=0 cutoff_kbps mwan_cnt=0 msec fullcone_on=0 fc_mode dev_limits=0
	local wan_devs d dev_list="" base_dev_list="" ft_dev_list="" ifd br_d br_name brif_p br_parent="" extra_br="" wifi_direct=0 wifi_br_devs="" wifi_mode="" wifi_sqm=0 is_wifi_port=0 allow_nft=0 nft_new="" _live_ft="" _ft_all=1

	if [ -f "${lib_dir}/common.sh" ] && { ! command -v is_fw4 >/dev/null 2>&1 || ! command -v ark_has_active_device_limits >/dev/null 2>&1; }; then
		. "${lib_dir}/common.sh" 2>/dev/null || true
	fi
	if command -v is_fw4 >/dev/null 2>&1; then
		is_fw4 || fw4_ok=0
	elif ! command -v fw4 >/dev/null 2>&1 && [ ! -x "${root_prefix}/sbin/fw4" ]; then
		fw4_ok=0
	fi

	if [ -f "${lib_dir}/qos-resources.sh" ] && ! command -v ark_kernel_caps_load >/dev/null 2>&1; then
		. "${lib_dir}/qos-resources.sh" 2>/dev/null || true
	fi
	local sfo_post_ifb=0 sfo_marker="${root_prefix}/tmp/ark-hybrid-sfo-post-ifb.active" ct_bytes_thr=262144
	if command -v ark_kernel_caps_load >/dev/null 2>&1; then
		ark_kernel_caps_load
		[ "${ARK_KCAP_SFO_POST_IFB:-0}" = "1" ] && sfo_post_ifb=1
	fi

	hybrid_en="$(_ark_hw_uci get equipe_perf.settings.hybrid_flow_offload || echo '')"
	if [ -z "$hybrid_en" ]; then
		[ "$sfo_post_ifb" -eq 1 ] && hybrid_en="auto" || hybrid_en="0"
	fi
	case "$hybrid_en" in
		2|force)
			hybrid_dl=1
			hybrid_ul=1
			hybrid_allow=1
			;;
		1|auto)
			cutoff_kbps="$(ark_sqm_hybrid_cutoff_kbps)"
			for sqm_sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
				sqm_en="$(_ark_hw_uci get "sqm.${sqm_sec}.enabled" || echo 0)"
				[ "$sqm_en" = "1" ] || continue
				has_en_sqm=1
				sqm_dl="$(_ark_hw_uci get "sqm.${sqm_sec}.download" || echo 0)"
				sqm_ul="$(_ark_hw_uci get "sqm.${sqm_sec}.upload" || echo 0)"
				case "$sqm_dl" in ''|*[!0-9]*) sqm_dl=0 ;; esac
				case "$sqm_ul" in ''|*[!0-9]*) sqm_ul=0 ;; esac
				[ "$sqm_dl" -gt "$max_sqm_dl" ] 2>/dev/null && max_sqm_dl="$sqm_dl"
				[ "$sqm_ul" -gt "$max_sqm_ul" ] 2>/dev/null && max_sqm_ul="$sqm_ul"
			done
			if [ "$has_en_sqm" -eq 1 ]; then
				# Upload-Only (max_sqm_dl=0, max_sqm_ul>0), DOCSIS assimetrico (DL > cutoff), ou Kernel ARK SFO pos-IFB:
				# em SFO pos-IFB (999-714..717), todo download atravessa ifb4* CAKE/cake_mq antes de entrar em @ark_ft.
				if [ "$sfo_post_ifb" -eq 1 ] || [ "$max_sqm_dl" -eq 0 ] || [ "$max_sqm_dl" -gt "$cutoff_kbps" ] 2>/dev/null; then
					hybrid_dl=1
				fi
				if [ "$max_sqm_ul" -gt "$cutoff_kbps" ] 2>/dev/null; then
					hybrid_ul=1
				fi
				if [ "$hybrid_dl" -eq 1 ] || [ "$hybrid_ul" -eq 1 ]; then
					hybrid_allow=1
				fi
			fi
			;;
	esac
	if [ "$fw4_ok" -eq 0 ]; then
		rm -f "$nft_file" "${nft_file}.new" 2>/dev/null || true
		if command -v is_fw3 >/dev/null 2>&1 && is_fw3; then
			_ark_sync_hybrid_flow_offload_fw3 "$hybrid_allow" "$hybrid_dl" "$hybrid_ul"
			return $?
		fi
		return 0
	fi
	if [ "$fw4_ok" -eq 1 ] && [ "$hybrid_allow" -eq 1 ] && \
	   _ark_hw_uci show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		if [ -f "${root_prefix}/etc/config/mwan3" ] || { [ -z "$root_prefix" ] && [ -f /etc/config/mwan3 ]; }; then
			for msec in $(_ark_hw_uci show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([^.=]*\)=interface$/\1/p'); do
				[ "$(_ark_hw_uci get "mwan3.${msec}.enabled" || echo 0)" = "1" ] && mwan_cnt=$((mwan_cnt + 1))
			done
		fi

		local ft_proto="both"
		fc_mode="$(_ark_hw_uci get firewall.@defaults[0].fullcone || echo 0)"
		case "$fc_mode" in
			1|2) fullcone_on=1 ;;
		esac
		if [ "$fullcone_on" -eq 0 ]; then
			if command -v ark_einat_active >/dev/null 2>&1 && ark_einat_active; then
				# ARK-managed einat-ebpf (TCX) coexists with SFO post-IFB (999-714..717):
				# Bulk TCP & UDP (>65 KB, avgpkt >700 B — including HTTP/3 QUIC UDP:443 in IPv4/IPv6)
				# enter @ark_ft while 999-714 routes through pppoe-wan TCX + CAKE, and small gaming/STUN
				# UDP packets (<700 B) stay cleanly in einat Full Cone.
				if [ "$sfo_post_ifb" -eq 1 ] && command -v ark_einat_sfo_compatible >/dev/null 2>&1 && ark_einat_sfo_compatible; then
					fullcone_on=0
				else
					fullcone_on=1
				fi
			elif [ "$(_ark_hw_uci get einat.global.enabled || echo 0)" = "1" ]; then
				fullcone_on=1
			fi
		fi

		if command -v ark_has_active_device_limits >/dev/null 2>&1; then
			ark_has_active_device_limits && dev_limits=1
		else
			local _dsec _den _ddl _dul
			for _dsec in $(_ark_hw_uci show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
				_den="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_enabled" || echo 0)"
				[ "$_den" = "1" ] || continue
				_ddl="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_down" || echo 0)"
				_dul="$(_ark_hw_uci get "equipe_devices.${_dsec}.limit_up" || echo 0)"
				case "$_ddl" in ''|*[!0-9]*) _ddl=0 ;; esac
				case "$_dul" in ''|*[!0-9]*) _dul=0 ;; esac
				if [ "$_ddl" -gt 0 ] || [ "$_dul" -gt 0 ]; then
					dev_limits=1
					break
				fi
			done
		fi
		# Se fw4 flow_offloading=1 ou flow_offloading_hw=1 estiver ativo fora do fluxo do SQM, nao criar segundo flowtable concorrente (L2-P0-305)
		if [ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading || echo 0)" = "1" ] || \
		   [ "$(_ark_hw_uci get firewall.@defaults[0].flow_offloading_hw || echo 0)" = "1" ]; then
			dev_limits=1
		fi
		# Bloqueia hybrid flowtable em tuneis L3 (DS-Lite/MAP/464XLAT/WireGuard default-route)
		if command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
			dev_limits=1
		fi
		# Bloqueia hybrid flowtable com Jool NAT64 / IPv6-only (impede curto-circuito na traducao NAT64)
		if [ "$(_ark_hw_uci get equipe_dashboard.ipv6.mode || true)" = "ipv6_only" ] || \
		   { command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running "ark_nat64" 2>/dev/null; }; then
			dev_limits=1
		fi

		if [ "$mwan_cnt" -lt 2 ] && [ "$fullcone_on" -eq 0 ] && [ "$dev_limits" -eq 0 ]; then
			if [ "$sfo_post_ifb" -eq 1 ]; then
				# SFO pos-IFB (999-714..717): anexa o dispositivo L3/SQM da WAN (ex: pppoe-wan) no flowtable
				# para que 100% do download passe por ifb4* (cake_mq) antes do NF_STOLEN em ifb_ri_tasklet.
				ct_bytes_thr=65536
				wan_devs=""
				for sqm_sec in $(_ark_hw_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
					[ "$(_ark_hw_uci get "sqm.${sqm_sec}.enabled" || echo 0)" = "1" ] || continue
					d="$(_ark_hw_uci get "sqm.${sqm_sec}.interface" || true)"
					[ -n "$d" ] && [ -d "${root_prefix}/sys/class/net/${d}" ] || continue
					case " $wan_devs " in
						*" $d "*) ;;
						*) wan_devs="${wan_devs:+$wan_devs }$d" ;;
					esac
				done
				[ -n "$wan_devs" ] || wan_devs="$(ark_hw_list_wan_phys_devs)"
			else
				wan_devs="$(ark_hw_list_wan_phys_devs)"
			fi
			for d in $wan_devs; do
				[ -d "${root_prefix}/sys/class/net/${d}" ] || continue
				case " $dev_list " in
					*" $d "*) ;;
					*) dev_list="${dev_list:+$dev_list }$d" ;;
				esac
			done
			if [ -d "${root_prefix}/sys/class/net/br-lan" ]; then
				dev_list="${dev_list:+$dev_list }br-lan"
			fi
			base_dev_list="$dev_list"
			local _wan_phys_excl
			_wan_phys_excl="$(ark_hw_list_wan_phys_devs)"
			extra_br="$(_ark_hw_uci get equipe_perf.settings.hybrid_ft_bridges || echo '')"
			wifi_direct="$(_ark_hw_uci get equipe_perf.settings.hybrid_ft_wifi_direct || echo 0)"
			for br_d in "${root_prefix}/sys/class/net"/br-*; do
				[ -d "$br_d/brif" ] || continue
				br_name="${br_d##*/}"
				case "$br_name" in
					br-lan) ;;
					*)
						case " $extra_br " in
							*" $br_name "*) ;;
							*) continue ;;
						esac
						;;
				esac
				for brif_p in "$br_d"/brif/*; do
					[ -e "$brif_p" ] || continue
					d="${brif_p##*/}"
					[ -d "${root_prefix}/sys/class/net/${d}" ] || continue
					case "$d" in
						lo|veth*|teql*|ifb*|wg*|tun*|tap*) continue ;;
					esac
					case " $_wan_phys_excl " in
						*" $d "*) continue ;;
					esac
					is_wifi_port=0
					if [ -d "${root_prefix}/sys/class/net/${d}/phy80211" ] || [ -d "${root_prefix}/sys/class/net/${d}/wireless" ]; then
						is_wifi_port=1
					else
						case "$d" in
							phy*|wlan*|ath*|ra*|mld*) is_wifi_port=1 ;;
						esac
					fi
					if [ "$is_wifi_port" -eq 1 ]; then
						case " $wifi_br_devs " in
							*" $d "*) ;;
							*) wifi_br_devs="${wifi_br_devs:+$wifi_br_devs }$d" ;;
						esac
						[ "$wifi_direct" != "1" ] && continue
					fi
					case " $dev_list " in
						*" $d "*) ;;
						*) dev_list="${dev_list:+$dev_list }$d" ;;
					esac
					case "$d" in
						*.*)
							br_parent="${d%%.*}"
							if [ -n "$br_parent" ] && [ -d "${root_prefix}/sys/class/net/${br_parent}" ]; then
								case " $_wan_phys_excl $dev_list " in
									*" $br_parent "*) ;;
									*) dev_list="${dev_list:+$dev_list }$br_parent" ;;
								esac
							fi
							;;
					esac
				done
			done
			for ifd in "${root_prefix}/sys/class/net"/lan*; do
				[ -d "$ifd" ] || continue
				if [ -L "$ifd/master" ]; then
					br_name="$(basename "$(readlink "$ifd/master" 2>/dev/null || true)")"
					case "$br_name" in
						br-lan) ;;
						*)
							case " $extra_br " in
								*" $br_name "*) ;;
								*) continue ;;
							esac
							;;
					esac
				else
					continue
				fi
				d="${ifd##*/}"
				case " $_wan_phys_excl " in
					*" $d "*) continue ;;
				esac
				case " $dev_list " in
					*" $d "*) ;;
					*) dev_list="${dev_list:+$dev_list }$d" ;;
				esac
			done

			if [ -n "$dev_list" ]; then
				mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
				nft_new="${nft_file}.new"
				if [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1; then
					allow_nft=1
				fi
				wifi_mode="$(_ark_hw_uci get equipe_perf.settings.hybrid_wifi_mode || echo fast)"
				wifi_sqm=0
				if [ "$sfo_post_ifb" -eq 1 ]; then
					# Sob SFO pos-IFB, Wi-Fi ja passa por ifb4* cake_mq antes de @ark_ft: ark_wifi_tag e redundante.
					_ark_sync_wifi_tag disable
				elif [ "$wifi_mode" = "sqm" ] && [ -n "$wifi_br_devs" ]; then
					if _ark_sync_wifi_tag enable "$wifi_br_devs" "$allow_nft"; then
						wifi_sqm=1
					fi
				else
					_ark_sync_wifi_tag disable
				fi
				if [ "$sfo_post_ifb" -eq 1 ]; then
					command -v ark_kernel_sfo_sysfs_set >/dev/null 2>&1 && ark_kernel_sfo_sysfs_set 1
				else
					rm -f "$sfo_marker" 2>/dev/null || true
					command -v ark_kernel_sfo_sysfs_set >/dev/null 2>&1 && ark_kernel_sfo_sysfs_set 0
				fi
				ft_dev_list="$dev_list"
				_ark_write_hybrid_ft_nft "$nft_new" "$ft_dev_list" "$hybrid_dl" "$hybrid_ul" "$wifi_sqm" "$ct_bytes_thr" "$ft_proto"
				if [ "$allow_nft" -eq 1 ]; then
					if ! nft -c -f "$nft_new" >/dev/null 2>&1; then
						if [ -n "$base_dev_list" ] && [ "$base_dev_list" != "$ft_dev_list" ]; then
							ft_dev_list="$base_dev_list"
							_ark_write_hybrid_ft_nft "$nft_new" "$ft_dev_list" "$hybrid_dl" "$hybrid_ul" "$wifi_sqm" "$ct_bytes_thr" "$ft_proto"
						fi
					fi
					if [ -f "$nft_file" ] && cmp -s "$nft_new" "$nft_file" 2>/dev/null; then
						_live_ft="$(nft list flowtable inet ark_hybrid_ft ark_ft 2>/dev/null || true)"
						if [ -n "$_live_ft" ]; then
							_ft_all=1
							for d in $ft_dev_list; do
								case "$_live_ft" in
									*"\"$d\""*|*" $d "*|*" $d,"*|*" $d;"*|*" $d}"*|*"{$d "*|*"{$d,"*|*"{$d}"*) ;;
									*) _ft_all=0; break ;;
								esac
							done
							if [ "$_ft_all" -eq 1 ]; then
								rm -f "$nft_new" 2>/dev/null || true
								[ "$sfo_post_ifb" -eq 1 ] && printf '1\n' > "$sfo_marker" 2>/dev/null || rm -f "$sfo_marker" 2>/dev/null || true
								_ark_sync_egress_wash enable "$dev_list" "$wan_devs" "$allow_nft"
								ark_sync_hybrid_wifi_cake_rate
								return 0
							fi
						fi
					fi
					if nft -c -f "$nft_new" >/dev/null 2>&1; then
						mv -f "$nft_new" "$nft_file" 2>/dev/null || true
						nft -f "$nft_file" 2>/dev/null || {
							nft delete table inet ark_hybrid_ft 2>/dev/null || true
							nft -f "$nft_file" 2>/dev/null || true
						}
						[ "$sfo_post_ifb" -eq 1 ] && printf '1\n' > "$sfo_marker" 2>/dev/null || rm -f "$sfo_marker" 2>/dev/null || true
						_ark_sync_egress_wash enable "$dev_list" "$wan_devs" "$allow_nft"
						ark_sync_hybrid_wifi_cake_rate
					else
						rm -f "$nft_new" "$sfo_marker" 2>/dev/null || true
						command -v ark_kernel_sfo_sysfs_set >/dev/null 2>&1 && ark_kernel_sfo_sysfs_set 0
						_ark_sync_wifi_tag disable
						_ark_sync_egress_wash disable
						ark_sync_hybrid_wifi_cake_rate
					fi
				else
					if [ -f "$nft_file" ] && cmp -s "$nft_new" "$nft_file" 2>/dev/null; then
						rm -f "$nft_new" 2>/dev/null || true
					else
						mv -f "$nft_new" "$nft_file" 2>/dev/null || true
					fi
					[ "$sfo_post_ifb" -eq 1 ] && printf '1\n' > "$sfo_marker" 2>/dev/null || rm -f "$sfo_marker" 2>/dev/null || true
					_ark_sync_egress_wash enable "$dev_list" "$wan_devs" "$allow_nft"
					ark_sync_hybrid_wifi_cake_rate
				fi
				return 0
			fi
		fi
	fi

	rm -f "$nft_file" "${nft_file}.new" "$sfo_marker" 2>/dev/null || true
	command -v ark_kernel_sfo_sysfs_set >/dev/null 2>&1 && ark_kernel_sfo_sysfs_set 0
	if [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1; then
		nft delete table inet ark_hybrid_ft 2>/dev/null || true
	fi
	_ark_sync_wifi_tag disable
	_ark_sync_egress_wash disable
	ark_sync_hybrid_wifi_cake_rate
	return 0
}

# Sync per-device DSCP priority rules (firewall.ark_priority_*) into conntrack ct mark in prerouting
# so prioritized devices keep bidirectional DSCP restoration and bypass ark_hybrid_ft past 256 KB.
ark_sync_priority_devices_nft() {
	local root_prefix="${ARK_ROOT:-}"
	local nft_file="${root_prefix}/tmp/ark-prio-devices.nft"
	local nft_new="${nft_file}.new"
	local lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
	local fw4_ok=1 psec pen pmac pdscp nft_dscp ct_mark rules="" allow_nft=0

	if [ -f "${lib_dir}/common.sh" ] && { ! command -v is_fw4 >/dev/null 2>&1 || ! command -v ark_has_active_device_limits >/dev/null 2>&1; }; then
		. "${lib_dir}/common.sh" 2>/dev/null || true
	fi
	if command -v is_fw4 >/dev/null 2>&1; then
		is_fw4 || fw4_ok=0
	elif ! command -v fw4 >/dev/null 2>&1 && [ ! -x "${root_prefix}/sbin/fw4" ]; then
		fw4_ok=0
	fi
	if [ "$fw4_ok" -eq 0 ]; then
		rm -f "$nft_file" "$nft_new" 2>/dev/null || true
		if command -v is_fw3 >/dev/null 2>&1 && is_fw3; then
			_ark_sync_priority_devices_fw3
			return $?
		fi
		return 0
	fi

	for psec in $(_ark_hw_uci show firewall 2>/dev/null | sed -n 's/^firewall\.\(ark_priority_[^.=]*\)=rule$/\1/p'); do
		pen="$(_ark_hw_uci get "firewall.${psec}.enabled" || echo 1)"
		[ "$pen" = "0" ] && continue
		pmac="$(_ark_hw_uci get "firewall.${psec}.src_mac" || true)"
		printf '%s' "$pmac" | grep -Eq '^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$' || continue
		pmac="$(printf '%s' "$pmac" | tr 'A-F' 'a-f')"
		pdscp="$(_ark_hw_uci get "firewall.${psec}.set_dscp" || echo 'AF41')"
		case "$(printf '%s' "$pdscp" | tr 'a-z' 'A-Z')" in
			EF|CS4|CS5|CS6) nft_dscp="cs4"; ct_mark="0x000000a0" ;;
			CS1) nft_dscp="cs1"; ct_mark="0x00000088" ;;
			*) nft_dscp="af41"; ct_mark="0x000000a2" ;;
		esac
		rules="${rules}		iifname \"br-*\" ether saddr ${pmac} ct mark & 0x00000080 == 0 ip dscp set ${nft_dscp} ct mark set (ct mark & 0xffffff00) | ${ct_mark} meta mark set meta mark | 0x01000000
		iifname \"br-*\" ether saddr ${pmac} ct mark & 0x00000080 == 0 ip6 dscp set ${nft_dscp} ct mark set (ct mark & 0xffffff00) | ${ct_mark} meta mark set meta mark | 0x01000000
"
	done

	if [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1; then
		allow_nft=1
	fi

	if [ -n "$rules" ]; then
		mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
		cat > "$nft_new" <<EOF
table inet ark_prio_devices
delete table inet ark_prio_devices
table inet ark_prio_devices {
	chain prerouting {
		type filter hook prerouting priority mangle - 6; policy accept;
${rules}	}
}
EOF
		if [ "$allow_nft" -eq 1 ]; then
			if [ -f "$nft_file" ] && cmp -s "$nft_new" "$nft_file" 2>/dev/null && nft list table inet ark_prio_devices >/dev/null 2>&1; then
				rm -f "$nft_new" 2>/dev/null || true
				return 0
			fi
			if nft -c -f "$nft_new" >/dev/null 2>&1; then
				mv -f "$nft_new" "$nft_file" 2>/dev/null || true
				nft -f "$nft_file" 2>/dev/null || true
			else
				rm -f "$nft_new" 2>/dev/null || true
			fi
		else
			mv -f "$nft_new" "$nft_file" 2>/dev/null || true
		fi
		return 0
	fi

	rm -f "$nft_file" "$nft_new" 2>/dev/null || true
	if [ "$allow_nft" -eq 1 ]; then
		nft delete table inet ark_prio_devices 2>/dev/null || true
	fi
	return 0
}

# -----------------------------------------------------------------------------
# Unified Width-Aware & RAM-Aware Wi-Fi AQL / AQM Tuning (20 / 40 / 80 / 160 / 320 MHz)
# Single source of truth used by both ark-hardware-tune and sqm.sh (zero double-write conflict).
# Enforces VI <= BE (protecting gaming CS4 in AC_VI) and generous fq_memory_limit so ARM64
# skb->truesize (~4.3 KB) absorbs mac80211 CoDel's 100ms interval without OOM burst-drops.
# -----------------------------------------------------------------------------
_ark_hw_htmode_to_width() {
	case "$1" in
		*320*) printf '320\n' ;;
		*160*|*80+80*|*80P80*) printf '160\n' ;;
		*80*) printf '80\n' ;;
		*40*) printf '40\n' ;;
		*20*) printf '20\n' ;;
		*) printf '0\n' ;;
	esac
}

ark_hw_reset_wifi_aql_defaults() {
	local force="${1:-0}" root_prefix="${ARK_ROOT:-}" phy_d cur_thr ac_i
	if [ -z "$root_prefix" ] && [ ! -d /sys/kernel/debug/ieee80211 ]; then
		mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
	fi
	for phy_d in "${root_prefix}/sys/kernel/debug/ieee80211"/phy*; do
		[ -d "$phy_d" ] || continue
		if [ "$force" != "1" ] && [ -r "$phy_d/aql_threshold" ]; then
			cur_thr="$(tr -d ' \t\r\n' < "$phy_d/aql_threshold" 2>/dev/null || true)"
			case "$cur_thr" in
				''|3000|3600|4200|4500|6000|7200) ;;
				*) continue ;;
			esac
		fi
		[ -w "$phy_d/aql_threshold" ] && echo 24000 > "$phy_d/aql_threshold" 2>/dev/null || true
		if [ -w "$phy_d/aql_txq_limit" ]; then
			for ac_i in 0 1 2 3; do
				echo "$ac_i 5000 12000" > "$phy_d/aql_txq_limit" 2>/dev/null || true
			done
		fi
	done
}

ark_hw_apply_wifi_aql() {
	local mode="${1:-sqm}"
	local root_prefix="${ARK_ROOT:-}"
	local accel_en mem_kb low_ram=0 phy_d phy_name radio_idx phy_dev_real
	local r_sec r_path r_dis r_band r_ht r_w matched_radios="" has_high_band=0 max_width=0 iw_w
	local aql_supported thr vo_lim vi_lim be_lim bk_lim fql fqm fqq cur_rts

	if [ "$mode" = "off" ] || [ "$mode" = "reset" ]; then
		ark_hw_reset_wifi_aql_defaults 1
		return 0
	fi

	# F0-P1-15 + P1-7: Respeitar wifi6_accel=0 restaurando AQL default do kernel (24000 / 5000 12000) quando havia clamp ARK
	accel_en="$(_ark_hw_uci get equipe_dashboard.wifi.wifi6_accel || echo '1')"
	[ "$accel_en" = "0" ] && ark_hw_reset_wifi_aql_defaults 0
	[ "$accel_en" = "0" ] && return 0

	if [ -z "$root_prefix" ] && [ ! -d /sys/kernel/debug/ieee80211 ]; then
		mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
	fi

	mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' "${root_prefix}/proc/meminfo" 2>/dev/null || true)"
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=524288 ;; esac
	[ "$mem_kb" -gt 0 ] && [ "$mem_kb" -lt 300000 ] && low_ram=1

	for phy_d in "${root_prefix}/sys/kernel/debug/ieee80211"/phy*; do
		[ -d "$phy_d" ] || continue
		phy_name="${phy_d##*/}"
		radio_idx="${phy_name#phy}"
		matched_radios=""
		has_high_band=0
		max_width=0

		phy_dev_real=""
		if [ -L "${root_prefix}/sys/class/ieee80211/${phy_name}/device" ]; then
			phy_dev_real="$(readlink -f "${root_prefix}/sys/class/ieee80211/${phy_name}/device" 2>/dev/null || readlink "${root_prefix}/sys/class/ieee80211/${phy_name}/device" 2>/dev/null || true)"
		fi

		for r_sec in $(_ark_hw_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
			r_dis="$(_ark_hw_uci get "wireless.${r_sec}.disabled" || echo '0')"
			[ "$r_dis" = "1" ] && continue
			r_path="$(_ark_hw_uci get "wireless.${r_sec}.path" || true)"
			if [ -n "$phy_dev_real" ] && [ -n "$r_path" ]; then
				case "$phy_dev_real" in
					*"${r_path%%+*}"*)
						# Distinguish single-wiphy vs split-wiphy "+N" suffix when multiple radios share one base path
						case "$r_path" in
							*+*)
								[ "${r_path##*+}" = "$radio_idx" ] || [ "$r_sec" = "radio${radio_idx}" ] || continue
								;;
							*)
								if [ "$radio_idx" != "0" ] && [ -n "$(_ark_hw_uci get "wireless.radio${radio_idx}.path" || true)" ]; then
									[ "$r_sec" = "radio${radio_idx}" ] || continue
								fi
								;;
						esac
						matched_radios="$matched_radios $r_sec"
						;;
				esac
			elif [ "$r_sec" = "radio${radio_idx}" ]; then
				matched_radios="$matched_radios $r_sec"
			fi
		done
		if [ -z "$matched_radios" ] && [ -n "$(_ark_hw_uci get "wireless.radio${radio_idx}" || true)" ]; then
			[ "$(_ark_hw_uci get "wireless.radio${radio_idx}.disabled" || echo '0')" != "1" ] && matched_radios="radio${radio_idx}"
		fi

		for r_sec in $matched_radios; do
			r_band="$(_ark_hw_uci get "wireless.${r_sec}.band" || true)"
			case "$r_band" in
				5g|6g|5G|6G) has_high_band=1 ;;
			esac
			r_ht="$(_ark_hw_uci get "wireless.${r_sec}.htmode" || true)"
			r_w="$(_ark_hw_htmode_to_width "$r_ht")"
			[ "$r_w" -gt "$max_width" ] 2>/dev/null && max_width="$r_w"
		done

		if { [ -z "$root_prefix" ] || [ "${ARK_HW_TEST_IW:-0}" = "1" ]; } && command -v iw >/dev/null 2>&1; then
			if [ "$has_high_band" -eq 0 ] && [ -z "$matched_radios" ]; then
				if iw phy "$phy_name" info 2>/dev/null | grep -qE "Band [24]:|5[1-8][0-9]{2}\.0 MHz|59[0-9]{2}\.0 MHz|6[0-9]{3}\.0 MHz"; then
					has_high_band=1
				fi
			fi
			iw_w="$(iw dev 2>/dev/null | awk -v p="phy#${radio_idx}" '
				/^phy#/ { in_phy = ($1 == p); next }
				in_phy && /width:/ {
					for (i = 1; i <= NF; i++) {
						if ($i == "width:") {
							w = $(i + 1) + 0
							if (w > maxw) maxw = w
						}
					}
				}
				END { print maxw + 0 }
			')"
			case "$iw_w" in ''|*[!0-9]*) iw_w=0 ;; esac
			# F0-P1-04: Nunca rebaixar max_width declarado no UCI (ex: HE160/EHT160/EHT320) para 20 MHz durante DFS CAC
			[ "$iw_w" -gt "$max_width" ] && max_width="$iw_w"
		fi

		if [ "$max_width" -le 0 ] 2>/dev/null; then
			if [ "$has_high_band" -eq 1 ]; then
				max_width=80
			else
				max_width=20
			fi
		fi

		[ -w "$phy_d/aql_enable" ] && echo 1 > "$phy_d/aql_enable" 2>/dev/null || true
		[ -w "$phy_d/airtime_flags" ] && echo 3 > "$phy_d/airtime_flags" 2>/dev/null || true
		[ -w "$phy_d/mt76/implicit_txbf" ] && echo 1 > "$phy_d/mt76/implicit_txbf" 2>/dev/null || true

		aql_supported=1
		if [ -z "$root_prefix" ] && command -v iw >/dev/null 2>&1; then
			iw phy "$phy_name" info 2>/dev/null | grep -qi '\[ AQL \]' || aql_supported=0
		fi

		case "$max_width" in
			320)
				thr=4200
				vo_lim="1000 2000"
				vi_lim="1500 3000"
				be_lim="2000 3500"
				bk_lim="1000 2500"
				fql=8192; fqm=33554432; fqq=1200
				[ "$low_ram" -eq 1 ] && { fql=4096; fqm=16777216; }
				;;
			160)
				thr=3000
				vo_lim="1000 2000"
				vi_lim="1500 2500"
				be_lim="1500 2500"
				bk_lim="1000 2000"
				fql=8192; fqm=33554432; fqq=1200
				[ "$low_ram" -eq 1 ] && { fql=4096; fqm=16777216; }
				;;
			80)
				thr=3000
				vo_lim="1000 2000"
				vi_lim="1500 2500"
				be_lim="1500 2500"
				bk_lim="1000 2000"
				fql=4096; fqm=25165824; fqq=300
				[ "$low_ram" -eq 1 ] && { fql=2048; fqm=8388608; }
				;;
			40)
				thr=3600
				[ "$mode" = "restore" ] && thr=4500
				vo_lim="1000 2000"
				vi_lim="1500 2500"
				be_lim="1500 3000"
				bk_lim="1000 2500"
				fql=4096; fqm=16777216; fqq=300
				[ "$low_ram" -eq 1 ] && { fql=2048; fqm=8388608; }
				;;
			*)
				thr=6000
				[ "$mode" = "restore" ] && thr=7200
				vo_lim="1500 3000"
				vi_lim="2000 3500"
				be_lim="2500 5000"
				bk_lim="1500 3000"
				fql=2048; fqm=8388608; fqq=300
				[ "$low_ram" -eq 1 ] && { fql=1024; fqm=4194304; }
				;;
		esac

		if [ "$aql_supported" -eq 1 ]; then
			[ -w "$phy_d/aql_threshold" ] && echo "$thr" > "$phy_d/aql_threshold" 2>/dev/null || true
			if [ -w "$phy_d/aql_txq_limit" ]; then
				echo "0 $vo_lim" > "$phy_d/aql_txq_limit" 2>/dev/null || true
				echo "1 $vi_lim" > "$phy_d/aql_txq_limit" 2>/dev/null || true
				echo "2 $be_lim" > "$phy_d/aql_txq_limit" 2>/dev/null || true
				echo "3 $bk_lim" > "$phy_d/aql_txq_limit" 2>/dev/null || true
			fi
		fi
		if [ -w "$phy_d/aqm" ]; then
			echo "fq_limit $fql" > "$phy_d/aqm" 2>/dev/null || true
			echo "fq_memory_limit $fqm" > "$phy_d/aqm" 2>/dev/null || true
			echo "fq_quantum $fqq" > "$phy_d/aqm" 2>/dev/null || true
		fi

		# Clear legacy forced RTS=512 on 2.4 GHz when user did not configure explicit rts/rts_threshold
		if [ "$has_high_band" -eq 0 ] && [ -z "$root_prefix" ] && command -v iw >/dev/null 2>&1; then
			cur_rts="$(_ark_hw_uci get "wireless.radio${radio_idx}.rts" || _ark_hw_uci get "wireless.radio${radio_idx}.rts_threshold" || true)"
			if [ -z "$cur_rts" ] && iw phy "$phy_name" info 2>/dev/null | grep -q "RTS threshold: 512"; then
				iw phy "$phy_name" set rts off >/dev/null 2>&1 || true
			fi
		fi
	done
	return 0
}
