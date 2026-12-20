#!/bin/sh
# /usr/lib/ark/modules/doctor.sh - ARK Router System Integrity Auditor & Self-Healing
# Audits hardware memory, flash storage, WAN/SQM alignment, MTU 1508 Baby Jumbo,
# and flow offloading / Fastpath conflicts.

[ -z "${_ARK_DOCTOR_SH_LOADED:-}" ] || return 0
_ARK_DOCTOR_SH_LOADED=1

# Ensure common and sqm libraries are loaded
_lib="${ARK_LIB_DIR:-/usr/lib/ark}"
[ -d "$_lib" ] || _lib="$(dirname "$0")/.."
[ -f "${_lib}/common.sh" ] && ! command -v json_escape >/dev/null 2>&1 && . "${_lib}/common.sh"
[ -f "${_lib}/roaming.sh" ] && ! command -v ark_usteer_expected_local_mode >/dev/null 2>&1 && . "${_lib}/roaming.sh"
[ -f "${_lib}/modules/rrm.sh" ] && ! command -v ark_ap_sanitize_dhcp_lan >/dev/null 2>&1 && . "${_lib}/modules/rrm.sh"
[ -f "${_lib}/modules/sqm.sh" ] && ! command -v sqm_section_for_network >/dev/null 2>&1 && . "${_lib}/modules/sqm.sh"
[ -f "${_lib}/modules/network.sh" ] && ! command -v ensure_mwan3_ark_config >/dev/null 2>&1 && . "${_lib}/modules/network.sh"
unset _lib

_doc_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then uci -q -c "${ARK_ROOT}/etc/config" "$@"; else uci -q "$@"; fi
}

_doc_has_token() {
	local _hay
	_hay="$(printf '%s' "$1" | tr '\t\r\n' '   ' | tr -s ' ')"
	case " $_hay " in
		*" $2 "*) return 0 ;;
		*) return 1 ;;
	esac
}

_doc_disable_offload_with_snapshot() {
	local _opt _val _stop_file _ecm_dir
	# L4-P0-74 + AL-ARK-017: salvar sqm.ark_offload_snapshot completo antes de desativar offload
	if ! command -v ark_sqm_save_offload_state >/dev/null 2>&1 || ! ark_sqm_save_offload_state >/dev/null 2>&1; then
		if [ "$(_doc_uci get sqm.ark_offload_snapshot 2>/dev/null || true)" != "state" ]; then
			_doc_uci set sqm.ark_offload_snapshot=state || true
			_doc_uci set sqm.ark_offload_snapshot.enabled=0 || true
			for _opt in flow_offloading flow_offloading_hw; do
				_val="$(_doc_uci get "firewall.@defaults[0].$_opt" 2>/dev/null || printf '__unset__')"
				[ -n "$_val" ] || _val='__unset__'
				_doc_uci set "sqm.ark_offload_snapshot.saved_${_opt}=${_val}" || true
			done
			for _opt in ipv4 ipv6; do
				_stop_file="${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_${_opt}_stop"
				_val='__unset__'
				[ ! -f "$_stop_file" ] || read -r _val < "$_stop_file"
				[ -n "$_val" ] || _val='__unset__'
				_doc_uci set "sqm.ark_offload_snapshot.saved_ecm_${_opt}=${_val}" || true
			done
			_doc_uci set sqm.ark_offload_snapshot.ready=1 || true
			_doc_uci commit sqm 2>/dev/null || true
		fi
	fi
	_doc_uci set firewall.@defaults[0].flow_offloading=0
	_doc_uci set firewall.@defaults[0].flow_offloading_hw=0
	_doc_uci commit firewall 2>/dev/null || true
	[ -z "${ARK_ROOT:-}" ] && command -v nft >/dev/null 2>&1 && nft delete flowtable inet fw4 ft 2>/dev/null || true
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	# Pausar Qualcomm QSDK ECM quando aplicavel
	_ecm_dir="${ARK_ROOT:-}/sys/kernel/debug/ecm"
	for _opt in ipv4 ipv6; do
		[ -f "$_ecm_dir/front_end_${_opt}_stop" ] && printf '1\n' > "$_ecm_dir/front_end_${_opt}_stop" 2>/dev/null || true
	done
	[ -f "$_ecm_dir/ecm_db/defunct_all" ] && printf '1\n' > "$_ecm_dir/ecm_db/defunct_all" 2>/dev/null || true
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune reload >/dev/null 2>&1 || true
}

_doc_rfc9096_ok() {
	[ -z "$(_doc_uci get dhcp.lan.ra_prefer_old 2>/dev/null || true)" ] || return 1
	[ -z "$(_doc_uci get dhcp.lan.ra_useleasetime 2>/dev/null || true)" ] || return 1
	[ "$(_doc_uci get dhcp.odhcpd 2>/dev/null || true)" = "odhcpd" ] || return 1
	[ "$(_doc_uci get dhcp.odhcpd.piodir 2>/dev/null || true)" = "/tmp/odhcpd-piodir" ] || return 1
	[ "$(_doc_uci get dhcp.odhcpd.piofolder 2>/dev/null || true)" = "/tmp/odhcpd-piodir" ] || return 1
	[ "$(_doc_uci get dhcp.lan.max_preferred_lifetime 2>/dev/null || true)" = "45m" ] || return 1
	[ "$(_doc_uci get dhcp.lan.max_valid_lifetime 2>/dev/null || true)" = "90m" ] || return 1
	return 0
}

_doc_rfc9096_sync() {
	if command -v ark_sync_rfc9096_odhcpd >/dev/null 2>&1; then
		ark_sync_rfc9096_odhcpd
	fi
	_doc_uci delete dhcp.lan.ra_prefer_old 2>/dev/null || true
	_doc_uci delete dhcp.lan.ra_useleasetime 2>/dev/null || true
	_doc_uci set dhcp.odhcpd=odhcpd
	_doc_uci set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'
	_doc_uci set dhcp.odhcpd.piofolder='/tmp/odhcpd-piodir'
	_doc_uci set dhcp.lan.max_preferred_lifetime='45m'
	_doc_uci set dhcp.lan.max_valid_lifetime='90m'
}

_ark_dns_probe_local_port() {
	local port="${1:-53}" domain="${2:-cloudflare.com}" out="" ans_count=0
	[ -n "${ARK_ROOT:-}" ] && [ "${ARK_DOCTOR_FORCE_DNS_PROBE:-0}" != "1" ] && return 0
	command -v nslookup >/dev/null 2>&1 || return 0
	if command -v timeout >/dev/null 2>&1; then
		out="$(timeout 2 nslookup -port="$port" "$domain" 127.0.0.1 2>/dev/null || true)"
	else
		out="$(nslookup -port="$port" "$domain" 127.0.0.1 2>/dev/null || true)"
	fi
	ans_count="$(printf '%s\n' "$out" | grep -c '^Address' 2>/dev/null || echo 0)"
	[ "$ans_count" -ge 2 ] 2>/dev/null && return 0
	printf '%s\n' "$out" | grep -q 'Name:' && return 0
	return 1
}

ark_doctor_audit() {
	local auto_fix format log_details root_prefix uci_cmd mem_total_kb mem_free_kb mem_total_mb mem_free_mb top_proc pid max_p
	local max_r p overlay_free_kb sqm_has_active wan proto wan_dev expected_sqm_dev sqm_sec sqm_enabled cur_sqm_iface cur_ov
	local cur_ll cur_mpu exp_ov exp_ll exp_mpu ov_reason ov_mismatch cur_mtu dev_mtu phys_dev dev_sec_count dev_has_non_1508
	local s s_mtu real_phys_mtu real_ppp_mtu expected_ppp_mtu probed_ppp_mtu mtu_defect mtu_err_msg has_ppe flow_offload mwan_active_count w
	local flow_offload_hw dnsmasq_pid lease_file lease_count dhcp_ignore sat_sqm_active sat_mwan_active igmp_cfg igmp_dev real_igmp has_uci_mesh sec
	local orphan_mesh iface legacy_rules fw_user_file fw_user_has_iptables upnp_is_legacy sqm_is_legacy culprit q_dir has_zombie_dhcp has_bad_wan6_dev has_wan6_configured
	local dev="" parent_wan="" seen_wan6_parents="" v6_mode="" missing_wan6="" lan_cur_ra="" ipv6_mode_chk="" has_managed_ra="" flg="" lan_slaac_active="" lan_wan_pfx_conflict=""
	local pfx mac_collision_found mac_collision_dev mac_collision_val wan_macs w_iface w_dev w_mac d_sec lan_ports p_mac p_mac_lower
	local pio_chk_f pio_chk_p _act_pfx _sqm_active _doh_running _doh_match _wan_z _rt_p64 _p_match _ap exp_rt6 wan6_p2p_pfx bad_ip6 bad_rt6 hp_f
	local wm rogue_netdev_found t ipv6_mode wan_has_ipv6 wan6_proto lan_ra lan_dhcpv6 filter_aaaa relay expected_service wan_masq6
	local z_idx z_name mwan3_conf orphan_mwan_found orphan_names m_iface net_proto net_auto net_dev m_mem target_if t_proto
	local t_dev user_wifi_disabled total_radios disabled_radios r sec1 other_sec fix_sec chk_sec kv_sec chk_iface cur_year
	local cur_date_str cur_tz clock_has_fake_rtc ntp_srv_en intercept_status intercept_desc ct_count ct_max ct_pct dist_target has_native_hw_queues cpu_cores_chk
	local irq_running ap_conflict_found ap_conflict_svcs xlat_found xlat_secs xlat_s wan_proto_v4 mwan_cnt w_auto w_dis w_proto
	local usteer_ssid_mismatch kv_enc u_init_script
	local doc_v6_mode lan_v6_ok lan_dns_v6 lan_dns_bad lan_pref64 nat64_per_dev_cnt nat64_s nat64_required nat64_scope
	local nat64_sh_path nat64_fw_inc nat64_nft_path nat64_jool_bin nat64_issues nat64_pref64 nat64_lan_dns nat64_stale
	auto_fix="${1:-0}"
	format="${2:-text}"
	errors=0
	warnings=0
	fixes_applied=0
	checks=""
	log_details=""
	root_prefix="${ARK_ROOT:-}"
	uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"

	add_check() {
		local c_name="$1" c_status="$2" c_msg="$3"
		local c_json
		# O resumo deriva dos resultados emitidos, inclusive caminhos sem reparo.
		case "$c_status" in
			WARN) warnings=$((warnings + 1)) ;;
			FAIL) errors=$((errors + 1)) ;;
		esac
		c_json=$(printf '{"name":"%s","status":"%s","message":"%s"}' \
			"$(json_escape "$c_name")" "$(json_escape "$c_status")" "$(json_escape "$c_msg")")
		if [ -z "$checks" ]; then checks="$c_json"; else checks="$checks,$c_json"; fi

		if [ "$c_status" != "OK" ]; then
			log_details="${log_details}  [${c_status}] ${c_name}: ${c_msg}
"
		fi

		if [ "$format" = "text" ]; then
			case "$c_status" in
				OK)    printf '\033[1;32m[  OK  ]\033[0m %s: %s\n' "$c_name" "$c_msg" ;;
				WARN)  printf '\033[1;33m[ AVISO]\033[0m %s: %s\n' "$c_name" "$c_msg" ;;
				FAIL)  printf '\033[1;31m[ FALHA]\033[0m %s: %s\n' "$c_name" "$c_msg" ;;
				FIXED) printf '\033[1;36m[ REPARADO]\033[0m %s: %s\n' "$c_name" "$c_msg" ;;
			esac
		fi
	}

	[ "$format" = "text" ] && {
		printf '============================================================\n'
		printf '            ARK DOCTOR: AUDITORIA DO ROTEADOR              \n'
		printf '============================================================\n'
	}

	# 1. Checagem de Hardware e Memoria
	mem_total_kb="$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_free_kb="$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_total_mb=$((mem_total_kb / 1024))
	mem_free_mb=$((mem_free_kb / 1024))
	if [ "$mem_free_mb" -lt 20 ] && [ "$mem_total_mb" -gt 0 ]; then
		top_proc="$(awk '
		FNR == 1 {
			if (FILENAME ~ /\/statm$/) {
				split(FILENAME, p, "/"); pid=p[3]; r[pid]=$2*4; if (pid>0) pids[c++]=pid;
			} else if (FILENAME ~ /\/comm$/) {
				split(FILENAME, p, "/"); pid=p[3]; comm[pid]=$0;
			}
		}
		END {
			max_p=0; max_r=0
			for (i=0; i<c; i++) {
				p=pids[i]
				if (r[p] > max_r) { max_r=r[p]; max_p=p; }
			}
			if (max_r > 0) printf "%s (%d MB RSS)", (comm[max_p] ? comm[max_p] : "PID " max_p), int(max_r/1024)
		}
		' /proc/[0-9]*/statm /proc/[0-9]*/comm 2>/dev/null)"
		[ -n "$top_proc" ] && top_info=" Maior consumidor: $top_proc." || top_info=""
		if [ "$auto_fix" = 1 ]; then
			sync 2>/dev/null || true
			echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
			mem_free_kb="$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
			mem_free_mb=$((mem_free_kb / 1024))
			fixes_applied=$((fixes_applied + 1))
			add_check "Memoria RAM" "FIXED" "Caches reciclados. Memoria livre recuperada para ${mem_free_mb}MB.${top_info}"
		else
			add_check "Memoria RAM" "WARN" "RAM critica: apenas ${mem_free_mb}MB livres de ${mem_total_mb}MB.${top_info}"
		fi
	else
		add_check "Memoria RAM" "OK" "${mem_free_mb}MB livres de ${mem_total_mb}MB disponiveis."
	fi

	# 1b. Coerencia de ZRAM e Compressao de RAM
	local zram_active=0
	grep -q zram /proc/swaps 2>/dev/null && zram_active=1
	local doc_cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	local doc_is_mips=0
	case "$(uname -m 2>/dev/null || echo '')" in mips*) doc_is_mips=1 ;; esac
	local doc_is_low_end_mips=0
	[ "$doc_is_mips" = 1 ] && [ "$doc_cpu_cores" -le 1 ] && doc_is_low_end_mips=1
	local doc_swappiness="$(sysctl -n vm.swappiness 2>/dev/null || echo 60)"

	if [ "$zram_active" = 1 ]; then
		local swap_line="$(grep zram /proc/swaps 2>/dev/null | head -n 1)"
		local swap_size_mb=$(( $(echo "$swap_line" | awk '{print $3}') / 1024 ))
		local swap_used_mb=$(( $(echo "$swap_line" | awk '{print $4}') / 1024 ))

		if [ "$mem_total_mb" -ge 512 ]; then
			add_check "Coerencia de ZRAM" "WARN" "ZRAM ativo em hardware de alta capacidade (${mem_total_mb}MB RAM). Desnecessario; desative para poupar CPU."
		elif [ "$doc_is_low_end_mips" = 1 ] && [ "$doc_swappiness" -gt 25 ]; then
			if [ "$auto_fix" = 1 ]; then
				sysctl -q -w vm.swappiness=15 2>/dev/null || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Coerencia de ZRAM" "FIXED" "Agressividade do ZRAM reduzida (swappiness=15) para proteger CPU mono-core contra saturacao."
			else
				add_check "Coerencia de ZRAM" "WARN" "ZRAM ativo com swappiness alta (${doc_swappiness}) em processador mono-core. Risco de 100% CPU."
			fi
		else
			add_check "Coerencia de ZRAM" "OK" "ZRAM ativo (${swap_size_mb}MB alocados, ${swap_used_mb}MB em uso) blindando o sistema contra OOM."
		fi
	else
		if [ "$mem_total_mb" -ge 512 ]; then
			add_check "Coerencia de ZRAM" "OK" "Hardware potente (${mem_total_mb}MB RAM). ZRAM desligado preservando 100% da CPU."
		elif [ "$doc_is_low_end_mips" = 1 ]; then
			add_check "Coerencia de ZRAM" "OK" "ZRAM desativado preservando CPU mono-core contra sobrecarga de compressao."
		else
			add_check "Coerencia de ZRAM" "OK" "ZRAM inativo em hardware modesto (${mem_free_mb}MB livres). Ative na Central se sofrer picos de RAM."
		fi
	fi

	# 2. Checagem do Espaco em Flash (/overlay)
	local overlay_total_kb="" overlay_warn_kb=2048 _df_ovl=""
	_df_ovl="$(df -Pk "${ARK_ROOT}/overlay" 2>/dev/null | awk 'NR==2 {print $2 " " $4}')"
	overlay_total_kb="${_df_ovl%% *}"; overlay_free_kb="${_df_ovl#* }"
	[ "$_df_ovl" = "$overlay_total_kb" ] && overlay_free_kb=""
	case "$overlay_total_kb" in ''|*[!0-9]*) overlay_total_kb='' ;; esac
	case "$overlay_free_kb" in ''|*[!0-9]*) overlay_free_kb='' ;; esac
	[ -n "$overlay_total_kb" ] && [ "$overlay_total_kb" -gt 0 ] && [ "$overlay_total_kb" -le 8192 ] && overlay_warn_kb=512
	if [ -z "$overlay_free_kb" ]; then
		add_check "Espaco Flash (/overlay)" "WARN" "Espaco livre desconhecido: verifique o mount gravavel antes de instalar pacotes."
	elif [ "$overlay_free_kb" -le "$overlay_warn_kb" ]; then
		add_check "Espaco Flash (/overlay)" "WARN" "Espaco livre baixo: ${overlay_free_kb}KB. Libere espaco pelo gerenciador de pacotes; locks e temporarios de terceiros foram preservados."
	else
		add_check "Espaco Flash (/overlay)" "OK" "$((overlay_free_kb / 1024))MB livres no armazenamento gravavel."
	fi

	# 2b. Checagem de Saude do Storage (Read-Only)
	if awk '$2 == "/overlay" {print $4}' /proc/mounts 2>/dev/null | grep -q "^ro,"; then
		add_check "Saude do Storage (/overlay)" "FAIL" "SISTEMA READ-ONLY DETECTADO! Possivel falha no chip Flash. Faca backup imediatamente."
	elif awk '$2 == "/" {print $4}' /proc/mounts 2>/dev/null | grep -q "^ro," && grep -q "/overlay" /proc/mounts 2>/dev/null; then
		# fallback if overlay is somehow masked
		add_check "Saude do Storage (/overlay)" "FAIL" "SISTEMA ROOT READ-ONLY DETECTADO! Possivel corrupcao na Flash."
	else
		add_check "Saude do Storage (/overlay)" "OK" "Sistema de arquivos operando de forma saudavel (Read/Write)."
	fi

	# 2c. Checagem de OOM Killer no Kernel
	if dmesg 2>/dev/null | grep -qi "Out of memory: Killed process"; then
		add_check "OOM Killer (Kernel)" "WARN" "Eventos de falta de memoria (Out of memory) registrados recentemente no dmesg."
	else
		add_check "OOM Killer (Kernel)" "OK" "Kernel estavel. Sem registros de OOM Killer."
	fi

	# 3. Checagem de Interfaces WAN & SQM Alignment & Baby Jumbo
	sqm_has_active=0
	for wan in $(active_wan_networks); do
		proto="$(uci -q get "network.$wan.proto")"
		wan_dev="$(uci -q get "network.$wan.device")"
		expected_sqm_dev="$(sqm_device_for_network "$wan")"
		sqm_sec="$(sqm_section_for_network "$wan")"

		# Verifica se a secao SQM existe
		if { [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && uci -q get "sqm.$sqm_sec" >/dev/null 2>&1; then
			sqm_enabled="$(uci -q get "sqm.$sqm_sec.enabled")"
			cur_sqm_iface="$(uci -q get "sqm.$sqm_sec.interface")"
			[ "$sqm_enabled" = 1 ] && sqm_has_active=1
			if [ "$sqm_enabled" = 1 ]; then
				if [ -n "$cur_sqm_iface" ] && [ "$cur_sqm_iface" != "$expected_sqm_dev" ]; then
					if [ "$auto_fix" = 1 ]; then
						uci -q set "sqm.$sqm_sec.interface=$expected_sqm_dev"
						uci commit sqm
						fixes_applied=$((fixes_applied + 1))
						add_check "SQM $wan" "FIXED" "Corrigido dispositivo de '$cur_sqm_iface' para '$expected_sqm_dev'."
					else
						add_check "SQM $wan" "FAIL" "Desalinhado: configurado '$cur_sqm_iface', esperado '$expected_sqm_dev'."
					fi
				else
					add_check "SQM $wan" "OK" "Fila vinculada corretamente a $cur_sqm_iface."
				fi

				# 3.1. Auditoria de Enquadramento e Overhead SQM (Bufferbloat Mitigation)
				# L4-P0-73: ler tcMPU (upstream sqm-scripts) com fallback para mpu, preservar linklayer=atm (ADSL) e checar qdisc antes de exigir opcoes CAKE
				local cur_qdisc cur_eng is_cake_sqm=0
				cur_qdisc="$(uci -q get "sqm.$sqm_sec.qdisc" 2>/dev/null || echo cake)"
				[ -n "$cur_qdisc" ] || cur_qdisc="cake"
				cur_eng="$(uci -q get "sqm.$sqm_sec.ark_engine" 2>/dev/null || echo cake)"
				case "$cur_qdisc" in
					cake|cake_mq)
						[ "$cur_eng" != "hfsc_fq_codel" ] && is_cake_sqm=1
						;;
				esac
				cur_ov="$(uci -q get "sqm.$sqm_sec.overhead")"
				cur_ll="$(uci -q get "sqm.$sqm_sec.linklayer")"
				cur_mpu="$(uci -q get "sqm.$sqm_sec.tcMPU" 2>/dev/null || true)"
				[ -n "$cur_mpu" ] || cur_mpu="$(uci -q get "sqm.$sqm_sec.mpu" 2>/dev/null || true)"

				local wan_media="auto" _doc_fr _doc_fr_rest exp_kw="none"
				if command -v ark_wan_get_media >/dev/null 2>&1; then
					wan_media="$(ark_wan_get_media "$wan" 2>/dev/null || echo auto)"
				elif command -v _ark_sqm_wan_media >/dev/null 2>&1; then
					wan_media="$(_ark_sqm_wan_media "$wan" 2>/dev/null || echo auto)"
				fi
				exp_ov=""
				exp_ll="ethernet"
				exp_mpu="64"
				ov_reason=""
				if command -v ark_wan_recommended_framing >/dev/null 2>&1; then
					_doc_fr="$(ark_wan_recommended_framing "$wan" 2>/dev/null || true)"
				elif command -v _ark_sqm_wan_framing >/dev/null 2>&1; then
					_doc_fr="$(_ark_sqm_wan_framing "$wan" 2>/dev/null || true)"
				fi
				if [ -n "$_doc_fr" ]; then
					exp_ll="${_doc_fr%% *}"; _doc_fr_rest="${_doc_fr#* }"
					exp_ov="${_doc_fr_rest%% *}"; _doc_fr_rest="${_doc_fr_rest#* }"
					exp_mpu="${_doc_fr_rest%% *}"; exp_kw="${_doc_fr_rest#* }"
				elif [ "$proto" = "pppoe" ]; then
					exp_ov="44"
					exp_mpu="84"
				elif [ "$proto" = "dhcp" ] || [ "$proto" = "static" ]; then
					exp_ov="18"
					exp_mpu="64"
				fi
				case "$wan_media:$proto" in
					docsis:*) ov_reason="Cabo DOCSIS (enquadramento L2 18B/mpu 64)" ;;
					ftth_pon:pppoe) ov_reason="Fibra FTTH/PPPoE (cobertura L1/L2 anti-bufferbloat)" ;;
					ftth_pon:*) ov_reason="Fibra FTTH/IPoE (enquadramento L1/L2 Ethernet)" ;;
					vdsl_ptm:*) ov_reason="VDSL2 PTM (enquadramento 64/65B + keyword ptm)" ;;
					adsl_atm:*) ov_reason="ADSL ATM (celulas 53B, linklayer=atm)" ;;
					starlink_leo:*) ov_reason="Starlink LEO (enquadramento Ethernet L2)" ;;
					lte_5g_fwa:*) ov_reason="4G/5G FWA (enquadramento portadora celular)" ;;
					wisp_radio:*) ov_reason="Radio Fixo / WISP (enquadramento Ethernet L2)" ;;
					ethernet_direct:*) ov_reason="Ethernet Direta / Link Dedicado" ;;
					*:pppoe) ov_reason="Fibra GPON/PPPoE (cobertura total L1/L2 anti-bufferbloat)" ;;
					*) ov_reason="Ethernet / Cabo DOCSIS (enquadramento L2 padrao)" ;;
				esac

				local wf_aplus_doc
				wf_aplus_doc="$(uci -q get "sqm.$sqm_sec.waveform_aplus" 2>/dev/null || uci -q get equipe_dashboard.settings.waveform_aplus_mode 2>/dev/null || echo 1)"
				if [ "$wf_aplus_doc" = "0" ]; then
					add_check "SQM Overhead $wan" "OK" "Modo Manual ativo (${cur_ov:-0}B, linklayer=${cur_ll:-none}); preferencia do usuario preservada."
				elif [ "$cur_ll" = "none" ] && { [ -z "$cur_ov" ] || [ "$cur_ov" = "0" ]; }; then
					add_check "SQM Overhead $wan" "OK" "Sem overhead (0B, linklayer=none) configurado explicitamente e preservado."
				elif [ "$cur_ll" = "atm" ]; then
					add_check "SQM Overhead $wan" "OK" "Enquadramento ADSL/ATM preservado (${cur_ov:-0}B, linklayer=atm)."
				elif [ "$exp_ll" = "atm" ]; then
					if [ "$auto_fix" = 1 ]; then
						uci -q set "sqm.$sqm_sec.linklayer=atm"
						uci -q set "sqm.$sqm_sec.overhead=${exp_ov:-44}"
						uci -q delete "sqm.$sqm_sec.tcMPU"
						uci -q delete "sqm.$sqm_sec.mpu"
						uci commit sqm
						[ -z "${ARK_ROOT:-}" ] && [ "$sqm_enabled" = 1 ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
						[ "$is_cake_sqm" = "1" ] && command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
						fixes_applied=$((fixes_applied + 1))
						add_check "SQM Overhead $wan" "FIXED" "Overhead corrigido para ${exp_ov:-44}B (linklayer=atm) para $ov_reason."
					else
						add_check "SQM Overhead $wan" "FAIL" "Desalinhado: configurado '${cur_ov:-0}B' (${cur_ll:-none}), esperado ${exp_ov:-44}B (linklayer=atm) para $ov_reason."
					fi
				elif [ -n "$exp_ov" ]; then
					ov_mismatch=0
					if [ "$cur_ll" != "$exp_ll" ]; then
						ov_mismatch=1
					elif [ "$cur_mpu" != "64" ] && [ "$cur_mpu" != "84" ]; then
						ov_mismatch=1
					elif [ "$cur_ov" != "$exp_ov" ]; then
						case "$wan_media:$proto" in
							docsis:*)
								case "$cur_ov" in 18|22|26) ;; *) ov_mismatch=1 ;; esac
								;;
							vdsl_ptm:*)
								case "$cur_ov" in 22|26|30|34) ;; *) ov_mismatch=1 ;; esac
								;;
							ftth_pon:pppoe|auto:pppoe)
								case "$cur_ov" in 44|48|52|34|28) ;; *) ov_mismatch=1 ;; esac
								;;
							ftth_pon:*|ethernet_direct:*)
								case "$cur_ov" in 38|42|46|44|34) ;; *) ov_mismatch=1 ;; esac
								;;
							*)
								case "$cur_ov" in 18|22|26|38|42) ;; *) ov_mismatch=1 ;; esac
								;;
						esac
					fi

					if [ "$ov_mismatch" = 1 ]; then
						local fix_mpu="${exp_mpu:-64}"
						case "$fix_mpu" in ''|0|*[!0-9]*) fix_mpu=64 ;; esac
						if [ "$auto_fix" = 1 ]; then
							uci -q set "sqm.$sqm_sec.linklayer=$exp_ll"
							uci -q set "sqm.$sqm_sec.linklayer_advanced=1"
							uci -q set "sqm.$sqm_sec.overhead=$exp_ov"
							uci -q set "sqm.$sqm_sec.tcMTU=2047"
							uci -q set "sqm.$sqm_sec.tcTSIZE=512"
							uci -q set "sqm.$sqm_sec.tcMPU=$fix_mpu"
							uci -q set "sqm.$sqm_sec.mpu=$fix_mpu"
							uci -q set "sqm.$sqm_sec.linklayer_adaptation_mechanism=default"
							uci commit sqm
							[ -z "${ARK_ROOT:-}" ] && [ "$sqm_enabled" = 1 ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
							[ "$is_cake_sqm" = "1" ] && command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
							fixes_applied=$((fixes_applied + 1))
							add_check "SQM Overhead $wan" "FIXED" "Overhead corrigido de '${cur_ov:-0}B' para ${exp_ov}B ($exp_ll, mpu $fix_mpu) para $ov_reason."
						else
							add_check "SQM Overhead $wan" "FAIL" "Desalinhado: configurado '${cur_ov:-0}B' (${cur_ll:-none}, mpu=${cur_mpu:-0}), esperado ${exp_ov}B ($exp_ll, mpu $fix_mpu) para $ov_reason."
						fi
					else
						add_check "SQM Overhead $wan" "OK" "Enquadramento calibrado: ${cur_ov}B ($cur_ll, mpu $cur_mpu)."
					fi
				fi

				if [ "$is_cake_sqm" = "1" ] && [ "$wf_aplus_doc" = "0" ]; then
					add_check "SQM CAKE $wan" "OK" "Modo Manual ativo (waveform_aplus=0); opcoes CAKE customizadas preservadas."
				elif [ "$is_cake_sqm" = "1" ]; then
					local exp_mlim="64M"
					command -v ark_cake_memlimit >/dev/null 2>&1 && exp_mlim="$(ark_cake_memlimit)"
					local down_doc="$(uci -q get "sqm.$sqm_sec.download" || echo 0)"
					local up_doc="$(uci -q get "sqm.$sqm_sec.upload" || echo 0)"
					local exp_ack="no-ack-filter"
					command -v ark_sqm_ack_filter_opt >/dev/null 2>&1 && exp_ack="$(ark_sqm_ack_filter_opt "$down_doc" "$up_doc" "$wan")"
					local exp_irtt="rtt 100ms"
					command -v ark_sqm_ingress_rtt_opt >/dev/null 2>&1 && exp_irtt="$(ark_sqm_ingress_rtt_opt "$down_doc" "$wan")"
					local exp_imode="ingress"
					command -v ark_sqm_ingress_mode_opt >/dev/null 2>&1 && exp_imode="$(ark_sqm_ingress_mode_opt "$down_doc" "$wan")"
					local exp_egso="split-gso" exp_igso="split-gso" exp_ewash="wash"
					if command -v ark_sqm_gso_opt >/dev/null 2>&1; then
						exp_egso="$(ark_sqm_gso_opt "$up_doc")"
						exp_igso="$(ark_sqm_gso_opt "$down_doc")"
					elif command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; then
						exp_egso="no-split-gso"
						exp_igso="no-split-gso"
					fi
					if command -v ark_sqm_egress_wash_opt >/dev/null 2>&1; then
						exp_ewash="$(ark_sqm_egress_wash_opt "$wan")"
					fi
					local doc_need_ptm=0
					if [ "$exp_kw" = "ptm" ] || [ "$wan_media" = "vdsl_ptm" ]; then
						doc_need_ptm=1
					fi
					local exp_itin="diffserv4"
					local exp_ihost="dual-dsthost"
					if command -v ark_cake_use_besteffort_ingress >/dev/null 2>&1; then
						if ark_cake_use_besteffort_ingress "$sqm_sec" "$down_doc"; then
							exp_itin="besteffort"
							exp_ihost="flows"
						fi
					else
						local exp_dscp_cut=330000
						command -v ark_sqm_ingress_diffserv_cutoff_kbps >/dev/null 2>&1 && exp_dscp_cut="$(ark_sqm_ingress_diffserv_cutoff_kbps "$sqm_sec")"
						if [ "$down_doc" -gt "$exp_dscp_cut" ] 2>/dev/null; then
							exp_itin="besteffort"
							exp_ihost="flows"
						fi
					fi
					cur_iq="$(uci -q get "sqm.$sqm_sec.iqdisc_opts")"
					cur_eq="$(uci -q get "sqm.$sqm_sec.eqdisc_opts")"
					local iq_mismatch=0
					if [ "$(uci -q get "sqm.$sqm_sec.squash_ingress" || echo 1)" = "1" ]; then
						if [ "$exp_itin" = "besteffort" ] && ! _doc_has_token "$cur_iq" 'besteffort'; then
							iq_mismatch=1
						elif [ "$exp_itin" = "diffserv4" ] && _doc_has_token "$cur_iq" 'besteffort'; then
							iq_mismatch=1
						fi
						if [ "$wf_aplus_doc" != "0" ]; then
							if ! _doc_has_token "$cur_iq" "$exp_irtt"; then
								iq_mismatch=1
							fi
						elif ! printf '%s' "$cur_iq" | grep -qE '(^| )(rtt|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)( |$)'; then
							iq_mismatch=1
						fi
						if [ -z "$exp_imode" ] && _doc_has_token "$cur_iq" 'ingress'; then
							iq_mismatch=1
						elif [ -n "$exp_imode" ] && ! _doc_has_token "$cur_iq" 'ingress'; then
							iq_mismatch=1
						fi
						if [ "$exp_igso" = "split-gso" ] && _doc_has_token "$cur_iq" 'no-split-gso'; then
							iq_mismatch=1
						elif [ "$exp_igso" = "no-split-gso" ] && ! _doc_has_token "$cur_iq" 'no-split-gso'; then
							iq_mismatch=1
						fi
						if [ "$doc_need_ptm" = "1" ] && ! _doc_has_token "$cur_iq" 'ptm'; then
							iq_mismatch=1
						fi
						if ! _doc_has_token "$cur_iq" "memlimit $exp_mlim"; then
							iq_mismatch=1
						fi
					fi
					local eq_mismatch=0
					if _doc_has_token "$cur_eq" 'rtt 50ms' || ! _doc_has_token "$cur_eq" "$exp_ack" || ! _doc_has_token "$cur_eq" "$exp_ewash" || ! _doc_has_token "$cur_eq" "memlimit $exp_mlim"; then
						eq_mismatch=1
					fi
					if [ "$exp_ack" = "ack-filter" ] && _doc_has_token "$cur_eq" 'no-ack-filter'; then
						eq_mismatch=1
					elif [ "$exp_ack" = "no-ack-filter" ] && _doc_has_token "$cur_eq" 'ack-filter'; then
						eq_mismatch=1
					fi
					if [ "$exp_egso" = "split-gso" ] && _doc_has_token "$cur_eq" 'no-split-gso'; then
						eq_mismatch=1
					elif [ "$exp_egso" = "no-split-gso" ] && ! _doc_has_token "$cur_eq" 'no-split-gso'; then
						eq_mismatch=1
					fi
					if [ "$doc_need_ptm" = "1" ] && ! _doc_has_token "$cur_eq" 'ptm'; then
						eq_mismatch=1
					fi
					if [ "$iq_mismatch" = 1 ] || [ "$eq_mismatch" = 1 ]; then
						if [ "$auto_fix" = 1 ]; then
							uci -q set "sqm.$sqm_sec.qdisc_advanced=1"
							uci -q set "sqm.$sqm_sec.qdisc_really_really_advanced=1"
							if [ "$exp_itin" = "besteffort" ]; then
								[ -n "$cur_iq" ] || cur_iq="besteffort flows nonat wash $exp_igso"
								cur_iq="$(printf '%s\n' "$cur_iq" | awk '{for(i=1;i<=NF;i++){if($i=="diffserv4")$i="besteffort";else if($i=="dual-dsthost")$i="flows";else if($i=="nat")$i="nonat"} print}')"
								_doc_has_token "$cur_iq" 'nonat' || cur_iq="$cur_iq nonat"
							else
								[ -n "$cur_iq" ] || cur_iq="diffserv4 nat dual-dsthost wash $exp_igso"
								cur_iq="$(printf '%s\n' "$cur_iq" | awk '{for(i=1;i<=NF;i++){if($i=="besteffort")$i="diffserv4";else if($i=="flows")$i="dual-dsthost";else if($i=="nonat")$i="nat"} print}')"
								_doc_has_token "$cur_iq" 'nat' || cur_iq="$cur_iq nat"
							fi
							if _doc_has_token "$cur_iq" 'nowash'; then
								cur_iq="$(printf '%s\n' "$cur_iq" | awk '{for(i=1;i<=NF;i++) if($i=="nowash") $i="wash"; print}')"
							elif ! _doc_has_token "$cur_iq" 'wash'; then
								cur_iq="$cur_iq wash"
							fi
							if [ "$exp_igso" = "split-gso" ]; then
								if _doc_has_token "$cur_iq" 'no-split-gso'; then
									cur_iq="$(printf '%s\n' "$cur_iq" | awk '{for(i=1;i<=NF;i++) if($i=="no-split-gso") $i="split-gso"; print}')"
								elif ! _doc_has_token "$cur_iq" 'split-gso'; then
									cur_iq="$cur_iq split-gso"
								fi
							else
								if _doc_has_token "$cur_iq" 'split-gso'; then
									cur_iq="$(printf '%s\n' "$cur_iq" | awk '{for(i=1;i<=NF;i++) if($i=="split-gso") $i="no-split-gso"; print}')"
								elif ! _doc_has_token "$cur_iq" 'no-split-gso'; then
									cur_iq="$cur_iq no-split-gso"
								fi
							fi
							if [ "$wf_aplus_doc" != "0" ]; then
								if printf '%s' "$cur_iq" | grep -qE '(^| )rtt [0-9]+ms( |$)'; then
									cur_iq="$(printf '%s' "$cur_iq" | sed -E "s/rtt [0-9]+ms/$exp_irtt/g")"
								elif ! printf '%s' "$cur_iq" | grep -qE '(^| )(rtt|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)( |$)'; then
									cur_iq="$cur_iq $exp_irtt"
								fi
							elif ! printf '%s' "$cur_iq" | grep -qE '(^| )(rtt|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)( |$)'; then
								cur_iq="$cur_iq $exp_irtt"
							fi
							if [ -z "$exp_imode" ] && _doc_has_token "$cur_iq" 'ingress'; then
								cur_iq="$(printf '%s' "$cur_iq" | sed -E 's/(^| )ingress( |$)/ /g' | tr -s ' ' | sed 's/^ //; s/ $//')"
							elif [ -n "$exp_imode" ] && ! _doc_has_token "$cur_iq" 'ingress'; then
								cur_iq="$cur_iq ingress"
							fi
							if [ "$doc_need_ptm" = "1" ] && ! _doc_has_token "$cur_iq" 'ptm'; then
								cur_iq="$cur_iq ptm"
							fi
							if _doc_has_token "$cur_iq" 'memlimit'; then
								cur_iq="$(printf '%s' "$cur_iq" | sed "s/memlimit [0-9]*[kKmMgGbB]*/memlimit $exp_mlim/g")"
							else
								cur_iq="$cur_iq memlimit $exp_mlim"
							fi
							uci -q set "sqm.$sqm_sec.iqdisc_opts=$(printf '%s' "$cur_iq" | tr -s ' ' | sed 's/^ //; s/ $//')"

							[ -n "$cur_eq" ] || cur_eq="diffserv4 nat dual-srchost $exp_ewash $exp_ack $exp_egso"
							if [ "$exp_ewash" = "nowash" ]; then
								if _doc_has_token "$cur_eq" 'wash'; then
									cur_eq="$(printf '%s\n' "$cur_eq" | awk '{for(i=1;i<=NF;i++) if($i=="wash") $i="nowash"; print}')"
								elif ! _doc_has_token "$cur_eq" 'nowash'; then
									cur_eq="$cur_eq nowash"
								fi
							else
								if _doc_has_token "$cur_eq" 'nowash'; then
									cur_eq="$(printf '%s\n' "$cur_eq" | awk '{for(i=1;i<=NF;i++) if($i=="nowash") $i="wash"; print}')"
								elif ! _doc_has_token "$cur_eq" 'wash'; then
									cur_eq="$cur_eq wash"
								fi
							fi
							# Egress uses standard 100ms RTT / 5ms target - strip rtt 50ms from upload
							cur_eq="$(printf '%s' "$cur_eq" | sed 's/ *rtt 50ms//g')"
							# Symmetrical vs Asymmetrical ACK Filter intelligence (exact token match)
							if ! _doc_has_token "$cur_eq" "$exp_ack" || _doc_has_token "$cur_eq" 'no-no-ack-filter' || \
							   { [ "$exp_ack" = "ack-filter" ] && _doc_has_token "$cur_eq" 'no-ack-filter'; } || \
							   { [ "$exp_ack" = "no-ack-filter" ] && _doc_has_token "$cur_eq" 'ack-filter'; }; then
								cur_eq="$(printf '%s\n' "$cur_eq" | awk -v ack_opt="$exp_ack" '{
									out=""; seen=0;
									for(i=1;i<=NF;i++){
										if($i=="ack-filter" || $i=="no-ack-filter" || $i=="no-no-ack-filter"){
											if(!seen){ out=(out ? out " " : "") ack_opt; seen=1 }
										} else {
											out=(out ? out " " : "") $i
										}
									}
									if(!seen) out=(out ? out " " : "") ack_opt;
									print out
								}')"
							fi
							if _doc_has_token "$cur_eq" 'memlimit'; then
								cur_eq="$(printf '%s' "$cur_eq" | sed "s/memlimit [0-9]*[kKmMgGbB]*/memlimit $exp_mlim/g")"
							else
								cur_eq="$cur_eq memlimit $exp_mlim"
							fi
							if [ "$exp_egso" = "split-gso" ]; then
								if _doc_has_token "$cur_eq" 'no-split-gso'; then
									cur_eq="$(printf '%s\n' "$cur_eq" | awk '{for(i=1;i<=NF;i++) if($i=="no-split-gso") $i="split-gso"; print}')"
								elif ! _doc_has_token "$cur_eq" 'split-gso'; then
									cur_eq="$cur_eq split-gso"
								fi
							else
								if _doc_has_token "$cur_eq" 'split-gso'; then
									cur_eq="$(printf '%s\n' "$cur_eq" | awk '{for(i=1;i<=NF;i++) if($i=="split-gso") $i="no-split-gso"; print}')"
								elif ! _doc_has_token "$cur_eq" 'no-split-gso'; then
									cur_eq="$cur_eq no-split-gso"
								fi
							fi
							if [ "$doc_need_ptm" = "1" ] && ! _doc_has_token "$cur_eq" 'ptm'; then
								cur_eq="$cur_eq ptm"
							fi
							uci -q set "sqm.$sqm_sec.eqdisc_opts=$(printf '%s' "$cur_eq" | tr -s ' ' | sed 's/^ //; s/ $//')"

							uci commit sqm
							[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
							command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
							fixes_applied=$((fixes_applied + 1))
							add_check "SQM CAKE $wan" "FIXED" "Opcoes CAKE (iqdisc_opts/eqdisc_opts) recalibradas ($exp_itin, $exp_ack, UL=$exp_egso/DL=$exp_igso, memlimit $exp_mlim)."
						else
							add_check "SQM CAKE $wan" "WARN" "Opcoes CAKE (iqdisc_opts/eqdisc_opts) desalinhadas em $wan (esperado: $exp_itin, $exp_ack, UL=$exp_egso/DL=$exp_igso, memlimit $exp_mlim)."
						fi
					fi
				fi
			else
				add_check "SQM $wan" "OK" "Desativado (toggle desligado no painel)."
			fi
		fi

		# 4. Checagem de MTU e Baby Jumbo (1508)
		cur_mtu="$(uci -q get "network.$wan.mtu")"
		dev_mtu="$(uci -q get "network.$wan.device_mtu")"
		phys_dev="$wan_dev"
		[ -n "$phys_dev" ] || phys_dev="$(uci -q get "network.$wan.ifname")"
		[ -n "$phys_dev" ] || phys_dev="$(uci -q get "network.$wan.ark_phys_port")"

		if [ "$proto" != "pppoe" ] && [ "$dev_mtu" = "1508" ]; then
			if [ "$auto_fix" = 1 ]; then
				[ -n "$phys_dev" ] && ark_ensure_phys_device_mtu "$phys_dev" 1500
				uci -q delete "network.$wan.device_mtu"
				[ "$cur_mtu" = "1492" ] && uci -q delete "network.$wan.mtu"
				uci commit network
				command -v ark_ensure_wan_mtu_fix >/dev/null 2>&1 && ark_ensure_wan_mtu_fix
				command -v ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 && ark_sync_lan_ipv6_ra_mtu
				fixes_applied=$((fixes_applied + 1))
				add_check "MTU Baby Jumbo ($wan)" "FIXED" "Resíduo Baby Jumbo (1508) removido de interface $proto; porta $phys_dev restaurada para 1500 bytes."
			else
				add_check "MTU Baby Jumbo ($wan)" "WARN" "Interface $wan opera em modo $proto, mas possui device_mtu=1508 residual de PPPoE."
			fi
		elif [ "$proto" = "pppoe" ] && { [ "$dev_mtu" = 1508 ] || [ "$cur_mtu" = 1500 ]; }; then
			dev_sec_count=0
			dev_has_non_1508=0
			for s in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get "network.$s.name")" = "$phys_dev" ]; then
					dev_sec_count=$((dev_sec_count + 1))
					s_mtu="$(uci -q get "network.$s.mtu")"
					[ "$s_mtu" = "1508" ] || dev_has_non_1508=1
				fi
			done

			real_phys_mtu=""
			[ -f "${ARK_ROOT}/sys/class/net/$phys_dev/mtu" ] && real_phys_mtu="$(cat "${ARK_ROOT}/sys/class/net/$phys_dev/mtu" 2>/dev/null || true)"
			[ -z "$real_phys_mtu" ] && [ -f "/sys/class/net/$phys_dev/mtu" ] && [ -z "${ARK_ROOT}" ] && real_phys_mtu="$(cat "/sys/class/net/$phys_dev/mtu" 2>/dev/null || true)"

			real_ppp_mtu=""
			[ -f "${ARK_ROOT}/sys/class/net/pppoe-$wan/mtu" ] && real_ppp_mtu="$(cat "${ARK_ROOT}/sys/class/net/pppoe-$wan/mtu" 2>/dev/null || true)"
			[ -z "$real_ppp_mtu" ] && [ -f "/sys/class/net/pppoe-$wan/mtu" ] && [ -z "${ARK_ROOT}" ] && real_ppp_mtu="$(cat "/sys/class/net/pppoe-$wan/mtu" 2>/dev/null || true)"

			expected_ppp_mtu=1500
			probed_ppp_mtu=""
			[ -f "${ARK_ROOT}/tmp/ark-mtu-probed-$wan" ] && probed_ppp_mtu="$(cat "${ARK_ROOT}/tmp/ark-mtu-probed-$wan" 2>/dev/null || true)"
			[ -z "$probed_ppp_mtu" ] && [ -z "${ARK_ROOT}" ] && [ -f "/tmp/ark-mtu-probed-$wan" ] && probed_ppp_mtu="$(cat "/tmp/ark-mtu-probed-$wan" 2>/dev/null || true)"
			case "$probed_ppp_mtu" in
				''|*[!0-9]*) ;;
				*) [ "$probed_ppp_mtu" -ge 1280 ] && [ "$probed_ppp_mtu" -le 1500 ] && expected_ppp_mtu="$probed_ppp_mtu" ;;
			esac

			mtu_defect=0
			mtu_err_msg=""

			local _is_swcfg=0
			if is_swconfig || uci -q show network 2>/dev/null | grep -q "=switch_vlan$"; then
				_is_swcfg=1
			fi
			if [ "$dev_sec_count" -gt 1 ]; then
				mtu_defect=1
				mtu_err_msg="Detectadas $dev_sec_count secoes device duplicadas para a porta $phys_dev."
			elif { [ "$dev_sec_count" -eq 0 ] && [ "$_is_swcfg" = 0 ]; } || [ "$dev_has_non_1508" = 1 ]; then
				mtu_defect=1
				mtu_err_msg="Porta fisica $phys_dev nao possui mtu=1508 em config device."
			elif [ -n "$real_phys_mtu" ] && [ "$real_phys_mtu" -lt 1508 ] 2>/dev/null; then
				mtu_defect=1
				mtu_err_msg="Porta fisica $phys_dev opera em MTU $real_phys_mtu no kernel (esperado: 1508)."
			elif [ -n "$real_ppp_mtu" ] && [ "$real_ppp_mtu" -lt "$expected_ppp_mtu" ] 2>/dev/null; then
				mtu_defect=1
				mtu_err_msg="Interface pppoe-$wan opera em MTU $real_ppp_mtu no kernel (esperado: $expected_ppp_mtu)."
			fi

			if [ "$mtu_defect" = 1 ]; then
				if [ "$auto_fix" = 1 ]; then
					if ark_ensure_phys_device_mtu "$phys_dev" 1508; then
						uci -q set "network.$wan.mtu=1500"
						uci -q set "network.$wan.device_mtu=1508"
					else
						if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
							uci -q delete "network.$wan.mtu"
						else
							uci -q set "network.$wan.mtu=1492"
						fi
						uci -q delete "network.$wan.device_mtu"
						printf '1492\n' > "/tmp/ark-mtu-probed-$wan" 2>/dev/null || true
					fi
					uci commit network
					command -v ark_ensure_wan_mtu_fix >/dev/null 2>&1 && ark_ensure_wan_mtu_fix
					if [ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/sys/class/net/$phys_dev/mtu" ]; then
						printf '1508\n' > "${ARK_ROOT}/sys/class/net/$phys_dev/mtu" 2>/dev/null || true
						[ -f "${ARK_ROOT}/sys/class/net/pppoe-$wan/mtu" ] && printf '%s\n' "$expected_ppp_mtu" > "${ARK_ROOT}/sys/class/net/pppoe-$wan/mtu" 2>/dev/null || true
					elif [ -z "${ARK_ROOT}" ] && [ "$(uci -q get "network.$wan.device_mtu")" = "1508" ]; then
						ip link set "$phys_dev" mtu 1508 2>/dev/null || true
						if [ -f "/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo" ]; then
							chmod +x "/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo" 2>/dev/null || true
							ACTION=ifup INTERFACE="$wan" DEVICE="pppoe-$wan" /etc/hotplug.d/iface/05-ark-pppoe-babyjumbo >/dev/null 2>&1 || true
						fi
					fi
					[ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo" ] && chmod +x "${ARK_ROOT}/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo" 2>/dev/null || true
					command -v ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 && ark_sync_lan_ipv6_ra_mtu
					fixes_applied=$((fixes_applied + 1))
					add_check "MTU Baby Jumbo ($wan)" "FIXED" "Porta $phys_dev ajustada para MTU 1508 e duplicatas saneadas."
				else
					add_check "MTU Baby Jumbo ($wan)" "FAIL" "$mtu_err_msg"
				fi
			else
				add_check "MTU Baby Jumbo ($wan)" "OK" "Porta $phys_dev e interface $wan alinhadas em 1508/${expected_ppp_mtu} bytes."
			fi
		fi
	done
	if [ "$auto_fix" = 1 ]; then
		command -v ark_ensure_wan_mtu_fix >/dev/null 2>&1 && ark_ensure_wan_mtu_fix
		if ! ark_is_satellite_or_ap && ! ark_is_hub_mode; then
			command -v ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 && ark_sync_lan_ipv6_ra_mtu
		fi
	fi

	has_ppe=0
	ark_has_ppe_offload && has_ppe=1

	# 5. Checagem de Conflitos: Flow Offloading vs SQM vs Multi-WAN vs Limites por Dispositivo vs Modo AP/HUB vs Full Cone / NAT64
	flow_offload="$(_doc_uci get firewall.@defaults[0].flow_offloading || echo 0)"
	flow_offload_hw="$(_doc_uci get firewall.@defaults[0].flow_offloading_hw || echo 0)"
	flow_user_disabled="$(_doc_uci get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)"
	if [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" ] && ! command -v ark_kernel_caps_load >/dev/null 2>&1; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" 2>/dev/null || true
	fi
	if command -v ark_kernel_caps_load >/dev/null 2>&1; then
		ark_kernel_caps_load
	else
		ARK_KCAP_RAW_CUSTOM=0; ARK_KCAP_SFO_POST_IFB=0; ARK_KCAP_ACCEL_MODE="auto"
	fi
	local has_dev_limits=0 is_ap_or_hub=0 has_fullcone=0 has_nat64_v6only=0 ecm_active_rt=0 _ecm_v4="" _ecm_v6=""
	ark_has_active_device_limits && has_dev_limits=1
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		is_ap_or_hub=1
	fi
	if [ "$(_doc_uci get equipe_dashboard.ipv6.mode 2>/dev/null || true)" = "ipv6_only" ] || \
	   [ "$(_doc_uci get equipe_dashboard.ipv6.nat64_enabled 2>/dev/null || echo 0)" = "1" ] || \
	   { command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running "ark_nat64"; }; then
		has_nat64_v6only=1
	fi
	if command -v ark_einat_active >/dev/null 2>&1 && ark_einat_active; then
		has_fullcone=1
	else
		case "$(_doc_uci get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" in
			1|2) has_fullcone=1 ;;
		esac
		if [ "$has_fullcone" = "0" ]; then
			local _fc_z
			for _fc_z in $(_doc_uci show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=zone$/\1/p'); do
				case "$(_doc_uci get "firewall.${_fc_z}.fullcone" 2>/dev/null || echo 0)" in 1|2) has_fullcone=1; break ;; esac
			done
		fi
	fi
	if [ -f "${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_ipv4_stop" ]; then
		read -r _ecm_v4 < "${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_ipv4_stop" 2>/dev/null || true
		[ "$_ecm_v4" = "0" ] && ecm_active_rt=1
	fi
	if [ -f "${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_ipv6_stop" ]; then
		read -r _ecm_v6 < "${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_ipv6_stop" 2>/dev/null || true
		[ "$_ecm_v6" = "0" ] && ecm_active_rt=1
	fi
	mwan_active_count=0
	if [ -f "${ARK_ROOT}/etc/config/mwan3" ] || [ -f /etc/config/mwan3 ]; then
		if [ -x /etc/init.d/mwan3 ] && /etc/init.d/mwan3 enabled >/dev/null 2>&1; then
			for w in $(active_wan_networks); do
				[ "$(uci -q get "mwan3.$w.enabled")" = 1 ] && mwan_active_count=$((mwan_active_count + 1))
			done
		fi
	fi

	if [ "$sqm_has_active" = "1" ]; then
		local qosify_active=0
		if [ -z "${ARK_ROOT:-}" ] && pidof qosify >/dev/null 2>&1; then
			qosify_active=1
		elif [ -x "${ARK_ROOT:-}/etc/init.d/qosify" ] && "${ARK_ROOT:-}/etc/init.d/qosify" enabled >/dev/null 2>&1; then
			qosify_active=1
		fi
		if [ "$qosify_active" = "1" ]; then
			add_check "Conflito QoS (qosify vs SQM)" "WARN" "Serviço qosify ativo simultaneamente ao SQM. Dois motores disputando CAKE/IFB causam conflito de fila; desative um deles."
		fi
	fi

	local _doc_tun_for_sfo=0
	command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan && _doc_tun_for_sfo=1
	if [ "$sqm_has_active" = "1" ] && { [ "$flow_offload_hw" = "1" ] || [ "$ecm_active_rt" = "1" ]; }; then
		if [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Flow Offload vs SQM" "FIXED" "Conflito detectado. Fastpath em silicio (PPE/ECM) desativado com snapshot salvo para permitir funcionamento prioritario do SQM/CAKE."
		else
			add_check "Flow Offload vs SQM" "FAIL" "Fastpath em hardware (PPE/ECM) ativo junto com SQM/CAKE. O silicio ignora o enfileiramento CAKE."
		fi
	elif [ "$sqm_has_active" = "1" ] && [ "$flow_offload" = "1" ]; then
		local _sfo_sc _sfo_ni _sfo_live=0
		_sfo_sc="$(cat "${ARK_ROOT:-}/sys/module/nf_flow_table/parameters/sqm_compat" 2>/dev/null | tr -d ' \t\r\n' || true)"; _sfo_ni="$(cat "${ARK_ROOT:-}/sys/module/ifb/parameters/nf_ingress" 2>/dev/null | tr -d ' \t\r\n' || true)"
		case "$_sfo_sc:$_sfo_ni" in Y:Y|Y:1|1:Y|1:1) _sfo_live=1 ;; esac
		if [ "${ARK_KCAP_SFO_POST_IFB:-0}" = "1" ] && [ "$_sfo_live" = "1" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$has_fullcone" = "0" ] && [ "$has_nat64_v6only" = "0" ] && [ "$_doc_tun_for_sfo" = "0" ]; then
			add_check "Flow Offload vs SQM" "OK" "SFO pos-IFB (SW) compativel com SQM/cake_mq ativo no kernel ARK (hardware offload mantido desligado)."
		elif [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Flow Offload vs SQM" "FIXED" "Conflito detectado. Fastpath desativado com snapshot salvo para permitir funcionamento prioritario do SQM/CAKE."
		else
			add_check "Flow Offload vs SQM" "FAIL" "Fastpath ativo junto com SQM/CAKE. O Fastpath impede o enfileiramento CAKE."
		fi
	elif [ "$flow_offload" = "1" ] && [ "$mwan_active_count" -ge 2 ]; then
		if [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Flow Offload vs Multi-WAN" "FIXED" "Conflito detectado. Fastpath desativado com snapshot salvo para permitir balanceamento e failover no mwan3."
		else
			add_check "Flow Offload vs Multi-WAN" "WARN" "Fastpath ativo com 2+ WANs no mwan3. O Fastpath ignora regras de balanceamento/failover."
		fi
	elif [ "$flow_offload" = "1" ] && [ "$has_dev_limits" = "1" ]; then
		if [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Flow Offload vs Limites por Dispositivo" "FIXED" "Fastpath desativado com snapshot salvo para que os limites de banda por dispositivo (hook forward) sejam aplicados."
		else
			add_check "Flow Offload vs Limites por Dispositivo" "WARN" "Fastpath ativo contorna os limites de banda por dispositivo (nftables hook forward)."
		fi
	elif [ "$flow_offload" = "1" ] && [ "$has_fullcone" = "1" ]; then
		if [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Flow Offload vs Full Cone NAT" "FIXED" "Conflito detectado. Fastpath desativado com snapshot salvo para preservar mapeamento Full Cone NAT."
		else
			add_check "Flow Offload vs Full Cone NAT" "WARN" "Fastpath ativo junto com Full Cone NAT: o fast-path pode contornar o mapeamento fullcone."
		fi
	elif [ "$flow_offload" = "1" ] && [ "$has_nat64_v6only" = "1" ]; then
		if [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Flow Offload vs NAT64 Jool" "FIXED" "Conflito detectado. Fastpath desativado com snapshot salvo para evitar quebra na traducao NAT64."
		else
			add_check "Flow Offload vs NAT64 Jool" "WARN" "Fastpath ativo junto com NAT64 (Jool IPv6-Only): fast-path pode quebrar traducao IPv6/IPv4."
		fi
	elif [ "$flow_offload" = "1" ] && command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; then
		if [ "$auto_fix" = 1 ]; then
			_doc_uci set firewall.@defaults[0].flow_offloading=0
			_doc_uci set firewall.@defaults[0].flow_offloading_hw=0
			_doc_uci commit firewall
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Aceleracao de Rede" "FIXED" "Conflito Qualcomm QSDK detectado: flow_offloading/xt_FLOWOFFLOAD desativado porque qca-nss-ecm/PPE ja acelera em silicio."
		else
			add_check "Aceleracao de Rede" "WARN" "flow_offloading ativo junto com Qualcomm qca-nss-ecm/PPE pode causar conflito de conntrack ou instabilidade no kernel QSDK."
		fi
	elif [ "$flow_offload" = "0" ] && command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; then
		add_check "Aceleracao de Rede" "OK" "Aceleracao Qualcomm NSS/ECM nativa ativa (flow_offloading mantido desligado para evitar conflito com qca-nss-ecm)."
	elif [ "$flow_offload" = "0" ] && [ "$sqm_has_active" = "0" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$is_ap_or_hub" = "0" ] && [ "$has_fullcone" = "0" ] && [ "$has_nat64_v6only" = "0" ] && [ "$flow_user_disabled" != "1" ] && ! { command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; }; then
		local _doc_has_tun_fb=0 _doc_ts _doc_tp
		if ! command -v ark_has_tunnel_wan >/dev/null 2>&1; then
			for _doc_ts in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
				_doc_tp="$($uci_cmd get "network.$_doc_ts.proto" 2>/dev/null || echo '')"
				case "$_doc_tp" in dslite|map|464xlat|6rd|6in4) _doc_has_tun_fb=1; break ;; esac
			done
		fi
		if [ "$_doc_has_tun_fb" = "1" ]; then
			add_check "Aceleracao de Rede" "OK" "Fastpath/PPE mantido desativado para compatibilidade com tunel WAN (DS-Lite/MAP/464XLAT)."
		elif [ "$auto_fix" = 1 ]; then
			_doc_uci set firewall.@defaults[0].flow_offloading=1
			if [ "$has_ppe" = "1" ]; then
				_doc_uci set firewall.@defaults[0].flow_offloading_hw=1
			fi
			_doc_uci commit firewall
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune reload >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Aceleracao de Rede" "FIXED" "Sem SQM, Multi-WAN ou tunel incompatível detectado. Fastpath e Hardware Offload religados para maxima vazao."
		else
			add_check "Aceleracao de Rede" "WARN" "Fastpath desativado, mas nao ha SQM, Multi-WAN nem tunel para justifica-lo. Habilite-o para ganhar maxima vazao."
		fi
	else
		add_check "Aceleracao de Rede" "OK" "Sem conflitos entre Fastpath, SQM, Multi-WAN, tuneis WAN, Full Cone NAT, NAT64 e Limites por Dispositivo."
	fi

	# 6. Checagem de Hardware Offload vs Capacidade do Silicio e Tuneis WAN
	flow_offload="$(_doc_uci get firewall.@defaults[0].flow_offloading || echo 0)"
	flow_offload_hw="$(_doc_uci get firewall.@defaults[0].flow_offloading_hw || echo 0)"
	local doc_tunnel_wan=0 _dt_s _dt_p
	if command -v ark_has_tunnel_wan >/dev/null 2>&1; then
		ark_has_tunnel_wan && doc_tunnel_wan=1
	else
		for _dt_s in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
			_dt_p="$($uci_cmd get "network.$_dt_s.proto" 2>/dev/null || echo '')"
			case "$_dt_p" in dslite|map|464xlat|6rd|6in4) doc_tunnel_wan=1; break ;; esac
		done
	fi
	if [ "$flow_offload_hw" = "1" ] && command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; then
		if [ "$auto_fix" = 1 ]; then
			_doc_uci set firewall.@defaults[0].flow_offloading=0
			_doc_uci set firewall.@defaults[0].flow_offloading_hw=0
			_doc_uci commit firewall
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Hardware Offload em Silicio" "FIXED" "Qualcomm qca-nss-ecm gerencia o offload nativo. flow_offloading_hw corrigido para 0 para evitar conflito com xt_FLOWOFFLOAD."
		else
			add_check "Hardware Offload em Silicio" "WARN" "flow_offloading_hw ativado em firmware Qualcomm QSDK com qca-nss-ecm (conflito potencial com offload nativo ECM/PPE)."
		fi
	elif [ "$doc_tunnel_wan" = "1" ] && { [ "$flow_offload" = "1" ] || [ "$flow_offload_hw" = "1" ]; }; then
		if [ "$auto_fix" = 1 ]; then
			_doc_disable_offload_with_snapshot
			fixes_applied=$((fixes_applied + 1))
			add_check "Hardware Offload em Silicio" "FIXED" "Tunel WAN (DS-Lite/MAP/464XLAT/WireGuard) incompativel com Flow Offloading SW/HW. flow_offloading e flow_offloading_hw corrigidos para 0."
		else
			add_check "Hardware Offload em Silicio" "WARN" "Flow Offloading SW/HW ativo com tunel WAN (DS-Lite/MAP/464XLAT/WireGuard) pode corromper pacotes ou quebrar NAT46/MTU."
		fi
	elif [ "$flow_offload_hw" = "1" ] && [ "$has_ppe" = "0" ]; then
		if [ "$auto_fix" = 1 ]; then
			_doc_uci set firewall.@defaults[0].flow_offloading_hw=0
			_doc_uci commit firewall
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Hardware Offload em Silicio" "FIXED" "Acelerador PPE ausente. flow_offloading_hw corrigido para 0 (Software Flowtable mantido)."
		else
			add_check "Hardware Offload em Silicio" "WARN" "flow_offloading_hw ativado em processador sem acelerador de silicio compativel."
		fi
	else
		add_check "Hardware Offload em Silicio" "OK" "Configuracao de aceleracao condizente com a arquitetura do processador."
	fi

	# 6b. Checagens exclusivas do Kernel Customizado ARK (zero impacto em OpenWrt Stock)
	if [ "${ARK_KCAP_RAW_CUSTOM:-0}" = "1" ]; then
		if [ "${ARK_KCAP_ACCEL_MODE:-auto}" = "off" ]; then
			add_check "Kernel ARK (Perfil)" "OK" "Kernel customizado em Modo Compatibilidade Stock (ark_kernel_accel=off) para teste A/B."
		elif [ "${ARK_KCAP_SFO_POST_IFB:-0}" = "1" ] && [ -f "${ARK_ROOT:-}/tmp/ark-hybrid-sfo-post-ifb.active" ]; then
			local _sc _ni
			_sc="$(cat "${ARK_ROOT:-}/sys/module/nf_flow_table/parameters/sqm_compat" 2>/dev/null | tr -d ' \t\r\n' || true)"
			_ni="$(cat "${ARK_ROOT:-}/sys/module/ifb/parameters/nf_ingress" 2>/dev/null | tr -d ' \t\r\n' || true)"
			if { [ "$_sc" = "1" ] || [ "$_sc" = "Y" ] || [ "$_sc" = "y" ]; } && { [ "$_ni" = "1" ] || [ "$_ni" = "Y" ] || [ "$_ni" = "y" ]; }; then
				add_check "Kernel ARK (SFO pos-IFB)" "OK" "Kernel ARK ativo com sqm_compat=1 e ifb.nf_ingress=1 sincronizados com ark_hybrid_ft."
			else
				add_check "Kernel ARK (SFO pos-IFB)" "WARN" "ark_hybrid_ft pos-IFB ativo, mas parametros sysfs (sqm_compat ou nf_ingress) nao estao habilitados."
			fi
		fi
		if [ -d "${ARK_ROOT:-}/etc/apk/repositories.d" ]; then
			local _krel_doc _krel_esc _vm_doc="" _vm_pat _has_kmod_feed=0 _has_legacy_feed=0 _rf
			_krel_doc="${ARK_TEST_KVER:-$(cat "${ARK_ROOT:-}/proc/sys/kernel/osrelease" 2>/dev/null || uname -r 2>/dev/null || true)}"
			_krel_esc="$(printf '%s' "$_krel_doc" | sed 's/\./\\./g')"
			_vm_doc="${ARK_TEST_VERMAGIC:-}"
			if [ -z "$_vm_doc" ] && [ -r "${ARK_ROOT:-}/rom/etc/apk/repositories.d/distfeeds.list" ]; then
				_vm_doc="$(sed -En 's#^[ \t]*https://despensativo\.github\.io/ark-router-kernel/.*/kmods/[^/]+-[0-9]+-([0-9a-f]{32})/.*#\1#p' "${ARK_ROOT:-}/rom/etc/apk/repositories.d/distfeeds.list" 2>/dev/null | head -n 1 || true)"
			fi
			if [ -z "$_vm_doc" ] && [ -r "${ARK_ROOT:-}/etc/apk/world" ]; then
				_vm_doc="$(sed -En 's/^kernel=[^~]*~([0-9a-f]{32}).*/\1/p' "${ARK_ROOT:-}/etc/apk/world" 2>/dev/null | head -n 1 || true)"
			fi
			if [ -z "$_vm_doc" ] && [ -r "${ARK_ROOT:-}/lib/apk/db/installed" ]; then
				_vm_doc="$(awk '/^P:kernel$/{k=1;next} k && /^V:/{print;exit} /^$/{k=0}' "${ARK_ROOT:-}/lib/apk/db/installed" 2>/dev/null | sed -En 's/.*~([0-9a-f]{32}).*/\1/p' | head -n 1 || true)"
			fi
			_vm_pat="${_vm_doc:-[0-9a-f]+}"
			for _rf in "${ARK_ROOT:-}/etc/apk/repositories.d"/*.list; do
				[ -r "$_rf" ] || continue
				grep -Eq '^[ \t]*[^#].*pkgs\.ark-router\.org' "$_rf" 2>/dev/null && _has_legacy_feed=1
				grep -Eq "^[ \t]*https://despensativo\.github\.io/ark-router-kernel/.*/kmods/${_krel_esc}-[0-9]+-${_vm_pat}/" "$_rf" 2>/dev/null && _has_kmod_feed=1
			done
			if [ "$_has_legacy_feed" = "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					for _rf in "${ARK_ROOT:-}/etc/apk/repositories.d"/*.list; do
						[ -w "$_rf" ] && grep -q 'pkgs\.ark-router\.org' "$_rf" 2>/dev/null && \
							awk '{gsub(/https:\/\/pkgs\.ark-router\.org/, "https://despensativo.github.io/ark-router-kernel"); print}' "$_rf" > "${_rf}.tmp" && mv -f "${_rf}.tmp" "$_rf" 2>/dev/null || true
					done
					fixes_applied=$((fixes_applied + 1))
					add_check "Feed kmod (Kernel Customizado)" "FIXED" "URL legada pkgs.ark-router.org migrada para o feed nativo GitHub Pages (despensativo.github.io/ark-router-kernel)."
				else
					add_check "Feed kmod (Kernel Customizado)" "WARN" "Feed apk aponta para URL legada pkgs.ark-router.org (offline). Execute --fix para migrar para despensativo.github.io/ark-router-kernel."
				fi
			elif [ "$_has_kmod_feed" = "1" ]; then
				add_check "Feed kmod (Kernel Customizado)" "OK" "Repositorio apk de modulos kmod compativel com o kernel customizado configurado."
			else
				add_check "Feed kmod (Kernel Customizado)" "WARN" "Nenhum feed apk de kmods correspondente ao kernel customizado encontrado em /etc/apk/repositories.d; instalacoes de kmod-* podem falhar por vermagic."
			fi
		fi
		if [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get attendedsysupgrade.client.login_check_for_upgrades || echo 0)" = "1" ]; then
			if [ "$auto_fix" = 1 ]; then
				uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set attendedsysupgrade.client.login_check_for_upgrades='0'
				uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit attendedsysupgrade 2>/dev/null || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Protecao Kernel ARK (Attended Sysupgrade)" "FIXED" "Attended Sysupgrade (OpenWrt Stock) esta ativo; atualizar por ele reverte para o kernel Stock. Use a Central do Kernel ARK para atualizar ou restaurar com seguranca."
			else
				add_check "Protecao Kernel ARK (Attended Sysupgrade)" "WARN" "Attended Sysupgrade (OpenWrt Stock) esta ativo; atualizar por ele reverte para o kernel Stock. Use a Central do Kernel ARK para atualizar ou restaurar com seguranca."
			fi
		fi
	fi

	# 7. Checagem de Clientes e Leases
	local lan_dhcp_ignore="$($uci_cmd get dhcp.lan.ignore 2>/dev/null || echo 0)"
	dnsmasq_pid="$(pidof dnsmasq 2>/dev/null || pgrep -x dnsmasq 2>/dev/null || echo '')"
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		local ap_l_v4="$($uci_cmd get dhcp.lan.dhcpv4 2>/dev/null || echo '')"
		local ap_l_v6="$($uci_cmd get dhcp.lan.dhcpv6 2>/dev/null || echo '')"
		local ap_l_ra="$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo '')"
		local ap_l_opt="$($uci_cmd get dhcp.lan.dhcp_option 2>/dev/null || echo '')"
		local ap_l_dns="$($uci_cmd get dhcp.lan.dns 2>/dev/null || echo '')"
		local ap_legacy_items=""
		[ "$lan_dhcp_ignore" != "1" ] && ap_legacy_items="${ap_legacy_items} ignore=${lan_dhcp_ignore}"
		[ "$ap_l_v4" = "server" ] && ap_legacy_items="${ap_legacy_items} dhcpv4=server"
		[ "$ap_l_v6" = "server" ] && ap_legacy_items="${ap_legacy_items} dhcpv6=server"
		[ "$ap_l_ra" = "server" ] && ap_legacy_items="${ap_legacy_items} ra=server"
		[ -n "$ap_l_opt" ] && ap_legacy_items="${ap_legacy_items} dhcp_option"
		[ -n "$ap_l_dns" ] && ap_legacy_items="${ap_legacy_items} dns"
		[ -n "$dnsmasq_pid" ] && ap_legacy_items="${ap_legacy_items} dnsmasq_pid=${dnsmasq_pid}"
		if [ -n "$ap_legacy_items" ]; then
			if [ "$auto_fix" = 1 ]; then
				ark_ap_sanitize_dhcp_lan mesh
				if [ -x "${root_prefix}/etc/init.d/dnsmasq" ]; then
					"${root_prefix}/etc/init.d/dnsmasq" stop >/dev/null 2>&1 || true
					"${root_prefix}/etc/init.d/dnsmasq" disable >/dev/null 2>&1 || true
				fi
				fixes_applied=$((fixes_applied + 1))
				add_check "Tabela de Clientes" "FIXED" "Modo AP/Ponte: residuos legados em dhcp.lan (${ap_legacy_items# }) e /tmp/dhcp.leases limpos (DHCP gerenciado pelo Roteador Mestre)."
			else
				add_check "Tabela de Clientes" "WARN" "Modo AP/Ponte com opcoes DHCP legadas em dhcp.lan (${ap_legacy_items# }) — dnsmasq local desligado; remova residuos para evitar conflito com o Mestre."
			fi
		else
			add_check "Tabela de Clientes" "OK" "Modo AP/Ponte ativo: servidor DHCP local (dnsmasq) desativado intencionalmente (concessoes gerenciadas pelo Roteador Mestre)."
		fi
	elif [ -z "$dnsmasq_pid" ] && [ -x /etc/init.d/dnsmasq ]; then
		if [ "$auto_fix" = 1 ]; then
			/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Tabela de Clientes" "FIXED" "Servidor DHCP/DNS (dnsmasq) reiniciado com sucesso."
		else
			add_check "Tabela de Clientes" "FAIL" "Servidor DHCP/DNS (dnsmasq) inativo! Clientes podem ficar sem IP."
		fi
	elif [ "$lan_dhcp_ignore" = "1" ]; then
		doc_v6_mode="$($uci_cmd get equipe_dashboard.ipv6.mode 2>/dev/null || echo 'dual_stack')"
		if [ "$doc_v6_mode" = "ipv6_only" ]; then
			add_check "Tabela de Clientes" "OK" "Modo IPv6-Only Global ativo: DHCPv4 desativado intencionalmente (endereçamento via RA/DHCPv6 + NAT64)."
		else
			add_check "Tabela de Clientes" "WARN" "Servidor DHCP local desativado (dhcp.lan.ignore=1). Aparelhos locais exigem IP estatico."
		fi
	else
		lease_file="${ARK_ROOT:-}/tmp/dhcp.leases"
		[ -f "$lease_file" ] || [ -n "${ARK_ROOT:-}" ] || lease_file="/var/dhcp.leases"
		lease_count=0
		if [ -f "$lease_file" ]; then
			lease_count="$(wc -l < "$lease_file" 2>/dev/null || echo 0)"
			lease_count="$(echo "$lease_count" | tr -d ' ')"
		fi
		add_check "Tabela de Clientes" "OK" "${lease_count} dispositivo(s) com concessao DHCP ativa (dnsmasq operacional)."
	fi

	# 8. Checagem de Consistência de Modo Ponto de Acesso (AP / HUB)
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		# 8a. DHCP/RA Server no Ponto de Acesso/HUB (Risco de Rogue DHCP/RA e Duplo NAT)
		dhcp_ignore="$($uci_cmd get dhcp.lan.ignore 2>/dev/null || echo 0)"
		local ap_ra_cur="$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo '')"
		local ap_v6_cur="$($uci_cmd get dhcp.lan.dhcpv6 2>/dev/null || echo '')"
		local ap_v4_cur="$($uci_cmd get dhcp.lan.dhcpv4 2>/dev/null || echo '')"
		local ap_opt_cur="$($uci_cmd get dhcp.lan.dhcp_option 2>/dev/null || echo '')"
		local ap_dns_cur="$($uci_cmd get dhcp.lan.dns 2>/dev/null || echo '')"
		if [ "$dhcp_ignore" != "1" ] || [ "$ap_ra_cur" = "server" ] || [ "$ap_v6_cur" = "server" ] || [ "$ap_v4_cur" = "server" ] || [ -n "$ap_opt_cur" ] || [ -n "$ap_dns_cur" ]; then
			if [ "$auto_fix" = 1 ]; then
				ark_ap_sanitize_dhcp_lan mesh
				[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ] && { /etc/init.d/dnsmasq stop >/dev/null 2>&1 || true; /etc/init.d/dnsmasq disable >/dev/null 2>&1 || true; }
				[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/odhcpd ] && { /etc/init.d/odhcpd stop >/dev/null 2>&1 || true; /etc/init.d/odhcpd disable >/dev/null 2>&1 || true; }
				fixes_applied=$((fixes_applied + 1))
				add_check "Blindagem AP: DHCP" "FIXED" "Servidor DHCP/RA e opcoes legadas desativados no Ponto de Acesso (AP/HUB) para evitar Rogue DHCP/RA e Duplo NAT."
			else
				add_check "Blindagem AP: DHCP" "FAIL" "Servidor DHCP/RA ou opcoes legadas ativos em Ponto de Acesso (AP/HUB) (Risco de Rogue DHCP e Duplo NAT)."
			fi
		else
			add_check "Blindagem AP: DHCP" "OK" "Servidor DHCP local devidamente desativado (Mestre distribui IPs)."
		fi

		# 8b. SQM Residual no Ponto de Acesso
		sat_sqm_active=0
		for s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([a-zA-Z0-9_]*\)=queue$/\1/p'); do
			[ "$(uci -q get "sqm.$s.enabled")" = "1" ] && sat_sqm_active=1
		done
		if [ "$sat_sqm_active" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				for s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([a-zA-Z0-9_]*\)=queue$/\1/p'); do
					uci -q set "sqm.$s.enabled=0"
				done
				uci commit sqm
				/etc/init.d/sqm stop >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Blindagem AP: SQM" "FIXED" "SQM residual desativado no Ponto de Acesso (AP). O CAKE deve atuar exclusivamente no Mestre."
			else
				add_check "Blindagem AP: SQM" "FAIL" "SQM ativo em Ponto de Acesso (AP) (desperdiça CPU e limita a bridge local)."
			fi
		else
			add_check "Blindagem AP: SQM" "OK" "Sem filas SQM no Ponto de Acesso (AP) (Bufferbloat gerenciado pelo Mestre)."
		fi

		# 8c. Multi-WAN no Ponto de Acesso
		sat_mwan_active=0
		for w in $(uci -q show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
			[ "$(uci -q get "mwan3.$w.enabled")" = "1" ] && sat_mwan_active=1
		done
		if [ "$sat_mwan_active" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				for w in $(uci -q show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
					uci -q set "mwan3.$w.enabled=0"
				done
				uci commit mwan3
				/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Blindagem AP: Multi-WAN" "FIXED" "Multi-WAN desativado no Ponto de Acesso (AP) para manter ponte de rede direta."
			else
				add_check "Blindagem AP: Multi-WAN" "WARN" "Multi-WAN ativo em Ponto de Acesso (AP). Deve ser desativado."
			fi
		else
			add_check "Blindagem AP: Multi-WAN" "OK" "Multi-WAN inativo no Ponto de Acesso (AP) (ponte L2 direta)."
		fi

		# 8c2. Aceleração MediaTek WED em Modo AP (proteção WO RRO + bridger)
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
		if command -v ark_hw_doctor_audit_wed >/dev/null 2>&1; then
			ark_hw_doctor_audit_wed 1 "$auto_fix"
			[ "${ARK_WED_DOCTOR_FIXED:-0}" = "1" ] && fixes_applied=$((fixes_applied + 1))
			[ -n "${ARK_WED_DOCTOR_NAME:-}" ] && add_check "$ARK_WED_DOCTOR_NAME" "$ARK_WED_DOCTOR_STATUS" "$ARK_WED_DOCTOR_MSG"
		fi
	else
		# 8c3. MediaTek WED em Roteador Principal (conflito SQM / bate-volta WO RRO sem PPE BND)
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
		if command -v ark_hw_doctor_audit_wed >/dev/null 2>&1; then
			ark_hw_doctor_audit_wed 0 "$auto_fix"
			[ "${ARK_WED_DOCTOR_FIXED:-0}" = "1" ] && fixes_applied=$((fixes_applied + 1))
			[ -n "${ARK_WED_DOCTOR_NAME:-}" ] && add_check "$ARK_WED_DOCTOR_NAME" "$ARK_WED_DOCTOR_STATUS" "$ARK_WED_DOCTOR_MSG"
		fi
	fi

	# 8d. Proteção Multicast (IGMP Snooping) — Universal (Master e AP, DSA config device e Legado type=bridge)
	igmp_cfg="$(uci -q get network.lan.igmp_snooping || echo 0)"
	igmp_dev=0
	local has_brlan_dev=0
	for s in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$(uci -q get "network.$s.name")" = "br-lan" ]; then
			has_brlan_dev=1
			if [ "$(uci -q get "network.$s.igmp_snooping")" = "1" ]; then
				igmp_dev=1
				break
			fi
		fi
	done
	# Em OpenWrt legado (ex: 19.07 swconfig) com network.lan.type='bridge', nao existe secao config device para br-lan;
	# a persistencia canonica do netifd ocorre diretamente em network.lan.igmp_snooping.
	if [ "$has_brlan_dev" = "0" ] && [ "$igmp_cfg" = "1" ]; then
		igmp_dev=1
	fi
	real_igmp="$(cat "${ARK_ROOT}/sys/class/net/br-lan/bridge/multicast_snooping" 2>/dev/null || cat /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || echo 0)"

	if [ "$igmp_cfg" = "1" ] || [ "$igmp_dev" = "1" ]; then
		if [ "$real_igmp" = "1" ] && [ "$igmp_dev" = "1" ]; then
			add_check "Protecao Multicast (IGMP Snooping)" "OK" "IGMP Snooping ativo no kernel e persistido na configuracao da bridge br-lan."
		else
			if [ "$auto_fix" = 1 ]; then
				if command -v ark_set_igmp_snooping >/dev/null 2>&1; then
					ark_set_igmp_snooping 1
				else
					uci -q set network.lan.igmp_snooping=1
					for s in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
						[ "$(uci -q get "network.$s.name")" = "br-lan" ] && uci -q set "network.$s.igmp_snooping=1"
					done
					uci commit network 2>/dev/null || true
					[ -f /sys/class/net/br-lan/bridge/multicast_snooping ] && echo 1 > /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || true
				fi
				fixes_applied=$((fixes_applied + 1))
				add_check "Protecao Multicast (IGMP Snooping)" "FIXED" "IGMP Snooping ativado no kernel e persistido na configuracao da br-lan."
			else
				add_check "Protecao Multicast (IGMP Snooping)" "FAIL" "IGMP Snooping configurado mas inativo no kernel da bridge br-lan."
			fi
		fi
	fi

	# 9. Checagem de Interfaces Mesh Órfãs no Kernel
	has_uci_mesh=0
	for sec in $(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
		if [ "$(uci -q get "wireless.$sec.mode")" = "mesh" ]; then
			has_uci_mesh=1
			break
		fi
	done

	orphan_mesh=""
	for iface in $(iw dev 2>/dev/null | awk '/Interface/ {i=$2} /type mesh point/ {print i}'); do
		[ "$has_uci_mesh" = "0" ] && orphan_mesh="${orphan_mesh} ${iface}"
	done
	orphan_mesh="$(printf '%s' "$orphan_mesh" | tr -s ' ' | sed 's/^ //')"

	if [ -n "$orphan_mesh" ]; then
		if [ "$auto_fix" = 1 ]; then
			for iface in $orphan_mesh; do
				ip link set dev "$iface" nomaster >/dev/null 2>&1 || true
				ip link set dev "$iface" down >/dev/null 2>&1 || true
				iw dev "$iface" del >/dev/null 2>&1 || true
				ip link delete dev "$iface" >/dev/null 2>&1 || true
			done
			fixes_applied=$((fixes_applied + 1))
			add_check "Interfaces Mesh Orfas" "FIXED" "Interface(s) mesh residual ($orphan_mesh) destruida do Kernel e desvinculada da bridge."
		else
			add_check "Interfaces Mesh Orfas" "FAIL" "Interface(s) mesh orfa ($orphan_mesh) ativa no Kernel sem declaracao no UCI."
		fi
	else
		add_check "Interfaces Mesh Orfas" "OK" "Sem interfaces de enlace mesh residuais no Kernel."
	fi

	# 10. Checagem de Pureza e Integridade do Firewall (fw4 vs fw3 / iptables)
	if is_fw4; then
		legacy_rules=""
		# /proc informa tabelas já carregadas sem instanciar wrappers legados.
		# Isto não identifica regras nem permite atribuir sua propriedade.
		for s in "${ARK_ROOT}/proc/net/ip_tables_names" "${ARK_ROOT}/proc/net/ip6_tables_names"; do
			[ -r "$s" ] && [ -n "$(cat "$s" 2>/dev/null)" ] && legacy_rules="loaded"
		done

		fw_user_file="/etc/firewall.user"
		[ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/etc/firewall.user" ] && fw_user_file="${ARK_ROOT}/etc/firewall.user"
		fw_user_has_iptables=0
		if [ -f "$fw_user_file" ] && sed '/^[[:space:]]*#/d' "$fw_user_file" | grep -qE 'iptables|ip6tables'; then
			fw_user_has_iptables=1
		fi

		upnp_is_legacy=0
		ark_upnp_is_legacy_iptables && upnp_is_legacy=1

		sqm_is_legacy=0
		if uci -q show sqm 2>/dev/null | grep -q "\.script='simple.qos'"; then
			sqm_is_legacy=1
		fi

		if [ -n "$legacy_rules" ] || [ "$fw_user_has_iptables" = 1 ] || [ "$upnp_is_legacy" = 1 ] || [ "$sqm_is_legacy" = 1 ]; then
			culprit="scripts/modulos legados"
			if [ "$upnp_is_legacy" = 1 ]; then
				culprit="miniupnpd (pacote iptables incompativel com fw4)"
			elif [ "$sqm_is_legacy" = 1 ]; then
				culprit="SQM simple.qos (injeta regras iptables)"
			elif echo "$legacy_rules" | grep -qiE 'miniupnpd|upnp'; then
				culprit="miniupnpd (UPnP legado)"
			elif echo "$legacy_rules" | grep -qi 'docker'; then
				culprit="Docker (dockerd)"
			elif echo "$legacy_rules" | grep -qi 'mwan3'; then
				culprit="mwan3"
			elif [ "$fw_user_has_iptables" = 1 ]; then
				culprit="/etc/firewall.user"
			fi
			add_check "Pureza do Firewall (fw4 Puro)" "WARN" "Indicio de compatibilidade legada ($culprit). Revise o servico e suas regras; arquivos, pacotes e regras foram preservados inclusive em --fix."
		else
			add_check "Pureza do Firewall (fw4 Puro)" "OK" "Backend nftables detectado; nenhum indicio legado nas fontes consultadas. Nao comprova ausencia de todas as regras legadas."
		fi
	elif is_fw3; then
		if ark_upnp_is_legacy_nftables_on_fw3; then
			if [ "$auto_fix" = 1 ]; then
				ark_migrate_upnp_variant >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Integridade do Firewall (fw3 iptables)" "FIXED" "Pacote miniupnpd-nftables corrigido para versao iptables retrocompativel no fw3."
			else
				add_check "Integridade do Firewall (fw3 iptables)" "WARN" "Pacote miniupnpd-nftables detectado em fw3 legado. Requer migracao para miniupnpd compativel."
			fi
		elif command -v iptables >/dev/null 2>&1 && iptables -n -L FORWARD >/dev/null 2>&1; then
			add_check "Integridade do Firewall (fw3 iptables)" "OK" "Firewall fw3/iptables ativo e cadeias validas para arquitetura legada."
		else
			add_check "Integridade do Firewall (fw3 iptables)" "FAIL" "Firewall fw3 com falha nas cadeias ou binario iptables ausente."
		fi
	else
		add_check "Integridade do Firewall" "WARN" "Backend nao identificado; nenhuma regra foi alterada."
	fi

	# 11. Blindagem WAN6 e Processos DHCPv6
	if ark_is_satellite_or_ap; then
		add_check "Blindagem WAN6 e DHCPv6" "OK" "Modo Ponto de Acesso / Ponte ativo (IPv6 repassado transparentemente via L2 bridge)."
	else
		root_prefix="${ARK_ROOT:-}"
		uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
		has_zombie_dhcp=0
		if [ -z "$root_prefix" ]; then
			for pid in $(pgrep -x odhcp6c 2>/dev/null || ps w 2>/dev/null | awk '/[o]dhcp6c/ {print $1}'); do
				[ -n "$pid" ] || continue
				if [ -f "/proc/$pid/status" ] && [ "$(awk '/^PPid:/ {print $2}' "/proc/$pid/status" 2>/dev/null)" = "1" ]; then
					has_zombie_dhcp=1
					break
				fi
			done
		fi

		has_bad_wan6_dev=0
		has_wan6_configured=0
		seen_wan6_parents=""
		for sec in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
			[ "$($uci_cmd get "network.$sec.proto" || echo '')" = "dhcpv6" ] || continue
			has_wan6_configured=1
			dev="$($uci_cmd get "network.$sec.device" || echo '')"
			[ -n "$dev" ] || dev="$($uci_cmd get "network.$sec.ifname" || echo '')"
			parent_wan="wan"
			case "$sec" in
				wan6|wan_6) parent_wan="wan" ;;
				wan2*|*wan2*|*wanb*) parent_wan="wan2" ;;
				wan3*|*wan3*) parent_wan="wan3" ;;
				wan4*|*wan4*) parent_wan="wan4" ;;
				*)
					parent_wan="${sec%_6}"
					parent_wan="${parent_wan%6}"
					[ -n "$parent_wan" ] || parent_wan="wan"
					;;
			esac
			if [ "$parent_wan" != "wan" ] && [ -z "$($uci_cmd get "network.$parent_wan")" ]; then
				has_bad_wan6_dev=1
				break
			fi
			case " $seen_wan6_parents " in
				*" $parent_wan "*)
					has_bad_wan6_dev=1
					break
					;;
				*)
					seen_wan6_parents="$seen_wan6_parents $parent_wan"
					;;
			esac
			local _p_proto _w6_tunlink=0 _ts_chk _tp_chk
			_p_proto="$($uci_cmd get "network.$parent_wan.proto" 2>/dev/null || echo '')"
			for _ts_chk in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
				_tp_chk="$($uci_cmd get "network.$_ts_chk.proto" 2>/dev/null || echo '')"
				case "$_tp_chk" in
					dslite|map|464xlat)
						if [ "$($uci_cmd get "network.$_ts_chk.tunlink" 2>/dev/null || echo '')" = "$sec" ]; then
							_w6_tunlink=1
							break
						fi
						;;
				esac
			done
			# P0-1: Alias @wan so e canonico quando a WAN pai usa PPPoE e nao ha tunel DS-Lite/MAP/464XLAT com tunlink=wan6.
			if [ "$_p_proto" = "pppoe" ] && [ "$_w6_tunlink" = "0" ]; then
				if [ "$dev" != "@$parent_wan" ]; then
					has_bad_wan6_dev=1
					break
				fi
			elif [ "$_w6_tunlink" = "1" ] && [ "$dev" = "@$parent_wan" ]; then
				# Loop circular perigoso (wan6 -> @wan -> tunlink wan6)
				has_bad_wan6_dev=1
				break
			fi
		done

		v6_mode="$($uci_cmd get equipe_dashboard.ipv6.mode 2>/dev/null || echo '')"
		missing_wan6=0
		if [ "$v6_mode" = "dual_stack" ] || [ "$v6_mode" = "selective" ] || [ "$v6_mode" = "nptv6" ] || [ "$v6_mode" = "ipv6_only" ] || [ "$v6_mode" = "ipv6_clat" ]; then
			[ "$has_wan6_configured" = 0 ] && missing_wan6=1
		fi

		if [ "$missing_wan6" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				# L4-P0-75 + P0-1: recriar apenas wan6 + zona WAN sem sobrescrever equipe_dashboard.ipv6.mode
				local _new_w6_dev="@wan" _w1_proto_chk
				_w1_proto_chk="$($uci_cmd get network.wan.proto 2>/dev/null || echo '')"
				if [ "$_w1_proto_chk" != "pppoe" ]; then
					_new_w6_dev="$($uci_cmd get network.wan.device 2>/dev/null || $uci_cmd get network.wan.ifname 2>/dev/null || echo 'wan')"
					case "$_new_w6_dev" in ''|@*) _new_w6_dev="wan" ;; esac
				fi
				_doc_uci set network.wan6=interface
				_doc_uci set network.wan6.proto='dhcpv6'
				_doc_uci set "network.wan6.device=$_new_w6_dev"
				if command -v ark_is_legacy_owrt >/dev/null 2>&1 && ark_is_legacy_owrt; then
					_doc_uci set "network.wan6.ifname=$_new_w6_dev"
				else
					_doc_uci delete network.wan6.ifname 2>/dev/null || true
				fi
				_doc_uci set network.wan6.reqaddress='try'
				_doc_uci set network.wan6.reqprefix='auto'
				_doc_uci set network.wan6.norelease='1'
				if command -v firewall_wan_zone_section >/dev/null 2>&1; then
					_wan_z="$(firewall_wan_zone_section)"
					if [ -n "$_wan_z" ]; then
						if ! command -v firewall_zone_has_network >/dev/null 2>&1 || ! firewall_zone_has_network "$_wan_z" wan6; then
							_doc_uci del_list "firewall.${_wan_z}.network=wan6" 2>/dev/null || true
							_doc_uci add_list "firewall.${_wan_z}.network=wan6"
							_doc_uci commit firewall 2>/dev/null || true
						fi
					fi
				fi
				if _doc_uci commit network 2>/dev/null; then
					[ -z "$root_prefix" ] && ifup wan6 >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Blindagem WAN6 e DHCPv6" "FIXED" "Interface wan6 ausente em modo $v6_mode. Criada e vinculada a $_new_w6_dev com DHCPv6 client ativo (modo $v6_mode preservado)."
				else
					add_check "Blindagem WAN6 e DHCPv6" "FAIL" "Falha ao gravar interface wan6 em /etc/config/network."
				fi
			else
				add_check "Blindagem WAN6 e DHCPv6" "FAIL" "Modo $v6_mode ativo, mas interface wan6 ausente em /etc/config/network (sem requisicao DHCPv6 na WAN)."
			fi
		elif [ "$has_zombie_dhcp" = 1 ] || [ "$has_bad_wan6_dev" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				ark_cleanup_dhcpv6_orphans >/dev/null 2>&1 || true
				ark_sanitize_wan6_config >/dev/null 2>&1 || true
				for s in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
					[ "$($uci_cmd get "network.$s.proto" || echo '')" = "dhcpv6" ] || continue
					[ -z "${ARK_ROOT}" ] && ifup "$s" >/dev/null 2>&1 || true
				done
				fixes_applied=$((fixes_applied + 1))
				add_check "Blindagem WAN6 e DHCPv6" "FIXED" "Processo zumbi eliminado e topologia WAN6 sanitizada sem loops."
			else
				add_check "Blindagem WAN6 e DHCPv6" "WARN" "Desalinhamento em WAN6 (PPPoE sem @wan, loop de tunel ou processos odhcp6c orfaos detectados)."
			fi
		else
			add_check "Blindagem WAN6 e DHCPv6" "OK" "Interfaces IPv6 canonicas e zero processos orfaos."
		fi
	fi

	lan_cur_ra="$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo '')"
	ipv6_mode_chk="$($uci_cmd get equipe_dashboard.ipv6.mode 2>/dev/null || echo '')"

	# 11b. Depreciação de Prefixos IPv6 na LAN (RFC 9096 - Prevenção de IPs Fantasmas)
	if [ "$lan_cur_ra" = "disabled" ] || [ "$ipv6_mode_chk" = "ipv4_only" ] || ark_is_satellite_or_ap; then
		add_check "Depreciação IPv6 (RFC 9096)" "OK" "Modo IPv4 Puro ou Modo Ponte ativo (anúncios locais desativados)."
	else
		if ! _doc_rfc9096_ok; then
			if [ "$auto_fix" = 1 ]; then
				_doc_rfc9096_sync
				_doc_uci commit dhcp
				[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && { /etc/init.d/odhcpd reload >/dev/null 2>&1 || /etc/init.d/odhcpd restart >/dev/null 2>&1 || true; }
				fixes_applied=$((fixes_applied + 1))
				add_check "Depreciação IPv6 (RFC 9096)" "FIXED" "RFC 9096 configurado no odhcpd (piodir/piofolder, max_preferred_lifetime=45m, max_valid_lifetime=90m)."
			else
				add_check "Depreciação IPv6 (RFC 9096)" "WARN" "Opções RFC 9096 (max_preferred_lifetime/max_valid_lifetime/piodir/piofolder) ausentes no odhcpd (aparelhos podem reter IPs antigos em trocas de PPPoE)."
			fi
		else
			add_check "Depreciação IPv6 (RFC 9096)" "OK" "Depreciação RFC 9096 ativa no odhcpd (piodir/piofolder + max_preferred_lifetime 45m / max_valid_lifetime 90m)."
		fi
	fi

	# 11b.2 Compatibilidade SLAAC Apple (iOS/macOS) e Pontos de Acesso (AP) (RFC 4862 / RFC 8106)
	if [ "$lan_cur_ra" = "disabled" ] || [ "$ipv6_mode_chk" = "ipv4_only" ] || ark_is_satellite_or_ap; then
		add_check "Compatibilidade SLAAC Apple" "OK" "Modo IPv4 Puro ou Modo Ponte ativo (anúncios repassados via L2 bridge)."
	elif [ "$lan_cur_ra" = "relay" ]; then
		add_check "Compatibilidade SLAAC Apple" "OK" "Modo Relay IPv6 ativo (anúncios repassados diretamente da WAN)."
	else
		has_managed_ra=0
		for flg in $($uci_cmd get dhcp.lan.ra_flags 2>/dev/null); do
			[ "$flg" = "managed-config" ] && has_managed_ra=1
		done
		lan_slaac_active="$($uci_cmd get dhcp.lan.ra_slaac 2>/dev/null || echo 1)"
		
		if [ "$has_managed_ra" = 1 ] || [ "$lan_slaac_active" = "0" ]; then
			if [ "$auto_fix" = 1 ]; then
				$uci_cmd del_list dhcp.lan.ra_flags='managed-config' 2>/dev/null || true
				$uci_cmd del_list dhcp.lan.ra_flags='other-config' 2>/dev/null || true
				$uci_cmd add_list dhcp.lan.ra_flags='other-config'
				$uci_cmd set dhcp.lan.ra_slaac='1'
				$uci_cmd set dhcp.lan.ra_default='1'
				$uci_cmd set dhcp.lan.ra_mininterval='20'
				$uci_cmd set dhcp.lan.ra_maxinterval='60'
				$uci_cmd commit dhcp
				[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Compatibilidade SLAAC Apple" "FIXED" "managed-config removido e SLAAC puro reativado (SLAAC + other-config para DNS)."
			else
				add_check "Compatibilidade SLAAC Apple" "FAIL" "managed-config ativo ou SLAAC desativado na LAN (incompatível com dispositivos Apple/iOS)."
			fi
		else
			add_check "Compatibilidade SLAAC Apple" "OK" "SLAAC puro ativo sem managed-config (total compatibilidade com iOS, macOS e APs)."
		fi
	fi

	# 11b.3 Checagem de Sub-redes WAN Conflitantes na Bridge LAN e Hotplugs Fantasmas (L4-P0-76)
	if ark_is_satellite_or_ap; then
		add_check "Isolamento de Sub-rede WAN/LAN e Higiene SLAAC" "OK" "Modo Ponto de Acesso / Ponte ativo (prefixos e rotas IPv6 gerenciados pelo roteador principal)."
	else
		lan_wan_pfx_conflict=0
		wan6_p2p_pfx=""
		# Com DHCPv6-PD dinamico na WAN, GUA estatico (2000::/3) fixado em network.lan.ip6addr conflita com a delegacao (ULAs fc00::/7 preservadas)
		if [ "${has_wan6_configured:-0}" = "1" ]; then
			for pfx in $(_doc_uci get network.lan.ip6addr 2>/dev/null); do
				case "$pfx" in
					[23][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]:*) lan_wan_pfx_conflict=1 ;;
				esac
			done
		fi
		if [ -z "$root_prefix" ]; then
			for hp_f in /etc/hotplug.d/iface/*ipv6-slaac* /etc/hotplug.d/iface/._*; do
				[ -e "$hp_f" ] && lan_wan_pfx_conflict=1
			done
			wan6_p2p_pfx="$(ip -6 -o addr show dev pppoe-wan scope global 2>/dev/null | awk '{print $4}' | awk -F: '{print $1":"$2":"$3":"$4}' | head -n1)"
			if [ -n "$wan6_p2p_pfx" ]; then
				if ip -6 -o addr show dev br-lan scope global 2>/dev/null | grep -qi "$wan6_p2p_pfx"; then
					lan_wan_pfx_conflict=1
				fi
			fi
			if ip -6 -o addr show dev br-lan scope global deprecated 2>/dev/null | grep -q 'inet6'; then
				lan_wan_pfx_conflict=1
			fi
			if [ "$(cat /proc/sys/net/ipv6/conf/br-lan/accept_ra 2>/dev/null || echo 0)" != "0" ]; then
				lan_wan_pfx_conflict=1
			fi
			if ip -6 route show default proto ra 2>/dev/null | grep -q 'dev pppoe-'; then
				lan_wan_pfx_conflict=1
			fi
		fi
		if [ "$lan_wan_pfx_conflict" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				if [ "${has_wan6_configured:-0}" = "1" ]; then
					for pfx in $(_doc_uci get network.lan.ip6addr 2>/dev/null); do
						case "$pfx" in
							[23][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]:*)
								_doc_uci del_list network.lan.ip6addr="$pfx" 2>/dev/null || true
								if [ "$(_doc_uci get network.lan.ip6addr 2>/dev/null)" = "$pfx" ]; then
									_doc_uci delete network.lan.ip6addr 2>/dev/null || true
								fi
								;;
						esac
					done
					_doc_uci commit network 2>/dev/null || true
				fi
				if [ -z "$root_prefix" ]; then
					rm -f /etc/hotplug.d/iface/*ipv6-slaac* /etc/hotplug.d/iface/._* /etc/hotplug.d/*/._* 2>/dev/null || true
					if [ -n "$wan6_p2p_pfx" ]; then
						for bad_ip6 in $(ip -6 -o addr show dev br-lan scope global 2>/dev/null | awk '{print $4}' | grep -i "^${wan6_p2p_pfx}:"); do
							ip -6 addr del "$bad_ip6" dev br-lan 2>/dev/null || true
						done
						for bad_rt6 in $(ip -6 route show dev br-lan 2>/dev/null | awk '{print $1}' | grep -i "^${wan6_p2p_pfx}:"); do
							ip -6 route del "$bad_rt6" dev br-lan 2>/dev/null || true
						done
					fi
					# Limpeza segura de rotas expires na br-lan apenas para prefixos comprovadamente distintos dos ativos no ubus
					_act_pfx=""
					if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1 && command -v ark_ipv6_expand_prefix64 >/dev/null 2>&1; then
						_act_pfx="$(ubus call network.interface.lan status 2>/dev/null \
							| jsonfilter -e '@["ipv6-prefix-assignment"][*].address' -e '@["ipv6-address"][*].address' 2>/dev/null \
							| ark_ipv6_expand_prefix64 | sort -u | tr '\n' ' ' | sed 's/ $//')"
					fi
					if [ -n "$_act_pfx" ]; then
						for exp_rt6 in $(ip -6 route show dev br-lan 2>/dev/null | grep 'expires' | awk '{print $1}'); do
							_rt_p64="$(printf '%s\n' "$exp_rt6" | ark_ipv6_expand_prefix64)"
							[ -n "$_rt_p64" ] || continue
							_p_match=0
							for _ap in $_act_pfx; do
								[ "$_rt_p64" = "$_ap" ] && { _p_match=1; break; }
							done
							[ "$_p_match" -eq 0 ] && ip -6 route del "$exp_rt6" dev br-lan 2>/dev/null || true
						done
					fi
					# RFC 9096 §3.5: NUNCA apagar /tmp/odhcpd-piodir/* (odhcpd usa esses arquivos para deprecar prefixos antigos com lifetime=0)
					command -v ark_ipv6_prefix_hygiene >/dev/null 2>&1 && ARK_IPV6_HYGIENE_FORCE=1 ark_ipv6_prefix_hygiene 2>/dev/null || true
					[ -x /etc/init.d/odhcpd ] && { /etc/init.d/odhcpd reload >/dev/null 2>&1 || true; }
				fi
				fixes_applied=$((fixes_applied + 1))
				add_check "Isolamento de Sub-rede WAN/LAN e Higiene SLAAC" "FIXED" "Prefixos IPv6 conflitantes/deprecated e rotas RA sem filtro higienizados na LAN preservando piodir/piofolder (RFC 9096)."
			else
				add_check "Isolamento de Sub-rede WAN/LAN e Higiene SLAAC" "FAIL" "Prefixo IPv6 conflitante/deprecated ou rota RA sem filtro detectado na bridge LAN."
			fi
		else
			add_check "Isolamento de Sub-rede WAN/LAN e Higiene SLAAC" "OK" "Sem prefixos IPv6 conflitantes presos, piodir/piofolder RFC 9096 integro e sem sobreposição de sub-redes."
		fi
	fi

	# 11b.4 Checagem de Conflito de Endereços MAC (Anti-MAC Collision)
	mac_collision_found=0
	mac_collision_dev=""
	mac_collision_val=""
	wan_macs=""
	for w_iface in wan wan2 wan3 wan4; do
		w_dev="$($uci_cmd get network.$w_iface.device 2>/dev/null || $uci_cmd get network.$w_iface.ifname 2>/dev/null || true)"
		[ -n "$w_dev" ] || continue
		w_mac="$($uci_cmd get network.$w_iface.macaddr 2>/dev/null || true)"
		if [ -z "$w_mac" ]; then
			for d_sec in $($uci_cmd show network 2>/dev/null | grep "=device" | cut -d. -f2 | cut -d= -f1); do
				if [ "$($uci_cmd get network.$d_sec.name 2>/dev/null)" = "$w_dev" ]; then
					w_mac="$($uci_cmd get network.$d_sec.macaddr 2>/dev/null || true)"
					break
				fi
			done
		fi
		[ -n "$w_mac" ] && wan_macs="$wan_macs $(echo "$w_mac" | tr 'A-Z' 'a-z')"
	done

	lan_ports="$($uci_cmd get network.lan.ports 2>/dev/null || $uci_cmd get network.@device[0].ports 2>/dev/null || true)"
	for p in $lan_ports; do
		for d_sec in $($uci_cmd show network 2>/dev/null | grep "=device" | cut -d. -f2 | cut -d= -f1); do
			if [ "$($uci_cmd get network.$d_sec.name 2>/dev/null)" = "$p" ]; then
				p_mac="$($uci_cmd get network.$d_sec.macaddr 2>/dev/null || true)"
				if [ -n "$p_mac" ]; then
					p_mac_lower="$(echo "$p_mac" | tr 'A-Z' 'a-z')"
					for wm in $wan_macs; do
						if [ "$p_mac_lower" = "$wm" ]; then
							mac_collision_found=1
							mac_collision_dev="$p"
							mac_collision_val="$p_mac"
							if [ "$auto_fix" = 1 ]; then
								ark_ensure_phys_device_mac "$p" ""
								fixes_applied=$((fixes_applied + 1))
							fi
							break 2
						fi
					done
				fi
			fi
		done
	done

	# Limpeza de tabelas netdev que bloqueiam IPv6 na bridge
	rogue_netdev_found=0
	if command -v nft >/dev/null 2>&1; then
		for t in $(nft list tables 2>/dev/null | grep 'table netdev ark_ipv6_' | awk '{print $3}'); do
			rogue_netdev_found=1
			if [ "$auto_fix" = 1 ]; then
				nft delete table netdev "$t" 2>/dev/null || true
				fixes_applied=$((fixes_applied + 1))
			fi
		done
	fi

	if [ "$mac_collision_found" = 1 ]; then
		if [ "$auto_fix" = 1 ]; then
			add_check "Unicidade de MAC WAN/LAN" "FIXED" "Conflito resolvido: MAC duplicado da porta LAN '$mac_collision_dev' removido e restaurado de fábrica."
		else
			add_check "Unicidade de MAC WAN/LAN" "FAIL" "Conflito crítico: Porta LAN '$mac_collision_dev' compartilha MAC ($mac_collision_val) com interface WAN."
		fi
	elif [ "$rogue_netdev_found" = 1 ] && [ "$auto_fix" = 1 ]; then
		add_check "Unicidade de MAC WAN/LAN" "FIXED" "Tabelas netdev parasitas removidas do firewall de bridge."
	else
		add_check "Unicidade de MAC WAN/LAN" "OK" "Sem colisão de endereços MAC entre portas da bridge LAN e WAN."
	fi

	# 11b.5 Higienização de Túnel 464xlat (Anti-Flood DNS ipv4only.arpa em Dual-Stack)
	wan_proto_v4="$($uci_cmd get network.wan.proto 2>/dev/null || echo '')"
	ipv6_mode_chk="$($uci_cmd get equipe_dashboard.ipv6.mode 2>/dev/null || echo '')"
	if [ "$ipv6_mode_chk" != "ipv6_clat" ] && { [ "$wan_proto_v4" = "pppoe" ] || [ "$wan_proto_v4" = "dhcp" ] || [ "$wan_proto_v4" = "static" ]; }; then
		xlat_found=0
		xlat_secs=""
		for xlat_s in $($uci_cmd show network 2>/dev/null | sed -n "s/^network\.\([^.=]*\)\.proto='464xlat'$/\1/p"); do
			if [ "$($uci_cmd get "network.$xlat_s.disabled" 2>/dev/null || echo '0')" != "1" ] && \
			   [ "$($uci_cmd get "network.$xlat_s.auto" 2>/dev/null || echo '1')" != "0" ]; then
				xlat_found=1
				xlat_secs="${xlat_secs:+$xlat_secs }$xlat_s"
				if [ "$auto_fix" = 1 ]; then
					$uci_cmd delete "network.$xlat_s" 2>/dev/null || true
					fixes_applied=$((fixes_applied + 1))
				fi
			fi
		done
		if [ "$xlat_found" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				uci ${root_prefix:+-c "$root_prefix/etc/config"} commit network 2>/dev/null || true
				add_check "Túnel 464xlat (Dual-Stack)" "FIXED" "Interface(s) 464xlat órfã(s) ($xlat_secs) removida(s) para eliminar loop de sondagem DNS ipv4only.arpa."
			else
				add_check "Túnel 464xlat (Dual-Stack)" "WARN" "Interface 464xlat ($xlat_secs) ativa em conexão IPv4/Dual-Stack ($wan_proto_v4), gerando loop de sondagem DNS ipv4only.arpa."
			fi
		fi
	fi

	# 11c. Coerência do Protocolo IPv6 (Dashboard vs WAN vs LAN)
	if ! ark_is_satellite_or_ap && ! ark_is_hub_mode; then
		ipv6_mode="$($uci_cmd get equipe_dashboard.ipv6.mode 2>/dev/null || echo '')"
		[ -n "$ipv6_mode" ] || ipv6_mode="dual_stack"

		wan_has_ipv6=0
		for w in wan wan2 wan3 wan4; do
			if [ "$($uci_cmd get "network.$w.ipv6" 2>/dev/null || echo '')" = "1" ] || \
			   [ "$($uci_cmd get "network.$w.delegate" 2>/dev/null || echo '')" = "1" ]; then
				wan_has_ipv6=1
				break
			fi
		done
		if [ "$wan_has_ipv6" = 0 ]; then
			wan6_proto="$($uci_cmd get network.wan6.proto 2>/dev/null || echo '')"
			if [ -n "$wan6_proto" ] && [ "$wan6_proto" != "none" ]; then
				wan_has_ipv6=1
			fi
		fi

		lan_ra="$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo '')"
		lan_dhcpv6="$($uci_cmd get dhcp.lan.dhcpv6 2>/dev/null || echo '')"
		filter_aaaa="$($uci_cmd get dhcp.@dnsmasq[0].filter_aaaa 2>/dev/null || echo '0')"
		relay="$($uci_cmd get equipe_dashboard.ipv6.relay 2>/dev/null || echo '0')"

		if [ "$ipv6_mode" = "ipv4_only" ]; then
			# Modo IPv4 Puro: anúncios na LAN devem estar desativados e DNSmasq deve filtrar AAAA
			if [ "$lan_ra" = "server" ] || [ "$lan_ra" = "relay" ] || [ "$lan_dhcpv6" = "server" ] || [ "$lan_dhcpv6" = "relay" ] || [ "$filter_aaaa" != "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					$uci_cmd set dhcp.lan.ra='disabled'
					$uci_cmd set dhcp.lan.dhcpv6='disabled'
					$uci_cmd set dhcp.lan.ndp='disabled'
					$uci_cmd set dhcp.@dnsmasq[0].filter_aaaa='1'
					$uci_cmd commit dhcp
					[ -z "$root_prefix" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
					[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Coerência IPv6 (Dashboard vs LAN)" "FIXED" "Modo IPv4 Puro: anúncios desativados na LAN e filtro AAAA ativado no DNSmasq."
				else
					add_check "Coerência IPv6 (Dashboard vs LAN)" "FAIL" "Modo IPv4 Puro ativo no painel, mas anúncios RA/DHCPv6 ativos ou filtro AAAA inativo na LAN."
				fi
			else
				add_check "Coerência IPv6 (Dashboard vs LAN)" "OK" "Modo IPv4 Puro: anúncios desativados na LAN e filtro AAAA ativo no DNSmasq."
			fi
		elif [ "$wan_has_ipv6" = "1" ]; then
			# Modo dual_stack, selective ou nptv6 com WAN IPv6 ativa: anúncios na LAN DEVEM estar operacionais
			expected_service="server"
			if [ "$ipv6_mode" = "nptv6" ]; then
				expected_service="server"
				if [ "$relay" = "1" ]; then
					if [ "$auto_fix" = 1 ]; then
						$uci_cmd set equipe_dashboard.ipv6.relay='0'
						$uci_cmd delete dhcp.wan.dhcpv6 2>/dev/null || true
						$uci_cmd delete dhcp.wan.ra 2>/dev/null || true
						$uci_cmd delete dhcp.wan.ndp 2>/dev/null || true
						$uci_cmd delete dhcp.wan.master 2>/dev/null || true
						$uci_cmd commit dhcp
						$uci_cmd commit equipe_dashboard
						relay="0"
					fi
				fi
			elif [ "$relay" = "1" ]; then
				expected_service="relay"
			fi

			lan_v6_ok=1
			if [ "$relay" = "1" ] && [ "$ipv6_mode" != "nptv6" ]; then
				# Em modo relay, ra=relay + ndp=relay com dhcpv6=server (ou relay) e valido para servir DNSv6 local/Cloudflare sem repassar fe80::1
				[ "$lan_ra" = "relay" ] || lan_v6_ok=0
				case "$lan_dhcpv6" in server|relay) ;; *) lan_v6_ok=0 ;; esac
			else
				[ "$lan_ra" = "$expected_service" ] && [ "$lan_dhcpv6" = "$expected_service" ] || lan_v6_ok=0
			fi

			if [ "$lan_v6_ok" != "1" ] || [ "$filter_aaaa" = "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					if [ "$relay" = "1" ]; then
						$uci_cmd set dhcp.lan.ra='relay'
						$uci_cmd set dhcp.lan.dhcpv6='server'
						$uci_cmd set dhcp.lan.ndp='relay'
						$uci_cmd delete dhcp.wan.dhcpv6 2>/dev/null || true
					else
						$uci_cmd set dhcp.lan.ra='server'
						$uci_cmd set dhcp.lan.dhcpv6='server'
						$uci_cmd set dhcp.lan.ndp='disabled'
					fi
					_doc_rfc9096_sync
					$uci_cmd delete dhcp.@dnsmasq[0].filter_aaaa 2>/dev/null || true
					$uci_cmd set equipe_dashboard.ipv6=ipv6
					$uci_cmd set equipe_dashboard.ipv6.mode="$ipv6_mode"
					$uci_cmd commit dhcp
					$uci_cmd commit equipe_dashboard
					if ! command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1; then
						[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
					fi
					command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns no_restart || true
					[ -z "$root_prefix" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
					[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd enable >/dev/null 2>&1 || true
					[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Coerência IPv6 (Dashboard vs LAN)" "FIXED" "Anúncios RA/DHCPv6 reativados na LAN ($expected_service) e filtro AAAA removido."
				else
					add_check "Coerência IPv6 (Dashboard vs LAN)" "FAIL" "Modo $ipv6_mode ativo com IPv6 na WAN, mas anúncios RA/DHCPv6 na LAN estão desativados (blackhole de IPv6)."
				fi
			else
				lan_dns_v6="$($uci_cmd get dhcp.lan.dns 2>/dev/null || echo '')"
				lan_dns_bad=0
				case "$lan_dns_v6" in
					*fe80:*|*FE80:*) lan_dns_bad=1 ;;
				esac
				if [ "$ipv6_mode" = "ipv6_only" ]; then
					lan_pref64="$($uci_cmd get dhcp.lan.ra_pref64 2>/dev/null || echo '')"
					if [ "$lan_dns_bad" = "1" ] || [ "$lan_pref64" != "64:ff9b::/96" ] || ! printf ' %s ' "$lan_dns_v6" | grep -q ' 2606:4700:4700::64 '; then
						if [ "$auto_fix" = 1 ]; then
							if ! command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1; then
								[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
							fi
							command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns no_restart || true
							[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
							fixes_applied=$((fixes_applied + 1))
							add_check "Coerência IPv6 (Dashboard vs LAN)" "FIXED" "DNS64 (2606:4700:4700::64) e PREF64 (64:ff9b::/96) sincronizados na LAN para o modo IPv6-Only Global."
						else
							add_check "Coerência IPv6 (Dashboard vs LAN)" "WARN" "Modo ipv6_only ativo sem DNS64/PREF64 completo anunciado na LAN (sites legados IPv4 podem falhar)."
						fi
					else
						add_check "Coerência IPv6 (Dashboard vs LAN)" "OK" "Modo ipv6_only alinhado com RA/DHCPv6, DNS64 (2606:4700:4700::64) e PREF64 (64:ff9b::/96)."
					fi
				elif [ "$lan_dns_bad" = "1" ]; then
					if [ "$auto_fix" = 1 ]; then
						if ! command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1; then
							[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
						fi
						command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns no_restart || true
						[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
						fixes_applied=$((fixes_applied + 1))
						add_check "Coerência IPv6 (Dashboard vs LAN)" "FIXED" "DNS IPv6 link-local (fe80::) removido de dhcp.lan.dns e substituído por DNSv6 global + fallback."
					else
						add_check "Coerência IPv6 (Dashboard vs LAN)" "WARN" "dhcp.lan.dns contém endereço link-local (fe80::) inalcançável pela LAN."
					fi
				elif [ "$relay" = "1" ] && [ "$lan_dhcpv6" = "server" ]; then
					add_check "Coerência IPv6 (Dashboard vs LAN)" "OK" "Modo $ipv6_mode em Relay IPv6 com DNSv6 gerenciado localmente (ra=relay, dhcpv6=server, sem vazamento fe80::1)."
				else
					add_check "Coerência IPv6 (Dashboard vs LAN)" "OK" "Modo $ipv6_mode devidamente alinhado entre WAN e anúncios da LAN ($expected_service)."
				fi
			fi

			if [ "$ipv6_mode" = "nptv6" ]; then
				wan_masq6=""
				z_idx=0
				while true; do
					z_name="$($uci_cmd get firewall.@zone[$z_idx].name 2>/dev/null || echo '')"
					[ -z "$z_name" ] && break
					if [ "$z_name" = "wan" ]; then
						wan_masq6="$($uci_cmd get firewall.@zone[$z_idx].masq6 2>/dev/null || echo '0')"
						break
					fi
					z_idx=$((z_idx + 1))
				done
				mwan_cnt=0
				for w in $(active_wan_networks 2>/dev/null); do
					[ -n "$w" ] && mwan_cnt=$((mwan_cnt + 1))
				done
				if [ "$mwan_cnt" -ge 2 ]; then
					if [ "$wan_masq6" != "1" ]; then
						if [ "$auto_fix" = 1 ]; then
							$uci_cmd set "firewall.@zone[$z_idx].masq6=1"
							$uci_cmd commit firewall
							fixes_applied=$((fixes_applied + 1))
							add_check "Masquerade NPTv6 (Firewall WAN)" "FIXED" "Regra masq6 ativada na zona WAN para tradução de prefixo IPv6 em Multi-WAN."
						else
							add_check "Masquerade NPTv6 (Firewall WAN)" "FAIL" "Modo nptv6 em Multi-WAN ativo, mas masq6 ausente na zona WAN do firewall."
						fi
					else
						add_check "Masquerade NPTv6 (Firewall WAN)" "OK" "Tradução NPTv6 (masq6) ativa e operacional na zona WAN (Multi-WAN)."
					fi
				else
					if [ "$wan_masq6" = "1" ]; then
						add_check "Masquerade NPTv6 (Firewall WAN)" "WARN" "Single-WAN com modo NPTv6 (masq6=1) ativo por escolha do usuario (em link unico, Pilha Dupla nativa preserva WebRTC P2P e PPE)."
					else
						add_check "Masquerade NPTv6 (Firewall WAN)" "OK" "Single-WAN operando sem masq6 (IPv6 P2P direto e PPE Offload preservados)."
					fi
				fi
			fi
		else
			# Modo dual_stack ou selective, mas WAN sem IPv6
			if [ "$lan_ra" = "server" ] || [ "$lan_dhcpv6" = "server" ]; then
				add_check "Coerência IPv6 (Dashboard vs LAN)" "WARN" "Modo $ipv6_mode ativo na LAN, mas nenhuma WAN possui IPv6 configurado."
			else
				add_check "Coerência IPv6 (Dashboard vs LAN)" "OK" "Modo $ipv6_mode preservado aguardando conectividade IPv6 na WAN."
			fi
		fi

		# 11c.2 Integridade Inteligente de Fallback NAT64 / DNS64 (Jool para IPv6 Puro)
		nat64_per_dev_cnt=0
		nat64_orphan_dhcp_cnt=0
		for nat64_s in $($uci_cmd show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([a-zA-Z0-9_]*\)=device$/\1/p'); do
			if [ "$($uci_cmd get "equipe_devices.$nat64_s.ip_protocol" 2>/dev/null || echo '')" = "ipv6_only" ]; then
				nat64_per_dev_cnt=$((nat64_per_dev_cnt + 1))
			fi
		done
		for nat64_h in $($uci_cmd show dhcp 2>/dev/null | sed -n 's/^dhcp\.\([a-zA-Z0-9_]*\)=host$/\1/p'); do
			case " $($uci_cmd get "dhcp.$nat64_h.tag" 2>/dev/null || echo '') " in
				*" ark_v6only "*)
					nat64_hmac="$($uci_cmd get "dhcp.$nat64_h.mac" 2>/dev/null | awk '{print toupper($1)}')"
					if [ -n "$nat64_hmac" ]; then
						nat64_dsec="device_$(printf '%s' "$nat64_hmac" | tr -d ':')"
						if [ "$($uci_cmd get "equipe_devices.$nat64_dsec.ip_protocol" 2>/dev/null || echo '')" != "ipv6_only" ]; then
							nat64_orphan_dhcp_cnt=$((nat64_orphan_dhcp_cnt + 1))
							nat64_per_dev_cnt=$((nat64_per_dev_cnt + 1))
						fi
					fi
					;;
			esac
		done
		nat64_required=0
		nat64_scope=""
		if [ "$ipv6_mode" = "ipv6_only" ]; then
			nat64_required=1
			nat64_scope="IPv6-Only Global"
		elif [ "$ipv6_mode" != "ipv4_only" ] && [ "$ipv6_mode" != "ipv6_clat" ] && [ "$nat64_per_dev_cnt" -gt 0 ]; then
			nat64_required=1
			nat64_scope="${nat64_per_dev_cnt} dispositivo(s) IPv6 Puro"
		fi
		nat64_sh_path="${root_prefix}/etc/ark/ark_nat64.sh"
		nat64_fw_inc="$($uci_cmd get firewall.ark_nat64.path 2>/dev/null || echo '')"
		nat64_nft_path="${root_prefix}/etc/ark/ark_ipv6_selective.nft"
		nat64_jool_bin=0
		command -v jool >/dev/null 2>&1 && nat64_jool_bin=1

		if [ "$nat64_required" = "1" ]; then
			nat64_issues=""
			[ "$nat64_orphan_dhcp_cnt" -gt 0 ] && nat64_issues="tag ark_v6only ativo no DHCP sem sincronia em equipe_devices (${nat64_orphan_dhcp_cnt})"
			if [ -z "$root_prefix" ]; then
				if [ "$nat64_jool_bin" = "0" ]; then
					nat64_issues="pacotes Jool NAT64 ausentes (kmod-jool-netfilter / jool-tools-netfilter)"
				elif ! ark_jool_instance_running "ark_nat64"; then
					nat64_issues="${nat64_issues:+$nat64_issues; }instância Jool ark_nat64 inativa"
				fi
			fi
			[ -x "$nat64_sh_path" ] || nat64_issues="${nat64_issues:+$nat64_issues; }script /etc/ark/ark_nat64.sh ausente"
			[ "$nat64_fw_inc" = "/etc/ark/ark_nat64.sh" ] || nat64_issues="${nat64_issues:+$nat64_issues; }include firewall.ark_nat64 ausente"
			if [ "$ipv6_mode" != "ipv6_only" ] && [ "$nat64_per_dev_cnt" -gt 0 ] && is_fw4; then
				if [ ! -f "$nat64_nft_path" ] || ! grep -q "prerouting_dns64" "$nat64_nft_path" 2>/dev/null; then
					nat64_issues="${nat64_issues:+$nat64_issues; }chain prerouting_dns64 ausente no firewall"
				fi
			fi
			if [ "$ipv6_mode" = "ipv6_only" ]; then
				nat64_pref64="$($uci_cmd get dhcp.lan.ra_pref64 2>/dev/null || echo '')"
				nat64_lan_dns="$($uci_cmd get dhcp.lan.dns 2>/dev/null || echo '')"
				[ "$nat64_pref64" = "64:ff9b::/96" ] || nat64_issues="${nat64_issues:+$nat64_issues; }ra_pref64 ausente na LAN"
				printf ' %s ' "$nat64_lan_dns" | grep -q ' 2606:4700:4700::64 ' || nat64_issues="${nat64_issues:+$nat64_issues; }DNS64 ausente na LAN"
			fi

			if [ -n "$nat64_issues" ]; then
				if [ "$auto_fix" = 1 ]; then
					if ! command -v ark_sync_nat64_jool >/dev/null 2>&1; then
						[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
					fi
					command -v ark_reconcile_dhcp_v6only_devices >/dev/null 2>&1 && ark_reconcile_dhcp_v6only_devices || true
					command -v ark_sync_nat64_jool >/dev/null 2>&1 && ark_sync_nat64_jool || true
					command -v sync_ipv6_selective_firewall >/dev/null 2>&1 && sync_ipv6_selective_firewall || true
					command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns no_restart || true
					if [ -z "$root_prefix" ]; then
						[ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
						[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
					fi
					if [ -z "$root_prefix" ] && ! command -v jool >/dev/null 2>&1; then
						add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "WARN" "Fallback NAT64 requerido ($nat64_scope), mas pacotes kmod-jool-netfilter/jool-tools-netfilter não puderam ser instalados offline."
					else
						fixes_applied=$((fixes_applied + 1))
						add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "FIXED" "Fallback NAT64/DNS64 restaurado automaticamente para $nat64_scope ($nat64_issues)."
					fi
				elif [ -z "$root_prefix" ] && [ "$nat64_jool_bin" = "0" ]; then
					add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "WARN" "Cenário ativo ($nat64_scope), mas $nat64_issues."
				else
					add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "FAIL" "Cenário ativo ($nat64_scope) com inconsistência no NAT64/DNS64: $nat64_issues."
				fi
			else
				add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "OK" "Fallback NAT64 (64:ff9b::/96) + DNS64 operacional para $nat64_scope (Pilha Dupla intacta)."
			fi
		else
			nat64_stale=0
			[ -f "$nat64_sh_path" ] && nat64_stale=1
			[ -n "$nat64_fw_inc" ] && nat64_stale=1
			if [ -z "$root_prefix" ] && [ "$nat64_jool_bin" = "1" ] && ark_jool_instance_running "ark_nat64"; then
				nat64_stale=1
			fi
			if [ "$nat64_stale" = "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					if ! command -v ark_sync_nat64_jool >/dev/null 2>&1; then
						[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
					fi
					command -v ark_reconcile_dhcp_v6only_devices >/dev/null 2>&1 && ark_reconcile_dhcp_v6only_devices || true
					command -v ark_sync_nat64_jool >/dev/null 2>&1 && ark_sync_nat64_jool || true
					fixes_applied=$((fixes_applied + 1))
					add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "FIXED" "Instância/script residual do Jool NAT64 desativado (nenhum cenário IPv6 Puro ativo)."
				else
					add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "WARN" "Persistência/instância residual do Jool NAT64 ativa sem modo ou dispositivo IPv6 Puro."
				fi
			elif [ "$nat64_jool_bin" = "1" ]; then
				add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "OK" "Jool NAT64 instalado e pronto em standby (0% CPU; ativa automaticamente ao usar IPv6 Puro)."
			else
				add_check "NAT64 / DNS64 (Jool IPv6 Puro)" "OK" "Em standby (nenhum dispositivo ou modo IPv6 Puro ativo)."
			fi
		fi
	fi

	# 11d. Integridade do Multi-WAN (mwan3 - Interfaces e Políticas Órfãs)
	mwan3_conf="/etc/config/mwan3"
	[ -n "$root_prefix" ] && mwan3_conf="$root_prefix/etc/config/mwan3"
	if ark_is_satellite_or_ap; then
		add_check "Integridade do Multi-WAN (mwan3)" "OK" "Modo AP/Satélite ativo (Multi-WAN mwan3 em standby sem interface WAN)."
	elif [ -f "$mwan3_conf" ]; then
		orphan_mwan_found=0
		orphan_names=""
		for m_iface in $($uci_cmd show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
			net_proto="$($uci_cmd get "network.$m_iface.proto" 2>/dev/null || echo '')"
			net_auto="$($uci_cmd get "network.$m_iface.auto" 2>/dev/null || echo '1')"
			net_dev="$($uci_cmd get "network.$m_iface.device" 2>/dev/null || $uci_cmd get "network.$m_iface.ifname" 2>/dev/null || echo '')"
			[ -n "$net_dev" ] || case "$net_proto" in dslite|map|464xlat|6rd|6in4) net_dev="$($uci_cmd get "network.$m_iface.tunlink" 2>/dev/null || echo '')" ;; esac
			if [ -z "$net_proto" ] || [ "$net_proto" = "none" ] || [ "$net_auto" = "0" ] || [ -z "$net_dev" ]; then
				orphan_mwan_found=1
				orphan_names="${orphan_names:+$orphan_names, }$m_iface"
			fi
		done

		for m_mem in $($uci_cmd show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=member$/\1/p'); do
			target_if="$($uci_cmd get "mwan3.$m_mem.interface" 2>/dev/null || echo '')"
			if [ -n "$target_if" ]; then
				t_proto="$($uci_cmd get "network.$target_if.proto" 2>/dev/null || echo '')"
				t_dev="$($uci_cmd get "network.$target_if.device" 2>/dev/null || $uci_cmd get "network.$target_if.ifname" 2>/dev/null || echo '')"
				[ -n "$t_dev" ] || case "$t_proto" in dslite|map|464xlat|6rd|6in4) t_dev="$($uci_cmd get "network.$target_if.tunlink" 2>/dev/null || echo '')" ;; esac
				if [ -z "$t_proto" ] || [ "$t_proto" = "none" ] || [ -z "$t_dev" ]; then
					orphan_mwan_found=1
					orphan_names="${orphan_names:+$orphan_names, }member:$m_mem"
				fi
			fi
		done

		if [ "$orphan_mwan_found" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				ensure_mwan3_ark_config >/dev/null 2>&1 || true
				$uci_cmd commit mwan3 >/dev/null 2>&1 || true
				local _mwan_udis="$($uci_cmd get equipe_dashboard.mwan.user_disabled 2>/dev/null || echo 0)"
				local _sp_des="$($uci_cmd get equipe_dashboard.speedify.desired_state 2>/dev/null || echo '')"
				if [ -z "$root_prefix" ] && [ "$_mwan_udis" != "1" ] && [ "$_sp_des" != "connected" ] && [ -x /etc/init.d/mwan3 ] && /etc/init.d/mwan3 enabled >/dev/null 2>&1; then
					/etc/init.d/mwan3 reload >/dev/null 2>&1 || true
				fi
				fixes_applied=$((fixes_applied + 1))
				add_check "Integridade do Multi-WAN (mwan3)" "FIXED" "Configurações órfãs do mwan3 ($orphan_names) removidas e saneadas."
			else
				add_check "Integridade do Multi-WAN (mwan3)" "WARN" "Interfaces/membros órfãos detectados no mwan3 ($orphan_names) sem interface de rede correspondente."
			fi
		else
			add_check "Integridade do Multi-WAN (mwan3)" "OK" "Multi-WAN (mwan3) devidamente alinhado com as interfaces de rede ativas."
		fi
	else
		add_check "Integridade do Multi-WAN (mwan3)" "OK" "Multi-WAN (mwan3) não configurado (operação em Single-WAN pura)."
	fi

	# 12. Blindagem de Radios Wi-Fi (Auto-Ativacao de Fabrica com Preservacao de Escolha)
	user_wifi_disabled="$($uci_cmd get equipe_dashboard.main.wifi_user_disabled 2>/dev/null || echo 0)"
	total_radios=0
	disabled_radios=0
	for r in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-device$/\1/p'); do
		total_radios=$((total_radios + 1))
		[ "$($uci_cmd get "wireless.$r.disabled" 2>/dev/null || echo 0)" = "1" ] && disabled_radios=$((disabled_radios + 1))
	done

	local _hub_wifi_off=0 _is_hub_doc=0
	command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode && _is_hub_doc=1
	if [ "$total_radios" -gt 0 ] && [ "$total_radios" -eq "$disabled_radios" ]; then
		if [ "$user_wifi_disabled" = "1" ] || [ "$_is_hub_doc" = "1" ]; then
			_hub_wifi_off=1
			add_check "Blindagem de Radios Wi-Fi" "OK" "Radios Wi-Fi desativados voluntariamente (usuario/modo HUB preservado)."
		elif [ "$auto_fix" = 1 ]; then
			ark_auto_enable_factory_wifi >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Blindagem de Radios Wi-Fi" "FIXED" "Radios Wi-Fi ativados do padrao virgem de fabrica do OpenWrt."
		else
			add_check "Blindagem de Radios Wi-Fi" "WARN" "Radios Wi-Fi bloqueados pelo padrao virgem de fabrica do OpenWrt."
		fi
	elif [ "$total_radios" -gt 0 ] && [ "$user_wifi_disabled" = "1" ]; then
		if [ "$auto_fix" = 1 ]; then
			$uci_cmd set equipe_dashboard.main=settings 2>/dev/null || true
			$uci_cmd set equipe_dashboard.main.wifi_user_disabled=0
			$uci_cmd commit equipe_dashboard 2>/dev/null || true
			[ -n "$($uci_cmd get equipe_dashboard.mesh.cluster_token 2>/dev/null || true)" ] && \
				chmod 600 "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Blindagem de Radios Wi-Fi" "FIXED" "Radios Wi-Fi operacionais e transmitindo (flag obsoleto wifi_user_disabled=1 limpo)."
		else
			add_check "Blindagem de Radios Wi-Fi" "OK" "Radios Wi-Fi operacionais e transmitindo (flag obsoleto wifi_user_disabled=1 ignorado)."
		fi
	else
		add_check "Blindagem de Radios Wi-Fi" "OK" "Radios Wi-Fi operacionais e transmitindo."
	fi

	# 12b. Coerência Criptográfica Wi-Fi (SSID Unificado & Roaming 802.11v)
	local ap_sections=""
	for sec in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
		local sec_mode="$($uci_cmd get "wireless.$sec.mode" 2>/dev/null || echo 'ap')"
		[ "$sec_mode" = "ap" ] || continue
		local sec_dis="$($uci_cmd get "wireless.$sec.disabled" 2>/dev/null || echo 0)"
		[ "$sec_dis" = "1" ] && continue
		ap_sections="$ap_sections $sec"
	done

	local processed_ssids=""
	local has_unified_wifi=0
	local unified_ssids=""
	local wifi_needs_reload=0
	local crypto_checked_count=0
	local crypto_mismatch_count=0
	local crypto_key_mismatch_count=0
	local split_enc="$($uci_cmd get equipe_dashboard.wifi.split_enc 2>/dev/null || echo 0)"

	for sec1 in $ap_sections; do
		local chk_ssid="$($uci_cmd get "wireless.$sec1.ssid" 2>/dev/null || echo '')"
		[ -n "$chk_ssid" ] || continue

		case "|${processed_ssids}|" in
			*"|${chk_ssid}|"*) continue ;;
		esac
		processed_ssids="${processed_ssids}|${chk_ssid}"

		local matching_secs=""
		local matching_count=0
		local first_enc=""
		local first_key=""
		local enc_mismatch=0
		local key_mismatch=0
		local enc_summary=""
		local has_sae=0

		for other_sec in $ap_sections; do
			local s_ssid="$($uci_cmd get "wireless.$other_sec.ssid" 2>/dev/null || echo '')"
			[ "$s_ssid" = "$chk_ssid" ] || continue

			matching_count=$((matching_count + 1))
			matching_secs="$matching_secs $other_sec"

			local s_enc="$($uci_cmd get "wireless.$other_sec.encryption" 2>/dev/null || echo 'none')"
			local s_key="$($uci_cmd get "wireless.$other_sec.key" 2>/dev/null || echo '')"
			local s_dev="$($uci_cmd get "wireless.$other_sec.device" 2>/dev/null || echo "$other_sec")"

			case "$s_enc" in *sae*) has_sae=1 ;; esac

			local s_band="$($uci_cmd get "wireless.$s_dev.band" 2>/dev/null || echo '')"
			[ -n "$s_band" ] || s_band="$($uci_cmd get "wireless.$s_dev.hwmode" 2>/dev/null || echo '')"
			local s_ht="$($uci_cmd get "wireless.$s_dev.htmode" 2>/dev/null || echo '')"
			local s_label
			case "$s_band:$s_ht" in
				*6g*|3:*|*:HT320|*:EHT320) s_label="6GHz" ;;
				*5g*|*11a*|*11bea*) s_label="5GHz" ;;
				*2g*|*11g*|*11b*|*11n*) s_label="2.4GHz" ;;
				*) s_label="$s_dev" ;;
			esac

			enc_summary="${enc_summary} [${s_label}: ${s_enc}]"

			# Em 6GHz, WPA3 puro (sae) e compativel com WPA2/WPA3 hibrido (sae-mixed) em 2.4/5GHz
			local s_enc_norm="$s_enc"
			if [ "$s_label" = "6GHz" ] && [ "$s_enc" = "sae" ]; then
				s_enc_norm="sae-mixed"
			fi

			if [ -z "$first_enc" ]; then
				first_enc="$s_enc_norm"
				first_key="$s_key"
			else
				if [ "$split_enc" != "1" ] && [ "$s_enc_norm" != "$first_enc" ] && ! { [ "$s_enc_norm" = "sae" ] && [ "$first_enc" = "sae-mixed" ]; } && ! { [ "$s_enc_norm" = "sae-mixed" ] && [ "$first_enc" = "sae" ]; }; then
					enc_mismatch=1
				fi
				if [ "$s_key" != "$first_key" ]; then
					key_mismatch=1
				fi
			fi
		done

		# Se o mesmo SSID existe em 2 ou mais interfaces AP ativas (Rede Unificada)
		if [ "$matching_count" -ge 2 ]; then
			has_unified_wifi=1
			unified_ssids="${unified_ssids} '${chk_ssid}'"
			crypto_checked_count=$((crypto_checked_count + 1))

			if [ "$key_mismatch" = 1 ]; then
				crypto_key_mismatch_count=$((crypto_key_mismatch_count + 1))
				add_check "Coerencia de Senha Wi-Fi" "FAIL" "SSID '${chk_ssid}' possui senhas diferentes entre as bandas. A troca de banda desconecta os clientes."
			fi

			if [ "$enc_mismatch" = 1 ]; then
				crypto_mismatch_count=$((crypto_mismatch_count + 1))
				if [ "$auto_fix" = 1 ]; then
					local target_enc="sae-mixed"
					[ "$has_sae" = 1 ] || target_enc="psk2"
					for fix_sec in $matching_secs; do
						local fix_dev="$($uci_cmd get "wireless.$fix_sec.device" 2>/dev/null || echo "$fix_sec")"
						local fix_band="$($uci_cmd get "wireless.$fix_dev.band" 2>/dev/null || echo '')"
						local fix_ht="$($uci_cmd get "wireless.$fix_dev.htmode" 2>/dev/null || echo '')"
						case "$fix_band:$fix_ht" in
							*6g*|3:*|*:HT320|*:EHT320)
								$uci_cmd set "wireless.$fix_sec.encryption=sae"
								$uci_cmd set "wireless.$fix_sec.ieee80211w=2"
								;;
							*)
								$uci_cmd set "wireless.$fix_sec.encryption=$target_enc"
								;;
						esac
					done
					$uci_cmd commit wireless 2>/dev/null || true
					wifi_needs_reload=1
					fixes_applied=$((fixes_applied + 1))
					add_check "Coerencia Criptografica Wi-Fi" "FIXED" "SSID '${chk_ssid}' com seguranca divergente (${enc_summary# }). Criptografia unificada para '${target_enc}' (WPA2/WPA3), restaurando o Roaming 802.11v suave."
				else
					add_check "Coerencia Criptografica Wi-Fi" "WARN" "SSID '${chk_ssid}' com seguranca divergente (${enc_summary# }). Prejudica a transição suave (802.11v/roaming) entre bandas."
				fi
			fi
		fi
	done

	if [ "$crypto_checked_count" -gt 0 ] && [ "$crypto_mismatch_count" -eq 0 ]; then
		add_check "Coerencia Criptografica Wi-Fi" "OK" "Criptografia e credenciais unificadas em todas as bandas dos SSIDs ativos."
	elif [ "$crypto_checked_count" -eq 0 ]; then
		add_check "Coerencia Criptografica Wi-Fi" "OK" "Roteador sem redes Wi-Fi unificadas multi-banda (não aplicável)."
	fi

	# 12b. Auditoria e Autocura de Compatibilidade WPA3 vs 802.11r (FT-SAE)
	# Em redes WPA3 (sae/sae-mixed), ft_psk_generate_local=1 quebra a associação de clientes Wi-Fi 6/6E/7
	local ft_sae_conflicts=0 ft_sae_valid=0 wnm_sleep_cleaned=0 _ft_k
	if [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm_adv.sh" ]; then
		if [ "$($uci_cmd get equipe_dashboard.roaming.ft_sae_enabled 2>/dev/null || echo '0')" = "1" ] || \
		   [ "$($uci_cmd get equipe_dashboard.rrm_adv.punct_enabled 2>/dev/null || echo '0')" = "1" ] || \
		   [ "$($uci_cmd get equipe_dashboard.afc.enabled 2>/dev/null || echo '0')" = "1" ]; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm_adv.sh"
		fi
	fi
	for iface in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		local chk_wsm="$($uci_cmd get "wireless.$iface.wnm_sleep_mode" || echo '0')"
		if [ "$chk_wsm" = "1" ] && [ "$auto_fix" = 1 ]; then
			$uci_cmd delete "wireless.$iface.wnm_sleep_mode" 2>/dev/null || true
			wnm_sleep_cleaned=1
			wifi_needs_reload=1
		fi
		local chk_enc="$($uci_cmd get "wireless.$iface.encryption" || echo '')"
		local chk_r11="$($uci_cmd get "wireless.$iface.ieee80211r" || echo '0')"
		case "$chk_enc" in
			*sae*|*owe*)
				if [ "$chk_r11" = "1" ]; then
					if command -v ark_ftsae_iface_is_valid >/dev/null 2>&1 && ark_ftsae_iface_is_valid "$iface"; then
						ft_sae_valid=$((ft_sae_valid + 1))
					else
						ft_sae_conflicts=$((ft_sae_conflicts + 1))
						if [ "$auto_fix" = 1 ]; then
							for _ft_k in ieee80211r ft_over_ds ft_psk_generate_local mobility_domain reassociation_deadline r0kh r1kh pmk_r1_push r0_key_lifetime nasid r1_key_holder ft_iface rxkh_file; do
								$uci_cmd delete "wireless.$iface.${_ft_k}" 2>/dev/null || true
							done
							wifi_needs_reload=1
						fi
					fi
				fi
				;;
		esac
	done
	[ "$wnm_sleep_cleaned" = "1" ] && $uci_cmd commit wireless 2>/dev/null || true

	if [ "$ft_sae_conflicts" -gt 0 ]; then
		if [ "$auto_fix" = 1 ]; then
			$uci_cmd commit wireless 2>/dev/null || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Compatibilidade WPA3 e Roaming" "FIXED" "Conflito FT-SAE corrigido ($ft_sae_conflicts interface(s)). 802.11r removido em rede WPA3 (roaming preservado via 802.11k/v e usteer)."
		else
			add_check "Compatibilidade WPA3 e Roaming" "WARN" "802.11r (FT-SAE) ativo em rede WPA3 ($ft_sae_conflicts interface(s)). Causa rejeição de autenticação em clientes Wi-Fi 6/6E/7."
		fi
	elif [ "$ft_sae_valid" -gt 0 ]; then
		add_check "Compatibilidade WPA3 e Roaming" "OK" "OK (FT-SAE centralizado): ${ft_sae_valid} interface(s) WPA3 com r0kh/r1kh sincronizados e portões validados."
	else
		add_check "Compatibilidade WPA3 e Roaming" "OK" "Handshake WPA3 protegido e imune a rejeições de chave FT-SAE."
	fi
	command -v ark_rrm_adv_doctor_check >/dev/null 2>&1 && ark_rrm_adv_doctor_check "$auto_fix"

	# 12c. Auditoria e Autocura de Band Steering (usteer / Qualcomm QSDK / SON)
	local has_qca_son=0
	if ark_has_qualcomm_son; then
		has_qca_son=1
	fi
	local exp_usteer_lm="1"
	command -v ark_usteer_expected_local_mode >/dev/null 2>&1 && exp_usteer_lm="$(ark_usteer_expected_local_mode)"

	if [ "$has_qca_son" = 1 ]; then
		local qca_missing_kv=""
		for chk_sec in $ap_sections; do
			local rrm_v="$($uci_cmd get "wireless.$chk_sec.rrm" 2>/dev/null || echo 0)"
			local bt_v="$($uci_cmd get "wireless.$chk_sec.bss_transition" 2>/dev/null || echo 0)"
			local wsm_v="$($uci_cmd get "wireless.$chk_sec.wnm_sleep_mode" 2>/dev/null || echo 0)"
			if [ "$rrm_v" != "1" ] || [ "$bt_v" != "1" ] || [ "$wsm_v" = "1" ]; then
				qca_missing_kv="$qca_missing_kv $chk_sec"
			fi
		done
		if [ -n "$qca_missing_kv" ] && [ "$auto_fix" = 1 ]; then
			for kv_sec in $qca_missing_kv; do
				$uci_cmd set "wireless.$kv_sec.rrm=1"
				$uci_cmd set "wireless.$kv_sec.ieee80211k=1"
				$uci_cmd set "wireless.$kv_sec.rrm_neighbor_report=1"
				$uci_cmd set "wireless.$kv_sec.rrm_beacon_report=1"
				$uci_cmd set "wireless.$kv_sec.bss_transition=1"
				$uci_cmd delete "wireless.$kv_sec.wnm_sleep_mode" 2>/dev/null || true
				$uci_cmd set "wireless.$kv_sec.rnr=1"
				$uci_cmd set "wireless.$kv_sec.disassoc_low_ack=0"
			done
			$uci_cmd commit wireless 2>/dev/null || true
			if command -v cfg80211tool >/dev/null 2>&1; then
				[ -d /sys/class/net/wifi2 ] && cfg80211tool wifi2 rnr_6ghz_colocated 1 7 >/dev/null 2>&1 || true
				[ -d /sys/class/net/ath2 ] && cfg80211tool ath2 enable_fils 1 20 >/dev/null 2>&1 || true
			fi
			wifi_needs_reload=1
			fixes_applied=$((fixes_applied + 1))
			add_check "Band Steering & Roaming (Qualcomm QSDK)" "FIXED" "Qualcomm QSDK (qca-hostapd-11be) calibrado com 802.11k/v (rrm=1, bss_transition=1), RNR Co-located (1 7) e FILS (20 ms). usteer bloqueado."
		elif [ -n "$qca_missing_kv" ]; then
			add_check "Band Steering & Roaming (Qualcomm QSDK)" "WARN" "Qualcomm QSDK detectado (usteer dispensado), mas flags rrm=1 / bss_transition=1 ausentes em algumas interfaces."
		else
			add_check "Band Steering & Roaming (Qualcomm QSDK)" "OK" "Gerenciado nativamente em silício pelo Qualcomm QSDK (qca-hostapd-11be com 802.11k/v, RNR Co-located 1 7 e FILS 20 ms). usteer e wpad-mbedtls bloqueados."
		fi
	elif [ "$_hub_wifi_off" = "1" ]; then
		[ "$auto_fix" = 1 ] && [ -x "${root_prefix}/etc/init.d/usteer" ] && { "${root_prefix}/etc/init.d/usteer" stop >/dev/null 2>&1 || true; "${root_prefix}/etc/init.d/usteer" disable >/dev/null 2>&1 || true; }
		add_check "Band Steering (usteer)" "OK" "Radios Wi-Fi desativados (modo HUB/usuario): Band Steering (usteer) dispensado."
	elif [ "$has_unified_wifi" = 0 ] && [ "$exp_usteer_lm" != "0" ]; then
		add_check "Band Steering (usteer)" "OK" "Redes Wi-Fi segregadas ou rádio único. Band Steering (usteer) não aplicável."
	elif [ "$($uci_cmd get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '')" = "0" ] || \
	     [ "$($uci_cmd get equipe_dashboard.usteer.user_disabled 2>/dev/null || echo 0)" = "1" ] || \
	     [ "$($uci_cmd get equipe_dashboard.usteer.user_removed 2>/dev/null || echo 0)" = "1" ]; then
		add_check "Band Steering (usteer)" "OK" "Band Steering (usteer) desativado/removido manualmente pelo usuario (preservado)."
	else
		local overlay_free_kb="$(df -Pk "${ARK_ROOT}/overlay" 2>/dev/null | awk 'NR>1 {print $4}')"
		[ -n "$overlay_free_kb" ] || overlay_free_kb="$(df -Pk / 2>/dev/null | awk 'NR>1 {print $4}')"
		[ -n "$overlay_free_kb" ] || overlay_free_kb=0

		local usteer_installed=0
		u_init_script="${root_prefix}/etc/init.d/usteer"
		if [ -x "${root_prefix}/sbin/usteerd" ] || [ -x "${root_prefix}/usr/sbin/usteerd" ] || [ -x "$u_init_script" ] || \
		   [ -x /sbin/usteerd ] || [ -x /usr/sbin/usteerd ] || [ -x /etc/init.d/usteer ]; then
			usteer_installed=1
		fi

		local usteer_active=0
		if [ -n "$root_prefix" ]; then
			if [ -x "${root_prefix}/bin/pgrep" ] || [ -x "${root_prefix}/bin/pidof" ] || [ "${ARK_DOCTOR_CHECK_USTEERD_PID:-0}" = "1" ]; then
				{ { [ -x "${root_prefix}/bin/pidof" ] && pidof usteerd >/dev/null 2>&1; } || pgrep -x usteerd >/dev/null 2>&1; } && usteer_active=1
			elif [ -x "$u_init_script" ] && "$u_init_script" enabled >/dev/null 2>&1; then
				usteer_active=1
			fi
		elif pidof usteerd >/dev/null 2>&1 || pgrep -x usteerd >/dev/null 2>&1; then
			usteer_active=1
		fi

		local wnm_capable=0
		ark_hostapd_has_wnm && wnm_capable=1
		local roam_profile="residential"
		command -v ark_roaming_profile >/dev/null 2>&1 && roam_profile="$(ark_roaming_profile)"
		local exp_br="0"
		command -v ark_roaming_expected_beacon_report >/dev/null 2>&1 && exp_br="$(ark_roaming_expected_beacon_report)"
		local kv_label="802.11k (sem 802.11v — wpad-basic)"
		[ "$wnm_capable" = 1 ] && kv_label="802.11k/v"
		local exp_sig_diff="10" exp_bs_int="120000" exp_bs_snr="-65"
		if command -v ark_usteer_expected_param >/dev/null 2>&1; then
			exp_sig_diff="$(ark_usteer_expected_param signal_diff_threshold "$exp_usteer_lm" "$roam_profile")"
			exp_bs_int="$(ark_usteer_expected_param band_steering_interval "$exp_usteer_lm" "$roam_profile")"
			exp_bs_snr="$(ark_usteer_expected_param band_steering_min_snr "$exp_usteer_lm" "$roam_profile")"
		fi

		if [ "$usteer_installed" = 1 ] && [ "$usteer_active" = 1 ]; then
			# Verifica se 802.11k (rrm), 802.11v (bss_transition se suportado), RNR, FILS 6G, auth_cache e anti-desconexão estão configurados nas seções AP LAN
			local missing_kv_secs=""
			for chk_sec in $ap_sections; do
				local d_ack="$($uci_cmd get "wireless.$chk_sec.disassoc_low_ack" 2>/dev/null || echo 1)"
				local wsm="$($uci_cmd get "wireless.$chk_sec.wnm_sleep_mode" 2>/dev/null || echo 0)"
				if [ "$d_ack" != "0" ] || [ "$wsm" = "1" ]; then
					missing_kv_secs="$missing_kv_secs $chk_sec"
					continue
				fi
				[ "$($uci_cmd get "wireless.$chk_sec.network" 2>/dev/null || echo lan)" = "lan" ] || continue
				local k="$($uci_cmd get "wireless.$chk_sec.ieee80211k" 2>/dev/null || echo 0)"
				local bt="$($uci_cmd get "wireless.$chk_sec.bss_transition" 2>/dev/null || echo 0)"
				local rnr_v="$($uci_cmd get "wireless.$chk_sec.rnr" 2>/dev/null || echo 0)"
				local br_v="$($uci_cmd get "wireless.$chk_sec.rrm_beacon_report" 2>/dev/null || echo '')"
				local ac_v="$($uci_cmd get "wireless.$chk_sec.auth_cache" 2>/dev/null || echo '')"
				local r11_v="$($uci_cmd get "wireless.$chk_sec.ieee80211r" 2>/dev/null || echo '0')"
				local rdl_v="$($uci_cmd get "wireless.$chk_sec.reassociation_deadline" 2>/dev/null || echo '')"
				local chk_dev="$($uci_cmd get "wireless.$chk_sec.device" 2>/dev/null || echo '')"
				local chk_band="2g"
				command -v _ark_roaming_radio_band >/dev/null 2>&1 && chk_band="$(_ark_roaming_radio_band "$chk_dev")"
				kv_enc="$($uci_cmd get "wireless.$chk_sec.encryption" 2>/dev/null || echo 'none')"
				[ -n "$kv_enc" ] || kv_enc='none'
				if [ "$k" != "1" ] || [ "$rnr_v" != "1" ] || [ "$br_v" != "$exp_br" ]; then
					missing_kv_secs="$missing_kv_secs $chk_sec"
				elif [ "$kv_enc" != "none" ] && [ "$ac_v" != "1" ]; then
					missing_kv_secs="$missing_kv_secs $chk_sec"
				elif [ "$r11_v" = "1" ] && [ "$rdl_v" != "20000" ]; then
					missing_kv_secs="$missing_kv_secs $chk_sec"
				elif [ "$chk_band" = "6g" ] && { [ "$($uci_cmd get "wireless.$chk_sec.fils_discovery_max_interval" 2>/dev/null || echo '')" != "20" ] || [ "$($uci_cmd get "wireless.$chk_sec.unsol_bcast_probe_resp_interval" 2>/dev/null || echo '')" != "20" ]; }; then
					missing_kv_secs="$missing_kv_secs $chk_sec"
				elif [ "$wnm_capable" = 1 ] && [ "$bt" != "1" ]; then
					missing_kv_secs="$missing_kv_secs $chk_sec"
				elif [ "$wnm_capable" = 0 ] && [ "$bt" = "1" ]; then
					# Proteção ativa: wpad-basic não suporta bss_transition e falharia no boot
					missing_kv_secs="$missing_kv_secs $chk_sec"
				fi
			done

			# Verifica calibracao via roaming.sh respeitando o perfil ativo (conservative | residential | dense)
			local usteer_needs_calib=0
			usteer_ssid_mismatch=0
			if ark_usteer_needs_calibration "$exp_usteer_lm" "$roam_profile"; then
				usteer_needs_calib=1
			fi
			if ark_usteer_ssids_dirty "$exp_usteer_lm"; then
				usteer_needs_calib=1
				usteer_ssid_mismatch=1
			fi

			if [ -n "$missing_kv_secs" ] || [ "$usteer_needs_calib" = 1 ]; then
				if [ "$auto_fix" = 1 ]; then
					for kv_sec in $missing_kv_secs; do
						$uci_cmd set "wireless.$kv_sec.disassoc_low_ack=0"
						$uci_cmd delete "wireless.$kv_sec.wnm_sleep_mode" 2>/dev/null || true
						if [ "$($uci_cmd get "wireless.$kv_sec.network" 2>/dev/null || echo lan)" = "lan" ]; then
							$uci_cmd set "wireless.$kv_sec.ieee80211k=1"
							$uci_cmd set "wireless.$kv_sec.rrm_neighbor_report=1"
							$uci_cmd set "wireless.$kv_sec.rrm_beacon_report=$exp_br"
							$uci_cmd set "wireless.$kv_sec.rnr=1"
							kv_enc="$($uci_cmd get "wireless.$kv_sec.encryption" 2>/dev/null || echo 'none')"
							[ -n "$kv_enc" ] || kv_enc='none'
							[ "$kv_enc" != "none" ] && $uci_cmd set "wireless.$kv_sec.auth_cache=1"
							if [ "$($uci_cmd get "wireless.$kv_sec.ieee80211r" 2>/dev/null || echo '0')" = "1" ]; then
								$uci_cmd set "wireless.$kv_sec.reassociation_deadline=20000"
							fi
							if [ "$wnm_capable" = 1 ]; then
								$uci_cmd set "wireless.$kv_sec.ieee80211v=1"
								$uci_cmd set "wireless.$kv_sec.bss_transition=1"
							else
								$uci_cmd delete "wireless.$kv_sec.ieee80211v" 2>/dev/null || true
								$uci_cmd delete "wireless.$kv_sec.bss_transition" 2>/dev/null || true
							fi
							command -v ark_roaming_apply_6g_discovery >/dev/null 2>&1 && ark_roaming_apply_6g_discovery "$kv_sec" || true
						fi
					done
					[ -n "$missing_kv_secs" ] && {
						$uci_cmd commit wireless 2>/dev/null || true
						wifi_needs_reload=1
					}

					if [ "$usteer_needs_calib" = 1 ]; then
						ark_usteer_apply_defaults "$roam_profile"
						[ -x "$u_init_script" ] && "$u_init_script" restart >/dev/null 2>&1 || /etc/init.d/usteer restart >/dev/null 2>&1 || true
					fi

					fixes_applied=$((fixes_applied + 1))
					if [ "$exp_usteer_lm" = "0" ]; then
						add_check "Band Steering (usteer)" "FIXED" "Daemon usteer calibrado em modo Multi-AP (perfil ${roam_profile}) com ${kv_label}, ssid_list sincronizado, histerese (${exp_sig_diff} dB), roam_scan/trigger=0/0, band_steering=${exp_bs_int}ms/${exp_bs_snr} dBm, max_retry_band=5 e zero chutes forçados."
					else
						add_check "Band Steering (usteer)" "FIXED" "Daemon usteer calibrado em modo Solo (perfil ${roam_profile}) com ${kv_label}, ssid_list sincronizado, histerese (${exp_sig_diff} dB), roam_scan/trigger=0/0, band_steering=${exp_bs_int}ms/${exp_bs_snr} dBm, max_retry_band=5 e zero chutes forçados."
					fi
				else
					if [ "$usteer_ssid_mismatch" = 1 ]; then
						add_check "Band Steering (usteer)" "WARN" "usteer ativo, mas lista ssid_list desatualizada em relação aos SSIDs LAN ativos (impede ${kv_label} e band steering)."
					else
						add_check "Band Steering (usteer)" "WARN" "usteer ativo, mas parâmetros de roaming (${kv_label}, RNR, rrm_beacon_report, auth_cache, perfil ${roam_profile} ou anti-chute) descalibrados."
					fi
				fi
			else
				if [ "$exp_usteer_lm" = "0" ]; then
					add_check "Band Steering (usteer)" "OK" "Assistente de Band Steering (usteer) ativo em modo Multi-AP (perfil ${roam_profile}) com ${kv_label}, histerese (${exp_sig_diff} dB), roam_scan/trigger=0/0, max_retry_band=5 e zero chutes forçados."
				else
					add_check "Band Steering (usteer)" "OK" "Assistente de Band Steering (usteer) ativo em modo Solo (perfil ${roam_profile}) com ${kv_label}, histerese (${exp_sig_diff} dB), roam_scan/trigger=0/0, max_retry_band=5 e zero chutes forçados."
				fi
			fi

		elif [ "$usteer_installed" = 1 ]; then
			# usteer está instalado mas desativado (cenário típico de aparelhos presos em 2.4GHz)
			if [ "$auto_fix" = 1 ]; then
				for kv_sec in $ap_sections; do
					$uci_cmd set "wireless.$kv_sec.disassoc_low_ack=0"
					$uci_cmd delete "wireless.$kv_sec.wnm_sleep_mode" 2>/dev/null || true
					[ "$($uci_cmd get "wireless.$kv_sec.network" 2>/dev/null || echo lan)" = "lan" ] || continue
					$uci_cmd set "wireless.$kv_sec.ieee80211k=1"
					$uci_cmd set "wireless.$kv_sec.rrm_neighbor_report=1"
					$uci_cmd set "wireless.$kv_sec.rrm_beacon_report=$exp_br"
					$uci_cmd set "wireless.$kv_sec.rnr=1"
					kv_enc="$($uci_cmd get "wireless.$kv_sec.encryption" 2>/dev/null || echo 'none')"
					[ -n "$kv_enc" ] || kv_enc='none'
					[ "$kv_enc" != "none" ] && $uci_cmd set "wireless.$kv_sec.auth_cache=1"
					if [ "$wnm_capable" = 1 ]; then
						$uci_cmd set "wireless.$kv_sec.ieee80211v=1"
						$uci_cmd set "wireless.$kv_sec.bss_transition=1"
					else
						$uci_cmd delete "wireless.$kv_sec.ieee80211v" 2>/dev/null || true
						$uci_cmd delete "wireless.$kv_sec.bss_transition" 2>/dev/null || true
					fi
					command -v ark_roaming_apply_6g_discovery >/dev/null 2>&1 && ark_roaming_apply_6g_discovery "$kv_sec" || true
				done
				$uci_cmd commit wireless 2>/dev/null || true
				# L4-P0-77 + AL-ARK-021: gravar politica/user_disabled=0 ANTES de iniciar o daemon usteer
				ark_clear_feature_user_disabled usteer || true
				$uci_cmd set equipe_dashboard.wifi=settings 2>/dev/null || true
				$uci_cmd set equipe_dashboard.wifi.usteer_enabled=1
				$uci_cmd commit equipe_dashboard 2>/dev/null || true
				ark_usteer_apply_defaults "$roam_profile"
				[ -x "$u_init_script" ] && {
					"$u_init_script" enable >/dev/null 2>&1 || true
					"$u_init_script" restart >/dev/null 2>&1 || true
				}
				wifi_needs_reload=1
				fixes_applied=$((fixes_applied + 1))
				add_check "Band Steering (usteer)" "FIXED" "Assistente usteer ativado (perfil ${roam_profile}) com ${kv_label}, band_steering=${exp_bs_snr} dBm e RNR configurados."
			else
				add_check "Band Steering (usteer)" "WARN" "Rede Wi-Fi unificada (${unified_ssids# }) com Band Steering (usteer) inativo. Aparelhos tendem a ficar presos no 2.4GHz mais lento."
			fi

		else
			# usteer não está instalado. Checar se o roteador tem suporte/capacidade de hardware
			# Ponto de corte: 1200 KB livres para garantir 650 KB reservados para o Ark Panel + 150 KB usteer + 400 KB margem
			if [ "$overlay_free_kb" -lt 1200 ]; then
				add_check "Band Steering (usteer)" "OK" "Espaço Flash em overlay insuficiente (< 1200KB) para instalar o usteer sem comprometer atualizações do Ark Panel."
			else
				if [ "$auto_fix" = 1 ]; then
					local net_ok=0
					if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; then
						net_ok=1
					fi

					if [ "$net_ok" = 1 ]; then
						local inst_ok=0
						if command -v apk >/dev/null 2>&1; then
							apk add usteer >/dev/null 2>&1 || { apk update >/dev/null 2>&1 && apk add usteer >/dev/null 2>&1; }
							[ -x /etc/init.d/usteer ] && inst_ok=1
						elif command -v opkg >/dev/null 2>&1; then
							opkg install usteer >/dev/null 2>&1 || { opkg update >/dev/null 2>&1 && opkg install usteer >/dev/null 2>&1; }
							[ -x /etc/init.d/usteer ] && inst_ok=1
						fi

						if [ "$inst_ok" = 1 ]; then
							for kv_sec in $ap_sections; do
								$uci_cmd set "wireless.$kv_sec.disassoc_low_ack=0"
								$uci_cmd delete "wireless.$kv_sec.wnm_sleep_mode" 2>/dev/null || true
								[ "$($uci_cmd get "wireless.$kv_sec.network" 2>/dev/null || echo lan)" = "lan" ] || continue
								$uci_cmd set "wireless.$kv_sec.ieee80211k=1"
								$uci_cmd set "wireless.$kv_sec.rrm_neighbor_report=1"
								$uci_cmd set "wireless.$kv_sec.rrm_beacon_report=$exp_br"
								$uci_cmd set "wireless.$kv_sec.rnr=1"
								kv_enc="$($uci_cmd get "wireless.$kv_sec.encryption" 2>/dev/null || echo 'none')"
								[ -n "$kv_enc" ] || kv_enc='none'
								[ "$kv_enc" != "none" ] && $uci_cmd set "wireless.$kv_sec.auth_cache=1"
								if [ "$wnm_capable" = 1 ]; then
									$uci_cmd set "wireless.$kv_sec.ieee80211v=1"
									$uci_cmd set "wireless.$kv_sec.bss_transition=1"
								else
									$uci_cmd delete "wireless.$kv_sec.ieee80211v" 2>/dev/null || true
									$uci_cmd delete "wireless.$kv_sec.bss_transition" 2>/dev/null || true
								fi
								command -v ark_roaming_apply_6g_discovery >/dev/null 2>&1 && ark_roaming_apply_6g_discovery "$kv_sec" || true
							done
							$uci_cmd commit wireless 2>/dev/null || true
							# L4-P0-77 + AL-ARK-021: gravar politica/user_disabled=0 ANTES de iniciar o daemon usteer
							ark_clear_feature_user_disabled usteer || true
							$uci_cmd set equipe_dashboard.wifi=settings 2>/dev/null || true
							$uci_cmd set equipe_dashboard.wifi.usteer_enabled=1
							$uci_cmd commit equipe_dashboard 2>/dev/null || true
							ark_usteer_apply_defaults "$roam_profile"
							/etc/init.d/usteer enable >/dev/null 2>&1 || true
							/etc/init.d/usteer restart >/dev/null 2>&1 || true
							wifi_needs_reload=1
							fixes_applied=$((fixes_applied + 1))
							add_check "Band Steering (usteer)" "FIXED" "Módulo usteer instalado e ativado (perfil ${roam_profile}) com ${kv_label}, band_steering=${exp_bs_snr} dBm e RNR configurados."
						else
							add_check "Band Steering (usteer)" "WARN" "Rede Wi-Fi unificada sem usteer. Falha ao baixar o pacote dos repositórios OpenWrt."
						fi
					else
						add_check "Band Steering (usteer)" "WARN" "Rede Wi-Fi unificada sem usteer. Download adiado por falta de conexão à internet."
					fi
				else
					add_check "Band Steering (usteer)" "WARN" "Rede Wi-Fi unificada (${unified_ssids# }) sem módulo de Band Steering (usteer). Hardware suporta instalação (~73 KB com > 1.2MB livres em /overlay)."
				fi
			fi
		fi
	fi

	# 12c-bis. Deteccao de servico legado ark-roaming-syncd (sobrescreve rrm_nr_set com BSSID estatico) e saude de ark-roam-rebind em Multi-AP
	local rogue_sync_found=0
	local _rs_f=""
	for _rs_f in \
		"${root_prefix}/usr/sbin/ark-roaming-syncd" \
		"${root_prefix}/etc/init.d/ark-roaming-sync" \
		"${root_prefix}/etc/hotplug.d/iface/99-ark-roaming-sync" \
		"${root_prefix}/etc/hotplug.d/net/99-ark-roaming-sync"; do
		[ -e "$_rs_f" ] && rogue_sync_found=1
	done
	if [ "$rogue_sync_found" = 1 ]; then
		if [ "$auto_fix" = 1 ]; then
			if [ -x "${root_prefix}/etc/init.d/ark-roaming-sync" ]; then
				"${root_prefix}/etc/init.d/ark-roaming-sync" stop >/dev/null 2>&1 || true
				"${root_prefix}/etc/init.d/ark-roaming-sync" disable >/dev/null 2>&1 || true
			fi
			[ -z "$root_prefix" ] && killall ark-roaming-syncd >/dev/null 2>&1 || true
			rm -f \
				"${root_prefix}/usr/sbin/ark-roaming-syncd" \
				"${root_prefix}/etc/init.d/ark-roaming-sync" \
				"${root_prefix}/etc/hotplug.d/iface/99-ark-roaming-sync" \
				"${root_prefix}/etc/hotplug.d/net/99-ark-roaming-sync" \
				"${root_prefix}/etc/rc.d"/[SK][0-9][0-9]ark-roaming-sync 2>/dev/null || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Higiene Roaming 802.11k (Sync Legado)" "FIXED" "Serviço obsoleto ark-roaming-syncd parado, desabilitado e removido (impedia Neighbor Reports 802.11k dinâmicos do usteer)."
		else
			add_check "Higiene Roaming 802.11k (Sync Legado)" "WARN" "Serviço obsoleto ark-roaming-syncd detectado; sobrescreve rrm_nr_set com BSSID estático e impede roaming 802.11k entre APs."
		fi
	fi

	if [ "$_hub_wifi_off" = "1" ] && [ "$auto_fix" = 1 ]; then
		for _hd in ark-roam-rebind ark-rrmd; do [ -x "${root_prefix}/etc/init.d/${_hd}" ] && { "${root_prefix}/etc/init.d/${_hd}" stop >/dev/null 2>&1 || true; "${root_prefix}/etc/init.d/${_hd}" disable >/dev/null 2>&1 || true; }; done
	elif [ "$has_qca_son" = 0 ] && [ "$_hub_wifi_off" = "0" ] && [ "$exp_usteer_lm" = "0" ] && [ -x "${root_prefix}/etc/init.d/ark-roam-rebind" ]; then
		local _rb_init="${root_prefix}/etc/init.d/ark-roam-rebind"
		local _rb_optout=0
		if [ "$($uci_cmd get equipe_dashboard.wifi.iot_rebind_enabled 2>/dev/null || echo '1')" = "0" ] || \
		   [ "$($uci_cmd get equipe_dashboard.roam_rebind.user_disabled 2>/dev/null || echo '0')" = "1" ]; then
			_rb_optout=1
		fi
		if [ "$_rb_optout" = 1 ]; then
			add_check "Roaming Multi-AP & Rebind IoT" "OK" "Daemon ark-roam-rebind desativado manualmente pelo usuário (preservado)."
		elif [ -z "$root_prefix" ] && ! command -v ucode >/dev/null 2>&1; then
			add_check "Roaming Multi-AP & Rebind IoT" "OK" "ucode indisponível neste OpenWrt legado; ark-roam-rebind em modo inerte seguro."
		else
			local _rb_healthy=0
			if [ -n "$root_prefix" ]; then
				"$_rb_init" enabled >/dev/null 2>&1 && _rb_healthy=1
			else
				if pgrep -f "ark-roam-rebind.uc" >/dev/null 2>&1 && "$_rb_init" enabled >/dev/null 2>&1; then
					_rb_healthy=1
				fi
			fi
			if [ "$_rb_healthy" = 1 ]; then
				add_check "Roaming Multi-AP & Rebind IoT" "OK" "Daemon ark-roam-rebind ativo em modo Multi-AP (purga zumbis < 6s e rebalanceamento IoT 2,4 GHz)."
			elif [ "$auto_fix" = 1 ]; then
				"$_rb_init" enable >/dev/null 2>&1 || true
				"$_rb_init" restart >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Roaming Multi-AP & Rebind IoT" "FIXED" "Daemon ark-roam-rebind habilitado e reiniciado para purga rápida de zumbis e rebalanceamento IoT Multi-AP."
			else
				add_check "Roaming Multi-AP & Rebind IoT" "WARN" "Modo Multi-AP ativo, mas daemon ark-roam-rebind não está habilitado/em execução."
			fi
		fi
	fi

	# 12d. Auditoria e Autocura de Estabilidade Wi-Fi Mobile & IoT (Rekey, Low-ACK, Inatividade & TWT)
	# Previne desconexões a cada 5min no Galaxy S24/Android e quedas de IoT em repouso
	local mobile_iot_issues=0
	local mobile_iot_details=""
	local all_ap_secs=""

	for sec in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
		local sec_mode="$($uci_cmd get "wireless.$sec.mode" 2>/dev/null || echo 'ap')"
		[ "$sec_mode" = "ap" ] || continue
		local sec_dis="$($uci_cmd get "wireless.$sec.disabled" 2>/dev/null || echo '0')"
		[ "$sec_dis" = "1" ] && continue
		all_ap_secs="$all_ap_secs $sec"
	done

	if [ -n "$all_ap_secs" ]; then
		local rekey_mismatch=0 rekey_zero_drift_secs="" lowack_missing=0 skip_poll_forced=0 inactivity_short=0 mcast2ucast_missing=0 dtim_missing=0 rekey_has_zero=0 rekey_has_off_zero=0 rekey_has_86400=0
		local _igmp_raw="$($uci_cmd get network.lan.igmp_snooping 2>/dev/null || echo '')" _leg_iot="$($uci_cmd get equipe_dashboard.wifi.legacy_iot 2>/dev/null || echo 0)"
		for chk_iface in $all_ap_secs; do
			local cur_net="$($uci_cmd get "wireless.$chk_iface.network" 2>/dev/null || echo 'lan')"
			local is_guest_iface=0
			case "$chk_iface:$cur_net" in
				*guest*) is_guest_iface=1 ;;
			esac

			if [ "$is_guest_iface" = "0" ]; then
				local target_rekey="86400"
				command -v ark_roaming_target_rekey >/dev/null 2>&1 && target_rekey="$(ark_roaming_target_rekey "$chk_iface")"
				local cur_rekey="$($uci_cmd get "wireless.$chk_iface.wpa_group_rekey" 2>/dev/null || echo '')"
				local rekey_ok=0
				if [ "$cur_rekey" = "0" ]; then
					rekey_ok=1
					if [ "$target_rekey" = "0" ]; then rekey_has_zero=1
					else rekey_has_off_zero=1; rekey_zero_drift_secs="$rekey_zero_drift_secs $chk_iface"; fi
				elif [ "$target_rekey" != "0" ] && [ -n "$cur_rekey" ] && [ "$cur_rekey" -ge 86400 ] 2>/dev/null; then
					rekey_ok=1; rekey_has_86400=1
				fi
				if [ "$rekey_ok" = "0" ]; then
					rekey_mismatch=$((rekey_mismatch + 1))
					if [ "$auto_fix" = 1 ]; then
						$uci_cmd set "wireless.$chk_iface.wpa_group_rekey=$target_rekey"
						[ "$target_rekey" = "0" ] && rekey_has_zero=1 || rekey_has_86400=1
						wifi_needs_reload=1
					fi
				fi
			fi

			local cur_lowack="$($uci_cmd get "wireless.$chk_iface.disassoc_low_ack" 2>/dev/null || echo '')"
			if [ "$cur_lowack" != "0" ]; then
				lowack_missing=$((lowack_missing + 1))
				if [ "$auto_fix" = 1 ]; then
					$uci_cmd set "wireless.$chk_iface.disassoc_low_ack=0"
					wifi_needs_reload=1
				fi
			fi

			local cur_skip_poll="$($uci_cmd get "wireless.$chk_iface.skip_inactivity_poll" 2>/dev/null || echo '')"
			if [ "$cur_skip_poll" != "0" ]; then
				skip_poll_forced=$((skip_poll_forced + 1))
				if [ "$auto_fix" = 1 ]; then
					$uci_cmd set "wireless.$chk_iface.skip_inactivity_poll=0"
					wifi_needs_reload=1
				fi
			fi

			local if_dev="$($uci_cmd get "wireless.$chk_iface.device" 2>/dev/null || echo '')"
			local if_band="$($uci_cmd get "wireless.$if_dev.band" 2>/dev/null || echo '')"
			local is_if_2g=0
			if [ "$if_band" = "2g" ]; then
				is_if_2g=1
			elif [ "$if_band" = "5g" ] || [ "$if_band" = "6g" ]; then
				is_if_2g=0
			else
				local if_ch="$($uci_cmd get "wireless.$if_dev.channel" 2>/dev/null || echo '')"
				if [ -n "$if_ch" ] && [ "$if_ch" -ge 1 ] 2>/dev/null && [ "$if_ch" -le 14 ] 2>/dev/null; then
					is_if_2g=1
				elif [ -z "$if_ch" ] && { [ "$if_dev" = "radio0" ] || [ "$if_dev" = "wifi0" ]; }; then
					is_if_2g=1
				fi
			fi

			local if_band_norm="5g"
			[ "$is_if_2g" = "1" ] && if_band_norm="2g"
			[ "$if_band" = "6g" ] && if_band_norm="6g"
			local target_inactivity="600"
			command -v ark_roaming_target_max_inactivity >/dev/null 2>&1 && \
				target_inactivity="$(ark_roaming_target_max_inactivity "$if_band_norm" "$exp_usteer_lm")"
			local cur_inactivity="$($uci_cmd get "wireless.$chk_iface.max_inactivity" 2>/dev/null || echo '')"
			local inact_mismatch=0
			if [ "$exp_usteer_lm" = "0" ]; then
				if [ "$is_guest_iface" = "0" ] && [ "$cur_inactivity" != "$target_inactivity" ]; then
					inact_mismatch=1
				fi
			else
				if [ -z "$cur_inactivity" ] || [ "$cur_inactivity" -lt 300 ] 2>/dev/null; then
					inact_mismatch=1
				fi
			fi
			if [ "$inact_mismatch" = 1 ]; then
				inactivity_short=$((inactivity_short + 1))
				if [ "$auto_fix" = 1 ]; then
					$uci_cmd set "wireless.$chk_iface.max_inactivity=$target_inactivity"
					wifi_needs_reload=1
				fi
			fi

			local target_mcast="1"
			if [ "$is_if_2g" = "1" ] || [ "$_igmp_raw" = "0" ]; then target_mcast="0"; fi
			local cur_mcast2ucast="$($uci_cmd get "wireless.$chk_iface.multicast_to_unicast" 2>/dev/null || echo '')"
			if [ "$cur_mcast2ucast" != "$target_mcast" ]; then
				mcast2ucast_missing=$((mcast2ucast_missing + 1))
				[ "$auto_fix" = 1 ] && { $uci_cmd set "wireless.$chk_iface.multicast_to_unicast=$target_mcast"; wifi_needs_reload=1; }
			fi
			if [ "$is_if_2g" = "1" ] && [ "$_leg_iot" != "1" ]; then
				local cur_dtim="$($uci_cmd get "wireless.$chk_iface.dtim_period" 2>/dev/null || echo '')"
				if [ "$cur_dtim" != "1" ]; then
					dtim_missing=$((dtim_missing + 1))
					[ "$auto_fix" = 1 ] && { $uci_cmd set "wireless.$chk_iface.dtim_period=1"; wifi_needs_reload=1; }
				fi
			fi
		done

		local twt_mismatch=0 legacy_mismatch=0 muedca_mismatch=0 _w6_acc _r_htm _r_bad_edca _ac _ed_v _doc_muedca=0 _doc_rel=""
		_w6_acc="$($uci_cmd get equipe_dashboard.wifi.wifi6_accel 2>/dev/null || echo '1')"
		if [ -f "${root_prefix}/usr/share/hostap/hostapd.uc" ]; then _doc_muedca=1
		elif [ -r "${root_prefix}/etc/openwrt_release" ]; then _doc_rel="$(sed -n "s/^DISTRIB_RELEASE=['\"]\([^'\"]*\)['\"].*/\1/p" "${root_prefix}/etc/openwrt_release" 2>/dev/null | head -n 1)"; case "$_doc_rel" in 2[5-9].*|3[0-9].*|SNAPSHOT*) _doc_muedca=1 ;; esac
		elif [ -f "${root_prefix}/lib/netifd/wireless/mac80211.sh" ]; then grep -q 'he_mu_edca_ac_be_timer' "${root_prefix}/lib/netifd/wireless/mac80211.sh" 2>/dev/null && _doc_muedca=1
		elif [ -n "$root_prefix" ]; then _doc_muedca=1; fi
		for r in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-device$/\1/p'); do
			if [ "$($uci_cmd get "wireless.$r.he_twt_required" 2>/dev/null || echo 0)" = "1" ] || [ "$($uci_cmd get "wireless.$r.he_twt_responder" 2>/dev/null || echo 0)" = "1" ] || [ "$($uci_cmd get "wireless.$r.twt_responder" 2>/dev/null || echo 0)" = "1" ]; then
				twt_mismatch=$((twt_mismatch + 1))
				[ "$auto_fix" = 1 ] && { $uci_cmd set "wireless.$r.he_twt_required=0"; $uci_cmd set "wireless.$r.he_twt_responder=0"; $uci_cmd delete "wireless.$r.twt_responder" 2>/dev/null || true; wifi_needs_reload=1; }
			fi
			local cur_band=""
			command -v _ark_roaming_radio_band >/dev/null 2>&1 && cur_band="$(_ark_roaming_radio_band "$r")" || cur_band="$($uci_cmd get "wireless.$r.band" 2>/dev/null || echo '')"
			if [ "$_leg_iot" != "1" ] && [ "$cur_band" = "2g" ]; then
				if [ "$($uci_cmd get "wireless.$r.legacy_rates" 2>/dev/null || echo '')" != "0" ]; then
					legacy_mismatch=$((legacy_mismatch + 1))
					[ "$auto_fix" = 1 ] && { $uci_cmd set "wireless.$r.legacy_rates=0"; $uci_cmd delete "wireless.$r.beacon_rate" 2>/dev/null || true; wifi_needs_reload=1; }
				fi
			fi
			if [ "$_doc_muedca" = "1" ] && [ "$_w6_acc" != "0" ] && [ "$($uci_cmd get "wireless.$r.disabled" 2>/dev/null || echo '0')" != "1" ]; then
				_r_htm="$($uci_cmd get "wireless.$r.htmode" 2>/dev/null || echo '')"
				case "$_r_htm" in
					HE*|EHT*)
						_r_bad_edca=0
						for _ac in be bk vi vo; do
							[ "$($uci_cmd get "wireless.$r.he_mu_edca_ac_${_ac}_timer" 2>/dev/null || echo '')" != "1" ] && _r_bad_edca=1
						done
						if [ "$_r_bad_edca" = "1" ]; then
							muedca_mismatch=$((muedca_mismatch + 1))
							if [ "$auto_fix" = 1 ]; then
								$uci_cmd set equipe_dashboard.wifi=settings 2>/dev/null || true
								if [ -z "$($uci_cmd get "equipe_dashboard.wifi.saved_w6_edca_$r" 2>/dev/null || true)" ]; then
									_ed_v="$($uci_cmd get "wireless.$r.he_mu_edca_ac_be_timer" 2>/dev/null || true)"
									$uci_cmd set "equipe_dashboard.wifi.saved_w6_edca_$r=${_ed_v:-__unset__}"
								fi
								for _ac in be bk vi vo; do
									$uci_cmd set "wireless.$r.he_mu_edca_ac_${_ac}_timer=1"
								done
								$uci_cmd commit equipe_dashboard 2>/dev/null || true
								wifi_needs_reload=1
							fi
						fi
						;;
				esac
			fi
		done

		if [ "$rekey_mismatch" -gt 0 ] || [ "$lowack_missing" -gt 0 ] || [ "$skip_poll_forced" -gt 0 ] || [ "$inactivity_short" -gt 0 ] || [ "$twt_mismatch" -gt 0 ] || [ "$mcast2ucast_missing" -gt 0 ] || [ "$dtim_missing" -gt 0 ] || [ "$legacy_mismatch" -gt 0 ] || [ "$muedca_mismatch" -gt 0 ]; then
			mobile_iot_issues=1
			[ "$rekey_mismatch" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • Rotação periódica de chave GTK ativa ($rekey_mismatch interface(s))"
			[ "$lowack_missing" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • Proteção disassoc_low_ack ausente ($lowack_missing interface(s))"
			[ "$skip_poll_forced" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • Sondagem hostapd desligada causando expulsão prematura ($skip_poll_forced interface(s))"
			if [ "$inactivity_short" -gt 0 ]; then
				[ "$exp_usteer_lm" = "0" ] && mobile_iot_details="${mobile_iot_details} • Inatividade Multi-AP fora do alvo 60s/120s ($inactivity_short interface(s))" || mobile_iot_details="${mobile_iot_details} • Tolerância de inatividade abaixo de 300s ($inactivity_short interface(s))"
			fi
			[ "$mcast2ucast_missing" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • Otimização Multicast-to-Unicast descalibrada ($mcast2ucast_missing interface(s))"
			[ "$dtim_missing" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • Sincronismo DTIM descalibrado em 2.4G ($dtim_missing interface(s))"
			[ "$legacy_mismatch" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • Taxas legadas 802.11b ativas ($legacy_mismatch rádio(s) 2.4G)"
			[ "$twt_mismatch" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • TWT Required ativo ($twt_mismatch rádio(s))"
			[ "$muedca_mismatch" -gt 0 ] && mobile_iot_details="${mobile_iot_details} • HE MU-EDCA timer != 1 ($muedca_mismatch radio(s))"
		fi

		if [ "$mobile_iot_issues" -gt 0 ] && [ "$auto_fix" = 1 ] && [ -n "$rekey_zero_drift_secs" ]; then
			for chk_iface in $rekey_zero_drift_secs; do
				local drift_target="86400"
				command -v ark_roaming_target_rekey >/dev/null 2>&1 && drift_target="$(ark_roaming_target_rekey "$chk_iface")"
				$uci_cmd set "wireless.$chk_iface.wpa_group_rekey=$drift_target"
				[ "$drift_target" = "0" ] && rekey_has_zero=1 || rekey_has_86400=1
				wifi_needs_reload=1
			done
			rekey_has_off_zero=0
		fi
		local rekey_label="wpa_group_rekey=86400"
		if [ "$rekey_has_zero" = "1" ] && [ "$rekey_has_86400" = "1" ]; then rekey_label="wpa_group_rekey=86400 (0 em IoT 2.4G isolado)"
		elif [ "$rekey_has_zero" = "1" ]; then rekey_label="wpa_group_rekey=0 (IoT 2.4G isolado)"
		elif [ "$rekey_has_off_zero" = "1" ] && [ "$rekey_has_86400" = "1" ]; then rekey_label="wpa_group_rekey=86400/0 (rotação GTK desligada/24h)"
		elif [ "$rekey_has_off_zero" = "1" ]; then rekey_label="wpa_group_rekey=0 (rotação GTK desligada)"
		fi

		if [ "$mobile_iot_issues" -gt 0 ]; then
			if [ "$auto_fix" = 1 ]; then
				$uci_cmd commit wireless 2>/dev/null || true
				fixes_applied=$((fixes_applied + 1))
				local inact_label="600"
				[ "$exp_usteer_lm" = "0" ] && inact_label="60/120"
				add_check "Estabilidade Wi-Fi Mobile & IoT" "FIXED" "Parâmetros blindados: ${rekey_label} (fim das quedas cíclicas), sono blindado por hardware (skip_inactivity_poll=0, max_inactivity=${inact_label}), disassoc_low_ack=0, multicast_to_unicast calibrado (0 em 2.4G / 1 em 5G), dtim_period=1 em 2.4G, legacy_rates=0 e he_twt_required=0 seguro."
			else
				add_check "Estabilidade Wi-Fi Mobile & IoT" "WARN" "Configuração vulnerável a quedas no Galaxy S24 e IoT em repouso:${mobile_iot_details}."
			fi
		else
			add_check "Estabilidade Wi-Fi Mobile & IoT" "OK" "Imune a quedas em repouso (${rekey_label}, sono blindado 24h, skip_inactivity_poll=0, disassoc_low_ack=0, multicast_to_unicast calibrado, dtim_period=1 em 2.4G, legacy_rates=0 e he_twt_required=0 seguro)."
		fi
	fi

	# 12e. Higiene de Nós Zumbis IoT & Ar 2.4 GHz
	# Detecta e purga estações zumbis em 2.4 GHz (ex: Smart Home desligadas na parede
	# que permanecem associadas acumulando falhas contínuas e degradando o airtime).
	# Limiar: inatividade >= 10 minutos (600.000 ms) E tx_failed >= 500 falhas contínuas.
	# Proteção: safelist estrita para celulares, tablets e computadores.
	local zombie_count=0
	local zombie_purged=0
	local zombie_macs=""
	local wifi_2g_ifs=""
	local mock_st_dump="${ARK_ROOT}/tmp/mock_iw_station_dump"
	local wif=""

	if [ -f "$mock_st_dump" ]; then
		wifi_2g_ifs="mock-2g"
	elif command -v iw >/dev/null 2>&1; then
		for wif in $(iw dev 2>/dev/null | awk '$1=="Interface"{print $2}'); do
			local w_info="$(iw dev "$wif" info 2>/dev/null || true)"
			echo "$w_info" | grep -q "type AP" || continue
			local is_wif_2g=0
			if echo "$w_info" | grep -qE "channel [0-9]+ \(24[0-9]{2} MHz\)"; then
				is_wif_2g=1
			elif echo "$w_info" | grep -qE "channel [0-9]+ \([56][0-9]{3} MHz\)"; then
				is_wif_2g=0
			elif [ "$wif" = "phy0-ap0" ]; then
				is_wif_2g=1
			fi
			[ "$is_wif_2g" = "1" ] && wifi_2g_ifs="$wifi_2g_ifs $wif"
		done
	fi

	if [ -n "$wifi_2g_ifs" ]; then
		for wif in $wifi_2g_ifs; do
			local dump_src=""
			if [ "$wif" = "mock-2g" ] && [ -f "$mock_st_dump" ]; then
				dump_src="$(cat "$mock_st_dump" 2>/dev/null || true)"
			elif command -v iw >/dev/null 2>&1; then
				dump_src="$(iw dev "$wif" station dump 2>/dev/null || true)"
			fi
			[ -n "$dump_src" ] || continue

			local dump_candidates="$(echo "$dump_src" | awk '
				/^Station / {
					if (mac != "" && inact >= 600000 && fail >= 500) {
						print mac, inact, fail
					}
					mac = $2; inact = 0; fail = 0
				}
				/inactive time:/ { inact = $3 }
				/tx failed:/ { fail = $3 }
				END {
					if (mac != "" && inact >= 600000 && fail >= 500) {
						print mac, inact, fail
					}
				}'
			)"

			[ -n "$dump_candidates" ] || continue

			local cand_mac="" cand_inact="" cand_fail=""
			while read -r cand_mac cand_inact cand_fail; do
				[ -n "$cand_mac" ] || continue
				# Safelist de dispositivos pessoais (celulares, tablets, notebooks)
				local cand_host=""
				if [ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/tmp/dhcp.leases" ]; then
					cand_host="$(awk -v m="$cand_mac" 'tolower($2)==tolower(m){print tolower($4)}' "${ARK_ROOT}/tmp/dhcp.leases" 2>/dev/null || true)"
				elif [ -f /tmp/dhcp.leases ]; then
					cand_host="$(awk -v m="$cand_mac" 'tolower($2)==tolower(m){print tolower($4)}' /tmp/dhcp.leases 2>/dev/null || true)"
				fi
				if [ -z "$cand_host" ] || [ "$cand_host" = "*" ]; then
					# L4-P0-80: parser POSIX awk completo das secoes dhcp.<sec> associando .mac e .name em qualquer ordem/distancia
					cand_host="$($uci_cmd show dhcp 2>/dev/null | awk -F= -v target="$(printf '%s' "$cand_mac" | tr 'A-Z' 'a-z')" '
						/^dhcp\.[^.]+\.mac=/ {
							sec = $1; sub(/^dhcp\./, "", sec); sub(/\.mac$/, "", sec)
							val = $2; gsub(/^\047|\047$|^"|"$/, "", val)
							n = split(tolower(val), arr, /[ \t]+/)
							for (i = 1; i <= n; i++) {
								if (arr[i] == target) mac_match[sec] = 1
							}
						}
						/^dhcp\.[^.]+\.name=/ {
							sec = $1; sub(/^dhcp\./, "", sec); sub(/\.name$/, "", sec)
							val = $2; gsub(/^\047|\047$|^"|"$/, "", val)
							sec_name[sec] = tolower(val)
						}
						END {
							for (s in mac_match) {
								if (sec_name[s] != "") { print sec_name[s]; exit }
							}
						}
					')"
				fi
				if echo "$cand_host" | grep -qiE 'galaxy|samsung|iphone|ipad|apple|pixel|xiaomi|redmi|motorola|moto|macbook|windows|pc|desktop|notebook|laptop|linux|android|oneplus|huawei'; then
					continue
				fi

				zombie_count=$((zombie_count + 1))
				zombie_macs="${zombie_macs} ${cand_mac}"

				if [ "$auto_fix" = 1 ]; then
					if printf '%s' "$cand_mac" | grep -Eq '^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$'; then
						if command -v ubus >/dev/null 2>&1 && [ "$wif" != "mock-2g" ]; then
							ubus call "hostapd.$wif" del_client "{\"addr\":\"$cand_mac\",\"reason\":1,\"deauth\":true}" >/dev/null 2>&1 || true
						fi
						if command -v iw >/dev/null 2>&1 && [ "$wif" != "mock-2g" ]; then
							iw dev "$wif" station del "$cand_mac" >/dev/null 2>&1 || true
						fi
					fi
					zombie_purged=$((zombie_purged + 1))
				fi
			done <<EOF
$dump_candidates
EOF
		done
	fi

	if [ "$zombie_count" -gt 0 ]; then
		if [ "$auto_fix" = 1 ]; then
			fixes_applied=$((fixes_applied + 1))
			add_check "Higiene de Ar Wi-Fi IoT (2.4 GHz)" "FIXED" "Purga de nó(s) zumbi(s) concluída (${zombie_purged} nó(s):${zombie_macs}). Ar 2.4 GHz liberado para câmeras e dispositivos ativos."
		else
			add_check "Higiene de Ar Wi-Fi IoT (2.4 GHz)" "WARN" "Nó(s) zumbi(s) IoT detectado(s) em 2.4 GHz (${zombie_count} nó(s):${zombie_macs}) inativo(s) há >10 min acumulando falhas contínuas de transmissão."
		fi
	else
		add_check "Higiene de Ar Wi-Fi IoT (2.4 GHz)" "OK" "Ar 2.4 GHz desobstruído (nenhum nó fantasma/zumbi com inatividade >10 min e falhas contínuas detectado)."
	fi

	if [ "$auto_fix" = "1" ] && [ -n "$($uci_cmd get equipe_dashboard.roaming.ft_sae_key 2>/dev/null || true)" ] && [ -f "${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}/wireless" ]; then
		chmod 600 "${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}/wireless" 2>/dev/null || true
	fi

	if [ "$wifi_needs_reload" = "1" ] && [ "$auto_fix" = "1" ]; then
		(
			sleep 1
			wifi reload; rm -f "${ARK_ROOT}/tmp"/ark-stations-cache.* "${ARK_ROOT}/tmp"/ark-hw-cache.* 2>/dev/null || true
			sleep 2
			if [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
				. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
				if command -v ark_hw_apply_wifi_aql >/dev/null 2>&1; then
					ark_hw_apply_wifi_aql "$(uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && echo sqm || echo restore)" 2>/dev/null || true
				fi
			fi
		) </dev/null >/dev/null 2>&1 &
	fi

	# 13. Checagem de Sincronizacao de Horario (NTP) & Preservacao de Relogio
	cur_year="$(date +%Y 2>/dev/null || echo 0)"
	cur_date_str="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '')"
	cur_tz="$(uci -q get system.@system[0].timezone || echo '')"
	clock_has_fake_rtc=0
	[ -f "${root_prefix}/etc/ark-clock.epoch" ] && clock_has_fake_rtc=1

	# Normaliza fuso horario antigo com horario de verao obsoleto (BRST extinto)
	if [ "$cur_tz" = "BRT3BRST,M10.3.0/0,M2.3.0/0" ] || [ "$cur_tz" = "BRT3BRST" ]; then
		if [ "$auto_fix" = 1 ]; then
			_doc_uci set system.@system[0].timezone='<-03>3'
			_doc_uci commit system
			fixes_applied=$((fixes_applied + 1))
			add_check "Fuso Horario (TZ)" "FIXED" "Fuso horario obsoleto (BRST) normalizado para <-03>3."
		fi
	fi

	if [ "$cur_year" -lt 2025 ] && [ "$cur_year" -gt 0 ]; then
		if [ "$auto_fix" = 1 ]; then
			if [ -z "$root_prefix" ] && [ -x /etc/init.d/ark-clock-preserver ] && \
			   [ "$(_doc_uci get equipe_dashboard.clock_preserver.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
			   [ "$(_doc_uci get equipe_dashboard.clock_preserver.user_removed 2>/dev/null || echo 0)" != "1" ]; then
				/etc/init.d/ark-clock-preserver start >/dev/null 2>&1 || true
			fi
			if [ -z "$root_prefix" ] && [ -x /etc/init.d/sysntpd ]; then
				/etc/init.d/sysntpd restart >/dev/null 2>&1 || true
			fi
			fixes_applied=$((fixes_applied + 1))
			add_check "Sincronizacao de Horario (NTP)" "FIXED" "Servico NTP reiniciado e relogio atualizado para sincronizacao imediata."
		else
			add_check "Sincronizacao de Horario (NTP)" "WARN" "Relogio desatualizado (${cur_year}). Isso pode invalidar certificados TLS e o LuCI."
		fi
	else
		local _ntp_fixed=0
		ntp_srv_en="$(_doc_uci get system.ntp.enable_server || echo '0')"
		if [ "$ntp_srv_en" != "1" ] && [ "$auto_fix" = 1 ]; then
			_doc_uci set system.ntp.enable_server='1'
			_doc_uci commit system
			[ -z "$root_prefix" ] && [ -x /etc/init.d/sysntpd ] && /etc/init.d/sysntpd restart >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			_ntp_fixed=1
		fi
		if [ -z "$root_prefix" ] && [ -x /etc/init.d/ark-clock-preserver ] && [ ! -f /etc/rc.d/S01ark-clock-preserver ] && [ "$auto_fix" = 1 ] && \
		   [ "$(_doc_uci get equipe_dashboard.clock_preserver.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
		   [ "$(_doc_uci get equipe_dashboard.clock_preserver.user_removed 2>/dev/null || echo 0)" != "1" ]; then
			/etc/init.d/ark-clock-preserver enable >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			_ntp_fixed=1
		fi

		intercept_status="$(_doc_uci get firewall.ark_ntp_intercept.enabled || echo 0)"
		intercept_desc=""
		[ "$intercept_status" = "1" ] && intercept_desc=" • Intercept UDP 123 ativo"
		if [ "$_ntp_fixed" = "1" ]; then
			add_check "Sincronizacao de Horario (NTP)" "FIXED" "Servidor NTP local/preservacao de relogio habilitado (${cur_date_str:-OK})${intercept_desc}."
		else
			add_check "Sincronizacao de Horario (NTP)" "OK" "Relogio sincronizado (${cur_date_str:-OK})${intercept_desc}. Certificados TLS validos."
		fi
	fi

	# 14. Checagem da Tabela NAT (Conntrack)
	ct_count="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
	ct_max="$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo 0)"
	case "$ct_count" in ''|*[!0-9]*) ct_count=0 ;; esac
	case "$ct_max" in ''|*[!0-9]*) ct_max=0 ;; esac
	if [ "$ct_max" -gt 0 ]; then
		ct_pct=$((ct_count * 100 / ct_max))
		if [ "$ct_pct" -ge 85 ]; then
			add_check "Tabela NAT (Conntrack)" "WARN" "Saturacao alta: ${ct_count}/${ct_max} conexoes ativas (${ct_pct}% do limite)."
		else
			add_check "Tabela NAT (Conntrack)" "OK" "${ct_count} conexoes ativas de ${ct_max} max (${ct_pct}% de ocupacao)."
		fi
	fi

	# 15. Governanca de Interrupcoes de CPU (IRQ Balance & Packet Steering vs Silicio Nativo)
	dist_target="$(grep 'DISTRIB_TARGET' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo '')"
	[ -n "$dist_target" ] || dist_target="$(ubus call system board 2>/dev/null | grep -o '"target":"[^"]*"' | cut -d'"' -f4 || echo '')"
	has_native_hw_queues=false
	if ark_has_native_hw_queues; then
		has_native_hw_queues=true
	fi
	cpu_cores_chk="$(ark_cpu_cores)"

	# Synchronize OpenWrt packet_steering with user SQM preference (enabled by default on multi-core)
	if [ -z "${ARK_ROOT}" ] && [ "$cpu_cores_chk" -gt 1 ]; then
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
		local cur_ps="$($uci_cmd get network.globals.packet_steering 2>/dev/null || echo '0')"
		local exp_ps="1"
		local ps_svc_drift=0
		local _ht_udis="$($uci_cmd get equipe_dashboard.hardware_tune.user_disabled 2>/dev/null || echo 0)"
		local _ht_en="$($uci_cmd get equipe_dashboard.hardware_tune.enabled 2>/dev/null || echo 1)"
		if [ -x /etc/init.d/ark-hardware-tune ] && [ "$_ht_udis" != "1" ] && [ "$_ht_en" = "1" ]; then
			# P1-5/SYS-21: Quando ark-hardware-tune ativo gerencia RPS manualmente, packet_steering=0 e o estado correto
			exp_ps="0"
			[ -L /etc/rc.d/S25packet_steering ] && ps_svc_drift=1
		elif [ -x /etc/init.d/packet_steering ] && [ ! -L /etc/rc.d/S25packet_steering ]; then
			ps_svc_drift=1
		fi
		if command -v ark_is_packet_steering_enabled >/dev/null 2>&1 && ark_is_packet_steering_enabled; then
			if [ "$cur_ps" != "$exp_ps" ] || [ "$ps_svc_drift" = "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					ark_sync_packet_steering
					fixes_applied=$((fixes_applied + 1))
					add_check "Packet Steering (RPS)" "FIXED" "Estado de packet_steering sincronizado com ark-hardware-tune (packet_steering=$exp_ps)."
				fi
			fi
		else
			if [ "$cur_ps" != "0" ] || [ -L /etc/rc.d/S25packet_steering ]; then
				if [ "$auto_fix" = 1 ]; then
					command -v ark_sync_packet_steering >/dev/null 2>&1 && ark_sync_packet_steering
					[ "$_ht_udis" != "1" ] && [ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune reload </dev/null >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Packet Steering (RPS)" "FIXED" "Packet Steering desativado conforme preferencia do usuario."
				fi
			fi
		fi
		# Ensure raw PPPoE physical/VLAN interfaces (wan, wan2+ and *_modem) have stray Link-Local IPv6 disabled
		local ppp_w raw_wan_dev raw_wan_parent modem_dirty=0
		for ppp_w in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
			[ "$($uci_cmd get "network.${ppp_w}.proto" 2>/dev/null)" = "pppoe" ] || continue
			raw_wan_dev="$($uci_cmd get "network.${ppp_w}.device" 2>/dev/null || $uci_cmd get "network.${ppp_w}.ifname" 2>/dev/null || echo '')"
			if [ -n "$raw_wan_dev" ] && [ "$auto_fix" = 1 ]; then
				[ -z "$root_prefix" ] && sysctl -q -w "net.ipv6.conf.${raw_wan_dev}.disable_ipv6=1" 2>/dev/null || true
				case "$raw_wan_dev" in
					*.*)
						raw_wan_parent="${raw_wan_dev%%.*}"
						[ -z "$root_prefix" ] && [ -n "$raw_wan_parent" ] && sysctl -q -w "net.ipv6.conf.${raw_wan_parent}.disable_ipv6=1" 2>/dev/null || true
						;;
				esac
				if [ -n "$($uci_cmd get "network.${ppp_w}_modem" 2>/dev/null)" ] && [ "$($uci_cmd get "network.${ppp_w}_modem.ipv6" 2>/dev/null)" != "0" ]; then
					$uci_cmd set "network.${ppp_w}_modem.ipv6=0"
					modem_dirty=1
				fi
			fi
		done
		[ "$modem_dirty" = "1" ] && $uci_cmd commit network 2>/dev/null || true
	fi

	irq_running=0
	if pidof irqbalance >/dev/null 2>&1 || { [ -x /etc/init.d/irqbalance ] && /etc/init.d/irqbalance enabled >/dev/null 2>&1; }; then
		irq_running=1
	fi

	if [ "$irq_running" = 1 ]; then
		if [ "$cpu_cores_chk" -le 1 ] || [ "$has_native_hw_queues" = true ]; then
			if [ "$auto_fix" = 1 ]; then
				[ -x /etc/init.d/irqbalance ] && /etc/init.d/irqbalance stop >/dev/null 2>&1 || true
				[ -x /etc/init.d/irqbalance ] && /etc/init.d/irqbalance disable >/dev/null 2>&1 || true
				$uci_cmd set irqbalance.irqbalance.enabled='0' 2>/dev/null || true
				$uci_cmd commit irqbalance 2>/dev/null || true
				killall -9 irqbalance >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				if [ "$has_native_hw_queues" = true ]; then
					add_check "Governanca de CPU (IRQ Balance)" "FIXED" "IRQ Balance desativado. Processador possui anéis de DMA nativos por hardware ($dist_target), eliminando jitter."
				else
					add_check "Governanca de CPU (IRQ Balance)" "FIXED" "IRQ Balance desativado em processador single-core (economiza memória e ciclos de CPU)."
				fi
			else
				if [ "$has_native_hw_queues" = true ]; then
					add_check "Governanca de CPU (IRQ Balance)" "WARN" "IRQ Balance ativo em SoC com anéis de hardware ($dist_target). Causa perda de afinidade e jitter desnecessário."
				else
					add_check "Governanca de CPU (IRQ Balance)" "WARN" "IRQ Balance ativo em processador de apenas 1 núcleo (inútil e consome recursos)."
				fi
			fi
		else
			add_check "Governanca de CPU (IRQ Balance)" "OK" "IRQ Balance ativo em hardware compatível (${cpu_cores_chk} núcleos)."
		fi
	else
		if [ "$has_native_hw_queues" = true ]; then
			add_check "Governanca de CPU (IRQ Balance)" "OK" "Processamento multicore nativo por hardware ($dist_target). Zero processos extras rodando."
		else
			add_check "Governanca de CPU (IRQ Balance)" "OK" "Distribuição de interrupções alinhada com a CPU (${cpu_cores_chk} núcleos)."
		fi
	fi

	# 16. Blindagem de Modo Ponto de Acesso (AP / HUB / Secundário)
	if ark_is_satellite_or_ap || ark_is_hub_mode; then
		ap_conflict_found=0
		ap_conflict_svcs=""
		if [ -n "$dnsmasq_pid" ] || { [ -x "${root_prefix}/etc/init.d/dnsmasq" ] && "${root_prefix}/etc/init.d/dnsmasq" enabled >/dev/null 2>&1; }; then
			ap_conflict_found=1; ap_conflict_svcs="${ap_conflict_svcs:+$ap_conflict_svcs, }dnsmasq"
		fi
		if pgrep -f 'equipe-traffic-history' >/dev/null 2>&1 || { [ -x "${root_prefix}/etc/init.d/equipe-traffic-history" ] && "${root_prefix}/etc/init.d/equipe-traffic-history" enabled >/dev/null 2>&1; }; then
			ap_conflict_found=1; ap_conflict_svcs="${ap_conflict_svcs:+$ap_conflict_svcs, }equipe-traffic-history"
		fi
		if pidof miniupnpd >/dev/null 2>&1 || { [ -x "${root_prefix}/etc/init.d/miniupnpd" ] && "${root_prefix}/etc/init.d/miniupnpd" enabled >/dev/null 2>&1; }; then
			ap_conflict_found=1; ap_conflict_svcs="${ap_conflict_svcs:+$ap_conflict_svcs, }miniupnpd"
		fi
		if pidof mwan3 >/dev/null 2>&1 || { [ -x "${root_prefix}/etc/init.d/mwan3" ] && "${root_prefix}/etc/init.d/mwan3" enabled >/dev/null 2>&1; }; then
			ap_conflict_found=1; ap_conflict_svcs="${ap_conflict_svcs:+$ap_conflict_svcs, }mwan3"
		fi
		if [ -x "${root_prefix}/etc/init.d/sqm" ] && "${root_prefix}/etc/init.d/sqm" enabled >/dev/null 2>&1; then
			ap_conflict_found=1; ap_conflict_svcs="${ap_conflict_svcs:+$ap_conflict_svcs, }sqm"
		fi
		if [ -x "${root_prefix}/etc/init.d/nlbwmon" ] && "${root_prefix}/etc/init.d/nlbwmon" enabled >/dev/null 2>&1; then
			ap_conflict_found=1; ap_conflict_svcs="${ap_conflict_svcs:+$ap_conflict_svcs, }nlbwmon"
		fi

		if [ "$ap_conflict_found" = 1 ]; then
			if [ "$auto_fix" = 1 ]; then
				local _ap_svc
				for _ap_svc in dnsmasq equipe-traffic-history miniupnpd mwan3 sqm nlbwmon; do
					if [ -x "${root_prefix}/etc/init.d/${_ap_svc}" ]; then
						"${root_prefix}/etc/init.d/${_ap_svc}" stop >/dev/null 2>&1 || true
						"${root_prefix}/etc/init.d/${_ap_svc}" disable >/dev/null 2>&1 || true
					fi
					rm -f "${root_prefix}/etc/rc.d"/S[0-9][0-9]"${_ap_svc}" 2>/dev/null || true
				done
				fixes_applied=$((fixes_applied + 1))
				add_check "Blindagem de Ponto de Acesso (AP)" "FIXED" "Serviços exclusivos de Gateway ($ap_conflict_svcs) desativados no Ponto de Acesso."
			else
				add_check "Blindagem de Ponto de Acesso (AP)" "WARN" "Serviços exclusivos de Gateway ($ap_conflict_svcs) ativos em Modo Ponto de Acesso."
			fi
		else
			add_check "Blindagem de Ponto de Acesso (AP)" "OK" "Ponto de Acesso (AP) operando em ponte transparente L2 sem daemons concorrentes."
		fi
	fi

	# 17. Auditoria de Travessia CGNAT / STUN no UPnP (quando UPnP ativo no modo Gateway)
	[ "$auto_fix" = 1 ] && command -v ark_sync_clat_p2p_routes >/dev/null 2>&1 && ark_sync_clat_p2p_routes >/dev/null 2>&1 || true
	if ! ark_is_satellite_or_ap && ! ark_is_hub_mode && [ -f "${ARK_ROOT}/etc/config/upnpd" -o -f /etc/config/upnpd ]; then
		local upnp_enabled="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get upnpd.config.enabled || echo 0)"
		if [ "$upnp_enabled" = "1" ]; then
			local cur_stun="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get upnpd.config.use_stun || echo 0)"
			local cur_host="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get upnpd.config.stun_host || echo '')"
			local stun_user_dis="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_dashboard.upnp.stun_user_disabled || echo 0)"
			local cur_ext="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get upnpd.config.external_iface || echo '')"
			local wan_p="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get network.wan.proto || echo '')"
			local wan1_dis_u="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get network.ark_ports.wan1_disabled || echo 0)"
			local need_ext_fix=0 need_stun_fix=0
			if [ "$wan1_dis_u" != "1" ] && [ -n "$wan_p" ] && [ "$wan_p" != "none" ] && [ "$wan_p" != "dhcpv6" ]; then
				[ -z "$cur_ext" -o "$cur_ext" = "ark_clat6" ] && need_ext_fix=1
			fi
			# WAN-08: respeitar opt-out explicito do usuario (stun_user_disabled=1 ou stun_host preenchido com use_stun=0),
			# mantendo auto-ativacao apenas em config stock nao configurada (use_stun=0 com stun_host vazio) ou host ausente com use_stun=1
			if [ "$cur_stun" = "1" ] && [ -z "$cur_host" ]; then
				need_stun_fix=1
			elif [ "$cur_stun" != "1" ] && [ "$stun_user_dis" != "1" ] && [ -z "$cur_host" ]; then
				need_stun_fix=1
			fi
			if [ "$need_stun_fix" = "1" ] || [ "$need_ext_fix" = "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					if [ "$need_stun_fix" = "1" ]; then
						uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set upnpd.config.use_stun='1'
						[ -z "$cur_host" ] && uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set upnpd.config.stun_host='stun.cloudflare.com'
						[ -n "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get upnpd.config.stun_port)" ] || uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set upnpd.config.stun_port='3478'
					fi
					[ "$need_ext_fix" = "1" ] && uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set upnpd.config.external_iface='wan'
					uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit upnpd
					[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/miniupnpd ] && /etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Travessia CGNAT UPnP (STUN)" "FIXED" "Configuracao UPnP (interface externa/STUN) saneada preservando preferencias do usuario."
				else
					add_check "Travessia CGNAT UPnP (STUN)" "WARN" "UPnP sem auxilio STUN configurado ou preso em tunel virtual."
				fi
			elif [ "$cur_stun" != "1" ]; then
				add_check "Travessia CGNAT UPnP (STUN)" "OK" "UPnP ativo com auxilio STUN desativado por escolha do usuario."
			else
				local _upnp_lease_f _upnp_now _has_valid_leases=0
				if [ -z "${ARK_ROOT:-}" ] && is_fw4 && pidof miniupnpd >/dev/null 2>&1; then
					_upnp_lease_f="$(uci -q get upnpd.config.upnp_lease_file 2>/dev/null || printf '/var/run/miniupnpd.leases')"
					[ -f "$_upnp_lease_f" ] || _upnp_lease_f="/var/run/miniupnpd.leases"
					if [ -s "$_upnp_lease_f" ]; then
						_upnp_now="$(date +%s 2>/dev/null || echo 0)"
						if awk -F: -v now="$_upnp_now" 'NF>=5 && ($5==0 || $5>now) {c++} END {exit !(c>0)}' "$_upnp_lease_f" 2>/dev/null; then
							_has_valid_leases=1
						fi
					fi
				fi
				local _upnp_dnat_missing=0 _upnp_wait=0
				if [ "$_has_valid_leases" = "1" ] && ! nft list chain inet fw4 upnp_prerouting 2>/dev/null | grep -q 'dnat'; then
					_upnp_dnat_missing=1
					while [ "$_upnp_wait" -lt 8 ] && { [ -d /tmp/ark_fw4_upnp_resync.lock ] || [ -d /tmp/ark_upnp_resync.lock ]; }; do
						sleep 1
						_upnp_wait=$((_upnp_wait + 1))
					done
					if [ "$_upnp_wait" -gt 0 ]; then
						sleep 1
						nft list chain inet fw4 upnp_prerouting 2>/dev/null | grep -q 'dnat' && _upnp_dnat_missing=0
					fi
				fi
				if [ "$_upnp_dnat_missing" = "1" ]; then
					if [ "$auto_fix" = 1 ]; then
						[ -x /etc/init.d/miniupnpd ] && /etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
						fixes_applied=$((fixes_applied + 1))
						add_check "Travessia CGNAT UPnP (STUN)" "FIXED" "Regras nftables do UPnP (upnp_prerouting) recriadas apos reload do fw4."
					else
						add_check "Travessia CGNAT UPnP (STUN)" "WARN" "Leases UPnP ativos em miniupnpd.leases sem regras dnat em upnp_prerouting (recarregue o miniupnpd)."
					fi
				else
					add_check "Travessia CGNAT UPnP (STUN)" "OK" "STUN Anycast ativo ($cur_host) garantindo mapeamento de portas em CGNAT e IP publico."
				fi
			fi
		fi
	fi

	# 17b. Auditoria de Topologia NAT & Full Cone (CGNAT / Double NAT / Conflito DMZ+UPnP / Flow Offloading)
	if ! ark_is_satellite_or_ap && command -v ark_nat_detect_capabilities >/dev/null 2>&1; then
		local _nat_caps _nk _nv
		local _nat_wan_ip="" _nat_wan_scope="none" _nat_fc_eng="none" _nat_fc_act=0
		local _nat_eim=0 _nat_upnp=0 _nat_dmz=0 _nat_dmz_upnp=0 _nat_offload_c=0
		_nat_caps="$(ark_nat_detect_capabilities)"
		while IFS='=' read -r _nk _nv; do
			case "$_nk" in
				WAN_IP) _nat_wan_ip="$_nv" ;;
				WAN_SCOPE) _nat_wan_scope="$_nv" ;;
				KERNEL_FC_ENGINE) _nat_fc_eng="$_nv" ;;
				KERNEL_FC_ACTIVE) _nat_fc_act="$_nv" ;;
				EIM_PERSISTENT_ACTIVE) _nat_eim="$_nv" ;;
				UPNP_ACTIVE) _nat_upnp="$_nv" ;;
				DMZ_ACTIVE) _nat_dmz="$_nv" ;;
				DMZ_UPNP_CONFLICT) _nat_dmz_upnp="$_nv" ;;
				OFFLOAD_CONFLICT) _nat_offload_c="$_nv" ;;
			esac
		done <<EOF
$_nat_caps
EOF
		local _einat_cfg=0 _einat_run=0
		if command -v ark_einat_configured >/dev/null 2>&1; then ark_einat_configured && _einat_cfg=1
		elif [ "$($uci_cmd get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ]; then _einat_cfg=1; fi
		if [ "$_einat_cfg" = "1" ]; then
			if command -v ark_einat_running >/dev/null 2>&1; then ark_einat_running && _einat_run=1
			elif [ -z "$root_prefix" ]; then pidof einat >/dev/null 2>&1 && _einat_run=1
			elif [ ! -x "${root_prefix}/bin/pidof" ] || pidof einat >/dev/null 2>&1; then _einat_run=1; fi
		fi
		if [ "$_einat_cfg" = "1" ] && [ "$_einat_run" = "0" ]; then
			if [ "$auto_fix" = 1 ]; then
				[ -x "${root_prefix}/etc/init.d/ark-einat" ] && "${root_prefix}/etc/init.d/ark-einat" restart >/dev/null 2>&1 || true
				if { command -v ark_einat_running >/dev/null 2>&1 && ark_einat_running; } || { [ -z "$root_prefix" ] && pidof einat >/dev/null 2>&1; }; then
					fixes_applied=$((fixes_applied + 1)); add_check "Topologia NAT & Full Cone" "FIXED" "Daemon einat-ebpf estava parado e foi reiniciado com sucesso."
				else
					rm -f "${root_prefix}/usr/share/nftables.d/chain-pre"/srcnat_*/10-ark-einat.nft "${root_prefix}/usr/share/nftables.d/chain-pre"/forward_*/10-ark-einat.nft 2>/dev/null || true
					[ -z "$root_prefix" ] && { ark_fw4_reload_preserving_upnp >/dev/null 2>&1 || /etc/init.d/firewall reload >/dev/null 2>&1 || true; }
					fixes_applied=$((fixes_applied + 1)); add_check "Topologia NAT & Full Cone" "FAIL" "Daemon einat-ebpf falhou ao reiniciar; drop-ins NFT removidos para restaurar masquerade IPv4."
				fi
			else
				add_check "Topologia NAT & Full Cone" "FAIL" "Full Cone einat-ebpf configurado (einat_enabled=1), mas daemon einat esta parado (risco de blackhole IPv4)."
			fi
		elif [ "$_nat_wan_scope" = "cgnat" ]; then
			add_check "Topologia NAT & Full Cone" "WARN" "WAN sob CGNAT ($_nat_wan_ip em 100.64.0.0/10): operadora impede NAT Aberto / Full Cone de entrada; solicite IPv4 publico ou priorize IPv6."
		elif [ "$_nat_wan_scope" = "private" ]; then
			add_check "Topologia NAT & Full Cone" "WARN" "Double NAT detectado (WAN privada $_nat_wan_ip): coloque a ONT/modem em modo Bridge ou configure DMZ na ONT."
		elif [ "$_nat_offload_c" = "1" ]; then
			add_check "Topologia NAT & Full Cone" "WARN" "Full Cone ativo ($_nat_fc_eng) com Flow Offloading habilitado: fast-path pode contornar o mapeamento fullcone."
		elif [ "$_nat_dmz_upnp" = "1" ]; then
			add_check "Topologia NAT & Full Cone" "WARN" "DMZ e UPnP ativos simultaneamente: multiplos consoles podem disputar portas (ex.: UDP 3074). Prefira UPnP + IGDv1 sem DMZ."
		elif [ "$_nat_fc_act" = "1" ]; then
			if [ "$_nat_fc_eng" = "einat_ebpf" ] && command -v ark_einat_sfo_compatible >/dev/null 2>&1 && ark_einat_sfo_compatible; then
				add_check "Topologia NAT & Full Cone" "OK" "Full Cone NAT1 ativo via einat-ebpf ($(ark_einat_mode 2>/dev/null || echo hybrid)) coexistindo com SFO pos-IFB e SQM/CAKE."
			else
				add_check "Topologia NAT & Full Cone" "OK" "Full Cone NAT1 ativo no kernel via $_nat_fc_eng."
			fi
		elif [ "$_nat_upnp" = "1" ] || [ "$_nat_dmz" = "1" ]; then
			add_check "Topologia NAT & Full Cone" "OK" "NAT Aberto ativo via $([ "$_nat_dmz" = "1" ] && printf 'DMZ' || printf 'UPnP/PCP')$([ "$_nat_eim" = "1" ] && printf ' + Cone EIM (masquerade persistent)')."
		elif [ "$_nat_eim" = "1" ]; then
			add_check "Topologia NAT & Full Cone" "OK" "Cone NAT estavel (EIM masquerade persistent) ativo em nftables."
		else
			add_check "Topologia NAT & Full Cone" "OK" "Motor NAT padrao operacional sem bloqueios detectados."
		fi
	fi

	# 26. Higiene Pós-Upgrade e Integridade de Pacotes (OpenWrt apk/opkg)
	local _drift_info=""
	if ark_check_post_upgrade_drift _drift_info; then
		add_check "Higiene Pós-Upgrade e Pacotes" "OK" "Políticas de serviços preservadas, integridade LuCI mantida e zero resíduos pós-upgrade."
	else
		if [ "$auto_fix" = 1 ]; then
			ark_post_upgrade_hygiene "fix" >/dev/null 2>&1 || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Higiene Pós-Upgrade e Pacotes" "FIXED" "Políticas de serviços, Circuit Breaker e controladores LuCI restabelecidos sem resíduos de pacotes."
		else
			add_check "Higiene Pós-Upgrade e Pacotes" "WARN" "Divergência pós-upgrade detectada (${_drift_info}). Execute com --fix ou reinicie o roteador para auto-reparo."
		fi
	fi

	if ! ark_is_satellite_or_ap && command -v ark_has_doh_proxy >/dev/null 2>&1 && ark_has_doh_proxy; then
		local _doh_pref="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.dns_doh_enabled || echo 0)"
		local _cloud_cfg="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_cloud || echo 0)"
		local _agh_cfg_ab="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_enabled || echo 0)"
		local _agh_cfg_en="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_enabled || echo 0)"
		local _agh_active=0
		{ [ "$_agh_cfg_ab" = "1" ] && [ "$_agh_cfg_en" = "1" ]; } && _agh_active=1
		[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/adguardhome ] && pgrep -f AdGuardHome >/dev/null 2>&1 && _agh_active=1
		local _cloud_active=0
		[ -n "$_cloud_cfg" ] && [ "$_cloud_cfg" != "0" ] && [ "$_cloud_cfg" != "off" ] && _cloud_active=1
		_sqm_active=0
		if [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; then
			if uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
				_sqm_active=1
			fi
		fi

		if [ "$_sqm_active" = "1" ]; then
			if [ "$_cloud_active" = "1" ] || [ "$_agh_active" = "1" ]; then
				add_check "Latência DNS Gaming" "OK" "AdBlock Cloud ou AdGuard Home ativo: política DNS filtrada preservada em harmonia com QoS."
			else
				_doh_running=0
				[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/https-dns-proxy ] && pgrep -f https-dns-proxy >/dev/null 2>&1 && _doh_running=1
				_doh_match=0
				if [ "$_doh_pref" = "1" ] || [ "$_doh_running" = "1" ]; then
					_doh_match=1
				elif uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '5053'; then
					_doh_match=1
				fi

				if [ "$_doh_match" = "1" ]; then
					# L4-P0-78: NUNCA rebaixar Dual-DoH criptografado para UDP 53 plaintext nem apagar entradas split-horizon /dominio/ip em --fix
					add_check "Latência DNS Gaming vs Dual-DoH" "WARN" "QoS ativo com Dual-DoH: privacidade DNS criptografada preservada (sem downgrade automatico para UDP 53). Se priorizar menor latencia em jogos, alterne no card DNS."
				else
					add_check "Latência DNS Gaming" "OK" "Anycast UDP 53 direto ativo (< 5 ms) em harmonia com motor QoS."
				fi
			fi
		fi
		if { [ "$_doh_pref" = "1" ] || { [ "$_cloud_active" = "1" ] && uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '127\.0\.0\.1#5053'; }; } && [ "$_agh_active" = "0" ]; then
			local _cur_dnsmasq_srv="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.@dnsmasq[0].server 2>/dev/null || echo '')"
			if ! printf '%s' "$_cur_dnsmasq_srv" | grep -q '127\.0\.0\.1#5053'; then
				if [ "$auto_fix" = 1 ]; then
					local _cloud_en="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_cloud || echo 0)"
					local _cloud_prov="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_cloud_provider || echo '')"
					[ -n "$_cloud_prov" ] || _cloud_prov="$_cloud_en"
					[ "$_cloud_prov" = "1" ] && _cloud_prov="adguard_dns"
					local _turbo_srvs="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.dns_servers || echo '1.1.1.1 8.8.8.8')"
					# L4-P0-78: preservar encaminhadores split-horizon /dominio/ip antes de recriar dhcp.@dnsmasq[0].server
					local _doh_dom_srvs="" _doh_s
					set -f
					for _doh_s in $_cur_dnsmasq_srv; do
						case "$_doh_s" in
							/*) _doh_dom_srvs="${_doh_dom_srvs:+$_doh_dom_srvs }$_doh_s" ;;
						esac
					done
					set +f
					uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete dhcp.@dnsmasq[0].server 2>/dev/null || true
					if [ -n "$_cloud_en" ] && [ "$_cloud_en" != "0" ] && [ "$_cloud_en" != "off" ]; then
						ark_sync_doh_proxy "cloud" "$_cloud_prov" "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_parental || echo 0)" "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.nextdns_id || echo '')" >/dev/null 2>&1 || true
					else
						ark_sync_doh_proxy "turbo" "$_turbo_srvs" >/dev/null 2>&1 || true
					fi
					if [ -n "$_doh_dom_srvs" ]; then
						set -f
						for _doh_s in $_doh_dom_srvs; do
							uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} add_list "dhcp.@dnsmasq[0].server=$_doh_s"
						done
						set +f
					fi
					uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set dhcp.@dnsmasq[0].allservers='1'
					uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit dhcp 2>/dev/null || true
					[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Transporte Criptografado Dual-DoH" "FIXED" "Vinculo Dual-DoH (127.0.0.1#5053 e #5054) restaurado no dnsmasq."
				else
					add_check "Transporte Criptografado Dual-DoH" "WARN" "Dual-DoH habilitado, porem dnsmasq nao estava apontando para 127.0.0.1#5053/#5054."
				fi
			else
				if [ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/https-dns-proxy ] && ! pgrep -f https-dns-proxy >/dev/null 2>&1; then
					if [ "$auto_fix" = 1 ]; then
						/etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
						fixes_applied=$((fixes_applied + 1))
						add_check "Transporte Criptografado Dual-DoH" "FIXED" "Processo https-dns-proxy estava inativo e foi reiniciado com sucesso."
					else
						add_check "Transporte Criptografado Dual-DoH" "WARN" "Dual-DoH habilitado, porem o daemon https-dns-proxy nao esta em execucao."
					fi
				elif ! _ark_dns_probe_local_port 5053 && ! _ark_dns_probe_local_port 5054; then
					if [ "$auto_fix" = 1 ]; then
						[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/https-dns-proxy ] && /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
						fixes_applied=$((fixes_applied + 1))
						add_check "Transporte Criptografado Dual-DoH" "FIXED" "Proxy Dual-DoH (5053/5054) nao respondia resolucao real e foi reiniciado."
					else
						add_check "Transporte Criptografado Dual-DoH" "WARN" "Processo https-dns-proxy ativo, porem portas 5053/5054 falharam no teste de resolucao real."
					fi
				else
					add_check "Transporte Criptografado Dual-DoH" "OK" "Tunel TLS 1.3 Dual-DoH (127.0.0.1:5053 e :5054) ativo e resolvendo consultas."
				fi
			fi
		fi
	fi

	# 26b. Auditoria de Saude Real do AdGuard Home Local & Cache Duplicado no dnsmasq
	if ! ark_is_satellite_or_ap && [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
		local _agh_srv _agh_dm_cache
		_agh_srv="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.@dnsmasq[0].server 2>/dev/null || echo '')"
		if printf '%s' "$_agh_srv" | grep -q '127\.0\.0\.1#5335'; then
			if ! _ark_dns_probe_local_port 5335; then
				if [ "$auto_fix" = 1 ]; then
					[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Resolucao Real AdGuard Home" "FIXED" "AdGuard Home (127.0.0.1:5335) falhou na sonda DNS real e foi reiniciado."
				else
					add_check "Resolucao Real AdGuard Home" "WARN" "AdGuard Home configurado na porta 5335, porem nao respondeu a sonda DNS real."
				fi
			fi
			_agh_dm_cache="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get dhcp.@dnsmasq[0].cachesize || echo 150)"
			if [ "$_agh_dm_cache" != "0" ]; then
				if [ "$auto_fix" = 1 ]; then
					case "$_agh_dm_cache" in
						''|0|*[!0-9]*) ;;
						*)
							if [ -z "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.saved_dns_cachesize || true)" ]; then
								uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set "equipe_perf.settings.saved_dns_cachesize=$_agh_dm_cache"
								uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit equipe_perf 2>/dev/null || true
							fi
							;;
					esac
					uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set dhcp.@dnsmasq[0].cachesize='0'
					[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/system_hardware_leds.sh" ] && ! command -v ark_dnsmasq_sync_stale_cache >/dev/null 2>&1 && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/system_hardware_leds.sh" 2>/dev/null || true
					command -v ark_dnsmasq_sync_stale_cache >/dev/null 2>&1 && UCI_CONFIG_DIR="${UCI_CONFIG_DIR:-${ARK_ROOT:+$ARK_ROOT/etc/config}}" ark_dnsmasq_sync_stale_cache 0 >/dev/null 2>&1 || true
					uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit dhcp 2>/dev/null || true
					[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Deduplicacao de Cache DNS" "FIXED" "Cache duplicado do dnsmasq (cachesize=$_agh_dm_cache) zerado para liberar prefetch otimista do AdGuard Home."
				else
					add_check "Deduplicacao de Cache DNS" "WARN" "dnsmasq esta com cachesize=$_agh_dm_cache na frente do AdGuard Home (reduz eficacia do cache otimista)."
				fi
			fi
			local _agh_y _agh_u _agh_g
			_agh_y="$(ark_adguard_config_path 2>/dev/null || printf '%s' "${ARK_ROOT:-}/etc/adguardhome/adguardhome.yaml")"
			if [ -f "$_agh_y" ] && awk '/^querylog:/{in_q=1;next} /^[^[:space:]]/{in_q=0} in_q && /^[[:space:]]*file_enabled:[[:space:]]*true/{found=1} END{exit !found}' "$_agh_y" 2>/dev/null; then
				if [ "$auto_fix" = 1 ]; then
					_agh_u="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get adguardhome.config.user || echo 'adguardhome')"
					_agh_g="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get adguardhome.config.group || echo 'adguardhome')"
					( umask 077; awk '/^querylog:/{in_q=1} /^[^[:space:]]/ && !/^querylog:/{in_q=0} in_q && /^[[:space:]]*file_enabled:[[:space:]]*true/{sub(/true/, "false")} {print}' "$_agh_y" > "${_agh_y}.tmp" && mv -f "${_agh_y}.tmp" "$_agh_y" && chmod 600 "$_agh_y" ) 2>/dev/null || true
					[ -z "${ARK_ROOT}" ] && chown "${_agh_u}:${_agh_g}" "$_agh_y" 2>/dev/null || true
					[ -z "${ARK_ROOT}" ] && [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					add_check "Protecao Flash QueryLog AdGuard" "FIXED" "querylog.file_enabled ajustado para false (mantem logs em RAM sem desgaste de flash)."
				else
					add_check "Protecao Flash QueryLog AdGuard" "WARN" "AdGuard Home esta gravando querylog em disco (file_enabled: true); ative modo somente RAM para proteger a flash."
				fi
			fi
		fi
	fi

	# 26c. Auditoria de Arquitetura & Roteamento DNS (Ordem LAN IPv4/IPv6, noresolv e Rajada All-Servers)
	if ! ark_is_satellite_or_ap; then
		local _d_lan_ip _d_fb _d_blocker=0 _d_opt6="" _d_opt _d_first_v4 _d_ext_v4=0 _d_tok
		local _d_v6_mode _d_ula="" _d_ula_pfx _d_v6_list _d_first_v6 _d_ext_v6=0
		local _d_srvs _d_ext_srvs="" _d_dom_srvs="" _d_ext_cnt=0 _d_noresolv _d_alls
		local _d_prov _d_seen_provs="" _d_dup_prov=0 _d_p1="" _d_p2="" _d_p1_prov="" _d_p1_fam="" _d_fam _d_s _d_clean_s
		local _d_dhcp_dirty=0 _d_reload_dm=0 _d_reload_od=0

		_d_lan_ip="$($uci_cmd get network.lan.ipaddr 2>/dev/null || echo '192.168.73.1')"
		_d_fb="$($uci_cmd get equipe_perf.settings.dns_dhcp_fallback 2>/dev/null || echo '0')"
		case "$_d_fb" in 1|true) _d_fb=1 ;; *) _d_fb=0 ;; esac
		if [ "$($uci_cmd get equipe_perf.settings.adblock_enabled 2>/dev/null || echo 0)" = "1" ] || [ "$($uci_cmd get equipe_perf.settings.adguard_enabled 2>/dev/null || echo 0)" = "1" ]; then
			_d_blocker=1
		fi

		# 26c.1 Ordem DNS LAN IPv4 (DHCP Option 6): roteador deve vir em 1o; externos so entram como fallback explicito
		for _d_opt in $($uci_cmd get dhcp.lan.dhcp_option 2>/dev/null || true); do
			case "$_d_opt" in
				6,*) _d_opt6="${_d_opt#6,}" ;;
			esac
		done
		if [ -n "$_d_opt6" ]; then
			_d_first_v4="${_d_opt6%%,*}"
			for _d_tok in $(printf '%s' "$_d_opt6" | tr ',' ' '); do
				[ -n "$_d_tok" ] && [ "$_d_tok" != "$_d_lan_ip" ] && _d_ext_v4=1
			done
			if [ "$_d_first_v4" != "$_d_lan_ip" ] || { [ "$_d_ext_v4" = "1" ] && { [ "$_d_fb" = "0" ] || [ "$_d_blocker" = "1" ]; }; }; then
				if [ "$auto_fix" = 1 ]; then
					if command -v apply_lan_dhcp_dns >/dev/null 2>&1; then
						if [ "$_d_fb" = "1" ] && [ "$_d_blocker" = "0" ]; then
							apply_lan_dhcp_dns "$_d_lan_ip 1.1.1.1"
						else
							apply_lan_dhcp_dns "$_d_lan_ip"
						fi
						_d_dhcp_dirty=1
						_d_reload_dm=1
						fixes_applied=$((fixes_applied + 1))
						add_check "Roteamento DNS LAN (IPv4)" "FIXED" "DHCP Option 6 corrigido para priorizar o roteador ($_d_lan_ip) em 1o lugar (evitando bypass do cache RAM e DNS Turbo)."
					fi
				else
					add_check "Roteamento DNS LAN (IPv4)" "WARN" "DHCP Option 6 (6,$_d_opt6) envia DNS externo antes ou fora do roteador ($_d_lan_ip), pulando o cache RAM e All-Servers."
				fi
			else
				add_check "Roteamento DNS LAN (IPv4)" "OK" "DHCP Option 6 prioriza o roteador ($_d_lan_ip) em 1o lugar na LAN."
			fi
		fi

		# 26c.2 Ordem DNS LAN IPv6 (RDNSS/DHCPv6): ULA do roteador em 1o lugar em modos nao-ipv6_only
		_d_v6_mode="$($uci_cmd get equipe_dashboard.ipv6.mode 2>/dev/null || echo 'dual_stack')"
		if [ "$_d_v6_mode" != "ipv4_only" ] && [ "$_d_v6_mode" != "ipv6_only" ]; then
			if [ -z "$root_prefix" ]; then
				_d_ula="$(ip -6 addr show dev br-lan scope global 2>/dev/null | awk '/inet6 fd[0-9a-fA-F]{2}:/ {sub(/\/.*/, "", $2); print $2; exit}' || true)"
			fi
			if [ -z "$_d_ula" ]; then
				_d_ula_pfx="$($uci_cmd get network.globals.ula_prefix 2>/dev/null || true)"
				case "$_d_ula_pfx" in fd*::/*|FD*::/*) _d_ula="${_d_ula_pfx%%/*}1" ;; esac
			fi
			_d_v6_list="$($uci_cmd get dhcp.lan.dns 2>/dev/null || true)"
			if [ -n "$_d_ula" ] && [ -n "$_d_v6_list" ]; then
				_d_first_v6="$(printf '%s' "$_d_v6_list" | awk '{print $1}')"
				for _d_tok in $_d_v6_list; do
					[ "$_d_tok" != "$_d_ula" ] && _d_ext_v6=1
				done
				if [ "$_d_first_v6" != "$_d_ula" ] || { [ "$_d_ext_v6" = "1" ] && { [ "$_d_fb" = "0" ] || [ "$_d_blocker" = "1" ]; }; }; then
					if [ "$auto_fix" = 1 ]; then
						if ! command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1; then
							[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network_ipv6_mwan.sh"
						fi
						command -v ark_sync_lan_ipv6_dns >/dev/null 2>&1 && ark_sync_lan_ipv6_dns no_restart || true
						_d_reload_od=1
						fixes_applied=$((fixes_applied + 1))
						add_check "Roteamento DNS LAN (IPv6)" "FIXED" "dhcp.lan.dns alinhado para anunciar o ULA do roteador ($_d_ula) em 1o lugar na LAN."
					else
						add_check "Roteamento DNS LAN (IPv6)" "WARN" "dhcp.lan.dns ($_d_v6_list) anuncia DNS IPv6 externo antes do roteador ($_d_ula), pulando cache RAM, All-Servers e regras locais."
					fi
				else
					add_check "Roteamento DNS LAN (IPv6)" "OK" "RDNSS/DHCPv6 prioriza o roteador ($_d_ula) em 1o lugar na LAN."
				fi
			fi
		fi

		# 26c.3 Isolamento noresolv=1 e Eficiencia All-Servers (evitar vazamento resolv.conf.auto e rajada >2 servidores/duplicados)
		_d_srvs="$($uci_cmd get dhcp.@dnsmasq[0].server 2>/dev/null || true)"
		local _d_loc_srvs="" _d_sfx=""
		set -f
		for _d_s in $_d_srvs; do
			case "$_d_s" in
				/*) _d_dom_srvs="${_d_dom_srvs:+$_d_dom_srvs }$_d_s"; continue ;;
				127.*|::1*) _d_loc_srvs="${_d_loc_srvs:+$_d_loc_srvs }$_d_s"; continue ;;
				0.0.0.0*) continue ;;
			esac
			_d_sfx=""
			case "$_d_s" in
				*#*)
					_d_sfx="#${_d_s##*#}"
					case "${_d_sfx#\#}" in ''|*[!0-9]*) continue ;; esac
					_d_clean_s="${_d_s%#*}"
					;;
				*) _d_clean_s="$_d_s" ;;
			esac
			if valid_ip "$_d_clean_s"; then
				_d_ext_srvs="${_d_ext_srvs:+$_d_ext_srvs }${_d_clean_s}${_d_sfx}"
				_d_ext_cnt=$((_d_ext_cnt + 1))
				case "$_d_clean_s" in
					1.1.1.*|1.0.0.*|2606:4700:*) _d_prov="cloudflare" ;;
					8.8.8.8|8.8.4.4|2001:4860:4860:*) _d_prov="google" ;;
					9.9.9.9|149.112.112.*|2620:fe:*) _d_prov="quad9" ;;
					94.140.14.*|94.140.15.*|2a10:50c0:*) _d_prov="adguard" ;;
					208.67.222.*|208.67.220.*|2620:119:*) _d_prov="opendns" ;;
					76.76.2.*|76.76.10.*|2606:1a40:*) _d_prov="controld" ;;
					*) _d_prov="$_d_clean_s" ;;
				esac
				case " $_d_seen_provs " in
					*" $_d_prov "*) _d_dup_prov=1 ;;
					*) _d_seen_provs="${_d_seen_provs:+$_d_seen_provs }$_d_prov" ;;
				esac
			fi
		done
		set +f

		if [ "$_d_ext_cnt" -gt 0 ]; then
			_d_noresolv="$($uci_cmd get dhcp.@dnsmasq[0].noresolv 2>/dev/null || echo '0')"
			if [ "$_d_noresolv" != "1" ]; then
				if [ "$auto_fix" = 1 ]; then
					$uci_cmd set dhcp.@dnsmasq[0].noresolv='1'
					_d_dhcp_dirty=1
					_d_reload_dm=1
					fixes_applied=$((fixes_applied + 1))
					add_check "Isolamento Upstream DNS (noresolv)" "FIXED" "noresolv=1 ativado para impedir mistura/duplicacao do resolv.conf.auto da operadora com os servidores DNS explicitos."
				else
					add_check "Isolamento Upstream DNS (noresolv)" "WARN" "Servidores DNS explicitos configurados com noresolv=0: o dnsmasq mistura e duplica consultas com o DNS da WAN (resolv.conf.auto)."
				fi
			else
				add_check "Isolamento Upstream DNS (noresolv)" "OK" "noresolv=1 ativo: somente os servidores DNS configurados sao consultados."
			fi

			_d_alls="$($uci_cmd get dhcp.@dnsmasq[0].allservers 2>/dev/null || echo '0')"
			if [ "$_d_alls" = "1" ] && { [ "$_d_ext_cnt" -gt 2 ] || [ "$_d_dup_prov" = "1" ]; }; then
				if [ "$auto_fix" = 1 ]; then
					# Seleciona ate 2 provedores distintos, priorizando par cruzado (1 IPv4 + 1 IPv6) quando disponivel
					for _d_s in $_d_ext_srvs; do
						_d_clean_s="${_d_s%%#*}"
						case "$_d_clean_s" in
							1.1.1.*|1.0.0.*|2606:4700:*) _d_prov="cloudflare" ;;
							8.8.8.8|8.8.4.4|2001:4860:4860:*) _d_prov="google" ;;
							9.9.9.9|149.112.112.*|2620:fe:*) _d_prov="quad9" ;;
							94.140.14.*|94.140.15.*|2a10:50c0:*) _d_prov="adguard" ;;
							208.67.222.*|208.67.220.*|2620:119:*) _d_prov="opendns" ;;
							76.76.2.*|76.76.10.*|2606:1a40:*) _d_prov="controld" ;;
							*) _d_prov="$_d_clean_s" ;;
						esac
						case "$_d_clean_s" in *:*) _d_fam="v6" ;; *) _d_fam="v4" ;; esac
						if [ -z "$_d_p1" ]; then
							_d_p1="$_d_s"; _d_p1_prov="$_d_prov"; _d_p1_fam="$_d_fam"
						elif [ "$_d_prov" != "$_d_p1_prov" ]; then
							if [ -z "$_d_p2" ] || [ "$_d_fam" != "$_d_p1_fam" ]; then
								_d_p2="$_d_s"
								[ "$_d_fam" != "$_d_p1_fam" ] && break
							fi
						fi
					done
					[ -n "$_d_p1" ] || _d_p1="1.1.1.1"
					$uci_cmd delete dhcp.@dnsmasq[0].server 2>/dev/null || true
					set -f
					for _d_s in $_d_loc_srvs; do
						$uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_s"
					done
					$uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_p1"
					[ -n "$_d_p2" ] && $uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_p2"
					for _d_s in $_d_dom_srvs; do
						$uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_s"
					done
					set +f
					$uci_cmd set equipe_perf.settings=performance
					$uci_cmd set "equipe_perf.settings.dns_servers=${_d_p1}${_d_p2:+ $_d_p2}"
					$uci_cmd commit equipe_perf 2>/dev/null || true
					_d_dhcp_dirty=1
					_d_reload_dm=1
					fixes_applied=$((fixes_applied + 1))
					add_check "Eficiência DNS All-Servers" "FIXED" "Lista DNS reduzida de $_d_ext_cnt servidores para 2 provedores distintos (${_d_p1}${_d_p2:+ + $_d_p2}), eliminando rajadas duplicadas."
				else
					add_check "Eficiência DNS All-Servers" "WARN" "All-Servers ativo com $_d_ext_cnt servidores (ou provedor duplicado): gera rajadas redundantes por consulta. Recomendado 2 provedores distintos."
				fi
			elif [ "$_d_alls" = "1" ]; then
				add_check "Eficiência DNS All-Servers" "OK" "All-Servers otimizado com $_d_ext_cnt provedor(es) distinto(s) sem rajada duplicada."
			fi
		fi

		if [ "$_d_dhcp_dirty" = "1" ]; then
			$uci_cmd commit dhcp 2>/dev/null || true
		fi
		[ "$_d_reload_dm" = "1" ] && [ -z "$root_prefix" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
		[ "$_d_reload_od" = "1" ] && [ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
	fi

	# 27. Auditoria do Transporte TCP do Host & Anti-Bufferbloat
	local cur_tcp_cc="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo 'cubic')"
	local cur_notsent="$(sysctl -n net.ipv4.tcp_notsent_lowat 2>/dev/null || echo '0')"
	local cur_tfo="$(sysctl -n net.ipv4.tcp_fastopen 2>/dev/null || echo '0')"
	if [ "$cur_notsent" = "16384" ] || [ "$cur_tcp_cc" = "bbr" ]; then
		add_check "Transporte TCP & Low-Bufferbloat" "OK" "Transporte TCP otimizado (Algoritmo: ${cur_tcp_cc}, Low-Bufferbloat: ${cur_notsent} B, TFO: ${cur_tfo})."
	else
		add_check "Transporte TCP & Low-Bufferbloat" "OK" "Transporte TCP padrao do sistema operacional (Algoritmo: ${cur_tcp_cc})."
	fi

	local _overall_status="OK"
	if [ "$errors" -gt 0 ]; then
		_overall_status="FAIL"
	elif [ "$warnings" -gt 0 ]; then
		_overall_status="WARN"
	fi
	local _epoch_now="$(date +%s 2>/dev/null || echo 0)"
	local _date_now="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '')"
	local _state_json
	_state_json=$(printf '{"status":"%s","timestamp":%s,"date":"%s","errors":%s,"warnings":%s,"fixes_applied":%s,"checks":[%s]}' \
		"$_overall_status" "$_epoch_now" "$_date_now" "$errors" "$warnings" "$fixes_applied" "$checks")

	# Persistir estado em /tmp/ark-doctor-last.json de forma atômica
	local _state_file="${ARK_ROOT}/tmp/ark-doctor-last.json"
	[ -d "$(dirname "$_state_file")" ] || mkdir -p "$(dirname "$_state_file")" 2>/dev/null || true
	[ -w "$(dirname "$_state_file")" ] || _state_file="${ARK_LOCK_DIR:-${ARK_ROOT}/tmp}/ark-doctor-last.json"
	[ -d "$(dirname "$_state_file")" ] || mkdir -p "$(dirname "$_state_file")" 2>/dev/null || true
	printf '%s\n' "$_state_json" > "${_state_file}.$$.tmp" 2>/dev/null && mv "${_state_file}.$$.tmp" "$_state_file" 2>/dev/null || true

	# Registrar no log do sistema (/var/log/ark-doctor.log)
	local _log_file="${ARK_ROOT}/var/log/ark-doctor.log"
	[ -d "$(dirname "$_log_file")" ] || mkdir -p "$(dirname "$_log_file")" 2>/dev/null || true
	[ -w "$(dirname "$_log_file")" ] || _log_file="${ARK_LOCK_DIR:-${ARK_ROOT}/tmp}/ark-doctor.log"
	[ -d "$(dirname "$_log_file")" ] || mkdir -p "$(dirname "$_log_file")" 2>/dev/null || true
	{
		printf '[%s] Ark Doctor Audit: STATUS=%s (Erros=%s, Avisos=%s, Reparos=%s, AutoFix=%s)\n' \
			"$_date_now" "$_overall_status" "$errors" "$warnings" "$fixes_applied" "$auto_fix"
		if [ -n "$log_details" ]; then
			printf '%s' "$log_details"
		else
			printf '  [OK] Nenhum alerta nas verificacoes executadas; nao equivale a homologacao operacional.\n'
		fi
	} >> "$_log_file" 2>/dev/null || true

	# Rotação de log (limite 256KB)
	local _log_size="$(wc -c < "$_log_file" 2>/dev/null || echo 0)"
	if [ "$_log_size" -gt 256000 ]; then
		mv "$_log_file" "${_log_file}.old" 2>/dev/null || true
	fi

	if [ "$format" = "json" ]; then
		printf '%s\n' "$_state_json"
	else
		printf '============================================================\n'
		if [ "$errors" -eq 0 ] && [ "$warnings" -eq 0 ]; then
			printf '\033[1;32mSTATUS: NENHUM ALERTA NAS VERIFICACOES EXECUTADAS\033[0m\n'
		elif [ "$errors" -eq 0 ]; then
			printf '\033[1;33mSTATUS: SISTEMA OPERACIONAL (%s avisos informativos)\033[0m\n' "$warnings"
		else
			printf '\033[1;31mSTATUS: %s FALHA(S) ENCONTRADA(S) (%s avisos)\033[0m\n' "$errors" "$warnings"
			if [ "$auto_fix" = 0 ]; then
				printf 'Execute com --fix para reparar automaticamente: ark-doctor --fix\n'
			fi
		fi
		[ "$fixes_applied" -gt 0 ] && printf '\033[1;36mReparos aplicados com sucesso: %s\033[0m\n' "$fixes_applied"
		printf '============================================================\n'
	fi
}

doctor_get_status() {
	local _state_file="${ARK_ROOT}/tmp/ark-doctor-last.json"
	if [ ! -s "$_state_file" ] && [ -n "${ARK_LOCK_DIR:-}" ]; then
		_state_file="${ARK_LOCK_DIR}/ark-doctor-last.json"
	fi
	if [ -z "${ARK_ROOT:-}" ] && [ ! -s "$_state_file" ]; then
		_state_file="/tmp/ark-doctor-last.json"
	fi
	if [ -s "$_state_file" ]; then
		cat "$_state_file"
	else
		# L4-P0-72: serializar cold-start via ark-doctor.lockdir (retorna busy se ocupado)
		handle_doctor doctor-run
	fi
}

doctor_get_log() {
	local _log_file="${ARK_ROOT}/var/log/ark-doctor.log"
	if [ ! -f "$_log_file" ] && [ -n "${ARK_LOCK_DIR:-}" ]; then
		_log_file="${ARK_LOCK_DIR}/ark-doctor.log"
	fi
	if [ -z "${ARK_ROOT:-}" ] && [ ! -f "$_log_file" ]; then
		_log_file="/var/log/ark-doctor.log"
	fi
	if [ -f "$_log_file" ]; then
		tail -n 150 "$_log_file" 2>/dev/null | sed -e 's/\[[0-9;]*m//g' 2>/dev/null || cat "$_log_file" 2>/dev/null
	else
		echo "Nenhum registro de log do Ark Doctor gerado até o momento."
	fi
}

doctor_release_lock() {
	local my_pid owner_pid
	if command -v ark_current_pid >/dev/null 2>&1; then
		my_pid="$(ark_current_pid)"
	else
		my_pid="$$"
	fi
	owner_pid="$(cat "${_lock_path}/pid" 2>/dev/null)"
	[ "$owner_pid" = "$my_pid" ] || return 0
	rm -f "${_lock_path}/pid"
	rmdir "$_lock_path" 2>/dev/null || true
}

handle_doctor() {
	local _auto_fix=0 _format="text" _is_auto=0 _arg _doc_acquired_mut_lock=0 _my_pid=""

	case "$1" in
		doctor-status|status)
			doctor_get_status
			return 0
			;;
		doctor-log|log)
			doctor_get_log
			return 0
			;;
		doctor-run|run)
			_auto_fix=0
			_format="json"
			;;
		doctor-fix|fix-run)
			_auto_fix=1
			_format="json"
			;;
	esac

	for _arg in "$@"; do
		case "$_arg" in
			--fix|fix|fix=1) _auto_fix=1 ;;
			--json|format=json|json) _format="json" ;;
			--auto|auto) _is_auto=1 ;;
		esac
	done

	if [ "$_is_auto" = 1 ]; then
		# Eventos/cron observam. Nem --auto --fix autoriza reparos de rede.
		_auto_fix=0
		# Chave legada preservada: controla o agendamento de diagnóstico.
		local _enabled
		_enabled="$(_doc_uci get equipe_dashboard.doctor.auto_heal || echo 1)"
		[ "$_enabled" = "1" ] || return 0
	fi
	# O endpoint de leitura não pode virar mutação por argumento adicional.
	case "$1" in doctor-run|run) _auto_fix=0 ;; esac

	# L4-P0-72: invocacao direta de doctor.sh --fix deve adquirir ark_mutation.lock
	if [ "$_auto_fix" = 1 ]; then
		if command -v ark_mutation_lock_is_held >/dev/null 2>&1; then
			if ! ark_mutation_lock_is_held && command -v ark_acquire_mutation_lock >/dev/null 2>&1; then
				ark_acquire_mutation_lock "doctor-fix" || return 1
				_ark_has_mut_lock=1
				_doc_acquired_mut_lock=1
				export ARK_MUTATION_LOCK_HELD=1
				if command -v ark_current_pid >/dev/null 2>&1; then
					_my_pid="$(ark_current_pid)"
				else
					_my_pid="$$"
				fi
				ARK_MUTATION_LOCK_PID="$_my_pid"
				export ARK_MUTATION_LOCK_PID
			fi
		elif [ "${_ark_has_mut_lock:-0}" != "1" ] && command -v ark_acquire_mutation_lock >/dev/null 2>&1; then
			ark_acquire_mutation_lock "doctor-fix" || return 1
			_ark_has_mut_lock=1
			_doc_acquired_mut_lock=1
		fi
	fi

	# L4-P0-71: unificar diretorio de lock com equipe-dashboard-control (ark_doctor_lock_dir)
	local _lock_dir=""
	if command -v ark_doctor_lock_dir >/dev/null 2>&1; then
		_lock_dir="$(ark_doctor_lock_dir)"
	elif [ -n "${ARK_LOCK_DIR:-}" ]; then
		_lock_dir="$ARK_LOCK_DIR"
	elif [ -d "${ARK_ROOT}/var/lock" ]; then
		_lock_dir="${ARK_ROOT}/var/lock"
	else
		_lock_dir="${ARK_ROOT}/tmp"
	fi
	[ -d "$_lock_dir" ] || _lock_dir="${ARK_ROOT}/tmp"
	[ -d "$_lock_dir" ] || _lock_dir="/tmp"
	local _lock_path="${_lock_dir}/ark-doctor.lockdir"

	local _w=0
	while ! ark_try_lock_dir "$_lock_path"; do
		if [ "$_is_auto" = 1 ]; then
			[ "$_doc_acquired_mut_lock" = 1 ] && command -v ark_release_mutation_lock >/dev/null 2>&1 && ark_release_mutation_lock
			return 0
		fi
		if [ "$_w" -ge 8 ]; then
			[ "$_doc_acquired_mut_lock" = 1 ] && command -v ark_release_mutation_lock >/dev/null 2>&1 && ark_release_mutation_lock
			if [ "$_format" = json ]; then
				printf '%s\n' '{"status":"WARN","busy":true,"timestamp":0,"errors":0,"warnings":1,"fixes_applied":0,"checks":[{"name":"Auditoria em andamento","status":"WARN","message":"Aguarde a auditoria atual; nenhuma nova verificacao foi executada."}]}'
			else
				printf '%s\n' 'Auditoria ocupada; nenhuma nova verificacao foi executada.'
			fi
			return 0
		fi
		sleep 1
		_w=$((_w + 1))
	done
	trap 'doctor_release_lock; [ "${_ark_has_mut_lock:-0}" = 1 ] && command -v ark_release_mutation_lock >/dev/null 2>&1 && ark_release_mutation_lock' EXIT
	trap 'doctor_release_lock; [ "${_ark_has_mut_lock:-0}" = 1 ] && command -v ark_release_mutation_lock >/dev/null 2>&1 && ark_release_mutation_lock; exit 130' INT TERM HUP

	# Coalescer também eventos sequenciais; timestamp futuro nunca bloqueia.
	local _auto_stamp="${_lock_dir}/ark-doctor-auto.ts" _now _last
	if [ "$_is_auto" = 1 ]; then
		_now="$(date +%s)"
		_last="$(cat "$_auto_stamp" 2>/dev/null)"
		case "$_last" in ''|*[!0-9]*) _last=0 ;; esac
		if [ "$_last" -le "$_now" ] && [ $((_now - _last)) -lt 60 ]; then
			doctor_release_lock
			if [ "$_doc_acquired_mut_lock" = 1 ] && command -v ark_release_mutation_lock >/dev/null 2>&1; then
				ark_release_mutation_lock
			elif command -v ark_restore_mutation_trap >/dev/null 2>&1; then
				ark_restore_mutation_trap
			else
				trap - EXIT INT TERM HUP
			fi
			return 0
		fi
	fi

	if [ "$_is_auto" = 1 ]; then
		ark_doctor_audit "$_auto_fix" "$_format" >/dev/null 2>&1
		printf '%s\n' "$_now" > "$_auto_stamp"
	else
		ark_doctor_audit "$_auto_fix" "$_format"
	fi

	if [ "$_auto_fix" = 1 ]; then
		command -v ark_invalidate_caches >/dev/null 2>&1 && ark_invalidate_caches
		rm -f "${ARK_ROOT}/tmp/ark-hw-cache.ts" "${ARK_ROOT}/tmp/ark-hw-cache.json" \
		      "${ARK_ROOT}/tmp/ark-perf-cache.ts" "${ARK_ROOT}/tmp/ark-perf-cache.json" \
		      "${ARK_ROOT}/tmp/ark-hw-info-cache.ts" "${ARK_ROOT}/tmp/ark-perf-status-cache.ts" 2>/dev/null || true
	fi

	doctor_release_lock
	if [ "$_doc_acquired_mut_lock" = 1 ] && command -v ark_release_mutation_lock >/dev/null 2>&1; then
		ark_release_mutation_lock
	elif command -v ark_restore_mutation_trap >/dev/null 2>&1; then
		ark_restore_mutation_trap
	else
		trap - EXIT INT TERM HUP
	fi
}

# If executed directly as a script
if [ "$(basename "$0")" = "doctor.sh" ]; then
	handle_doctor "$@"
fi
