#!/bin/sh
# Uma execução por recurso; eventos concorrentes pedem uma reaplicação final.
_ark_sj_pid() {
	local _v="$1" _s="" _ln=""
	if command -v ark_current_pid >/dev/null 2>&1; then
		ark_current_pid "$_v"
		return 0
	fi
	if [ -r /proc/self/stat ]; then
		_ln=""
		IFS= read -r _ln < /proc/self/stat 2>/dev/null || true
		_s="${_ln%% *}"
	else
		_s="$(exec sh -c 'printf %s "$PPID"' 2>/dev/null || printf '%s' "$$")"
	fi
	case "$_s" in ''|*[!0-9]*) _s="$$" ;; esac
	eval "$_v=\"\$_s\""
}

_ark_sj_mtime() {
	local _m=""
	if command -v _ark_file_mtime >/dev/null 2>&1; then
		_ark_file_mtime "$1"
		return $?
	fi
	[ -e "$1" ] || return 1
	_m="$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || date -r "$1" +%s 2>/dev/null || true)"
	case "$_m" in ''|*[!0-9]*) return 1 ;; esac
	printf '%s' "$_m"
}

_ark_sj_cleanup() {
	local _p="" _own="" _me=""
	_ark_sj_pid _me
	if [ -n "${ARK_SERIAL_JOB_OWNER_STACK:-}" ]; then
		printf '%s\n' "$ARK_SERIAL_JOB_OWNER_STACK" | while IFS= read -r _p; do
			[ -n "$_p" ] || continue
			_own=""
			[ -r "${_p}.lock/pid" ] && read -r _own < "${_p}.lock/pid" 2>/dev/null || true
			if [ "$_own" = "$_me" ]; then
				rm -f "${_p}.lock/pid" 2>/dev/null || true
				rmdir "${_p}.lock" 2>/dev/null || true
			fi
		done
	fi
	if [ "${_ark_has_mut_lock:-0}" = "1" ] && command -v ark_release_mutation_lock >/dev/null 2>&1; then
		ark_release_mutation_lock
	fi
}

ark_serialized_job() {
	local job="$1" worker="$2" owner="" cur_owner="" my_pid="" lock_mtime="" now_ts="" stale_ttl="${ARK_SERIAL_JOB_STALE_TTL:-30}" prev_stack="" rc=0
	shift 2
	case "$stale_ttl" in ''|*[!0-9]*) stale_ttl=30 ;; esac
	_ark_sj_pid my_pid
	mkdir "$job.pending" 2>/dev/null || true
	if ! mkdir "$job.lock" 2>/dev/null; then
		owner=""
		[ -r "$job.lock/pid" ] && read -r owner < "$job.lock/pid" 2>/dev/null || true
		case "$owner" in
			''|0|*[!0-9]*)
				owner=""
				;;
			*)
				if kill -0 "$owner" 2>/dev/null; then
					return 75
				fi
				;;
		esac
		lock_mtime="$(_ark_sj_mtime "$job.lock" || true)"
		now_ts="$(date +%s 2>/dev/null || echo 0)"
		case "$now_ts" in ''|*[!0-9]*) now_ts=0 ;; esac
		if [ -z "$lock_mtime" ] || [ "$now_ts" -le 0 ] || [ $((now_ts - lock_mtime)) -lt "$stale_ttl" ]; then
			[ -z "$owner" ] && return 75
			# Processo recém-morto (< TTL): preserva fail-closed até janela segura de encerramento dos filhos.
			printf '%s\n' "ARK: trava órfã em $job.lock; verificar processos antes de limpar" >&2
			return 1
		fi
		# Lock órfão expirado (>= TTL): recuperação atômica via reap para evitar deadlock permanente pós-SIGKILL/ENOSPC.
		mkdir "$job.lock/reap" 2>/dev/null || return 75
		cur_owner=""
		[ -r "$job.lock/pid" ] && read -r cur_owner < "$job.lock/pid" 2>/dev/null || true
		case "$cur_owner" in
			''|0|*[!0-9]*)
				[ -z "$owner" ] || { rmdir "$job.lock/reap" 2>/dev/null || true; return 75; }
				;;
			*)
				if { [ -n "$owner" ] && [ "$cur_owner" != "$owner" ]; } || kill -0 "$cur_owner" 2>/dev/null; then
					rmdir "$job.lock/reap" 2>/dev/null || true
					return 75
				fi
				;;
		esac
		rm -f "$job.lock/pid" 2>/dev/null || true
		rmdir "$job.lock/reap" 2>/dev/null || return 75
		rmdir "$job.lock" 2>/dev/null || return 75
		mkdir "$job.lock" 2>/dev/null || return 75
	fi
	if ! printf '%s\n' "$my_pid" > "$job.lock/pid"; then
		rm -f "$job.lock/pid" 2>/dev/null || true
		rmdir "$job.lock" 2>/dev/null || true
		return 1
	fi
	prev_stack="${ARK_SERIAL_JOB_OWNER_STACK:-}"
	if [ -n "$prev_stack" ]; then
		ARK_SERIAL_JOB_OWNER_STACK="${job}
${prev_stack}"
	else
		ARK_SERIAL_JOB_OWNER_STACK="$job"
	fi
	trap '_ark_sj_cleanup' EXIT
	trap 'exit 1' HUP INT TERM
	while :; do
		rmdir "$job.pending" 2>/dev/null || true
		"$worker" "$@" || { rc=$?; break; }
		[ -d "$job.pending" ] || break
	done
	cur_owner=""
	[ -r "$job.lock/pid" ] && read -r cur_owner < "$job.lock/pid" 2>/dev/null || true
	if [ "$cur_owner" = "$my_pid" ]; then
		rm -f "$job.lock/pid" 2>/dev/null || true
		rmdir "$job.lock" 2>/dev/null || true
	fi
	ARK_SERIAL_JOB_OWNER_STACK="$prev_stack"
	if [ -n "$ARK_SERIAL_JOB_OWNER_STACK" ]; then
		trap '_ark_sj_cleanup' EXIT
	elif command -v ark_restore_mutation_trap >/dev/null 2>&1; then
		ark_restore_mutation_trap
	else
		trap - EXIT HUP INT TERM
	fi
	# Fecha a janela entre a última checagem e a liberação da trava.
	if [ "$rc" = 0 ] && [ -d "$job.pending" ]; then
		ark_serialized_job "$job" "$worker" "$@"
		return $?
	fi
	return "$rc"
}
