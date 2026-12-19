#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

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
    printf 'shellcheck 未安装，跳过\n' >&2
    fail=1
fi

exit "$fail"
