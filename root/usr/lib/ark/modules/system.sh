#!/bin/sh
# /usr/lib/ark/modules/system.sh - System Performance, Sysctl, DMZ, LEDs & Hardware Module
# Compatible with BusyBox /bin/ash, OpenWrt 19.07 to 25.12

[ -z "${_ARK_SYSTEM_SH_LOADED:-}" ] || return 0
_ARK_SYSTEM_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
. "${ARK_LIB_DIR}/common.sh"
. "${ARK_LIB_DIR}/logging.sh"
. "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/led.sh" ] && . "${ARK_LIB_DIR}/led.sh"

[ -f "${ARK_LIB_DIR}/modules/system_hardware_leds.sh" ] && . "${ARK_LIB_DIR}/modules/system_hardware_leds.sh"

system_perf_status_json() {
	local perf_cache="${ARK_ROOT}/tmp/ark-perf-cache.json"
	local perf_ts="${ARK_ROOT}/tmp/ark-perf-cache.ts"
	local now cache_time

	now="$(date +%s 2>/dev/null || echo 0)"
	if [ -s "$perf_cache" ] && [ -f "$perf_ts" ]; then
		cache_time="$(head -n 1 "$perf_ts" 2>/dev/null || echo 0)"
		case "$cache_time" in ''|*[!0-9]*) cache_time=0 ;; esac
		if [ "$now" -gt 0 ] && [ "$cache_time" -gt 0 ] && [ "$now" -ge "$cache_time" ] && [ $((now - cache_time)) -lt 30 ]; then
			local cc="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
			local ma="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
			sed -e "s/\"conntrack_count\":[0-9]*/\"conntrack_count\":$cc/" -e "s/\"mem_avail_kb\":[0-9]*/\"mem_avail_kb\":$ma/" "$perf_cache"
			return 0
		fi
	fi

	system_perf_status_raw > "$perf_cache.$$.tmp"
	mv -f "$perf_cache.$$.tmp" "$perf_cache"
	printf '%s\n' "$now" > "$perf_ts.$$.tmp"
	mv -f "$perf_ts.$$.tmp" "$perf_ts"
	cat "$perf_cache"
}

_ark_sys_speedify_cli() {
	local p
	if ! command -v speedify_cli_path >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/speedify.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/modules/speedify.sh"
	fi
	if command -v speedify_cli_path >/dev/null 2>&1; then
		speedify_cli_path 2>/dev/null || true
		return 0
	fi
	p="$(command -v speedify_cli 2>/dev/null || true)"
	[ -n "$p" ] && [ -x "$p" ] && printf '%s' "$p"
	return 0
}

system_perf_status_raw() {
	local conntrack_recycle ram_autopurge speedify_encryption speedify_installed speedify_cli_bin speedify_log_cap nlbwmon_lite irq_installed irq_active conntrack_count conntrack_max mem_total_kb
	local mem_avail_kb dns_allservers saved_allservers saved_servers clean_saved s clean_s dns_servers raw_servers clean_servers blocker_name dns_blocker_active
	local root_df root_total_kb root_used_kb root_avail_kb wifi_supplicant_disable ram_trim_interval igmp_snooping
	conntrack_recycle=false
	[ "$(uci -q get equipe_perf.settings.conntrack_recycle || printf 0)" = 1 ] && conntrack_recycle=true

	ram_autopurge=false
	[ "$(uci -q get equipe_perf.settings.ram_autopurge || printf 0)" = 1 ] && ram_autopurge=true

	speedify_encryption=true
	[ "$(uci -q get equipe_perf.settings.speedify_encryption || printf 1)" = 0 ] && speedify_encryption=false

	speedify_installed=false
	speedify_cli_bin="$(_ark_sys_speedify_cli)"
	[ -n "$speedify_cli_bin" ] && speedify_installed=true

	speedify_log_cap=false
	[ "$(uci -q get equipe_perf.settings.speedify_log_cap || printf 0)" = 1 ] && speedify_log_cap=true

	nlbwmon_lite=false
	[ "$(uci -q get equipe_perf.settings.nlbwmon_lite || printf 0)" = 1 ] && nlbwmon_lite=true

	irq_installed=false; irq_active=false
	[ -x /etc/init.d/irqbalance ] && irq_installed=true
	[ "$irq_installed" = true ] && { pidof irqbalance >/dev/null 2>&1 || { [ -x /etc/init.d/irqbalance ] && /etc/init.d/irqbalance enabled >/dev/null 2>&1; }; } && irq_active=true

	conntrack_count="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
	conntrack_max="$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo 0)"

	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_avail_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"

	dns_allservers=false
	saved_allservers="$(uci -q get equipe_perf.settings.dns_allservers || true)"
	if [ -n "$saved_allservers" ]; then
		case "$saved_allservers" in 1|true) dns_allservers=true ;; *) dns_allservers=false ;; esac
	else
		[ "$(uci -q get dhcp.@dnsmasq[0].allservers)" = 1 ] && dns_allservers=true
	fi

	saved_servers="$(uci -q get equipe_perf.settings.dns_servers || true)"
	clean_saved=""
	for s in $saved_servers; do
		s="$(printf '%s' "$s" | tr -d '\r\n\t ')"
		[ -n "$s" ] || continue
		case "$s" in
			/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
		esac
		clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
		valid_ip "$clean_s" || continue
		clean_saved="${clean_saved:+$clean_saved }$s"
	done
	if [ -n "$clean_saved" ]; then
		dns_servers="$clean_saved"
	else
		raw_servers="$(uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | tr '\r\n\t' '   ' | sed 's/  */ /g; s/ $//' || true)"
		clean_servers=""
		for s in $raw_servers; do
			s="$(printf '%s' "$s" | tr -d '\r\n\t ')"
			[ -n "$s" ] || continue
			case "$s" in
				/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
			esac
			clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
			valid_ip "$clean_s" || continue
			clean_servers="${clean_servers:+$clean_servers }$s"
		done
		dns_servers="${clean_servers:-1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4}"
	fi

	blocker_name="$(detect_dns_blocker 2>/dev/null || true)"
	dns_blocker_active=false
	[ -n "$blocker_name" ] && dns_blocker_active=true

	root_df="$(df -k / 2>/dev/null | awk 'NR==2{print $2,$3,$4}')"
	root_total_kb="$(printf '%s' "$root_df" | awk '{print $1}')"
	root_used_kb="$(printf '%s' "$root_df" | awk '{print $2}')"
	root_avail_kb="$(printf '%s' "$root_df" | awk '{print $3}')"
	[ -n "$root_total_kb" ] || root_total_kb=0
	[ -n "$root_used_kb" ] || root_used_kb=0
	[ -n "$root_avail_kb" ] || root_avail_kb=0

	wifi_supplicant_disable=false
	[ "$(uci -q get wireless.globals.supplicant || printf 1)" = 0 ] && wifi_supplicant_disable=true

	# SYS-16: ram_trim_interval via cron foi descontinuado (evita thrashing em SquashFS/OverlayFS); reportar sempre 0
	ram_trim_interval="0"

	igmp_snooping=false
	[ "$(uci -q get network.lan.igmp_snooping || printf 0)" = 1 ] && igmp_snooping=true
	[ -f /sys/class/net/br-lan/bridge/multicast_snooping ] && [ "$(cat /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null)" = 1 ] && igmp_snooping=true

	printf '{"conntrack_recycle":%s,"ram_autopurge":%s,"speedify_encryption":%s,"speedify_installed":%s,"speedify_log_cap":%s,"nlbwmon_lite":%s,"irqbalance_installed":%s,"irqbalance_active":%s,"conntrack_count":%s,"conntrack_max":%s,"mem_total_kb":%s,"mem_avail_kb":%s,"root_total_kb":%s,"root_used_kb":%s,"root_avail_kb":%s,"dns_allservers":%s,"dns_servers":"%s","dns_blocker_active":%s,"dns_blocker_name":"%s","wifi_supplicant_disable":%s,"ram_trim_interval":"%s","igmp_snooping":%s}\n' \
		"$conntrack_recycle" "$ram_autopurge" "$speedify_encryption" "$speedify_installed" "$speedify_log_cap" "$nlbwmon_lite" "$irq_installed" "$irq_active" "$conntrack_count" "$conntrack_max" "$mem_total_kb" "$mem_avail_kb" "$root_total_kb" "$root_used_kb" "$root_avail_kb" "$dns_allservers" "$(json_escape "$dns_servers")" "$dns_blocker_active" "$(json_escape "$blocker_name")" "$wifi_supplicant_disable" "$(json_escape "$ram_trim_interval")" "$igmp_snooping"
}

dmz_status_json() {
	local enabled dest_ip mac device_name src_zone cur_dest cur_enabled saved_enabled saved_ip saved_mac saved_name sec_name
	local host
	enabled=false
	dest_ip=""
	mac=""
	device_name=""
	src_zone="$(uci -q get firewall.ark_dmz.src 2>/dev/null || echo wan)"
	[ -n "$src_zone" ] || src_zone="wan"

	cur_dest="$(uci -q get firewall.ark_dmz.dest_ip || true)"
	cur_enabled="$(uci -q get firewall.ark_dmz.enabled || printf 1)"

	if [ -n "$cur_dest" ] && [ "$cur_enabled" != "0" ]; then
		enabled=true
		dest_ip="$cur_dest"
	fi

	saved_enabled="$(uci -q get equipe_dashboard.dmz.enabled || printf 0)"
	saved_ip="$(uci -q get equipe_dashboard.dmz.dest_ip || true)"
	saved_mac="$(uci -q get equipe_dashboard.dmz.mac || true)"
	saved_name="$(uci -q get equipe_dashboard.dmz.name || true)"

	if [ "$saved_enabled" = 1 ] && [ -n "$saved_ip" ]; then
		dest_ip="$saved_ip"
		[ -n "$saved_mac" ] && mac="$saved_mac"
		[ -n "$saved_name" ] && device_name="$saved_name"
	fi

	if [ -n "$dest_ip" ]; then
		if [ -z "$mac" ]; then
			if [ -f /tmp/dhcp.leases ]; then
				mac="$(awk -v ip="$dest_ip" '$3==ip {print toupper($2); exit}' /tmp/dhcp.leases)"
			fi
			if [ -z "$mac" ]; then
				mac="$(ip neigh show 2>/dev/null | awk -v ip="$dest_ip" '$1==ip {print toupper($5); exit}')"
			fi
		fi
		if [ -n "$mac" ] && [ -z "$device_name" ]; then
			sec_name="device_$(printf '%s' "$mac" | tr -d ':')"
			device_name="$(uci -q get "equipe_devices.$sec_name.name" || true)"
			if [ -z "$device_name" ]; then
				host="$(find_dhcp_host "$mac")"
				[ -n "$host" ] && device_name="$(uci -q get "dhcp.$host.name" || true)"
			fi
		fi
	fi

	printf '{"enabled":%s,"dest_ip":"%s","mac":"%s","name":"%s","src_zone":"%s"}\n' \
		"$enabled" "$(json_escape "$dest_ip")" "$(json_escape "$mac")" "$(json_escape "$device_name")" "$(json_escape "$src_zone")"
}

dmz_set() {
	local enable ip mac name wan_src suffix sec_name host clean_host_name cur_host_ip existing_ip_mac
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "DMZ indisponível em modo AP/HUB." >&2
		return 3
	fi
	enable="${1:-0}"
	ip="$(printf '%s' "${2:-}" | tr -d ' ,;\t\r\n')"
	mac="$(printf '%s' "${3:-}" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"
	name="${4:-}"
	wan_src="${5:-wan}"

	case "$enable" in
		1|true|on)
			valid_ipv4 "$ip" || { echo "Endereço IPv4 inválido para DMZ" >&2; return 2; }
			same_managed_subnet "$ip" || { echo "O IP do DMZ deve pertencer à mesma rede local (LAN) do roteador" >&2; return 2; }
			# L5B-P1-102: Allowlist estrita para nome de zona UCI em firewall.ark_dmz.src
			case "$wan_src" in
				''|*[!a-zA-Z0-9_]*)
					echo "Zona WAN inválida para DMZ" >&2
					return 2
					;;
			esac
			if [ "${#wan_src}" -gt 32 ]; then
				echo "Zona WAN inválida para DMZ" >&2
				return 2
			fi

			if [ -n "$mac" ]; then
				valid_mac "$mac" || { echo "Endereço MAC inválido" >&2; return 2; }
				# WAN-04 / SYS-23: nunca sobrescrever reserva DHCP estatica de outro dispositivo ou de IP divergente
				existing_ip_mac=""
				if [ -f /tmp/dhcp.leases ]; then
					existing_ip_mac="$(awk -v tip="$ip" '$3==tip {print toupper($2); exit}' /tmp/dhcp.leases 2>/dev/null || true)"
				fi
				if [ -z "$existing_ip_mac" ]; then
					existing_ip_mac="$(ip neigh show 2>/dev/null | awk -v tip="$ip" '$1==tip && $5 ~ /:/ {print toupper($5); exit}' || true)"
				fi
				host="$(find_dhcp_host "$mac")"
				cur_host_ip=""
				[ -n "$host" ] && cur_host_ip="$(uci -q get "dhcp.$host.ip" 2>/dev/null || true)"
				if [ -n "$existing_ip_mac" ] && [ "$existing_ip_mac" != "$mac" ]; then
					mac=""
					name=""
				elif [ -n "$cur_host_ip" ] && [ "$cur_host_ip" != "$ip" ]; then
					mac=""
					name=""
				else
					suffix="$(device_suffix "$mac")"
					sec_name="device_$(printf '%s' "$mac" | tr -d ':')"
					[ -n "$host" ] || host="ark_$suffix"
					clean_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
					[ -n "$clean_host_name" ] || clean_host_name="ark-$suffix"

					uci -q set "dhcp.$host=host"
					uci -q set "dhcp.$host.name=$clean_host_name"
					uci -q set "dhcp.$host.mac=$mac"
					uci -q set "dhcp.$host.ip=$ip"
					uci commit dhcp
					/etc/init.d/dnsmasq reload >/dev/null 2>&1 || true

					uci -q set "equipe_devices.$sec_name=device"
					[ -n "$name" ] && uci -q set "equipe_devices.$sec_name.name=$name"
					uci -q set "equipe_devices.$sec_name.mac=$mac"
					uci commit equipe_devices
				fi
			fi

			uci -q set firewall.ark_dmz=redirect
			uci -q set firewall.ark_dmz.name='ARK_DMZ'
			uci -q set "firewall.ark_dmz.src=$wan_src"
			uci -q set firewall.ark_dmz.dest='lan'
			uci -q set firewall.ark_dmz.proto='all'
			uci -q set "firewall.ark_dmz.dest_ip=$ip"
			uci -q set firewall.ark_dmz.target='DNAT'
			uci -q set firewall.ark_dmz.enabled='1'
			uci commit firewall

			uci -q set equipe_dashboard.dmz=dmz
			uci -q set equipe_dashboard.dmz.enabled='1'
			uci -q set "equipe_dashboard.dmz.dest_ip=$ip"
			if [ -n "$mac" ]; then
				uci -q set "equipe_dashboard.dmz.mac=$mac"
			else
				uci -q delete equipe_dashboard.dmz.mac 2>/dev/null || true
			fi
			if [ -n "$name" ]; then
				uci -q set "equipe_dashboard.dmz.name=$name"
			else
				uci -q delete equipe_dashboard.dmz.name 2>/dev/null || true
			fi
			uci commit equipe_dashboard

			if is_fw4; then
				ark_fw4_reload_preserving_upnp
			else
				/etc/init.d/firewall reload >/dev/null 2>&1 || true
			fi
			echo ok
			;;
		*)
			uci -q delete firewall.ark_dmz
			uci commit firewall
			if [ -f /etc/config/equipe_dashboard ]; then
				uci -q set equipe_dashboard.dmz=dmz
				uci -q set equipe_dashboard.dmz.enabled='0'
				uci commit equipe_dashboard
			fi
			if is_fw4; then
				ark_fw4_reload_preserving_upnp
			else
				/etc/init.d/firewall reload >/dev/null 2>&1 || true
			fi
			echo ok
			;;
	esac
}

upnp_status_json() {
	local upnp_enabled upnp_running upnp_pid upnp_installed enable_upnp enable_natpmp secure_mode use_stun stun_host stun_port clean_interval listen_port fw_eng lease_file leases_json first_lease
	local igdv1 ipv6_disable ipv6_pinholes
	local line proto ext_port int_addr int_port expires desc mac sec_name dev_name host
	local sqm_down sqm_up auto_down_mbps auto_up_mbps phy_spd raw_down_kbs raw_up_kbs down_mbps up_mbps down_kbs up_kbs

	upnp_enabled="$(uci -q get upnpd.config.enabled || printf 0)"
	enable_upnp="$(uci -q get upnpd.config.enable_upnp || printf 1)"
	enable_natpmp="$(uci -q get upnpd.config.enable_natpmp || printf 1)"
	secure_mode="$(uci -q get upnpd.config.secure_mode || printf 1)"
	use_stun="$(uci -q get upnpd.config.use_stun || printf 1)"
	igdv1="$(uci -q get upnpd.config.igdv1 || printf 0)"
	ipv6_disable="$(uci -q get upnpd.config.ipv6_disable || printf 0)"
	ipv6_pinholes=1
	[ "$ipv6_disable" = "1" ] && ipv6_pinholes=0
	stun_host="$(uci -q get upnpd.config.stun_host || printf 'stun.cloudflare.com')"
	[ -n "$stun_host" ] || stun_host="stun.cloudflare.com"
	stun_port="$(uci -q get upnpd.config.stun_port || printf 3478)"
	case "$stun_port" in ''|*[!0-9]*) stun_port=3478 ;; esac
	clean_interval="$(uci -q get upnpd.config.clean_ruleset_interval || printf 600)"
	case "$clean_interval" in ''|*[!0-9]*) clean_interval=600 ;; esac
	listen_port="$(uci -q get upnpd.config.port || printf 5000)"
	case "$listen_port" in ''|*[!0-9]*) listen_port=5000 ;; esac

	auto_down_mbps=1000
	auto_up_mbps=500
	for phy_spd in /sys/class/net/eth1/speed /sys/class/net/wan/speed /sys/class/net/eth0/speed; do
		if [ -r "$phy_spd" ]; then
			sqm_down="$(cat "$phy_spd" 2>/dev/null || true)"
			case "$sqm_down" in
				''|*[!0-9]*) ;;
				*)
					if [ "$sqm_down" -ge 100 ] 2>/dev/null; then
						auto_down_mbps="$sqm_down"
						auto_up_mbps="$sqm_down"
						break
					fi
					;;
			esac
		fi
	done

	sqm_down="$(uci -q get sqm.@queue[0].download || uci -q get sqm.wan_sqm.download || printf 0)"
	sqm_up="$(uci -q get sqm.@queue[0].upload || uci -q get sqm.wan_sqm.upload || printf 0)"
	case "$sqm_down" in ''|*[!0-9]*) sqm_down=0 ;; esac
	case "$sqm_up" in ''|*[!0-9]*) sqm_up=0 ;; esac
	if [ "$sqm_up" -ge 1000 ] 2>/dev/null; then
		auto_up_mbps=$(( (sqm_up + 500) / 1000 ))
		if [ "$sqm_down" -ge 1000 ] 2>/dev/null; then
			auto_down_mbps=$(( (sqm_down + 500) / 1000 ))
		else
			auto_down_mbps="$auto_up_mbps"
		fi
	elif [ "$sqm_down" -ge 1000 ] 2>/dev/null; then
		auto_down_mbps=$(( (sqm_down + 500) / 1000 ))
	fi

	raw_down_kbs="$(uci -q get upnpd.config.download || true)"
	raw_up_kbs="$(uci -q get upnpd.config.upload || true)"
	case "$raw_down_kbs" in ''|*[!0-9]*) raw_down_kbs=0 ;; esac
	case "$raw_up_kbs" in ''|*[!0-9]*) raw_up_kbs=0 ;; esac

	if [ "$raw_down_kbs" -le 0 ] || { [ "$raw_down_kbs" = 1024 ] && [ "$raw_up_kbs" = 512 ]; }; then
		down_mbps="$auto_down_mbps"
		up_mbps="$auto_up_mbps"
		down_kbs=$(( down_mbps * 128 ))
		up_kbs=$(( up_mbps * 128 ))
	else
		down_kbs="$raw_down_kbs"
		up_kbs="$raw_up_kbs"
		[ "$up_kbs" -gt 0 ] || up_kbs=$(( auto_up_mbps * 128 ))
		down_mbps=$(( (down_kbs + 64) / 128 ))
		up_mbps=$(( (up_kbs + 64) / 128 ))
		[ "$down_mbps" -ge 1 ] || down_mbps=1
		[ "$up_mbps" -ge 1 ] || up_mbps=1
	fi

	upnp_running=0
	upnp_pid="$(pidof miniupnpd 2>/dev/null | awk '{print $1}')"
	[ -n "$upnp_pid" ] && upnp_running=1

	upnp_installed=0
	if [ -z "${ARK_ROOT:-}" ]; then
		if [ -x /etc/init.d/miniupnpd ] || command -v miniupnpd >/dev/null 2>&1; then
			upnp_installed=1
		fi
	elif [ -x "${ARK_ROOT}/etc/init.d/miniupnpd" ] || [ -f "${ARK_ROOT}/etc/config/upnpd" ]; then
		upnp_installed=1
	fi

	fw_eng="fw4"
	if command -v ark_firewall_engine >/dev/null 2>&1; then
		fw_eng="$(ark_firewall_engine)"
	fi

	lease_file="$(uci -q get upnpd.config.upnp_lease_file || printf '/var/run/miniupnpd.leases')"
	[ -f "$lease_file" ] || lease_file="/var/run/miniupnpd.leases"
	[ -f "$lease_file" ] || lease_file="/tmp/upnp.leases"

	leases_json="["
	first_lease=1
	if [ -f "$lease_file" ]; then
		line="$(awk -F: 'NF>=4 { k=toupper($1) ":" $2; if (!(k in idx)) { keys[++n]=k; idx[k]=n } lines[k]=$0 } END { for (i=1; i<=n; i++) print lines[keys[i]] }' "$lease_file" 2>/dev/null || true)"
		if [ -n "$line" ]; then
			while IFS=':' read -r proto ext_port int_addr int_port expires desc; do
				[ -n "$proto" ] && [ -n "$ext_port" ] && [ -n "$int_addr" ] || continue
				case "$ext_port" in ''|*[!0-9]*) continue ;; esac
				case "$int_port" in ''|*[!0-9]*) int_port="$ext_port" ;; esac
				case "$expires" in ''|*[!0-9]*) expires=0 ;; esac
				dev_name=""
				mac=""
				if [ -f /tmp/dhcp.leases ]; then
					mac="$(awk -v ip="$int_addr" '$3==ip {print toupper($2); exit}' /tmp/dhcp.leases)"
					dev_name="$(awk -v ip="$int_addr" '$3==ip && $4 != "*" {print $4; exit}' /tmp/dhcp.leases)"
				fi
				if [ -n "$mac" ]; then
					sec_name="device_$(printf '%s' "$mac" | tr -d ':')"
					host="$(uci -q get "equipe_devices.$sec_name.name" || true)"
					[ -n "$host" ] && dev_name="$host"
				fi
				[ "$first_lease" = 1 ] || leases_json="${leases_json},"
				first_lease=0
				leases_json="${leases_json}{\"proto\":\"$(json_escape "$proto")\",\"ext_port\":${ext_port},\"int_addr\":\"$(json_escape "$int_addr")\",\"int_port\":${int_port},\"hostname\":\"$(json_escape "$dev_name")\",\"desc\":\"$(json_escape "$desc")\",\"expires\":${expires}}"
			done <<EOF
$line
EOF
		fi
	fi
	leases_json="${leases_json}]"

	printf '{"enabled":%s,"running":%s,"installed":%s,"pid":"%s","enable_upnp":%s,"enable_natpmp":%s,"secure_mode":%s,"use_stun":%s,"igdv1":%s,"ipv6_pinholes":%s,"stun_host":"%s","stun_port":%s,"clean_ruleset_interval":%s,"port":%s,"download_mbps":%s,"upload_mbps":%s,"download_kbs":%s,"upload_kbs":%s,"auto_down_mbps":%s,"auto_up_mbps":%s,"fw_engine":"%s","leases":%s}\n' \
		"$([ "$upnp_enabled" = 1 ] && printf true || printf false)" \
		"$([ "$upnp_running" = 1 ] && printf true || printf false)" \
		"$([ "$upnp_installed" = 1 ] && printf true || printf false)" \
		"$(json_escape "$upnp_pid")" \
		"$([ "$enable_upnp" = 0 ] && printf false || printf true)" \
		"$([ "$enable_natpmp" = 0 ] && printf false || printf true)" \
		"$([ "$secure_mode" = 0 ] && printf false || printf true)" \
		"$([ "$use_stun" = 0 ] && printf false || printf true)" \
		"$([ "$igdv1" = 1 ] && printf true || printf false)" \
		"$([ "$ipv6_pinholes" = 1 ] && printf true || printf false)" \
		"$(json_escape "$stun_host")" \
		"$stun_port" \
		"$clean_interval" \
		"$listen_port" \
		"$down_mbps" \
		"$up_mbps" \
		"$down_kbs" \
		"$up_kbs" \
		"$auto_down_mbps" \
		"$auto_up_mbps" \
		"$(json_escape "$fw_eng")" \
		"$leases_json"
}

_ark_upnp_ensure_fw4_resync() {
	local _fw_inc_chg=0
	if is_fw4 && { [ -f "${ARK_ROOT:-}/etc/config/firewall" ] || [ -f /etc/config/firewall ]; }; then
		[ "$(uci -q get firewall.ark_upnp_resync || true)" = "include" ] || { uci -q set firewall.ark_upnp_resync='include'; _fw_inc_chg=1; }
		[ "$(uci -q get firewall.ark_upnp_resync.type || true)" = "script" ] || { uci -q set firewall.ark_upnp_resync.type='script'; _fw_inc_chg=1; }
		[ "$(uci -q get firewall.ark_upnp_resync.path || true)" = "/usr/lib/ark/fw4-upnp-resync.sh" ] || { uci -q set firewall.ark_upnp_resync.path='/usr/lib/ark/fw4-upnp-resync.sh'; _fw_inc_chg=1; }
		[ "$(uci -q get firewall.ark_upnp_resync.fw4_compatible || true)" = "1" ] || { uci -q set firewall.ark_upnp_resync.fw4_compatible='1'; _fw_inc_chg=1; }
		# F0-P1-01: Nao gravar option reload '1' sob fw4 (marcada UNSUPPORTED em fw4.uc:L3214)
		if [ -n "$(uci -q get firewall.ark_upnp_resync.reload || true)" ]; then
			uci -q delete firewall.ark_upnp_resync.reload
			_fw_inc_chg=1
		fi
		[ "$_fw_inc_chg" = "1" ] && uci -q commit firewall 2>/dev/null || true
	fi
}

_ark_upnp_set_external_iface() {
	local wan_p wan1_dis
	wan1_dis="$(uci -q get equipe_dashboard.main.wan1_disabled 2>/dev/null || echo 0)"
	wan_p="$(uci -q get network.wan.proto 2>/dev/null || echo '')"
	if [ "$wan1_dis" != "1" ] && [ -n "$wan_p" ] && [ "$wan_p" != "none" ] && [ "$wan_p" != "dhcpv6" ]; then
		uci -q set upnpd.config.external_iface='wan'
	fi
}

upnp_save() {
	local enabled enable_upnp enable_natpmp secure_mode use_stun stun_host clean_interval listen_port down_mbps up_mbps down_kbs up_kbs igdv1_arg ipv6_pinholes_arg igdv1_val ipv6_dis_val
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "UPnP indisponível em modo AP/HUB." >&2
		return 3
	fi
	enabled="${1:-0}"
	enable_upnp="${2:-1}"
	enable_natpmp="${3:-1}"
	secure_mode="${4:-1}"
	use_stun="${5:-1}"
	stun_host="$(printf '%s' "${6:-stun.cloudflare.com}" | tr -d ' ,;\t\r\n"'\''')"
	clean_interval="${7:-600}"
	listen_port="${8:-5000}"
	down_mbps="${9:-}"
	up_mbps="${10:-}"
	igdv1_arg="${11:-}"
	ipv6_pinholes_arg="${12:-}"

	case "$enabled" in 1|true|on) enabled=1 ;; *) enabled=0 ;; esac
	case "$enable_upnp" in 0|false|off) enable_upnp=0 ;; *) enable_upnp=1 ;; esac
	case "$enable_natpmp" in 0|false|off) enable_natpmp=0 ;; *) enable_natpmp=1 ;; esac
	case "$secure_mode" in 0|false|off) secure_mode=0 ;; *) secure_mode=1 ;; esac
	case "$use_stun" in 0|false|off) use_stun=0 ;; *) use_stun=1 ;; esac
	[ -n "$stun_host" ] || stun_host="stun.cloudflare.com"
	case "$clean_interval" in ''|*[!0-9]*) clean_interval=600 ;; esac
	[ "$clean_interval" -ge 30 ] 2>/dev/null || clean_interval=60
	[ "$clean_interval" -le 86400 ] 2>/dev/null || clean_interval=86400
	case "$listen_port" in ''|*[!0-9]*) listen_port=5000 ;; esac
	if [ "$listen_port" -ne 0 ] 2>/dev/null; then
		[ "$listen_port" -ge 1024 ] 2>/dev/null || listen_port=5000
		[ "$listen_port" -le 65535 ] 2>/dev/null || listen_port=5000
	fi

	if [ "$enabled" = 1 ] && [ -z "${ARK_ROOT:-}" ] && [ ! -x /etc/init.d/miniupnpd ] && ! command -v miniupnpd >/dev/null 2>&1; then
		echo "Serviço miniupnpd não instalado neste roteador. Instale UPnP na Central de Recursos." >&2
		return 3
	fi

	uci -q set upnpd.config=upnpd
	uci -q set "upnpd.config.enabled=$enabled"
	uci -q set "upnpd.config.enable_upnp=$enable_upnp"
	uci -q set "upnpd.config.enable_natpmp=$enable_natpmp"
	uci -q set "upnpd.config.secure_mode=$secure_mode"
	uci -q set "upnpd.config.use_stun=$use_stun"
	uci -q set equipe_dashboard.upnp=feature
	if [ "$use_stun" = "0" ]; then
		uci -q set equipe_dashboard.upnp.stun_user_disabled='1'
	else
		uci -q set equipe_dashboard.upnp.stun_user_disabled='0'
	fi
	uci commit equipe_dashboard 2>/dev/null || true
	if [ -n "$igdv1_arg" ]; then
		case "$igdv1_arg" in 1|true|on) igdv1_val=1 ;; *) igdv1_val=0 ;; esac
		uci -q set "upnpd.config.igdv1=$igdv1_val"
	fi
	if [ -n "$ipv6_pinholes_arg" ]; then
		case "$ipv6_pinholes_arg" in 0|false|off) ipv6_dis_val=1 ;; *) ipv6_dis_val=0 ;; esac
		uci -q set "upnpd.config.ipv6_disable=$ipv6_dis_val"
	fi
	uci -q set "upnpd.config.stun_host=$stun_host"
	uci -q set upnpd.config.stun_port='3478'
	uci -q set "upnpd.config.clean_ruleset_interval=$clean_interval"
	uci -q set "upnpd.config.port=$listen_port"
	uci -q set upnpd.config.upnp_lease_file='/var/run/miniupnpd.leases'
	_ark_upnp_set_external_iface

	case "$down_mbps" in
		''|*[!0-9]*) ;;
		*)
			if [ "$down_mbps" -ge 1 ] 2>/dev/null && [ "$down_mbps" -le 100000 ] 2>/dev/null; then
				down_kbs=$(( down_mbps * 128 ))
				uci -q set "upnpd.config.download=$down_kbs"
			fi
			;;
	esac
	case "$up_mbps" in
		''|*[!0-9]*) ;;
		*)
			if [ "$up_mbps" -ge 1 ] 2>/dev/null && [ "$up_mbps" -le 100000 ] 2>/dev/null; then
				up_kbs=$(( up_mbps * 128 ))
				uci -q set "upnpd.config.upload=$up_kbs"
			fi
			;;
	esac

	uci commit upnpd 2>/dev/null || true

	if [ "$enabled" = 1 ]; then
		ark_clear_feature_user_disabled upnp || true
		_ark_upnp_ensure_fw4_resync
		[ -x /etc/init.d/miniupnpd ] && {
			/etc/init.d/miniupnpd enable >/dev/null 2>&1 || true
			/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
		}
	else
		uci -q set equipe_dashboard.upnp=feature
		uci -q set equipe_dashboard.upnp.user_disabled='1'
		uci commit equipe_dashboard 2>/dev/null || true
		[ -x /etc/init.d/miniupnpd ] && {
			/etc/init.d/miniupnpd stop >/dev/null 2>&1 || true
			/etc/init.d/miniupnpd disable >/dev/null 2>&1 || true
		}
	fi
	echo ok
}

upnp_delete_lease() {
	local target_proto target_port lease_file tmp_file
	target_proto="$(printf '%s' "${1:-}" | tr 'a-z' 'A-Z' | tr -d ' \t\r\n')"
	target_port="$(printf '%s' "${2:-}" | tr -d ' \t\r\n')"
	case "$target_proto" in TCP|UDP) ;; *) echo "Protocolo inválido" >&2; exit 2 ;; esac
	case "$target_port" in ''|*[!0-9]*) echo "Porta inválida" >&2; exit 2 ;; esac

	for lease_file in "$(uci -q get upnpd.config.upnp_lease_file || printf '/var/run/miniupnpd.leases')" /var/run/miniupnpd.leases /tmp/upnp.leases; do
		if [ -f "$lease_file" ]; then
			tmp_file="${lease_file}.tmp.$$"
			awk -F':' -v p="$target_proto" -v port="$target_port" 'toupper($1) != p || $2 != port { print $0 }' "$lease_file" > "$tmp_file" 2>/dev/null || true
			mv -f "$tmp_file" "$lease_file" 2>/dev/null || rm -f "$tmp_file" 2>/dev/null || true
		fi
	done

	if pidof miniupnpd >/dev/null 2>&1 && [ -x /etc/init.d/miniupnpd ]; then
		/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
	fi
	echo ok
}

upnp_clear_leases() {
	local lease_file
	for lease_file in "$(uci -q get upnpd.config.upnp_lease_file || printf '/var/run/miniupnpd.leases')" /var/run/miniupnpd.leases /tmp/upnp.leases; do
		[ -f "$lease_file" ] && : > "$lease_file" 2>/dev/null || true
	done

	if is_fw4; then
		nft flush chain inet fw4 upnp_prerouting >/dev/null 2>&1 || true
		nft flush chain inet fw4 upnp_forward >/dev/null 2>&1 || true
	elif is_fw3; then
		iptables -t nat -F MINIUPNPD >/dev/null 2>&1 || true
		iptables -F MINIUPNPD >/dev/null 2>&1 || true
	fi

	if pidof miniupnpd >/dev/null 2>&1 && [ -x /etc/init.d/miniupnpd ]; then
		/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
	fi
	echo ok
}

nat_status_json() {
	local caps _k _v
	local fw_eng="fw4" kernel_fc_engine="none" kernel_fc_supported=0 kernel_fc_active=0 fw4_fc_mode=0
	local eim_persistent=0 upnp_active=0 igdv1_enabled=0 ipv6_pinholes=1 dmz_active=0 dmz_dest_ip=""
	local dmz_upnp_conflict=0 flow_offload=0 flow_offload_hw=0 offload_conflict=0
	local wan_ip="" wan_scope="none" wan_ipv6=0 local_nat_mode="STANDARD_STRICT" effective_nat_grade="NO_WAN"
	local einat_mode="off" kernel_btf=0 einat_bin=0 einat_sfo_coexist=0 ark_cone_missing=""
	local warnings_json first_w

	caps="$(ark_nat_detect_capabilities)"
	while IFS='=' read -r _k _v; do
		case "$_k" in
			FW_ENGINE) fw_eng="$_v" ;;
			KERNEL_FC_ENGINE) kernel_fc_engine="$_v" ;;
			KERNEL_FC_SUPPORTED) kernel_fc_supported="$_v" ;;
			KERNEL_FC_ACTIVE) kernel_fc_active="$_v" ;;
			FW4_FC_MODE) fw4_fc_mode="$_v" ;;
			EIM_PERSISTENT_ACTIVE) eim_persistent="$_v" ;;
			UPNP_ACTIVE) upnp_active="$_v" ;;
			IGDV1_ENABLED) igdv1_enabled="$_v" ;;
			IPV6_PINHOLES) ipv6_pinholes="$_v" ;;
			DMZ_ACTIVE) dmz_active="$_v" ;;
			DMZ_DEST_IP) dmz_dest_ip="$_v" ;;
			DMZ_UPNP_CONFLICT) dmz_upnp_conflict="$_v" ;;
			FLOW_OFFLOAD) flow_offload="$_v" ;;
			FLOW_OFFLOAD_HW) flow_offload_hw="$_v" ;;
			OFFLOAD_CONFLICT) offload_conflict="$_v" ;;
			WAN_IP) wan_ip="$_v" ;;
			WAN_SCOPE) wan_scope="$_v" ;;
			WAN_IPV6) wan_ipv6="$_v" ;;
			LOCAL_NAT_MODE) local_nat_mode="$_v" ;;
			EFFECTIVE_NAT_GRADE) effective_nat_grade="$_v" ;;
			EINAT_MODE) einat_mode="$_v" ;;
			KERNEL_BTF) kernel_btf="$_v" ;;
			EINAT_BIN) einat_bin="$_v" ;;
			EINAT_SFO_COEXIST) einat_sfo_coexist="$_v" ;;
			ARK_CONE_MISSING) ark_cone_missing="$_v" ;;
		esac
	done <<EOF
$caps
EOF

	warnings_json="["
	first_w=1
	for _k in \
		"$([ "$wan_scope" = "cgnat" ] && printf 'CGNAT_UPSTREAM')" \
		"$([ "$wan_scope" = "private" ] && printf 'DOUBLE_NAT_ONT')" \
		"$([ "$dmz_upnp_conflict" = "1" ] && printf 'DMZ_UPNP_CONFLICT')" \
		"$([ "$offload_conflict" = "1" ] && printf 'OFFLOAD_FULLCONE_CONFLICT')" \
		"$([ "$kernel_fc_supported" = "0" ] && { [ -r "${ARK_ROOT:-}/sys/kernel/ark_caps" ] && printf 'ARK_KERNEL_NO_BTF' || printf 'STOCK_KERNEL_NO_FULLCONE'; })"; do
		[ -n "$_k" ] || continue
		[ "$first_w" = "1" ] || warnings_json="${warnings_json},"
		first_w=0
		warnings_json="${warnings_json}\"$(json_escape "$_k")\""
	done
	warnings_json="${warnings_json}]"

	printf '{"fw_engine":"%s","kernel_fullcone_engine":"%s","kernel_fullcone_supported":%s,"kernel_fullcone_active":%s,"fw4_fullcone_mode":%s,"eim_persistent_active":%s,"upnp_active":%s,"igdv1_enabled":%s,"ipv6_pinholes":%s,"dmz_active":%s,"dmz_dest_ip":"%s","dmz_upnp_conflict":%s,"flow_offloading":%s,"flow_offloading_hw":%s,"offload_conflict":%s,"wan_ip":"%s","wan_scope":"%s","wan_ipv6":%s,"local_nat_mode":"%s","effective_nat_grade":"%s","einat_mode":"%s","kernel_btf":%s,"einat_bin":%s,"einat_sfo_coexist":%s,"ark_cone_missing":"%s","warnings":%s}\n' \
		"$(json_escape "$fw_eng")" \
		"$(json_escape "$kernel_fc_engine")" \
		"$([ "$kernel_fc_supported" = 1 ] && printf true || printf false)" \
		"$([ "$kernel_fc_active" = 1 ] && printf true || printf false)" \
		"$fw4_fc_mode" \
		"$([ "$eim_persistent" = 1 ] && printf true || printf false)" \
		"$([ "$upnp_active" = 1 ] && printf true || printf false)" \
		"$([ "$igdv1_enabled" = 1 ] && printf true || printf false)" \
		"$([ "$ipv6_pinholes" = 1 ] && printf true || printf false)" \
		"$([ "$dmz_active" = 1 ] && printf true || printf false)" \
		"$(json_escape "$dmz_dest_ip")" \
		"$([ "$dmz_upnp_conflict" = 1 ] && printf true || printf false)" \
		"$([ "$flow_offload" = 1 ] && printf true || printf false)" \
		"$([ "$flow_offload_hw" = 1 ] && printf true || printf false)" \
		"$([ "$offload_conflict" = 1 ] && printf true || printf false)" \
		"$(json_escape "$wan_ip")" \
		"$(json_escape "$wan_scope")" \
		"$([ "$wan_ipv6" = 1 ] && printf true || printf false)" \
		"$(json_escape "$local_nat_mode")" \
		"$(json_escape "$effective_nat_grade")" \
		"$(json_escape "$einat_mode")" \
		"$([ "$kernel_btf" = 1 ] && printf true || printf false)" \
		"$([ "$einat_bin" = 1 ] && printf true || printf false)" \
		"$([ "$einat_sfo_coexist" = 1 ] && printf true || printf false)" \
		"$(json_escape "$ark_cone_missing")" \
		"$warnings_json"
}

_ark_nat_fullcone_sync_offload() {
	local fc_mode="$1" cur_fo cur_fo_hw saved_fo saved_fo_hw can_restore=1
	if [ "$fc_mode" = "1" ] || [ "$fc_mode" = "2" ]; then
		saved_fo="$(uci -q get equipe_dashboard.nat.saved_flow_offloading 2>/dev/null || true)"
		if [ -z "$saved_fo" ]; then
			cur_fo="$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || true)"
			cur_fo_hw="$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || true)"
			uci -q set "equipe_dashboard.nat.saved_flow_offloading=${cur_fo:-__unset__}"
			uci -q set "equipe_dashboard.nat.saved_flow_offloading_hw=${cur_fo_hw:-__unset__}"
		fi
		uci -q set firewall.@defaults[0].flow_offloading='0'
		uci -q set firewall.@defaults[0].flow_offloading_hw='0'
	else
		saved_fo="$(uci -q get equipe_dashboard.nat.saved_flow_offloading 2>/dev/null || true)"
		saved_fo_hw="$(uci -q get equipe_dashboard.nat.saved_flow_offloading_hw 2>/dev/null || true)"
		if [ -n "$saved_fo" ]; then
			if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
				ark_can_restore_fw4_offload || can_restore=0
			elif uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" || \
			   [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo '')" = "ipv6_only" ] || \
			   (command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan); then
				can_restore=0
			fi
			if [ "$can_restore" = "1" ]; then
				if [ "$saved_fo" = "__unset__" ]; then
					uci -q delete firewall.@defaults[0].flow_offloading >/dev/null 2>&1 || true
				else
					uci -q set "firewall.@defaults[0].flow_offloading=$saved_fo"
				fi
				if [ "$saved_fo_hw" = "__unset__" ]; then
					uci -q delete firewall.@defaults[0].flow_offloading_hw >/dev/null 2>&1 || true
				elif [ -n "$saved_fo_hw" ]; then
					uci -q set "firewall.@defaults[0].flow_offloading_hw=$saved_fo_hw"
				fi
			fi
			uci -q delete equipe_dashboard.nat.saved_flow_offloading >/dev/null 2>&1 || true
			uci -q delete equipe_dashboard.nat.saved_flow_offloading_hw >/dev/null 2>&1 || true
		fi
	fi
	uci commit firewall 2>/dev/null || true
	uci commit equipe_dashboard 2>/dev/null || true
	if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
}

nat_fullcone_set() {
	local mode="${1:-0}"
	local saved_fc cur_fc z init_einat
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "Full Cone NAT indisponível em modo AP/HUB." >&2
		exit 3
	fi
	case "$mode" in
		0|1|2) ;;
		*)
			echo "Modo Full Cone inválido: $mode (use 0, 1 ou 2)" >&2
			exit 2
			;;
	esac

	uci -q set equipe_dashboard.nat=nat

	if is_fw4; then
		if ark_has_ark_cone; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/ark-cone.sh"
			[ "$mode" = "2" ] && mode="1"
			ark_cone_apply "$mode" || exit $?
			echo ok
		elif ark_has_fw4_fullcone_support; then
			saved_fc="$(uci -q get equipe_dashboard.nat.saved_fullcone 2>/dev/null || true)"
			if [ -z "$saved_fc" ]; then
				cur_fc="$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || true)"
				saved_fc="${cur_fc:-__unset__}"
				uci -q set "equipe_dashboard.nat.saved_fullcone=$saved_fc"
			fi
			if [ "$mode" = "0" ]; then
				if [ "$saved_fc" = "__unset__" ]; then
					uci -q delete firewall.@defaults[0].fullcone >/dev/null 2>&1 || true
				else
					uci -q set firewall.@defaults[0].fullcone='0'
				fi
			else
				uci -q set "firewall.@defaults[0].fullcone=$mode"
			fi
			uci -q set "equipe_dashboard.nat.fullcone_mode=$mode"
			uci commit firewall 2>/dev/null || true
			uci commit equipe_dashboard 2>/dev/null || true
			_ark_nat_fullcone_sync_offload "$mode"
			ark_fw4_reload_preserving_upnp
			echo ok
		elif ark_has_einat_ebpf; then
			if ! command -v ark_einat_apply >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/einat.sh" ]; then
				. "${ARK_LIB_DIR:-/usr/lib/ark}/einat.sh"
			fi
			if [ -x "${ARK_ROOT:-}/usr/sbin/ark-coned" ] && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/ark-cone.sh" ]; then
				. "${ARK_LIB_DIR:-/usr/lib/ark}/ark-cone.sh"
				[ "$mode" = "2" ] && mode="1"
				ark_cone_apply "$mode" || exit $?
				echo ok
			elif command -v ark_einat_apply >/dev/null 2>&1 && { [ -x "${ARK_ROOT:-}/usr/bin/einat" ] || { [ -z "${ARK_ROOT:-}" ] && { command -v einat >/dev/null 2>&1 || [ -x /usr/bin/einat ]; }; }; }; then
				# ARK-managed einat-ebpf (TCX): Mode 1 = Hybrid UDP-Only + SFO TCP; Mode 2 = Full TCP+UDP + SFO
				if [ "$mode" != "0" ]; then
					# V-P0-4: Block einat on private WAN (Double NAT) before mutating offload state
					if [ "${ARK_EINAT_ALLOW_DOUBLE_NAT:-0}" != "1" ] && command -v ark_wan_ipv4_get >/dev/null 2>&1 && command -v ark_classify_ipv4_scope >/dev/null 2>&1; then
						local _fc_wip _fc_wsc
						_fc_wip="$(ark_wan_ipv4_get 2>/dev/null || true)"
						_fc_wsc="$(ark_classify_ipv4_scope "$_fc_wip" 2>/dev/null || echo none)"
						if [ "$_fc_wsc" = "private" ]; then
							echo "Full Cone NAT (einat-ebpf) bloqueado em Double NAT (WAN privada ${_fc_wip}): exporia a LAN a hosts da rede upstream. Coloque a ONT/modem em modo Bridge ou defina ARK_EINAT_ALLOW_DOUBLE_NAT=1." >&2
							exit 2
						fi
					fi
					# V-P0-2: Sync offload OFF before einat applies + reload fw4 so inet fw4 ft is removed cleanly
					_ark_nat_fullcone_sync_offload "$mode"
					local _einat_rc=0
					ark_einat_apply "$mode" || _einat_rc=$?
					if [ "$_einat_rc" -ne 0 ]; then
						_ark_nat_fullcone_sync_offload 0
						ark_fw4_reload_preserving_upnp
						exit "$_einat_rc"
					fi
					ark_fw4_reload_preserving_upnp
					if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
						. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
					fi
					command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
				else
					# V-P0-2 (disable): Clear einat_enabled=0 first so ark_can_restore_fw4_offload sees einat OFF,
					# then restore offload if safe and reload fw4 to apply restored flowtable.
					ark_einat_apply 0 || exit $?
					_ark_nat_fullcone_sync_offload 0
					ark_fw4_reload_preserving_upnp
				fi
				echo ok
			else
				# Fallback for external /etc/init.d/einat package
				if [ "$mode" = "2" ]; then
					echo "einat-ebpf legado suporta apenas ativar (1) ou desativar (0)." >&2
					exit 2
				fi
				if [ -f "${ARK_ROOT}/etc/config/einat" ] || [ -f /etc/config/einat ]; then
					saved_fc="$(uci -q get equipe_dashboard.nat.saved_einat_enabled 2>/dev/null || true)"
					if [ -z "$saved_fc" ]; then
						cur_fc="$(uci -q get einat.global.enabled 2>/dev/null || true)"
						saved_fc="${cur_fc:-__unset__}"
						uci -q set "equipe_dashboard.nat.saved_einat_enabled=$saved_fc"
					fi
					uci -q set einat.global=einat
					uci -q set "einat.global.enabled=$mode"
					uci commit einat 2>/dev/null || true
				fi
				uci -q set "equipe_dashboard.nat.fullcone_mode=$mode"
				uci commit equipe_dashboard 2>/dev/null || true
				_ark_nat_fullcone_sync_offload "$mode"
				ark_fw4_reload_preserving_upnp
				init_einat="/etc/init.d/einat"
				[ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/etc/init.d/einat" ] && init_einat="${ARK_ROOT}/etc/init.d/einat"
				if [ -x "$init_einat" ]; then
					if [ "$mode" = "1" ]; then
						"$init_einat" enable >/dev/null 2>&1 || true
						"$init_einat" restart >/dev/null 2>&1 || true
					else
						"$init_einat" stop >/dev/null 2>&1 || true
						"$init_einat" disable >/dev/null 2>&1 || true
					fi
				fi
				echo ok
			fi
		else
			if [ "$mode" = "0" ]; then
				if ! command -v ark_einat_clean_fw4_dropins >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/einat.sh" ]; then
					. "${ARK_LIB_DIR:-/usr/lib/ark}/einat.sh"
				fi
				command -v ark_einat_clean_fw4_dropins >/dev/null 2>&1 && ark_einat_clean_fw4_dropins
				uci -q set equipe_dashboard.nat.einat_enabled='0'
				uci -q set equipe_dashboard.nat.einat_mode='off'
				uci -q set equipe_dashboard.nat.fullcone_mode='0'
				uci commit equipe_dashboard 2>/dev/null || true
				echo ok
			else
				local _cmiss=""
				command -v ark_cone_missing_deps >/dev/null 2>&1 && _cmiss="$(ark_cone_missing_deps)"
				if [ -n "$_cmiss" ]; then
					echo "ARK Cone bloqueado — dependencias ausentes: $_cmiss" >&2
				else
					echo "Firmware OpenWrt oficial sem kmod-nft-fullcone nem einat-ebpf com BTF no kernel. Use o Kernel ARK (ark3+ com BTF) ou mantenha Cone EIM + UPnP/DMZ." >&2
				fi
				exit 2
			fi
		fi
	elif is_fw3; then
		if [ "$mode" = "2" ]; then
			echo "fw3 (iptables) suporta apenas Full Cone (1) ou Desativado (0)." >&2
			exit 2
		fi
		if [ "$mode" = "1" ] && ! ark_has_fw3_fullcone_support; then
			echo "Módulo xt_FULLCONENAT (kmod-ipt-fullconenat) não encontrado neste firmware." >&2
			exit 2
		fi
		z="$(firewall_wan_zone_section 2>/dev/null || echo '')"
		[ -n "$z" ] || { echo "Zona WAN não encontrada em /etc/config/firewall" >&2; exit 2; }
		saved_fc="$(uci -q get equipe_dashboard.nat.saved_fullcone 2>/dev/null || true)"
		if [ -z "$saved_fc" ]; then
			cur_fc="$(uci -q get "firewall.$z.fullcone" 2>/dev/null || true)"
			saved_fc="${cur_fc:-__unset__}"
			uci -q set "equipe_dashboard.nat.saved_fullcone=$saved_fc"
		fi
		if [ "$mode" = "0" ] && [ "$saved_fc" = "__unset__" ]; then
			uci -q delete "firewall.$z.fullcone" >/dev/null 2>&1 || true
		else
			uci -q set "firewall.$z.fullcone=$mode"
		fi
		uci -q set "equipe_dashboard.nat.fullcone_mode=$mode"
		uci commit firewall 2>/dev/null || true
		uci commit equipe_dashboard 2>/dev/null || true
		_ark_nat_fullcone_sync_offload "$mode"
		[ -x "${ARK_ROOT}/etc/init.d/firewall" ] && "${ARK_ROOT}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
		echo ok
	fi
}

nat_stun_probe_json() {
	local stun_host="${1:-}"
	local stun_port="${2:-3478}"
	local wan_ip wan_scope stun_out ext_ip ext_port map_beh filt_beh behind_nat log_hint

	if [ -z "$stun_host" ]; then
		stun_host="$(uci -q get upnpd.config.stun_host 2>/dev/null || printf 'stun.cloudflare.com')"
	fi
	[ -n "$stun_host" ] || stun_host="stun.cloudflare.com"

	case "$stun_host" in
		''|-*|*[!a-zA-Z0-9._-]*)
			echo "Host STUN inválido" >&2
			exit 2
			;;
	esac
	case "$stun_port" in
		''|*[!0-9]*)
			echo "Porta STUN inválida" >&2
			exit 2
			;;
	esac
	if [ "$stun_port" -lt 1 ] 2>/dev/null || [ "$stun_port" -gt 65535 ] 2>/dev/null; then
		echo "Porta STUN fora do intervalo (1-65535)" >&2
		exit 2
	fi

	wan_ip="$(ark_wan_ipv4_get)"
	wan_scope="$(ark_classify_ipv4_scope "$wan_ip")"

	if command -v stunclient >/dev/null 2>&1; then
		stun_out="$(stunclient --mode full "$stun_host" "$stun_port" 2>&1 || true)"
		ext_ip="$(printf '%s\n' "$stun_out" | awk -F': ' '/Mapped address:/ {print $2; exit}' | cut -d: -f1)"
		ext_port="$(printf '%s\n' "$stun_out" | awk -F': ' '/Mapped address:/ {print $2; exit}' | cut -d: -f2)"
		map_beh="$(printf '%s\n' "$stun_out" | awk -F': ' '/Behavior test:/ {print $2; exit}')"
		filt_beh="$(printf '%s\n' "$stun_out" | awk -F': ' '/Filtering test:/ {print $2; exit}')"
		if [ -n "$ext_ip" ]; then
			behind_nat=false
			[ -n "$wan_ip" ] && [ "$ext_ip" != "$wan_ip" ] && behind_nat=true
			printf '{"ok":true,"probe_method":"stunclient","stun_server":"%s","external_ip":"%s","external_port":%s,"mapping_behavior":"%s","filtering_behavior":"%s","behind_upstream_nat":%s,"wan_ip":"%s","wan_scope":"%s"}\n' \
				"$(json_escape "${stun_host}:${stun_port}")" \
				"$(json_escape "$ext_ip")" \
				"${ext_port:-0}" \
				"$(json_escape "${map_beh:-UNKNOWN}")" \
				"$(json_escape "${filt_beh:-UNKNOWN}")" \
				"$behind_nat" \
				"$(json_escape "$wan_ip")" \
				"$(json_escape "$wan_scope")"
			return 0
		fi
	fi

	if [ -z "${ARK_ROOT:-}" ] && command -v ucode >/dev/null 2>&1 && [ -f /usr/lib/ucode/socket.so ]; then
		ucode - "$stun_host" "$stun_port" "$wan_ip" "$wan_scope" <<'UCEOF'
import * as socket from "socket";
import * as fs from "fs";

let host = ARGV[0] || "stun.cloudflare.com";
let port = +ARGV[1] || 3478;
let wan_ip = ARGV[2] || "";
let wan_scope = ARGV[3] || "none";
let sec_host = (index(lc(host), "google") >= 0) ? "stun1.l.google.com" : "stun.l.google.com";
let sec_port = 19302;

function pack_be16(n) { return chr((n >> 8) & 0xff, n & 0xff); }
function pack_be32(n) { return chr((n >> 24) & 0xff, (n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff); }
function u16(s, o) { return (ord(s, o) << 8) | ord(s, o + 1); }

function rand_tid(seed) {
	let f = fs.open("/dev/urandom", "r");
	if (f) {
		let b = f.read(12);
		f.close();
		if (b && length(b) == 12) return b;
	}
	let out = "";
	for (let i = 0; i < 12; i++) out += chr(((i + 1) * 41 + seed) & 0xff);
	return out;
}

function probe_one(s, h, p, seed) {
	let addrs = socket.addrinfo(h, "" + p, { family: socket.AF_INET, socktype: socket.SOCK_DGRAM });
	if (!addrs || !length(addrs)) return null;
	let tid = rand_tid(seed);
	let req = pack_be16(0x0001) + pack_be16(0) + pack_be32(0x2112a442) + tid;
	if (s.send(req, 0, addrs[0].addr) == null) return null;
	let msg = null;
	for (let tries = 0; tries < 3; tries++) {
		let m = s.recv(1024);
		if (!m) return null;
		if (length(m) >= 20 && u16(m, 0) == 0x0101 && substr(m, 8, 12) == tid) {
			msg = m;
			break;
		}
	}
	if (!msg) return null;
	let mlen = u16(msg, 2);
	let pos = 20, end = min(length(msg), 20 + mlen);
	let magic = [0x21, 0x12, 0xa4, 0x42];
	let fallback = null;
	while (pos + 4 <= end) {
		let atype = u16(msg, pos), alen = u16(msg, pos + 2);
		if (alen >= 8 && (atype == 0x0020 || atype == 0x0001) && ord(msg, pos + 5) == 1) {
			let xp = u16(msg, pos + 6);
			let b0 = ord(msg, pos + 8), b1 = ord(msg, pos + 9), b2 = ord(msg, pos + 10), b3 = ord(msg, pos + 11);
			if (atype == 0x0020) {
				xp ^= 0x2112;
				b0 ^= magic[0]; b1 ^= magic[1]; b2 ^= magic[2]; b3 ^= magic[3];
				return { ip: sprintf("%d.%d.%d.%d", b0, b1, b2, b3), port: xp };
			}
			fallback = { ip: sprintf("%d.%d.%d.%d", b0, b1, b2, b3), port: xp };
		}
		pos += 4 + ((alen + 3) & ~3);
	}
	return fallback;
}

let s = socket.create(socket.AF_INET, socket.SOCK_DGRAM, 0);
if (!s) {
	printf("%.J\n", { ok: false, probe_method: "stun_ucode", stun_server: host + ":" + port, wan_ip: wan_ip, wan_scope: wan_scope, error: "Falha ao abrir socket UDP local." });
	exit(0);
}
s.setopt(socket.SOL_SOCKET, socket.SO_RCVTIMEO, { sec: 2, usec: 0 });
let r1 = probe_one(s, host, port, 17);
let r2 = probe_one(s, sec_host, sec_port, 93);
s.close();

if (!r1 && !r2) {
	printf("%.J\n", {
		ok: false,
		probe_method: "stun_ucode",
		stun_server: host + ":" + port,
		wan_ip: wan_ip,
		wan_scope: wan_scope,
		error: "Sem resposta UDP STUN (verifique conectividade WAN ou bloqueio UDP 3478)."
	});
} else {
	let pri = r1 || r2;
	let mapping = (wan_scope == "public") ? "LOCAL_OUTPUT_NOT_LAN_NAT" : ((r1 && r2) ? ((r1.port == r2.port) ? "EIM" : "EDM_SYMMETRIC") : "SINGLE_SERVER");
	let behind = (wan_ip != "" && pri.ip != "" && pri.ip != wan_ip) ? true : false;
	printf("%.J\n", {
		ok: true,
		probe_method: "stun_ucode",
		stun_server: r1 ? (host + ":" + port) : (sec_host + ":" + sec_port),
		external_ip: pri.ip,
		external_port: pri.port,
		secondary_server: r2 ? (sec_host + ":" + sec_port) : "",
		secondary_port: r2 ? r2.port : 0,
		mapping_behavior: mapping,
		filtering_behavior: "UNVERIFIED_RFC5389",
		behind_upstream_nat: behind,
		wan_ip: wan_ip,
		wan_scope: wan_scope
	});
}
UCEOF
		return 0
	fi

	if command -v python3 >/dev/null 2>&1; then
		python3 - "$stun_host" "$stun_port" "$wan_ip" "$wan_scope" <<'PYEOF'
import json
import os
import socket
import struct
import sys

host = sys.argv[1]
port = int(sys.argv[2])
wan_ip = sys.argv[3]
wan_scope = sys.argv[4]

sec_host = "stun1.l.google.com" if "google" in host.lower() else "stun.l.google.com"
sec_port = 19302
MAGIC = 0x2112A442

def parse_stun(data, tid):
    if len(data) < 20:
        return None
    mtype, mlen, magic, rtid = struct.unpack("!HHI12s", data[:20])
    if mtype != 0x0101 or magic != MAGIC or rtid != tid:
        return None
    pos = 20
    end = min(len(data), 20 + mlen)
    mapped = None
    while pos + 4 <= end:
        atype, alen = struct.unpack("!HH", data[pos:pos+4])
        val = data[pos+4:pos+4+alen]
        if len(val) >= 8 and atype in (0x0020, 0x0001):
            fam = val[1]
            if fam == 0x01:
                xport, xip = struct.unpack("!HI", val[2:8])
                if atype == 0x0020:
                    xport ^= (MAGIC >> 16)
                    xip ^= MAGIC
                ip_str = socket.inet_ntoa(struct.pack("!I", xip))
                if atype == 0x0020:
                    return (ip_str, xport)
                mapped = (ip_str, xport)
        pos += 4 + ((alen + 3) & ~3)
    return mapped

def probe_one(sock, target_host, target_port):
    addrs = socket.getaddrinfo(target_host.encode("ascii"), target_port, socket.AF_INET, socket.SOCK_DGRAM)
    if not addrs:
        return None
    dest = addrs[0][4]
    tid = os.urandom(12)
    req = struct.pack("!HHI12s", 0x0001, 0, MAGIC, tid)
    sock.sendto(req, dest)
    for _ in range(3):
        data, _ = sock.recvfrom(1024)
        parsed = parse_stun(data, tid)
        if parsed is not None:
            return parsed
    return None

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.settimeout(2.0)
try:
    res1 = None
    res2 = None
    try:
        res1 = probe_one(sock, host, port)
    except Exception:
        res1 = None
    try:
        res2 = probe_one(sock, sec_host, sec_port)
    except Exception:
        res2 = None

    if res1 is None and res2 is None:
        print(json.dumps({
            "ok": False,
            "probe_method": "stun_live",
            "stun_server": f"{host}:{port}",
            "wan_ip": wan_ip,
            "wan_scope": wan_scope,
            "error": "Sem resposta UDP STUN (verifique conectividade WAN ou bloqueio UDP 3478)."
        }))
    else:
        primary = res1 if res1 is not None else res2
        ext_ip, ext_port = primary
        sec_port_val = res2[1] if res2 is not None else 0
        if wan_scope == "public":
            mapping = "LOCAL_OUTPUT_NOT_LAN_NAT"
        elif res1 is not None and res2 is not None:
            mapping = "EIM" if res1[1] == res2[1] else "EDM_SYMMETRIC"
        else:
            mapping = "SINGLE_SERVER"
        behind = bool(wan_ip and ext_ip and ext_ip != wan_ip)
        print(json.dumps({
            "ok": True,
            "probe_method": "stun_live",
            "stun_server": f"{host}:{port}" if res1 is not None else f"{sec_host}:{sec_port}",
            "external_ip": ext_ip,
            "external_port": ext_port,
            "secondary_server": f"{sec_host}:{sec_port}" if res2 is not None else "",
            "secondary_port": sec_port_val,
            "mapping_behavior": mapping,
            "filtering_behavior": "UNVERIFIED_RFC5389",
            "behind_upstream_nat": behind,
            "wan_ip": wan_ip,
            "wan_scope": wan_scope
        }))
finally:
    sock.close()
PYEOF
		return 0
	fi

	log_hint=""
	if [ -z "${ARK_ROOT:-}" ] && command -v logread >/dev/null 2>&1; then
		log_hint="$(logread 2>/dev/null | grep -i 'miniupnpd.*stun' | tail -n 1 || true)"
	fi
	printf '{"ok":true,"probe_method":"%s","stun_server":"%s","external_ip":"%s","external_port":0,"mapping_behavior":"UNVERIFIED_NO_STUN_BIN","filtering_behavior":"UNVERIFIED_NO_STUN_BIN","behind_upstream_nat":%s,"wan_ip":"%s","wan_scope":"%s","log_hint":"%s"}\n' \
		"$([ -n "$log_hint" ] && printf 'miniupnpd_log' || printf 'passive_topology')" \
		"$(json_escape "${stun_host}:${stun_port}")" \
		"$([ "$wan_scope" = "public" ] && json_escape "$wan_ip" || printf '')" \
		"$([ "$wan_scope" = "cgnat" -o "$wan_scope" = "private" ] && printf true || printf false)" \
		"$(json_escape "$wan_ip")" \
		"$(json_escape "$wan_scope")" \
		"$(json_escape "$log_hint")"
}

dns_turbo_status_json() {
	local allservers saved_allservers saved_servers clean_saved s clean_s servers raw_servers clean_servers filter_aaaa dhcp_fallback saved_fallback
	local blocker_name dns_blocker_active cachesize mem_total_kb mem_total_mb doh_installed doh_active
	allservers=false
	saved_allservers="$(uci -q get equipe_perf.settings.dns_allservers || true)"
	if [ -n "$saved_allservers" ]; then
		case "$saved_allservers" in 1|true) allservers=true ;; *) allservers=false ;; esac
	else
		[ "$(uci -q get dhcp.@dnsmasq[0].allservers)" = 1 ] && allservers=true
	fi

	saved_servers="$(uci -q get equipe_perf.settings.dns_servers || true)"
	clean_saved=""
	for s in $saved_servers; do
		s="$(printf '%s' "$s" | tr -d '\r\n\t ')"
		[ -n "$s" ] || continue
		case "$s" in
			/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
		esac
		clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
		valid_ip "$clean_s" || continue
		clean_saved="${clean_saved:+$clean_saved }$s"
	done
	if [ -n "$clean_saved" ]; then
		servers="$clean_saved"
	else
		raw_servers="$(uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | tr '\r\n\t' '   ' | sed 's/  */ /g; s/ $//' || true)"
		clean_servers=""
		for s in $raw_servers; do
			s="$(printf '%s' "$s" | tr -d '\r\n\t ')"
			[ -n "$s" ] || continue
			case "$s" in
				/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
			esac
			clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
			valid_ip "$clean_s" || continue
			clean_servers="${clean_servers:+$clean_servers }$s"
		done
		servers="${clean_servers:-1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4}"
	fi

	filter_aaaa=false
	[ "$(uci -q get dhcp.@dnsmasq[0].filter_aaaa)" = 1 ] && filter_aaaa=true
	dhcp_fallback=false
	saved_fallback="$(uci -q get equipe_perf.settings.dns_dhcp_fallback || true)"
	if [ -n "$saved_fallback" ]; then
		case "$saved_fallback" in 1|true) dhcp_fallback=true ;; *) dhcp_fallback=false ;; esac
	else
		case "$(uci -q get dhcp.lan.dhcp_option || true)" in
			*1.1.1.1*) dhcp_fallback=true ;;
		esac
	fi
	blocker_name="$(detect_dns_blocker 2>/dev/null || true)"
	dns_blocker_active=false
	[ -n "$blocker_name" ] && dns_blocker_active=true
	doh_installed=false
	doh_active=false
	if command -v ark_has_doh_proxy >/dev/null 2>&1 && ark_has_doh_proxy; then
		doh_installed=true
		if uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '127\.0\.0\.1#5053'; then
			if [ -n "${ARK_ROOT:-}" ] || pgrep -f 'https-dns-proxy' >/dev/null 2>&1; then
				doh_active=true
			fi
		fi
	fi
	cachesize="$(uci -q get dhcp.@dnsmasq[0].cachesize || echo 150)"
	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_total_mb=$((mem_total_kb / 1024))
	printf '{"allservers":%s,"servers":"%s","filter_aaaa":%s,"dhcp_fallback":%s,"dns_blocker_active":%s,"dns_blocker_name":"%s","cachesize":%s,"mem_total_mb":%s,"doh_installed":%s,"doh_active":%s}\n' \
		"$allservers" "$(json_escape "$servers")" "$filter_aaaa" "$dhcp_fallback" "$dns_blocker_active" "$(json_escape "$blocker_name")" "$cachesize" "$mem_total_mb" "$doh_installed" "$doh_active"
}

dns_turbo_save() {
	local allservers dns1 dns2 dns3 dns4 fallback cache_sz valid_servers raw_ip blocker_name actual_allservers domain_servers
	local s ds cur_ipv6 lan_ip
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "DNS Turbo indisponível em modo AP/HUB." >&2
		return 3
	fi
	allservers="${1:-1}"
	dns1="$2"
	dns2="$3"
	dns3="$4"
	dns4="$5"
	fallback="${6:-0}"
	cache_sz="${7:-}"
	case "$allservers" in 1|true) allservers=1 ;; *) allservers=0 ;; esac
	case "$fallback" in 1|true) fallback=1 ;; *) fallback=0 ;; esac

	valid_servers=""
	for raw_ip in "$dns1" "$dns2" "$dns3" "$dns4"; do
		[ -n "$raw_ip" ] || continue
		ip="$(printf '%s' "$raw_ip" | sed -E 's/#[0-9]+$//' | tr -d ' ,;\t\r\n')"
		case "$ip" in
			*:*:*) ;;
			*:*) ip="${ip%%:*}" ;;
		esac
		[ -n "$ip" ] || continue
		valid_ip "$ip" || continue
		valid_servers="${valid_servers:+$valid_servers }$ip"
	done
	[ -n "$valid_servers" ] || valid_servers="1.1.1.1 8.8.8.8"

	mkdir -p /etc/config
	[ -f /etc/config/equipe_perf ] || touch /etc/config/equipe_perf
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.dns_allservers=$allservers"
	uci -q set "equipe_perf.settings.dns_servers=$valid_servers"
	uci -q set "equipe_perf.settings.dns_dhcp_fallback=$fallback"
	case " $valid_servers " in
		*" 127.0.0.1 "*|*" 1.1.1.2 "*|*" 1.0.0.2 "*|*" 1.1.1.3 "*|*" 1.0.0.3 "*|*" 94.140.14."* |*" 94.140.15."* |*" 9.9.9.9 "*|*" 149.112.112.112 "*|*" 76.76.2."* |*" 76.76.10."* |*" 45.90.28."* |*" 45.90.30."* |*" 208.67.222.123 "*|*" 208.67.220.123 "*|*" 185.228.168."* |*" 185.228.169."* ) ;;
		*) uci -q set equipe_perf.settings.adblock_cloud='0' ;;
	esac
	uci commit equipe_perf

	blocker_name="$(detect_dns_blocker 2>/dev/null || true)"
	actual_allservers="$allservers"
	if [ -n "$blocker_name" ]; then
		actual_allservers=0
	fi

	uci -q set "dhcp.@dnsmasq[0].allservers=$actual_allservers"

	# Preservar regras condicionais de dominio (/dominio/ip) e servidores previos (para bloqueadores externos)
	domain_servers=""
	prev_general_servers=""
	for s in $(uci -q get dhcp.@dnsmasq[0].server); do
		case "$s" in
			/*) domain_servers="${domain_servers:+$domain_servers }$s" ;;
			*)  prev_general_servers="${prev_general_servers:+$prev_general_servers }$s" ;;
		esac
	done

	uci -q delete dhcp.@dnsmasq[0].server

	local agh_local_active=0
	if [ "$blocker_name" = "AdGuard Home" ]; then
		local agh_socket_ok=0
		if [ -n "${ARK_ROOT:-}" ]; then
			agh_socket_ok=1
		elif nc -z 127.0.0.1 5335 >/dev/null 2>&1 || netstat -ln 2>/dev/null | grep -q ':5335 '; then
			agh_socket_ok=1
		fi
		if [ "$agh_socket_ok" = "1" ]; then
			agh_local_active=1
			command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "disable" || true
			uci -q add_list dhcp.@dnsmasq[0].server='127.0.0.1#5335'
			uci -q set dhcp.@dnsmasq[0].noresolv='1'
			uci -q set dhcp.@dnsmasq[0].cachesize='0'
		else
			logger -t ark-system "Aviso: AdGuard Home detectado mas porta 5335 inacessivel. Mantendo DNS padrao." 2>/dev/null || true
			for ip in $valid_servers; do
				uci -q add_list "dhcp.@dnsmasq[0].server=$ip"
			done
			uci -q set dhcp.@dnsmasq[0].noresolv='0'
		fi
	elif [ -n "$blocker_name" ]; then
		local _restored_servers=""
		case "$blocker_name" in
			"Adblock"|"Adblock Fast")
				# Bloqueio local via addnhosts/conf-file no dnsmasq exige upstreams configurados
				_restored_servers="$valid_servers"
				;;
			*)
				# Bloqueador externo (Cloud Adblock / Pi-hole): preserva upstreams ativos ou recua para valid_servers
				_restored_servers="${prev_general_servers:-$valid_servers}"
				;;
		esac
		if [ -n "$_restored_servers" ]; then
			for ip in $_restored_servers; do
				uci -q add_list "dhcp.@dnsmasq[0].server=$ip"
			done
			uci -q set dhcp.@dnsmasq[0].noresolv='1'
		else
			uci -q set dhcp.@dnsmasq[0].noresolv='0'
		fi
	elif [ "$(uci -q get equipe_perf.settings.dns_doh_enabled || echo 1)" != "0" ] && command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "turbo" "$valid_servers"; then
		uci -q set "dhcp.@dnsmasq[0].allservers=1"
	else
		command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "disable" || true
		for ip in $valid_servers; do
			uci -q add_list "dhcp.@dnsmasq[0].server=$ip"
		done
		# Com servidores explicitos definidos, noresolv=1 evita duplicacao e vazamento para DNS lento da WAN em resolv.conf.auto
		uci -q set dhcp.@dnsmasq[0].noresolv='1'
	fi

	for ds in $domain_servers; do
		uci -q add_list "dhcp.@dnsmasq[0].server=$ds"
	done

	cur_ipv6="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	if [ "$cur_ipv6" = "ipv4_only" ]; then
		uci -q set dhcp.@dnsmasq[0].filter_aaaa='1'
	else
		uci -q delete dhcp.@dnsmasq[0].filter_aaaa
	fi
	lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
	if ! command -v apply_lan_dhcp_dns >/dev/null 2>&1; then
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network.sh"
	fi
	if command -v apply_lan_dhcp_dns >/dev/null 2>&1; then
		if [ "$fallback" = 1 ]; then
			apply_lan_dhcp_dns "$lan_ip 1.1.1.1"
		else
			apply_lan_dhcp_dns "$lan_ip"
		fi
	fi
	if ! command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1; then
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
	fi
	command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns || true
	if [ -n "$cache_sz" ]; then
		case "$cache_sz" in
			''|*[!0-9]*) cache_sz=10000 ;;
		esac
		[ "$cache_sz" -lt 150 ] && cache_sz=150
		[ "$cache_sz" -gt 50000 ] && cache_sz=50000
		if [ "$agh_local_active" = "1" ]; then
			uci -q set "equipe_perf.settings.saved_dns_cachesize=$cache_sz"
			uci commit equipe_perf
			[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/system_hardware_leds.sh" ] && ! command -v ark_dnsmasq_sync_stale_cache >/dev/null 2>&1 && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/system_hardware_leds.sh" 2>/dev/null || true
			command -v ark_dnsmasq_sync_stale_cache >/dev/null 2>&1 && ark_dnsmasq_sync_stale_cache 0 || true
		else
			uci -q set "dhcp.@dnsmasq[0].cachesize=$cache_sz"
			[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/system_hardware_leds.sh" ] && ! command -v ark_dnsmasq_sync_stale_cache >/dev/null 2>&1 && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/system_hardware_leds.sh" 2>/dev/null || true
			command -v ark_dnsmasq_sync_stale_cache >/dev/null 2>&1 && ark_dnsmasq_sync_stale_cache "$cache_sz" || true
		fi
	fi
	# Remove chave legada duplicada mantendo apenas dnsforwardmax (oficial OpenWrt)
	if [ -n "$(uci -q get dhcp.@dnsmasq[0].dns_forward_max || true)" ]; then
		[ -z "$(uci -q get dhcp.@dnsmasq[0].dnsforwardmax || true)" ] && uci -q set "dhcp.@dnsmasq[0].dnsforwardmax=$(uci -q get dhcp.@dnsmasq[0].dns_forward_max)"
		uci -q delete dhcp.@dnsmasq[0].dns_forward_max
	fi
	command -v sanitize_dhcp_hostnames >/dev/null 2>&1 && sanitize_dhcp_hostnames
	uci commit dhcp
	/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
	echo ok
}

dns_turbo_doh_toggle() {
	local enable="${1:-1}" alls fallback cache_sz servers s1 s2 s3 s4 _doh_avail _was_ab_cloud
	local _ab_cache _ab_prot _ab_par _ab_safe _ab_prov _ab_ccache _ab_wport _ab_zt _ab_ndns _ab_int
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "DNS sobre HTTPS (DoH) indisponível em modo AP/HUB." >&2
		return 3
	fi
	case "$enable" in 1|true|on|install) enable=1 ;; *) enable=0 ;; esac
	if [ "$enable" = "1" ]; then
		if ! ark_has_doh_proxy; then
			if [ -z "${ARK_ROOT:-}" ]; then
				_doh_avail="$(df -Pk /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
				[ -n "$_doh_avail" ] || _doh_avail="$(df -Pk / 2>/dev/null | awk 'NR==2 {print $4}')"
				case "$_doh_avail" in ''|*[!0-9]*) _doh_avail=0 ;; esac
				if [ "$_doh_avail" -lt 1024 ] 2>/dev/null; then
					echo "Espaço insuficiente na Flash para instalar https-dns-proxy (disponível: ${_doh_avail} KB, mínimo: 1024 KB)." >&2
					return 3
				fi
			fi
			if command -v apk >/dev/null 2>&1; then
				apk add https-dns-proxy >/dev/null 2>&1 || { apk update >/dev/null 2>&1 || true; apk add https-dns-proxy >/dev/null 2>&1; } || true
			elif command -v opkg >/dev/null 2>&1; then
				opkg install https-dns-proxy >/dev/null 2>&1 || { opkg update >/dev/null 2>&1 || true; opkg install https-dns-proxy >/dev/null 2>&1; } || true
			fi
		fi
		if ! ark_has_doh_proxy; then
			echo "Nao foi possivel instalar o pacote https-dns-proxy neste sistema." >&2
			return 1
		fi
	fi
	_was_ab_cloud="$(uci -q get equipe_perf.settings.adblock_cloud 2>/dev/null || echo 0)"
	mkdir -p "${ARK_ROOT:-}/etc/config"
	[ -f "${ARK_ROOT:-}/etc/config/equipe_perf" ] || touch "${ARK_ROOT:-}/etc/config/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.dns_doh_enabled=$enable"
	uci commit equipe_perf

	if [ "$_was_ab_cloud" = "1" ]; then
		# SEC-03: preservar AdBlock Cloud ativo ao ligar/desligar DoH
		if ! command -v adblock_configure >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/adblock.sh" ]; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/modules/adblock.sh"
		fi
		if command -v adblock_configure >/dev/null 2>&1; then
			_ab_cache="$(uci -q get equipe_perf.settings.adblock_cache_mb 2>/dev/null || echo 64)"
			_ab_prot="$(uci -q get equipe_perf.settings.adblock_protection 2>/dev/null || echo 1)"
			_ab_par="$(uci -q get equipe_perf.settings.adblock_parental 2>/dev/null || echo 0)"
			_ab_safe="$(uci -q get equipe_perf.settings.adblock_safesearch 2>/dev/null || echo 0)"
			_ab_prov="$(uci -q get equipe_perf.settings.adblock_cloud_provider 2>/dev/null || echo adguard_dns)"
			_ab_ccache="$(uci -q get dhcp.@dnsmasq[0].cachesize 2>/dev/null || echo 5000)"
			_ab_wport="$(uci -q get equipe_perf.settings.adblock_web_port 2>/dev/null || echo 3000)"
			_ab_zt="$(uci -q get equipe_perf.settings.adblock_zt_access 2>/dev/null || echo 0)"
			_ab_ndns="$(uci -q get equipe_perf.settings.adblock_nextdns_id 2>/dev/null || echo '')"
			_ab_int="$(uci -q get equipe_perf.settings.dns_intercept 2>/dev/null || echo 1)"
			adblock_configure cloud "$_ab_cache" "$_ab_prot" "$_ab_par" "$_ab_safe" "$_ab_prov" "$_ab_ccache" "$_ab_wport" "$_ab_zt" "__KEEP_EXISTING__" "$_ab_ndns" "__KEEP_EXISTING__" "$_ab_int" >/dev/null 2>&1 || true
		fi
	else
		alls="$(uci -q get equipe_perf.settings.dns_allservers || uci -q get dhcp.@dnsmasq[0].allservers || echo 1)"
		fallback="$(uci -q get equipe_perf.settings.dns_dhcp_fallback || echo 1)"
		cache_sz="$(uci -q get dhcp.@dnsmasq[0].cachesize || echo 2500)"
		servers="$(uci -q get equipe_perf.settings.dns_servers || echo '')"
		if [ -z "$servers" ]; then
			local wan_proto="" w_p
			for w_p in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
				[ "$(uci -q get "network.$w_p.proto" 2>/dev/null)" = "pppoe" ] && wan_proto="pppoe"
			done
			if [ "$wan_proto" = "pppoe" ]; then
				servers='8.8.8.8 2001:4860:4860::8888 1.1.1.1 2606:4700:4700::1111'
			else
				servers='1.1.1.1 2606:4700:4700::1111 8.8.8.8 2001:4860:4860::8888'
			fi
		fi
		# shellcheck disable=SC2086
		set -- $servers
		s1="${1:-1.1.1.1}"
		s2="${2:-8.8.8.8}"
		s3="${3:-}"
		s4="${4:-}"
		dns_turbo_save "$alls" "$s1" "$s2" "$s3" "$s4" "$fallback" "$cache_sz" >/dev/null
	fi
	if [ "$enable" = "1" ] && [ -z "${ARK_ROOT:-}" ] && ! pgrep -f 'https-dns-proxy' >/dev/null 2>&1; then
		uci -q set equipe_perf.settings.dns_doh_enabled='0'
		uci commit equipe_perf 2>/dev/null || true
		echo "O daemon https-dns-proxy não respondeu nas portas 5053/5054; DoH foi revertido para evitar perda de DNS." >&2
		return 1
	fi
	dns_turbo_status_json
}

_ark_dns_now_ms() {
	if [ -z "${ARK_ROOT:-}" ] && command -v ucode >/dev/null 2>&1; then
		ucode -e 'let t = clock(true); printf("%.0f\n", t[0] * 1000 + t[1] / 1000000);' 2>/dev/null && return 0
	fi
	if [ -r /proc/uptime ]; then
		awk '{printf "%.0f\n", $1 * 1000}' /proc/uptime 2>/dev/null
	else
		printf '%s000\n' "$(date +%s 2>/dev/null || echo 0)"
	fi
}

_ark_dns_probe_single() {
	local domain="$1" ip="$2"
	local t0 t1 ms out ans_count

	# Fast-path with 1ms monotonic clock via ucode (OpenWrt 22.03+/25.x): avoids extra subshell/awk forks
	# and uses -type=a to skip slow PTR reverse lookups (e.g. IPv6 2001:4860:4860::8888).
	if [ -z "${ARK_ROOT:-}" ] && command -v ucode >/dev/null 2>&1; then
		ucode -e '
			import { popen, access } from "fs";
			let dom = ARGV[0], ip = ARGV[1];
			if (!match(dom, /^[A-Za-z0-9.-]+$/) || !match(ip, /^[0-9a-fA-F:.]+$/)) exit(1);
			let has_to = access("/usr/bin/timeout", "x") || access("/bin/timeout", "x");
			let cmd = (has_to ? "timeout 2 nslookup -type=a " : "nslookup -type=a -timeout=2 ") + dom + " " + ip + " 2>/dev/null";
			let t0 = clock(true);
			let p = popen(cmd, "r");
			let out = p ? (p.read("all") || "") : "";
			if (p) p.close();
			let t1 = clock(true);
			let ms = int(((t1[0] - t0[0]) * 1000) + ((t1[1] - t0[1]) / 1000000) + 0.5);
			if (ms < 1) ms = 1;
			let ok = (index(out, "Name:") >= 0 || length(match(out, /^Address/gm) || []) >= 2) ? 1 : 0;
			printf("%d|%d\n", ok, ok ? ms : 0);
		' "$domain" "$ip" 2>/dev/null && return 0
	fi

	t0="$(_ark_dns_now_ms)"
	out=""
	if command -v timeout >/dev/null 2>&1; then
		out="$(timeout 2 nslookup -type=a "$domain" "$ip" 2>/dev/null || true)"
	else
		out="$(nslookup -type=a -timeout=2 "$domain" "$ip" 2>/dev/null || nslookup -type=a "$domain" "$ip" 2>/dev/null || true)"
	fi
	t1="$(_ark_dns_now_ms)"
	ans_count="$(printf '%s\n' "$out" | grep -c '^Address' 2>/dev/null || echo 0)"
	if [ "$ans_count" -ge 2 ] 2>/dev/null || printf '%s\n' "$out" | grep -q 'Name:'; then
		ms=$((t1 - t0))
		[ "$ms" -lt 1 ] && ms=1
		printf '1|%d\n' "$ms"
	else
		printf '0|0\n'
	fi
}

dns_turbo_benchmark_json() {
	local domain="${ARK_DNS_BENCHMARK_DOMAIN:-cloudflare.com}"
	local tmp_res="/tmp/ark-dns-bench.$$"
	local candidates="" isp_ip rfile line entry name ip t0 t1 ms ok out ans_count custom_arg clean_arg
	local first=1 rec1="" rec2=""

	if [ "$#" -gt 0 ]; then
		# Modo sonda direcionada (usado pelo botao "Testar Latencia dos Servidores" para medir resolucao DNS real IPv4/IPv6)
		for custom_arg in "$@"; do
			clean_arg="$(printf '%s' "$custom_arg" | sed -E 's/#[0-9]+$//' | tr -d ' ,;\t\r\n')"
			[ -n "$clean_arg" ] || continue
			valid_ip "$clean_arg" || continue
			candidates="${candidates:+$candidates }Custom|${clean_arg}"
		done
	fi

	if [ -z "$candidates" ]; then
		candidates="Cloudflare|1.1.1.1 Google|8.8.8.8 Quad9|9.9.9.9 ControlD|76.76.2.0 AdGuard|94.140.14.14"

		# Detecta 1 DNS valido do provedor (WAN) se disponivel e distinto da lista padrao
		isp_ip=""
		for rfile in "${ARK_ROOT:-}/tmp/resolv.conf.d/resolv.conf.auto" "${ARK_ROOT:-}/tmp/resolv.conf.auto"; do
			[ -r "$rfile" ] || continue
			while IFS= read -r line; do
				case "$line" in
					nameserver*)
						isp_ip="$(printf '%s' "$line" | awk '{print $2}' | tr -d '\r\n\t ')"
						case "$isp_ip" in
							''|127.*|0.0.0.0*|::1*|1.1.1.1|8.8.8.8|9.9.9.9|76.76.2.0|94.140.14.14)
								isp_ip=""
								continue
								;;
						esac
						if valid_ip "$isp_ip"; then
							candidates="$candidates Provedor_ISP|$isp_ip"
							break
						fi
						isp_ip=""
						;;
				esac
			done < "$rfile"
			[ -n "$isp_ip" ] && break
		done
	fi

	: > "$tmp_res"
	for entry in $candidates; do
		name="${entry%%|*}"
		ip="${entry#*|}"
		out="$(_ark_dns_probe_single "$domain" "$ip")"
		ok="${out%%|*}"
		ms="${out#*|}"
		if [ "$ok" = "1" ]; then
			case "$ms" in ''|*[!0-9]*) ms=1 ;; esac
			[ "$ms" -lt 1 ] && ms=1
			printf '%06d|1|%s|%s|%d\n' "$ms" "$name" "$ip" "$ms" >> "$tmp_res"
		else
			printf '999999|0|%s|%s|0\n' "$name" "$ip" >> "$tmp_res"
		fi
	done

	printf '{"ok":true,"domain":"%s","results":[' "$(json_escape "$domain")"
	while IFS='|' read -r _sort ok name ip ms; do
		[ -n "$ip" ] || continue
		name="$(printf '%s' "$name" | tr '_' ' ')"
		if [ "$first" = "1" ]; then
			first=0
		else
			printf ','
		fi
		if [ "$ok" = "1" ]; then
			printf '{"name":"%s","ip":"%s","ms":%s,"ok":true}' "$(json_escape "$name")" "$(json_escape "$ip")" "$ms"
			if [ -z "$rec1" ]; then
				rec1="$ip"
			elif [ -z "$rec2" ] && [ "$ip" != "$rec1" ]; then
				rec2="$ip"
			fi
		else
			printf '{"name":"%s","ip":"%s","ms":null,"ok":false}' "$(json_escape "$name")" "$(json_escape "$ip")"
		fi
	done <<EOF_BENCH
$(sort "$tmp_res" 2>/dev/null || cat "$tmp_res")
EOF_BENCH
	rm -f "$tmp_res" 2>/dev/null || true

	printf '],"recommended":['
	if [ -n "$rec1" ] && [ -n "$rec2" ]; then
		printf '"%s","%s"' "$(json_escape "$rec1")" "$(json_escape "$rec2")"
	elif [ -n "$rec1" ]; then
		printf '"%s"' "$(json_escape "$rec1")"
	fi
	printf ']}\n'
}

network_capacity_status_json() {
	local conntrack_max conntrack_count conntrack_tcp_timeout dns_forward_max cachesize dhcp_leasetime mem_total_kb mem_total_mb tcp_cc bbr_supported gro_supported
	conntrack_max="$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo 65536)"
	conntrack_count="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
	conntrack_tcp_timeout="$(cat /proc/sys/net/netfilter/nf_conntrack_tcp_timeout_established 2>/dev/null || echo 432000)"
	dns_forward_max="$(uci -q get dhcp.@dnsmasq[0].dnsforwardmax || uci -q get dhcp.@dnsmasq[0].dns_forward_max || echo 150)"
	cachesize="$(uci -q get dhcp.@dnsmasq[0].cachesize || echo 150)"
	dhcp_leasetime="$(uci -q get dhcp.lan.leasetime || echo 12h)"
	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_total_mb=$((mem_total_kb / 1024))
	tcp_cc="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo cubic)"
	bbr_supported=false
	grep -q "\bbbr\b" /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null && bbr_supported=true
	gro_supported=false
	command -v ethtool >/dev/null 2>&1 && gro_supported=true
	printf '{"conntrack_max":%s,"conntrack_count":%s,"conntrack_tcp_timeout":%s,"dns_forward_max":%s,"cachesize":%s,"dhcp_leasetime":"%s","mem_total_mb":%s,"tcp_congestion_control":"%s","bbr_supported":%s,"gro_supported":%s}\n' \
		"$conntrack_max" "$conntrack_count" "$conntrack_tcp_timeout" "$dns_forward_max" "$cachesize" "$dhcp_leasetime" "$mem_total_mb" "$tcp_cc" "$bbr_supported" "$gro_supported"
}

network_capacity_save() {
	local ct_max fwd_max cache_sz lease_time tcp_timeout sysctl_dir tcp_cc
	local meminfo_p mem_total_kb mem_total_mb max_ct_cap max_cache_cap is_ap_hub=0
	ct_max="${1:-131072}"
	fwd_max="${2:-2000}"
	cache_sz="${3:-10000}"
	lease_time="${4:-2h}"
	tcp_timeout="${5:-432000}"
	tcp_cc="${6:-}"

	case "$ct_max" in ''|*[!0-9]*) ct_max=131072 ;; esac
	case "$fwd_max" in ''|*[!0-9]*) fwd_max=2000 ;; esac
	case "$cache_sz" in ''|*[!0-9]*) cache_sz=10000 ;; esac
	case "$tcp_timeout" in ''|*[!0-9]*) tcp_timeout=432000 ;; esac
	[ -n "$lease_time" ] || lease_time="2h"

	# SYS-19: validar sintaxe estrita de lease_time antes de gravar no dnsmasq
	if ! printf '%s' "$lease_time" | grep -Eq '^([1-9][0-9]*[mhd]|infinite)$'; then
		echo "Tempo de lease DHCP inválido: $lease_time (use ex.: 2h, 12h, 1d, 30m ou infinite)" >&2
		return 2
	fi

	# SYS-19: impor teto proporcional a MemTotal (evita OOM-crash em roteadores 128 MB / 256 MB)
	meminfo_p="/proc/meminfo"
	[ -n "${ARK_ROOT:-}" ] && [ -r "${ARK_ROOT}/proc/meminfo" ] && meminfo_p="${ARK_ROOT}/proc/meminfo"
	if [ -r "$meminfo_p" ]; then
		mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' "$meminfo_p" 2>/dev/null || echo 1048576)"
	else
		mem_total_kb=1048576
	fi
	case "$mem_total_kb" in ''|*[!0-9]*) mem_total_kb=1048576 ;; esac
	mem_total_mb=$((mem_total_kb / 1024))
	if [ "$mem_total_mb" -le 192 ]; then
		max_ct_cap=32768
		max_cache_cap=1500
	elif [ "$mem_total_mb" -le 384 ]; then
		max_ct_cap=65536
		max_cache_cap=5000
	else
		max_ct_cap=262144
		max_cache_cap=20000
	fi
	[ "$ct_max" -lt 4096 ] && ct_max=4096
	[ "$ct_max" -gt "$max_ct_cap" ] && ct_max="$max_ct_cap"
	[ "$cache_sz" -lt 150 ] && cache_sz=150
	[ "$cache_sz" -gt "$max_cache_cap" ] && cache_sz="$max_cache_cap"
	[ "$fwd_max" -lt 150 ] && fwd_max=150
	[ "$fwd_max" -gt 10000 ] && fwd_max=10000
	(ark_is_satellite_or_ap || ark_is_hub_mode) && is_ap_hub=1

	sysctl_dir="/etc/sysctl.d"
	[ -n "${ARK_ROOT}" ] && sysctl_dir="${ARK_ROOT}/etc/sysctl.d"
	mkdir -p "$sysctl_dir"
	sysctl -w "net.netfilter.nf_conntrack_max=$ct_max" 2>/dev/null || true
	sysctl -w "net.netfilter.nf_conntrack_tcp_timeout_established=$tcp_timeout" 2>/dev/null || true
	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/equipe_perf" ] || touch "${ARK_ROOT:-}/etc/config/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.conntrack_max=$ct_max"

	if [ -n "$tcp_cc" ]; then
		case "$tcp_cc" in
			bbr|cubic|reno)
				sysctl -w "net.ipv4.tcp_congestion_control=$tcp_cc" 2>/dev/null || true
				uci -q set "equipe_perf.settings.tcp_congestion_control=$tcp_cc"
				local _zperf="${sysctl_dir}/99-z-ark-performance.conf"
				if [ -f "$_zperf" ]; then
					grep -v '^net\.ipv4\.tcp_congestion_control=' "$_zperf" > "${_zperf}.tmp" 2>/dev/null || true
					printf 'net.ipv4.tcp_congestion_control=%s\n' "$tcp_cc" >> "${_zperf}.tmp"
					mv -f "${_zperf}.tmp" "$_zperf"
				else
					printf 'net.ipv4.tcp_congestion_control=%s\n' "$tcp_cc" > "$_zperf"
				fi
				;;
		esac
	fi
	# V-P1-14: Persist user conntrack overrides in 99-z-ark-conntrack.conf (sorts after 99-ark-hardware-tune.conf at S11sysctl)
	# and clean legacy duplicate 99-ark-conntrack-max.conf without deleting packaged 99-ark-conntrack.conf.
	rm -f "${sysctl_dir}/99-ark-conntrack-max.conf" 2>/dev/null || true
	if [ "$tcp_timeout" -le 7440 ]; then
		local _ct_udp_t=30 _ct_udp_s=120
		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && \
		   { [ "$(uci -q get equipe_dashboard.settings.sqm_gaming_ports 2>/dev/null || echo 0)" = "1" ] || [ -s "${ARK_ROOT:-}/tmp/ark_sqm_gaming_ports.state" ]; }; then
			_ct_udp_t=60
			_ct_udp_s=240
		fi
		sysctl -w net.netfilter.nf_conntrack_acct=1 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_close_wait=30 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_fin_wait=30 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_time_wait=30 2>/dev/null || true
		printf 'net.netfilter.nf_conntrack_max=%s\nnet.netfilter.nf_conntrack_acct=1\nnet.netfilter.nf_conntrack_tcp_timeout_established=%s\nnet.netfilter.nf_conntrack_tcp_timeout_close_wait=30\nnet.netfilter.nf_conntrack_tcp_timeout_fin_wait=30\nnet.netfilter.nf_conntrack_tcp_timeout_time_wait=30\nnet.netfilter.nf_conntrack_udp_timeout=%s\nnet.netfilter.nf_conntrack_udp_timeout_stream=%s\nnet.netfilter.nf_flowtable_udp_timeout=60\nnet.netfilter.nf_flowtable_tcp_timeout=300\n' "$ct_max" "$tcp_timeout" "$_ct_udp_t" "$_ct_udp_s" > "${sysctl_dir}/99-z-ark-conntrack.conf"
		uci -q set equipe_perf.settings.conntrack_recycle='1'
	else
		printf 'net.netfilter.nf_conntrack_max=%s\nnet.netfilter.nf_conntrack_tcp_timeout_established=%s\n' "$ct_max" "$tcp_timeout" > "${sysctl_dir}/99-z-ark-conntrack.conf"
		uci -q set equipe_perf.settings.conntrack_recycle='0'
	fi

	local _agh_cap_active=0
	if { [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; } || \
	   uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '127\.0\.0\.1#5335'; then
		_agh_cap_active=1
	fi

	if [ "$is_ap_hub" != "1" ]; then
		uci -q set "dhcp.@dnsmasq[0].dnsforwardmax=$fwd_max"
		uci -q delete dhcp.@dnsmasq[0].dns_forward_max 2>/dev/null || true
		if [ "$_agh_cap_active" = "1" ]; then
			uci -q set "equipe_perf.settings.saved_dns_cachesize=$cache_sz"
			uci -q set "dhcp.@dnsmasq[0].cachesize=0"
		else
			uci -q set "dhcp.@dnsmasq[0].cachesize=$cache_sz"
		fi
		uci commit equipe_perf
		uci -q set "dhcp.lan.leasetime=$lease_time"
		uci commit dhcp
		/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
	else
		uci commit equipe_perf
	fi

	echo ok
}

system_perf_save() {
	local conntrack_recycle ram_autopurge speedify_encryption speedify_log_cap nlbwmon_lite dns_allservers wifi_supplicant_disable ram_trim_interval igmp_snooping blocker_name actual_dns_allservers has_global_server
	local s saved_servers lan_ip sysctl_dir cur_rmem target_rmem logf prev_nlbw_lite _sp_cli _nlbw_sc _nlbw_sl _nlbw_cfg igmp_val _perf_is_ap=0
	conntrack_recycle="${1:-0}"
	ram_autopurge="${2:-0}"
	speedify_encryption="${3:-1}"
	speedify_log_cap="${4:-0}"
	nlbwmon_lite="${5:-0}"
	dns_allservers="${6:-0}"
	wifi_supplicant_disable="${7:-0}"
	ram_trim_interval="${8:-0}"
	igmp_snooping="${9:-}"

	case "$conntrack_recycle" in 1|true) conntrack_recycle=1 ;; *) conntrack_recycle=0 ;; esac
	case "$ram_autopurge" in 1|true) ram_autopurge=1 ;; *) ram_autopurge=0 ;; esac
	case "$speedify_encryption" in 0|false) speedify_encryption=0 ;; *) speedify_encryption=1 ;; esac
	case "$speedify_log_cap" in 1|true) speedify_log_cap=1 ;; *) speedify_log_cap=0 ;; esac
	case "$nlbwmon_lite" in 1|true) nlbwmon_lite=1 ;; *) nlbwmon_lite=0 ;; esac
	case "$dns_allservers" in 1|true) dns_allservers=1 ;; *) dns_allservers=0 ;; esac
	case "$wifi_supplicant_disable" in 1|true) wifi_supplicant_disable=1 ;; *) wifi_supplicant_disable=0 ;; esac
	# SYS-16: manter compatibilidade de parametro posicional mas nunca gravar placebo cron
	ram_trim_interval=0
	(ark_is_satellite_or_ap || ark_is_hub_mode) && _perf_is_ap=1
	prev_nlbw_lite="$(uci -q get equipe_perf.settings.nlbwmon_lite 2>/dev/null || echo 0)"

	blocker_name="$(detect_dns_blocker 2>/dev/null || true)"
	actual_dns_allservers="$dns_allservers"
	if [ -n "$blocker_name" ]; then
		actual_dns_allservers=0
	fi

	mkdir -p /etc/config
	[ -f /etc/config/equipe_perf ] || touch /etc/config/equipe_perf
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.conntrack_recycle=$conntrack_recycle"
	uci -q set "equipe_perf.settings.ram_autopurge=$ram_autopurge"
	uci -q set "equipe_perf.settings.speedify_encryption=$speedify_encryption"
	uci -q set "equipe_perf.settings.speedify_log_cap=$speedify_log_cap"
	uci -q set "equipe_perf.settings.nlbwmon_lite=$nlbwmon_lite"
	uci -q set "equipe_perf.settings.dns_allservers=$dns_allservers"
	uci -q set "equipe_perf.settings.wifi_supplicant_disable=$wifi_supplicant_disable"
	uci -q set "equipe_perf.settings.ram_trim_interval=$ram_trim_interval"
	uci commit equipe_perf

	# DNS All-Servers (L3 apenas — nunca tocar em dnsmasq em modo AP/HUB)
	if [ "$_perf_is_ap" != "1" ] && [ -z "$blocker_name" ]; then
		if [ "$(uci -q get dhcp.@dnsmasq[0].allservers)" != "$actual_dns_allservers" ]; then
			uci -q set "dhcp.@dnsmasq[0].allservers=$actual_dns_allservers"
			if [ "$actual_dns_allservers" = 1 ]; then
				has_global_server=false
				for s in $(uci -q get dhcp.@dnsmasq[0].server); do
					case "$s" in
						/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
						*) has_global_server=true; break ;;
					esac
				done
				if [ "$has_global_server" = false ]; then
					saved_servers="$(uci -q get equipe_perf.settings.dns_servers || echo '1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4')"
					for s in $saved_servers; do
						case "$s" in
							/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
						esac
						uci -q add_list "dhcp.@dnsmasq[0].server=$s"
					done
				fi
				lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
				command -v apply_lan_dhcp_dns >/dev/null 2>&1 && apply_lan_dhcp_dns "$lan_ip"
			fi
			uci commit dhcp
			/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
		fi
		if ! command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1; then
			[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
		fi
		command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns || true
	fi

	sysctl_dir="/etc/sysctl.d"
	[ -n "${ARK_ROOT}" ] && sysctl_dir="${ARK_ROOT}/etc/sysctl.d"
	mkdir -p "$sysctl_dir"
	local _sv_ct_max="" _ct_max_line=""
	_sv_ct_max="$(uci -q get equipe_perf.settings.conntrack_max 2>/dev/null || true)"
	case "$_sv_ct_max" in ''|*[!0-9]*) _sv_ct_max="" ;; *) _ct_max_line="net.netfilter.nf_conntrack_max=${_sv_ct_max}" ;; esac
	rm -f "${sysctl_dir}/99-ark-conntrack-max.conf" 2>/dev/null || true
	if [ "$conntrack_recycle" = 1 ]; then
		# RFC 5382 REQ-5 & OpenWrt 10-default.conf: 7440s (2h04m) reduz o padrao de 5 dias (432000s) em 98.2%
		# mantendo janela superior ao keepalive de 2h (7200s) do iOS/Android Push (APNs/FCM) e SSH.
		local _ct_udp_t=30 _ct_udp_s=120
		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && \
		   { [ "$(uci -q get equipe_dashboard.settings.sqm_gaming_ports 2>/dev/null || echo 0)" = "1" ] || [ -s "${ARK_ROOT:-}/tmp/ark_sqm_gaming_ports.state" ]; }; then
			_ct_udp_t=60
			_ct_udp_s=240
		fi
		sysctl -w net.netfilter.nf_conntrack_acct=1 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_established=7440 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_close_wait=30 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_fin_wait=30 2>/dev/null || true
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_time_wait=30 2>/dev/null || true
		{
			[ -n "$_ct_max_line" ] && printf '%s\n' "$_ct_max_line"
			printf 'net.netfilter.nf_conntrack_acct=1\nnet.netfilter.nf_conntrack_tcp_timeout_established=7440\nnet.netfilter.nf_conntrack_tcp_timeout_close_wait=30\nnet.netfilter.nf_conntrack_tcp_timeout_fin_wait=30\nnet.netfilter.nf_conntrack_tcp_timeout_time_wait=30\nnet.netfilter.nf_conntrack_udp_timeout=%s\nnet.netfilter.nf_conntrack_udp_timeout_stream=%s\nnet.netfilter.nf_flowtable_udp_timeout=60\nnet.netfilter.nf_flowtable_tcp_timeout=300\n' "$_ct_udp_t" "$_ct_udp_s"
		} > "${sysctl_dir}/99-z-ark-conntrack.conf"
		if [ -f "${sysctl_dir}/99-ark-hardware-tune.conf" ]; then
			sed 's/^net\.netfilter\.nf_conntrack_tcp_timeout_established=.*/net.netfilter.nf_conntrack_tcp_timeout_established=7440/' "${sysctl_dir}/99-ark-hardware-tune.conf" > "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" 2>/dev/null && mv -f "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" "${sysctl_dir}/99-ark-hardware-tune.conf"
		fi
	else
		sysctl -w net.netfilter.nf_conntrack_tcp_timeout_established=432000 2>/dev/null || true
		{
			[ -n "$_ct_max_line" ] && printf '%s\n' "$_ct_max_line"
			printf 'net.netfilter.nf_conntrack_tcp_timeout_established=432000\n'
		} > "${sysctl_dir}/99-z-ark-conntrack.conf"
		if [ -f "${sysctl_dir}/99-ark-hardware-tune.conf" ]; then
			sed 's/^net\.netfilter\.nf_conntrack_tcp_timeout_established=.*/net.netfilter.nf_conntrack_tcp_timeout_established=432000/' "${sysctl_dir}/99-ark-hardware-tune.conf" > "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" 2>/dev/null && mv -f "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" "${sysctl_dir}/99-ark-hardware-tune.conf"
		fi
	fi

	# Evita Split-Brain de rmem_max caso o hardware-tune ou TCP Turbo ja tenha alocado buffer maior
	cur_rmem="$(cat /proc/sys/net/core/rmem_max 2>/dev/null || echo 0)"
	case "$cur_rmem" in ''|*[!0-9]*) cur_rmem=0 ;; esac
	target_rmem=1048576
	[ "$cur_rmem" -gt "$target_rmem" ] && target_rmem="$cur_rmem"

	if [ "$ram_autopurge" = 1 ]; then
		sysctl -w vm.vfs_cache_pressure=150 2>/dev/null || true
		sysctl -w vm.dirty_ratio=10 2>/dev/null || true
		sysctl -w vm.dirty_background_ratio=5 2>/dev/null || true
		sysctl -w vm.swappiness=30 2>/dev/null || true
		[ "$cur_rmem" -lt 1048576 ] && sysctl -w net.core.rmem_max=1048576 2>/dev/null || true
		cat <<-EOF > "${sysctl_dir}/99-ark-memory.conf"
			vm.vfs_cache_pressure=150
			vm.dirty_ratio=10
			vm.dirty_background_ratio=5
			vm.swappiness=30
		EOF
		if [ -f "${sysctl_dir}/99-ark-hardware-tune.conf" ]; then
			sed 's/^vm\.vfs_cache_pressure=.*/vm.vfs_cache_pressure=150/; s/^vm\.dirty_ratio=.*/vm.dirty_ratio=10/; s/^vm\.dirty_background_ratio=.*/vm.dirty_background_ratio=5/' "${sysctl_dir}/99-ark-hardware-tune.conf" > "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" 2>/dev/null && mv -f "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" "${sysctl_dir}/99-ark-hardware-tune.conf"
		elif [ ! -f "${sysctl_dir}/99-ark-performance.conf" ] && [ ! -f "${sysctl_dir}/99-z-ark-performance.conf" ]; then
			echo "net.core.rmem_max=$target_rmem" >> "${sysctl_dir}/99-ark-memory.conf"
		fi
	else
		sysctl -w vm.vfs_cache_pressure=100 2>/dev/null || true
		sysctl -w vm.dirty_ratio=20 2>/dev/null || true
		sysctl -w vm.dirty_background_ratio=10 2>/dev/null || true
		sysctl -w vm.swappiness=60 2>/dev/null || true
		[ "$cur_rmem" -lt 1048576 ] && sysctl -w net.core.rmem_max=1048576 2>/dev/null || true
		rm -f "${sysctl_dir}/99-ark-memory.conf" 2>/dev/null || true
		if [ -f "${sysctl_dir}/99-ark-hardware-tune.conf" ]; then
			sed 's/^vm\.vfs_cache_pressure=.*/vm.vfs_cache_pressure=100/; s/^vm\.dirty_ratio=.*/vm.dirty_ratio=20/; s/^vm\.dirty_background_ratio=.*/vm.dirty_background_ratio=10/' "${sysctl_dir}/99-ark-hardware-tune.conf" > "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" 2>/dev/null && mv -f "${sysctl_dir}/99-ark-hardware-tune.conf.tmp" "${sysctl_dir}/99-ark-hardware-tune.conf"
		fi
	fi

	# Garantir que wpad e wpa_supplicant permanecam ativos (essencial para o netifd inicializar radios Wi-Fi)
	uci -q delete wireless.globals 2>/dev/null || true
	uci commit wireless 2>/dev/null || true
	if [ -f /etc/init.d/wpad ]; then
		sed -i 's/.*wireless.globals.supplicant.*/\tif [ -x "\/usr\/sbin\/wpa_supplicant" ]; then/' /etc/init.d/wpad 2>/dev/null || true
	fi

	# Higienizacao de cron legado: em sistemas OpenWrt SquashFS/OverlayFS, drop_caches=3 periodico via cron
	# despeja paginas descomprimidas da Flash e causa picos de CPU/I/O. A purga de RAM deve ocorrer apenas sob demanda (ram-purge-now).
	mkdir -p /etc/crontabs
	[ -f /etc/crontabs/root ] || touch /etc/crontabs/root
	sed -i '/drop_caches/d' /etc/crontabs/root 2>/dev/null || true
	if [ -x /etc/init.d/cron ]; then
		/etc/init.d/cron enable >/dev/null 2>&1 || true
		/etc/init.d/cron restart >/dev/null 2>&1 || true
	fi

	_sp_cli="$(_ark_sys_speedify_cli)"
	if [ -n "$_sp_cli" ] && [ -x "$_sp_cli" ]; then
		if [ "$speedify_encryption" = 0 ]; then
			"$_sp_cli" encryption off >/dev/null 2>&1 || true
		else
			"$_sp_cli" encryption on >/dev/null 2>&1 || true
		fi
	fi

	if [ "$speedify_log_cap" = 1 ]; then
		for logf in /tmp/speedify*.log /tmp/speedify-logs/* /tmp/ark-speedify-*.log /var/log/speedify*.log /usr/share/speedify/logs/*.log; do
			[ -f "$logf" ] && [ "$(wc -c < "$logf" 2>/dev/null | tr -d ' ' || echo 0)" -gt 2097152 ] && : > "$logf"
		done
	fi

	_nlbw_cfg="${ARK_ROOT:-}/etc/config/nlbwmon"
	if [ -f "$_nlbw_cfg" ]; then
		if [ "$nlbwmon_lite" = 1 ]; then
			if [ -z "$(uci -q get equipe_perf.settings.saved_nlbw_compress 2>/dev/null || true)" ]; then
				uci -q set "equipe_perf.settings.saved_nlbw_compress=$(uci -q get nlbwmon.@nlbwmon[0].compress_interval 2>/dev/null || echo 24h)"
				uci -q set "equipe_perf.settings.saved_nlbw_limit=$(uci -q get nlbwmon.@nlbwmon[0].database_limit 2>/dev/null || echo 10000)"
				uci commit equipe_perf 2>/dev/null || true
			fi
			uci -q set nlbwmon.@nlbwmon[0].compress_interval=1h
			uci -q set nlbwmon.@nlbwmon[0].database_limit=2000
			uci commit nlbwmon 2>/dev/null || true
		elif [ "$prev_nlbw_lite" = "1" ]; then
			_nlbw_sc="$(uci -q get equipe_perf.settings.saved_nlbw_compress 2>/dev/null || echo 24h)"
			_nlbw_sl="$(uci -q get equipe_perf.settings.saved_nlbw_limit 2>/dev/null || echo 10000)"
			uci -q set "nlbwmon.@nlbwmon[0].compress_interval=$_nlbw_sc"
			uci -q set "nlbwmon.@nlbwmon[0].database_limit=$_nlbw_sl"
			uci commit nlbwmon 2>/dev/null || true
		fi
		if [ "$nlbwmon_lite" != "$prev_nlbw_lite" ] && [ "$_perf_is_ap" != "1" ] && \
		   [ "$(uci -q get equipe_dashboard.nlbwmon.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
		   [ -x /etc/init.d/nlbwmon ] && { pidof nlbwmon >/dev/null 2>&1 || /etc/init.d/nlbwmon enabled >/dev/null 2>&1; }; then
			/etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
		fi
	fi

	if [ -n "$igmp_snooping" ]; then
		case "$igmp_snooping" in 1|true) igmp_val=1 ;; *) igmp_val=0 ;; esac
		if command -v ark_set_igmp_snooping >/dev/null 2>&1; then
			ark_set_igmp_snooping "$igmp_val"
		else
			uci -q set "network.lan.igmp_snooping=$igmp_val"
			uci commit network 2>/dev/null || true
			[ -f /sys/class/net/br-lan/bridge/multicast_snooping ] && echo "$igmp_val" > /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || true
		fi
	fi

	[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune start >/dev/null 2>&1 || true

	echo ok
}



system_processes_telemetry() {
	if [ -x "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" ]; then
		"${ARK_ROOT}/usr/sbin/equipe-dashboard-control" system-processes-telemetry
		return $?
	elif [ -x "${ARK_LIB_DIR}/../sbin/equipe-dashboard-control" ]; then
		"${ARK_LIB_DIR}/../sbin/equipe-dashboard-control" system-processes-telemetry
		return $?
	elif [ -x /usr/sbin/equipe-dashboard-control ]; then
		/usr/sbin/equipe-dashboard-control system-processes-telemetry
		return $?
	fi
	printf '{"ok":true,"mem_total_kb":0,"mem_avail_kb":0,"htop_installed":false,"cpu_total_ticks":0,"cores":1,"total_count":0,"running_count":0,"sleeping_count":0,"top_rss":[],"processes":[]}\n'
}

system_memory_purge() {
	local free_kb sp_logf
	sync
	echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
	rm -f /tmp/speedify*.log.1 /tmp/speedify-logs/*.log.1 /tmp/*.tmp /tmp/ark-router-*.log 2>/dev/null || true
	if [ "$(uci -q get equipe_perf.settings.speedify_log_cap 2>/dev/null || echo 0)" = "1" ]; then
		for sp_logf in /tmp/speedify-logs/* /tmp/ark-speedify-*.log; do
			[ -f "$sp_logf" ] && [ "$(wc -c < "$sp_logf" 2>/dev/null | tr -d ' ' || echo 0)" -gt 2097152 ] && : > "$sp_logf"
		done
	fi
	free_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	printf '{"ok":true,"mem_available_kb":%s}\n' "$free_kb"
}

system_storage_purge() {
	local overlay_total overlay_free
	sync
	rm -rf /var/cache/apk/* /tmp/apk* /tmp/opkg-lists/* /tmp/luci-modulecache/* 2>/dev/null || true
	zerotier_ram_compress >/dev/null 2>&1 || true
	if [ -d /etc/ark-router/speedify/runtime ]; then
		rm -f /etc/ark-router/speedify/runtime/*.lastGood* 2>/dev/null || true
	fi
	overlay_total="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')"
	case "$overlay_total" in ''|*[!0-9]*) overlay_total=65536 ;; esac
	rm -f /tmp/*.tmp /tmp/*.log.1 2>/dev/null || true
	sync
	overlay_free="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	case "$overlay_free" in ''|*[!0-9]*) overlay_free=0 ;; esac
	printf '{"ok":true,"overlay_free_kb":%s,"overlay_total_kb":%s}\n' "$overlay_free" "$overlay_total"
}


zram_status_json() {
	local mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 262144)"
	local mem_avail_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	local mem_total_mb=$((mem_total_kb / 1024))
	local mem_avail_mb=$((mem_avail_kb / 1024))
	local cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	[ "$cpu_cores" -ge 1 ] 2>/dev/null || cpu_cores=1
	local cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
	local is_low_end_mips=0
	case "$cpu_arch" in
		mips*) [ "$cpu_cores" -le 1 ] && is_low_end_mips=1 ;;
	esac

	local supported=0
	if [ -b /dev/zram0 ] || [ -d /sys/module/zram ] || [ -f "/lib/modules/$(uname -r 2>/dev/null)/zram.ko" ] || apk list -I 2>/dev/null | grep -q kmod-zram || opkg list-installed 2>/dev/null | grep -q kmod-zram; then
		supported=1
	fi

	local active=0
	local zram_size_mb=0
	local zram_used_mb=0
	if grep -q zram /proc/swaps 2>/dev/null; then
		active=1
		local swap_line="$(grep zram /proc/swaps 2>/dev/null | head -n 1)"
		local swap_size_kb="$(echo "$swap_line" | awk '{print $3}')"
		local swap_used_kb="$(echo "$swap_line" | awk '{print $4}')"
		[ -n "$swap_size_kb" ] && zram_size_mb=$((swap_size_kb / 1024))
		[ -n "$swap_used_kb" ] && zram_used_mb=$((swap_used_kb / 1024))
	fi

	local is_high_ram=0
	[ "$mem_total_mb" -ge 512 ] && is_high_ram=1

	local is_low_ram=0
	[ "$mem_total_mb" -le 256 ] && is_low_ram=1

	local recommendation="recommended"
	if [ "$is_high_ram" = 1 ]; then
		recommendation="unnecessary"
	elif [ "$is_low_end_mips" = 1 ]; then
		recommendation="caution_weak_cpu"
	fi

	local swappiness="$(sysctl -n vm.swappiness 2>/dev/null || echo 60)"

	printf '{"supported":%s,"active":%s,"mem_total_mb":%d,"mem_avail_mb":%d,"cpu_cores":%d,"is_low_end_mips":%s,"is_high_ram":%s,"is_low_ram":%s,"recommendation":"%s","zram_size_mb":%d,"zram_used_mb":%d,"swappiness":%d}\n' \
		"$(bool "$supported")" "$(bool "$active")" "$mem_total_mb" "$mem_avail_mb" "$cpu_cores" "$(bool "$is_low_end_mips")" "$(bool "$is_high_ram")" "$(bool "$is_low_ram")" "$recommendation" "$zram_size_mb" "$zram_used_mb" "$swappiness"
}

zram_toggle() {
	local state="${1:-0}" _perf_cfg _ram_auto
	case "$state" in 1|true) state=1 ;; *) state=0 ;; esac
	local mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 262144)"
	local cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	local cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
	local is_low_end_mips=0
	case "$cpu_arch" in
		mips*) [ "$cpu_cores" -le 1 ] && is_low_end_mips=1 ;;
	esac

	_perf_cfg="${ARK_ROOT:-}/etc/config/equipe_perf"
	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "$_perf_cfg" ] || touch "$_perf_cfg"
	uci -q set equipe_perf.settings=performance
	_ram_auto="$(uci -q get equipe_perf.settings.ram_autopurge 2>/dev/null || echo 0)"

	if [ "$state" = 1 ]; then
		ark_clear_feature_user_disabled zram || true
		if ! grep -q zram /proc/swaps 2>/dev/null; then
			modprobe zram num_devices=1 2>/dev/null || true
			if [ -b /dev/zram0 ]; then
				echo lz4 > /sys/block/zram0/comp_algorithm 2>/dev/null || echo zstd > /sys/block/zram0/comp_algorithm 2>/dev/null || true
				local zram_size_bytes=$((mem_total_kb * 1024 / 2))
				if [ "$is_low_end_mips" = 1 ] && [ "$zram_size_bytes" -gt 33554432 ]; then
					zram_size_bytes=33554432
				fi
				echo $zram_size_bytes > /sys/block/zram0/disksize 2>/dev/null || true
				mkswap /dev/zram0 >/dev/null 2>&1 || true
				swapon -p 10 /dev/zram0 >/dev/null 2>&1 || true
			fi
		fi

		if [ -z "${ARK_ROOT:-}" ] && ! grep -q zram /proc/swaps 2>/dev/null; then
			uci -q set equipe_perf.settings.zram_enabled='0'
			uci commit equipe_perf 2>/dev/null || true
			echo "Falha ao ativar ZRAM: módulo kmod-zram ou /dev/zram0 indisponível neste kernel." >&2
			return 3
		fi

		if [ "$is_low_end_mips" = 1 ]; then
			sysctl -q -w vm.swappiness=15 2>/dev/null || true
		elif [ "$_ram_auto" = "1" ]; then
			sysctl -q -w vm.swappiness=30 2>/dev/null || true
		else
			sysctl -q -w vm.swappiness=60 2>/dev/null || true
		fi

		uci -q set equipe_perf.settings.zram_enabled='1'
		uci commit equipe_perf 2>/dev/null || true
	else
		if grep -q zram /proc/swaps 2>/dev/null; then
			swapoff /dev/zram0 2>/dev/null || true
			echo 1 > /sys/block/zram0/reset 2>/dev/null || true
		fi
		uci -q set equipe_perf.settings.zram_enabled='0'
		uci commit equipe_perf 2>/dev/null || true
	fi
	rm -f /tmp/ark-features.cache /tmp/ark-perf-cache.ts 2>/dev/null || true
	echo ok
}

# -------------------------------------------------------------
# SUBSISTEMA DE HORÁRIO, NTP INTELIGENTE & FAKE RTC CLOCK PRESERVER
# -------------------------------------------------------------

get_ntp_status() {
	local s
	local cur_date="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '')"
	local cur_epoch="$(date +%s 2>/dev/null || echo 0)"
	local cur_tz="$(uci -q get system.@system[0].timezone || echo 'UTC')"
	local cur_zone="$(uci -q get system.@system[0].zonename || echo 'UTC')"
	local ntp_enabled="$(uci -q get system.ntp.enabled || echo 1)"
	local ntp_server="$(uci -q get system.ntp.enable_server || echo 0)"
	local intercept_enabled="$(uci -q get firewall.ark_ntp_intercept.enabled || echo 0)"

	local clock_saved=false
	if [ -f /etc/ark-clock.epoch ]; then
		clock_saved=true
	fi

	local servers=""
	local s_first=1
	for s in $(uci -q get system.ntp.server); do
		[ "$s_first" = 1 ] && s_first=0 || servers="$servers,"
		servers="$servers\"$(json_escape "$s")\""
	done

	cat <<EOF
{
  "date_formatted": "$(json_escape "$cur_date")",
  "epoch": $cur_epoch,
  "timezone": "$(json_escape "$cur_tz")",
  "zonename": "$(json_escape "$cur_zone")",
  "ntp_enabled": $([ "$ntp_enabled" = "1" ] && echo true || echo false),
  "server_active": $([ "$ntp_server" = "1" ] && echo true || echo false),
  "intercept_active": $([ "$intercept_enabled" = "1" ] && echo true || echo false),
  "clock_preserver_active": $clock_saved,
  "servers": [$servers]
}
EOF
}

ntp_sync_browser() {
	local target_epoch="$1"
	local target_tz_name="$2"
	local target_offset_min="$3"

	case "$target_epoch" in
		''|*[!0-9]*) ;;
		*)
			if [ "$target_epoch" -ge 1735689600 ]; then
				date -u -s "@$target_epoch" >/dev/null 2>&1 || true
				mkdir -p /etc
				printf '%s\n' "$target_epoch" > /etc/ark-clock.epoch
			fi
			;;
	esac

	if [ -n "$target_tz_name" ]; then
		local posix_tz=""
		case "$target_tz_name" in
			America/Sao_Paulo|America/Fortaleza|America/Recife|America/Bahia|America/Belem|America/Maceio|America/Araguaina)
				posix_tz="<-03>3"
				target_tz_name="America/Sao_Paulo"
				;;
			America/Manaus|America/Cuiaba|America/Campo_Grande|America/Porto_Velho|America/Boa_Vista)
				posix_tz="<-04>4"
				;;
			America/Rio_Branco)
				posix_tz="<-05>5"
				;;
			America/Noronha)
				posix_tz="<-02>2"
				;;
			UTC|Etc/UTC)
				posix_tz="UTC"
				;;
			*)
				if [ -n "$target_offset_min" ]; then
					case "$target_offset_min" in
						''|*[!0-9-]*) ;;
						*)
							local abs_min=0 sign_disp="" sign_posix="" tz_h=0 tz_m=0
							if [ "$target_offset_min" -gt 0 ] 2>/dev/null; then
								abs_min="$target_offset_min"
								sign_disp="-"
								sign_posix=""
							elif [ "$target_offset_min" -lt 0 ] 2>/dev/null; then
								abs_min=$(( -target_offset_min ))
								sign_disp="+"
								sign_posix="-"
							fi
							if [ "$abs_min" -eq 0 ]; then
								posix_tz="UTC"
							else
								tz_h=$(( abs_min / 60 ))
								tz_m=$(( abs_min % 60 ))
								if [ "$tz_m" -eq 0 ]; then
									posix_tz="$(printf '<%s%02d>%s%d' "$sign_disp" "$tz_h" "$sign_posix" "$tz_h")"
								else
									posix_tz="$(printf '<%s%02d%02d>%s%d:%02d' "$sign_disp" "$tz_h" "$tz_m" "$sign_posix" "$tz_h" "$tz_m")"
								fi
							fi
							;;
					esac
				fi
				;;
		esac

		if [ -n "$posix_tz" ]; then
			uci -q set system.@system[0].zonename="$target_tz_name"
			uci -q set system.@system[0].timezone="$posix_tz"
			uci commit system
		fi
	fi

	echo 'ok'
}

ntp_configure_smart() {
	uci -q set system.ntp=timeserver
	uci -q set system.ntp.enabled='1'
	uci -q set system.ntp.enable_server='1'
	uci -q delete system.ntp.server
	uci add_list system.ntp.server='a.st1.ntp.br'
	uci add_list system.ntp.server='b.st1.ntp.br'
	uci add_list system.ntp.server='time.cloudflare.com'
	uci add_list system.ntp.server='time.google.com'
	uci commit system

	uci -q delete firewall.ark_ntp_intercept
	uci set firewall.ark_ntp_intercept=redirect
	uci set firewall.ark_ntp_intercept.name='Interceptar NTP UDP 123'
	uci set firewall.ark_ntp_intercept.src='lan'
	uci set firewall.ark_ntp_intercept.proto='udp'
	uci set firewall.ark_ntp_intercept.src_dport='123'
	uci set firewall.ark_ntp_intercept.dest_port='123'
	uci set firewall.ark_ntp_intercept.target='DNAT'
	uci set firewall.ark_ntp_intercept.enabled='1'
	uci commit firewall

	if [ -x /etc/init.d/ark-clock-preserver ]; then
		/etc/init.d/ark-clock-preserver enable >/dev/null 2>&1 || true
		/etc/init.d/ark-clock-preserver start >/dev/null 2>&1 || true
	fi

	(
		/etc/init.d/sysntpd restart >/dev/null 2>&1 || true
		if command -v fw4 >/dev/null 2>&1; then
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		elif command -v fw3 >/dev/null 2>&1; then
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		fi
	) </dev/null >/dev/null 2>&1 &

	echo 'ok'
}

ntp_intercept_toggle() {
	local state="$1"
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "Interceptação NTP indisponível em modo AP/HUB." >&2
		return 3
	fi
	case "$state" in
		1|true) state=1 ;;
		*) state=0 ;;
	esac

	if [ "$state" = "1" ] && [ -z "$(uci -q get firewall.ark_ntp_intercept 2>/dev/null || true)" ]; then
		uci -q set firewall.ark_ntp_intercept=redirect
		uci -q set firewall.ark_ntp_intercept.name='Interceptar NTP UDP 123'
		uci -q set firewall.ark_ntp_intercept.src='lan'
		uci -q set firewall.ark_ntp_intercept.proto='udp'
		uci -q set firewall.ark_ntp_intercept.src_dport='123'
		uci -q set firewall.ark_ntp_intercept.dest_port='123'
		uci -q set firewall.ark_ntp_intercept.target='DNAT'
	fi
	uci -q set "firewall.ark_ntp_intercept.enabled=$state"
	uci commit firewall

	if command -v fw4 >/dev/null 2>&1 || command -v fw3 >/dev/null 2>&1; then
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi

	echo 'ok'
}

time_save_clock() {
	local cur_epoch="$(date +%s 2>/dev/null || echo 0)"
	local cur_year="$(date +%Y 2>/dev/null || echo 0)"
	case "$cur_epoch" in ''|*[!0-9]*) cur_epoch=0 ;; esac
	case "$cur_year" in ''|*[!0-9]*) cur_year=0 ;; esac
	if [ "$cur_year" -ge 2025 ] && [ "$cur_epoch" -ge 1735689600 ]; then
		mkdir -p /etc
		printf '%s\n' "$cur_epoch" > /etc/ark-clock.epoch
		echo 'ok'
	else
		echo 'clock_invalid'
	fi
}

handle_system() {
	action="$1"
	[ -n "$action" ] || { echo "Uso: $0 <comando> [args...]" >&2; exit 1; }
	case "$action" in
	system-perf-status)
		system_perf_status_json
		;;
	system-perf-save)
		shift
		rm -f /tmp/ark-perf-cache.ts 2>/dev/null || true
		system_perf_save "$@"
		;;
	ram-purge-now)
		sync
		echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
		rm -f /tmp/ark-perf-cache.ts 2>/dev/null || true
		mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
		mem_avail_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
		printf '{"ok":true,"mem_total_kb":%s,"mem_avail_kb":%s}\n' "$mem_total_kb" "$mem_avail_kb"
		;;
	dmz-status)
		dmz_status_json
		;;
	dmz-set)
		shift
		dmz_set "$@"
		;;
	upnp-status)
		upnp_status_json
		;;
	upnp-toggle)
		shift
		if ark_is_satellite_or_ap || ark_is_hub_mode; then
			echo "UPnP indisponível em modo AP/HUB." >&2
			exit 3
		fi
		state="${1:-0}"
		case "$state" in 1|true) state=1 ;; *) state=0 ;; esac
		if [ "$state" = 1 ]; then
			if [ -z "${ARK_ROOT:-}" ] && [ ! -x /etc/init.d/miniupnpd ] && ! command -v miniupnpd >/dev/null 2>&1; then
				echo "Serviço miniupnpd não instalado neste roteador. Instale UPnP na Central de Recursos." >&2
				exit 3
			fi
			uci -q set upnpd.config=upnpd
			uci -q set upnpd.config.enabled='1'
			uci -q set upnpd.config.enable_upnp='1'
			uci -q set upnpd.config.enable_natpmp='1'
			[ -n "$(uci -q get upnpd.config.secure_mode)" ] || uci -q set upnpd.config.secure_mode='1'
			[ -n "$(uci -q get upnpd.config.use_stun)" ] || uci -q set upnpd.config.use_stun='1'
			[ -n "$(uci -q get upnpd.config.stun_host)" ] || uci -q set upnpd.config.stun_host='stun.cloudflare.com'
			uci -q set upnpd.config.upnp_lease_file='/var/run/miniupnpd.leases'
			_ark_upnp_set_external_iface
			uci commit upnpd 2>/dev/null || true
			ark_clear_feature_user_disabled upnp || true
			_ark_upnp_ensure_fw4_resync
			[ -x /etc/init.d/miniupnpd ] && { /etc/init.d/miniupnpd enable >/dev/null 2>&1 || true; /etc/init.d/miniupnpd restart >/dev/null 2>&1 || true; }
		else
			uci -q set upnpd.config.enabled='0'
			uci -q set upnpd.config.enable_upnp='0'
			uci -q set upnpd.config.enable_natpmp='0'
			uci commit upnpd 2>/dev/null || true
			uci -q set equipe_dashboard.upnp=feature
			uci -q set equipe_dashboard.upnp.user_disabled='1'
			uci commit equipe_dashboard 2>/dev/null || true
			[ -x /etc/init.d/miniupnpd ] && { /etc/init.d/miniupnpd stop >/dev/null 2>&1 || true; /etc/init.d/miniupnpd disable >/dev/null 2>&1 || true; }
		fi
		echo ok
		;;
	upnp-save)
		shift
		upnp_save "$@"
		;;
	upnp-delete-lease)
		shift
		upnp_delete_lease "$@"
		;;
	upnp-clear-leases)
		upnp_clear_leases
		;;
	upnp-restart)
		[ -x /etc/init.d/miniupnpd ] && /etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
		echo ok
		;;
	nat-status)
		nat_status_json
		;;
	nat-fullcone-set)
		shift
		nat_fullcone_set "$@"
		;;
	nat-stun-probe)
		shift
		nat_stun_probe_json "$@"
		;;
	zram-status)
		zram_status_json
		;;
	zram-toggle)
		shift
		zram_toggle "$@"
		;;
	dns-turbo-status)
		dns_turbo_status_json
		;;
	dns-turbo-save)
		shift
		rm -f /tmp/ark-perf-cache.ts 2>/dev/null || true
		dns_turbo_save "$@"
		;;
	dns-turbo-doh)
		shift
		rm -f /tmp/ark-perf-cache.ts 2>/dev/null || true
		dns_turbo_doh_toggle "$@"
		;;
	dns-turbo-benchmark)
		shift
		dns_turbo_benchmark_json "$@"
		;;
	network-capacity-status)
		network_capacity_status_json
		;;
	network-capacity-save)
		shift
		network_capacity_save "$@"
		;;
	system-processes-telemetry)
		system_processes_telemetry
		;;
	system-memory-purge)
		rm -f /tmp/ark-perf-cache.ts 2>/dev/null || true
		system_memory_purge
		;;
	system-storage-purge)
		system_storage_purge
		;;
	hardware-tune)
		if [ -x /etc/init.d/ark-hardware-tune ]; then
			/etc/init.d/ark-hardware-tune start
		fi
		printf '{"ok":true,"message":"Hardware tuning applied"}\n'
		;;
	fast-targets)
		count="${2:-8}"
		case "$count" in ''|*[!0-9]*) count=8 ;; esac
		target_wan="${3:-}"
		case "$target_wan" in -*|*[!a-zA-Z0-9_-]*) target_wan="" ;; esac
		token="YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm"
		source_ip=""
		source_dev=""
		if [ -n "$target_wan" ]; then
			ft_st="$(ubus call "network.interface.$target_wan" status 2>/dev/null || true)"
			source_ip="$(printf '%s' "$ft_st" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
			if [ -z "$source_ip" ]; then
				source_ip="$(printf '%s' "$ft_st" | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
			fi
			if [ -z "$source_ip" ]; then
				for ft_v6 in "${target_wan}6" "${target_wan}_6"; do
					source_ip="$(ubus call "network.interface.$ft_v6" status 2>/dev/null | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
					[ -n "$source_ip" ] && break
				done
			fi
			source_dev="$(printf '%s' "$ft_st" | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
		fi
		fast_meta=""
		ft_bind="${source_ip:-$source_dev}"
		if [ -n "$ft_bind" ] && command -v curl >/dev/null 2>&1; then
			fast_meta="$(curl -s --interface "$ft_bind" --max-time 4 "https://api.fast.com/netflix/speedtest/v2?https=true&token=${token}&urlCount=${count}" 2>/dev/null || true)"
		fi
		if [ -z "$fast_meta" ]; then
			bind_arg=""
			[ -n "$source_ip" ] && bind_arg="--bind-address=$source_ip"
			fast_meta="$(ark_wget_tls $bind_arg -T 4 -qO- "https://api.fast.com/netflix/speedtest/v2?https=true&token=${token}&urlCount=${count}" 2>/dev/null || true)"
		fi
		if [ -z "$fast_meta" ]; then
			fast_meta="$(ark_wget_tls -T 4 -qO- "https://api.fast.com/netflix/speedtest/v2?https=true&token=${token}&urlCount=${count}" 2>/dev/null || true)"
		fi
		if [ -n "$fast_meta" ]; then
			printf '%s\n' "$fast_meta"
		else
			printf '{"client":{},"targets":[]}\n'
		fi
		exit 0
		;;
	https-redirect)
		case "$2" in 0|1) ;; *) echo 'Preferencia HTTPS invalida' >&2; exit 2 ;; esac
		if [ "$2" = 1 ]; then
			cert="$(uci -q get uhttpd.main.cert)"; key="$(uci -q get uhttpd.main.key)"
			[ -n "$(uci -q get uhttpd.main.listen_https)" ] && [ -r "$cert" ] && [ -r "$key" ] || { echo 'HTTPS ou certificado indisponivel' >&2; exit 3; }
		fi
		uci -q set "uhttpd.main.redirect_https=$2"; uci commit uhttpd
		(sleep 1; /etc/init.d/uhttpd restart) >/dev/null 2>&1 &
		echo ok
		;;
	asu-check-status)
		val="$(uci -q get attendedsysupgrade.client.login_check_for_upgrades || echo '0')"
		case "$val" in
			1) printf '{"enabled":true,"status":"enabled"}\n' ;;
			*) printf '{"enabled":false,"status":"disabled"}\n' ;;
		esac
		;;
	asu-check-toggle)
		case "$2" in 0|1) ;; *) echo 'Preferencia invalida' >&2; exit 2 ;; esac
		if [ "$2" = "1" ] && [ ! -f "${ARK_ROOT:-}/usr/share/luci/menu.d/luci-app-attendedsysupgrade.json" ]; then
			echo 'Attended Sysupgrade removido neste firmware para proteger o Kernel ARK.' >&2
			exit 1
		fi
		if [ "$2" = "0" ] && [ ! -f "${ARK_ROOT:-}/etc/config/attendedsysupgrade" ]; then
			echo ok
			exit 0
		fi
		mkdir -p "${ARK_ROOT:-}/etc/config"
		[ -f "${ARK_ROOT:-}/etc/config/attendedsysupgrade" ] || touch "${ARK_ROOT:-}/etc/config/attendedsysupgrade"
		uci -q ${ARK_ROOT:+-c "${ARK_ROOT}/etc/config"} set "attendedsysupgrade.client=client"
		uci -q ${ARK_ROOT:+-c "${ARK_ROOT}/etc/config"} set "attendedsysupgrade.client.login_check_for_upgrades=$2"
		uci -q ${ARK_ROOT:+-c "${ARK_ROOT}/etc/config"} commit attendedsysupgrade
		echo ok
		;;
	cleanup-orphan-leds)
		cleanup_orphan_leds
		echo 'ok'
		;;
	get-led-hardware-info)
		get_led_hardware_info
		;;
	set-led-preset)
		set_led_preset "${2:-smart}"
		;;
	set-led-rgb-color|set-led-color)
		set_led_rgb_color "$2" "$3" "$4"
		;;
	get-led-status)
		get_led_status
		;;
	led-detect-topology)
		ark_led_detect_topology
		;;
	led-calibrate-curves)
		ark_led_calibrate_curves
		echo 'ok'
		;;
	set-led-effect)
		ark_led_set_effect "$2" "$3" "$4" "$5"
		;;
	set-led-speed)
		ark_led_set_speed "$2"
		;;
	system-hardware-info)
		get_system_hardware_info
		;;
	system-hardware-auto-tune)
		system_hardware_auto_tune
		;;
	update-led-alert)
		update_led_alert
		;;
	update-wan-led)
		update_wan_led
		;;
	transmission-harden)
		ark_harden_transmission_config
		echo ok
		;;
	transmission-audit)
		cfg="/etc/config/transmission"
		[ -n "${ARK_ROOT}" ] && cfg="${ARK_ROOT}/etc/config/transmission"
		if [ ! -f "$cfg" ]; then
			printf '{"installed":false}\n'
		else
			port_fwd="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get transmission.@transmission[0].port_forwarding_enabled || echo 1)"
			enc="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get transmission.@transmission[0].encryption || echo 0)"
			lpd="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get transmission.@transmission[0].lpd_enabled || echo 1)"
			utp="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get transmission.@transmission[0].utp_enabled || echo true)"
			p_torrent="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get transmission.@transmission[0].peer_limit_per_torrent || echo 250)"
			printf '{"installed":true,"port_forwarding_enabled":"%s","encryption":"%s","lpd_enabled":"%s","utp_enabled":"%s","peer_limit_per_torrent":"%s"}\n' \
				"$(json_escape "$port_fwd")" "$(json_escape "$enc")" "$(json_escape "$lpd")" "$(json_escape "$utp")" "$(json_escape "$p_torrent")"
		fi
		;;
	safe-storage-reboot)
		ark_safe_storage_reboot
		echo ok
		;;
	ntp-status)
		get_ntp_status
		;;
	ntp-sync-browser)
		ntp_sync_browser "$2" "$3" "$4"
		;;
	ntp-configure-smart)
		ntp_configure_smart
		;;
	ntp-intercept-toggle)
		ntp_intercept_toggle "$2"
		;;
	time-save-clock|clock-save)
		time_save_clock
		;;

	*)
		echo "Acao Sistema desconhecida: $action" >&2
		exit 1
		;;
	esac
}

if [ "$(basename "$0")" = "system.sh" ]; then
	handle_system "$@"
fi
