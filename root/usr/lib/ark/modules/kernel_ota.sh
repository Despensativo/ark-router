#!/bin/sh
# /usr/lib/ark/modules/kernel_ota.sh - ARK Router Dual-Track Kernel OTA & Stock Rollback Engine
# 100% POSIX /bin/sh (BusyBox ash), strict HTTPS/TLS, SHA-256 + sysupgrade -T fail-closed.
# Never passes sysupgrade -F; supports Stock -> ARK Kernel, ARK -> Newer ARK, and ARK -> OpenWrt Stock.

ARK_KERNEL_FEED_BASE_DEFAULT="https://despensativo.github.io/ark-router-kernel"
ARK_KERNEL_REPO_DEFAULT="Despensativo/ark-router-kernel"

_kota_feed_base() {
	local base="${ARK_KERNEL_OTA_FEED_BASE:-$ARK_KERNEL_FEED_BASE_DEFAULT}"
	printf '%s' "${base%/}"
}

_kota_fetch_file() {
	local url="$1" dest="$2" timeout="${3:-25}" extra_hdr="${4:-}"
	if [ -n "${ARK_ROOT:-}" ] && [ -n "${ARK_KERNEL_OTA_MOCK_DIR:-}" ]; then
		local rel=""
		case "$url" in
			https://despensativo.github.io/ark-router-kernel/*)
				rel="pages/${url#https://despensativo.github.io/ark-router-kernel/}" ;;
			https://downloads.openwrt.org/*)
				rel="stock/${url#https://downloads.openwrt.org/}" ;;
			https://github.com/*/releases/download/*)
				rel="github/${url##*/}" ;;
			https://api.github.com/*)
				rel="api/release.json" ;;
		esac
		if [ -n "$rel" ] && [ -f "${ARK_KERNEL_OTA_MOCK_DIR}/${rel}" ]; then
			mkdir -p "$(dirname "$dest")" 2>/dev/null || true
			cp -f "${ARK_KERNEL_OTA_MOCK_DIR}/${rel}" "$dest" && return 0
		fi
		return 1
	fi
	ark_http_download_strict "$url" "$dest" "$timeout" "$extra_hdr"
}

_kota_json_str() {
	local key="$1" file="$2" expr="${3:-@.$1}" out=""
	[ -r "$file" ] || return 0
	if command -v jsonfilter >/dev/null 2>&1; then
		out="$(jsonfilter -i "$file" -e "$expr" 2>/dev/null | head -n 1 | tr -d '\r\n')"
		if [ -n "$out" ]; then
			printf '%s\n' "$out"
			return 0
		fi
	fi
	awk -v k="\"${key}\"" '
		match($0, k "[ \t]*:[ \t]*\"[^\"]*\"") {
			val = substr($0, RSTART, RLENGTH)
			sub("^" k "[ \t]*:[ \t]*\"", "", val)
			sub("\"$", "", val)
			print val
			exit
		}
	' "$file" 2>/dev/null
}

_kota_json_array_from_file() {
	local file="$1" limit="${2:-25}" first=1 count=0 line
	printf '['
	if [ -f "$file" ]; then
		while IFS= read -r line; do
			[ -n "$line" ] || continue
			count=$((count + 1))
			[ "$count" -le "$limit" ] || break
			[ "$first" = "1" ] && first=0 || printf ','
			printf '"%s"' "$(json_escape "$line")"
		done < "$file"
	fi
	printf ']'
}

_kota_detect_board() {
	local root_p="${ARK_ROOT:-}" tmp_j
	KOTA_BOARD=""
	KOTA_MODEL=""
	KOTA_TARGET=""
	KOTA_OWRT_VER=""
	KOTA_KVER=""

	tmp_j="${root_p}/tmp/.ark-kota-board.$$"
	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	if [ -n "$root_p" ] && [ -n "${ARK_TEST_BOARD_JSON:-}" ] && [ -f "${ARK_TEST_BOARD_JSON}" ]; then
		cp -f "${ARK_TEST_BOARD_JSON}" "$tmp_j" 2>/dev/null || true
	elif [ -z "$root_p" ] && command -v ubus >/dev/null 2>&1; then
		ubus call system board > "$tmp_j" 2>/dev/null || true
	fi

	if [ -s "$tmp_j" ]; then
		KOTA_BOARD="$(_kota_json_str board_name "$tmp_j")"
		KOTA_MODEL="$(_kota_json_str model "$tmp_j")"
		KOTA_TARGET="$(_kota_json_str target "$tmp_j" '@.release.target')"
		KOTA_OWRT_VER="$(_kota_json_str version "$tmp_j" '@.release.version')"
		KOTA_KVER="$(_kota_json_str kernel "$tmp_j")"
	fi
	rm -f "$tmp_j" 2>/dev/null || true

	[ -n "$KOTA_BOARD" ] || [ ! -r "${root_p}/tmp/sysinfo/board_name" ] || KOTA_BOARD="$(cat "${root_p}/tmp/sysinfo/board_name" 2>/dev/null | tr -d '\r\n' || true)"
	[ -n "$KOTA_MODEL" ] || [ ! -r "${root_p}/tmp/sysinfo/model" ] || KOTA_MODEL="$(cat "${root_p}/tmp/sysinfo/model" 2>/dev/null | tr -d '\r\n' || true)"
	if [ -r "${root_p}/etc/openwrt_release" ]; then
		[ -n "$KOTA_OWRT_VER" ] || KOTA_OWRT_VER="$(sed -n "s/^DISTRIB_RELEASE=['\"]\([^'\"]*\)['\"].*/\1/p" "${root_p}/etc/openwrt_release" 2>/dev/null | head -n 1)"
		[ -n "$KOTA_TARGET" ] || KOTA_TARGET="$(sed -n "s/^DISTRIB_TARGET=['\"]\([^'\"]*\)['\"].*/\1/p" "${root_p}/etc/openwrt_release" 2>/dev/null | head -n 1)"
	fi
	[ -n "$KOTA_KVER" ] || KOTA_KVER="${ARK_TEST_KVER:-$(cat "${root_p}/proc/sys/kernel/osrelease" 2>/dev/null || uname -r 2>/dev/null || true)}"
}

_kota_detect_local_kernel_meta() {
	local root_p="${ARK_ROOT:-}" rf line
	KOTA_IS_ARK=0
	KOTA_ARK_REV=""
	KOTA_CUR_REL_TAG=""
	KOTA_CUR_VERMAGIC=""
	KOTA_LOCAL_ARK_VER=""
	KOTA_CUR_IMG_SHA=""
	KOTA_LEGACY_FEED=0
	KOTA_PKG_MGR="none"

	if [ -f "${ARK_LIB_DIR}/qos-resources.sh" ]; then
		. "${ARK_LIB_DIR}/qos-resources.sh"
		ark_kernel_caps_load
		[ "${ARK_KCAP_RAW_CUSTOM:-0}" = "1" ] && KOTA_IS_ARK=1
	fi
	if [ -r "${root_p}/sys/kernel/ark_caps" ]; then
		KOTA_IS_ARK=1
		KOTA_ARK_REV="$(awk -F= '$1=="ark_rev"{print $2; exit}' "${root_p}/sys/kernel/ark_caps" 2>/dev/null | tr -d ' \t\r\n' || true)"
	fi

	if [ -n "${ARK_TEST_PKG_MGR:-}" ]; then
		KOTA_PKG_MGR="${ARK_TEST_PKG_MGR}"
	elif command -v apk >/dev/null 2>&1; then
		KOTA_PKG_MGR="apk"
	elif command -v opkg >/dev/null 2>&1; then
		KOTA_PKG_MGR="opkg"
	fi

	if [ -d "${root_p}/etc/apk/repositories.d" ]; then
		for rf in "${root_p}/etc/apk/repositories.d"/*.list; do
			[ -r "$rf" ] || continue
			if grep -q 'pkgs\.ark-router\.org' "$rf" 2>/dev/null; then
				KOTA_LEGACY_FEED=1
			fi
			if [ -z "$KOTA_CUR_REL_TAG" ]; then
				line="$(grep -E '(despensativo\.github\.io/ark-router-kernel|pkgs\.ark-router\.org)/[^/]+/targets/' "$rf" 2>/dev/null | head -n 1 || true)"
				if [ -n "$line" ]; then
					KOTA_CUR_REL_TAG="$(printf '%s' "$line" | sed -En 's#.*(ark-router-kernel|pkgs\.ark-router\.org)/([^/]+)/targets/.*#\2#p')"
				fi
			fi
			if [ -z "$KOTA_CUR_VERMAGIC" ]; then
				line="$(grep -E '/kmods/[^/]+-[0-9]+-[0-9a-f]{32}/' "$rf" 2>/dev/null | head -n 1 || true)"
				if [ -n "$line" ]; then
					KOTA_CUR_VERMAGIC="$(printf '%s' "$line" | sed -n 's|.*/kmods/[^/]*-[0-9]*-\([0-9a-f]*\)/.*|\1|p')"
				fi
			fi
		done
	fi

	if [ -z "$KOTA_CUR_VERMAGIC" ] && [ -r "${root_p}/etc/apk/world" ]; then
		KOTA_CUR_VERMAGIC="$(sed -n 's/^kernel=[^~]*~\([0-9a-f]\{32\}\).*/\1/p' "${root_p}/etc/apk/world" 2>/dev/null | head -n 1 || true)"
	fi

	# Fallback to fail-closed ROM capability manifest (covers embedded offline /usr/share/ark-local-feed/)
	if [ -r "${root_p}/usr/lib/ark-kernel/caps" ]; then
		local _caps_krel="" _caps_rev="" _caps_tag="" _caps_vm=""
		_caps_krel="$(awk -F= '$1=="kernel_release"{print $2; exit}' "${root_p}/usr/lib/ark-kernel/caps" 2>/dev/null | tr -d ' \t\r\n' || true)"
		if [ -z "$_caps_krel" ] || [ -z "$KOTA_KVER" ] || [ "$_caps_krel" = "$KOTA_KVER" ]; then
			if [ -z "$KOTA_ARK_REV" ]; then
				_caps_rev="$(awk -F= '$1=="ark_rev"{print $2; exit}' "${root_p}/usr/lib/ark-kernel/caps" 2>/dev/null | tr -d ' \t\r\n' || true)"
				[ -n "$_caps_rev" ] && KOTA_ARK_REV="$_caps_rev"
			fi
			if [ -z "$KOTA_CUR_REL_TAG" ]; then
				_caps_tag="$(awk -F= '$1=="release_tag"{print $2; exit}' "${root_p}/usr/lib/ark-kernel/caps" 2>/dev/null | tr -d ' \t\r\n' || true)"
				[ -n "$_caps_tag" ] && KOTA_CUR_REL_TAG="$_caps_tag"
			fi
			if [ -z "$KOTA_CUR_VERMAGIC" ]; then
				_caps_vm="$(awk -F= '$1=="vermagic"{print $2; exit}' "${root_p}/usr/lib/ark-kernel/caps" 2>/dev/null | tr -d ' \t\r\n' || true)"
				[ -n "$_caps_vm" ] && KOTA_CUR_VERMAGIC="$_caps_vm"
			fi
		fi
	fi

	if [ -z "$KOTA_ARK_REV" ] && [ -n "$KOTA_CUR_REL_TAG" ]; then
		KOTA_ARK_REV="$(printf '%s' "$KOTA_CUR_REL_TAG" | sed -n 's/.*-ark\([0-9][0-9]*\).*/\1/p' | head -n 1 || true)"
	fi

	# Embedded ARK Router version (isolated under ARK_ROOT during tests)
	if [ -r "${root_p}/usr/share/ark-router/VERSION" ]; then
		KOTA_LOCAL_ARK_VER="$(head -n 1 "${root_p}/usr/share/ark-router/VERSION" 2>/dev/null | tr -d ' \t\r\n' || true)"
	elif [ -z "$root_p" ] && command -v ark_current_version >/dev/null 2>&1; then
		KOTA_LOCAL_ARK_VER="$(ark_current_version 2>/dev/null | head -n 1 | tr -d ' \t\r\n' || true)"
	fi
	if [ -n "$KOTA_LOCAL_ARK_VER" ]; then
		KOTA_LOCAL_ARK_VER="$(printf '%s' "$KOTA_LOCAL_ARK_VER" | sed -n 's/^v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\(\.[0-9][0-9]*\)\{0,1\}\).*/\1/p' | head -n 1)"
	fi

	# Immutable ROM image SHA-256 stamp (optional, written into SquashFS at build time)
	if [ -r "${root_p}/usr/lib/ark-kernel/image.sha256" ]; then
		local _img_sha_raw
		_img_sha_raw="$(awk 'NR==1{print $1; exit}' "${root_p}/usr/lib/ark-kernel/image.sha256" 2>/dev/null | tr 'A-F' 'a-f' | tr -d '\r\n' || true)"
		case "$_img_sha_raw" in
			*[!0-9a-f]*) ;;
			*) [ "${#_img_sha_raw}" -eq 64 ] && KOTA_CUR_IMG_SHA="$_img_sha_raw" ;;
		esac
	fi
}

_kota_compare_semver() {
	# Compares numeric major.minor.patch. Prints: 1 (a > b), -1 (a < b), 0 (equal or incomparable).
	awk -v a="$1" -v b="$2" '
	function parse_sv(s, out,    tmp, parts, n) {
		tmp = s
		sub(/^v/, "", tmp)
		if (!match(tmp, /^[0-9]+\.[0-9]+(\.[0-9]+)?/)) return 0
		tmp = substr(tmp, RSTART, RLENGTH)
		n = split(tmp, parts, ".")
		out[1] = parts[1] + 0
		out[2] = parts[2] + 0
		out[3] = (n >= 3 ? parts[3] + 0 : 0)
		return 1
	}
	BEGIN {
		if (!parse_sv(a, av) || !parse_sv(b, bv)) { print 0; exit }
		for (i = 1; i <= 3; i++) {
			if (av[i] > bv[i]) { print 1; exit }
			if (av[i] < bv[i]) { print -1; exit }
		}
		print 0
	}'
}

_kota_compare_ark_ver() {
	# Compares numeric (owrt_major, owrt_minor, owrt_patch, ark_rev) between local and catalog.
	# Prints: 1 (local > catalog), -1 (local < catalog), 0 (equal or incomparable).
	awk -v lowrt="$1" -v lrev="$2" -v ltag="$3" -v ctag="$4" '
	function parse_owrt(s, out,    tmp, parts, n) {
		tmp = s
		if (!match(tmp, /^[0-9]+\.[0-9]+(\.[0-9]+)?/)) return 0
		tmp = substr(tmp, RSTART, RLENGTH)
		n = split(tmp, parts, ".")
		out[1] = parts[1] + 0
		out[2] = parts[2] + 0
		out[3] = (n >= 3 ? parts[3] + 0 : 0)
		return 1
	}
	function parse_rev(s,    tmp) {
		tmp = s
		if (match(tmp, /-ark[0-9]+/)) {
			tmp = substr(tmp, RSTART + 4, RLENGTH - 4)
			return tmp + 0
		}
		return 0
	}
	BEGIN {
		lok = parse_owrt(ltag, lv)
		if (!lok) lok = parse_owrt(lowrt, lv)
		cok = parse_owrt(ctag, cv)
		lr = parse_rev(ltag)
		if (lrev ~ /^[0-9]+$/ && (lrev + 0) > lr) lr = lrev + 0
		cr = parse_rev(ctag)
		if (!lok || !cok || lr <= 0 || cr <= 0) {
			print 0
			exit
		}
		for (i = 1; i <= 3; i++) {
			if (lv[i] > cv[i]) { print 1; exit }
			if (lv[i] < cv[i]) { print -1; exit }
		}
		if (lr > cr) { print 1; exit }
		if (lr < cr) { print -1; exit }
		print 0
	}'
}

_kota_list_installed_kmods() {
	local out_f="$1" root_p="${ARK_ROOT:-}"
	: > "$out_f"
	if [ -n "$root_p" ] && [ -r "${root_p}/tmp/mock-installed-kmods.txt" ]; then
		LC_ALL=C sort -u "${root_p}/tmp/mock-installed-kmods.txt" > "$out_f"
		return 0
	fi
	if [ "$KOTA_PKG_MGR" = "apk" ] && command -v apk >/dev/null 2>&1; then
		apk list -I 'kmod-*' 2>/dev/null | awk '{print $1}' | sed -E 's/-[0-9]+\.[0-9]+.*$//' | LC_ALL=C sort -u > "$out_f" || true
	elif [ "$KOTA_PKG_MGR" = "opkg" ] && command -v opkg >/dev/null 2>&1; then
		opkg list-installed 2>/dev/null | awk '$1 ~ /^kmod-/ {print $1}' | LC_ALL=C sort -u > "$out_f" || true
	fi
}

_kota_list_world_pkgs() {
	local out_f="$1" root_p="${ARK_ROOT:-}"
	: > "$out_f"
	if [ -r "${root_p}/etc/apk/world" ]; then
		sed -E 's/[=><].*$//' "${root_p}/etc/apk/world" 2>/dev/null | awk 'NF > 0 {print $1}' | LC_ALL=C sort -u > "$out_f" || true
	elif [ -n "$root_p" ] && [ -r "${root_p}/tmp/mock-world-pkgs.txt" ]; then
		LC_ALL=C sort -u "${root_p}/tmp/mock-world-pkgs.txt" > "$out_f"
	elif [ "$KOTA_PKG_MGR" = "opkg" ] && command -v opkg >/dev/null 2>&1; then
		opkg list-installed 2>/dev/null | awk 'NF > 0 {print $1}' | LC_ALL=C sort -u > "$out_f" || true
	fi
}

_kota_valid_sysupgrade_name() {
	local name="$1"
	[ -n "$name" ] || return 1
	case "$name" in
		*..*|*/*|*" "*|*"	"*) return 1 ;;
	esac
	case "$name" in
		*factory*|*initramfs*|*preloader*|*bl2*|*fip*|*uboot*|*u-boot*|*gpt*) return 1 ;;
	esac
	case "$name" in
		*sysupgrade*.bin|*sysupgrade*.img|*sysupgrade*.img.gz|*sysupgrade*.tar|*sysupgrade*.itb) return 0 ;;
		*) return 1 ;;
	esac
}

_kota_detect_qsdk_or_oem() {
	local root_p="${ARK_ROOT:-}"
	if [ -e "${root_p}/sbin/qcawificfg80211" ] || [ -e "${root_p}/usr/sbin/qca-hostapd" ]; then
		return 0
	fi
	if [ -r "${root_p}/etc/openwrt_release" ] && grep -qi 'qsdk' "${root_p}/etc/openwrt_release" 2>/dev/null; then
		return 0
	fi
	return 1
}

_kota_mtd_firmware_bytes() {
	local mtd_f="${ARK_TEST_PROC_MTD:-${ARK_ROOT:-}/proc/mtd}" hex_sz
	[ -r "$mtd_f" ] || { printf '0'; return 0; }
	hex_sz="$(awk '
		$0 ~ /"firmware"[ \t]*$/ {
			gsub(/^0x/, "", $2)
			print $2
			exit
		}
	' "$mtd_f" 2>/dev/null || true)"
	case "$hex_sz" in
		''|*[!0-9a-fA-F]*) printf '0' ;;
		*) printf '%d' "0x${hex_sz}" 2>/dev/null || printf '0' ;;
	esac
}

_kota_branch_prefix() {
	# Extracts major.minor OpenWrt branch (e.g. 25.12.6-ark2 -> 25.12)
	printf '%s' "$1" | sed -n 's/^\([0-9][0-9]*\.[0-9][0-9]*\)\..*/\1/p' | head -n 1
}

_kota_storage_mb() {
	local root_p="${ARK_ROOT:-}"
	if [ -n "${ARK_TEST_TMP_AVAIL_MB:-}" ]; then
		KOTA_TMP_MB="${ARK_TEST_TMP_AVAIL_MB}"
	else
		KOTA_TMP_MB="$(df -m "${root_p}/tmp" 2>/dev/null | awk 'NR==2 {print $4}')"
	fi
	if [ -n "${ARK_TEST_OVL_TOTAL_MB:-}" ]; then
		KOTA_OVL_TOTAL_MB="${ARK_TEST_OVL_TOTAL_MB}"
	else
		KOTA_OVL_TOTAL_MB="$(df -m "${root_p}/overlay" 2>/dev/null | awk 'NR==2 {print $2}')"
	fi
	if [ -n "${ARK_TEST_OVL_AVAIL_MB:-}" ]; then
		KOTA_OVL_AVAIL_MB="${ARK_TEST_OVL_AVAIL_MB}"
	else
		KOTA_OVL_AVAIL_MB="$(df -m "${root_p}/overlay" 2>/dev/null | awk 'NR==2 {print $4}')"
	fi
	case "$KOTA_TMP_MB" in ''|*[!0-9]*) KOTA_TMP_MB=0 ;; esac
	case "$KOTA_OVL_TOTAL_MB" in ''|*[!0-9]*) KOTA_OVL_TOTAL_MB=0 ;; esac
	case "$KOTA_OVL_AVAIL_MB" in ''|*[!0-9]*) KOTA_OVL_AVAIL_MB=0 ;; esac
}

ark_kernel_ota_check_json() {
	local root_p="${ARK_ROOT:-}" feed_base work_d cat_f match_line alt_board
	local state="unsupported" anti_brick="false" matched="false" error_msg=""
	local rel_tag="" cat_target="" cat_kver="" cat_vermagic="" cat_status=""
	local bin_name="" bin_sha="" stock_url="" rel_url="" kmods_url="" kmod_feed_cnt=0 cat_ark_ver=""
	local update_reason="" image_sha_changed="false"
	local kmods_inst_cnt=0 kmods_miss_cnt=0 manifest_cnt=0 extra_cnt=0
	local kmods_audit_ok="false" cat_branch="" local_branch=""
	local need_tmp_mb=45 space_ok="false" can_ark="false" can_stock="false" is_16mb="false"
	local kmods_miss_json="[]" extra_pkgs_json="[]"
	local kmods_f inst_km_f miss_km_f man_f world_f extra_f pkg km board_slug

	feed_base="$(_kota_feed_base)"
	_kota_detect_board
	_kota_detect_local_kernel_meta
	_kota_storage_mb

	work_d="${root_p}/tmp/.ark-kota-chk.$$"
	mkdir -p "$work_d" 2>/dev/null || true
	cat_f="${work_d}/catalog.txt"
	kmods_f="${work_d}/kmods-list.txt"
	inst_km_f="${work_d}/inst-kmods.txt"
	miss_km_f="${work_d}/miss-kmods.txt"
	man_f="${work_d}/manifest.txt"
	world_f="${work_d}/world.txt"
	extra_f="${work_d}/extra.txt"
	: > "$miss_km_f"; : > "$extra_f"

	if [ "$KOTA_OVL_TOTAL_MB" -gt 0 ] && [ "$KOTA_OVL_TOTAL_MB" -lt 12 ]; then
		is_16mb="true"
		need_tmp_mb=25
	fi
	[ "$KOTA_TMP_MB" -ge "$need_tmp_mb" ] && space_ok="true"

	if _kota_detect_qsdk_or_oem; then
		state="unsupported_firmware"
		anti_brick="true"
		error_msg="BLOQUEIO ANTI-BRICK: firmware OEM/QSDK detectado. Flash via Kernel OTA e permitido apenas em OpenWrt oficial compativel."
	elif ! _kota_fetch_file "${feed_base}/catalog.txt" "$cat_f" 15; then
		state="offline"
		error_msg="Nao foi possivel consultar o catalogo HTTPS do ARK Kernel (${feed_base}/catalog.txt). Verifique internet, NTP e ca-bundle."
	else
		match_line="$(awk -F'|' -v b="$KOTA_BOARD" '($0 !~ /^#/) && ($1 == b) {print; exit}' "$cat_f" 2>/dev/null || true)"
		if [ -z "$match_line" ]; then
			alt_board=""
			case "$KOTA_BOARD" in
				*-ubootmod) alt_board="${KOTA_BOARD%-ubootmod}-stock" ;;
				*-stock)    alt_board="${KOTA_BOARD%-stock}-ubootmod" ;;
			esac
			if [ -n "$alt_board" ] && awk -F'|' -v b="$alt_board" '($0 !~ /^#/) && ($1 == b) {found=1} END{exit !found}' "$cat_f" 2>/dev/null; then
				state="layout_mismatch"
				anti_brick="true"
				error_msg="BLOQUEIO ANTI-BRICK: placa '${KOTA_BOARD}' e incompativel com o layout publicado '${alt_board}' (-stock vs -ubootmod)."
			else
				state="unsupported"
			fi
		else
			matched="true"
			rel_tag="$(printf '%s' "$match_line" | awk -F'|' '{print $2}')"
			cat_target="$(printf '%s' "$match_line" | awk -F'|' '{print $3 "/" $4}')"
			cat_kver="$(printf '%s' "$match_line" | awk -F'|' '{print $5}')"
			cat_vermagic="$(printf '%s' "$match_line" | awk -F'|' '{print $6}')"
			cat_status="$(printf '%s' "$match_line" | awk -F'|' '{print $7}')"
			bin_name="$(printf '%s' "$match_line" | awk -F'|' '{print $8}')"
			bin_sha="$(printf '%s' "$match_line" | awk -F'|' '{print $9}')"
			stock_url="$(printf '%s' "$match_line" | awk -F'|' '{print $10}')"
			rel_url="$(printf '%s' "$match_line" | awk -F'|' '{print $11}')"
			kmods_url="$(printf '%s' "$match_line" | awk -F'|' '{print $12}')"
			kmod_feed_cnt="$(printf '%s' "$match_line" | awk -F'|' '{print $13}')"
			cat_ark_ver="$(printf '%s' "$match_line" | awk -F'|' '{print $14}' | tr -d ' \t\r\n')"
			cat_ark_ver="$(printf '%s' "$cat_ark_ver" | sed -n 's/^v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\(\.[0-9][0-9]*\)\{0,1\}\).*/\1/p' | head -n 1)"
			case "$kmod_feed_cnt" in ''|*[!0-9]*) kmod_feed_cnt=0 ;; esac
			cat_branch="$(_kota_branch_prefix "$rel_tag")"
			local_branch="$(_kota_branch_prefix "$KOTA_OWRT_VER")"

			if [ -n "$KOTA_TARGET" ] && [ "$KOTA_TARGET" != "$cat_target" ]; then
				state="layout_mismatch"
				anti_brick="true"
				error_msg="BLOQUEIO ANTI-BRICK: target local '${KOTA_TARGET}' diverge do catalogo '${cat_target}'."
			elif [ "$cat_status" != "VALIDATED_HW" ]; then
				state="unvalidated_build"
				anti_brick="true"
				error_msg="BLOQUEIO ANTI-BRICK: imagem do catalogo ainda nao possui selo VALIDATED_HW (status='${cat_status}')."
			elif ! _kota_valid_sysupgrade_name "$bin_name"; then
				state="invalid_catalog"
				anti_brick="true"
				error_msg="BLOQUEIO ANTI-BRICK: nome do binario '${bin_name}' nao e uma imagem sysupgrade segura."
			elif [ -n "$cat_branch" ] && { [ -z "$local_branch" ] || [ "$local_branch" != "$cat_branch" ] || [ "$KOTA_PKG_MGR" != "apk" ]; }; then
				state="version_mismatch"
				anti_brick="true"
				error_msg="BLOQUEIO ANTI-BRICK: roteador em OpenWrt '${KOTA_OWRT_VER:-desconhecido}' (${KOTA_PKG_MGR}). Atualize primeiro para OpenWrt ${cat_branch}.x Stock (apk) antes de instalar o ARK Kernel ${cat_branch}.x."
			else
				if [ "$KOTA_IS_ARK" != "1" ]; then
					state="ark_available"
				elif [ "$KOTA_LEGACY_FEED" = "1" ]; then
					state="update_available"
					update_reason="legacy_feed"
				else
					local _ver_cmp _bin_sha_lc="" _ark_cmp=""
					[ "${#bin_sha}" -eq 64 ] && _bin_sha_lc="$(printf '%s' "$bin_sha" | tr 'A-F' 'a-f')"
					_ver_cmp="$(_kota_compare_ark_ver "$KOTA_OWRT_VER" "$KOTA_ARK_REV" "$KOTA_CUR_REL_TAG" "$rel_tag")"
					if [ "$_ver_cmp" = "1" ]; then
						state="ahead_of_catalog"
					elif [ "$_ver_cmp" = "-1" ]; then
						state="update_available"
						update_reason="kernel_update"
					elif [ -n "$KOTA_CUR_REL_TAG" ] && [ "$KOTA_CUR_REL_TAG" != "$rel_tag" ]; then
						state="update_available"
						update_reason="kernel_update"
					elif { [ -n "$KOTA_CUR_VERMAGIC" ] && [ "$KOTA_CUR_VERMAGIC" = "$cat_vermagic" ]; } || \
					     { [ -n "$KOTA_CUR_REL_TAG" ] && [ "$KOTA_CUR_REL_TAG" = "$rel_tag" ]; }; then
						if [ -n "$cat_ark_ver" ] && [ -n "$KOTA_LOCAL_ARK_VER" ]; then
							_ark_cmp="$(_kota_compare_semver "$KOTA_LOCAL_ARK_VER" "$cat_ark_ver")"
						fi
						if [ "$_ark_cmp" = "-1" ]; then
							state="update_available"
							update_reason="ark_router_update"
							[ -n "$KOTA_CUR_IMG_SHA" ] && [ -n "$_bin_sha_lc" ] && [ "$KOTA_CUR_IMG_SHA" != "$_bin_sha_lc" ] && image_sha_changed="true"
						elif [ "$_ark_cmp" = "1" ]; then
							state="up_to_date"
							update_reason="local_ark_newer"
						elif [ -n "$KOTA_CUR_IMG_SHA" ] && [ -n "$_bin_sha_lc" ] && [ "$KOTA_CUR_IMG_SHA" != "$_bin_sha_lc" ]; then
							state="update_available"
							update_reason="image_rebuilt"
							image_sha_changed="true"
						else
							state="up_to_date"
						fi
					else
						state="update_available"
						update_reason="kernel_update"
					fi
				fi

				# Audit installed kmods against published kmods-list.txt (fail-closed)
				_kota_list_installed_kmods "$inst_km_f"
				kmods_inst_cnt="$(wc -l < "$inst_km_f" | tr -d ' ')"
				if [ -n "$kmods_url" ] && _kota_fetch_file "$kmods_url" "$kmods_f" 15 && [ -s "$kmods_f" ]; then
					kmods_audit_ok="true"
					if [ "$kmods_inst_cnt" -gt 0 ]; then
						while IFS= read -r km; do
							[ -n "$km" ] || continue
							grep -Fxq "$km" "$kmods_f" 2>/dev/null || printf '%s\n' "$km" >> "$miss_km_f"
						done < "$inst_km_f"
						kmods_miss_cnt="$(wc -l < "$miss_km_f" | tr -d ' ')"
					fi
				fi

				# Audit user world packages against published manifest-${board_slug}.txt (fallback manifest.txt)
				_kota_list_world_pkgs "$world_f"
				board_slug="$(printf '%s' "$KOTA_BOARD" | sed -E 's/[^A-Za-z0-9._-]/_/g')"
				if { [ -n "$board_slug" ] && _kota_fetch_file "${feed_base}/${rel_tag}/manifest-${board_slug}.txt" "$man_f" 15; } || \
				   _kota_fetch_file "${feed_base}/${rel_tag}/manifest.txt" "$man_f" 15; then
					local man_norm_f="${work_d}/manifest.norm"
					awk 'NF > 0 {print $1}' "$man_f" | tr -d '\r' > "$man_norm_f" 2>/dev/null || : > "$man_norm_f"
					manifest_cnt="$(wc -l < "$man_norm_f" | tr -d ' ')"
					while IFS= read -r pkg; do
						[ -n "$pkg" ] || continue
						case "$pkg" in
							kernel|libc|libgcc*|base-files|kmod-*|luci-app-ark-router*|nftables|wpad-basic-*) continue ;;
						esac
						grep -Fxq "$pkg" "$man_norm_f" 2>/dev/null || printf '%s\n' "$pkg" >> "$extra_f"
					done < "$world_f"
					extra_cnt="$(wc -l < "$extra_f" | tr -d ' ')"
				fi

				[ "$space_ok" = "true" ] && [ "$anti_brick" = "false" ] && [ "$kmods_audit_ok" = "true" ] && [ "$state" != "ahead_of_catalog" ] && can_ark="true"
				if [ "$KOTA_IS_ARK" = "1" ] && [ "$space_ok" = "true" ] && [ "$anti_brick" = "false" ] && [ -n "$stock_url" ]; then
					case "$stock_url" in
						https://downloads.openwrt.org/*)
							_kota_valid_sysupgrade_name "${stock_url##*/}" && can_stock="true"
							;;
					esac
				fi
			fi
		fi
	fi

	kmods_miss_json="$(_kota_json_array_from_file "$miss_km_f" 25)"
	extra_pkgs_json="$(_kota_json_array_from_file "$extra_f" 25)"
	rm -rf "$work_d" 2>/dev/null || true

	printf '{"ok":%s,"state":"%s","update_reason":"%s","local_ark_version":"%s","image_sha_changed":%s,"matched":%s,"anti_brick_blocked":%s,"error":"%s","board":"%s","model":"%s","target":"%s","openwrt_version":"%s","kernel":"%s","pkg_mgr":"%s","is_ark_kernel":%s,"ark_rev":"%s","current_rel_tag":"%s","current_vermagic":"%s","legacy_feed_detected":%s,"is_16mb_flash":%s,"tmp_avail_mb":%s,"need_tmp_mb":%s,"overlay_avail_mb":%s,"overlay_total_mb":%s,"space_ok":%s,"can_install_ark":%s,"can_restore_stock":%s,"catalog":{"rel_tag":"%s","target":"%s","kver":"%s","vermagic":"%s","status":"%s","bin_name":"%s","bin_sha256":"%s","stock_url":"%s","release_url":"%s","kmods_url":"%s","kmod_feed_count":%s,"manifest_pkg_count":%s,"ark_ver":"%s"},"audit":{"kmods_audit_ok":%s,"kmods_installed":%s,"kmods_missing_count":%s,"kmods_missing":%s,"extra_pkgs_count":%s,"extra_pkgs":%s},"feed_base":"%s"}\n' \
		"$([ -z "$error_msg" ] || [ "$anti_brick" = "true" ] && printf 'true' || printf 'false')" \
		"$(json_escape "$state")" "$(json_escape "$update_reason")" "$(json_escape "$KOTA_LOCAL_ARK_VER")" "$image_sha_changed" \
		"$matched" "$anti_brick" "$(json_escape "$error_msg")" \
		"$(json_escape "$KOTA_BOARD")" "$(json_escape "$KOTA_MODEL")" "$(json_escape "$KOTA_TARGET")" \
		"$(json_escape "$KOTA_OWRT_VER")" "$(json_escape "$KOTA_KVER")" "$(json_escape "$KOTA_PKG_MGR")" \
		"$([ "$KOTA_IS_ARK" = "1" ] && printf 'true' || printf 'false')" \
		"$(json_escape "$KOTA_ARK_REV")" "$(json_escape "$KOTA_CUR_REL_TAG")" "$(json_escape "$KOTA_CUR_VERMAGIC")" \
		"$([ "$KOTA_LEGACY_FEED" = "1" ] && printf 'true' || printf 'false')" \
		"$is_16mb" "$KOTA_TMP_MB" "$need_tmp_mb" "$KOTA_OVL_AVAIL_MB" "$KOTA_OVL_TOTAL_MB" \
		"$space_ok" "$can_ark" "$can_stock" \
		"$(json_escape "$rel_tag")" "$(json_escape "$cat_target")" "$(json_escape "$cat_kver")" \
		"$(json_escape "$cat_vermagic")" "$(json_escape "$cat_status")" "$(json_escape "$bin_name")" \
		"$(json_escape "$bin_sha")" "$(json_escape "$stock_url")" "$(json_escape "$rel_url")" \
		"$(json_escape "$kmods_url")" "$kmod_feed_cnt" "$manifest_cnt" "$(json_escape "$cat_ark_ver")" \
		"$kmods_audit_ok" "$kmods_inst_cnt" "$kmods_miss_cnt" "$kmods_miss_json" "$extra_cnt" "$extra_pkgs_json" \
		"$(json_escape "$feed_base")"
}

_kota_download_github_bin() {
	local rel_tag="$1" bin_name="$2" dest="$3"
	local direct_url="https://github.com/${ARK_KERNEL_REPO_DEFAULT}/releases/download/v${rel_tag}/${bin_name}"
	local meta_f="${ARK_ROOT:-}/tmp/.ark-kota-ghmeta.$$" api_url=""

	if [ -n "${ARK_ROOT:-}" ] && [ -n "${ARK_KERNEL_OTA_MOCK_DIR:-}" ]; then
		_kota_fetch_file "$direct_url" "$dest" 120 && return 0
		return 1
	fi
	if command -v curl >/dev/null 2>&1; then
		if ark_http_download_strict "$direct_url" "$dest" 180; then
			return 0
		fi
	fi
	# [AL-ARK-028] Fallback via GitHub Release Asset API to avoid uclient-fetch >4096B CSP header issue
	if ark_http_download_strict "https://api.github.com/repos/${ARK_KERNEL_REPO_DEFAULT}/releases/tags/v${rel_tag}" "$meta_f" 25 "Accept: application/vnd.github+json"; then
		api_url="$(ark_github_release_asset_api_url "$meta_f" "$bin_name" 2>/dev/null || true)"
		rm -f "$meta_f" 2>/dev/null || true
		if [ -n "$api_url" ]; then
			if ark_http_download_strict "$api_url" "$dest" 180 "Accept: application/octet-stream"; then
				return 0
			fi
		fi
	fi
	rm -f "$meta_f" 2>/dev/null || true
	ark_http_download_strict "$direct_url" "$dest" 180
}

_kota_worker_run() {
	local track="$1" rel_tag="$2" bin_name="$3" bin_sha="$4" stock_url="$5"
	local root_p="${ARK_ROOT:-}"
	local status_f="${root_p}/tmp/ark-kernel-ota.status"
	local log_f="${root_p}/tmp/ark-kernel-ota.log"
	local pid_f="${root_p}/tmp/ark-kernel-ota.pid"
	local img_f="${root_p}/tmp/ark-kernel-ota-image.bin"
	local sums_f="${root_p}/tmp/ark-kernel-ota-sha256sums.txt"
	local bak_f="${root_p}/tmp/ark-pre-kernel-backup.tar.gz"
	local exp_sha="" local_sha="" stock_dir="" stock_bn=""

	echo "$$" > "$pid_f"
	printf 'running\n' > "$status_f"
	: > "$log_f"

	_kota_log() { printf '%s %s\n' "$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')" "$*" >> "$log_f"; }
	_kota_fail() {
		_kota_log "ERRO: $*"
		rm -f "$img_f" "$sums_f" "$pid_f" 2>/dev/null || true
		printf 'error\n' > "$status_f"
		exit 1
	}

	_kota_log "Iniciando operacao Kernel OTA (canal=${track}, release=v${rel_tag})..."
	rm -f "$img_f" "$sums_f" 2>/dev/null || true
	_kota_storage_mb
	local min_tmp_now=45
	[ "$KOTA_OVL_TOTAL_MB" -gt 0 ] && [ "$KOTA_OVL_TOTAL_MB" -lt 12 ] && min_tmp_now=25
	[ "$KOTA_TMP_MB" -ge "$min_tmp_now" ] || _kota_fail "Espaco insuficiente em /tmp (${KOTA_TMP_MB} MB livres; minimo ${min_tmp_now} MB)."

	if command -v sysupgrade >/dev/null 2>&1 && [ "${ARK_KERNEL_OTA_DRY_FLASH:-0}" != "1" ]; then
		_kota_log "Gerando backup de seguranca em ${bak_f}..."
		sysupgrade -b "$bak_f" >> "$log_f" 2>&1 || _kota_log "Aviso: backup auxiliar em /tmp falhou; sysupgrade preservara configuracoes."
	fi

	if [ "$track" = "ark" ]; then
		_kota_valid_sysupgrade_name "$bin_name" || _kota_fail "Anti-brick: nome de binario '${bin_name}' rejeitado (exige imagem sysupgrade)."
		case "$bin_sha" in
			[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]*)
				[ "${#bin_sha}" -eq 64 ] || _kota_fail "Hash SHA-256 invalido no catalogo oficial."
				;;
			*) _kota_fail "Hash SHA-256 ausente ou invalido no catalogo oficial." ;;
		esac
		exp_sha="$(printf '%s' "$bin_sha" | tr 'A-F' 'a-f')"
		_kota_log "Baixando imagem ARK Kernel (${bin_name}) com validacao TLS estrita..."
		_kota_download_github_bin "$rel_tag" "$bin_name" "$img_f" || _kota_fail "Falha ao baixar ${bin_name} via HTTPS estrito."
	elif [ "$track" = "stock" ]; then
		[ -n "$stock_url" ] || _kota_fail "URL de rollback OpenWrt Stock indisponivel para este modelo."
		case "$stock_url" in
			https://downloads.openwrt.org/*) ;;
			*) _kota_fail "URL Stock rejeitada (permitido apenas https://downloads.openwrt.org/)." ;;
		esac
		stock_dir="${stock_url%/*}"
		stock_bn="${stock_url##*/}"
		_kota_valid_sysupgrade_name "$stock_bn" || _kota_fail "Anti-brick: imagem Stock '${stock_bn}' rejeitada (exige sysupgrade)."
		_kota_log "Baixando sha256sums oficial de ${stock_dir}/sha256sums..."
		_kota_fetch_file "${stock_dir}/sha256sums" "$sums_f" 25 || _kota_fail "Falha ao baixar sha256sums oficial do OpenWrt."
		exp_sha="$(awk -v f="$stock_bn" '$2 == f || $2 == ("*" f) {print $1; exit}' "$sums_f" 2>/dev/null | tr 'A-F' 'a-f' || true)"
		[ "${#exp_sha}" -eq 64 ] || _kota_fail "Checksum de ${stock_bn} nao encontrado no sha256sums oficial do OpenWrt."
		_kota_log "Baixando imagem OpenWrt Stock oficial (${stock_bn}) com validacao TLS estrita..."
		_kota_fetch_file "$stock_url" "$img_f" 180 || _kota_fail "Falha ao baixar imagem Stock oficial."
		rm -f "$sums_f" 2>/dev/null || true
	else
		_kota_fail "Canal invalido: ${track}"
	fi

	printf 'verifying\n' > "$status_f"
	local img_bytes=0 mtd_fw_bytes=0 min_img_bytes="${ARK_KERNEL_OTA_MIN_BYTES:-4194304}" max_img_bytes="${ARK_KERNEL_OTA_MAX_BYTES:-67108864}"
	img_bytes="$(wc -c < "$img_f" 2>/dev/null | tr -d ' ' || echo 0)"
	case "$img_bytes" in ''|*[!0-9]*) img_bytes=0 ;; esac
	if [ "$img_bytes" -lt "$min_img_bytes" ] || [ "$img_bytes" -gt "$max_img_bytes" ]; then
		_kota_fail "Anti-brick: tamanho de imagem anomalo (${img_bytes} bytes; esperado ${min_img_bytes}..${max_img_bytes})."
	fi
	mtd_fw_bytes="$(_kota_mtd_firmware_bytes)"
	if [ "$mtd_fw_bytes" -gt 0 ] && [ "$img_bytes" -gt "$mtd_fw_bytes" ]; then
		_kota_fail "Anti-brick: imagem (${img_bytes} B) excede a particao firmware MTD (${mtd_fw_bytes} B). Flash abortado."
	fi
	if [ "$mtd_fw_bytes" -gt 0 ] && [ "$mtd_fw_bytes" -le 16777216 ]; then
		local _ovl_headroom=$((mtd_fw_bytes - img_bytes))
		if [ "$_ovl_headroom" -lt 1572864 ]; then
			_kota_fail "Anti-brick (16MB SPI-NOR): imagem (${img_bytes} B) deixa apenas ${_ovl_headroom} B de headroom na particao firmware (${mtd_fw_bytes} B; minimo 1572864 B para /overlay JFFS2). Flash abortado."
		fi
	fi
	_kota_log "Tamanho validado (${img_bytes} bytes). Verificando integridade SHA-256 da imagem baixada..."
	if command -v sha256sum >/dev/null 2>&1; then
		local_sha="$(sha256sum "$img_f" 2>/dev/null | awk '{print $1}' | tr 'A-F' 'a-f')"
	elif command -v shasum >/dev/null 2>&1; then
		local_sha="$(shasum -a 256 "$img_f" 2>/dev/null | awk '{print $1}' | tr 'A-F' 'a-f')"
	else
		_kota_fail "Utilitario sha256sum indisponivel."
	fi
	if [ "$local_sha" != "$exp_sha" ]; then
		_kota_fail "SHA-256 DIVERGENTE! Esperado=${exp_sha} | Baixado=${local_sha}. Flash abortado com seguranca."
	fi
	_kota_log "SHA-256 validado com 100% de correspondencia (${local_sha})."

	_kota_log "Executando teste anti-brick sysupgrade -T (sem gravar na flash)..."
	if [ "${ARK_KERNEL_OTA_DRY_FLASH:-0}" = "1" ]; then
		if [ -n "${ARK_KERNEL_OTA_MOCK_SYSUPGRADE_T:-}" ]; then
			if ! "$ARK_KERNEL_OTA_MOCK_SYSUPGRADE_T" "$img_f" >> "$log_f" 2>&1; then
				_kota_fail "sysupgrade -T recusou a imagem! Nunca force com -F."
			fi
		fi
		_kota_log "sysupgrade -T APROVADO (modo dry-run de teste)."
		rm -f "$pid_f" 2>/dev/null || true
		printf 'done_dry\n' > "$status_f"
		exit 0
	fi

	command -v sysupgrade >/dev/null 2>&1 || _kota_fail "Binario sysupgrade indisponivel."
	if ! sysupgrade -T "$img_f" >> "$log_f" 2>&1; then
		_kota_fail "sysupgrade -T RECUSOU A IMAGEM (incompativel com este hardware/layout). Flash abortado."
	fi
	_kota_log "sysupgrade -T APROVADO! Iniciando gravacao segura (sysupgrade -v preservando configuracoes)..."
	printf 'flashing\n' > "$status_f"
	sync 2>/dev/null || true
	sleep 2
	rm -f "$pid_f" 2>/dev/null || true
	sysupgrade -v "$img_f" >> "$log_f" 2>&1
}

handle_kernel_ota() {
	local action="$1" root_p="${ARK_ROOT:-}"
	local cache_f="${root_p}/tmp/ark-kernel-ota-check.json"
	local status_f="${root_p}/tmp/ark-kernel-ota.status"
	local log_f="${root_p}/tmp/ark-kernel-ota.log"
	local pid_f="${root_p}/tmp/ark-kernel-ota.pid"

	mkdir -p "${root_p}/tmp" 2>/dev/null || true

	case "$action" in
		kernel-ota-check)
			local force=0 now=0 mtime=0 age=999999 out
			case "${2:-}" in --force|force|1) force=1 ;; esac
			if [ "$force" = "0" ] && [ -s "$cache_f" ]; then
				now="$(date +%s 2>/dev/null || echo 0)"
				mtime="$(_ark_file_mtime "$cache_f" 2>/dev/null || echo 0)"
				age=$((now - mtime))
				if [ "$age" -ge 0 ] && [ "$age" -lt 600 ] && ! grep -q '"state":"offline"' "$cache_f" 2>/dev/null; then
					cat "$cache_f"
					return 0
				fi
			fi
			out="$(ark_kernel_ota_check_json)"
			printf '%s\n' "$out" > "${cache_f}.$$.tmp" 2>/dev/null && mv -f "${cache_f}.$$.tmp" "$cache_f" 2>/dev/null || true
			printf '%s\n' "$out"
			;;
		kernel-ota-status)
			cat "$status_f" 2>/dev/null || printf 'idle\n'
			;;
		kernel-ota-log)
			cat "$log_f" 2>/dev/null || true
			;;
		kernel-ota-start)
			local track="${2:-}" confirm="${3:-}" old_pid chk_f
			local state anti_brick space_ok can_ark can_stock kmods_audit_ok miss_cnt rel_tag bin_name bin_sha stock_url
			case "$track" in
				ark|stock) ;;
				*) echo "Canal invalido. Use: ark ou stock." >&2; return 1 ;;
			esac
			if [ -r "$pid_f" ]; then
				old_pid="$(cat "$pid_f" 2>/dev/null || true)"
				case "$old_pid" in ''|*[!0-9]*) old_pid="" ;; esac
				if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
					echo "running"
					return 0
				fi
			fi
			chk_f="${root_p}/tmp/.ark-kota-start-chk.$$"
			ark_kernel_ota_check_json > "$chk_f"
			state="$(_kota_json_str state "$chk_f")"
			anti_brick="$(grep -o '"anti_brick_blocked":true' "$chk_f" >/dev/null 2>&1 && echo 1 || echo 0)"
			space_ok="$(grep -o '"space_ok":true' "$chk_f" >/dev/null 2>&1 && echo 1 || echo 0)"
			can_ark="$(grep -o '"can_install_ark":true' "$chk_f" >/dev/null 2>&1 && echo 1 || echo 0)"
			can_stock="$(grep -o '"can_restore_stock":true' "$chk_f" >/dev/null 2>&1 && echo 1 || echo 0)"
			kmods_audit_ok="$(grep -o '"kmods_audit_ok":true' "$chk_f" >/dev/null 2>&1 && echo 1 || echo 0)"
			miss_cnt="$(sed -n 's/.*"kmods_missing_count":\([0-9]*\).*/\1/p' "$chk_f" | head -n 1)"
			case "$miss_cnt" in ''|*[!0-9]*) miss_cnt=0 ;; esac
			rel_tag="$(_kota_json_str rel_tag "$chk_f" '@.catalog.rel_tag')"
			bin_name="$(_kota_json_str bin_name "$chk_f" '@.catalog.bin_name')"
			bin_sha="$(_kota_json_str bin_sha256 "$chk_f" '@.catalog.bin_sha256')"
			stock_url="$(_kota_json_str stock_url "$chk_f" '@.catalog.stock_url')"
			rm -f "$chk_f" 2>/dev/null || true

			if [ "$anti_brick" = "1" ] || [ "$state" = "layout_mismatch" ] || [ "$state" = "version_mismatch" ] || [ "$state" = "unvalidated_build" ] || [ "$state" = "unsupported_firmware" ] || [ "$state" = "invalid_catalog" ]; then
				echo "Bloqueio anti-brick ativo: hardware, versao OpenWrt ou layout de particao incompativel." >&2
				return 1
			fi
			if [ "$space_ok" != "1" ]; then
				echo "Espaco insuficiente em /tmp para baixar e validar a imagem com seguranca." >&2
				return 1
			fi
			if [ "$track" = "ark" ]; then
				if [ "$kmods_audit_ok" != "1" ]; then
					echo "Auditoria de kmods incompleta (kmods-list.txt inacessivel). Flash bloqueado por seguranca." >&2
					return 1
				fi
				if [ "$state" = "ahead_of_catalog" ] && [ "$confirm" != "force_downgrade" ]; then
					echo "Bloqueio anti-downgrade: este roteador ja executa um Kernel ARK mais recente que o catalogo publico." >&2
					return 1
				fi
				if [ "$can_ark" != "1" ] || [ -z "$rel_tag" ] || [ -z "$bin_name" ] || [ -z "$bin_sha" ]; then
					echo "Nenhuma imagem ARK Kernel validada disponivel para este modelo." >&2
					return 1
				fi
				if [ "$miss_cnt" -gt 0 ] && [ "$confirm" != "force_missing_kmods" ]; then
					echo "Existem ${miss_cnt} kmod(s) instalados que nao constam neste feed. Confirme explicitamente ou recompile com o mesmo vermagic." >&2
					return 1
				fi
			else
				if [ "$can_stock" != "1" ] || [ -z "$stock_url" ]; then
					echo "Restauracao OpenWrt Stock indisponivel (o roteador ja esta em Stock ou sem imagem validada)." >&2
					return 1
				fi
			fi

			if [ "${ARK_KERNEL_OTA_SYNC_RUN:-0}" = "1" ]; then
				_kota_worker_run "$track" "$rel_tag" "$bin_name" "$bin_sha" "$stock_url"
			else
				( _kota_worker_run "$track" "$rel_tag" "$bin_name" "$bin_sha" "$stock_url" ) >/dev/null 2>&1 &
				printf 'started\n'
			fi
			;;
		*)
			echo "Acao kernel-ota desconhecida: $action" >&2
			return 1
			;;
	esac
}
