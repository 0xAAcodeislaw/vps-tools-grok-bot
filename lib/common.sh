#!/usr/bin/env bash
# Shared runtime helpers: logging, UI, privileges, temp files, cleanup.

# shellcheck disable=SC2034
VT_LIB_COMMON=1

vt_init_colors() {
    if [ -n "${NO_COLOR:-}" ] || [ ! -t 1 ] || [ "${VPS_NO_COLOR:-0}" = "1" ]; then
        C_GRAY='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE='' C_PURPLE='' C_CYAN='' C_RESET=''
    else
        C_GRAY=$'\033[37m'
        C_RED=$'\033[31m'
        C_GREEN=$'\033[32m'
        C_YELLOW=$'\033[33m'
        # shellcheck disable=SC2034
        C_BLUE=$'\033[34m'
        # shellcheck disable=SC2034
        C_PURPLE=$'\033[35m'
        C_CYAN=$'\033[96m'
        C_RESET=$'\033[0m'
    fi
}

vt_init_colors

VT_TMPFILES=()

vt_cleanup() {
    local f
    for f in "${VT_TMPFILES[@]+"${VT_TMPFILES[@]}"}"; do
        if [ -n "$f" ]; then
            rm -rf -- "$f"
        fi
    done
    VT_TMPFILES=()
}

vt_register_tmp() {
    VT_TMPFILES+=("$1")
}

vt_mktemp() {
    local tmp
    tmp="$(mktemp "${TMPDIR:-/tmp}/vt.XXXXXXXX")" || return 1
    chmod 600 "$tmp" 2>/dev/null || true
    vt_register_tmp "$tmp"
    printf '%s\n' "$tmp"
}

vt_mktemp_dir() {
    local tmp
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/vt.XXXXXXXX")" || return 1
    chmod 700 "$tmp" 2>/dev/null || true
    vt_register_tmp "$tmp"
    printf '%s\n' "$tmp"
}

have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

is_root() {
    [ "${EUID:-$(id -u)}" -eq 0 ]
}

is_tty_in() {
    [ -t 0 ]
}

is_interactive() {
    [ "${VPS_NONINTERACTIVE:-0}" != "1" ] && is_tty_in
}

assume_yes() {
    [ "${VPS_ASSUME_YES:-0}" = "1" ]
}

log_info() {
    printf '%s%s%s\n' "$C_CYAN" "$*" "$C_RESET"
}

log_ok() {
    printf '%s%s%s\n' "$C_GREEN" "$*" "$C_RESET"
}

log_warn() {
    printf '%s%s%s\n' "$C_YELLOW" "$*" "$C_RESET"
}

log_err() {
    printf '%s%s%s\n' "$C_RED" "$*" "$C_RESET" >&2
}

safe_clear() {
    if [ -t 1 ] && [ "${VPS_NO_CLEAR:-0}" != "1" ]; then
        clear 2>/dev/null || true
    fi
}

pause_continue() {
    local rc="${1:-0}"
    if [ "$rc" -eq 0 ]; then
        log_ok "操作完成"
    elif [ "$rc" -eq 130 ]; then
        log_warn "已取消操作"
    else
        log_err "操作失败或存在警告 (退出码: $rc)"
    fi
    if is_interactive; then
        printf '按任意键继续...'
        # shellcheck disable=SC2162
        read -n 1 -s -r _ || true
        printf '\n'
    fi
}

require_root() {
    if ! is_root; then
        log_warn "提示: 该功能需要 root 权限才能运行，请使用 root 或 sudo 运行！"
        if is_interactive && [ "${VT_IN_MENU:-0}" = "1" ]; then
            pause_continue 1
        fi
        return 1
    fi
    return 0
}

confirm_action() {
    local prompt="${1:-确定继续吗？}"
    local ans
    if assume_yes; then
        return 0
    fi
    if ! is_interactive; then
        log_warn "非交互模式且未指定 --yes，已取消: ${prompt}"
        return 1
    fi
    read -e -r -p "$(printf '%s%s (y/N): %s' "$C_YELLOW" "$prompt" "$C_RESET")" ans || return 1
    [[ "$ans" =~ ^[Yy]$ ]]
}

read_line() {
    local prompt="$1"
    local -n __dest="$2"
    local value=""
    if ! read -e -r -p "$prompt" value; then
        __dest=""
        return 1
    fi
    __dest="$value"
    return 0
}

# Split a space-separated user string into a nameref array. Empty tokens dropped.
split_words() {
    local input="$1"
    local -n _out="$2"
    local IFS=$' \t'
    # Intentional word split after validating there is no glob-sensitive expansion
    # by disabling globbing around the assignment.
    local -a raw=()
    set -f
    # shellcheck disable=SC2206
    raw=($input)
    set +f
    _out=()
    local tok
    for tok in "${raw[@]+"${raw[@]}"}"; do
        if [ -n "$tok" ]; then
            _out+=("$tok")
        fi
    done
    return 0
}

backup_file() {
    local src="$1"
    [ -e "$src" ] || return 0
    cp -a -- "$src" "${src}.vt.bak"
}

restore_backup() {
    local src="$1"
    if [ -e "${src}.vt.bak" ]; then
        cp -a -- "${src}.vt.bak" "$src"
    fi
}

atomic_write() {
    local dest="$1"
    local tmp
    tmp="$(vt_mktemp)" || return 1
    cat >"$tmp"
    mkdir -p -- "$(dirname -- "$dest")"
    cat -- "$tmp" >"$dest"
}

download_https() {
    local url="$1"
    local dest="$2"
    local timeout="${3:-30}"
    if ! have_cmd curl; then
        log_err "未找到 curl，无法下载: $url"
        return 1
    fi
    curl --proto '=https' --tlsv1.2 -fsSL --max-time "$timeout" --retry 2 --retry-delay 1 \
        -o "$dest" -- "$url"
}

run_rc() {
    local rc=0
    "$@" || rc=$?
    return "$rc"
}

menu_return() {
    local choice="${1:-}"
    [ -z "$choice" ] || [ "$choice" = "0" ]
}

print_back_hint() {
    printf '%s0 / 直接回车: %s%s\n' "$C_GRAY" "${1:-返回上一级}" "$C_RESET"
}

vt_on_exit() {
    vt_cleanup
}

vt_on_signal() {
    vt_cleanup
    exit 130
}
