#!/bin/sh
# /usr/lib/ark/modules/doctor_adv.sh - ARK Doctor: auditorias avancadas (companheiro de doctor.sh)
# Firewall (politica de zonas), Wi-Fi (VAP duplicada, PMF/AKM, PSK-MISMATCH, beacon_rate),
# QoS ingress Best Effort, MTU WAN/RA, DHCPv6-PD, IRQ/RPS/NAPI, bridger, ark-rrmd e sysctl.
# Chamado DENTRO de ark_doctor_audit(): herda por escopo dinamico (ash) auto_fix, uci_cmd,
# root_prefix, fixes_applied, add_check, overlay_total_kb/overlay_free_kb, has_unified_wifi,
# unified_ssids, wifi_needs_reload e _hub_wifi_off. Zero mutacoes quando auto_fix != 1.

[ -z "${_ARK_DOCTOR_ADV_SH_LOADED:-}" ] || return 0
_ARK_DOCTOR_ADV_SH_LOADED=1

# Remove caracteres fora de um alfabeto seguro (logread/sysfs) e limita o tamanho.
_doc_adv_safe() {
	printf '%s' "$1" | tr -cd 'A-Za-z0-9_.:@=, -' | cut -c1-"${2:-96}"
}

# Ultimas linhas do syslog (ubox logread -l; fallback tail). Vazio quando logread ausente.
_doc_adv_logtail() {
	command -v logread >/dev/null 2>&1 || return 0
	logread -l 600 2>/dev/null || logread 2>/dev/null | tail -n 600
}

# Rotulo de banda de um wifi-device (mesma heuristica historica do doctor.sh).
_doc_adv_band_label() {
	local _b _h
	_b="$($uci_cmd get "wireless.$1.band" 2>/dev/null || echo '')"
	[ -n "$_b" ] || _b="$($uci_cmd get "wireless.$1.hwmode" 2>/dev/null || echo '')"
	_h="$($uci_cmd get "wireless.$1.htmode" 2>/dev/null || echo '')"
	case "$_b:$_h" in
		*6g*|3:*|*:HT320|*:EHT320) printf '6GHz' ;;
		*5g*|*11a*|*11bea*) printf '5GHz' ;;
		*2g*|*11g*|*11b*|*11n*) printf '2.4GHz' ;;
		*) printf '%s' "$1" ;;
	esac
}

# PMF efetivo: ieee80211w explicito ou default do hostapd.sh por criptografia.
_doc_adv_pmf() {
	local _w
	_w="$($uci_cmd get "wireless.$1.ieee80211w" 2>/dev/null || echo '')"
	case "$_w" in 0|1|2) printf '%s' "$_w"; return 0 ;; esac
	case "$2" in
		sae-mixed*|wpa3-mixed*) printf '1' ;;
		sae*|owe*|wpa3*) printf '2' ;;
		*) printf '0' ;;
	esac
}

# 1. Politica de zonas do firewall (wan/guest/defaults). wireguard/VPN ACCEPT e intencional.
_doc_adv_fw_zones() {
	local _di _df _i=0 _n _in _fw _wan_bad="" _guest_bad="" _def_bad="" _fixed="" _sv _zi _nw _live
	[ -f "${root_prefix}/etc/config/firewall" ] || return 0
	_di="$($uci_cmd get 'firewall.@defaults[0].input' 2>/dev/null || echo '')"
	_df="$($uci_cmd get 'firewall.@defaults[0].forward' 2>/dev/null || echo '')"
	[ "$_df" = "ACCEPT" ] && _def_bad="defaults.forward=ACCEPT"
	while [ "$_i" -lt 64 ]; do
		_n="$($uci_cmd get "firewall.@zone[$_i].name" 2>/dev/null || echo '')"
		[ -n "$_n" ] || [ -n "$($uci_cmd get "firewall.@zone[$_i]" 2>/dev/null || echo '')" ] || break
		_zi="$_i"; _i=$((_i + 1))
		# Zona sem interface ativa (ex.: wan vazia em AP com porta WAN na bridge) nao expoe nada
		_live=0
		[ -n "$($uci_cmd get "firewall.@zone[$_zi].device" 2>/dev/null || echo '')" ] && _live=1
		for _nw in $($uci_cmd get "firewall.@zone[$_zi].network" 2>/dev/null || echo ''); do
			case "$_nw" in ''|*[!a-zA-Z0-9_.-]*) continue ;; esac
			[ "$($uci_cmd get "network.$_nw.disabled" 2>/dev/null || echo 0)" = "1" ] && continue
			case "$($uci_cmd get "network.$_nw.proto" 2>/dev/null || echo '')" in ''|none) ;; *) _live=1 ;; esac
		done
		[ "$_live" = 1 ] || continue
		_n="$(_doc_adv_safe "$_n" 32)"
		_in="$($uci_cmd get "firewall.@zone[$_zi].input" 2>/dev/null || echo '')"
		_fw="$($uci_cmd get "firewall.@zone[$_zi].forward" 2>/dev/null || echo '')"
		# fw3/fw4: politica ausente na zona herda a politica de defaults
		[ -n "$_in" ] || _in="$_di"
		[ -n "$_fw" ] || _fw="$_df"
		case "$_n" in
			wan|wan[0-9]*|wwan|wwan[0-9]*)
				if [ "$_fw" = "ACCEPT" ] && [ "$auto_fix" = 1 ] && [ "$_n" = "wan" ] && \
				   ! ark_is_satellite_or_ap && ! ark_is_hub_mode; then
					_sv="$($uci_cmd get "firewall.@zone[$_zi].forward" 2>/dev/null || echo '')"
					[ -n "$($uci_cmd get equipe_dashboard.doctor 2>/dev/null || echo '')" ] || $uci_cmd set equipe_dashboard.doctor=doctor
					$uci_cmd set "equipe_dashboard.doctor.saved_fw_wan_forward=${_sv:-__unset__}"
					$uci_cmd commit equipe_dashboard 2>/dev/null || true
					[ -n "$($uci_cmd get equipe_dashboard.mesh.cluster_token 2>/dev/null || true)" ] && \
						chmod 600 "${root_prefix}/etc/config/equipe_dashboard" 2>/dev/null || true
					$uci_cmd set "firewall.@zone[$_zi].forward=REJECT"
					$uci_cmd commit firewall 2>/dev/null || true
					[ -z "$root_prefix" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
					fixes_applied=$((fixes_applied + 1))
					_fixed="forward ACCEPT->REJECT"
					_fw="REJECT"
				fi
				[ "$_in" = "ACCEPT" ] && _wan_bad="${_wan_bad} ${_n}.input=ACCEPT"
				[ "$_fw" = "ACCEPT" ] && _wan_bad="${_wan_bad} ${_n}.forward=ACCEPT"
				;;
			guest|guest[0-9]*)
				[ "$_in" = "ACCEPT" ] && _guest_bad="${_guest_bad} ${_n}.input=ACCEPT"
				[ "$_fw" = "ACCEPT" ] && _guest_bad="${_guest_bad} ${_n}.forward=ACCEPT"
				;;
		esac
	done
	if [ -n "$_wan_bad" ]; then
		add_check "Política de Zonas do Firewall" "FAIL" "Zona WAN exposta (${_wan_bad# }): a internet/rede upstream alcança o roteador (LuCI/SSH/DNS) e a LAN. Corrija com: uci set firewall.@zone[N].input='REJECT'; uci set firewall.@zone[N].forward='REJECT'; uci commit firewall; /etc/init.d/firewall reload (input nunca é alterado automaticamente: anti-lockout).${_fixed:+ Reparado: wan $_fixed.}"
	elif [ -n "$_fixed" ]; then
		add_check "Política de Zonas do Firewall" "FIXED" "Zona wan com forward=ACCEPT endurecida para REJECT (valor anterior salvo em equipe_dashboard.doctor.saved_fw_wan_forward)."
	elif [ -n "$_guest_bad" ] || [ -n "$_def_bad" ]; then
		add_check "Política de Zonas do Firewall" "WARN" "Política permissiva (${_guest_bad# }${_guest_bad:+ }${_def_bad}): convidados alcançam o roteador/LAN ou interfaces sem zona são encaminhadas livremente. Recomendado input/forward='REJECT' (mantendo regras DHCP/DNS da rede de convidados)."
	else
		add_check "Política de Zonas do Firewall" "OK" "Nenhuma zona WAN/Convidados ativa com política ACCEPT (input/forward restritivos); zonas VPN preservadas."
	fi
}

# 2a. Coerencia Wi-Fi por SSID: senha, criptografia, PMF/AKM e VAP duplicada no mesmo radio.
_doc_adv_wifi_crypto() {
	local _secs="$1" _split _s _o _ssid _done="" _cnt _mem _enc _key _dev _lbl _norm _pmf _akm
	local _fenc _fkey _fpmf _fakm _encm _keym _pmfm _sum _psum _sae _devs _dsecs _dpmf _dkey _dk _dp _dlbl _dd _ndev
	local _chk=0 _encx=0 _keyx=0 _pmfx=0 _tenc _fs _fd _fl
	_split="$($uci_cmd get equipe_dashboard.wifi.split_enc 2>/dev/null || echo 0)"
	_doc_adv_wifi_defect=0
	for _s in $_secs; do
		_ssid="$($uci_cmd get "wireless.$_s.ssid" 2>/dev/null || echo '')"
		[ -n "$_ssid" ] || continue
		case "|${_done}|" in *"|${_ssid}|"*) continue ;; esac
		_done="${_done}|${_ssid}"
		_cnt=0; _mem=""; _fenc=""; _fkey=""; _fpmf=""; _fakm="__none__"; _encm=0; _keym=0; _pmfm=0
		_sum=""; _psum=""; _sae=0; _devs=""; _ndev=0
		for _o in $_secs; do
			[ "$($uci_cmd get "wireless.$_o.ssid" 2>/dev/null || echo '')" = "$_ssid" ] || continue
			_cnt=$((_cnt + 1)); _mem="$_mem $_o"
			_enc="$($uci_cmd get "wireless.$_o.encryption" 2>/dev/null || echo 'none')"
			_key="$($uci_cmd get "wireless.$_o.key" 2>/dev/null || echo '')"
			_dev="$($uci_cmd get "wireless.$_o.device" 2>/dev/null || echo "$_o")"
			case "$_devs" in *"|${_dev}|"*) ;; *) _ndev=$((_ndev + 1)) ;; esac
			_devs="${_devs}|${_dev}|"
			case "$_enc" in *sae*) _sae=1 ;; esac
			_lbl="$(_doc_adv_band_label "$_dev")"
			_sum="${_sum} [${_lbl}: ${_enc}]"
			# Em 6GHz, WPA3 puro (sae) e compativel com sae-mixed em 2.4/5GHz
			_norm="$_enc"
			[ "$_lbl" = "6GHz" ] && [ "$_enc" = "sae" ] && _norm="sae-mixed"
			_pmf="$(_doc_adv_pmf "$_o" "$_enc")"
			_akm="$($uci_cmd get "wireless.$_o.wpa_key_mgmt" 2>/dev/null || echo '')"
			if [ -z "$_fenc" ]; then
				_fenc="$_norm"; _fkey="$_key"
			else
				if [ "$_split" != "1" ] && [ "$_norm" != "$_fenc" ] && \
				   ! { [ "$_norm" = "sae" ] && [ "$_fenc" = "sae-mixed" ]; } && \
				   ! { [ "$_norm" = "sae-mixed" ] && [ "$_fenc" = "sae" ]; }; then
					_encm=1
				fi
				[ "$_key" != "$_fkey" ] && _keym=1
			fi
			# PMF/AKM comparados fora do 6GHz (6GHz exige PMF=2 por norma)
			if [ "$_lbl" != "6GHz" ]; then
				_psum="${_psum} ${_o}=${_pmf}"
				if [ -z "$_fpmf" ]; then
					_fpmf="$_pmf"; _fakm="$_akm"
				else
					[ "$_pmf" != "$_fpmf" ] && _pmfm=1
					[ "$_akm" != "$_fakm" ] && _pmfm=1
				fi
			fi
		done
		[ "$_cnt" -ge 2 ] || continue
		# Rede unificada (band steering) exige o SSID em >= 2 radios distintos; VAPs duplicadas no mesmo radio nao contam
		if [ "$_ndev" -ge 2 ]; then
			has_unified_wifi=1
			unified_ssids="${unified_ssids} '${_ssid}'"
		fi
		_chk=$((_chk + 1))

		# VAPs AP do mesmo SSID no MESMO radio (ex.: default_radio1 + extra_gamer_r1 em radio1)
		_dsecs=""; _dd=""; _dkey=0; _dpmf=0; _dk=""; _dp=""
		for _o in $_mem; do
			_dev="$($uci_cmd get "wireless.$_o.device" 2>/dev/null || echo "$_o")"
			case "$_devs" in *"|${_dev}|"*"|${_dev}|"*) ;; *) continue ;; esac
			[ -z "$_dd" ] && _dd="$_dev"
			[ "$_dev" = "$_dd" ] || continue
			_dsecs="${_dsecs}${_dsecs:+ e }${_o}"
			_key="$($uci_cmd get "wireless.$_o.key" 2>/dev/null || echo '')"
			_enc="$($uci_cmd get "wireless.$_o.encryption" 2>/dev/null || echo 'none')"
			_pmf="$(_doc_adv_pmf "$_o" "$_enc")$($uci_cmd get "wireless.$_o.wpa_key_mgmt" 2>/dev/null || echo '')"
			if [ -z "$_dk" ]; then _dk="k$_key"; _dp="$_pmf"; else
				[ "k$_key" != "$_dk" ] && _dkey=1
				[ "$_pmf" != "$_dp" ] && _dpmf=1
			fi
		done
		_dlbl=""
		[ -n "$_dd" ] && _dlbl="$(_doc_adv_band_label "$_dd")"
		[ "$_split" = "1" ] && [ -z "$_dd" ] && _pmfm=0
		[ "$_dpmf" = 1 ] && _pmfm=1
		{ [ "$_dkey" = 1 ] || [ "$_dpmf" = 1 ]; } && _doc_adv_wifi_defect=1

		if [ "$_dkey" = 1 ]; then
			_keyx=$((_keyx + 1))
			add_check "Coerencia de Senha Wi-Fi" "FAIL" "SSID '${_ssid}' duplicado no mesmo rádio ${_dd} (${_dlbl}): VAPs ${_dsecs} com senhas diferentes$([ "$_dpmf" = 1 ] && printf ' e PMF/802.11w divergente'). Clientes alternam entre BSSIDs e falham na autenticação (AP-STA-POSSIBLE-PSK-MISMATCH): desative ou renomeie a VAP extra."
		elif [ "$_keym" = 1 ]; then
			_keyx=$((_keyx + 1))
			add_check "Coerencia de Senha Wi-Fi" "FAIL" "SSID '${_ssid}' possui senhas diferentes entre as bandas. A troca de banda desconecta os clientes."
		elif [ -n "$_dd" ] && [ "$_dpmf" = 0 ]; then
			add_check "VAP Wi-Fi Duplicada" "WARN" "SSID '${_ssid}' anunciado 2x no mesmo rádio ${_dd} (${_dlbl}) pelas VAPs ${_dsecs}: beacons duplicados desperdiçam airtime e confundem o roaming; mantenha uma VAP por SSID em cada rádio."
		fi

		if [ "$_encm" = 1 ]; then
			_encx=$((_encx + 1))
			if [ "$auto_fix" = 1 ]; then
				_tenc="sae-mixed"
				[ "$_sae" = 1 ] || _tenc="psk2"
				for _fs in $_mem; do
					_fd="$($uci_cmd get "wireless.$_fs.device" 2>/dev/null || echo "$_fs")"
					_fl="$(_doc_adv_band_label "$_fd")"
					if [ "$_fl" = "6GHz" ]; then
						$uci_cmd set "wireless.$_fs.encryption=sae"
						$uci_cmd set "wireless.$_fs.ieee80211w=2"
					else
						$uci_cmd set "wireless.$_fs.encryption=$_tenc"
					fi
				done
				$uci_cmd commit wireless 2>/dev/null || true
				wifi_needs_reload=1
				fixes_applied=$((fixes_applied + 1))
				add_check "Coerencia Criptografica Wi-Fi" "FIXED" "SSID '${_ssid}' com seguranca divergente (${_sum# }). Criptografia unificada para '${_tenc}' (WPA2/WPA3), restaurando o Roaming 802.11v suave."
			else
				add_check "Coerencia Criptografica Wi-Fi" "WARN" "SSID '${_ssid}' com seguranca divergente (${_sum# }). Prejudica a transição suave (802.11v/roaming) entre bandas."
			fi
		elif [ "$_pmfm" = 1 ]; then
			_pmfx=$((_pmfx + 1))
			add_check "Coerencia Criptografica Wi-Fi" "WARN" "SSID '${_ssid}' com PMF/802.11w ou wpa_key_mgmt divergente (ieee80211w:${_psum}): clientes alternam entre WPA-PSK e WPA-PSK-SHA256 e falham no roaming. Alinhe ieee80211w manualmente (PMF nunca é alterado automaticamente)."
		fi
	done

	if [ "$_chk" -gt 0 ] && [ "$_encx" -eq 0 ] && [ "$_keyx" -eq 0 ] && [ "$_pmfx" -eq 0 ]; then
		add_check "Coerencia Criptografica Wi-Fi" "OK" "Criptografia e credenciais unificadas em todas as bandas dos SSIDs ativos."
	elif [ "$_chk" -eq 0 ]; then
		add_check "Coerencia Criptografica Wi-Fi" "OK" "Roteador sem redes Wi-Fi unificadas multi-banda (não aplicável)."
	fi
}

# 2b. Falhas AP-STA-POSSIBLE-PSK-MISMATCH recentes no hostapd (logread) + beacon_rate (100 kbps).
_doc_adv_wifi_hygiene() {
	local _log _n _ifs _s _v _new _bad="" _fix=""
	_log="$(_doc_adv_logtail | grep 'AP-STA-POSSIBLE-PSK-MISMATCH' || true)"
	if [ -n "$_log" ]; then
		_n="$(printf '%s\n' "$_log" | grep -c 'AP-STA-POSSIBLE-PSK-MISMATCH')"
		_ifs="$(printf '%s\n' "$_log" | sed -n 's/.*[ :]\([A-Za-z0-9_.-]*\): AP-STA-POSSIBLE-PSK-MISMATCH.*/\1/p' | sort -u | tr '\n' ' ')"
		_ifs="$(_doc_adv_safe "$_ifs" 64)"
		if [ "${_doc_adv_wifi_defect:-0}" = 1 ]; then
			add_check "Autenticação Wi-Fi (PSK)" "FAIL" "${_n} falhas AP-STA-POSSIBLE-PSK-MISMATCH recentes (${_ifs% }) causadas pela VAP duplicada/PMF divergente no mesmo rádio: corrija a VAP extra e reconecte os clientes."
		else
			add_check "Autenticação Wi-Fi (PSK)" "WARN" "${_n} falhas AP-STA-POSSIBLE-PSK-MISMATCH recentes (${_ifs% }): algum aparelho usa senha salva antiga ou o mesmo SSID existe em outro AP com outra senha. Esqueça a rede no aparelho e reconecte."
		fi
	fi
	for _s in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)\.beacon_rate=.*/\1/p'); do
		_v="$($uci_cmd get "wireless.$_s.beacon_rate" 2>/dev/null || echo '')"
		case "$_v" in ''|*[!0-9]*) continue ;; esac
		[ "$_v" -gt 1000 ] || continue
		_new=""
		[ $((_v % 100)) -eq 0 ] && case " 10 20 55 60 90 110 120 180 240 360 480 540 " in *" $((_v / 100)) "*) _new=$((_v / 100)) ;; esac
		if [ "$auto_fix" = 1 ] && [ -n "$_new" ]; then
			$uci_cmd set "wireless.$_s.beacon_rate=$_new"
			wifi_needs_reload=1
			_fix="${_fix} ${_s}:${_v}->${_new}"
		else
			_bad="${_bad} ${_s}=${_v}"
		fi
	done
	if [ -n "$_fix" ]; then
		$uci_cmd commit wireless 2>/dev/null || true
		fixes_applied=$((fixes_applied + 1))
		add_check "Beacon Rate Wi-Fi (100 kbps)" "FIXED" "beacon_rate convertido de kbps para unidades de 100 kbps (${_fix# }); o hostapd abortava o rádio com 'invalid legacy beacon_rate'."
	fi
	[ -n "$_bad" ] && add_check "Beacon Rate Wi-Fi (100 kbps)" "WARN" "beacon_rate em unidade errada (${_bad# }): a UCI usa 100 kbps (120 = 12 Mbps), não kbps como basic_rate (12000). O hostapd aborta o rádio com 'invalid legacy beacon_rate'."
	return 0
}

# 3. QoS ingress em Best Effort (guard pref 1 skbedit sem pedit/csum) com aviso de flash 16 MB.
_doc_adv_sqm_ingress() {
	local _sec _if _iq _f _free _tot
	command -v tc >/dev/null 2>&1 || return 0
	for _sec in $($uci_cmd show sqm 2>/dev/null | sed -n 's/^sqm\.\([a-zA-Z0-9_]*\)=queue$/\1/p'); do
		[ "$($uci_cmd get "sqm.$_sec.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
		_if="$($uci_cmd get "sqm.$_sec.interface" 2>/dev/null || echo '')"
		case "$_if" in ''|*[!a-zA-Z0-9_.:@-]*) continue ;; esac
		_iq="$($uci_cmd get "sqm.$_sec.iqdisc_opts" 2>/dev/null || echo '')"
		case " $_iq " in *" besteffort "*) continue ;; esac
		_f="$(tc filter show dev "$_if" parent ffff: 2>/dev/null || true)"
		printf '%s\n' "$_f" | grep -q 'pref 1 ' || continue
		printf '%s\n' "$_f" | grep -q 'skbedit' || continue
		printf '%s\n' "$_f" | grep -q 'pedit' && continue
		_free="${overlay_free_kb:-}"; _tot="${overlay_total_kb:-}"
		if [ -z "$_tot" ] || [ "$_tot" -le 8192 ] 2>/dev/null || [ "${_free:-0}" -lt 4096 ] 2>/dev/null; then
			add_check "QoS Ingress ($_if)" "WARN" "Download operando com segurança em Best Effort (guard pref 1 skbedit): kmod-sched-act-pedit/act-csum ausentes, limpeza DSCP da WAN desativada. NÃO instale esses kmods nesta flash SPI-NOR de 16 MB (${_free:-?} KB livres em /overlay): risco de ENOSPC e zero ganho de velocidade ou bufferbloat (o CAKE continua controlando a fila)."
		else
			add_check "QoS Ingress ($_if)" "WARN" "Download operando com segurança em Best Effort (guard pref 1 skbedit): kmod-sched-act-pedit/act-csum ausentes. Instalação opcional apenas para limpeza DSCP/ctinfo; não aumenta velocidade nem reduz bufferbloat."
		fi
	done
	return 0
}

# 4a. Split-brain de MTU (DHCP/static atras de modem PPPoE) vs dhcp.lan.ra_mtu. Somente modo Roteador.
_doc_adv_wan_mtu_ra() {
	local _w _p _dev _k _ds _dm _pr _ra _raf _tgt _lan _msg _hint
	ark_is_satellite_or_ap && return 0
	ark_is_hub_mode && return 0
	[ "$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo server)" != "disabled" ] || return 0
	[ "$($uci_cmd get dhcp.lan.ignore 2>/dev/null || echo 0)" != "1" ] || return 0
	for _w in $(active_wan_networks 2>/dev/null); do
		_p="$($uci_cmd get "network.$_w.proto" 2>/dev/null || echo '')"
		case "$_p" in dhcp|static) ;; *) continue ;; esac
		_dev="$($uci_cmd get "network.$_w.device" 2>/dev/null || $uci_cmd get "network.$_w.ifname" 2>/dev/null || echo '')"
		case "$_dev" in ''|@*|*[!a-zA-Z0-9_.-]*) continue ;; esac
		_k="$(cat "${root_prefix}/sys/class/net/$_dev/mtu" 2>/dev/null || echo '')"
		case "$_k" in ''|*[!0-9]*) continue ;; esac
		_dm=""
		for _ds in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=device$/\1/p'); do
			[ "$($uci_cmd get "network.$_ds.name" 2>/dev/null || echo '')" = "$_dev" ] || continue
			_dm="$($uci_cmd get "network.$_ds.mtu" 2>/dev/null || echo '')"
		done
		case "$_dm" in ''|*[!0-9]*) _dm=1500 ;; esac
		_pr="$(cat "${root_prefix}/tmp/ark-mtu-probed-$_w" 2>/dev/null || echo '')"
		case "$_pr" in ''|*[!0-9]*) _pr="-" ;; esac
		_ra="$($uci_cmd get dhcp.lan.ra_mtu 2>/dev/null || echo '')"
		_lan="$(cat "${root_prefix}/sys/class/net/br-lan/mtu" 2>/dev/null || echo 1500)"
		case "$_lan" in ''|*[!0-9]*) _lan=1500 ;; esac
		_raf="$_ra"
		case "$_raf" in ''|*[!0-9]*) _raf="$_lan" ;; esac
		_hint=""
		{ [ "$_k" = 1492 ] || [ "$_pr" = 1492 ]; } && _hint=" Atrás de modem PPPoE: use overhead 44 mpu 84 no SQM."
		if [ "$_raf" -gt "$_k" ]; then
			_tgt=""
			command -v ark_get_min_wan_mtu >/dev/null 2>&1 && _tgt="$(ark_get_min_wan_mtu ipv6_ra 2>/dev/null || echo '')"
			if [ "$auto_fix" = 1 ] && [ "$_tgt" = "$_k" ]; then
				$uci_cmd set "dhcp.lan.ra_mtu=$_k"
				$uci_cmd commit dhcp 2>/dev/null || true
				[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true
				fixes_applied=$((fixes_applied + 1))
				add_check "Coerência MTU WAN/RA ($_w)" "FIXED" "dhcp.lan.ra_mtu alinhado a ${_k} (MTU real da WAN $_dev); porta Ethernet WAN preservada sem alterar MTU às cegas.${_hint}"
			else
				_msg="Split-brain de MTU: kernel $_dev=${_k} vs UCI device=${_dm} vs ra_mtu=${_ra:-auto(${_lan})} (sonda=${_pr}). O modem é dono do PPPoE/MTU upstream e o ARK da Ethernet WAN (MSS clamping); a LAN IPv6 recebe MTU maior que o caminho real. Alinhe dhcp.lan.ra_mtu=${_k}."
				[ -n "$_tgt" ] && [ "$_tgt" != "$_k" ] && _msg="${_msg} (network.$_w.mtu indica ${_tgt}: revise manualmente)"
				add_check "Coerência MTU WAN/RA ($_w)" "WARN" "${_msg}${_hint}"
			fi
		elif [ "$_k" -lt "$_dm" ]; then
			add_check "Coerência MTU WAN/RA ($_w)" "OK" "WAN $_dev em MTU ${_k} (sonda=${_pr}, UCI device=${_dm}) com ra_mtu=${_raf} coerente; MSS clamping cobre o TCP.${_hint}"
		else
			add_check "Coerência MTU WAN/RA ($_w)" "OK" "WAN $_dev (${_k}) e ra_mtu (${_raf}) alinhados."
		fi
	done
	return 0
}

# 4b. wan6 sem DHCPv6-PD (modem sem delegacao / Double NAT IPv6) e spam ra_lifetime=0 do odhcpd.
_doc_adv_ipv6_pd() {
	local _st _up _pd _lpa _logn=0 _why=""
	case "${ipv6_mode:-dual_stack}" in ipv4_only|nptv6) return 0 ;; esac
	[ "${relay:-0}" = "1" ] && return 0
	[ "$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo '')" = "server" ] || return 0
	[ "$($uci_cmd get network.wan6 2>/dev/null || echo '')" = "interface" ] || return 0
	_st="$(ubus call network.interface.wan6 status 2>/dev/null || echo '{}')"
	_up="$(printf '%s' "$_st" | jsonfilter -e '@.up' 2>/dev/null || echo '')"
	_pd="$(printf '%s' "$_st" | jsonfilter -e '@["ipv6-prefix"][0].address' 2>/dev/null || echo '')"
	_lpa="$(ubus call network.interface.lan status 2>/dev/null | jsonfilter -e '@["ipv6-prefix-assignment"][*].address' 2>/dev/null | grep -iv '^fd' | head -n 1 || true)"
	_logn="$(_doc_adv_logtail | grep -c 'no public prefix on lan' || true)"
	case "$_logn" in ''|*[!0-9]*) _logn=0 ;; esac
	if { [ "$_up" = "true" ] || [ "$_up" = "1" ]; } && [ -z "$_pd" ] && [ -z "$_lpa" ]; then
		_why="wan6 ativo sem prefixo delegado"
	elif [ "$_logn" -gt 0 ]; then
		_why="odhcpd registrou ${_logn}x 'no public prefix on lan'"
	fi
	[ -n "$_why" ] || return 0
	add_check "Delegação de Prefixo IPv6 (DHCPv6-PD)" "WARN" "${_why}: o modem upstream entrega só um /64 na WAN, sem DHCPv6-PD (Double NAT IPv6). O odhcpd anuncia ra_lifetime=0 e os clientes da LAN ficam apenas com ULA (sem IPv6 global). Ative IPv6 Bridge/DHCPv6-PD no modem ou use o modo Relay IPv6 do painel."
}

# 5. IRQ/RPS, netdev_budget_usecs (piso 2 jiffies do CONFIG_HZ) e bridger em modo Roteador.
_doc_adv_cpu_steering() {
	local _cores _bu _hz _floor _rate=0 _s _v _intr _irqs _n _m _masks="" _sum="" _rps=0 _f _d _q
	_cores="$(ark_cpu_cores 2>/dev/null || echo 1)"
	_bu="$(cat "${root_prefix}/proc/sys/net/core/netdev_budget_usecs" 2>/dev/null || echo '')"
	_hz=""
	[ -r "${root_prefix}/proc/config.gz" ] && command -v zcat >/dev/null 2>&1 && \
		_hz="$(zcat "${root_prefix}/proc/config.gz" 2>/dev/null | sed -n 's/^CONFIG_HZ=\([0-9][0-9]*\)$/\1/p' | head -n 1)"
	if [ -z "$_hz" ] && { grep -qx 'hz_250=1' "${root_prefix}/sys/kernel/ark_caps" 2>/dev/null || grep -qx 'hz_250=1' "${root_prefix}/usr/lib/ark-kernel/caps" 2>/dev/null; }; then
		_hz=250
	fi
	# OpenWrt desativa CONFIG_IKCONFIG_PROC: kernels ARM do OpenWrt usam HZ=100 (AL-ARK-013)
	if [ -z "$_hz" ] && [ -z "$root_prefix" ] && [ -f /etc/openwrt_release ]; then
		case "$(uname -m 2>/dev/null)" in aarch64*|arm*) _hz=100 ;; esac
	fi
	case "$_bu:$_hz" in
		*[!0-9:]*|:*|*:|*:0) ;;
		*)
			_floor=$((2000000 / _hz))
			[ "$_bu" -lt "$_floor" ] && add_check "Orçamento NAPI (netdev_budget_usecs)" "WARN" "netdev_budget_usecs=${_bu} abaixo do piso de 2 jiffies (${_floor} us com CONFIG_HZ=${_hz}): o softirq de rede encerra antes da hora e derruba vazão. Reaplique o Ajuste de Hardware (ark-hardware-tune)."
			;;
	esac
	_intr="${root_prefix}/proc/interrupts"
	if [ "$_cores" -ge 2 ] 2>/dev/null && [ -r "$_intr" ]; then
		_irqs="$(awk 'tolower($0) ~ /ethernet|mtk_soc_eth|mtk-eth|eth[0-9]|edma|gmac|stmmac|mvneta|mvpp2/ && tolower($0) !~ /mt79|mt76|ath|wlan|wifi|wed/ {sub(":", "", $1); if ($1 ~ /^[0-9]+$/) print $1}' "$_intr" 2>/dev/null)"
		for _n in $_irqs; do
			_m="$(tr -d ',\n' < "${root_prefix}/proc/irq/$_n/smp_affinity" 2>/dev/null | sed 's/^0*//')"
			[ -n "$_m" ] || continue
			_sum="${_sum} ${_n}=${_m}"
			case " $_masks " in *" $_m "*) ;; *) _masks="${_masks} ${_m}" ;; esac
		done
		for _f in "${root_prefix}"/sys/class/net/*/queues/rx-*/rps_cpus; do
			[ -r "$_f" ] || continue
			_q="${_f%/queues/*}"; _d="${_q##*/}"
			case "$_d" in eth*|wan*|lan*|ifb*|br-*|pppoe-*) ;; *) continue ;; esac
			_v="$(tr -d ',\n' < "$_f" 2>/dev/null | sed 's/^0*//')"
			[ -n "$_v" ] && _rps=$((_rps + 1))
		done
		for _s in $($uci_cmd show sqm 2>/dev/null | sed -n 's/^sqm\.\([a-zA-Z0-9_]*\)=queue$/\1/p'); do
			[ "$($uci_cmd get "sqm.$_s.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
			for _v in "$($uci_cmd get "sqm.$_s.download" 2>/dev/null || echo 0)" "$($uci_cmd get "sqm.$_s.upload" 2>/dev/null || echo 0)"; do
				case "$_v" in ''|*[!0-9]*) continue ;; esac
				[ "$_v" -gt "$_rate" ] && _rate="$_v"
			done
		done
		if [ -n "$_sum" ]; then
			_masks="${_masks# }"
			if [ "$_rate" -ge 300000 ] && [ "$_rps" -eq 0 ] && case "$_masks" in 1|2|4|8|10|20|40|80) true ;; *) false ;; esac; then
				add_check "Afinidade IRQ/RPS (Multicore)" "WARN" "Todas as IRQs Ethernet (${_sum# }) na mesma CPU (máscara ${_masks}) e RPS desligado em todas as filas, com SQM de $((_rate / 1000)) Mbps em ${_cores} núcleos: CAKE e softirq disputam um único núcleo. Ative o Ajuste de Hardware (ark-hardware-tune)."
			else
				add_check "Afinidade IRQ/RPS (Multicore)" "OK" "IRQs Ethernet (${_sum# }) e RPS em ${_rps} fila(s) coerentes com ${_cores} núcleos (pinagem manual preservada)."
			fi
		fi
	fi
	if ! ark_is_satellite_or_ap && ! ark_is_hub_mode && { pidof bridger >/dev/null 2>&1 || pgrep -x bridger >/dev/null 2>&1; }; then
		add_check "Aceleração L2 (bridger)" "OK" "bridger ativo em modo Roteador: acelera apenas tráfego L2 na br-lan (Wi-Fi/LAN); não acelera a WAN roteada nem o CAKE/SQM."
	fi
	return 0
}

# 6a. Liveness do ark-rrmd (somente quando instalado, habilitado e elegivel como no init.d).
_doc_adv_rrmd_live() {
	local _i="${root_prefix}/etc/init.d/ark-rrmd" _mf="/proc/meminfo" _kb
	[ -x "$_i" ] && [ -x "${root_prefix}/usr/lib/ark/ark-rrmd.uc" ] || return 0
	"$_i" enabled >/dev/null 2>&1 || return 0
	command -v ucode >/dev/null 2>&1 || return 0
	[ "$($uci_cmd get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)" != "0" ] || return 0
	[ "$($uci_cmd get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)" != "1" ] || return 0
	[ "${_hub_wifi_off:-0}" = "1" ] && return 0
	command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi && return 0
	[ -n "$root_prefix" ] && _mf="${root_prefix}/proc/meminfo"
	_kb="$(awk '/^MemTotal:/ {print $2; exit}' "$_mf" 2>/dev/null)"
	case "$_kb" in ''|*[!0-9]*) return 0 ;; esac
	[ "$_kb" -ge 196608 ] || return 0
	if pgrep -f 'ark-rrmd.uc' >/dev/null 2>&1; then
		add_check "RRM Inteligente (ark-rrmd)" "OK" "Daemon ark-rrmd ativo (canais, potência e Neighbor Reports gerenciados)."
	elif [ "$auto_fix" = 1 ]; then
		"$_i" restart >/dev/null 2>&1 || true
		fixes_applied=$((fixes_applied + 1))
		add_check "RRM Inteligente (ark-rrmd)" "FIXED" "Daemon ark-rrmd habilitado, mas parado: serviço reiniciado."
	else
		add_check "RRM Inteligente (ark-rrmd)" "WARN" "Daemon ark-rrmd habilitado, mas parado: RRM, Auto-TPC e Neighbor Reports dinâmicos inativos."
	fi
}

# 6b. Higiene de /etc/sysctl.d: 99-ark-conntrack-max.conf legado vs 99-z-ark-conntrack.conf.
# 99-ark-conntrack.conf (pacote) + 99-z-ark-conntrack.conf (usuario) e sobreposicao intencional (system.sh).
_doc_adv_sysctl_dupes() {
	local _d="${root_prefix}/etc/sysctl.d"
	[ -f "$_d/99-z-ark-conntrack.conf" ] || return 0
	if [ -f "$_d/99-ark-conntrack-max.conf" ]; then
		if [ "$auto_fix" = 1 ]; then
			rm -f "$_d/99-ark-conntrack-max.conf" 2>/dev/null || true
			fixes_applied=$((fixes_applied + 1))
			add_check "Higiene Sysctl (Conntrack)" "FIXED" "Arquivo legado 99-ark-conntrack-max.conf removido (nf_conntrack_max já persiste em 99-z-ark-conntrack.conf)."
		else
			add_check "Higiene Sysctl (Conntrack)" "WARN" "Arquivo legado 99-ark-conntrack-max.conf coexiste com 99-z-ark-conntrack.conf (nf_conntrack_max duplicado); salve o perfil de Conntrack no painel para limpá-lo."
		fi
	elif [ -f "$_d/99-ark-conntrack.conf" ]; then
		add_check "Higiene Sysctl (Conntrack)" "OK" "99-z-ark-conntrack.conf (ajustes do usuário) sobrepõe o 99-ark-conntrack.conf do pacote pela ordem de carga (intencional, não é duplicata)."
	fi
}
