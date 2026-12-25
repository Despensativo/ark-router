#!/bin/sh
# /usr/lib/ark/modules/network_ipv6_mwan.sh - ARK Router AutoWAN, IPv6 & Multi-WAN Submodule
# Strict POSIX BusyBox ash compliant submodule sourced by network.sh.

[ -z "${_ARK_NETWORK_IPV6_MWAN_SH_LOADED:-}" ] || return 0
_ARK_NETWORK_IPV6_MWAN_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/sqm.sh" ] && . "${ARK_LIB_DIR}/modules/sqm.sh"
[ -f "${ARK_LIB_DIR}/modules/starlink.sh" ] && . "${ARK_LIB_DIR}/modules/starlink.sh"
[ -f "${ARK_LIB_DIR}/modules/port_topology.sh" ] && . "${ARK_LIB_DIR}/modules/port_topology.sh"
[ -f "${ARK_LIB_DIR}/modules/rrm.sh" ] && . "${ARK_LIB_DIR}/modules/rrm.sh"

ark_net_has_active_wifi_ssid() {
	local w_sec w_mode w_dis r_dev r_dis
	for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		w_mode="$(uci -q get "wireless.$w_sec.mode" 2>/dev/null || echo 'ap')"
		[ -z "$w_mode" ] || [ "$w_mode" = "ap" ] || continue
		w_dis="$(uci -q get "wireless.$w_sec.disabled" 2>/dev/null || echo '0')"
		[ "$w_dis" != "1" ] || continue
		r_dev="$(uci -q get "wireless.$w_sec.device" 2>/dev/null || true)"
		if [ -n "$r_dev" ]; then
			r_dis="$(uci -q get "wireless.$r_dev.disabled" 2>/dev/null || echo '0')"
			[ "$r_dis" != "1" ] || continue
		fi
		return 0
	done
	return 1
}

autowan_can_convert() {
	local p iface
	local port="$1"
	# Porta 1 / lan1 eh sagrada como porta mestre de resgate/administracao local
	[ "$port" != "1" ] && [ "$port" != "lan1" ] && [ "$port" != "port1" ] || return 1

	# 1. Se ha Wi-Fi ativo (radio + wifi-iface AP habilitados), e 100% seguro converter porta secundaria (WAN-05)
	if ark_net_has_active_wifi_ssid; then
		return 0
	fi

	# 2. Se Wi-Fi desligado, checa se há outra porta LAN com cabo ativo
	# Suporte a swconfig (ex: D-Link DGL-5500 12.1)
	if command -v swconfig >/dev/null 2>&1 && swconfig dev switch0 show >/dev/null 2>&1; then
		local lan_links=0
		for p in 1 2 3 4; do
			if [ "$p" != "$port" ] && swconfig dev switch0 port "$p" get link 2>/dev/null | grep -q "link:up"; then
				lan_links=$((lan_links + 1))
			fi
		done
		[ "$lan_links" -ge 1 ] && return 0
	fi

	# Suporte a DSA (ex: Predator W6X 73.1)
	local dsa_lan_links=0
	for iface in lan1 lan2 lan3 lan4; do
		if [ "$iface" != "$port" ] && [ -f "/sys/class/net/$iface/operstate" ]; then
			[ "$(cat "/sys/class/net/$iface/operstate")" = "up" ] && dsa_lan_links=$((dsa_lan_links + 1))
		fi
	done
	[ "$dsa_lan_links" -ge 1 ] && return 0

	# Sem Wi-Fi e sem outra porta LAN: protege contra lockout
	return 1
}

get_physical_wan_dev() {
	if command -v ark_port_native_wan_dev >/dev/null 2>&1; then
		ark_port_native_wan_dev
		return 0
	fi
	if is_swconfig; then
		ark_board_switch_wan_port
	else
		local board_wan=""
		if [ -f /etc/board.json ] && command -v jsonfilter >/dev/null 2>&1; then
			board_wan="$(jsonfilter -i /etc/board.json -e '@.network.wan.device' 2>/dev/null || jsonfilter -i /etc/board.json -e '@.network.wan.ports[0]' 2>/dev/null || true)"
		fi
		case "$board_wan" in
			''|lan[1-4]) board_wan="" ;;
		esac
		if [ -n "$board_wan" ]; then
			echo "$board_wan"
			return 0
		fi
		local d="$(uci -q get network.wan.ark_phys_port || uci -q get network.wan.device || uci -q get network.wan.ifname || true)"
		case "$d" in
			''|lan[1-4])
				if [ -e /sys/class/net/eth1 ]; then
					echo "eth1"
				elif [ -e /sys/class/net/wan ]; then
					echo "wan"
				elif [ -e /sys/class/net/lan5 ]; then
					echo "lan5"
				elif [ -e /sys/class/net/port5 ]; then
					echo "port5"
				else
					echo "${d:-eth1}"
				fi
				;;
			*)
				echo "$d"
				;;
		esac
	fi
}

autowan_can_convert_wan_json() {
	local w iface p sw_name sw_wan_p lan_ports_raw tok sys_net
	local wan_dev carrier="false" has_other_wan="false" has_lan_access="false" wan_as_lan="false"
	wan_dev="$(get_physical_wan_dev)"
	sys_net="${ARK_ROOT:-}/sys/class/net"

	# Checa se a porta WAN fisica tem link/cabo conectado (dinamico via board.json/UCI - L3-P0-208)
	if is_swconfig; then
		sw_name="$(uci -q get network.@switch[0].name 2>/dev/null || echo switch0)"
		sw_wan_p="$wan_dev"
		case "$sw_wan_p" in
			''|*[!0-9]*) sw_wan_p="$(ark_board_switch_wan_port)" ;;
		esac
		if [ -n "$sw_wan_p" ] && swconfig dev "$sw_name" port "$sw_wan_p" get link 2>/dev/null | grep -q "link:up"; then
			carrier="true"
		fi
	else
		if [ -f "${sys_net}/$wan_dev/operstate" ] && [ "$(cat "${sys_net}/$wan_dev/operstate" 2>/dev/null)" = "up" ]; then
			carrier="true"
		elif [ -f "${sys_net}/$wan_dev/carrier" ] && [ "$(cat "${sys_net}/$wan_dev/carrier" 2>/dev/null)" = "1" ]; then
			carrier="true"
		fi
	fi

	# Checa se ha outra WAN alem da WAN fisica principal
	for w in $(uci -q show network | grep '=interface' | cut -d. -f2 | cut -d= -f1 | grep -E '^wan[2-9][0-9]*$'); do
		local wp wd wa wdis
		wa="$(uci -q get "network.$w.auto" 2>/dev/null || echo 1)"
		wdis="$(uci -q get "network.$w.disabled" 2>/dev/null || echo 0)"
		[ "$wa" != "0" ] && [ "$wdis" != "1" ] || continue
		wp="$(uci -q get "network.$w.proto" || echo "")"
		wd="$(uci -q get "network.$w.device" || uci -q get "network.$w.ifname" || echo "")"
		if [ -n "$wp" ] && [ "$wp" != "none" ] && [ "$wp" != "dhcpv6" ] && [ -n "$wd" ]; then
			has_other_wan="true"
			break
		fi
	done

	# Checa se ha acesso LAN garantido (Wi-Fi AP ativo ou outra LAN cabeada conectada - WAN-05)
	if ark_net_has_active_wifi_ssid; then
		has_lan_access="true"
	else
		if is_swconfig; then
			sw_name="${sw_name:-$(uci -q get network.@switch[0].name 2>/dev/null || echo switch0)}"
			lan_ports_raw="$(ark_board_switch_role_ports lan 2>/dev/null || echo '1 2 3 4')"
			for tok in $lan_ports_raw; do
				case "$tok" in *t|*[!0-9]*) continue ;; esac
				[ "$tok" = "$sw_wan_p" ] && continue
				if swconfig dev "$sw_name" port "$tok" get link 2>/dev/null | grep -q "link:up"; then
					has_lan_access="true"
					break
				fi
			done
		else
			for iface in lan1 lan2 lan3 lan4; do
				if [ -f "${sys_net}/$iface/operstate" ] && [ "$(cat "${sys_net}/$iface/operstate" 2>/dev/null)" = "up" ]; then
					has_lan_access="true"
					break
				fi
			done
		fi
	fi

	[ "$(uci -q get network.autowan.wan_to_lan || echo 0)" = "1" ] && wan_as_lan="true"

	printf '{"wan_dev":"%s","carrier":%s,"has_other_wan":%s,"has_lan_access":%s,"wan_to_lan":%s}\n' \
		"$(json_escape "$wan_dev")" "$carrier" "$has_other_wan" "$has_lan_access" "$wan_as_lan"
}

system_network_mode_get() {
	local role="$(uci -q get equipe_dashboard.general.role || uci -q get equipe_dashboard.main.role || echo '')"
	local mode="$(uci -q get equipe_dashboard.main.network_mode || echo '')"
	local lan_proto="$(uci -q get network.lan.proto || echo 'static')"
	local lan_ip="$(uci -q get network.lan.ipaddr || echo '')"
	local lan_mask="$(uci -q get network.lan.netmask || echo '255.255.255.0')"
	local lan_gw="$(uci -q get network.lan.gateway || echo '')"
	local lan_dns="$(uci -q get network.lan.dns || echo '')"
	local rescue_ip="$(uci -q get network.rescue.ipaddr || echo '')"
	local dhcp_disabled="$(uci -q get dhcp.lan.ignore || echo '0')"

	if [ -z "$mode" ]; then
		if [ "$role" = "hub" ]; then
			mode="hub"
		elif [ "$role" = "secondary" ] || [ "$role" = "satellite" ]; then
			mode="ap"
		elif [ "$dhcp_disabled" = "1" ] && [ -n "$lan_gw" ]; then
			mode="ap"
		else
			mode="router"
		fi
	fi

	local current_ip="$(ip -4 addr show br-lan 2>/dev/null | grep 'inet ' | awk '{print $2}' | cut -d/ -f1 | head -n 1)"
	[ -n "$current_ip" ] || current_ip="$lan_ip"
	local current_gw="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
	[ -n "$current_gw" ] || current_gw="$lan_gw"
	if [ -z "$current_gw" ] || [ "$current_gw" = "$lan_ip" ]; then
		local wan_gw="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
		[ -n "$wan_gw" ] && current_gw="$wan_gw"
	fi

	local mesh_disabled="$(uci -q get wireless.extra_mesh_r1.disabled || echo '1')"
	local cur_mesh_id="$(uci -q get wireless.extra_mesh_r1.mesh_id || echo '')"
	local backhaul="cable"
	if [ "$mesh_disabled" = "0" ] && [ -n "$cur_mesh_id" ]; then
		backhaul="air"
	fi
	local master_ip="$(uci -q get equipe_dashboard.general.master_ip || echo "$lan_gw")"

	local wifi_enabled=0 w_sec w_dis r_dev r_dis
	for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		[ "$w_sec" = "extra_mesh_r1" ] && continue
		w_dis="$(uci -q get "wireless.$w_sec.disabled" || echo '0')"
		r_dev="$(uci -q get "wireless.$w_sec.device" || echo '')"
		r_dis="$( [ -n "$r_dev" ] && uci -q get "wireless.$r_dev.disabled" || echo '0' )"
		if [ "$w_dis" != "1" ] && [ "$r_dis" != "1" ]; then
			wifi_enabled=1
			break
		fi
	done

	printf '{"mode":"%s","role":"%s","backhaul":"%s","mesh_id":"%s","master_ip":"%s","lan_proto":"%s","lan_ip":"%s","current_ip":"%s","netmask":"%s","gateway":"%s","current_gw":"%s","dns":"%s","rescue_ip":"%s","dhcp_disabled":%s,"dhcp_enabled":%s,"wifi_enabled":%s}\n' \
		"$mode" "$role" "$backhaul" "$cur_mesh_id" "$master_ip" "$lan_proto" "$lan_ip" "$current_ip" "$lan_mask" "$lan_gw" "$current_gw" "$lan_dns" "$rescue_ip" "$([ "$dhcp_disabled" = "1" ] && echo true || echo false)" "$([ "$dhcp_disabled" = "1" ] && echo false || echo true)" "$([ "$wifi_enabled" = "1" ] && echo true || echo false)"
}

_ark_rescue_ip_collides() {
	local cand="$1" ap_ip="$2" ap_gw="$3" ap_proto="$4" cur_gw="$5"
	local c_sub="${cand%.*}" ip_sub="" gw_sub="" cur_sub=""
	[ -n "$ap_ip" ] && valid_ipv4 "$ap_ip" && ip_sub="${ap_ip%.*}"
	[ -n "$ap_gw" ] && valid_ipv4 "$ap_gw" && gw_sub="${ap_gw%.*}"
	[ -n "$cur_gw" ] && valid_ipv4 "$cur_gw" && cur_sub="${cur_gw%.*}"
	[ -n "$ap_ip" ] && { [ "$cand" = "$ap_ip" ] || [ "$c_sub" = "$ip_sub" ]; } && return 0
	[ -n "$ap_gw" ] && { [ "$cand" = "$ap_gw" ] || [ "$c_sub" = "$gw_sub" ]; } && return 0
	[ -n "$cur_sub" ] && [ "$c_sub" = "$cur_sub" ] && return 0
	if [ "$ap_proto" = "dhcp" ]; then
		case "$c_sub" in
			192.168.1|192.168.0) return 0 ;;
		esac
	fi
	return 1
}

_ark_pick_safe_rescue_ip() {
	local cand="$1" ap_ip="$2" ap_gw="$3" ap_proto="$4" cur_gw="" c
	if [ "$ap_proto" = "dhcp" ] && [ -z "${ARK_ROOT:-}" ]; then
		cur_gw="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
	fi
	if ! _ark_rescue_ip_collides "$cand" "$ap_ip" "$ap_gw" "$ap_proto" "$cur_gw"; then
		printf '%s' "$cand"
		return 0
	fi
	for c in 192.168.12.1 192.168.13.1 192.168.254.1; do
		if ! _ark_rescue_ip_collides "$c" "$ap_ip" "$ap_gw" "$ap_proto" "$cur_gw"; then
			printf '%s' "$c"
			return 0
		fi
	done
	printf '192.168.254.254'
}

system_network_mode_set() {
	local z v1_ports has_5 item new_v1 hub_wifi_policy w_sec br_sec v1_sec w_extra svc
	local target_mode="$1"
	local ap_ip_proto="${2:-dhcp}"
	local ap_ip="${3:-}"
	local ap_mask="${4:-255.255.255.0}"
	local ap_gw="${5:-}"
	local ap_dns="${6:-}"
	local router_dhcp_enabled="${2:-1}"
	if [ "$ap_ip_proto" = "dhcp" ]; then
		hub_wifi_policy="${3:-keep}"
	else
		hub_wifi_policy="${7:-keep}"
	fi

	local default_rescue_ip="192.168.12.1"
	if [ -f /tmp/sysinfo/board_name ] && grep -qi "predator" /tmp/sysinfo/board_name 2>/dev/null; then
		default_rescue_ip="192.168.73.1"
	elif [ "$(uci -q get network.lan.proto)" = "static" ] && [ -n "$(uci -q get network.lan.ipaddr)" ]; then
		default_rescue_ip="$(uci -q get network.lan.ipaddr)"
	fi
	local saved_rescue="$(uci -q get network.rescue.ipaddr || echo "")"
	[ -n "$saved_rescue" ] && default_rescue_ip="$saved_rescue"

	if [ "$target_mode" = "ap" ] || [ "$target_mode" = "hub" ]; then
		# L3-P0-210: validar ap_ip/ap_mask/ap_gw/ap_dns ANTES de qualquer mutacao UCI
		if [ "$ap_ip_proto" = "static" ]; then
			valid_ipv4 "$ap_ip" && valid_ipv4 "$ap_mask" || { echo 'IP ou mascara estatica invalida para modo AP/HUB' >&2; return 2; }
			[ -z "$ap_gw" ] || valid_ipv4 "$ap_gw" || { echo 'Gateway invalido para modo AP/HUB' >&2; return 2; }
			if [ -n "$ap_dns" ]; then
				local _dns_tok
				for _dns_tok in $(printf '%s' "$ap_dns" | tr ',;' '  '); do
					valid_ip "$_dns_tok" || { echo "DNS invalido para modo AP/HUB: $_dns_tok" >&2; return 2; }
				done
			fi
		fi

		# SYS-05: salvar snapshot pre-bridge (apenas na primeira transicao a partir de router)
		local cur_net_mode _init_root="${ARK_ROOT:-}"
		cur_net_mode="$(uci -q get equipe_dashboard.main.network_mode 2>/dev/null || echo 'router')"
		if [ "$cur_net_mode" != "ap" ] && [ "$cur_net_mode" != "hub" ]; then
			local _pre_lan_ip _pre_lan_mask _pre_val _pre_ip6a _pre_ntp
			uci -q set equipe_dashboard.pre_bridge=pre_bridge
			_pre_lan_ip="$(uci -q get network.lan.ipaddr 2>/dev/null || true)"
			_pre_lan_mask="$(uci -q get network.lan.netmask 2>/dev/null || true)"
			[ -n "$_pre_lan_ip" ] && uci -q set "equipe_dashboard.pre_bridge.saved_lan_ip=$_pre_lan_ip"
			[ -n "$_pre_lan_mask" ] && uci -q set "equipe_dashboard.pre_bridge.saved_lan_mask=$_pre_lan_mask"
			_pre_ip6a="$(uci -q get network.lan.ip6assign 2>/dev/null || true)"
			uci -q set "equipe_dashboard.pre_bridge.saved_lan_ip6assign=${_pre_ip6a:-__unset__}"
			if uci -q get firewall.ark_ntp_intercept >/dev/null 2>&1; then
				_pre_ntp="$(uci -q get firewall.ark_ntp_intercept.enabled 2>/dev/null || true)"
				uci -q set "equipe_dashboard.pre_bridge.saved_ap_ntp_intercept=${_pre_ntp:-__unset__}"
			else
				uci -q set "equipe_dashboard.pre_bridge.saved_ap_ntp_intercept=__absent__"
			fi
			for item in ra dhcpv6 ndp dhcpv4; do
				_pre_val="$(uci -q get "dhcp.lan.$item" 2>/dev/null || true)"
				uci -q set "equipe_dashboard.pre_bridge.saved_dhcp_${item}=${_pre_val:-__unset__}"
			done
			if uci -q get network.wan6 >/dev/null 2>&1; then
				_pre_val="$(uci -q get network.wan6.auto 2>/dev/null || true)"
				uci -q set "equipe_dashboard.pre_bridge.saved_wan6_auto=${_pre_val:-__unset__}"
			fi
			for w_extra in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[2-9][0-9]*\)=interface$/\1/p'); do
				_pre_val="$(uci -q get "network.${w_extra}.auto" 2>/dev/null || true)"
				uci -q set "equipe_dashboard.pre_bridge.saved_${w_extra}_auto=${_pre_val:-__unset__}"
			done
			for svc in sqm miniupnpd nlbwmon mwan3 odhcpd bridger; do
				if [ -x "${_init_root}/etc/init.d/$svc" ] && "${_init_root}/etc/init.d/$svc" enabled >/dev/null 2>&1; then
					uci -q set "equipe_dashboard.pre_bridge.saved_svc_${svc}=1"
				else
					uci -q set "equipe_dashboard.pre_bridge.saved_svc_${svc}=0"
				fi
			done
			if [ -x "${_init_root}/etc/init.d/https-dns-proxy" ] && "${_init_root}/etc/init.d/https-dns-proxy" enabled >/dev/null 2>&1; then
				uci -q set equipe_dashboard.pre_bridge.saved_svc_https_dns_proxy='1'
			else
				uci -q set equipe_dashboard.pre_bridge.saved_svc_https_dns_proxy='0'
			fi
			if [ -x "${_init_root}/etc/init.d/equipe-traffic-history" ] && "${_init_root}/etc/init.d/equipe-traffic-history" enabled >/dev/null 2>&1; then
				uci -q set equipe_dashboard.pre_bridge.saved_svc_equipe_traffic_history='1'
			elif [ -z "${ARK_ROOT:-}" ]; then
				uci -q set equipe_dashboard.pre_bridge.saved_svc_equipe_traffic_history='0'
			fi
		fi

		# SYS-01: Evita colisao do IP de resgate com ap_ip, ap_gw e sub-rede /24 do gateway
		default_rescue_ip="$(_ark_pick_safe_rescue_ip "$default_rescue_ip" "$ap_ip" "$ap_gw" "$ap_ip_proto")"

		# 1. Configura interface de Resgate na bridge br-lan (nunca sobre porta escrava eth0.1 - L3-P0-210)
		local rescue_br
		rescue_br="$(uci -q get network.lan.device 2>/dev/null || true)"
		case "$rescue_br" in
			br-*) ;;
			*) rescue_br="br-lan" ;;
		esac
		uci -q set network.rescue=interface
		uci -q set network.rescue.proto='static'
		uci -q set network.rescue.ipaddr="$default_rescue_ip"
		uci -q set network.rescue.netmask='255.255.255.0'
		if is_swconfig; then
			uci -q delete network.rescue.device 2>/dev/null || true
			uci -q set "network.rescue.ifname=$rescue_br"
		else
			uci -q delete network.rescue.ifname 2>/dev/null || true
			uci -q set "network.rescue.device=$rescue_br"
		fi

		# Adiciona rescue na zona de firewall lan (sem duplicar)
		for z in $(uci -q show firewall | grep '=zone' | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get "firewall.$z.name")" = "lan" ]; then
				firewall_zone_has_network "$z" "rescue" || uci -q add_list "firewall.$z.network=rescue"
				break
			fi
		done

		# 2. Configura a interface LAN principal (SYS-05: limpa gateway/dns se vazios em static)
		if [ "$ap_ip_proto" = "static" ] && [ -n "$ap_ip" ]; then
			uci -q set network.lan.proto='static'
			uci -q set network.lan.ipaddr="$ap_ip"
			uci -q set network.lan.netmask="$ap_mask"
			if [ -n "$ap_gw" ]; then
				uci -q set network.lan.gateway="$ap_gw"
			else
				uci -q delete network.lan.gateway
			fi
			if [ -n "$ap_dns" ]; then
				uci -q set network.lan.dns="$ap_dns"
			else
				uci -q delete network.lan.dns
			fi
		else
			uci -q set network.lan.proto='dhcp'
			uci -q delete network.lan.ipaddr
			uci -q delete network.lan.netmask
			uci -q delete network.lan.gateway
			uci -q delete network.lan.dns
		fi

		# 3. Sanitizacao completa do servidor DHCP local (paridade AP: dhcpv4/dhcpv6/ra/ndp=disabled, limpa dhcp_option/dns com snapshot e remove /tmp/dhcp.leases)
		ark_ap_sanitize_dhcp_lan pre_bridge

		# 4. Agrega porta WAN fisica (e eventual WAN1 remapeada) no switch local (LAN / br-lan)
		command -v ark_port_capture_baseline >/dev/null 2>&1 && ark_port_capture_baseline
		local wan_dev="$(get_physical_wan_dev)"
		local raw_active_wan="$(uci -q get network.wan.ark_phys_port || uci -q get network.wan.saved_vlan_base_dev || uci -q get network.wan.device || uci -q get network.wan.ifname || true)"
		local active_wan_dev=""
		case "$raw_active_wan" in
			''|@*) active_wan_dev="$wan_dev" ;;
			*) active_wan_dev="$(ark_wan_base_phys_dev "$raw_active_wan" 2>/dev/null || printf '%s' "$raw_active_wan")" ;;
		esac
		[ -n "$active_wan_dev" ] || active_wan_dev="$wan_dev"
		uci -q set network.ark_ports=ark_ports
		uci -q set "network.ark_ports.saved_pre_ap_wan_dev=$active_wan_dev"
		if is_swconfig; then
			local sw_nat sw_act
			sw_nat="$(ark_board_switch_wan_port)"
			sw_act="$(swconfig_port_num "$active_wan_dev" 2>/dev/null || printf '%s' "$sw_nat")"
			[ "$active_wan_dev" = "eth0.2" ] && sw_act="$sw_nat"
			add_lan_port "$sw_act" 1
			swconfig_remove_port_from_vlan "$sw_act" 2
			if [ "$sw_nat" != "$sw_act" ]; then
				add_lan_port "$sw_nat" 1
				swconfig_remove_port_from_vlan "$sw_nat" 2
			fi
			if [ -z "${ARK_ROOT:-}" ]; then
				swconfig dev switch0 port "$sw_act" set pvid 1 >/dev/null 2>&1 || true
				v1_sec="$(find_switch_vlan 1 2>/dev/null || true)"
				v1_ports=""
				[ -n "$v1_sec" ] && v1_ports="$(uci -q get "network.$v1_sec.ports" 2>/dev/null || true)"
				[ -n "$v1_ports" ] || v1_ports="$(swconfig dev switch0 vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
				[ -n "$v1_ports" ] && swconfig dev switch0 vlan 1 set ports "$v1_ports" >/dev/null 2>&1 || true
				swconfig dev switch0 vlan 2 set ports "$(ark_board_switch_cpu_tag)" >/dev/null 2>&1 || true
				swconfig dev switch0 set apply >/dev/null 2>&1 || true
			fi
		else
			add_lan_port "$active_wan_dev" 1
			if [ "$active_wan_dev" != "$wan_dev" ]; then
				add_lan_port "$wan_dev" 1
			fi
			if [ -z "${ARK_ROOT:-}" ]; then
				ip link set "$active_wan_dev" up >/dev/null 2>&1 || true
				brctl addif br-lan "$active_wan_dev" >/dev/null 2>&1 || ip link set "$active_wan_dev" master br-lan >/dev/null 2>&1 || true
			fi
		fi

		# 5. Desativa a WAN padrao, wan6, ip6assign ULA local, ark_ntp_intercept e WANs extras no netifd (SYS-05)
		uci -q delete network.lan.ip6assign 2>/dev/null || true
		[ -z "$(uci -q get firewall.ark_ntp_intercept 2>/dev/null || true)" ] || uci -q set firewall.ark_ntp_intercept.enabled='0'
		uci -q set network.wan.auto='0'
		[ -z "$(uci -q get network.wan6 2>/dev/null || true)" ] || uci -q set network.wan6.auto='0'
		for w_extra in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[2-9][0-9]*\)=interface$/\1/p'); do
			uci -q set "network.${w_extra}.auto=0"
		done
		[ -z "$(uci -q get network.wan_modem)" ] || uci -q set network.wan_modem.auto='0'
		[ -z "$(uci -q get network.wan_mgmt)" ] || uci -q set network.wan_mgmt.auto='0'

		# 6. Desativa servicos L3 irrelevantes em modo AP e HUB (SYS-05)
		command -v ark_ap_suspend_l3_uci >/dev/null 2>&1 || [ ! -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm.sh" ] || . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm.sh"
		command -v ark_ap_suspend_l3_uci >/dev/null 2>&1 && ark_ap_suspend_l3_uci pre_bridge
		[ -x "${_init_root}/etc/init.d/mwan3" ] && { "${_init_root}/etc/init.d/mwan3" stop >/dev/null 2>&1 || true; "${_init_root}/etc/init.d/mwan3" disable >/dev/null 2>&1 || true; }
		[ -z "${ARK_ROOT:-}" ] && pkill -f ark-autowan-daemon 2>/dev/null || true
		uci -q set network.autowan.enabled='0'
		for svc in sqm miniupnpd nlbwmon odhcpd; do
			[ -x "${_init_root}/etc/init.d/$svc" ] && { "${_init_root}/etc/init.d/$svc" stop >/dev/null 2>&1 || true; "${_init_root}/etc/init.d/$svc" disable >/dev/null 2>&1 || true; }
		done
		if [ -x "${_init_root}/etc/init.d/equipe-traffic-history" ]; then
			"${_init_root}/etc/init.d/equipe-traffic-history" stop >/dev/null 2>&1 || true
			"${_init_root}/etc/init.d/equipe-traffic-history" disable >/dev/null 2>&1 || true
		fi
		[ -z "${ARK_ROOT:-}" ] && pkill -f "/usr/sbin/equipe-traffic-history" 2>/dev/null || true

		# 6.1 Otimizacoes exclusivas do Modo HUB (Switch Gigabit L2 Puro & Wi-Fi sob demanda)
		if [ "$target_mode" = "hub" ]; then
			uci -q set network.lan.igmp_snooping='1'
			uci -q set network.lan.stp='0'
			uci -q set network.lan.forward_delay='0'
			for br_sec in $(uci -q show network 2>/dev/null | grep -E "=device$" | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get "network.$br_sec.name")" = "br-lan" ]; then
					uci -q set "network.$br_sec.igmp_snooping=1"
					uci -q set "network.$br_sec.stp=0"
					uci -q set "network.$br_sec.forward_delay=0"
				fi
			done
			if [ -z "${ARK_ROOT:-}" ]; then
				sysctl -w net.bridge.bridge-nf-call-iptables=0 >/dev/null 2>&1 || true
				sysctl -w net.bridge.bridge-nf-call-ip6tables=0 >/dev/null 2>&1 || true
				sysctl -w net.bridge.bridge-nf-call-arptables=0 >/dev/null 2>&1 || true
			fi

			if [ "$hub_wifi_policy" = "off" ] || [ "$hub_wifi_policy" = "on" ]; then
				local target_dis="0"
				[ "$hub_wifi_policy" = "off" ] && target_dis="1"
				uci -q get equipe_dashboard.main >/dev/null 2>&1 || uci -q set equipe_dashboard.main=main
				uci -q set "equipe_dashboard.main.wifi_user_disabled=$target_dis"
				# Inclui secoes nomeadas E anonimas (@wifi-device[N] / @wifi-iface[N]) - L3-P0-210
				for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
					uci -q set "wireless.$w_sec.disabled=$target_dis"
				done
				for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
					[ "$w_sec" = "extra_mesh_r1" ] && continue
					uci -q set "wireless.$w_sec.disabled=$target_dis"
				done
				uci commit wireless 2>/dev/null || true
				[ -z "${ARK_ROOT:-}" ] && (wifi reload >/dev/null 2>&1 || true) &
			fi

			uci -q set equipe_dashboard.main.network_mode='hub'
			uci -q set equipe_dashboard.general=general
			uci -q set equipe_dashboard.general.role='hub'
			[ -n "$ap_gw" ] && uci -q set equipe_dashboard.general.master_ip="$ap_gw"
		else
			# SYS-02: nunca manter role='master' ao entrar em modo AP
			uci -q set equipe_dashboard.main.network_mode='ap'
			uci -q set equipe_dashboard.general=general
			uci -q set equipe_dashboard.general.role='secondary'
			[ -n "$ap_gw" ] && uci -q set equipe_dashboard.general.master_ip="$ap_gw"
		fi

		# 7. Salva modo
		uci commit network
		uci commit dhcp
		uci commit firewall
		uci commit equipe_dashboard
		rm -f "${ARK_ROOT:-}/tmp/ark-hw-cache.json" "${ARK_ROOT:-}/tmp/ark-hw-cache.ts" "${ARK_ROOT:-}/tmp/ark-hw-static-v3.json" "${ARK_ROOT:-}/tmp/ark-features.cache" "${ARK_ROOT:-}/tmp/ark-ap-uplink" 2>/dev/null || true

		# P1-3a: parar/desabilitar https-dns-proxy ANTES do dnsmasq (evita on_stop ressuscitar dnsmasq em :53) e NUNCA reiniciar dnsmasq em AP/HUB
		if [ -x "${_init_root}/etc/init.d/https-dns-proxy" ]; then
			"${_init_root}/etc/init.d/https-dns-proxy" stop >/dev/null 2>&1 || true
			"${_init_root}/etc/init.d/https-dns-proxy" disable >/dev/null 2>&1 || true
		fi
		[ -z "${ARK_ROOT:-}" ] && killall -9 https-dns-proxy >/dev/null 2>&1 || true
		if [ -x "${_init_root}/etc/init.d/dnsmasq" ]; then
			"${_init_root}/etc/init.d/dnsmasq" stop >/dev/null 2>&1 || true
			"${_init_root}/etc/init.d/dnsmasq" disable >/dev/null 2>&1 || true
		fi
		[ -x "${_init_root}/etc/init.d/network" ] && "${_init_root}/etc/init.d/network" reload >/dev/null 2>&1 || true
		[ -x "${_init_root}/etc/init.d/firewall" ] && "${_init_root}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
		if [ -x "${_init_root}/etc/init.d/bridger" ] && [ "$(uci -q get equipe_dashboard.bridger.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
			[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
			command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true
			"${_init_root}/etc/init.d/bridger" enable >/dev/null 2>&1 || true
			"${_init_root}/etc/init.d/bridger" restart >/dev/null 2>&1 || true
		fi
		[ -z "${ARK_ROOT:-}" ] && (
			sleep 2
			for _ap_s in dnsmasq odhcpd mwan3 miniupnpd sqm; do
				[ -x "/etc/init.d/$_ap_s" ] && {
					"/etc/init.d/$_ap_s" stop >/dev/null 2>&1 || true
					"/etc/init.d/$_ap_s" disable >/dev/null 2>&1 || true
				}
			done
			if [ -x /etc/init.d/bridger ] && [ "$(uci -q get equipe_dashboard.bridger.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
				[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
				command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true
				/etc/init.d/bridger enable >/dev/null 2>&1 || true
				/etc/init.d/bridger restart >/dev/null 2>&1 || true
			fi
			/usr/sbin/equipe-dashboard-control system-hardware-auto-tune >/dev/null 2>&1 || true
			ark_invalidate_caches >/dev/null 2>&1 || true
		) </dev/null >/dev/null 2>&1 &

		if [ "$target_mode" = "hub" ]; then
			echo "hub_enabled"
		else
			echo "ap_enabled"
		fi
	else
		# Volta para Modo Roteador / Gateway Principal (SYS-04 & SYS-05)
		# 1. Restaura porta WAN fisica (ou a porta remapeada antes do AP/HUB)
		local wan_dev="$(get_physical_wan_dev)"
		local pre_ap_dev="$(uci -q get network.ark_ports.saved_pre_ap_wan_dev || true)"
		local wan1_dis="$(uci -q get network.ark_ports.wan1_disabled || echo 0)"
		local restore_wan_dev="${pre_ap_dev:-$wan_dev}"
		if [ "$wan1_dis" != "1" ]; then
			if is_swconfig; then
				local sw_p sw_cpu
				sw_p="$(swconfig_port_num "$restore_wan_dev" 2>/dev/null || ark_board_switch_wan_port)"
				[ "$restore_wan_dev" = "eth0.2" ] && sw_p="$(ark_board_switch_wan_port)"
				sw_cpu="$(ark_board_switch_cpu_tag)"
				remove_lan_port "$sw_p"
				swconfig_add_port_to_vlan "$sw_p" 2
				if [ -z "${ARK_ROOT:-}" ]; then
					swconfig dev switch0 port "$sw_p" set pvid 2 >/dev/null 2>&1 || true
					v1_sec="$(find_switch_vlan 1 2>/dev/null || true)"
					[ -n "$v1_sec" ] && swconfig dev switch0 vlan 1 set ports "$(uci -q get "network.$v1_sec.ports")" >/dev/null 2>&1 || true
					swconfig dev switch0 vlan 2 set ports "$sw_p $sw_cpu" >/dev/null 2>&1 || true
					swconfig dev switch0 set apply >/dev/null 2>&1 || true
				fi
			else
				remove_lan_port "$restore_wan_dev"
				if [ -z "${ARK_ROOT:-}" ]; then
					brctl delif br-lan "$restore_wan_dev" >/dev/null 2>&1 || ip link set "$restore_wan_dev" nomaster >/dev/null 2>&1 || true
				fi
			fi
		fi

		# 2. Restaura interface LAN estatica preservando IP/mascara pre-bridge quando disponivel
		local restore_lan_ip restore_lan_mask
		restore_lan_ip="$(uci -q get equipe_dashboard.pre_bridge.saved_lan_ip 2>/dev/null || true)"
		valid_ipv4 "$restore_lan_ip" || restore_lan_ip="$(uci -q get equipe_dashboard.general.default_lan_ip 2>/dev/null || true)"
		valid_ipv4 "$restore_lan_ip" || restore_lan_ip="$default_rescue_ip"
		restore_lan_mask="$(uci -q get equipe_dashboard.pre_bridge.saved_lan_mask 2>/dev/null || true)"
		valid_ipv4 "$restore_lan_mask" || restore_lan_mask='255.255.255.0'
		uci -q set network.lan.proto='static'
		uci -q set "network.lan.ipaddr=$restore_lan_ip"
		uci -q set "network.lan.netmask=$restore_lan_mask"
		uci -q delete network.lan.gateway
		uci -q delete network.lan.dns

		# 3. Remove interface de resgate
		uci -q delete network.rescue
		for z in $(uci -q show firewall | grep '=zone' | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get "firewall.$z.name")" = "lan" ]; then
				uci -q del_list "firewall.$z.network=rescue"
				break
			fi
		done

		# 4. Restaura WAN padrao, limpa wan.disabled (SYS-04) e restaura wan6/wan2 (SYS-05)
		local _sv_auto _v6_mode
		_v6_mode="$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo 'dual_stack')"
		uci -q delete network.wan.disabled 2>/dev/null || true
		uci -q delete network.wan6.disabled 2>/dev/null || true
		if [ "$wan1_dis" = "1" ]; then
			uci -q set network.wan.auto='0'
			[ -z "$(uci -q get network.wan_modem)" ] || uci -q set network.wan_modem.auto='0'
			[ -z "$(uci -q get network.wan_mgmt)" ] || uci -q set network.wan_mgmt.auto='0'
		else
			uci -q set "network.wan.auto=$(uci -q get network.ark_ports.saved_wan_auto || echo 1)"
			if uci -q get network.wan6 >/dev/null 2>&1; then
				_sv_auto="$(uci -q get equipe_dashboard.pre_bridge.saved_wan6_auto 2>/dev/null || true)"
				if [ "$_sv_auto" = "__unset__" ]; then
					uci -q delete network.wan6.auto 2>/dev/null || true
				elif [ -n "$_sv_auto" ]; then
					uci -q set "network.wan6.auto=$_sv_auto"
				elif [ "$_v6_mode" != "ipv4_only" ]; then
					uci -q delete network.wan6.auto 2>/dev/null || true
				fi
			fi
			[ -z "$(uci -q get network.wan_modem)" ] || uci -q set network.wan_modem.auto='1'
			[ -z "$(uci -q get network.wan_mgmt)" ] || uci -q set network.wan_mgmt.auto='1'
		fi
		for w_extra in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[2-9][0-9]*\)=interface$/\1/p'); do
			local _wx_dev _wx_base
			uci -q delete "network.${w_extra}.disabled" 2>/dev/null || true
			_sv_auto="$(uci -q get "equipe_dashboard.pre_bridge.saved_${w_extra}_auto" 2>/dev/null || true)"
			if [ "$_sv_auto" = "__unset__" ]; then
				uci -q delete "network.${w_extra}.auto" 2>/dev/null || true
			elif [ -n "$_sv_auto" ]; then
				uci -q set "network.${w_extra}.auto=$_sv_auto"
			else
				uci -q delete "network.${w_extra}.auto" 2>/dev/null || true
			fi
			_wx_dev="$(uci -q get "network.${w_extra}.device" 2>/dev/null || uci -q get "network.${w_extra}.ifname" 2>/dev/null || true)"
			if [ -n "$_wx_dev" ] && ! is_swconfig; then
				_wx_base="$(ark_wan_base_phys_dev "$_wx_dev" 2>/dev/null || printf '%s' "$_wx_dev")"
				case "$_wx_base" in
					''|br-*|@*) ;;
					*) remove_lan_port "$_wx_base" 2>/dev/null || true ;;
				esac
			fi
		done
		uci -q delete network.ark_ports.saved_pre_ap_wan_dev 2>/dev/null || true

		# 4.1 Limpa resquicios de Satelite Mesh em transicoes cruzadas (SYS-04)
		local _mesh_dirty=0
		if [ -n "$(uci -q get wireless.extra_mesh_r1 2>/dev/null || true)" ]; then
			uci -q delete wireless.extra_mesh_r1 2>/dev/null || true
			_mesh_dirty=1
		fi
		for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\(ark_clone_[^.=]*\)=wifi-iface$/\1/p'); do
			uci -q delete "wireless.$w_sec" 2>/dev/null || true
			_mesh_dirty=1
		done
		[ "$_mesh_dirty" = "1" ] && uci commit wireless 2>/dev/null || true

		# 5. Configura DHCP local e restaura IPv6 LAN (SYS-05)
		if [ "$router_dhcp_enabled" = "0" ] || [ "$router_dhcp_enabled" = "false" ]; then
			uci -q set dhcp.lan.ignore='1'
			uci -q delete dhcp.lan.force
		else
			uci -q delete dhcp.lan.ignore
			uci -q set dhcp.lan.force='1'
		fi
		if uci -q get equipe_dashboard.pre_bridge >/dev/null 2>&1; then
			for item in ra dhcpv6 ndp dhcpv4; do
				_sv_auto="$(uci -q get "equipe_dashboard.pre_bridge.saved_dhcp_${item}" 2>/dev/null || true)"
				if [ "$_sv_auto" = "__unset__" ]; then
					uci -q delete "dhcp.lan.$item" 2>/dev/null || true
				elif [ "$item" = "dhcpv4" ] && [ "$_sv_auto" = "disabled" ] && [ "$router_dhcp_enabled" != "0" ] && [ "$router_dhcp_enabled" != "false" ] && [ "$_v6_mode" != "ipv6_only" ]; then
					uci -q set dhcp.lan.dhcpv4='server'
				elif [ -n "$_sv_auto" ]; then
					uci -q set "dhcp.lan.$item=$_sv_auto"
				fi
			done
			local _sv_opt _sv_dns _tok
			_sv_opt="$(uci -q get equipe_dashboard.pre_bridge.saved_dhcp_option 2>/dev/null || true)"
			uci -q delete dhcp.lan.dhcp_option 2>/dev/null || true
			if [ -n "$_sv_opt" ] && [ "$_sv_opt" != "__unset__" ]; then
				set -f
				for _tok in $_sv_opt; do
					[ -n "$_tok" ] && uci -q add_list "dhcp.lan.dhcp_option=$_tok"
				done
				set +f
			fi
			_sv_dns="$(uci -q get equipe_dashboard.pre_bridge.saved_dhcp_dns 2>/dev/null || true)"
			uci -q delete dhcp.lan.dns 2>/dev/null || true
			if [ -n "$_sv_dns" ] && [ "$_sv_dns" != "__unset__" ]; then
				set -f
				for _tok in $_sv_dns; do
					[ -n "$_tok" ] && uci -q add_list "dhcp.lan.dns=$_tok"
				done
				set +f
			fi
		elif [ "$_v6_mode" != "ipv4_only" ]; then
			[ -n "$(uci -q get dhcp.lan.ra 2>/dev/null || true)" ] || uci -q set dhcp.lan.ra='server'
			[ -n "$(uci -q get dhcp.lan.dhcpv6 2>/dev/null || true)" ] || uci -q set dhcp.lan.dhcpv6='server'
			[ -n "$(uci -q get dhcp.lan.ndp 2>/dev/null || true)" ] || uci -q set dhcp.lan.ndp='disabled'
		fi
		if [ "$router_dhcp_enabled" != "0" ] && [ "$router_dhcp_enabled" != "false" ] && [ "$_v6_mode" != "ipv6_only" ]; then
			[ "$(uci -q get dhcp.lan.dhcpv4 2>/dev/null || true)" = "disabled" ] && uci -q set dhcp.lan.dhcpv4='server'
		fi

		# Captura servicos e estado LAN/NTP salvos antes de deletar snapshot pre_bridge
		local _sv_sqm _sv_upnp _sv_nlbw _sv_mwan _sv_ip6a _sv_ntp _sv_doh _sv_hist _sv_odhcpd _init_r="${ARK_ROOT:-}"
		_sv_sqm="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_sqm 2>/dev/null || echo '')"
		_sv_upnp="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_miniupnpd 2>/dev/null || echo '')"
		_sv_nlbw="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_nlbwmon 2>/dev/null || echo '')"
		_sv_mwan="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_mwan3 2>/dev/null || echo '')"
		_sv_odhcpd="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_odhcpd 2>/dev/null || echo '')"
		_sv_doh="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_https_dns_proxy 2>/dev/null || echo '')"
		_sv_hist="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_equipe_traffic_history 2>/dev/null || echo '')"
		local _sv_bridger
		_sv_bridger="$(uci -q get equipe_dashboard.pre_bridge.saved_svc_bridger 2>/dev/null || echo '')"
		command -v ark_ap_restore_l3_uci >/dev/null 2>&1 || [ ! -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm.sh" ] || . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm.sh"
		command -v ark_ap_restore_l3_uci >/dev/null 2>&1 && ark_ap_restore_l3_uci pre_bridge
		_sv_ip6a="$(uci -q get equipe_dashboard.pre_bridge.saved_lan_ip6assign 2>/dev/null || true)"
		if [ "$_sv_ip6a" = "__unset__" ]; then
			uci -q delete network.lan.ip6assign 2>/dev/null || true
		elif [ -n "$_sv_ip6a" ]; then
			uci -q set "network.lan.ip6assign=$_sv_ip6a"
		fi
		_sv_ntp="$(uci -q get equipe_dashboard.pre_bridge.saved_ap_ntp_intercept 2>/dev/null || true)"
		if [ "$_sv_ntp" = "__absent__" ]; then
			uci -q delete firewall.ark_ntp_intercept 2>/dev/null || true
		elif [ "$_sv_ntp" = "__unset__" ]; then
			[ -z "$(uci -q get firewall.ark_ntp_intercept 2>/dev/null || true)" ] || uci -q delete firewall.ark_ntp_intercept.enabled 2>/dev/null || true
		elif [ -n "$_sv_ntp" ]; then
			[ -z "$(uci -q get firewall.ark_ntp_intercept 2>/dev/null || true)" ] || uci -q set "firewall.ark_ntp_intercept.enabled=$_sv_ntp"
		fi

		# 6. Salva modo (SYS-02 & SYS-04)
		uci -q set equipe_dashboard.main.network_mode='router'
		uci -q set equipe_dashboard.general=general
		uci -q set equipe_dashboard.general.role='master'
		uci -q delete equipe_dashboard.general.master_ip 2>/dev/null || true
		uci -q delete equipe_dashboard.mesh 2>/dev/null || true
		uci -q delete equipe_dashboard.pre_bridge 2>/dev/null || true
		uci commit network
		uci commit dhcp
		uci commit firewall
		uci commit equipe_dashboard
		rm -f "${ARK_ROOT:-}/tmp/ark-hw-cache.json" "${ARK_ROOT:-}/tmp/ark-hw-cache.ts" "${ARK_ROOT:-}/tmp/ark-hw-static-v3.json" "${ARK_ROOT:-}/tmp/ark-features.cache" "${ARK_ROOT:-}/tmp/ark-ap-uplink" 2>/dev/null || true

		if [ -x "${_init_r}/etc/init.d/dnsmasq" ]; then
			"${_init_r}/etc/init.d/dnsmasq" enable >/dev/null 2>&1 || true
			"${_init_r}/etc/init.d/dnsmasq" restart >/dev/null 2>&1 || true
		fi
		if [ "$_sv_doh" = "1" ] && [ -x "${_init_r}/etc/init.d/https-dns-proxy" ]; then
			"${_init_r}/etc/init.d/https-dns-proxy" enable >/dev/null 2>&1 || true
			"${_init_r}/etc/init.d/https-dns-proxy" restart >/dev/null 2>&1 || true
		fi
		if [ "$_sv_hist" != "0" ] && [ -x "${_init_r}/etc/init.d/equipe-traffic-history" ] && \
		   [ "$(uci -q get equipe_dashboard.history.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
			"${_init_r}/etc/init.d/equipe-traffic-history" enable >/dev/null 2>&1 || true
			"${_init_r}/etc/init.d/equipe-traffic-history" start >/dev/null 2>&1 || true
		fi
		if [ -z "${ARK_ROOT:-}" ]; then
			if [ "$_sv_odhcpd" != "0" ] && [ -x /etc/init.d/odhcpd ]; then
				/etc/init.d/odhcpd enable >/dev/null 2>&1 || true
				/etc/init.d/odhcpd restart >/dev/null 2>&1 || true
			fi
			[ -x /etc/init.d/ark-roam-rebind ] && { /etc/init.d/ark-roam-rebind stop >/dev/null 2>&1 || true; /etc/init.d/ark-roam-rebind disable >/dev/null 2>&1 || true; }
			if [ "$_sv_bridger" != "1" ] && [ -x /etc/init.d/bridger ] && [ "$(uci -q get equipe_dashboard.bridger.router_keep 2>/dev/null || echo 0)" != "1" ]; then
				/etc/init.d/bridger stop >/dev/null 2>&1 || true
				/etc/init.d/bridger disable >/dev/null 2>&1 || true
			fi
			if [ "$_sv_sqm" = "1" ] && [ -x /etc/init.d/sqm ] && [ "$(uci -q get equipe_dashboard.sqm.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
				/etc/init.d/sqm enable >/dev/null 2>&1 || true
				command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload >/dev/null 2>&1 || true
				if command -v ark_sqm_restart_with_accel >/dev/null 2>&1; then
					ark_sqm_restart_with_accel >/dev/null 2>&1 || true
				else
					/etc/init.d/sqm restart >/dev/null 2>&1 || true
				fi
			fi
			if [ "$_sv_upnp" = "1" ] && [ -x /etc/init.d/miniupnpd ] && [ "$(uci -q get equipe_dashboard.upnp.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
				/etc/init.d/miniupnpd enable >/dev/null 2>&1 || true
				/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
			fi
			if [ "$_sv_nlbw" = "1" ] && [ -x /etc/init.d/nlbwmon ] && [ "$(uci -q get equipe_dashboard.nlbwmon.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
				/etc/init.d/nlbwmon enable >/dev/null 2>&1 || true
				/etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
			fi
			if [ "$_sv_mwan" = "1" ] && [ -x /etc/init.d/mwan3 ] && \
			   [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
			   [ "$(uci -q get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" != "connected" ]; then
				mwan3_sync_lifecycle >/dev/null 2>&1 || true
			fi
			/etc/init.d/network reload >/dev/null 2>&1 || true
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
			(sleep 1; ifup wan >/dev/null 2>&1; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		fi

		echo "router_enabled"
	fi
}

_ark_find_fw_rule_by_name() {
	local target_name="$1"
	uci -q show firewall 2>/dev/null | awk -F= -v t="$target_name" '
		$1 ~ /^firewall\.[^.]+\.name$/ {
			v = $2
			if (substr(v, 1, 1) == "\047" || substr(v, 1, 1) == "\"") v = substr(v, 2)
			n = length(v)
			if (n > 0 && (substr(v, n, 1) == "\047" || substr(v, n, 1) == "\"")) v = substr(v, 1, n - 1)
			if (v == t) {
				s = $1
				sub(/^firewall\./, "", s)
				sub(/\.name$/, "", s)
				print s
				exit
			}
		}
	'
}

_ark_ipv6_sync_rfc9096() {
	if command -v ark_sync_rfc9096_odhcpd >/dev/null 2>&1; then
		ark_sync_rfc9096_odhcpd
	fi
	uci -q delete dhcp.lan.ra_prefer_old 2>/dev/null || true
	uci -q delete dhcp.lan.ra_useleasetime 2>/dev/null || true
	uci -q set dhcp.odhcpd=odhcpd
	uci -q set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'
	uci -q set dhcp.odhcpd.piofolder='/tmp/odhcpd-piodir'
	uci -q set dhcp.lan.max_preferred_lifetime='45m'
	uci -q set dhcp.lan.max_valid_lifetime='90m'
}

restore_ipv6_firewall_rules() {
	local zone itype cur_icmp_in cur_icmp_fwd cur_dhcpv6 cur_mld saved_rules rsec
	saved_rules="$(uci -q get equipe_dashboard.ipv6.saved_disabled_fw_rules 2>/dev/null || true)"
	if [ -n "$saved_rules" ]; then
		for rsec in $saved_rules; do
			if [ "$(uci -q get "firewall.$rsec" 2>/dev/null || true)" = "rule" ]; then
				uci -q delete "firewall.$rsec.enabled" 2>/dev/null || true
			fi
		done
		uci -q delete equipe_dashboard.ipv6.saved_disabled_fw_rules 2>/dev/null || true
	fi

	zone="$(firewall_wan_zone_section)"
	if [ -n "$zone" ]; then
		firewall_zone_has_network "$zone" wan6 || uci -q add_list "firewall.$zone.network=wan6"
	fi

	cur_icmp_in="$(_ark_find_fw_rule_by_name 'Allow-ICMPv6-Input')"
	[ -n "$cur_icmp_in" ] || [ -z "$(uci -q get firewall.Allow_ICMPv6_Input 2>/dev/null || true)" ] || cur_icmp_in="Allow_ICMPv6_Input"
	if [ -z "$cur_icmp_in" ]; then
		uci -q set firewall.Allow_ICMPv6_Input=rule
		uci -q set firewall.Allow_ICMPv6_Input.name='Allow-ICMPv6-Input'
		uci -q set firewall.Allow_ICMPv6_Input.src='wan'
		uci -q set firewall.Allow_ICMPv6_Input.proto='icmp'
		for itype in echo-request echo-reply destination-unreachable packet-too-big time-exceeded bad-header unknown-header-type router-solicitation neighbour-solicitation router-advertisement neighbour-advertisement; do
			uci -q add_list "firewall.Allow_ICMPv6_Input.icmp_type=$itype"
		done
		uci -q set firewall.Allow_ICMPv6_Input.limit='1000/sec'
		uci -q set firewall.Allow_ICMPv6_Input.family='ipv6'
		uci -q set firewall.Allow_ICMPv6_Input.target='ACCEPT'
	else
		uci -q delete "firewall.$cur_icmp_in.enabled" 2>/dev/null || true
	fi

	cur_icmp_fwd="$(_ark_find_fw_rule_by_name 'Allow-ICMPv6-Forward')"
	[ -n "$cur_icmp_fwd" ] || [ -z "$(uci -q get firewall.Allow_ICMPv6_Forward 2>/dev/null || true)" ] || cur_icmp_fwd="Allow_ICMPv6_Forward"
	if [ -z "$cur_icmp_fwd" ]; then
		uci -q set firewall.Allow_ICMPv6_Forward=rule
		uci -q set firewall.Allow_ICMPv6_Forward.name='Allow-ICMPv6-Forward'
		uci -q set firewall.Allow_ICMPv6_Forward.src='wan'
		uci -q set firewall.Allow_ICMPv6_Forward.dest='*'
		uci -q set firewall.Allow_ICMPv6_Forward.proto='icmp'
		for itype in echo-request echo-reply destination-unreachable packet-too-big time-exceeded bad-header unknown-header-type; do
			uci -q add_list "firewall.Allow_ICMPv6_Forward.icmp_type=$itype"
		done
		uci -q set firewall.Allow_ICMPv6_Forward.limit='1000/sec'
		uci -q set firewall.Allow_ICMPv6_Forward.family='ipv6'
		uci -q set firewall.Allow_ICMPv6_Forward.target='ACCEPT'
	else
		uci -q delete "firewall.$cur_icmp_fwd.enabled" 2>/dev/null || true
	fi

	cur_dhcpv6="$(_ark_find_fw_rule_by_name 'Allow-DHCPv6')"
	[ -n "$cur_dhcpv6" ] || [ -z "$(uci -q get firewall.Allow_DHCPv6 2>/dev/null || true)" ] || cur_dhcpv6="Allow_DHCPv6"
	if [ -z "$cur_dhcpv6" ]; then
		uci -q set firewall.Allow_DHCPv6=rule
		uci -q set firewall.Allow_DHCPv6.name='Allow-DHCPv6'
		uci -q set firewall.Allow_DHCPv6.src='wan'
		uci -q set firewall.Allow_DHCPv6.proto='udp'
		uci -q set firewall.Allow_DHCPv6.dest_ip='fe80::/10'
		uci -q set firewall.Allow_DHCPv6.dest_port='546'
		uci -q set firewall.Allow_DHCPv6.family='ipv6'
		uci -q set firewall.Allow_DHCPv6.target='ACCEPT'
	else
		uci -q delete "firewall.$cur_dhcpv6.enabled" 2>/dev/null || true
		# L3-P0-211: remove filtro legado fc00::/6 (openwrt#5066) que bloqueia respostas DHCPv6 de origem GUA
		[ "$(uci -q get "firewall.$cur_dhcpv6.src_ip" 2>/dev/null || true)" = "fc00::/6" ] && uci -q delete "firewall.$cur_dhcpv6.src_ip" 2>/dev/null || true
		[ "$(uci -q get "firewall.$cur_dhcpv6.dest_ip" 2>/dev/null || true)" = "fc00::/6" ] && uci -q set "firewall.$cur_dhcpv6.dest_ip=fe80::/10"
	fi

	cur_mld="$(_ark_find_fw_rule_by_name 'Allow-MLD')"
	[ -n "$cur_mld" ] || [ -z "$(uci -q get firewall.Allow_MLD 2>/dev/null || true)" ] || cur_mld="Allow_MLD"
	if [ -z "$cur_mld" ]; then
		uci -q set firewall.Allow_MLD=rule
		uci -q set firewall.Allow_MLD.name='Allow-MLD'
		uci -q set firewall.Allow_MLD.src='wan'
		uci -q set firewall.Allow_MLD.proto='icmp'
		uci -q set firewall.Allow_MLD.src_ip='fe80::/10'
		for itype in '130/0' '131/0' '132/0' '143/0'; do
			uci -q add_list "firewall.Allow_MLD.icmp_type=$itype"
		done
		uci -q set firewall.Allow_MLD.family='ipv6'
		uci -q set firewall.Allow_MLD.target='ACCEPT'
	else
		uci -q delete "firewall.$cur_mld.enabled" 2>/dev/null || true
	fi
}

ark_ensure_ipv6_dhcpv6_client() {
	[ -z "${ARK_ROOT:-}" ] || return 0
	if [ ! -f /lib/netifd/proto/dhcpv6.sh ] || ! command -v odhcp6c >/dev/null 2>&1; then
		if command -v apk >/dev/null 2>&1; then
			apk add odhcp6c >/dev/null 2>&1 || { apk update >/dev/null 2>&1 || true; apk add odhcp6c >/dev/null 2>&1; } || true
		elif command -v opkg >/dev/null 2>&1; then
			opkg install odhcp6c >/dev/null 2>&1 || { opkg update >/dev/null 2>&1 || true; opkg install odhcp6c >/dev/null 2>&1; } || true
		fi
	fi
	if [ ! -x /usr/sbin/odhcpd ] && [ ! -x /etc/init.d/odhcpd ]; then
		if command -v apk >/dev/null 2>&1; then
			apk add odhcpd-ipv6only >/dev/null 2>&1 || apk add odhcpd >/dev/null 2>&1 || { apk update >/dev/null 2>&1 || true; apk add odhcpd-ipv6only >/dev/null 2>&1 || apk add odhcpd >/dev/null 2>&1; } || true
		elif command -v opkg >/dev/null 2>&1; then
			opkg install odhcpd-ipv6only >/dev/null 2>&1 || opkg install odhcpd >/dev/null 2>&1 || { opkg update >/dev/null 2>&1 || true; opkg install odhcpd-ipv6only >/dev/null 2>&1 || opkg install odhcpd >/dev/null 2>&1; } || true
		fi
	fi
	if [ -f /lib/netifd/proto/dhcpv6.sh ] && command -v ubus >/dev/null 2>&1; then
		if ! ubus call network get_proto_handlers 2>/dev/null | grep -q '"dhcpv6"'; then
			(sleep 2; /etc/init.d/network restart >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
		fi
	fi
}

enable_ipv6_dual_stack() {
	local sysctl_ipv6_conf iface cur_v6 ula saved_ula relay pfx wan_proto prev_wan6_dev wan6_dev has_tunlink=0 tsec tproto
	ark_ensure_ipv6_dhcpv6_client
	sysctl_ipv6_conf="/etc/sysctl.d/99-ark-router-disable-ipv6.conf"
	[ -n "${ARK_ROOT}" ] && sysctl_ipv6_conf="${ARK_ROOT}/etc/sysctl.d/99-ark-router-disable-ipv6.conf"
	rm -f "$sysctl_ipv6_conf" 2>/dev/null || true
	sysctl -w net.ipv6.conf.all.disable_ipv6=0 >/dev/null 2>&1 || true
	sysctl -w net.ipv6.conf.default.disable_ipv6=0 >/dev/null 2>&1 || true
	sysctl -w net.ipv6.conf.lo.disable_ipv6=0 >/dev/null 2>&1 || true

	wan_proto="$(uci -q get network.wan.proto 2>/dev/null || true)"
	if [ -n "$wan_proto" ]; then
		case "$wan_proto" in
			dslite|map|464xlat|6rd|6in4) ;;
			*)
				uci -q set network.wan.ipv6=1
				uci -q set network.wan.delegate=1
				;;
		esac
	fi
	for iface in wan2 wan3 wan4; do
		if [ -n "$(uci -q get "network.$iface.proto")" ]; then
			cur_v6="$(uci -q get "network.$iface.ipv6")"
			[ "$cur_v6" = "1" ] || uci -q set "network.$iface.ipv6=0"
		fi
	done

	for tsec in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		tproto="$(uci -q get "network.$tsec.proto" 2>/dev/null || true)"
		case "$tproto" in
			dslite|map|464xlat|6rd|6in4)
				[ "$(uci -q get "network.$tsec.tunlink" 2>/dev/null || true)" = "wan6" ] && { has_tunlink=1; break; }
				;;
		esac
	done
	prev_wan6_dev="$(uci -q get network.wan6.device 2>/dev/null || uci -q get network.wan6.ifname 2>/dev/null || true)"
	if [ "$wan_proto" = "pppoe" ] && [ "$has_tunlink" -eq 0 ]; then
		wan6_dev='@wan'
	else
		wan6_dev="$prev_wan6_dev"
		case "$wan6_dev" in ''|@*) wan6_dev="$(uci -q get network.wan.device 2>/dev/null || uci -q get network.wan.ifname 2>/dev/null || true)" ;; esac
		case "$wan6_dev" in ''|@*) wan6_dev="$(uci -q get network.wan.ark_phys_port 2>/dev/null || get_physical_wan_dev 2>/dev/null || printf 'eth1')" ;; esac
	fi

	uci -q delete network.wan6
	uci -q set network.wan6=interface
	uci -q set network.wan6.proto='dhcpv6'
	if ark_is_legacy_owrt; then
		uci -q set "network.wan6.ifname=$wan6_dev"
	else
		uci -q set "network.wan6.device=$wan6_dev"
	fi
	uci -q set network.wan6.reqprefix='auto'
	uci -q set network.wan6.reqaddress='try'
	uci -q set network.wan6.norelease='1'

	ula="$(uci -q get network.globals.ula_prefix)"
	if [ -z "$ula" ]; then
		saved_ula="$(uci -q get equipe_dashboard.ipv6.saved_ula)"
		if [ -n "$saved_ula" ] && [ "$saved_ula" != "none" ]; then
			ula="$saved_ula"
		else
			ula="fd73:0192:0168::/48"
		fi
		uci -q set "network.globals.ula_prefix=$ula"
	fi
	uci -q set network.lan.ip6assign='64'
	uci -q delete network.lan.delegate

	uci -q delete dhcp.@dnsmasq[0].filter_aaaa
	relay="$(uci -q get equipe_dashboard.ipv6.relay || echo 0)"
	if [ "$relay" = "1" ]; then
		uci -q set dhcp.lan.dhcpv6='relay'
		uci -q set dhcp.lan.ra='relay'
		uci -q set dhcp.lan.ndp='relay'
		uci -q delete dhcp.wan.dhcpv6 2>/dev/null || true
		uci -q set dhcp.wan.ra='relay'
		uci -q set dhcp.wan.ndp='relay'
		uci -q set dhcp.wan.master='1'
		if uci -q get network.wan6 >/dev/null 2>&1; then
			uci -q set dhcp.wan6=dhcp
			uci -q set dhcp.wan6.interface='wan6'
			uci -q delete dhcp.wan6.dhcpv6 2>/dev/null || true
			uci -q set dhcp.wan6.ra='relay'
			uci -q set dhcp.wan6.ndp='relay'
			uci -q set dhcp.wan6.master='1'
		fi
	else
		uci -q set dhcp.lan.dhcpv6='server'
		uci -q set dhcp.lan.ra='server'
		uci -q set dhcp.lan.ndp='disabled'
		_ark_ipv6_sync_rfc9096
		uci -q set dhcp.lan.ra_slaac='1'
		uci -q set dhcp.lan.ra_default='1'
		uci -q set dhcp.lan.ra_mininterval='20'
		uci -q set dhcp.lan.ra_maxinterval='60'
		uci -q del_list dhcp.lan.ra_flags='managed-config'
		uci -q del_list dhcp.lan.ra_flags='other-config'
		uci -q add_list dhcp.lan.ra_flags='other-config'
		# Purga qualquer IP estatico residual que sobreponha prefixos de WAN na LAN
		for pfx in $(uci -q get network.lan.ip6addr || true); do
			case "$pfx" in
				*feca:e2a2*|*FECA:E2A2*)
					uci -q del_list network.lan.ip6addr="$pfx" 2>/dev/null || true
					if [ "$(uci -q get network.lan.ip6addr)" = "$pfx" ]; then
						uci -q delete network.lan.ip6addr 2>/dev/null || true
					fi
					;;
			esac
		done
		uci -q delete dhcp.wan.dhcpv6
		uci -q delete dhcp.wan.ra
		uci -q delete dhcp.wan.ndp
		uci -q delete dhcp.wan.master
		uci -q delete dhcp.wan6.dhcpv6 2>/dev/null || true
		uci -q delete dhcp.wan6.ra 2>/dev/null || true
		uci -q delete dhcp.wan6.ndp 2>/dev/null || true
		uci -q delete dhcp.wan6.master 2>/dev/null || true
	fi

	restore_ipv6_firewall_rules

	uci -q set equipe_dashboard.ipv6=ipv6
	uci -q set equipe_dashboard.ipv6.mode='dual_stack'
	uci commit equipe_dashboard
	uci commit network
	uci commit dhcp
	uci commit firewall
	ark_sync_lan_ipv6_dns no_restart

	[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd enable >/dev/null 2>&1 || true
	[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
	sync_adguard_ipv6 true
}

ark_reconcile_dhcp_v6only_devices() {
	local cur_mode cfg_dir h_sec h_tags h_mac h_name dev_sec cur_proto changed=0
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo dual_stack)"
	[ "$cur_mode" = "ipv4_only" ] && return 0
	cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	for h_sec in $(uci -q show dhcp 2>/dev/null | grep '=host$' | cut -d. -f2 | cut -d= -f1); do
		h_tags="$(uci -q get "dhcp.$h_sec.tag" 2>/dev/null || true)"
		case " $h_tags " in
			*" ark_v6only "*) ;;
			*) continue ;;
		esac
		h_mac="$(uci -q get "dhcp.$h_sec.mac" 2>/dev/null | awk '{print toupper($1)}')"
		[ -n "$h_mac" ] || continue
		dev_sec="device_$(printf '%s' "$h_mac" | tr -d ':')"
		cur_proto="$(uci -q get "equipe_devices.$dev_sec.ip_protocol" 2>/dev/null || true)"
		if [ -z "$cur_proto" ]; then
			mkdir -p "$cfg_dir" 2>/dev/null || true
			[ -f "$cfg_dir/equipe_devices" ] || touch "$cfg_dir/equipe_devices" 2>/dev/null || true
			h_name="$(uci -q get "dhcp.$h_sec.name" 2>/dev/null || true)"
			uci -q set "equipe_devices.$dev_sec=device"
			uci -q set "equipe_devices.$dev_sec.mac=$h_mac"
			if [ -n "$h_name" ] && [ -z "$(uci -q get "equipe_devices.$dev_sec.name" 2>/dev/null || true)" ]; then
				uci -q set "equipe_devices.$dev_sec.name=$h_name"
			fi
			uci -q set "equipe_devices.$dev_sec.ipv6_allowed=1"
			uci -q set "equipe_devices.$dev_sec.ip_protocol=ipv6_only"
			changed=1
		fi
	done
	[ "$changed" = 1 ] && uci -q commit equipe_devices 2>/dev/null || true
	return 0
}

ark_has_per_device_ipv6_only() {
	local eq_file sections s h_sec h_tags
	eq_file="${ARK_ROOT:-}/etc/config/equipe_devices"
	if [ -f "$eq_file" ] || [ -f /etc/config/equipe_devices ]; then
		sections="$(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1)"
		for s in $sections; do
			if [ "$(uci -q get "equipe_devices.$s.ip_protocol" || true)" = "ipv6_only" ]; then
				return 0
			fi
		done
	fi
	for h_sec in $(uci -q show dhcp 2>/dev/null | grep '=host$' | cut -d. -f2 | cut -d= -f1); do
		h_tags="$(uci -q get "dhcp.$h_sec.tag" 2>/dev/null || true)"
		case " $h_tags " in
			*" ark_v6only "*) return 0 ;;
		esac
	done
	return 1
}

ark_sync_ipv6_doh_fastfail() {
	local req_state="${1:-}" cur_mode doh_pref
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	doh_pref="$(uci -q get equipe_perf.settings.dns_doh_enabled || echo 0)"
	if [ "$req_state" != "0" ] && [ "$cur_mode" != "ipv4_only" ] && [ "$doh_pref" != "1" ]; then
		uci -q set firewall.ark_doh_v6_fix=rule
		uci -q set firewall.ark_doh_v6_fix.name='ARK-FastFail-LAN-DoH-Relay-v6'
		uci -q set firewall.ark_doh_v6_fix.src='lan'
		uci -q set firewall.ark_doh_v6_fix.dest='wan'
		uci -q set firewall.ark_doh_v6_fix.family='ipv6'
		uci -q set firewall.ark_doh_v6_fix.proto='tcp udp'
		uci -q set firewall.ark_doh_v6_fix.dest_port='443 853'
		uci -q delete firewall.ark_doh_v6_fix.dest_ip 2>/dev/null || true
		uci -q add_list firewall.ark_doh_v6_fix.dest_ip='2606:4700:4700::1111'
		uci -q add_list firewall.ark_doh_v6_fix.dest_ip='2606:4700:4700::1001'
		uci -q add_list firewall.ark_doh_v6_fix.dest_ip='2606:4700:4700::64'
		uci -q add_list firewall.ark_doh_v6_fix.dest_ip='2606:4700:4700::6400'
		uci -q add_list firewall.ark_doh_v6_fix.dest_ip='2001:4860:4860::8888'
		uci -q add_list firewall.ark_doh_v6_fix.dest_ip='2001:4860:4860::8844'
		uci -q set firewall.ark_doh_v6_fix.target='REJECT'
		uci commit firewall 2>/dev/null || true
	elif [ -n "$(uci -q get firewall.ark_doh_v6_fix 2>/dev/null || true)" ]; then
		uci -q delete firewall.ark_doh_v6_fix 2>/dev/null || true
		uci commit firewall 2>/dev/null || true
	fi
}

_ark_nat64_sync_offload() {
	local enable_nat64="$1" cur_fo cur_hw sv_fo sv_hw can_restore=1
	if [ "$enable_nat64" = "1" ]; then
		cur_fo="$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)"
		cur_hw="$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)"
		if [ "$cur_fo" = "1" ] || [ "$cur_hw" = "1" ]; then
			uci -q set equipe_dashboard.ipv6=ipv6
			if [ -z "$(uci -q get equipe_dashboard.ipv6.saved_nat64_offload 2>/dev/null || true)" ]; then
				uci -q set "equipe_dashboard.ipv6.saved_nat64_offload=$cur_fo"
				uci -q set "equipe_dashboard.ipv6.saved_nat64_offload_hw=$cur_hw"
				uci commit equipe_dashboard 2>/dev/null || true
			fi
			uci -q set firewall.@defaults[0].flow_offloading='0'
			uci -q set firewall.@defaults[0].flow_offloading_hw='0'
			uci commit firewall 2>/dev/null || true
			if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
				. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
			fi
			command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
		fi
	else
		sv_fo="$(uci -q get equipe_dashboard.ipv6.saved_nat64_offload 2>/dev/null || true)"
		sv_hw="$(uci -q get equipe_dashboard.ipv6.saved_nat64_offload_hw 2>/dev/null || true)"
		if [ -n "$sv_fo" ]; then
			if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
				ark_can_restore_fw4_offload || can_restore=0
			else
				local _n64_mw_init="${ARK_ROOT:-}/etc/init.d/mwan3" _n64_mw_cnt=0 _n64_w
				uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && can_restore=0
				command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits && can_restore=0
				command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan && can_restore=0
				case "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" in 1|2) can_restore=0 ;; esac
				[ "$(uci -q get einat.global.enabled 2>/dev/null || echo 0)" = "1" ] && can_restore=0
				command -v ark_einat_configured >/dev/null 2>&1 && ark_einat_configured && can_restore=0
				[ "$(uci -q get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)" = "1" ] && can_restore=0
				if [ "$can_restore" = "1" ] && [ -f "${ARK_ROOT:-}/etc/config/mwan3" ] && \
				   [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
				   { [ -n "${ARK_ROOT:-}" ] || { [ -x "$_n64_mw_init" ] && "$_n64_mw_init" enabled >/dev/null 2>&1; }; }; then
					for _n64_w in $(_ark_mwan3_active_wans 2>/dev/null); do
						[ "$(uci -q get "mwan3.$_n64_w.enabled" 2>/dev/null || echo 0)" = "1" ] && _n64_mw_cnt=$((_n64_mw_cnt + 1))
					done
					[ "$_n64_mw_cnt" -ge 2 ] && can_restore=0
				fi
			fi
			if [ "$can_restore" = "1" ]; then
				uci -q set "firewall.@defaults[0].flow_offloading=$sv_fo"
				uci -q set "firewall.@defaults[0].flow_offloading_hw=${sv_hw:-0}"
				uci commit firewall 2>/dev/null || true
				uci -q delete equipe_dashboard.ipv6.saved_nat64_offload 2>/dev/null || true
				uci -q delete equipe_dashboard.ipv6.saved_nat64_offload_hw 2>/dev/null || true
				uci commit equipe_dashboard 2>/dev/null || true
				if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
					. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
				fi
				command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
			fi
		fi
	fi
}

ark_sync_nat64_jool() {
	local cur_mode need_nat64 ark_etc_dir nat64_sh
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	need_nat64=0
	if [ "$cur_mode" = "ipv6_only" ]; then
		need_nat64=1
	elif [ "$cur_mode" != "ipv4_only" ] && [ "$cur_mode" != "ipv6_clat" ] && ark_has_per_device_ipv6_only; then
		need_nat64=1
	fi

	ark_etc_dir="${ARK_ROOT:-}/etc/ark"
	nat64_sh="${ark_etc_dir}/ark_nat64.sh"

	if [ "$need_nat64" = "1" ]; then
		ark_sync_ipv6_doh_fastfail 1
		_ark_nat64_sync_offload 1
		if [ -z "${ARK_ROOT:-}" ] && ! command -v jool >/dev/null 2>&1; then
			if command -v apk >/dev/null 2>&1; then
				apk add kmod-jool-netfilter jool-tools-netfilter >/dev/null 2>&1 || true
			elif command -v opkg >/dev/null 2>&1; then
				opkg install kmod-jool-netfilter jool-tools-netfilter >/dev/null 2>&1 || true
			fi
		fi
		if [ -n "${ARK_ROOT:-}" ] || command -v jool >/dev/null 2>&1; then
			mkdir -p "$ark_etc_dir"
			cat << 'EOF' > "$nat64_sh"
#!/bin/sh
command -v jool >/dev/null 2>&1 || exit 0
modprobe jool 2>/dev/null || true
if ! jool -i ark_nat64 instance status 2>/dev/null | grep -Eq '^[[:space:]]*Running[[:space:]]*$'; then
	jool instance add "ark_nat64" --netfilter --pool6 64:ff9b::/96 2>/dev/null || true
	jool -i "ark_nat64" global update lowest-ipv6-mtu 1280 2>/dev/null || true
fi
EOF
			chmod +x "$nat64_sh"
			[ -z "${ARK_ROOT:-}" ] && /bin/sh "$nat64_sh" 2>/dev/null || true
			uci -q set firewall.ark_nat64=include
			uci -q set firewall.ark_nat64.type=script
			uci -q set firewall.ark_nat64.path='/etc/ark/ark_nat64.sh'
			is_fw4 && uci -q set firewall.ark_nat64.fw4_compatible='1'
			uci commit firewall 2>/dev/null || true
		fi
	else
		ark_sync_ipv6_doh_fastfail 0
		if [ "$cur_mode" = "ipv6_clat" ]; then
			_ark_nat64_sync_offload 1
		else
			_ark_nat64_sync_offload 0
		fi
		if [ -z "${ARK_ROOT:-}" ] && command -v jool >/dev/null 2>&1; then
			jool instance remove "ark_nat64" >/dev/null 2>&1 || true
		fi
		rm -f "$nat64_sh" 2>/dev/null || true
		if [ -n "$(uci -q get firewall.ark_nat64 || true)" ]; then
			uci -q delete firewall.ark_nat64 2>/dev/null || true
			uci commit firewall 2>/dev/null || true
		fi
	fi
}

ark_sync_lan_ipv6_dns() {
	local no_restart cur_mode lan_dev isp_v6_list isp_raw tok ula_ip6 ula_pfx added_isp=0
	local resolv_file desired_dns desired_pref64 cur_dns cur_pref64 cur_dhcpv6 cur_dns_svc cur_wan_v6
	# SYS-02 / WAN-01 / WIF-01: em modo AP/Satelite/HUB nunca reativar dhcpv6='server' nem reiniciar odhcpd
	if { command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; } || { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode; }; then
		return 0
	fi
	no_restart="${1:-}"
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	[ "$cur_mode" != "ipv4_only" ] || return 0

	lan_dev="$(uci -q get network.lan.device || echo '')"
	if [ -z "$lan_dev" ]; then
		if [ "$(uci -q get network.lan.type)" = "bridge" ] || [ -d /sys/class/net/br-lan ]; then
			lan_dev="br-lan"
		else
			lan_dev="$(uci -q get network.lan.ifname || echo br-lan)"
		fi
	fi

	# Modo global ipv6_only: anuncia DNS64 Cloudflare + PREF64 para toda a LAN;
	# demais modos (dual_stack/selective/nptv6): anuncia DNS normal para nao afetar aparelhos Pilha Dupla
	# (aparelhos individuais ipv6_only recebem DNS64 cirurgico via prerouting_dns64 no nftables)
	desired_pref64=""
	if [ "$cur_mode" = "ipv6_only" ]; then
		desired_dns="2606:4700:4700::64 2606:4700:4700::6400"
		desired_pref64="64:ff9b::/96"
	else
		# Coleta apenas entradas de "dns-server" globais da operadora (wan6 ubus + resolv.conf.auto), ignorando fe80:: link-local
		isp_v6_list=""
		isp_raw=""
		if [ -z "${ARK_ROOT:-}" ] && command -v ubus >/dev/null 2>&1; then
			isp_raw="$(ubus call network.interface.wan6 status 2>/dev/null | awk '
				/"dns-server"[ \t]*:[ \t]*\[/ { in_dns=1; next }
				in_dns && /\]/ { in_dns=0; next }
				in_dns {
					gsub(/[^0-9a-fA-F:]/, " ")
					for (i = 1; i <= NF; i++) if (index($i, ":") > 0) print $i
				}
			' || true)"
		fi
		resolv_file="${ARK_ROOT:-}/tmp/resolv.conf.d/resolv.conf.auto"
		[ -f "$resolv_file" ] || resolv_file="/tmp/resolv.conf.d/resolv.conf.auto"
		if [ -f "$resolv_file" ]; then
			isp_raw="$isp_raw $(awk '/^nameserver[ \t]+.*:/ {print $2}' "$resolv_file" 2>/dev/null || true)"
		fi
		for tok in $isp_raw; do
			case "$tok" in
				*:*:*) ;;
				*) continue ;;
			esac
			case "$tok" in
				fe80:*|FE80:*|::1|::|ff*|FF*|2606:4700:4700::1111|2606:4700:4700::1001|2606:4700:4700::64|2606:4700:4700::6400) continue ;;
			esac
			valid_ipv6 "$tok" || continue
			case " $isp_v6_list " in
				*" $tok "*) continue ;;
			esac
			isp_v6_list="${isp_v6_list:+$isp_v6_list }$tok"
			added_isp=$((added_isp + 1))
			[ "$added_isp" -ge 2 ] && break
		done

		ula_ip6=""
		if [ -z "${ARK_ROOT:-}" ]; then
			ula_ip6="$(ip -6 addr show dev "$lan_dev" scope global 2>/dev/null | awk '/inet6 fd[0-9a-fA-F]{2}:/ {sub(/\/.*/, "", $2); print $2; exit}' || true)"
		fi
		if [ -z "$ula_ip6" ]; then
			ula_pfx="$(uci -q get network.globals.ula_prefix || true)"
			case "$ula_pfx" in
				fd*::/*|FD*::/*) ula_ip6="${ula_pfx%%/*}1" ;;
			esac
		fi

		local dns_fb blocker_on=0
		dns_fb="$(uci -q get equipe_perf.settings.dns_dhcp_fallback || echo 0)"
		case "$dns_fb" in 1|true) dns_fb=1 ;; *) dns_fb=0 ;; esac
		if [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] || [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
			blocker_on=1
		fi

		# Regra de Ouro DNS: o proprio roteador (ULA) DEVE ser o 1o DNS da LAN para que
		# clientes IPv6/Dual-Stack usem o cache RAM (0ms), All-Servers e regras locais.
		# Externos so entram como 2o (fallback) quando explicitamente habilitado e sem bloqueador.
		if [ -n "$ula_ip6" ]; then
			desired_dns="$ula_ip6"
			if [ "$dns_fb" = "1" ] && [ "$blocker_on" = "0" ]; then
				desired_dns="$desired_dns 2606:4700:4700::1111"
			fi
		else
			desired_dns="2606:4700:4700::1111"
			for tok in $isp_v6_list; do
				desired_dns="$desired_dns $tok"
			done
			desired_dns="$desired_dns 2606:4700:4700::1001"
		fi
	fi

	cur_dns="$(uci -q get dhcp.lan.dns || true)"
	cur_pref64="$(uci -q get dhcp.lan.ra_pref64 || true)"
	cur_dhcpv6="$(uci -q get dhcp.lan.dhcpv6 || true)"
	cur_dns_svc="$(uci -q get dhcp.lan.dns_service || true)"
	cur_wan_v6="$(uci -q get dhcp.wan.dhcpv6 || true)"

	if [ "$cur_dns" = "$desired_dns" ] && [ "$cur_pref64" = "$desired_pref64" ] && [ "$cur_dhcpv6" = "server" ] && [ "$cur_dns_svc" = "1" ] && [ "$cur_wan_v6" != "relay" ]; then
		return 0
	fi

	uci -q set dhcp.lan.dhcpv6='server'
	uci -q set dhcp.lan.dns_service='1'
	if [ "$cur_wan_v6" = "relay" ]; then
		uci -q delete dhcp.wan.dhcpv6 2>/dev/null || true
	fi
	if [ -n "$desired_pref64" ]; then
		uci -q set "dhcp.lan.ra_pref64=$desired_pref64"
	else
		uci -q delete dhcp.lan.ra_pref64 2>/dev/null || true
	fi
	uci -q delete dhcp.lan.dns 2>/dev/null || true
	for tok in $desired_dns; do
		uci -q add_list "dhcp.lan.dns=$tok"
	done
	uci commit dhcp 2>/dev/null || true

	if [ "$no_restart" != "no_restart" ] && [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/odhcpd ]; then
		/etc/init.d/odhcpd restart >/dev/null 2>&1 || true
	fi
}

ark_release_per_device_ipv6_only_dhcp() {
	local sections s proto mac host cur_ip cur_tag saved_ip dhcp_changed=0 dev_changed=0 eq_file
	eq_file="${ARK_ROOT:-}/etc/config/equipe_devices"
	[ -f "$eq_file" ] || [ -f /etc/config/equipe_devices ] || return 0
	sections="$(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1)"
	for s in $sections; do
		proto="$(uci -q get "equipe_devices.$s.ip_protocol" || true)"
		[ "$proto" = "ipv6_only" ] || continue
		mac="$(uci -q get "equipe_devices.$s.mac" | tr 'a-f' 'A-F')"
		saved_ip="$(uci -q get "equipe_devices.$s.saved_v4_ip" || true)"
		if [ -n "$mac" ]; then
			host="$(find_dhcp_host "$mac")"
			if [ -n "$host" ]; then
				cur_ip="$(uci -q get "dhcp.$host.ip" || true)"
				cur_tag="$(uci -q get "dhcp.$host.tag" || true)"
				if [ "$cur_ip" = "ignore" ] || [ "$cur_tag" = "ark_v6only" ]; then
					uci -q delete "dhcp.$host.tag" 2>/dev/null || true
					if [ -n "$saved_ip" ] && valid_ipv4 "$saved_ip"; then
						uci -q set "dhcp.$host.ip=$saved_ip"
					else
						uci -q delete "dhcp.$host" 2>/dev/null || true
					fi
					dhcp_changed=1
				fi
			fi
		fi
		uci -q set "equipe_devices.$s.saved_ip_protocol=ipv6_only"
		uci -q set "equipe_devices.$s.ip_protocol=ipv4_only"
		uci -q set "equipe_devices.$s.ipv6_allowed=0"
		dev_changed=1
	done
	[ "$dhcp_changed" = 1 ] && uci commit dhcp 2>/dev/null || true
	[ "$dev_changed" = 1 ] && uci commit equipe_devices 2>/dev/null || true
}

clean_ipv6_selective_firewall() {
	local t lan_dev ark_etc_dir
	ark_etc_dir="${ARK_ROOT:-}/etc/ark"
	if is_fw4; then
		if command -v nft >/dev/null 2>&1; then
			nft delete table inet ark_ipv6_selective 2>/dev/null || true
			for t in $(nft list tables 2>/dev/null | grep 'table netdev ark_ipv6_' | awk '{print $3}'); do
				nft delete table netdev "$t" 2>/dev/null || true
			done
		fi
	elif is_fw3; then
		lan_dev="$(uci -q get network.lan.device || echo '')"
		if [ -z "$lan_dev" ]; then
			if [ "$(uci -q get network.lan.type)" = "bridge" ] || [ -d /sys/class/net/br-lan ]; then
				lan_dev="br-lan"
			else
				lan_dev="$(uci -q get network.lan.ifname || echo br-lan)"
			fi
		fi
		if command -v ip6tables >/dev/null 2>&1; then
			ip6tables -D FORWARD -i "$lan_dev" -j ARK_IPV6_SEL 2>/dev/null || true
			ip6tables -F ARK_IPV6_SEL 2>/dev/null || true
			ip6tables -X ARK_IPV6_SEL 2>/dev/null || true
		fi
		if command -v iptables >/dev/null 2>&1; then
			iptables -D FORWARD -i "$lan_dev" -j ARK_IPV4_BLK 2>/dev/null || true
			iptables -F ARK_IPV4_BLK 2>/dev/null || true
			iptables -X ARK_IPV4_BLK 2>/dev/null || true
			iptables -D INPUT -i "$lan_dev" -j ARK_IPV4_BLK_IN 2>/dev/null || true
			iptables -F ARK_IPV4_BLK_IN 2>/dev/null || true
			iptables -X ARK_IPV4_BLK_IN 2>/dev/null || true
		fi
	fi
	rm -f "${ark_etc_dir}/ark_ipv6_selective."* 2>/dev/null || true
	uci -q delete firewall.ark_ipv6_selective
	uci commit firewall
}

sync_ipv6_selective_firewall() {
	local lan_dev cur_mode allowed_macs blocked_macs ipv6_only_macs sections s val proto m t tmp_nft nft_file apply_sh
	local allowed_str blocked_str v6only_str ark_etc_dir nft_bin eq_file
	ark_etc_dir="${ARK_ROOT:-}/etc/ark"
	mkdir -p "$ark_etc_dir" "${ARK_ROOT:-}/tmp"
	lan_dev="$(uci -q get network.lan.device || echo '')"
	if [ -z "$lan_dev" ]; then
		if [ "$(uci -q get network.lan.type)" = "bridge" ] || [ -d /sys/class/net/br-lan ]; then
			lan_dev="br-lan"
		else
			lan_dev="$(uci -q get network.lan.ifname || echo br-lan)"
		fi
	fi
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"

	allowed_macs=""
	blocked_macs=""
	ipv6_only_macs=""
	ark_reconcile_dhcp_v6only_devices || true
	eq_file="${ARK_ROOT:-}/etc/config/equipe_devices"
	if [ -f "$eq_file" ] || [ -f /etc/config/equipe_devices ]; then
		sections="$(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1)"
		for s in $sections; do
			val="$(uci -q get "equipe_devices.$s.ipv6_allowed" || true)"
			proto="$(uci -q get "equipe_devices.$s.ip_protocol" || true)"
			m="$(uci -q get "equipe_devices.$s.mac" | tr 'A-F' 'a-f')"
			[ -n "$m" ] || continue
			if [ "$proto" = "ipv6_only" ]; then
				ipv6_only_macs="$ipv6_only_macs $m"
				allowed_macs="$allowed_macs $m"
			elif [ "$proto" = "ipv4_only" ]; then
				blocked_macs="$blocked_macs $m"
			elif [ "$proto" = "dual_stack" ]; then
				allowed_macs="$allowed_macs $m"
			elif [ "$val" = "1" ]; then
				allowed_macs="$allowed_macs $m"
			elif [ "$val" = "0" ]; then
				blocked_macs="$blocked_macs $m"
			fi
		done
	fi

	if [ "$cur_mode" = "ipv4_only" ] || [ "$cur_mode" = "ipv6_only" ] || [ "$cur_mode" = "ipv6_clat" ]; then
		clean_ipv6_selective_firewall
		ark_sync_nat64_jool
		return 0
	fi

	ark_sync_nat64_jool

	if [ -n "$ipv6_only_macs" ] && [ -z "$(uci -q get dhcp.lan.dns || true)" ]; then
		ark_sync_lan_ipv6_dns
	fi

	if is_fw4; then
		tmp_nft="${ARK_ROOT:-}/tmp/ark_ipv6_selective.nft"
		nft_file="${ark_etc_dir}/ark_ipv6_selective.nft"
		apply_sh="${ark_etc_dir}/ark_ipv6_selective.sh"
		nft_bin="$(command -v nft 2>/dev/null || echo /usr/sbin/nft)"

		if [ "$cur_mode" != "selective" ] && [ -z "$blocked_macs" ] && [ -z "$ipv6_only_macs" ]; then
			clean_ipv6_selective_firewall
			return 0
		fi

		allowed_str=""
		for m in $allowed_macs; do
			[ -z "$allowed_str" ] && allowed_str="$m" || allowed_str="$allowed_str, $m"
		done
		blocked_str=""
		for m in $blocked_macs; do
			[ -z "$blocked_str" ] && blocked_str="$m" || blocked_str="$blocked_str, $m"
		done
		v6only_str=""
		for m in $ipv6_only_macs; do
			[ -z "$v6only_str" ] && v6only_str="$m" || v6only_str="$v6only_str, $m"
		done

		{
			printf 'table inet ark_ipv6_selective\n'
			printf 'delete table inet ark_ipv6_selective\n'
			printf 'table inet ark_ipv6_selective {\n'
			if [ "$cur_mode" = "selective" ]; then
				printf '\tset allowed_macs {\n\t\ttype ether_addr\n'
				[ -n "$allowed_str" ] && printf '\t\telements = { %s }\n' "$allowed_str"
				printf '\t}\n'
			elif [ -n "$blocked_str" ]; then
				printf '\tset blocked_macs {\n\t\ttype ether_addr\n'
				printf '\t\telements = { %s }\n' "$blocked_str"
				printf '\t}\n'
			fi
			if [ -n "$v6only_str" ]; then
				printf '\tset ipv6_only_macs {\n\t\ttype ether_addr\n'
				printf '\t\telements = { %s }\n' "$v6only_str"
				printf '\t}\n'
				# DNS64 cirurgico via DNAT IPv6 apenas para aparelhos IPv6 Puro (Pilha Dupla permanece intacta em DNS normal)
				if [ -n "${ARK_ROOT:-}" ] || command -v jool >/dev/null 2>&1; then
					printf '\tchain prerouting_dns64 {\n'
					printf '\t\ttype nat hook prerouting priority dstnat; policy accept;\n'
					printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @ipv6_only_macs udp dport 53 dnat ip6 to 2606:4700:4700::64\n' "$lan_dev"
					printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @ipv6_only_macs tcp dport 53 dnat ip6 to 2606:4700:4700::64\n' "$lan_dev"
					printf '\t}\n'
					printf '\tchain postrouting_dns64 {\n'
					printf '\t\ttype nat hook postrouting priority srcnat; policy accept;\n'
					printf '\t\tmeta nfproto ipv6 ip6 saddr fc00::/7 ip6 daddr 2606:4700:4700::64 masquerade\n'
					printf '\t}\n'
				fi
			fi
			printf '\tchain forward_ipv6_selective {\n'
			printf '\t\ttype filter hook forward priority filter - 4; policy accept;\n'
			if [ "$cur_mode" = "selective" ]; then
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr != @allowed_macs reject with icmpv6 type admin-prohibited\n' "$lan_dev"
			elif [ -n "$blocked_str" ]; then
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @blocked_macs reject with icmpv6 type admin-prohibited\n' "$lan_dev"
			fi
			if [ -n "$v6only_str" ]; then
				printf '\t\tmeta nfproto ipv4 iifname "%s" ether saddr @ipv6_only_macs reject with icmp type admin-prohibited\n' "$lan_dev"
			fi
			printf '\t}\n'
			printf '\tchain input_ipv6_selective {\n'
			printf '\t\ttype filter hook input priority filter - 4; policy accept;\n'
			if [ "$cur_mode" = "selective" ]; then
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr != @allowed_macs udp dport 53 reject with icmpv6 type admin-prohibited\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr != @allowed_macs tcp dport 53 reject with icmpv6 type admin-prohibited\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr != @allowed_macs icmpv6 type nd-router-solicit drop\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr != @allowed_macs udp dport 547 drop\n' "$lan_dev"
			elif [ -n "$blocked_str" ]; then
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @blocked_macs udp dport 53 reject with icmpv6 type admin-prohibited\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @blocked_macs tcp dport 53 reject with icmpv6 type admin-prohibited\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @blocked_macs icmpv6 type nd-router-solicit drop\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv6 iifname "%s" ether saddr @blocked_macs udp dport 547 drop\n' "$lan_dev"
			fi
			if [ -n "$v6only_str" ]; then
				# Nota: UDP 67 permanece liberado para o dnsmasq entregar RFC 8925 Option 108 (IPv6-Only Preferred)
				printf '\t\tmeta nfproto ipv4 iifname "%s" ether saddr @ipv6_only_macs udp dport 53 reject with icmp type admin-prohibited\n' "$lan_dev"
				printf '\t\tmeta nfproto ipv4 iifname "%s" ether saddr @ipv6_only_macs tcp dport 53 reject with icmp type admin-prohibited\n' "$lan_dev"
			fi
			printf '\t}\n'
			printf '}\n'
		} > "$tmp_nft"

		# Limpeza preventiva de tabelas netdev legadas que bloqueavam portas inteiras da bridge
		for t in $("$nft_bin" list tables 2>/dev/null | grep 'table netdev ark_ipv6_' | awk '{print $3}'); do
			"$nft_bin" delete table netdev "$t" 2>/dev/null || true
		done

		if ! "$nft_bin" -c -f "$tmp_nft" 2>/dev/null; then
			rm -f "$tmp_nft"
			echo "Erro de sintaxe nftables no filtro IPv6" >&2
			return 1
		fi
		mv -f "$tmp_nft" "$nft_file"
		cat << 'EOF' > "$apply_sh"
#!/bin/sh
[ -f /etc/ark/ark_ipv6_selective.nft ] && /usr/sbin/nft -f /etc/ark/ark_ipv6_selective.nft 2>/dev/null || true
EOF
		chmod +x "$apply_sh"
		"$nft_bin" delete table inet ark_ipv6_selective 2>/dev/null || true
		for t in $("$nft_bin" list tables 2>/dev/null | grep 'table netdev ark_ipv6_' | awk '{print $3}'); do
			"$nft_bin" delete table netdev "$t" 2>/dev/null || true
		done
		"$nft_bin" -f "$nft_file" 2>/dev/null || true
		uci -q set firewall.ark_ipv6_selective=include
		uci -q set firewall.ark_ipv6_selective.type=script
		uci -q set "firewall.ark_ipv6_selective.path=/etc/ark/ark_ipv6_selective.sh"
		uci -q set firewall.ark_ipv6_selective.fw4_compatible='1'
		uci commit firewall

	elif is_fw3; then
		apply_sh="${ark_etc_dir}/ark_ipv6_selective.sh"
		if [ "$cur_mode" != "selective" ] && [ -z "$blocked_macs" ] && [ -z "$ipv6_only_macs" ]; then
			clean_ipv6_selective_firewall
			return 0
		fi
		cat << EOF > "$apply_sh"
#!/bin/sh
lan_dev="\$(uci -q get network.lan.device || uci -q get network.lan.ifname || echo br-lan)"
EOF
		if command -v ip6tables >/dev/null 2>&1; then
			if [ "$cur_mode" = "selective" ]; then
				cat << 'EOF' >> "$apply_sh"
ip6tables -F ARK_IPV6_SEL 2>/dev/null || ip6tables -N ARK_IPV6_SEL 2>/dev/null
ip6tables -D FORWARD -i "$lan_dev" -j ARK_IPV6_SEL 2>/dev/null || true
ip6tables -I FORWARD 1 -i "$lan_dev" -j ARK_IPV6_SEL
EOF
				for m in $allowed_macs; do
					printf 'ip6tables -A ARK_IPV6_SEL -m mac --mac-source %s -j RETURN\n' "$m" >> "$apply_sh"
				done
				printf 'ip6tables -A ARK_IPV6_SEL -j REJECT --reject-with icmp6-adm-prohibited\n' >> "$apply_sh"
			elif [ -n "$blocked_macs" ]; then
				cat << 'EOF' >> "$apply_sh"
ip6tables -F ARK_IPV6_SEL 2>/dev/null || ip6tables -N ARK_IPV6_SEL 2>/dev/null
ip6tables -D FORWARD -i "$lan_dev" -j ARK_IPV6_SEL 2>/dev/null || true
ip6tables -I FORWARD 1 -i "$lan_dev" -j ARK_IPV6_SEL
EOF
				for m in $blocked_macs; do
					printf 'ip6tables -A ARK_IPV6_SEL -m mac --mac-source %s -j REJECT --reject-with icmp6-adm-prohibited\n' "$m" >> "$apply_sh"
				done
			else
				cat << 'EOF' >> "$apply_sh"
ip6tables -D FORWARD -i "$lan_dev" -j ARK_IPV6_SEL 2>/dev/null || true
ip6tables -F ARK_IPV6_SEL 2>/dev/null || true
ip6tables -X ARK_IPV6_SEL 2>/dev/null || true
EOF
			fi
		fi
		if is_fw3 && command -v iptables >/dev/null 2>&1; then
			if [ -n "$ipv6_only_macs" ]; then
				cat << 'EOF' >> "$apply_sh"
iptables -F ARK_IPV4_BLK 2>/dev/null || iptables -N ARK_IPV4_BLK 2>/dev/null
iptables -D FORWARD -i "$lan_dev" -j ARK_IPV4_BLK 2>/dev/null || true
iptables -I FORWARD 1 -i "$lan_dev" -j ARK_IPV4_BLK
iptables -F ARK_IPV4_BLK_IN 2>/dev/null || iptables -N ARK_IPV4_BLK_IN 2>/dev/null
iptables -D INPUT -i "$lan_dev" -j ARK_IPV4_BLK_IN 2>/dev/null || true
iptables -I INPUT 1 -i "$lan_dev" -j ARK_IPV4_BLK_IN
EOF
				for m in $ipv6_only_macs; do
					printf 'iptables -A ARK_IPV4_BLK -m mac --mac-source %s -j REJECT --reject-with icmp-admin-prohibited\n' "$m" >> "$apply_sh"
					printf 'iptables -A ARK_IPV4_BLK_IN -m mac --mac-source %s -p udp --dport 53 -j REJECT --reject-with icmp-admin-prohibited\n' "$m" >> "$apply_sh"
					printf 'iptables -A ARK_IPV4_BLK_IN -m mac --mac-source %s -p tcp --dport 53 -j REJECT --reject-with icmp-admin-prohibited\n' "$m" >> "$apply_sh"
				done
			else
				cat << 'EOF' >> "$apply_sh"
iptables -D FORWARD -i "$lan_dev" -j ARK_IPV4_BLK 2>/dev/null || true
iptables -F ARK_IPV4_BLK 2>/dev/null || true
iptables -X ARK_IPV4_BLK 2>/dev/null || true
iptables -D INPUT -i "$lan_dev" -j ARK_IPV4_BLK_IN 2>/dev/null || true
iptables -F ARK_IPV4_BLK_IN 2>/dev/null || true
iptables -X ARK_IPV4_BLK_IN 2>/dev/null || true
EOF
			fi
		fi
		chmod +x "$apply_sh"
		[ -z "${ARK_ROOT:-}" ] && /bin/sh "$apply_sh" 2>/dev/null || true
		uci -q set firewall.ark_ipv6_selective=include
		uci -q set firewall.ark_ipv6_selective.type=script
		uci -q set "firewall.ark_ipv6_selective.path=/etc/ark/ark_ipv6_selective.sh"
		uci commit firewall
	fi
}

ark_has_multi_wan() {
	local w auto dis p d cnt=0
	for w in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
		[ "$w" != "wan6" ] || continue
		auto="$(uci -q get "network.$w.auto" || printf '1')"
		dis="$(uci -q get "network.$w.disabled" || printf '0')"
		[ "$auto" != "0" ] && [ "$dis" != "1" ] || continue
		p="$(uci -q get "network.$w.proto" || printf 'none')"
		d="$(uci -q get "network.$w.device" || uci -q get "network.$w.ifname" || printf '')"
		if [ "$p" != "none" ] && [ "$p" != "dhcpv6" ] && [ -n "$d" ]; then
			cnt=$((cnt + 1))
		fi
	done
	[ "$cnt" -ge 2 ]
}

sync_nptv6_firewall() {
	local zone cur_masq6
	zone="$(firewall_wan_zone_section)"
	if [ -n "$zone" ]; then
		if [ -z "$(uci -q get equipe_dashboard.ipv6.saved_nptv6_masq6 2>/dev/null || true)" ]; then
			cur_masq6="$(uci -q get "firewall.$zone.masq6" 2>/dev/null || true)"
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set "equipe_dashboard.ipv6.saved_nptv6_masq6=${cur_masq6:-__unset__}"
			uci commit equipe_dashboard 2>/dev/null || true
		fi
		if ark_has_multi_wan; then
			uci -q set "firewall.$zone.masq6=1"
		else
			uci -q delete "firewall.$zone.masq6"
		fi
		uci commit firewall
	fi
}

clean_nptv6_firewall() {
	local zone saved_masq6 cur_mode
	zone="$(firewall_wan_zone_section)"
	if [ -n "$zone" ]; then
		saved_masq6="$(uci -q get equipe_dashboard.ipv6.saved_nptv6_masq6 2>/dev/null || true)"
		if [ -n "$saved_masq6" ]; then
			if [ "$saved_masq6" = "__unset__" ]; then
				uci -q delete "firewall.$zone.masq6" 2>/dev/null || true
			else
				uci -q set "firewall.$zone.masq6=$saved_masq6"
			fi
			uci commit firewall
			uci -q delete equipe_dashboard.ipv6.saved_nptv6_masq6 2>/dev/null || true
			uci commit equipe_dashboard 2>/dev/null || true
		else
			cur_mode="$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)"
			if [ "$cur_mode" = "nptv6" ]; then
				uci -q delete "firewall.$zone.masq6" 2>/dev/null || true
				uci commit firewall
			fi
		fi
	fi
}

save_pre_clat_state() {
	local cur_mode existing_prev prev_defroute prev_peerdns prev_ignore prev_metric
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	existing_prev="$(uci -q get equipe_dashboard.ipv6.saved_clat_prev_mode || echo '')"
	if [ "$cur_mode" = "ipv6_clat" ] || [ -n "$existing_prev" ]; then
		return 0
	fi

	prev_defroute="$(uci -q get network.wan.defaultroute || echo '__unset__')"
	prev_peerdns="$(uci -q get network.wan.peerdns || echo '__unset__')"
	prev_ignore="$(uci -q get dhcp.lan.ignore || echo '__unset__')"
	prev_metric="$(uci -q get network.wan.metric || echo '__unset__')"

	uci -q set equipe_dashboard.ipv6=ipv6
	uci -q set "equipe_dashboard.ipv6.saved_clat_prev_mode=$cur_mode"
	uci -q set "equipe_dashboard.ipv6.saved_clat_wan_defroute=$prev_defroute"
	uci -q set "equipe_dashboard.ipv6.saved_clat_wan_peerdns=$prev_peerdns"
	uci -q set "equipe_dashboard.ipv6.saved_clat_lan_ignore=$prev_ignore"
	uci -q set "equipe_dashboard.ipv6.saved_clat_wan_metric=$prev_metric"
	uci commit equipe_dashboard
}

ark_register_cloudflare_warp_v6() {
	local priv_k pub_k payload resp v4_addr peer_pub ep_v6
	priv_k="$(uci -q get equipe_dashboard.ipv6.warp_privkey || echo '')"
	v4_addr="$(uci -q get equipe_dashboard.ipv6.warp_v4_addr || echo '')"
	if [ -n "$priv_k" ] && [ -n "$v4_addr" ]; then
		return 0
	fi
	if [ -z "${ARK_ROOT:-}" ] && ! command -v wg >/dev/null 2>&1; then
		if command -v apk >/dev/null 2>&1; then
			apk add wireguard-tools kmod-wireguard >/dev/null 2>&1 || true
		elif command -v opkg >/dev/null 2>&1; then
			opkg install wireguard-tools kmod-wireguard >/dev/null 2>&1 || true
		fi
	fi
	command -v wg >/dev/null 2>&1 || return 1
	priv_k="$(wg genkey 2>/dev/null || echo '')"
	[ -n "$priv_k" ] || return 1
	pub_k="$(printf '%s' "$priv_k" | wg pubkey 2>/dev/null || echo '')"
	[ -n "$pub_k" ] || return 1

	payload="{\"key\":\"$pub_k\",\"install_id\":\"\",\"warp_enabled\":true,\"tos\":\"2026-01-01T00:00:00.000Z\",\"type\":\"Linux\",\"locale\":\"en_US\"}"
	resp=""
	if [ -z "${ARK_ROOT:-}" ]; then
		if command -v curl >/dev/null 2>&1; then
			resp="$(curl -6 -s --max-time 5 -H 'Content-Type: application/json' -d "$payload" 'https://api.cloudflareclient.com/v0a2158/reg' 2>/dev/null || curl -s --max-time 5 -H 'Content-Type: application/json' -d "$payload" 'https://api.cloudflareclient.com/v0a2158/reg' 2>/dev/null || echo '')"
		elif command -v uclient-fetch >/dev/null 2>&1; then
			resp="$(uclient-fetch -q -O - --timeout=5 --header='Content-Type: application/json' --post-data="$payload" 'https://api.cloudflareclient.com/v0a2158/reg' 2>/dev/null || echo '')"
		fi
	fi

	v4_addr=""
	peer_pub="bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="
	ep_v6="2606:4700:d0::a29f:c001"
	if [ -n "$resp" ] && command -v jsonfilter >/dev/null 2>&1; then
		v4_addr="$(printf '%s' "$resp" | jsonfilter -e '@.config.interface.addresses.v4' 2>/dev/null || echo '')"
		peer_pub="$(printf '%s' "$resp" | jsonfilter -e '@.config.peers[0].public_key' 2>/dev/null || echo "$peer_pub")"
	elif [ -n "$resp" ]; then
		v4_addr="$(printf '%s' "$resp" | sed -n 's/.*"v4":"\([0-9.]*\)".*/\1/p' | head -n 1)"
	fi
	if [ -z "$v4_addr" ]; then
		if [ -n "${ARK_ROOT:-}" ]; then
			v4_addr="172.16.0.2"
		else
			# Em hardware real, falha na API Cloudflare WARP deve acionar fallback 464xlat (nunca subir chave nao registrada)
			return 1
		fi
	fi
	case "$v4_addr" in */*) ;; *) v4_addr="$v4_addr/32" ;; esac

	uci -q set equipe_dashboard.ipv6=ipv6
	uci -q set "equipe_dashboard.ipv6.warp_privkey=$priv_k"
	uci -q set "equipe_dashboard.ipv6.warp_v4_addr=$v4_addr"
	uci -q set "equipe_dashboard.ipv6.warp_peer_pub=$peer_pub"
	uci -q set "equipe_dashboard.ipv6.warp_endpoint=$ep_v6"
	uci commit equipe_dashboard
	return 0
}

sync_ipv6_clat_tunnel() {
	local saved_defroute warp_priv warp_v4 warp_pub warp_ep zone engine_mode proto_wg proto_xlat
	save_pre_clat_state
	saved_defroute="$(uci -q get equipe_dashboard.ipv6.saved_clat_wan_defroute || echo '__unset__')"

	uci -q delete network.ark_clat6 2>/dev/null || true
	uci -q delete network.ark_clat6_peer 2>/dev/null || true

	if ark_register_cloudflare_warp_v6; then
		warp_priv="$(uci -q get equipe_dashboard.ipv6.warp_privkey || echo '')"
		warp_v4="$(uci -q get equipe_dashboard.ipv6.warp_v4_addr || echo '172.16.0.2/32')"
		warp_pub="$(uci -q get equipe_dashboard.ipv6.warp_peer_pub || echo 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=')"
		warp_ep="$(uci -q get equipe_dashboard.ipv6.warp_endpoint || echo '2606:4700:d0::a29f:c001')"
		proto_wg="wireguard"
		uci -q set network.ark_clat6=interface
		uci -q set "network.ark_clat6.proto=$proto_wg"
		uci -q set "network.ark_clat6.private_key=$warp_priv"
		uci -q set "network.ark_clat6.mtu=1412"
		uci -q set "network.ark_clat6.metric=5"
		uci -q set "network.ark_clat6.nohostroute=1"
		uci -q add_list "network.ark_clat6.addresses=$warp_v4"

		uci -q set network.ark_clat6_peer=wireguard_ark_clat6
		uci -q set "network.ark_clat6_peer.description=Cloudflare Anycast IPv6 Gateway"
		uci -q set "network.ark_clat6_peer.public_key=$warp_pub"
		uci -q set "network.ark_clat6_peer.endpoint_host=$warp_ep"
		uci -q set "network.ark_clat6_peer.endpoint_port=2408"
		uci -q set "network.ark_clat6_peer.route_allowed_ips=1"
		uci -q set "network.ark_clat6_peer.persistent_keepalive=25"
		uci -q add_list "network.ark_clat6_peer.allowed_ips=0.0.0.0/0"
		engine_mode="cloudflare_anycast"
	else
		local xlat_proto_file="${ARK_ROOT:-}/lib/netifd/proto/464xlat.sh"
		if [ -z "${ARK_ROOT:-}" ] && [ ! -f "$xlat_proto_file" ]; then
			if command -v apk >/dev/null 2>&1; then
				apk add 464xlat kmod-nat46 >/dev/null 2>&1 || { apk update >/dev/null 2>&1 || true; apk add 464xlat kmod-nat46 >/dev/null 2>&1; } || true
			elif command -v opkg >/dev/null 2>&1; then
				opkg install 464xlat kmod-nat46 >/dev/null 2>&1 || { opkg update >/dev/null 2>&1 || true; opkg install 464xlat kmod-nat46 >/dev/null 2>&1; } || true
			fi
		fi
		# L3-P0-213: validar 464xlat antes de gravar ark_clat6 ou network.wan.defaultroute='0'
		if [ ! -f "$xlat_proto_file" ]; then
			echo "Modo ipv6_clat abortado: Cloudflare WARP indisponivel e protocolo 464xlat (/lib/netifd/proto/464xlat.sh) ausente. Rota default IPv4 preservada." >&2
			return 3
		fi
		proto_xlat="464xlat"
		uci -q set network.ark_clat6=interface
		uci -q set "network.ark_clat6.proto=$proto_xlat"
		uci -q set "network.ark_clat6.tunlink=wan6"
		uci -q set "network.ark_clat6.ip6prefix=64:ff9b::/96"
		uci -q set "network.ark_clat6.metric=5"
		uci -q del_list dhcp.@dnsmasq[0].server='2606:4700:4700::64' 2>/dev/null || true
		uci -q del_list dhcp.@dnsmasq[0].server='2606:4700:4700::6400' 2>/dev/null || true
		uci -q add_list dhcp.@dnsmasq[0].server='2606:4700:4700::64'
		uci -q add_list dhcp.@dnsmasq[0].server='2606:4700:4700::6400'
		engine_mode="464xlat"
	fi

	uci -q delete network.ark_clat_local 2>/dev/null || true
	uci -q delete network.ark_clat_p2p 2>/dev/null || true
	uci -q delete firewall.ark_clat_p2p_udp 2>/dev/null || true
	uci -q delete firewall.ark_clat_p2p_low 2>/dev/null || true
	uci -q delete firewall.ark_clat_p2p_out 2>/dev/null || true

	local wan_proto="$(uci -q get network.wan.proto || echo '')"
	if [ -n "$wan_proto" ]; then
		if [ "$engine_mode" = "cloudflare_anycast" ]; then
			local fallback_metric="20"
			uci -q set "network.wan.metric=$fallback_metric"
			if [ "$wan_proto" != "none" ] && [ "$wan_proto" != "dhcpv6" ]; then
				uci -q set network.ark_clat_local=rule
				uci -q set network.ark_clat_local.mark='0x4000/0x4000'
				uci -q set network.ark_clat_local.lookup='main'
				uci -q set network.ark_clat_local.suppress_prefixlength='0'
				uci -q set network.ark_clat_local.priority='895'

				uci -q set network.ark_clat_p2p=rule
				uci -q set network.ark_clat_p2p.mark='0x4000/0x4000'
				uci -q set network.ark_clat_p2p.lookup='5200'
				uci -q set network.ark_clat_p2p.priority='902'

				uci -q set firewall.ark_clat_p2p_udp=rule
				uci -q set firewall.ark_clat_p2p_udp.name='ARK-CLAT-P2P-UDP-Bypass'
				uci -q set firewall.ark_clat_p2p_udp.src='lan'
				uci -q set firewall.ark_clat_p2p_udp.dest='*'
				uci -q set firewall.ark_clat_p2p_udp.family='ipv4'
				uci -q set firewall.ark_clat_p2p_udp.proto='udp'
				uci -q set firewall.ark_clat_p2p_udp.dest_port='1024-65535'
				uci -q set firewall.ark_clat_p2p_udp.set_mark='0x4000/0x4000'
				uci -q set firewall.ark_clat_p2p_udp.target='MARK'

				uci -q set firewall.ark_clat_p2p_low=rule
				uci -q set firewall.ark_clat_p2p_low.name='ARK-CLAT-P2P-LowUDP-Bypass'
				uci -q set firewall.ark_clat_p2p_low.src='lan'
				uci -q set firewall.ark_clat_p2p_low.dest='*'
				uci -q set firewall.ark_clat_p2p_low.family='ipv4'
				uci -q set firewall.ark_clat_p2p_low.proto='udp'
				uci -q set firewall.ark_clat_p2p_low.dest_port='88 500'
				uci -q set firewall.ark_clat_p2p_low.set_mark='0x4000/0x4000'
				uci -q set firewall.ark_clat_p2p_low.target='MARK'

				uci -q set firewall.ark_clat_p2p_out=rule
				uci -q set firewall.ark_clat_p2p_out.name='ARK-CLAT-Output-STUN-Bypass'
				uci -q set firewall.ark_clat_p2p_out.dest='*'
				uci -q set firewall.ark_clat_p2p_out.family='ipv4'
				uci -q set firewall.ark_clat_p2p_out.proto='udp'
				uci -q set firewall.ark_clat_p2p_out.dest_port='3478 3479 5349 19302'
				uci -q set firewall.ark_clat_p2p_out.set_mark='0x4000/0x4000'
				uci -q set firewall.ark_clat_p2p_out.target='MARK'

				if [ -f "${ARK_ROOT:-}/etc/config/upnpd" ] || [ -f /etc/config/upnpd ]; then
					uci -q set upnpd.config.external_iface='wan'
					uci commit upnpd 2>/dev/null || true
				fi
			fi
		else
			local disable_defroute="0"
			uci -q set "network.wan.defaultroute=$disable_defroute"
		fi
	fi

	zone="$(firewall_wan_zone_section)"
	if [ -n "$zone" ]; then
		uci -q del_list "firewall.$zone.network=ark_clat6" 2>/dev/null || true
		uci -q add_list "firewall.$zone.network=ark_clat6"
	fi

	uci -q set equipe_dashboard.ipv6=ipv6
	uci -q set "equipe_dashboard.ipv6.clat_engine=$engine_mode"
	uci commit network
	uci commit dhcp
	uci commit firewall
	uci commit equipe_dashboard
	command -v ark_sync_clat_p2p_routes >/dev/null 2>&1 && ark_sync_clat_p2p_routes >/dev/null 2>&1 || true
}

clean_ipv6_clat_tunnel() {
	local saved_defroute saved_peerdns saved_ignore saved_metric zone cur_mode
	saved_defroute="$(uci -q get equipe_dashboard.ipv6.saved_clat_wan_defroute || echo '')"
	saved_peerdns="$(uci -q get equipe_dashboard.ipv6.saved_clat_wan_peerdns || echo '')"
	saved_ignore="$(uci -q get equipe_dashboard.ipv6.saved_clat_lan_ignore || echo '')"
	saved_metric="$(uci -q get equipe_dashboard.ipv6.saved_clat_wan_metric || echo '')"
	cur_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo '')"

	uci -q delete network.ark_clat6 2>/dev/null || true
	uci -q delete network.ark_clat6_peer 2>/dev/null || true
	uci -q delete network.ark_clat_local 2>/dev/null || true
	uci -q delete network.ark_clat_p2p 2>/dev/null || true
	uci -q delete firewall.ark_clat_p2p_udp 2>/dev/null || true
	uci -q delete firewall.ark_clat_p2p_low 2>/dev/null || true
	uci -q delete firewall.ark_clat_p2p_out 2>/dev/null || true

	if [ -n "$saved_defroute" ]; then
		if [ "$saved_defroute" = "__unset__" ]; then
			uci -q delete network.wan.defaultroute 2>/dev/null || true
		else
			uci -q set "network.wan.defaultroute=$saved_defroute"
		fi
	elif [ "$cur_mode" = "ipv6_clat" ]; then
		local def_restore="1"
		uci -q set "network.wan.defaultroute=$def_restore"
	fi

	if [ -n "$saved_peerdns" ]; then
		if [ "$saved_peerdns" = "__unset__" ]; then
			uci -q delete network.wan.peerdns 2>/dev/null || true
		else
			uci -q set "network.wan.peerdns=$saved_peerdns"
		fi
	fi

	if [ -n "$saved_metric" ]; then
		if [ "$saved_metric" = "__unset__" ]; then
			uci -q delete network.wan.metric 2>/dev/null || true
		else
			uci -q set "network.wan.metric=$saved_metric"
		fi
	fi

	if [ -n "$saved_ignore" ]; then
		if [ "$saved_ignore" = "__unset__" ]; then
			uci -q delete dhcp.lan.ignore 2>/dev/null || true
		else
			uci -q set "dhcp.lan.ignore=$saved_ignore"
		fi
	fi

	uci -q del_list dhcp.@dnsmasq[0].server='2606:4700:4700::64' 2>/dev/null || true
	uci -q del_list dhcp.@dnsmasq[0].server='2606:4700:4700::6400' 2>/dev/null || true

	zone="$(firewall_wan_zone_section)"
	if [ -n "$zone" ]; then
		uci -q del_list "firewall.$zone.network=ark_clat6" 2>/dev/null || true
	fi

	uci -q delete equipe_dashboard.ipv6.saved_clat_prev_mode 2>/dev/null || true
	uci -q delete equipe_dashboard.ipv6.saved_clat_wan_defroute 2>/dev/null || true
	uci -q delete equipe_dashboard.ipv6.saved_clat_wan_peerdns 2>/dev/null || true
	uci -q delete equipe_dashboard.ipv6.saved_clat_lan_ignore 2>/dev/null || true
	uci -q delete equipe_dashboard.ipv6.saved_clat_wan_metric 2>/dev/null || true
	uci -q delete equipe_dashboard.ipv6.clat_engine 2>/dev/null || true

	uci commit network
	uci commit dhcp
	uci commit firewall
	uci commit equipe_dashboard

	if [ -z "${ARK_ROOT:-}" ]; then
		ifdown ark_clat6 >/dev/null 2>&1 || true
		ip link del ark_clat6 >/dev/null 2>&1 || true
		command -v ark_sync_clat_p2p_routes >/dev/null 2>&1 && ark_sync_clat_p2p_routes >/dev/null 2>&1 || true
	fi
}

set_ipv6_mode() {
	local mode prev_v6 clat_prev_mode
	mode="$1"
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "Ajustes IPv6 indisponiveis em Modo AP/HUB/Satelite" >&2
		exit 2
	fi
	prev_v6="$(uci -q get equipe_dashboard.ipv6.mode || true)"
	case "$mode" in
		ipv4_only)
			clean_ipv6_clat_tunnel
			disable_ipv6_full
			clean_ipv6_selective_firewall
			ark_release_per_device_ipv6_only_dhcp
			clean_nptv6_firewall
			if ! ark_is_satellite_or_ap; then
				[ "$prev_v6" = "ipv6_only" ] && uci -q delete dhcp.lan.ignore && uci commit dhcp
			fi
			uci -q delete dhcp.lan.ra_pref64 2>/dev/null || true
			uci commit dhcp 2>/dev/null || true
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set equipe_dashboard.ipv6.mode='ipv4_only'
			uci commit equipe_dashboard
			ark_sync_nat64_jool
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/rpcd reload >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
			echo ok
			;;
		dual_stack)
			clean_ipv6_clat_tunnel
			enable_ipv6_dual_stack
			clean_nptv6_firewall
			[ "$prev_v6" = "ipv6_only" ] && uci -q delete dhcp.lan.ignore && uci commit dhcp
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set equipe_dashboard.ipv6.mode='dual_stack'
			uci commit equipe_dashboard
			ark_sync_lan_ipv6_dns
			sync_ipv6_selective_firewall
			ark_sync_nat64_jool
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/rpcd reload >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
			echo ok
			;;
		selective)
			clean_ipv6_clat_tunnel
			enable_ipv6_dual_stack
			clean_nptv6_firewall
			[ "$prev_v6" = "ipv6_only" ] && uci -q delete dhcp.lan.ignore && uci commit dhcp
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set equipe_dashboard.ipv6.mode='selective'
			uci commit equipe_dashboard
			ark_sync_lan_ipv6_dns
			sync_ipv6_selective_firewall
			ark_sync_nat64_jool
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/rpcd reload >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
			echo ok
			;;
		nptv6)
			clean_ipv6_clat_tunnel
			enable_ipv6_dual_stack
			sync_nptv6_firewall
			uci -q set equipe_dashboard.ipv6.relay='0'
			uci -q set dhcp.lan.dhcpv6='server'
			uci -q set dhcp.lan.ra='server'
			uci -q set dhcp.lan.ndp='disabled'
			_ark_ipv6_sync_rfc9096
			uci -q delete dhcp.wan.dhcpv6
			uci -q delete dhcp.wan.ra
			uci -q delete dhcp.wan.ndp
			uci -q delete dhcp.wan.master
			uci -q delete dhcp.wan6.dhcpv6 2>/dev/null || true
			uci -q delete dhcp.wan6.ra 2>/dev/null || true
			uci -q delete dhcp.wan6.ndp 2>/dev/null || true
			uci -q delete dhcp.wan6.master 2>/dev/null || true
			[ "$prev_v6" = "ipv6_only" ] && uci -q delete dhcp.lan.ignore
			uci commit dhcp
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set equipe_dashboard.ipv6.mode='nptv6'
			uci commit equipe_dashboard
			ark_sync_lan_ipv6_dns no_restart
			sync_ipv6_selective_firewall
			ark_sync_nat64_jool
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; /etc/init.d/odhcpd restart >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/rpcd reload >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
			echo ok
			;;
		ipv6_only)
			if [ -z "${ARK_ROOT:-}" ] && ! command -v jool >/dev/null 2>&1; then
				if command -v apk >/dev/null 2>&1; then
					apk add kmod-jool-netfilter jool-tools-netfilter >/dev/null 2>&1 || true
				elif command -v opkg >/dev/null 2>&1; then
					opkg install kmod-jool-netfilter jool-tools-netfilter >/dev/null 2>&1 || true
				fi
				if ! command -v jool >/dev/null 2>&1; then
					echo "Modo IPv6-Only bloqueado: pacote Jool NAT64 (jool-tools-netfilter) indisponivel neste roteador. DHCPv4 da LAN preservado para evitar perda de conectividade." >&2
					exit 3
				fi
			fi
			clean_ipv6_clat_tunnel
			enable_ipv6_dual_stack
			clean_nptv6_firewall
			clean_ipv6_selective_firewall
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set equipe_dashboard.ipv6.relay='0'
			uci -q set dhcp.lan.ra='server'
			uci -q set dhcp.lan.dhcpv6='server'
			uci -q set dhcp.lan.ndp='disabled'
			uci -q delete dhcp.wan.dhcpv6
			uci -q delete dhcp.wan.ra
			uci -q delete dhcp.wan.ndp
			uci -q delete dhcp.wan.master
			uci -q delete dhcp.wan6.dhcpv6 2>/dev/null || true
			uci -q delete dhcp.wan6.ra 2>/dev/null || true
			uci -q delete dhcp.wan6.ndp 2>/dev/null || true
			uci -q delete dhcp.wan6.master 2>/dev/null || true
			uci -q set dhcp.lan.ignore='1'
			uci commit dhcp
			uci -q set equipe_dashboard.ipv6.mode='ipv6_only'
			uci commit equipe_dashboard
			ark_sync_nat64_jool
			ark_sync_lan_ipv6_dns
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/rpcd reload >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
			echo ok
			;;
		ipv6_clat)
			clat_prev_mode="${prev_v6:-dual_stack}"
			save_pre_clat_state
			enable_ipv6_dual_stack
			clean_nptv6_firewall
			clean_ipv6_selective_firewall
			[ "$prev_v6" = "ipv6_only" ] && uci -q delete dhcp.lan.ignore
			uci -q delete dhcp.lan.ra_pref64 2>/dev/null || true
			uci commit dhcp
			if ! sync_ipv6_clat_tunnel; then
				clean_ipv6_clat_tunnel
				case "$clat_prev_mode" in
					ipv4_only|dual_stack|selective|nptv6|ipv6_only)
						set_ipv6_mode "$clat_prev_mode" >/dev/null 2>&1 || true
						;;
				esac
				return 3
			fi
			uci -q set equipe_dashboard.ipv6=ipv6
			uci -q set equipe_dashboard.ipv6.mode='ipv6_clat'
			uci commit equipe_dashboard
			ark_sync_nat64_jool
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/rpcd reload >/dev/null 2>&1 || true; ark_invalidate_caches) >/dev/null 2>&1 </dev/null &
			echo ok
			;;
		restore_clat)
			local target_prev
			target_prev="$(uci -q get equipe_dashboard.ipv6.saved_clat_prev_mode || echo 'dual_stack')"
			case "$target_prev" in
				ipv4_only|dual_stack|selective|nptv6|ipv6_only) ;;
				*) target_prev="dual_stack" ;;
			esac
			set_ipv6_mode "$target_prev"
			;;
		*)
			echo "Modo invalido: $mode (use: ipv4_only, dual_stack, selective, nptv6, ipv6_only, ipv6_clat, restore_clat)" >&2
			exit 2
			;;
	esac
}

set_ipv6_relay() {
	local state mode
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		echo "NDP Relay indisponivel em Modo AP/HUB/Satelite" >&2
		exit 2
	fi
	state="$1"
	case "$state" in 1|true) state=1 ;; *) state=0 ;; esac
	mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	if [ "$state" = "1" ] && [ "$mode" = "nptv6" ]; then
		echo "O modo NDP Relay e incompativel com NPTv6 (NPTv6 exige Servidor Direto de ULA)" >&2
		exit 2
	fi
	if [ "$state" = "1" ] && [ "$mode" = "ipv4_only" ]; then
		echo "NDP Relay nao pode ser ativado no modo IPv4 Puro" >&2
		exit 2
	fi
	uci -q set equipe_dashboard.ipv6=ipv6
	uci -q set "equipe_dashboard.ipv6.relay=$state"
	uci commit equipe_dashboard

	if [ "$mode" != "ipv4_only" ]; then
		if [ "$state" = 1 ]; then
			uci -q set dhcp.lan.dhcpv6='server'
			uci -q set dhcp.lan.ra='relay'
			uci -q set dhcp.lan.ndp='relay'
			uci -q delete dhcp.wan.dhcpv6 2>/dev/null || true
			uci -q set dhcp.wan.ra='relay'
			uci -q set dhcp.wan.ndp='relay'
			uci -q set dhcp.wan.master='1'
			if uci -q get network.wan6 >/dev/null 2>&1; then
				uci -q set dhcp.wan6=dhcp
				uci -q set dhcp.wan6.interface='wan6'
				uci -q delete dhcp.wan6.dhcpv6 2>/dev/null || true
				uci -q set dhcp.wan6.ra='relay'
				uci -q set dhcp.wan6.ndp='relay'
				uci -q set dhcp.wan6.master='1'
			fi
		else
			uci -q set dhcp.lan.dhcpv6='server'
			uci -q set dhcp.lan.ra='server'
			uci -q set dhcp.lan.ndp='disabled'
			_ark_ipv6_sync_rfc9096
			uci -q delete dhcp.wan.dhcpv6
			uci -q delete dhcp.wan.ra
			uci -q delete dhcp.wan.ndp
			uci -q delete dhcp.wan.master
			uci -q delete dhcp.wan6.dhcpv6 2>/dev/null || true
			uci -q delete dhcp.wan6.ra 2>/dev/null || true
			uci -q delete dhcp.wan6.ndp 2>/dev/null || true
			uci -q delete dhcp.wan6.master 2>/dev/null || true
		fi
		uci commit dhcp
		ark_sync_lan_ipv6_dns no_restart
		[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
	fi
	echo ok
}

toggle_ipv6_device() {
	local mac name_section mode state ip_proto
	mac="$(printf '%s' "$1" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"
	valid_mac "$mac" || { echo 'MAC invalido' >&2; exit 2; }
	case "$2" in
		ipv6_only|2) state=1; ip_proto='ipv6_only' ;;
		1|true|dual_stack) state=1; ip_proto='dual_stack' ;;
		*) state=0; ip_proto='ipv4_only' ;;
	esac
	name_section="device_$(printf '%s' "$mac" | tr -d ':')"
	uci -q set "equipe_devices.$name_section=device"
	uci -q set "equipe_devices.$name_section.mac=$mac"
	uci -q set "equipe_devices.$name_section.ipv6_allowed=$state"
	uci -q set "equipe_devices.$name_section.ip_protocol=$ip_proto"
	uci commit equipe_devices

	mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	if [ "$mode" = "selective" ] || [ "$mode" = "dual_stack" ] || [ "$mode" = "nptv6" ]; then
		sync_ipv6_selective_firewall
	fi
	ark_sync_nat64_jool
	echo ok
}

get_ipv6_status() {
	local mode relay wan6_proto wan6_dev lan_dev prefix_delegated lan_ip6 ula_ip6 ula_prefix filter_aaaa odhcpd_active allowed_macs ipv6_only_macs
	local first first_v6o sections s mac proto zone masq6 clat_engine saved_prev_mode eq_file jool_installed nat64_active
	mode="$(uci -q get equipe_dashboard.ipv6.mode || echo 'dual_stack')"
	relay="$(uci -q get equipe_dashboard.ipv6.relay || echo '0')"
	clat_engine="$(uci -q get equipe_dashboard.ipv6.clat_engine || echo 'none')"
	saved_prev_mode="$(uci -q get equipe_dashboard.ipv6.saved_clat_prev_mode || echo 'dual_stack')"
	wan6_proto="$(uci -q get network.wan6.proto || echo 'none')"
	wan6_dev="$(uci -q get network.wan6.device || echo '')"
	jool_installed=false
	command -v jool >/dev/null 2>&1 && jool_installed=true
	nat64_active=false
	if [ "$jool_installed" = "true" ] && [ -z "${ARK_ROOT:-}" ]; then
		ark_jool_instance_running "ark_nat64" && nat64_active=true
	elif [ -f "${ARK_ROOT:-}/etc/ark/ark_nat64.sh" ]; then
		nat64_active=true
	fi
	
	lan_dev="$(uci -q get network.lan.device || echo '')"
	if [ -z "$lan_dev" ]; then
		if [ "$(uci -q get network.lan.type)" = "bridge" ] || [ -d /sys/class/net/br-lan ]; then
			lan_dev="br-lan"
		else
			lan_dev="$(uci -q get network.lan.ifname || echo br-lan)"
		fi
	fi
	prefix_delegated="$(ip -6 route show 2>/dev/null | grep -E 'proto (kernel|ra|static)' | awk '/^[23][0-9a-fA-F]*:.*\/[0-9]+/ {print $1; exit}')"
	lan_ip6="$(ip -6 addr show dev "$lan_dev" scope global 2>/dev/null | grep -vE 'fd[0-9a-fA-F]{2}:' | grep 'inet6' | head -n 1 | awk '{print $2}')"
	ula_ip6="$(ip -6 addr show dev "$lan_dev" scope global 2>/dev/null | grep -E 'fd[0-9a-fA-F]{2}:' | grep 'inet6' | head -n 1 | awk '{print $2}')"
	ula_prefix="$(uci -q get network.globals.ula_prefix || echo '')"
	filter_aaaa="$(uci -q get dhcp.@dnsmasq[0].filter_aaaa || echo '0')"
	odhcpd_active="$(pidof odhcpd >/dev/null && echo 'true' || echo 'false')"

	allowed_macs=""
	ipv6_only_macs=""
	first=1
	first_v6o=1
	eq_file="${ARK_ROOT:-}/etc/config/equipe_devices"
	if [ -f "$eq_file" ] || [ -f /etc/config/equipe_devices ]; then
		sections="$(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1)"
		for s in $sections; do
			mac="$(uci -q get "equipe_devices.$s.mac")"
			[ -n "$mac" ] || continue
			proto="$(uci -q get "equipe_devices.$s.ip_protocol" || true)"
			if [ "$proto" = "ipv6_only" ] || [ "$(uci -q get "equipe_devices.$s.ipv6_allowed")" = "1" ]; then
				[ "$first" = 1 ] && first=0 || allowed_macs="$allowed_macs,"
				allowed_macs="$allowed_macs\"$mac\""
			fi
			if [ "$proto" = "ipv6_only" ]; then
				[ "$first_v6o" = 1 ] && first_v6o=0 || ipv6_only_macs="$ipv6_only_macs,"
				ipv6_only_macs="$ipv6_only_macs\"$mac\""
			fi
		done
	fi

	zone="$(firewall_wan_zone_section)"
	masq6="$(uci -q get "firewall.$zone.masq6" || echo 0)"

	cat <<EOF
{
  "mode": "$mode",
  "relay": $([ "$relay" = "1" ] && echo true || echo false),
  "masq6": $([ "$masq6" = "1" ] && echo true || echo false),
  "clat_engine": "${clat_engine:-none}",
  "saved_clat_prev_mode": "${saved_prev_mode:-dual_stack}",
  "wan6_proto": "$wan6_proto",
  "wan6_dev": "$wan6_dev",
  "prefix_delegated": "${prefix_delegated:-none}",
  "lan_ip6": "${lan_ip6:-none}",
  "ula_ip6": "${ula_ip6:-none}",
  "ula_prefix": "${ula_prefix:-none}",
  "filter_aaaa": $([ "$filter_aaaa" = "1" ] && echo true || echo false),
  "odhcpd_active": $odhcpd_active,
  "jool_installed": $jool_installed,
  "nat64_active": $nat64_active,
  "selective_allowed_macs": [$allowed_macs],
  "ipv6_only_macs": [$ipv6_only_macs]
}
EOF
}

disable_ipv6_full() {
	local ula iface zone sysctl_ipv6_conf lan_dev disabled_fw_rules cur_disabled_fw r_sec r_name r_en
	# L3-P0-214: criar secao equipe_dashboard.ipv6 ANTES de salvar saved_ula
	uci -q set equipe_dashboard.ipv6=ipv6
	ula="$(uci -q get network.globals.ula_prefix)"
	[ -n "$ula" ] && uci -q set "equipe_dashboard.ipv6.saved_ula=$ula"
	uci -q delete network.globals.ula_prefix
	uci -q delete network.lan.ip6assign
	uci -q delete network.lan.ip6hint
	uci -q delete network.lan.ip6ifaceid
	uci -q delete network.lan.delegate
	for iface in wan wan2 wan3 wan4; do
		[ "$(uci -q get "network.$iface" 2>/dev/null || true)" = "interface" ] || continue
		uci -q set "network.$iface.delegate=0"
		uci -q set "network.$iface.ipv6=0"
	done
	uci -q delete network.wan6
	uci -q delete network.wan_6
	uci -q delete network.wan2_6
	uci -q set dhcp.lan.dhcpv6=disabled
	uci -q set dhcp.lan.ra=disabled
	uci -q set dhcp.lan.ndp=disabled
	uci -q set dhcp.@dnsmasq[0].filter_aaaa=1
	uci -q delete dhcp.lan.ra_slaac
	uci -q delete dhcp.lan.ra_flags
	uci -q delete dhcp.lan.ra_management
	uci -q show dhcp 2>/dev/null | sed -n "s/^\(dhcp\.[^.]*\)\.\(dhcpv6\|ra\|ndp\|ra_slaac\|ra_flags\|ra_management\)=.*/\1.\2/p" | while read -r opt; do
		case "$opt" in
			*.dhcpv6|*.ra|*.ndp) uci -q set "$opt=disabled" ;;
			*) uci -q delete "$opt" ;;
		esac
	done
	zone="$(firewall_wan_zone_section)"
	[ -n "$zone" ] && uci -q del_list "firewall.$zone.network=wan6" 2>/dev/null || true

	# L3-P0-214: desabilitar apenas regras IPv6 padrao com snapshot reversivel (nunca deletar regras custom do usuario)
	cur_disabled_fw="$(uci -q get equipe_dashboard.ipv6.saved_disabled_fw_rules 2>/dev/null || true)"
	disabled_fw_rules="$cur_disabled_fw"
	for r_sec in $(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=rule$/\1/p'); do
		r_name="$(uci -q get "firewall.$r_sec.name" 2>/dev/null || true)"
		case "$r_name" in
			Allow-DHCPv6|Allow-MLD|Allow-ICMPv6-Input|Allow-ICMPv6-Forward|Allow-ICMPv6*)
				r_en="$(uci -q get "firewall.$r_sec.enabled" 2>/dev/null || echo '1')"
				if [ "$r_en" != "0" ]; then
					uci -q set "firewall.$r_sec.enabled=0"
					case " $disabled_fw_rules " in
						*" $r_sec "*) ;;
						*) disabled_fw_rules="${disabled_fw_rules:+$disabled_fw_rules }$r_sec" ;;
					esac
				fi
				;;
		esac
	done
	if [ -n "$disabled_fw_rules" ]; then
		uci -q set "equipe_dashboard.ipv6.saved_disabled_fw_rules=$disabled_fw_rules"
	fi

	uci -q set equipe_dashboard.ipv6.mode='ipv4_only'
	uci commit equipe_dashboard
	uci commit network
	uci commit dhcp
	uci commit firewall
	sysctl_ipv6_conf="/etc/sysctl.d/99-ark-router-disable-ipv6.conf"
	[ -n "${ARK_ROOT:-}" ] && sysctl_ipv6_conf="${ARK_ROOT}/etc/sysctl.d/99-ark-router-disable-ipv6.conf"
	mkdir -p "$(dirname "$sysctl_ipv6_conf")"
	# L3-P0-214: manter loopback [::1] habilitado para uhttpd/dnsmasq/daemons locais (nunca lo.disable_ipv6=1)
	cat >"$sysctl_ipv6_conf" <<'EOF'
net.ipv6.conf.all.disable_ipv6=1
net.ipv6.conf.default.disable_ipv6=1
net.ipv6.conf.lo.disable_ipv6=0
EOF
	if [ -z "${ARK_ROOT:-}" ]; then
		[ -x /etc/init.d/odhcp6c ] && /etc/init.d/odhcp6c disable >/dev/null 2>&1 || true
		[ -x /etc/init.d/odhcp6c ] && /etc/init.d/odhcp6c stop >/dev/null 2>&1 || true
		[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd disable >/dev/null 2>&1 || true
		[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd stop >/dev/null 2>&1 || true
		killall odhcp6c >/dev/null 2>&1 || true
		sysctl -w net.ipv6.conf.all.disable_ipv6=1 >/dev/null 2>&1 || true
		sysctl -w net.ipv6.conf.default.disable_ipv6=1 >/dev/null 2>&1 || true
		sysctl -w net.ipv6.conf.lo.disable_ipv6=0 >/dev/null 2>&1 || true
		lan_dev="$(uci -q get network.lan.device || uci -q get network.lan.ifname || echo br-lan)"
		ip -6 addr flush dev "$lan_dev" scope global >/dev/null 2>&1 || true
		ip -6 route flush dev "$lan_dev" >/dev/null 2>&1 || true
	fi
	sync_adguard_ipv6 false
}

mwan3_reorder_rules() {
	local order_idx=0 r total_secs default_pos
	for r in bypass_pvt192 bypass_pvt10 bypass_pvt172; do
		if [ "$(uci -q get "mwan3.$r" 2>/dev/null || true)" = "rule" ]; then
			uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
			order_idx=$((order_idx + 1))
		fi
	done
	for r in $(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^d_[0-9a-f]{12}$|^ark_dev_'); do
		uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
		order_idx=$((order_idx + 1))
	done
	# Regras especificas de apps/protocolos SEMPRE acima de dev_pool1/dev_pool2 (L3-P0-215)
	for r in dns_udp dns_tcp wireguard_udp ssh whatsapp_tcp whatsapp_udp https https_quic http iot_alexa_mqtt bypass_loopback_v4 bypass_loopback_v6 bypass_fe80 bypass_fc00; do
		if [ "$(uci -q get "mwan3.$r" 2>/dev/null || true)" = "rule" ]; then
			uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
			order_idx=$((order_idx + 1))
		fi
	done
	# Regras de Blindagem de Portas Seguras (Safe Ports Shield - passagem unica sem duplicacao)
	for r in safe_iot safe_voip_udp safe_voip_tcp safe_gaming_udp safe_gaming_tcp safe_remote_tcp safe_remote_udp; do
		if [ "$(uci -q get "mwan3.$r" 2>/dev/null || true)" = "rule" ]; then
			uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
			order_idx=$((order_idx + 1))
		fi
	done
	for r in $(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^safe_'); do
		case "$r" in
			safe_iot|safe_voip_udp|safe_voip_tcp|safe_gaming_udp|safe_gaming_tcp|safe_remote_tcp|safe_remote_udp) continue ;;
		esac
		uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
		order_idx=$((order_idx + 1))
	done
	# 1. Regras PBR customizadas do usuario (White/Black especificas tem prioridade sobre BitTorrent e dev_pool1/2)
	for r in $(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^ark_rule_|^ark_pbr_|^pbr_'); do
		uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
		order_idx=$((order_idx + 1))
	done
	# 2. Regras gerais de BitTorrent / P2P (acima de dev_pool1/dev_pool2)
	for r in $(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^torrent_|^tor_'); do
		uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
		order_idx=$((order_idx + 1))
	done
	# 3. Pools amplos por dispositivo (/25 + /25 -> dest_ip 0.0.0.0/0): imediatamente antes do catch-all default_rule_v4
	for r in dev_pool1 dev_pool2; do
		if [ "$(uci -q get "mwan3.$r" 2>/dev/null || true)" = "rule" ]; then
			uci -q reorder "mwan3.$r=$order_idx" 2>/dev/null || true
			order_idx=$((order_idx + 1))
		fi
	done
	# 4. Catch-all default_rule_v4 posicionada dinamicamente no final absoluto (nunca indice fixo 99)
	total_secs="$(uci -q show mwan3 2>/dev/null | grep -cE '^mwan3\.[^.=]+=' || echo 0)"
	case "$total_secs" in ''|*[!0-9]*) total_secs=0 ;; esac
	default_pos="$order_idx"
	[ "$total_secs" -gt "$default_pos" ] && default_pos="$total_secs"
	uci -q reorder "mwan3.default_rule_v4=$default_pos" 2>/dev/null || true
}

get_configured_ping_track_ips() {
	local fallback
	local target="$(uci -q get equipe_dashboard.main.ping_target 2>/dev/null)"
	[ -n "$target" ] || target="cloudflare"
	local custom_ip="$(uci -q get equipe_dashboard.main.ping_custom_ip 2>/dev/null)"
	local primary=""
	case "$target" in
		cloudflare)    primary="1.1.1.1" ;;
		google)        primary="8.8.8.8" ;;
		quad9)         primary="9.9.9.9" ;;
		cloudflare_v6) primary="" ;;
		google_v6)     primary="" ;;
		quad9_v6)      primary="" ;;
		registro_br)   primary="1.1.1.1" ;;
		custom)
			case "$custom_ip" in
				*:*) primary="" ;;
				*)   primary="${custom_ip:-1.1.1.1}" ;;
			esac
			;;
		isp)
			primary="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
			[ -n "$primary" ] || primary="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].ptpaddress' 2>/dev/null)"
			[ -n "$primary" ] || primary="$(uci -q get network.wan.gateway || true)"
			;;
		*)             primary="1.1.1.1" ;;
	esac

	local ips=""
	[ -n "$primary" ] && ips="$primary"
	for fallback in 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 9.9.9.9 208.67.222.222; do
		case " $ips " in
			*" $fallback "*) ;;
			*) ips="${ips:+$ips }$fallback" ;;
		esac
	done
	[ -n "$ips" ] || ips="1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 9.9.9.9"
	printf '%s\n' "$ips"
}

_ark_mwan3_active_wans() {
	local w auto dis_f p d tl wan1_dis
	wan1_dis="$(uci -q get network.ark_ports.wan1_disabled 2>/dev/null || echo 0)"
	for w in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p' | grep -E '^(wan|wwan)([0-9]+)?$'); do
		case "$w" in
			wan6|*_6|*6|*_modem|*_mgmt) continue ;;
		esac
		[ "$w" = "wan" ] && [ "$wan1_dis" = "1" ] && continue
		auto="$(uci -q get "network.$w.auto" 2>/dev/null || printf '1')"
		[ "$auto" != "0" ] || continue
		dis_f="$(uci -q get "network.$w.disabled" 2>/dev/null || printf '0')"
		[ "$dis_f" != "1" ] || continue
		p="$(uci -q get "network.$w.proto" 2>/dev/null || printf 'none')"
		d="$(uci -q get "network.$w.device" 2>/dev/null || uci -q get "network.$w.ifname" 2>/dev/null || printf '')"
		tl="$(uci -q get "network.$w.tunlink" 2>/dev/null || printf '')"
		case "$d" in @*) d="" ;; esac
		case "$p" in
			dhcp|pppoe|static|qmi|mbim|ncm|modemmanager|wwan|pppoa)
				[ -n "$d" ] && printf '%s\n' "$w"
				;;
			dslite|map|464xlat|6rd|6in4)
				{ [ -n "$d" ] || [ -n "$tl" ]; } && printf '%s\n' "$w"
				;;
		esac
	done
}

ensure_mwan3_ark_config() {
	local sec active_wans active_wan_count w p m_sec is_active act m_mem m_target
	local wan_idx track_ips has_wan has_wan2 first_wan second_wan current_mwan_mode lan_net lan_prefix primary_policy r_sec r_pol mwan3_init
	{ [ -f "${ARK_ROOT:-}/etc/config/mwan3" ] || [ -f /etc/config/mwan3 ]; } || return 0
	mwan3_init=""
	if [ -n "${ARK_ROOT:-}" ]; then
		[ -x "${ARK_ROOT}/etc/init.d/mwan3" ] && mwan3_init="${ARK_ROOT}/etc/init.d/mwan3"
	elif [ -x /etc/init.d/mwan3 ]; then
		mwan3_init="/etc/init.d/mwan3"
	fi
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		if [ -n "$mwan3_init" ]; then
			"$mwan3_init" stop >/dev/null 2>&1 || true
			"$mwan3_init" disable >/dev/null 2>&1 || true
		fi
		return 0
	fi
	for sec in wan6 wanb wanb6 wanb_m1_w2 wanb_m1_w3 wanb_m2_w2 wan6_m1_w3 wan6_m2_w3 wanb6_m1_w2 wanb6_m1_w3 wanb6_m2_w2 wanb_only wan_wanb wanb_wan default_rule_v6 device_wan1_pref device_wan2_pref bypass_private; do
		uci -q delete "mwan3.$sec" 2>/dev/null || true
	done
	active_wans=""
	active_wan_count=0
	has_wan=0
	has_wan2=0
	first_wan=""
	second_wan=""
	for w in $(_ark_mwan3_active_wans); do
		active_wans="${active_wans:+$active_wans }$w"
		active_wan_count=$((active_wan_count + 1))
		[ "$w" = "wan" ] && has_wan=1
		[ "$w" = "wan2" ] && has_wan2=1
		if [ -z "$first_wan" ]; then
			first_wan="$w"
		elif [ -z "$second_wan" ]; then
			second_wan="$w"
		fi
	done
	[ -n "$active_wans" ] || { active_wans="wan"; first_wan="wan"; has_wan=1; }

	if [ "$active_wan_count" -lt 2 ]; then
		# Roteador com apenas 1 WAN: desativa servico mwan3 para garantir rotas puras do kernel e zero falsos positivos
		if [ -n "$mwan3_init" ]; then
			"$mwan3_init" stop >/dev/null 2>&1 || true
			"$mwan3_init" disable >/dev/null 2>&1 || true
		fi
	else
		# Respeitar user_disabled=1 (AL-ARK-021) e speedify.desired_state=connected (L3-P0-216)
		if [ -n "$mwan3_init" ] && \
		   [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
		   [ "$(uci -q get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" != "connected" ]; then
			"$mwan3_init" enable >/dev/null 2>&1 || true
		fi
		if [ "$(uci -q get equipe_dashboard.ipv6.mode)" = "nptv6" ]; then
			sync_nptv6_firewall
		fi
	fi

	# Garbage collector de secoes orfas no mwan3 (interfaces e politicas dedicadas antigas)
	for m_sec in $(uci -q show mwan3 | grep '=interface' | cut -d. -f2 | cut -d= -f1); do
		is_active=0
		for act in $active_wans; do
			if [ "$m_sec" = "$act" ]; then
				is_active=1
				break
			fi
		done
		if [ "$is_active" = "0" ]; then
			uci -q delete "mwan3.$m_sec" 2>/dev/null || true
			uci -q delete "mwan3.${m_sec}_only" 2>/dev/null || true
		fi
	done

	# Purga membros associados a interfaces inativas ou inexistentes
	for m_mem in $(uci -q show mwan3 | grep '=member' | cut -d. -f2 | cut -d= -f1); do
		m_target="$(uci -q get "mwan3.$m_mem.interface" || printf '')"
		if [ -n "$m_target" ]; then
			is_active=0
			for act in $active_wans; do
				if [ "$m_target" = "$act" ]; then
					is_active=1
					break
				fi
			done
			if [ "$is_active" = "0" ]; then
				uci -q delete "mwan3.$m_mem" 2>/dev/null || true
			fi
		fi
	done

	for p in wan_only wan2_only wan3_only wan4_only wwan_only wwan0_only balanced wan_then_wan2 wan2_then_wan wan1_pref wan2_pref; do
		uci -q delete "mwan3.$p.use_member" 2>/dev/null || true
	done
	wan_idx=1
	track_ips="$(get_configured_ping_track_ips)"
	[ -n "$track_ips" ] || track_ips="1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 9.9.9.9"
	for w in $active_wans; do
		uci -q set "mwan3.$w=interface"
		uci -q set "mwan3.$w.enabled=1"
		uci -q set "mwan3.$w.family=ipv4"
		uci -q set "mwan3.$w.initial_state=online"
		uci -q set "mwan3.$w.reliability=1"
		uci -q set "mwan3.$w.count=1"
		uci -q set "mwan3.$w.timeout=4"
		uci -q set "mwan3.$w.interval=10"
		uci -q set "mwan3.$w.down=3"
		uci -q set "mwan3.$w.up=3"
		uci -q delete "mwan3.$w.track_ip" 2>/dev/null || true
		for ip in $track_ips; do uci -q add_list "mwan3.$w.track_ip=$ip"; done
		# Fim da limpeza global destrutiva de conntrack (preserva sessoes ativas da WAN saudavel)
		uci -q delete "mwan3.$w.flush_conntrack" 2>/dev/null || true

		uci -q set "mwan3.${w}_m1_w3=member"
		uci -q set "mwan3.${w}_m1_w3.interface=$w"
		uci -q set "mwan3.${w}_m1_w3.metric=1"
		uci -q set "mwan3.${w}_m1_w3.weight=3"

		uci -q set "mwan3.${w}_m${wan_idx}_w3=member"
		uci -q set "mwan3.${w}_m${wan_idx}_w3.interface=$w"
		uci -q set "mwan3.${w}_m${wan_idx}_w3.metric=$wan_idx"
		uci -q set "mwan3.${w}_m${wan_idx}_w3.weight=3"

		uci -q set "mwan3.${w}_only=policy"
		uci -q add_list "mwan3.${w}_only.use_member=${w}_m1_w3"

		uci -q set mwan3.balanced=policy
		uci -q add_list "mwan3.balanced.use_member=${w}_m1_w3"

		uci -q set mwan3.wan_then_wan2=policy
		uci -q add_list "mwan3.wan_then_wan2.use_member=${w}_m${wan_idx}_w3"

		wan_idx=$((wan_idx + 1))
	done

	# WAN-13: politicas dinamicas sem refs orfas a 'wan' em all_lan (ex.: wan2+wan3) ou wan+wan3/wwan
	if [ "$active_wan_count" -ge 2 ] && [ -n "$first_wan" ] && [ -n "$second_wan" ]; then
		uci -q set "mwan3.${second_wan}_m1_w3=member"
		uci -q set "mwan3.${second_wan}_m1_w3.interface=$second_wan"
		uci -q set "mwan3.${second_wan}_m1_w3.metric=1"
		uci -q set "mwan3.${second_wan}_m1_w3.weight=3"

		uci -q set "mwan3.${first_wan}_m2_w3=member"
		uci -q set "mwan3.${first_wan}_m2_w3.interface=$first_wan"
		uci -q set "mwan3.${first_wan}_m2_w3.metric=2"
		uci -q set "mwan3.${first_wan}_m2_w3.weight=3"

		uci -q set mwan3.wan2_then_wan=policy
		uci -q add_list "mwan3.wan2_then_wan.use_member=${second_wan}_m1_w3"
		uci -q add_list "mwan3.wan2_then_wan.use_member=${first_wan}_m2_w3"

		# Politicas estaveis por dispositivo (Device Pinning com failover seletivo) - max 15 chars
		uci -q set mwan3.wan1_pref=policy
		uci -q add_list "mwan3.wan1_pref.use_member=${first_wan}_m1_w3"
		uci -q add_list "mwan3.wan1_pref.use_member=${second_wan}_m2_w3"

		uci -q set mwan3.wan2_pref=policy
		uci -q add_list "mwan3.wan2_pref.use_member=${second_wan}_m1_w3"
		uci -q add_list "mwan3.wan2_pref.use_member=${first_wan}_m2_w3"
	else
		uci -q delete mwan3.wan2_then_wan 2>/dev/null || true
		uci -q delete mwan3.wan2_pref 2>/dev/null || true
		uci -q delete mwan3.wan1_pref 2>/dev/null || true
		uci -q delete mwan3.wan2_m1_w3 2>/dev/null || true
		uci -q delete mwan3.wan2_m2_w3 2>/dev/null || true
		uci -q delete mwan3.dev_pool1 2>/dev/null || true
		uci -q delete mwan3.dev_pool2 2>/dev/null || true
	fi
	if [ "$has_wan" = "0" ]; then
		uci -q delete mwan3.wan_m1_w3 2>/dev/null || true
		uci -q delete mwan3.wan_m2_w3 2>/dev/null || true
		uci -q delete mwan3.wan_only 2>/dev/null || true
	fi

	# 1. Regras 0-2: Bypass estrito de redes privadas RFC1918 (LAN, ONUs, Starlink, ZeroTier)
	uci -q set mwan3.bypass_pvt192=rule
	uci -q set mwan3.bypass_pvt192.family=ipv4
	uci -q set mwan3.bypass_pvt192.dest_ip='192.168.0.0/16'
	uci -q set mwan3.bypass_pvt192.use_policy=default

	uci -q set mwan3.bypass_pvt10=rule
	uci -q set mwan3.bypass_pvt10.family=ipv4
	uci -q set mwan3.bypass_pvt10.dest_ip='10.0.0.0/8'
	uci -q set mwan3.bypass_pvt10.use_policy=default

	uci -q set mwan3.bypass_pvt172=rule
	uci -q set mwan3.bypass_pvt172.family=ipv4
	uci -q set mwan3.bypass_pvt172.dest_ip='172.16.0.0/12'
	uci -q set mwan3.bypass_pvt172.use_policy=default

	# 2. Regras de Pools por Dispositivo (apenas se modo balanced_devices estiver explicitamente selecionado e >=2 WANs)
	current_mwan_mode="$(uci -q get equipe_dashboard.mwan.mode || printf 'failover')"
	if [ "$current_mwan_mode" = "balanced_devices" ] && [ "$active_wan_count" -ge 2 ]; then
		lan_net="$(uci -q get "network.lan.ipaddr" || printf '192.168.73.1')"
		lan_prefix="$(printf '%s' "$lan_net" | cut -d. -f1-3)"
		[ -n "$lan_prefix" ] || lan_prefix="192.168.73"
		uci -q set mwan3.dev_pool1=rule
		uci -q set mwan3.dev_pool1.family=ipv4
		uci -q set "mwan3.dev_pool1.src_ip=${lan_prefix}.0/25"
		uci -q set mwan3.dev_pool1.dest_ip='0.0.0.0/0'
		uci -q set mwan3.dev_pool1.use_policy=wan1_pref
		uci -q set mwan3.dev_pool1.enabled=1

		uci -q set mwan3.dev_pool2=rule
		uci -q set mwan3.dev_pool2.family=ipv4
		uci -q set "mwan3.dev_pool2.src_ip=${lan_prefix}.128/25"
		uci -q set mwan3.dev_pool2.dest_ip='0.0.0.0/0'
		uci -q set mwan3.dev_pool2.use_policy=wan2_pref
		uci -q set mwan3.dev_pool2.enabled=1
	else
		uci -q delete mwan3.dev_pool1
		uci -q delete mwan3.dev_pool2
	fi

	# Politica primaria dinamica (suporta wan+wan2, wan+wan3, wan2+wan3, wwan*, tuneis - WAN-13)
	primary_policy="wan_then_wan2"
	case "$current_mwan_mode" in
		failover_wan2|wan2_then_wan) primary_policy="wan2_then_wan" ;;
		wan2|wan2_only) [ "$has_wan2" = "1" ] && primary_policy="wan2_only" || primary_policy="${second_wan:-$first_wan}_only" ;;
		wan1|wan|wan_only) primary_policy="${first_wan}_only" ;;
		*) primary_policy="wan_then_wan2" ;;
	esac
	if [ "$active_wan_count" -lt 2 ]; then
		primary_policy="${first_wan}_only"
	fi

	# Regras de DNS de Ultra-Baixa Latencia (Sem Sticky / Failover Instantaneo)
	uci -q set mwan3.dns_udp=rule
	uci -q set mwan3.dns_udp.family=ipv4
	uci -q set mwan3.dns_udp.proto=udp
	uci -q set mwan3.dns_udp.dest_port=53
	uci -q set mwan3.dns_udp.sticky=0
	[ -n "$(uci -q get mwan3.dns_udp.use_policy)" ] || uci -q set mwan3.dns_udp.use_policy="$primary_policy"

	uci -q set mwan3.dns_tcp=rule
	uci -q set mwan3.dns_tcp.family=ipv4
	uci -q set mwan3.dns_tcp.proto=tcp
	uci -q set mwan3.dns_tcp.dest_port='53,853'
	uci -q set mwan3.dns_tcp.sticky=0
	[ -n "$(uci -q get mwan3.dns_tcp.use_policy)" ] || uci -q set mwan3.dns_tcp.use_policy="$primary_policy"

	# Regra de WireGuard VPN (Resiliente / Sem Sticky / Failover Imediato)
	uci -q set mwan3.wireguard_udp=rule
	uci -q set mwan3.wireguard_udp.family=ipv4
	uci -q set mwan3.wireguard_udp.proto=udp
	uci -q set mwan3.wireguard_udp.dest_port='51820,51821'
	uci -q set mwan3.wireguard_udp.sticky=0
	uci -q set mwan3.wireguard_udp.timeout=60
	[ -n "$(uci -q get mwan3.wireguard_udp.use_policy)" ] || uci -q set mwan3.wireguard_udp.use_policy="$primary_policy"

	# 3. Regras Criticas Essenciais
	uci -q set mwan3.ssh=rule
	uci -q set mwan3.ssh.dest_port=22
	uci -q set mwan3.ssh.family=ipv4
	uci -q set mwan3.ssh.proto=tcp
	uci -q set mwan3.ssh.sticky=1
	uci -q set mwan3.ssh.timeout=3600
	[ -n "$(uci -q get mwan3.ssh.use_policy)" ] || uci -q set mwan3.ssh.use_policy="$primary_policy"

	uci -q set mwan3.whatsapp_tcp=rule
	uci -q set mwan3.whatsapp_tcp.dest_port='5222,5228,5242'
	uci -q set mwan3.whatsapp_tcp.family=ipv4
	uci -q set mwan3.whatsapp_tcp.proto=tcp
	uci -q set mwan3.whatsapp_tcp.sticky=1
	uci -q set mwan3.whatsapp_tcp.timeout=3600
	[ -n "$(uci -q get mwan3.whatsapp_tcp.use_policy)" ] || uci -q set mwan3.whatsapp_tcp.use_policy="$primary_policy"

	uci -q set mwan3.whatsapp_udp=rule
	uci -q set mwan3.whatsapp_udp.dest_port=3478
	uci -q set mwan3.whatsapp_udp.family=ipv4
	uci -q set mwan3.whatsapp_udp.proto=udp
	uci -q set mwan3.whatsapp_udp.sticky=1
	uci -q set mwan3.whatsapp_udp.timeout=3600
	[ -n "$(uci -q get mwan3.whatsapp_udp.use_policy)" ] || uci -q set mwan3.whatsapp_udp.use_policy="$primary_policy"

	uci -q set mwan3.https=rule
	uci -q set mwan3.https.dest_port=443
	uci -q set mwan3.https.family=ipv4
	uci -q set mwan3.https.proto=tcp
	uci -q set mwan3.https.sticky=1
	uci -q set mwan3.https.timeout=600
	[ -n "$(uci -q get mwan3.https.use_policy)" ] || uci -q set mwan3.https.use_policy="$primary_policy"

	uci -q set mwan3.https_quic=rule
	uci -q set mwan3.https_quic.dest_port=443
	uci -q set mwan3.https_quic.family=ipv4
	uci -q set mwan3.https_quic.proto=udp
	uci -q set mwan3.https_quic.sticky=1
	uci -q set mwan3.https_quic.timeout=3600
	[ -n "$(uci -q get mwan3.https_quic.use_policy)" ] || uci -q set mwan3.https_quic.use_policy="$primary_policy"

	uci -q set mwan3.http=rule
	uci -q set mwan3.http.family=ipv4
	uci -q set mwan3.http.proto=tcp
	uci -q set mwan3.http.dest_port='80'
	uci -q set mwan3.http.sticky=1
	uci -q set mwan3.http.timeout=600
	[ -n "$(uci -q get mwan3.http.use_policy)" ] || uci -q set mwan3.http.use_policy="$primary_policy"

	uci -q set mwan3.iot_alexa_mqtt=rule
	uci -q set mwan3.iot_alexa_mqtt.family=ipv4
	uci -q set mwan3.iot_alexa_mqtt.proto=tcp
	uci -q set mwan3.iot_alexa_mqtt.dest_port='8883,8886'
	uci -q set mwan3.iot_alexa_mqtt.sticky=1
	uci -q set mwan3.iot_alexa_mqtt.timeout=3600
	[ -n "$(uci -q get mwan3.iot_alexa_mqtt.use_policy)" ] || uci -q set mwan3.iot_alexa_mqtt.use_policy="$primary_policy"

	# 4. Regras de Blindagem de Portas Seguras (Safe Ports Shield - Prioridade WAN Primaria com Sticky)
	# 4.1 Assistentes de Voz e Smart Home (Alexa, Google Nest/FCM, Apple APNs, MQTT Tuya/Sonoff)
	uci -q set mwan3.safe_iot=rule
	uci -q set mwan3.safe_iot.family=ipv4
	uci -q set mwan3.safe_iot.proto=tcp
	uci -q set mwan3.safe_iot.dest_port='1883,5223,5228:5230,8883,8886'
	uci -q set mwan3.safe_iot.sticky=1
	uci -q set mwan3.safe_iot.timeout=3600
	[ -n "$(uci -q get mwan3.safe_iot.use_policy)" ] || uci -q set mwan3.safe_iot.use_policy="$primary_policy"

	# 4.2 Chamadas de Voz, Videoconferencias e VoIP (SIP, WhatsApp, STUN, Zoom, Google Meet, Teams, Discord)
	uci -q set mwan3.safe_voip_udp=rule
	uci -q set mwan3.safe_voip_udp.family=ipv4
	uci -q set mwan3.safe_voip_udp.proto=udp
	uci -q set mwan3.safe_voip_udp.dest_port='3478:3481,5060:5061,8801:8810,19302:19309,50000:50059,50318'
	uci -q set mwan3.safe_voip_udp.sticky=1
	uci -q set mwan3.safe_voip_udp.timeout=3600
	[ -n "$(uci -q get mwan3.safe_voip_udp.use_policy)" ] || uci -q set mwan3.safe_voip_udp.use_policy="$primary_policy"

	uci -q set mwan3.safe_voip_tcp=rule
	uci -q set mwan3.safe_voip_tcp.family=ipv4
	uci -q set mwan3.safe_voip_tcp.proto=tcp
	uci -q set mwan3.safe_voip_tcp.dest_port='5060,5061'
	uci -q set mwan3.safe_voip_tcp.sticky=1
	uci -q set mwan3.safe_voip_tcp.timeout=3600
	[ -n "$(uci -q get mwan3.safe_voip_tcp.use_policy)" ] || uci -q set mwan3.safe_voip_tcp.use_policy="$primary_policy"

	# 4.3 Consoles e Jogos Online (PlayStation Network, Xbox Live, Steam, Riot, Battle.net, EA Sports)
	uci -q set mwan3.safe_gaming_udp=rule
	uci -q set mwan3.safe_gaming_udp.family=ipv4
	uci -q set mwan3.safe_gaming_udp.proto=udp
	uci -q set mwan3.safe_gaming_udp.dest_port='88,500,1119,3074,3478:3480,3544,3659,4500,5000:5500,8393:8400,27000:27036'
	uci -q set mwan3.safe_gaming_udp.sticky=1
	uci -q set mwan3.safe_gaming_udp.timeout=3600
	[ -n "$(uci -q get mwan3.safe_gaming_udp.use_policy)" ] || uci -q set mwan3.safe_gaming_udp.use_policy="$primary_policy"

	uci -q set mwan3.safe_gaming_tcp=rule
	uci -q set mwan3.safe_gaming_tcp.family=ipv4
	uci -q set mwan3.safe_gaming_tcp.proto=tcp
	uci -q set mwan3.safe_gaming_tcp.dest_port='1119,2099,3074,3724,6112:6114,8393:8400,27015,27036'
	uci -q set mwan3.safe_gaming_tcp.sticky=1
	uci -q set mwan3.safe_gaming_tcp.timeout=3600
	[ -n "$(uci -q get mwan3.safe_gaming_tcp.use_policy)" ] || uci -q set mwan3.safe_gaming_tcp.use_policy="$primary_policy"

	# 4.4 Trabalho Remoto e Streaming de Musica (RDP, TeamViewer, AnyDesk, Spotify Connect)
	uci -q set mwan3.safe_remote_tcp=rule
	uci -q set mwan3.safe_remote_tcp.family=ipv4
	uci -q set mwan3.safe_remote_tcp.proto=tcp
	uci -q set mwan3.safe_remote_tcp.dest_port='3389,4070,5938,6568'
	uci -q set mwan3.safe_remote_tcp.sticky=1
	uci -q set mwan3.safe_remote_tcp.timeout=3600
	[ -n "$(uci -q get mwan3.safe_remote_tcp.use_policy)" ] || uci -q set mwan3.safe_remote_tcp.use_policy="$primary_policy"

	uci -q set mwan3.safe_remote_udp=rule
	uci -q set mwan3.safe_remote_udp.family=ipv4
	uci -q set mwan3.safe_remote_udp.proto=udp
	uci -q set mwan3.safe_remote_udp.dest_port='3389,4070,5938'
	uci -q set mwan3.safe_remote_udp.sticky=1
	uci -q set mwan3.safe_remote_udp.timeout=3600
	[ -n "$(uci -q get mwan3.safe_remote_udp.use_policy)" ] || uci -q set mwan3.safe_remote_udp.use_policy="$primary_policy"

	# 5. Regra Geral Catch-All (SEMPRE A ULTIMA REGRA)
	uci -q set mwan3.default_rule_v4=rule
	uci -q set mwan3.default_rule_v4.dest_ip='0.0.0.0/0'
	uci -q set mwan3.default_rule_v4.family=ipv4
	uci -q set mwan3.default_rule_v4.sticky=1
	[ -n "$(uci -q get mwan3.default_rule_v4.use_policy)" ] || uci -q set mwan3.default_rule_v4.use_policy="$primary_policy"

	# Saneia políticas de regras que apontam para seções deletadas ou inexistentes (preserva built-ins e regras desativadas L3-P0-205)
	for r_sec in $(uci -q show mwan3 | grep '=rule' | cut -d. -f2 | cut -d= -f1); do
		[ "$(uci -q get "mwan3.$r_sec.enabled" 2>/dev/null || echo 1)" = "0" ] && continue
		r_pol="$(uci -q get "mwan3.$r_sec.use_policy" || printf '')"
		if [ -n "$r_pol" ] && [ "$r_pol" != "default" ] && [ "$r_pol" != "unreachable" ] && [ "$r_pol" != "blackhole" ]; then
			if [ "$(uci -q get "mwan3.$r_pol")" != "policy" ]; then
				uci -q set "mwan3.$r_sec.use_policy=$primary_policy"
			fi
		fi
	done

	# Reordenacao estrita de prioridade no UCI
	mwan3_reorder_rules
}

mwan3_sync_lifecycle() {
	local w mwan3_init mwan3_cfg active_cnt=0
	if [ -n "${ARK_ROOT:-}" ]; then
		mwan3_init="${ARK_ROOT}/etc/init.d/mwan3"
		mwan3_cfg="${ARK_ROOT}/etc/config/mwan3"
	else
		mwan3_init="/etc/init.d/mwan3"
		mwan3_cfg="/etc/config/mwan3"
	fi
	[ -x "$mwan3_init" ] || return 0
	[ -f "$mwan3_cfg" ] || return 0
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		"$mwan3_init" stop >/dev/null 2>&1 || true
		"$mwan3_init" disable >/dev/null 2>&1 || true
		return 0
	fi
	for w in $(_ark_mwan3_active_wans); do
		active_cnt=$((active_cnt + 1))
	done
	if [ "$active_cnt" -lt 2 ]; then
		logger -t equipe-mwan "Single-WAN detectado ($active_cnt interface WAN ativa). MWAN3 pausado em standby para economizar CPU/RAM."
		"$mwan3_init" stop >/dev/null 2>&1 || true
		"$mwan3_init" disable >/dev/null 2>&1 || true
		if is_fw4 && [ -z "${ARK_ROOT:-}" ]; then
			/sbin/fw4 reload >/dev/null 2>&1 || true
		fi
	else
		# Respeitar speedify.desired_state=connected E equipe_dashboard.mwan3.user_disabled=1 (AL-ARK-021 / L3-P0-216)
		if [ "$(uci -q get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" != "connected" ] && \
		   [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
			logger -t equipe-mwan "Multi-WAN detectado ($active_cnt interfaces WAN ativas). Ativando servico MWAN3."
			"$mwan3_init" enable >/dev/null 2>&1 || true
			"$mwan3_init" restart >/dev/null 2>&1 || true
		fi
	fi
}

