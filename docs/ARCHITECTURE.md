# Architecture

## Layers

| Layer | Module | Depends on | Notes |
|---|---|---|---|
| Parsing and networking | `PodcastCore` | Foundation | Pure value types. Runs on Linux, so parser tests run anywhere. |
| Persistence | `PodcastStore` | SwiftData, PodcastCore | CloudKit-compatible schema: defaults everywhere, optional relationships, no `.unique`. `LibraryStore` owns de-duplication and ordering. |
| Playback | `PodcastPlayback` | AVFoundation, MediaPlayer | `PlaybackEngine` (observable, main actor) and `DownloadManager` (background URLSession). |
| App | `App/` | SwiftUI | `AppModel` wires the layers; views read observable state. |

## Privacy by construction

All outbound HTTP goes through `PrivacyHTTPClient`: ephemeral session, no cookies, no shared cache, no credentials, a generic or user-chosen User-Agent, and a fixed `Accept-Language`. AVPlayer streams and background downloads set the same User-Agent. The Open Source & Privacy screen lists every request type, and a new request type should not ship without a row there.

## Liquid Glass

Glass is used only on the control layer: the tab bar and its bottom accessory (mini-player), the transport controls in a `GlassEffectContainer`, toolbar pills and sheets. Lists and rows are never glass. In the Simple skin rows are translucent cards, not glass. The system glass respects Reduce Transparency and Increase Contrast; the Simple skin's gradient drops to a solid colour under Reduce Transparency.

## Layout

- iPhone: `TabView` (Listen Now, Library, Stations, Search) with `tabViewBottomAccessory` for the mini-player and a Now Playing sheet.
- iPad and Mac: `NavigationSplitView` with Library sections and shows by category in the sidebar, a glass mini-player over the detail column, and menu commands (Space, ←/→, ⌘←/⌘→, ⌘F, ⌘R).

## Known gaps

- Smart silence skipping and voice boost need an audio-tap pipeline (`MTAudioProcessingTap`); not in this build.
- Value streaming (sats per minute) needs an in-app wallet connection such as Nostr Wallet Connect; boosts currently hand off to the user's wallet app.
- Alternate enclosures are shown; choosing one for playback is next.
