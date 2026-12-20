#!/bin/sh
# /usr/lib/ark/modules/devices.sh - ARK Router Connected Devices & Bandwidth Module
# Strict POSIX BusyBox ash compliant module for Device management, DHCP leases,
# Bandwidth throttling (tc/HTB), Speedtest integration and Safe Reboot.

[ -z "${_ARK_DEVICES_SH_LOADED:-}" ] || return 0
_ARK_DEVICES_SH_LOADED=1

[ -n "${ARK_LIB_DIR}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/network.sh" ] && . "${ARK_LIB_DIR}/modules/network.sh"
[ -f "${ARK_LIB_DIR}/modules/speedify.sh" ] && . "${ARK_LIB_DIR}/modules/speedify.sh"
[ -f "${ARK_LIB_DIR}/modules/sqm.sh" ] && . "${ARK_LIB_DIR}/modules/sqm.sh"
[ -f "${ARK_LIB_DIR}/modules/system.sh" ] && . "${ARK_LIB_DIR}/modules/system.sh"

flush_stale_leases() {
	local wif a_ip a_hw a_flags a_mac a_mask a_dev wlist wifi_macs reachable_arp tmp_leases purged_count
	local raw_line ts mac ip name clid umac is_dead root_pfx lease_file arp_file dnsmasq_init
	local dm_was_running=0 probe_dir probe_cnt=0 v6_macs=""
	local purged_devices=0 static_macs=" " live_lease_macs=" " dmz_mac="" dev_sec d_mac d_umac d_has_cfg dev_dirty=0 _d_k _d_v
	root_pfx="${ARK_ROOT:-}"
	# WIF-01: NUNCA iniciar/tocar dnsmasq em modos L2 (AP/Satelite/HUB) — evita criar servidor DHCP Rogue na LAN
	if { command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; } || \
	   { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode; }; then
		rm -f "${root_pfx}/tmp/ark-stations-cache.json" "${root_pfx}/tmp/ark-stations-cache.ts" "${root_pfx}/tmp/ark-fp-cache.json" "${root_pfx}/tmp/ark-fp-cache.ts" 2>/dev/null || true
		printf '{"ok":true,"purged":0,"skipped":"l2_mode"}\n'
		return 0
	fi
	lease_file="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.@dnsmasq[0].leasefile 2>/dev/null || true)"
	[ -n "$lease_file" ] || lease_file="/tmp/dhcp.leases"
	lease_file="${root_pfx}${lease_file}"
	[ -f "$lease_file" ] || { printf '{"ok":true,"purged":0}\n'; return 0; }

	for _d_k in $(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show dhcp 2>/dev/null | grep -E '^dhcp\.[^.=]+\.mac=' | grep -oE '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' | tr 'a-f' 'A-F'); do
		static_macs="${static_macs}${_d_k} "
	done

	wifi_macs=""
	if command -v iwinfo >/dev/null 2>&1; then
		for wif in $(iwinfo 2>/dev/null | grep 'ESSID:' | cut -d' ' -f1); do
			wlist="$(iwinfo "$wif" assoclist 2>/dev/null | grep -oE '([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | tr 'a-f' 'A-F' | tr '\n' ' ')"
			[ -n "$wlist" ] && wifi_macs="$wifi_macs $wlist"
		done
	fi
	if command -v iw >/dev/null 2>&1; then
		for wif in $(iw dev 2>/dev/null | awk '/^[[:space:]]*Interface[[:space:]]+/{if(i!="" && t!="mesh point" && t!="managed" && t!="monitor") print i; i=$2; t=""} /^[[:space:]]*type[[:space:]]+/{sub(/^[[:space:]]*type[[:space:]]+/,""); t=$0} END{if(i!="" && t!="mesh point" && t!="managed" && t!="monitor") print i}'); do
			wlist="$(iw dev "$wif" station dump 2>/dev/null | grep -oE 'Station ([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | cut -d' ' -f2 | tr 'a-f' 'A-F' | tr '\n' ' ')"
			[ -n "$wlist" ] && wifi_macs="$wifi_macs $wlist"
		done
	fi
	if command -v ubus >/dev/null 2>&1; then
		wlist="$(ubus call usteer remote_hosts 2>/dev/null | grep -oE '([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | tr 'a-f' 'A-F' | tr '\n' ' ')"
		[ -n "$wlist" ] && wifi_macs="$wifi_macs $wlist"
		wlist="$(ubus call usteer get_clients 2>/dev/null | tr '{},' '\n\n\n' | awk '
			match($0, /([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}/) { cur = toupper(substr($0, RSTART, RLENGTH)) }
			/"connected"[[:space:]]*:[[:space:]]*true/ && cur != "" { print cur; cur = "" }
		' | tr '\n' ' ')"
		[ -n "$wlist" ] && wifi_macs="$wifi_macs $wlist"
	fi
	wifi_macs="$(printf '%s' "$wifi_macs" | tr '\r\n\t' '   ')"

	reachable_arp=""
	arp_file="${root_pfx}/proc/net/arp"
	[ -f "$arp_file" ] || [ -n "$root_pfx" ] || arp_file="/proc/net/arp"
	if [ -f "$arp_file" ]; then
		while read -r a_ip a_hw a_flags a_mac a_mask a_dev; do
			[ "$a_ip" = "IP" ] && continue
			a_mac="$(printf '%s' "$a_mac" | tr 'a-f' 'A-F')"
			[ "$a_mac" = "00:00:00:00:00:00" ] && continue
			case "$a_flags" in
				0x2|0x6) reachable_arp="$reachable_arp $a_mac" ;;
			esac
		done < "$arp_file"
	fi

	# Sondagem paralela em lotes (<= 8 concorrentes) para nunca estourar TTL de 30s do ark_mutation.lock.
	# Nao pula ARP 0x0 (INCOMPLETE/expirado): acorda celulares em Doze e provoca resposta ARP L2 em PCs com firewall ICMP.
	probe_dir="${root_pfx}/tmp/ark-flush-probe.$$"
	mkdir -p "$probe_dir" 2>/dev/null || true
	while IFS= read -r raw_line; do
		case "$raw_line" in ''|'duid '*|'duid	'*) continue ;; esac
		ts=""; mac=""; ip=""; name=""; clid=""
		read -r ts mac ip name clid <<EOF_PROBE
$raw_line
EOF_PROBE
		[ -n "$mac" ] && [ -n "$ip" ] || continue
		umac="$(printf '%s' "$mac" | tr 'a-f' 'A-F')"
		case " $wifi_macs " in *" $umac "*) continue ;; esac
		case " $reachable_arp " in *" $umac "*) continue ;; esac
		( ping -c 1 -W 1 "$ip" >/dev/null 2>&1 && printf 'alive\n' > "${probe_dir}/${umac}" || printf 'dead\n' > "${probe_dir}/${umac}" ) &
		probe_cnt=$((probe_cnt + 1))
		if [ "$probe_cnt" -ge 8 ]; then
			wait
			probe_cnt=0
			[ -d "${root_pfx}/tmp/ark_mutation.lock" ] && date +%s > "${root_pfx}/tmp/ark_mutation.lock/ts" 2>/dev/null || true
		fi
	done < "$lease_file"
	[ "$probe_cnt" -gt 0 ] && wait
	[ -d "${root_pfx}/tmp/ark_mutation.lock" ] && date +%s > "${root_pfx}/tmp/ark_mutation.lock/ts" 2>/dev/null || true

	# Releitura pos-ping de /proc/net/arp (0x2/0x6) + ip -6 neigh (REACHABLE/STALE/DELAY)
	if [ -f "$arp_file" ]; then
		while read -r a_ip a_hw a_flags a_mac a_mask a_dev; do
			[ "$a_ip" = "IP" ] && continue
			a_mac="$(printf '%s' "$a_mac" | tr 'a-f' 'A-F')"
			[ "$a_mac" = "00:00:00:00:00:00" ] && continue
			case "$a_flags" in
				0x2|0x6)
					case " $reachable_arp " in
						*" $a_mac "*) ;;
						*) reachable_arp="$reachable_arp $a_mac" ;;
					esac
					;;
			esac
		done < "$arp_file"
	fi
	if command -v ip >/dev/null 2>&1; then
		v6_macs="$(ip -6 neigh show 2>/dev/null | awk '
			/(^|[[:space:]])(REACHABLE|STALE|DELAY)([[:space:]]|$)/ {
				for (i = 1; i < NF; i++) {
					if ($i == "lladdr" && $(i + 1) ~ /^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$/) {
						print toupper($(i + 1))
					}
				}
			}
		' | tr '\n' ' ')"
		[ -n "$v6_macs" ] && reachable_arp="$reachable_arp $v6_macs"
	fi

	tmp_leases="${root_pfx}/tmp/dhcp.leases.tmp.$$"
	purged_count=0
	: > "$tmp_leases"
	while IFS= read -r raw_line; do
		case "$raw_line" in
			''|'duid '*|'duid	'*)
				[ -n "$raw_line" ] && printf '%s\n' "$raw_line" >> "$tmp_leases"
				continue
				;;
		esac
		ts=""; mac=""; ip=""; name=""; clid=""
		read -r ts mac ip name clid <<EOF_LEASE
$raw_line
EOF_LEASE
		[ -n "$mac" ] || continue
		umac="$(printf '%s' "$mac" | tr 'a-f' 'A-F')"
		is_dead=0

		case " $wifi_macs $reachable_arp $static_macs " in
			*" $umac "*) ;;
			*)
				if [ "$(cat "${probe_dir}/${umac}" 2>/dev/null || echo dead)" != "alive" ]; then
					is_dead=1
				fi
				;;
		esac

		if [ "$is_dead" = "1" ]; then
			purged_count=$((purged_count + 1))
		else
			printf '%s\n' "$raw_line" >> "$tmp_leases"
		fi
	done < "$lease_file"
	rm -rf "$probe_dir" 2>/dev/null || true

	if [ "$purged_count" -gt 0 ]; then
		dnsmasq_init="${root_pfx}/etc/init.d/dnsmasq"
		if [ -z "$root_pfx" ]; then
			if pidof dnsmasq >/dev/null 2>&1 || pgrep -x dnsmasq >/dev/null 2>&1; then
				dm_was_running=1
			fi
		else
			if [ -x "$dnsmasq_init" ] && [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.lan.ignore 2>/dev/null || echo 0)" != "1" ] && "$dnsmasq_init" enabled >/dev/null 2>&1; then
				dm_was_running=1
			fi
		fi
		if [ "$dm_was_running" = "1" ] && [ -x "$dnsmasq_init" ]; then
			(
				_dm_stopped=0
				_flush_restore_dm() {
					trap - EXIT INT TERM
					if [ "$_dm_stopped" = "1" ] && [ -x "$dnsmasq_init" ]; then
						"$dnsmasq_init" start >/dev/null 2>&1 || true
						_dm_stopped=0
					fi
				}
				trap _flush_restore_dm EXIT INT TERM
				"$dnsmasq_init" stop >/dev/null 2>&1 || true
				_dm_stopped=1
				cat "$tmp_leases" > "$lease_file"
				"$dnsmasq_init" start >/dev/null 2>&1 || true
				_dm_stopped=0
			)
		else
			cat "$tmp_leases" > "$lease_file"
		fi
		rm -f "${root_pfx}/tmp/ark-stations-cache.json" "${root_pfx}/tmp/ark-stations-cache.ts" "${root_pfx}/tmp/ark-fp-cache.json" "${root_pfx}/tmp/ark-fp-cache.ts" 2>/dev/null || true
	fi
	if [ -f "${root_pfx}/etc/config/equipe_devices" ] || { [ -n "${UCI_CONFIG_DIR:-}" ] && [ -f "${UCI_CONFIG_DIR}/equipe_devices" ]; }; then
		dmz_mac="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_dashboard.dmz.mac 2>/dev/null | tr 'a-f' 'A-F' | tr -d ' \t\r\n' || true)"
		if [ -f "$lease_file" ]; then
			for _d_k in $(awk 'NF>=2 && $1!="duid"{print $2}' "$lease_file" 2>/dev/null); do
				live_lease_macs="$live_lease_macs$(printf '%s' "$_d_k" | tr 'a-f' 'A-F') "
			done
		fi
		for dev_sec in $(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
			d_mac="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_devices.$dev_sec.mac" 2>/dev/null | tr -d ' \t\r\n' || true)"
			[ -n "$d_mac" ] || continue
			d_umac="$(printf '%s' "$d_mac" | tr 'a-f' 'A-F')"
			case " $wifi_macs $reachable_arp $live_lease_macs $static_macs $dmz_mac " in
				*" $d_umac "*) continue ;;
			esac
			d_has_cfg=0
			for _d_k in name custom_name blocked blocked_services custom_dns limit_enabled limit_down limit_up parental_block parental_mode role safesearch wan_route pinned static_ip ip_protocol ipv6_allowed saved_v4_ip saved_ip_protocol; do
				_d_v="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_devices.$dev_sec.$_d_k" 2>/dev/null | tr -d ' \t\r\n' || true)"
				case "$_d_k:$_d_v" in
					ipv6_allowed:?*|saved_v4_ip:?*|saved_ip_protocol:?*) d_has_cfg=1; break ;;
					*:|*:0|*:none|*:default|*:dual|*:dual_stack|*:auto) ;;
					*) d_has_cfg=1; break ;;
				esac
			done
			if [ "$d_has_cfg" = "0" ]; then
				uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete "equipe_devices.$dev_sec" 2>/dev/null && {
					purged_devices=$((purged_devices + 1))
					dev_dirty=1
				}
			fi
		done
		[ "$dev_dirty" = "1" ] && uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit equipe_devices 2>/dev/null || true
	fi
	rm -f "$tmp_leases" 2>/dev/null || true
	printf '{"ok":true,"purged":%d,"purged_leases":%d,"purged_devices":%d}\n' "$((purged_count + purged_devices))" "$purged_count" "$purged_devices"
}

device_get_stations() {
	if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/ark_mock_stations.json" ]; then
		cat "${ARK_ROOT}/tmp/ark_mock_stations.json"
		return 0
	fi

	local st_cache="${ARK_ROOT}/tmp/ark-stations-cache.json"
	local st_ts="${ARK_ROOT}/tmp/ark-stations-cache.ts"
	local now cache_time

	now="$(date +%s 2>/dev/null || echo 0)"
	if [ -s "$st_cache" ] && [ -f "$st_ts" ]; then
		cache_time="$(head -n 1 "$st_ts" 2>/dev/null || echo 0)"
		case "$cache_time" in ''|*[!0-9]*) cache_time=0 ;; esac
		if [ "$now" -gt 0 ] && [ "$cache_time" -gt 0 ] && [ "$now" -ge "$cache_time" ] && [ $((now - cache_time)) -lt 10 ]; then
			cat "$st_cache"
			return 0
		fi
	fi

	if ! device_get_stations_raw > "$st_cache.$$.tmp"; then
		rm -f "$st_cache.$$.tmp"
		return 1
	fi
	mv "$st_cache.$$.tmp" "$st_cache" || return 1
	printf '%s\n' "$now" > "$st_ts.$$.tmp"
	mv "$st_ts.$$.tmp" "$st_ts"
	cat "$st_cache"
}

device_get_stations_raw() {
	local s wif line m
	local main_ssid=""
	local guest_ssid=""
	local r2g_ssid=""
	local r5g_ssid=""

	for s in $(uci -q show wireless 2>/dev/null | grep '=wifi-iface' | cut -d. -f2 | cut -d= -f1); do
		local net="$(uci -q get "wireless.$s.network" || true)"
		local s_ssid="$(uci -q get "wireless.$s.ssid" || true)"
		case "$net" in
			*guest*) [ -z "$guest_ssid" ] && guest_ssid="$s_ssid" ;;
			*)
				[ -z "$main_ssid" ] && main_ssid="$s_ssid"
				local dev="$(uci -q get "wireless.$s.device" || true)"
				local band="$(uci -q get "wireless.$dev.band" || true)"
				[ "$band" = "5g" ] && [ -z "$r5g_ssid" ] && r5g_ssid="$s_ssid"
				[ "$band" = "2g" ] && [ -z "$r2g_ssid" ] && r2g_ssid="$s_ssid"
				;;
		esac
	done
	[ -n "$main_ssid" ] || main_ssid="$(uci -q get equipe_dashboard.main.wifi_ssid || echo 'CASA_ARK')"
	[ -n "$guest_ssid" ] || guest_ssid="$(uci -q get equipe_dashboard.main.guest_ssid || echo 'Visitantes')"

	local leases_file="/tmp/dhcp.leases"
	[ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/tmp/dhcp.leases" ] && leases_file="${ARK_ROOT}/tmp/dhcp.leases"

	local ifaces=""
	if command -v iw >/dev/null 2>&1; then
		# WIF-14: excluir peers Mesh 802.11s (type mesh point), sta (managed) e monitor da contagem de clientes Wi-Fi
		ifaces="$(iw dev 2>/dev/null | awk '
			/^[[:space:]]*Interface[[:space:]]+/ {
				if (iface != "" && itype != "mesh point" && itype != "managed" && itype != "monitor" && itype != "IBSS") print iface
				iface = $2; itype = ""
				next
			}
			/^[[:space:]]*type[[:space:]]+/ {
				sub(/^[[:space:]]*type[[:space:]]+/, "")
				itype = $0
			}
			END {
				if (iface != "" && itype != "mesh point" && itype != "managed" && itype != "monitor" && itype != "IBSS") print iface
			}
		')"
	fi
	if [ -z "$ifaces" ] && command -v iwinfo >/dev/null 2>&1; then
		ifaces="$(iwinfo 2>/dev/null | awk '/ESSID:/{dev=$1; next} /Mode: Master/{if(dev!="") print dev; dev=""}')"
		[ -n "$ifaces" ] || ifaces="$(iwinfo 2>/dev/null | grep 'ESSID:' | awk '{print $1}')"
	fi
	if [ -z "$ifaces" ]; then
		local sys_net="/sys/class/net"
		[ -n "${ARK_ROOT}" ] && [ -d "${ARK_ROOT}/sys/class/net" ] && sys_net="${ARK_ROOT}/sys/class/net"
		ifaces="$(ls "$sys_net" 2>/dev/null | grep -E '^(wlan|ath|ra|phy)')"
	fi

	# Mapa exato ifname -> secao UCI via ubus (resolve radios invertidos e multi-SSID/Guest sem adivinhacao)
	local ubus_w_map=""
	if [ -z "${ARK_ROOT:-}" ] && command -v ubus >/dev/null 2>&1 && command -v ucode >/dev/null 2>&1; then
		ubus_w_map="$(ubus call network.wireless status 2>/dev/null | ucode -e '
			let d = null; try { d = json(stdin.read("all") || "{}"); } catch(e) {}
			if (type(d) == "object") {
				for (let rname, robj in d) {
					for (let itf in (robj && robj.interfaces || [])) {
						if (itf && itf.ifname && itf.section) printf("%s=%s\n", itf.ifname, itf.section);
					}
				}
			}
		' 2>/dev/null || true)"
	fi

	local seen_macs=""
	local stations_json=""
	local main_count=0
	local guest_count=0
	local first_stat=1

	for wif in $ifaces; do
		[ -n "$wif" ] || continue
		local is_guest=0
		local if_ssid="$main_ssid"
		local if_band="2g"
		local if_band_label="2,4 GHz"
		local iw_ssid="" ubus_sec="" phy_idx="" uci_r_band=""

		# WIF-14: consultar banda real do radio correspondente na UCI antes da heuristica posicional (corrige radio0=5g, radio1=2g)
		case "$wif" in
			phy[0-9]*|wlan[0-9]*|ath[0-9]*)
				phy_idx="$(printf '%s' "$wif" | sed -n 's/^[a-z]*\([0-9][0-9]*\).*/\1/p')"
				if [ -n "$phy_idx" ]; then
					uci_r_band="$(uci -q get "wireless.radio${phy_idx}.band" 2>/dev/null || uci -q get "wireless.wifi${phy_idx}.band" 2>/dev/null || true)"
				fi
				;;
		esac
		case "$uci_r_band" in
			2g|2.4g|2G|2.4G) if_band="2g"; if_band_label="2,4 GHz" ;;
			5g|5G) if_band="5g"; if_band_label="5 GHz" ;;
			6g|6G) if_band="6g"; if_band_label="6 GHz" ;;
			*)
				case "$wif" in
					*5g*|*phy1*|*wlan1*|*ath1*|*rai0*) if_band="5g"; if_band_label="5 GHz" ;;
					*6g*|*phy2*|*wlan2*|*ath2*) if_band="6g"; if_band_label="6 GHz" ;;
				esac
				;;
		esac

		if command -v iw >/dev/null 2>&1; then
			iw_ssid="$(iw dev "$wif" info 2>/dev/null | awk '/^[[:space:]]*ssid /{sub(/^[[:space:]]*ssid /,""); print; exit}')"
			[ -n "$iw_ssid" ] && if_ssid="$iw_ssid"
		fi
		if [ -n "$ubus_w_map" ]; then
			ubus_sec="$(printf '%s\n' "$ubus_w_map" | awk -F= -v w="$wif" '$1==w {print $2; exit}')"
		fi

		for s in $(uci -q show wireless 2>/dev/null | grep '=wifi-iface' | cut -d. -f2 | cut -d= -f1); do
			[ "$(uci -q get "wireless.$s.disabled" || echo 0)" = "1" ] && continue
			[ "$(uci -q get "wireless.$s.mode" || echo ap)" = "ap" ] || continue
			local cur_ifname="$(uci -q get "wireless.$s.ifname" || true)"
			local s_ssid="$(uci -q get "wireless.$s.ssid" || true)"
			local dev="$(uci -q get "wireless.$s.device" || true)"
			local b="$(uci -q get "wireless.$dev.band" || true)"
			local match_sec=0
			if [ -n "$ubus_sec" ] && [ "$s" = "$ubus_sec" ]; then
				match_sec=1
			elif [ "$cur_ifname" = "$wif" ] || [ "$s" = "$wif" ]; then
				match_sec=1
			elif [ -n "$iw_ssid" ] && [ "$s_ssid" = "$iw_ssid" ]; then
				if [ -z "$b" ] || [ "$b" = "$if_band" ]; then
					match_sec=1
				fi
			fi
			if [ "$match_sec" = 1 ]; then
				local s_net="$(uci -q get "wireless.$s.network" || true)"
				case "$s_net" in
					*guest*) is_guest=1; if_ssid="${s_ssid:-$guest_ssid}" ;;
					*) [ -n "$s_ssid" ] && if_ssid="$s_ssid" ;;
				esac
				case "$b" in
					2g|2.4g|2G|2.4G) if_band="2g"; if_band_label="2,4 GHz" ;;
					5g|5G) if_band="5g"; if_band_label="5 GHz" ;;
					6g|6G) if_band="6g"; if_band_label="6 GHz" ;;
				esac
				break
			fi
		done

		local dump_output=""
		if command -v iw >/dev/null 2>&1; then
			dump_output="$(iw dev "$wif" station dump 2>/dev/null || true)"
		fi

		if [ -n "$dump_output" ]; then
			local cur_mac=""
			local cur_sig=""
			local cur_rx=""
			local cur_tx=""
			local cur_tx_bitrate=""
			local cur_rx_bitrate=""
			local cur_exp_thr=""
			local cur_mld_mac=""

			IFS='
'
			for line in $dump_output; do
				case "$line" in
					Station\ *)
						if [ -n "$cur_mac" ]; then
							case " $seen_macs " in
								*" $cur_mac "*) ;;
								*)
									seen_macs="$seen_macs $cur_mac"
									local dev_ip=""
									local dev_name=""
									if [ -f "$leases_file" ]; then
										dev_ip="$(awk -v m="$(printf '%s' "$cur_mac" | tr 'A-F' 'a-f')" '$2==m {print $3; exit}' "$leases_file" 2>/dev/null || true)"
										dev_name="$(awk -v m="$(printf '%s' "$cur_mac" | tr 'A-F' 'a-f')" '$2==m {print $4; exit}' "$leases_file" 2>/dev/null || true)"
									fi
									[ -z "$dev_ip" ] && [ -f /proc/net/arp ] && dev_ip="$(awk -v m="$(printf '%s' "$cur_mac" | tr 'A-F' 'a-f')" '$4==m {print $1; exit}' /proc/net/arp 2>/dev/null || true)"
									[ -z "$dev_ip" ] && dev_ip="—"
									[ -z "$dev_name" ] || [ "$dev_name" = "*" ] && dev_name="Dispositivo Wi-Fi"

									local cur_gen="legacy"
									local cur_gen_label="Wi-Fi Legado"
									local cur_width="20 MHz"
									local cur_qam=""
									local cur_mlo=0
									[ -n "$cur_mld_mac" ] && cur_mlo=1

									case "$cur_tx_bitrate" in
										*EHT-MCS*)
											cur_gen="wifi7"
											cur_gen_label="Wi-Fi 7"
											case "$cur_tx_bitrate" in
												*EHT-MCS\ 1[45]*) cur_qam="BPSK-DCM" ;;
												*EHT-MCS\ 1[23]*) cur_qam="4096-QAM (4K)" ;;
												*EHT-MCS\ 1[01]*) cur_qam="1024-QAM (1K)" ;;
												*EHT-MCS\ [89]*)  cur_qam="256-QAM" ;;
												*EHT-MCS\ [67]*)  cur_qam="64-QAM" ;;
												*EHT-MCS\ [345]*) cur_qam="16-QAM" ;;
												*EHT-MCS\ [012]*) cur_qam="BPSK/QPSK" ;;
											esac
											;;
										*HE-MCS*)
											cur_gen="wifi6"
											cur_gen_label="Wi-Fi 6"
											case "$cur_tx_bitrate" in
												*HE-MCS\ 1[01]*) cur_qam="1024-QAM (1K)" ;;
												*HE-MCS\ [89]*)  cur_qam="256-QAM" ;;
												*HE-MCS\ [67]*)  cur_qam="64-QAM" ;;
												*HE-MCS\ [345]*) cur_qam="16-QAM" ;;
												*HE-MCS\ [012]*) cur_qam="BPSK/QPSK" ;;
											esac
											;;
										*VHT-MCS*)
											cur_gen="wifi5"
											cur_gen_label="Wi-Fi 5"
											case "$cur_tx_bitrate" in
												*VHT-MCS\ [89]*) cur_qam="256-QAM" ;;
												*VHT-MCS\ [67]*) cur_qam="64-QAM" ;;
												*VHT-MCS\ [345]*) cur_qam="16-QAM" ;;
												*VHT-MCS\ [012]*) cur_qam="BPSK/QPSK" ;;
											esac
											;;
										*MCS*)
											cur_gen="wifi4"
											cur_gen_label="Wi-Fi 4"
											cur_qam="64-QAM"
											;;
									esac

									case "$cur_tx_bitrate" in
										*320MHz*) cur_width="320 MHz" ;;
										*160MHz*) cur_width="160 MHz" ;;
										*80MHz*)  cur_width="80 MHz" ;;
										*40MHz*)  cur_width="40 MHz" ;;
										*20MHz*)  cur_width="20 MHz" ;;
									esac

									local cur_rate
									cur_rate="$(printf '%s' "$cur_tx_bitrate" | awk '{print $1}')"
									case "$cur_rate" in
										''|*[!0-9.]*) cur_rate="0" ;;
									esac

									[ "$first_stat" = 1 ] && first_stat=0 || stations_json="${stations_json},"
									stations_json="${stations_json}{\"mac\":\"$(json_escape "$cur_mac")\",\"ip\":\"$(json_escape "$dev_ip")\",\"name\":\"$(json_escape "$dev_name")\",\"ifname\":\"$(json_escape "$wif")\",\"ssid\":\"$(json_escape "$if_ssid")\",\"band\":\"$(json_escape "$if_band")\",\"band_label\":\"$(json_escape "$if_band_label")\",\"signal\":${cur_sig:-"-55"},\"is_guest\":$(bool $((is_guest == 1))),\"rx_bytes\":${cur_rx:-0},\"tx_bytes\":${cur_tx:-0},\"tx_rate\":\"$(json_escape "$cur_rate")\",\"generation\":\"$(json_escape "$cur_gen")\",\"generation_label\":\"$(json_escape "$cur_gen_label")\",\"width\":\"$(json_escape "$cur_width")\",\"qam\":\"$(json_escape "$cur_qam")\",\"mlo\":$(bool $((cur_mlo == 1))),\"raw_rate\":\"$(json_escape "$cur_tx_bitrate")\"}"
									if [ "$is_guest" = 1 ]; then
										guest_count=$((guest_count + 1))
									else
										main_count=$((main_count + 1))
									fi
									;;
							esac
						fi
						cur_mac="$(printf '%s' "$line" | awk '{print $2}' | tr 'a-f' 'A-F')"
						cur_sig=""
						cur_rx=""
						cur_tx=""
						cur_tx_bitrate=""
						cur_rx_bitrate=""
						cur_exp_thr=""
						cur_mld_mac=""
						;;
					*signal:*)
						cur_sig="$(printf '%s' "$line" | grep -oE '[-][0-9]+' | head -n1 || echo "-55")"
						;;
					*rx\ bytes:*)
						cur_rx="$(printf '%s' "$line" | grep -oE '[0-9]+' | head -n1 || echo 0)"
						;;
					*tx\ bytes:*)
						cur_tx="$(printf '%s' "$line" | grep -oE '[0-9]+' | head -n1 || echo 0)"
						;;
					*tx\ bitrate:*)
						cur_tx_bitrate="$(printf '%s' "$line" | sed 's/^[[:space:]]*tx bitrate:[[:space:]]*//')"
						;;
					*rx\ bitrate:*)
						cur_rx_bitrate="$(printf '%s' "$line" | sed 's/^[[:space:]]*rx bitrate:[[:space:]]*//')"
						;;
					*expected\ throughput:*)
						cur_exp_thr="$(printf '%s' "$line" | sed 's/^[[:space:]]*expected throughput:[[:space:]]*//')"
						;;
					*MLD\ MAC:*|*MLD\ with\ links:*)
						cur_mld_mac="$(printf '%s' "$line" | awk '{print $NF}')"
						;;
					*"	Link "[0-9]*:*|*" Link "[0-9]*:*)
						[ -n "$cur_mld_mac" ] || cur_mld_mac="mlo"
						;;
				esac
			done
			unset IFS

			if [ -n "$cur_mac" ]; then
				case " $seen_macs " in
					*" $cur_mac "*) ;;
					*)
						seen_macs="$seen_macs $cur_mac"
						local dev_ip=""
						local dev_name=""
						if [ -f "$leases_file" ]; then
							dev_ip="$(awk -v m="$(printf '%s' "$cur_mac" | tr 'A-F' 'a-f')" '$2==m {print $3; exit}' "$leases_file" 2>/dev/null || true)"
							dev_name="$(awk -v m="$(printf '%s' "$cur_mac" | tr 'A-F' 'a-f')" '$2==m {print $4; exit}' "$leases_file" 2>/dev/null || true)"
						fi
						[ -z "$dev_ip" ] && [ -f /proc/net/arp ] && dev_ip="$(awk -v m="$(printf '%s' "$cur_mac" | tr 'A-F' 'a-f')" '$4==m {print $1; exit}' /proc/net/arp 2>/dev/null || true)"
						[ -z "$dev_ip" ] && dev_ip="—"
						[ -z "$dev_name" ] || [ "$dev_name" = "*" ] && dev_name="Dispositivo Wi-Fi"

						local cur_gen="legacy"
						local cur_gen_label="Wi-Fi Legado"
						local cur_width="20 MHz"
						local cur_qam=""
						local cur_mlo=0
						[ -n "$cur_mld_mac" ] && cur_mlo=1

						case "$cur_tx_bitrate" in
							*EHT-MCS*)
								cur_gen="wifi7"
								cur_gen_label="Wi-Fi 7"
								case "$cur_tx_bitrate" in
									*EHT-MCS\ 1[45]*) cur_qam="BPSK-DCM" ;;
									*EHT-MCS\ 1[23]*) cur_qam="4096-QAM (4K)" ;;
									*EHT-MCS\ 1[01]*) cur_qam="1024-QAM (1K)" ;;
									*EHT-MCS\ [89]*)  cur_qam="256-QAM" ;;
									*EHT-MCS\ [67]*)  cur_qam="64-QAM" ;;
									*EHT-MCS\ [345]*) cur_qam="16-QAM" ;;
									*EHT-MCS\ [012]*) cur_qam="BPSK/QPSK" ;;
								esac
								;;
							*HE-MCS*)
								cur_gen="wifi6"
								cur_gen_label="Wi-Fi 6"
								case "$cur_tx_bitrate" in
									*HE-MCS\ 1[01]*) cur_qam="1024-QAM (1K)" ;;
									*HE-MCS\ [89]*)  cur_qam="256-QAM" ;;
									*HE-MCS\ [67]*)  cur_qam="64-QAM" ;;
									*HE-MCS\ [345]*) cur_qam="16-QAM" ;;
									*HE-MCS\ [012]*) cur_qam="BPSK/QPSK" ;;
								esac
								;;
							*VHT-MCS*)
								cur_gen="wifi5"
								cur_gen_label="Wi-Fi 5"
								case "$cur_tx_bitrate" in
									*VHT-MCS\ [89]*) cur_qam="256-QAM" ;;
									*VHT-MCS\ [67]*) cur_qam="64-QAM" ;;
									*VHT-MCS\ [345]*) cur_qam="16-QAM" ;;
									*VHT-MCS\ [012]*) cur_qam="BPSK/QPSK" ;;
								esac
								;;
							*MCS*)
								cur_gen="wifi4"
								cur_gen_label="Wi-Fi 4"
								cur_qam="64-QAM"
								;;
						esac

						case "$cur_tx_bitrate" in
							*320MHz*) cur_width="320 MHz" ;;
							*160MHz*) cur_width="160 MHz" ;;
							*80MHz*)  cur_width="80 MHz" ;;
							*40MHz*)  cur_width="40 MHz" ;;
							*20MHz*)  cur_width="20 MHz" ;;
						esac

						local cur_rate
						cur_rate="$(printf '%s' "$cur_tx_bitrate" | awk '{print $1}')"
						case "$cur_rate" in
							''|*[!0-9.]*) cur_rate="0" ;;
						esac

						[ "$first_stat" = 1 ] && first_stat=0 || stations_json="${stations_json},"
						stations_json="${stations_json}{\"mac\":\"$(json_escape "$cur_mac")\",\"ip\":\"$(json_escape "$dev_ip")\",\"name\":\"$(json_escape "$dev_name")\",\"ifname\":\"$(json_escape "$wif")\",\"ssid\":\"$(json_escape "$if_ssid")\",\"band\":\"$(json_escape "$if_band")\",\"band_label\":\"$(json_escape "$if_band_label")\",\"signal\":${cur_sig:-"-55"},\"is_guest\":$(bool $((is_guest == 1))),\"rx_bytes\":${cur_rx:-0},\"tx_bytes\":${cur_tx:-0},\"tx_rate\":\"$(json_escape "$cur_rate")\",\"generation\":\"$(json_escape "$cur_gen")\",\"generation_label\":\"$(json_escape "$cur_gen_label")\",\"width\":\"$(json_escape "$cur_width")\",\"qam\":\"$(json_escape "$cur_qam")\",\"mlo\":$(bool $((cur_mlo == 1))),\"raw_rate\":\"$(json_escape "$cur_tx_bitrate")\"}"
						if [ "$is_guest" = 1 ]; then
							guest_count=$((guest_count + 1))
						else
							main_count=$((main_count + 1))
						fi
						;;
				esac
			fi
		fi

		if command -v iwinfo >/dev/null 2>&1; then
			local assoc_out="$(iwinfo "$wif" assoclist 2>/dev/null || true)"
			if [ -n "$assoc_out" ]; then
				for m in $(printf '%s\n' "$assoc_out" | grep -oE '([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | tr 'a-f' 'A-F'); do
					case " $seen_macs " in
						*" $m "*) ;;
						*)
							seen_macs="$seen_macs $m"
							local dev_ip=""
							local dev_name=""
							if [ -f "$leases_file" ]; then
								dev_ip="$(awk -v mm="$(printf '%s' "$m" | tr 'A-F' 'a-f')" '$2==mm {print $3; exit}' "$leases_file" 2>/dev/null || true)"
								dev_name="$(awk -v mm="$(printf '%s' "$m" | tr 'A-F' 'a-f')" '$2==mm {print $4; exit}' "$leases_file" 2>/dev/null || true)"
							fi
							[ -z "$dev_ip" ] && [ -f /proc/net/arp ] && dev_ip="$(awk -v mm="$(printf '%s' "$m" | tr 'A-F' 'a-f')" '$4==mm {print $1; exit}' /proc/net/arp 2>/dev/null || true)"
							[ -z "$dev_ip" ] && dev_ip="—"
							[ -z "$dev_name" ] || [ "$dev_name" = "*" ] && dev_name="Dispositivo Wi-Fi"

							[ "$first_stat" = 1 ] && first_stat=0 || stations_json="${stations_json},"
							stations_json="${stations_json}{\"mac\":\"$(json_escape "$m")\",\"ip\":\"$(json_escape "$dev_ip")\",\"name\":\"$(json_escape "$dev_name")\",\"ifname\":\"$(json_escape "$wif")\",\"ssid\":\"$(json_escape "$if_ssid")\",\"band\":\"$(json_escape "$if_band")\",\"band_label\":\"$(json_escape "$if_band_label")\",\"signal\":-55,\"is_guest\":$(bool $((is_guest == 1))),\"rx_bytes\":0,\"tx_bytes\":0}"
							if [ "$is_guest" = 1 ]; then
								guest_count=$((guest_count + 1))
							else
								main_count=$((main_count + 1))
							fi
							;;
					esac
				done
			fi
		fi
	done

	local wired_json=""
	local wired_count=0
	local first_wired=1
	local local_macs="" _m_f _m_v
	local sys_net_dir="${ARK_ROOT:-}/sys/class/net"
	[ -d "$sys_net_dir" ] || sys_net_dir="/sys/class/net"
	for _m_f in "$sys_net_dir"/*/address; do
		[ -r "$_m_f" ] || continue
		read -r _m_v < "$_m_f" 2>/dev/null || _m_v=""
		[ -n "$_m_v" ] && local_macs="$local_macs $(printf '%s' "$_m_v" | tr 'a-f' 'A-F')"
	done
	local wan_devs="" _ws _wd
	for _ws in wan wan2 wan6 wan2_6 wwan modem; do
		for _wd in $(uci -q get "network.$_ws.device" 2>/dev/null || true) $(uci -q get "network.$_ws.ifname" 2>/dev/null || true); do
			[ -n "$_wd" ] && wan_devs="$wan_devs $_wd"
		done
	done

	local arp_file="/proc/net/arp"
	[ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/proc/net/arp" ] && arp_file="${ARK_ROOT}/proc/net/arp"
	if [ -f "$arp_file" ]; then
		while read -r a_ip a_hw a_flags a_mac a_mask a_dev; do
			[ "$a_ip" = "IP" ] && continue
			[ "$a_flags" = "0x2" ] || continue
			case " $wan_devs " in *" $a_dev "*) continue ;; esac
			case "$a_dev" in pppoe-*|wan*|wg*|zt*) continue ;; esac
			local u_mac="$(printf '%s' "$a_mac" | tr 'a-f' 'A-F')"
			[ "$u_mac" = "00:00:00:00:00:00" ] && continue
			case " $local_macs " in *" $u_mac "*) continue ;; esac
			case " $seen_macs " in
				*" $u_mac "*) ;;
				*)
					seen_macs="$seen_macs $u_mac"
					local dev_name=""
					if [ -f "$leases_file" ]; then
						dev_name="$(awk -v mm="$(printf '%s' "$u_mac" | tr 'A-F' 'a-f')" '$2==mm {print $4; exit}' "$leases_file" 2>/dev/null || true)"
					fi
					[ -z "$dev_name" ] || [ "$dev_name" = "*" ] && dev_name="Aparelho Cabeado"

					local w_is_guest="false" guest_br_dev=""
					guest_br_dev="$(uci -q get network.guest.device 2>/dev/null || uci -q get network.guest.ifname 2>/dev/null || echo br-guest)"
					case "$a_dev" in
						br-guest|br-guest.*|guest*) w_is_guest="true" ;;
						*) [ -n "$guest_br_dev" ] && [ "$a_dev" = "$guest_br_dev" ] && w_is_guest="true" ;;
					esac
					[ "$first_wired" = 1 ] && first_wired=0 || wired_json="${wired_json},"
					wired_json="${wired_json}{\"mac\":\"$u_mac\",\"ip\":\"$a_ip\",\"name\":\"$(json_escape "$dev_name")\",\"device\":\"$a_dev\",\"is_guest\":$w_is_guest}"
					wired_count=$((wired_count + 1))
					;;
			esac
		done < "$arp_file"
	fi

	# Descoberta complementar de dispositivos cabeados / bridge operando em IPv6 Puro (SLAAC / NDP sem IPv4 ARP)
	local lan_br="$(uci -q get network.lan.device 2>/dev/null || echo br-lan)"
	[ -n "$lan_br" ] || lan_br="br-lan"
	local v6_neigh_out=""
	if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/ark_mock_ip6neigh.txt" ]; then
		v6_neigh_out="$(cat "${ARK_ROOT}/tmp/ark_mock_ip6neigh.txt" 2>/dev/null || true)"
	elif [ -z "${ARK_ROOT:-}" ] && command -v ip >/dev/null 2>&1; then
		v6_neigh_out="$(ip -6 neigh show dev "$lan_br" 2>/dev/null || true)"
	fi
	if [ -n "$v6_neigh_out" ]; then
		local v6_candidates="" v6_line v6_mac v6_ip v6_name v6_sec
		v6_candidates="$(printf '%s\n' "$v6_neigh_out" | awk '
			/(REACHABLE|STALE|DELAY|PROBE)[[:space:]]*$/ && !/ router / {
				addr = $1; mac = "";
				for (i = 2; i <= NF; i++) {
					if ($i == "lladdr" && i < NF) { mac = toupper($(i+1)); break }
				}
				if (mac == "" || mac == "00:00:00:00:00:00") next;
				al = tolower(addr);
				rk = (index(al, "fe80:") == 1) ? 1 : ((index(al, "fc") == 1 || index(al, "fd") == 1) ? 2 : 3);
				if (rk > best_rk[mac]) { best_rk[mac] = rk; best_ip[mac] = addr; order[++n] = mac }
			}
			END {
				for (j = 1; j <= n; j++) {
					m = order[j];
					if (!printed[m]++) print m " " best_ip[m];
				}
			}
		')"
		while read -r v6_mac v6_ip; do
			[ -n "$v6_mac" ] && [ -n "$v6_ip" ] || continue
			case " $local_macs " in *" $v6_mac "*) continue ;; esac
			case " $seen_macs " in *" $v6_mac "*) continue ;; esac
			seen_macs="$seen_macs $v6_mac"
			v6_name=""
			v6_sec="device_$(printf '%s' "$v6_mac" | tr -d ':')"
			v6_name="$(uci -q get "equipe_devices.$v6_sec.name" 2>/dev/null || true)"
			if [ -z "$v6_name" ]; then
				local _dh_sec
				for _dh_sec in $(uci -q show dhcp 2>/dev/null | grep '=host$' | cut -d. -f2 | cut -d= -f1); do
					if [ "$(uci -q get "dhcp.$_dh_sec.mac" 2>/dev/null | tr 'a-f' 'A-F')" = "$v6_mac" ]; then
						v6_name="$(uci -q get "dhcp.$_dh_sec.name" 2>/dev/null || true)"
						break
					fi
				done
			fi
			[ -z "$v6_name" ] || [ "$v6_name" = "*" ] && v6_name="Dispositivo IPv6"
			[ "$first_wired" = 1 ] && first_wired=0 || wired_json="${wired_json},"
			wired_json="${wired_json}{\"mac\":\"$v6_mac\",\"ip\":\"$(json_escape "$v6_ip")\",\"name\":\"$(json_escape "$v6_name")\",\"device\":\"$lan_br\",\"is_guest\":false}"
			wired_count=$((wired_count + 1))
		done <<EOF_V6N
$v6_candidates
EOF_V6N
	fi

	local total_wifi=$((main_count + guest_count))
	printf '{"main_wifi_count":%d,"guest_wifi_count":%d,"total_wifi_count":%d,"total_wired_count":%d,"stations":[%s],"wired":[%s]}\n' \
		"$main_count" "$guest_count" "$total_wifi" "$wired_count" "$stations_json" "$wired_json"
}

speedtest_history_file() {
	case "$1" in wan|wan2) ;; *) return 1 ;; esac
	mkdir -p /etc/ark-router/speedtest-history
	printf '/etc/ark-router/speedtest-history/%s.jsonl' "$1"
}

speedtest_history_append() {
	local wan result_file file stamp download latency upload conservative aggressive source_ip
	wan="$1"; result_file="$2"
	file="$(speedtest_history_file "$wan")" || return 0
	stamp="$(date +%Y-%m-%dT%H:%M:%S%z 2>/dev/null || date)"
	download="$(jsonfilter -i "$result_file" -e '@.download_mbps' 2>/dev/null || printf 0)"
	latency="$(jsonfilter -i "$result_file" -e '@.latency_ms' 2>/dev/null || printf 0)"
	upload="$(jsonfilter -i "$result_file" -e '@.suggested_kbps.balanced' 2>/dev/null || printf 0)"
	conservative="$(jsonfilter -i "$result_file" -e '@.suggested_kbps.conservative' 2>/dev/null || printf 0)"
	aggressive="$(jsonfilter -i "$result_file" -e '@.suggested_kbps.aggressive' 2>/dev/null || printf 0)"
	source_ip="$(jsonfilter -i "$result_file" -e '@.source_ip' 2>/dev/null || true)"
	printf '{"time":"%s","wan":"%s","source_ip":"%s","download_mbps":%s,"latency_ms":%s,"suggested_kbps":{"conservative":%s,"balanced":%s,"aggressive":%s}}\n' \
		"$(json_escape "$stamp")" "$wan" "$(json_escape "$source_ip")" "$download" "$latency" "$conservative" "$upload" "$aggressive" >>"$file"
	tail -n 12 "$file" >"$file.tmp" && mv "$file.tmp" "$file"
}

speedtest_history_json() {
	local wan file last first dn d l c b a
	wan="$1"; file="$(speedtest_history_file "$wan")" || { printf '{"items":[],"average":{}}'; return 0; }
	[ -s "$file" ] || { printf '{"items":[],"average":{}}'; return 0; }
	last="$(tail -n 3 "$file")"
	printf '{"items":['
	first=1
	printf '%s\n' "$last" | while IFS= read -r line; do
		[ -n "$line" ] || continue
		[ "$first" = 1 ] || printf ','
		first=0
		printf '%s' "$line"
	done
	printf '],"average":'
	awk '
		BEGIN{n=0; dn=0; d=0; l=0; c=0; b=0; a=0}
		{
			if (match($0, /"download_mbps":[0-9.]+/)) { v=substr($0,RSTART+16,RLENGTH-16); if (v+0 > 0) { d+=v; dn++ } }
			if (match($0, /"latency_ms":[0-9.]+/)) { v=substr($0,RSTART+13,RLENGTH-13); l+=v }
			if (match($0, /"conservative":[0-9]+/)) { v=substr($0,RSTART+15,RLENGTH-15); c+=v }
			if (match($0, /"balanced":[0-9]+/)) { v=substr($0,RSTART+11,RLENGTH-11); b+=v }
			if (match($0, /"aggressive":[0-9]+/)) { v=substr($0,RSTART+13,RLENGTH-13); a+=v }
			n++
		}
		END{
			if(n<1){printf "{}"; exit}
			printf "{\"count\":%d,\"download_mbps\":%.2f,\"latency_ms\":%.2f,\"suggested_kbps\":{\"conservative\":%d,\"balanced\":%d,\"aggressive\":%d}}", n, (dn ? d/dn : 0), l/n, c/n, b/n, a/n
		}' <<EOF
$last
EOF
	printf '}'
}

speedtest_schedule_weak_cleanup() {
	local tmp_total
	command -v speedtest-go >/dev/null 2>&1 && return 0
	[ -x /tmp/ark-speedtest/speedtest-go ] || return 0
	tmp_total="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $2}')"; [ -n "$tmp_total" ] || tmp_total=0
	[ "$tmp_total" -le "${ARK_SPEEDTEST_WEAK_TMP_KB:-160000}" ] || return 0
	(
		sleep "${ARK_SPEEDTEST_CLEANUP_DELAY:-300}"
		grep -q 'running' /tmp/ark-speedtest-wan.status 2>/dev/null && exit 0
		grep -q 'running' /tmp/ark-speedtest-wan2.status 2>/dev/null && exit 0
		rm -rf /tmp/ark-speedtest /tmp/ark-speedtest-download
		echo cleaned >/tmp/ark-speedtest-cleanup.status
	) >/dev/null 2>&1 &
}

_st_uptime_s() {
	if [ -r "${ARK_ROOT:-}/proc/uptime" ]; then
		awk '{print $1}' "${ARK_ROOT:-}/proc/uptime" 2>/dev/null
	elif [ -r /proc/uptime ]; then
		awk '{print $1}' /proc/uptime 2>/dev/null
	else
		date +%s
	fi
}

speedtest_download_fallback_mbps() {
	local wan_src bind_opt curl_bind token fast_meta urls start pids count u end dt total_bytes tmp_dir i f b dl_sz
	local warmup_start warm_sz warm_ok=0 w_u _iter _rc
	wan_src="$1"
	bind_opt=""
	curl_bind=""
	if [ -n "$wan_src" ]; then
		curl_bind="--interface $wan_src"
		if command -v wget >/dev/null 2>&1 && wget --help 2>&1 | grep -q -- '--bind-address'; then
			bind_opt="--bind-address=$wan_src"
		fi
	fi

	tmp_dir="${ARK_ROOT:-}/tmp/ark-st-dl-$$"
	mkdir -p "$tmp_dir" 2>/dev/null || true

	# 1. Tenta obter multiplos alvos da Netflix CDN (Fast.com) para multi-stream paralelo (compativel IPv4 e IPv6)
	token="YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm"
	if command -v curl >/dev/null 2>&1; then
		fast_meta="$(ark_curl_tls -fsS -m 4 $curl_bind "https://api.fast.com/netflix/speedtest/v2?https=true&token=${token}&urlCount=4" 2>/dev/null || true)"
	else
		fast_meta="$(ark_wget_tls $bind_opt -T 4 -qO- "https://api.fast.com/netflix/speedtest/v2?https=true&token=${token}&urlCount=4" 2>/dev/null || true)"
	fi
	urls="$(printf '%s' "$fast_meta" | grep -o 'https://[^"]*')"

	# P1-4: Fase de aquecimento anti-PowerBoost (~5s descartados antes da janela sustentada de 10s)
	warmup_start="$(_st_uptime_s)"
	if [ -n "$urls" ]; then
		w_u="$(printf '%s\n' "$urls" | head -n 1)"
		_iter=0
		while [ "$_iter" -lt 12 ]; do
			_iter=$((_iter + 1))
			warm_sz=0
			_rc=0
			if command -v curl >/dev/null 2>&1; then
				warm_sz="$(ark_curl_tls -fsS -m 5 $curl_bind -o /dev/null -w '%{size_download}' "${w_u}&range=0-26214400" 2>/dev/null)" || _rc=$?
			else
				warm_sz="$(ark_wget_tls $bind_opt -T 5 -qO- "${w_u}&range=0-26214400" 2>/dev/null | wc -c | tr -dc '0-9')" || _rc=$?
			fi
			case "$warm_sz" in ''|*[!0-9]*) warm_sz=0 ;; esac
			if [ "$warm_sz" -le 0 ]; then
				break
			fi
			warm_ok=1
			[ "$_rc" -eq 28 ] && break
			[ "$_rc" -ne 0 ] && break
			awk -v s="$warmup_start" -v n="$(_st_uptime_s)" 'BEGIN{exit !((n - s) >= 5.0)}' && break
		done
	fi

	if [ -n "$urls" ] && [ "$warm_ok" = "1" ]; then
		start="$(_st_uptime_s)"
		pids=""
		count=0
		for u in $urls; do
			count=$((count + 1))
			[ "$count" -gt 4 ] && break
			(
				_acc=0
				_siter=0
				while [ "$_siter" -lt 20 ]; do
					_siter=$((_siter + 1))
					_rem="$(awk -v s="$start" -v n="$(_st_uptime_s)" 'BEGIN{r=int(10-(n-s)); if(r<1) r=0; print r}')"
					[ "${_rem:-0}" -le 0 ] && break
					_src=0
					if command -v curl >/dev/null 2>&1; then
						dl_sz="$(ark_curl_tls -fsS -m "$_rem" $curl_bind -o /dev/null -w '%{size_download}' "${u}&range=0-26214400" 2>/dev/null)" || _src=$?
					else
						dl_sz="$(ark_wget_tls $bind_opt -T "$_rem" -qO- "${u}&range=0-26214400" 2>/dev/null | wc -c | tr -dc '0-9')" || _src=$?
					fi
					case "$dl_sz" in ''|*[!0-9]*) dl_sz=0 ;; esac
					[ "$dl_sz" -le 0 ] && break
					_acc=$((_acc + dl_sz))
					[ "$_src" -eq 28 ] && break
					[ "$_src" -ne 0 ] && break
					awk -v s="$start" -v n="$(_st_uptime_s)" 'BEGIN{exit !((n - s) >= 10.0)}' && break
				done
				printf '%s' "$_acc"
			) > "$tmp_dir/s$count" &
			pids="$pids $!"
		done
		wait $pids 2>/dev/null || true
		end="$(_st_uptime_s)"
		total_bytes=0
		for f in "$tmp_dir"/s*; do
			[ -f "$f" ] || continue
			b="$(tr -dc '0-9' < "$f" 2>/dev/null || echo 0)"
			[ -n "$b" ] && total_bytes=$((total_bytes + b))
		done
		rm -rf "$tmp_dir" 2>/dev/null || true
		if [ "$total_bytes" -gt 0 ]; then
			awk -v s="$start" -v ws="$warmup_start" -v e="$end" -v bytes="$total_bytes" 'BEGIN{
				dt=e-s
				if (dt <= 0.001 && (e - ws) > 0.001) dt=e-ws
				if (dt < 0.2) dt=0.2
				mbps=(bytes * 8.0) / (dt * 1000000.0)
				if (mbps > 0) printf "%.2f", mbps
				else printf "0"
			}'
			return 0
		fi
		mkdir -p "$tmp_dir" 2>/dev/null || true
	fi

	# 2. Fallback Cloudflare Multi-Stream (descarta ~5s PowerBoost, mede 10s sustentados; zero falso positivo em falha)
	warmup_start="$(_st_uptime_s)"
	warm_ok=0
	_iter=0
	while [ "$_iter" -lt 12 ]; do
		_iter=$((_iter + 1))
		warm_sz=0
		_rc=0
		if command -v curl >/dev/null 2>&1; then
			warm_sz="$(ark_curl_tls -fsS -m 5 $curl_bind -A 'Mozilla/5.0' -o /dev/null -w '%{size_download}' "https://speed.cloudflare.com/__down?bytes=25000000" 2>/dev/null)" || _rc=$?
		else
			warm_sz="$(ark_wget_tls $bind_opt -T 5 -qO- --header='User-Agent: Mozilla/5.0' "https://speed.cloudflare.com/__down?bytes=25000000" 2>/dev/null | wc -c | tr -dc '0-9')" || _rc=$?
		fi
		case "$warm_sz" in ''|*[!0-9]*) warm_sz=0 ;; esac
		if [ "$warm_sz" -le 0 ]; then
			break
		fi
		warm_ok=1
		[ "$_rc" -eq 28 ] && break
		[ "$_rc" -ne 0 ] && break
		awk -v s="$warmup_start" -v n="$(_st_uptime_s)" 'BEGIN{exit !((n - s) >= 5.0)}' && break
	done
	if [ "$warm_ok" != "1" ]; then
		rm -rf "$tmp_dir" 2>/dev/null || true
		printf '0'
		return 1
	fi

	start="$(_st_uptime_s)"
	pids=""
	for i in 1 2 3 4; do
		(
			_acc=0
			_siter=0
			while [ "$_siter" -lt 20 ]; do
				_siter=$((_siter + 1))
				_rem="$(awk -v s="$start" -v n="$(_st_uptime_s)" 'BEGIN{r=int(10-(n-s)); if(r<1) r=0; print r}')"
				[ "${_rem:-0}" -le 0 ] && break
				_src=0
				if command -v curl >/dev/null 2>&1; then
					dl_sz="$(ark_curl_tls -fsS -m "$_rem" $curl_bind -A 'Mozilla/5.0' -o /dev/null -w '%{size_download}' "https://speed.cloudflare.com/__down?bytes=25000000" 2>/dev/null)" || _src=$?
				else
					dl_sz="$(ark_wget_tls $bind_opt -T "$_rem" -qO- --header='User-Agent: Mozilla/5.0' "https://speed.cloudflare.com/__down?bytes=25000000" 2>/dev/null | wc -c | tr -dc '0-9')" || _src=$?
				fi
				case "$dl_sz" in ''|*[!0-9]*) dl_sz=0 ;; esac
				[ "$dl_sz" -le 0 ] && break
				_acc=$((_acc + dl_sz))
				[ "$_src" -eq 28 ] && break
				[ "$_src" -ne 0 ] && break
				awk -v s="$start" -v n="$(_st_uptime_s)" 'BEGIN{exit !((n - s) >= 10.0)}' && break
			done
			printf '%s' "$_acc"
		) > "$tmp_dir/c$i" &
		pids="$pids $!"
	done
	wait $pids 2>/dev/null || true
	end="$(_st_uptime_s)"
	total_bytes=0
	for f in "$tmp_dir"/c*; do
		[ -f "$f" ] || continue
		b="$(tr -dc '0-9' < "$f" 2>/dev/null || echo 0)"
		[ -n "$b" ] && total_bytes=$((total_bytes + b))
	done
	rm -rf "$tmp_dir" 2>/dev/null || true
	if [ "$total_bytes" -le 0 ]; then
		printf '0'
		return 1
	fi
	awk -v s="$start" -v ws="$warmup_start" -v e="$end" -v bytes="$total_bytes" 'BEGIN{
		dt=e-s
		if (dt <= 0.001 && (e - ws) > 0.001) dt=e-ws
		if (dt < 0.2) dt=0.2
		mbps=(bytes * 8.0) / (dt * 1000000.0)
		if (mbps > 0) printf "%.2f", mbps
		else printf "0"
	}'
}

speedtest_upload_fallback_mbps() {
	local wan_src bind_opt up_file curl_bind chunk_bytes=1048576
	local warmup_start meas_start end sent_sz total_bytes=0 ok=0 _rem _tmp_dir pids i f b _iter _rc
	wan_src="$1"
	bind_opt=""
	curl_bind=""
	if [ -n "$wan_src" ]; then
		curl_bind="--interface $wan_src"
		if command -v wget >/dev/null 2>&1 && wget --help 2>&1 | grep -q -- '--bind-address'; then
			bind_opt="--bind-address=$wan_src"
		fi
	fi

	# P1-4: Envio temporal sustentado (~13-15s total, descartando 5s iniciais de PowerBoost)
	# usando bloco reutilizavel de 1 MiB em /tmp (seguro para roteadores 128 MiB RAM)
	up_file="${ARK_ROOT:-}/tmp/ark-speedtest-up-$$.dat"
	dd if=/dev/zero of="$up_file" bs=262144 count=4 >/dev/null 2>&1 || true
	if [ ! -s "$up_file" ]; then
		rm -f "$up_file"
		printf '0'
		return 1
	fi

	# Fase 1: Warmup (~5s descartados para drenar PowerBoost; falha imediata se offline)
	warmup_start="$(_st_uptime_s)"
	_iter=0
	while [ "$_iter" -lt 12 ]; do
		_iter=$((_iter + 1))
		sent_sz=0
		_rc=0
		if command -v curl >/dev/null 2>&1; then
			sent_sz="$(ark_curl_tls -fsS -m 8 $curl_bind -X POST --data-binary @"$up_file" -o /dev/null -w '%{size_upload}' "https://speed.cloudflare.com/__up" 2>/dev/null)" || _rc=$?
			case "$sent_sz" in ''|*[!0-9]*) sent_sz=0 ;; esac
			if [ "$_rc" -eq 0 ]; then
				[ "$sent_sz" -gt 0 ] || sent_sz="$chunk_bytes"
			elif [ "$_rc" -ne 28 ]; then
				sent_sz=0
			fi
		elif command -v wget >/dev/null 2>&1; then
			if ark_wget_tls $bind_opt -T 8 -qO- --post-file="$up_file" "https://speed.cloudflare.com/__up" >/dev/null 2>&1; then
				sent_sz="$chunk_bytes"
			else
				_rc=$?
			fi
		fi
		if [ "$sent_sz" -le 0 ]; then
			break
		fi
		ok=1
		[ "$_rc" -eq 28 ] && break
		[ "$_rc" -ne 0 ] && break
		awk -v s="$warmup_start" -v n="$(_st_uptime_s)" 'BEGIN{exit !((n - s) >= 5.0)}' && break
	done
	if [ "$ok" != "1" ]; then
		rm -f "$up_file"
		printf '0'
		return 1
	fi

	# Fase 2: Janela sustentada (~9s pos-PowerBoost) com 2 fluxos paralelos
	_tmp_dir="${ARK_ROOT:-}/tmp/ark-st-ul-$$"
	mkdir -p "$_tmp_dir" 2>/dev/null || true
	meas_start="$(_st_uptime_s)"
	pids=""
	for i in 1 2; do
		(
			_acc=0
			_siter=0
			while [ "$_siter" -lt 20 ]; do
				_siter=$((_siter + 1))
				_rem="$(awk -v s="$meas_start" -v n="$(_st_uptime_s)" 'BEGIN{r=int(10-(n-s)); if(r<1) r=0; print r}')"
				[ "${_rem:-0}" -le 0 ] && break
				sent_sz=0
				_src=0
				if command -v curl >/dev/null 2>&1; then
					sent_sz="$(ark_curl_tls -fsS -m "$_rem" $curl_bind -X POST --data-binary @"$up_file" -o /dev/null -w '%{size_upload}' "https://speed.cloudflare.com/__up" 2>/dev/null)" || _src=$?
					case "$sent_sz" in ''|*[!0-9]*) sent_sz=0 ;; esac
					if [ "$_src" -eq 0 ]; then
						[ "$sent_sz" -gt 0 ] || sent_sz="$chunk_bytes"
					elif [ "$_src" -ne 28 ]; then
						sent_sz=0
					fi
				elif command -v wget >/dev/null 2>&1; then
					if ark_wget_tls $bind_opt -T "$_rem" -qO- --post-file="$up_file" "https://speed.cloudflare.com/__up" >/dev/null 2>&1; then
						sent_sz="$chunk_bytes"
					else
						_src=$?
					fi
				fi
				[ "$sent_sz" -le 0 ] && break
				_acc=$((_acc + sent_sz))
				[ "$_src" -eq 28 ] && break
				[ "$_src" -ne 0 ] && break
				awk -v s="$meas_start" -v n="$(_st_uptime_s)" 'BEGIN{exit !((n - s) >= 9.0)}' && break
			done
			printf '%s' "$_acc"
		) > "$_tmp_dir/u$i" &
		pids="$pids $!"
	done
	wait $pids 2>/dev/null || true
	end="$(_st_uptime_s)"
	total_bytes=0
	for f in "$_tmp_dir"/u*; do
		[ -f "$f" ] || continue
		b="$(tr -dc '0-9' < "$f" 2>/dev/null || echo 0)"
		[ -n "$b" ] && total_bytes=$((total_bytes + b))
	done
	rm -rf "$_tmp_dir" "$up_file" 2>/dev/null || true
	if [ "$total_bytes" -le 0 ]; then
		printf '0'
		return 1
	fi
	awk -v s="$meas_start" -v ws="$warmup_start" -v e="$end" -v bytes="$total_bytes" 'BEGIN{
		dt=e-s
		if (dt <= 0.001 && (e - ws) > 0.001) dt=e-ws
		if (dt < 0.2) dt=0.2
		mbps=(bytes * 8.0) / (dt * 1000000.0)
		if (mbps > 0) printf "%.2f", mbps
		else printf "0"
	}'
}

device_limits_json() {
	local first sec enabled down up lan_bypass dev_mac seen_macs=""
	[ -f /etc/config/equipe_devices ] || { printf '{}\n'; return 0; }
	first=1
	printf '{'
	for sec in $(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		enabled="$(uci -q get "equipe_devices.$sec.limit_enabled" || printf 0)"
		down="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
		up="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
		lan_bypass="$(uci -q get "equipe_devices.$sec.limit_lan_bypass" || printf 1)"
		[ "$lan_bypass" = 0 ] || [ "$lan_bypass" = false ] && lan_bypass=false || lan_bypass=true
		dev_mac="$(uci -q get "equipe_devices.$sec.mac" | tr 'a-f' 'A-F')"
		[ -n "$dev_mac" ] || continue
		case " $seen_macs " in *" $dev_mac "*) continue ;; esac
		seen_macs="$seen_macs $dev_mac"
		[ "$first" = 1 ] || printf ','
		first=0
		printf '"%s":{"enabled":%s,"down":%d,"up":%d,"lan_bypass":%s}' "$dev_mac" "$( [ "$enabled" = 1 ] && printf true || printf false )" "$down" "$up" "$lan_bypass"
	done
	printf '}\n'
}

_ark_lan_ipv6_gua_prefixes() {
	local lan_json="" out="" pfx=""
	[ -z "${ARK_ROOT:-}" ] || return 0
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		lan_json="$(ubus call network.interface.lan status 2>/dev/null || true)"
		if [ -n "$lan_json" ]; then
			out="$(printf '%s\n' "$lan_json" | jsonfilter -e '@["ipv6-prefix-assignment"][*].address' 2>/dev/null | while IFS= read -r addr; do
				[ -n "$addr" ] || continue
				case "$addr" in fe80:*|fc*|fd*|::1) continue ;; esac
				printf '%s/64\n' "$addr"
			done)"
		fi
	fi
	if [ -z "$out" ] && command -v ip >/dev/null 2>&1; then
		local lan_br
		lan_br="$(uci -q get network.lan.device 2>/dev/null || echo br-lan)"
		out="$(ip -6 addr show dev "${lan_br:-br-lan}" scope global 2>/dev/null | awk '/inet6 / { split($2, a, "/"); if (a[1] !~ /^(fe80|fc|fd)/ && a[2] ~ /^[0-9]+$/) print $2 }')"
	fi
	for pfx in $out; do
		printf '%s\n' "$pfx" | grep -Eq '^[0-9A-Fa-f:]+/[0-9]{1,3}$' && printf '%s\n' "$pfx"
	done | sort -u
}

# WIF-06: Unifica snapshot de Flow Offload com sqm.ark_offload_snapshot (AL-ARK-017),
# pausa Qualcomm ECM e aciona ark_sync_hybrid_flow_offload em fw4/fw3.
_ark_device_limits_sync_offload() {
	local has_rules="$1"
	local cur_fo cur_fo_hw saved_fo saved_fo_hw fo_user_dis sqm_any_on mwan_cnt mif
	local ecm_dir="${ARK_ROOT:-}/sys/kernel/debug/ecm" stop_f ecm_val opt
	if [ "$has_rules" = "1" ]; then
		cur_fo="$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)"
		cur_fo_hw="$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)"
		# Semeia sqm.ark_offload_snapshot (AL-ARK-017) se ainda nao existir para que SQM nunca sobrescreva com 0,0
		if [ "$(uci -q get sqm.ark_offload_snapshot 2>/dev/null || true)" != "state" ]; then
			if [ "$cur_fo" = "1" ] || [ "$cur_fo_hw" = "1" ] || [ -f "$ecm_dir/front_end_ipv4_stop" ] || [ -f "$ecm_dir/front_end_ipv6_stop" ]; then
				if command -v ark_sqm_save_offload_state >/dev/null 2>&1; then
					ark_sqm_save_offload_state >/dev/null 2>&1 || true
				else
					uci -q set sqm.ark_offload_snapshot=state 2>/dev/null || true
					uci -q set sqm.ark_offload_snapshot.enabled=0 2>/dev/null || true
					uci -q set "sqm.ark_offload_snapshot.saved_flow_offloading=${cur_fo:-__unset__}" 2>/dev/null || true
					uci -q set "sqm.ark_offload_snapshot.saved_flow_offloading_hw=${cur_fo_hw:-__unset__}" 2>/dev/null || true
					for opt in ipv4 ipv6; do
						stop_f="$ecm_dir/front_end_${opt}_stop"
						ecm_val="__unset__"
						[ -f "$stop_f" ] && read -r ecm_val < "$stop_f" 2>/dev/null || true
						uci -q set "sqm.ark_offload_snapshot.saved_ecm_${opt}=${ecm_val:-__unset__}" 2>/dev/null || true
					done
					uci -q set sqm.ark_offload_snapshot.ready=1 2>/dev/null || true
					uci commit sqm 2>/dev/null || true
				fi
			fi
		fi
		if [ "$cur_fo" = "1" ] || [ "$cur_fo_hw" = "1" ]; then
			if [ -z "$(uci -q get equipe_devices.ark_offload_snapshot.saved_flow_offloading 2>/dev/null)" ]; then
				uci -q set equipe_devices.ark_offload_snapshot=snapshot
				uci -q set "equipe_devices.ark_offload_snapshot.saved_flow_offloading=$cur_fo"
				uci -q set "equipe_devices.ark_offload_snapshot.saved_flow_offloading_hw=$cur_fo_hw"
				uci -q commit equipe_devices 2>/dev/null || true
			fi
			uci -q set firewall.@defaults[0].flow_offloading='0'
			uci -q set firewall.@defaults[0].flow_offloading_hw='0'
			uci commit firewall
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
			if [ -z "${ARK_ROOT:-}" ] && is_fw4 && command -v nft >/dev/null 2>&1; then
				nft delete flowtable inet fw4 ft 2>/dev/null || true
			fi
		else
			uci commit firewall
		fi
		# Pausa Qualcomm QSDK ECM para impedir bypass de limites em hardware
		for opt in ipv4 ipv6; do
			stop_f="$ecm_dir/front_end_${opt}_stop"
			[ -f "$stop_f" ] && printf '1\n' > "$stop_f" 2>/dev/null || true
		done
		[ -f "$ecm_dir/ecm_db/defunct_all" ] && printf '1\n' > "$ecm_dir/ecm_db/defunct_all" 2>/dev/null || true
	else
		saved_fo="$(uci -q get equipe_devices.ark_offload_snapshot.saved_flow_offloading 2>/dev/null || true)"
		saved_fo_hw="$(uci -q get equipe_devices.ark_offload_snapshot.saved_flow_offloading_hw 2>/dev/null || true)"
		if [ -n "$saved_fo" ]; then
			uci -q delete equipe_devices.ark_offload_snapshot 2>/dev/null || true
			uci -q commit equipe_devices 2>/dev/null || true
		fi
		sqm_any_on=0
		uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && sqm_any_on=1
		uci commit firewall
		if [ "$sqm_any_on" = "0" ] && ! ark_is_satellite_or_ap && ! ark_is_hub_mode; then
			if [ "$(uci -q get sqm.ark_offload_snapshot 2>/dev/null || true)" = "state" ] && command -v sync_sqm_flow_offload >/dev/null 2>&1; then
				sync_sqm_flow_offload >/dev/null 2>&1 || true
			elif [ -n "$saved_fo" ]; then
				local _dev_can_res=0
				if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
					ark_can_restore_fw4_offload && _dev_can_res=1
				else
					fo_user_dis="$(uci -q get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)"
					mwan_cnt=0
					for mif in $(uci -q show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
						[ "$(uci -q get "mwan3.$mif.enabled" 2>/dev/null)" = "1" ] && mwan_cnt=$((mwan_cnt + 1))
					done
					if [ "$fo_user_dis" != "1" ] && [ "$mwan_cnt" -lt 2 ] && { ! command -v ark_has_tunnel_wan >/dev/null 2>&1 || ! ark_has_tunnel_wan; }; then
						_dev_can_res=1
					fi
				fi
				if [ "$_dev_can_res" = "1" ]; then
					uci -q set "firewall.@defaults[0].flow_offloading=$saved_fo"
					[ -n "$saved_fo_hw" ] && uci -q set "firewall.@defaults[0].flow_offloading_hw=$saved_fo_hw"
					uci commit firewall
				fi
				if [ -d "$ecm_dir" ] && \
				   [ "$(uci -q get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)" != "1" ] && \
				   { ! command -v ark_has_tunnel_wan >/dev/null 2>&1 || ! ark_has_tunnel_wan; } && \
				   { ! command -v ark_einat_configured >/dev/null 2>&1 || ! ark_einat_configured; } && \
				   [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" != "ipv6_only" ] && \
				   [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" != "ipv6_clat" ]; then
					for opt in ipv4 ipv6; do
						stop_f="$ecm_dir/front_end_${opt}_stop"
						[ -f "$stop_f" ] && printf '0\n' > "$stop_f" 2>/dev/null || true
					done
				fi
			fi
		fi
		[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
	if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
	fi
	command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
}

_ark_apply_device_limits_fw3() {
	is_fw3 || return 0
	local ark_etc_dir apply_sh tmp_sh has_rules=0 has_hashlimit=0 idx=0
	local sec enabled down_mbps up_mbps dev_mac lan_bypass dev_ip hsec dev_ip6_list ip6_addr
	local down_kbps down_burst up_kbps up_burst down_pps down_pburst up_pps up_pburst
	local lan_v6_guas gua_pfx _ft _fch
	ark_etc_dir="${ARK_ROOT:-}/etc/ark"
	[ -f "${ARK_ROOT:-}/etc/config/equipe_devices" ] || [ -f /etc/config/equipe_devices ] || return 0
	mkdir -p "$ark_etc_dir"
	apply_sh="${ark_etc_dir}/apply_limits.sh"
	tmp_sh="${ARK_ROOT:-}/tmp/ark_apply_limits_fw3.sh.$$"
	lan_v6_guas="$(_ark_lan_ipv6_gua_prefixes)"

	if [ "${ARK_TEST_FW3_HASHLIMIT:-0}" = "1" ]; then
		has_hashlimit=1
	elif [ -z "${ARK_ROOT:-}" ] && command -v iptables >/dev/null 2>&1 && iptables -m hashlimit -h >/dev/null 2>&1; then
		has_hashlimit=1
	fi

	cat << 'EOF' > "$tmp_sh"
#!/bin/sh
# ARK Router - Per-Device Bandwidth Limits for fw3 (iptables/ip6tables)
[ -x /sbin/fw4 ] && exit 0
command -v iptables >/dev/null 2>&1 || exit 0
_ark_fw3_lim_clean() {
	local tool="$1" ch
	command -v "$tool" >/dev/null 2>&1 || return 0
	"$tool" -D FORWARD -j ARK_DEV_LIMITS 2>/dev/null || true
	"$tool" -F ARK_DEV_LIMITS 2>/dev/null || true
	"$tool" -X ARK_DEV_LIMITS 2>/dev/null || true
	for ch in $("$tool" -S 2>/dev/null | sed -n 's/^-N \(ARK_[DU]L_[0-9][0-9]*\)$/\1/p'); do
		"$tool" -F "$ch" 2>/dev/null || true
		"$tool" -X "$ch" 2>/dev/null || true
	done
}
_ark_fw3_lim_clean iptables
_ark_fw3_lim_clean ip6tables
iptables -N ARK_DEV_LIMITS 2>/dev/null || true
iptables -I FORWARD 1 -j ARK_DEV_LIMITS 2>/dev/null || true
if command -v ip6tables >/dev/null 2>&1; then
	ip6tables -N ARK_DEV_LIMITS 2>/dev/null || true
	ip6tables -I FORWARD 1 -j ARK_DEV_LIMITS 2>/dev/null || true
fi
EOF

	for sec in $(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		enabled="$(uci -q get "equipe_devices.$sec.limit_enabled" || printf 0)"
		[ "$enabled" = 1 ] || continue
		down_mbps="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
		up_mbps="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
		case "$down_mbps" in ''|*[!0-9]*) down_mbps=0 ;; esac
		case "$up_mbps" in ''|*[!0-9]*) up_mbps=0 ;; esac
		[ "$down_mbps" -gt 0 ] || [ "$up_mbps" -gt 0 ] || continue
		dev_mac="$(uci -q get "equipe_devices.$sec.mac" | tr 'A-F' 'a-f')"
		printf '%s' "$dev_mac" | grep -Eq '^[0-9a-f]{2}(:[0-9a-f]{2}){5}$' || continue
		lan_bypass="$(uci -q get "equipe_devices.$sec.limit_lan_bypass" || printf 1)"
		[ "$lan_bypass" = 0 ] || [ "$lan_bypass" = false ] && lan_bypass=0 || lan_bypass=1

		dev_ip=""
		for hsec in $(uci -q show dhcp 2>/dev/null | grep '=host$' | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get "dhcp.$hsec.mac" | tr 'A-F' 'a-f')" = "$dev_mac" ]; then
				dev_ip="$(uci -q get "dhcp.$hsec.ip")"
				break
			fi
		done
		if [ -z "$dev_ip" ] && [ -f "${ARK_ROOT:-}/tmp/dhcp.leases" ]; then
			dev_ip="$(awk -v m="$dev_mac" '$2==m {print $3; exit}' "${ARK_ROOT:-}/tmp/dhcp.leases")"
		elif [ -z "$dev_ip" ] && [ -f /tmp/dhcp.leases ]; then
			dev_ip="$(awk -v m="$dev_mac" '$2==m {print $3; exit}' /tmp/dhcp.leases)"
		fi
		if [ -z "$dev_ip" ] && [ -z "${ARK_ROOT:-}" ]; then
			dev_ip="$(ip neigh show 2>/dev/null | awk -v m="$dev_mac" '$5==m {print $1; exit}')"
		fi
		[ -z "$dev_ip" ] || valid_ipv4 "$dev_ip" || dev_ip=""
		dev_ip6_list=""
		if [ -z "${ARK_ROOT:-}" ]; then
			dev_ip6_list="$(ip -6 neigh show 2>/dev/null | awk -v m="$dev_mac" 'tolower($0) ~ m && $1 ~ /:/ && $1 !~ /^fe80:/ {print $1}')"
		fi

		idx=$((idx + 1))
		down_kbps=$((down_mbps * 125))
		# xt_hashlimit byte-mode on iptables 1.8.x requires burst >= 1s of rate
		down_burst=$((down_kbps + 4))
		[ "$down_burst" -lt 64 ] && down_burst=64
		up_kbps=$((up_mbps * 125))
		up_burst=$((up_kbps + 4))
		[ "$up_burst" -lt 64 ] && up_burst=64

		# Packet-rate fallback for kernels without xt_hashlimit (xt_limit ceiling is 10000/s on Linux 4.14/5.4)
		down_pps=$((down_mbps * 86))
		[ "$down_pps" -lt 10 ] && down_pps=10
		[ "$down_pps" -gt 10000 ] && down_pps=10000
		down_pburst=$((down_pps / 2))
		[ "$down_pburst" -lt 10 ] && down_pburst=10
		up_pps=$((up_mbps * 86))
		[ "$up_pps" -lt 10 ] && up_pps=10
		[ "$up_pps" -gt 10000 ] && up_pps=10000
		up_pburst=$((up_pps / 2))
		[ "$up_pburst" -lt 10 ] && up_pburst=10

		if [ "$down_mbps" -gt 0 ] && [ -n "$dev_ip" ]; then
			printf 'iptables -N ARK_DL_%d 2>/dev/null || true\n' "$idx" >> "$tmp_sh"
			if [ "$lan_bypass" = 1 ]; then
				printf 'iptables -A ARK_DL_%d -s 10.0.0.0/8 -j RETURN\n' "$idx" >> "$tmp_sh"
				printf 'iptables -A ARK_DL_%d -s 172.16.0.0/12 -j RETURN\n' "$idx" >> "$tmp_sh"
				printf 'iptables -A ARK_DL_%d -s 192.168.0.0/16 -j RETURN\n' "$idx" >> "$tmp_sh"
			fi
			if [ "$has_hashlimit" = 1 ]; then
				printf 'iptables -A ARK_DL_%d -m hashlimit --hashlimit-above %dkb/s --hashlimit-burst %dkb --hashlimit-mode dstip --hashlimit-name ark_dl_%d -j DROP\n' "$idx" "$down_kbps" "$down_burst" "$idx" >> "$tmp_sh"
			else
				printf 'iptables -A ARK_DL_%d -m limit --limit %d/s --limit-burst %d -j RETURN\n' "$idx" "$down_pps" "$down_pburst" >> "$tmp_sh"
				printf 'iptables -A ARK_DL_%d -j DROP\n' "$idx" >> "$tmp_sh"
			fi
			printf 'iptables -A ARK_DEV_LIMITS -d %s -j ARK_DL_%d\n' "$dev_ip" "$idx" >> "$tmp_sh"
			has_rules=1
		fi

		if [ "$down_mbps" -gt 0 ] && [ -n "$dev_ip6_list" ]; then
			printf 'if command -v ip6tables >/dev/null 2>&1; then\n' >> "$tmp_sh"
			printf '\tip6tables -N ARK_DL_%d 2>/dev/null || true\n' "$idx" >> "$tmp_sh"
			if [ "$lan_bypass" = 1 ]; then
				printf '\tip6tables -A ARK_DL_%d -s fe80::/10 -j RETURN\n' "$idx" >> "$tmp_sh"
				printf '\tip6tables -A ARK_DL_%d -s fc00::/7 -j RETURN\n' "$idx" >> "$tmp_sh"
				for gua_pfx in $lan_v6_guas; do
					printf '\tip6tables -A ARK_DL_%d -s %s -j RETURN\n' "$idx" "$gua_pfx" >> "$tmp_sh"
				done
			fi
			if [ "$has_hashlimit" = 1 ]; then
				printf '\tip6tables -A ARK_DL_%d -m hashlimit --hashlimit-above %dkb/s --hashlimit-burst %dkb --hashlimit-mode dstip --hashlimit-name ark_dl6_%d -j DROP\n' "$idx" "$down_kbps" "$down_burst" "$idx" >> "$tmp_sh"
			else
				printf '\tip6tables -A ARK_DL_%d -m limit --limit %d/s --limit-burst %d -j RETURN\n' "$idx" "$down_pps" "$down_pburst" >> "$tmp_sh"
				printf '\tip6tables -A ARK_DL_%d -j DROP\n' "$idx" >> "$tmp_sh"
			fi
			for ip6_addr in $dev_ip6_list; do
				valid_ipv6 "$ip6_addr" || continue
				printf '\tip6tables -A ARK_DEV_LIMITS -d %s -j ARK_DL_%d\n' "$ip6_addr" "$idx" >> "$tmp_sh"
			done
			printf 'fi\n' >> "$tmp_sh"
			has_rules=1
		fi

		if [ "$up_mbps" -gt 0 ]; then
			printf 'iptables -N ARK_UL_%d 2>/dev/null || true\n' "$idx" >> "$tmp_sh"
			if [ "$lan_bypass" = 1 ]; then
				printf 'iptables -A ARK_UL_%d -d 10.0.0.0/8 -j RETURN\n' "$idx" >> "$tmp_sh"
				printf 'iptables -A ARK_UL_%d -d 172.16.0.0/12 -j RETURN\n' "$idx" >> "$tmp_sh"
				printf 'iptables -A ARK_UL_%d -d 192.168.0.0/16 -j RETURN\n' "$idx" >> "$tmp_sh"
			fi
			if [ "$has_hashlimit" = 1 ]; then
				printf 'iptables -A ARK_UL_%d -m hashlimit --hashlimit-above %dkb/s --hashlimit-burst %dkb --hashlimit-mode srcip --hashlimit-name ark_ul_%d -j DROP\n' "$idx" "$up_kbps" "$up_burst" "$idx" >> "$tmp_sh"
			else
				printf 'iptables -A ARK_UL_%d -m limit --limit %d/s --limit-burst %d -j RETURN\n' "$idx" "$up_pps" "$up_pburst" >> "$tmp_sh"
				printf 'iptables -A ARK_UL_%d -j DROP\n' "$idx" >> "$tmp_sh"
			fi
			if [ -n "$dev_ip" ]; then
				printf 'iptables -A ARK_DEV_LIMITS -s %s -j ARK_UL_%d\n' "$dev_ip" "$idx" >> "$tmp_sh"
			else
				printf 'iptables -A ARK_DEV_LIMITS -m mac --mac-source %s -j ARK_UL_%d\n' "$dev_mac" "$idx" >> "$tmp_sh"
			fi
			printf 'if command -v ip6tables >/dev/null 2>&1; then\n' >> "$tmp_sh"
			printf '\tip6tables -N ARK_UL_%d 2>/dev/null || true\n' "$idx" >> "$tmp_sh"
			if [ "$lan_bypass" = 1 ]; then
				printf '\tip6tables -A ARK_UL_%d -d fe80::/10 -j RETURN\n' "$idx" >> "$tmp_sh"
				printf '\tip6tables -A ARK_UL_%d -d fc00::/7 -j RETURN\n' "$idx" >> "$tmp_sh"
				for gua_pfx in $lan_v6_guas; do
					printf '\tip6tables -A ARK_UL_%d -d %s -j RETURN\n' "$idx" "$gua_pfx" >> "$tmp_sh"
				done
			fi
			if [ "$has_hashlimit" = 1 ]; then
				printf '\tip6tables -A ARK_UL_%d -m hashlimit --hashlimit-above %dkb/s --hashlimit-burst %dkb --hashlimit-mode srcip --hashlimit-name ark_ul6_%d -j DROP\n' "$idx" "$up_kbps" "$up_burst" "$idx" >> "$tmp_sh"
			else
				printf '\tip6tables -A ARK_UL_%d -m limit --limit %d/s --limit-burst %d -j RETURN\n' "$idx" "$up_pps" "$up_pburst" >> "$tmp_sh"
				printf '\tip6tables -A ARK_UL_%d -j DROP\n' "$idx" >> "$tmp_sh"
			fi
			printf '\tip6tables -A ARK_DEV_LIMITS -m mac --mac-source %s -j ARK_UL_%d\n' "$dev_mac" "$idx" >> "$tmp_sh"
			printf 'fi\n' >> "$tmp_sh"
			has_rules=1
		fi
	done

	if [ "$has_rules" = 1 ]; then
		mv -f "$tmp_sh" "$apply_sh"
		chmod 0755 "$apply_sh"
		uci -q set firewall.ark_limits=include
		uci -q set firewall.ark_limits.type=script
		uci -q set "firewall.ark_limits.path=/etc/ark/apply_limits.sh"
		uci -q set firewall.ark_limits.reload='1'
		uci -q delete firewall.ark_limits.fw4_compatible 2>/dev/null || true
		_ark_device_limits_sync_offload 1
		[ -z "${ARK_ROOT:-}" ] && /bin/sh "$apply_sh" >/dev/null 2>&1 || true
	else
		rm -f "$tmp_sh" "$apply_sh" "${ark_etc_dir}/ark_device_limits.nft" 2>/dev/null || true
		if [ -z "${ARK_ROOT:-}" ] && is_fw3; then
			for _ft in iptables ip6tables; do
				command -v "$_ft" >/dev/null 2>&1 || continue
				"$_ft" -D FORWARD -j ARK_DEV_LIMITS 2>/dev/null || true
				"$_ft" -F ARK_DEV_LIMITS 2>/dev/null || true
				"$_ft" -X ARK_DEV_LIMITS 2>/dev/null || true
				for _fch in $($_ft -S 2>/dev/null | sed -n 's/^-N \(ARK_[DU]L_[0-9][0-9]*\)$/\1/p'); do
					"$_ft" -F "$_fch" 2>/dev/null || true
					"$_ft" -X "$_fch" 2>/dev/null || true
				done
			done
		fi
		uci -q delete firewall.ark_limits 2>/dev/null || true
		_ark_device_limits_sync_offload 0
	fi
	return 0
}

apply_device_bandwidth_limits() {
	if is_fw3; then
		_ark_apply_device_limits_fw3
		return $?
	fi
	local nft_file apply_sh tmp_nft has_rules sec enabled down_mbps up_mbps dev_mac lan_bypass dev_ip hsec
	local dev_ip6_list down_kbps down_burst up_kbps up_burst ip6_addr ark_etc_dir nft_bin
	local lan_v6_guas lan_v6_set gua_pfx idx=0 mark_hex pre_rules="" dev_chains="" fwd_rules=""
	ark_etc_dir="${ARK_ROOT:-}/etc/ark"
	[ -f "${ARK_ROOT:-}/etc/config/equipe_devices" ] || [ -f /etc/config/equipe_devices ] || return 0
	mkdir -p "$ark_etc_dir"
	nft_file="${ark_etc_dir}/ark_device_limits.nft"
	apply_sh="${ark_etc_dir}/apply_limits.sh"
	tmp_nft="${ARK_ROOT:-}/tmp/ark_device_limits.nft.$$"
	nft_bin="$(command -v nft 2>/dev/null || echo /usr/sbin/nft)"
	has_rules=0

	# Clean up any legacy file that might break fw4
	rm -f "${ARK_ROOT:-}/etc/nftables.d/ark_device_limits.nft" 2>/dev/null || true

	lan_v6_set="fe80::/10, fc00::/7"
	lan_v6_guas="$(_ark_lan_ipv6_gua_prefixes)"
	for gua_pfx in $lan_v6_guas; do
		lan_v6_set="${lan_v6_set}, ${gua_pfx}"
	done

	for sec in $(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		enabled="$(uci -q get "equipe_devices.$sec.limit_enabled" || printf 0)"
		[ "$enabled" = 1 ] || continue
		down_mbps="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
		up_mbps="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
		case "$down_mbps" in ''|*[!0-9]*) down_mbps=0 ;; esac
		case "$up_mbps" in ''|*[!0-9]*) up_mbps=0 ;; esac
		[ "$down_mbps" -gt 0 ] || [ "$up_mbps" -gt 0 ] || continue
		dev_mac="$(uci -q get "equipe_devices.$sec.mac" | tr 'A-F' 'a-f')"
		valid_mac_anycase "$dev_mac" || continue
		lan_bypass="$(uci -q get "equipe_devices.$sec.limit_lan_bypass" || printf 1)"
		[ "$lan_bypass" = 0 ] || [ "$lan_bypass" = false ] && lan_bypass=0 || lan_bypass=1

		dev_ip=""
		for hsec in $(uci -q show dhcp 2>/dev/null | grep '=host$' | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get "dhcp.$hsec.mac" | tr 'A-F' 'a-f')" = "$dev_mac" ]; then
				dev_ip="$(uci -q get "dhcp.$hsec.ip")"
				break
			fi
		done
		if [ -z "$dev_ip" ] && [ -f "${ARK_ROOT:-}/tmp/dhcp.leases" ]; then
			dev_ip="$(awk -v m="$dev_mac" '$2==m {print $3; exit}' "${ARK_ROOT:-}/tmp/dhcp.leases")"
		elif [ -z "$dev_ip" ] && [ -f /tmp/dhcp.leases ]; then
			dev_ip="$(awk -v m="$dev_mac" '$2==m {print $3; exit}' /tmp/dhcp.leases)"
		fi
		if [ -z "$dev_ip" ]; then
			dev_ip="$(ip neigh show 2>/dev/null | awk -v m="$dev_mac" '$5==m {print $1; exit}')"
		fi
		[ -z "$dev_ip" ] || valid_ipv4 "$dev_ip" || dev_ip=""

		dev_ip6_list="$(ip -6 neigh show 2>/dev/null | awk -v m="$dev_mac" 'tolower($0) ~ m && $1 ~ /:/ && $1 !~ /^fe80:/ {print $1}')"

		down_kbps=$((down_mbps * 125))
		down_burst=$((down_kbps / 4))
		[ "$down_burst" -lt 64 ] && down_burst=64

		up_kbps=$((up_mbps * 125))
		up_burst=$((up_kbps / 4))
		[ "$up_burst" -lt 64 ] && up_burst=64

		idx=$((idx + 1))
		[ "$idx" -le 254 ] || continue
		# WIF-23: ct mark bits 16-23 (0x00ff0000) nao colidem com DSCP (0x00ff) nem mwan3 (0x3f00);
		# chains dl_<idx>/ul_<idx> compartilham 1 unico bucket IPv4+IPv6+SLAAC e isentam LAN IPv6 GUA.
		mark_hex="$(printf '0x%08x' $((idx * 65536)))"
		pre_rules="${pre_rules}		iifname \"br-*\" ether saddr ${dev_mac} ct mark set (ct mark & 0xff00ffff) | ${mark_hex}
"
		if [ "$down_mbps" -gt 0 ]; then
			dev_chains="${dev_chains}	chain dl_${idx} {
"
			if [ "$lan_bypass" = 1 ]; then
				dev_chains="${dev_chains}		ip saddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } return
		ip6 saddr { ${lan_v6_set} } return
"
			fi
			dev_chains="${dev_chains}		limit rate over ${down_kbps} kbytes/second burst ${down_burst} kbytes drop
	}
"
			fwd_rules="${fwd_rules}		oifname \"br-*\" ct mark & 0x00ff0000 == ${mark_hex} jump dl_${idx}
"
			if [ -n "$dev_ip" ]; then
				fwd_rules="${fwd_rules}		ip daddr ${dev_ip} ct mark & 0x00ff0000 != ${mark_hex} jump dl_${idx}
"
			fi
			for ip6_addr in $dev_ip6_list; do
				valid_ipv6 "$ip6_addr" || continue
				fwd_rules="${fwd_rules}		ip6 daddr ${ip6_addr} ct mark & 0x00ff0000 != ${mark_hex} jump dl_${idx}
"
			done
			has_rules=1
		fi
		if [ "$up_mbps" -gt 0 ]; then
			dev_chains="${dev_chains}	chain ul_${idx} {
"
			if [ "$lan_bypass" = 1 ]; then
				dev_chains="${dev_chains}		ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } return
		ip6 daddr { ${lan_v6_set} } return
"
			fi
			dev_chains="${dev_chains}		limit rate over ${up_kbps} kbytes/second burst ${up_burst} kbytes drop
	}
"
			fwd_rules="${fwd_rules}		ether saddr ${dev_mac} jump ul_${idx}
"
			has_rules=1
		fi
	done

	{
		printf 'table inet ark_device_limits\ndelete table inet ark_device_limits\ntable inet ark_device_limits {\n'
		printf '\tchain prerouting_mark {\n\t\ttype filter hook prerouting priority mangle + 5; policy accept;\n'
		printf '%s' "$pre_rules"
		printf '\t}\n'
		printf '%s' "$dev_chains"
		printf '\tchain forward_limits {\n\t\ttype filter hook forward priority filter - 5; policy accept;\n'
		printf '%s' "$fwd_rules"
		printf '\t}\n}\n'
	} > "$tmp_nft"

	if [ "$has_rules" = 1 ]; then
		if [ -z "${ARK_ROOT:-}" ] && is_fw3; then
			rm -f "$tmp_nft"
			echo "Limites de banda por dispositivo via nftables indisponiveis em firewall3 (fw3)." >&2
			return 1
		fi
		if [ -x "$nft_bin" ] && ! "$nft_bin" -c -f "$tmp_nft" 2>/dev/null; then
			rm -f "$tmp_nft"
			echo "Erro de sintaxe nftables no arquivo de limites" >&2
			return 1
		fi
		mv -f "$tmp_nft" "$nft_file"
		cat << 'EOF' > "$apply_sh"
#!/bin/sh
[ -f /etc/ark/ark_device_limits.nft ] && /usr/sbin/nft -f /etc/ark/ark_device_limits.nft 2>/dev/null || true
EOF
		chmod +x "$apply_sh"
		"$nft_bin" delete table inet ark_device_limits 2>/dev/null || true
		"$nft_bin" -f "$nft_file" 2>/dev/null || true
		uci -q set firewall.ark_limits=include
		uci -q set firewall.ark_limits.type=script
		uci -q set "firewall.ark_limits.path=/etc/ark/apply_limits.sh"
		uci -q set firewall.ark_limits.fw4_compatible='1'
		uci -q set firewall.ark_limits.reload='1'
		_ark_device_limits_sync_offload 1
	else
		rm -f "$tmp_nft" "$nft_file" "$apply_sh" 2>/dev/null || true
		"$nft_bin" delete table inet ark_device_limits 2>/dev/null || true
		uci -q delete firewall.ark_limits 2>/dev/null || true
		_ark_device_limits_sync_offload 0
	fi
}

device_apply_parental() {
	local p_mac p_ip p_name p_mode p_block p_safe p_services p_suffix agh_active
	p_mac="$1"
	p_ip="$2"
	p_name="$3"
	p_mode="${4:-default}"
	p_block="${5:-0}"
	p_safe="${6:-0}"
	p_services="${7:-}"
	valid_mac_anycase "$p_mac" || return 1
	[ -z "$p_ip" ] || valid_ipv4 "$p_ip" || p_ip=""
	p_suffix="$(device_suffix "$p_mac")"

	local agh_yaml agh_updated=0
	agh_yaml="$(ark_adguard_config_path 2>/dev/null || printf '%s' "${ARK_ROOT:-}/etc/adguardhome/adguardhome.yaml")"
	agh_active=0
	if { [ -x /usr/bin/AdGuardHome ] || [ -n "${ARK_ROOT:-}" ]; } && [ "$(uci -q get equipe_perf.settings.adblock_cloud || echo 0)" != "1" ] && [ -f "$agh_yaml" ]; then
		agh_active=1
	fi

	if [ "$agh_active" = "1" ] && command -v python3 >/dev/null 2>&1; then
		(umask 077; cp -f "$agh_yaml" "${agh_yaml}.ark.bak" 2>/dev/null) || true
		if python3 -c "
import os, sys, re, tempfile

yaml_path = sys.argv[8] if len(sys.argv) > 8 else '/etc/adguardhome/adguardhome.yaml'
mac = sys.argv[1].strip()
ip = sys.argv[2].strip()
raw_name = sys.argv[3] or mac
name = re.sub(r'[\x00-\x1f\x7f]', ' ', raw_name).strip() or mac
mode = sys.argv[4]
p_block = (sys.argv[5] == '1')
s_safe = (sys.argv[6] == '1')
services = [s.strip() for s in sys.argv[7].split(',') if s.strip()]

if ip and not re.match(r'^(?:[0-9]{1,3}\.){3}[0-9]{1,3}$', ip):
    ip = ''
if mac and not re.match(r'^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$', mac):
    sys.exit(2)

def block_has_exact_ip(blk, target_ip):
    if not target_ip:
        return False
    return bool(re.search(r'(?m)^\s*-\s*[\"\']?' + re.escape(target_ip) + r'[\"\']?\s*$', blk))

def block_has_exact_mac(blk, target_mac_lc):
    if not target_mac_lc:
        return False
    return bool(re.search(r'(?m)^\s*-\s*[\"\']?' + re.escape(target_mac_lc) + r'[\"\']?\s*$', blk.lower()))

with open(yaml_path, 'r', encoding='utf-8') as f:
    content = f.read()

idx_p = content.find('  persistent:')
if idx_p == -1:
    sys.exit(1)

eol_p = content.find('\n', idx_p)
if eol_p == -1:
    eol_p = len(content)
idx_end = len(content)
pos = eol_p + 1
while pos < len(content):
    nl = content.find('\n', pos)
    line_end = len(content) if nl == -1 else nl
    line_txt = content[pos:line_end]
    if re.match(r'^[^\s#]|^  [^\s#-]', line_txt):
        idx_end = pos
        break
    if nl == -1:
        break
    pos = nl + 1

before = content[:idx_p] + '  persistent:'
after = content[idx_end:]
mid = content[eol_p:idx_end]

client_blocks = []
current = []
for line in mid.splitlines(True):
    if line.startswith('    - '):
        if current and any(c.strip() for c in current):
            client_blocks.append(''.join(current))
            current = []
    current.append(line)
if current and any(c.strip() for c in current):
    client_blocks.append(''.join(current))

filtered_blocks = []
mac_lc = mac.lower()
name_lc = name.lower()
for block in client_blocks:
    if (block_has_exact_mac(block, mac_lc)) or (block_has_exact_ip(block, ip)):
        continue
    filtered_blocks.append(block)

if mode in ('custom', 'bypass'):
    # WIF-13: nunca remover outro aparelho pelo nome; desambiguar nome duplicado com sufixo do MAC
    used_names = set()
    for blk in filtered_blocks:
        m_n = re.search(r'(?m)^\s*-\s*name:\s*[\"\']?(.*?)[\"\']?\s*$', blk)
        if m_n:
            used_names.add(m_n.group(1).strip().lower())
    if name_lc in used_names:
        mac_tag = mac_lc.replace(':', '')[-4:].upper()
        name = f'{name} [{mac_tag}]'
    ids_lines = ('        - \"' + ip + '\"\n') if ip else ''
    if mac:
        ids_lines += '        - \"' + mac_lc + '\"'

    name_escaped = name.replace('\\\\', '\\\\\\\\').replace('\"', '\\\\\"')

    if mode == 'bypass':
        new_client = f'''    - name: \"{name_escaped}\"
      ids:
{ids_lines}
      use_global_settings: false
      filtering_enabled: false
      parental_enabled: false
      safesearch_enabled: false
      safe_search:
        enabled: false
        bing: false
        duckduckgo: false
        ecosia: false
        google: false
        pixabay: false
        yandex: false
        youtube: false
      use_global_blocked_services: false
      blocked_services:
        schedule:
          time_zone: UTC
        ids: []'''
    else:
        clean_services = [re.sub(r'[^a-zA-Z0-9_.-]', '', s) for s in services if s]
        clean_services = [s for s in clean_services if s]
        if clean_services:
            s_lines = '\n'.join(['          - ' + s for s in clean_services])
            services_block = '      blocked_services:\n        schedule:\n          time_zone: UTC\n        ids:\n' + s_lines
        else:
            services_block = '      blocked_services:\n        schedule:\n          time_zone: UTC\n        ids: []'

        p_str = 'true' if p_block else 'false'
        s_str = 'true' if s_safe else 'false'

        new_client = f'''    - name: \"{name_escaped}\"
      ids:
{ids_lines}
      use_global_settings: false
      filtering_enabled: true
      parental_enabled: {p_str}
      safesearch_enabled: {s_str}
      safe_search:
        enabled: {s_str}
        bing: {s_str}
        duckduckgo: {s_str}
        ecosia: {s_str}
        google: {s_str}
        pixabay: {s_str}
        yandex: {s_str}
        youtube: {s_str}
      use_global_blocked_services: false
{services_block}'''

    filtered_blocks.append(new_client)

if filtered_blocks:
    new_mid = '\n' + '\n'.join([b.strip('\n') for b in filtered_blocks]) + '\n'
    new_content = before + new_mid + after
else:
    new_mid = ' []\n'
    new_content = before + new_mid + after

parent_dir = os.path.dirname(os.path.abspath(yaml_path))
fd, tmp_path = tempfile.mkstemp(prefix='.ark_agh_', dir=parent_dir)
try:
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as f:
        f.write(new_content)
    os.replace(tmp_path, yaml_path)
except Exception:
    try:
        os.unlink(tmp_path)
    except OSError:
        pass
    raise
" "$p_mac" "$p_ip" "$p_name" "$p_mode" "$p_block" "$p_safe" "$p_services" "$agh_yaml"; then
			agh_updated=1
		else
			[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
			agh_updated=0
		fi
		if command -v AdGuardHome >/dev/null 2>&1; then
			if ! AdGuardHome --check-config -c "$agh_yaml" >/dev/null 2>&1; then
				[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
				agh_updated=0
			else
				rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
			fi
		else
			rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
		fi
		[ -z "${ARK_ROOT:-}" ] && chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && chown adguardhome:adguardhome "$agh_yaml" 2>/dev/null || true
		chmod 600 "$agh_yaml" 2>/dev/null || true
		if [ -z "${ARK_ROOT:-}" ] && [ "$agh_updated" = "1" ] && pgrep -f 'AdGuardHome' >/dev/null 2>&1 && [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
			/etc/init.d/adguardhome restart >/dev/null 2>&1 || true
		fi
	elif [ "$agh_active" = "1" ] && command -v ucode >/dev/null 2>&1; then
		# Fallback nativo ucode (OpenWrt sem python3) para atualizar persistent clients no AdGuardHome
		(umask 077; cp -f "$agh_yaml" "${agh_yaml}.ark.bak" 2>/dev/null) || true
		if (umask 077; ucode -e '
			let fs = require("fs");
			let mac = trim(ARGV[0] || ""), ip = trim(ARGV[1] || ""), raw_name = ARGV[2] || mac, mode = ARGV[3] || "default";
			let name = trim(replace(raw_name, /[[:cntrl:]]/g, " ")) || mac;
			let p_block = (ARGV[4] == "1"), s_safe = (ARGV[5] == "1"), svcs_raw = ARGV[6] || "", ypath = ARGV[7];
			let content = fs.readfile(ypath);
			if (!content) exit(1);
			let idx_p = index(content, "  persistent:");
			if (idx_p < 0) exit(1);
			let rel_eol = index(substr(content, idx_p), "\n");
			let eol_p = (rel_eol >= 0) ? (idx_p + rel_eol) : length(content);
			let idx_end = length(content);
			let pos = eol_p;
			let first_l = true;
			for (let rl in split(substr(content, eol_p), "\n")) {
				if (first_l) { first_l = false; pos += length(rl) + 1; continue; }
				if (match(rl, /^[^ \t\r#]/) || match(rl, /^  [^ \t\r#-]/)) {
					idx_end = pos;
					break;
				}
				pos += length(rl) + 1;
			}
			let before = substr(content, 0, idx_p) + "  persistent:";
			let after = substr(content, idx_end);
			let mid = substr(content, eol_p, idx_end - eol_p);
			let lines = split(mid, "\n");
			let blocks = [], cur = [];
			for (let l in lines) {
				if (substr(l, 0, 6) == "    - ") {
					if (length(cur) > 0) { push(blocks, join("\n", cur)); cur = []; }
				}
				if (length(trim(l)) > 0 && (length(cur) > 0 || substr(l, 0, 6) == "    - ")) push(cur, l);
			}
			if (length(cur) > 0) push(blocks, join("\n", cur));
			function blk_has_id(b, target) {
				if (!target) return false;
				let tl = lc(target);
				for (let bl in split(b, "\n")) {
					let t = trim(bl);
					if (t == "- " + tl || t == "- \"" + tl + "\"" || t == "- \x27" + tl + "\x27") return true;
				}
				return false;
			}
			let mac_lc = lc(mac);
			let name_clean = lc(name);
			let kept = [];
			for (let b in blocks) {
				let bc = lc(b);
				if (blk_has_id(bc, mac_lc) || blk_has_id(bc, ip)) continue;
				push(kept, b);
			}
			if (mode == "custom" || mode == "bypass") {
				let dup_name = false;
				for (let kb in kept) {
					let kbc = lc(kb);
					if (name_clean && (index(kbc, "name: \"" + name_clean + "\"") >= 0 || index(kbc + "\n", "name: " + name_clean + "\n") >= 0)) { dup_name = true; break; }
				}
				if (dup_name) {
					let mtag = uc(substr(replace(mac_lc, /:/g, ""), -4));
					name = name + " [" + mtag + "]";
				}
				let ids = (ip ? ("        - \"" + ip + "\"\n") : "") + (mac ? ("        - \"" + mac_lc + "\"") : "");
				let ne = replace(replace(name, "\\", "\\\\"), "\"", "\\\"");
				let pb = (mode == "custom" && p_block) ? "true" : "false";
				let ss = (mode == "custom" && s_safe) ? "true" : "false";
				let filt = (mode == "bypass") ? "false" : "true";
				let s_ids = [];
				if (mode == "custom" && svcs_raw) {
					for (let s in split(svcs_raw, ",")) {
						s = replace(trim(s), /[^a-zA-Z0-9_.-]/g, "");
						if (s) push(s_ids, "          - " + s);
					}
				}
				let sblk = length(s_ids) > 0 ? ("      blocked_services:\n        schedule:\n          time_zone: UTC\n        ids:\n" + join("\n", s_ids)) : "      blocked_services:\n        schedule:\n          time_zone: UTC\n        ids: []";
				push(kept, "    - name: \"" + ne + "\"\n      ids:\n" + ids + "\n      use_global_settings: false\n      filtering_enabled: " + filt + "\n      parental_enabled: " + pb + "\n      safesearch_enabled: " + ss + "\n      safe_search:\n        enabled: " + ss + "\n        bing: " + ss + "\n        duckduckgo: " + ss + "\n        ecosia: " + ss + "\n        google: " + ss + "\n        pixabay: " + ss + "\n        yandex: " + ss + "\n        youtube: " + ss + "\n      use_global_blocked_services: false\n" + sblk);
			}
			let out = length(kept) > 0 ? (before + "\n" + join("\n", kept) + "\n" + after) : (before + " []\n" + after);
			fs.writefile(ypath, out);
		' "$p_mac" "$p_ip" "$p_name" "$p_mode" "$p_block" "$p_safe" "$p_services" "$agh_yaml" 2>/dev/null); then
			agh_updated=1
			if command -v AdGuardHome >/dev/null 2>&1 && ! AdGuardHome --check-config -c "$agh_yaml" >/dev/null 2>&1; then
				[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
				agh_updated=0
			else
				rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
			fi
		else
			[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
		fi
		[ -z "${ARK_ROOT:-}" ] && chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && chown adguardhome:adguardhome "$agh_yaml" 2>/dev/null || true
		chmod 600 "$agh_yaml" 2>/dev/null || true
		if [ -z "${ARK_ROOT:-}" ] && [ "$agh_updated" = "1" ] && pgrep -f 'AdGuardHome' >/dev/null 2>&1 && [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
			/etc/init.d/adguardhome restart >/dev/null 2>&1 || true
		fi
	fi

	# Se AdGuard nao conseguiu aplicar (sem python3/ucode ou falha), ativa fallback firewall DNS
	[ "$agh_active" = "1" ] && [ "$agh_updated" != "1" ] && agh_active=0

	has_custom_dns="$(uci -q get "equipe_devices.device_$(printf '%s' "$p_mac" | tr -d ':').custom_dns" || true)"
	if [ "$p_mode" = "bypass" ] || [ -n "$has_custom_dns" ]; then
		if [ -n "$(uci -q get "firewall.ark_par_$p_suffix" 2>/dev/null)" ]; then
			uci -q delete "firewall.ark_par_$p_suffix"
			uci commit firewall
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		fi
	elif [ "$p_mode" = "custom" ] && [ "$agh_active" != "1" ]; then
		if [ "$p_block" = "1" ] || [ "$p_safe" = "1" ]; then
			uci -q set "firewall.ark_par_$p_suffix=redirect"
			uci -q set "firewall.ark_par_$p_suffix.name=ARK-Parental-$p_mac"
			uci -q set "firewall.ark_par_$p_suffix.src=lan"
			uci -q set "firewall.ark_par_$p_suffix.proto=tcp udp"
			uci -q set "firewall.ark_par_$p_suffix.src_dport=53"
			uci -q set "firewall.ark_par_$p_suffix.dest_ip=94.140.14.15"
			uci -q set "firewall.ark_par_$p_suffix.dest_port=53"
			uci -q set "firewall.ark_par_$p_suffix.target=DNAT"
			if [ -n "$p_mac" ]; then
				uci -q set "firewall.ark_par_$p_suffix.src_mac=$p_mac"
				uci -q delete "firewall.ark_par_$p_suffix.src_ip" 2>/dev/null || true
			elif [ -n "$p_ip" ]; then
				uci -q set "firewall.ark_par_$p_suffix.src_ip=$p_ip"
			fi
			uci -q set "firewall.ark_par_$p_suffix.enabled=1"
		else
			uci -q delete "firewall.ark_par_$p_suffix"
		fi
		uci commit firewall
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	else
		if [ -n "$(uci -q get "firewall.ark_par_$p_suffix" 2>/dev/null)" ]; then
			uci -q delete "firewall.ark_par_$p_suffix"
			uci commit firewall
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		fi
	fi
}

# WIF-13 / P1-8c: Delega sincronia de bypass DNS-Intercept/DoT ao helper unificado (fw4 + fw3) em adblock.sh
_ark_sync_dns_intercept_bypass() {
	local _di_en="0" _di_pref _ab_en _fw_di
	if ! command -v _adblock_sync_dns_bypass >/dev/null 2>&1; then
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/adblock.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/adblock.sh"
	fi
	command -v _adblock_sync_dns_bypass >/dev/null 2>&1 || return 0
	_di_pref="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.dns_intercept 2>/dev/null || true)"
	_ab_en="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_enabled 2>/dev/null || true)"
	_fw_di="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get firewall.dns_intercept_udp.enabled 2>/dev/null || true)"
	case "$_di_pref" in
		0|false) _di_en="0" ;;
		*)
			if [ "$_fw_di" = "1" ] || { [ "$_di_pref" = "1" ] && [ "$_ab_en" != "0" ]; }; then
				_di_en="1"
			fi
			;;
	esac
	_adblock_sync_dns_bypass "$_di_en"
}

can_install_speedtest_flash() {
	local avail_kb total_kb needed_kb remaining_kb percent_free
	avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	total_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')"
	[ -n "$avail_kb" ] || avail_kb="$(df -k / 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$total_kb" ] || total_kb="$(df -k / 2>/dev/null | awk 'NR==2{print $2}')"
	needed_kb=5120
	if [ -n "$avail_kb" ] && [ -n "$total_kb" ] && [ "$total_kb" -gt 0 ]; then
		remaining_kb=$((avail_kb - needed_kb))
		if [ "$remaining_kb" -gt 10240 ]; then
			percent_free=$((remaining_kb * 100 / total_kb))
			[ "$percent_free" -ge 20 ] && return 0
		fi
	fi
	return 1
}

speedtest_storage_json() {
	local tmp_avail tmp_total overlay_avail min_kb weak recommended
	tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4}')"
	tmp_total="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $2}')"
	overlay_avail="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$tmp_avail" ] || tmp_avail=0
	[ -n "$tmp_total" ] || tmp_total=0
	[ -n "$overlay_avail" ] || overlay_avail=0
	min_kb="${ARK_SPEEDTEST_RAM_MIN_KB:-25600}"
	weak=false
	[ "$tmp_avail" -lt "$min_kb" ] && weak=true
	recommended=auto
	$weak && recommended=fast_manual
	printf '"storage":{"tmp_avail_kb":%s,"tmp_total_kb":%s,"overlay_avail_kb":%s,"need_ram_kb":%s,"weak_router":%s,"recommended":"%s"}' \
		"$tmp_avail" "$tmp_total" "$overlay_avail" "$min_kb" "$weak" "$recommended"
}

prepare_speedtest() {
	local tmp_avail min_kb pm stage version repo package_file
	command -v speedtest-go >/dev/null 2>&1 && return 0
	[ -x /tmp/ark-speedtest/speedtest-go ] && return 0
	tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4}')"; [ -n "$tmp_avail" ] || tmp_avail=0
	min_kb="${ARK_SPEEDTEST_RAM_MIN_KB:-25600}"
	[ "$tmp_avail" -ge "$min_kb" ] || { echo "RAM /tmp insuficiente para medidor automatico. Use Fast.com/manual." >&2; return 3; }
	if can_install_speedtest_flash; then
		[ -f "${ARK_LIB_DIR}/modules/ezsetup.sh" ] && . "${ARK_LIB_DIR}/modules/ezsetup.sh"
		pm="$(ark_package_manager)"
		if [ "$pm" = apk ]; then
			ark_run_limited 90 apk update >/dev/null 2>&1 && ark_run_limited 120 apk add speedtest-go >/dev/null 2>&1
			command -v speedtest-go >/dev/null 2>&1 && return 0
		elif [ "$pm" = opkg ]; then
			opkg update >/dev/null 2>&1 && opkg install speedtest-go >/dev/null 2>&1
			command -v speedtest-go >/dev/null 2>&1 && return 0
		fi
	fi
	if command -v apk >/dev/null 2>&1; then
		# OpenWrt keeps APK indexes in volatile storage. They disappear on reboot,
		# so refresh them before trying to fetch the temporary speed-test package.
		ark_run_limited 90 apk update || true
		stage=/tmp/ark-speedtest-download
		rm -rf "$stage" && mkdir -p "$stage/root" /tmp/ark-speedtest
		if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || command -v uclient-fetch >/dev/null 2>&1; then
			version="$(apk policy speedtest-go 2>/dev/null | awk '/^[[:space:]]+[0-9]/{gsub(/:$/, "", $1); print $1; exit}')"
			repo="$(apk policy speedtest-go 2>/dev/null | awk '/^[[:space:]]+https:\/\//{gsub(/^\[|\]$/, "", $1); sub(/\/packages\.adb$/, "", $1); print $1; exit}')"
			if [ -n "$version" ] && [ -n "$repo" ]; then
				ark_http_download_strict "$repo/speedtest-go-$version.apk" "$stage/speedtest-go-$version.apk" 45 >/dev/null 2>&1 || rm -rf "$stage"
			else
				ark_run_limited 120 apk fetch --output "$stage" speedtest-go >/dev/null 2>&1 || rm -rf "$stage"
			fi
		else
			ark_run_limited 120 apk fetch --output "$stage" speedtest-go >/dev/null 2>&1 || rm -rf "$stage"
		fi
		set -- "$stage"/*.apk; package_file="$1"
		if [ -f "$package_file" ]; then
			apk --allow-untrusted extract --destination "$stage/root" "$package_file" >/dev/null 2>&1 || true
			if [ -x "$stage/root/usr/bin/speedtest-go" ]; then
				cp "$stage/root/usr/bin/speedtest-go" /tmp/ark-speedtest/speedtest-go && chmod 755 /tmp/ark-speedtest/speedtest-go || true
			fi
		fi
		rm -rf "$stage"
	fi
	[ -x /tmp/ark-speedtest/speedtest-go ] && return 0
	command -v speedtest-go >/dev/null 2>&1 && return 0
	if command -v wget >/dev/null 2>&1 || command -v curl >/dev/null 2>&1; then
		# Fallback nativo Fast.com / Cloudflare disponível
		return 0
	fi
	return 1
}

satellite_sync_master_leases_if_needed() {
	local role net_mode dhcp_off gw leases_path now mtime diff tmp_file tmp_clean cluster_tok auth_hdr ca_f
	role="$(uci -q get equipe_dashboard.general.role || true)"
	net_mode="$(uci -q get equipe_dashboard.main.network_mode || true)"
	dhcp_off="$(uci -q get dhcp.lan.ignore || true)"

	# Only in secondary / AP / HUB mode
	if [ "$role" != "secondary" ] && [ "$role" != "satellite" ] && [ "$role" != "hub" ] && [ "$net_mode" != "ap" ] && [ "$net_mode" != "hub" ] && [ "$dhcp_off" != "1" ]; then
		return 0
	fi

	gw="$(uci -q get equipe_dashboard.mesh.master_ip || uci -q get equipe_dashboard.general.master_ip || uci -q get network.lan.gateway || true)"
	[ -n "$gw" ] || gw="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via") print $(i+1)}' | head -n 1)"
	[ -n "$gw" ] || gw="192.168.73.1"
	valid_ipv4 "$gw" || return 0

	leases_path="${ARK_ROOT:-}/tmp/dhcp.leases"
	# Throttle / Cache: 15 seconds
	now="$(date +%s)"
	mtime=0
	if [ -f "$leases_path" ]; then
		mtime="$(date -r "$leases_path" +%s 2>/dev/null || stat -c %Y "$leases_path" 2>/dev/null || echo 0)"
	fi
	diff=$((now - mtime))
	if [ "$diff" -lt 15 ] && [ -s "$leases_path" ]; then
		return 0
	fi

	tmp_file="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/dhcp.leases.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/dhcp.leases.tmp.$$")"
	tmp_clean="${tmp_file}.clean"
	cluster_tok="$(uci -q get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)"
	auth_hdr=""
	[ -n "$cluster_tok" ] && auth_hdr="Authorization: Bearer ${cluster_tok}"

	ca_f="${ARK_ROOT:-}/etc/ark-router/cluster-master.crt"
	[ -s "$ca_f" ] || ca_f="${ARK_ROOT:-}/etc/ark-router/ark-router-ca.crt"

	if command -v uclient-fetch >/dev/null 2>&1; then
		if [ -n "$auth_hdr" ]; then
			if [ -s "$ca_f" ]; then
				ark_uclient_tls --ca-certificate="$ca_f" -q -T 2 --header="${auth_hdr}" -O "$tmp_file" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
					uclient-fetch -q -T 2 --header="${auth_hdr}" -O "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
			else
				ark_uclient_tls -q -T 2 --header="${auth_hdr}" -O "$tmp_file" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
					uclient-fetch -q -T 2 --header="${auth_hdr}" -O "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
			fi
		else
			ark_uclient_tls -q -T 2 -O "$tmp_file" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
				uclient-fetch -q -T 2 -O "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
		fi
	elif command -v wget >/dev/null 2>&1; then
		if [ -n "$auth_hdr" ]; then
			if [ -s "$ca_f" ]; then
				ark_wget_tls --ca-certificate="$ca_f" -qO "$tmp_file" -T 2 --header="${auth_hdr}" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
					wget -qO "$tmp_file" -T 2 --header="${auth_hdr}" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
			else
				ark_wget_tls -qO "$tmp_file" -T 2 --header="${auth_hdr}" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
					wget -qO "$tmp_file" -T 2 --header="${auth_hdr}" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
			fi
		else
			ark_wget_tls -qO "$tmp_file" -T 2 "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
				wget -qO "$tmp_file" -T 2 "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
		fi
	elif command -v curl >/dev/null 2>&1; then
		if [ -n "$auth_hdr" ]; then
			if [ -s "$ca_f" ]; then
				ark_curl_tls --cacert "$ca_f" -fsS -m 2 -H "${auth_hdr}" -o "$tmp_file" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
					curl -fsS -m 2 -H "${auth_hdr}" -o "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
			else
				ark_curl_tls -fsS -m 2 -H "${auth_hdr}" -o "$tmp_file" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
					curl -fsS -m 2 -H "${auth_hdr}" -o "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
			fi
		else
			ark_curl_tls -fsS -m 2 -o "$tmp_file" "https://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || \
				curl -fsS -m 2 -o "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
		fi
	fi

	if [ -s "$tmp_file" ]; then
		awk 'NF >= 4 && $1 ~ /^[0-9]+$/ && $2 ~ /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/ && $3 ~ /^[0-9A-Fa-f.:]+$/ { print $1, tolower($2), $3, $4, ($5 ? $5 : "*") }' "$tmp_file" > "$tmp_clean" 2>/dev/null || true
		rm -f "$tmp_file"
		if [ -s "$tmp_clean" ]; then
			mv -f "$tmp_clean" "$leases_path"
			chmod 644 "$leases_path"
		else
			rm -f "$tmp_clean"
		fi
	else
		rm -f "$tmp_file" "$tmp_clean"
	fi
}

get_device_fingerprints_raw() {
	local f
	satellite_sync_master_leases_if_needed

	local leases_path="${ARK_ROOT:-}/tmp/dhcp.leases"
	[ -f "$leases_path" ] || [ -n "${ARK_ROOT:-}" ] || leases_path="/tmp/dhcp.leases"
	local fp_dir="${ARK_ROOT:-}/tmp/ark_fp"
	mkdir -p "$fp_dir" 2>/dev/null
	if [ -f "$leases_path" ]; then
		while read -r l_ts l_mac l_ip l_name l_clid; do
			valid_mac_anycase "$l_mac" || continue
			# WIF-09: normalizar MAC em MAIUSCULAS para casar com device-stations e devices.js
			l_mac="$(printf '%s' "$l_mac" | tr 'a-f' 'A-F')"
			case "$l_ts" in ''|*[!0-9]*) l_ts=0 ;; esac
			local fp_file="$fp_dir/$l_mac"
			if [ ! -e "$fp_file" ] && [ ! -L "$fp_file" ] && [ -n "$l_name" ] && [ "$l_name" != "*" ]; then
				printf 'mac=%s\nip=%s\nhostname=%s\nts=%s\n' "$l_mac" "$l_ip" "$l_name" "$l_ts" > "$fp_file" 2>/dev/null || true
			fi
		done < "$leases_path"
	fi
	local first=1 seen_fp_macs=" "
	printf '{'
	for f in "$fp_dir"/*; do
		[ -f "$f" ] && [ ! -L "$f" ] || continue
		local fmac="" fip="" fhost="" fvc="" fopt55="" fts=""
		while IFS='=' read -r key val; do
			case "$key" in
				mac) fmac="$val" ;;
				ip) fip="$val" ;;
				hostname) fhost="$val" ;;
				vendor_class) fvc="$val" ;;
				opt55) fopt55="$val" ;;
				ts) fts="$val" ;;
			esac
		done < "$f"
		[ -n "$fmac" ] || fmac="$(basename "$f")"
		valid_mac_anycase "$fmac" || continue
		fmac="$(printf '%s' "$fmac" | tr 'a-f' 'A-F')"
		case "$seen_fp_macs" in *" $fmac "*) continue ;; esac
		seen_fp_macs="${seen_fp_macs}${fmac} "
		case "$fts" in ''|*[!0-9]*) fts=0 ;; esac
		[ "$first" = 1 ] && first=0 || printf ','
		printf '"%s":{"ip":"%s","hostname":"%s","vendor_class":"%s","opt55":"%s","ts":%s}' \
			"$(json_escape "$fmac")" \
			"$(json_escape "$fip")" \
			"$(json_escape "$fhost")" \
			"$(json_escape "$fvc")" \
			"$(json_escape "$fopt55")" \
			"$fts"
	done
	printf '}\n'
}

get_device_fingerprints() {
	local fp_cache="${ARK_ROOT}/tmp/ark-fp-cache.json"
	local fp_ts="${ARK_ROOT}/tmp/ark-fp-cache.ts"
	local now cache_time

	now="$(date +%s 2>/dev/null || echo 0)"
	if [ -s "$fp_cache" ] && [ -f "$fp_ts" ]; then
		cache_time="$(head -n 1 "$fp_ts" 2>/dev/null || echo 0)"
		case "$cache_time" in ''|*[!0-9]*) cache_time=0 ;; esac
		if [ "$now" -gt 0 ] && [ "$cache_time" -gt 0 ] && [ "$now" -ge "$cache_time" ] && [ $((now - cache_time)) -lt 120 ]; then
			cat "$fp_cache"
			return 0
		fi
	fi

	if ! get_device_fingerprints_raw > "$fp_cache.$$.tmp"; then
		rm -f "$fp_cache.$$.tmp"
		return 1
	fi
	mv "$fp_cache.$$.tmp" "$fp_cache" || return 1
	printf '%s\n' "$now" > "$fp_ts.$$.tmp"
	mv "$fp_ts.$$.tmp" "$fp_ts"
	cat "$fp_cache"
}

setup_dhcp_fingerprint_hook() {
	local hook_script="/usr/lib/ark/dhcp_fingerprint.sh"
	local hook_file="${ARK_LIB_DIR:-${ARK_ROOT:-}/usr/lib/ark}/dhcp_fingerprint.sh"
	local fp_dir="${ARK_ROOT:-}/tmp/ark_fp"
	local cur_script saved_prev
	[ -f "$hook_file" ] || [ -f "${ARK_ROOT:-}${hook_script}" ] || [ -f "$hook_script" ] || return 1
	[ -f "$hook_file" ] && chmod 755 "$hook_file" 2>/dev/null || true
	mkdir -p "$fp_dir" 2>/dev/null || true
	if [ -z "${ARK_ROOT:-}" ] && id dnsmasq >/dev/null 2>&1; then
		chown dnsmasq:dnsmasq "$fp_dir" 2>/dev/null || true
	fi

	cur_script="$(uci -q get dhcp.@dnsmasq[0].dhcpscript || true)"
	if [ "$cur_script" != "$hook_script" ]; then
		saved_prev="$(uci -q get equipe_dashboard.main.saved_dhcpscript || true)"
		if [ -z "$saved_prev" ]; then
			uci -q set equipe_dashboard.main=dashboard
			if [ -n "$cur_script" ]; then
				uci -q set "equipe_dashboard.main.saved_dhcpscript=$cur_script"
			else
				uci -q set "equipe_dashboard.main.saved_dhcpscript=__unset__"
			fi
			uci commit equipe_dashboard 2>/dev/null || true
		fi
		uci -q set "dhcp.@dnsmasq[0].dhcpscript=$hook_script"
		uci commit dhcp
		/etc/init.d/dnsmasq restart >/dev/null 2>&1 || /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
		printf '{"ok":true,"updated":true}\n'
		return 0
	fi
	printf '{"ok":true,"updated":false}\n'
	return 0
}

handle_devices() {
	case "$1" in
	device-fingerprints)
		get_device_fingerprints
		;;
	device-sync-master-leases|satellite-sync-leases|wifi-mesh-satellite-sync-leases)
		satellite_sync_master_leases_if_needed
		printf '{"ok":true,"count":%s}\n' "$(wc -l < /tmp/dhcp.leases 2>/dev/null || echo 0)"
		;;
	device-fingerprint-setup|device-fingerprints-setup|setup-fingerprint-hook|setup-dhcp-fingerprint)
		setup_dhcp_fingerprint_hook
		;;
	speedtest-start)
		# WAN-26: aceitar wan, wan2..wanN, wwan* (qualquer WAN valida)
		case "$2" in
			wan) network=wan; sqm_section=wan1 ;;
			wan[0-9]*|wwan*)
				printf '%s' "$2" | grep -Eq '^(wan[0-9]{1,2}|wwan[0-9a-z_]*)$' || { echo 'WAN invalida' >&2; exit 2; }
				network="$2"
				if command -v sqm_section_for_network >/dev/null 2>&1; then
					sqm_section="$(sqm_section_for_network "$2" 2>/dev/null || printf '%s' "$2")"
				else
					sqm_section="$2"
				fi
				;;
			*) echo 'WAN invalida' >&2; exit 2 ;;
		esac
		selected_wan="$2"
		st_root="${ARK_ROOT:-}"
		[ -f "${ARK_LIB_DIR}/modules/ezsetup.sh" ] && . "${ARK_LIB_DIR}/modules/ezsetup.sh"
		if [ "$(uci -q get equipe_dashboard.speedtest.user_disabled 2>/dev/null)" = "1" ] || \
		   [ "$(uci -q get equipe_dashboard.speedtest.user_removed 2>/dev/null)" = "1" ] || \
		   { ! feature_active speedtest && ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; }; then
			echo 'Medidor indisponivel' >&2; exit 3
		fi
		mkdir -p "${st_root}/tmp" 2>/dev/null || true
		status="${st_root}/tmp/ark-speedtest-$2.status"
		result="${st_root}/tmp/ark-speedtest-$2.json"
		log="${st_root}/tmp/ark-speedtest-$2.log"
		pid_file="${st_root}/tmp/ark-speedtest-$2.pid"
		if grep -q 'running' "$status" 2>/dev/null; then
			st_prev_pid="$(cat "$pid_file" 2>/dev/null || true)"
			case "$st_prev_pid" in
				''|*[!0-9]*) ;;
				*)
					if kill -0 "$st_prev_pid" 2>/dev/null; then
						echo running; exit 0
					fi
					;;
			esac
		fi
		ifstatus_json="$(ubus call "network.interface.$network" status 2>/dev/null)"
		source_ip="$(printf '%s\n' "$ifstatus_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
		device="$(printf '%s\n' "$ifstatus_json" | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
		[ -n "$device" ] || device="$(printf '%s\n' "$ifstatus_json" | jsonfilter -e '@.device' 2>/dev/null || true)"
		# P1-4: Permitir WAN IPv6-only e DS-Lite (buscar endereco IPv6/tunel em $network ou companion wan6/tunlink)
		if [ -z "$source_ip" ]; then
			source_ip="$(printf '%s\n' "$ifstatus_json" | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
		fi
		if [ -z "$source_ip" ]; then
			local _st_v6_cand _st_tunlink _st_v6_json _st_v6_cands
			_st_tunlink="$(uci -q get "network.$network.tunlink" 2>/dev/null || true)"
			# WAN-14: somente incluir wan6/wan_6 quando medindo wan principal (nunca contaminar wan2/wan3 com IPv6 da wan1!)
			if [ "$network" = "wan" ]; then
				_st_v6_cands="$_st_tunlink ${network}6 ${network}_6 wan6 wan_6"
			else
				_st_v6_cands="$_st_tunlink ${network}6 ${network}_6"
			fi
			for _st_v6_cand in $_st_v6_cands; do
				[ -n "$_st_v6_cand" ] || continue
				_st_v6_json="$(ubus call "network.interface.$_st_v6_cand" status 2>/dev/null || true)"
				[ -n "$_st_v6_json" ] || continue
				source_ip="$(printf '%s\n' "$_st_v6_json" | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
				[ -n "$source_ip" ] || source_ip="$(printf '%s\n' "$_st_v6_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
				if [ -n "$source_ip" ]; then
					[ -n "$device" ] || device="$(printf '%s\n' "$_st_v6_json" | jsonfilter -e '@.l3_device' 2>/dev/null || printf '%s\n' "$_st_v6_json" | jsonfilter -e '@.device' 2>/dev/null || true)"
					break
				fi
			done
		fi
		if [ -z "$source_ip" ]; then
			local _st_up=""
			_st_up="$(printf '%s\n' "$ifstatus_json" | jsonfilter -e '@.up' 2>/dev/null || true)"
			case "$device" in
				ds-*|map-*|464-*)
					[ "$_st_up" = "true" ] && source_ip="$device"
					;;
			esac
		fi
		[ -n "$source_ip" ] || { echo 'A interface nao possui conectividade IPv4 ou IPv6 ativa' >&2; exit 3; }
		if [ -n "$device" ] && [ -r "${st_root}/sys/class/net/$device/carrier" ]; then
			[ "$(cat "${st_root}/sys/class/net/$device/carrier" 2>/dev/null)" = 1 ] || { echo 'A interface esta sem link fisico' >&2; exit 3; }
		fi
		echo 'running|5|Preparando teste' >"$status"; rm -f "$result" "$pid_file"
		(
			export ARK_MUTATION_LOCK_HELD=0
			export ARK_MUTATION_LOCK_PID=""
			_ark_has_mut_lock=0
			_st_pid=""
			if command -v ark_current_pid >/dev/null 2>&1; then
				ark_current_pid _st_pid
			else
				_st_pid="$$"
			fi
			printf '%s\n' "$_st_pid" > "$pid_file"
			bin="$(command -v speedtest-go 2>/dev/null || true)"
			[ -x "$bin" ] || bin="${st_root}/usr/bin/speedtest-go"
			[ -x "$bin" ] || bin="${st_root}/tmp/ark-speedtest/speedtest-go"
			saved_sqm_en="$(uci -q get "sqm.$sqm_section.enabled" 2>/dev/null || echo 0)"
			_st_finished=0
			restore_sqm() {
				local _got_lock=0
				trap - EXIT INT TERM
				if [ "$saved_sqm_en" = "1" ] && \
				   [ "$(uci -q get equipe_dashboard.sqm.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
				   [ "$(uci -q get equipe_dashboard.sqm.user_removed 2>/dev/null || echo 0)" != "1" ] && \
				   [ "$(uci -q get "sqm.$sqm_section.enabled" 2>/dev/null || echo 0)" = "1" ]; then
					if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "speedtest-restore-sqm" >/dev/null 2>&1; then
						_ark_has_mut_lock=1
						_got_lock=1
					fi
					if [ "$(uci -q get equipe_dashboard.sqm.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
					   [ "$(uci -q get equipe_dashboard.sqm.user_removed 2>/dev/null || echo 0)" != "1" ] && \
					   [ "$(uci -q get "sqm.$sqm_section.enabled" 2>/dev/null || echo 0)" = "1" ]; then
						[ -x "${st_root}/etc/init.d/sqm" ] && { "${st_root}/etc/init.d/sqm" start >/dev/null 2>&1 || "${st_root}/etc/init.d/sqm" restart >/dev/null 2>&1 || true; }
						command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
						command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
					fi
					if [ "$_got_lock" = "1" ] && command -v ark_release_mutation_lock >/dev/null 2>&1; then
						ark_release_mutation_lock
					fi
				fi
				rm -f "$pid_file" 2>/dev/null || true
				if [ "${_st_finished:-0}" != "1" ]; then
					printf 'error\n' >"$status"
				fi
			}
			_st_on_signal() {
				_st_finished=0
				restore_sqm
				exit 143
			}
			trap restore_sqm EXIT
			trap _st_on_signal INT TERM
			echo 'running|10|Pausando SQM' >"$status"
			if [ "$saved_sqm_en" = "1" ] && [ -x "${st_root}/etc/init.d/sqm" ]; then
				"${st_root}/etc/init.d/sqm" stop >/dev/null 2>&1 || true
				[ -z "$st_root" ] && sleep 2
			fi
			ok=0; uploads=''; download=0; latency=0; run=1; upload_failed=0; upload_error=""
			local st_is_ipv4=0
			printf '%s' "$source_ip" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' && st_is_ipv4=1
			if [ -x "$bin" ] && [ "$st_is_ipv4" = "1" ]; then
				while [ "$run" -le 3 ]; do
					file="${st_root}/tmp/ark-speedtest-$selected_wan-run$run.json"
					if [ "$run" = 1 ]; then
						echo 'running|25|Medindo download e upload' >"$status"
						ark_run_limited 45 "$bin" --json --multi --thread 8 --source "$source_ip" >"$file" 2>>"$log"
						run_rc=$?
					else
						[ "$run" = 2 ] && echo 'running|55|Medindo upload 2/3' >"$status" || echo 'running|75|Medindo upload 3/3' >"$status"
						ark_run_limited 35 "$bin" --json --no-download --multi --thread 8 --source "$source_ip" >"$file" 2>>"$log"
						run_rc=$?
					fi
					if [ "$run_rc" -eq 0 ]; then
						u="$(jsonfilter -i "$file" -e '@.servers[0].ul_speed' 2>/dev/null)"; d="$(jsonfilter -i "$file" -e '@.servers[0].dl_speed' 2>/dev/null)"; l="$(jsonfilter -i "$file" -e '@.servers[0].latency' 2>/dev/null)"
						case "$u" in ''|*[!0-9.]*) ;; *) uploads="$uploads $u"; ok=$((ok+1));; esac
						[ "$run" = 1 ] && download="${d:-0}" && latency="${l:-0}"
					fi
					rm -f "$file" 2>/dev/null || true
					run=$((run+1))
				done
			fi
			if [ "$ok" -lt 2 ] || ! awk -v v="$download" 'BEGIN{exit !((v + 0) > 0)}'; then
				echo 'running|40|Medindo download sustentado (pos-PowerBoost)' >"$status"
				fallback_mbps="$(speedtest_download_fallback_mbps "$source_ip")"
				dl_ok=0
				if awk -v v="$fallback_mbps" 'BEGIN{exit !((v + 0) > 0)}'; then
					download="$(awk -v v="$fallback_mbps" 'BEGIN{printf "%.2f", v*1000000/8}')"
					echo "download_fallback_mbps=$fallback_mbps" >>"$log"
					dl_ok=1
				else
					echo "download_fallback_failed" >>"$log"
					download=0
				fi
				echo 'running|70|Medindo upload sustentado (pos-PowerBoost)' >"$status"
				up_mbps="$(speedtest_upload_fallback_mbps "$source_ip")"
				ul_ok=0
				if awk -v v="$up_mbps" 'BEGIN{exit !((v + 0) > 0)}'; then
					echo "upload_fallback_mbps=$up_mbps" >>"$log"
					ul_ok=1
				else
					echo "upload_fallback_failed" >>"$log"
					up_mbps=0
				fi
				# L5A-P0-310 + P1-4: Zero Falso Positivo — nunca inventar estimativa u = down * 0.35 se upload falhar
				if [ "$dl_ok" = "0" ] && [ "$ul_ok" = "0" ]; then
					ok=0
				else
					if [ "$ul_ok" = "0" ]; then
						up_mbps=0
						upload_failed=1
						upload_error="Falha ao medir velocidade de upload"
						echo "upload_fallback_zero_no_estimate=1" >>"$log"
					fi
					u_bytes="$(awk -v v="$up_mbps" 'BEGIN{printf "%.2f", v*1000000/8}')"
					uploads="$u_bytes $u_bytes $u_bytes"
					if [ -z "$latency" ] || [ "$latency" = "0" ]; then
						rtt_ms="$(ping -c 1 -W 2 1.1.1.1 2>/dev/null | sed -n 's/.*time=\([0-9.]*\).*/\1/p' | head -n 1)"
						if [ -z "$rtt_ms" ]; then
							rtt_ms="$(ping -6 -c 1 -W 2 2606:4700:4700::1111 2>/dev/null | sed -n 's/.*time=\([0-9.]*\).*/\1/p' | head -n 1)"
						fi
						if [ -z "$rtt_ms" ] && command -v ping6 >/dev/null 2>&1; then
							rtt_ms="$(ping6 -c 1 -W 2 2606:4700:4700::1111 2>/dev/null | sed -n 's/.*time=\([0-9.]*\).*/\1/p' | head -n 1)"
						fi
						case "$rtt_ms" in
							''|*[!0-9.]*) latency="0" ;;
							*) latency="$(awk -v m="$rtt_ms" 'BEGIN{printf "%.0f", m*1000000}')" ;;
						esac
					fi
					ok=2
				fi
			fi
			if [ "$ok" -lt 2 ]; then
				_st_finished=0
				printf 'error\n' >"$status"
				restore_sqm
				exit 1
			fi
			echo 'running|90|Calculando médias' >"$status"
			set -f
			set -- $uploads; u1="$1"; u2="$2"; u3="${3:-$2}"
			metrics="$(awk -v d="$download" -v l="$latency" -v a="$u1" -v b="$u2" -v c="$u3" 'BEGIN{m=a;if(b<m)m=b;if(c<m)m=c;printf "%.2f %.2f %.2f %.2f %.2f %d %d %d",d*8/1000000,a*8/1000000,b*8/1000000,c*8/1000000,l/1000000,m*8/1000*.85,m*8/1000*.90,m*8/1000*.95}')"
			set -- $metrics
			set +f
			speedify_state="$(speedify_state_value)"
			base="${st_root}/tmp/ark-speedtest-$selected_wan-base.json"
			printf '{"wan":"%s","source_ip":"%s","speedify_state":"%s","download_mbps":%s,"upload_runs_mbps":[%s,%s,%s],"upload_failed":%s,"error":"%s","latency_ms":%s,"suggested_kbps":{"conservative":%s,"balanced":%s,"aggressive":%s}}\n' "$selected_wan" "$(json_escape "$source_ip")" "$(json_escape "$speedify_state")" "$1" "$2" "$3" "$4" "$(bool "$upload_failed")" "$(json_escape "$upload_error")" "$5" "$6" "$7" "$8" >"$base"
			speedtest_history_append "$selected_wan" "$base"
			history="$(speedtest_history_json "$selected_wan")"
			printf '{"wan":"%s","source_ip":"%s","speedify_state":"%s","download_mbps":%s,"upload_runs_mbps":[%s,%s,%s],"upload_failed":%s,"error":"%s","latency_ms":%s,"suggested_kbps":{"conservative":%s,"balanced":%s,"aggressive":%s},"history":%s}\n' "$selected_wan" "$(json_escape "$source_ip")" "$(json_escape "$speedify_state")" "$1" "$2" "$3" "$4" "$(bool "$upload_failed")" "$(json_escape "$upload_error")" "$5" "$6" "$7" "$8" "$history" >"${result}.tmp.$$" && mv -f "${result}.tmp.$$" "$result"
			speedtest_schedule_weak_cleanup
			echo 'running|98|Restaurando SQM' >"$status"
			_st_finished=1
			restore_sqm
			printf 'done\n' >"$status"
		) </dev/null >"$log" 2>&1 &
		echo started
		;;
	speedtest-status)
		case "$2" in
			wan|wan[0-9]*|wwan*) printf '%s' "$2" | grep -Eq '^(wan|wan[0-9]{1,2}|wwan[0-9a-z_]*)$' || { echo 'WAN invalida' >&2; exit 2; } ;;
			*) echo 'WAN invalida' >&2; exit 2 ;;
		esac
		cat "${ARK_ROOT:-}/tmp/ark-speedtest-$2.status" 2>/dev/null || echo idle
		;;
	speedtest-result)
		case "$2" in
			wan|wan[0-9]*|wwan*) printf '%s' "$2" | grep -Eq '^(wan|wan[0-9]{1,2}|wwan[0-9a-z_]*)$' || { echo 'WAN invalida' >&2; exit 2; } ;;
			*) echo 'WAN invalida' >&2; exit 2 ;;
		esac
		if [ ! -s "${ARK_ROOT:-}/tmp/ark-speedtest-$2.json" ]; then
			printf '{"wan":"%s","history":%s}\n' "$2" "$(speedtest_history_json "$2")"
			exit 0
		fi
		cat "${ARK_ROOT:-}/tmp/ark-speedtest-$2.json"
		;;
	speedtest-apply)
		# WAN-14 + WAN-26: validar modo roteador, SQM instalado, criar secao via ensure_sqm_section e gravar user_disabled=0 (AL-ARK-021) antes de subir
		if { command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; } || \
		   { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode; }; then
			echo 'SQM nao disponivel em modo AP/Satelite/HUB' >&2; exit 3
		fi
		case "$2" in
			wan) sqm_section=wan1 ;;
			wan[0-9]*|wwan*)
				printf '%s' "$2" | grep -Eq '^(wan[0-9]{1,2}|wwan[0-9a-z_]*)$' || { echo 'WAN invalida' >&2; exit 2; }
				if command -v sqm_section_for_network >/dev/null 2>&1; then
					sqm_section="$(sqm_section_for_network "$2" 2>/dev/null || printf '%s' "$2")"
				else
					sqm_section="$2"
				fi
				;;
			*) echo 'WAN invalida' >&2; exit 2 ;;
		esac
		printf '%s' "$3" | grep -Eq '^[0-9]{3,7}$' || { echo 'Velocidade invalida' >&2; exit 2; }
		[ "$3" -ge 100 ] && [ "$3" -le 1000000 ] || { echo 'Velocidade fora do intervalo' >&2; exit 2; }
		_sqm_init="${ARK_ROOT:-}/etc/init.d/sqm"
		[ -x "$_sqm_init" ] || [ -x /etc/init.d/sqm ] || { echo 'SQM (sqm-scripts) nao instalado' >&2; exit 3; }
		[ -x "$_sqm_init" ] || _sqm_init="/etc/init.d/sqm"
		_cur_sqm_up="$(uci -q get "sqm.$sqm_section.upload" 2>/dev/null || true)"
		_st_sqm_dev=""
		command -v sqm_device_for_network >/dev/null 2>&1 && _st_sqm_dev="$(sqm_device_for_network "$2" 2>/dev/null || true)"
		if command -v ensure_sqm_section >/dev/null 2>&1 && [ -n "$_st_sqm_dev" ]; then
			ensure_sqm_section "$sqm_section" "$_st_sqm_dev" >/dev/null 2>&1 || uci -q set "sqm.$sqm_section=queue"
		else
			uci -q get "sqm.$sqm_section" >/dev/null 2>&1 || uci -q set "sqm.$sqm_section=queue"
		fi
		uci -q set "sqm.$sqm_section.upload=$3"
		uci -q set "sqm.$sqm_section.enabled=1"
		uci commit sqm
		if command -v ark_sqm_sync_feature_state >/dev/null 2>&1; then
			ark_sqm_sync_feature_state 1 >/dev/null 2>&1 || true
		else
			uci -q set equipe_dashboard.sqm=feature 2>/dev/null || true
			uci -q set equipe_dashboard.sqm.enabled=1 2>/dev/null || true
			uci -q set equipe_dashboard.sqm.user_disabled=0 2>/dev/null || true
			uci commit equipe_dashboard 2>/dev/null || true
		fi
		"$_sqm_init" enable >/dev/null 2>&1 || true
		"$_sqm_init" restart >/dev/null 2>&1 || true
		command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload >/dev/null 2>&1 || true
		if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
		fi
		command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
		command -v ark_sync_gaming_ports_and_bql >/dev/null 2>&1 && ark_sync_gaming_ports_and_bql >/dev/null 2>&1 || true
		command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq >/dev/null 2>&1 || true
		echo ok
		;;
	rename)
		mac="$(printf '%s' "$2" | tr 'a-f' 'A-F')"
		name="$(printf '%s' "$3" | tr -d '\r\n\000-\037')"
		printf '%s' "$mac" | grep -Eq '^([0-9A-F]{2}:){5}[0-9A-F]{2}$' || { echo 'MAC invalido' >&2; exit 2; }
		[ "${#name}" -le 48 ] || { echo 'Nome muito longo' >&2; exit 2; }
		section="device_$(printf '%s' "$mac" | tr -d ':')"
		if [ -z "$name" ]; then
			uci -q delete "equipe_devices.$section.name" 2>/dev/null || true
		else
			uci -q set "equipe_devices.$section=device"
			uci -q set "equipe_devices.$section.mac=$mac"
			uci -q set "equipe_devices.$section.name=$name"
		fi
		uci commit equipe_devices
		echo 'ok'
		;;
	device-reserve-secondary)
		mac="$(printf '%s' "$2" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"
		ip="$(printf '%s' "$3" | tr -d ' ,;\t\r\n')"
		name="$(printf '%s' "$4" | tr -d '\r\n\000-\037')"
		valid_mac "$mac" || { echo 'MAC invalido' >&2; exit 2; }
		# WIF-22: se IP nao informado, escolher primeiro IP livre .2..250 sem apagar reserva alheia
		if [ -z "$ip" ] || ! valid_ipv4 "$ip"; then
			lan_ip="$(uci -q get network.lan.ipaddr || printf '192.168.1.1')"
			subnet="${lan_ip%.*}"
			ip=""
			_oct=2
			while [ "$_oct" -le 250 ]; do
				_cand="${subnet}.${_oct}"
				if [ "$_cand" != "$lan_ip" ]; then
					_taken=0
					for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.mac=' | cut -d. -f2 | cut -d= -f1); do
						hmac="$(uci -q get "dhcp.$h.mac" | tr 'a-f' 'A-F')"
						hip="$(uci -q get "dhcp.$h.ip")"
						if [ "$hip" = "$_cand" ] && [ "$hmac" != "$mac" ]; then
							_taken=1; break
						fi
					done
					if [ "$_taken" = "0" ]; then
						ip="$_cand"; break
					fi
				fi
				_oct=$((_oct + 1))
			done
			[ -n "$ip" ] || { echo 'Nenhum IP disponivel na sub-rede LAN' >&2; exit 2; }
		fi
		same_managed_subnet "$ip" || { echo 'IP fora da sub-rede LAN gerenciada' >&2; exit 2; }
		suffix="$(device_suffix "$mac")"
		[ -n "$name" ] || name="ARK-Secundario-${suffix}"
		dns_host_name="$(printf '%s' "$name" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
		[ -n "$dns_host_name" ] || dns_host_name="ark-sec-$suffix"
		# WIF-22: recusar colisao de IP com outro MAC (nunca deletar reserva alheia)
		for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.mac=' | cut -d. -f2 | cut -d= -f1); do
			hmac="$(uci -q get "dhcp.$h.mac" | tr 'a-f' 'A-F')"
			hip="$(uci -q get "dhcp.$h.ip")"
			if [ "$hip" = "$ip" ] && [ "$hmac" != "$mac" ]; then
				echo 'Esse IP ja esta reservado para outro dispositivo' >&2
				exit 2
			fi
		done
		for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.mac=' | cut -d. -f2 | cut -d= -f1); do
			hmac="$(uci -q get "dhcp.$h.mac" | tr 'a-f' 'A-F')"
			[ "$hmac" = "$mac" ] && uci -q delete "dhcp.$h"
		done
		host="ark_sec_$suffix"
		uci -q set "dhcp.$host=host"
		uci -q set "dhcp.$host.name=$dns_host_name"
		uci -q set "dhcp.$host.mac=$mac"
		uci -q set "dhcp.$host.ip=$ip"
		uci -q set "dhcp.$host.dns=1"
		uci commit dhcp
		name_section="device_$(printf '%s' "$mac" | tr -d ':')"
		uci -q set "equipe_devices.$name_section=device"
		uci -q set "equipe_devices.$name_section.mac=$mac"
		uci -q set "equipe_devices.$name_section.name=$name"
		uci -q set "equipe_devices.$name_section.role=secondary"
		uci commit equipe_devices 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		printf '{"ok":true,"mac":"%s","ip":"%s","name":"%s"}\n' "$(json_escape "$mac")" "$(json_escape "$ip")" "$(json_escape "$name")"
		;;
	device-reserve-quick|device-reserve-iot)
		mac="$(printf '%s' "$2" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"
		ip="$(printf '%s' "$3" | tr -d ' ,;\t\r\n')"
		name="$(printf '%s' "$4" | tr -d '\r\n\000-\037')"
		valid_mac "$mac" || { echo 'MAC invalido' >&2; exit 2; }
		valid_ipv4 "$ip" || { echo 'IP invalido' >&2; exit 2; }
		same_managed_subnet "$ip" || { echo 'IP fora da sub-rede LAN gerenciada' >&2; exit 2; }
		suffix="$(device_suffix "$mac")"
		[ -n "$name" ] || name="Dispositivo-${suffix}"
		dns_host_name="$(printf '%s' "$name" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
		[ -n "$dns_host_name" ] || dns_host_name="ark-$suffix"
		# WIF-22: recusar colisao de IP com outro MAC (nunca deletar reserva alheia)
		for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.mac=' | cut -d. -f2 | cut -d= -f1); do
			hmac="$(uci -q get "dhcp.$h.mac" | tr 'a-f' 'A-F')"
			hip="$(uci -q get "dhcp.$h.ip")"
			if [ "$hip" = "$ip" ] && [ "$hmac" != "$mac" ]; then
				echo 'Esse IP ja esta reservado para outro dispositivo' >&2
				exit 2
			fi
		done
		for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.mac=' | cut -d. -f2 | cut -d= -f1); do
			hmac="$(uci -q get "dhcp.$h.mac" | tr 'a-f' 'A-F')"
			[ "$hmac" = "$mac" ] && uci -q delete "dhcp.$h"
		done
		host="ark_$suffix"
		uci -q set "dhcp.$host=host"
		uci -q set "dhcp.$host.name=$dns_host_name"
		uci -q set "dhcp.$host.mac=$mac"
		uci -q set "dhcp.$host.ip=$ip"
		uci commit dhcp
		name_section="device_$(printf '%s' "$mac" | tr -d ':')"
		uci -q set "equipe_devices.$name_section=device"
		uci -q set "equipe_devices.$name_section.mac=$mac"
		uci -q set "equipe_devices.$name_section.name=$name"
		uci commit equipe_devices 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && (sleep 1; /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		printf '{"ok":true,"mac":"%s","ip":"%s","name":"%s"}\n' "$(json_escape "$mac")" "$(json_escape "$ip")" "$(json_escape "$name")"
		;;
	device-status)
		mac="$(printf '%s' "$2" | tr 'a-f' 'A-F')"
		valid_mac "$mac" || { echo 'MAC invalido' >&2; exit 2; }
		suffix="$(device_suffix "$mac")"; host="$(find_dhcp_host "$mac")"; reserved=false; ip=''
		if [ -n "$host" ]; then
			ip="$(uci -q get "dhcp.$host.ip" || true)"
			if [ -n "$ip" ] && [ "$ip" != "ignore" ]; then
				reserved=true
			else
				ip=''
			fi
		fi
		priority=false
		dscp="$(uci -q get "firewall.ark_priority_$suffix.set_dscp")"
		[ -n "$dscp" ] || dscp="AF41"
		[ "$(uci -q get "firewall.ark_priority_$suffix.enabled")" = 1 ] && priority=true
		wan_route="default"; limit_enabled=false; limit_down=0; limit_up=0; limit_lan_bypass=true
		parental_mode="default"; parental_block=false; safesearch=false; blocked_services=""; saved_custom_dns=""
		cur_ipv6_mode="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
		if [ "$cur_ipv6_mode" = "selective" ]; then
			ipv6_allowed=false; ip_protocol="ipv4_only"
		else
			ipv6_allowed=true; ip_protocol="dual_stack"
		fi
		if [ -f "${ARK_ROOT:-}/etc/config/equipe_devices" ] || [ -f /etc/config/equipe_devices ]; then
			name_section="device_$(printf '%s' "$mac" | tr -d ':')"
			saved_wan="$(uci -q get "equipe_devices.$name_section.wan_route" || true)"
			[ -n "$saved_wan" ] && wan_route="$saved_wan"
			saved_lim="$(uci -q get "equipe_devices.$name_section.limit_enabled" || printf 0)"
			[ "$saved_lim" = 1 ] && limit_enabled=true
			limit_down="$(uci -q get "equipe_devices.$name_section.limit_down" || printf 0)"
			limit_up="$(uci -q get "equipe_devices.$name_section.limit_up" || printf 0)"
			saved_llb="$(uci -q get "equipe_devices.$name_section.limit_lan_bypass" || printf 1)"
			limit_lan_bypass=true
			[ "$saved_llb" = 0 ] || [ "$saved_llb" = false ] && limit_lan_bypass=false
			saved_pm="$(uci -q get "equipe_devices.$name_section.parental_mode" || printf 'default')"
			[ -n "$saved_pm" ] && parental_mode="$saved_pm"
			[ "$(uci -q get "equipe_devices.$name_section.parental_block" || printf 0)" = 1 ] && parental_block=true
			[ "$(uci -q get "equipe_devices.$name_section.safesearch" || printf 0)" = 1 ] && safesearch=true
			blocked_services="$(uci -q get "equipe_devices.$name_section.blocked_services" || true)"
			saved_ip_proto="$(uci -q get "equipe_devices.$name_section.ip_protocol" || true)"
			saved_ipv6_allowed="$(uci -q get "equipe_devices.$name_section.ipv6_allowed" || true)"
			if [ "$saved_ip_proto" = "ipv6_only" ]; then
				ip_protocol="ipv6_only"; ipv6_allowed=true
			elif [ "$saved_ip_proto" = "ipv4_only" ]; then
				ip_protocol="ipv4_only"; ipv6_allowed=false
			elif [ "$saved_ip_proto" = "dual_stack" ]; then
				ip_protocol="dual_stack"; ipv6_allowed=true
			elif [ -n "$host" ] && [ "$cur_ipv6_mode" != "ipv4_only" ] && printf ' %s ' "$(uci -q get "dhcp.$host.tag" 2>/dev/null || true)" | grep -q ' ark_v6only '; then
				ip_protocol="ipv6_only"; ipv6_allowed=true
			elif [ "$cur_ipv6_mode" = "selective" ]; then
				ipv6_allowed=false; ip_protocol="ipv4_only"
				[ "$saved_ipv6_allowed" = "1" ] && { ipv6_allowed=true; ip_protocol="dual_stack"; }
			else
				ipv6_allowed=true; ip_protocol="dual_stack"
				[ "$saved_ipv6_allowed" = "0" ] && { ipv6_allowed=false; ip_protocol="ipv4_only"; }
			fi
			if [ -z "$ip" ]; then
				saved_v4_ip="$(uci -q get "equipe_devices.$name_section.saved_v4_ip" || true)"
				[ -n "$saved_v4_ip" ] && ip="$saved_v4_ip"
			fi
			saved_custom_dns="$(uci -q get "equipe_devices.$name_section.custom_dns" || true)"
		fi
		adguard_installed=false
		[ -x /usr/bin/AdGuardHome ] && [ "$(uci -q get equipe_perf.settings.adblock_cloud || echo 0)" != "1" ] && adguard_installed=true
		dmz_active=false
		dmz_dest="$(uci -q get firewall.ark_dmz.dest_ip || true)"
		dmz_en="$(uci -q get firewall.ark_dmz.enabled || printf 1)"
		saved_dmz_mac="$(uci -q get equipe_dashboard.dmz.mac || true)"
		if [ -n "$dmz_dest" ] && [ "$dmz_en" != 0 ]; then
			if [ -n "$ip" ] && [ "$ip" = "$dmz_dest" ]; then
				dmz_active=true
			elif [ -n "$saved_dmz_mac" ] && [ "$mac" = "$saved_dmz_mac" ]; then
				dmz_active=true
			fi
		fi
		[ -f "${ARK_LIB_DIR}/modules/ezsetup.sh" ] && . "${ARK_LIB_DIR}/modules/ezsetup.sh"
		printf '{"reserved":%s,"ip":"%s","priority":%s,"dscp":"%s","wan_route":"%s","limit_enabled":%s,"limit_down":%d,"limit_up":%d,"limit_lan_bypass":%s,"operation_profile":"%s","qos_active":%s,"parental_mode":"%s","parental_block":%s,"safesearch":%s,"blocked_services":"%s","adguard_installed":%s,"ipv6_allowed":%s,"ip_protocol":"%s","global_ipv6_mode":"%s","custom_dns":"%s","dmz":%s}\n' \
			"$reserved" "$(json_escape "$ip")" "$priority" "$(json_escape "$dscp")" "$(json_escape "$wan_route")" "$limit_enabled" "$limit_down" "$limit_up" "$limit_lan_bypass" "$(ark_operation_profile)" "$(feature_active sqm && bool 1 || bool 0)" \
			"$(json_escape "$parental_mode")" "$parental_block" "$safesearch" "$(json_escape "$blocked_services")" "$adguard_installed" "$ipv6_allowed" "$(json_escape "$ip_protocol")" "$(json_escape "$cur_ipv6_mode")" "$(json_escape "$saved_custom_dns")" "$dmz_active"
		;;
	device-limits-list)
		device_limits_json
		;;
	device-limits-apply)
		apply_device_bandwidth_limits
		echo ok
		;;
	device-save)
		mac="$(printf '%s' "$2" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"; name="$(printf '%s' "$3" | tr -d '\r\n\000-\037')"; mode="$4"; ip="$(printf '%s' "$5" | tr -d ' ,;\t\r\n')"; priority="$6"; target_dscp="$7"; wan_route="${8:-default}"; limit_enabled="${9:-0}"; limit_down="${10:-0}"; limit_up="${11:-0}"; parental_mode="${12:-default}"; parental_block="${13:-0}"; safesearch="${14:-0}"; blocked_services="${15:-}"; limit_lan_bypass="${16:-1}"; ipv6_allowed="${17:-0}"; custom_dns="${18:-}"; dmz_enabled="${19:-0}"
		valid_mac "$mac" || { echo 'MAC invalido' >&2; exit 2; }
		valid_plain "$name" 48 || { echo 'Nome invalido ou muito longo' >&2; exit 2; }
		# WIF-15: em modos AP/Satelite/HUB (L2), permitir apenas nome amigavel e recusar mutacoes L3/DHCP/QoS/Firewall
		if { command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; } || \
		   { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode; }; then
			if [ "$mode" = "reserved" ] || [ "$priority" = "1" ] || [ "$wan_route" != "default" ] || \
			   [ "$limit_enabled" = "1" ] || [ "$limit_enabled" = "true" ] || \
			   [ "$parental_mode" != "default" ] || [ "$ipv6_allowed" = "ipv6_only" ] || [ "$ipv6_allowed" = "2" ] || \
			   [ -n "$custom_dns" ] || [ "$dmz_enabled" = "1" ] || [ "$dmz_enabled" = "true" ] || [ "$dmz_enabled" = "on" ]; then
				echo 'Controles de roteamento, DHCP, QoS, Parental e DMZ estao disponiveis apenas no Roteador Mestre.' >&2
				exit 3
			fi
			name_section="device_$(printf '%s' "$mac" | tr -d ':')"
			uci -q set "equipe_devices.$name_section=device"
			uci -q set "equipe_devices.$name_section.mac=$mac"
			if [ -z "$name" ]; then
				uci -q delete "equipe_devices.$name_section.name" 2>/dev/null || true
			else
				uci -q set "equipe_devices.$name_section.name=$name"
			fi
			uci commit equipe_devices
			echo ok
			return 0
		fi
		[ -z "$ip" ] || valid_ipv4 "$ip" || { echo 'IP invalido' >&2; exit 2; }
		case "$mode" in automatic|reserved) ;; *) echo 'Modo de IP invalido' >&2; exit 2 ;; esac
		case "$priority" in 0|1|keep) ;; *) echo 'Prioridade invalida' >&2; exit 2 ;; esac
		case "$wan_route" in
			default|wan|wan[1-9]|wan[1-9][0-9]) ;;
			*) wan_route='default' ;;
		esac
		blocked_services="$(printf '%s' "$blocked_services" | tr -d '\r\n' | tr -cd 'a-zA-Z0-9_.,-')"
		case "$limit_enabled" in 1|true) limit_enabled=1 ;; *) limit_enabled=0 ;; esac
		case "$limit_down" in ''|*[!0-9]*) limit_down=0 ;; esac
		case "$limit_up" in ''|*[!0-9]*) limit_up=0 ;; esac
		case "$parental_mode" in custom|bypass|default) ;; *) parental_mode='default' ;; esac
		case "$parental_block" in 1|true) parental_block=1 ;; *) parental_block=0 ;; esac
		case "$safesearch" in 1|true) safesearch=1 ;; *) safesearch=0 ;; esac
		case "$ipv6_allowed" in
			ipv6_only|2)
				ip_protocol="ipv6_only"
				ipv6_allowed=1
				;;
			1|true|dual_stack)
				ip_protocol="dual_stack"
				ipv6_allowed=1
				;;
			*)
				ip_protocol="ipv4_only"
				ipv6_allowed=0
				;;
		esac
		if [ "$ip_protocol" = "ipv6_only" ]; then
			cur_global_v6="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
			if [ "$cur_global_v6" = "ipv4_only" ]; then
				echo 'Ative o IPv6 no roteador antes de definir um aparelho como IPv6 Puro' >&2
				exit 2
			fi
			mode="automatic"
			wan_route="default"
			custom_dns=""
			dmz_enabled=0
		fi
		clean_custom_dns=""
		if [ -n "$custom_dns" ]; then
			for dip in $(printf '%s' "$custom_dns" | tr ',;' ' '); do
				if valid_ipv4 "$dip"; then
					if [ -z "$clean_custom_dns" ]; then
						clean_custom_dns="$dip"
					else
						clean_custom_dns="${clean_custom_dns},$dip"
					fi
				fi
			done
		fi
		if [ "$mode" = reserved ]; then
			valid_ipv4 "$ip" && same_managed_subnet "$ip" || { echo 'Use um IPv4 valido de uma rede local, diferente do endereco do roteador' >&2; exit 2; }
			duplicate="$(uci -q show dhcp 2>/dev/null | grep -F ".ip='$ip'" | head -n1)"
			host="$(find_dhcp_host "$mac")"
			if [ -n "$duplicate" ]; then
				if [ -z "$host" ] || ! printf '%s\n' "$duplicate" | grep -Fq "dhcp.${host}.ip=" || [ "${duplicate%%=*}" != "dhcp.${host}.ip" ]; then
					echo 'Esse IP ja esta reservado para outro dispositivo' >&2
					exit 2
				fi
			fi
		fi
		[ -f "${ARK_LIB_DIR}/modules/ezsetup.sh" ] && . "${ARK_LIB_DIR}/modules/ezsetup.sh"
		[ "$priority" != 1 ] || { feature_active sqm && [ -s /etc/config/qos_equipe ]; } || { echo 'Ative o SQM antes de priorizar o dispositivo' >&2; exit 3; }
		if [ -z "$target_dscp" ]; then
			target_dscp="AF41"
		fi
		case "$target_dscp" in EF|AF41|AF31|CS4|CS6) ;; *) target_dscp="AF41" ;; esac
		suffix="$(device_suffix "$mac")"; name_section="device_$(printf '%s' "$mac" | tr -d ':')"
		uci -q set "equipe_devices.$name_section=device"
		uci -q set "equipe_devices.$name_section.mac=$mac"
		if [ -z "$name" ]; then
			uci -q delete "equipe_devices.$name_section.name" 2>/dev/null || true
		else
			uci -q set "equipe_devices.$name_section.name=$name"
		fi
		host="$(find_dhcp_host "$mac")"
		tag_name="dns_$suffix"
		if [ -n "$clean_custom_dns" ]; then
			uci -q set "equipe_devices.$name_section.custom_dns=$clean_custom_dns"
			uci -q set "dhcp.$tag_name=tag"
			uci -q set "dhcp.$tag_name.dhcp_option=6,$clean_custom_dns"
			uci -q set "dhcp.$tag_name.force=1"
		else
			uci -q delete "equipe_devices.$name_section.custom_dns" 2>/dev/null || true
			uci -q delete "dhcp.$tag_name" 2>/dev/null || true
		fi
		purge_v4_lease=0
		if [ "$ip_protocol" = "ipv6_only" ]; then
			prev_dhcp_ip=""
			[ -n "$host" ] && prev_dhcp_ip="$(uci -q get "dhcp.$host.ip" || true)"
			if [ -n "$prev_dhcp_ip" ] && [ "$prev_dhcp_ip" != "ignore" ] && valid_ipv4 "$prev_dhcp_ip"; then
				uci -q set "equipe_devices.$name_section.saved_v4_ip=$prev_dhcp_ip"
			fi
			# RFC 8925 §3.1 (DHCP Option 108 - IPv6-Only Preferred, 32-bit unsigned com sufixo 'i' para dnsmasq <= 2.86)
			uci -q set dhcp.ark_v6only=tag
			uci -q delete dhcp.ark_v6only.dhcp_option 2>/dev/null || true
			uci -q add_list dhcp.ark_v6only.dhcp_option='108,1800i'
			[ -n "$host" ] || host="ark_$suffix"
			dns_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
			[ -n "$dns_host_name" ] || dns_host_name="ark-$suffix"
			uci -q set "dhcp.$host=host"
			uci -q set "dhcp.$host.name=$dns_host_name"
			uci -q set "dhcp.$host.mac=$mac"
			uci -q delete "dhcp.$host.ip" 2>/dev/null || true
			uci -q set "dhcp.$host.tag=ark_v6only"
			purge_v4_lease=1
		elif [ "$wan_route" != default ]; then
			if [ -z "$ip" ]; then
				if [ -f "${ARK_ROOT:-}/tmp/dhcp.leases" ]; then
					ip="$(awk -v m="$(printf '%s' "$mac" | tr 'A-F' 'a-f')" '$2==m {print $3; exit}' "${ARK_ROOT:-}/tmp/dhcp.leases")"
				fi
				if [ -z "$ip" ]; then
					ip="$(ip neigh show 2>/dev/null | awk -v m="$(printf '%s' "$mac" | tr 'A-F' 'a-f')" '$5==m {print $1; exit}')"
				fi
			fi
			if [ -z "$ip" ] || ! valid_ipv4 "$ip"; then
				echo "Nao e possivel definir rota exclusiva de WAN sem um endereco IP valido para o dispositivo." >&2
				exit 2
			fi
			# Garante reserva de DHCP para que o IP deste aparelho nunca mude no futuro
			[ -n "$host" ] || host="ark_$suffix"
			dns_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
			[ -n "$dns_host_name" ] || dns_host_name="ark-$suffix"
			uci -q set "dhcp.$host=host"
			uci -q set "dhcp.$host.name=$dns_host_name"
			uci -q set "dhcp.$host.mac=$mac"
			uci -q set "dhcp.$host.ip=$ip"
			if [ -n "$clean_custom_dns" ]; then
				uci -q set "dhcp.$host.tag=$tag_name"
			else
				uci -q delete "dhcp.$host.tag" 2>/dev/null || true
			fi
			uci -q delete "equipe_devices.$name_section.saved_v4_ip" 2>/dev/null || true
		elif [ "$mode" = reserved ]; then
			[ -n "$host" ] || host="ark_$suffix"
			dns_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
			[ -n "$dns_host_name" ] || dns_host_name="ark-$suffix"
			uci -q set "dhcp.$host=host"
			uci -q set "dhcp.$host.name=$dns_host_name"
			uci -q set "dhcp.$host.mac=$mac"
			uci -q set "dhcp.$host.ip=$ip"
			if [ -n "$clean_custom_dns" ]; then
				uci -q set "dhcp.$host.tag=$tag_name"
			else
				uci -q delete "dhcp.$host.tag" 2>/dev/null || true
			fi
			uci -q delete "equipe_devices.$name_section.saved_v4_ip" 2>/dev/null || true
		elif [ -n "$clean_custom_dns" ]; then
			[ -n "$host" ] || host="ark_$suffix"
			dns_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
			[ -n "$dns_host_name" ] || dns_host_name="ark-$suffix"
			uci -q set "dhcp.$host=host"
			uci -q set "dhcp.$host.name=$dns_host_name"
			uci -q set "dhcp.$host.mac=$mac"
			uci -q set "dhcp.$host.tag=$tag_name"
			uci -q delete "dhcp.$host.ip" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.saved_v4_ip" 2>/dev/null || true
		else
			[ -z "$host" ] || uci -q delete "dhcp.$host"
			uci -q delete "equipe_devices.$name_section.saved_v4_ip" 2>/dev/null || true
		fi
		priority_section="ark_priority_$suffix"
		if [ "$priority" = 1 ]; then
			uci -q set "firewall.$priority_section=rule"
			uci -q set "firewall.$priority_section.name=ARK-Priority-$mac"
			uci -q set "firewall.$priority_section.src=lan"
			if is_fw4; then
				uci -q set "firewall.$priority_section.dest=wan"
			else
				uci -q delete "firewall.$priority_section.dest" 2>/dev/null || true
			fi
			uci -q set "firewall.$priority_section.family=any"
			uci -q set "firewall.$priority_section.proto=all"
			uci -q set "firewall.$priority_section.src_mac=$mac"
			uci -q set "firewall.$priority_section.target=DSCP"
			uci -q set "firewall.$priority_section.set_dscp=$target_dscp"
			uci -q set "firewall.$priority_section.enabled=1"
		elif [ "$priority" = 0 ]; then uci -q delete "firewall.$priority_section"
		fi
		mwan3_changed=0
		mwan3_rule="d_$suffix"
		if [ "$wan_route" != default ]; then
			uci -q set "equipe_devices.$name_section.wan_route=$wan_route"
			policy="${wan_route}_only"
			[ "$policy" = "wan1_only" ] && policy="wan_only"
			uci -q delete "mwan3.ark_dev_$suffix" 2>/dev/null || true
			uci -q set "mwan3.$mwan3_rule=rule"
			uci -q set "mwan3.$mwan3_rule.family=ipv4"
			uci -q set "mwan3.$mwan3_rule.proto=all"
			uci -q set "mwan3.$mwan3_rule.dest_ip=0.0.0.0/0"
			uci -q set "mwan3.$mwan3_rule.src_ip=$ip"
			uci -q set "mwan3.$mwan3_rule.use_policy=$policy"
			# WIF-32: regra IPv6 companheira no mwan3 se existir interface IPv6 correspondente e IPv6 GUA conhecido
			uci -q delete "mwan3.${mwan3_rule}_v6" 2>/dev/null || true
			if [ -z "${ARK_ROOT:-}" ] && { uci -q get "mwan3.${wan_route}6" >/dev/null 2>&1 || uci -q get "mwan3.${wan_route}_6" >/dev/null 2>&1; }; then
				_mw_v6="$(ip -6 neigh show 2>/dev/null | awk -v m="$(printf '%s' "$mac" | tr 'A-F' 'a-f')" 'tolower($0) ~ m && $1 ~ /:/ && $1 !~ /^(fe80|fc|fd):/ {print $1; exit}')"
				if [ -n "$_mw_v6" ] && valid_ipv6 "$_mw_v6"; then
					uci -q set "mwan3.${mwan3_rule}_v6=rule"
					uci -q set "mwan3.${mwan3_rule}_v6.family=ipv6"
					uci -q set "mwan3.${mwan3_rule}_v6.proto=all"
					uci -q set "mwan3.${mwan3_rule}_v6.dest_ip=::/0"
					uci -q set "mwan3.${mwan3_rule}_v6.src_ip=$_mw_v6"
					uci -q set "mwan3.${mwan3_rule}_v6.use_policy=$policy"
				fi
			fi
			mwan3_changed=1
		else
			uci -q delete "equipe_devices.$name_section.wan_route" 2>/dev/null || true
			if [ -n "$(uci -q get "mwan3.$mwan3_rule" 2>/dev/null)" ] || [ -n "$(uci -q get "mwan3.${mwan3_rule}_v6" 2>/dev/null)" ] || [ -n "$(uci -q get "mwan3.ark_dev_$suffix" 2>/dev/null)" ]; then
				uci -q delete "mwan3.$mwan3_rule" 2>/dev/null || true
				uci -q delete "mwan3.${mwan3_rule}_v6" 2>/dev/null || true
				uci -q delete "mwan3.ark_dev_$suffix" 2>/dev/null || true
				mwan3_changed=1
			fi
		fi
		if [ "$limit_enabled" = 1 ] && { [ "$limit_down" -gt 0 ] || [ "$limit_up" -gt 0 ]; }; then
			uci -q set "equipe_devices.$name_section.limit_enabled=1"
			uci -q set "equipe_devices.$name_section.limit_down=$limit_down"
			uci -q set "equipe_devices.$name_section.limit_up=$limit_up"
			case "$limit_lan_bypass" in 0|false) limit_lan_bypass=0 ;; *) limit_lan_bypass=1 ;; esac
			uci -q set "equipe_devices.$name_section.limit_lan_bypass=$limit_lan_bypass"
		else
			uci -q delete "equipe_devices.$name_section.limit_enabled" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.limit_down" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.limit_up" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.limit_lan_bypass" 2>/dev/null || true
		fi
		if [ "$parental_mode" = "custom" ]; then
			uci -q set "equipe_devices.$name_section.parental_mode=custom"
			uci -q set "equipe_devices.$name_section.parental_block=$parental_block"
			uci -q set "equipe_devices.$name_section.safesearch=$safesearch"
			uci -q set "equipe_devices.$name_section.blocked_services=$blocked_services"
		elif [ "$parental_mode" = "bypass" ]; then
			uci -q set "equipe_devices.$name_section.parental_mode=bypass"
			uci -q delete "equipe_devices.$name_section.parental_block" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.safesearch" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.blocked_services" 2>/dev/null || true
		else
			uci -q delete "equipe_devices.$name_section.parental_mode" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.parental_block" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.safesearch" 2>/dev/null || true
			uci -q delete "equipe_devices.$name_section.blocked_services" 2>/dev/null || true
		fi
		uci -q set "equipe_devices.$name_section.ipv6_allowed=$ipv6_allowed"
		uci -q set "equipe_devices.$name_section.ip_protocol=$ip_protocol"
		[ "$ip_protocol" != "ipv6_only" ] && uci -q delete "equipe_devices.$name_section.saved_ip_protocol" 2>/dev/null || true
		uci commit equipe_devices; uci commit dhcp; uci commit firewall
		if [ "$mwan3_changed" = 1 ]; then
			mwan3_reorder_rules
			uci commit mwan3 2>/dev/null || true
		fi
		apply_device_bandwidth_limits
		sanitize_dhcp_hostnames
		device_apply_parental "$mac" "$ip" "$name" "$parental_mode" "$parental_block" "$safesearch" "$blocked_services"
		_ark_sync_dns_intercept_bypass
		sync_ipv6_selective_firewall
		case "$dmz_enabled" in
			1|true|on)
				if [ -z "$ip" ]; then
					[ -f /tmp/dhcp.leases ] && ip="$(awk -v m="$(printf '%s' "$mac" | tr 'A-F' 'a-f')" '$2==m {print $3; exit}' /tmp/dhcp.leases)"
					[ -z "$ip" ] && ip="$(ip neigh show 2>/dev/null | awk -v m="$(printf '%s' "$mac" | tr 'A-F' 'a-f')" '$5==m {print $1; exit}')"
				fi
				[ -n "$ip" ] && dmz_set 1 "$ip" "$mac" "$name" >/dev/null 2>&1 || true
				;;
			0|false|off)
				cur_dmz_mac="$(uci -q get equipe_dashboard.dmz.mac || true)"
				cur_dmz_ip="$(uci -q get firewall.ark_dmz.dest_ip || true)"
				if [ "$mac" = "$cur_dmz_mac" ] || { [ -n "$ip" ] && [ "$ip" = "$cur_dmz_ip" ]; }; then
					dmz_set 0 >/dev/null 2>&1 || true
				fi
				;;
		esac
		_dev_root="${ARK_ROOT:-}"
		if [ -x "${_dev_root}/etc/init.d/firewall" ]; then
			"${_dev_root}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
		fi
		# L5A-P0-311: Janela atomica minima no final de device-save com trap garantindo retorno do dnsmasq
		if [ "${purge_v4_lease:-0}" = "1" ]; then
			_lease_file="$(uci -q get dhcp.@dnsmasq[0].leasefile 2>/dev/null || true)"
			[ -n "$_lease_file" ] || _lease_file="/tmp/dhcp.leases"
			_lease_file="${_dev_root}${_lease_file}"
			_dnsmasq_init="${_dev_root}/etc/init.d/dnsmasq"
			(
				_dm_stopped=0
				_dev_restore_dm() {
					trap - EXIT INT TERM
					if [ "$_dm_stopped" = "1" ] && [ -x "$_dnsmasq_init" ]; then
						"$_dnsmasq_init" start >/dev/null 2>&1 || "$_dnsmasq_init" reload >/dev/null 2>&1 || true
						_dm_stopped=0
					fi
				}
				trap _dev_restore_dm EXIT INT TERM
				if [ -x "$_dnsmasq_init" ]; then
					"$_dnsmasq_init" stop >/dev/null 2>&1 || true
					_dm_stopped=1
				fi
				if [ -f "$_lease_file" ]; then
					mac_lc="$(printf '%s' "$mac" | tr 'A-F' 'a-f')"
					_lease_tmp="${_lease_file}.ark.$$"
					awk -v m="$mac_lc" 'tolower($2) != m { print }' "$_lease_file" > "$_lease_tmp" 2>/dev/null && mv -f "$_lease_tmp" "$_lease_file" 2>/dev/null || rm -f "$_lease_tmp" 2>/dev/null || true
				fi
				if [ "$_dm_stopped" = "1" ] && [ -x "$_dnsmasq_init" ]; then
					"$_dnsmasq_init" start >/dev/null 2>&1 || "$_dnsmasq_init" reload >/dev/null 2>&1 || true
					_dm_stopped=0
				fi
			)
		elif [ -x "${_dev_root}/etc/init.d/dnsmasq" ]; then
			"${_dev_root}/etc/init.d/dnsmasq" reload >/dev/null 2>&1 || true
		fi
		if ! command -v ark_sync_priority_devices_nft >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
		fi
		command -v ark_sync_priority_devices_nft >/dev/null 2>&1 && ark_sync_priority_devices_nft >/dev/null 2>&1 || true
		if [ "$mwan3_changed" = 1 ] && [ "$(uci -q get equipe_dashboard.speedify.desired_state)" != "connected" ]; then
			(sleep 1; /etc/init.d/mwan3 restart; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		fi
		echo ok
		;;
	reboot-prepare)
		token="$(dd if=/dev/urandom bs=16 count=1 2>/dev/null | hexdump -v -e '/1 "%02x"' 2>/dev/null)"
		[ -n "$token" ] || token="$(tr -d '-\n' </proc/sys/kernel/random/uuid 2>/dev/null || true)"
		[ -n "$token" ] || token="$(printf '%08x%08x' "$(date +%s)" "$(printf '%s-%s' "$$" "$(cat /proc/uptime 2>/dev/null || echo 0)" | cksum | awk '{print $1}')")"
		created="$(date +%s)"
		umask 077
		printf '%s %s\n' "$created" "$token" > /tmp/ark-router-reboot-token
		printf '%s\n' "$token"
		;;
	reboot-confirm)
		provided="$2"
		printf '%s' "$provided" | grep -Eq '^[0-9a-f]{8,64}$' || { echo 'Confirmacao de reinicio invalida' >&2; exit 2; }
		[ -r /tmp/ark-router-reboot-token ] || { echo 'A confirmacao expirou; tente novamente' >&2; exit 3; }
		read created expected < /tmp/ark-router-reboot-token
		now="$(date +%s)"; ready=$((created + 2)); expires=$((created + 60))
		[ "$provided" = "$expected" ] || { echo 'Confirmacao de reinicio invalida' >&2; exit 3; }
		[ "$now" -ge "$ready" ] || { echo 'Aguarde os 2 segundos de seguranca' >&2; exit 3; }
		[ "$now" -le "$expires" ] || { rm -f /tmp/ark-router-reboot-token; echo 'A confirmacao expirou; tente novamente' >&2; exit 3; }
		rm -f /tmp/ark-router-reboot-token
		( ark_safe_storage_reboot; sleep 1; /sbin/reboot ) >/dev/null 2>&1 &
		echo restarting
		;;
	flush-stale-leases)
		flush_stale_leases
		;;
	device-stations|wifi-stations)
		device_get_stations
		;;
	esac
}
