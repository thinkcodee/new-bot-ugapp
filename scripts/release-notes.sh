#!/usr/bin/env bash
# 从 CHANGELOG.md 中抽取指定版本的更新日志，生成 GitHub Release 说明。
#
# 用法：
#   scripts/release-notes.sh <version> [previous_tag] [tag]
#
# 输出：Markdown 格式的 Release 正文（写入 stdout）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHANGELOG="${ROOT}/CHANGELOG.md"

VERSION="${1:?usage: release-notes.sh <version> [previous_tag] [tag]}"
PREVIOUS="${2:-}"
TAG="${3:-v${VERSION}}"

if [ ! -f "$CHANGELOG" ]; then
  echo "error: CHANGELOG.md not found at ${CHANGELOG}" >&2
  exit 1
fi

# 抽取 "## [version] - date" 到下一个 "## [" 之间的内容
# 支持精确匹配（1.0.6.0014）、三段前缀匹配（1.0.6 -> 该三段下最新的段落）
THREE_PART="$(printf '%s' "$VERSION" | cut -d. -f1-3)"

SECTION="$(awk -v ver="$VERSION" '
  index($0, "## [" ver "]") == 1 { found = 1; next }
  found && index($0, "## [") == 1 { exit }
  found { print }
' "$CHANGELOG")"

if [ -z "$(printf '%s' "$SECTION" | tr -d '[:space:]')" ]; then
  # 按三段版本号匹配该版本下的最新一个构建段落
  SECTION="$(awk -v ver="${THREE_PART}." '
    index($0, "## [" ver) == 1 { found = 1; buf = ""; next }
    found && index($0, "## [") == 1 { print buf; exit }
    found { buf = buf $0 "\n" }
    END { if (found) print buf }
  ' "$CHANGELOG")"
  if [ -n "$(printf '%s' "$SECTION" | tr -d '[:space:]')" ]; then
    VERSION="${THREE_PART}"
  fi
fi

if [ -z "$(printf '%s' "$SECTION" | tr -d '[:space:]')" ]; then
  echo "error: no changelog section found for version ${VERSION} in ${CHANGELOG}" >&2
  exit 1
fi

if [ -z "$(printf '%s' "$SECTION" | tr -d '[:space:]')" ]; then
  echo "error: no changelog section found for version ${VERSION} in ${CHANGELOG}" >&2
  exit 1
fi

BUILD="${GITHUB_RUN_NUMBER:-}"
THREE_PART="$(printf '%s' "$VERSION" | cut -d. -f1-3)"
cat <<EOF
## 更新日志

${SECTION}

## 版本号说明

三段版本号跟随上游 NewBot（当前 \`${THREE_PART}\`），第 4 段为本地构建号；上游升级后本应用的三段版本号会自动跟随。

## 安装说明

1. 下载与设备架构匹配的安装包（x86_64 NAS 用 \`amd64\`，ARM NAS 用 \`arm64\`）。
2. 校验产物完整性：

\`\`\`bash
sha256sum -c SHA256SUMS.txt
\`\`\`

3. 在绿联「应用中心」中安装或更新该 UPK 包。
4. 详细说明见仓库 README：<https://github.com/thinkcodee/new-bot-ugapp#readme>

EOF

if [ -n "$PREVIOUS" ]; then
  echo "**完整变更**：https://github.com/thinkcodee/new-bot-ugapp/compare/${PREVIOUS}...${TAG}"
else
  echo "**完整变更**：https://github.com/thinkcodee/new-bot-ugapp/commits/${TAG}"
fi
