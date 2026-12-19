#!/usr/bin/env bash
# System administration tools.

sshd_config_path() {
    printf '/etc/ssh/sshd_config\n'
}

sshd_dropin_dir() {
    printf '/etc/ssh/sshd_config.d\n'
}

sshd_supports_dropin() {
    local cfg
    cfg="$(sshd_config_path)"
    [ -d "$(sshd_dropin_dir)" ] || grep -Eqi '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config.d/' "$cfg" 2>/dev/null
}

sshd_get_value() {
    local key="$1"
    local cfg drop
    cfg="$(sshd_config_path)"
    drop="$(sshd_dropin_dir)/99-vps-tools.conf"
    if [ -f "$drop" ]; then
        awk -v k="$key" 'BEGIN{IGNORECASE=1} $1==k {print $2; exit}' "$drop"
        return
    fi
    awk -v k="$key" 'BEGIN{IGNORECASE=1} $1==k {print $2}' "$cfg" 2>/dev/null | tail -n1
}

sshd_write_settings() {
    # Usage: sshd_write_settings Key Value [Key Value...]
    local cfg drop
    cfg="$(sshd_config_path)"
    backup_file "$cfg"
    if sshd_supports_dropin; then
        mkdir -p "$(sshd_dropin_dir)"
        drop="$(sshd_dropin_dir)/99-vps-tools.conf"
        [ -f "$drop" ] || printf '# managed by vps-tools\n' >"$drop"
        backup_file "$drop"
        local key val
        while [ "$#" -ge 2 ]; do
            key="$1"
            val="$2"
            shift 2
            if grep -Eqi "^[[:space:]]*${key}[[:space:]]+" "$drop"; then
                sed -i -E "s|^[[:space:]]*${key}[[:space:]].*|${key} ${val}|I" "$drop"
            else
                printf '%s %s\n' "$key" "$val" >>"$drop"
            fi
        done
    else
        local key val
        while [ "$#" -ge 2 ]; do
            key="$1"
            val="$2"
            shift 2
            sed -i -E "/^[[:space:]]*#?[[:space:]]*${key}[[:space:]]+/d" "$cfg"
            printf '%s %s\n' "$key" "$val" >>"$cfg"
        done
    fi
    if have_cmd sshd && ! sshd -t; then
        restore_backup "$cfg"
        if [ -n "${drop:-}" ]; then
            restore_backup "$drop"
        fi
        log_err "sshd 配置语法校验失败，已自动回滚"
        return 1
    fi
    ssh_restart_service
}

authorized_keys_path() {
    printf '%s/.ssh/authorized_keys\n' "${HOME:-/root}"
}

ensure_ssh_dir() {
    local ssh_dir="${HOME:-/root}/.ssh"
    mkdir -p "$ssh_dir"
    chmod 700 "$ssh_dir"
    local ak
    ak="$(authorized_keys_path)"
    touch "$ak"
    chmod 600 "$ak"
}

append_authorized_key() {
    local key="$1"
    ensure_ssh_dir
    local ak
    ak="$(authorized_keys_path)"
    grep -Fxq "$key" "$ak" || printf '%s\n' "$key" >>"$ak"
}

count_authorized_keys() {
    local ak
    ak="$(authorized_keys_path)"
    [ -f "$ak" ] || { printf '0\n'; return; }
    awk 'NF && $1 !~ /^#/ {c++} END{print c+0}' "$ak"
}

enable_key_only() {
    if [ "$(count_authorized_keys)" -lt 1 ]; then
        log_err "authorized_keys 为空，拒绝关闭密码登录，以免把自己锁在服务器外"
        return 1
    fi
    sshd_write_settings \
        PermitRootLogin prohibit-password \
        PasswordAuthentication no \
        PubkeyAuthentication yes
    log_ok "已开启仅密钥登录并重启 SSH"
}

enable_password_login() {
    sshd_write_settings \
        PermitRootLogin yes \
        PasswordAuthentication yes
    log_ok "已开启 SSH 密码登录"
}

tool_shortcut_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s设置脚本启动快捷键%s\n' "$C_CYAN" "$C_RESET"
        printf '当前默认命令: %s%s%s -> %s\n' "$C_YELLOW" "$SHORTCUT_NAME" "$C_RESET" "$INSTALL_BIN"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local key
        read_line "请输入新的快捷命令 (直接回车返回): " key || return 0
        if menu_return "$key"; then
            return 0
        fi
        if ! valid_shortcut "$key"; then
            log_err "快捷键只能包含字母、数字、下划线或连字符"
            pause_continue 1
            continue
        fi
        if [ ! -e "$INSTALL_BIN" ]; then
            log_err "尚未安装 ${INSTALL_BIN}，请先以 root 运行安装"
            pause_continue 1
            continue
        fi
        ln -sfn "$INSTALL_BIN" "/usr/local/bin/${key}"
        mkdir -p /usr/local/share/vps-tools
        grep -Fxq "$key" /usr/local/share/vps-tools/shortcuts 2>/dev/null || \
            printf '%s\n' "$key" >>/usr/local/share/vps-tools/shortcuts
        log_ok "快捷键 '${key}' 已设置成功，随时输入 ${key} 即可启动！"
        pause_continue 0
        return 0
    done
}

tool_ssh_port_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        local cur_port
        cur_port="$(sshd_get_value Port || true)"
        cur_port="${cur_port:-22}"
        printf '%s修改 SSH 连接端口%s\n' "$C_CYAN" "$C_RESET"
        printf '当前 SSH 端口: %s%s%s\n' "$C_YELLOW" "$cur_port" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local new_port
        read_line "请输入新的端口号 1-65535 (直接回车返回): " new_port || return 0
        if menu_return "$new_port"; then
            return 0
        fi

        if ! valid_port "$new_port"; then
            log_err "端口号无效，请输入 1 到 65535 之间的数字"
            pause_continue 1
            continue
        fi

        sshd_write_settings Port "$new_port" || { pause_continue 1; continue; }

        if have_cmd ufw && ufw status 2>/dev/null | grep -q "Status: active"; then
            ufw allow "${new_port}/tcp" >/dev/null 2>&1 || true
        elif have_cmd firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then
            firewall-cmd --permanent --add-port="${new_port}/tcp" >/dev/null 2>&1 || true
            firewall-cmd --reload >/dev/null 2>&1 || true
        elif have_cmd iptables; then
            iptables -C INPUT -p tcp --dport "$new_port" -j ACCEPT >/dev/null 2>&1 || \
                iptables -I INPUT 1 -p tcp --dport "$new_port" -j ACCEPT >/dev/null 2>&1 || true
        fi

        log_ok "SSH 端口已修改为 ${new_port}，请用新端口测试连接后再关闭当前会话！"
        pause_continue 0
        return 0
    done
}

import_authorized_keys_file() {
    local src="$1"
    local added=0 skipped=0 line
    ensure_ssh_dir
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ -z "$line" || "$line" =~ ^# ]]; then
            continue
        fi
        if valid_ssh_pubkey "$line"; then
            if ! grep -Fxq "$line" "$(authorized_keys_path)"; then
                append_authorized_key "$line"
                added=$((added + 1))
            fi
        else
            skipped=$((skipped + 1))
        fi
    done <"$src"
    log_ok "成功导入 ${added} 条公钥"
    if [ "$skipped" -gt 0 ]; then
        log_warn "已跳过 ${skipped} 条格式不正确的内容"
    fi
    printf '%s\n' "$added"
}

tool_ssh_auth_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        local key_stat pwd_stat
        key_stat="$(sshd_get_value PubkeyAuthentication || true)"
        pwd_stat="$(sshd_get_value PasswordAuthentication || true)"
        printf '%sSSH 登录与密钥管理%s\n' "$C_CYAN" "$C_RESET"
        printf '公钥登录: %s%s%s | 密码登录: %s%s%s\n' \
            "$C_YELLOW" "${key_stat:-默认}" "$C_RESET" "$C_YELLOW" "${pwd_stat:-默认}" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 开启密码登录模式 (并可重设密码)\n'
        printf '2. 生成新 Ed25519 密钥对并禁用密码登录\n'
        printf '3. 手动粘贴导入公钥\n'
        printf '4. 从 GitHub 用户名导入公钥\n'
        printf '5. 从 URL 导入公钥\n'
        printf '6. 查看 / 编辑 authorized_keys\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                local target_user
                read_line "输入修改密码的用户名 (默认 root，输入 - 跳过改密): " target_user || continue
                target_user="${target_user:-root}"
                if [ "$target_user" != "-" ]; then
                    if ! valid_username "$target_user"; then
                        log_err "用户名不合法"
                        pause_continue 1
                        continue
                    fi
                    passwd "$target_user" || { pause_continue 1; continue; }
                fi
                enable_password_login || { pause_continue 1; continue; }
                pause_continue 0
                ;;
            2)
                ensure_ssh_dir
                local keyfile="${HOME:-/root}/.ssh/vt_id_ed25519"
                ssh-keygen -t ed25519 -f "$keyfile" -N "" -C "vps-tools" || { pause_continue 1; continue; }
                chmod 600 "$keyfile"
                append_authorized_key "$(cat "${keyfile}.pub")"
                log_warn "请务必复制并保存以下私钥:"
                printf '%s\n' "----------------------------------"
                cat "$keyfile"
                printf '%s\n' "----------------------------------"
                enable_key_only || true
                pause_continue 0
                ;;
            3)
                local pub
                read_line "请粘贴 SSH 公钥 (直接回车返回): " pub || continue
                if [ -z "$pub" ]; then
                    continue
                fi
                if ! valid_ssh_pubkey "$pub"; then
                    log_err "公钥格式不正确"
                    pause_continue 1
                    continue
                fi
                append_authorized_key "$pub"
                if confirm_action "是否同时关闭密码登录，改为仅密钥登录？"; then
                    enable_key_only || true
                fi
                pause_continue 0
                ;;
            4|5)
                local url="" gh_user=""
                if [ "$sub" = "4" ]; then
                    read_line "请输入 GitHub 用户名 (直接回车返回): " gh_user || continue
                    if [ -z "$gh_user" ]; then
                        continue
                    fi
                    if ! valid_github_user "$gh_user"; then
                        log_err "GitHub 用户名不合法"
                        pause_continue 1
                        continue
                    fi
                    url="https://github.com/${gh_user}.keys"
                else
                    read_line "请输入公钥 URL (仅 HTTPS，直接回车返回): " url || continue
                    if [ -z "$url" ]; then
                        continue
                    fi
                    if ! valid_https_url "$url"; then
                        log_err "仅允许 HTTPS URL"
                        pause_continue 1
                        continue
                    fi
                fi
                local tmp_keys added
                tmp_keys="$(vt_mktemp)" || { pause_continue 1; continue; }
                if download_https "$url" "$tmp_keys" 10 && [ -s "$tmp_keys" ]; then
                    added="$(import_authorized_keys_file "$tmp_keys" | tail -n1)"
                    if [ "${added:-0}" -gt 0 ] && confirm_action "是否关闭密码登录，改为仅密钥登录？"; then
                        enable_key_only || true
                    fi
                    pause_continue 0
                else
                    log_err "拉取公钥失败或内容为空"
                    pause_continue 1
                fi
                ;;
            6)
                ensure_ssh_dir
                cat -n "$(authorized_keys_path)"
                if confirm_action "是否使用编辑器修改 authorized_keys？"; then
                    pkg_install nano || true
                    "${EDITOR:-nano}" "$(authorized_keys_path)"
                    chmod 600 "$(authorized_keys_path)"
                fi
                pause_continue 0
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

write_dns_servers() {
    local -a servers=("$@")
    if using_systemd_resolved; then
        mkdir -p /etc/systemd/resolved.conf.d
        {
            printf '[Resolve]\n'
            printf 'DNS=%s\n' "${servers[*]}"
        } >/etc/systemd/resolved.conf.d/vps-tools.conf
        systemctl restart systemd-resolved
        log_ok "已通过 systemd-resolved 更新 DNS"
        return 0
    fi
    chattr -i /etc/resolv.conf 2>/dev/null || true
    backup_file /etc/resolv.conf
    {
        local s
        for s in "${servers[@]}"; do
            printf 'nameserver %s\n' "$s"
        done
    } >/etc/resolv.conf
}

tool_dns_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s优化 DNS 地址%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '当前 /etc/resolv.conf:\n'
        cat /etc/resolv.conf 2>/dev/null || true
        if using_systemd_resolved; then
            log_warn "检测到 systemd-resolved，将写入 resolved drop-in 而不是直接覆盖 resolv.conf"
        fi
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 海外优选 DNS (1.1.1.1 / 8.8.8.8)\n'
        printf '2. 国内优选 DNS (223.5.5.5 / 119.29.29.29)\n'
        printf '3. 手动编辑 DNS 配置\n'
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
                write_dns_servers 1.1.1.1 8.8.8.8 2606:4700:4700::1111 2001:4860:4860::8888 || rc=$?
                if [ "$rc" -eq 0 ]; then
                    log_ok "已设置为海外 DNS"
                fi
                pause_continue "$rc"
                ;;
            2)
                write_dns_servers 223.5.5.5 119.29.29.29 2400:3200::1 || rc=$?
                if [ "$rc" -eq 0 ]; then
                    log_ok "已设置为国内 DNS"
                fi
                pause_continue "$rc"
                ;;
            3)
                pkg_install nano || true
                if using_systemd_resolved; then
                    mkdir -p /etc/systemd/resolved.conf.d
                    "${EDITOR:-nano}" /etc/systemd/resolved.conf.d/vps-tools.conf
                    systemctl restart systemd-resolved || rc=$?
                else
                    chattr -i /etc/resolv.conf 2>/dev/null || true
                    "${EDITOR:-nano}" /etc/resolv.conf || rc=$?
                fi
                pause_continue "$rc"
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

tool_ipv46_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        local mode="IPv6 优先 (系统默认)"
        if grep -Eq '^[[:space:]]*precedence[[:space:]]+::ffff:0:0/96[[:space:]]+100[[:space:]]*$' /etc/gai.conf 2>/dev/null; then
            mode="IPv4 优先"
        fi
        printf '%sIPv4 / IPv6 优先级设置%s\n' "$C_CYAN" "$C_RESET"
        printf '当前策略: %s%s%s\n' "$C_YELLOW" "$mode" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 设置 IPv4 优先\n'
        printf '2. 设置 IPv6 优先\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                touch /etc/gai.conf
                backup_file /etc/gai.conf
                sed -i '/::ffff:0:0\/96/d' /etc/gai.conf
                printf 'precedence ::ffff:0:0/96  100\n' >>/etc/gai.conf
                log_ok "已切换为 IPv4 优先"
                pause_continue 0
                ;;
            2)
                if [ -f /etc/gai.conf ]; then
                    backup_file /etc/gai.conf
                fi
                sed -i '/::ffff:0:0\/96/d' /etc/gai.conf 2>/dev/null || true
                log_ok "已切换为 IPv6 优先"
                pause_continue 0
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

set_swap_size() {
    local mb="$1"
    if ! valid_swap_mb "$mb"; then
        log_err "请输入 64 到 1048576 之间的整数 (单位 MB)"
        return 1
    fi
    local avail_kb
    avail_kb="$(root_free_kb)"
    if is_uint "$avail_kb" && [ "$avail_kb" -lt $((mb * 1024 + 65536)) ]; then
        log_err "根分区剩余空间不足，无法创建 ${mb}M swap"
        return 1
    fi
    swapoff /swapfile 2>/dev/null || true
    rm -f /swapfile
    if ! fallocate -l "${mb}M" /swapfile 2>/dev/null; then
        dd if=/dev/zero of=/swapfile bs=1M count="$mb" status=none
    fi
    chmod 600 /swapfile
    if mkswap /swapfile && swapon /swapfile; then
        backup_file /etc/fstab
        sed -i '\#^/swapfile[[:space:]]#d' /etc/fstab
        printf '/swapfile swap swap defaults 0 0\n' >>/etc/fstab
        log_ok "虚拟内存已设置为 ${mb}M"
    else
        swapoff /swapfile 2>/dev/null || true
        rm -f /swapfile
        sed -i '\#^/swapfile[[:space:]]#d' /etc/fstab 2>/dev/null || true
        log_err "启用 Swap 失败（LXC 容器或受限虚拟化环境可能不支持 swapon）"
        return 1
    fi
}

tool_swap_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        local swap_info
        if have_cmd free; then
            swap_info="$(free -m | awk 'NR==3{printf "%sM / %sM (%.1f%%)", $3, $2, ($2>0?$3*100/$2:0)}')"
        else
            swap_info="未知"
        fi
        printf '%s虚拟内存 (Swap) 管理%s\n' "$C_CYAN" "$C_RESET"
        printf '当前 Swap: %s%s%s\n' "$C_YELLOW" "$swap_info" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 分配 1024M (1G)    2. 分配 2048M (2G)\n'
        printf '3. 分配 4096M (4G)    4. 自定义大小 (MB)\n'
        printf '5. 关闭并删除 /swapfile\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub custom_mb rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1) set_swap_size 1024 || rc=$?; pause_continue "$rc" ;;
            2) set_swap_size 2048 || rc=$?; pause_continue "$rc" ;;
            3) set_swap_size 4096 || rc=$?; pause_continue "$rc" ;;
            4)
                read_line "请输入 Swap 大小 (MB，直接回车返回): " custom_mb || continue
                if [ -z "$custom_mb" ]; then
                    continue
                fi
                set_swap_size "$custom_mb" || rc=$?
                pause_continue "$rc"
                ;;
            5)
                swapoff /swapfile 2>/dev/null || true
                rm -f /swapfile
                backup_file /etc/fstab
                sed -i '\#^/swapfile[[:space:]]#d' /etc/fstab
                log_ok "已删除 /swapfile"
                pause_continue 0
                ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

apply_tz() {
    local tz="$1"
    if ! valid_timezone "$tz"; then
        log_err "无效时区: $tz"
        return 1
    fi
    if have_cmd timedatectl && is_systemd; then
        timedatectl set-timezone "$tz"
    else
        pkg_install tzdata || true
        ln -sfn "/usr/share/zoneinfo/${tz}" /etc/localtime
        printf '%s\n' "$tz" >/etc/timezone 2>/dev/null || true
    fi
    log_ok "时区已切换为 ${tz}"
}

tool_timezone_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s系统时区调整%s\n' "$C_CYAN" "$C_RESET"
        printf '当前时区: %s%s%s | 时间: %s%s%s\n' \
            "$C_YELLOW" "$(current_timezone)" "$C_RESET" "$C_YELLOW" "$(date '+%Y-%m-%d %H:%M:%S')" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 上海 (Asia/Shanghai)       2. 香港 (Asia/Hong_Kong)\n'
        printf '3. 东京 (Asia/Tokyo)          4. 新加坡 (Asia/Singapore)\n'
        printf '5. 伦敦 (Europe/London)       6. 法兰克福 (Europe/Berlin)\n'
        printf '7. 美西 (America/Los_Angeles) 8. 美东 (America/New_York)\n'
        printf '9. UTC  (标准时间)\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1) apply_tz Asia/Shanghai || rc=$?; pause_continue "$rc" ;;
            2) apply_tz Asia/Hong_Kong || rc=$?; pause_continue "$rc" ;;
            3) apply_tz Asia/Tokyo || rc=$?; pause_continue "$rc" ;;
            4) apply_tz Asia/Singapore || rc=$?; pause_continue "$rc" ;;
            5) apply_tz Europe/London || rc=$?; pause_continue "$rc" ;;
            6) apply_tz Europe/Berlin || rc=$?; pause_continue "$rc" ;;
            7) apply_tz America/Los_Angeles || rc=$?; pause_continue "$rc" ;;
            8) apply_tz America/New_York || rc=$?; pause_continue "$rc" ;;
            9) apply_tz UTC || rc=$?; pause_continue "$rc" ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

firewall_ensure_iptables() {
    if have_cmd iptables; then
        return 0
    fi
    log_warn "当前系统未安装 iptables。"
    confirm_action "是否现在安装 iptables？" || return 130
    pkg_install iptables
}

tool_firewall_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s防火墙管理 (iptables)%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        if have_cmd iptables; then
            iptables -L INPUT -n --line-numbers 2>/dev/null | head -n 20 || true
        else
            printf 'iptables 未安装。打开本菜单不会自动安装；执行规则变更前会询问是否安装。\n'
        fi
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 开放指定端口 (TCP+UDP)     2. 关闭指定端口 (TCP+UDP)\n'
        printf '3. 放行指定 IP / 网段         4. 封禁指定 IP / 网段\n'
        printf '5. 删除指定规则行号           6. 开放所有端口 (清空 INPUT/FORWARD/OUTPUT 规则)\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub val rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1|2)
                read_line "请输入端口号 (回车返回): " val || continue
                if [ -z "$val" ]; then
                    continue
                fi
                if ! valid_port "$val"; then
                    log_err "端口号无效"
                    pause_continue 1
                    continue
                fi
                firewall_ensure_iptables || { pause_continue $?; continue; }
                if [ "$sub" = "1" ]; then
                    iptables -I INPUT 1 -p tcp --dport "$val" -j ACCEPT
                    iptables -I INPUT 1 -p udp --dport "$val" -j ACCEPT
                    log_ok "已开放端口 ${val}"
                else
                    iptables -I INPUT 1 -p tcp --dport "$val" -j DROP
                    iptables -I INPUT 1 -p udp --dport "$val" -j DROP
                    log_ok "已屏蔽端口 ${val}"
                fi
                pause_continue 0
                ;;
            3|4)
                read_line "请输入 IP/CIDR (回车返回): " val || continue
                if [ -z "$val" ]; then
                    continue
                fi
                if ! valid_cidr "$val"; then
                    log_err "IP/CIDR 无效"
                    pause_continue 1
                    continue
                fi
                firewall_ensure_iptables || { pause_continue $?; continue; }
                if [ "$sub" = "3" ]; then
                    iptables -I INPUT 1 -s "$val" -j ACCEPT
                    log_ok "已放行 ${val}"
                else
                    iptables -I INPUT 1 -s "$val" -j DROP
                    log_ok "已封禁 ${val}"
                fi
                pause_continue 0
                ;;
            5)
                read_line "请输入要删除的 INPUT 规则行号 (回车返回): " val || continue
                if [ -z "$val" ]; then
                    continue
                fi
                if ! is_uint "$val" || [ "$val" -lt 1 ]; then
                    log_err "行号无效"
                    pause_continue 1
                    continue
                fi
                firewall_ensure_iptables || { pause_continue $?; continue; }
                iptables -D INPUT "$val" || rc=$?
                pause_continue "$rc"
                ;;
            6)
                log_warn "该操作会清空 filter 表规则，可能影响 Docker / 现有防火墙策略。"
                if confirm_action "确定清空 iptables 规则并放行全部端口吗？"; then
                    firewall_ensure_iptables || { pause_continue $?; continue; }
                    iptables -P INPUT ACCEPT
                    iptables -P FORWARD ACCEPT
                    iptables -P OUTPUT ACCEPT
                    iptables -F
                    log_ok "已放行全部端口"
                    pause_continue 0
                fi
                ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

crontab_replace() {
    local tmp
    tmp="$(vt_mktemp)" || return 1
    cat >"$tmp"
    if [ ! -s "$tmp" ]; then
        crontab -r 2>/dev/null || true
        return 0
    fi
    crontab "$tmp"
}

tool_cron_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s定时任务管理 (crontab)%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        crontab -l 2>/dev/null || printf '(当前无定时任务)\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 添加定时任务     2. 按关键字删除任务     3. 编辑 crontab\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub cmd expr kw rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                read_line "请输入执行命令 (回车返回): " cmd || continue
                if [ -z "$cmd" ]; then
                    continue
                fi
                read_line "请输入 Cron 表达式 (如 '0 3 * * *'，回车返回): " expr || continue
                if [ -z "$expr" ]; then
                    continue
                fi
                if ! valid_cron_expr "$expr"; then
                    log_err "Cron 表达式无效"
                    pause_continue 1
                    continue
                fi
                { crontab -l 2>/dev/null || true; printf '%s %s\n' "$expr" "$cmd"; } | crontab_replace || rc=$?
                pause_continue "$rc"
                ;;
            2)
                read_line "请输入要删除任务的关键字 (回车返回): " kw || continue
                if [ -z "$kw" ]; then
                    continue
                fi
                crontab -l 2>/dev/null | grep -vF -- "$kw" | crontab_replace || rc=$?
                pause_continue "$rc"
                ;;
            3)
                crontab -e || rc=$?
                pause_continue "$rc"
                ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

tool_hosts_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s本机 Hosts 解析管理 (/etc/hosts)%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        cat -n /etc/hosts 2>/dev/null || true
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 添加解析记录        2. 按关键字删除记录\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub entry kw ip host rc=0
        local -a parts=()
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                read_line "请输入解析记录 (格式: IP 域名，回车返回): " entry || continue
                if [ -z "$entry" ]; then
                    continue
                fi
                split_words "$entry" parts
                if [ "${#parts[@]}" -lt 2 ]; then
                    log_err "格式应为: IP 域名"
                    pause_continue 1
                    continue
                fi
                ip="${parts[0]}"
                host="${parts[1]}"
                if ! valid_cidr "$ip" || ! valid_hostname "$host"; then
                    log_err "IP 或域名不合法"
                    pause_continue 1
                    continue
                fi
                backup_file /etc/hosts
                printf '%s %s\n' "$ip" "$host" >>/etc/hosts
                pause_continue 0
                ;;
            2)
                read_line "请输入要删除的关键字 (回车返回): " kw || continue
                if [ -z "$kw" ]; then
                    continue
                fi
                backup_file /etc/hosts
                local hosts_tmp
                hosts_tmp="$(vt_mktemp)" || { pause_continue 1; continue; }
                grep -vF -- "$kw" /etc/hosts >"$hosts_tmp" || true
                cat "$hosts_tmp" >/etc/hosts
                pause_continue 0
                ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

tool_fail2ban_menu() {
    require_root || return 1
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%sSSH 防暴力破解 (Fail2ban)%s [' "$C_CYAN" "$C_RESET"
        if have_cmd fail2ban-client; then
            printf '%s已安装%s]\n' "$C_GREEN" "$C_RESET"
        else
            printf '%s未安装%s]\n' "$C_GRAY" "$C_RESET"
        fi
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        fail2ban-client status sshd 2>/dev/null || true
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 安装并启用 Fail2ban (默认5次失败封禁1小时)\n'
        printf '2. 解封指定 IP\n'
        printf '3. 卸载 Fail2ban\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub ip rc=0
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                pkg_install fail2ban || { pause_continue 1; continue; }
                mkdir -p /etc/fail2ban
                if [ -f /etc/fail2ban/jail.local ]; then
                    backup_file /etc/fail2ban/jail.local
                fi
                cat >/etc/fail2ban/jail.local <<'EOF'
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 5

[sshd]
enabled = true
EOF
                svc_ctl enable fail2ban || true
                svc_ctl restart fail2ban || rc=$?
                pause_continue "$rc"
                ;;
            2)
                read_line "请输入要解封的 IP (回车返回): " ip || continue
                if [ -z "$ip" ]; then
                    continue
                fi
                if ! valid_ipv4 "$ip" && ! valid_ipv6 "$ip"; then
                    log_err "IP 地址无效"
                    pause_continue 1
                    continue
                fi
                fail2ban-client set sshd unbanip "$ip" || rc=$?
                pause_continue "$rc"
                ;;
            3)
                if confirm_action "确定卸载 Fail2ban 吗？"; then
                    svc_ctl stop fail2ban 2>/dev/null || true
                    pkg_remove fail2ban || rc=$?
                    pause_continue "$rc"
                fi
                ;;
            *) log_err "无效输入!"; pause_continue 1 ;;
        esac
    done
}

rand_charset() {
    local charset="$1"
    local len="$2"
    local entropy="" chunk
    while [ "${#entropy}" -lt "$len" ]; do
        chunk="$(dd if=/dev/urandom bs=256 count=1 2>/dev/null | LC_ALL=C tr -dc "$charset" || true)"
        entropy+="$chunk"
    done
    printf '%s' "${entropy:0:len}"
}

tool_random_generator() {
    safe_clear
    printf '%s随机信息生成器%s\n' "$C_CYAN" "$C_RESET"
    printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
    printf '%s随机用户名:%s\n' "$C_YELLOW" "$C_RESET"
    for _ in 1 2 3; do
        printf '  user_%s\n' "$(rand_charset 'a-z0-9' 6)"
    done
    printf '\n%s随机 UUID:%s\n' "$C_YELLOW" "$C_RESET"
    for _ in 1 2 3; do
        if [ -r /proc/sys/kernel/random/uuid ]; then
            printf '  %s\n' "$(cat /proc/sys/kernel/random/uuid)"
        elif have_cmd uuidgen; then
            printf '  %s\n' "$(uuidgen | tr '[:upper:]' '[:lower:]')"
        else
            printf '  %s\n' "$(rand_charset 'a-f0-9' 32)"
        fi
    done
    printf '\n%s16位强密码:%s\n' "$C_YELLOW" "$C_RESET"
    for _ in 1 2 3; do
        printf '  %s\n' "$(rand_charset 'A-Za-z0-9_@#' 16)"
    done
    printf '\n%s32位强密码:%s\n' "$C_YELLOW" "$C_RESET"
    for _ in 1 2 3; do
        printf '  %s\n' "$(rand_charset 'A-Za-z0-9_@#' 32)"
    done
    printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
}

change_hostname() {
    local new_hn="$1"
    if ! valid_hostname "$new_hn"; then
        log_err "主机名不合法"
        return 1
    fi
    if have_cmd hostnamectl && is_systemd; then
        hostnamectl set-hostname "$new_hn"
    else
        printf '%s\n' "$new_hn" >/etc/hostname
        hostname "$new_hn"
    fi
    log_ok "主机名已修改为: ${new_hn}"
}

show_shell_history() {
    local hf
    for hf in "${HOME:-}/.bash_history" "${HOME:-}/.zsh_history" "${HOME:-}/.ash_history"; do
        if [ -f "$hf" ]; then
            tail -n 100 "$hf" | cat -n
            return 0
        fi
    done
    log_warn "未找到命令历史文件"
}

uninstall_self() {
    local key
    rm -f "$INSTALL_BIN" /usr/local/bin/vps-tools
    if [ -f /usr/local/share/vps-tools/shortcuts ]; then
        while IFS= read -r key; do
            if [ -n "$key" ]; then
                rm -f "/usr/local/bin/${key}"
            fi
        done </usr/local/share/vps-tools/shortcuts
    fi
    rm -rf /usr/local/lib/vps-tools /usr/local/share/vps-tools
    if crontab -l >/dev/null 2>&1; then
        crontab -l 2>/dev/null | grep -v "vps-tools" | crontab_replace || true
    fi
    log_ok "卸载完成，感谢使用！"
}

sys_tools_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s系统工具%s\n' "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '%s1.  %s设置脚本快捷命令         %s2.  %s修改登录密码\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s3.  %s修改 SSH 连接端口        %s4.  %sSSH 登录与密钥管理\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s5.  %s优化 DNS 地址            %s6.  %s切换 IPv4/IPv6 优先级\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s7.  %s查看端口占用状态         %s8.  %s修改虚拟内存 (Swap)\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s9.  %s系统时区调整             %s10. %s防火墙管理 (iptables)\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s11. %s修改主机名               %s12. %s定时任务管理 (crontab)\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s13. %s本机 Hosts 解析管理      %s14. %sSSH 防御 (Fail2ban)\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s15. %s随机密码/UUID 生成器     %s16. %s查看命令行历史记录\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s17. %s重启服务器               %s18. %s卸载本脚本\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint "返回主菜单"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local choice rc=0
        read_line "请输入你的选择: " choice || return 0
        if menu_return "$choice"; then
            return 0
        fi

        case "$choice" in
            1) tool_shortcut_menu || true ;;
            2)
                require_root || continue
                safe_clear
                passwd || rc=$?
                pause_continue "$rc"
                ;;
            3) tool_ssh_port_menu || true ;;
            4) tool_ssh_auth_menu || true ;;
            5) tool_dns_menu || true ;;
            6) tool_ipv46_menu || true ;;
            7)
                safe_clear
                if have_cmd ss; then
                    ss -tulnape || rc=$?
                else
                    log_err "未找到 ss 命令"
                    rc=1
                fi
                pause_continue "$rc"
                ;;
            8) tool_swap_menu || true ;;
            9) tool_timezone_menu || true ;;
            10) tool_firewall_menu || true ;;
            11)
                require_root || continue
                safe_clear
                local cur_hn new_hn
                cur_hn="$(uname -n)"
                printf '当前主机名: %s%s%s\n' "$C_YELLOW" "$cur_hn" "$C_RESET"
                read_line "请输入新的主机名 (直接回车返回): " new_hn || continue
                if [ -z "$new_hn" ]; then
                    continue
                fi
                change_hostname "$new_hn" || rc=$?
                pause_continue "$rc"
                ;;
            12) tool_cron_menu || true ;;
            13) tool_hosts_menu || true ;;
            14) tool_fail2ban_menu || true ;;
            15) tool_random_generator || true; pause_continue 0 ;;
            16)
                safe_clear
                show_shell_history
                pause_continue 0
                ;;
            17)
                require_root || continue
                if confirm_action "确定立即重启服务器吗？"; then
                    reboot
                fi
                ;;
            18)
                require_root || continue
                if confirm_action "确定卸载 vps-tools 脚本及快捷命令吗？"; then
                    uninstall_self
                    exit 0
                fi
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}
