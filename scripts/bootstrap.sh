#!/bin/zsh
# Generates the Xcode project, runs the PodcastKit unit tests, and builds the app for iOS Simulator, tvOS Simulator and macOS.
# Run on the Mac:  ./scripts/bootstrap.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null; then
  if command -v brew >/dev/null; then brew install xcodegen
  else echo "Install XcodeGen first: https://github.com/yonaskolb/XcodeGen (brew install xcodegen)"; exit 1; fi
fi

xcodegen generate
echo "== PodcastKit tests (macOS)"
(cd Packages/PodcastKit && swift test --scratch-path ../../build/spm)

echo "== Build for iOS Simulator"
xcodebuild -project Akroasi.xcodeproj -scheme Akroasi \
  -destination 'generic/platform=iOS Simulator' -configuration Debug -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build -quiet

echo "== Build for tvOS Simulator"
xcodebuild -project Akroasi.xcodeproj -scheme Akroasi \
  -destination 'generic/platform=tvOS Simulator' -configuration Debug -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build -quiet

echo "== Build for macOS"
xcodebuild -project Akroasi.xcodeproj -scheme Akroasi \
  -destination 'generic/platform=macOS' -configuration Debug -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build -quiet

echo "All good."
