#!/usr/bin/env bash
# 一键构建 NewBot 的绿联 NAS 原生 UPK 应用（amd64 + arm64 双架构）。
# 用法：BUILD=1 UGCLI=ugcli ./ugnas/scripts/build.sh
# 注意：正式用于设备安装/上架的 UPK 请在 Debian 12 Linux 上执行，保证包内 Unix 权限正确。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

UGCLI="${UGCLI:-ugcli}"
# ugcli 读构建号时按八进制解析，0034 会变成 28，所以这里去掉前导零
BUILD="${BUILD:-1}"
BUILD="$((10#$BUILD))"
export ELECTRON_SKIP_BINARY_DOWNLOAD=1

if [ ! -d node_modules ]; then
  echo "[ugnas] installing dependencies..."
  npm ci --no-audit --no-fund
fi

echo "[ugnas] 1/4 bundling backend..."
node ugnas/scripts/build-backend.mjs

echo "[ugnas] 2/4 building web frontend (PC + mobile)..."
npx vite build -c vite.ugnas.config.ts

echo "[ugnas] 3/4 preparing Node.js 24 runtimes (amd64 + arm64)..."
./ugnas/scripts/prepare-runtime.sh

echo "[ugnas] 4/4 checking and packing..."
"$UGCLI" check --path "$ROOT/ugnas"

if [ "$(uname -s)" != "Linux" ]; then
  echo "[ugnas] check passed. UPK packing must run on Debian 12 Linux (Unix permissions)." >&2
  echo "[ugnas] On Linux run: cd ugnas && $UGCLI pack --build $BUILD" >&2
  exit 0
fi

(cd "$ROOT/ugnas" && "$UGCLI" pack --build "$BUILD")
echo "[ugnas] done. generated UPK packages in ugnas/build_dir/pkgs/upk/"
