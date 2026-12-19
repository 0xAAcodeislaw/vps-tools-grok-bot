#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

bash "${ROOT}/scripts/bundle.sh"
bash "${ROOT}/scripts/lint.sh"
bash "${ROOT}/tests/unit_test.sh"
bash "${ROOT}/tests/smoke_test.sh"

printf 'ALL CHECKS PASSED!\n'
