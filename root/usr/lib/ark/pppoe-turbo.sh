#!/bin/sh
# /usr/lib/ark/pppoe-turbo.sh - ARK Router PPPoE X-Ray, Passive PMTUD & Log Classifier
# Strict POSIX /bin/sh (BusyBox ash) compatible for OpenWrt 19.07-25.x+.

[ -z "${_ARK_PPPOE_TURBO_SH_LOADED:-}" ] || return 0
_ARK_PPPOE_TURBO_SH_LOADED=1

if ! command -v ark_classify_ipv4_scope >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh" ]; then
	. "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh"
fi

_ark_pppoe_bras_vendor() {
	local mac="${1:-}" oui
	oui="$(printf '%s' "$mac" | tr 'A-F' 'a-f' | cut -d: -f1-3)"
	case "$oui" in
		70:72:cf|00:e0:fc|48:46:fb|d4:6a:a8|00:25:9e|28:6e:d4|80:fb:06|ac:85:3d|00:18:82|60:ce:41|dc:99:14|e8:68:19|ec:38:8f|fc:48:ef)
			printf 'Huawei'
			;;
		00:d0:f6|00:20:da|00:16:4d|a4:2b:8c|3c:ec:ef)
			printf 'Nokia'
			;;
		00:05:85|00:10:db|2c:6b:f5|54:4b:8c|84:b5:9c|f8:c0:01)
			printf 'Juniper'
			;;
		00:00:0c|00:1b:d5|00:22:90|58:ac:78|f4:cf:e2|00:90:1a)
			printf 'Cisco'
			;;
		00:19:c6|00:1e:73|00:22:93|34:4b:50|68:1a:b2|74:a7:8e)
			printf 'ZTE'
			;;
		00:0c:42|4c:5e:0c|d4:ca:6d|cc:2d:e0|dc:2c:6e|74:4d:28|b8:69:f4|2c:c8:1b)
			printf 'MikroTik'
			;;
		00:1c:b0|20:54:76|e0:67:b3)
			printf 'Furukawa'
			;;
		*)
			printf 'Generic'
			;;
	esac
}

_ark_pppoe_sid_to_hex() {
	local raw="${1:-}" is_be=0 pad8 h4 b1 b2 elf_bin elf_hdr rel_arch
	[ -n "$raw" ] || { printf '0x0000'; return 0; }
	raw="$(printf '%s' "$raw" | tr -cd '0-9a-fA-F' | tr 'A-F' 'a-f')"
	[ -n "$raw" ] || { printf '0x0000'; return 0; }
	if [ -n "${ARK_PROC_BYTEORDER:-}" ]; then
		[ "$ARK_PROC_BYTEORDER" = "big" ] && is_be=1 || is_be=0
	elif [ -n "${ARK_ARCH:-}" ]; then
		case "$ARK_ARCH" in
			mips*el*|mips*le*) is_be=0 ;;
			mips*|powerpc*|ppc*) is_be=1 ;;
			*) is_be=0 ;;
		esac
	else
		elf_bin="${ARK_ELF_BIN:-}"
		if [ -z "$elf_bin" ]; then
			if [ -n "${ARK_ROOT:-}" ] && [ -r "${ARK_ROOT}/bin/sh" ]; then
				elf_bin="${ARK_ROOT}/bin/sh"
			else
				elf_bin="/bin/sh"
			fi
		fi
		elf_hdr=""
		if [ -r "$elf_bin" ]; then
			if command -v hexdump >/dev/null 2>&1; then
				elf_hdr="$(dd if="$elf_bin" bs=1 count=6 2>/dev/null | hexdump -ve '1/1 "%02x"' 2>/dev/null || true)"
			elif command -v od >/dev/null 2>&1; then
				elf_hdr="$(dd if="$elf_bin" bs=1 count=6 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \t\r\n' || true)"
			fi
		fi
		case "$elf_hdr" in
			# ELF magic 7f454c46 + EI_CLASS + EI_DATA (01=LSB/LE, 02=MSB/BE)
			7f454c46??02) is_be=1 ;;
			7f454c46??01) is_be=0 ;;
			*)
				if [ -r "${ARK_ROOT:-}/etc/openwrt_release" ]; then
					rel_arch="$(sed -n "s/^DISTRIB_ARCH=['\"]*\\([^'\"]*\\).*/\\1/p" "${ARK_ROOT:-}/etc/openwrt_release" 2>/dev/null | head -n 1)"
					case "$rel_arch" in
						mipsel_*|mips64el_*) is_be=0 ;;
						mips_*|mips64_*|powerpc*) is_be=1 ;;
						*) is_be=0 ;;
					esac
				else
					is_be=0
				fi
				;;
		esac
	fi
	pad8="$(printf '%8s' "$raw" | tr ' ' '0')"
	h4="${pad8#????}"
	b1="${h4%??}"
	b2="${h4#??}"
	if [ "$is_be" = "1" ]; then
		printf '0x%s%s' "$b1" "$b2"
	else
		printf '0x%s%s' "$b2" "$b1"
	fi
}

ark_pppoe_xray_json() {
	local iface="${1:-wan}"
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	case "$iface" in
		''|*[!A-Za-z0-9_.-]*) iface="wan" ;;
	esac

	local wan_dev wan_ifn wan_proto ppp_dev proc_file row raw_sid ac_mac proc_dev
	local sid_hex="0x0000" bras_vendor="Generic" session_up="false"
	local ipv4="" ipv4_scope="offline" ipv6_prefix=""
	local kernel_mtu=0 probed_mtu=0 healed_mtu=0 pmtud_healed="false" ledger_present="false"
	local ubus_json v6_json cand6

	wan_proto="$($uci_cmd get "network.${iface}.proto" 2>/dev/null || true)"
	wan_dev="$($uci_cmd get "network.${iface}.device" 2>/dev/null || true)"
	wan_ifn="$($uci_cmd get "network.${iface}.ifname" 2>/dev/null || true)"
	ppp_dev="pppoe-${iface}"
	proc_file="${root_prefix}/proc/net/pppoe"

	if [ -r "$proc_file" ]; then
		row="$(awk -v pd="$ppp_dev" -v wd="$wan_dev" -v wi="$wan_ifn" -v iface="$iface" '
			NR == 1 && ($1 == "Id" || $2 == "Address") { next }
			NF >= 3 {
				if ($3 == pd || (wd != "" && $3 == wd) || (wi != "" && $3 == wi)) {
					print $1 "|" $2 "|" $3
					found=1
					exit
				}
				if (first == "") first = $1 "|" $2 "|" $3
			}
			END { if (!found && iface == "wan" && first != "") print first }
		' "$proc_file" 2>/dev/null || true)"
		if [ -n "$row" ]; then
			raw_sid="${row%%|*}"
			ac_mac="${row#*|}"
			proc_dev="${ac_mac#*|}"
			ac_mac="${ac_mac%%|*}"
			sid_hex="$(_ark_pppoe_sid_to_hex "$raw_sid")"
			bras_vendor="$(_ark_pppoe_bras_vendor "$ac_mac")"
			[ "$sid_hex" != "0x0000" ] && session_up="true"
		fi
	fi

	if [ -d "${root_prefix}/sys/class/net/${ppp_dev}" ]; then
		session_up="true"
	fi

	if [ -n "${ARK_PPPOE_XRAY_IPV4:-}" ]; then
		ipv4="$ARK_PPPOE_XRAY_IPV4"
	elif command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		ubus_json="$(ubus call "network.interface.${iface}" status 2>/dev/null || true)"
		if [ -n "$ubus_json" ]; then
			ipv4="$(printf '%s' "$ubus_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
			if [ "$wan_proto" = "pppoe" ] && [ "$(printf '%s' "$ubus_json" | jsonfilter -e '@.up' 2>/dev/null || true)" = "true" ]; then
				session_up="true"
			fi
		fi
	fi
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		for cand6 in "${iface}_6" "${iface}6" "$([ "$iface" = "wan" ] && printf 'wan6')"; do
			[ -n "$cand6" ] || continue
			v6_json="$(ubus call "network.interface.${cand6}" status 2>/dev/null || true)"
			[ -n "$v6_json" ] || continue
			ipv6_prefix="$(printf '%s' "$v6_json" | jsonfilter -e '@["ipv6-prefix"][0].address' 2>/dev/null || true)"
			if [ -n "$ipv6_prefix" ]; then
				local p6_mask
				p6_mask="$(printf '%s' "$v6_json" | jsonfilter -e '@["ipv6-prefix"][0].mask' 2>/dev/null || true)"
				[ -n "$p6_mask" ] && ipv6_prefix="${ipv6_prefix}/${p6_mask}"
				break
			fi
			ipv6_prefix="$(printf '%s' "$v6_json" | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
			[ -n "$ipv6_prefix" ] && break
		done
	fi
	[ -n "$ipv4" ] || ipv4="$($uci_cmd get "network.${iface}.ipaddr" 2>/dev/null || true)"
	[ -n "$ipv6_prefix" ] || ipv6_prefix="${ARK_PPPOE_XRAY_IPV6:-}"
	if [ -z "$ipv6_prefix" ] && [ -z "$root_prefix" ] && command -v ip >/dev/null 2>&1; then
		ipv6_prefix="$(ip -6 -o addr show dev "$ppp_dev" scope global 2>/dev/null | awk '{print $4; exit}' || true)"
	fi

	ipv4_scope="$(ark_classify_ipv4_scope "$ipv4")"
	[ "$ipv4_scope" = "none" ] && ipv4_scope="offline"

	if [ -r "${root_prefix}/sys/class/net/${ppp_dev}/mtu" ]; then
		kernel_mtu="$(cat "${root_prefix}/sys/class/net/${ppp_dev}/mtu" 2>/dev/null || echo 0)"
	fi
	[ -r "${root_prefix}/tmp/ark-mtu-probed-${iface}" ] && probed_mtu="$(cat "${root_prefix}/tmp/ark-mtu-probed-${iface}" 2>/dev/null || echo 0)"
	if [ -s "${root_prefix}/tmp/ark-pmtud-healed-${iface}" ]; then
		pmtud_healed="true"
		healed_mtu="$(cat "${root_prefix}/tmp/ark-pmtud-healed-${iface}" 2>/dev/null || echo 0)"
	fi
	[ -s "${root_prefix}/etc/ark-pppoe-ledger.json" ] && ledger_present="true"

	case "$kernel_mtu" in ''|*[!0-9]*) kernel_mtu=0 ;; esac
	case "$probed_mtu" in ''|*[!0-9]*) probed_mtu=0 ;; esac
	case "$healed_mtu" in ''|*[!0-9]*) healed_mtu=0 ;; esac

	printf '{"iface":"%s","device":"%s","proc_device":"%s","session_up":%s,"sid":"%s","ac_mac":"%s","bras_vendor":"%s","ipv4":"%s","ipv4_scope":"%s","ipv6_prefix":"%s","kernel_mtu":%s,"probed_mtu":%s,"pmtud_healed":%s,"healed_mtu":%s,"ledger_present":%s}\n' \
		"$(json_escape "$iface")" \
		"$(json_escape "$ppp_dev")" \
		"$(json_escape "${proc_dev:-$wan_dev}")" \
		"$session_up" \
		"$(json_escape "$sid_hex")" \
		"$(json_escape "$ac_mac")" \
		"$(json_escape "$bras_vendor")" \
		"$(json_escape "$ipv4")" \
		"$(json_escape "$ipv4_scope")" \
		"$(json_escape "$ipv6_prefix")" \
		"$kernel_mtu" \
		"$probed_mtu" \
		"$pmtud_healed" \
		"$healed_mtu" \
		"$ledger_present"
}

ark_pppoe_passive_mtu_heal() {
	local iface="${1:-wan}"
	local root_prefix="${ARK_ROOT:-}"
	local ppp_dev="pppoe-${iface}"
	local mtu_file="${root_prefix}/sys/class/net/${ppp_dev}/mtu"
	local cur_mtu=0

	[ -r "$mtu_file" ] || return 0
	cur_mtu="$(cat "$mtu_file" 2>/dev/null || echo 0)"
	case "$cur_mtu" in ''|*[!0-9]*) return 0 ;; esac
	[ "$cur_mtu" -gt 1492 ] || return 0

	local netstat_file="${root_prefix}/proc/net/netstat"
	local snmp_file="${root_prefix}/proc/net/snmp"
	local cur_mtup=0 cur_frag=0 cur_out=0 cur_ret=0 snmp_vals

	if [ -r "$netstat_file" ]; then
		cur_mtup="$(awk '
			$1 == "TcpExt:" && hdr == 0 {
				for (i = 2; i <= NF; i++) if ($i == "TCPMTUPFail") idx = i
				hdr = 1; next
			}
			$1 == "TcpExt:" && hdr == 1 {
				print (idx > 0 ? $idx : 0); exit
			}
		' "$netstat_file" 2>/dev/null || echo 0)"
	fi
	if [ -r "$snmp_file" ]; then
		snmp_vals="$(awk '
			$1 == "Ip:" && ih == 0 {
				for (i = 2; i <= NF; i++) if ($i == "FragFails") fi = i
				ih = 1; next
			}
			$1 == "Ip:" && ih == 1 {
				frag = (fi > 0 ? $fi : 0); ih = 2; next
			}
			$1 == "Tcp:" && th == 0 {
				for (i = 2; i <= NF; i++) {
					if ($i == "OutSegs") oi = i
					if ($i == "RetransSegs") ri = i
				}
				th = 1; next
			}
			$1 == "Tcp:" && th == 1 {
				out = (oi > 0 ? $oi : 0)
				ret = (ri > 0 ? $ri : 0)
				th = 2; next
			}
			END { printf "%d|%d|%d\n", frag + 0, out + 0, ret + 0 }
		' "$snmp_file" 2>/dev/null || printf '0|0|0\n')"
		IFS='|' read -r cur_frag cur_out cur_ret <<EOF
$snmp_vals
EOF
	fi
	case "$cur_mtup" in ''|*[!0-9]*) cur_mtup=0 ;; esac
	case "$cur_frag" in ''|*[!0-9]*) cur_frag=0 ;; esac
	case "$cur_out" in ''|*[!0-9]*) cur_out=0 ;; esac
	case "$cur_ret" in ''|*[!0-9]*) cur_ret=0 ;; esac

	local state_file="${root_prefix}/tmp/ark-pmtud-passive-${iface}.state"
	local ts_file="${root_prefix}/tmp/ark-pmtud-passive-${iface}.ts"
	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true

	if [ ! -s "$state_file" ]; then
		printf '%s|%s|%s|%s\n' "$cur_mtup" "$cur_frag" "$cur_out" "$cur_ret" > "$state_file" 2>/dev/null || true
		return 0
	fi

	local prev_mtup=0 prev_frag=0 prev_out=0 prev_ret=0
	IFS='|' read -r prev_mtup prev_frag prev_out prev_ret < "$state_file"
	printf '%s|%s|%s|%s\n' "$cur_mtup" "$cur_frag" "$cur_out" "$cur_ret" > "$state_file" 2>/dev/null || true

	local d_mtup=$((cur_mtup - prev_mtup))
	local d_frag=$((cur_frag - prev_frag))
	local d_out=$((cur_out - prev_out))
	local d_ret=$((cur_ret - prev_ret))
	[ "$d_mtup" -lt 0 ] && d_mtup=0
	[ "$d_frag" -lt 0 ] && d_frag=0
	[ "$d_out" -lt 0 ] && d_out=0
	[ "$d_ret" -lt 0 ] && d_ret=0

	local trigger=0
	if [ "$d_mtup" -gt 0 ] || [ "$d_frag" -gt 0 ]; then
		trigger=1
	elif [ "$d_out" -ge 40 ] && [ $((d_ret * 20)) -ge "$d_out" ]; then
		trigger=1
	fi
	[ "$trigger" = "1" ] || return 0

	local now last_ts=0
	now="${ARK_NETWATCH_NOW_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
	[ -s "$ts_file" ] && read -r last_ts < "$ts_file" 2>/dev/null || last_ts=0
	case "$last_ts" in ''|*[!0-9]*) last_ts=0 ;; esac
	if [ "$last_ts" -gt 0 ] && [ $((now - last_ts)) -lt 300 ]; then
		return 0
	fi
	printf '%s\n' "$now" > "$ts_file" 2>/dev/null || true

	local probed=""
	probed="$(ark_probe_path_mtu "$iface" 2>/dev/null || true)"
	case "$probed" in ''|*[!0-9]*) return 0 ;; esac
	if [ "$probed" -ge 1280 ] && [ "$probed" -lt "$cur_mtu" ]; then
		if [ -n "$root_prefix" ]; then
			printf '%s\n' "$probed" > "$mtu_file" 2>/dev/null || true
		else
			ip link set dev "$ppp_dev" mtu "$probed" 2>/dev/null || true
		fi
		printf '%s\n' "$probed" > "${root_prefix}/tmp/ark-pmtud-healed-${iface}" 2>/dev/null || true
		printf '%s\n' "$probed" > "${root_prefix}/tmp/ark-mtu-probed-${iface}" 2>/dev/null || true
		if command -v ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1; then
			if command -v ark_mutation_lock_is_held >/dev/null 2>&1 && ark_mutation_lock_is_held 2>/dev/null; then
				ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 || true
			elif command -v ark_try_lock_dir >/dev/null 2>&1 && ark_try_lock_dir "${root_prefix}/tmp/ark_mutation.lock"; then
				local _pt_pid=""
				_ark_has_mut_lock=1
				if command -v ark_current_pid >/dev/null 2>&1; then
					ark_current_pid _pt_pid
				else
					_pt_pid="$$"
				fi
				export ARK_MUTATION_LOCK_HELD=1
				export ARK_MUTATION_LOCK_PID="$_pt_pid"
				printf '%s\n' "$_pt_pid" > "${root_prefix}/tmp/ark_mutation.lock/pid" 2>/dev/null || true
				date +%s > "${root_prefix}/tmp/ark_mutation.lock/ts" 2>/dev/null || true
				echo "pppoe_turbo_pmtud" > "${root_prefix}/tmp/ark_mutation.lock/cmd" 2>/dev/null || true
				ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 || true
				command -v ark_release_mutation_lock >/dev/null 2>&1 && ark_release_mutation_lock
			elif ! command -v ark_try_lock_dir >/dev/null 2>&1; then
				ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 || true
			fi
		fi
		logger -t ark-pppoe-turbo "Auto-cura passiva PMTUD em ${ppp_dev}: MTU ajustado de ${cur_mtu} para ${probed} sem derrubar sessao."
	fi
	return 0
}

ark_pppoe_classify_log() {
	local input=""
	if [ "$#" -gt 0 ] && [ -n "${1:-}" ]; then
		input="$1"
	else
		input="$(cat)"
	fi
	[ -n "$input" ] || {
		printf 'UNKNOWN|Sem eventos PPPoE registrados no buffer de log\n'
		return 0
	}
	printf '%s\n' "$input" | awk '
		{ lines[NR] = $0 }
		END {
			for (i = NR; i >= 1; i--) {
				l = lines[i]
				if (l ~ /Timeout waiting for PADO packets/ || l ~ /PADO [Tt]imeout/) {
					print "PADO_TIMEOUT|Sem resposta do concentrador BRAS (Timeout PADO — verifique fibra, OLT ou VLAN)"
					exit
				}
				if (l ~ /PAP authentication failed/ || l ~ /CHAP authentication failed/ || l ~ /EAP authentication failed/ || l ~ /Authentication failed/ || l ~ /Permission denied/) {
					print "AUTH_FAILED|Falha de autenticacao PPPoE (usuario/senha rejeitados pelo provedor)"
					exit
				}
				if (l ~ /No response to .* echo-requests/ || l ~ /Serial link appears to be disconnected/) {
					print "LCP_ECHO_TIMEOUT|Queda silenciosa detectada por falha de LCP Echo (sem resposta do BRAS)"
					exit
				}
				if (l ~ /LCP terminated by peer/ || l ~ /Modem hangup/ || l ~ /Connection terminated/ || l ~ /Sent PADT/ || l ~ /Received PADT/) {
					print "PEER_TERMINATED|Sessao encerrada pelo concentrador ou desconexao local (LCP/PADT)"
					exit
				}
				if (l ~ /local[[:space:]]+IP address/ || l ~ /CHAP authentication succeeded/ || l ~ /PAP authentication succeeded/ || l ~ /remote[[:space:]]+IP address/) {
					print "SESSION_UP|Sessao PPPoE autenticada e operacional"
					exit
				}
			}
			print "UNKNOWN|Sem assinatura de falha critica identificada nos eventos recentes"
		}
	'
}
