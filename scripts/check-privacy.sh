#!/bin/bash
# Run in the checkout root. An ignored file can still be added with git add -f.
set -euo pipefail
if [[ -n $(git ls-files --cached --ignored --exclude-per-directory=.gitignore) ]]; then
  echo 'Remove ignored files from the Git index before sharing the checkout.' >&2
  git ls-files --cached --ignored --exclude-per-directory=.gitignore >&2
  exit 1
fi
for private in .new-bot/data/app.db mobile/phone.sqlite.v6 demo/app.db-wal \
    app.db.v2.123 backups/snapshots/example key.json credentials.json .env.local model.bin mobile.bin backup.bin mcp.json mcp-logins.bin \
    exports/test.ipa test.IPA embedded.mobileprovision release.p8 dev.jks \
    dev.p12 key.properties signing.key signing.pem mobile/android/local.properties \
    mobile/android/app/google-services.json mobile/ios/Runner/GoogleService-Info.plist; do
  if ! git check-ignore --no-index -q "$private"; then
    echo "Add a repository ignore rule for $private." >&2
    exit 1
  fi
done

if [[ $# -eq 0 ]]; then exit 0; fi
# Only the desktop workflow publishes assets. Check the actual download too.
for asset in "$1"/*; do
  [[ -f "$asset" && ! -L "$asset" ]] || exit 1
  case "${asset##*/}" in
    *.dmg|*.exe|*.AppImage|*.blockmap|latest*.yml) ;;
    *.zip)
      listing=$(unzip -Z1 "$asset")
      if grep -Eiq -e '\.(ipa|mobileprovision|provisionprofile|p8|p12|pfx|jks|keystore|pem|key|apk|aab)$' \
          -e '\.xcarchive/|\.(db|sqlite3?)($|[-.])' \
          -e '(^|/)(mcp\.json|(model|mobile|mcp-logins|backup)\.bin|\.env)' \
          -e '(^|/)((credentials|key|backup|devices|google-services)\.json|GoogleService-Info\.plist|(local|key)\.properties)$' <<< "$listing"; then
        echo 'Remove mobile builds, credentials and private data from the desktop archive.' >&2
        exit 1
      fi ;;
    *) echo 'Unexpected release file. Publish only desktop builds and update metadata.' >&2; exit 1 ;;
  esac
done
