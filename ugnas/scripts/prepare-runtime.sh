#!/usr/bin/env bash
# 下载 Node.js 24 Linux 运行时，分别放入 amd64 / arm64 的 rootfs/bin/node。
# 上游 NewBot 基于 Node 24 的 node:sqlite，UGOS 设备不保证自带 Node，因此随包携带双架构运行时。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NODE_VERSION="${NODE_VERSION:-v24.24.0}"
DIST="https://nodejs.org/dist/${NODE_VERSION}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors "${DIST}/SHASUMS256.txt" -o "${TMP}/SHASUMS256.txt"

for ARCH in amd64 arm64; do
  case "$ARCH" in
    amd64) NODE_ARCH=x64 ;;
    arm64) NODE_ARCH=arm64 ;;
  esac
  FILE="node-${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz"
  TARGET_DIR="${ROOT}/ugnas/rootfs_${ARCH}/bin"
  mkdir -p "$TARGET_DIR"

  if [ -x "${TARGET_DIR}/node" ] && "${TARGET_DIR}/node" --version 2>/dev/null | grep -q "v24"; then
    echo "[ugnas] ${ARCH} runtime already present: $("${TARGET_DIR}/node" --version)"
    continue
  fi

  echo "[ugnas] downloading ${FILE} ..."
  curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors "${DIST}/${FILE}" -o "${TMP}/${FILE}"
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$TMP" && grep "  ${FILE}\$" SHASUMS256.txt | sha256sum -c -)
  else
    (cd "$TMP" && grep "  ${FILE}\$" SHASUMS256.txt | shasum -a 256 -c -)
  fi
  tar -xJf "${TMP}/${FILE}" -C "$TMP"
  cp "${TMP}/node-${NODE_VERSION}-linux-${NODE_ARCH}/bin/node" "${TARGET_DIR}/node"
  chmod 755 "${TARGET_DIR}/node"
  echo "[ugnas] ${ARCH} runtime ready: ${TARGET_DIR}/node"
done
