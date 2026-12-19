#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

strict=0
if [ "${LINT_STRICT:-0}" = "1" ]; then
    strict=1
fi
for arg in "$@"; do
    case "$arg" in
        --strict) strict=1 ;;
        -h|--help)
            printf '用法: bash scripts/lint.sh [--strict]\n'
            printf '默认在缺少 shellcheck 时给出警告并继续；--strict 或 LINT_STRICT=1 时将其视为失败。\n'
            exit 0
            ;;
        *)
            printf '未知参数: %s\n' "$arg" >&2
            exit 2
            ;;
    esac
done

mapfile -t files < <(find . -type f \( -name '*.sh' -o -name 'vt' -o -name 'vps.sh' \) ! -path './.git/*' | sort)

fail=0
for f in "${files[@]}"; do
    printf 'bash -n %s\n' "$f"
    bash -n "$f" || fail=1
done

if command -v shellcheck >/dev/null 2>&1; then
    # Check entry points with sourced libraries, plus standalone scripts.
    shellcheck -x -P "$ROOT" \
        ./vps.sh \
        ./dist/vt \
        ./scripts/bundle.sh \
        ./scripts/install.sh \
        ./scripts/lint.sh \
        ./tests/run.sh \
        ./tests/smoke_test.sh \
        ./tests/unit_test.sh || fail=1
else
    printf '警告: 未找到 shellcheck，已跳过静态检查。安装 shellcheck，或使用 --strict / LINT_STRICT=1 强制要求。\n' >&2
    if [ "$strict" -eq 1 ]; then
        fail=1
    fi
fi

exit "$fail"
