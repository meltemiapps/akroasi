#!/bin/zsh
# Archives the iOS app and uploads it to App Store Connect for TestFlight.
# Needs: Xcode signed in to your developer account (Xcode › Settings › Accounts),
#        DEVELOPMENT_TEAM set in Config/Local.xcconfig (git-ignored),
#        an app record in App Store Connect with the same bundle ID.
# Usage: ./scripts/testflight.sh            (iOS)
#        PLATFORM=macOS ./scripts/testflight.sh
#        PLATFORM=tvOS ./scripts/testflight.sh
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

# tvOS: no Apple TV is registered to the team, so Xcode can't make the development profile an archive is normally
# signed with. The TV app is archived unsigned, signed ad hoc with its entitlements, and the export signs it for the
# App Store (an App Store profile needs no devices). Without the ad hoc step the export would drop iCloud key-value storage.
SIGNING=()
[[ "$PLATFORM" == "tvOS" ]] && SIGNING=(CODE_SIGNING_ALLOWED=NO)

xcodebuild -project Akroasi.xcodeproj -scheme Akroasi \
  -destination "generic/platform=$PLATFORM" -configuration Release \
  -archivePath "$OUT/Akroasi.xcarchive" \
  -derivedDataPath "build/DerivedData" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD" \
  "${SIGNING[@]}" \
  archive

if [[ "$PLATFORM" == "tvOS" ]]; then
  BUNDLE_ID=com.meltemiapps.akroasi
  APP="$OUT/Akroasi.xcarchive/Products/Applications/Akroasi.app"
  sed -e "s/\$(TeamIdentifierPrefix)/$TEAM./g" -e "s/\$(CFBundleIdentifier)/$BUNDLE_ID/g" \
    App/Support/App-tvOS.entitlements > "$OUT/tv.entitlements"
  /usr/libexec/PlistBuddy -c "Add :application-identifier string $TEAM.$BUNDLE_ID" \
    -c "Add :com.apple.developer.team-identifier string $TEAM" "$OUT/tv.entitlements" >/dev/null
  codesign -f -s - --entitlements "$OUT/tv.entitlements" "$APP"

  # Export to disk first and check the signed entitlements; upload only if they are right.
  sed -e 's|<string>upload</string>|<string>export</string>|' "$OUT/ExportOptions.plist" > "$OUT/ExportOptions-local.plist"
  xcodebuild -exportArchive -archivePath "$OUT/Akroasi.xcarchive" -exportOptionsPlist "$OUT/ExportOptions-local.plist" \
    -exportPath "$OUT/local" -allowProvisioningUpdates
  rm -rf "$OUT/ipa"; mkdir -p "$OUT/ipa"; ditto -x -k "$OUT/local/Akroasi.ipa" "$OUT/ipa"
  codesign -d --entitlements - --xml "$OUT/ipa/Payload/Akroasi.app" 2>/dev/null | plutil -convert xml1 -o "$OUT/ipa-entitlements.plist" -
  echo "Exported tvOS entitlements:"; plutil -p "$OUT/ipa-entitlements.plist"
  check() { /usr/libexec/PlistBuddy -c "Print :$1" "$OUT/ipa-entitlements.plist" 2>/dev/null; }
  [[ "$(check com.apple.developer.ubiquity-kvstore-identifier)" == "$TEAM.$BUNDLE_ID" ]] || { echo "iCloud key-value storage missing from the tvOS IPA: not uploading"; exit 1; }
  [[ "$(check application-identifier)" == "$TEAM.$BUNDLE_ID" ]] || { echo "application-identifier wrong in the tvOS IPA: not uploading"; exit 1; }
  [[ "$(check beta-reports-active)" == "true" ]] || { echo "Not an App Store signature (no beta-reports-active): not uploading"; exit 1; }
fi

xcodebuild -exportArchive \
  -archivePath "$OUT/Akroasi.xcarchive" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates

echo "Uploaded build $BUILD. It appears in TestFlight once Apple finishes processing (usually 5 to 30 minutes)."
