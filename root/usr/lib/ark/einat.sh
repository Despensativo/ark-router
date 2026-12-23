#!/bin/sh
# ARK Router — Managed Full Cone NAT via einat-ebpf (CO-RE / TCX)
# Coexists cleanly with SQM (CAKE / cake_mq) and ARK SFO post-IFB (ark_hybrid_ft + 999-714..717).
# POSIX /bin/sh (BusyBox ash) — zero bashisms, fail-closed anti-lockout guarantees.

ARK_EINAT_TOML_REL="/tmp/ark-einat.toml"
ARK_EINAT_DROPIN_NAME="10-ark-einat.nft"
ARK_EINAT_PORT_RANGE="10000-65535"

_ark_einat_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -c "${ARK_ROOT}/etc/config" -q "$@"
	else
		uci -q "$@"
	fi
}

ark_einat_wan_zone_name() {
	local z="" zname=""
	if command -v firewall_wan_zone_section >/dev/null 2>&1; then
		z="$(firewall_wan_zone_section 2>/dev/null || true)"
	fi
	if [ -n "$z" ]; then
		zname="$(_ark_einat_uci get "firewall.${z}.name" 2>/dev/null || true)"
	fi
	case "$zname" in
		''|*[!a-zA-Z0-9_-]*) zname="wan" ;;
	esac
	printf '%s\n' "$zname"
}

ark_einat_list_wan_l3_devs() {
	local root_prefix="${ARK_ROOT:-}"
	local devs="" ifc l3d d=""
	if [ -z "$root_prefix" ] && command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		for ifc in wan wan2 wan3 wan4; do
			l3d="$(ubus call "network.interface.${ifc}" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
			[ -n "$l3d" ] || continue
			[ -d "/sys/class/net/${l3d}" ] || continue
			case " $devs " in
				*" $l3d "*) ;;
				*) devs="${devs:+$devs }$l3d" ;;
			esac
		done
	fi
	if [ -z "$devs" ] && [ -z "$root_prefix" ] && command -v ip >/dev/null 2>&1; then
		for d in $(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev" && $(i+1)!="") print $(i+1)}'); do
			[ -d "/sys/class/net/${d}" ] || continue
			case " $devs " in
				*" $d "*) ;;
				*) devs="${devs:+$devs }$d" ;;
			esac
		done
	fi
	if [ -z "$devs" ]; then
		local _proto _dev
		_proto="$(_ark_einat_uci get network.wan.proto 2>/dev/null || true)"
		if [ "$_proto" = "pppoe" ]; then
			devs="pppoe-wan"
		else
			_dev="$(_ark_einat_uci get network.wan.device 2>/dev/null || _ark_einat_uci get network.wan.ifname 2>/dev/null || true)"
			[ -n "$_dev" ] && devs="$_dev"
		fi
	fi
	[ -n "$devs" ] || devs="wan"
	printf '%s\n' "$devs"
}

_ark_einat_ipv4_mask_to_cidr() {
	local ip="$1" mask="$2"
	awk -v ip="$ip" -v m="$mask" 'BEGIN{
		n1=split(ip,a,"."); n2=split(m,b,".");
		if(n1!=4||n2!=4) exit 1;
		bits=0;
		for(i=1;i<=4;i++){
			v=b[i]+0;
			o[i]=0;
			p=128; ai=a[i]+0; bi=v;
			for(k=0;k<8;k++){
				abit=(ai>=p)?1:0; if(abit) ai-=p;
				bbit=(bi>=p)?1:0; if(bbit){ bi-=p; bits++; }
				if(abit && bbit) o[i]+=p;
				p=int(p/2);
			}
		}
		printf "%d.%d.%d.%d/%d\n", o[1], o[2], o[3], o[4], bits;
	}'
}

_ark_einat_ipv4_cidr_normalize() {
	local cidr="$1"
	awk -v cidr="$cidr" 'BEGIN{
		s=index(cidr,"/"); if(s<=1) exit 1;
		ip=substr(cidr,1,s-1); p=substr(cidr,s+1)+0;
		if(p<0||p>32) exit 1;
		if(split(ip,a,".")!=4) exit 1;
		rem=p;
		for(i=1;i<=4;i++){
			b=(rem>=8)?8:(rem>0?rem:0); rem-=b;
			m=(b==8)?255:(b==0?0:256-(2^(8-b)));
			ai=a[i]+0; mi=m; o[i]=0; bit=128;
			for(k=0;k<8;k++){
				ab=(ai>=bit)?1:0; if(ab) ai-=bit;
				mb=(mi>=bit)?1:0; if(mb) mi-=bit;
				if(ab && mb) o[i]+=bit;
				bit=int(bit/2);
			}
		}
		printf "%d.%d.%d.%d/%d\n", o[1], o[2], o[3], o[4], p;
	}'
}

ark_einat_list_lan_cidrs() {
	local root_prefix="${ARK_ROOT:-}"
	local cidrs="" c net ipaddr netmask _wg_a _wg_c
	if [ -z "$root_prefix" ] && command -v ip >/dev/null 2>&1; then
		for c in $(ip -4 route show proto kernel scope link 2>/dev/null | awk '$2=="dev" && ($3 ~ /^br-/ || $3 == "wg0") && $1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/[0-9]+$/ {print $1}'); do
			case " $cidrs " in
				*" $c "*) ;;
				*) cidrs="${cidrs:+$cidrs }$c" ;;
			esac
		done
	fi
	if [ -z "$cidrs" ]; then
		for net in $(_ark_einat_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p'); do
			case "$net" in
				loopback|wan*|wwan*|wg*|zt*|tun*|ark_*) continue ;;
			esac
			ipaddr="$(_ark_einat_uci get "network.${net}.ipaddr" 2>/dev/null || true)"
			netmask="$(_ark_einat_uci get "network.${net}.netmask" 2>/dev/null || true)"
			case "$ipaddr" in
				*/*)
					c="$(_ark_einat_ipv4_cidr_normalize "$ipaddr" 2>/dev/null || printf '%s' "$ipaddr")"
					;;
				*.*.*.*)
					[ -n "$netmask" ] || netmask="255.255.255.0"
					c="$(_ark_einat_ipv4_mask_to_cidr "$ipaddr" "$netmask" 2>/dev/null || true)"
					;;
				*)
					c=""
					;;
			esac
			[ -n "$c" ] || continue
			case " $cidrs " in
				*" $c "*) ;;
				*) cidrs="${cidrs:+$cidrs }$c" ;;
			esac
		done
	fi
	# Include wg0 WireGuard server LAN subnet when wg0 is configured and active
	if [ -n "$(_ark_einat_uci get network.wg0.proto 2>/dev/null || true)" ] && \
	   [ "$(_ark_einat_uci get network.wg0.disabled 2>/dev/null || echo 0)" != "1" ] && \
	   [ "$(_ark_einat_uci get network.wg0.auto 2>/dev/null || echo 1)" != "0" ]; then
		for _wg_a in $(_ark_einat_uci get network.wg0.addresses 2>/dev/null || _ark_einat_uci get network.wg0.ipaddr 2>/dev/null || true); do
			case "$_wg_a" in
				*.*.*.*/*) _wg_c="$(_ark_einat_ipv4_cidr_normalize "$_wg_a" 2>/dev/null || true)" ;;
				*) _wg_c="" ;;
			esac
			[ -n "$_wg_c" ] || continue
			case " $cidrs " in
				*" $_wg_c "*) ;;
				*) cidrs="${cidrs:+$cidrs }$_wg_c" ;;
			esac
		done
	fi
	[ -n "$cidrs" ] || cidrs="192.168.0.0/16 10.0.0.0/8 172.16.0.0/12"
	printf '%s\n' "$cidrs"
}

ark_einat_collect_reserved_ports() {
	local target_proto="${1:-udp}"
	local wan_z
	wan_z="$(ark_einat_wan_zone_name)"

	_ark_einat_uci show firewall 2>/dev/null | awk -v wan="$wan_z" -v proto="$target_proto" '
	function unq(s) {
		gsub(/[\047"]/, "", s)
		gsub(/^[ \t]+|[ \t]+$/, "", s)
		return s
	}
	function proto_match(p, tgt,    n, i, a, tok) {
		p = tolower(p)
		if (p == "" || p == "all" || p == "any" || p == "tcpudp") return 1
		n = split(p, a, /[ \t,]+/)
		for (i = 1; i <= n; i++) {
			tok = a[i]
			if (tok == tgt || tok == "all" || tok == "any" || tok == "tcpudp") return 1
		}
		return 0
	}
	function emit_ports(spec,    n, i, a, tok) {
		n = split(spec, a, /[ \t,]+/)
		for (i = 1; i <= n; i++) {
			tok = a[i]
			gsub(/:/, "-", tok)
			if (tok ~ /^[0-9]+(-[0-9]+)?$/) print tok
		}
	}
	/^firewall\.[^.=]+=(redirect|rule)$/ {
		eq = index($0, "=")
		sec = substr($0, 10, eq - 10)
		stype[sec] = substr($0, eq + 1)
		secs[sec] = 1
		next
	}
	/^firewall\.[^.=]+\.[^=]+=/ {
		rest = substr($0, 10)
		dot = index(rest, ".")
		sec = substr(rest, 1, dot - 1)
		kv = substr(rest, dot + 1)
		eq = index(kv, "=")
		key = substr(kv, 1, eq - 1)
		val = unq(substr(kv, eq + 1))
		if (key == "proto") {
			f_proto[sec] = (f_proto[sec] != "" ? f_proto[sec] " " : "") val
		} else if (key == "src") f_src[sec] = val
		else if (key == "dest") f_dest[sec] = val
		else if (key == "target") f_target[sec] = val
		else if (key == "enabled") f_enabled[sec] = val
		else if (key == "src_dport") f_src_dport[sec] = (f_src_dport[sec] != "" ? f_src_dport[sec] " " : "") val
		else if (key == "dest_port") f_dest_port[sec] = (f_dest_port[sec] != "" ? f_dest_port[sec] " " : "") val
	}
	END {
		for (sec in secs) {
			if (f_enabled[sec] == "0") continue
			if (f_src[sec] != wan) continue
			if (!proto_match(f_proto[sec], proto)) continue
			if (stype[sec] == "redirect") {
				if (toupper(f_target[sec]) == "SNAT") continue
				if (f_src_dport[sec] == "") continue
				emit_ports(f_src_dport[sec])
			} else if (stype[sec] == "rule") {
				if (f_dest[sec] != "") continue
				t = toupper(f_target[sec])
				if (t != "" && t != "ACCEPT") continue
				if (f_dest_port[sec] == "") continue
				emit_ports(f_dest_port[sec])
			}
		}
	}'

	if [ "$target_proto" = "udp" ]; then
		_ark_einat_uci show network 2>/dev/null | awk '
		function unq(s) {
			gsub(/[\047"]/, "", s)
			gsub(/^[ \t]+|[ \t]+$/, "", s)
			return s
		}
		/^network\.[^.=]+\.proto=/ {
			rest = substr($0, 9); dot = index(rest, "."); sec = substr(rest, 1, dot - 1)
			n_proto[sec] = unq(substr(rest, index(rest, "=") + 1))
		}
		/^network\.[^.=]+\.listen_port=/ {
			rest = substr($0, 9); dot = index(rest, "."); sec = substr(rest, 1, dot - 1)
			n_port[sec] = unq(substr(rest, index(rest, "=") + 1))
		}
		/^network\.[^.=]+\.disabled=/ {
			rest = substr($0, 9); dot = index(rest, "."); sec = substr(rest, 1, dot - 1)
			n_dis[sec] = unq(substr(rest, index(rest, "=") + 1))
		}
		END {
			for (sec in n_port) {
				if ((n_proto[sec] == "wireguard" || n_proto[sec] == "amneziawg") && n_dis[sec] != "1" && n_port[sec] ~ /^[0-9]+$/)
					print n_port[sec]
			}
		}'
	fi

	# Carve active UPnP / NAT-PMP / PCP leases to prevent collisions with einat port pool
	local lease_f
	lease_f="$(_ark_einat_uci get upnpd.config.upnp_lease_file 2>/dev/null || echo /var/run/miniupnpd.leases)"
	if [ -n "${ARK_ROOT:-}" ]; then
		case "$lease_f" in
			"${ARK_ROOT}"/*) ;;
			/*) lease_f="${ARK_ROOT}${lease_f}" ;;
		esac
	fi
	if [ -r "$lease_f" ]; then
		awk -F: -v proto="$target_proto" '
		tolower($1) == proto && $2 ~ /^[0-9]+$/ {
			p = $2 + 0
			if (p >= 1 && p <= 65535) print p
		}' "$lease_f" 2>/dev/null
	fi
}

ark_einat_compute_port_ranges() {
	local target_proto="${1:-udp}"
	local lo=10000 hi=65535 max_ranges=4 min_free=1024

	ark_einat_collect_reserved_ports "$target_proto" | awk \
		-v LO="$lo" -v HI="$hi" -v MAX_R="$max_ranges" -v MIN_F="$min_free" '
	{
		tok = $1
		if (tok ~ /^[0-9]+-[0-9]+$/) {
			split(tok, p, "-")
			a = p[1] + 0; b = p[2] + 0
		} else if (tok ~ /^[0-9]+$/) {
			a = tok + 0; b = a
		} else {
			next
		}
		if (a > b) { t = a; a = b; b = t }
		if (b < LO || a > HI) next
		if (a < LO) a = LO
		if (b > HI) b = HI
		n++
		rs[n] = a; re[n] = b
	}
	END {
		if (n == 0) {
			printf "[\"%d-%d\"]\n", LO, HI
			exit 0
		}
		# Insertion sort by (start, end) — POSIX/BusyBox awk safe (no gawk asort)
		for (i = 2; i <= n; i++) {
			ks = rs[i]; ke = re[i]; j = i - 1
			while (j >= 1 && (rs[j] > ks || (rs[j] == ks && re[j] > ke))) {
				rs[j + 1] = rs[j]; re[j + 1] = re[j]; j--
			}
			rs[j + 1] = ks; re[j + 1] = ke
		}
		# Merge overlapping or adjacent reserved intervals
		m = 1; ms[1] = rs[1]; me[1] = re[1]
		for (i = 2; i <= n; i++) {
			if (rs[i] <= me[m] + 1) {
				if (re[i] > me[m]) me[m] = re[i]
			} else {
				m++; ms[m] = rs[i]; me[m] = re[i]
			}
		}
		# Build complementary free intervals within [LO, HI]
		fn = 0; cur = LO
		for (i = 1; i <= m; i++) {
			if (ms[i] > cur) {
				fn++; fs[fn] = cur; fe[fn] = ms[i] - 1
			}
			cur = me[i] + 1
		}
		if (cur <= HI) {
			fn++; fs[fn] = cur; fe[fn] = HI
		}
		# Enforce einat.h MAX_PORT_RANGES (4) by dropping smallest free slices
		# so EVERY reserved port remains 100% excluded.
		while (fn > MAX_R) {
			min_idx = 1
			min_span = fe[1] - fs[1] + 1
			for (i = 2; i <= fn; i++) {
				span = fe[i] - fs[i] + 1
				if (span < min_span) {
					min_span = span; min_idx = i
				}
			}
			for (i = min_idx; i < fn; i++) {
				fs[i] = fs[i + 1]; fe[i] = fe[i + 1]
			}
			fn--
		}
		total_free = 0
		for (i = 1; i <= fn; i++) total_free += (fe[i] - fs[i] + 1)
		if (fn == 0 || total_free < MIN_F) {
			exit 1
		}
		printf "["
		for (i = 1; i <= fn; i++) {
			if (i > 1) printf ", "
			printf "\"%d-%d\"", fs[i], fe[i]
		}
		printf "]\n"
	}'
}

ark_einat_emit_dnat_srcnat_rules() {
	local target_proto="${1:-udp}"
	local wan_z
	wan_z="$(ark_einat_wan_zone_name)"

	_ark_einat_uci show firewall 2>/dev/null | awk -v wan="$wan_z" -v proto="$target_proto" '
	function unq(s) {
		gsub(/[\047"]/, "", s)
		gsub(/^[ \t]+|[ \t]+$/, "", s)
		return s
	}
	function proto_match(p, tgt,    n, i, a, tok) {
		p = tolower(p)
		if (p == "" || p == "all" || p == "any" || p == "tcpudp") return 1
		n = split(p, a, /[ \t,]+/)
		for (i = 1; i <= n; i++) {
			tok = a[i]
			if (tok == tgt || tok == "all" || tok == "any" || tok == "tcpudp") return 1
		}
		return 0
	}
	function valid_ipv4(ip,    n, i, o) {
		n = split(ip, o, ".")
		if (n != 4) return 0
		for (i = 1; i <= 4; i++) {
			if (o[i] !~ /^[0-9]+$/ || o[i] + 0 > 255) return 0
		}
		return 1
	}
	function valid_port_expr(expr,    p, a, b) {
		gsub(/:/, "-", expr)
		if (expr ~ /^[0-9]+$/) {
			a = expr + 0
			return (a >= 1 && a <= 65535) ? expr : ""
		}
		if (expr ~ /^[0-9]+-[0-9]+$/) {
			split(expr, p, "-")
			a = p[1] + 0; b = p[2] + 0
			if (a >= 1 && b <= 65535 && a <= b) return a "-" b
		}
		return ""
	}
	/^firewall\.[^.=]+=redirect$/ {
		eq = index($0, "=")
		sec = substr($0, 10, eq - 10)
		secs[sec] = 1
		next
	}
	/^firewall\.[^.=]+\.[^=]+=/ {
		rest = substr($0, 10)
		dot = index(rest, ".")
		sec = substr(rest, 1, dot - 1)
		kv = substr(rest, dot + 1)
		eq = index(kv, "=")
		key = substr(kv, 1, eq - 1)
		val = unq(substr(kv, eq + 1))
		if (key == "proto") f_proto[sec] = (f_proto[sec] != "" ? f_proto[sec] " " : "") val
		else if (key == "src") f_src[sec] = val
		else if (key == "target") f_target[sec] = val
		else if (key == "enabled") f_enabled[sec] = val
		else if (key == "dest_ip") f_dest_ip[sec] = val
		else if (key == "src_dport") f_src_dport[sec] = val
		else if (key == "dest_port") f_dest_port[sec] = val
	}
	END {
		for (sec in secs) {
			if (f_enabled[sec] == "0") continue
			if (f_src[sec] != wan) continue
			if (toupper(f_target[sec]) == "SNAT") continue
			if (!proto_match(f_proto[sec], proto)) continue
			ip = f_dest_ip[sec]
			if (!valid_ipv4(ip)) continue
			sd = f_src_dport[sec]
			dp = f_dest_port[sec]
			if (sd == "") continue
			if (dp != "" && dp != sd) continue
			nt = split(sd, toks, /[ \t,]+/)
			for (ti = 1; ti <= nt; ti++) {
				pexpr = valid_port_expr(toks[ti])
				if (pexpr == "") continue
				key = ip "|" proto "|" pexpr
				if (seen[key]++) continue
				printf "meta nfproto ipv4 ip saddr %s %s sport %s masquerade comment \"!ark: preserve DNAT %s port %s\"\n", ip, proto, pexpr, proto, pexpr
			}
		}
	}'
}

ark_einat_write_toml() {
	local mode="${1:-1}" toml_file="${2:-${ARK_ROOT:-}${ARK_EINAT_TOML_REL}}"
	local devs="" d udp_ranges_toml tcp_ranges_toml hairpin_en hairpin_line="" h_ifs="" h_d h_name
	devs="$(ark_einat_list_wan_l3_devs)"
	if ! udp_ranges_toml="$(ark_einat_compute_port_ranges udp)" || [ -z "$udp_ranges_toml" ]; then
		echo "einat-ebpf bloqueado: menos de 1024 portas UDP livres apos reservar DNAT/UPnP/WireGuard." >&2
		return 1
	fi
	hairpin_en="$(_ark_einat_uci get equipe_dashboard.nat.einat_hairpin 2>/dev/null || echo 0)"
	if [ "$hairpin_en" = "1" ]; then
		for h_d in "${ARK_ROOT:-}/sys/class/net"/br-*; do
			[ -d "$h_d" ] || continue
			h_name="${h_d##*/}"
			case "$h_name" in ''|*[!a-zA-Z0-9._:-]*) continue ;; esac
			h_ifs="${h_ifs:+${h_ifs}, }\"${h_name}\""
		done
		[ -n "$h_ifs" ] || h_ifs='"br-lan"'
		hairpin_line="hairpin_if = [${h_ifs}]"
	fi
	mkdir -p "$(dirname "$toml_file")" 2>/dev/null || true
	if [ "$mode" = "2" ] || [ "$mode" = "full" ]; then
		if ! tcp_ranges_toml="$(ark_einat_compute_port_ranges tcp)" || [ -z "$tcp_ranges_toml" ]; then
			echo "einat-ebpf bloqueado: menos de 1024 portas TCP livres apos reservar DNAT/UPnP." >&2
			return 1
		fi
		cat > "$toml_file" <<EOF
# Managed by ARK Router (Full Cone NAT eBPF — Mode 2: Full TCP+UDP+ICMP)
[defaults]
tcp_ranges = ${tcp_ranges_toml}
udp_ranges = ${udp_ranges_toml}
icmp_ranges = ["${ARK_EINAT_PORT_RANGE}"]
icmp_in_ranges = ["10000-19999"]
icmp_out_ranges = ["20000-65535"]
EOF
	else
		cat > "$toml_file" <<EOF
# Managed by ARK Router (Full Cone NAT eBPF — Mode 1: Hybrid UDP-Only + SFO TCP)
[defaults]
tcp_ranges = []
udp_ranges = ${udp_ranges_toml}
icmp_ranges = []
icmp_in_ranges = []
icmp_out_ranges = []
EOF
	fi
	for d in $devs; do
		case "$d" in ''|*[!a-zA-Z0-9._:-]*) continue ;; esac
		cat >> "$toml_file" <<EOF

[[interfaces]]
if_name = "${d}"
nat44 = true
prefer_tcx = true
bpf_loader = "aya"
EOF
		if [ -n "$hairpin_line" ]; then
			printf '%s\n' "$hairpin_line" >> "$toml_file"
		fi
	done
	return 0
}

ark_einat_clean_fw4_dropins() {
	local root_prefix="${ARK_ROOT:-}" f
	for f in "${root_prefix}/usr/share/nftables.d/chain-pre"/*/"${ARK_EINAT_DROPIN_NAME}" \
	         "${root_prefix}/usr/share/nftables.d/chain-pre"/*/10-ark-cone.nft; do
		[ -f "$f" ] && rm -f "$f" 2>/dev/null || true
	done
}

ark_einat_write_fw4_dropins() {
	local mode="${1:-0}"
	local root_prefix="${ARK_ROOT:-}"
	local wan_z cidrs cidr_csv="" c devs dev_csv="" d srcnat_dir fwd_dir dnat_udp dnat_tcp

	ark_einat_clean_fw4_dropins
	if [ "$mode" = "0" ] || [ "$mode" = "off" ]; then
		return 0
	fi

	wan_z="$(ark_einat_wan_zone_name)"
	devs="$(ark_einat_list_wan_l3_devs)"
	for d in $devs; do
		case "$d" in ''|*[!a-zA-Z0-9._:-]*) continue ;; esac
		dev_csv="${dev_csv:+${dev_csv}, }\"${d}\""
	done
	[ -n "$dev_csv" ] || return 1

	cidrs="$(ark_einat_list_lan_cidrs)"
	for c in $cidrs; do
		cidr_csv="${cidr_csv:+${cidr_csv}, }${c}"
	done

	srcnat_dir="${root_prefix}/usr/share/nftables.d/chain-pre/srcnat_${wan_z}"
	fwd_dir="${root_prefix}/usr/share/nftables.d/chain-pre/forward_${wan_z}"
	mkdir -p "$srcnat_dir" "$fwd_dir" 2>/dev/null || return 1

	dnat_udp="$(ark_einat_emit_dnat_srcnat_rules udp)"

	if [ "$mode" = "2" ] || [ "$mode" = "full" ]; then
		dnat_tcp="$(ark_einat_emit_dnat_srcnat_rules tcp)"
		{
			[ -n "$dnat_tcp" ] && printf '%s\n' "$dnat_tcp"
			[ -n "$dnat_udp" ] && printf '%s\n' "$dnat_udp"
			printf 'meta nfproto ipv4 oifname { %s } meta l4proto { tcp, udp, icmp } accept comment "!ark: delegate IPv4 NAT to einat-ebpf Full Cone (full)"\n' "$dev_csv"
		} > "${srcnat_dir}/${ARK_EINAT_DROPIN_NAME}"
		cat > "${fwd_dir}/${ARK_EINAT_DROPIN_NAME}" <<EOF
meta nfproto ipv4 iifname { ${dev_csv} } meta l4proto { tcp, udp, icmp } ip daddr { ${cidr_csv} } accept comment "!ark: allow einat-ebpf Full Cone inbound (full)"
EOF
	else
		{
			[ -n "$dnat_udp" ] && printf '%s\n' "$dnat_udp"
			printf 'meta nfproto ipv4 oifname { %s } meta l4proto udp accept comment "!ark: delegate IPv4 UDP NAT to einat-ebpf Full Cone (hybrid)"\n' "$dev_csv"
		} > "${srcnat_dir}/${ARK_EINAT_DROPIN_NAME}"
		cat > "${fwd_dir}/${ARK_EINAT_DROPIN_NAME}" <<EOF
meta nfproto ipv4 iifname { ${dev_csv} } meta l4proto udp ip daddr { ${cidr_csv} } accept comment "!ark: allow einat-ebpf Full Cone inbound UDP (hybrid)"
EOF
	fi
}

# Atomically sync srcnat + forward fw4 drop-ins with fw4 check and dual-file rollback.
# Returns: 0 = changed and valid (caller should reload fw4), 2 = unchanged, 1 = error (rolled back).
ark_einat_sync_fw4_dropins_checked() {
	local mode="${1:-1}" root_prefix="${ARK_ROOT:-}"
	local wan_z src_f fwd_f old_src old_fwd changed=0
	wan_z="$(ark_einat_wan_zone_name)"
	src_f="${root_prefix}/usr/share/nftables.d/chain-pre/srcnat_${wan_z}/${ARK_EINAT_DROPIN_NAME}"
	fwd_f="${root_prefix}/usr/share/nftables.d/chain-pre/forward_${wan_z}/${ARK_EINAT_DROPIN_NAME}"
	old_src="${root_prefix}/tmp/ark-einat-srcnat.$$.prev"
	old_fwd="${root_prefix}/tmp/ark-einat-fwd.$$.prev"
	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
	[ -f "$src_f" ] && cp -f "$src_f" "$old_src" 2>/dev/null || rm -f "$old_src" 2>/dev/null || true
	[ -f "$fwd_f" ] && cp -f "$fwd_f" "$old_fwd" 2>/dev/null || rm -f "$old_fwd" 2>/dev/null || true
	if ! ark_einat_write_fw4_dropins "$mode" >/dev/null 2>&1; then
		[ -f "$old_src" ] && { mkdir -p "$(dirname "$src_f")" 2>/dev/null || true; mv -f "$old_src" "$src_f" 2>/dev/null || true; } || rm -f "$src_f" 2>/dev/null || true
		[ -f "$old_fwd" ] && { mkdir -p "$(dirname "$fwd_f")" 2>/dev/null || true; mv -f "$old_fwd" "$fwd_f" 2>/dev/null || true; } || rm -f "$fwd_f" 2>/dev/null || true
		rm -f "$old_src" "$old_fwd" 2>/dev/null || true
		return 1
	fi
	if [ ! -f "$old_src" ] || ! cmp -s "$old_src" "$src_f" 2>/dev/null || \
	   [ ! -f "$old_fwd" ] || ! cmp -s "$old_fwd" "$fwd_f" 2>/dev/null; then
		changed=1
	fi
	if [ "$changed" = "1" ] && [ -z "$root_prefix" ] && command -v fw4 >/dev/null 2>&1; then
		if ! fw4 check >/dev/null 2>&1; then
			[ -f "$old_src" ] && mv -f "$old_src" "$src_f" 2>/dev/null || rm -f "$src_f" 2>/dev/null || true
			[ -f "$old_fwd" ] && mv -f "$old_fwd" "$fwd_f" 2>/dev/null || rm -f "$fwd_f" 2>/dev/null || true
			rm -f "$old_src" "$old_fwd" 2>/dev/null || true
			return 1
		fi
	fi
	rm -f "$old_src" "$old_fwd" 2>/dev/null || true
	[ "$changed" = "1" ] && return 0 || return 2
}

ark_einat_apply() {
	local mode="${1:-0}"
	if [ -x "${ARK_ROOT:-}/usr/sbin/ark-coned" ] && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/ark-cone.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/ark-cone.sh"
		[ "$mode" = "2" ] && mode="1"
		ark_cone_apply "$mode"
		return $?
	fi
	local root_prefix="${ARK_ROOT:-}"
	local init_ark="${root_prefix}/etc/init.d/ark-einat"
	local mode_name="off"

	case "$mode" in
		0|off) mode="0"; mode_name="off" ;;
		1|hybrid) mode="1"; mode_name="hybrid" ;;
		2|full) mode="2"; mode_name="full" ;;
		*) echo "Modo einat inválido: $mode (use 0, 1 ou 2)" >&2; return 2 ;;
	esac

	_ark_einat_uci set equipe_dashboard.nat=nat

	if [ "$mode" = "0" ]; then
		ark_einat_clean_fw4_dropins
		_ark_einat_uci set equipe_dashboard.nat.einat_enabled='0'
		_ark_einat_uci set equipe_dashboard.nat.einat_mode='off'
		_ark_einat_uci set equipe_dashboard.nat.fullcone_mode='0'
		_ark_einat_uci commit equipe_dashboard 2>/dev/null || true
		if [ -z "$root_prefix" ]; then
			[ -x "$init_ark" ] && "$init_ark" stop >/dev/null 2>&1 || true
			[ -x "$init_ark" ] && "$init_ark" disable >/dev/null 2>&1 || true
			killall einat >/dev/null 2>&1 || true
		fi
		rm -f "${root_prefix}${ARK_EINAT_TOML_REL}" 2>/dev/null || true
		command -v ark_fw4_reload_preserving_upnp >/dev/null 2>&1 && ark_fw4_reload_preserving_upnp
		return 0
	fi

	# Fail-closed guard: NEVER bypass fw4 masquerade without einat binary + kernel BTF!
	if ! ark_has_einat_ebpf; then
		echo "einat-ebpf indisponível: requer binário /usr/bin/einat e kernel com BTF (/sys/kernel/btf/vmlinux)." >&2
		return 2
	fi

	# V-P0-4: Block einat activation under Double NAT (private RFC1918 WAN) unless explicitly allowed,
	# preventing upstream L2 peers from bypassing einat and reaching LAN hosts via forward_wan.
	if [ "${ARK_EINAT_ALLOW_DOUBLE_NAT:-0}" != "1" ] && command -v ark_wan_ipv4_get >/dev/null 2>&1 && command -v ark_classify_ipv4_scope >/dev/null 2>&1; then
		local _w_ip _w_sc
		_w_ip="$(ark_wan_ipv4_get 2>/dev/null || true)"
		_w_sc="$(ark_classify_ipv4_scope "$_w_ip" 2>/dev/null || echo none)"
		if [ "$_w_sc" = "private" ]; then
			echo "Full Cone NAT (einat-ebpf) bloqueado em Double NAT (WAN privada ${_w_ip}): exporia a LAN a hosts da rede upstream. Coloque a ONT/modem em modo Bridge ou defina ARK_EINAT_ALLOW_DOUBLE_NAT=1." >&2
			return 2
		fi
	fi

	ark_einat_write_toml "$mode" "${root_prefix}${ARK_EINAT_TOML_REL}" || {
		echo "Falha ao gerar configuração do einat-ebpf." >&2
		return 1
	}

	ark_einat_write_fw4_dropins "$mode" || {
		ark_einat_clean_fw4_dropins
		echo "Falha ao gravar regras fw4 do einat-ebpf." >&2
		return 1
	}

	# Validate fw4 ruleset syntax BEFORE touching runtime NAT
	if [ -z "$root_prefix" ] && command -v fw4 >/dev/null 2>&1; then
		if ! fw4 check >/dev/null 2>&1; then
			ark_einat_clean_fw4_dropins
			echo "Validação fw4 falhou para as regras do einat-ebpf; alteração revertida com segurança." >&2
			return 1
		fi
	fi

	_ark_einat_uci set equipe_dashboard.nat.einat_enabled='1'
	_ark_einat_uci set "equipe_dashboard.nat.einat_mode=$mode_name"
	_ark_einat_uci set "equipe_dashboard.nat.fullcone_mode=$mode"
	_ark_einat_uci commit equipe_dashboard 2>/dev/null || true

	# Start einat BEFORE reloading fw4 so TCX hooks are live before masquerade yields (zero blackhole)
	if [ -z "$root_prefix" ]; then
		if [ -x "$init_ark" ]; then
			"$init_ark" enable >/dev/null 2>&1 || true
			"$init_ark" restart >/dev/null 2>&1 || true
		fi
		local _wait=0 _alive=0
		while [ "$_wait" -lt 4 ]; do
			if pidof einat >/dev/null 2>&1; then
				_alive=1
				break
			fi
			sleep 1
			_wait=$((_wait + 1))
		done
		if [ "$_alive" -ne 1 ]; then
			# Immediate fail-closed rollback so the router NEVER loses IPv4 NAT
			ark_einat_clean_fw4_dropins
			_ark_einat_uci set equipe_dashboard.nat.einat_enabled='0'
			_ark_einat_uci set equipe_dashboard.nat.einat_mode='off'
			_ark_einat_uci set equipe_dashboard.nat.fullcone_mode='0'
			_ark_einat_uci commit equipe_dashboard 2>/dev/null || true
			[ -x "$init_ark" ] && "$init_ark" stop >/dev/null 2>&1 || true
			[ -x "$init_ark" ] && "$init_ark" disable >/dev/null 2>&1 || true
			command -v ark_fw4_reload_preserving_upnp >/dev/null 2>&1 && ark_fw4_reload_preserving_upnp
			echo "einat-ebpf não permaneceu ativo (verifique /sys/kernel/btf/vmlinux e logread); NAT padrão restaurado." >&2
			return 1
		fi
	fi

	command -v ark_fw4_reload_preserving_upnp >/dev/null 2>&1 && ark_fw4_reload_preserving_upnp
	return 0
}
