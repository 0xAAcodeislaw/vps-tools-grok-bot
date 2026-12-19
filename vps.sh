#!/usr/bin/env bash
# ==============================================================================
# vps-tools (vt) - 轻量级 Linux VPS 运维工具箱
# Clean, modular, ad-free & telemetry-free edition inspired by kejilion/sh
# ==============================================================================

VERSION="2.0.0"
REPO_OWNER="${VPS_REPO_OWNER:-0xAAcodeislaw}"
REPO_NAME="${VPS_REPO_NAME:-vps-tools-grok-bot}"
RAW_BASE="${VPS_RAW_BASE:-https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/main}"
SHORTCUT_NAME="vt"
INSTALL_BIN="/usr/local/bin/${SHORTCUT_NAME}"
INSTALL_LIB="/usr/local/lib/vps-tools"

vt_resolve_root() {
    local source="${BASH_SOURCE[0]}"
    local dir
    while [ -L "$source" ]; do
        dir="$(cd -P "$(dirname "$source")" && pwd)"
        source="$(readlink "$source")"
        [[ "$source" != /* ]] && source="${dir}/${source}"
    done
    cd -P "$(dirname "$source")" && pwd
}

vt_source_tree() {
    local root="$1"
    # shellcheck source=lib/common.sh
    . "${root}/lib/common.sh"
    # shellcheck source=lib/validate.sh
    . "${root}/lib/validate.sh"
    # shellcheck source=lib/os.sh
    . "${root}/lib/os.sh"
    # shellcheck source=lib/net.sh
    . "${root}/lib/net.sh"
    # shellcheck source=modules/info.sh
    . "${root}/modules/info.sh"
    # shellcheck source=modules/maintain.sh
    . "${root}/modules/maintain.sh"
    # shellcheck source=modules/tools.sh
    . "${root}/modules/tools.sh"
    # shellcheck source=modules/bbr.sh
    . "${root}/modules/bbr.sh"
    # shellcheck source=modules/docker.sh
    . "${root}/modules/docker.sh"
    # shellcheck source=modules/bench.sh
    . "${root}/modules/bench.sh"
    # shellcheck source=modules/sys.sh
    . "${root}/modules/sys.sh"
    # shellcheck source=modules/upgrade.sh
    . "${root}/modules/upgrade.sh"
    # shellcheck source=modules/menu.sh
    . "${root}/modules/menu.sh"
    # shellcheck source=lib/cli.sh
    . "${root}/lib/cli.sh"
}

VT_ROOT="$(vt_resolve_root)"
VT_SELF="${VT_ROOT}/vps.sh"
VT_BUNDLED=0

if [ -f "${VT_ROOT}/lib/common.sh" ]; then
    vt_source_tree "$VT_ROOT"
elif [ -f "${INSTALL_LIB}/lib/common.sh" ]; then
    VT_ROOT="$INSTALL_LIB"
    vt_source_tree "$VT_ROOT"
else
    printf '错误: 未找到 vps-tools 库文件。请使用 scripts/install.sh 安装，或运行 dist/vt 单文件版本。\n' >&2
    exit 1
fi

# Enable strict mode only when executed, so unit tests can source helpers safely.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    set -euo pipefail
    trap vt_on_exit EXIT
    trap vt_on_signal INT TERM
    vt_main "$@"
fi
