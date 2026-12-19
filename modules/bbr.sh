#!/usr/bin/env bash
# BBR, XanMod, and kernel network tuning.

bbr_apply() {
    local cc="${1:-bbr}"
    local qdisc="${2:-fq}"
    local conf="/etc/sysctl.d/99-vps-bbr.conf"
    mkdir -p /etc/sysctl.d
    modprobe tcp_bbr >/dev/null 2>&1 || true
    cat >"$conf" <<EOF
# managed by vps-tools
net.core.default_qdisc = ${qdisc}
net.ipv4.tcp_congestion_control = ${cc}
EOF
    if [ -f /etc/sysctl.conf ]; then
        backup_file /etc/sysctl.conf
        sed -i '/net.ipv4.tcp_congestion_control/d' /etc/sysctl.conf 2>/dev/null || true
        sed -i '/net.core.default_qdisc/d' /etc/sysctl.conf 2>/dev/null || true
    fi
    sysctl -p "$conf" >/dev/null 2>&1 || sysctl --system >/dev/null 2>&1 || true
    local cur_cc cur_qd
    cur_cc="$(read_sysctl net.ipv4.tcp_congestion_control 2>/dev/null || printf 'N/A')"
    cur_qd="$(read_sysctl net.core.default_qdisc 2>/dev/null || printf 'N/A')"
    if [ "$cur_cc" = "$cc" ]; then
        log_ok "已应用拥塞控制: ${cur_cc} / ${cur_qd}"
        return 0
    fi
    log_warn "提示: 未能切换为 ${cc} (当前仍为 ${cur_cc})，LXC 容器或受限虚拟化环境需在宿主机开启"
    return 1
}

bbr_disable() {
    rm -f /etc/sysctl.d/99-vps-bbr.conf
    modprobe tcp_cubic >/dev/null 2>&1 || true
    sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null 2>&1 || true
    sysctl -w net.core.default_qdisc=fq_codel >/dev/null 2>&1 || true
    log_ok "已关闭 BBR"
}

xanmod_psabi_level() {
    awk 'BEGIN {
        while (!/flags/) if (getline < "/proc/cpuinfo" != 1) exit 1
        if (/lm/&&/cmov/&&/cx8/&&/fpu/&&/fxsr/&&/mmx/&&/syscall/&&/sse2/) level = 1
        if (level == 1 && /cx16/&&/lahf/&&/popcnt/&&/sse4_1/&&/sse4_2/&&/ssse3/) level = 2
        if (level == 2 && /avx/&&/avx2/&&/bmi1/&&/bmi2/&&/f16c/&&/fma/&&/abm/&&/movbe/&&/xsave/) level = 3
        if (level > 0) { print level; exit }
        exit 1
    }' /proc/cpuinfo 2>/dev/null
}

xanmod_install() {
    local os_codename="$1"
    case "$os_codename" in
        jammy|focal|bullseye|buster)
            log_err "XanMod 官方已停止对 ${os_codename} 的 APT 支持，请使用 Debian 12+ 或 Ubuntu 24.04+"
            return 1
            ;;
    esac
    pkg_install wget gnupg ca-certificates || return 1
    mkdir -p /usr/share/keyrings /etc/apt/sources.list.d
    local keytmp
    keytmp="$(vt_mktemp)" || return 1
    if ! download_https "https://dl.xanmod.org/archive.key" "$keytmp" 20; then
        log_err "XanMod 密钥下载失败"
        return 1
    fi
    if ! gpg --dearmor --yes -o /usr/share/keyrings/xanmod-archive-keyring.gpg "$keytmp"; then
        log_err "XanMod 密钥导入失败"
        return 1
    fi
    printf 'deb [signed-by=/usr/share/keyrings/xanmod-archive-keyring.gpg] https://deb.xanmod.org %s main\n' \
        "$os_codename" >/etc/apt/sources.list.d/xanmod-release.list
    apt-get update -y || return 1
    local lvl pkg_name=""
    lvl="$(xanmod_psabi_level || printf '1')"
    while [ "$lvl" -ge 1 ]; do
        if apt-cache policy "linux-xanmod-x64v${lvl}" 2>/dev/null | grep -q 'Candidate: [^ (]'; then
            pkg_name="linux-xanmod-x64v${lvl}"
            break
        fi
        lvl=$((lvl - 1))
    done
    if [ -z "$pkg_name" ]; then
        log_err "未找到适配当前 CPU 的 XanMod 内核包"
        return 1
    fi
    apt-get install -y "$pkg_name" || return 1
    bbr_apply bbr fq || true
    log_ok "XanMod (${pkg_name}) 处理完成，重启服务器后生效"
    if confirm_action "是否立即重启服务器以启用新内核？"; then
        reboot
    fi
}

xanmod_remove() {
    local -a pkgs=()
    mapfile -t pkgs < <(dpkg-query -W -f='${Package}\n' 'linux-*xanmod*' 2>/dev/null || true)
    if [ "${#pkgs[@]}" -gt 0 ] && [ -n "${pkgs[0]:-}" ]; then
        apt-get purge -y "${pkgs[@]}"
    fi
    apt-get autoremove -y
    update-grub 2>/dev/null || true
    rm -f /etc/apt/sources.list.d/xanmod-release.list /usr/share/keyrings/xanmod-archive-keyring.gpg
    log_ok "XanMod 内核已卸载，重启后生效"
}

xanmod_bbrv3_menu() {
    require_root || return 1
    VT_IN_MENU=1
    local arch
    arch="$(uname -m)"
    if [ "$arch" != "x86_64" ]; then
        log_warn "XanMod BBRv3 当前仅支持 x86_64 (检测到: ${arch})"
        pause_continue 1
        return 1
    fi
    if [ ! -f /etc/os-release ]; then
        log_err "无法识别操作系统"
        pause_continue 1
        return 1
    fi
    local os_id_val os_codename
    os_id_val="$(os_id)"
    os_codename="$(os_codename)"
    if [ "$os_id_val" != "debian" ] && [ "$os_id_val" != "ubuntu" ]; then
        log_warn "XanMod BBRv3 仅支持 Debian / Ubuntu (当前: $os_id_val)"
        pause_continue 1
        return 1
    fi

    while true; do
        safe_clear
        local installed="false"
        dpkg-query -W -f='${Package}\n' 'linux-*xanmod*' 2>/dev/null | grep -q '^linux-.*xanmod' && installed="true"
        printf '%sXanMod BBRv3 内核管理%s\n' "$C_CYAN" "$C_RESET"
        printf '当前内核: %s%s%s | 系统代号: %s%s%s\n' "$C_YELLOW" "$(uname -r)" "$C_RESET" "$C_YELLOW" "${os_codename:-未知}" "$C_RESET"
        if [ "$installed" = "true" ]; then
            printf 'XanMod状态: %s已安装%s\n' "$C_GREEN" "$C_RESET"
        else
            printf 'XanMod状态: %s未安装%s\n' "$C_GRAY" "$C_RESET"
        fi
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 安装 / 更新 XanMod BBRv3 内核\n'
        printf '2. 卸载 XanMod 内核\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                xanmod_install "$os_codename" || rc=$?
                pause_continue "$rc"
                ;;
            2)
                if confirm_action "确定卸载 XanMod 内核吗？"; then
                    xanmod_remove || rc=$?
                    pause_continue "$rc"
                fi
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

apply_kernel_profile() {
    local name="$1" scene="$2"
    local conf="/etc/sysctl.d/99-vps-optimize.conf"
    local mem_mb swappiness dirty dirty_bg overcommit rmem_max wmem_max tcp_rmem tcp_wmem somaxconn backlog
    mem_mb="$(get_mem_mb)"

    case "$scene" in
        high)
            swappiness=10; dirty=15; dirty_bg=5; overcommit=1
            rmem_max=67108864; wmem_max=67108864
            tcp_rmem="4096 262144 67108864"; tcp_wmem="4096 262144 67108864"
            somaxconn=8192; backlog=250000
            ;;
        web)
            swappiness=10; dirty=20; dirty_bg=10; overcommit=1
            rmem_max=33554432; wmem_max=33554432
            tcp_rmem="4096 131072 33554432"; tcp_wmem="4096 131072 33554432"
            somaxconn=16384; backlog=10000
            ;;
        balanced)
            swappiness=30; dirty=20; dirty_bg=10; overcommit=0
            rmem_max=16777216; wmem_max=16777216
            tcp_rmem="4096 87380 16777216"; tcp_wmem="4096 65536 16777216"
            somaxconn=4096; backlog=5000
            ;;
        *)
            log_err "未知调优场景: $scene"
            return 1
            ;;
    esac

    if [ "$mem_mb" -lt 1024 ]; then
        swappiness=30; overcommit=0
        rmem_max=4194304; wmem_max=4194304
        tcp_rmem="4096 32768 4194304"; tcp_wmem="4096 32768 4194304"
    elif [ "$mem_mb" -lt 4096 ] && [ "$scene" != "balanced" ]; then
        rmem_max=16777216; wmem_max=16777216
        tcp_rmem="4096 87380 16777216"; tcp_wmem="4096 65536 16777216"
    fi

    local cc="bbr" qdisc="fq"
    modprobe tcp_bbr >/dev/null 2>&1 || true
    if ! read_sysctl net.ipv4.tcp_available_congestion_control 2>/dev/null | grep -qw bbr; then
        cc="cubic"
        qdisc="fq_codel"
    fi

    mkdir -p /etc/sysctl.d
    cat >"$conf" <<EOF
# vps-tools 内核调优
# 模式: ${name} | 内存: ${mem_mb}MB
net.core.default_qdisc = ${qdisc}
net.ipv4.tcp_congestion_control = ${cc}
net.core.rmem_max = ${rmem_max}
net.core.wmem_max = ${wmem_max}
net.ipv4.tcp_rmem = ${tcp_rmem}
net.ipv4.tcp_wmem = ${tcp_wmem}
net.core.somaxconn = ${somaxconn}
net.core.netdev_max_backlog = ${backlog}
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_mtu_probing = 1
net.ipv4.ip_local_port_range = 1024 65535
vm.swappiness = ${swappiness}
vm.dirty_ratio = ${dirty}
vm.dirty_background_ratio = ${dirty_bg}
vm.overcommit_memory = ${overcommit}
fs.file-max = 1048576
EOF
    local applied=0 skipped=0 line key
    while IFS= read -r line; do
        if [[ "$line" =~ ^[[:space:]]*# ]]; then
            continue
        fi
        if [ -z "${line// /}" ]; then
            continue
        fi
        key="${line%%=*}"
        key="${key// /}"
        if sysctl -w "$line" >/dev/null 2>&1; then
            applied=$((applied + 1))
        else
            skipped=$((skipped + 1))
            log_warn "跳过不可写参数: ${key}"
        fi
    done <"$conf"
    log_ok "${name} 已生效 (应用 ${applied} 项，跳过 ${skipped} 项)"
}

kernel_optimize_restore() {
    local conf="/etc/sysctl.d/99-vps-optimize.conf"
    rm -f "$conf"
    sysctl --system >/dev/null 2>&1 || true
    log_ok "已还原系统默认内核参数（部分运行时值可能需重启后完全恢复）"
}

kernel_optimize_menu() {
    require_root || return 1
    VT_IN_MENU=1
    local conf="/etc/sysctl.d/99-vps-optimize.conf"

    while true; do
        safe_clear
        local cur_mode
        cur_mode="$(grep -m1 '^# 模式:' "$conf" 2>/dev/null | sed 's/# 模式: //; s/ |.*//' || true)"
        printf '%sLinux 内核参数调优%s\n' "$C_CYAN" "$C_RESET"
        printf '当前模式: %s%s%s\n' "$C_YELLOW" "${cur_mode:-未配置 (系统默认)}" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 高性能网络模式 (大带宽/代理/低延迟)\n'
        printf '2. 网站高并发模式 (Nginx/Web 服务)\n'
        printf '3. 均衡优化模式   (日常通用推荐)\n'
        printf '4. 还原系统默认设置\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        rc=0
        case "$sub" in
            1) apply_kernel_profile "高性能网络模式" "high" || rc=$?; pause_continue "$rc" ;;
            2) apply_kernel_profile "网站高并发模式" "web" || rc=$?; pause_continue "$rc" ;;
            3) apply_kernel_profile "均衡优化模式" "balanced" || rc=$?; pause_continue "$rc" ;;
            4) kernel_optimize_restore || rc=$?; pause_continue "$rc" ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

bbr_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        local cc qdisc avail kver rc=0
        cc="$(read_sysctl net.ipv4.tcp_congestion_control 2>/dev/null || printf 'N/A')"
        qdisc="$(read_sysctl net.core.default_qdisc 2>/dev/null || printf 'N/A')"
        avail="$(read_sysctl net.ipv4.tcp_available_congestion_control 2>/dev/null || printf 'N/A')"
        kver="$(uname -r)"

        printf '%sBBR 加速管理%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '内核版本:   %s%s%s\n' "$C_YELLOW" "$kver" "$C_RESET"
        printf '当前算法:   %s%s%s (队列: %s%s%s)\n' "$C_GREEN" "$cc" "$C_RESET" "$C_GREEN" "$qdisc" "$C_RESET"
        printf '可用算法:   %s%s%s\n' "$C_GRAY" "$avail" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 开启原版 BBR + FQ %s★ 推荐%s\n' "$C_YELLOW" "$C_RESET"
        printf '2. 开启原版 BBR + FQ_PIE\n'
        printf '3. 关闭 BBR (恢复 cubic + fq_codel)\n'
        printf '4. XanMod BBRv3 内核管理 (Debian/Ubuntu x86_64)\n'
        printf '5. Linux 内核网络参数调优\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint "返回主菜单"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local choice
        read_line "请输入你的选择: " choice || return 0
        if menu_return "$choice"; then
            return 0
        fi

        case "$choice" in
            1)
                require_root || continue
                bbr_apply bbr fq || rc=$?
                pause_continue "$rc"
                ;;
            2)
                require_root || continue
                bbr_apply bbr fq_pie || rc=$?
                pause_continue "$rc"
                ;;
            3)
                require_root || continue
                bbr_disable
                pause_continue 0
                ;;
            4) xanmod_bbrv3_menu || true ;;
            5) kernel_optimize_menu || true ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}
