#!/usr/bin/env bash
# Install vps-tools into /usr/local.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFIX="${PREFIX:-/usr/local}"
LIBDIR="${PREFIX}/lib/vps-tools"
BINDIR="${PREFIX}/bin"
SHAREDIR="${PREFIX}/share/vps-tools"

if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    printf '请使用 root 或 sudo 运行安装脚本。\n' >&2
    exit 1
fi

if ! command -v bash >/dev/null 2>&1; then
    printf '需要 bash。\n' >&2
    exit 1
fi

mkdir -p "$LIBDIR" "$BINDIR" "$SHAREDIR"
rm -rf "${LIBDIR:?}/lib" "${LIBDIR:?}/modules" "${LIBDIR:?}/scripts"
cp -a "${ROOT}/lib" "${ROOT}/modules" "${ROOT}/scripts" "$LIBDIR/"
cp -a "${ROOT}/vps.sh" "${LIBDIR}/vps.sh"
chmod 755 "${LIBDIR}/vps.sh" "${LIBDIR}/scripts/"*.sh

cat >"${BINDIR}/vt" <<EOF
#!/usr/bin/env bash
exec bash "${LIBDIR}/vps.sh" "\$@"
EOF
chmod 755 "${BINDIR}/vt"

if [ -f "${ROOT}/dist/vt" ]; then
    cp -f "${ROOT}/dist/vt" "${SHAREDIR}/vt.bundle"
    chmod 755 "${SHAREDIR}/vt.bundle"
fi

printf '已安装: %s/vt\n' "$BINDIR"
printf '库目录: %s\n' "$LIBDIR"
