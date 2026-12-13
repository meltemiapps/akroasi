# Claude Code message: Akroasi v1 build (iPhone, iPad + Mac) to TestFlight

Written 5 Dec 2026.

**Where to run it:** on the Mac mini, in Terminal:

    cd /Volumes/P310-01/Developer/PodcastApp && claude

Paste everything below the line.

---

You are finishing the first build of Akroasi, an open-source, privacy-first podcast player. The Swift package (`Packages/PodcastKit`: parser, persistence, playback, with tests) and the SwiftUI app (`App/`) are written but have never been compiled. Your job is to get it building, tested, running and onto TestFlight, without weakening anything.

Rules for the whole build:
- Stop at every CHECKPOINT and wait for my "go".
- Check any command or flag you haven't used in this session with `--help` or the official docs before running it.
- If something fails twice, stop and report.
- **Everything builds on the SSD.** Pass `-derivedDataPath build/DerivedData` to every `xcodebuild`, and `--scratch-path build/spm` to every `swift build`/`swift test`. Nothing in `~/Library/Developer/Xcode/DerivedData`.
- No paid services and no new costs. If anything would cost money, stop and tell me the amount.
- No analytics, crash reporting, ad SDKs or tracking of any kind. **No third-party dependencies at all** (Apple frameworks only, like Tessera).
- Every network request must stay listed on the Open Source & Privacy screen (`App/Sources/Views/Settings/PrivacyView.swift`) and in `PRIVACY.md`.
- Never ask me to type a password into the terminal, and never put secrets or my team ID in the repo.
- Fix compile errors with the smallest change that keeps the design. Do not delete features to make it build; if something can't work on iOS 26 / macOS 26, stop and explain.

## 0. Fixed decisions

- **Name and brand.** Akroasi (Ακρόαση, "listening"). Bundle ID `com.meltemiapps.akroasi`. Display name and bundle ID live only in `Config/Base.xcconfig`. The iCloud container is `iCloud.com.meltemiapps.akroasi`.
- **Licence.** GNU GPL 3.0 or later (changed from MIT in December 2026). Copyright Meltemi Apps Ltd, which also distributes the official App Store builds; contributors grant it that right in CONTRIBUTING.md.
- **Platforms.** iOS/iPadOS 26 and macOS 26, one multiplatform target, SwiftUI + SwiftData, XcodeGen (`project.yml`). The generated `Akroasi.xcodeproj` is not committed. Package and app are in Swift 5 language mode for now; moving to Swift 6 strict concurrency is a later task.
- **Look.** Liquid Glass only on the control layer: tab bar and `tabViewBottomAccessory` mini-player, transport controls in a `GlassEffectContainer`, toolbar pills, sheets. Never on list rows. Never set `UIDesignRequiresCompatibility`. Two skins: Standard and Simple (Tessera's slate-teal look), in `App/Sources/Design/Theme.swift`.
- **Privacy.** App Store label "Data Not Collected". `ITSAppUsesNonExemptEncryption = NO` (HTTPS and Keychain only). Sync is off by default (iCloud or the user's own gPodder server).
- **Reference.** The approved mock-ups are in the "Podcast App – Demo Sample" canvas in Claude. `docs/ARCHITECTURE.md` describes the layers.

## 1. Tooling

1. Check `xcodebuild -version` (needs 26+; Xcode 27 is installed) and `xcodegen --version`. If XcodeGen is missing: `brew install xcodegen`.
2. `swift test --package-path Packages/PodcastKit --scratch-path build/spm`. The core tests (feed parser, Podcasting 2.0 tags, chapters, transcripts, OPML, Podcast Index auth) and the SwiftData store tests must all pass. Fix the code, not the tests, unless a test is plainly wrong; tell me which.

**CHECKPOINT 1:** report the test results and anything you changed.

## 2. Build

1. `xcodegen generate`.
2. Build for the iOS Simulator and for macOS (`CODE_SIGNING_ALLOWED=NO`, `-derivedDataPath build/DerivedData`). Fix every error and warning that points at a real bug.
3. Run on an iPhone simulator. Add a real feed by RSS link (for example `https://feeds.podcastindex.org/pc20.xml`, which uses chapters, transcripts, persons and value tags). Check: playback, lock-screen controls, chapters jump, transcript highlights and taps to seek, Clips, Downloads, Settings, both skins, Reduce Transparency and Dynamic Type.
4. Run the Mac app. Check the sidebar, menu commands (Space, ←/→, ⌘←/⌘→, ⌘F) and the Settings window.

**CHECKPOINT 2:** report what works, what you fixed and screenshots of iPhone (both skins) and Mac.

## 3. App Store Connect

1. In my Chrome (I'm signed in to App Store Connect), create the app: Apps › + › New App. Platforms iOS and macOS, name **Akroasi**, English (UK), bundle ID `com.meltemiapps.akroasi`, SKU `akroasi`, full access. If the bundle ID isn't registered, register it first at developer.apple.com › Identifiers with iCloud (CloudKit, container `iCloud.com.meltemiapps.akroasi`) and Push Notifications.
2. Put my team ID into `Config/Base.xcconfig` `DEVELOPMENT_TEAM` on this machine only. Do not commit it.

**CHECKPOINT 3:** confirm the record exists and show me the bundle ID page.

## 4. TestFlight

1. `./scripts/testflight.sh` (iOS) then `PLATFORM=macOS ./scripts/testflight.sh`. They archive into `build/` and upload with automatic signing; the build number is a UTC timestamp.
2. If iCloud signing fails, ship a local-only build first by pointing `CODE_SIGN_ENTITLEMENTS[sdk=iphone*]` at `App/Support/App-LocalOnly.entitlements`, and tell me.
3. In App Store Connect › TestFlight, add me as an internal tester. Answer export compliance with "No" (standard encryption only) if asked.

**CHECKPOINT 4:** tell me when each build is processed and installable, with the build numbers.

## 5. Repository

Create the public repo `meltemiapps/akroasi`, push `main`, and add a CI workflow modelled on `../epistoli-ios/.github/workflows/ci.yml` (Linux job for `PodcastCore` tests, macOS job on `runs-on: xcode-27` for the package and app build). No secrets in the repo.
