#!/usr/bin/env bash
# Third-party benchmark / quality test launchers.
# Scripts are downloaded over HTTPS to a temp file, syntax-checked when possible,
# and executed only after confirmation.

run_remote_script() {
    local url="$1"
    shift
    local interpreter="${1:-bash}"
    if [ "$#" -gt 0 ]; then
        shift
    fi
    if ! valid_https_url "$url"; then
        log_err "仅允许 HTTPS 测试脚本地址: $url"
        return 1
    fi
    log_warn "即将下载并执行第三方脚本:"
    printf '  %s\n' "$url"
    log_warn "第三方脚本拥有当前用户的全部权限，请确认来源可信。"
    confirm_action "确认下载并运行该测试脚本吗？" || return 130

    pkg_install curl ca-certificates >/dev/null 2>&1 || true
    local tmp
    tmp="$(vt_mktemp)" || return 1
    if ! download_https "$url" "$tmp" 45; then
        log_err "下载失败: $url"
        return 1
    fi
    if [ ! -s "$tmp" ]; then
        log_err "下载内容为空: $url"
        return 1
    fi
    if head -n 1 "$tmp" | grep -qiE '<(!doctype|html)'; then
        log_err "下载内容看起来是网页而不是脚本，已中止"
        return 1
    fi
    chmod 700 "$tmp"
    case "$interpreter" in
        bash) bash "$tmp" "$@" ;;
        sh) sh "$tmp" "$@" ;;
        *)
            log_err "不支持的解释器: $interpreter"
            return 1
            ;;
    esac
}

install_nexttrace() {
    local tmp
    tmp="$(vt_mktemp)" || return 1
    download_https "https://nxtrace.org/nt" "$tmp" 45 || return 1
    bash "$tmp"
}

test_menu() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        printf '%s测试脚本合集%s\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '%s[IP 与解锁检测]%s\n' "$C_YELLOW" "$C_RESET"
        printf '1.  IP 质量体检脚本 (IP.Check.Place) %s★%s\n' "$C_YELLOW" "$C_RESET"
        printf '2.  Region 流媒体解锁测试 (check.unlock.media)\n'
        printf '3.  ChatGPT / OpenAI 解锁状态检测\n'
        printf '%s[网络质量与回程测速]%s\n' "$C_YELLOW" "$C_RESET"
        printf '11. NetQuality 网络质量体检 %s★%s\n' "$C_YELLOW" "$C_RESET"
        printf '12. NextTrace 快速三网回程路由\n'
        printf '13. NextTrace 指定 IP 回程路由\n'
        printf '14. backtrace 三网回程线路测试\n'
        printf '15. i-abc 多功能测速脚本\n'
        printf '16. Superspeed 三网测速\n'
        printf '17. TcpQuality TCP 重传探测\n'
        printf '%s[硬件与综合测评]%s\n' "$C_YELLOW" "$C_RESET"
        printf '21. YABS 综合性能测试 (Geekbench 5 + 磁盘 + 网络)\n'
        printf '22. GB5 CPU 性能测试 (i-abc/GB5)\n'
        printf '23. Bench.sh 基础性能测试\n'
        printf '24. 融合怪测评 ECS (spiritLHLS/ecs) %s★%s\n' "$C_YELLOW" "$C_RESET"
        printf '25. NodeQuality 综合测评 %s★%s\n' "$C_YELLOW" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint "返回主菜单"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local choice rc=0 testip
        read_line "请输入你的选择: " choice || return 0
        if menu_return "$choice"; then
            return 0
        fi

        safe_clear
        rc=0
        case "$choice" in
            1)  run_remote_script "https://IP.Check.Place" bash || rc=$? ;;
            2)  run_remote_script "https://check.unlock.media" bash || rc=$? ;;
            3)  run_remote_script "https://cdn.jsdelivr.net/gh/missuo/OpenAI-Checker/openai.sh" bash || rc=$? ;;
            11) run_remote_script "https://Net.Check.Place" bash || rc=$? ;;
            12)
                if confirm_action "确认安装/更新 NextTrace 并执行快速回程测试吗？"; then
                    install_nexttrace && nexttrace --fast-trace --tcp || rc=$?
                else
                    rc=130
                fi
                ;;
            13)
                printf '参考测试 IP:\n'
                printf '  北京电信: 219.141.136.12 | 北京联通: 202.106.50.1  | 北京移动: 221.179.155.161\n'
                printf '  上海电信: 202.96.209.133 | 上海联通: 210.22.97.1   | 上海移动: 211.136.112.200\n'
                printf '  广州电信: 58.60.188.222  | 广州联通: 210.21.196.6  | 广州移动: 120.196.165.24\n'
                read_line "请输入目标 IP (直接回车返回): " testip || continue
                if [ -z "$testip" ]; then
                    continue
                fi
                if ! valid_ipv4 "$testip" && ! valid_ipv6 "$testip"; then
                    log_err "目标必须是合法 IPv4/IPv6 地址"
                    pause_continue 1
                    continue
                fi
                if confirm_action "确认安装/更新 NextTrace 并测试 ${testip} 吗？"; then
                    install_nexttrace && nexttrace "$testip" || rc=$?
                else
                    rc=130
                fi
                ;;
            14) run_remote_script "https://raw.githubusercontent.com/ludashi2020/backtrace/main/install.sh" sh || rc=$? ;;
            15) run_remote_script "https://raw.githubusercontent.com/i-abc/Speedtest/main/speedtest.sh" bash || rc=$? ;;
            16) run_remote_script "https://git.io/superspeed_uxh" bash || rc=$? ;;
            17) run_remote_script "https://raw.githubusercontent.com/ibsgss/TcpQuality/main/runTcpQuality.sh" bash || rc=$? ;;
            21) run_remote_script "https://yabs.sh" bash -i -5 || rc=$? ;;
            22) run_remote_script "https://raw.githubusercontent.com/i-abc/GB5/main/gb5-test.sh" bash || rc=$? ;;
            23) run_remote_script "https://bench.sh" bash || rc=$? ;;
            24) run_remote_script "https://raw.githubusercontent.com/spiritLHLS/ecs/main/ecs.sh" bash || rc=$? ;;
            25) run_remote_script "https://run.NodeQuality.com" bash || rc=$? ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                continue
                ;;
        esac
        pause_continue "$rc"
    done
}
