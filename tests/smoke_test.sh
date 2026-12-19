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

echo "10. 检查缺少 shellcheck 时 lint.sh 的默认与严格模式..."
lint_fakebin="$(mktemp -d "${TMPDIR:-/tmp}/vt-lintbin.XXXXXX")"
# Symlink every PATH command except shellcheck so lint can still run bash/find.
IFS=':' read -r -a _lint_path_dirs <<<"$PATH"
for _lint_dir in "${_lint_path_dirs[@]}"; do
    [ -d "$_lint_dir" ] || continue
    for _lint_bin in "$_lint_dir"/*; do
        [ -e "$_lint_bin" ] || continue
        _lint_base="${_lint_bin##*/}"
        [ "$_lint_base" = "shellcheck" ] && continue
        [ -e "${lint_fakebin}/${_lint_base}" ] && continue
        ln -s "$_lint_bin" "${lint_fakebin}/${_lint_base}" 2>/dev/null || true
    done
done
if PATH="$lint_fakebin" /usr/bin/bash "${SCRIPT_DIR}/scripts/lint.sh" >/tmp/vt-lint-default.out 2>/tmp/vt-lint-default.err; then
    if ! grep -q 'shellcheck' /tmp/vt-lint-default.err; then
        echo "FAIL: 缺少 shellcheck 时应输出警告"
        cat /tmp/vt-lint-default.err
        rm -rf "$lint_fakebin"
        exit 1
    fi
else
    echo "FAIL: 缺少 shellcheck 时 lint.sh 默认应退出 0"
    cat /tmp/vt-lint-default.err
    rm -rf "$lint_fakebin"
    exit 1
fi
if PATH="$lint_fakebin" /usr/bin/bash "${SCRIPT_DIR}/scripts/lint.sh" --strict >/tmp/vt-lint-strict.out 2>/tmp/vt-lint-strict.err; then
    echo "FAIL: --strict 且缺少 shellcheck 时应失败"
    rm -rf "$lint_fakebin"
    exit 1
fi
if PATH="$lint_fakebin" LINT_STRICT=1 /usr/bin/bash "${SCRIPT_DIR}/scripts/lint.sh" >/tmp/vt-lint-env.out 2>/tmp/vt-lint-env.err; then
    echo "FAIL: LINT_STRICT=1 且缺少 shellcheck 时应失败"
    rm -rf "$lint_fakebin"
    exit 1
fi
rm -rf "$lint_fakebin"

echo "11. 检查非 root / 无 sbin PATH 时仍能读取拥塞算法与 qdisc..."
proc_cc="$(tr -d '\n' </proc/sys/net/ipv4/tcp_congestion_control)"
proc_qd="$(tr -d '\n' </proc/sys/net/core/default_qdisc)"
nonsbin_info="$(PATH="/usr/bin:/bin" VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 VPS_NO_COLOR=1 bash "$TARGET" info | strip_ansi)"
if ! printf '%s\n' "$nonsbin_info" | grep -q "$proc_cc"; then
    echo "FAIL: 非 sbin PATH 下系统信息未显示拥塞算法 $proc_cc"
    printf '%s\n' "$nonsbin_info"
    exit 1
fi
if ! printf '%s\n' "$nonsbin_info" | grep -q "$proc_qd"; then
    echo "FAIL: 非 sbin PATH 下系统信息未显示 qdisc $proc_qd"
    printf '%s\n' "$nonsbin_info"
    exit 1
fi
if printf '%s\n' "$nonsbin_info" | grep -q '拥塞算法:.*N/A'; then
    echo "FAIL: 系统信息拥塞算法显示为 N/A"
    exit 1
fi
bbr_out="$(PATH="/usr/bin:/bin" printf '\n' | VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 VPS_NO_COLOR=1 bash "$TARGET" bbr | strip_ansi)"
if ! printf '%s\n' "$bbr_out" | grep -q "$proc_cc"; then
    echo "FAIL: 非 sbin PATH 下 BBR 菜单未显示拥塞算法 $proc_cc"
    printf '%s\n' "$bbr_out"
    exit 1
fi
if ! printf '%s\n' "$bbr_out" | grep -q "$proc_qd"; then
    echo "FAIL: 非 sbin PATH 下 BBR 菜单未显示 qdisc $proc_qd"
    printf '%s\n' "$bbr_out"
    exit 1
fi

echo "12. 检查 Docker 6.3-6.6 在未安装时显示一致的状态横幅..."
if ! command -v docker >/dev/null 2>&1; then
    for spec in "3:Docker 容器管理" "4:Docker 镜像管理" "5:Docker 网络管理" "6:Docker 卷管理"; do
        choice="${spec%%:*}"
        title="${spec#*:}"
        docker_sub="$(printf '6\n%s\n\n\n0\n' "$choice" | VPS_NO_CLEAR=1 VPS_NO_SELF_INSTALL=1 run_target | strip_ansi)"
        if ! printf '%s\n' "$docker_sub" | grep -qF "$title"; then
            echo "FAIL: 未进入 $title"
            exit 1
        fi
        if ! printf '%s\n' "$docker_sub" | grep -q 'Docker 尚未安装'; then
            echo "FAIL: $title 未显示 Docker 尚未安装"
            printf '%s\n' "$docker_sub"
            exit 1
        fi
    done
fi

echo "13. 检查系统更新/清理在非交互且未指定 --yes 时不会直接执行..."
if [ "$(id -u)" -eq 0 ]; then
    update_gate="$(VPS_NONINTERACTIVE=1 VPS_NO_SELF_INSTALL=1 bash "$TARGET" update 2>&1 || true)"
    if printf '%s\n' "$update_gate" | grep -q '正在更新系统软件包'; then
        echo "FAIL: 非交互 update 未确认就执行了更新"
        exit 1
    fi
    clean_gate="$(VPS_NONINTERACTIVE=1 VPS_NO_SELF_INSTALL=1 bash "$TARGET" clean 2>&1 || true)"
    if printf '%s\n' "$clean_gate" | grep -q '正在执行系统垃圾清理'; then
        echo "FAIL: 非交互 clean 未确认就执行了清理"
        exit 1
    fi
else
    echo "当前非 root，跳过 update/clean 实机确认门闩（已由单元测试覆盖）"
fi

echo "ALL SMOKE TESTS PASSED!"
