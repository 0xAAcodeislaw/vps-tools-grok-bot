#!/usr/bin/env bash
# Main interactive menu.

show_help() {
    cat <<EOF
vps-tools v${VERSION} - 轻量级 Linux VPS 工具箱

用法:
  ${SHORTCUT_NAME}                 进入交互式主菜单
  ${SHORTCUT_NAME} info            查询系统信息
  ${SHORTCUT_NAME} update [--yes]  系统更新
  ${SHORTCUT_NAME} clean [--yes]   系统清理
  ${SHORTCUT_NAME} tools           基础工具管理
  ${SHORTCUT_NAME} bbr             BBR 管理
  ${SHORTCUT_NAME} docker          Docker 管理
  ${SHORTCUT_NAME} test            测试脚本合集
  ${SHORTCUT_NAME} sys             系统工具
  ${SHORTCUT_NAME} upgrade [--yes] 脚本更新
  ${SHORTCUT_NAME} version         显示版本
  ${SHORTCUT_NAME} --help          查看帮助

全局选项:
  --yes, -y        非交互确认（危险操作仍建议人工复核）
  --no-clear       禁止清屏
  --no-color       禁用彩色输出
EOF
}

main_menu() {
    VT_IN_MENU=1
    self_install_shortcut
    while true; do
        safe_clear
        printf '%s' "$C_CYAN"
        printf '%s\n' "╦  ╦╔═╗╔═╗   ╔╦╗╔═╗╔═╗╦  ╔═╗"
        printf '%s\n' "╚╗╔╝╠═╝╚═╗─── ║ ║ ║║ ║║  ╚═╗"
        printf '%s\n' " ╚╝ ╩  ╚═╝    ╩ ╚═╝╚═╝╩═╝╚═╝"
        printf '%s轻量级 VPS 运维工具箱 %sv%s%s\n' "$C_RESET" "$C_YELLOW" "$VERSION" "$C_RESET"
        printf '%s提示: 快捷命令 %s%s%s | 子菜单直接回车即可返回上一级%s\n' \
            "$C_GRAY" "$C_YELLOW" "$SHORTCUT_NAME" "$C_GRAY" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '%s1. %s系统信息查询\n' "$C_CYAN" "$C_RESET"
        printf '%s2. %s系统更新\n' "$C_CYAN" "$C_RESET"
        printf '%s3. %s系统清理\n' "$C_CYAN" "$C_RESET"
        printf '%s4. %s基础工具\n' "$C_CYAN" "$C_RESET"
        printf '%s5. %sBBR管理\n' "$C_CYAN" "$C_RESET"
        printf '%s6. %sDocker管理\n' "$C_CYAN" "$C_RESET"
        printf '%s7. %s测试脚本合集\n' "$C_CYAN" "$C_RESET"
        printf '%s8. %s系统工具\n' "$C_CYAN" "$C_RESET"
        printf '%s9. %s脚本更新\n' "$C_CYAN" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        printf '%s0. 退出脚本%s\n' "$C_GRAY" "$C_RESET"
        printf '%s----------------------------------%s\n' "$C_CYAN" "$C_RESET"
        local choice rc=0
        read_line "请输入你的选择: " choice || exit 0

        case "$choice" in
            "") continue ;;
            1) sys_info || rc=$?; pause_continue "$rc" ;;
            2) sys_update || rc=$?; pause_continue "$rc" ;;
            3) sys_clean || rc=$?; pause_continue "$rc" ;;
            4) basic_tools || true ;;
            5) bbr_menu || true ;;
            6) docker_menu || true ;;
            7) test_menu || true ;;
            8) sys_tools_menu || true ;;
            9) script_update_menu || true ;;
            0) safe_clear; exit 0 ;;
            *) log_err "无效的输入!"; pause_continue 1 ;;
        esac
    done
}
