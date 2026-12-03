#!/bin/sh
# /usr/lib/ark/modules/system_hardware_leds.sh - ARK Router LEDs & Hardware Silicon Submodule
# Compatible with BusyBox /bin/ash, OpenWrt 19.07 to 25.12 (sourced by system.sh).

[ -z "${_ARK_SYSTEM_HW_LEDS_SH_LOADED:-}" ] || return 0
_ARK_SYSTEM_HW_LEDS_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/led.sh" ] && . "${ARK_LIB_DIR}/led.sh"

cleanup_orphan_leds() {
	local changed seen_sysfs sec sysfs
	changed=0
	# Remove known duplicate where both led_wan and led_status point to rgb:status
	if [ -n "$(uci -q get system.led_status)" ] && [ -n "$(uci -q get system.led_wan)" ]; then
		if [ "$(uci -q get system.led_status.sysfs)" = "$(uci -q get system.led_wan.sysfs)" ]; then
			uci -q delete system.led_wan
			changed=1
		fi
	fi
	seen_sysfs=" "
	for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
		sysfs="$(uci -q get "system.$sec.sysfs" || true)"
		if [ -n "$sysfs" ]; then
			if [ ! -e "/sys/class/leds/$sysfs" ]; then
				uci -q delete "system.$sec"
				changed=1
			elif echo "$seen_sysfs" | grep -q " $sysfs "; then
				uci -q delete "system.$sec"
				changed=1
			else
				seen_sysfs="$seen_sysfs$sysfs "
			fi
		fi
	done
	if [ "$changed" = 1 ]; then
		uci commit system
		/etc/init.d/led restart >/dev/null 2>&1 || true
	fi
}

update_wan_led() {
	local w sec_wan
	if command -v ark_led_update_wan_status >/dev/null 2>&1; then
		ark_led_update_wan_status
		return 0
	fi

	local active_dev="$(get_active_online_wan_dev)"
	local inet_led="$(get_internet_led_sysfs || echo "")"
	local alert_led="$(get_internet_alert_led_sysfs || echo "")"

	[ -n "$inet_led" ] || return 0

	# Instala scripts hotplug caso nao existam
	if [ ! -f /etc/hotplug.d/iface/99-ark-led-wan ]; then
		mkdir -p /etc/hotplug.d/iface /etc/hotplug.d/net
		printf '#!/bin/sh\n[ "$ACTION" = "ifup" ] || [ "$ACTION" = "ifdown" ] || exit 0\n/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &\n' > /etc/hotplug.d/iface/99-ark-led-wan
		chmod +x /etc/hotplug.d/iface/99-ark-led-wan
		printf '#!/bin/sh\n[ "$ACTION" = "add" ] || [ "$ACTION" = "remove" ] || [ "$ACTION" = "change" ] || exit 0\ncase "${INTERFACE:-}" in lo|ifb*|wlan*|phy*|ath*|ra*|mld*|wg*|zt*|tun*|tap*|br-*) exit 0 ;; esac\n/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &\n' > /etc/hotplug.d/net/99-ark-led-wan
		chmod +x /etc/hotplug.d/net/99-ark-led-wan
	fi

	local has_link=0
	local carrier="$(cat "/sys/class/net/$active_dev/carrier" 2>/dev/null || echo 0)"
	if [ "$carrier" = "1" ]; then
		has_link=1
	else
		for w in wan wan2 wan1; do
			local d="$(uci -q get "network.$w.device" || uci -q get "network.$w.ifname" || echo "")"
			if [ -n "$d" ] && [ -e "/sys/class/net/$d" ]; then
				if [ "$(cat "/sys/class/net/$d/carrier" 2>/dev/null || echo 0)" = "1" ]; then
					active_dev="$d"
					has_link=1
					break
				fi
			fi
		done
	fi

	if [ "$inet_led" = "rgb:status" ] || [ -e "/sys/class/leds/$inet_led/multi_intensity" ]; then
		if [ -f /etc/config/ark_led_alert_mode ] && [ "$has_link" = "0" ]; then
			echo 255 0 0 > "/sys/class/leds/$inet_led/multi_intensity" 2>/dev/null || true
			echo timer > "/sys/class/leds/$inet_led/trigger" 2>/dev/null || true
			echo 500 > "/sys/class/leds/$inet_led/delay_on" 2>/dev/null || true
			echo 500 > "/sys/class/leds/$inet_led/delay_off" 2>/dev/null || true
			echo 255 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || true
		elif [ "$has_link" = "1" ]; then
			local cur_eff="$(uci -q get system.led_status.effect || echo '')"
			if [ "$cur_eff" = "rainbow" ]; then
				if [ -x /etc/init.d/ark-rainbowd ]; then
					/etc/init.d/ark-rainbowd enabled || /etc/init.d/ark-rainbowd enable >/dev/null 2>&1 || true
					/etc/init.d/ark-rainbowd running || /etc/init.d/ark-rainbowd start >/dev/null 2>&1 || true
				fi
				return 0
			fi
			local hex_col="$(uci -q get system.led_status.hex_color || echo '#00FF00')"
			local clean_hex="$(printf '%s' "$hex_col" | tr -d '#' | tr 'A-Z' 'a-z')"
			local r_val=0 g_val=255 b_val=0
			if [ "${#clean_hex}" = "6" ]; then
				r_val="$(printf '%d' "0x$(printf '%s' "$clean_hex" | cut -c1-2)" 2>/dev/null || echo 0)"
				g_val="$(printf '%d' "0x$(printf '%s' "$clean_hex" | cut -c3-4)" 2>/dev/null || echo 255)"
				b_val="$(printf '%d' "0x$(printf '%s' "$clean_hex" | cut -c5-6)" 2>/dev/null || echo 0)"
			else
				r_val="$(uci -q get system.led_status.color_red || echo 0)"
				g_val="$(uci -q get system.led_status.color_green || echo 255)"
				b_val="$(uci -q get system.led_status.color_blue || echo 0)"
			fi
			echo "$r_val $g_val $b_val" > "/sys/class/leds/$inet_led/multi_intensity" 2>/dev/null || true
			echo default-on > "/sys/class/leds/$inet_led/trigger" 2>/dev/null || true
			echo 255 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || true
		else
			echo none > "/sys/class/leds/$inet_led/trigger" 2>/dev/null || true
			echo 0 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || true
		fi
		return 0
	fi

	# Hardware Monocromatico (Cudy WR3000, D-Link DGL-5500, etc.)
	if [ "$has_link" = "1" ]; then
		# Conectado: LED do Planeta LIGADO FIXO (solido, sem piscar em pacotes)
		echo netdev > "/sys/class/leds/$inet_led/trigger" 2>/dev/null || true
		echo "$active_dev" > "/sys/class/leds/$inet_led/device_name" 2>/dev/null || true
		echo 1 > "/sys/class/leds/$inet_led/link" 2>/dev/null || true
		echo 0 > "/sys/class/leds/$inet_led/rx" 2>/dev/null || true
		echo 0 > "/sys/class/leds/$inet_led/tx" 2>/dev/null || true
		[ -e "/sys/class/leds/$inet_led/mode" ] && echo link > "/sys/class/leds/$inet_led/mode" 2>/dev/null || true
		echo 255 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || echo 1 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || true

		# Se houver LED fisico secundario de porta WAN (ex: Cudy WR3000 possui blue:internet e blue:wan), sincroniza tambem
		for sec_wan in /sys/class/leds/*:wan /sys/class/leds/wan; do
			[ -d "$sec_wan" ] || continue
			local sec_b="$(basename "$sec_wan")"
			[ "$sec_b" != "$inet_led" ] || continue
			echo netdev > "$sec_wan/trigger" 2>/dev/null || true
			echo "$active_dev" > "$sec_wan/device_name" 2>/dev/null || true
			echo 1 > "$sec_wan/link" 2>/dev/null || true
			echo 0 > "$sec_wan/rx" 2>/dev/null || true
			echo 0 > "$sec_wan/tx" 2>/dev/null || true
			[ -e "$sec_wan/mode" ] && echo link > "$sec_wan/mode" 2>/dev/null || true
			echo 1 > "$sec_wan/brightness" 2>/dev/null || echo 255 > "$sec_wan/brightness" 2>/dev/null || true
		done

		if [ -n "$alert_led" ] && [ -e "/sys/class/leds/$alert_led" ]; then
			echo none > "/sys/class/leds/$alert_led/trigger" 2>/dev/null || true
			echo 0 > "/sys/class/leds/$alert_led/brightness" 2>/dev/null || true
		fi
	else
		# Desconectado / sem cabo:
		if [ -n "$alert_led" ] && [ -e "/sys/class/leds/$alert_led" ]; then
			echo none > "/sys/class/leds/$inet_led/trigger" 2>/dev/null || true
			echo 0 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || true
			echo timer > "/sys/class/leds/$alert_led/trigger" 2>/dev/null || true
			echo 500 > "/sys/class/leds/$alert_led/delay_on" 2>/dev/null || true
			echo 500 > "/sys/class/leds/$alert_led/delay_off" 2>/dev/null || true
			echo 255 > "/sys/class/leds/$alert_led/brightness" 2>/dev/null || echo 1 > "/sys/class/leds/$alert_led/brightness" 2>/dev/null || true
		else
			echo none > "/sys/class/leds/$inet_led/trigger" 2>/dev/null || true
			echo 0 > "/sys/class/leds/$inet_led/brightness" 2>/dev/null || true
		fi

		for sec_wan in /sys/class/leds/*:wan /sys/class/leds/wan; do
			[ -d "$sec_wan" ] || continue
			local sec_b="$(basename "$sec_wan")"
			[ "$sec_b" != "$inet_led" ] || continue
			echo none > "$sec_wan/trigger" 2>/dev/null || true
			echo 0 > "$sec_wan/brightness" 2>/dev/null || true
		done
	fi

	local uci_dev="$(uci -q get system.led_internet.dev || echo "")"
	if [ "$uci_dev" != "$active_dev" ]; then
		uci -q set "system.led_internet.dev=$active_dev"
		uci commit system 2>/dev/null || true
	fi
}

get_led_hardware_info() {
	local model board wan_dev has_rgb rgb_multi_node rgb_trio_r rgb_trio_g rgb_trio_b p r_led r_base g_base
	local b_base cur_rgb_hex cur_effect cur_speed first_led led cur_trigger cur_brightness name sub type color
	local pwr_org_bri planet_org_bri port_num _led_p
	cleanup_orphan_leds
	model="$(cat /tmp/sysinfo/model 2>/dev/null || cat /proc/cpuinfo 2>/dev/null | awk -F': ' '/model name|machine|Hardware/{print $2; exit}' || echo 'ARK Router')"
	board="$(cat /tmp/sysinfo/board_name 2>/dev/null || echo 'generic')"
	wan_dev="$(get_active_online_wan_dev)"

	has_rgb=false
	rgb_multi_node=""
	rgb_trio_r=""
	rgb_trio_g=""
	rgb_trio_b=""

	local led_base="/sys/class/leds"
	[ -n "${ARK_ROOT}" ] && [ -d "${ARK_ROOT}/sys/class/leds" ] && led_base="${ARK_ROOT}/sys/class/leds"

	# 1. Checagem de nó RGB Multicolor nativo (multi_intensity)
	for p in "$led_base"/*/multi_intensity; do
		if [ -e "$p" ]; then
			has_rgb=true
			rgb_multi_node="$(basename "$(dirname "$p")")"
			break
		fi
	done

	# 2. Checagem de Trio RGB Discreto
	if [ "$has_rgb" = false ]; then
		for r_led in "$led_base"/*red* "$led_base"/*:r:* "$led_base"/*_r; do
			[ -d "$r_led" ] || continue
			r_base="$(basename "$r_led")"
			g_base="$(printf '%s' "$r_base" | sed 's/red/green/; s/:r:/:g:/; s/_r$/_b/')"
			b_base="$(printf '%s' "$r_base" | sed 's/red/blue/; s/:r:/:b:/; s/_r$/_b/')"
			if [ -d "$led_base/$g_base" ] && [ -d "$led_base/$b_base" ]; then
				has_rgb=true
				rgb_trio_r="$r_base"
				rgb_trio_g="$g_base"
				rgb_trio_b="$b_base"
				break
			fi
		done
	fi

	# 3. Checagem de Controlador RGB I2C (ex: AW21018 no Acer Predator Connect T7)
	if [ "$has_rgb" = false ] && [ -d "$led_base/aw21018_led" ]; then
		has_rgb=true
		rgb_multi_node="aw21018_led"
	fi

	cur_rgb_hex="$(uci -q get system.led_status.hex_color || echo '#00FF00')"
	cur_effect="$(uci -q get system.led_status.effect || echo 'breathe')"
	cur_speed="$(uci -q get system.led_status.speed || echo 'normal')"
	local topol="$(ark_led_detect_topology 2>/dev/null || echo TOPOLOGY_GPIO)"

	first_led=1
	printf '{"model":"%s","board":"%s","wan_dev":"%s","topology":"%s","has_rgb":%s,"rgb_multi_node":"%s","rgb_trio_r":"%s","current_rgb_hex":"%s","current_effect":"%s","current_speed":"%s","leds":[' \
		"$(json_escape "$model")" "$(json_escape "$board")" "$(json_escape "$wan_dev")" "$(json_escape "$topol")" "$has_rgb" "$(json_escape "$rgb_multi_node")" "$(json_escape "$rgb_trio_r")" "$(json_escape "$cur_rgb_hex")" "$(json_escape "$cur_effect")" "$(json_escape "$cur_speed")"

	for _led_p in "$led_base"/*; do
		[ -d "$_led_p" ] || continue
		led="${_led_p##*/}"

		if [ -n "$rgb_trio_g" ] && { [ "$led" = "$rgb_trio_g" ] || [ "$led" = "$rgb_trio_b" ]; }; then
			continue
		fi

		cur_trigger="$(cat "$led_base/$led/trigger" 2>/dev/null | grep -o '\[.*\]' | tr -d '[]' || echo 'none')"
		cur_brightness="$(cat "$led_base/$led/brightness" 2>/dev/null || echo '0')"

		name="$led"
		sub="LED Físico"
		type="generic"
		color="green"

		case "$led" in
			"aw21018_led")
				# Acer Predator Connect T7 - Controlador Dual RGB I2C (Frontal Fixo + Superior Pulsante)
				local aw_bri="$(cat "$led_base/aw21018_led/brightness" 2>/dev/null || echo 0)"
				local aw_front_trig="solid"
				local aw_top_trig="breathing"
				if [ "$aw_bri" = "0" ]; then
					aw_front_trig="none"
					aw_top_trig="none"
				fi
				local aw_color="green"
				if [ -n "$cur_rgb_hex" ] && [ "$cur_rgb_hex" != "#00FF00" ] && [ "$cur_rgb_hex" != "#00ff00" ]; then
					aw_color="rgb"
				fi

				# 1º Card: Painel Frontal (Verde Fixo)
				[ "$first_led" = 1 ] && first_led=0 || printf ','
				printf '{"sysfs":"%s","name":"%s","sub":"%s","type":"%s","color":"%s","trigger":"%s","brightness":%s,"hex_color":"%s"}' \
					"aw21018_front" "Painel Frontal (Verde Fixo)" "LED Frontal de Conectividade / Status" \
					"status_rgb" "$aw_color" "$aw_front_trig" "$aw_bri" "$cur_rgb_hex"

				# 2º Card: Painel Superior (Predator Shield - Verde Pulsante)
				printf ',{"sysfs":"%s","name":"%s","sub":"%s","type":"%s","color":"%s","trigger":"%s","brightness":%s,"hex_color":"%s"}' \
					"aw21018_top" "Painel Superior (Predator Shield - Verde Pulsante)" "Efeito Respiração / Iluminação Superior" \
					"status_rgb" "$aw_color" "$aw_top_trig" "$aw_bri" "$cur_rgb_hex"
				continue
				;;
			"d-link:orange:planet"|"d-link:orange:power"|*orange:wan*|*red:wan*|*amber:wan*|*orange:internet*|*red:internet*)
				# Bicolor/Alerta secundário: consolidado no card representativo para evitar duplicatas
				continue
				;;
			"$rgb_multi_node"|"$rgb_trio_r"|"rgb:status"|*rgb:status*)
				name="Status / Conexão (RGB)"
				sub="Painel Frontal Multi-Estado (Status, WAN e Cores)"
				type="status_rgb"
				color="rgb"
				;;
			*sfp*|*fiber*|*optical*|*pon*|*los*)
				name="Fibra Óptica (SFP/PON)"
				sub="Link óptico de alta velocidade"
				type="fiber"
				color="blue"
				;;
			*usb1*)
				name="Porta USB 1"
				sub="Armazenamento ou modem externo"
				type="usb"
				color="green"
				;;
			*usb2*)
				name="Porta USB 2"
				sub="Armazenamento ou modem externo"
				type="usb"
				color="green"
				;;
			*usb*)
				name="Porta USB"
				sub="Armazenamento ou modem externo"
				type="usb"
				color="green"
				;;
			*wps*)
				name="WPS (Pareamento)"
				sub="Conexão Wi-Fi protegida"
				type="wps"
				color="blue"
				;;
			*mobile*|*4g*|*5g_modem*|*lte*|*sim*)
				name="Modem Móvel (4G/5G)"
				sub="Conectividade celular"
				type="mobile"
				color="green"
				;;
			*mesh*)
				name="Rede Mesh"
				sub="Sincronização entre nós sem fio"
				type="mesh"
				color="blue"
				;;
			*wifi6*|*wlan6*|*6g*)
				name="Wi-Fi 6 GHz (Ultra Rápido)"
				sub="Faixa limpa de 6 GHz (Wi-Fi 6E/7)"
				type="wifi6g"
				color="blue"
				;;
			"mt76-phy0"|*mt76*phy0*)
				name="Wi-Fi 5 GHz (Ultra Rápido)"
				sub="MediaTek Filogic (802.11ax / Wi-Fi 6)"
				type="wifi5g"
				color="blue"
				;;
			"mt76-phy1"|*mt76*phy1*)
				name="Wi-Fi 2.4 GHz (Longo Alcance)"
				sub="MediaTek Filogic (802.11ax / Wi-Fi 6)"
				type="wifi2g"
				color="green"
				;;
			"ath10k-phy0"|*ath10k*|*ath11k-phy0*|*ath12k-phy0*)
				name="Wi-Fi 5 GHz (Ultra Rápido)"
				sub="Qualcomm Atheros (Até 1300+ Mbps)"
				type="wifi5g"
				color="blue"
				;;
			"ath9k-phy1"|*ath9k*|*ath11k-phy1*|*ath12k-phy1*)
				name="Wi-Fi 2.4 GHz (Longo Alcance)"
				sub="Qualcomm Atheros (Até 450 Mbps)"
				type="wifi2g"
				color="green"
				;;
			*rtw88*phy0*|*rtw89*phy0*)
				name="Wi-Fi 5 GHz (Ultra Rápido)"
				sub="Realtek (802.11ac/ax)"
				type="wifi5g"
				color="blue"
				;;
			*rtw88*phy1*|*rtw89*phy1*)
				name="Wi-Fi 2.4 GHz (Longo Alcance)"
				sub="Realtek (802.11n/ax)"
				type="wifi2g"
				color="green"
				;;
			"d-link:green:power")
				name="Power (Alimentação)"
				pwr_org_bri="$(cat /sys/class/leds/d-link:orange:power/brightness 2>/dev/null || echo 0)"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then
					sub="LED Bicolor (Verde: Operação Normal)"
					color="green"
				elif [ "$pwr_org_bri" -gt 0 ] 2>/dev/null; then
					sub="LED Bicolor (Laranja: Alerta / Boot)"
					color="orange"
					cur_brightness="$pwr_org_bri"
				else
					sub="LED Bicolor Verde / Laranja"
					color="green"
				fi
				type="power"
				;;
			"d-link:green:planet")
				name="Internet (Planet)"
				planet_org_bri="$(cat /sys/class/leds/d-link:orange:planet/brightness 2>/dev/null || echo 0)"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then
					sub="Conectividade WAN ($wan_dev) — Online"
					color="green"
				elif [ "$planet_org_bri" -gt 0 ] 2>/dev/null; then
					sub="Conectividade WAN ($wan_dev) — Sem Conexão / Alerta"
					color="orange"
					cur_brightness="$planet_org_bri"
				else
					sub="Conectividade WAN ($wan_dev)"
					color="green"
				fi
				type="internet"
				;;
			*blue:internet*|*blue*planet*)
				name="Internet (Planeta)"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then sub="Conectividade WAN ($wan_dev) — Online"; else sub="Conectividade WAN ($wan_dev) — Sem Conexão"; fi
				type="internet"
				color="blue"
				;;
			*white:internet*|*white*planet*|*white:wan*)
				name="Internet (Planeta / WAN)"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then sub="Conectividade WAN ($wan_dev) — Online"; else sub="Conectividade WAN ($wan_dev) — Sem Conexão"; fi
				type="internet"
				color="white"
				;;
			*green:wan*|*green:internet*|*green*planet*|*internet*|*planet*|*web*)
				name="Internet (Planeta / WAN)"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then sub="Conectividade WAN ($wan_dev) — Online"; else sub="Conectividade WAN ($wan_dev) — Sem Conexão"; fi
				type="internet"
				color="green"
				;;
			*blue:wan*)
				name="Porta WAN"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then sub="Link Ativo ($wan_dev)"; else sub="Sem Link"; fi
				type="internet"
				color="blue"
				;;
			*wan*)
				name="Porta WAN"
				if [ "$cur_brightness" -gt 0 ] 2>/dev/null; then sub="Link Ativo ($wan_dev)"; else sub="Sem Link"; fi
				type="internet"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
			*wifi2*|*wlan2*|*2g*)
				name="Wi-Fi 2.4 GHz"
				sub="LED do Painel Frontal (2.4 GHz)"
				type="wifi2g"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
			*wifi5*|*wlan5*|*5g*)
				name="Wi-Fi 5 GHz"
				sub="LED do Painel Frontal (5 GHz)"
				type="wifi5g"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
			*lan[1-8]*)
				port_num="$(printf '%s' "$led" | grep -o '[1-8]')"
				name="Porta LAN $port_num"
				sub="Atividade da porta local $port_num"
				type="lan"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
			*lan*|*ethernet*)
				name="Rede Local (LAN)"
				sub="Atividade de portas locais"
				type="lan"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
			*status*)
				name="Status / Conexão"
				sub="Alimentação e status do sistema"
				type="power"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
			*power*|*pwr*|*system*)
				name="Power / Sistema"
				sub="Alimentação e status do sistema"
				type="power"
				case "$led" in *blue*) color="blue";; *) color="green";; esac
				;;
		esac

		[ "$first_led" = 1 ] && first_led=0 || printf ','
		printf '{"sysfs":"%s","name":"%s","sub":"%s","type":"%s","color":"%s","trigger":"%s","brightness":%s,"hex_color":"%s"}' \
			"$(json_escape "$led")" "$(json_escape "$name")" "$(json_escape "$sub")" \
			"$(json_escape "$type")" "$(json_escape "$color")" "$(json_escape "$cur_trigger")" "$cur_brightness" \
			"$(json_escape "$cur_rgb_hex")"
	done
	printf ']}\n'
}

update_led_alert() {
	[ -f /etc/config/ark_led_alert_mode ] || return 0
	update_wan_led
}

apply_aw21018_leds() {
	local color="${1:-00ff00}"
	local top_mode="${2:-3}"    # 3 = autonomous hardware breathing (Acer OEM), 1 = fixo, 0 = apagado
	local front_mode="${3:-1}"  # 1 = fixo, 3 = breathing, 0 = apagado

	if command -v ark_led_set_effect >/dev/null 2>&1; then
		local top_effect="solid"
		[ "$top_mode" = "3" ] && top_effect="breathe"
		[ "$top_mode" = "2" ] && top_effect="blink"
		[ "$top_mode" = "0" ] && top_effect="off"

		local front_effect="solid"
		[ "$front_mode" = "3" ] && front_effect="breathe"
		[ "$front_mode" = "2" ] && front_effect="blink"
		[ "$front_mode" = "0" ] && front_effect="off"

		ark_led_calibrate_curves
		ark_led_set_effect "front" "$color" "$front_effect"
		ark_led_set_effect "top" "$color" "$top_effect"
		return 0
	fi

	local clean_hex="$(printf '%s' "$color" | tr -d '#' | tr 'A-Z' 'a-z')"
	[ -n "$clean_hex" ] || clean_hex="00ff00"

	[ -d "/sys/class/leds/aw21018_led" ] || return 0
	[ -x /etc/init.d/ledd ] && { /etc/init.d/ledd stop >/dev/null 2>&1 || true; /etc/init.d/ledd disable >/dev/null 2>&1 || true; }

	# Calibra curva de respiracao senoidal suave continua (T0=5 ~2s subida, T1=0, T2=5 ~2s descida, T3=0)
	echo "50 50" > "/sys/class/leds/aw21018_led/breath_time" 2>/dev/null || true
	echo "100 100" > "/sys/class/leds/aw21018_led/blink_time" 2>/dev/null || true

	# Inicializa monitor de portas NIC ark-port-ledd (se disponivel)
	if [ -x /etc/init.d/ark-port-ledd ]; then
		/etc/init.d/ark-port-ledd enable >/dev/null 2>&1 || true
		/etc/init.d/ark-port-ledd start >/dev/null 2>&1 || true
	fi

	if [ "$front_mode" = "0" ]; then
		echo "1 0 1" > "/sys/class/leds/aw21018_led/led" 2>/dev/null || true
	else
		echo "1 $clean_hex $front_mode" > "/sys/class/leds/aw21018_led/led" 2>/dev/null || true
	fi

	if [ "$top_mode" = "0" ]; then
		echo "0 0 1" > "/sys/class/leds/aw21018_led/led" 2>/dev/null || true
	else
		# Target 0 (Mask/Shield) gravado por ultimo para preservar modo autonomo no registrador 0x8b
		echo "0 $clean_hex $top_mode" > "/sys/class/leds/aw21018_led/led" 2>/dev/null || true
	fi
}

set_led_rgb_color() {
	local wan_dev clean_color r_hex g_hex b_hex p hw_byte0 hw_byte1 hw_byte2 r_led r_val g_val b_val hex_display clean_hex
	local raw_color="${1:-#00FF00}"
	local chosen_effect="${2:-}"
	local chosen_speed="${3:-}"
	if command -v ark_led_apply_preset >/dev/null 2>&1; then
		ark_led_normalize_hex "$raw_color"
		[ -z "$chosen_speed" ] || ark_led_set_speed "$chosen_speed" >/dev/null 2>&1
		ark_led_apply_preset custom "$raw_color" "$chosen_effect" "$chosen_speed" >/dev/null 2>&1
		local cur_eff="$(uci -q get system.led_status.effect || echo 'breathe')"
		local cur_spd="$(uci -q get system.led_status.speed || echo 'normal')"
		printf '{"success":true,"hex":"%s","r":%d,"g":%d,"b":%d,"hw_intensity":"%d %d %d","effect":"%s","speed":"%s"}\n' \
			"$hex_display" "$r_val" "$g_val" "$b_val" "$r_val" "$g_val" "$b_val" "$cur_eff" "$cur_spd"
		return 0
	fi

	rm -f /etc/config/ark_led_alert_mode /etc/hotplug.d/iface/99-ark-led-alert /etc/hotplug.d/net/99-ark-led-alert
	wan_dev="$(get_active_online_wan_dev)"

	clean_color="$(printf '%s' "$raw_color" | tr 'A-Z' 'a-z' | tr -d '#, ')"
	r_val=0; g_val=255; b_val=0
	hex_display="#00FF00"

	case "$clean_color" in
		green|verde)
			r_val=0; g_val=255; b_val=0; hex_display="#00FF00" ;;
		red|vermelho)
			r_val=255; g_val=0; b_val=0; hex_display="#FF0000" ;;
		blue|azul)
			r_val=0; g_val=0; b_val=255; hex_display="#0000FF" ;;
		cyan|ciano)
			r_val=0; g_val=229; b_val=255; hex_display="#00E5FF" ;;
		purple|roxo|magenta)
			r_val=139; g_val=92; b_val=246; hex_display="#8B5CF6" ;;
		yellow|amarelo|amber|ambar)
			r_val=245; g_val=158; b_val=11; hex_display="#F59E0B" ;;
		white|branco)
			r_val=255; g_val=255; b_val=255; hex_display="#FFFFFF" ;;
		orange|laranja)
			r_val=255; g_val=128; b_val=0; hex_display="#FF8000" ;;
		pink|rosa)
			r_val=236; g_val=72; b_val=153; hex_display="#EC4899" ;;
		[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f])
			hex_display="#$(printf '%s' "$clean_color" | tr 'a-z' 'A-Z')"
			r_hex="$(printf '%s' "$clean_color" | cut -c1-2)"
			g_hex="$(printf '%s' "$clean_color" | cut -c3-4)"
			b_hex="$(printf '%s' "$clean_color" | cut -c5-6)"
			r_val="$(printf '%d' "0x$r_hex" 2>/dev/null || echo 0)"
			g_val="$(printf '%d' "0x$g_hex" 2>/dev/null || echo 0)"
			b_val="$(printf '%d' "0x$b_hex" 2>/dev/null || echo 0)"
			;;
		*)
			if [ -n "$2" ] && [ -n "$3" ]; then
				r_val="$(printf '%d' "$1" 2>/dev/null || echo 0)"
				g_val="$(printf '%d' "$2" 2>/dev/null || echo 0)"
				b_val="$(printf '%d' "$3" 2>/dev/null || echo 0)"
				hex_display="$(printf '#%02X%02X%02X' "$r_val" "$g_val" "$b_val")"
			fi
			;;
	esac

	[ "$r_val" -gt 255 ] && r_val=255; [ "$r_val" -lt 0 ] && r_val=0
	[ "$g_val" -gt 255 ] && g_val=255; [ "$g_val" -lt 0 ] && g_val=0
	[ "$b_val" -gt 255 ] && b_val=255; [ "$b_val" -lt 0 ] && b_val=0

	local rgb_multi_node=""
	local rgb_trio_r=""
	local rgb_trio_g=""
	local rgb_trio_b=""
	for p in /sys/class/leds/*/multi_intensity; do
		if [ -e "$p" ]; then
			rgb_multi_node="$(basename "$(dirname "$p")")"
			break
		fi
	done
	[ -n "$rgb_multi_node" ] || [ ! -e /sys/class/leds/rgb:status ] || rgb_multi_node="rgb:status"

	local mc_order="rgb"
	if [ -n "$rgb_multi_node" ] && [ -e "/sys/class/leds/$rgb_multi_node/multi_index" ]; then
		case "$(cat "/sys/class/leds/$rgb_multi_node/multi_index" 2>/dev/null)" in
			*green*red*blue*) mc_order="grb" ;;
			*blue*green*red*) mc_order="bgr" ;;
			*) mc_order="rgb" ;;
		esac
	fi
	if [ "$mc_order" = "grb" ]; then
		hw_byte0="$g_val"; hw_byte1="$r_val"; hw_byte2="$b_val"
	elif [ "$mc_order" = "bgr" ]; then
		hw_byte0="$b_val"; hw_byte1="$g_val"; hw_byte2="$r_val"
	else
		hw_byte0="$r_val"; hw_byte1="$g_val"; hw_byte2="$b_val"
	fi

	if [ -z "$rgb_multi_node" ]; then
		for r_led in /sys/class/leds/*red* /sys/class/leds/*:r:* /sys/class/leds/*_r; do
			[ -d "$r_led" ] || continue
			local r_b="$(basename "$r_led")"
			local g_b="$(printf '%s' "$r_b" | sed 's/red/green/; s/:r:/:g:/; s/_r$/_g/')"
			local b_b="$(printf '%s' "$r_b" | sed 's/red/blue/; s/:r:/:b:/; s/_r$/_b/')"
			if [ -d "/sys/class/leds/$g_b" ] && [ -d "/sys/class/leds/$b_b" ]; then
				rgb_trio_r="$r_b"
				rgb_trio_g="$g_b"
				rgb_trio_b="$b_b"
				break
			fi
		done
	fi

	if [ -d "/sys/class/leds/aw21018_led" ]; then
		local clean_hex="$(printf '%s' "$hex_display" | tr -d '#' | tr 'A-Z' 'a-z')"
		[ -n "$clean_hex" ] || clean_hex="00ff00"
		apply_aw21018_leds "$clean_hex" 3 1

		[ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
		uci -q set "system.led_status.name=Iluminação RGB (AW21018)"
		uci -q set "system.led_status.sysfs=aw21018_led"
		uci -q set "system.led_status.hex_color=$hex_display"
		uci -q set "system.led_status.enabled=1"
		uci -q set "system.led_status.default=1"
		uci commit system
	elif [ -n "$rgb_multi_node" ]; then
		[ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
		uci -q set "system.led_status.name=Status / Conexão (RGB)"
		uci -q set "system.led_status.sysfs=$rgb_multi_node"
		uci -q set "system.led_status.trigger=netdev"
		uci -q set "system.led_status.dev=$wan_dev"
		uci -q set "system.led_status.mode=link"
		uci -q set "system.led_status.color_red=$hw_byte0"
		uci -q set "system.led_status.color_green=$hw_byte1"
		uci -q set "system.led_status.color_blue=$hw_byte2"
		uci -q set "system.led_status.hex_color=$hex_display"
		uci -q set "system.led_status.default=1"
		uci commit system
		/etc/init.d/led restart >/dev/null 2>&1 || true

		echo "$hw_byte0 $hw_byte1 $hw_byte2" > "/sys/class/leds/$rgb_multi_node/multi_intensity" 2>/dev/null || true
		echo 1 > "/sys/class/leds/$rgb_multi_node/link" 2>/dev/null || true
		echo 0 > "/sys/class/leds/$rgb_multi_node/rx" 2>/dev/null || true
		echo 0 > "/sys/class/leds/$rgb_multi_node/tx" 2>/dev/null || true
		echo 255 > "/sys/class/leds/$rgb_multi_node/brightness" 2>/dev/null || true
	elif [ -n "$rgb_trio_r" ]; then
		[ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
		uci -q set "system.led_status.name=Status / Conexão (RGB)"
		uci -q set "system.led_status.sysfs=$rgb_trio_r"
		uci -q set "system.led_status.hex_color=$hex_display"
		uci commit system
		echo "$r_val" > "/sys/class/leds/$rgb_trio_r/brightness" 2>/dev/null || true
		echo "$g_val" > "/sys/class/leds/$rgb_trio_g/brightness" 2>/dev/null || true
		echo "$b_val" > "/sys/class/leds/$rgb_trio_b/brightness" 2>/dev/null || true
	fi

	printf '{"success":true,"hex":"%s","r":%d,"g":%d,"b":%d,"hw_intensity":"%s %s %s"}\n' \
		"$hex_display" "$r_val" "$g_val" "$b_val" "$hw_byte0" "$hw_byte1" "$hw_byte2"
}

set_led_preset() {
	local preset wan_dev inet_led alert_led sec led wf_led p cand cand_pwr _led_p _wf_p
	preset="${1:-smart}"
	cleanup_orphan_leds

	if command -v ark_led_apply_preset >/dev/null 2>&1; then
		ark_led_apply_preset "$preset"
		return 0
	fi

	wan_dev="$(get_active_online_wan_dev)"
	inet_led="$(get_internet_led_sysfs || echo "")"
	alert_led="$(get_internet_alert_led_sysfs || echo "")"

	case "$preset" in
		night)
			rm -f /etc/config/ark_led_alert_mode /etc/hotplug.d/iface/99-ark-led-alert /etc/hotplug.d/net/99-ark-led-alert
			for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
				uci -q set "system.$sec.trigger=none"
				uci -q set "system.$sec.default=0"
			done
			uci commit system
			/etc/init.d/led restart >/dev/null 2>&1 || true
			for _led_p in /sys/class/leds/*; do
				[ -d "$_led_p" ] || continue
				led="${_led_p##*/}"
				echo none > "/sys/class/leds/$led/trigger" 2>/dev/null || true
				echo 0 > "/sys/class/leds/$led/brightness" 2>/dev/null || true
			done
			if [ -d "/sys/class/leds/aw21018_led" ]; then
				apply_aw21018_leds "000000" 0 0
				uci -q set "system.led_status.enabled=0" 2>/dev/null || true
				uci commit system 2>/dev/null || true
			fi
			;;
		alert)
			mkdir -p /etc/config /etc/hotplug.d/iface /etc/hotplug.d/net
			touch /etc/config/ark_led_alert_mode
			cat << 'EOF' > /etc/hotplug.d/iface/99-ark-led-alert
#!/bin/sh
[ -f /etc/config/ark_led_alert_mode ] || exit 0
/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &
EOF
			chmod +x /etc/hotplug.d/iface/99-ark-led-alert

			cat << 'EOF' > /etc/hotplug.d/net/99-ark-led-alert
#!/bin/sh
[ -f /etc/config/ark_led_alert_mode ] || exit 0
/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &
EOF
			chmod +x /etc/hotplug.d/net/99-ark-led-alert

			# LEDs Wi-Fi ficam discretos/apagados no modo alerta em todos os fabricantes
			for _wf_p in /sys/class/leds/*; do
				[ -d "$_wf_p" ] || continue
				wf_led="${_wf_p##*/}"
				case "$wf_led" in
					*wifi*|*wlan*|*phy*|*2g*|*5g*|*6g*)
						echo 0 > "/sys/class/leds/$wf_led/brightness" 2>/dev/null || true
						;;
				esac
			done

			if [ -d "/sys/class/leds/aw21018_led" ]; then
				apply_aw21018_leds "ff0000" 3 1
			fi

			uci commit system 2>/dev/null || true
			update_wan_led
			;;
		default|smart|*)
			rm -f /etc/config/ark_led_alert_mode /etc/hotplug.d/iface/99-ark-led-alert /etc/hotplug.d/net/99-ark-led-alert
			
			if [ "$preset" = "default" ]; then
				for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
					uci -q delete "system.$sec"
				done
			fi

			if [ -d "/sys/class/leds/aw21018_led" ]; then
				local cur_col="$(uci -q get system.led_status.hex_color || echo '#00FF00')"
				local raw_hex="$(printf '%s' "$cur_col" | tr -d '#' | tr 'A-Z' 'a-z')"
				[ -n "$raw_hex" ] || raw_hex="00ff00"
				apply_aw21018_leds "$raw_hex" 3 1

				[ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
				uci -q set "system.led_status.name=Iluminação RGB (AW21018)"
				uci -q set "system.led_status.sysfs=aw21018_led"
				uci -q set "system.led_status.hex_color=$cur_col"
				uci -q set "system.led_status.enabled=1"
				uci -q set "system.led_status.default=1"
			fi

			local rgb_multi_cand=""
			for p in /sys/class/leds/*/multi_intensity; do
				if [ -e "$p" ]; then
					rgb_multi_cand="$(basename "$(dirname "$p")")"
					break
				fi
			done
			[ -n "$rgb_multi_cand" ] || [ ! -e /sys/class/leds/rgb:status ] || rgb_multi_cand="rgb:status"
			if [ -n "$rgb_multi_cand" ]; then
				[ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
				uci -q set "system.led_status.name=Status / Conexão (RGB)"
				uci -q set "system.led_status.sysfs=$rgb_multi_cand"
				uci -q set "system.led_status.trigger=netdev"
				uci -q set "system.led_status.dev=$wan_dev"
				uci -q set "system.led_status.mode=link"
				# WS2812B sysfs: multi_index é red green blue. Verde puro é 0 255 0
				uci -q set "system.led_status.color_red=0"
				uci -q set "system.led_status.color_green=255"
				uci -q set "system.led_status.color_blue=0"
				uci -q set "system.led_status.hex_color=#00FF00"
				uci -q set "system.led_status.default=1"
			fi

			local w5_led=""
			for cand in mt76-phy0 ath10k-phy0 ath11k-phy0 ath12k-phy0 blue:wifi5 green:wifi5 white:wifi5 wifi5 wlan5g wlan-5g 5g wlan5 wifi-5g; do
				if [ -e "/sys/class/leds/$cand" ]; then w5_led="$cand"; break; fi
			done
			if [ -z "$w5_led" ]; then
				for p in /sys/class/leds/*wifi5* /sys/class/leds/*wlan5* /sys/class/leds/*5g* /sys/class/leds/*5ghz*; do
					[ -e "$p" ] || continue
					w5_led="$(basename "$p")"
					break
				done
			fi
			if [ -z "$w5_led" ]; then
				for p in /sys/class/leds/*phy0*; do
					[ -e "$p" ] || continue
					w5_led="$(basename "$p")"
					break
				done
			fi
			if [ -n "$w5_led" ]; then
				[ -n "$(uci -q get system.led_wifi5g)" ] || uci -q set system.led_wifi5g=led
				uci -q set "system.led_wifi5g.name=Wi-Fi 5 GHz (Ultra Rápido)"
				uci -q set "system.led_wifi5g.sysfs=$w5_led"
				uci -q set "system.led_wifi5g.trigger=default-on"
				uci -q set "system.led_wifi5g.default=1"
			fi

			local w2_led=""
			for cand in mt76-phy1 ath9k-phy1 ath11k-phy1 ath12k-phy1 blue:wifi2 green:wifi2 white:wifi2 wifi2 wlan2g wlan-2g 2g wlan2 wifi-2g; do
				if [ -e "/sys/class/leds/$cand" ]; then w2_led="$cand"; break; fi
			done
			if [ -z "$w2_led" ]; then
				for p in /sys/class/leds/*wifi2* /sys/class/leds/*wlan2* /sys/class/leds/*2g* /sys/class/leds/*2ghz*; do
					[ -e "$p" ] || continue
					w2_led="$(basename "$p")"
					break
				done
			fi
			if [ -z "$w2_led" ]; then
				for p in /sys/class/leds/*phy1*; do
					[ -e "$p" ] || continue
					w2_led="$(basename "$p")"
					break
				done
			fi
			if [ -z "$w2_led" ] && [ -z "$w5_led" ]; then
				for p in /sys/class/leds/*wlan* /sys/class/leds/*wifi*; do
					[ -e "$p" ] || continue
					w2_led="$(basename "$p")"
					break
				done
			fi
			if [ -n "$w2_led" ]; then
				[ -n "$(uci -q get system.led_wifi2g)" ] || uci -q set system.led_wifi2g=led
				uci -q set "system.led_wifi2g.name=Wi-Fi 2.4 GHz (Longo Alcance)"
				uci -q set "system.led_wifi2g.sysfs=$w2_led"
				uci -q set "system.led_wifi2g.trigger=default-on"
				uci -q set "system.led_wifi2g.default=1"
			fi

			local w6_led=""
			for cand in blue:wifi6 green:wifi6 white:wifi6 wifi6 wlan6g wlan-6g 6g; do
				if [ -e "/sys/class/leds/$cand" ]; then w6_led="$cand"; break; fi
			done
			if [ -z "$w6_led" ]; then
				for p in /sys/class/leds/*wifi6* /sys/class/leds/*wlan6* /sys/class/leds/*6g* /sys/class/leds/*6ghz* /sys/class/leds/*phy2*; do
					[ -e "$p" ] || continue
					w6_led="$(basename "$p")"
					break
				done
			fi
			if [ -n "$w6_led" ]; then
				[ -n "$(uci -q get system.led_wifi6g)" ] || uci -q set system.led_wifi6g=led
				uci -q set "system.led_wifi6g.name=Wi-Fi 6 GHz (Ultra Rápido)"
				uci -q set "system.led_wifi6g.sysfs=$w6_led"
				uci -q set "system.led_wifi6g.trigger=default-on"
				uci -q set "system.led_wifi6g.default=1"
			fi

			# Power / Status LED (Compatibilidade Universal: TP-Link, GL.iNet, Netgear, Cudy, D-Link, Asus, Xiaomi, RPi, etc.)
			local pwr_led=""
			for cand_pwr in \
				"d-link:green:power" "green:power" "blue:power" "white:power" \
				"green:status" "blue:status" "white:status" \
				"power" "status" "pwr" "act" "system"; do
				if [ -e "/sys/class/leds/$cand_pwr" ]; then
					pwr_led="$cand_pwr"
					break
				fi
			done
			if [ -z "$pwr_led" ]; then
				for p in /sys/class/leds/*power* /sys/class/leds/*status* /sys/class/leds/*system* /sys/class/leds/*pwr* /sys/class/leds/*act*; do
					[ -e "$p" ] || continue
					local pb="$(basename "$p")"
					case "$pb" in
						*orange*|*red*|*amber*|*fail*) continue ;;
						*) pwr_led="$pb"; break ;;
					esac
				done
			fi
			if [ -n "$pwr_led" ]; then
				[ -n "$(uci -q get system.led_power)" ] || uci -q set system.led_power=led
				uci -q set "system.led_power.name=Power / Status"
				uci -q set "system.led_power.sysfs=$pwr_led"
				uci -q set "system.led_power.trigger=default-on"
				uci -q set "system.led_power.default=1"
			fi

			# Internet / Planet LED (Cudy WR3000, D-Link DGL-5500, etc.)
			# ESTRITAMENTE mode 'link' para ligar FIXO (sem piscar freneticamente com pacotes)
			if [ -n "$inet_led" ] && [ "$inet_led" != "$rgb_multi_cand" ] && [ "$inet_led" != "rgb:status" ]; then
				[ -n "$(uci -q get system.led_internet)" ] || uci -q set system.led_internet=led
				uci -q set "system.led_internet.name=Internet (Planeta / WAN)"
				uci -q set "system.led_internet.sysfs=$inet_led"
				uci -q set "system.led_internet.trigger=netdev"
				uci -q set "system.led_internet.dev=$wan_dev"
				uci -q set "system.led_internet.mode=link"
				uci -q set "system.led_internet.default=1"
			fi
			if [ -n "$alert_led" ]; then
				uci -q delete system.led_internet_orange 2>/dev/null || true
				echo none > "/sys/class/leds/$alert_led/trigger" 2>/dev/null || true
				echo 0 > "/sys/class/leds/$alert_led/brightness" 2>/dev/null || true
			fi

			uci commit system
			/etc/init.d/led restart >/dev/null 2>&1 || true

			# Resposta visual imediata no hardware
			if [ -d "/sys/class/leds/aw21018_led" ]; then
				local cur_col="$(uci -q get system.led_status.hex_color || echo '#00FF00')"
				local raw_hex="$(printf '%s' "$cur_col" | tr -d '#' | tr 'A-Z' 'a-z')"
				[ -n "$raw_hex" ] || raw_hex="00ff00"
				apply_aw21018_leds "$raw_hex" 3 1
			fi
			update_wan_led
			;;
	esac

	printf '{"success":true,"preset":"%s"}\n' "$preset"
}

get_led_status() {
	local first_s sec sysfs trigger
	cleanup_orphan_leds
	first_s=1
	printf '{'
	for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
		sysfs="$(uci -q get "system.$sec.sysfs" || true)"
		trigger="$(uci -q get "system.$sec.trigger" || true)"
		[ "$first_s" = 1 ] && first_s=0 || printf ','
		printf '"%s":{"sysfs":"%s","trigger":"%s"}' \
			"$(json_escape "$sec")" "$(json_escape "$sysfs")" "$(json_escape "$trigger")"
	done
	printf '}\n'
}

detect_hardware_silicon_profile() {
	local haystack meminfo_file="/proc/meminfo" _wed_dir
	[ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/proc/meminfo" ] && meminfo_file="${ARK_ROOT}/proc/meminfo"
	silicon_model="$(cat /tmp/sysinfo/model 2>/dev/null || cat /proc/cpuinfo 2>/dev/null | awk -F': ' '/model name|machine|Hardware/{print $2; exit}' || echo 'ARK Router')"
	silicon_board="$(cat /tmp/sysinfo/board_name 2>/dev/null || echo 'generic')"
	silicon_target="$(grep 'DISTRIB_TARGET' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo '')"
	silicon_compat="$(cat /proc/device-tree/compatible 2>/dev/null | tr '\0' ' ' || echo '')"
	silicon_cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
	silicon_cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	[ "$silicon_cpu_cores" -ge 1 ] 2>/dev/null || silicon_cpu_cores=1
	silicon_mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' "$meminfo_file" 2>/dev/null || echo 262144)"
	[ -n "$silicon_mem_total_kb" ] && [ "$silicon_mem_total_kb" -gt 0 ] 2>/dev/null || silicon_mem_total_kb=262144
	silicon_mem_total_mb=$((silicon_mem_total_kb / 1024))

	# RAM Tier
	if [ "$silicon_mem_total_mb" -lt 128 ]; then
		silicon_ram_tier="ultra_low"
		silicon_ram_tier_desc="Ultra-Leve (< 128 MB)"
	elif [ "$silicon_mem_total_mb" -lt 256 ]; then
		silicon_ram_tier="low"
		silicon_ram_tier_desc="Econômica (128 MB - 256 MB)"
	elif [ "$silicon_mem_total_mb" -lt 512 ]; then
		silicon_ram_tier="standard"
		silicon_ram_tier_desc="Padrão (256 MB - 512 MB)"
	elif [ "$silicon_mem_total_mb" -lt 1024 ]; then
		silicon_ram_tier="high"
		silicon_ram_tier_desc="Alto Desempenho (512 MB - 1 GB)"
	else
		silicon_ram_tier="extreme"
		silicon_ram_tier_desc="Extrema (1 GB+)"
	fi

	# Multicore
	if [ "$silicon_cpu_cores" -ge 2 ]; then
		silicon_multicore=1
	else
		silicon_multicore=0
	fi

	# Silicon Family
	haystack="$(printf '%s %s %s %s %s' "$silicon_board" "$silicon_model" "$silicon_target" "$silicon_compat" "$silicon_cpu_arch" | tr 'A-Z' 'a-z')"
	silicon_hw_offload_capable=0
	silicon_wed_capable=0

	case "$haystack" in
		*mt7988*|*filogic-880*)
			silicon_class="mediatek_filogic"
			silicon_name="MediaTek Filogic 880 (MT7988 Quad-Core 1.8 GHz)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="Filogic 880 (PPE v3 + WED 10GbE)"
			;;
		*mt7986*|*filogic-830*|*predator-w6x*)
			silicon_class="mediatek_filogic"
			silicon_name="MediaTek Filogic 830 (MT7986 Quad-Core 2.0 GHz)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="Filogic 830 (PPE v2 + WED 2.5GbE)"
			;;
		*mt7981*|*filogic-820*|*wr3000*)
			silicon_class="mediatek_filogic"
			silicon_name="MediaTek Filogic 820 (MT7981 Dual-Core 1.3 GHz)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="Filogic 820 (PPE v2 + WED Gigabit)"
			;;
		*mt7622*)
			silicon_class="mediatek_filogic"
			silicon_name="MediaTek MT7622 (Dual-Core 1.35 GHz)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="MediaTek MT7622 (PPE + WED)"
			;;
		*mt7621*)
			silicon_class="mediatek_mips"
			silicon_name="MediaTek MT7621A (Dual-Core 4T 880 MHz)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="MT7621A (PPE v1 HW NAT + Multicore)"
			;;
		*predator-t7*|*connect-t7*|*ipq5332*|*ipq5322*)
			silicon_class="qualcomm_ipq"
			silicon_name="Qualcomm IPQ5332 (Acer Predator Connect T7)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="Qualcomm IPQ5332 (PPE Offload + Wi-Fi 7 BE11000)"
			;;
		*ipq53*|*qualcommax*|*ipq807*|*ipq60*|*ipq50*|*ipq9574*|*ipq9554*)
			silicon_class="qualcomm_ipq"
			silicon_name="Qualcomm IPQ (ARMv8 Multicore High-Speed)"
			silicon_hw_offload_capable=1
			silicon_tuning_profile="Qualcomm IPQ (SFE / Flowtable Multicore)"
			;;
		*ipq4018*|*ipq4019*|*ipq40xx*)
			silicon_class="qualcomm_ipq"
			silicon_name="Qualcomm IPQ4019 / Dakota (Quad-Core 717 MHz)"
			silicon_tuning_profile="Qualcomm IPQ40xx (Quad-Core SFE / RPS)"
			;;
		*x86_64*|*i386*|*i686*|*x86/*|*virtualbox*|*qemu*|*kvm*|*vmware*)
			silicon_class="x86_pc"
			silicon_name="x86_64 / PC / Servidor / Máquina Virtual"
			silicon_tuning_profile="x86_64 (Multiqueue NICs + BBR + Buffer Extremo)"
			;;
		*rk3588*|*rk3568*|*rk3566*|*rk3399*|*rk3328*|*nanopi*)
			silicon_class="rockchip_arm"
			silicon_name="Rockchip ARM (NanoPi / SBC Alta Performance)"
			silicon_tuning_profile="Rockchip ARM (GMAC Multiqueue + Big.LITTLE)"
			;;
		*bcm2711*|*bcm2712*|*rpi-4*|*rpi-5*|*raspberrypi*)
			silicon_class="broadcom_arm"
			silicon_name="Raspberry Pi / Broadcom ARM"
			silicon_tuning_profile="Broadcom ARM (Multicore Fastpath)"
			;;
		*bcm4908*|*bcm4912*)
			silicon_class="broadcom_arm"
			silicon_name="Broadcom BCM4908 / BCM4912 (Quad-Core ARM)"
			silicon_tuning_profile="Broadcom High-End (Multicore Fastpath)"
			;;
		*qca9558*|*qca9531*|*qca9563*|*ar9344*|*ar71xx*|*ath79*|*mt7620*|*mt7628*)
			silicon_class="mips_legacy"
			silicon_name="MIPS Legado / Recursos Compactos"
			silicon_tuning_profile="MIPS Legado (Memória Enxuta + Fastpath Software)"
			;;
		*)
			if [ "$silicon_multicore" = 1 ]; then
				silicon_class="generic_multicore"
				silicon_name="Arquitetura Universal Multicore ($silicon_cpu_arch)"
				silicon_tuning_profile="Universal Multicore (Flowtable + RPS)"
			else
				silicon_class="generic_embedded"
				silicon_name="Arquitetura Universal Embarcada ($silicon_cpu_arch)"
				silicon_tuning_profile="Universal Embarcado (Flowtable Software)"
			fi
			;;
	esac

	# Check for kernel debugfs/sysfs PPE or WED
	if [ -e /sys/kernel/debug/ppe0 ] || [ -e /sys/kernel/debug/ppe1 ]; then
		silicon_hw_offload_capable=1
	fi
	if [ -d /sys/kernel/debug/wed0 ] || [ -d /sys/kernel/debug/wed1 ]; then
		silicon_wed_capable=1
	else
		for _wed_dir in /sys/devices/platform/soc/*wed*; do
			if [ -d "$_wed_dir" ]; then
				silicon_wed_capable=1
				break
			fi
		done
	fi
}

system_hardware_auto_tune() {
	local sqm_active mwan3_active vpn_active nlbwmon_active storage_active heavy_daemon_active s mwan_enabled_count iface sys_net_dir vpn_dev services_detected
	local effective_ram_tier mem_avail_kb mem_avail_mb offload_reason irq_action rps_mask rps_f sysctl_dir ct_max rmem wmem backlog
	local vfs_cache dirty dirty_bg dns_cache budget budget_usecs rps_entries w_sec cur_dns_cache services_json old_ifs svc
	detect_hardware_silicon_profile

	# --- 1. Varredura de Serviços Ativos (Context-Aware Matrix) ---
	sqm_active=0
	mwan3_active=0
	vpn_active=0
	nlbwmon_active=0
	storage_active=0
	heavy_daemon_active=0

	# 1.1 SQM / CAKE
	if [ -f /etc/config/sqm ] || [ -n "${ARK_ROOT}" -a -f "${ARK_ROOT}/etc/config/sqm" ] || [ -n "${UCI_CONFIG_DIR}" -a -f "${UCI_CONFIG_DIR}/sqm" ]; then
		for s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([a-zA-Z0-9_]*\)=queue$/\1/p'); do
			[ "$(uci -q get "sqm.$s.enabled")" = "1" ] && sqm_active=1
		done
	fi

	# 1.2 Multi-WAN (mwan3)
	if [ -f /etc/config/mwan3 ] || [ -n "${ARK_ROOT}" -a -f "${ARK_ROOT}/etc/config/mwan3" ] || [ -n "${UCI_CONFIG_DIR}" -a -f "${UCI_CONFIG_DIR}/mwan3" ]; then
		mwan_enabled_count=0
		for iface in $(uci -q show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
			[ "$(uci -q get "mwan3.$iface.enabled")" = "1" ] && mwan_enabled_count=$((mwan_enabled_count + 1))
		done
		[ "$mwan_enabled_count" -ge 2 ] && mwan3_active=1
	fi

	# 1.3 VPNs (WireGuard / OpenVPN / ZeroTier)
	sys_net_dir="/sys/class/net"
	[ -n "${ARK_ROOT}" ] && [ -d "${ARK_ROOT}/sys/class/net" ] && sys_net_dir="${ARK_ROOT}/sys/class/net"
	for vpn_dev in "$sys_net_dir"/wg* "$sys_net_dir"/tun* "$sys_net_dir"/zt*; do
		[ -d "$vpn_dev" ] && vpn_active=1 && break
	done
	if [ "$vpn_active" = 0 ]; then
		if uci -q show network 2>/dev/null | grep -q 'proto=.wireguard.'; then
			vpn_active=1
		elif [ "$(uci -q get zerotier.sample_config.enabled 2>/dev/null)" = "1" ] || [ "$(uci -q get zerotier.@zerotier[0].enabled 2>/dev/null)" = "1" ]; then
			vpn_active=1
		elif uci -q show openvpn 2>/dev/null | grep -q 'enabled=.1.'; then
			vpn_active=1
		fi
	fi

	# 1.4 Monitor de Tráfego por Aparelho (nlbwmon)
	if pidof nlbwmon >/dev/null 2>&1 || [ -x /etc/init.d/nlbwmon ] || [ -f /etc/config/nlbwmon ] || [ -n "${ARK_ROOT}" -a -f "${ARK_ROOT}/etc/config/nlbwmon" ]; then
		nlbwmon_active=1
	fi

	# 1.5 Armazenamento / NAS / USB
	if pidof smbd >/dev/null 2>&1 || pidof nfsd >/dev/null 2>&1 || [ -f /etc/config/samba ] || [ -f /etc/config/samba4 ]; then
		storage_active=1
	elif grep -qE '/mnt/|/media/' /proc/mounts 2>/dev/null; then
		storage_active=1
	fi

	# 1.6 Daemons Pesados e Checagem de RAM Disponível
	if pidof AdGuardHome >/dev/null 2>&1 || [ -x /usr/bin/dockerd ] || pidof speedify >/dev/null 2>&1; then
		heavy_daemon_active=1
	fi

	# Lista de serviços detectados para retorno e auditoria
	services_detected=""
	[ "$sqm_active" = 1 ] && services_detected="${services_detected}sqm,"
	[ "$mwan3_active" = 1 ] && services_detected="${services_detected}mwan3,"
	[ "$vpn_active" = 1 ] && services_detected="${services_detected}vpn,"
	[ "$nlbwmon_active" = 1 ] && services_detected="${services_detected}nlbwmon,"
	[ "$storage_active" = 1 ] && services_detected="${services_detected}storage,"
	[ "$heavy_daemon_active" = 1 ] && services_detected="${services_detected}heavy_daemons,"
	if ark_is_hub_mode 2>/dev/null; then
		services_detected="${services_detected}hub_mode,"
	elif ark_is_satellite_or_ap; then
		services_detected="${services_detected}ap_mode,"
	fi
	services_detected="${services_detected%,}"

	# --- 2. Proteção de Memória Real (MemAvailable) ---
	effective_ram_tier="$silicon_ram_tier"
	mem_avail_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_avail_mb=$((mem_avail_kb / 1024))
	if [ "$heavy_daemon_active" = 1 ] || { [ "$mem_avail_mb" -gt 0 ] && [ "$mem_avail_mb" -lt 80 ]; }; then
		case "$silicon_ram_tier" in
			extreme) effective_ram_tier="high" ;;
			high) effective_ram_tier="standard" ;;
			standard) effective_ram_tier="low" ;;
		esac
	fi

	# --- 3. Flow Offloading ---
	local flow_user_disabled="$(uci -q get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)"
	if ark_is_hub_mode 2>/dev/null; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Comutação L2 Pura (Modo HUB • Switch Gigabit dispensa Flowtable L3)"
		silicon_tuning_profile="Modo HUB • Switch Gigabit L2 Puro"
	elif ark_is_satellite_or_ap; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Comutação L2 Pura (Modo Ponte / AP dispensa Flowtable L3)"
		silicon_tuning_profile="Ponto de Acesso / Ponte L2 Otimizada"
	elif [ "$sqm_active" = 1 ]; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Fastpath desativado (SQM/CAKE ativo prioriza combate a Bufferbloat)"
		if [ -z "${ARK_ROOT:-}" ] && command -v nft >/dev/null 2>&1; then
			nft delete flowtable inet fw4 ft 2>/dev/null || true
		fi
	elif [ "$mwan3_active" = 1 ]; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Fastpath desativado (Dual-WAN mwan3 exige marcação de rotas fwmark)"
	elif uci -q show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]"; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Fastpath desativado (Limites de banda por dispositivo ativos)"
	elif [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" = "ipv6_only" ]; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Fastpath desativado (Tradução NAT64 Jool ativa)"
	elif [ "$flow_user_disabled" = "1" ]; then
		uci -q set firewall.@defaults[0].flow_offloading=0
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Fastpath desativado manualmente pelo usuário"
	elif [ "$silicon_hw_offload_capable" = 1 ]; then
		uci -q set firewall.@defaults[0].flow_offloading=1
		uci -q set firewall.@defaults[0].flow_offloading_hw=1
		offload_reason="Hardware PPE em Silício (Vazão máxima com CPU livre)"
	else
		uci -q set firewall.@defaults[0].flow_offloading=1
		uci -q set firewall.@defaults[0].flow_offloading_hw=0
		offload_reason="Software Flowtable (Estável e otimizado para a arquitetura)"
	fi
	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true

	# --- 4. Multicore & IRQ Balance ---
	irq_action="none"
	if [ "$silicon_multicore" = 1 ]; then
		if ark_has_native_hw_queues; then
			if [ -x /etc/init.d/irqbalance ]; then
				/etc/init.d/irqbalance stop >/dev/null 2>&1 || true
				/etc/init.d/irqbalance disable >/dev/null 2>&1 || true
			fi
			irq_action="Nativo por hardware (anéis de DMA dedicados, irqbalance dispensado)"
		elif [ -x /etc/init.d/irqbalance ]; then
			/etc/init.d/irqbalance enable >/dev/null 2>&1 || true
			/etc/init.d/irqbalance restart >/dev/null 2>&1 || true
			irq_action="Ativado (distribui tarefas entre os $silicon_cpu_cores núcleos)"
		else
			irq_action="Multicore detectado ($silicon_cpu_cores núcleos)"
		fi
		# Topologia RPS unificada via hw-tune.sh (evita divergencia com ark-hardware-tune e SQM)
		if ! command -v ark_hw_compute_rps_target >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
		fi
		local _rps_wifi_on=0 _rps_wan_devs=""
		if command -v ark_hw_compute_rps_target >/dev/null 2>&1; then
			ark_hw_detect_wifi_active && _rps_wifi_on=1
			command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1 && _rps_wan_devs="$(ark_hw_list_wan_phys_devs)"
		fi
		rps_mask="$(ark_calculate_rps_mask "$silicon_cpu_cores")"
		for iface_dir in /sys/class/net/*; do
			[ -d "$iface_dir" ] || continue
			local _if_base="${iface_dir##*/}"
			[ "$_if_base" = "lo" ] && continue
			local rps_target="$rps_mask"
			if command -v ark_hw_compute_rps_target >/dev/null 2>&1; then
				rps_target="$(ark_hw_compute_rps_target "$_if_base" "$silicon_cpu_cores" "$_rps_wifi_on" "$_rps_wan_devs")"
			else
				case "$_if_base" in
					lo|ifb*|br-*|wg*|tailscale*|zt*|tun*|tap*|sit*|gre*|veth*|wlan*|phy*|ap*|sta*|mesh*|mld*)
						rps_target=0
						;;
				esac
			fi
			for rps_f in "$iface_dir"/queues/rx-*/rps_cpus; do
				[ -w "$rps_f" ] && echo "$rps_target" > "$rps_f" 2>/dev/null || true
			done
		done
	else
		if [ -x /etc/init.d/irqbalance ]; then
			/etc/init.d/irqbalance stop >/dev/null 2>&1 || true
			/etc/init.d/irqbalance disable >/dev/null 2>&1 || true
		fi
		irq_action="Desativado (CPU de 1 núcleo dispensa troca de contexto)"
	fi

	# --- 5. Parametros de Sysctl por Faixa de Memoria (RAM Tier) & Serviços ---
	sysctl_dir="/etc/sysctl.d"
	[ -n "${ARK_ROOT}" ] && sysctl_dir="${ARK_ROOT}/etc/sysctl.d"
	mkdir -p "$sysctl_dir"

	case "$effective_ram_tier" in
		ultra_low)
			ct_max=16384
			rmem=262144
			wmem=262144
			backlog=1000
			vfs_cache=150
			dirty=10
			dirty_bg=5
			dns_cache=150
			budget=300
			budget_usecs=20000
			dev_weight=64
			rps_entries=0
			;;
		low)
			ct_max=32768
			rmem=524288
			wmem=524288
			backlog=2000
			vfs_cache=120
			dirty=15
			dirty_bg=7
			dns_cache=500
			budget=300
			budget_usecs=20000
			dev_weight=64
			rps_entries=0
			;;
		standard)
			ct_max=65536
			rmem=1048576
			wmem=1048576
			backlog=5000
			vfs_cache=100
			dirty=20
			dirty_bg=10
			dns_cache=1000
			budget=300
			budget_usecs=20000
			dev_weight=64
			rps_entries=0
			;;
		high)
			ct_max=131072
			rmem=16777216
			wmem=16777216
			backlog=10000
			vfs_cache=100
			dirty=20
			dirty_bg=10
			dns_cache=2500
			budget=1200
			budget_usecs=20000
			dev_weight=256
			rps_entries=0
			;;
		extreme)
			ct_max=262144
			rmem=33554432
			wmem=33554432
			backlog=25000
			vfs_cache=100
			dirty=20
			dirty_bg=10
			dns_cache=5000
			budget=1200
			budget_usecs=20000
			dev_weight=256
			rps_entries=0
			;;
	esac

	# Alinha budget_usecs ao perfil unificado de latência (4ms com SQM ativo, 8ms sem SQM),
	# respeitando o piso mínimo imposto pelo CONFIG_HZ do kernel (ex: HZ=100 -> 20000us)
	if [ "$sqm_active" = 1 ]; then
		budget_usecs=4000
	else
		budget_usecs=8000
	fi
	[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	if command -v ark_hw_apply_budget_usecs >/dev/null 2>&1; then
		budget_usecs="$(ark_hw_apply_budget_usecs "$budget_usecs")"
	fi

	# Garantir rmem suficiente para o nlbwmon (minimo 1MB para evitar netlink overrun)
	if [ "$nlbwmon_active" = 1 ] && [ "$rmem" -lt 1048576 ]; then
		rmem=1048576
	fi

	# Respeitar escolha explícita de ram_autopurge do usuário em equipe_perf
	if [ "$(uci -q get equipe_perf.settings.ram_autopurge 2>/dev/null || echo 0)" = "1" ] || [ -f "${sysctl_dir}/99-ark-memory.conf" ]; then
		vfs_cache=150
		dirty=10
		dirty_bg=5
	fi

	# Ajustar dirty pages para evitar sobrecarga de RAM com Storage/Samba
	if [ "$storage_active" = 1 ]; then
		[ "$dirty" -gt 15 ] && dirty=15
		[ "$dirty_bg" -gt 5 ] && dirty_bg=5
	fi

	cat <<-EOF > "${sysctl_dir}/99-ark-hardware-tune.conf"
net.netfilter.nf_conntrack_acct=1
net.netfilter.nf_conntrack_max=$ct_max
net.core.rmem_max=$rmem
net.core.wmem_max=$wmem
net.core.netdev_max_backlog=$backlog
net.core.netdev_budget=$budget
net.core.netdev_budget_usecs=$budget_usecs
net.core.dev_weight=${dev_weight:-64}
net.core.rps_sock_flow_entries=$rps_entries
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_base_mss=1024
vm.vfs_cache_pressure=$vfs_cache
vm.dirty_ratio=$dirty
vm.dirty_background_ratio=$dirty_bg
EOF

	# Ajustes especificos para VPN
	if [ "$vpn_active" = 1 ]; then
		cat <<-EOF >> "${sysctl_dir}/99-ark-hardware-tune.conf"
net.ipv4.ip_forward=1
EOF
	fi

	# Ajustes especificos para Multi-WAN (mwan3) vs Single-WAN (RFC 5382 REQ-5: 7440s)
	if [ "$mwan3_active" = 1 ]; then
		cat <<-EOF >> "${sysctl_dir}/99-ark-hardware-tune.conf"
net.netfilter.nf_conntrack_tcp_timeout_established=1200
net.netfilter.nf_conntrack_udp_timeout=30
net.netfilter.nf_conntrack_udp_timeout_stream=120
EOF
	elif [ "$(uci -q get equipe_perf.settings.conntrack_recycle 2>/dev/null || echo 1)" = "0" ]; then
		cat <<-EOF >> "${sysctl_dir}/99-ark-hardware-tune.conf"
net.netfilter.nf_conntrack_tcp_timeout_established=432000
EOF
	else
		cat <<-EOF >> "${sysctl_dir}/99-ark-hardware-tune.conf"
net.netfilter.nf_conntrack_tcp_timeout_established=7440
EOF
	fi

	# Ajustes especificos para Modo AP / Ponte L2
	if ark_is_satellite_or_ap; then
		cat <<-EOF >> "${sysctl_dir}/99-ark-hardware-tune.conf"
net.bridge.bridge-nf-call-iptables=0
net.bridge.bridge-nf-call-ip6tables=0
net.bridge.bridge-nf-call-arptables=0
EOF
		# Otimizacao de IGMP Snooping na bridge LAN
		if [ -f /etc/config/network ] || [ -n "${ARK_ROOT}" -a -f "${ARK_ROOT}/etc/config/network" ]; then
			uci -q set network.lan.igmp_snooping=1
			uci commit network 2>/dev/null || true
		fi
		# Otimizacao de multicast_to_unicast alinhada ao Doctor (0 em 2.4 GHz para IoT / 1 em 5-6 GHz)
		if [ -f /etc/config/wireless ] || [ -n "${ARK_ROOT}" -a -f "${ARK_ROOT}/etc/config/wireless" ]; then
			local _w_dev _w_band _w_ch _w_m2u
			for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
				_w_dev="$(uci -q get "wireless.$w_sec.device" 2>/dev/null || echo '')"
				_w_band="$(uci -q get "wireless.$_w_dev.band" 2>/dev/null || echo '')"
				_w_m2u="1"
				if [ "$_w_band" = "2g" ]; then
					_w_m2u="0"
				elif [ "$_w_band" != "5g" ] && [ "$_w_band" != "6g" ]; then
					_w_ch="$(uci -q get "wireless.$_w_dev.channel" 2>/dev/null || echo '')"
					if [ -n "$_w_ch" ] && [ "$_w_ch" -ge 1 ] 2>/dev/null && [ "$_w_ch" -le 14 ] 2>/dev/null; then
						_w_m2u="0"
					fi
				fi
				uci -q set "wireless.$w_sec.multicast_to_unicast=$_w_m2u"
			done
			uci commit wireless 2>/dev/null || true
		fi
	fi

	[ -f "${sysctl_dir}/99-ark-conntrack.conf" ] && sysctl -p "${sysctl_dir}/99-ark-conntrack.conf" >/dev/null 2>&1 || true
	[ -f "${sysctl_dir}/99-ark-memory.conf" ] && sysctl -p "${sysctl_dir}/99-ark-memory.conf" >/dev/null 2>&1 || true
	sysctl -p "${sysctl_dir}/99-ark-hardware-tune.conf" >/dev/null 2>&1 || true
	[ -w /sys/module/nf_conntrack/parameters/hashsize ] && echo $((ct_max / 4)) > /sys/module/nf_conntrack/parameters/hashsize 2>/dev/null || true

	# --- 6. Dimensionamento de Cache do DNSmasq (preserva cachesize superior em sistemas >= 256MB RAM) ---
	if [ -f /etc/config/dhcp ] || [ -n "${ARK_ROOT}" -a -f "${ARK_ROOT}/etc/config/dhcp" ] || [ -n "${UCI_CONFIG_DIR}" -a -f "${UCI_CONFIG_DIR}/dhcp" ]; then
		cur_dns_cache="$(uci -q get dhcp.@dnsmasq[0].cachesize || true)"
		if ark_is_satellite_or_ap; then
			dns_cache=150
		elif [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ] && uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '127\.0\.0\.1#5335'; then
			dns_cache=0
		elif [ "$effective_ram_tier" != "ultra_low" ] && [ "$effective_ram_tier" != "low" ]; then
			if [ -n "$cur_dns_cache" ] && [ "$cur_dns_cache" -gt "$dns_cache" ] 2>/dev/null; then
				dns_cache="$cur_dns_cache"
			fi
		fi
		if [ "$cur_dns_cache" != "$dns_cache" ]; then
			uci -q set "dhcp.@dnsmasq[0].cachesize=$dns_cache"
			uci commit dhcp
			/etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
		fi
	fi

	# --- 7. Gravar estado ---
	mkdir -p /etc/config
	[ -f /etc/config/equipe_perf ] || touch /etc/config/equipe_perf
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.hardware_profile=$silicon_class"
	uci -q set "equipe_perf.settings.tuning_profile=$silicon_tuning_profile"
	uci -q set "equipe_perf.settings.ram_tier=$effective_ram_tier"
	uci -q set "equipe_perf.settings.services_detected=$services_detected"
	uci -q set "equipe_perf.settings.last_auto_tune=$(date +%s 2>/dev/null || echo 0)"
	uci commit equipe_perf

	# Converter services_detected em JSON array
	services_json="[]"
	if [ -n "$services_detected" ]; then
		old_ifs="$IFS"
		IFS=','
		services_json="["
		for svc in $services_detected; do
			services_json="${services_json}\"$(json_escape "$svc")\","
		done
		IFS="$old_ifs"
		services_json="${services_json%,}]"
	fi

	[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune start >/dev/null 2>&1 || true

	printf '{"ok":true,"silicon_class":"%s","silicon_name":"%s","tuning_profile":"%s","ram_tier":"%s","effective_ram_tier":"%s","cores":%s,"offload_reason":"%s","irq_action":"%s","conntrack_max":%s,"rmem_max":%s,"dns_cache":%s,"services_detected":%s}\n' \
		"$(json_escape "$silicon_class")" "$(json_escape "$silicon_name")" "$(json_escape "$silicon_tuning_profile")" \
		"$(json_escape "$silicon_ram_tier")" "$(json_escape "$effective_ram_tier")" "$silicon_cpu_cores" "$(json_escape "$offload_reason")" \
		"$(json_escape "$irq_action")" "$ct_max" "$rmem" "$dns_cache" "$services_json"
}

get_system_hardware_info_raw() {
	local model board target release kernel cpu_cores cpu_model cpu_arch cpu_freq_mhz f_khz armpll_hz proc_mhz
	local compat cpu_freq_str cpu_usage_pct stat_file curr_stat curr_total curr_idle prev_stat prev_total prev_idle diff_total diff_idle
	local diff_used mem_total_kb mem_free_kb mem_avail_kb mem_cached_kb mem_buffers_kb flash_type root_dev overlay_total_kb overlay_avail_kb tmp_total_kb tmp_avail_kb
	local wifi_be wifi_ax wifi_ac wifi_n wifi_320 wifi_160 wifi_6g iw_cache hw_offload_bool wed_bool multicore_bool default_warn_c
	local default_crit_c default_max_c first_t has_cpu_thermal z ztype ztemp label zwarn_c zcrit_c zmax_c ttype_file
	local tidx ttemp_file tt_val tt_type h hname tf htemp hlabel htype t_label_file t_label
	local hwarn_c hcrit_c hmax_c crit_file max_file cval mval first_p ppath pname speed carrier
	local duplex max_speed dev_status dev_eth sw_link p p_carrier p_speed p_duplex p_max sw_wan fw_engine
	local fw_desc
	model="$(cat /tmp/sysinfo/model 2>/dev/null || cat /proc/cpuinfo 2>/dev/null | awk -F': ' '/model name|machine|Hardware/{print $2; exit}' || echo 'ARK Router')"
	board="$(cat /tmp/sysinfo/board_name 2>/dev/null || echo 'generic')"
	target="$(grep 'DISTRIB_TARGET' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo '')"
	release="$(grep 'DISTRIB_DESCRIPTION' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo 'OpenWrt')"
	kernel="$(uname -r 2>/dev/null || echo '')"

	# CPU Cores, Architecture and Model
	cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	[ "$cpu_cores" -ge 1 ] 2>/dev/null || cpu_cores=1
	cpu_model="$(awk -F': ' '/model name|machine|Hardware|Processor/{print $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
	[ -n "$cpu_model" ] || cpu_model="$(cat /proc/device-tree/model 2>/dev/null | tr -d '\0' || true)"
	[ -n "$cpu_model" ] || cpu_model="$model"
	cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
	case "$cpu_arch" in
		aarch64*|arm64*) cpu_arch_desc="ARMv8 (64-bit)" ;;
		armv7*|armv6*|arm*) cpu_arch_desc="ARM (32-bit)" ;;
		mips64*) cpu_arch_desc="MIPS (64-bit)" ;;
		mips*) cpu_arch_desc="MIPS (32-bit)" ;;
		x86_64*) cpu_arch_desc="x86 (64-bit)" ;;
		i386*|i686*) cpu_arch_desc="x86 (32-bit)" ;;
		*) cpu_arch_desc="$cpu_arch" ;;
	esac

	# CPU Clock Frequency (MHz)
	cpu_freq_mhz=0
	if [ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq ]; then
		f_khz="$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || echo 0)"
		[ "$f_khz" -gt 0 ] 2>/dev/null && cpu_freq_mhz=$((f_khz / 1000))
	elif [ -r /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq ]; then
		f_khz="$(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq 2>/dev/null || echo 0)"
		[ "$f_khz" -gt 0 ] 2>/dev/null && cpu_freq_mhz=$((f_khz / 1000))
	fi
	if [ "$cpu_freq_mhz" -le 0 ] && [ -r /sys/kernel/debug/clk/clk_summary ]; then
		armpll_hz="$(grep -E 'armpll|cpu_clk|arm_clk' /sys/kernel/debug/clk/clk_summary 2>/dev/null | awk '{print $4}' | head -n 1)"
		if [ -n "$armpll_hz" ] && [ "$armpll_hz" -gt 1000000 ] 2>/dev/null; then
			cpu_freq_mhz=$((armpll_hz / 1000000))
		fi
	fi
	if [ "$cpu_freq_mhz" -le 0 ]; then
		proc_mhz="$(awk -F': ' '/cpu MHz/{print int($2); exit}' /proc/cpuinfo 2>/dev/null || echo 0)"
		[ "$proc_mhz" -gt 0 ] 2>/dev/null && cpu_freq_mhz="$proc_mhz"
	fi
	if [ "$cpu_freq_mhz" -le 0 ]; then
		compat="$(cat /proc/device-tree/compatible 2>/dev/null | tr '\0' ' ' || echo '')"
		case "$board $compat" in
			*predator-t7*|*connect-t7*|*ipq5332*|*ipq53*) cpu_freq_mhz=1500 ;;
			*mt7986*|*filogic-830*|*predator-w6x*) cpu_freq_mhz=2000 ;;
			*mt7981*|*filogic-820*|*wr3000*) cpu_freq_mhz=1300 ;;
			*mt7988*|*filogic-880*) cpu_freq_mhz=1800 ;;
			*mt7622*) cpu_freq_mhz=1350 ;;
			*mt7621*) cpu_freq_mhz=880 ;;
			*mt7620*|*mt7628*) cpu_freq_mhz=580 ;;
			*qca9558*|*dgl-5500*|*archer-c7*) cpu_freq_mhz=720 ;;
			*qca9563*) cpu_freq_mhz=775 ;;
			*ipq4019*|*ipq4018*) cpu_freq_mhz=717 ;;
			*ipq807*) cpu_freq_mhz=2200 ;;
			*ipq5018*|*ipq5000*) cpu_freq_mhz=1000 ;;
			*ipq9574*|*ipq9554*) cpu_freq_mhz=2200 ;;
			*bcm4908*|*bcm4912*) cpu_freq_mhz=1800 ;;
			*bcm2711*|*rpi-4*) cpu_freq_mhz=1500 ;;
			*bcm2837*|*rpi-3*) cpu_freq_mhz=1200 ;;
			*rk3588*) cpu_freq_mhz=2400 ;;
			*rk3568*|*rk3566*) cpu_freq_mhz=2000 ;;
			*rk3399*) cpu_freq_mhz=1800 ;;
			*rk3328*) cpu_freq_mhz=1300 ;;
			*allwinner*|*sun8i*|*sun50i*|*h3*|*h5*|*h6*) cpu_freq_mhz=1200 ;;
			*armada-3720*|*armada-38*) cpu_freq_mhz=1000 ;;
			*x86_64*|*i386*) cpu_freq_mhz=2000 ;;
		esac
	fi
	if [ "$cpu_freq_mhz" -ge 1000 ]; then
		cpu_freq_str="$(awk -v f="$cpu_freq_mhz" 'BEGIN { printf "%.1f GHz", f/1000 }')"
	elif [ "$cpu_freq_mhz" -gt 0 ]; then
		cpu_freq_str="${cpu_freq_mhz} MHz"
	else
		cpu_freq_str="Padrão"
	fi

	# Real-time CPU Usage % via /proc/stat
	cpu_usage_pct=0
	stat_file="/tmp/ark-cpu-usage.prev"
	curr_stat="$(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8, $5}' /proc/stat 2>/dev/null || echo '0 0')"
	curr_total="${curr_stat%% *}"; curr_idle="${curr_stat#* }"
	if [ -f "$stat_file" ]; then
		prev_stat="$(cat "$stat_file" 2>/dev/null || echo '0 0')"
		prev_total="${prev_stat%% *}"; prev_idle="${prev_stat#* }"
		diff_total=$((curr_total - prev_total))
		diff_idle=$((curr_idle - prev_idle))
		if [ "$diff_total" -gt 0 ]; then
			diff_used=$((diff_total - diff_idle))
			[ "$diff_used" -lt 0 ] && diff_used=0
			cpu_usage_pct=$(( (diff_used * 100) / diff_total ))
		fi
	fi
	echo "$curr_stat" > "$stat_file"

	# RAM
	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_free_kb="$(awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_avail_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_cached_kb="$(awk '/^Cached:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_buffers_kb="$(awk '/^Buffers:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	[ -n "$mem_total_kb" ] || mem_total_kb=0
	[ -n "$mem_free_kb" ] || mem_free_kb=0
	[ -n "$mem_avail_kb" ] || mem_avail_kb=0
	[ -n "$mem_cached_kb" ] || mem_cached_kb=0
	[ -n "$mem_buffers_kb" ] || mem_buffers_kb=0
	[ "$mem_avail_kb" -gt 0 ] 2>/dev/null || mem_avail_kb=$((mem_free_kb + mem_cached_kb + mem_buffers_kb))

	# Storage / Flash (detects real backing block device on x86_64 ext4 /dev/root)
	flash_type="Flash Interna"
	root_dev="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $1}')"
	[ -n "$root_dev" ] || root_dev="$(df -k / 2>/dev/null | awk 'NR==2 {print $1}')"
	if [ "$root_dev" = "/dev/root" ]; then
		boot_dev="$(awk '$2=="/boot"{print $1; exit}' /proc/mounts 2>/dev/null || true)"
		[ -n "$boot_dev" ] && root_dev="$boot_dev"
	fi
	case "$root_dev" in
		*ubi*) flash_type="NAND Flash (UBI)" ;;
		*mtdblock*|*spi*) flash_type="SPI Flash (NOR)" ;;
		*mmcblk*) flash_type="eMMC / MicroSD" ;;
		*nvme*) flash_type="SSD NVMe PCIe" ;;
		*sd*|*vd*)
			_blk_base="$(printf '%s' "${root_dev##*/}" | sed 's/[0-9]*$//')"
			_blk_link="$(readlink -f "/sys/class/block/$_blk_base" 2>/dev/null || true)"
			case "$_blk_link" in
				*/usb*) flash_type="USB / Pendrive Externo" ;;
				*virtio*) flash_type="Disco Virtual (VM)" ;;
				*) flash_type="SSD / Disco Local" ;;
			esac
			;;
		*overlayfs*) flash_type="Flash Overlay" ;;
	esac
	overlay_total_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $2}')"
	overlay_avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
	tmp_total_kb="$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $2}')"
	tmp_avail_kb="$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')"
	[ -n "$overlay_total_kb" ] || overlay_total_kb=0
	[ -n "$overlay_avail_kb" ] || overlay_avail_kb=0
	[ -n "$tmp_total_kb" ] || tmp_total_kb=0
	[ -n "$tmp_avail_kb" ] || tmp_avail_kb=0

	# Wi-Fi Capabilities & Real Kernel Offload Telemetry (PPE/WED)
	wifi_be=false; wifi_ax=false; wifi_ac=false; wifi_n=false; wifi_320=false; wifi_160=false; wifi_6g=false
	[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	if command -v ark_hw_collect_offload_telemetry >/dev/null 2>&1; then
		ark_hw_collect_offload_telemetry
		wifi_wed_supported="$ARK_WED_SUPPORTED"
		wifi_wed_enabled="$ARK_WED_RUNTIME_ENABLED"
		wifi_wed_configured="$ARK_WED_CONFIGURED_ENABLED"
		wifi_wed_reboot_required="$ARK_WED_REBOOT_REQUIRED"
		ppe_present="$ARK_PPE_PRESENT"
		ppe_bound_flows="$ARK_PPE_BOUND_FLOWS"
		ppe_unbound_flows="$ARK_PPE_UNBOUND_FLOWS"
		wed_debug_present="$ARK_WED_DEBUG_PRESENT"
		wed_conflict_sqm="$ARK_WED_CONFLICT_SQM"
		wed_missing_hw_offload="$ARK_WED_MISSING_HW_OFFLOAD"
	else
		wifi_wed_supported=false; wifi_wed_enabled=false; wifi_wed_configured=false; wifi_wed_reboot_required=false
		ppe_present=false; ppe_bound_flows=0; ppe_unbound_flows=0
		wed_debug_present=false; wed_conflict_sqm=false; wed_missing_hw_offload=false
		for mod in mt7915e mt7996e mt7921e; do
			if [ -e "/sys/module/$mod/parameters/wed_enable" ]; then
				wifi_wed_supported=true
				[ "$(cat "/sys/module/$mod/parameters/wed_enable" 2>/dev/null)" = "Y" ] && { wifi_wed_enabled=true; wifi_wed_configured=true; }
			fi
		done
	fi
	iw_cache="/tmp/ark-iw-info.cache"
	if [ ! -s "$iw_cache" ]; then
		iw list 2>/dev/null > "$iw_cache" || true
	fi
	if grep -qE 'EHT Capabilities|EHT-PHY|EHT Iftypes|EHT MAC Capabilities|EHT PHY Capabilities' "$iw_cache" 2>/dev/null || grep -qE '11be|HT320|EHT320' /etc/config/wireless 2>/dev/null; then wifi_be=true; fi
	if grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null || grep -q '11ax' /etc/config/wireless 2>/dev/null; then wifi_ax=true; fi
	if grep -q 'VHT Capabilities' "$iw_cache" 2>/dev/null || grep -q '11ac' /etc/config/wireless 2>/dev/null; then wifi_ac=true; fi
	if grep -q 'HT20/HT40' "$iw_cache" 2>/dev/null || grep -qE '11n|11g' /etc/config/wireless 2>/dev/null; then wifi_n=true; fi
	if [ "$wifi_be" = true ] || grep -qE 'Supported Channel Width: 320 MHz|320 MHz in 6 GHz|EHT320|HT320' "$iw_cache" 2>/dev/null || grep -qE 'HT320|EHT320|320' /etc/config/wireless 2>/dev/null; then wifi_320=true; fi
	if grep -qE 'Supported Channel Width: 160 MHz|HE160|VHT160|EHT160' "$iw_cache" 2>/dev/null || grep -qE 'HT160|VHT160|HE160' /etc/config/wireless 2>/dev/null; then wifi_160=true; fi
	if grep -qE 'Band 4:|Band 6GHz|/6GHz|5955 MHz' "$iw_cache" 2>/dev/null || grep -qE 'band=.3.|HT320|EHT320|band=.6g.' /etc/config/wireless 2>/dev/null; then wifi_6g=true; fi

	detect_hardware_silicon_profile
	hw_offload_bool="false"; [ "$silicon_hw_offload_capable" = 1 ] && hw_offload_bool="true"
	wed_bool="false"; [ "$silicon_wed_capable" = 1 ] && wed_bool="true"
	multicore_bool="false"; [ "$silicon_multicore" = 1 ] && multicore_bool="true"

	# Start JSON
	printf '{"model":"%s","board":"%s","target":"%s","release":"%s","kernel":"%s","wifi_wed_supported":%s,"wifi_wed_enabled":%s,' \
		"$(json_escape "$model")" "$(json_escape "$board")" "$(json_escape "$target")" \
		"$(json_escape "$release")" "$(json_escape "$kernel")" "$wifi_wed_supported" "$wifi_wed_enabled"

	printf '"silicon":{"class":"%s","name":"%s","hw_offload_capable":%s,"wed_capable":%s,"multicore":%s,"ram_tier":"%s","ram_tier_desc":"%s","tuning_profile":"%s"},' \
		"$(json_escape "$silicon_class")" "$(json_escape "$silicon_name")" \
		"$hw_offload_bool" "$wed_bool" "$multicore_bool" \
		"$(json_escape "$silicon_ram_tier")" "$(json_escape "$silicon_ram_tier_desc")" \
		"$(json_escape "$silicon_tuning_profile")"

	printf '"cpu":{"cores":%s,"arch":"%s","arch_desc":"%s","model":"%s","freq_mhz":%s,"freq_str":"%s","usage_pct":%s},' \
		"$cpu_cores" "$(json_escape "$cpu_arch")" "$(json_escape "$cpu_arch_desc")" \
		"$(json_escape "$cpu_model")" "$cpu_freq_mhz" "$(json_escape "$cpu_freq_str")" "$cpu_usage_pct"

	printf '"memory":{"total_kb":%s,"free_kb":%s,"avail_kb":%s,"cached_kb":%s,"buffers_kb":%s,"total_mb":%s,"avail_mb":%s},' \
		"$mem_total_kb" "$mem_free_kb" "$mem_avail_kb" "$mem_cached_kb" "$mem_buffers_kb" \
		$((mem_total_kb / 1024)) $((mem_avail_kb / 1024))

	printf '"storage":{"flash_type":"%s","overlay_total_kb":%s,"overlay_avail_kb":%s,"overlay_avail_mb":%s,"tmp_total_kb":%s,"tmp_avail_kb":%s,"tmp_avail_mb":%s},' \
		"$(json_escape "$flash_type")" "$overlay_total_kb" "$overlay_avail_kb" $((overlay_avail_kb / 1024)) \
		"$tmp_total_kb" "$tmp_avail_kb" $((tmp_avail_kb / 1024))

	printf '"wifi":{"wifi_be":%s,"wifi_ax":%s,"wifi_ac":%s,"wifi_n":%s,"wifi_320":%s,"wifi_160":%s,"wifi_6g":%s,"wifi_wed_supported":%s,"wifi_wed_enabled":%s,"wifi_wed_configured":%s,"wifi_wed_reboot_required":%s},' \
		"$wifi_be" "$wifi_ax" "$wifi_ac" "$wifi_n" "$wifi_320" "$wifi_160" "$wifi_6g" "$wifi_wed_supported" "$wifi_wed_enabled" "$wifi_wed_configured" "$wifi_wed_reboot_required"

	printf '"offload":{"ppe_present":%s,"ppe_bound_flows":%s,"ppe_unbound_flows":%s,"wed_supported":%s,"wed_runtime_enabled":%s,"wed_configured_enabled":%s,"wed_reboot_required":%s,"wed_debug_present":%s,"wed_conflict_sqm":%s,"wed_missing_hw_offload":%s},' \
		"$ppe_present" "$ppe_bound_flows" "$ppe_unbound_flows" "$wifi_wed_supported" "$wifi_wed_enabled" "$wifi_wed_configured" "$wifi_wed_reboot_required" "$wed_debug_present" "$wed_conflict_sqm" "$wed_missing_hw_offload"

	# Thermal Profile & Dynamic Sensor Trip Points
	default_warn_c=75
	default_crit_c=90
	default_max_c=105
	case "$silicon_class" in
		qualcomm_ipq)
			default_warn_c=95
			default_crit_c=105
			default_max_c=125
			;;
		mediatek_filogic)
			default_warn_c=85
			default_crit_c=105
			default_max_c=125
			;;
		rockchip_arm|broadcom_arm)
			default_warn_c=85
			default_crit_c=95
			default_max_c=110
			;;
		mips_legacy|mediatek_mips)
			default_warn_c=75
			default_crit_c=88
			default_max_c=105
			;;
		x86_pc)
			default_warn_c=75
			default_crit_c=90
			default_max_c=105
			;;
	esac

	printf '"thermal_profile":{"silicon_class":"%s","warn_c":%s,"crit_c":%s,"max_c":%s},' \
		"$(json_escape "$silicon_class")" "$default_warn_c" "$default_crit_c" "$default_max_c"

	# Thermal Sensors List
	first_t=1
	has_cpu_thermal=0
	printf '"thermal_sensors":['
	for z in /sys/class/thermal/thermal_zone*; do
		[ -d "$z" ] || continue
		ztype="$(cat "$z/type" 2>/dev/null || echo 'cpu')"
		ztemp="$(cat "$z/temp" 2>/dev/null || echo 0)"
		[ "$ztemp" -gt 0 ] 2>/dev/null || continue
		[ "$ztemp" -gt 1000 ] && ztemp_c=$((ztemp / 1000)) || ztemp_c="$ztemp"
		label="Processador (CPU)"
		case "$ztype" in
			*cpu*|*core*|*soc*) label="Processador (CPU)"; has_cpu_thermal=1 ;;
			tsens_tz_sensor11) label="CPU (Núcleo 0)"; has_cpu_thermal=1 ;;
			tsens_tz_sensor12) label="CPU (Núcleo 1)"; has_cpu_thermal=1 ;;
			tsens_tz_sensor13) label="CPU (Núcleo 2)"; has_cpu_thermal=1 ;;
			tsens_tz_sensor14) label="CPU (Núcleo 3)"; has_cpu_thermal=1 ;;
			tsens_tz_sensor15) label="Cluster SoC / NPU"; has_cpu_thermal=1 ;;
			tsens_tz_sensor*) label="Sensor de Silício ($ztype)"; has_cpu_thermal=1 ;;
			*wifi*|*wlan*) label="Wi-Fi" ;;
			*switch*|*phy*|*mdio*) label="Switch de Rede" ;;
			*) label="$ztype" ;;
		esac

		zwarn_c=0
		zcrit_c=0
		zmax_c=0
		for ttype_file in "$z"/trip_point_*_type; do
			[ -f "$ttype_file" ] || continue
			tidx="$(basename "$ttype_file" | sed -e 's/^trip_point_//' -e 's/_type$//')"
			ttemp_file="$z/trip_point_${tidx}_temp"
			[ -r "$ttemp_file" ] || continue
			tt_val="$(cat "$ttemp_file" 2>/dev/null || echo 0)"
			[ "$tt_val" -gt 1000 ] 2>/dev/null && tt_c=$((tt_val / 1000)) || tt_c="$tt_val"
			[ "$tt_c" -le 0 ] 2>/dev/null && continue
			tt_type="$(cat "$ttype_file" 2>/dev/null || echo '')"
			case "$tt_type" in
				critical)
					[ "$zmax_c" -eq 0 ] && zmax_c="$tt_c"
					if [ "$tt_c" -ge 115 ]; then
						[ "$zcrit_c" -eq 0 ] && zcrit_c=105
					else
						[ "$zcrit_c" -eq 0 ] && zcrit_c="$tt_c"
					fi
					;;
				configurable_hi|hot)
					zcrit_c="$tt_c"
					;;
				configurable_low|passive)
					[ "$zwarn_c" -eq 0 ] && zwarn_c="$tt_c"
					;;
			esac
		done

		[ "$zwarn_c" -gt 0 ] 2>/dev/null || zwarn_c="$default_warn_c"
		[ "$zcrit_c" -gt 0 ] 2>/dev/null || zcrit_c="$default_crit_c"
		[ "$zmax_c" -gt 0 ] 2>/dev/null || zmax_c="$default_max_c"
		[ "$zcrit_c" -gt 105 ] && [ "$zmax_c" -ge 120 ] && zcrit_c=105
		[ "$zwarn_c" -ge "$zcrit_c" ] && zwarn_c=$((zcrit_c - 10))

		[ "$first_t" = 1 ] && first_t=0 || printf ','
		printf '{"name":"%s","type":"%s","path":"%s","temp_c":%s,"warn_c":%s,"crit_c":%s,"max_c":%s}' \
			"$(json_escape "$label")" "$(json_escape "$ztype")" "$(json_escape "$z/temp")" "$ztemp_c" "$zwarn_c" "$zcrit_c" "$zmax_c"
	done
	for h in /sys/class/hwmon/hwmon*; do
		[ -d "$h" ] || continue
		hname="$(cat "$h/name" 2>/dev/null || echo '')"
		for tf in "$h"/temp*_input; do
			[ -r "$tf" ] || continue
			htemp="$(cat "$tf" 2>/dev/null || echo 0)"
			[ "$htemp" -gt 0 ] 2>/dev/null || continue
			[ "$htemp" -gt 1000 ] && htemp_c=$((htemp / 1000)) || htemp_c="$htemp"
			hlabel="Sensor"
			t_label_file="$(printf '%s' "$tf" | sed 's/_input$/_label/')"
			t_label="$(cat "$t_label_file" 2>/dev/null || echo '')"
			case "$hname" in
				k10temp|coretemp|zenpower)
					case "$t_label" in
						Tctl|Tdie|*Package*|"" ) hlabel="Processador (CPU)"; htype="cpu" ;;
						Tccd*|Core*) hlabel="CPU ($t_label)"; htype="cpu_core" ;;
						*) continue ;;
					esac
					;;
				nvme)
					case "$t_label" in
						Composite|"") hlabel="SSD NVMe"; htype="nvme" ;;
						*) continue ;;
					esac
					;;
				nct67*|it87*|w836*|f718*)
					case "$t_label" in
						SYSTIN|MB*|Motherboard*) hlabel="Placa-Mãe"; htype="board" ;;
						CPUTIN) hlabel="Socket CPU"; htype="cpu" ;;
						*) continue ;;
					esac
					;;
				*cpu*) hlabel="Processador (CPU)"; htype="cpu" ;;
				*mt7915_phy0*|*phy0*|*wifi2*) hlabel="Wi-Fi 2.4 GHz"; htype="wifi2g" ;;
				*mt7915_phy1*|*phy1*|*wifi5*) hlabel="Wi-Fi 5 GHz"; htype="wifi5g" ;;
				*mdio*|*switch*|*phy*) hlabel="Switch Ethernet"; htype="switch" ;;
				*)
					hlabel="$hname"; htype="generic"
					if [ -n "$t_label" ]; then
						hlabel="$t_label"
						case "$t_label" in
							*Core*|*CPU*|*Package*|*cpu*) htype="cpu" ;;
							*Wi-Fi*|*WLAN*|*wifi*|*wlan*) htype="wifi" ;;
						esac
					fi
					;;
			esac
			if [ "$htype" = "cpu" ]; then
				if [ "$has_cpu_thermal" = 1 ]; then
					continue
				fi
				has_cpu_thermal=1
			fi

			hwarn_c=0
			hcrit_c=0
			hmax_c=0
			crit_file="$(printf '%s' "$tf" | sed 's/_input$/_crit/')"
			max_file="$(printf '%s' "$tf" | sed 's/_input$/_max/')"
			if [ -r "$crit_file" ]; then
				cval="$(cat "$crit_file" 2>/dev/null || echo 0)"
				[ "$cval" -gt 1000 ] 2>/dev/null && hcrit_c=$((cval / 1000)) || hcrit_c="$cval"
			fi
			if [ -r "$max_file" ]; then
				mval="$(cat "$max_file" 2>/dev/null || echo 0)"
				[ "$mval" -gt 1000 ] 2>/dev/null && hwarn_c=$((mval / 1000)) || hwarn_c="$mval"
			fi
			[ "$hwarn_c" -gt 0 ] 2>/dev/null || hwarn_c="$default_warn_c"
			[ "$hcrit_c" -gt 0 ] 2>/dev/null || hcrit_c="$default_crit_c"
			[ "$hmax_c" -gt 0 ] 2>/dev/null || hmax_c="$default_max_c"
			[ "$hcrit_c" -gt 105 ] && [ "$hmax_c" -ge 120 ] && hcrit_c=105
			[ "$hwarn_c" -ge "$hcrit_c" ] && hwarn_c=$((hcrit_c - 10))

			[ "$first_t" = 1 ] && first_t=0 || printf ','
			printf '{"name":"%s","type":"%s","path":"%s","temp_c":%s,"warn_c":%s,"crit_c":%s,"max_c":%s}' \
				"$(json_escape "$hlabel")" "$(json_escape "$htype")" "$(json_escape "$tf")" "$htemp_c" "$hwarn_c" "$hcrit_c" "$hmax_c"
		done
	done
	printf '],'

	# Network Port Capabilities (Max Supported Speed)
	first_p=1
	printf '"ports":{'
	for ppath in /sys/class/net/*; do
		[ -d "$ppath" ] || continue
		pname="$(basename "$ppath")"
		case "$pname" in
			lan*|eth*|wan*)
				# Se for dispositivo pai/tronco que possui sub-interfaces VLAN (ex: eth1 tendo eth1.1 e eth1.2),
				# ele é um canal interno de comunicação com o switch, não uma porta física externa na carcaça!
				if ls -d /sys/class/net/"${pname}".* >/dev/null 2>&1; then
					continue
				fi

				speed="$(cat "$ppath/speed" 2>/dev/null || echo '')"
				carrier="$(cat "$ppath/carrier" 2>/dev/null || echo 0)"
				duplex="$(cat "$ppath/duplex" 2>/dev/null || echo '')"
				max_speed="1G"
				dev_status="$(ubus call network.device status "{\"name\":\"$pname\"}" 2>/dev/null || true)"
				dev_eth="$(ethtool "$pname" 2>/dev/null || true)"
				case "$dev_status $dev_eth" in
					*2500base*|*2500F*) max_speed="2.5G" ;;
					*10000base*) max_speed="10G" ;;
					*5000base*) max_speed="5G" ;;
					*1000base*|*1000F*) max_speed="1G" ;;
					*100base*|*100F*) max_speed="100M" ;;
					*) [ "$speed" = 2500 ] && max_speed="2.5G" ;;
				esac

				# Em roteadores com swconfig e VLANs particionadas (ex: Qualcomm IPQ5332 / Acer Predator T7):
				# O carrier do kernel em interfaces VLAN é sempre 1 enquanto o tronco estiver ativo.
				# O status físico real de conexão do cabo reside na porta correspondente do switch!
				if is_swconfig; then
					case "$pname" in
						eth1.1)
							sw_link="$(swconfig dev switch1 port 1 get link 2>/dev/null || swconfig dev switch0 port 1 get link 2>/dev/null || true)"
							if [ -n "$sw_link" ]; then
								carrier=0; speed=""
								if printf '%s' "$sw_link" | grep -q 'link:up'; then
									carrier=1
									case "$sw_link" in
										*2500base*) speed="2500"; max_speed="2.5G" ;;
										*1000base*) speed="1000"; max_speed="1G" ;;
										*100base*) speed="100"; max_speed="100M" ;;
										*10base*) speed="10"; max_speed="10M" ;;
										*) speed="1000"; max_speed="1G" ;;
									esac
									printf '%s' "$sw_link" | grep -q 'full-duplex' && duplex="Full duplex" || duplex="Half duplex"
								fi
							fi
							;;
						eth1.2)
							sw_link="$(swconfig dev switch1 port 2 get link 2>/dev/null || swconfig dev switch0 port 2 get link 2>/dev/null || true)"
							if [ -n "$sw_link" ]; then
								carrier=0; speed=""
								if printf '%s' "$sw_link" | grep -q 'link:up'; then
									carrier=1
									case "$sw_link" in
										*2500base*) speed="2500"; max_speed="2.5G" ;;
										*1000base*) speed="1000"; max_speed="1G" ;;
										*100base*) speed="100"; max_speed="100M" ;;
										*10base*) speed="10"; max_speed="10M" ;;
										*) speed="1000"; max_speed="1G" ;;
									esac
									printf '%s' "$sw_link" | grep -q 'full-duplex' && duplex="Full duplex" || duplex="Half duplex"
								fi
							fi
							;;
					esac
				fi

				[ "$first_p" = 1 ] && first_p=0 || printf ','
				printf '"%s":{"speed":"%s","carrier":%s,"duplex":"%s","max_speed":"%s"}' \
					"$(json_escape "$pname")" "$(json_escape "$speed")" "$carrier" \
					"$(json_escape "$duplex")" "$(json_escape "$max_speed")"
				;;
		esac
	done

	# Apenas para roteadores legados onde o kernel NÃO expõe interfaces individuais
	# e as portas LAN/WAN existem exclusivamente registradas no switch0
	if is_swconfig && [ "$first_p" = 1 ]; then
		for p in 1 2 3 4; do
			sw_link="$(swconfig dev switch0 port "$p" get link 2>/dev/null || true)"
			[ -n "$sw_link" ] || continue
			p_carrier=0; p_speed=""; p_duplex="Automático"; p_max="1G"
			if printf '%s' "$sw_link" | grep -q 'link:up'; then
				p_carrier=1
				case "$sw_link" in
					*2500base*) p_speed="2500"; p_max="2.5G" ;;
					*1000base*) p_speed="1000"; p_max="1G" ;;
					*100base*) p_speed="100"; p_max="100M" ;;
					*10base*) p_speed="10"; p_max="10M" ;;
					*) p_speed="100"; p_max="100M" ;;
				esac
				printf '%s' "$sw_link" | grep -q 'full-duplex' && p_duplex="Full duplex" || p_duplex="Half duplex"
			fi
			[ "$first_p" = 1 ] && first_p=0 || printf ','
			printf '"lan%s":{"speed":"%s","carrier":%s,"duplex":"%s","max_speed":"%s"}' \
				"$p" "$p_speed" "$p_carrier" "$p_duplex" "$p_max"
		done
		sw_wan="$(swconfig dev switch0 port 5 get link 2>/dev/null || true)"
		if [ -n "$sw_wan" ]; then
			p_carrier=0; p_speed=""; p_duplex="Automático"; p_max="1G"
			if printf '%s' "$sw_wan" | grep -q 'link:up'; then
				p_carrier=1
				case "$sw_wan" in
					*2500base*) p_speed="2500"; p_max="2.5G" ;;
					*1000base*) p_speed="1000"; p_max="1G" ;;
					*100base*) p_speed="100"; p_max="100M" ;;
					*) p_speed="100"; p_max="100M" ;;
				esac
				printf '%s' "$sw_wan" | grep -q 'full-duplex' && p_duplex="Full duplex" || p_duplex="Half duplex"
			fi
			[ "$first_p" = 1 ] && first_p=0 || printf ','
			printf '"wan":{"speed":"%s","carrier":%s,"duplex":"%s","max_speed":"%s"}' \
				"$p_speed" "$p_carrier" "$p_duplex" "$p_max"
		fi
	fi
	fw_engine="$(ark_firewall_engine)"
	fw_desc="Moderno (nftables puro)"
	[ "$fw_engine" = "fw3" ] && fw_desc="Legado (iptables)"
	printf '},"firewall":{"engine":"%s","desc":"%s"}}\n' "$(json_escape "$fw_engine")" "$(json_escape "$fw_desc")"
}

get_system_hardware_info() {
	local hw_cache="${ARK_ROOT}/tmp/ark-hw-cache.json"
	local hw_ts="${ARK_ROOT}/tmp/ark-hw-cache.ts"
	local now cache_time

	now="$(date +%s 2>/dev/null || echo 0)"
	if [ -s "$hw_cache" ] && [ -f "$hw_ts" ]; then
		cache_time="$(head -n 1 "$hw_ts" 2>/dev/null || echo 0)"
		case "$cache_time" in ''|*[!0-9]*) cache_time=0 ;; esac
		if [ "$now" -gt 0 ] && [ "$cache_time" -gt 0 ] && [ "$now" -ge "$cache_time" ] && [ $((now - cache_time)) -lt 30 ]; then
			local stat_file="${ARK_ROOT}/tmp/ark-cpu-usage.prev"
			local curr_stat curr_total curr_idle prev_stat prev_total prev_idle diff_total diff_idle diff_used cpu_pct=0
			curr_stat="$(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8, $5}' /proc/stat 2>/dev/null || echo '0 0')"
			curr_total="${curr_stat%% *}"; curr_idle="${curr_stat#* }"
			if [ -f "$stat_file" ]; then
				prev_stat="$(cat "$stat_file" 2>/dev/null || echo '0 0')"
				prev_total="${prev_stat%% *}"; prev_idle="${prev_stat#* }"
				diff_total=$((curr_total - prev_total))
				diff_idle=$((curr_idle - prev_idle))
				if [ "$diff_total" -gt 0 ]; then
					diff_used=$((diff_total - diff_idle))
					[ "$diff_used" -lt 0 ] && diff_used=0
					cpu_pct=$(( (diff_used * 100) / diff_total ))
				fi
			fi
			echo "$curr_stat" > "$stat_file"
			sed -e "s/\"usage_pct\":[0-9]*/\"usage_pct\":$cpu_pct/" "$hw_cache"
			return 0
		fi
	fi

	get_system_hardware_info_raw > "$hw_cache.$$.tmp"
	mv -f "$hw_cache.$$.tmp" "$hw_cache"
	printf '%s\n' "$now" > "$hw_ts.$$.tmp"
	mv -f "$hw_ts.$$.tmp" "$hw_ts"
	cat "$hw_cache"
}

