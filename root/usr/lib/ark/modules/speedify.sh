#!/bin/sh
# /usr/lib/ark/modules/speedify.sh - Speedify Bonding & Integration Module
# Compatible with BusyBox /bin/ash, OpenWrt 19.07 to 25.12

[ -z "${_ARK_SPEEDIFY_SH_LOADED:-}" ] || return 0
_ARK_SPEEDIFY_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
. "${ARK_LIB_DIR}/common.sh"
. "${ARK_LIB_DIR}/logging.sh"
. "${ARK_LIB_DIR}/validation.sh"

speedify_invalidate_cache() {
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
}

speedify_has_http_client() {
	command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || command -v uclient-fetch >/dev/null 2>&1
}

speedify_sanitize_uint() {
	local val="$1" fallback="${2:-0}"
	case "$val" in
		''|*[!0-9]*) printf '%s' "$fallback" ;;
		*) printf '%s' "$val" ;;
	esac
}

speedify_df_col() {
	local path="$1" col="${2:-4}" val=""
	if [ "$path" = "/overlay" ] && [ ! -d "/overlay" ]; then
		path="/"
	fi
	val="$(df -Pk "$path" 2>/dev/null | awk -v c="$col" 'NR==2{print $c}')"
	if [ -z "$val" ] && [ "$path" = "/overlay" ]; then
		val="$(df -Pk / 2>/dev/null | awk -v c="$col" 'NR==2{print $c}')"
	fi
	speedify_sanitize_uint "$val" 0
}

speedify_sanitize_json_array() {
	local raw="$1" one_line
	[ -n "$raw" ] || { printf '[]'; return 0; }
	printf '%s' "$raw" | jsonfilter -e '@' >/dev/null 2>&1 || { printf '[]'; return 0; }
	one_line="$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
	case "$one_line" in
		'['*']') printf '%s' "$one_line" ;;
		*) printf '[]' ;;
	esac
}

speedify_sanitize_json_object() {
	local raw="$1" one_line
	[ -n "$raw" ] || { printf '{}'; return 0; }
	printf '%s' "$raw" | jsonfilter -e '@' >/dev/null 2>&1 || { printf '{}'; return 0; }
	one_line="$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
	case "$one_line" in
		'{'*'}') printf '%s' "$one_line" ;;
		*) printf '{}' ;;
	esac
}

speedify_is_real_external_mount() {
	local mp="$1" root_dev overlay_dev mp_line mp_dev mp_fstype mp_opts
	[ -n "$mp" ] && [ -d "$mp" ] || return 1
	case "$mp" in
		/|/overlay|/opt|/tmp|/rom|/proc|/sys|/dev|*/..*|../*) return 1 ;;
	esac
	[ -r /proc/mounts ] || return 1
	mp_line="$(awk -v target="$mp" '$2 == target { line = $0 } END { if (line != "") print line }' /proc/mounts 2>/dev/null)"
	[ -n "$mp_line" ] || return 1
	mp_dev="$(printf '%s' "$mp_line" | awk '{print $1}')"
	mp_fstype="$(printf '%s' "$mp_line" | awk '{print $3}')"
	mp_opts="$(printf '%s' "$mp_line" | awk '{print $4}')"
	case "$mp_fstype" in
		tmpfs|overlay|squashfs|jffs2|ubifs|ramfs|proc|sysfs|devtmpfs|cgroup*|debugfs|tracefs|romfs) return 1 ;;
	esac
	case ",$mp_opts," in
		*,ro,*) return 1 ;;
	esac
	root_dev="$(awk '$2 == "/" { dev = $1 } END { print dev }' /proc/mounts 2>/dev/null)"
	overlay_dev="$(awk '$2 == "/overlay" { dev = $1 } END { print dev }' /proc/mounts 2>/dev/null)"
	[ -n "$mp_dev" ] || return 1
	[ "$mp_dev" != "$root_dev" ] || return 1
	[ -z "$overlay_dev" ] || [ "$mp_dev" != "$overlay_dev" ] || return 1
	return 0
}

speedify_external_runtime_exists() {
	local ext_target
	ext_target="$(uci -q get equipe_dashboard.speedify.external_target 2>/dev/null || true)"
	case "$ext_target" in
		''|/|/etc|/usr|/lib|/lib64|/var|/tmp|/overlay|/rom|/opt|*/..*|../*) return 1 ;;
		/*) ;;
		*) return 1 ;;
	esac
	[ -x "$ext_target/ark-router/speedify-root/usr/share/speedify/speedify_cli" ] && \
		[ -x "$ext_target/ark-router/speedify-root/usr/share/speedify/speedify" ]
}

speedify_pid_is_speedify() {
	local pid="$1"
	case "$pid" in ''|0|*[!0-9]*) return 1 ;; esac
	[ "$pid" != "$$" ] || return 1
	[ -r "/proc/$pid/cmdline" ] || return 1
	tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -qi 'speedify'
}

speedify_power_status_write() {
	local st="$1" msg="${2:-}" ts tmp_st dest
	dest="${ARK_ROOT:-}/tmp/ark-speedify-power.status"
	mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
	ts="$(date +%s 2>/dev/null || echo 0)"
	case "$ts" in ''|*[!0-9]*) ts=0 ;; esac
	tmp_st="$(umask 077; mktemp "${dest}.tmp.XXXXXX" 2>/dev/null || printf '%s.tmp.%s' "$dest" "$$")"
	printf '{"state":"%s","message":"%s","ts":%s}\n' "$(json_escape "$st")" "$(json_escape "$msg")" "$ts" >"$tmp_st" 2>/dev/null || { rm -f "$tmp_st" 2>/dev/null || true; return 1; }
	mv -f "$tmp_st" "$dest" 2>/dev/null || { rm -f "$tmp_st" 2>/dev/null || true; return 1; }
}

speedify_power_status_json() {
	local dest pid_file raw st bg_pid
	dest="${ARK_ROOT:-}/tmp/ark-speedify-power.status"
	pid_file="${ARK_ROOT:-}/tmp/ark-speedify-power.pid"
	if [ ! -f "$dest" ]; then
		printf '{"state":"idle","message":"","ts":0}\n'
		return 0
	fi
	raw="$(cat "$dest" 2>/dev/null || true)"
	raw="$(speedify_sanitize_json_object "$raw")"
	st="$(printf '%s' "$raw" | jsonfilter -e '@.state' 2>/dev/null || true)"
	if [ "$st" = "starting" ]; then
		bg_pid="$(cat "$pid_file" 2>/dev/null || true)"
		case "$bg_pid" in
			''|0|*[!0-9]*)
				speedify_power_status_write "error" "Processo de ativacao do Speedify encerrou inesperadamente."
				raw="$(cat "$dest" 2>/dev/null || printf '{"state":"error","message":"Processo encerrado","ts":0}')"
				;;
			*)
				if ! kill -0 "$bg_pid" 2>/dev/null; then
					rm -f "$pid_file" 2>/dev/null || true
					# Re-read status in case worker finished just before check
					raw="$(speedify_sanitize_json_object "$(cat "$dest" 2>/dev/null || true)")"
					st="$(printf '%s' "$raw" | jsonfilter -e '@.state' 2>/dev/null || true)"
					if [ "$st" = "starting" ]; then
						speedify_power_status_write "error" "Processo de ativacao do Speedify encerrou sem concluir."
						raw="$(cat "$dest" 2>/dev/null || printf '{"state":"error","message":"Processo encerrado","ts":0}')"
					fi
				fi
				;;
		esac
	fi
	printf '%s\n' "$(speedify_sanitize_json_object "$raw")"
}

speedify_restore_saved_config() {
	local f
	[ -d /etc/ark-router/speedify ] || return 0
	if [ -f /etc/ark-router/speedify/speedify.tar.gz ] && [ ! -d /etc/speedify ]; then
		mkdir -p /etc 2>/dev/null || true
		tar -xzf /etc/ark-router/speedify/speedify.tar.gz -C /etc 2>/dev/null || true
	fi
	if [ -f /etc/ark-router/speedify/settings.tar.gz ] && [ -d /usr/share/speedify ] && [ ! -d /usr/share/speedify/settings ]; then
		tar -xzf /etc/ark-router/speedify/settings.tar.gz -C /usr/share/speedify 2>/dev/null || true
	fi
	if [ -d /usr/share/speedify ]; then
		for f in /etc/ark-router/speedify/*.conf; do
			[ -f "$f" ] || continue
			[ -e "/usr/share/speedify/$(basename "$f")" ] || cp "$f" "/usr/share/speedify/$(basename "$f")" 2>/dev/null || true
		done
	fi
	return 0
}

speedify_detected_install_mode() {
	local saved_m
	if [ -x /tmp/ark-speedify-root/usr/share/speedify/speedify ]; then
		printf 'ram'
	elif speedify_external_runtime_exists; then
		printf 'external'
	elif [ -x /usr/share/speedify/speedify ] || [ -x /usr/bin/speedify ] || installed speedify; then
		printf 'internal'
	else
		saved_m="$(uci -q get equipe_dashboard.speedify.install_mode || true)"
		case "$saved_m" in
			internal|external|ram) printf '%s' "$saved_m" ;;
			*) printf 'auto' ;;
		esac
	fi
}

speedify_ipk_name() {
	local arch
	if command -v opkg >/dev/null 2>&1; then
		arch="$(opkg info kernel 2>/dev/null | grep Architecture: | cut -d ' ' -f 2 | tail -n 1)"
		case "$arch" in
			aarch64_cortex-a53|aarch64_cortex-a72|aarch64_generic|x86_64)
				printf 'speedify_%s.ipk' "$arch"
				return 0
				;;
		esac
	fi
	case "$(uname -m 2>/dev/null)" in
		aarch64) printf 'speedify_aarch64_cortex-a53.ipk' ;;
		x86_64) printf 'speedify_x86_64.ipk' ;;
		*) return 1 ;;
	esac
}

speedify_extract_package() {
	local pkg dest log_file
	pkg="$1"; dest="$2"
	log_file="${ARK_ROOT:-}/tmp/ark-speedify-extract.log"
	mkdir -p "$dest" "$(dirname "$log_file")"
	if command -v apk >/dev/null 2>&1; then
		apk --allow-untrusted extract --destination "$dest" "$pkg" >"$log_file" 2>&1 && return 0
	fi
	if tar -tzf "$pkg" >/dev/null 2>&1; then
		tar -xzf "$pkg" -C "$dest" >"$log_file" 2>&1 || { cat "$log_file" >&2; return 1; }
		if [ -f "$dest/data.tar.gz" ]; then
			if ! tar -xzf "$dest/data.tar.gz" -C "$dest" >>"$log_file" 2>&1; then
				cat "$log_file" >&2
				rm -f "$dest/data.tar.gz" "$dest/control.tar.gz" "$dest/debian-binary" 2>/dev/null || true
				return 1
			fi
			rm -f "$dest/data.tar.gz" "$dest/control.tar.gz" "$dest/debian-binary" 2>/dev/null || true
		fi
		return 0
	fi
	echo "Formato de pacote Speedify nao reconhecido para extracao: $pkg" >&2
	return 1
}

install_speedify_official() {
	local overlay_avail need_internal tmp inst_ok ipk_file ipk_tmp pkg_url pkg_tmp
	speedify_supported || { echo 'Arquitetura nao suportada pelo Speedify. Requer aarch64 ou x86_64.' >&2; return 3; }
	speedify_has_http_client || { echo 'Nenhum cliente HTTP (curl/wget/uclient-fetch) encontrado' >&2; return 3; }
	overlay_avail="$(speedify_df_col /overlay 4)"
	need_internal="$(speedify_sanitize_uint "$(uci -q get equipe_dashboard.speedify.min_internal_kb 2>/dev/null || printf '%s' "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")" "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")"
	[ "$overlay_avail" -ge "$need_internal" ] || { echo "Espaco interno insuficiente para Speedify. Livre: ${overlay_avail} KB; recomendado: ${need_internal} KB. Use armazenamento externo/extroot ou modo RAM experimental." >&2; return 3; }
	tmp="$(umask 077; mktemp "${TMPDIR:-/tmp}/ark-router-speedify-install.XXXXXX" 2>/dev/null || printf '%s/ark-router-speedify-install.%s.sh' "${TMPDIR:-/tmp}" "$$")"
	rm -f "$tmp"
	inst_ok=0
	if ark_http_download_strict "https://get.speedify.com" "$tmp" 35 && [ -s "$tmp" ]; then
		if ! head -n 1 "$tmp" 2>/dev/null | grep -Eqi '<!doctype|<html'; then
			sh "$tmp" --no-ui && inst_ok=1
		fi
	fi
	rm -f "$tmp" 2>/dev/null || true
	if [ "$inst_ok" -ne 1 ]; then
		echo 'Instalador get.speedify.com falhou. Tentando pacote oficial direto...' >&2
		if command -v apk >/dev/null 2>&1; then
			pkg_url="$(speedify_package_url 2>/dev/null || true)"
			if [ -n "$pkg_url" ]; then
				pkg_tmp="$(umask 077; mktemp "${TMPDIR:-/tmp}/ark-speedify-direct.XXXXXX" 2>/dev/null || printf '%s/ark-speedify-direct.%s.apk' "${TMPDIR:-/tmp}" "$$")"
				rm -f "$pkg_tmp"
				if ark_http_download_strict "$pkg_url" "$pkg_tmp" 45 && [ -s "$pkg_tmp" ]; then
					apk add --allow-untrusted "$pkg_tmp" && inst_ok=1
				fi
				rm -f "$pkg_tmp" 2>/dev/null || true
			fi
		elif command -v opkg >/dev/null 2>&1; then
			ipk_file="$(speedify_ipk_name 2>/dev/null || true)"
			if [ -n "$ipk_file" ]; then
				ipk_tmp="/tmp/$ipk_file"
				rm -f "$ipk_tmp"
				if ark_http_download_strict "https://downloads.speedify.com/$ipk_file" "$ipk_tmp" 45 && [ -s "$ipk_tmp" ]; then
					opkg install "$ipk_tmp" && inst_ok=1
				fi
				rm -f "$ipk_tmp" 2>/dev/null || true
			fi
		fi
	fi
	[ "$inst_ok" -eq 1 ] || { echo 'Falha ao instalar Speedify oficial.' >&2; return 1; }
	speedify_restore_saved_config || true
	ark_clear_feature_user_disabled speedify || true
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.install_mode='internal'
	uci -q set equipe_dashboard.speedify.prepared='1'
	uci commit equipe_dashboard
	speedify_invalidate_cache
	rm -f /tmp/luci-indexcache
	rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
	(
		sleep 2
		[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
		[ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart
	) >/dev/null 2>&1 &
	return 0
}

speedify_save_config() {
	local src name saved_any=0
	( umask 077; mkdir -p /etc/ark-router/speedify; chmod 700 /etc/ark-router/speedify 2>/dev/null || true )
	for src in /etc/speedify /usr/share/speedify/settings /usr/share/speedify/*.conf; do
		[ -e "$src" ] || continue
		name="$(basename "$src")"
		if [ -d "$src" ]; then
			if ( umask 077; tar -czf "/etc/ark-router/speedify/$name.tar.gz" -C "$(dirname "$src")" "$name" 2>/dev/null ); then
				chmod 600 "/etc/ark-router/speedify/$name.tar.gz" 2>/dev/null || true
				saved_any=1
			fi
		else
			if ( umask 077; cp "$src" "/etc/ark-router/speedify/$name" 2>/dev/null ); then
				chmod 600 "/etc/ark-router/speedify/$name" 2>/dev/null || true
				saved_any=1
			fi
		fi
	done
	# Modos RAM e Externo ja gravam runtime/chaves diretamente em /etc/ark-router/speedify/{runtime,keys}
	if [ -d /etc/ark-router/speedify/runtime ] && [ -n "$(find /etc/ark-router/speedify/runtime -maxdepth 2 -type f 2>/dev/null | head -n 1)" ]; then
		saved_any=1
	elif [ -d /etc/ark-router/speedify/keys ] && [ -n "$(find /etc/ark-router/speedify/keys -maxdepth 2 -type f 2>/dev/null | head -n 1)" ]; then
		saved_any=1
	fi
	if [ "$saved_any" -ne 1 ]; then
		echo 'Nenhuma configuracao local do Speedify encontrada para salvar.' >&2
		return 3
	fi
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.saved_config=1
	uci commit equipe_dashboard
	speedify_invalidate_cache
	echo saved
}

speedify_loader_path() {
	local r
	r="$1"
	case "$(uname -m 2>/dev/null)" in
		x86_64)
			if [ -e "$r/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2" ]; then printf '%s/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2' "$r"; return 0; fi
			if [ -e "$r/lib/ld-linux-x86-64.so.2" ]; then printf '%s/lib/ld-linux-x86-64.so.2' "$r"; return 0; fi
			if [ -e /lib64/ld-linux-x86-64.so.2 ]; then printf '/lib64/ld-linux-x86-64.so.2'; return 0; fi
			printf '%s/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2' "$r"
			;;
		aarch64|*)
			if [ -e "$r/lib/ld-linux-aarch64.so.1" ]; then printf '%s/lib/ld-linux-aarch64.so.1' "$r"; return 0; fi
			if [ -e "$r/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" ]; then printf '%s/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1' "$r"; return 0; fi
			if [ -e /lib/ld-linux-aarch64.so.1 ]; then printf '/lib/ld-linux-aarch64.so.1'; return 0; fi
			printf '%s/lib/ld-linux-aarch64.so.1' "$r"
			;;
	esac
}

speedify_library_path() {
	local r
	r="$1"
	case "$(uname -m 2>/dev/null)" in
		x86_64) printf '%s/lib:%s/lib/x86_64-linux-gnu' "$r" "$r" ;;
		aarch64|*) printf '%s/lib:%s/lib/aarch64-linux-gnu' "$r" "$r" ;;
	esac
}

speedify_write_cli_wrapper() {
	local wrapper r ld lib_path
	wrapper="$1"; r="$2"
	case "$wrapper" in ''|*..*|*[!A-Za-z0-9_./-]*) return 1 ;; esac
	case "$r" in ''|*..*|*[!A-Za-z0-9_./-]*) return 1 ;; esac
	mkdir -p "$(dirname "$wrapper")"
	ld="$(speedify_loader_path "$r")"
	lib_path="$(speedify_library_path "$r")"
	case "$ld" in ''|*[!A-Za-z0-9_./-]*) return 1 ;; esac
	case "$lib_path" in ''|*[!A-Za-z0-9_./:-]*) return 1 ;; esac
	cat >"$wrapper" <<EOF
#!/bin/sh
R='$r'
exec '$ld' --library-path '$lib_path' "\$R/speedify_cli" "\$@"
EOF
	chmod +x "$wrapper"
}

speedify_package_url() {
	local ext="ipk" ipk_name=""
	if command -v apk >/dev/null 2>&1; then
		ext="apk"
	elif command -v opkg >/dev/null 2>&1; then
		ipk_name="$(speedify_ipk_name 2>/dev/null || true)"
		if [ -n "$ipk_name" ]; then
			printf 'https://downloads.speedify.com/%s' "$ipk_name"
			return 0
		fi
		ext="ipk"
	fi
	case "$(uname -m 2>/dev/null)" in
		aarch64) printf 'https://downloads.speedify.com/speedify_aarch64_cortex-a53.%s' "$ext" ;;
		x86_64) printf 'https://downloads.speedify.com/speedify_x86_64.%s' "$ext" ;;
		*) return 1 ;;
	esac
}

speedify_fetch_package() {
	local pkg url tmp
	pkg="$1"
	url="$(speedify_package_url)" || { echo 'Arquitetura Speedify sem pacote conhecido.' >&2; return 3; }
	mkdir -p "$(dirname "$pkg")"
	if [ -s "$pkg" ]; then
		echo "Usando pacote Speedify em cache: $pkg" >&2
		return 0
	fi
	speedify_has_http_client || { echo 'Nenhum cliente HTTP (curl/wget/uclient-fetch) encontrado' >&2; return 3; }
	tmp="$pkg.download.$$"
	rm -f "$tmp"
	ark_http_download_strict "$url" "$tmp" 60 || { rm -f "$tmp"; echo 'Falha ao baixar pacote Speedify com TLS valido. Se o roteador estiver sem Internet ou CA, envie o pacote para /tmp/ark-speedify-cache/speedify.apk e tente novamente.' >&2; return 1; }
	[ -s "$tmp" ] || { rm -f "$tmp"; echo 'Download Speedify vazio ou invalido.' >&2; return 1; }
	mv "$tmp" "$pkg"
	return 0
}

speedify_ensure_tun() {
	[ -c /dev/net/tun ] && return 0
	mkdir -p /dev/net 2>/dev/null || true
	modprobe tun >/dev/null 2>&1 || true
	[ -c /dev/net/tun ] && return 0
	if command -v apk >/dev/null 2>&1; then
		ark_run_limited 90 apk update >/tmp/ark-speedify-kmod-tun.log 2>&1 || true
		ark_run_limited 120 apk add kmod-tun >>/tmp/ark-speedify-kmod-tun.log 2>&1 || { cat /tmp/ark-speedify-kmod-tun.log >&2; echo 'Falha ao instalar kmod-tun. O Speedify precisa de /dev/net/tun.' >&2; return 3; }
	elif command -v opkg >/dev/null 2>&1; then
		opkg update >/tmp/ark-speedify-kmod-tun.log 2>&1 || true
		opkg install kmod-tun >>/tmp/ark-speedify-kmod-tun.log 2>&1 || { cat /tmp/ark-speedify-kmod-tun.log >&2; echo 'Falha ao instalar kmod-tun. O Speedify precisa de /dev/net/tun.' >&2; return 3; }
	else
		echo 'Gerenciador de pacotes nao encontrado para instalar kmod-tun. Instale kmod-tun manualmente.' >&2
		return 3
	fi
	modprobe tun >/dev/null 2>&1 || true
	[ -c /dev/net/tun ] || { echo 'kmod-tun instalado/verificado, mas /dev/net/tun ainda nao existe.' >&2; return 3; }
	return 0
}

speedify_tunnel_device() {
	local dev
	dev="$(ip -o link show 2>/dev/null | awk -F': ' '/: connectify[0-9]*:/{print $2; exit}' | cut -d@ -f1)"
	[ -n "$dev" ] && printf '%s' "$dev" || printf connectify0
}

speedify_firewall_zone_section() {
	uci -q show firewall 2>/dev/null | awk -F= '
		/\.name='\''speedify'\''$/ { s=$1; sub(/^firewall\./, "", s); sub(/\.name$/, "", s); print s; exit }
	'
}

speedify_firewall_forwarding_exists() {
	local src dest v
	src="$1"; dest="$2"
	uci -q show firewall 2>/dev/null | awk -F= -v src="$src" -v dest="$dest" '
		/\.src=/ { s=$1; sub(/^firewall\./, "", s); sub(/\.src$/, "", s); v=$2; gsub(/\047/, "", v); if (v==src) a[s]=1 }
		/\.dest=/ { s=$1; sub(/^firewall\./, "", s); sub(/\.dest$/, "", s); v=$2; gsub(/\047/, "", v); if (v==dest) b[s]=1 }
		END { for (s in a) if (b[s]) { found=1; break } exit found ? 0 : 1 }
	'
}

speedify_clean_zone_devices() {
	local sec name
	# O tunel deve pertencer somente a zona speedify, nunca a lan/wan.
	for sec in $(uci -q show firewall 2>/dev/null | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name=.*/\1/p"); do
		name="$(uci -q get "firewall.$sec.name" 2>/dev/null || true)"
		[ "$name" = speedify ] || uci -q del_list "firewall.$sec.device=$(speedify_tunnel_device)"
	done
}

speedify_start_extracted() {
	local root wrapper r ld lib_path
	root="$1"; wrapper="$2"
	r="$root/usr/share/speedify"
	ld="$(speedify_loader_path "$r")"
	lib_path="$(speedify_library_path "$r")"
	[ -x "$r/speedify" ] && [ -x "$r/speedify_cli" ] && [ -e "$ld" ] || { echo "Runtime Speedify invalido em $root." >&2; return 3; }
	chmod +x "$r/speedify" "$r/speedify_cli" "$ld" 2>/dev/null || true
	speedify_ensure_tun || return 1
	mkdir -p /lib /lib64 /tmp/speedify-logs
	( umask 077; mkdir -p /etc/ark-router/speedify /etc/ark-router/speedify/runtime /etc/ark-router/speedify/keys )
	chmod 700 /etc/ark-router/speedify /etc/ark-router/speedify/runtime /etc/ark-router/speedify/keys /tmp/speedify-logs 2>/dev/null || true
	rm -f /etc/ark-router/speedify/runtime/*.lastGood* 2>/dev/null || true
	ln -sf /tmp/speedify-lastGoodRead /etc/ark-router/speedify/runtime/settings.txt.lastGoodRead 2>/dev/null || true
	ln -sf /tmp/speedify-lastGoodWrite /etc/ark-router/speedify/runtime/settings.txt.lastGoodWrite 2>/dev/null || true
	case "$(uname -m 2>/dev/null)" in
		x86_64)
			[ -e /lib/x86_64-linux-gnu ] || ln -s "$r/lib/x86_64-linux-gnu" /lib/x86_64-linux-gnu 2>/dev/null || true
			[ -e /lib64/ld-linux-x86-64.so.2 ] || ln -s "$ld" /lib64/ld-linux-x86-64.so.2 2>/dev/null || true
			;;
		aarch64|*)
			[ -e /lib/aarch64-linux-gnu ] || ln -s "$r/lib/aarch64-linux-gnu" /lib/aarch64-linux-gnu 2>/dev/null || true
			[ -e /lib/ld-linux-aarch64.so.1 ] || ln -s "$ld" /lib/ld-linux-aarch64.so.1 2>/dev/null || true
			;;
	esac
	speedify_write_cli_wrapper "$wrapper" "$r"
	speedify_prepare_runtime_network || return 1
	pkill -f '/[s]peedify -d /etc/ark-router/speedify/runtime' 2>/dev/null || true
	pkill -f "$r/speedify" 2>/dev/null || true
	"$ld" --library-path "$lib_path" "$r/speedify" -d /etc/ark-router/speedify/runtime -r "$r" -g /tmp/speedify-logs -k /etc/ark-router/speedify/keys >/tmp/ark-speedify-daemon.log 2>&1 &
	echo $! >/tmp/ark-speedify.pid
	sleep 6
	speedify_prepare_runtime_network >/dev/null 2>&1 || true
	"$wrapper" version >/tmp/ark-speedify-version.log 2>&1 || { cat /tmp/ark-speedify-daemon.log /tmp/ark-speedify-version.log 2>/dev/null >&2; return 1; }
	"$wrapper" streamingbypass domains add api.github.com github.com raw.githubusercontent.com objects.githubusercontent.com >/dev/null 2>&1 || true
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.saved_config='1'
	uci -q set equipe_dashboard.speedify.prepared='1'
	uci commit equipe_dashboard
	return 0
}

speedify_install_external() {
	local target avail need_internal root pkg
	speedify_supported || { echo 'Arquitetura nao suportada pelo Speedify.' >&2; return 3; }
	speedify_has_http_client || { echo 'Nenhum cliente HTTP (curl/wget/uclient-fetch) encontrado' >&2; return 3; }
	if [ -n "${ARK_SPEEDIFY_EXTERNAL_TARGET:-}" ]; then
		target="$ARK_SPEEDIFY_EXTERNAL_TARGET"
		case "$target" in
			/|/overlay|/opt|/tmp|/rom|/proc|/sys|/dev|*/..*|../*)
				echo "Destino externo invalido: $target" >&2
				return 3
				;;
		esac
		[ -d "$target" ] || { echo "Armazenamento externo nao encontrado em $target." >&2; return 3; }
	else
		target="$(speedify_external_target || true)"
		[ -n "$target" ] && [ -d "$target" ] || { echo "Armazenamento externo nao encontrado. Monte um pendrive USB real em /mnt/sda1, /mnt/usb ou configure ARK_SPEEDIFY_EXTERNAL_TARGET." >&2; return 3; }
	fi
	avail="$(speedify_df_col "$target" 4)"
	need_internal="$(speedify_sanitize_uint "$(uci -q get equipe_dashboard.speedify.min_internal_kb 2>/dev/null || printf '%s' "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")" "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")"
	[ "$avail" -ge "$need_internal" ] || { echo "Espaco externo insuficiente em $target." >&2; return 3; }
	root="$target/ark-router/speedify-root"
	if command -v apk >/dev/null 2>&1; then
		pkg="/tmp/ark-speedify-cache/speedify.apk"
	else
		pkg="/tmp/ark-speedify-cache/speedify.ipk"
	fi
	mkdir -p /tmp/ark-speedify-cache "$target/ark-router"
	speedify_fetch_package "$pkg" || return $?
	rm -rf "$root"
	mkdir -p "$root"
	if ! speedify_extract_package "$pkg" "$root"; then
		rm -rf "$pkg" /tmp/ark-speedify-extract.log "$root" 2>/dev/null || true
		return 1
	fi
	rm -rf /tmp/ark-speedify-cache "$pkg" /tmp/ark-speedify-extract.log 2>/dev/null || true
	speedify_start_extracted "$root" /etc/ark-router/speedify-cli || return 1
	ark_clear_feature_user_disabled speedify || true
	uci -q set equipe_dashboard.speedify.install_mode='external'
	uci -q set equipe_dashboard.speedify.external_target="$target"
	uci commit equipe_dashboard
	speedify_invalidate_cache
	echo "Speedify instalado no armazenamento externo em $root."
	return 0
}

speedify_start_external_saved() {
	local target root
	target="$(uci -q get equipe_dashboard.speedify.external_target || true)"
	[ -n "$target" ] || target="$(speedify_external_target || true)"
	[ -n "$target" ] || { echo 'Armazenamento externo salvo nao encontrado.' >&2; return 3; }
	root="$target/ark-router/speedify-root"
	speedify_start_extracted "$root" /etc/ark-router/speedify-cli
}

speedify_install_ram() {
	local tmp_avail need_ram pkg root
	speedify_supported || { echo 'Arquitetura nao suportada pelo Speedify.' >&2; return 3; }
	speedify_has_http_client || { echo 'Nenhum cliente HTTP (curl/wget/uclient-fetch) encontrado' >&2; return 3; }
	tmp_avail="$(speedify_df_col /tmp 4)"
	need_ram="$(speedify_sanitize_uint "${ARK_SPEEDIFY_RAM_MIN_KB:-80000}" 80000)"
	[ "$tmp_avail" -ge "$need_ram" ] || { echo "RAM /tmp insuficiente para Speedify temporario." >&2; return 3; }
	if command -v apk >/dev/null 2>&1; then
		pkg="/tmp/ark-speedify-cache/speedify.apk"
	else
		pkg="/tmp/ark-speedify-cache/speedify.ipk"
	fi
	root="/tmp/ark-speedify-root"
	mkdir -p /tmp/ark-speedify-cache
	speedify_fetch_package "$pkg" || return $?
	rm -rf "$root"
	mkdir -p "$root"
	if ! speedify_extract_package "$pkg" "$root"; then
		rm -rf "$pkg" /tmp/ark-speedify-extract.log "$root" 2>/dev/null || true
		return 1
	fi
	rm -rf /tmp/ark-speedify-cache "$pkg" /tmp/ark-speedify-extract.log 2>/dev/null || true
	rm -rf "$root/usr/share/doc" "$root/usr/share/man" "$root/usr/share/locale" 2>/dev/null || true
	speedify_start_extracted "$root" /tmp/ark-speedify-cli || return 1
	ark_clear_feature_user_disabled speedify || true
	uci -q set equipe_dashboard.speedify.install_mode='ram'
	uci commit equipe_dashboard
	speedify_invalidate_cache
	echo 'Speedify iniciado em RAM. A config fica salva; com auto recuperacao ligada ele sera recarregado apos reiniciar se houver internet e RAM suficiente.'
	return 0
}

speedify_install_auto_safe() {
	local overlay_avail tmp_avail need_internal need_ram external_path
	speedify_supported || { echo 'Arquitetura nao suportada pelo Speedify. Requer aarch64 ou x86_64.' >&2; return 3; }
	overlay_avail="$(speedify_df_col /overlay 4)"
	tmp_avail="$(speedify_df_col /tmp 4)"
	need_internal="$(speedify_sanitize_uint "$(uci -q get equipe_dashboard.speedify.min_internal_kb 2>/dev/null || printf '%s' "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")" "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")"
	need_ram="$(speedify_sanitize_uint "${ARK_SPEEDIFY_RAM_MIN_KB:-80000}" 80000)"
	external_path="$(speedify_external_target || true)"
	if [ "$overlay_avail" -ge "$need_internal" ]; then
		echo "Modo automatico Speedify: usando instalacao interna; livre ${overlay_avail} KB."
		install_speedify_official
	elif [ -n "$external_path" ]; then
		echo "Modo automatico Speedify: usando armazenamento externo em $external_path."
		speedify_install_external
	elif [ "$tmp_avail" -ge "$need_ram" ]; then
		echo "Modo automatico Speedify: usando RAM temporaria; livre ${tmp_avail} KB."
		speedify_install_ram
	else
		echo "Sem espaco suficiente para Speedify. Interno livre: ${overlay_avail} KB, precisa ${need_internal} KB. /tmp livre: ${tmp_avail} KB, precisa ${need_ram} KB. Use armazenamento externo/extroot ou libere espaco." >&2
		return 3
	fi
}

speedify_clean_runtime_network() {
	local tunnel_dev d z fwd src dest del_devs del_zones del_fwds net_changed fw_changed
	tunnel_dev="$(speedify_tunnel_device 2>/dev/null || echo connectify0)"
	net_changed=0
	fw_changed=0
	if uci -q get network.speedify >/dev/null 2>&1; then
		[ -n "${ARK_ROOT:-}" ] || ifdown speedify >/dev/null 2>&1 || true
		uci -q delete network.speedify
		net_changed=1
	fi
	# Collect matching UCI sections first and delete in reverse order to prevent
	# anonymous @device[N], @zone[N] and @forwarding[N] index shifting.
	del_devs=""
	for d in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([^=]*\)=device$/\1/p'); do
		if [ "$(uci -q get "network.$d.name" 2>/dev/null)" = "$tunnel_dev" ]; then
			del_devs="$d $del_devs"
		fi
	done
	for d in $del_devs; do
		uci -q delete "network.$d"
		net_changed=1
	done
	[ "$net_changed" = 1 ] && uci commit network
	del_zones=""
	for z in $(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^=]*\)=zone$/\1/p'); do
		if [ "$(uci -q get "firewall.$z.name" 2>/dev/null)" = "speedify" ]; then
			del_zones="$z $del_zones"
		fi
	done
	for z in $del_zones; do
		uci -q delete "firewall.$z"
		fw_changed=1
	done
	del_fwds=""
	for fwd in $(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^=]*\)=forwarding$/\1/p'); do
		src="$(uci -q get "firewall.$fwd.src" 2>/dev/null)"
		dest="$(uci -q get "firewall.$fwd.dest" 2>/dev/null)"
		if [ "$src" = "speedify" ] || [ "$dest" = "speedify" ]; then
			del_fwds="$fwd $del_fwds"
		fi
	done
	for fwd in $del_fwds; do
		uci -q delete "firewall.$fwd"
		fw_changed=1
	done
	if [ "$fw_changed" = 1 ]; then
		uci commit firewall
		[ -n "${ARK_ROOT:-}" ] || /etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
}

_speedify_wan_ifaces() {
	local out
	out="$(uci -q show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p' | grep -E '^(wan|wwan)([0-9]+)?$' | grep -Ev '^(wan|wwan)6$')"
	[ -n "$out" ] && printf '%s\n' "$out" || printf 'wan\nwan2\nwan3\nwan4\n'
}

speedify_restore_wans_state() {
	local iface saved_delegate saved_ipv6 net_changed=0 dash_changed=0
	for iface in $(_speedify_wan_ifaces); do
		saved_delegate="$(uci -q get "equipe_dashboard.speedify.saved_${iface}_delegate" 2>/dev/null || true)"
		if [ -n "$saved_delegate" ]; then
			if uci -q get "network.$iface" >/dev/null 2>&1; then
				if [ "$saved_delegate" = "__unset__" ]; then
					uci -q delete "network.$iface.delegate" 2>/dev/null || true
				else
					uci -q set "network.$iface.delegate=$saved_delegate"
				fi
				net_changed=1
			fi
			uci -q delete "equipe_dashboard.speedify.saved_${iface}_delegate" 2>/dev/null || true
			dash_changed=1
		fi
		saved_ipv6="$(uci -q get "equipe_dashboard.speedify.saved_${iface}_ipv6" 2>/dev/null || true)"
		if [ -n "$saved_ipv6" ]; then
			if uci -q get "network.$iface" >/dev/null 2>&1; then
				if [ "$saved_ipv6" = "__unset__" ]; then
					uci -q delete "network.$iface.ipv6" 2>/dev/null || true
				else
					uci -q set "network.$iface.ipv6=$saved_ipv6"
				fi
				net_changed=1
			fi
			uci -q delete "equipe_dashboard.speedify.saved_${iface}_ipv6" 2>/dev/null || true
			dash_changed=1
		fi
	done
	if [ "$net_changed" = 1 ]; then
		uci commit network
		[ -n "${ARK_ROOT:-}" ] || /etc/init.d/network reload >/dev/null 2>&1 || true
	fi
	if [ "$dash_changed" = 1 ]; then
		uci commit equipe_dashboard
	fi
	return 0
}

speedify_prepare_runtime_network() {
	local tunnel_dev zone
	tunnel_dev="$(speedify_tunnel_device)"
	uci -q set network.speedify=interface
	uci -q set network.speedify.proto=none
	uci -q set network.speedify.defaultroute=0
	uci -q delete network.speedify.dns
	uci -q add_list network.speedify.dns=10.202.0.1
	uci -q set "network.speedify.device=$tunnel_dev"
	if ! uci -q show network 2>/dev/null | grep -q "device.*name='$tunnel_dev'"; then
		uci -q batch <<'EOI'
add network device
set network.@device[-1].acceptlocal=1
EOI
		uci -q set "network.@device[-1].name=$tunnel_dev"
	fi
	if ! uci -q show firewall 2>/dev/null | grep -q "\.name='speedify'"; then
		uci -q batch <<'EOI'
add firewall zone
set firewall.@zone[-1].name=speedify
set firewall.@zone[-1].input=REJECT
set firewall.@zone[-1].output=ACCEPT
set firewall.@zone[-1].forward=DROP
add_list firewall.@zone[-1].network=speedify
EOI
	fi
	zone="$(speedify_firewall_zone_section)"
	if [ -n "$zone" ]; then
		speedify_clean_zone_devices
		uci -q set "firewall.$zone.input=REJECT"
		uci -q set "firewall.$zone.output=ACCEPT"
		uci -q set "firewall.$zone.forward=DROP"
		uci -q set "firewall.$zone.masq=1"
		uci -q set "firewall.$zone.mtu_fix=1"
		uci -q get "firewall.$zone.network" 2>/dev/null | tr ' ' '\n' | grep -qx speedify || uci -q add_list "firewall.$zone.network=speedify"
		uci -q get "firewall.$zone.device" 2>/dev/null | tr ' ' '\n' | grep -qx "$tunnel_dev" || uci -q add_list "firewall.$zone.device=$tunnel_dev"
	fi
	# Never expose LAN to inbound traffic originating from the external Speedify VPN tunnel.
	local _fwd_sec _del_inb_fwds=""
	for _fwd_sec in $(uci -q show firewall 2>/dev/null | sed -n "s/^firewall\.\([^.]*\)=forwarding$/\1/p"); do
		if [ "$(uci -q get "firewall.$_fwd_sec.src" 2>/dev/null)" = "speedify" ] && [ "$(uci -q get "firewall.$_fwd_sec.dest" 2>/dev/null)" = "lan" ]; then
			_del_inb_fwds="$_fwd_sec $_del_inb_fwds"
		fi
	done
	for _fwd_sec in $_del_inb_fwds; do
		uci -q delete "firewall.$_fwd_sec" 2>/dev/null || true
	done
	if ! speedify_firewall_forwarding_exists lan speedify; then
		uci -q add firewall forwarding
		uci -q set firewall.@forwarding[-1].src=lan
		uci -q set firewall.@forwarding[-1].dest=speedify
	fi
	uci commit network
	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
	/etc/init.d/network reload >/dev/null 2>&1 || true
	return 0
}

speedify_auto_prepare_wan2() {
	local count
	[ -n "$(uci -q get network.wan2.proto)" ] && return 0
	[ -e /sys/class/net/lan1 ] || { echo 'WAN2 nao configurada e porta LAN1 nao encontrada.' >&2; return 3; }
	count="$(lan_bridge_port_count)"
	[ "$count" -ge 3 ] || { echo 'WAN2 nao configurada. Este roteador nao tem portas LAN sobrando suficientes para converter LAN1 automaticamente.' >&2; return 3; }
	remove_lan_port lan1
	uci -q set network.wan2=interface
	uci -q set network.wan2.device=lan1
	uci -q set network.wan2.proto=dhcp
	uci -q set network.wan2.metric="${ARK_SPEEDIFY_WAN2_METRIC:-20}"
	uci -q set network.wan2.peerdns=0
	uci -q add_list network.wan2.dns='1.1.1.1'
	uci -q add_list network.wan2.dns='8.8.8.8'
	uci -q set network.wan2.delegate=0
	uci -q set network.wan2.ipv6=0
	echo 'WAN2 criada automaticamente na porta LAN1 por DHCP.' >&2
	return 0
}

speedify_prepare_wans() {
	local wan_count wan_index iface proto cur_m metric cur_ipv6 zone
	speedify_supported || { echo 'Este roteador nao esta em arquitetura Speedify suportada.' >&2; return 3; }
	[ -n "$(uci -q get network.wan.proto)" ] || { echo 'WAN1 nao configurada.' >&2; return 3; }
	ez_backup >/dev/null || { echo 'Falha ao criar backup antes da preparacao Speedify.' >&2; return 3; }
	# As portas e interfaces WAN adicionais sao criadas pelo usuario.
	# O ARK apenas detecta as interfaces existentes (WAN1..WAN4) e as prepara.
	wan_count=0
	wan_index=0
	for iface in $(_speedify_wan_ifaces); do
		proto="$(uci -q get "network.$iface.proto" || true)"
		case "$proto" in
			dhcp|pppoe|static|qmi|qmi-sh|mbim|ncm|modemmanager|dhcpv6|wwan)
				wan_index=$((wan_index + 1))
				cur_m="$(uci -q get "network.$iface.metric" || true)"
				if [ -n "$cur_m" ] && [ "$cur_m" -ge 1 ] 2>/dev/null; then
					metric="$cur_m"
				else
					metric=$((wan_index * 10))
					uci -q set "network.$iface.metric=$metric"
				fi
				uci -q set "network.$iface.ip6metric=$metric"
				# Snapshot saved_* antes de desligar IPv6/delegate na WAN
				if [ -z "$(uci -q get "equipe_dashboard.speedify.saved_${iface}_delegate" 2>/dev/null)" ]; then
					uci -q set equipe_dashboard.speedify=feature
					uci -q set "equipe_dashboard.speedify.saved_${iface}_delegate=$(uci -q get "network.$iface.delegate" 2>/dev/null || echo __unset__)"
					uci -q set "equipe_dashboard.speedify.saved_${iface}_ipv6=$(uci -q get "network.$iface.ipv6" 2>/dev/null || echo __unset__)"
				fi
				uci -q set "network.$iface.delegate=0"
				cur_ipv6="$(uci -q get "network.$iface.ipv6" || true)"
				if [ -z "$cur_ipv6" ]; then
					uci -q set "network.$iface.ipv6=0"
				fi
				wan_count=$((wan_count + 1))
				;;
			*) ;;
		esac
	done
	[ "$wan_count" -ge 1 ] || { echo 'Nenhuma WAN valida encontrada.' >&2; return 3; }
	zone="$(firewall_wan_zone_section)"
	if [ -n "$zone" ]; then
		for iface in $(_speedify_wan_ifaces); do
			proto="$(uci -q get "network.$iface.proto" || true)"
			case "$proto" in
				dhcp|pppoe|static|qmi|qmi-sh|mbim|ncm|modemmanager|dhcpv6|wwan) firewall_zone_has_network "$zone" "$iface" || uci -q add_list "firewall.$zone.network=$iface" ;;
			esac
		done
		uci commit firewall
	fi
	uci commit network
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.prepared=1
	uci -q set equipe_dashboard.speedify.mode='optional'
	uci commit equipe_dashboard
	( sleep 1; /etc/init.d/network reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true ) >/dev/null 2>&1 &
	echo "prepared:$wan_count"
}

speedify_status_json() {
	local cli runtime present luci supported prepared mode saved autostart desired bonding_mode last_autostart
	local state version adapters settings runtime_mode tunnel_ip user_email user_masked licensed logged user_out bytes_available
	cli="$(speedify_cli_path)"
	runtime=false; speedify_runtime_running && runtime=true
	present=false; ([ -x "$cli" ] || installed speedify) && present=true
	luci=false; installed luci-app-speedify && luci=true
	supported=false; speedify_supported && supported=true
	prepared="$(uci -q get equipe_dashboard.speedify.prepared || printf 0)"
	mode="$(speedify_detected_install_mode)"
	saved="$(uci -q get equipe_dashboard.speedify.saved_config || printf 0)"
	autostart="$(uci -q get equipe_dashboard.speedify.autostart || printf 0)"
	desired="$(uci -q get equipe_dashboard.speedify.desired_state || printf manual)"
	bonding_mode="$(uci -q get equipe_dashboard.speedify.bonding_mode || printf speed)"
	last_autostart="$(cat /tmp/ark-speedify-autostart.status 2>/dev/null || true)"
	state="$(speedify_state_value)"
	version=''; $runtime && [ -n "$cli" ] && version="$("$cli" -s version 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' || true)"
	adapters=''; $runtime && [ -n "$cli" ] && adapters="$("$cli" -s show adapters 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' || true)"
	settings=''; $runtime && [ -n "$cli" ] && settings="$("$cli" -s show settings 2>/dev/null || true)"
	runtime_mode="$(printf '%s' "$settings" | jsonfilter -e '@.bondingMode' 2>/dev/null || true)"
	[ -n "$runtime_mode" ] || runtime_mode="$bonding_mode"
	tunnel_ip="$(ip -4 addr show connectify0 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1)"
	user_email=''; user_masked=''; licensed=false; logged=false
	if $runtime && [ -n "$cli" ]; then
		user_out="$("$cli" show user 2>/dev/null || true)"
		user_email="$(printf '%s' "$user_out" | jsonfilter -e '@.email' 2>/dev/null || true)"
		bytes_available="$(printf '%s' "$user_out" | jsonfilter -e '@.bytesAvailable' 2>/dev/null || true)"
		[ -n "$user_email" ] && { logged=true; user_masked="$(speedify_mask_email "$user_email")"; }
		[ "$bytes_available" = -1 ] && licensed=true
	fi
	printf '{"installed":%s,"runtime_running":%s,"luci":%s,"supported":%s,"prepared":%s,"state":"%s","cli":"%s","version_raw":"%s","adapters_raw":"%s","wan_metric":"%s","wan2_metric":"%s","install_mode":"%s","saved_config":%s,"autostart":%s,"desired_state":"%s","bonding_mode":"%s","runtime_mode":"%s","tunnel_ip":"%s","last_autostart":"%s","account_logged_in":%s,"account_licensed":%s,"account_email_masked":"%s",' \
		"$present" "$runtime" "$luci" "$supported" "$(bool "$prepared")" "$(json_escape "$state")" "$(json_escape "$cli")" "$(json_escape "$version")" "$(json_escape "$adapters")" "$(json_escape "$(uci -q get network.wan.metric || true)")" "$(json_escape "$(uci -q get network.wan2.metric || true)")" "$(json_escape "$mode")" "$(bool "$saved")" "$(bool "$autostart")" "$(json_escape "$desired")" "$(json_escape "$bonding_mode")" "$(json_escape "$runtime_mode")" "$(json_escape "$tunnel_ip")" "$(json_escape "$last_autostart")" "$logged" "$licensed" "$(json_escape "$user_masked")"
	speedify_storage_json
	printf '}\n'
}

speedify_cli_action() {
	local cli target_mode
	cli="$(speedify_cli_path 2>/dev/null || true)"
	case "$1" in
		mode-speed|mode-streaming|mode-redundant)
			target_mode="${1#mode-}"
			uci -q set equipe_dashboard.speedify=feature
			uci -q set "equipe_dashboard.speedify.bonding_mode=$target_mode"
			uci commit equipe_dashboard
			speedify_invalidate_cache
			if speedify_runtime_running && [ -n "$cli" ] && [ -x "$cli" ]; then
				"$cli" mode "$target_mode" || return $?
			fi
			return 0
			;;
	esac
	[ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify CLI nao encontrado. Instale e faca login no Speedify primeiro.' >&2; return 3; }
	case "$1" in
		connect) speedify_safe_connect "$cli" ;;
		disconnect) speedify_safe_disconnect "$cli" ;;
		router-role) "$cli" devicerole router ;;
		*) echo 'Acao Speedify invalida' >&2; return 2 ;;
	esac
}

speedify_wait_tunnel() {
	local dev _wait
	dev="$(speedify_tunnel_device)"
	for _wait in 1 2 3 4 5 6 7 8 9 10; do
		ip link show "$dev" >/dev/null 2>&1 && ip -4 addr show "$dev" | grep -q 'inet ' && return 0
		sleep 2
	done
	return 1
}

speedify_route_ok() {
	local dev
	dev="$(speedify_tunnel_device)"
	[ -n "$dev" ] || return 1
	ip -4 route get 1.1.1.1 2>/dev/null | grep -q "dev $dev" || return 1
	ping -c 1 -W 3 -I "$dev" 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 3 -I "$dev" 8.8.8.8 >/dev/null 2>&1
}

speedify_wait_route() {
	local _route_wait
	# O endereco do tunel costuma aparecer antes da rota padrao e do DNS.
	for _route_wait in 1 2 3 4 5 6 7 8 9 10; do
		speedify_route_ok && return 0
		sleep 2
	done
	return 1
}

mwan3_service_running() {
	pgrep -f mwan3rtmon >/dev/null 2>&1 || pgrep -f mwan3track >/dev/null 2>&1
}

speedify_pause_mwan3() {
	[ -x /etc/init.d/mwan3 ] || return 0
	if [ "$(uci -q get equipe_dashboard.speedify.mwan3_state_saved || printf 0)" != 1 ]; then
		if mwan3_service_running; then previous=1; else previous=0; fi
		uci -q set equipe_dashboard.speedify.mwan3_previous="$previous"
		uci -q set equipe_dashboard.speedify.mwan3_state_saved=1
		uci -q commit equipe_dashboard
	fi
	/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
}

speedify_restore_mwan3() {
	local saved previous
	[ -x /etc/init.d/mwan3 ] || return 0
	saved="$(uci -q get equipe_dashboard.speedify.mwan3_state_saved || printf 0)"
	previous="$(uci -q get equipe_dashboard.speedify.mwan3_previous || printf 0)"
	[ "$saved" = 1 ] || return 0
	if [ "$previous" = 1 ]; then /etc/init.d/mwan3 restart >/dev/null 2>&1 || true
	else /etc/init.d/mwan3 stop >/dev/null 2>&1 || true
	fi
	uci -q set equipe_dashboard.speedify.mwan3_state_saved=0
	uci -q commit equipe_dashboard
}

speedify_configure_downstream_subnets() {
	local cli args iface status mask net prefix
	cli="$1"
	args=""
	for iface in lan guest; do
		status="$(ubus call "network.interface.$iface" status 2>/dev/null || true)"
		ip="$(printf '%s' "$status" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
		mask="$(printf '%s' "$status" | jsonfilter -e '@["ipv4-address"][0].mask' 2>/dev/null || true)"
		[ -n "$ip" ] && [ -n "$mask" ] || continue
		net="$(ipcalc.sh "$ip" "$mask" 2>/dev/null | sed -n 's/^NETWORK=//p')"
		prefix="$(ipcalc.sh "$ip" "$mask" 2>/dev/null | sed -n 's/^PREFIX=//p')"
		[ -n "$net" ] && [ -n "$prefix" ] && args="$args ${net}/${prefix}"
	done
	[ -n "$args" ] && "$cli" subnets $args >/dev/null 2>&1 || true
}

speedify_pause_offload() {
	local cur_fo cur_fo_hw
	cur_fo="$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)"
	cur_fo_hw="$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)"
	if [ "$cur_fo" = "1" ] || [ "$cur_fo_hw" = "1" ]; then
		uci -q set equipe_dashboard.speedify=feature
		if [ -z "$(uci -q get equipe_dashboard.speedify.saved_flow_offloading 2>/dev/null || true)" ]; then
			uci -q set "equipe_dashboard.speedify.saved_flow_offloading=$cur_fo"
			uci -q set "equipe_dashboard.speedify.saved_flow_offloading_hw=$cur_fo_hw"
			uci -q commit equipe_dashboard 2>/dev/null || true
		fi
		uci -q set firewall.@defaults[0].flow_offloading='0'
		uci -q set firewall.@defaults[0].flow_offloading_hw='0'
		uci -q commit firewall 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
	if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
	fi
	command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
}

speedify_restore_offload() {
	local saved_fo saved_fo_hw _sp_can_res=0
	saved_fo="$(uci -q get equipe_dashboard.speedify.saved_flow_offloading 2>/dev/null || true)"
	saved_fo_hw="$(uci -q get equipe_dashboard.speedify.saved_flow_offloading_hw 2>/dev/null || true)"
	[ -n "$saved_fo" ] || [ -n "$saved_fo_hw" ] || return 0
	if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
		ark_can_restore_fw4_offload && _sp_can_res=1
	else
		_sp_can_res=1
	fi
	if [ "$_sp_can_res" = "1" ]; then
		[ -n "$saved_fo" ] && uci -q set "firewall.@defaults[0].flow_offloading=$saved_fo"
		[ -n "$saved_fo_hw" ] && uci -q set "firewall.@defaults[0].flow_offloading_hw=$saved_fo_hw"
		uci -q commit firewall 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
	uci -q delete equipe_dashboard.speedify.saved_flow_offloading 2>/dev/null || true
	uci -q delete equipe_dashboard.speedify.saved_flow_offloading_hw 2>/dev/null || true
	uci -q commit equipe_dashboard 2>/dev/null || true
	if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
	fi
	command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
}

speedify_safe_connect() {
	local cli
	cli="$1"
	[ -n "$cli" ] || return 3
	speedify_pause_mwan3
	speedify_pause_offload
	# Reaplica a rede virtual e as permissões antes de cada ativação.
	speedify_prepare_runtime_network || { rc=$?; speedify_restore_mwan3; speedify_restore_offload; return "$rc"; }
	"$cli" devicerole router >/dev/null 2>&1 || true
	speedify_configure_downstream_subnets "$cli"
	"$cli" route default on >/dev/null 2>&1 || true
	"$cli" mode "$(uci -q get equipe_dashboard.speedify.bonding_mode || printf speed)" >/dev/null 2>&1 || true
	"$cli" connect >/tmp/ark-speedify-connect.log 2>&1 || {
		rc=$?
		uci -q set equipe_dashboard.speedify=feature
		uci -q set equipe_dashboard.speedify.desired_state='disconnected'
		uci -q commit equipe_dashboard
		speedify_restore_mwan3
		speedify_restore_offload
		speedify_invalidate_cache
		return "$rc"
	}
	if ! speedify_wait_tunnel || ! speedify_wait_route; then
		echo 'Speedify conectado sem rota de Internet verificavel; revertendo para WAN normal.' >&2
		speedify_safe_disconnect "$cli"
		return 4
	fi
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.desired_state='connected'
	uci -q commit equipe_dashboard
	speedify_invalidate_cache
	speedify_watchdog >/tmp/ark-speedify-watchdog.log 2>&1 &
	return 0
}

speedify_watchdog() {
	local cli fails _watch
	# Monitora a primeira janela apos a troca de rota; em falha, faz rollback.
	cli="$(speedify_cli_path)"
	fails=0
	for _watch in 1 2 3 4 5 6 7 8 9 10 11 12; do
		[ "$(uci -q get equipe_dashboard.speedify.desired_state || true)" = connected ] || return 0
		if speedify_wait_tunnel && speedify_route_ok; then
			fails=0
		else
			fails=$((fails + 1))
		fi
		[ "$fails" -ge 3 ] || { sleep 5; continue; }
		echo 'Watchdog: tunel Speedify sem saida; restaurando WAN normal.'
		speedify_safe_disconnect "$cli"
		return 1
	done
}

speedify_safe_disconnect() {
	local cli iface proto
	cli="$1"
	if [ -n "$cli" ] && speedify_runtime_running; then
		ark_run_limited 5 "$cli" disconnect >/dev/null 2>&1 || true
		ark_run_limited 5 "$cli" route default off >/dev/null 2>&1 || true
	fi
	speedify_clean_runtime_network
	# Reativa somente as WANs que o usuario ja configurou; nenhuma LAN e convertida.
	for iface in $(_speedify_wan_ifaces); do
		proto="$(uci -q get "network.$iface.proto" || true)"
		case "$proto" in
			dhcp|pppoe|static|qmi|qmi-sh|mbim|ncm|modemmanager|dhcpv6|wwan) ifup "$iface" >/dev/null 2>&1 || true ;;
		esac
	done
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.desired_state='disconnected'
	uci -q commit equipe_dashboard
	speedify_restore_mwan3
	speedify_restore_offload
	speedify_invalidate_cache
	return 0
}

speedify_stop_runtime() {
	local cli pid
	cli="$1"
	if [ -n "$cli" ] && speedify_runtime_running; then
		speedify_safe_disconnect "$cli"
	else
		speedify_clean_runtime_network
		uci -q set equipe_dashboard.speedify=feature
		uci -q set equipe_dashboard.speedify.desired_state='disconnected'
		uci -q commit equipe_dashboard
		speedify_restore_mwan3
		speedify_restore_offload
	fi
	speedify_restore_wans_state
	if [ -z "${ARK_ROOT:-}" ]; then
		# Garante exclusao no procd para evitar respawn automatico
		ubus call service delete '{"name":"speedify"}' >/dev/null 2>&1 || true
		ubus call service delete '{"name":"sfy-ws-auth"}' >/dev/null 2>&1 || true
		# O ARK controla o boot para o daemon nao consumir RAM quando inativo.
		if [ -x /etc/init.d/speedify ]; then
			/etc/init.d/speedify stop >/dev/null 2>&1 || true
			/etc/init.d/speedify disable >/dev/null 2>&1 || true
		fi
		if [ -x /etc/init.d/sfy-ws-auth ]; then
			/etc/init.d/sfy-ws-auth stop >/dev/null 2>&1 || true
			/etc/init.d/sfy-ws-auth disable >/dev/null 2>&1 || true
		fi
		rm -f /etc/rc.d/S*speedify /etc/rc.d/K*speedify /etc/rc.d/S*sfy-ws-auth /etc/rc.d/K*sfy-ws-auth 2>/dev/null || true
		pid="$(cat /tmp/ark-speedify.pid 2>/dev/null || true)"
		if speedify_pid_is_speedify "$pid"; then
			kill "$pid" >/dev/null 2>&1 || true
		fi
		# Encerra tambem daemon iniciado via loader glibc (comm=ld-linux-*) em modos RAM/Externo
		pkill -f '/[s]peedify -d /etc/ark-router/speedify/runtime' >/dev/null 2>&1 || true
		pkill -x speedify >/dev/null 2>&1 || true
		pkill -x sfy-ws-auth >/dev/null 2>&1 || true
		if speedify_pid_is_speedify "$pid" || speedify_runtime_running; then
			sleep 1
			if speedify_pid_is_speedify "$pid"; then
				kill -9 "$pid" >/dev/null 2>&1 || true
			fi
			pkill -9 -f '/[s]peedify -d /etc/ark-router/speedify/runtime' >/dev/null 2>&1 || true
			pkill -9 -x speedify >/dev/null 2>&1 || true
			pkill -9 -x sfy-ws-auth >/dev/null 2>&1 || true
			killall -9 speedify sfy-ws-auth >/dev/null 2>&1 || true
		fi
		rm -f /tmp/ark-speedify.pid
	fi
	speedify_invalidate_cache
	return 0
}

speedify_start_ui_helper() {
	installed luci-app-speedify || return 0
	[ -x /etc/init.d/sfy-ws-auth ] && /etc/init.d/sfy-ws-auth start >/dev/null 2>&1 || true
	return 0
}

speedify_adapter_valid() { printf '%s' "$1" | grep -Eq '^[A-Za-z0-9_.:-]{1,32}$'; }

speedify_mask_email() {
	local email localpart domain first
	email="$1"
	case "$email" in
		*@*)
			localpart="${email%@*}"; domain="${email#*@}"
			first="$(printf '%s' "$localpart" | cut -c1)"
			printf '%s***@%s' "$first" "$domain"
			;;
		*) printf '%s' "$email" ;;
	esac
}

speedify_pairing_json() {
	local cli out code url err_log
	cli="$(speedify_cli_path)"
	[ -n "$cli" ] || { echo 'Speedify CLI nao encontrado. Inicie o Speedify primeiro.' >&2; return 3; }
	err_log="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/ark-speedify-activation.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/ark-speedify-activation.$$")"
	if ! out="$("$cli" activationcode 2>"$err_log")"; then
		cat "$err_log" >&2
		rm -f "$err_log" 2>/dev/null || true
		return 1
	fi
	rm -f "$err_log" 2>/dev/null || true
	code="$(printf '%s' "$out" | jsonfilter -e '@.activationCode' 2>/dev/null || true)"
	url="$(printf '%s' "$out" | jsonfilter -e '@.activationUrl' 2>/dev/null || true)"
	[ -n "$url" ] || { echo 'Speedify nao retornou URL de ativacao.' >&2; return 1; }
	case "$url" in
		https://*) ;;
		*) echo 'Speedify retornou URL de ativacao invalida (esperado https://).' >&2; return 1 ;;
	esac
	case "$url" in
		*[[:space:]]*|*[[:cntrl:]]*) echo 'Speedify retornou URL de ativacao malformada.' >&2; return 1 ;;
	esac
	printf '{"activationCode":"%s","activationUrl":"%s"}\n' "$(json_escape "$code")" "$(json_escape "$url")"
}

speedify_user_json() {
	local cli out email bytes_available payment is_team logged licensed err_log
	cli="$(speedify_cli_path)"
	[ -n "$cli" ] || { echo 'Speedify CLI nao encontrado. Inicie o Speedify primeiro.' >&2; return 3; }
	err_log="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/ark-speedify-user.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/ark-speedify-user.$$")"
	if ! out="$("$cli" show user 2>"$err_log")"; then
		cat "$err_log" >&2
		rm -f "$err_log" 2>/dev/null || true
		return 1
	fi
	rm -f "$err_log" 2>/dev/null || true
	email="$(printf '%s' "$out" | jsonfilter -e '@.email' 2>/dev/null || true)"
	bytes_available="$(printf '%s' "$out" | jsonfilter -e '@.bytesAvailable' 2>/dev/null || true)"
	payment="$(printf '%s' "$out" | jsonfilter -e '@.paymentType' 2>/dev/null || true)"
	is_team="$(printf '%s' "$out" | jsonfilter -e '@.isTeam' 2>/dev/null || true)"
	logged=false; [ -n "$email" ] && logged=true
	licensed=false; [ "$bytes_available" = -1 ] && licensed=true
	printf '{"logged_in":%s,"licensed":%s,"email_masked":"%s","bytesAvailable":"%s","paymentType":"%s","isTeam":"%s"}\n' \
		"$logged" "$licensed" "$(json_escape "$(speedify_mask_email "$email")")" "$(json_escape "$bytes_available")" "$(json_escape "$payment")" "$(json_escape "$is_team")"
}

speedify_autostart_set() {
	case "$1" in 1|on|true|enabled) value=1 ;; 0|off|false|disabled) value=0 ;; *) echo 'Valor invalido para auto recuperacao Speedify' >&2; return 2 ;; esac
	uci -q set equipe_dashboard.speedify=feature
	uci -q set equipe_dashboard.speedify.autostart="$value"
	[ "$value" = 1 ] && { uci -q set equipe_dashboard.speedify.user_disabled='0'; uci -q delete equipe_dashboard.speedify.user_removed 2>/dev/null || true; }
	uci commit equipe_dashboard
	if [ -x /etc/init.d/ark-speedify ]; then
		[ "$value" = 1 ] && /etc/init.d/ark-speedify enable >/dev/null 2>&1 || /etc/init.d/ark-speedify disable >/dev/null 2>&1
	fi
	# O init oficial fica desabilitado; ark-speedify respeita o estado salvo.
	[ -x /etc/init.d/speedify ] && /etc/init.d/speedify disable >/dev/null 2>&1 || true
	[ -x /etc/init.d/sfy-ws-auth ] && /etc/init.d/sfy-ws-auth disable >/dev/null 2>&1 || true
	echo "$value"
}

speedify_recover_runtime() {
	local cli mode
	speedify_supported || { echo unsupported >/tmp/ark-speedify-autostart.status; return 1; }
	echo running >/tmp/ark-speedify-autostart.status
	ping -c 1 -W 1 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 1 8.8.8.8 >/dev/null 2>&1 || true
	cli="$(speedify_cli_path)"
	if [ -n "$cli" ] && "$cli" version >/dev/null 2>&1; then
		echo already-running >/tmp/ark-speedify-autostart.status
	else
		# Pacote interno presente sempre vence metadados antigos como "ram".
		# Isso preserva o login oficial depois de upgrades ou troca de perfil.
		if [ -x /etc/init.d/speedify ] && [ -x /usr/share/speedify/speedify ]; then
			mode=internal
			uci -q set equipe_dashboard.speedify.install_mode='internal'
			uci commit equipe_dashboard
		else
			mode="$(uci -q get equipe_dashboard.speedify.install_mode || printf ram)"
		fi
		case "$mode" in
			external) speedify_start_external_saved || { echo external-failed >/tmp/ark-speedify-autostart.status; return 1; } ;;
			internal|auto) [ -x /etc/init.d/speedify ] && /etc/init.d/speedify start >/dev/null 2>&1 || { echo internal-service-missing >/tmp/ark-speedify-autostart.status; return 1; } ;;
			ram|*) speedify_install_ram || { echo ram-failed >/tmp/ark-speedify-autostart.status; return 1; } ;;
		esac
	fi
	[ -x /etc/init.d/speedify ] && /etc/init.d/speedify disable >/dev/null 2>&1 || true
	speedify_start_ui_helper
	echo ok >/tmp/ark-speedify-autostart.status
	return 0
}

speedify_power_set() {
	local cli user_out bytes_avail user_email value power_pid_file err_detail
	if ark_is_satellite_or_ap; then
		echo "O Speedify atua no agrupamento de links de operadora e deve ser executado exclusivamente no Roteador Mestre." >&2
		return 2
	fi
	case "$1" in 1|on|true|enabled) value=1 ;; 0|off|false|disabled) value=0 ;; *) echo 'Valor invalido para Speedify' >&2; return 2 ;; esac
	power_pid_file="${ARK_ROOT:-}/tmp/ark-speedify-power.pid"
	if [ "$value" = 1 ]; then
		ark_clear_feature_user_disabled speedify || true
		uci -q set equipe_dashboard.speedify=feature
		uci -q set equipe_dashboard.speedify.desired_state='connecting'
		uci commit equipe_dashboard
		speedify_invalidate_cache
		speedify_power_status_write "starting" "Iniciando runtime e validando tunel Speedify..."
		(
			_ark_has_mut_lock=0
			export ARK_MUTATION_LOCK_HELD=0
			export ARK_MUTATION_LOCK_PID=""
			if ! ark_acquire_mutation_lock "speedify-power-on"; then
				uci -q set equipe_dashboard.speedify=feature
				uci -q set equipe_dashboard.speedify.desired_state='disconnected'
				uci commit equipe_dashboard
				speedify_power_status_write "error" "Outra alteracao ainda esta sendo aplicada no roteador. Tente novamente."
				rm -f "$power_pid_file" 2>/dev/null || true
				speedify_invalidate_cache
				exit 1
			fi
			_ark_has_mut_lock=1
			trap 'ark_release_mutation_lock; rm -f "$power_pid_file" 2>/dev/null || true' EXIT
			trap 'ark_release_mutation_lock; rm -f "$power_pid_file" 2>/dev/null || true; exit 130' INT TERM HUP
			if speedify_recover_runtime; then
				cli="$(speedify_cli_path 2>/dev/null || true)"
				user_out=""
				[ -n "$cli" ] && [ -x "$cli" ] && user_out="$("$cli" show user 2>/dev/null || true)"
				bytes_avail="$(printf '%s' "$user_out" | jsonfilter -e '@.bytesAvailable' 2>/dev/null || true)"
				user_email="$(printf '%s' "$user_out" | jsonfilter -e '@.email' 2>/dev/null || true)"
				if [ -n "$user_email" ] || [ "$bytes_avail" = "-1" ]; then
					if speedify_cli_action connect; then
						speedify_power_status_write "connected" "Tunel Speedify conectado e validado."
						echo connected
					else
						uci -q set equipe_dashboard.speedify=feature
						uci -q set equipe_dashboard.speedify.desired_state='disconnected'
						uci commit equipe_dashboard
						err_detail="$(tail -n 3 /tmp/ark-speedify-connect.log 2>/dev/null | tr '\r\n' ' ' | sed 's/[[:space:]]\+/ /g; s/^ //; s/ $//' || true)"
						[ -n "$err_detail" ] || err_detail="Falha ao conectar o tunel Speedify; WAN normal restaurada."
						speedify_power_status_write "error" "$err_detail"
						echo 'speedify-connect-failed' >&2
					fi
				else
					uci -q set equipe_dashboard.speedify=feature
					uci -q set equipe_dashboard.speedify.desired_state='disconnected'
					uci commit equipe_dashboard
					speedify_power_status_write "awaiting_login" "Daemon Speedify iniciado, mas aguardando pareamento/login na conta Speedify."
					echo 'speedify-standby-awaiting-login' >&2
				fi
			else
				uci -q set equipe_dashboard.speedify=feature
				uci -q set equipe_dashboard.speedify.desired_state='disconnected'
				uci commit equipe_dashboard
				err_detail="$(cat "${ARK_ROOT:-}/tmp/ark-speedify-autostart.status" 2>/dev/null || true)"
				speedify_power_status_write "error" "Falha ao iniciar o runtime do Speedify (${err_detail:-erro})."
				echo 'speedify-runtime-failed' >&2
			fi
			speedify_invalidate_cache
		) >"${ARK_ROOT:-}/tmp/ark-speedify-power-on.log" 2>&1 &
		echo $! > "$power_pid_file"
		echo starting
		return 0
	else
		uci -q set equipe_dashboard.speedify=feature
		uci -q set equipe_dashboard.speedify.desired_state='disconnected'
		uci commit equipe_dashboard
		speedify_stop_runtime "$(speedify_cli_path 2>/dev/null || true)"
		rm -f "$power_pid_file" 2>/dev/null || true
		speedify_power_status_write "stopped" "Speedify desligado e rotas restauradas."
		speedify_invalidate_cache
		echo stopped
		return 0
	fi
}

speedify_autostart_run() {
	local cli user_out bytes_avail user_email
	[ "$(uci -q get equipe_dashboard.speedify.autostart || printf 0)" = 1 ] || { echo disabled >/tmp/ark-speedify-autostart.status; return 0; }
	[ "$(uci -q get equipe_dashboard.speedify.desired_state || true)" = connected ] || { echo inactive >/tmp/ark-speedify-autostart.status; return 0; }
	speedify_recover_runtime || return $?
	cli="$(speedify_cli_path 2>/dev/null || true)"
	user_out=""
	[ -n "$cli" ] && [ -x "$cli" ] && user_out="$("$cli" show user 2>/dev/null || true)"
	bytes_avail="$(printf '%s' "$user_out" | jsonfilter -e '@.bytesAvailable' 2>/dev/null || true)"
	user_email="$(printf '%s' "$user_out" | jsonfilter -e '@.email' 2>/dev/null || true)"
	if [ -z "$user_email" ] && [ "$bytes_avail" != "-1" ]; then
		uci -q set equipe_dashboard.speedify=feature
		uci -q set equipe_dashboard.speedify.desired_state='disconnected'
		uci commit equipe_dashboard
		echo awaiting-login >/tmp/ark-speedify-autostart.status
		speedify_invalidate_cache
		return 0
	fi
	if speedify_cli_action connect >/tmp/ark-speedify-autoconnect.log 2>&1; then
		echo connected >/tmp/ark-speedify-autostart.status
	else
		uci -q set equipe_dashboard.speedify=feature
		uci -q set equipe_dashboard.speedify.desired_state='disconnected'
		uci commit equipe_dashboard
		echo connect-failed >/tmp/ark-speedify-autostart.status
	fi
	speedify_invalidate_cache
	return 0
}

speedify_cli_path() {
	local p
	if [ -x /usr/share/speedify/speedify_cli ]; then
		printf /usr/share/speedify/speedify_cli
		return 0
	fi
	if [ -x /etc/ark-router/speedify-cli ] && speedify_external_runtime_exists; then
		printf /etc/ark-router/speedify-cli
		return 0
	fi
	if [ -x /tmp/ark-speedify-cli ] && [ -x /tmp/ark-speedify-root/usr/share/speedify/speedify_cli ]; then
		printf /tmp/ark-speedify-cli
		return 0
	fi
	p="$(command -v speedify_cli 2>/dev/null || true)"
	if [ -n "$p" ] && [ -x "$p" ]; then
		printf '%s' "$p"
		return 0
	fi
	return 0
}

speedify_runtime_running() { pgrep -f '/[s]peedify -d' >/dev/null 2>&1 || pgrep -x 'speedify' >/dev/null 2>&1; }

speedify_supported() {
	local mem_kb
	if ark_is_satellite_or_ap; then
		return 1
	fi
	case "$(uname -m 2>/dev/null)" in
		aarch64|x86_64) ;;
		*) return 1 ;;
	esac
	mem_kb="$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
	mem_kb="$(speedify_sanitize_uint "$mem_kb" 0)"
	[ "$mem_kb" -ge 163840 ] || return 1
	return 0
}

speedify_external_target() {
	local need mp avail
	need="$(speedify_sanitize_uint "$(uci -q get equipe_dashboard.speedify.min_internal_kb 2>/dev/null || printf '%s' "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")" "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")"
	for mp in /mnt/sda1 /mnt/usb /mnt/sdb1 /mnt/mmcblk0p1; do
		speedify_is_real_external_mount "$mp" || continue
		avail="$(speedify_df_col "$mp" 4)"
		[ "$avail" -ge "$need" ] && { printf '%s' "$mp"; return 0; }
	done
	return 1
}

speedify_storage_json() {
	local overlay_avail overlay_total tmp_avail tmp_total need_internal need_ram internal ram external external_path recommend
	overlay_avail="$(speedify_df_col /overlay 4)"
	overlay_total="$(speedify_df_col /overlay 2)"
	tmp_avail="$(speedify_df_col /tmp 4)"
	tmp_total="$(speedify_df_col /tmp 2)"
	need_internal="$(speedify_sanitize_uint "$(uci -q get equipe_dashboard.speedify.min_internal_kb 2>/dev/null || printf '%s' "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")" "${ARK_SPEEDIFY_INTERNAL_MIN_KB:-22000}")"
	need_ram="$(speedify_sanitize_uint "${ARK_SPEEDIFY_RAM_MIN_KB:-80000}" 80000)"
	internal=false; [ "$overlay_avail" -ge "$need_internal" ] && internal=true
	ram=false; [ "$tmp_avail" -ge "$need_ram" ] && ram=true
	external=false
	external_path="$(speedify_external_target || true)"
	[ -n "$external_path" ] && external=true
	recommend=none
	$internal && recommend=internal
	[ "$recommend" = none ] && $external && recommend=external
	[ "$recommend" = none ] && $ram && recommend=ram
	printf '"storage":{"overlay_avail_kb":%s,"overlay_total_kb":%s,"tmp_avail_kb":%s,"tmp_total_kb":%s,"need_internal_kb":%s,"need_ram_kb":%s,"internal_ok":%s,"external_ok":%s,"ram_ok":%s,"recommended":"%s","external_path":"%s"}' \
		"$overlay_avail" "$overlay_total" "$tmp_avail" "$tmp_total" "$need_internal" "$need_ram" "$internal" "$external" "$ram" "$recommend" "$(json_escape "$external_path")"
}

speedify_state_value() {
	local cli out state
	speedify_runtime_running || { printf STOPPED; return 0; }
	cli="$(speedify_cli_path)"
	[ -n "$cli" ] || { printf unavailable; return 0; }
	out="$("$cli" -s state 2>/dev/null || true)"
	state="$(printf '%s' "$out" | jsonfilter -e '@.state' 2>/dev/null || true)"
	[ -n "$state" ] && printf '%s' "$state" || printf unknown
}

speedify_uninstall() {
	local cli ext_target sym
	# 1. Parar daemons, watchdog e conexoes
	cli="$(speedify_cli_path 2>/dev/null || true)"
	speedify_stop_runtime "$cli"
	if [ -z "${ARK_ROOT:-}" ]; then
		if [ -x /etc/init.d/ark-speedify ]; then
			/etc/init.d/ark-speedify stop >/dev/null 2>&1 || true
			/etc/init.d/ark-speedify disable >/dev/null 2>&1 || true
		fi

		# 2. Desinstalar pacotes oficiais do gerenciador (opkg/apk)
		if command -v opkg >/dev/null 2>&1; then
			opkg remove --autoremove luci-app-speedify speedify >/dev/null 2>&1 || true
			opkg remove speedify >/dev/null 2>&1 || true
			opkg remove luci-app-speedify >/dev/null 2>&1 || true
		elif command -v apk >/dev/null 2>&1; then
			apk del luci-app-speedify speedify >/dev/null 2>&1 || true
		fi

		# 3. Remover runtime externo se configurado (com validacao contra caminhos invalidos)
		ext_target="$(uci -q get equipe_dashboard.speedify.external_target || true)"
		case "$ext_target" in
			''|/|/etc|/usr|/lib|/lib64|/var|/tmp|/overlay|/rom|/opt|*/..*|../*) ;;
			/*) [ -d "$ext_target/ark-router/speedify-root" ] && rm -rf "$ext_target/ark-router/speedify-root" 2>/dev/null || true ;;
		esac

		# 4. Remover diretorios, binarios e arquivos de configuracao
		rm -rf /usr/share/speedify
		rm -rf /etc/speedify
		rm -rf /etc/ark-router/speedify
		rm -f /etc/ark-router/speedify-cli
		rm -rf /tmp/ark-speedify* /tmp/speedify*
		rm -f /usr/bin/speedify /usr/bin/speedify_cli
		rm -f /etc/init.d/speedify /etc/init.d/sfy-ws-auth
		rm -f /etc/rc.d/*speedify* /etc/rc.d/*sfy-ws-auth*
		for sym in /lib/aarch64-linux-gnu /lib/ld-linux-aarch64.so.1 /lib/x86_64-linux-gnu /lib64/ld-linux-x86-64.so.2; do
			if [ -L "$sym" ]; then
				case "$(readlink "$sym" 2>/dev/null || true)" in
					*speedify*) rm -f "$sym" 2>/dev/null || true ;;
				esac
			fi
		done
	fi

	# 5. Restaurar rede, IPv6/delegate das WANs (snapshot saved_*) e firewall para WAN normal
	speedify_clean_runtime_network
	speedify_restore_wans_state
	speedify_restore_mwan3

	# 6. Limpar secao UCI do Speedify (somente apos restaurar saved_*)
	uci -q delete equipe_dashboard.speedify
	uci commit equipe_dashboard
	rm -f "${ARK_ROOT:-}/tmp/ark-speedify-power.status" "${ARK_ROOT:-}/tmp/ark-speedify-power.pid" 2>/dev/null || true
	speedify_invalidate_cache

	# 7. Limpar caches do LuCI e reiniciar daemons web em segundo plano para nao derrubar a resposta RPC
	if [ -z "${ARK_ROOT:-}" ]; then
		(
			sleep 2
			rm -f /tmp/luci-indexcache
			rm -rf /tmp/luci-modulecache/*
			[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
			[ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart
		) >/dev/null 2>&1 &
	fi

	echo uninstalled
	return 0
}



handle_speedify() {
	action="$1"
	[ -n "$action" ] || { echo "Uso: $0 <comando> [args...]" >&2; exit 1; }
	case "$action" in
	speedify-bypass-service)
		[ -n "$2" ] || { echo 'Servico invalido' >&2; exit 2; }
		case "$3" in on|off) ;; *) echo 'Estado Bypass invalido' >&2; exit 2 ;; esac
		printf '%s' "$2" | grep -Eq '^[A-Za-z0-9 .+&-]{1,80}$' || { echo 'Nome de servico invalido' >&2; exit 2; }
		cli="$(speedify_cli_path)"
		[ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify indisponivel' >&2; exit 3; }
		"$cli" streamingbypass service "$2" "$3" >/dev/null 2>&1 || { echo 'Falha ao alterar Bypass' >&2; exit 3; }
		speedify_invalidate_cache
		echo ok
		;;
	speedify-bypass-master)
		case "$2" in on|off) ;; *) echo 'Estado mestre Bypass invalido' >&2; exit 2 ;; esac
		cli="$(speedify_cli_path)"
		[ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify indisponivel' >&2; exit 3; }
		if [ "$2" = on ]; then bypass_act=enable; else bypass_act=disable; fi
		if ! "$cli" streamingbypass service "$bypass_act" >/dev/null 2>&1 && ! "$cli" streamingbypass "$2" >/dev/null 2>&1; then
			echo 'Falha ao alterar Bypass geral' >&2
			exit 3
		fi
		speedify_invalidate_cache
		echo ok
		;;
	speedify-adapter-priority)
		speedify_adapter_valid "$2" || { echo 'Adaptador invalido' >&2; exit 2; }
		case "$3" in automatic|always|secondary|backup|never) ;; *) echo 'Prioridade invalida' >&2; exit 2 ;; esac
		cli="$(speedify_cli_path)"
		[ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify indisponivel' >&2; exit 3; }
		"$cli" adapter priority "$2" "$3" >/dev/null 2>&1 || { echo 'Falha ao salvar prioridade' >&2; exit 3; }
		speedify_invalidate_cache
		echo ok
		;;
	speedify-adapter-rate)
		speedify_adapter_valid "$2" || { echo 'Adaptador invalido' >&2; exit 2; }
		for rate in "$3" "$4"; do
			if [ "$rate" != "unlimited" ] && ! valid_uint_range "$rate" 0 1000000000; then
				echo 'Limite invalido' >&2; exit 2
			fi
		done
		cli="$(speedify_cli_path)"
		[ -n "$cli" ] && [ -x "$cli" ] || { echo 'Speedify indisponivel' >&2; exit 3; }
		"$cli" adapter ratelimit "$2" "$3" "$4" >/dev/null 2>&1 || { echo 'Falha ao salvar limite' >&2; exit 3; }
		speedify_invalidate_cache
		echo ok
		;;
	speedify-status)
		speedify_status_json
		;;
	speedify-power-status)
		speedify_power_status_json
		;;
	rpc-disconnect-test)
		if [ "$(uci -q get equipe_dashboard.main.dev_mode 2>/dev/null || echo 0)" != "1" ]; then
			echo 'rpc-disconnect-test disponivel apenas em Modo Desenvolvedor (dev_mode=1)' >&2
			exit 2
		fi
		if [ -x /usr/sbin/ark-probe-disconnect ]; then
			_probe_rc=0
			_wd_sleep_file="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/ark-probe-wd.XXXXXX" 2>/dev/null || printf '%s/ark-probe-wd.%s' "${ARK_ROOT:-}/tmp" "$$")"
			/usr/sbin/ark-probe-disconnect client "${2:-}" "${3:-9999}" "${4:-10}" &
			_probe_pid=$!
			(
				sleep 15 &
				echo $! > "$_wd_sleep_file"
				wait $! 2>/dev/null || exit 0
				kill "$_probe_pid" 2>/dev/null || true
			) >/dev/null 2>&1 &
			_wd_pid=$!
			wait "$_probe_pid"
			_probe_rc=$?
			_sleep_pid="$(cat "$_wd_sleep_file" 2>/dev/null || true)"
			kill "$_wd_pid" 2>/dev/null || true
			[ -n "$_sleep_pid" ] && kill "$_sleep_pid" 2>/dev/null || true
			wait "$_wd_pid" 2>/dev/null || true
			rm -f "$_wd_sleep_file" 2>/dev/null || true
			[ "$_probe_rc" -eq 0 ] || exit "$_probe_rc"
		else
			echo 'Testador ark-probe-disconnect nao encontrado' >&2; exit 1
		fi
		;;
	speedify-install)
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/equipe-dashboard-install-speedify.status"
		log="${ARK_ROOT:-}/tmp/equipe-dashboard-install-speedify.log"
		pid_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-speedify.pid"
		if [ "$(cat "$status" 2>/dev/null)" = running ]; then
			bg_pid="$(cat "$pid_file" 2>/dev/null || true)"
			if [ -n "$bg_pid" ] && kill -0 "$bg_pid" 2>/dev/null; then
				echo running
				exit 0
			fi
		fi
		ark_clear_feature_user_disabled speedify || true
		speedify_invalidate_cache
		echo running >"$status"
		(
			ok=0
			if speedify_install_auto_safe; then ok=1; fi
			rm -f "$pid_file" "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			[ "$ok" = 1 ] && echo 'done' >"$status" || echo 'error' >"$status"
		) >"$log" 2>&1 &
		echo $! > "$pid_file"
		echo started
		;;
	speedify-install-mode)
		mode="$2"
		case "$mode" in internal|external|ram) ;; *) echo 'Modo Speedify invalido' >&2; exit 2 ;; esac
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/equipe-dashboard-install-speedify.status"
		log="${ARK_ROOT:-}/tmp/equipe-dashboard-install-speedify.log"
		pid_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-speedify.pid"
		if [ "$(cat "$status" 2>/dev/null)" = running ]; then
			bg_pid="$(cat "$pid_file" 2>/dev/null || true)"
			if [ -n "$bg_pid" ] && kill -0 "$bg_pid" 2>/dev/null; then
				echo running
				exit 0
			fi
		fi
		ark_clear_feature_user_disabled speedify || true
		speedify_invalidate_cache
		echo running >"$status"
		(
			ok=0
			case "$mode" in
				internal) install_speedify_official && ok=1 ;;
				external) speedify_install_external && ok=1 ;;
				ram) speedify_install_ram && ok=1 ;;
			esac
			rm -f "$pid_file" "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			[ "$ok" = 1 ] && echo 'done' >"$status" || echo 'error' >"$status"
		) >"$log" 2>&1 &
		echo $! > "$pid_file"
		echo started
		;;
	speedify-save-config)
		speedify_save_config
		;;
	speedify-prepare)
		speedify_prepare_wans
		speedify_invalidate_cache
		;;
	speedify-autostart)
		speedify_autostart_set "$2"
		speedify_invalidate_cache
		;;
	speedify-power)
		speedify_power_set "$2"
		;;
	speedify-uninstall)
		speedify_uninstall
		;;
	speedify-autostart-run)
		speedify_autostart_run
		;;
	speedify-pairing)
		speedify_pairing_json
		;;
	speedify-user)
		speedify_user_json
		;;
	speedify)
		speedify_cli_action "$2"
		_sp_rc=$?
		speedify_invalidate_cache
		exit "$_sp_rc"
		;;
	speedify-connect|speedify-disconnect)
		speedify_cli_action "${action#speedify-}"
		_sp_rc=$?
		speedify_invalidate_cache
		exit "$_sp_rc"
		;;

	*)
		echo "Acao Speedify desconhecida: $action" >&2
		exit 1
		;;
	esac
}

if [ "$(basename "$0")" = "speedify.sh" ]; then
	handle_speedify "$@"
fi
