# Claude Code message: Akroasi v2 — search by name, the real look, ship to TestFlight

Written 5 Dec 2026. Run in /Volumes/P310-01/Developer/PodcastApp.

---

Two things in the current TestFlight build are wrong and must be fixed before anything else: a normal person cannot find a podcast, and the app looks plain white instead of the approved dark blue Liquid Glass design. Fix both, test on iPhone, iPad and Mac, and ship new TestFlight builds for iOS and macOS.

Run to the end in one go. Do not stop at checkpoints and do not ask me questions: where the prompt doesn't cover something, pick the simplest option for a non-technical listener and note it in the final report. Stop early only if something would cost money or the same thing has failed twice with no other route. All rules from BUILD_PROMPT_v1.md still apply (everything on the SSD, Apple frameworks only, no tracking, no secrets or team ID committed, one simulator at a time, never disturb another session's simulator). Commit after each section.

## 1. Search by name (the number one requirement)

A user types "No Agenda", "Joe Rogan", a Greek title, or a host/producer name such as "Adam Curry", sees results with artwork, and taps Follow. No keys, no feeds, no setup.

1. Use Apple's public podcast directory, which needs no key: `https://itunes.apple.com/search?media=podcast&entity=podcast&limit=30&term=<query>&country=<cc>`. Each result has `collectionName`, `artistName`, `feedUrl`, `artworkUrl600`, `primaryGenreName`, `trackCount`. It matches show titles and author names. Check the current response shape with a real request before coding against it.
2. Search the user's App Store region, plus `gr` and `us`, in parallel; merge, drop duplicates (by `collectionId`, then `feedUrl`), drop results with no `feedUrl`. Greek text must work (percent-encode UTF-8; test with Greek queries).
3. Search as you type, debounced about 400 ms, cancelling the previous request. Show a spinner, a clear "No podcasts found" state, and a clear offline state.
4. Result row: artwork, title, author, genre, and a Follow button that changes to Following. Tapping the row opens a preview (description and latest episodes, playable before following). Following fetches the feed in the background; the user never sees a URL.
5. The Search tab (iPhone) and "Search" in the sidebar (iPad/Mac) open straight onto the search field. Before the user types, show popular podcasts for their region if Apple's top-podcasts feed is reachable without a key (verify the endpoint first; if not, show a friendly prompt instead). The first-launch empty state on Listen Now and Library has one big "Search for a podcast" button.
6. "Add by RSS link" and "Import OPML" move to a small "More ways to add" row at the bottom of Search and stay in Settings. The Podcast Index key screen stays in Settings as an advanced option only; remove every message telling users to add a key.
7. Privacy: requests go through `PrivacyHTTPClient` (no cookies, generic User-Agent). Add "Podcast search — Apple's podcast directory, sent only what you type" to the Open Source & Privacy screen and PRIVACY.md. Add a Settings toggle "Search Apple's podcast directory", on by default.
8. Tests: unit tests for the response decoder (with a saved fixture) and the merge/de-duplication. Then prove it live in the simulator with a UI test: search "No Agenda" → follow → play an episode; search "Joe Rogan" → result found; search "Adam Curry" → No Agenda appears; one Greek-language query → Greek shows appear and one can be followed and played.

## 1b. Search must be Podcasting 2.0 first (this overrides section 1 where they differ)

Akroasi is a Podcasting 2.0 app in the spirit of Adam Curry's Podcast Index: open source, no tracking, no data collection. So the main directory is the **Podcast Index**, not Apple.

1. **App key, so users never need one.** Register a free Podcast Index API key for the app at https://api.podcastindex.org (sign up in my Chrome with my Meltemi Apps email; the key and secret arrive by email, read them from my inbox). Store them in the git-ignored `Config/Local.xcconfig`, inject them into the app at build time, and add the same values as GitHub Actions secrets only if CI needs them. Never commit them. A user's own key in Settings, if set, replaces the app key.
2. **One search box that finds anything.** For each query, run in parallel and merge into one ranked list, de-duplicated by feed URL / podcast GUID:
   - Podcast Index `search/byterm` (title, author, owner) and `search/bytitle`;
   - Podcast Index `search/byperson` (hosts and **guests** from `podcast:person` tags; returns episodes, so show an "Episodes with <name>" section whose rows play the episode or open its show);
   - Apple's directory from section 1 as a second source, so mainstream shows and Greek-store shows always appear.
   Check each endpoint's current parameters and response in the official API docs before coding. Rank exact and prefix title matches first, then author/producer matches, then person matches.
3. If the Podcast Index key can't be obtained in this run, ship with Apple's directory alone, keep the code path ready, and say so in the final report. Search by name must work in the shipped build either way.
4. Mark shows that support Podcasting 2.0 features in results and on the show page (small badges: Chapters, Transcript, Value, Live). Show a "Value enabled" filter in search.
5. Privacy screen and PRIVACY.md: list both directories, state that only the typed search text is sent, with no account, identifier or history. Confirm again that the app has no analytics, tracking or data collection of any kind, and that the App Store privacy label stays "Data Not Collected".
6. Extra live tests: a guest-name search returns episodes featuring that person; a "Value enabled" search returns shows with `podcast:value`.

## 1c. Value 4 Value, done properly

1. Any show or episode with `podcast:value` gets a clear Boost button on the show page and in Now Playing (not hidden in a tab), a sheet showing who receives what (the splits), an amount picker with my default, and an optional message.
2. Stay non-custodial and third-party-free: hand off to the listener's own Lightning wallet (`lightning:` URI / Lightning address; for keysend-only recipients show the node details to copy), plus the show's `podcast:funding` links. Keep a local boost history on the device.
3. Streaming sats per minute needs an in-app wallet connection; do not fake it. Hide the streaming switch in this build and list it under "still open".

## 1d. Easy to navigate

A first-time user must get from launch to playing a show they searched for in three taps plus typing. Check that path on iPhone, iPad and Mac and remove anything in the way. Every screen reachable in two levels; no technical words (RSS, feed, OPML, API) outside Settings › Advanced.

## 2. Make it look like the approved design

The approved mock-ups are in `docs/design/` (open the HTML files in a browser and screenshot them: `iphone-mockup.html`, `iphone-mockup-tessera-skin.html`, `ipad-mac-mockup.html`). The reference app for the feel is my Tessera Authenticator (source in `~/Tessera`; Kleidi's `GlassBackground` in `../kleidi/apple` is the same family): deep slate-blue background with a soft teal glow from the top, translucent rounded card rows, teal accent, frosted glass controls.

1. Find out why the shipped app looks plain white (most likely the Standard skin on a light system background, where glass has nothing to refract). Fix the cause, not the symptom.
2. The default look for every user is the dark blue one: forced dark colour scheme, slate-blue gradient background on every screen including Settings, sheets and Now Playing, translucent card rows, teal accent. Name it "Aegean". Keep one alternative, "Light", in Settings › Appearance. Remove the old Standard/Simple naming.
3. Liquid Glass must be clearly visible on the control layer on all three platforms: floating mini-player, tab bar, toolbar pills (settings and add grouped in one pill as on Tessera), Now Playing transport controls in a `GlassEffectContainer`, segmented controls, sheets, the Mac/iPad sidebar. Never glass on list rows. Solid fallbacks under Reduce Transparency; check Increase Contrast, Reduce Motion and the largest Dynamic Type size.
4. Match the mock-ups screen by screen: Listen Now, Library (Podcasts by category, Episodes, Clips, Downloads), Now Playing with the Chapters/Transcript/People/Value tabs, Settings, Search, the iPad/Mac split view with the window-wide player bar. Put app screenshots next to mock-up screenshots in `build/screens/compare/` and keep adjusting until spacing, colours, type sizes and control shapes agree. Text contrast at least 4.5:1.
5. Fix anything else that looks unfinished while you are there (empty states, placeholder artwork, clipped text, misaligned rows).

## 3. Test everything again

1. Package tests and both platform builds: all pass, zero warnings.
2. iPhone simulator, then iPad simulator (one at a time, per CLAUDE.md), then the Mac app: rerun the full functional pass from v1 (search, follow, playback, background audio and lock-screen controls, chapters, transcripts, clips, downloads, stations, settings, OPML, sync screens) in the Aegean look, and the appearance pass in both looks with the accessibility settings. Fix every bug found and rerun until a whole pass is clean.

## 4. Ship

1. Bump the version to 0.2.0. Commit and push; CI must be green.
2. `./scripts/testflight.sh` for iOS, then `PLATFORM=macOS ./scripts/testflight.sh`. Wait for both to finish processing in App Store Connect, answer export compliance "No" if asked, and make sure both builds are available to me in the internal testing group.

## Final report (the only message I want)

Build numbers for iOS and macOS and that each is installable; proof of search (screenshots of the No Agenda, Joe Rogan and Greek results); side-by-side comparison screenshot paths for iPhone, iPad and Mac; every bug fixed; every decision you made on my behalf; anything still open.
