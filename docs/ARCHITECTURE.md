# Architecture

## Layers

| Layer | Module | Depends on | Notes |
|---|---|---|---|
| Parsing and networking | `PodcastCore` | Foundation | Pure value types. Runs on Linux, so parser tests run anywhere. |
| Persistence | `PodcastStore` | SwiftData, PodcastCore | CloudKit-compatible schema: defaults everywhere, optional relationships, no `.unique`. `LibraryStore` owns de-duplication and ordering. |
| Playback | `PodcastPlayback` | AVFoundation, MediaPlayer | `PlaybackEngine` (observable, main actor) and `DownloadManager` (background URLSession; not on tvOS). |
| App | `App/` | SwiftUI | `AppModel` wires the layers; views read observable state. |

## Privacy by construction

All outbound HTTP goes through `PrivacyHTTPClient`: ephemeral session, no cookies, no shared cache, no credentials, a generic or user-chosen User-Agent, and a fixed `Accept-Language`. AVPlayer streams and background downloads set the same User-Agent. The Open Source & Privacy screen lists every request type, and a new request type should not ship without a row there.

## Liquid Glass

Glass is used only on the control layer: the tab bar and its bottom accessory (mini-player), the transport controls in a `GlassEffectContainer`, toolbar pills and sheets. Lists and rows are never glass. In the Simple skin rows are translucent cards, not glass. The system glass respects Reduce Transparency and Increase Contrast; the Simple skin's gradient drops to a solid colour under Reduce Transparency.

## Layout

- iPhone: `TabView` (Listen Now, Library, Stations, Search) with `tabViewBottomAccessory` for the mini-player and a Now Playing sheet.
- iPad and Mac: `NavigationSplitView` with Library sections and shows by category in the sidebar, a glass mini-player over the detail column, and menu commands (Space, ←/→, ⌘←/⌘→, ⌘F, ⌘R).

## tvOS (v1.1)

Apple TV is a destination of the same app target (same bundle ID, universal purchase), with its own shell in `App/Sources/TV`; the iPhone, iPad and Mac views (`App/Sources/Views`) are not compiled for it.

- **Streaming only.** `DownloadManager` and download UI are compiled out (`#if !os(tvOS)`). The audio session uses the `.playback` category, as on iOS.
- **No WebKit.** Show notes go through `HTMLText` (PodcastCore, pure Swift) to plain text.
- **Library manifest.** `LibraryManifest` (PodcastCore) is a compact, versioned copy of the library: subscriptions with per-show speed and trims, Up Next, and up to 200 resume points. `ManifestStore` (PodcastStore) keeps it in `UserDefaults` and mirrors it to iCloud key-value storage; writes are debounced by 2 s and `LibraryStore.onChange` triggers them on every platform. Merging unions subscriptions, keeps the newest resume point per episode and takes Up Next from the newer manifest.
- **Source of record on tvOS.** tvOS keeps SwiftData in Caches, which the system may purge. At launch, and whenever another device changes the manifest, `LibraryRebuild` follows any show the manifest lists that the Apple TV lacks (feeds through `PrivacyHTTPClient`, four at a time, stored under the manifest's URL so episode keys match) and then restores speeds, trims, resume points and Up Next. It is idempotent.
- **When it syncs.** iPhone, iPad and Mac mirror the manifest only when the listener has turned on iCloud sync (off by default). Apple TV mirrors whenever it is signed in to iCloud.
- **Milestones.** 1: platform, manifest, rebuild, minimal shell (this). 3: real focus UI and the tvOS app icon (`ASSETCATALOG_COMPILER_APPICON_NAME` is empty for tvOS until then). 4: boosts as a QR code (wallet hand-off has no target on Apple TV).

## Known gaps

- Smart silence skipping and voice boost need an audio-tap pipeline (`MTAudioProcessingTap`); not in this build.
- Value streaming (sats per minute) needs an in-app wallet connection such as Nostr Wallet Connect; boosts currently hand off to the user's wallet app.
- Alternate enclosures are shown; choosing one for playback is next.
