#!/usr/bin/env bash
# OS, package manager, and service helpers.

# shellcheck disable=SC2034
VT_LIB_OS=1

detect_pm() {
    if have_cmd apt-get; then
        printf 'apt\n'
    elif have_cmd dnf; then
        printf 'dnf\n'
    elif have_cmd yum; then
        printf 'yum\n'
    elif have_cmd apk; then
        printf 'apk\n'
    elif have_cmd pacman; then
        printf 'pacman\n'
    elif have_cmd zypper; then
        printf 'zypper\n'
    else
        printf 'unknown\n'
    fi
}

is_systemd() {
    have_cmd systemctl && [ -d /run/systemd/system ]
}

os_id() {
    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        printf '%s\n' "${ID:-unknown}"
    else
        printf 'unknown\n'
    fi
}

os_codename() {
    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        printf '%s\n' "${VERSION_CODENAME:-}"
    fi
    return 0
}

os_pretty() {
    if [ -f /etc/os-release ]; then
        awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2; exit}' /etc/os-release
    else
        uname -s
    fi
}

# Map a user-facing tool/command name to the distro package name.
pkg_name_for() {
    local cmd="$1"
    local pm="${2:-$(detect_pm)}"
    case "$cmd" in
        mtr)
            if [ "$pm" = "apt" ]; then
                printf 'mtr-tiny\n'
            else
                printf 'mtr\n'
            fi
            ;;
        nc)
            case "$pm" in
                apt) printf 'netcat-openbsd\n' ;;
                apk) printf 'netcat-openbsd\n' ;;
                *) printf 'nmap-ncat\n' ;;
            esac
            ;;
        ifconfig) printf 'net-tools\n' ;;
        *) printf '%s\n' "$cmd" ;;
    esac
}

pkg_is_installed() {
    local cmd="$1"
    have_cmd "$cmd"
}

wait_for_dpkg() {
    local i
    have_cmd dpkg || return 0
    for i in 1 2 3 4 5 6 7 8 9 10; do
        if have_cmd fuser; then
            if ! fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 && \
               ! fuser /var/lib/dpkg/lock >/dev/null 2>&1; then
                return 0
            fi
        elif [ ! -e /var/lib/dpkg/lock-frontend ] && [ ! -e /var/lib/dpkg/lock ]; then
            return 0
        else
            # Lock files exist; do not delete them. Wait briefly and retry.
            :
        fi
        sleep 1
    done
    log_warn "dpkg 可能仍被占用，将继续尝试并交由包管理器处理"
    return 0
}

fix_dpkg_if_needed() {
    have_cmd dpkg || return 0
    wait_for_dpkg
    DEBIAN_FRONTEND=noninteractive dpkg --configure -a >/dev/null 2>&1 || true
}

pkg_install() {
    if [ "$#" -eq 0 ]; then
        return 1
    fi
    local pm missing=() pkg mapped
    pm="$(detect_pm)"
    for pkg in "$@"; do
        if ! valid_pkg_name "$pkg"; then
            log_err "非法软件包名: $pkg"
            return 1
        fi
        mapped="$(pkg_name_for "$pkg" "$pm")"
        if ! pkg_is_installed "$pkg"; then
            missing+=("$mapped")
        fi
    done
    if [ "${#missing[@]}" -eq 0 ]; then
        return 0
    fi

    log_info "正在安装: ${missing[*]} ..."
    case "$pm" in
        apt)
            fix_dpkg_if_needed
            DEBIAN_FRONTEND=noninteractive apt-get update -y && \
            DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
            ;;
        dnf)
            dnf install -y epel-release >/dev/null 2>&1 || true
            dnf install -y "${missing[@]}"
            ;;
        yum)
            yum install -y epel-release >/dev/null 2>&1 || true
            yum install -y "${missing[@]}"
            ;;
        apk)
            apk update && apk add --no-cache "${missing[@]}"
            ;;
        pacman)
            pacman -Sy --needed --noconfirm "${missing[@]}"
            ;;
        zypper)
            zypper --non-interactive refresh && zypper --non-interactive install -y "${missing[@]}"
            ;;
        *)
            log_err "未识别的包管理器，请手动安装: ${missing[*]}"
            return 1
            ;;
    esac
}

pkg_remove() {
    if [ "$#" -eq 0 ]; then
        return 1
    fi
    local pm pkg mapped pkgs=()
    pm="$(detect_pm)"
    for pkg in "$@"; do
        if ! valid_pkg_name "$pkg"; then
            log_err "非法软件包名: $pkg"
            return 1
        fi
        mapped="$(pkg_name_for "$pkg" "$pm")"
        pkgs+=("$mapped")
    done
    log_info "正在卸载: ${pkgs[*]} ..."
    case "$pm" in
        apt)    DEBIAN_FRONTEND=noninteractive apt-get purge -y "${pkgs[@]}" ;;
        dnf)    dnf remove -y "${pkgs[@]}" ;;
        yum)    yum remove -y "${pkgs[@]}" ;;
        apk)    apk del "${pkgs[@]}" ;;
        pacman) pacman -Rns --noconfirm "${pkgs[@]}" ;;
        zypper) zypper --non-interactive remove -y "${pkgs[@]}" ;;
        *)
            log_err "未识别的包管理器"
            return 1
            ;;
    esac
}

pkg_update_system() {
    local pm
    pm="$(detect_pm)"
    case "$pm" in
        apt)
            fix_dpkg_if_needed
            DEBIAN_FRONTEND=noninteractive apt-get update -y && \
            DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
            ;;
        dnf)
            dnf -y upgrade --refresh
            ;;
        yum)
            yum -y update
            ;;
        apk)
            apk update && apk upgrade
            ;;
        pacman)
            pacman -Syu --noconfirm
            ;;
        zypper)
            zypper --non-interactive refresh && zypper --non-interactive update -y
            ;;
        *)
            log_err "未知的包管理器！"
            return 1
            ;;
    esac
}

svc_ctl() {
    local action="$1"
    local svc="$2"
    if ! valid_pkg_name "$svc"; then
        log_err "非法服务名: $svc"
        return 1
    fi
    if is_systemd; then
        systemctl "$action" "$svc"
    elif have_cmd rc-service; then
        case "$action" in
            enable) rc-update add "$svc" default ;;
            disable) rc-update del "$svc" default ;;
            *) rc-service "$svc" "$action" ;;
        esac
    elif have_cmd service; then
        service "$svc" "$action"
    else
        log_err "未找到服务管理器 (systemctl/rc-service/service)"
        return 1
    fi
}

ssh_restart_service() {
    svc_ctl restart sshd >/dev/null 2>&1 || svc_ctl restart ssh >/dev/null 2>&1
}

current_timezone() {
    if have_cmd timedatectl && is_systemd; then
        timedatectl show --property=Timezone --value 2>/dev/null || \
            timedatectl | awk -F': ' '/Time zone/{print $2; exit}'
    elif [ -L /etc/localtime ]; then
        readlink /etc/localtime | sed 's|.*/zoneinfo/||'
    elif [ -f /etc/timezone ]; then
        cat /etc/timezone
    else
        date +"%Z %z"
    fi
}

# Read a kernel sysctl value. Prefer /proc/sys so non-root users without
# /usr/sbin on PATH still see congestion control and qdisc on Debian.
read_sysctl() {
    local key="$1"
    local proc="/proc/sys/${key//.//}"
    local val="" sysctl_bin=""

    if [ -r "$proc" ]; then
        IFS= read -r val <"$proc" || true
        val="${val%"${val##*[![:space:]]}"}"
    fi
    if [ -z "$val" ]; then
        if have_cmd sysctl; then
            sysctl_bin="sysctl"
        elif [ -x /usr/sbin/sysctl ]; then
            sysctl_bin="/usr/sbin/sysctl"
        elif [ -x /sbin/sysctl ]; then
            sysctl_bin="/sbin/sysctl"
        fi
        if [ -n "$sysctl_bin" ]; then
            val="$("$sysctl_bin" -n "$key" 2>/dev/null || true)"
        fi
    fi
    if [ -n "$val" ]; then
        printf '%s\n' "$val"
        return 0
    fi
    return 1
}

get_mem_mb() {
    awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || printf '1024\n'
}

root_free_kb() {
    df -k / | awk 'NR==2{print $4}'
}
