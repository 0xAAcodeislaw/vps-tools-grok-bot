#!/usr/bin/env bash
# Script self-update and optional daily auto-update.

vt_remote_script_url() {
    printf '%s/vps.sh\n' "${RAW_BASE}"
}

vt_remote_bundle_url() {
    printf '%s/dist/vt\n' "${RAW_BASE}"
}

vt_fetch_remote_version() {
    local url tmp
    url="$(vt_remote_bundle_url)"
    tmp="$(vt_mktemp)" || return 1
    if ! download_https "$url" "$tmp" 12; then
        url="$(vt_remote_script_url)"
        download_https "$url" "$tmp" 12 || return 1
    fi
    awk -F'"' '/^VERSION=/{print $2; exit}' "$tmp"
}

vt_verify_script_file() {
    local file="$1"
    [ -s "$file" ] || return 1
    head -n1 "$file" | grep -q '^#!.*bash' || return 1
    bash -n "$file"
}

vt_install_updated_script() {
    local src="$1"
    chmod 755 "$src"
    mkdir -p "$(dirname -- "$INSTALL_BIN")"
    cp -f -- "$src" "$INSTALL_BIN"
    chmod 755 "$INSTALL_BIN"
}

script_do_update() {
    require_root || return 1
    local tmp url
    tmp="$(vt_mktemp)" || return 1
    url="$(vt_remote_bundle_url)"
    if ! download_https "$url" "$tmp" 30; then
        url="$(vt_remote_script_url)"
        if ! download_https "$url" "$tmp" 30; then
            log_err "更新失败：无法下载最新脚本"
            return 1
        fi
    fi
    if ! vt_verify_script_file "$tmp"; then
        log_err "更新失败：下载出错或脚本校验未通过"
        return 1
    fi
    vt_install_updated_script "$tmp"
    # If the remote payload is a modular launcher, also refresh the library tree when present.
    if [ -d "${VT_ROOT}/lib" ] && [ "${VT_BUNDLED:-0}" != "1" ]; then
        log_info "当前为源码树安装，已更新入口脚本；请同步 git pull 以更新 lib/ 与 modules/"
    fi
    log_ok "更新成功！正在重新启动新版本..."
    sleep 1
    exec "$INSTALL_BIN"
}

script_enable_autoupdate() {
    require_root || return 1
    local cron_cmd
    cron_cmd="0 3 * * * ${INSTALL_BIN} upgrade --yes >/var/log/vps-tools-autoupdate.log 2>&1 # vps-tools-autoupdate"
    { crontab -l 2>/dev/null | grep -v "vps-tools-autoupdate" || true; printf '%s\n' "$cron_cmd"; } | crontab_replace
    log_ok "已开启每天凌晨 3:00 自动更新"
}

script_disable_autoupdate() {
    require_root || return 1
    crontab -l 2>/dev/null | grep -v "vps-tools-autoupdate" | crontab_replace || true
    log_ok "已关闭自动更新"
}

script_update_menu() {
    VT_IN_MENU=1
    if assume_yes; then
        script_do_update
        return $?
    fi
    while true; do
        safe_clear
        local remote_ver=""
        remote_ver="$(vt_fetch_remote_version 2>/dev/null || true)"

        printf '%s脚本更新%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '当前版本: %sv%s%s\n' "$C_YELLOW" "$VERSION" "$C_RESET"
        if [ -z "$remote_ver" ]; then
            printf '最新版本: %s获取失败 (请检查网络连接或 RAW_BASE)%s\n' "$C_RED" "$C_RESET"
        elif [ "$remote_ver" = "$VERSION" ]; then
            printf '最新版本: %sv%s (已是最新)%s\n' "$C_GREEN" "$remote_ver" "$C_RESET"
        else
            printf '最新版本: %sv%s (发现新版本!)%s\n' "$C_GREEN" "$remote_ver" "$C_RESET"
        fi

        if crontab -l 2>/dev/null | grep -q "vps-tools-autoupdate"; then
            printf '自动更新: %s已开启 (每天凌晨 3:00)%s\n' "$C_GREEN" "$C_RESET"
        else
            printf '自动更新: %s未开启%s\n' "$C_GRAY" "$C_RESET"
        fi
        printf '更新源: %s\n' "$RAW_BASE"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 立即更新到最新版本\n'
        printf '2. 开启每天自动更新\n'
        printf '3. 关闭自动更新\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint "返回主菜单"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local choice rc=0
        read_line "请输入你的选择: " choice || return 0
        if menu_return "$choice"; then
            return 0
        fi

        case "$choice" in
            1)
                script_do_update || rc=$?
                pause_continue "$rc"
                ;;
            2)
                script_enable_autoupdate || rc=$?
                pause_continue "$rc"
                ;;
            3)
                script_disable_autoupdate || rc=$?
                pause_continue "$rc"
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

self_install_shortcut() {
    if [ "${VPS_NO_SELF_INSTALL:-0}" = "1" ]; then
        return 0
    fi
    if is_root && [ ! -f "$INSTALL_BIN" ]; then
        if [ -n "${VT_ROOT:-}" ] && [ -f "${VT_ROOT}/vps.sh" ] && [ -d "${VT_ROOT}/lib" ]; then
            if [ -x "${VT_ROOT}/scripts/install.sh" ]; then
                bash "${VT_ROOT}/scripts/install.sh" >/dev/null 2>&1 || true
                return 0
            fi
        fi
        if [ -f "${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}" ] && [ ! -p "${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}" ]; then
            local src="${VT_SELF:-}"
            if [ -n "$src" ] && [ -f "$src" ]; then
                if cp -f -- "$src" "$INSTALL_BIN" 2>/dev/null; then
                    chmod 755 "$INSTALL_BIN" 2>/dev/null || true
                fi
            fi
        fi
    fi
}
