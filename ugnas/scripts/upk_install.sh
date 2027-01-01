#!/bin/sh
# 把一个 UPK 装进 NAS 的 @appstore，替换已有安装并更新版本元数据。
#
# UGOS 的应用中心只接受应用 ID 安装，本地文件装不进去；这个脚本走容器，
# 挂载 @appstore 目录后直接落文件，保留 UGOS 生成的符号链接与 systemd 配置。
#
# 用法（在 NAS 容器内）：
#   sh install.sh <app_id> <upk 路径> <解包脚本路径>
# 容器需要挂载：/appstore（@appstore）、/work（脚本与 UPK 所在目录）
# 容器需要 python3：解包与合并 config.json 都用它，应用自带的 node 不依赖宿主 glibc。
set -eu

APP_ID="$1"
UPK="$2"
EXTRACT="$3"
STAGE="/tmp/upk-stage"
TARGET="/appstore/$APP_ID"

echo "[install] 解包 $UPK"
rm -rf "$STAGE"
mkdir -p "$STAGE"
python3 "$EXTRACT" "$UPK" "$STAGE"

APP_DIR="$STAGE/$APP_ID"
if [ ! -d "$APP_DIR" ]; then
  echo "[install] 解包后没有 $APP_DIR" >&2
  exit 1
fi

echo "[install] 替换 $TARGET 的 bin 与 www"
rm -rf "$TARGET/bin.bak" "$TARGET/www.bak"
[ -d "$TARGET/bin" ] && mv "$TARGET/bin" "$TARGET/bin.bak"
[ -d "$TARGET/www" ] && mv "$TARGET/www" "$TARGET/www.bak"
cp -a "$APP_DIR/bin" "$TARGET/bin"
cp -a "$APP_DIR/www" "$TARGET/www"
cp -a "$APP_DIR/icon.png" "$TARGET/icon.png"
chmod 755 "$TARGET/bin/node"
chmod 644 "$TARGET/bin/server.mjs"
# www 由 UGOS 的 uucp 用户读取
chown -R 501:uucp "$TARGET/www" 2>/dev/null || true
rm -rf "$TARGET/bin.bak" "$TARGET/www.bak"

echo "[install] 更新 config.json 的版本"
python3 - "$TARGET/config.json" "$APP_DIR/config.json" <<'PY'
import json
import sys
import time

target_path, source_path = sys.argv[1], sys.argv[2]
with open(target_path, encoding="utf-8") as handle:
    current = json.load(handle)
with open(source_path, encoding="utf-8") as handle:
    incoming = json.load(handle)
current["version"] = incoming["version"]
current["iconModifyTimeSec"] = int(time.time())
with open(target_path, "w", encoding="utf-8") as handle:
    json.dump(current, handle, ensure_ascii=False, indent=2)
print("[install] version:", current["version"]["version"])
PY

echo "[install] 完成"
ls -la "$TARGET"
