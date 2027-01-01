#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."

if [[ $# != 4 || ! $1 =~ ^[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$ || ! $2 =~ ^[1-9][0-9]{0,9}$ || $2 -gt 2100000000 ]]; then
  echo 'Usage: bash mobile/tool/release_android.sh VERSION BUILD "中文更新说明" "English release notes"' >&2
  exit 1
fi

tools="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/36.0.0"
keystore="$HOME/Library/Application Support/NewBot Signing/android/newbot-release.p12"
directory="mobile/build/delivery/android-v$1-b$2"
filename="NewBot-$1-$2-arm64.apk"
if [[ ! -f "$keystore" || -e "$directory" ]]; then
  echo 'Check the release keystore and choose an unused build number. No files were replaced.' >&2
  exit 1
fi
git check-ignore -q "$directory/$filename"

workspace=$(mktemp -d /tmp/newbot-android.XXXXXXXX)
trap 'rm -rf "$workspace"' EXIT
git ls-files -co --exclude-standard -z -- mobile/android mobile/lib mobile/assets mobile/pubspec.{yaml,lock} \
    mobile/ios/Runner/AppIcon.icon/Assets/AppIcon.png mobile/tool/localize.dart 'shared/strings/*/mobile*.arb' \
    LICENSE TRADEMARKS.md COMMERCIAL.md THIRD_PARTY_NOTICES.md docs/Apache-2.0.txt 'docs/licenseGuide*.md' |
  COPYFILE_DISABLE=1 tar -cf - --null -T - | tar -xf - -C "$workspace"
(
  cd "$workspace/mobile"
  flutter pub get --enforce-lockfile
  dart tool/localize.dart
  flutter build apk --release --target-platform android-arm64 --no-pub --build-name="$1" --build-number="$2" -t lib/main.dart
)

unsigned="$workspace/mobile/build/app/outputs/flutter-apk/app-release.apk"
signed="$workspace/$filename"
(cd mobile && sh tool/check_android.sh "$unsigned")
"$tools/aapt" dump badging "$unsigned" | grep -F "versionCode='$2' versionName='$1'"
if unzip -p "$unsigned" lib/arm64-v8a/libapp.so | LC_ALL=C grep -aF '/Users/' >/dev/null; then
  echo 'Remove the local user path before signing.' >&2
  exit 1
fi
/usr/bin/security find-generic-password -s 'NewBot Android Release' -a newbot-release -w |
  "$tools/apksigner" sign --ks "$keystore" --ks-key-alias newbot-release --ks-pass stdin --out "$signed" "$unsigned"
certificate=$("$tools/apksigner" verify --verbose --print-certs "$signed")
echo "$certificate" | grep -Fx 'Signer #1 certificate SHA-256 digest: 9196840a968a5d67a8451419f2b278903746158bc8484cd1622d5a6d94d0af99'
"$tools/zipalign" -c -P 16 4 "$signed"
(cd mobile && sh tool/check_android.sh "$signed")

node --input-type=module - "$signed" "$@" > "$workspace/android.json" <<'JS'
import { createHash } from 'node:crypto'
import { createReadStream, statSync } from 'node:fs'
const [apk, versionName, code, chinese, english] = process.argv.slice(2)
const notes = { 'zh-Hans': chinese.trim(), en: english.trim() }
for (const text of Object.values(notes)) {
  if (!text || text.length > 1000 || /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u202a-\u202e\u2066-\u2069]/.test(text)) {
    throw new Error('Provide 1 to 1000 plain text characters per language.')
  }
}
const hash = createHash('sha256')
for await (const chunk of createReadStream(apk)) hash.update(chunk)
const manifest = {
  schema: 1, channel: 'android-direct', available: true,
  versionName, versionCode: Number(code), minSdk: 26, abi: 'arm64-v8a',
  bytes: statSync(apk).size, sha256: hash.digest('hex'), notes,
}
const json = JSON.stringify(manifest, null, 2) + '\n'
if (Buffer.byteLength(json) > 16 * 1024) throw new Error('The Android manifest exceeds 16 KiB.')
process.stdout.write(json)
JS

mkdir -p mobile/build/delivery
mkdir "$directory"
mv "$signed" "$workspace/android.json" "$directory/"
echo "Local files only: $directory"
