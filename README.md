# Akroasi

An open-source, privacy-first podcast player for iPhone, iPad and Mac. No accounts, no tracking, no servers of ours. Built only on Apple's frameworks.

- **Platforms:** iOS 26, iPadOS 26, macOS 26 (Liquid Glass)
- **Licence:** [MIT](LICENSE)
- **Privacy:** [PRIVACY.md](PRIVACY.md) · **Terms:** [TERMS.md](TERMS.md)

## What it does

- Follow any podcast by its RSS link, import and export OPML, optional Podcast Index search with your own key
- Library by category, with Episodes, Clips and Downloads
- Background playback with lock screen and Control Center controls, per-show speed, intro and outro skipping, sleep timer, Up Next
- Podcasting 2.0: chapters (with artwork and links), synced transcripts (SRT, VTT, JSON; HTML unsynced) with tap-to-seek and search, soundbites, people, location, value splits (non-custodial hand-off to your wallet), alternate enclosures, funding, `podcast:locked`, `podcast:guid`
- Two skins: Standard, and Simple (a calm slate-teal look modelled on Tessera)
- Optional sync: iCloud (your private CloudKit database) or your own gPodder-compatible server

## Project layout

```
App/                      SwiftUI app (iOS + macOS, one target)
  Sources/                AppModel, design system, views
  Resources/              Assets, legal documents, privacy manifest
  Support/                Entitlements
Packages/PodcastKit/      Swift package
  PodcastCore             Feed, Podcasting 2.0, chapters, transcripts, OPML, privacy HTTP client (Foundation only)
  PodcastStore            SwiftData models and LibraryStore
  PodcastPlayback         AVFoundation engine, remote commands, background downloads
  Tests/                  Parser, sync and persistence tests (Swift Testing)
Config/Base.xcconfig      App name and bundle ID (team goes in git-ignored Config/Local.xcconfig)
project.yml               XcodeGen spec
scripts/                  bootstrap.sh, testflight.sh
docs/                     Architecture and release notes
```

## Build

```sh
brew install xcodegen          # once
./scripts/bootstrap.sh         # generate project, run tests, build for iOS Simulator and macOS
open Akroasi.xcodeproj
```

`APP_DISPLAY_NAME` and `PRODUCT_BUNDLE_IDENTIFIER` are in `Config/Base.xcconfig`. To sign, create `Config/Local.xcconfig` (git-ignored) containing `DEVELOPMENT_TEAM = <your team ID>`.

## TestFlight

See [docs/TESTFLIGHT.md](docs/TESTFLIGHT.md).

## Contributing

Pull requests are welcome. Two rules are not negotiable: no third-party SDKs, and no network request that isn't listed on the app's Open Source & Privacy screen.
