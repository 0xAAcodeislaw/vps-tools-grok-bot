#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${SCRIPT_DIR}/vps.sh"
BUNDLE="${SCRIPT_DIR}/dist/vt"

strip_ansi() {
    sed -E 's/\x1B\[[0-9;]*[mK]//g'
}

run_target() {
    VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 VPS_NO_COLOR=1 bash "$TARGET" "$@"
}

echo "1. 检查 bash 语法..."
bash -n "$TARGET"
[ -f "$BUNDLE" ] && bash -n "$BUNDLE"

echo "2. 检查帮助信息..."
help_out="$(run_target --help)"
printf '%s\n' "$help_out" | grep -q "vps-tools"
printf '%s\n' "$help_out" | grep -q -- "--yes"

echo "3. 检查主菜单包含全部 9 个功能..."
menu_out="$(printf '0\n' | VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 run_target | strip_ansi)"
for item in \
    "1. 系统信息查询" \
    "2. 系统更新" \
    "3. 系统清理" \
    "4. 基础工具" \
    "5. BBR管理" \
    "6. Docker管理" \
    "7. 测试脚本合集" \
    "8. 系统工具" \
    "9. 脚本更新"; do
    if ! printf '%s\n' "$menu_out" | grep -qF "$item"; then
        echo "FAIL: 主菜单缺少 '$item'"
        exit 1
    fi
done

echo "4. 检查子菜单按回车可直接返回主菜单..."
nav_out="$(printf '4\n\n5\n\n6\n\n7\n\n8\n\n9\n\n0\n' | VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 run_target | strip_ansi)"
for title in \
    "基础工具管理" \
    "BBR 加速管理" \
    "Docker 管理" \
    "测试脚本合集" \
    "系统工具" \
    "脚本更新"; do
    if ! printf '%s\n' "$nav_out" | grep -qF "$title"; then
        echo "FAIL: 未进入子菜单 '$title'"
        exit 1
    fi
done
if printf '%s\n' "$nav_out" | grep -q "无效"; then
    echo "FAIL: 子菜单直接回车触发了无效输入"
    printf '%s\n' "$nav_out"
    exit 1
fi

echo "5. 检查 Docker 三级子菜单按回车逐层返回..."
docker_nav="$(printf '6\n3\n\n4\n\n5\n\n6\n\n\n0\n' | VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 run_target | strip_ansi)"
for title in "Docker 容器管理" "Docker 镜像管理" "Docker 网络管理" "Docker 卷管理"; do
    if ! printf '%s\n' "$docker_nav" | grep -qF "$title"; then
        echo "FAIL: 未进入 Docker 三级菜单 '$title'"
        exit 1
    fi
done
if printf '%s\n' "$docker_nav" | grep -q "无效"; then
    echo "FAIL: Docker 多级菜单直接回车触发了无效输入"
    exit 1
fi

echo "6. 检查所有模块与子菜单函数定义..."
# shellcheck disable=SC1090
source "$TARGET"
for fn in \
    sys_info sys_update sys_clean basic_tools bbr_menu \
    xanmod_bbrv3_menu kernel_optimize_menu docker_menu \
    docker_ps_menu docker_image_menu docker_network_menu docker_volume_menu \
    test_menu sys_tools_menu tool_shortcut_menu tool_ssh_port_menu \
    tool_ssh_auth_menu tool_dns_menu tool_ipv46_menu tool_swap_menu \
    tool_timezone_menu tool_firewall_menu tool_cron_menu tool_hosts_menu \
    tool_fail2ban_menu tool_random_generator script_update_menu main_menu; do
    if ! declare -F "$fn" >/dev/null; then
        echo "FAIL: 缺少函数 $fn"
        exit 1
    fi
done

echo "7. 检查随机生成器功能..."
rand_out="$(VPS_NO_CLEAR=1 tool_random_generator | strip_ansi)"
printf '%s\n' "$rand_out" | grep -q "随机用户名"
printf '%s\n' "$rand_out" | grep -q "随机 UUID"
printf '%s\n' "$rand_out" | grep -q "16位强密码"

echo "8. 检查系统信息 CLI 可运行..."
info_out="$(run_target info | strip_ansi)"
printf '%s\n' "$info_out" | grep -q "系统信息查询"
printf '%s\n' "$info_out" | grep -q "主机名"

echo "9. 检查单文件发行版帮助信息..."
if [ -f "$BUNDLE" ]; then
    bundle_help="$(VPS_NO_SELF_INSTALL=1 bash "$BUNDLE" --help)"
    printf '%s\n' "$bundle_help" | grep -q "vps-tools"
fi

echo "ALL SMOKE TESTS PASSED!"
