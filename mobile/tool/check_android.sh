#!/bin/sh
set -eu
apk="${1:-build/app/outputs/flutter-apk/app-release.apk}"
tools="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/36.0.0"
test -s "$apk"
for notice in THIRD_PARTY_NOTICES.md docs/Apache-2.0.txt LICENSE TRADEMARKS.md \
    COMMERCIAL.md docs/licenseGuide.md docs/licenseGuide.zh-CN.md; do
  if ! unzip -p "$apk" "assets/flutter_assets/lib/generated/licenses/$notice" | cmp -s "../$notice" -; then
    echo "Missing or outdated $notice in the APK. Run dart tool/localize.dart and rebuild." >&2
    exit 1
  fi
done
info=$("$tools/aapt" dump badging "$apk")
echo "$info" | grep -F "package: name='app.newbot.mobile'"
echo "$info" | grep "^sdkVersion:'26'"
echo "$info" | grep "^targetSdkVersion:'36'"
echo "$info" | grep "^application-label:'NewBot'"
echo "$info" | grep -Fx "native-code: 'arm64-v8a'" || {
  echo 'Include only arm64-v8a libraries in the direct download APK.'
  exit 1
}
if echo "$info" | grep 'application-debuggable'; then
  echo 'Build the Android app with --release.'
  exit 1
fi
permissions=$(echo "$info" | awk -F"'" '/^uses-permission/ {print $2}')
echo "$permissions" | grep -Fx 'android.permission.INTERNET'
echo "$permissions" | grep -Fx 'android.permission.REQUEST_INSTALL_PACKAGES'
echo "$permissions" | grep -Fx 'android.permission.CAMERA'
echo "$permissions" | grep -Fx 'android.permission.RECORD_AUDIO'
echo "$permissions" | grep -Fx 'android.permission.POST_NOTIFICATIONS'
if echo "$permissions" | grep -Fxv \
    -e android.permission.INTERNET \
    -e android.permission.REQUEST_INSTALL_PACKAGES \
    -e android.permission.CAMERA \
    -e android.permission.POST_NOTIFICATIONS \
    -e android.permission.RECORD_AUDIO \
    -e android.permission.ACCESS_NETWORK_STATE \
    -e app.newbot.mobile.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION; then
  echo 'Review new permissions in the merged manifest and update the mobile privacy notes.'
  exit 1
fi
manifest=$("$tools/aapt" dump xmltree "$apk" AndroidManifest.xml)
if echo "$info" | grep -E "^[[:space:]]*uses-feature: name='android\.hardware\.camera" ||
    echo "$manifest" | grep -F 'com.google.mlkit.vision.codescanner'; then
  echo 'Keep camera hardware optional and handle QR scans without Google Play services.'
  exit 1
fi
echo "$manifest" | grep 'android:dataExtractionRules('
for attribute in allowBackup fullBackupContent usesCleartextTraffic; do
  echo "$manifest" | grep "android:$attribute(.*=(type 0x12)0x0"
done
list=$(unzip -Z1 "$apk")
echo "$list" | grep '^lib/arm64-v8a/libapp.so$'
echo "$list" | grep -i '^lib/arm64-v8a/.*sqlite.*so$'
if echo "$list" | grep -Ei '\.jks$|\.keystore$|\.p12$|\.db$|\.dart$|^assets/.*demo'; then
  echo 'Remove credentials, test sources and app data from the APK.'
  exit 1
fi
if unzip -p "$apk" lib/arm64-v8a/libapp.so | LC_ALL=C grep -aEq 'DemoStrings|Computer A|Computer B|newbot/localReply'; then
  echo 'Build from lib/main.dart without demo content or local inference channels.'
  exit 1
fi
unzip -tq "$apk"
