#!/usr/bin/env bash
# Basic package/tool installer menu.

VT_BASIC_TOOLS=(
    curl wget sudo socat htop iftop
    unzip tar tmux btop ncdu fzf
    vim nano git jq mtr lsof
)

VT_ESSENTIAL_TOOLS=(curl wget sudo socat htop unzip tar tmux btop ncdu vim nano git jq)

basic_tools_status_cell() {
    local name="$1"
    if pkg_is_installed "$name"; then
        printf '%s[已装]%s %-10s' "$C_GREEN" "$C_RESET" "$name"
    else
        printf '%s[未装]%s %-10s' "$C_RED" "$C_RESET" "$name"
    fi
}

basic_tools() {
    VT_IN_MENU=1
    while true; do
        safe_clear
        local pm i
        pm="$(detect_pm)"
        printf '%s基础工具管理%s (包管理器: %s%s%s)\n' "$C_CYAN" "$C_RESET" "$C_YELLOW" "$pm" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"

        for ((i = 0; i < ${#VT_BASIC_TOOLS[@]}; i += 2)); do
            printf '  %s' "$(basic_tools_status_cell "${VT_BASIC_TOOLS[i]}")"
            if [ -n "${VT_BASIC_TOOLS[i+1]:-}" ]; then
                printf '          %s\n' "$(basic_tools_status_cell "${VT_BASIC_TOOLS[i+1]}")"
            else
                printf '\n'
            fi
        done

        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '%s1.  %scurl        %s2.  %swget        %s3.  %ssudo        %s4.  %ssocat\n' \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s5.  %shtop        %s6.  %siftop       %s7.  %sunzip       %s8.  %star\n' \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s9.  %stmux        %s10. %sbtop        %s11. %sncdu        %s12. %sfzf\n' \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s13. %svim         %s14. %snano        %s15. %sgit         %s16. %sjq\n' \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s17. %smtr         %s18. %slsof\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '%s21. %s一键安装常用必备工具 (curl wget sudo socat htop unzip tar tmux btop ncdu vim nano git jq)\n' "$C_YELLOW" "$C_RESET"
        printf '%s22. %s一键安装以上全部工具\n' "$C_YELLOW" "$C_RESET"
        printf '%s23. %s安装指定软件包\n' "$C_YELLOW" "$C_RESET"
        printf '%s24. %s卸载指定软件包\n' "$C_YELLOW" "$C_RESET"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"
        print_back_hint "返回主菜单"
        printf '%s--------------------------------------------------------------%s\n' "$C_CYAN" "$C_RESET"

        local choice pkg_name
        local -a names=()
        read_line "请输入你的选择: " choice || return 0
        if menu_return "$choice"; then
            return 0
        fi

        safe_clear
        case "$choice" in
            1|2|3|4|5|6|7|8|9|10|11|12|13|14|15|16|17|18)
                require_root || continue
                local pkg="${VT_BASIC_TOOLS[$((choice - 1))]}"
                local rc=0
                pkg_install "$pkg" || rc=$?
                if [ "$rc" -eq 0 ]; then
                    case "$pkg" in
                        htop|btop|iftop|ncdu)
                            if is_interactive; then
                                "$pkg" || true
                            else
                                log_ok "${pkg} 已就绪"
                            fi
                            ;;
                        *) log_ok "${pkg} 已就绪" ;;
                    esac
                fi
                pause_continue "$rc"
                ;;
            21)
                require_root || continue
                confirm_action "确定一键安装常用必备工具吗？" || continue
                local rc=0
                pkg_install "${VT_ESSENTIAL_TOOLS[@]}" || rc=$?
                pause_continue "$rc"
                ;;
            22)
                require_root || continue
                confirm_action "确定一键安装以上全部工具吗？" || continue
                local rc=0
                pkg_install "${VT_BASIC_TOOLS[@]}" || rc=$?
                pause_continue "$rc"
                ;;
            23)
                require_root || continue
                read_line "请输入要安装的软件包名 (空格分隔，直接回车返回): " pkg_name || continue
                if [ -z "$pkg_name" ]; then
                    continue
                fi
                split_words "$pkg_name" names
                local rc=0
                pkg_install "${names[@]}" || rc=$?
                pause_continue "$rc"
                ;;
            24)
                require_root || continue
                read_line "请输入要卸载的软件包名 (空格分隔，直接回车返回): " pkg_name || continue
                if [ -z "$pkg_name" ]; then
                    continue
                fi
                split_words "$pkg_name" names
                local rc=0
                pkg_remove "${names[@]}" || rc=$?
                pause_continue "$rc"
                ;;
            *)
                log_err "无效输入!"
                pause_continue 1
                ;;
        esac
    done
}
