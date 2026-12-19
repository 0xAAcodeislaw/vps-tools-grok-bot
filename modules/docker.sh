#!/usr/bin/env bash
# Docker install and resource management.

docker_require() {
    if ! have_cmd docker; then
        log_err "Docker 未安装"
        return 1
    fi
    if ! docker info >/dev/null 2>&1; then
        log_err "Docker 守护进程未运行或当前用户无权访问"
        return 1
    fi
}

docker_status_banner() {
    if ! have_cmd docker; then
        printf '%sDocker 尚未安装%s\n' "$C_YELLOW" "$C_RESET"
        return 1
    fi
    if ! docker info >/dev/null 2>&1; then
        printf '%sDocker 未运行%s\n' "$C_YELLOW" "$C_RESET"
        return 1
    fi
    return 0
}

docker_json_merge() {
    local cfg="/etc/docker/daemon.json"
    local filter="$1"
    mkdir -p /etc/docker
    [ -f "$cfg" ] || printf '{}\n' >"$cfg"
    pkg_install jq || return 1
    local updated
    updated="$(jq "$filter" "$cfg")" || return 1
    printf '%s\n' "$updated" >"$cfg"
}

docker_configure_mirrors() {
    require_root || return 1
    docker_json_merge '. + {"registry-mirrors": [
        "https://docker.1ms.run",
        "https://docker.m.daocloud.io",
        "https://hub.rat.dev",
        "https://dockerproxy.net",
        "https://hub.1panel.dev"
      ]}' || return 1
    svc_ctl restart docker >/dev/null 2>&1 || true
    log_ok "Docker 镜像加速源已配置并重启服务"
}

docker_install_env() {
    require_root || return 1
    log_info "正在安装 / 更新 Docker 环境..."
    local country=""
    if have_cmd curl; then
        country="$(curl -fsS --max-time 3 https://ipinfo.io/country 2>/dev/null || true)"
    fi

    if have_cmd apt-get || have_cmd dnf || have_cmd yum; then
        pkg_install curl ca-certificates || return 1
        local installer
        installer="$(vt_mktemp)" || return 1
        if ! download_https "https://get.docker.com" "$installer" 60; then
            log_err "下载 Docker 安装脚本失败"
            return 1
        fi
        if [ "$country" = "CN" ]; then
            sh "$installer" --mirror Aliyun || return 1
        else
            sh "$installer" || return 1
        fi
    else
        pkg_install docker docker-compose || return 1
    fi

    svc_ctl enable docker >/dev/null 2>&1 || true
    svc_ctl start docker >/dev/null 2>&1 || true
    if [ "$country" = "CN" ] && [ ! -f /etc/docker/daemon.json ]; then
        docker_configure_mirrors
    fi
    docker -v
}

docker_run_custom() {
    local cmdline="$1"
    if contains_shell_meta "$cmdline"; then
        log_err "命令包含不安全的 shell 元字符，已拒绝执行"
        return 1
    fi
    local -a args=()
    split_words "$cmdline" args
    if [ "${#args[@]}" -lt 2 ] || [ "${args[0]}" != "docker" ] || [ "${args[1]}" != "run" ]; then
        log_err "请输入以 docker run 开头的命令"
        return 1
    fi
    "${args[@]}"
}

docker_collect_ids() {
    local mode="$1"
    local -n _ids="$2"
    _ids=()
    case "$mode" in
        all) mapfile -t _ids < <(docker ps -aq 2>/dev/null || true) ;;
        running) mapfile -t _ids < <(docker ps -q 2>/dev/null || true) ;;
    esac
    if [ "${#_ids[@]}" -eq 1 ] && [ -z "${_ids[0]}" ]; then
        _ids=()
    fi
}

docker_ps_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%sDocker 容器管理%s\n' "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        if docker_status_banner; then
            docker ps -a --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || printf 'Docker 未运行\n'
        fi
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 创建新容器 (输入 docker run 命令)\n'
        printf '2. 启动指定容器             6. 启动所有容器\n'
        printf '3. 停止指定容器             7. 停止所有容器\n'
        printf '4. 删除指定容器             8. 删除所有容器\n'
        printf '5. 重启指定容器             9. 重启所有容器\n'
        printf '11. 进入容器终端            12. 查看容器日志\n'
        printf '13. 查看容器网络IP          14. 查看容器资源占用\n'
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub target rc=0
        local -a names=() ids=()
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                read_line "请输入完整 docker run 命令 (直接回车返回): " target || continue
                if [ -z "$target" ]; then
                    continue
                fi
                docker_run_custom "$target" || rc=$?
                pause_continue "$rc"
                ;;
            2|3|4|5)
                read_line "请输入容器名/ID (空格分隔，回车返回): " target || continue
                if [ -z "$target" ]; then
                    continue
                fi
                split_words "$target" names
                local n
                for n in "${names[@]}"; do
                    valid_docker_name "$n" || { log_err "非法容器名: $n"; rc=1; break; }
                done
                if [ "$rc" -ne 0 ]; then
                    pause_continue 1
                    continue
                fi
                case "$sub" in
                    2) docker start "${names[@]}" || rc=$? ;;
                    3) docker stop "${names[@]}" || rc=$? ;;
                    4) docker rm -f "${names[@]}" || rc=$? ;;
                    5) docker restart "${names[@]}" || rc=$? ;;
                esac
                pause_continue "$rc"
                ;;
            6)
                docker_collect_ids all ids
                if [ "${#ids[@]}" -eq 0 ]; then
                    log_warn "没有可启动的容器"
                    pause_continue 0
                else
                    docker start "${ids[@]}" || rc=$?
                    pause_continue "$rc"
                fi
                ;;
            7)
                docker_collect_ids running ids
                if [ "${#ids[@]}" -eq 0 ]; then
                    log_warn "没有正在运行的容器"
                    pause_continue 0
                else
                    docker stop "${ids[@]}" || rc=$?
                    pause_continue "$rc"
                fi
                ;;
            8)
                if confirm_action "确定强制删除所有容器吗？"; then
                    docker_collect_ids all ids
                    if [ "${#ids[@]}" -eq 0 ]; then
                        log_warn "没有可删除的容器"
                        pause_continue 0
                    else
                        docker rm -f "${ids[@]}" || rc=$?
                        pause_continue "$rc"
                    fi
                fi
                ;;
            9)
                docker_collect_ids running ids
                if [ "${#ids[@]}" -eq 0 ]; then
                    log_warn "没有正在运行的容器"
                    pause_continue 0
                else
                    docker restart "${ids[@]}" || rc=$?
                    pause_continue "$rc"
                fi
                ;;
            11)
                read_line "请输入容器名/ID (回车返回): " target || continue
                if [ -z "$target" ]; then
                    continue
                fi
                valid_docker_name "$target" || { log_err "非法容器名"; pause_continue 1; continue; }
                docker exec -it "$target" /bin/bash 2>/dev/null || docker exec -it "$target" /bin/sh || rc=$?
                pause_continue "$rc"
                ;;
            12)
                read_line "请输入容器名/ID (回车返回): " target || continue
                if [ -z "$target" ]; then
                    continue
                fi
                valid_docker_name "$target" || { log_err "非法容器名"; pause_continue 1; continue; }
                docker logs --tail 200 "$target" || rc=$?
                pause_continue "$rc"
                ;;
            13)
                printf '%-24s %-22s %-18s\n' "容器名称" "网络名称" "IP地址"
                docker_collect_ids running ids
                local cid
                for cid in "${ids[@]+"${ids[@]}"}"; do
                    docker inspect --format '{{.Name}}{{range $n,$c := .NetworkSettings.Networks}} {{$n}} {{$c.IPAddress}}{{end}}' "$cid" | \
                    awk '{name=$1; sub(/^\//,"",name); for(i=2;i<=NF;i+=2) printf "%-24s %-22s %-18s\n", name, $i, $(i+1)}'
                done
                pause_continue 0
                ;;
            14)
                docker stats --no-stream || rc=$?
                pause_continue "$rc"
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

docker_image_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%sDocker 镜像管理%s\n' "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        if docker_status_banner; then
            docker image ls 2>/dev/null || true
        fi
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 拉取 / 更新指定镜像      3. 清理悬空镜像 (dangling)\n'
        printf '2. 删除指定镜像             4. 删除所有未使用镜像\n'
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub imgs name rc=0
        local -a names=()
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                read_line "请输入镜像名 (空格分隔，回车返回): " imgs || continue
                if [ -z "$imgs" ]; then
                    continue
                fi
                split_words "$imgs" names
                for name in "${names[@]}"; do
                    valid_image_ref "$name" || { log_err "非法镜像名: $name"; rc=1; continue; }
                    docker pull "$name" || rc=$?
                done
                pause_continue "$rc"
                ;;
            2)
                read_line "请输入要删除的镜像名/ID (空格分隔，回车返回): " imgs || continue
                if [ -z "$imgs" ]; then
                    continue
                fi
                split_words "$imgs" names
                for name in "${names[@]}"; do
                    valid_image_ref "$name" || { log_err "非法镜像名: $name"; rc=1; }
                done
                if [ "$rc" -eq 0 ]; then
                    docker rmi -f "${names[@]}" || rc=$?
                fi
                pause_continue "$rc"
                ;;
            3)
                docker image prune -f || rc=$?
                pause_continue "$rc"
                ;;
            4)
                if confirm_action "确定删除所有未被容器使用的镜像吗？"; then
                    docker image prune -af || rc=$?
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

docker_network_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%sDocker 网络管理%s\n' "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        if docker_status_banner; then
            docker network ls 2>/dev/null || true
        fi
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 创建网络    2. 容器加入网络    3. 容器退出网络    4. 删除网络\n'
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub net containers c rc=0
        local -a names=()
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                read_line "请输入新网络名称 (回车返回): " net || continue
                if [ -z "$net" ]; then
                    continue
                fi
                valid_docker_name "$net" || { log_err "非法网络名"; pause_continue 1; continue; }
                docker network create "$net" || rc=$?
                pause_continue "$rc"
                ;;
            2|3)
                read_line "请输入网络名称 (回车返回): " net || continue
                if [ -z "$net" ]; then
                    continue
                fi
                valid_docker_name "$net" || { log_err "非法网络名"; pause_continue 1; continue; }
                read_line "请输入容器名 (空格分隔): " containers || continue
                split_words "$containers" names
                for c in "${names[@]+"${names[@]}"}"; do
                    valid_docker_name "$c" || { log_err "非法容器名: $c"; rc=1; continue; }
                    if [ "$sub" = "2" ]; then
                        docker network connect "$net" "$c" || rc=$?
                    else
                        docker network disconnect "$net" "$c" || rc=$?
                    fi
                done
                pause_continue "$rc"
                ;;
            4)
                read_line "请输入要删除的网络名称 (回车返回): " net || continue
                if [ -z "$net" ]; then
                    continue
                fi
                valid_docker_name "$net" || { log_err "非法网络名"; pause_continue 1; continue; }
                docker network rm "$net" || rc=$?
                pause_continue "$rc"
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}

docker_volume_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%sDocker 卷管理%s\n' "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        if docker_status_banner; then
            docker volume ls 2>/dev/null || true
        fi
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1. 创建新卷        2. 删除指定卷        3. 清理所有未使用卷\n'
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local sub vol rc=0
        local -a names=()
        read_line "请输入你的选择: " sub || return 0
        if menu_return "$sub"; then
            return 0
        fi

        case "$sub" in
            1)
                read_line "请输入新卷名称 (回车返回): " vol || continue
                if [ -z "$vol" ]; then
                    continue
                fi
                valid_docker_name "$vol" || { log_err "非法卷名"; pause_continue 1; continue; }
                docker volume create "$vol" || rc=$?
                pause_continue "$rc"
                ;;
            2)
                read_line "请输入要删除的卷名 (空格分隔，回车返回): " vol || continue
                if [ -z "$vol" ]; then
                    continue
                fi
                split_words "$vol" names
                local n
                for n in "${names[@]}"; do
                    valid_docker_name "$n" || { log_err "非法卷名: $n"; rc=1; }
                done
                if [ "$rc" -eq 0 ]; then
                    docker volume rm "${names[@]}" || rc=$?
                fi
                pause_continue "$rc"
                ;;
            3)
                if confirm_action "确定清理所有未使用的卷吗？"; then
                    docker volume prune -f || rc=$?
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

docker_ipv6_toggle() {
    local mode="$1"
    require_root || return 1
    if [ "$mode" = "on" ]; then
        docker_json_merge '. + {ipv6: true, "fixed-cidr-v6": "fd00:dead:beef::/64"}' || return 1
        svc_ctl restart docker || return 1
        log_ok "Docker IPv6 已开启"
    else
        docker_json_merge 'del(.["fixed-cidr-v6"]) | .ipv6 = false' || return 1
        svc_ctl restart docker || return 1
        log_ok "Docker IPv6 已关闭"
    fi
}

docker_uninstall() {
    require_root || return 1
    confirm_action "危险操作：确定彻底卸载 Docker 环境吗？" || return 130
    local -a ids=() images=()
    docker_collect_ids all ids
    if [ "${#ids[@]}" -gt 0 ]; then
        docker rm -f "${ids[@]}" || true
    fi
    mapfile -t images < <(docker images -q 2>/dev/null || true)
    if [ "${#images[@]}" -gt 0 ] && [ -n "${images[0]:-}" ]; then
        docker rmi -f "${images[@]}" || true
    fi
    pkg_remove docker docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-compose || true
    rm -f /etc/docker/daemon.json
    hash -r
    log_ok "Docker 环境已卸载（数据目录 /var/lib/docker 默认保留，如需删除请手动处理）"
}

docker_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%sDocker 管理%s\n' "$C_CYAN" "$C_RESET"
        if have_cmd docker; then
            local c_cnt i_cnt n_cnt v_cnt
            c_cnt="$(docker ps -a -q 2>/dev/null | awk 'NF{c++} END{print c+0}')"
            i_cnt="$(docker images -q 2>/dev/null | awk 'NF{c++} END{print c+0}')"
            n_cnt="$(docker network ls -q 2>/dev/null | awk 'NF{c++} END{print c+0}')"
            v_cnt="$(docker volume ls -q 2>/dev/null | awk 'NF{c++} END{print c+0}')"
            printf '%sDocker 已安装%s | 容器: %s%s%s  镜像: %s%s%s  网络: %s%s%s  卷: %s%s%s\n' \
                "$C_GREEN" "$C_RESET" "$C_GREEN" "$c_cnt" "$C_RESET" "$C_GREEN" "$i_cnt" "$C_RESET" \
                "$C_GREEN" "$n_cnt" "$C_RESET" "$C_GREEN" "$v_cnt" "$C_RESET"
        else
            printf '%sDocker 尚未安装%s\n' "$C_YELLOW" "$C_RESET"
        fi
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '1.  安装 / 更新 Docker 环境 %s★%s\n' "$C_YELLOW" "$C_RESET"
        printf '2.  查看 Docker 全局状态\n'
        printf '3.  Docker 容器管理 %s★%s\n' "$C_YELLOW" "$C_RESET"
        printf '4.  Docker 镜像管理\n'
        printf '5.  Docker 网络管理\n'
        printf '6.  Docker 卷管理\n'
        printf '7.  清理无用的容器/镜像/网络/卷\n'
        printf '8.  写入国内 Docker 镜像加速源\n'
        printf '9.  编辑 daemon.json 配置文件\n'
        printf '10. 开启 Docker IPv6 访问\n'
        printf '11. 关闭 Docker IPv6 访问\n'
        printf '12. 卸载 Docker 环境\n'
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint "返回主菜单"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local choice rc=0
        read_line "请输入你的选择: " choice || return 0
        if menu_return "$choice"; then
            return 0
        fi

        case "$choice" in
            1) safe_clear; docker_install_env || rc=$?; pause_continue "$rc" ;;
            2)
                safe_clear
                if ! have_cmd docker; then
                    printf 'Docker 未安装\n'
                    pause_continue 1
                    continue
                fi
                docker -v 2>/dev/null || true
                docker compose version 2>/dev/null || docker-compose version 2>/dev/null || true
                printf '\n--- 镜像 ---\n'; docker image ls || true
                printf '\n--- 容器 ---\n'; docker ps -a || true
                printf '\n--- 卷 ---\n'; docker volume ls || true
                printf '\n--- 网络 ---\n'; docker network ls || true
                pause_continue 0
                ;;
            3) docker_ps_menu || true ;;
            4) docker_image_menu || true ;;
            5) docker_network_menu || true ;;
            6) docker_volume_menu || true ;;
            7)
                if confirm_action "确定清理所有未使用的镜像、容器、网络和卷吗？"; then
                    docker system prune -af --volumes || rc=$?
                    pause_continue "$rc"
                fi
                ;;
            8) docker_configure_mirrors || rc=$?; pause_continue "$rc" ;;
            9)
                require_root || continue
                pkg_install nano || true
                mkdir -p /etc/docker
                [ -f /etc/docker/daemon.json ] || printf '{}\n' >/etc/docker/daemon.json
                "${EDITOR:-nano}" /etc/docker/daemon.json
                if have_cmd jq && ! jq empty /etc/docker/daemon.json >/dev/null 2>&1; then
                    log_err "daemon.json 不是合法 JSON，已跳过重启"
                    pause_continue 1
                    continue
                fi
                svc_ctl restart docker || rc=$?
                pause_continue "$rc"
                ;;
            10) docker_ipv6_toggle on || rc=$?; pause_continue "$rc" ;;
            11) docker_ipv6_toggle off || rc=$?; pause_continue "$rc" ;;
            12)
                docker_uninstall || rc=$?
                pause_continue "$rc"
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}
