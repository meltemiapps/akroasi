#!/bin/zsh
# Archives the iOS app and uploads it to App Store Connect for TestFlight.
# Needs: Xcode signed in to your developer account (Xcode › Settings › Accounts),
#        DEVELOPMENT_TEAM set in Config/Local.xcconfig (git-ignored),
#        an app record in App Store Connect with the same bundle ID.
# Usage: ./scripts/testflight.sh            (iOS)
#        PLATFORM=macOS ./scripts/testflight.sh
set -euo pipefail
cd "$(dirname "$0")/.."

PLATFORM="${PLATFORM:-iOS}"
TEAM=$(grep -hE '^DEVELOPMENT_TEAM' Config/Local.xcconfig 2>/dev/null | tail -1 | sed 's/.*= *//' | tr -d '[:space:]')
if [[ -z "$TEAM" ]]; then echo "Set DEVELOPMENT_TEAM in Config/Local.xcconfig (git-ignored)"; exit 1; fi
BUILD=$(date -u +%Y%m%d%H%M)   # always increasing, so every upload is accepted
OUT="build/$PLATFORM"
rm -rf "$OUT"; mkdir -p "$OUT"

xcodegen generate >/dev/null

sed "s/__TEAM__/$TEAM/" scripts/ExportOptions.plist > "$OUT/ExportOptions.plist"

xcodebuild -project Akroasi.xcodeproj -scheme Akroasi \
  -destination "generic/platform=$PLATFORM" -configuration Release \
  -archivePath "$OUT/Akroasi.xcarchive" \
  -derivedDataPath "build/DerivedData" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD" \
  archive

xcodebuild -exportArchive \
  -archivePath "$OUT/Akroasi.xcarchive" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates

echo "Uploaded build $BUILD. It appears in TestFlight once Apple finishes processing (usually 5 to 30 minutes)."
