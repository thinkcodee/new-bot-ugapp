#!/usr/bin/env bash
# 解析本应用的版本号：
#   - 三段版本号（x.y.z）跟随上游 NewBot（zhukunpenglinyutong/newbot）发布的版本号；
#   - 若本仓库已发布的版本更高，则保持更高值，避免设备端无法覆盖升级；
#   - 第 4 段为构建号，在同一三段版本号下严格递增。
#
# 输出：把三段版本号写入 ugnas/project.yaml，并把完整版本号写到 stdout。
# 用法：scripts/resolve-version.sh [build-number]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

UPSTREAM_REPO="zhukunpenglinyutong/newbot"
UPSTREAM_PACKAGE_URL="https://raw.githubusercontent.com/${UPSTREAM_REPO}/main/package.json"
REPO="${GITHUB_REPOSITORY:-thinkcodee/new-bot-ugapp}"

version_cmp() {
  # 比较两段式或三段式版本号（如 1.0.6 与 1.0.4）
  # 返回 0 表示 $1 == $2，1 表示 $1 > $2，2 表示 $1 < $2
  local a b
  a="$(printf '%s' "$1" | awk -F. '{printf "%s %s %s", $1, $2, ($3==""?0:$3)}')"
  b="$(printf '%s' "$2" | awk -F. '{printf "%s %s %s", $1, $2, ($3==""?0:$3)}')"
  local -a A B
  read -r -a A <<< "$a"
  read -r -a B <<< "$b"
  local i
  for i in 0 1 2; do
    if ((10#${A[$i]} > 10#${B[$i]})); then return 1; fi
    if ((10#${A[$i]} < 10#${B[$i]})); then return 2; fi
  done
  return 0
}

# 1) 上游三段版本号
UPSTREAM_VER=""
if command -v curl >/dev/null 2>&1; then
  UPSTREAM_VER="$(curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors \
    "${UPSTREAM_PACKAGE_URL}" 2>/dev/null \
    | python3 -c 'import sys,json; print(json.load(sys.stdin)["version"])' 2>/dev/null || true)"
fi
if [ -z "$UPSTREAM_VER" ]; then
  echo "warn: unable to resolve upstream NewBot version, keep current project.yaml version" >&2
  UPSTREAM_VER="$(grep -m1 '^version:' ugnas/project.yaml | awk '{print $2}')"
fi

# 2) 本仓库已发布的最高版本号
LAST_REL=""
fetch_releases() {
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors --connect-timeout 15 --max-time 60 \
      -H "Authorization: Bearer ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/${REPO}/releases?per_page=20" 2>/dev/null
  elif command -v gh >/dev/null 2>&1; then
    gh api "/repos/${REPO}/releases?per_page=20" 2>/dev/null
  fi
}

LAST_REL="$(fetch_releases | python3 -c '
import sys, json
try:
    rels = json.load(sys.stdin)
except Exception:
    sys.exit(0)
best = ""
for r in rels:
    for a in r.get("assets", []):
        if a.get("name", "").endswith(".upk"):
            ver = a["name"].split("_")[-1].replace(".upk", "")
            if ver > best:
                best = ver
print(best)
' 2>/dev/null || true)"

BASE="${UPSTREAM_VER}"
if [ -n "$LAST_REL" ]; then
  LAST_BASE="$(printf '%s' "$LAST_REL" | cut -d. -f1-3)"
  CMP=0
  version_cmp "$LAST_BASE" "$BASE" || CMP=$?
  if [ "$CMP" -eq 0 ] || [ "$CMP" -eq 1 ]; then
    # 已发布的三段版本相同或更高，保持它以保证设备端可以覆盖升级
    BASE="${LAST_BASE}"
  fi
fi

# 3) 构建号：显式指定 > 同一 base 下已发布的最大 build 号 > 运行号
BUILD="${1:-${GITHUB_RUN_NUMBER:-1}}"
if [ -n "$LAST_REL" ]; then
  LAST_BASE="$(printf '%s' "$LAST_REL" | cut -d. -f1-3)"
  LAST_BUILD="$(printf '%s' "$LAST_REL" | cut -d. -f4)"
  if [ "${BASE}" = "${LAST_BASE}" ] && [ -n "$LAST_BUILD" ] && ((10#${LAST_BUILD} >= 10#${BUILD})); then
    BUILD=$((10#${LAST_BUILD} + 1))
  fi
fi

# 4) 写回 project.yaml
sed -i -E "s/^version: .*/version: ${BASE}/" ugnas/project.yaml

# 诊断信息输出到 stderr，stdout 只输出最终版本号，便于流水线捕获
{
  echo "upstream NewBot version : ${UPSTREAM_VER}"
  echo "last released version    : ${LAST_REL:-none}"
  echo "resolved version         : ${BASE}"
  echo "build number             : ${BUILD}"
} >&2

printf '%s.%04d\n' "$BASE" "$BUILD"
