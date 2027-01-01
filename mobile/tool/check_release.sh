#!/bin/sh
set -eu
app=${1:-build/ios/iphoneos/Runner.app}
for notice in THIRD_PARTY_NOTICES.md docs/Apache-2.0.txt LICENSE TRADEMARKS.md \
    COMMERCIAL.md docs/licenseGuide.md docs/licenseGuide.zh-CN.md; do
  if ! cmp -s "../$notice" "$app/Frameworks/App.framework/flutter_assets/lib/generated/licenses/$notice"; then
    echo "Missing or outdated $notice in the iOS app. Run dart tool/localize.dart and rebuild." >&2
    exit 1
  fi
done
if find "$app" \( -iname '*.gguf' -o -name 'Qwen-LICENSE.txt' -o -name 'llama-LICENSE.txt' \) | grep -q .; then
  echo "Remove bundled inference resources and rebuild in a clean directory." >&2
  exit 1
fi
plutil -lint "$app/Info.plist"
icon=$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw -o - "$app/Info.plist")
if ! assetutil --info "$app/Assets.car" | jq -e --arg icon "$icon" '
  map(select(.Name == $icon and .AssetType == "Icon Image" and .PixelWidth == 1024 and .PixelHeight == 1024))
  | length > 0 and all(.Opaque == true)
' >/dev/null; then
  echo "Provide an opaque 1024x1024 app icon for every iOS appearance." >&2
  exit 1
fi
test "$(plutil -extract LSSupportsOpeningDocumentsInPlace raw -o - "$app/Info.plist")" = false
widget="$app/PlugIns/DecisionActivity.appex"
test -s "$widget/DecisionActivity"
test -s "$widget/Assets.car"
plutil -lint "$widget/Info.plist"
test "$(plutil -extract NSSupportsLiveActivities raw -o - "$app/Info.plist")" = true
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw -o - "$widget/Info.plist")" = com.apple.widgetkit-extension
for key in CFBundleVersion CFBundleShortVersionString; do
  if [ "$(plutil -extract "$key" raw -o - "$widget/Info.plist")" != "$(plutil -extract "$key" raw -o - "$app/Info.plist")" ]; then
    echo "Match the decision widget $key to the app in the Flutter build configuration." >&2
    exit 1
  fi
done
for key in NSCameraUsageDescription NSLocalNetworkUsageDescription NSPhotoLibraryUsageDescription NSMicrophoneUsageDescription NSSpeechRecognitionUsageDescription; do
  for locale in en zh-Hans; do
    expected=$(plutil -extract "$key" raw -o - "ios/Flutter/permissions/$locale.lproj/InfoPlist.strings")
    actual=$(plutil -extract "$key" raw -o - "$app/$locale.lproj/InfoPlist.strings")
    if [ -z "$expected" ] || [ "$actual" != "$expected" ]; then
      echo "Regenerate the $locale permission text for $key with dart tool/localize.dart." >&2
      exit 1
    fi
    if [ "$locale" = en ]; then
      test "$(plutil -extract "$key" raw -o - "$app/Info.plist")" = "$expected"
    fi
  done
done
for key in NSBonjourServices NSAppTransportSecurity; do
  if plutil -extract "$key" xml1 -o - "$app/Info.plist" >/dev/null 2>&1; then
    echo "Remove $key from the iPhone release. Use the confirmed address over HTTPS." >&2
    exit 1
  fi
done
for binary in "$app/Runner" "$app/Frameworks/App.framework/App"; do
  test -s "$binary"
  if LC_ALL=C grep -aEq 'IntegrationTestPlugin|plugins.flutter.io/integration_test|DemoStrings|Computer A|Computer B|newbot/localReply|FoundationModels.framework' "$binary"; then
    echo "Keep test plugins, demo data and local inference out of $binary. Build lib/main.dart with test code in the UI test target." >&2
    exit 1
  fi
done
