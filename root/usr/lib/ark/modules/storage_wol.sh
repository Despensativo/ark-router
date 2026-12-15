#!/bin/sh
# /usr/lib/ark/modules/storage_wol.sh - ARK Router KSMBD (SMB 3.1.1 USB File Server) & Wake-on-LAN Module
# Ported from Acer Predator Connect T7 & adapted for universal OpenWrt (fw4/nftables & fw3/iptables, apk & opkg).
# 100% POSIX /bin/ash compliant.

[ -z "${_ARK_STORAGE_WOL_SH_LOADED:-}" ] || return 0
_ARK_STORAGE_WOL_SH_LOADED=1

# ---------------------------------------------------------------------------
# 1. KSMBD Safety Guard: Strict Bus & Partition Validation (Anti-MTD/UBI/eMMC/NVMe/Rootfs)
# ---------------------------------------------------------------------------
is_safe_usb_partition() {
	local dev="$1"
	local bname="" parent="" _rest="" _p_num="" _nv1="" _nv2="" _m_num=""
	local sys_root="" sys_path="" parent_sys="" dev_real="" rem_val="" is_removable=0 is_usb_bus=0
	local partname="" dtype="" mounts_file="" swaps_file="" cmdline_file="" bf="" bf_val=""
	[ -n "$dev" ] || return 1

	bname="${dev#/dev/}"
	[ "$bname" != "$dev" ] || return 1

	# Strict partition name validation (zero trailing garbage allowed) + parent disk resolution
	case "$bname" in
		sd[a-z][0-9]*)
			_rest="${bname#sd?}"
			case "$_rest" in ''|*[!0-9]*) return 1 ;; esac
			parent="${bname%"$_rest"}"
			;;
		nvme[0-9]*n[0-9]*p[0-9]*)
			_p_num="${bname##*p}"
			parent="${bname%p*}"
			case "$_p_num" in ''|*[!0-9]*) return 1 ;; esac
			case "$parent" in
				nvme[0-9]*n[0-9]*)
					_nv1="${parent#nvme}"; _nv1="${_nv1%n*}"
					_nv2="${parent#*n}"
					case "$_nv1" in ''|*[!0-9]*) return 1 ;; esac
					case "$_nv2" in ''|*[!0-9]*) return 1 ;; esac
					;;
				*) return 1 ;;
			esac
			;;
		mmcblk[0-9]*p[0-9]*)
			_p_num="${bname##*p}"
			parent="${bname%p*}"
			case "$_p_num" in ''|*[!0-9]*) return 1 ;; esac
			_m_num="${parent#mmcblk}"
			case "$_m_num" in ''|*[!0-9]*) return 1 ;; esac
			;;
		*)
			return 1
			;;
	esac

	# Require real non-symlink block device on real hardware (and reject symlinks in sandbox)
	if [ -z "${ARK_ROOT:-}" ]; then
		[ -b "$dev" ] && [ ! -L "$dev" ] || return 1
		sys_root="/sys"
	else
		if [ -e "${ARK_ROOT}${dev}" ] && [ -L "${ARK_ROOT}${dev}" ]; then
			return 1
		fi
		[ -d "${ARK_ROOT}/sys/class/block" ] && sys_root="${ARK_ROOT}/sys"
	fi

	# Sysfs bus, eMMC, PARTNAME, removable/USB confirmation & loop backing checks
	if [ -n "$sys_root" ]; then
		[ -e "$sys_root/class/block/$bname" ] || return 1
		sys_path="$(readlink -f "$sys_root/class/block/$bname" 2>/dev/null || readlink "$sys_root/class/block/$bname" 2>/dev/null || true)"
		case "$sys_path" in
			*mtd*|*ubi*|*rom*|*boot*|*kernel*|*rootfs*|*zram*|*loop*|*dm-*|*md[0-9]*|*nbd*|*ram[0-9]*)
				return 1
				;;
		esac

		# Block soldered eMMC hardware unconditionally (boot0/boot1 partitions or MMC device type)
		parent_sys="$sys_root/class/block/$parent"
		if [ -e "$sys_root/class/block/${parent}boot0" ] || [ -e "$sys_root/class/block/${parent}boot1" ]; then
			return 1
		fi
		if [ -r "$parent_sys/device/type" ]; then
			read -r dtype < "$parent_sys/device/type" 2>/dev/null || dtype=""
			[ "$dtype" = "MMC" ] && return 1
		fi

		# Block firmware/bootloader/OS GPT & eMMC PARTNAMEs
		if [ -r "$sys_root/class/block/$bname/uevent" ]; then
			partname="$(awk -F= '$1 == "PARTNAME" {print tolower($2); exit}' "$sys_root/class/block/$bname/uevent" 2>/dev/null || true)"
			case "$partname" in
				*u-boot*|*uboot*|bl2*|*fip*|*factory*|*art*|*kernel*|*rootfs*|*boot*|*efi*|*recovery*|*nvram*|*persist*|*reserved*|*sbl*|*tz*|*rpm*|*cdt*|*mibib*|*appsbl*|*qsee*|*devcfg*|*xbl*|*ddr*|*misc*|*caldata*|*firmware*|*overlay*|*swap*)
					return 1
					;;
			esac
		fi

		# Require explicit removable=1 OR USB bus confirmation (blocks internal eMMC/SD/NVMe/SATA)
		if [ -r "$parent_sys/removable" ]; then
			read -r rem_val < "$parent_sys/removable" 2>/dev/null || rem_val=""
			[ "$rem_val" = "1" ] && is_removable=1
		fi
		dev_real="$(readlink -f "$parent_sys/device" 2>/dev/null || readlink "$parent_sys/device" 2>/dev/null || true)"
		case "${sys_path} ${dev_real}" in
			*/usb[0-9]*/*|*/usb/*|*usb-storage*|*uas*)
				is_usb_bus=1
				;;
		esac
		if [ "$is_usb_bus" != "1" ] && [ "$is_removable" != "1" ]; then
			return 1
		fi

		# Reject if any loop device is backed by this partition or its parent disk (e.g. /dev/loop0 overlay)
		for bf in "$sys_root"/block/loop*/loop/backing_file; do
			[ -r "$bf" ] || continue
			read -r bf_val < "$bf" 2>/dev/null || bf_val=""
			case "$bf_val" in
				"$dev"|"/dev/${parent}"|"/dev/${parent}"[0-9]*|"/dev/${parent}p"[0-9]*)
					return 1
					;;
			esac
		done
	else
		# Sandbox without mocked /sys/class/block: allow only sd[a-z][0-9]+ by default
		case "$bname" in
			sd[a-z][0-9]*) ;;
			*) return 1 ;;
		esac
	fi

	# Reject if kernel cmdline root= references this parent disk
	cmdline_file="${ARK_ROOT:-}/proc/cmdline"
	if [ -r "$cmdline_file" ]; then
		if grep -Eq "(^|[[:space:]])root=/dev/${parent}([p0-9]|$|[[:space:]])" "$cmdline_file" 2>/dev/null; then
			return 1
		fi
	fi

	# Never touch any device mounted on critical system paths, OR sibling of any boot/root/overlay disk
	mounts_file="${ARK_ROOT:-}/proc/mounts"
	if [ -r "$mounts_file" ]; then
		if awk -v d="$dev" -v p="/dev/$parent" '
			{
				mdev = $1; mmp = $2
				if (mdev == d) {
					if (mmp == "/" || mmp == "/rom" || mmp == "/overlay" || mmp == "/boot" || index(mmp, "/boot/") == 1 || mmp == "/etc" || mmp == "/usr" || mmp == "/var" || mmp == "/tmp" || mmp == "/sbin" || mmp == "/bin" || mmp == "/lib") {
						bad = 1; exit
					}
				}
				if (mdev == p || index(mdev, p) == 1) {
					rest = substr(mdev, length(p) + 1)
					if (rest == "" || rest ~ /^p?[0-9]+$/) {
						if (mmp == "/" || mmp == "/rom" || mmp == "/overlay" || mmp == "/boot" || index(mmp, "/boot/") == 1) {
							bad = 1; exit
						}
					}
				}
			}
			END { exit (bad ? 0 : 1) }
		' "$mounts_file" 2>/dev/null; then
			return 1
		fi
	fi

	# Never format/touch active swap partitions
	swaps_file="${ARK_ROOT:-}/proc/swaps"
	if [ -r "$swaps_file" ]; then
		if awk -v d="$dev" 'NR > 1 && $1 == d { bad = 1; exit } END { exit (bad ? 0 : 1) }' "$swaps_file" 2>/dev/null; then
			return 1
		fi
	fi

	return 0
}

_stg_now_ms() {
	if [ -r /proc/uptime ]; then
		awk '{printf "%.0f\n", $1 * 1000}' /proc/uptime 2>/dev/null && return 0
	fi
	printf '%s000\n' "$(date +%s 2>/dev/null || printf '0')"
}

_stg_ipv4_broadcast_from_prefix() {
	local ip="$1" pfx="${2:-24}"
	awk -v ip="$ip" -v p="$pfx" '
	BEGIN {
		n = split(ip, o, ".")
		if (n != 4) exit 1
		p = p + 0
		if (p < 0 || p > 32) p = 24
		for (i = 1; i <= 4; i++) {
			bits = p - ((i - 1) * 8)
			if (bits >= 8) mask = 255
			else if (bits <= 0) mask = 0
			else {
				host_bits = 8 - bits
				pow2 = 1
				for (k = 0; k < host_bits; k++) pow2 *= 2
				mask = 256 - pow2
			}
			inv = 255 - mask
			# bitwise OR of o[i] and inv without GNU or()
			v = o[i] + 0; m = inv; out = 0; bit = 1
			for (b = 0; b < 8; b++) {
				vb = v % 2; mb = m % 2
				if (vb || mb) out += bit
				v = int(v / 2); m = int(m / 2); bit *= 2
			}
			res[i] = out
		}
		printf "%d.%d.%d.%d", res[1], res[2], res[3], res[4]
	}' 2>/dev/null
}

_stg_netmask_to_prefix() {
	awk -v nm="$1" '
	BEGIN {
		n = split(nm, o, ".")
		if (n != 4) { print 24; exit }
		c = 0
		for (i = 1; i <= 4; i++) {
			v = o[i] + 0
			for (b = 0; b < 8; b++) {
				if (v % 2 == 1) c++
				v = int(v / 2)
			}
		}
		print c
	}' 2>/dev/null
}

_stg_runtime_lan_net() {
	local lan_iface="" lan_ip="" brd_ip="" pfx="24" u_json="" ip_line=""
	lan_iface="$(uci -q get network.lan.device 2>/dev/null || uci -q get network.lan.ifname 2>/dev/null || printf 'br-lan')"
	[ -n "$lan_iface" ] || lan_iface="br-lan"

	if [ -z "${ARK_ROOT:-}" ]; then
		if command -v ip >/dev/null 2>&1; then
			ip_line="$(ip -4 -o addr show dev "$lan_iface" scope global 2>/dev/null | head -n 1 || true)"
			if [ -n "$ip_line" ]; then
				lan_ip="$(printf '%s\n' "$ip_line" | awk '{for(i=1;i<=NF;i++) if($i=="inet"){split($(i+1),a,"/"); print a[1]; exit}}')"
				pfx="$(printf '%s\n' "$ip_line" | awk '{for(i=1;i<=NF;i++) if($i=="inet"){split($(i+1),a,"/"); print (a[2]!=""?a[2]:24); exit}}')"
				brd_ip="$(printf '%s\n' "$ip_line" | awk '{for(i=1;i<=NF;i++) if($i=="brd"){print $(i+1); exit}}')"
			fi
		fi
		if [ -z "$lan_ip" ] && command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
			u_json="$(ubus call network.interface.lan status 2>/dev/null || true)"
			if [ -n "$u_json" ]; then
				lan_ip="$(printf '%s' "$u_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
				pfx="$(printf '%s' "$u_json" | jsonfilter -e '@["ipv4-address"][0].mask' 2>/dev/null || printf '24')"
			fi
		fi
	fi

	if [ -z "$lan_ip" ]; then
		lan_ip="$(uci -q get network.lan.ipaddr 2>/dev/null || printf '192.168.1.1')"
		local nm
		nm="$(uci -q get network.lan.netmask 2>/dev/null || printf '255.255.255.0')"
		pfx="$(_stg_netmask_to_prefix "$nm")"
	fi
	[ -n "$lan_ip" ] || lan_ip="192.168.1.1"
	case "$pfx" in ''|*[!0-9]*) pfx="24" ;; esac
	if [ -z "$brd_ip" ]; then
		brd_ip="$(_stg_ipv4_broadcast_from_prefix "$lan_ip" "$pfx" || true)"
	fi
	[ -n "$brd_ip" ] || brd_ip="192.168.1.255"
	printf '%s|%s|%s\n' "$lan_iface" "$lan_ip" "$brd_ip"
}

ksmbd_ensure_config() {
	local cfg_dir="${ARK_ROOT}/etc/config"
	local ksmbd_dir="${ARK_ROOT}/etc/ksmbd"
	mkdir -p "$cfg_dir" "$ksmbd_dir" 2>/dev/null || true
	if [ ! -f "$cfg_dir/ksmbd" ]; then
		cat << 'EOF' > "$cfg_dir/ksmbd"
config globals
	option workgroup 'WORKGROUP'
	option description 'ARK Router SMB Server'
	option interface 'lan'
	option guest_ok '0'
	option smbv1_legacy '0'
EOF
	fi
	if ! uci -q get ksmbd.@globals[0] >/dev/null 2>&1; then
		uci -q add ksmbd globals >/dev/null 2>&1 || true
		uci -q set ksmbd.@globals[0].workgroup='WORKGROUP'
		uci -q set ksmbd.@globals[0].description='ARK Router SMB Server'
		uci -q set ksmbd.@globals[0].interface='lan'
		uci -q set ksmbd.@globals[0].guest_ok='0'
		uci -q set ksmbd.@globals[0].smbv1_legacy='0'
		uci -q commit ksmbd 2>/dev/null || true
	fi
}

ksmbd_get_user_perm() {
	local user="$1"
	local meta="${ARK_ROOT}/etc/ksmbd/ark_users_meta"
	local perm=""
	if [ -f "$meta" ]; then
		perm="$(awk -F: -v u="$user" '$1 == u {print $2; exit}' "$meta" 2>/dev/null || true)"
	fi
	case "$perm" in
		ro|rw) printf '%s' "$perm" ;;
		*) printf 'rw' ;;
	esac
}

ksmbd_set_user_perm() {
	local user="$1"
	local perm="$2"
	local meta="${ARK_ROOT}/etc/ksmbd/ark_users_meta"
	local tmp="${ARK_ROOT}/tmp/ark_users_meta.$$"
	mkdir -p "${ARK_ROOT}/etc/ksmbd" "${ARK_ROOT}/tmp" 2>/dev/null || true
	if [ -f "$meta" ]; then
		awk -F: -v u="$user" '$1 != u && NF >= 2 {print $1 ":" $2}' "$meta" > "$tmp" 2>/dev/null || true
	else
		: > "$tmp"
	fi
	printf '%s:%s\n' "$user" "$perm" >> "$tmp"
	mv "$tmp" "$meta" 2>/dev/null || true
}

ksmbd_del_user_perm() {
	local user="$1"
	local meta="${ARK_ROOT}/etc/ksmbd/ark_users_meta"
	local tmp="${ARK_ROOT}/tmp/ark_users_meta.$$"
	[ -f "$meta" ] || return 0
	mkdir -p "${ARK_ROOT}/tmp" 2>/dev/null || true
	awk -F: -v u="$user" '$1 != u && NF >= 2 {print $1 ":" $2}' "$meta" > "$tmp" 2>/dev/null || true
	mv "$tmp" "$meta" 2>/dev/null || true
}

ksmbd_has_valid_users() {
	local db_file="${ARK_ROOT}/etc/ksmbd/ksmbdpwd.db"
	[ -s "$db_file" ] || return 1
	if [ -n "${ARK_ROOT:-}" ]; then
		awk -F: 'NF >= 2 && $1 != "" && $2 != "" {found=1; exit} END {exit !found}' "$db_file" 2>/dev/null
	else
		awk -F: 'NF >= 2 && $1 != "" && $2 != "" && $2 != "configured" {found=1; exit} END {exit !found}' "$db_file" 2>/dev/null
	fi
}

ksmbd_apply_conf_acls() {
	local conf_link="${ARK_ROOT}/etc/ksmbd/ksmbd.conf"
	local conf_file="" tmp_conf=""
	if [ -e "$conf_link" ] || [ -L "$conf_link" ]; then
		conf_file="$(readlink -f "$conf_link" 2>/dev/null || printf '%s' "$conf_link")"
	fi
	[ -n "$conf_file" ] && [ -f "$conf_file" ] || return 0

	local ro_users="" rw_users="" u p
	local db="${ARK_ROOT}/etc/ksmbd/ksmbdpwd.db"
	if [ -f "$db" ]; then
		for u in $(awk -F: -v is_sb="${ARK_ROOT:+1}" 'NF >= 2 && $1 != "" && (is_sb == "1" || ($2 != "" && $2 != "configured")) {print $1}' "$db" 2>/dev/null); do
			[ -n "$u" ] || continue
			p="$(ksmbd_get_user_perm "$u")"
			if [ "$p" = "ro" ]; then
				ro_users="${ro_users:+$ro_users }$u"
			else
				rw_users="${rw_users:+$rw_users }$u"
			fi
		done
	fi

	mkdir -p "${ARK_ROOT}/tmp" 2>/dev/null || true
	tmp_conf="${ARK_ROOT}/tmp/ark_ksmbd_conf.$$"
	KSMBD_RO_USERS="$ro_users" KSMBD_RW_USERS="$rw_users" awk '
	function emit_acls() {
		if (!in_share) return
		printf "\tveto files = /ark-netwatch/\n"
		if (ro != "") printf "\tread list = %s\n", ro
		if (rw != "") printf "\twrite list = %s\n", rw
	}
	BEGIN {
		ro = ENVIRON["KSMBD_RO_USERS"]
		rw = ENVIRON["KSMBD_RW_USERS"]
		in_share = 0
	}
	/^[[:space:]]*\[[^]]+\][[:space:]]*$/ {
		emit_acls()
		sec = $0
		gsub(/^[[:space:]]*\[|\][[:space:]]*$/, "", sec)
		in_share = (tolower(sec) != "global") ? 1 : 0
		print
		next
	}
	in_share && /^[[:space:]]*(read list|write list|veto files)[[:space:]]*=/ {
		next
	}
	{ print }
	END { emit_acls() }
	' "$conf_file" > "$tmp_conf" 2>/dev/null || { rm -f "$tmp_conf" 2>/dev/null || true; return 0; }

	if [ -s "$tmp_conf" ]; then
		mv -f "$tmp_conf" "$conf_file" 2>/dev/null || rm -f "$tmp_conf" 2>/dev/null || true
		chmod 644 "$conf_file" 2>/dev/null || true
		if [ -z "${ARK_ROOT:-}" ] && running ksmbd; then
			if command -v ksmbd.control >/dev/null 2>&1; then
				ksmbd.control -r >/dev/null 2>&1 || killall -HUP ksmbd.mountd 2>/dev/null || true
			else
				killall -HUP ksmbd.mountd 2>/dev/null || true
			fi
		fi
	else
		rm -f "$tmp_conf" 2>/dev/null || true
	fi
}

ksmbd_cleanup_firewall() {
	local z cur_rule changed=0
	for z in wan guest iot; do
		cur_rule="$(uci -q get "firewall.ark_ksmbd_${z}" 2>/dev/null || true)"
		if [ -n "$cur_rule" ]; then
			uci -q delete "firewall.ark_ksmbd_${z}" 2>/dev/null || true
			changed=1
		fi
	done
	if [ "$changed" = "1" ]; then
		uci -q commit firewall 2>/dev/null || true
		if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ]; then
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		fi
	fi
}

ksmbd_sync_shares() {
	ksmbd_ensure_config
	local guest_ok
	guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '0')"
	local guest_str="no"
	[ "$guest_ok" = "1" ] && guest_str="yes"

	# Build read_list, write_list and valid users from real registered users
	local ro_users="" rw_users="" all_users="" u p
	local db="${ARK_ROOT}/etc/ksmbd/ksmbdpwd.db"
	if [ -f "$db" ]; then
		for u in $(awk -F: -v is_sb="${ARK_ROOT:+1}" 'NF >= 2 && $1 != "" && (is_sb == "1" || ($2 != "" && $2 != "configured")) {print $1}' "$db" 2>/dev/null); do
			[ -n "$u" ] || continue
			all_users="${all_users:+$all_users }$u"
			p="$(ksmbd_get_user_perm "$u")"
			if [ "$p" = "ro" ]; then
				ro_users="${ro_users:+$ro_users }$u"
			else
				rw_users="${rw_users:+$rw_users }$u"
			fi
		done
	fi

	# Fail-closed read_only policy:
	# Stock OpenWrt /etc/init.d/ksmbd ignores UCI read_list/write_list, so whenever any RO user exists,
	# set read_only=yes in UCI (fail-closed) and inject write list / read list into ksmbd.conf via ksmbd_apply_conf_acls().
	local share_ro="no" share_force_root="1"
	if [ -n "$ro_users" ]; then
		share_ro="yes"
		if [ -z "$rw_users" ] && [ "$guest_str" = "no" ]; then
			share_force_root="0"
		fi
	fi

	# Clear existing auto-synced shares and rebuild from mounted /mnt/* drives
	while uci -q get ksmbd.@share[0] >/dev/null 2>&1; do
		uci -q delete ksmbd.@share[0] 2>/dev/null || break
	done

	local mnt_base="${ARK_ROOT}/mnt"
	local mounts_file="${ARK_ROOT}/proc/mounts"
	[ -r "$mounts_file" ] || { [ -z "${ARK_ROOT:-}" ] && mounts_file="/proc/mounts" || mounts_file=""; }
	local d bname mdev sec_id
	if [ -d "$mnt_base" ]; then
		for d in "$mnt_base"/*; do
			[ -d "$d" ] || continue
			bname="$(basename "$d")"
			[ "$bname" != "*" ] || continue
			# Em roteador real, compartilha SOMENTE pontos efetivamente montados de partições USB seguras
			if [ -z "$ARK_ROOT" ]; then
				[ -n "$mounts_file" ] || continue
				mdev="$(awk -v m="/mnt/$bname" '$2 == m {print $1; exit}' "$mounts_file" 2>/dev/null || true)"
				[ -n "$mdev" ] && is_safe_usb_partition "$mdev" || continue
			fi
			chmod 0777 "$d" 2>/dev/null || true
			sec_id="$(uci -q add ksmbd share 2>/dev/null || true)"
			if [ -n "$sec_id" ]; then
				uci -q set "ksmbd.$sec_id.name=$bname"
				uci -q set "ksmbd.$sec_id.path=/mnt/$bname"
				uci -q set "ksmbd.$sec_id.read_only=$share_ro"
				uci -q set "ksmbd.$sec_id.guest_ok=$guest_str"
				uci -q set "ksmbd.$sec_id.create_mask=0777"
				uci -q set "ksmbd.$sec_id.dir_mask=0777"
				uci -q set "ksmbd.$sec_id.force_root=$share_force_root"
				if [ "$guest_str" = "no" ] && [ -n "$all_users" ]; then
					uci -q set "ksmbd.$sec_id.users=$all_users"
				fi
				[ -n "$ro_users" ] && uci -q set "ksmbd.$sec_id.read_list=$ro_users"
				[ -n "$rw_users" ] && uci -q set "ksmbd.$sec_id.write_list=$rw_users"
			fi
		done
	fi

	uci -q commit ksmbd 2>/dev/null || true
	return 0
}

ksmbd_sync_firewall() {
	local zone="$1"
	local allow="$2"
	local rule_name="ark_ksmbd_${zone}"
	case "$zone" in
		guest|iot|wan) ;;
		*) return 0 ;;
	esac

	if [ "$allow" = "1" ]; then
		uci -q set "firewall.$rule_name=rule"
		uci -q set "firewall.$rule_name.name=Allow-KSMBD-${zone}"
		uci -q set "firewall.$rule_name.src=$zone"
		uci -q set "firewall.$rule_name.proto=tcp"
		uci -q set "firewall.$rule_name.dest_port=445 139"
		uci -q set "firewall.$rule_name.target=ACCEPT"
		uci -q set "firewall.$rule_name.enabled=1"
	else
		uci -q delete "firewall.$rule_name" 2>/dev/null || true
	fi
	uci -q commit firewall 2>/dev/null || true
	if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/firewall ]; then
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
}

ksmbd_status_json() {
	# Readonly query: NEVER call ksmbd_ensure_config / uci commit here (STG-04)
	local is_inst=false is_run=false is_en=false is_keepalive=false
	installed ksmbd && is_inst=true
	running ksmbd && is_run=true
	if [ -x "${ARK_ROOT}/etc/init.d/ksmbd" ]; then
		"${ARK_ROOT}/etc/init.d/ksmbd" enabled >/dev/null 2>&1 && is_en=true
	elif [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ksmbd ]; then
		/etc/init.d/ksmbd enabled >/dev/null 2>&1 && is_en=true
	fi
	if [ -f "${ARK_ROOT}/etc/crontabs/root" ] && grep -q "ark-ksmbd-keepalive" "${ARK_ROOT}/etc/crontabs/root" 2>/dev/null; then
		is_keepalive=true
	fi

	local workgroup description guest_ok lan_info lan_ip ifaces
	workgroup="$(uci -q get ksmbd.@globals[0].workgroup 2>/dev/null || printf 'WORKGROUP')"
	description="$(uci -q get ksmbd.@globals[0].description 2>/dev/null || printf 'ARK Router SMB Server')"
	guest_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '0')"
	lan_info="$(_stg_runtime_lan_net)"
	lan_ip="$(printf '%s' "$lan_info" | cut -d'|' -f2)"
	[ -n "$lan_ip" ] || lan_ip="192.168.1.1"
	ifaces=" $(uci -q get ksmbd.@globals[0].interface 2>/dev/null || printf 'lan') "

	local if_lan=false if_guest=false if_iot=false if_wan=false
	case "$ifaces" in *" lan "*) if_lan=true ;; esac
	case "$ifaces" in *" guest "*) if_guest=true ;; esac
	case "$ifaces" in *" iot "*) if_iot=true ;; esac
	case "$ifaces" in *" wan "*) if_wan=true ;; esac
	[ "$(uci -q get firewall.ark_ksmbd_wan.enabled 2>/dev/null)" = "1" ] && if_wan=true
	[ "$(uci -q get firewall.ark_ksmbd_guest.enabled 2>/dev/null)" = "1" ] && if_guest=true
	[ "$(uci -q get firewall.ark_ksmbd_iot.enabled 2>/dev/null)" = "1" ] && if_iot=true

	local cap_ext4=false cap_exfat=false cap_vfat=false
	if [ -n "${ARK_ROOT:-}" ]; then
		cap_ext4=true; cap_exfat=true; cap_vfat=true
		if [ -r "${ARK_ROOT}/tmp/ark_mock_mkfs_caps" ]; then
			cap_ext4=false; cap_exfat=false; cap_vfat=false
			grep -qw ext4 "${ARK_ROOT}/tmp/ark_mock_mkfs_caps" 2>/dev/null && cap_ext4=true
			grep -qw exfat "${ARK_ROOT}/tmp/ark_mock_mkfs_caps" 2>/dev/null && cap_exfat=true
			grep -qw vfat "${ARK_ROOT}/tmp/ark_mock_mkfs_caps" 2>/dev/null && cap_vfat=true
		fi
	else
		command -v mkfs.ext4 >/dev/null 2>&1 && cap_ext4=true
		command -v mkfs.exfat >/dev/null 2>&1 && cap_exfat=true
		command -v mkfs.vfat >/dev/null 2>&1 && cap_vfat=true
	fi

	# Collect disks
	local disks_json="" first_d=1
	local mounts_file="${ARK_ROOT}/proc/mounts"
	[ -r "$mounts_file" ] || { [ -z "${ARK_ROOT:-}" ] && mounts_file="/proc/mounts" || mounts_file=""; }

	# 1. Check /proc/partitions or mocked disks in sandbox
	local part_file="${ARK_ROOT}/proc/partitions"
	[ -r "$part_file" ] || { [ -z "${ARK_ROOT:-}" ] && part_file="/proc/partitions" || part_file=""; }
	local bname dev mp fstype sz_kb sz_str used_str avail_str pct_str mounted_bool label_str
	if [ -n "$part_file" ] && [ -r "$part_file" ]; then
		for bname in $(awk 'NR>2 && ($4 ~ /^sd[a-z][0-9]+$/ || $4 ~ /^nvme[0-9]+n[0-9]+p[0-9]+$/ || $4 ~ /^mmcblk[0-9]+p[0-9]+$/) {print $4}' "$part_file" 2>/dev/null); do
			dev="/dev/$bname"
			is_safe_usb_partition "$dev" || continue
			sz_kb="$(awk -v b="$bname" '$4 == b {print $3; exit}' "$part_file" 2>/dev/null || echo 0)"
			mp=""
			fstype=""
			if [ -n "$mounts_file" ] && [ -r "$mounts_file" ]; then
				mp="$(awk -v d="$dev" '$1 == d {print $2; exit}' "$mounts_file" 2>/dev/null || true)"
				fstype="$(awk -v d="$dev" '$1 == d {print $3; exit}' "$mounts_file" 2>/dev/null || true)"
			fi
			[ -n "$fstype" ] || fstype="usb/auto"
			mounted_bool=false
			used_str="0 MB"
			avail_str="$((sz_kb / 1024)) MB"
			sz_str="$((sz_kb / 1024)) MB"
			[ "$sz_kb" -ge 1048576 ] 2>/dev/null && sz_str="$((sz_kb / 1048576)) GB"
			pct_str="0%"
			if [ -n "$mp" ]; then
				mounted_bool=true
				local df_line
				df_line="$(df -Ph "$mp" 2>/dev/null | awk 'NR>1 && NF>=5 {print $(NF-4) "|" $(NF-3) "|" $(NF-2) "|" $(NF-1); exit}' || true)"
				if [ -n "$df_line" ]; then
					sz_str="$(printf '%s' "$df_line" | cut -d'|' -f1)"
					used_str="$(printf '%s' "$df_line" | cut -d'|' -f2)"
					avail_str="$(printf '%s' "$df_line" | cut -d'|' -f3)"
					pct_str="$(printf '%s' "$df_line" | cut -d'|' -f4)"
				fi
			fi
			label_str="$(basename "${mp:-$bname}")"
			[ "$first_d" = 1 ] || disks_json="${disks_json},"
			first_d=0
			disks_json="${disks_json}{\"device\":\"$(json_escape "$dev")\",\"name\":\"$(json_escape "$bname")\",\"label\":\"$(json_escape "$label_str")\",\"fstype\":\"$(json_escape "$fstype")\",\"size\":\"$(json_escape "$sz_str")\",\"used\":\"$(json_escape "$used_str")\",\"avail\":\"$(json_escape "$avail_str")\",\"use_pct\":\"$(json_escape "$pct_str")\",\"mounted\":$mounted_bool,\"mount_point\":\"$(json_escape "${mp:-/mnt/$bname}")\",\"share_name\":\"$(json_escape "$label_str")\"}"
		done
	fi

	# 2. Also include mounted /mnt/* directories not already listed (no fabricated sizes in production)
	local d
	if [ -d "${ARK_ROOT}/mnt" ]; then
		for d in "${ARK_ROOT}/mnt"/*; do
			[ -d "$d" ] || continue
			bname="$(basename "$d")"
			[ "$bname" != "*" ] || continue
			case "$disks_json" in *"\"name\":\"$bname\""*|*"\"label\":\"$bname\""*|*"\"mount_point\":\"/mnt/$bname\""*) continue ;; esac
			dev=""
			fstype=""
			if [ -n "$mounts_file" ] && [ -r "$mounts_file" ]; then
				dev="$(awk -v m="/mnt/$bname" '$2 == m {print $1; exit}' "$mounts_file" 2>/dev/null || true)"
				fstype="$(awk -v m="/mnt/$bname" '$2 == m {print $3; exit}' "$mounts_file" 2>/dev/null || true)"
			fi
			# Em produção, ignora pastas vazias não montadas ou montadas de partições internas não-USB
			if [ -z "$ARK_ROOT" ]; then
				[ -n "$dev" ] && is_safe_usb_partition "$dev" || continue
			fi
			if [ -z "$dev" ]; then
				case "$bname" in
					sd[a-z][0-9]*|nvme[0-9]*n[0-9]*p[0-9]*|mmcblk[0-9]*p[0-9]*) dev="/dev/$bname" ;;
					*) dev="/dev/sda1" ;;
				esac
			fi
			[ -n "$fstype" ] || fstype="usb/auto"
			sz_str="0 MB"; used_str="0 MB"; avail_str="0 MB"; pct_str="0%"
			local df_extra
			df_extra="$(df -Ph "$d" 2>/dev/null | awk 'NR>1 && NF>=5 {print $(NF-4) "|" $(NF-3) "|" $(NF-2) "|" $(NF-1); exit}' || true)"
			if [ -n "$df_extra" ]; then
				sz_str="$(printf '%s' "$df_extra" | cut -d'|' -f1)"
				used_str="$(printf '%s' "$df_extra" | cut -d'|' -f2)"
				avail_str="$(printf '%s' "$df_extra" | cut -d'|' -f3)"
				pct_str="$(printf '%s' "$df_extra" | cut -d'|' -f4)"
			fi
			[ "$first_d" = 1 ] || disks_json="${disks_json},"
			first_d=0
			disks_json="${disks_json}{\"device\":\"$(json_escape "$dev")\",\"name\":\"$(json_escape "$bname")\",\"label\":\"$(json_escape "$bname")\",\"fstype\":\"$(json_escape "$fstype")\",\"size\":\"$(json_escape "$sz_str")\",\"used\":\"$(json_escape "$used_str")\",\"avail\":\"$(json_escape "$avail_str")\",\"use_pct\":\"$(json_escape "$pct_str")\",\"mounted\":true,\"mount_point\":\"/mnt/$(json_escape "$bname")\",\"share_name\":\"$(json_escape "$bname")\"}"
		done
	fi

	# Collect SMB users
	local users_json="" first_u=1 u uperm
	local db="${ARK_ROOT}/etc/ksmbd/ksmbdpwd.db"
	if [ -f "$db" ]; then
		for u in $(awk -F: -v is_sb="${ARK_ROOT:+1}" 'NF >= 2 && $1 != "" && (is_sb == "1" || ($2 != "" && $2 != "configured")) {print $1}' "$db" 2>/dev/null); do
			[ -n "$u" ] || continue
			uperm="$(ksmbd_get_user_perm "$u")"
			[ "$first_u" = 1 ] || users_json="${users_json},"
			first_u=0
			users_json="${users_json}{\"username\":\"$(json_escape "$u")\",\"permission\":\"$(json_escape "$uperm")\"}"
		done
	fi

	printf '{"installed":%s,"running":%s,"enabled":%s,"keepalive":%s,"workgroup":"%s","description":"%s","guest_ok":%s,"smbv1_legacy":false,"lan_ip":"%s","mkfs_caps":{"ext4":%s,"exfat":%s,"vfat":%s},"interfaces":{"lan":%s,"guest":%s,"iot":%s,"wan":%s},"disks":[%s],"users":[%s]}\n' \
		"$is_inst" "$is_run" "$is_en" "$is_keepalive" \
		"$(json_escape "$workgroup")" "$(json_escape "$description")" \
		"$(bool "$guest_ok")" "$(json_escape "$lan_ip")" \
		"$cap_ext4" "$cap_exfat" "$cap_vfat" \
		"$if_lan" "$if_guest" "$if_iot" "$if_wan" \
		"$disks_json" "$users_json"
}

# ---------------------------------------------------------------------------
# 2. Wake-on-LAN (Magic Packet / etherwake) Helper & Status
# ---------------------------------------------------------------------------
wol_status_json() {
	local is_inst=false
	installed wol && is_inst=true
	local lan_info lan_iface broadcast_ip
	lan_info="$(_stg_runtime_lan_net)"
	lan_iface="$(printf '%s' "$lan_info" | cut -d'|' -f1)"
	broadcast_ip="$(printf '%s' "$lan_info" | cut -d'|' -f3)"
	[ -n "$lan_iface" ] || lan_iface="br-lan"
	[ -n "$broadcast_ip" ] || broadcast_ip="192.168.1.255"

	local leases_file="${ARK_ROOT}/tmp/dhcp.leases"
	[ -f "$leases_file" ] || { [ -z "${ARK_ROOT:-}" ] && leases_file="/tmp/dhcp.leases" || leases_file=""; }
	local arp_file="${ARK_ROOT}/proc/net/arp"
	[ -f "$arp_file" ] || { [ -z "${ARK_ROOT:-}" ] && arp_file="/proc/net/arp" || arp_file=""; }
	local cfg_dev="${ARK_ROOT}/etc/config/equipe_devices"
	[ -f "$cfg_dev" ] || { [ -z "${ARK_ROOT:-}" ] && cfg_dev="/etc/config/equipe_devices" || cfg_dev=""; }

	local devices_json=""
	devices_json="$(awk -v leases="$leases_file" -v arp="$arp_file" -v cfg="$cfg_dev" -v def_iface="$lan_iface" '
	BEGIN {
		# 1. Read equipe_devices UCI config for custom names and WoL favorites
		sec = ""
		if (cfg != "") {
			while ((getline line < cfg) > 0) {
				gsub(/^[ \t]+|[ \t]+$/, "", line)
				if (line ~ /^config /) {
					sec = line
					mac = ""; name = ""; ip = ""; fav = "0"; wiface = ""
				} else if (line ~ /^option mac /) {
					sub(/^option mac [ \t]*['"'"'"]?/, "", line); sub(/['"'"'"]?$/, "", line)
					mac = toupper(line)
				} else if (line ~ /^option name /) {
					sub(/^option name [ \t]*['"'"'"]?/, "", line); sub(/['"'"'"]?$/, "", line)
					name = line
				} else if (line ~ /^option ip /) {
					sub(/^option ip [ \t]*['"'"'"]?/, "", line); sub(/['"'"'"]?$/, "", line)
					ip = line
				} else if (line ~ /^option wol_favorite /) {
					sub(/^option wol_favorite [ \t]*['"'"'"]?/, "", line); sub(/['"'"'"]?$/, "", line)
					fav = line
				} else if (line ~ /^option wol_iface /) {
					sub(/^option wol_iface [ \t]*['"'"'"]?/, "", line); sub(/['"'"'"]?$/, "", line)
					wiface = line
				}
				if (mac != "") {
					seen[mac] = 1
					if (name != "") custom_name[mac] = name
					if (ip != "") dev_ip[mac] = ip
					if (fav == "1") is_fav[mac] = 1
					if (wiface != "") dev_iface[mac] = wiface
				}
			}
			close(cfg)
		}

		# 2. Read DHCP leases
		if (leases != "") {
			while ((getline < leases) > 0) {
				if (NF >= 4) {
					m = toupper($2)
					if (m ~ /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/) {
						seen[m] = 1
						dev_ip[m] = $3
						if ($4 != "*" && $4 != "" && custom_name[m] == "") {
							custom_name[m] = $4
						}
					}
				}
			}
			close(leases)
		}

		# 3. Read ARP table
		if (arp != "") {
			arp_ln = 0
			while ((getline < arp) > 0) {
				arp_ln++
				if (arp_ln == 1) continue
				m = toupper($4)
				if (m ~ /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/ && m != "00:00:00:00:00:00") {
					seen[m] = 1
					if (dev_ip[m] == "") dev_ip[m] = $1
					if ($3 == "0x2") is_online[m] = 1
					if ($6 != "" && dev_iface[m] == "") dev_iface[m] = $6
				}
			}
			close(arp)
		}

		first = 1
		for (m in seen) {
			if (!first) printf ","
			first = 0
			n = custom_name[m]
			if (n == "") n = "Dispositivo LAN"
			gsub(/\\/, "\\\\", n); gsub(/"/, "\\\"", n)
			ip_v = (dev_ip[m] != "") ? dev_ip[m] : "—"
			on_v = (is_online[m] == 1) ? "true" : "false"
			fv_v = (is_fav[m] == 1) ? "true" : "false"
			if_v = (dev_iface[m] != "") ? dev_iface[m] : def_iface
			printf "{\"mac\":\"%s\",\"ip\":\"%s\",\"name\":\"%s\",\"online\":%s,\"favorite\":%s,\"iface\":\"%s\"}", m, ip_v, n, on_v, fv_v, if_v
		}
	}' 2>/dev/null || true)"

	printf '{"installed":%s,"lan_iface":"%s","broadcast_ip":"%s","devices":[%s]}\n' \
		"$is_inst" "$(json_escape "$lan_iface")" "$(json_escape "$broadcast_ip")" "$devices_json"
}

# ---------------------------------------------------------------------------
# 3. Unified Dispatcher for KSMBD & Wake-on-LAN
# ---------------------------------------------------------------------------
handle_storage_wol() {
	local cmd="$1"
	shift
	case "$cmd" in
		ksmbd-toggle)
			local desired="$1"
			if [ "$desired" = "1" ]; then
				handle_storage_wol ksmbd-control start
			else
				handle_storage_wol ksmbd-control disable
			fi
			;;
		ksmbd-status)
			ksmbd_status_json
			;;
		ksmbd-control)
			local sub="${1:-status}"
			case "$sub" in
				status)
					ksmbd_status_json
					return 0
					;;
				start|restart|enable)
					installed ksmbd || {
						echo "Pacote ksmbd-server nao esta instalado." >&2
						return 3
					}
					local _ksmbd_init=""
					if [ -x "${ARK_ROOT}/etc/init.d/ksmbd" ]; then
						_ksmbd_init="${ARK_ROOT}/etc/init.d/ksmbd"
					elif [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ksmbd ]; then
						_ksmbd_init="/etc/init.d/ksmbd"
					fi
					[ -n "$_ksmbd_init" ] || {
						echo "Servico /etc/init.d/ksmbd nao encontrado." >&2
						return 3
					}
					ksmbd_ensure_config
					ark_clear_feature_user_disabled ksmbd || true
					ksmbd_sync_shares
					"$_ksmbd_init" enable >/dev/null 2>&1 || true
					if ! "$_ksmbd_init" restart >/dev/null 2>&1; then
						echo "Falha ao iniciar o servico KSMBD." >&2
						return 3
					fi
					ksmbd_apply_conf_acls
					if [ -z "${ARK_ROOT:-}" ] && ! running ksmbd; then
						sleep 1
						if ! running ksmbd; then
							echo "Servico KSMBD nao permaneceu em execucao apos iniciar." >&2
							return 3
						fi
					fi
					;;
				pause)
					installed ksmbd || {
						echo "Pacote ksmbd-server nao esta instalado." >&2
						return 3
					}
					if [ -x "${ARK_ROOT}/etc/init.d/ksmbd" ]; then
						"${ARK_ROOT}/etc/init.d/ksmbd" stop >/dev/null 2>&1 || true
					elif [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ksmbd ]; then
						/etc/init.d/ksmbd stop >/dev/null 2>&1 || true
					fi
					;;
				disable)
					ksmbd_ensure_config
					if [ -n "${ARK_ROOT:-}" ]; then
						uci -q -c "${ARK_ROOT}/etc/config" set equipe_dashboard.ksmbd=feature 2>/dev/null || true
						uci -q -c "${ARK_ROOT}/etc/config" set equipe_dashboard.ksmbd.user_disabled=1 2>/dev/null || true
						uci -q -c "${ARK_ROOT}/etc/config" set equipe_dashboard.ksmbd.enabled=0 2>/dev/null || true
						uci -q -c "${ARK_ROOT}/etc/config" commit equipe_dashboard 2>/dev/null || true
					else
						uci -q set equipe_dashboard.ksmbd=feature 2>/dev/null || true
						uci -q set equipe_dashboard.ksmbd.user_disabled=1 2>/dev/null || true
						uci -q set equipe_dashboard.ksmbd.enabled=0 2>/dev/null || true
						uci -q commit equipe_dashboard 2>/dev/null || true
					fi
					if [ -x "${ARK_ROOT}/etc/init.d/ksmbd" ]; then
						"${ARK_ROOT}/etc/init.d/ksmbd" stop >/dev/null 2>&1 || true
						"${ARK_ROOT}/etc/init.d/ksmbd" disable >/dev/null 2>&1 || true
					elif [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ksmbd ]; then
						/etc/init.d/ksmbd stop >/dev/null 2>&1 || true
						/etc/init.d/ksmbd disable >/dev/null 2>&1 || true
					fi
					[ -z "${ARK_ROOT}" ] && { killall ksmbd.mountd 2>/dev/null || true; }
					ksmbd_cleanup_firewall
					;;
				keepalive_on)
					local _cron="${ARK_ROOT}/etc/crontabs/root" _cron_tmp="${ARK_ROOT}/tmp/ark_cron_ka.$$"
					mkdir -p "${ARK_ROOT}/etc/crontabs" "${ARK_ROOT}/tmp" 2>/dev/null || true
					if [ -f "$_cron" ]; then
						awk '!/ark-ksmbd-keepalive/ { print }' "$_cron" > "$_cron_tmp" 2>/dev/null || : > "$_cron_tmp"
					else
						: > "$_cron_tmp"
					fi
					printf '%s\n' '* * * * * for d in /mnt/*; do [ -d "$d" ] || continue; dv=$(awk -v mp="$d" '\''$2==mp {print $1; exit}'\'' /proc/mounts); [ -n "$dv" ] || continue; b=${dv#/dev/}; p=$(basename "$(readlink -f "/sys/class/block/$b/.." 2>/dev/null)" 2>/dev/null); [ -n "$p" ] && [ -r "/sys/block/$p/queue/rotational" ] && [ "$(cat "/sys/block/$p/queue/rotational" 2>/dev/null)" = "0" ] && continue; touch "$d/.ark_keepalive" 2>/dev/null; done # ark-ksmbd-keepalive' >> "$_cron_tmp"
					mv -f "$_cron_tmp" "$_cron" 2>/dev/null || true
					[ -z "$ARK_ROOT" ] && [ -x /etc/init.d/cron ] && /etc/init.d/cron reload >/dev/null 2>&1 || true
					;;
				keepalive_off)
					local _cron="${ARK_ROOT}/etc/crontabs/root" _cron_tmp="${ARK_ROOT}/tmp/ark_cron_ka.$$"
					if [ -f "$_cron" ]; then
						mkdir -p "${ARK_ROOT}/tmp" 2>/dev/null || true
						awk '!/ark-ksmbd-keepalive/ { print }' "$_cron" > "$_cron_tmp" 2>/dev/null && mv -f "$_cron_tmp" "$_cron" 2>/dev/null || true
					fi
					[ -z "$ARK_ROOT" ] && [ -x /etc/init.d/cron ] && /etc/init.d/cron reload >/dev/null 2>&1 || true
					;;
				*)
					echo "Subcomando KSMBD invalido: $sub" >&2
					return 2
					;;
			esac
			rm -f "${ARK_ROOT}/tmp/ark-features.cache" 2>/dev/null || true
			ksmbd_status_json
			;;
		ksmbd-config-save)
			local wg="${1:-WORKGROUP}"
			local desc="${2:-ARK Router SMB Server}"
			local guest="${3:-0}"
			valid_plain "$wg" 32 && [ -n "$wg" ] || { echo "Workgroup invalido" >&2; return 2; }
			valid_plain "$desc" 64 || { echo "Descricao invalida" >&2; return 2; }
			guest="$(ez_bool "$guest")"
			ksmbd_ensure_config
			if [ "$guest" = "1" ]; then
				local cur_wan_if cur_wan_fw
				cur_wan_if=" $(uci -q get ksmbd.@globals[0].interface 2>/dev/null || printf 'lan') "
				cur_wan_fw="$(uci -q get firewall.ark_ksmbd_wan.enabled 2>/dev/null || printf '0')"
				if [ "$cur_wan_fw" = "1" ] || case "$cur_wan_if" in *" wan "*) true ;; *) false ;; esac; then
					echo "BLOQUEIO DE SEGURANCA: Desative o acesso SMB pela WAN antes de habilitar acesso convidado (guest_ok)." >&2
					return 2
				fi
			fi
			uci -q set "ksmbd.@globals[0].workgroup=$wg"
			uci -q set "ksmbd.@globals[0].description=$desc"
			uci -q set "ksmbd.@globals[0].guest_ok=$guest"
			uci -q set "ksmbd.@globals[0].smbv1_legacy=0"
			uci -q commit ksmbd 2>/dev/null || true
			ksmbd_sync_shares
			if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/ksmbd ] && running ksmbd; then
				/etc/init.d/ksmbd restart >/dev/null 2>&1 || true
			fi
			ksmbd_apply_conf_acls
			ksmbd_status_json
			;;
		ksmbd-interface-access)
			local net_zone="$1"
			local allow
			allow="$(ez_bool "${2:-0}")"
			case "$net_zone" in
				lan|guest|iot|wan) ;;
				*) echo "Zona de rede invalida: $net_zone" >&2; return 2 ;;
			esac
			ksmbd_ensure_config
			if [ "$net_zone" = "wan" ] && [ "$allow" = "1" ]; then
				local g_ok has_user=0
				g_ok="$(uci -q get ksmbd.@globals[0].guest_ok 2>/dev/null || printf '0')"
				ksmbd_has_valid_users && has_user=1
				if [ "$g_ok" != "0" ] || [ "$has_user" != "1" ]; then
					echo "BLOQUEIO DE SEGURANCA: Expor SMB (TCP 445/139) na WAN exige desativar acesso convidado (guest_ok=0) e cadastrar pelo menos um usuario autenticado." >&2
					return 2
				fi
			fi
			local cur_ifaces new_ifaces="" z
			cur_ifaces=" $(uci -q get ksmbd.@globals[0].interface 2>/dev/null || printf 'lan') "
			for z in lan guest iot wan; do
				if [ "$z" = "$net_zone" ]; then
					[ "$allow" = "1" ] && new_ifaces="${new_ifaces:+$new_ifaces }$z"
				else
					case "$cur_ifaces" in *" $z "*) new_ifaces="${new_ifaces:+$new_ifaces }$z" ;; esac
				fi
			done
			if [ -z "$new_ifaces" ]; then
				echo "Pelo menos uma interface deve permanecer ativa para o KSMBD (nao e possivel bloquear a ultima rede ativa)." >&2
				return 2
			fi
			uci -q set "ksmbd.@globals[0].interface=$new_ifaces"
			uci -q commit ksmbd 2>/dev/null || true
			ksmbd_sync_firewall "$net_zone" "$allow"
			if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/ksmbd ] && running ksmbd; then
				/etc/init.d/ksmbd reload >/dev/null 2>&1 || /etc/init.d/ksmbd restart >/dev/null 2>&1 || true
			fi
			ksmbd_apply_conf_acls
			ksmbd_status_json
			;;
		ksmbd-user-action)
			local uact="$1"
			local uname="$2"
			local arg3="${3:-}"
			local arg4="${4:-}"
			printf '%s' "$uname" | grep -Eq '^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,31}$' || { echo "Nome de usuario SMB invalido" >&2; return 2; }
			mkdir -p "${ARK_ROOT}/etc/ksmbd" "${ARK_ROOT}/tmp" 2>/dev/null || true
			chmod 700 "${ARK_ROOT}/etc/ksmbd" 2>/dev/null || true
			local db="${ARK_ROOT}/etc/ksmbd/ksmbdpwd.db"
			( umask 077; touch "$db" 2>/dev/null || true )
			chmod 600 "$db" 2>/dev/null || true
			case "$uact" in
				add|setuser)
					local upass=""
					local uperm="${arg4:-rw}"
					if [ -n "${ARK_KSMBD_PASS:-}" ] && { [ "$arg3" = "-" ] || [ "$arg3" = "__env__" ] || [ -z "$arg3" ]; }; then
						upass="$ARK_KSMBD_PASS"
						unset ARK_KSMBD_PASS
					elif [ "$arg3" = "-" ] && [ ! -t 0 ]; then
						IFS= read -r upass || upass=""
					else
						upass="$arg3"
					fi
					valid_plain "$upass" 64 && [ -n "$upass" ] || { echo "Senha SMB invalida" >&2; return 2; }
					case "$uperm" in ro|rw) ;; *) uperm="rw" ;; esac
					if [ -z "$ARK_ROOT" ]; then
						if ! command -v ksmbd.adduser >/dev/null 2>&1; then
							echo "Utilitario ksmbd.adduser (ksmbd-utils) nao instalado. Instale o pacote KSMBD antes de cadastrar contas." >&2
							return 3
						fi
						if ! printf '%s\n%s\n' "$upass" "$upass" | ksmbd.adduser -a "$uname" >/dev/null 2>&1; then
							if ! printf '%s\n%s\n' "$upass" "$upass" | ksmbd.adduser -u "$uname" >/dev/null 2>&1; then
								echo "Falha ao registrar usuario SMB via ksmbd.adduser" >&2
								return 3
							fi
						fi
						chmod 600 "$db" 2>/dev/null || true
					else
						local tmp_db
						tmp_db="$(umask 077; mktemp "${ARK_ROOT}/tmp/ksmbdpwd.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT}/tmp/ksmbdpwd.$$")"
						(
							umask 077
							awk -F: -v u="$uname" '$1 != u' "$db" > "$tmp_db" 2>/dev/null || true
							printf '%s:configured\n' "$uname" >> "$tmp_db"
							mv -f "$tmp_db" "$db" 2>/dev/null || true
						)
						chmod 600 "$db" 2>/dev/null || true
					fi
					ksmbd_set_user_perm "$uname" "$uperm"
					;;
				delete|deluser)
					if [ -z "$ARK_ROOT" ] && command -v ksmbd.adduser >/dev/null 2>&1; then
						ksmbd.adduser -d "$uname" >/dev/null 2>&1 || true
					fi
					local tmp_db
					tmp_db="$(umask 077; mktemp "${ARK_ROOT}/tmp/ksmbdpwd.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT}/tmp/ksmbdpwd.$$")"
					(
						umask 077
						awk -F: -v u="$uname" '$1 != u' "$db" > "$tmp_db" 2>/dev/null || true
						mv -f "$tmp_db" "$db" 2>/dev/null || true
					)
					chmod 600 "$db" 2>/dev/null || true
					ksmbd_del_user_perm "$uname"
					if ! ksmbd_has_valid_users; then
						local _c_if _n_if="" _z
						_c_if=" $(uci -q get ksmbd.@globals[0].interface 2>/dev/null || printf 'lan') "
						for _z in lan guest iot; do
							case "$_c_if" in *" $_z "*) _n_if="${_n_if:+$_n_if }$_z" ;; esac
						done
						[ -n "$_n_if" ] || _n_if="lan"
						uci -q set "ksmbd.@globals[0].interface=$_n_if" 2>/dev/null || true
						uci -q commit ksmbd 2>/dev/null || true
						ksmbd_sync_firewall wan 0
					fi
					;;
				permission)
					local uperm="$arg3"
					case "$uperm" in ro|rw) ;; *) echo "Permissao invalida" >&2; return 2 ;; esac
					ksmbd_set_user_perm "$uname" "$uperm"
					;;
				*)
					echo "Acao de usuario SMB invalida: $uact" >&2
					return 2
					;;
			esac
			ksmbd_sync_shares
			if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/ksmbd ] && running ksmbd; then
				/etc/init.d/ksmbd reload >/dev/null 2>&1 || /etc/init.d/ksmbd restart >/dev/null 2>&1 || true
			fi
			ksmbd_apply_conf_acls
			ksmbd_status_json
			;;
		ksmbd-disk-action)
			local dact="$1"
			local dev="${2:-}"
			local fstype="${3:-exfat}"
			local label="${4:-ARK_USB}"
			if [ "$dact" = "sync_shares" ]; then
				ksmbd_sync_shares
				if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/ksmbd ] && running ksmbd; then
					/etc/init.d/ksmbd reload >/dev/null 2>&1 || /etc/init.d/ksmbd restart >/dev/null 2>&1 || true
				fi
				ksmbd_apply_conf_acls
				ksmbd_status_json
				return 0
			fi
			is_safe_usb_partition "$dev" || {
				echo "BLOQUEIO DE SEGURANCA: Dispositivo '$dev' rejeitado (apenas particoes USB removiveis externas sao permitidas; flash interna MTD/UBI/eMMC/NVMe/Rootfs protegida)." >&2
				return 2
			}
			local bname="${dev#/dev/}"
			case "$dact" in
				mount)
					local mdir="${ARK_ROOT}/mnt/$bname"
					mkdir -p "$mdir" 2>/dev/null || true
					if [ -z "$ARK_ROOT" ]; then
						mount -o rw,umask=000 "$dev" "$mdir" 2>/dev/null || mount "$dev" "$mdir" 2>/dev/null || {
							echo "Falha ao montar $dev em $mdir" >&2
							return 3
						}
					fi
					chmod 0777 "$mdir" 2>/dev/null || true
					ksmbd_sync_shares
					if [ -z "$ARK_ROOT" ] && [ -x /etc/init.d/ksmbd ] && running ksmbd; then
						/etc/init.d/ksmbd reload >/dev/null 2>&1 || /etc/init.d/ksmbd restart >/dev/null 2>&1 || true
					fi
					ksmbd_apply_conf_acls
					ksmbd_status_json
					;;
				umount)
					sync
					if [ -z "$ARK_ROOT" ]; then
						local _was_run=0
						running ksmbd && _was_run=1
						[ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd stop >/dev/null 2>&1 || true
						if awk -v d="$dev" '$1 == d {found=1} END {exit !found}' /proc/mounts 2>/dev/null; then
							if ! umount "$dev" 2>/dev/null; then
								[ "$_was_run" = "1" ] && [ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd start >/dev/null 2>&1 || true
								ksmbd_apply_conf_acls
								echo "Unidade em uso; nao foi possivel desmontar com seguranca." >&2
								return 3
							fi
						fi
						rmdir "/mnt/$bname" 2>/dev/null || true
						ksmbd_sync_shares
						if [ "$_was_run" = "1" ] && [ -x /etc/init.d/ksmbd ]; then
							/etc/init.d/ksmbd start >/dev/null 2>&1 || true
							ksmbd_apply_conf_acls
						fi
					else
						[ -n "$bname" ] && rm -rf "${ARK_ROOT}/mnt/${bname:?}" 2>/dev/null || true
						ksmbd_sync_shares
					fi
					ksmbd_status_json
					;;
				benchmark)
					local mp=""
					if [ -r "${ARK_ROOT}/proc/mounts" ]; then
						mp="$(awk -v d="$dev" '$1 == d {print $2; exit}' "${ARK_ROOT}/proc/mounts" 2>/dev/null || true)"
					elif [ -z "${ARK_ROOT:-}" ] && [ -r /proc/mounts ]; then
						mp="$(awk -v d="$dev" '$1 == d {print $2; exit}' /proc/mounts 2>/dev/null || true)"
					fi
					if [ -n "$ARK_ROOT" ]; then
						printf '{"status":"ok","device":"%s","write_mbps":"94.5 MB/s","read_mbps":"142.8 MB/s"}\n' "$(json_escape "$dev")"
						return 0
					fi
					[ -n "$mp" ] && [ -d "$mp" ] || { echo "Unidade nao esta montada para benchmark" >&2; return 3; }
					local avail_kb
					avail_kb="$(df -Pk "$mp" 2>/dev/null | awk 'NR>1 && NF>=4 {print $(NF-2); exit}')"
					case "$avail_kb" in ''|*[!0-9]*) avail_kb=0 ;; esac
					if [ "$avail_kb" -lt 49152 ]; then
						echo "Espaco livre insuficiente na unidade USB para benchmark (minimo 48 MB livres)." >&2
						return 3
					fi
					local tf="$mp/.ark_bench_$$.tmp"
					local t1 t2 w_ms r_ms w_mbps r_mbps
					t1="$(_stg_now_ms)"
					if ! dd if=/dev/zero of="$tf" bs=1M count=32 conv=fsync >/dev/null 2>&1; then
						rm -f "$tf" 2>/dev/null || true
						echo "Falha ao gravar arquivo de benchmark na unidade" >&2
						return 3
					fi
					t2="$(_stg_now_ms)"
					w_ms=$((t2 - t1))
					[ "$w_ms" -lt 1 ] && w_ms=1
					w_mbps="$(awk -v ms="$w_ms" 'BEGIN { printf "%.1f MB/s", (32.0 * 1000.0) / ms }')"
					sync
					if [ -w /proc/sys/vm/drop_caches ]; then
						printf '3\n' > /proc/sys/vm/drop_caches 2>/dev/null || true
					fi
					t1="$(_stg_now_ms)"
					if ! dd if="$tf" of=/dev/null bs=1M count=32 >/dev/null 2>&1; then
						rm -f "$tf" 2>/dev/null || true
						echo "Falha ao ler arquivo de benchmark na unidade" >&2
						return 3
					fi
					t2="$(_stg_now_ms)"
					r_ms=$((t2 - t1))
					[ "$r_ms" -lt 1 ] && r_ms=1
					r_mbps="$(awk -v ms="$r_ms" 'BEGIN { printf "%.1f MB/s", (32.0 * 1000.0) / ms }')"
					rm -f "$tf" 2>/dev/null || true
					printf '{"status":"ok","device":"%s","write_mbps":"%s","read_mbps":"%s"}\n' "$(json_escape "$dev")" "$w_mbps" "$r_mbps"
					;;
				checkfs)
					if [ -n "$ARK_ROOT" ]; then
						printf '{"status":"ok","device":"%s","output":"Verificacao de integridade concluida: 0 erros encontrados."}\n' "$(json_escape "$dev")"
						return 0
					fi
					local detected_fs="" was_mounted=0 _chk_was_run=0
					running ksmbd && _chk_was_run=1
					detected_fs="$(awk -v d="$dev" '$1 == d {print $3; exit}' /proc/mounts 2>/dev/null || true)"
					[ -n "$detected_fs" ] && was_mounted=1
					if [ -z "$detected_fs" ] && command -v blkid >/dev/null 2>&1; then
						detected_fs="$(blkid -s TYPE -o value "$dev" 2>/dev/null || true)"
					fi
					[ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd stop >/dev/null 2>&1 || true
					sync
					if [ "$was_mounted" = "1" ] && awk -v d="$dev" '$1 == d {found=1} END {exit !found}' /proc/mounts 2>/dev/null; then
						if ! umount "$dev" 2>/dev/null; then
							[ "$_chk_was_run" = "1" ] && [ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd start >/dev/null 2>&1 || true
							ksmbd_apply_conf_acls
							echo "Unidade em uso; nao foi possivel desmontar com seguranca para fsck" >&2
							return 3
						fi
					fi
					local out=""
					case "$detected_fs" in
						ext2|ext3|ext4)
							if command -v e2fsck >/dev/null 2>&1; then
								out="$(e2fsck -p "$dev" 2>&1 || true)"
							else
								out="e2fsck nao instalado para verificar $detected_fs."
							fi
							;;
						exfat)
							if command -v fsck.exfat >/dev/null 2>&1; then
								out="$(fsck.exfat -p "$dev" 2>&1 || true)"
							else
								out="fsck.exfat nao instalado para verificar exFAT."
							fi
							;;
						vfat|fat|msdos)
							if command -v fsck.fat >/dev/null 2>&1; then
								out="$(fsck.fat -a "$dev" 2>&1 || true)"
							else
								out="fsck.fat nao instalado para verificar FAT/vFAT."
							fi
							;;
						*)
							out="Sistema de arquivos ($detected_fs) nao identificado ou sem fsck especifico; particao remontada sem alteracoes."
							;;
					esac
					mkdir -p "/mnt/$bname" 2>/dev/null || true
					mount -o rw,umask=000 "$dev" "/mnt/$bname" 2>/dev/null || mount "$dev" "/mnt/$bname" 2>/dev/null || true
					ksmbd_sync_shares
					if [ "$_chk_was_run" = "1" ] && [ -x /etc/init.d/ksmbd ]; then
						/etc/init.d/ksmbd start >/dev/null 2>&1 || true
						ksmbd_apply_conf_acls
					fi
					printf '{"status":"ok","device":"%s","output":"%s"}\n' "$(json_escape "$dev")" "$(json_escape "$out")"
					;;
				format-prepare)
					local fmt_tok fmt_exp fmt_file
					fmt_tok="$(tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 24)"
					[ "${#fmt_tok}" -ge 16 ] || fmt_tok="$(hexdump -n 12 -e '12/1 "%02x"' /dev/urandom 2>/dev/null || date +%s)"
					fmt_exp=$(( $(date +%s) + 180 ))
					fmt_file="${ARK_ROOT}/tmp/ark-ksmbd-format.token"
					rm -f "$fmt_file" 2>/dev/null || true
					( umask 077; printf '%s %s %s\n' "$fmt_tok" "$dev" "$fmt_exp" > "$fmt_file" )
					printf '{"status":"ok","device":"%s","token":"%s","expires_in":180}\n' "$(json_escape "$dev")" "$(json_escape "$fmt_tok")"
					;;
				format)
					local fmt_client_tok="${5:-}" fmt_file="${ARK_ROOT}/tmp/ark-ksmbd-format.token" mkfs_bin=""
					case "$fstype" in
						ext4)  mkfs_bin="mkfs.ext4" ;;
						exfat) mkfs_bin="mkfs.exfat" ;;
						vfat)  mkfs_bin="mkfs.vfat" ;;
						*) echo "Sistema de arquivos invalido: $fstype" >&2; return 2 ;;
					esac
					printf '%s' "$label" | grep -Eq '^[a-zA-Z0-9_-]{1,16}$' || label="ARK_USB"
					if [ "$fstype" = "vfat" ]; then
						label="$(printf '%s' "$label" | tr 'a-z' 'A-Z' | cut -c1-11)"
						[ -n "$label" ] || label="ARK_USB"
					fi
					if [ -z "$ARK_ROOT" ]; then
						local saved_tok="" saved_dev="" saved_exp=0 now_ts=0
						if [ -f "$fmt_file" ] && [ ! -L "$fmt_file" ]; then
							read -r saved_tok saved_dev saved_exp < "$fmt_file" 2>/dev/null || true
						fi
						rm -f "$fmt_file" 2>/dev/null || true
						now_ts="$(date +%s)"
						case "$saved_exp" in ''|*[!0-9]*) saved_exp=0 ;; esac
						if [ -z "$fmt_client_tok" ] || [ "$fmt_client_tok" != "$saved_tok" ] || [ "$dev" != "$saved_dev" ] || [ "$now_ts" -gt "$saved_exp" ]; then
							echo "Confirmacao de formatacao expirada ou ausente. Reabra o assistente de formatacao." >&2
							return 2
						fi
						if ! command -v "$mkfs_bin" >/dev/null 2>&1; then
							echo "Utilitario $mkfs_bin nao instalado. Instale e2fsprogs/exfat-mkfs/dosfstools." >&2
							return 3
						fi
					fi
					if [ -n "$ARK_ROOT" ]; then
						mkdir -p "${ARK_ROOT}/mnt/$bname" 2>/dev/null || true
						ksmbd_sync_shares
						ksmbd_status_json
						return 0
					fi
					local _fmt_was_run=0 _um_try=0 _fmt_rc=0
					running ksmbd && _fmt_was_run=1
					sync
					[ -x /etc/init.d/ksmbd ] && /etc/init.d/ksmbd stop >/dev/null 2>&1 || true
					while awk -v d="$dev" '$1 == d {found=1} END {exit !found}' /proc/mounts 2>/dev/null; do
						_um_try=$((_um_try + 1))
						if [ "$_um_try" -gt 4 ] || ! umount "$dev" 2>/dev/null; then
							if [ "$_fmt_was_run" = "1" ] && [ -x /etc/init.d/ksmbd ]; then
								/etc/init.d/ksmbd start >/dev/null 2>&1 || true
								ksmbd_apply_conf_acls
							fi
							echo "Unidade em uso; nao foi possivel desmontar com seguranca para formatar." >&2
							return 3
						fi
					done
					case "$fstype" in
						ext4)  mkfs.ext4 -F -L "$label" "$dev" >/dev/null 2>&1 || _fmt_rc=3 ;;
						exfat) mkfs.exfat -n "$label" "$dev" >/dev/null 2>&1 || _fmt_rc=3 ;;
						vfat)  mkfs.vfat -n "$label" "$dev" >/dev/null 2>&1 || _fmt_rc=3 ;;
					esac
					if [ "$_fmt_rc" -ne 0 ]; then
						if [ "$_fmt_was_run" = "1" ] && [ -x /etc/init.d/ksmbd ]; then
							/etc/init.d/ksmbd start >/dev/null 2>&1 || true
							ksmbd_apply_conf_acls
						fi
						echo "Falha ao formatar em $fstype" >&2
						return 3
					fi
					mkdir -p "/mnt/$bname" 2>/dev/null || true
					mount -o rw,umask=000 "$dev" "/mnt/$bname" 2>/dev/null || mount "$dev" "/mnt/$bname" 2>/dev/null || true
					chmod 0777 "/mnt/$bname" 2>/dev/null || true
					ksmbd_sync_shares
					if [ -x /etc/init.d/ksmbd ] && { [ "$_fmt_was_run" = "1" ] || installed ksmbd; }; then
						/etc/init.d/ksmbd start >/dev/null 2>&1 || true
						ksmbd_apply_conf_acls
					fi
					ksmbd_status_json
					;;
				*)
					echo "Acao de disco invalida: $dact" >&2
					return 2
					;;
			esac
			;;
		wol-status)
			wol_status_json
			;;
		wol-wake)
			local mac="$1"
			local iface="${2:-br-lan}"
			valid_mac_anycase "$mac" || { echo "Endereco MAC invalido: $mac" >&2; return 2; }
			mac="$(printf '%s' "$mac" | tr 'a-z' 'A-Z')"
			case "$iface" in
				''|*/*|*..*|*[!A-Za-z0-9_.:-]*)
					echo "Interface de rede invalida: $iface" >&2
					return 2
					;;
			esac
			local sent_method="magic-packet-simulated"
			if [ -z "$ARK_ROOT" ]; then
				[ -d "/sys/class/net/$iface" ] || {
					echo "Interface de rede nao encontrada: $iface" >&2
					return 2
				}
				local ew_bin="" ew_ok=0
				if command -v etherwake >/dev/null 2>&1; then
					ew_bin="etherwake"
				elif [ -x /usr/bin/etherwake ]; then
					ew_bin="/usr/bin/etherwake"
				elif [ -x /usr/sbin/etherwake ]; then
					ew_bin="/usr/sbin/etherwake"
				else
					echo "Pacote etherwake ainda nao instalado. Instale o recurso Wake-on-LAN para disparar quadros L2 0x0842 na rede." >&2
					return 3
				fi
				"$ew_bin" -D -i "$iface" "$mac" >/dev/null 2>&1 && ew_ok=1
				"$ew_bin" -b -i "$iface" "$mac" >/dev/null 2>&1 && ew_ok=1
				if [ "$ew_ok" != "1" ]; then
					echo "Falha ao enviar Magic Packet via $ew_bin na interface $iface." >&2
					return 3
				fi
				sent_method="etherwake"
			fi
			printf '{"status":"ok","mac":"%s","iface":"%s","method":"%s"}\n' "$mac" "$(json_escape "$iface")" "$sent_method"
			;;
		wol-target-save)
			local mac="$1"
			local name="${2:-PC Gamer / Servidor}"
			local ip="${3:-}"
			local iface="${4:-br-lan}"
			valid_mac_anycase "$mac" || { echo "Endereco MAC invalido" >&2; return 2; }
			mac="$(printf '%s' "$mac" | tr 'a-z' 'A-Z')"
			valid_plain "$name" 48 && [ -n "$name" ] || { echo "Nome do dispositivo invalido" >&2; return 2; }
			if [ -n "$ip" ] && [ "$ip" != "—" ]; then
				valid_ipv4 "$ip" || { echo "Endereco IPv4 invalido" >&2; return 2; }
			else
				ip=""
			fi
			case "$iface" in
				''|*/*|*..*|*[!A-Za-z0-9_.:-]*) iface="br-lan" ;;
			esac
			local suf dev_sec
			suf="$(device_suffix "$mac")"
			dev_sec="device_$(printf '%s' "$mac" | tr 'a-f' 'A-F' | tr -d ':')"
			mkdir -p "${ARK_ROOT}/etc/config" 2>/dev/null || true
			touch "${ARK_ROOT}/etc/config/equipe_devices" 2>/dev/null || true
			# Clean only legacy WoL keys on dev_${suf}; preserve all other device settings
			uci -q delete "equipe_devices.dev_${suf}.wol_favorite" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_enabled" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_mac" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_ip" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_iface" 2>/dev/null || true
			uci -q set "equipe_devices.${dev_sec}=device"
			uci -q set "equipe_devices.${dev_sec}.mac=$mac"
			uci -q set "equipe_devices.${dev_sec}.name=$name"
			[ -n "$ip" ] && uci -q set "equipe_devices.${dev_sec}.ip=$ip"
			uci -q set "equipe_devices.${dev_sec}.wol_favorite=1"
			uci -q set "equipe_devices.${dev_sec}.wol_iface=$iface"
			uci -q commit equipe_devices 2>/dev/null || true
			wol_status_json
			;;
		wol-target-delete)
			local mac="$1"
			valid_mac_anycase "$mac" || { echo "Endereco MAC invalido" >&2; return 2; }
			local suf dev_sec
			suf="$(device_suffix "$mac")"
			dev_sec="device_$(printf '%s' "$mac" | tr 'a-f' 'A-F' | tr -d ':')"
			uci -q delete "equipe_devices.dev_${suf}.wol_favorite" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_enabled" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_mac" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_ip" 2>/dev/null || true
			uci -q delete "equipe_devices.dev_${suf}.wol_iface" 2>/dev/null || true
			if uci -q get "equipe_devices.${dev_sec}" >/dev/null 2>&1; then
				if uci -q show equipe_devices 2>/dev/null | awk -v p="equipe_devices.${dev_sec}." '
					index($0, p) == 1 {
						rest = substr($0, length(p) + 1)
						eq = index(rest, "=")
						if (eq > 1) {
							k = substr(rest, 1, eq - 1)
							if (k != "mac" && k != "name" && k != "ip" && k != "wol_favorite" && k != "wol_iface" && k != "wol_enabled" && k != "wol_mac" && k != "wol_ip") {
								has_other = 1; exit
							}
						}
					}
					END { exit (has_other ? 0 : 1) }
				'; then
					uci -q set "equipe_devices.${dev_sec}.wol_favorite=0" 2>/dev/null || true
					uci -q delete "equipe_devices.${dev_sec}.wol_iface" 2>/dev/null || true
				else
					uci -q delete "equipe_devices.${dev_sec}" 2>/dev/null || true
				fi
			fi
			uci -q commit equipe_devices 2>/dev/null || true
			wol_status_json
			;;
		*)
			echo "Comando storage/wol desconhecido: $cmd" >&2
			return 1
			;;
	esac
}
