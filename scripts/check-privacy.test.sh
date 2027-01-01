#!/bin/bash
set -euo pipefail
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/release" "$temp/NewBot.app/Contents/Resources"
archive="$temp/release/NewBot.zip"
add() {
  local file="NewBot.app/Contents/Resources/$1"
  touch "$temp/$file"
  (cd "$temp" && zip -q "$archive" "$file")
}
add app.asar
bash scripts/check-privacy.sh "$temp/release"
for private in .env.local signing.pem signing.key phone.db.v7 app.db-wal phone.sqlite3-shm \
    credentials.json key.json mobile.bin.writing-test mcp.json.bak BACKUP.JSON embedded.mobileprovision \
    local.properties google-services.json GoogleService-Info.plist; do
  add "$private"
  if bash scripts/check-privacy.sh "$temp/release" 2>"$temp/error"; then
    echo "Reject desktop archives containing $private before publishing." >&2
    exit 1
  fi
  grep -q 'desktop archive' "$temp/error"
  (cd "$temp" && zip -qd "$archive" "NewBot.app/Contents/Resources/$private")
done
