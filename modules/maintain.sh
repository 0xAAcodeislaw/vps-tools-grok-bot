#!/usr/bin/env bash
# System update and cleanup.

sys_update() {
    require_root || return 1
    confirm_action "确定更新系统软件包吗？" || return 130
    safe_clear
    log_info "正在更新系统软件包..."
    pkg_update_system
}

sys_clean() {
    require_root || return 1
    confirm_action "确定执行系统垃圾清理吗？" || return 130
    safe_clear
    log_info "正在执行系统垃圾清理..."
    local before_kb after_kb freed_mb pm orphans
    before_kb="$(root_free_kb)"
    pm="$(detect_pm)"

    case "$pm" in
        apt)
            fix_dpkg_if_needed
            DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y
            apt-get clean -y
            apt-get autoclean -y
            ;;
        dnf)
            dnf autoremove -y
            dnf clean all
            ;;
        yum)
            yum autoremove -y || true
            yum clean all
            ;;
        apk)
            apk cache clean 2>/dev/null || true
            ;;
        pacman)
            mapfile -t orphans < <(pacman -Qdtq 2>/dev/null || true)
            if [ "${#orphans[@]}" -gt 0 ] && [ -n "${orphans[0]:-}" ]; then
                pacman -Rns --noconfirm "${orphans[@]}"
            fi
            pacman -Sc --noconfirm
            ;;
        zypper)
            zypper --non-interactive clean --all
            ;;
        *)
            log_warn "未知包管理器，跳过包缓存清理"
            ;;
    esac

    if have_cmd journalctl; then
        log_info "正在清理 systemd 日志 (保留最近7天 / 最大100M)..."
        journalctl --rotate >/dev/null 2>&1 || true
        journalctl --vacuum-time=7d >/dev/null 2>&1 || true
        journalctl --vacuum-size=100M >/dev/null 2>&1 || true
    fi

    # Only remove regular files in /tmp older than 7 days. Skip sockets, pipes, and other mounts.
    if [ -d /tmp ]; then
        find /tmp -xdev -mindepth 1 -type f -mtime +7 -delete 2>/dev/null || true
    fi

    after_kb="$(root_free_kb)"
    if is_uint "$before_kb" && is_uint "$after_kb"; then
        freed_mb=$(( (after_kb - before_kb) / 1024 ))
    else
        freed_mb=0
    fi
    if [ "$freed_mb" -gt 0 ]; then
        log_ok "本次清理释放空间: ${freed_mb} MB"
    else
        log_ok "清理完成，系统已保持整洁"
    fi
}
