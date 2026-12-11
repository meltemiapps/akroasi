import Foundation
import SwiftUI
import SwiftData
import Observation
import PodcastCore
import PodcastStore
import PodcastPlayback

/// Keys for settings kept in UserDefaults. Nothing here identifies the user.
enum SettingsKey {
    static let skin = "skin"
    static let iCloudSync = "sync.icloud"
    static let userAgentMode = "privacy.userAgentMode"
    static let customUserAgent = "privacy.customUserAgent"
    static let defaultSpeed = "playback.defaultSpeed"
    static let skipBack = "playback.skipBack"
    static let skipForward = "playback.skipForward"
    static let autoPlayNext = "playback.autoPlayNext"
    static let removeAfterPlayed = "downloads.removeAfterPlayed"
    static let podcastIndexKey = "directory.podcastIndexKey"
    static let podcastIndexBase = "directory.podcastIndexBase"
    static let gpodderServer = "sync.gpodder.server"
    static let gpodderUser = "sync.gpodder.user"
    static let gpodderEnabled = "sync.gpodder.enabled"
    static let gpodderSince = "sync.gpodder.since"
    static let v4vBoostSats = "v4v.boostSats"
    static let v4vWalletURI = "v4v.walletURI"
    static let v4vBoostHistory = "v4v.boostHistory"
    static let appleDirectory = "directory.apple"
    /// Create captions automatically for downloaded episodes without a transcript (off by default).
    static let autoCaptions = "captions.auto"
}

/// One boost the listener handed to their wallet. Kept only on this device.
struct BoostRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var date: Date
    var showTitle: String
    var episodeTitle: String
    var sats: Int
    var message: String
    var recipient: String
}

@MainActor
@Observable
final class AppModel {
    /// The one model. Shared so App Intents (which may launch the app in the background) reach the same library
    /// and player as the interface.
    static let shared = AppModel()

    let container: ModelContainer
    let store: LibraryStore
    let http: PrivacyHTTPClient
    let feeds: FeedService
    #if !os(tvOS)
    let downloads: DownloadManager
    #endif
    let player: PlaybackEngine
    /// The library manifest in UserDefaults and, when the device is signed in to iCloud, iCloud key-value storage.
    /// Every device publishes its library to it; on Apple TV it is the source of record.
    let manifests: ManifestStore
    #if os(iOS)
    /// The widgets' and the Watch's view of the library (App Group container).
    let snapshots: SnapshotPublisher
    #endif
    #if os(iOS)
    /// The Apple Watch remote (WatchConnectivity).
    @ObservationIgnored private(set) lazy var watch = WatchBridge(model: self)
    #endif
    #if os(iOS) || os(macOS)
    /// On-device captions for episodes without a publisher transcript.
    @ObservationIgnored private(set) lazy var captions = CaptionService(model: self)
    #endif
    /// True while Apple TV is following the shows from the manifest.
    var isRebuilding = false

    var isRefreshing = false
    var lastMessage: String?
    var showNowPlaying = false
    var showSettings = false
    var transcriptSearchRequested = false
    /// Set to switch to Search (the tab on iPhone, the sidebar item on iPad and Mac).
    var searchRequested = false
    /// Feeds being followed from search right now, by `DirectorySearch.feedKey`.
    var followInFlight = Set<String>()
    /// Unfollowed shows opened from search live here, in memory, so their episodes can be played before following.
    @ObservationIgnored private(set) lazy var previewStore = LibraryStore(context: ModelContext(PodcastSchema.makeContainer(iCloud: false, inMemory: true)))
    /// Bumped after library changes so views that call `store` directly re-read.
    var libraryVersion = 0

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            SettingsKey.defaultSpeed: 1.0, SettingsKey.skipBack: 15.0, SettingsKey.skipForward: 30.0,
            SettingsKey.autoPlayNext: true, SettingsKey.removeAfterPlayed: true,
            SettingsKey.v4vBoostSats: 1000,
            SettingsKey.skin: Skin.aegean.rawValue, SettingsKey.appleDirectory: true
        ])
        #if DEBUG
        // Screenshot mode: fictional shows in a library that lives only in memory (see SampleLibrary.swift).
        if SampleLibrary.isActive { SampleLibrary.install() }
        if OfflineSimulation.isActive { OfflineSimulation.install() }
        container = SampleLibrary.isActive
            ? PodcastSchema.makeContainer(iCloud: false, inMemory: true)
            : PodcastSchema.makeContainer(iCloud: defaults.bool(forKey: SettingsKey.iCloudSync))
        #else
        container = PodcastSchema.makeContainer(iCloud: defaults.bool(forKey: SettingsKey.iCloudSync))
        #endif
        store = LibraryStore(context: container.mainContext)
        let mode = PrivacyHTTPClient.UserAgent(rawValue: defaults.string(forKey: SettingsKey.userAgentMode) ?? "") ?? .generic
        http = PrivacyHTTPClient(userAgent: mode, customUserAgent: defaults.string(forKey: SettingsKey.customUserAgent) ?? "")
        feeds = FeedService(http: http)
        #if os(tvOS)
        player = PlaybackEngine(store: store, feeds: feeds)
        #else
        downloads = DownloadManager()
        player = PlaybackEngine(store: store, feeds: feeds, downloads: downloads)
        #endif
        #if DEBUG
        // The sample library is for screenshots: it never reads or writes the real manifest.
        manifests = SampleLibrary.isActive ? ManifestStore(defaults: UserDefaults(suiteName: "AkroasiSampleManifest") ?? .standard, cloud: nil)
                                           : ManifestStore(cloud: Self.manifestCloud)
        #else
        manifests = ManifestStore(cloud: Self.manifestCloud)
        #endif
        #if os(iOS)
        snapshots = SnapshotPublisher(store: store, player: player, http: http)
        #endif
        applyPlaybackSettings()
        // UI test runs pass `-AkroasiMuted YES` so playback is silent.
        player.isMuted = defaults.bool(forKey: "AkroasiMuted")

        // Bring back the last episode in progress, paused, so the player bar is there after a relaunch.
        if let last = store.episodes(.inProgress, limit: 50).max(by: { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }) {
            player.restore(last)
        }

        #if DEBUG
        if SampleLibrary.isActive { Task { await SampleLibrary.seed(self) } }
        #endif

        #if !os(tvOS)
        downloads.onFinished = { [weak self] key, fileName in
            guard let self, let ep = self.store.episode(key: key) else { return }
            ep.localFileName = fileName
            ep.downloadState = fileName == nil ? .failed : .downloaded
            try? self.store.context.save()
            self.libraryVersion += 1
            if fileName != nil { self.captions.downloadFinished(ep) }
        }
        #endif

        // Library changes publish to the manifest (debounced). Not during an Apple TV rebuild: until it finishes,
        // the half-built library (no Up Next yet) must not overwrite the manifest it is being built from.
        let store = self.store
        manifests.source = { store.manifest() }
        store.onChange = { [weak self] in
            guard let self else { return }
            #if os(iOS)
            self.snapshots.schedule()
            #endif
            guard !self.isRebuilding else { return }
            self.manifests.scheduleWrite()
        }
        #if os(iOS) || os(macOS)
        player.onStateChange = { [weak self] in
            guard let self else { return }
            #if os(iOS)
            self.snapshots.schedule()
            #endif
            self.captions.episodeChanged(to: self.player.episode?.key)
        }
        #endif
        #if os(iOS)
        snapshots.onPublish = { [weak self] in self?.watch.send($0) }
        watch.activate()
        snapshots.schedule()
        #endif
        store.onUnsubscribe = { [weak self] feedURL in self?.manifests.recordRemoval(feedURL: feedURL) }
        #if os(tvOS)
        manifests.onExternalChange = { [weak self] m in
            Task { await self?.applyManifest(m) }
        }
        #else
        // From Apple TV (or another device): resume points, finished episodes and unfollows. Shows and Up Next
        // already sync here through iCloud sync, so they are not rebuilt from the manifest.
        manifests.onExternalChange = { [weak self] m in
            guard let self else { return }
            self.store.applyManifestState(m, includeQueue: false)
            self.libraryVersion += 1
        }
        // Publish the existing library once at launch, so a library from before the manifest existed reaches it.
        manifests.scheduleWrite()
        #endif
    }

    // MARK: Library manifest

    /// Where the manifest is mirrored. On iPhone, iPad and Mac only when the listener has turned on iCloud sync
    /// (off by default, as the privacy screen promises); Apple TV has no library of its own to keep, so there it
    /// follows the Apple TV's iCloud sign-in. Either way nothing is sent when the device is not signed in to iCloud.
    static var manifestCloud: NSUbiquitousKeyValueStore? {
        #if os(tvOS)
        ManifestStore.availableCloudStore()
        #else
        UserDefaults.standard.bool(forKey: SettingsKey.iCloudSync) ? ManifestStore.availableCloudStore() : nil
        #endif
    }

    #if os(tvOS)
    @ObservationIgnored private var pendingManifest: LibraryManifest?

    /// At launch: if this Apple TV has no library yet but the manifest lists shows, follow them, then restore
    /// Up Next and resume points. Otherwise just bring the library in line with the manifest.
    func rebuildFromManifestIfNeeded() async {
        await applyManifest(manifests.manifest)
    }

    /// Follows shows the manifest lists that this Apple TV does not have (four feeds at a time, through the
    /// privacy client), then applies speeds, trims, resume points and Up Next. Safe to call repeatedly.
    func applyManifest(_ m: LibraryManifest) async {
        guard !m.isEmpty else { return }
        // A change that lands mid-rebuild is applied straight after it.
        guard !isRebuilding else { pendingManifest = m; return }
        isRebuilding = true
        defer {
            isRebuilding = false
            libraryVersion += 1
            manifests.scheduleWrite() // the rebuilt library, merged with the manifest, once
            if let next = pendingManifest { pendingManifest = nil; Task { await applyManifest(next) } }
        }
        let feeds = self.feeds
        let result = await LibraryRebuild(store: store) { url in
            guard case let .updated(feed, validators, _) = try await feeds.fetchFeed(url) else { throw URLError(.cannotParseResponse) }
            return (feed, validators)
        }.run(m)
        // Shows that failed stay in the manifest and are tried again at the next launch or change.
        if !result.failed.isEmpty {
            lastMessage = String(localized: "\(result.failed.count) couldn't be reached", comment: "OPML import result: shows that failed; plural by count")
        }
    }
    #endif

    func applyPlaybackSettings() {
        let d = UserDefaults.standard
        player.defaultRate = Float(d.double(forKey: SettingsKey.defaultSpeed))
        player.skipBackSeconds = d.double(forKey: SettingsKey.skipBack)
        player.skipForwardSeconds = d.double(forKey: SettingsKey.skipForward)
        player.autoPlayNext = d.bool(forKey: SettingsKey.autoPlayNext)
    }

    func applyPrivacySettings() {
        let d = UserDefaults.standard
        http.userAgentMode = PrivacyHTTPClient.UserAgent(rawValue: d.string(forKey: SettingsKey.userAgentMode) ?? "") ?? .generic
        http.customUserAgent = d.string(forKey: SettingsKey.customUserAgent) ?? ""
    }

    // MARK: Subscriptions

    /// Fetches a feed and subscribes. Accepts feed URLs, `podcast://`, `feed://` and `itpc://` links.
    @discardableResult
    func subscribe(to raw: String) async throws -> Show {
        guard let url = Self.normaliseFeedURL(raw) else { throw URLError(.badURL) }
        guard case let .updated(feed, validators, finalURL) = try await feeds.fetchFeed(url) else { throw URLError(.cannotParseResponse) }
        let show = store.subscribe(feedURL: finalURL, feed: feed, validators: validators)
        libraryVersion += 1
        return show
    }

    func preview(_ raw: String) async throws -> ParsedFeed {
        guard let url = Self.normaliseFeedURL(raw) else { throw URLError(.badURL) }
        guard case let .updated(feed, _, _) = try await feeds.fetchFeed(url) else { throw URLError(.cannotParseResponse) }
        return feed
    }

    static func normaliseFeedURL(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for scheme in ["podcast://", "feed://", "itpc://", "pcast://"] where s.lowercased().hasPrefix(scheme) {
            s = "https://" + s.dropFirst(scheme.count)
        }
        if !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false; libraryVersion += 1 }
        let shows = store.allShows()
        // Child tasks carry the index, not the Show: SwiftData models must stay on the main actor.
        await withTaskGroup(of: (Int, FeedService.FeedResult?).self) { group in
            for (index, show) in shows.enumerated() {
                guard let url = show.feedURL else { continue }
                let validators = PrivacyHTTPClient.Validators(etag: show.etag, lastModified: show.lastModified)
                let feeds = self.feeds
                group.addTask { (index, try? await feeds.fetchFeed(url, validators: validators)) }
            }
            for await (index, result) in group {
                if case let .updated(feed, v, _)? = result { store.apply(feed, to: shows[index], validators: v) }
            }
        }
        autoDownloadNewEpisodes()
        await syncWithGPodderIfEnabled()
        #if !os(tvOS)
        AkroasiShortcuts.updateAppShortcutParameters() // Siri learns the shows and stations by name
        #endif
    }

    private func autoDownloadNewEpisodes() {
        #if !os(tvOS)
        for show in store.allShows() where show.autoDownload {
            for ep in (show.episodes ?? []).sorted(by: { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }).prefix(2)
            where !ep.isPlayed && ep.downloadState == .none {
                downloads.download(ep)
            }
        }
        #endif
    }

    // MARK: Directory search

    /// Podcast Index credentials: the listener's own key from Settings if set, otherwise the app key injected at
    /// build time from the git-ignored Config/Local.xcconfig (empty in builds without one).
    var podcastIndexCredentials: PodcastIndexClient.Credentials? {
        let d = UserDefaults.standard
        let base = d.string(forKey: SettingsKey.podcastIndexBase).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            ?? URL(string: "https://api.podcastindex.org/api/1.0")!
        if let key = d.string(forKey: SettingsKey.podcastIndexKey), !key.isEmpty, let secret = Keychain.read("podcastindex.secret") {
            return .init(apiKey: key, apiSecret: secret, baseURL: base)
        }
        let info = Bundle.main.infoDictionary
        if let key = info?["AkroasiPodcastIndexKey"] as? String, let secret = info?["AkroasiPodcastIndexSecret"] as? String,
           !key.isEmpty, !secret.isEmpty, !key.hasPrefix("$(") {
            return .init(apiKey: key, apiSecret: secret, baseURL: base)
        }
        return nil
    }

    /// The App Store region of this device, then Greece and the US, so Greek and mainstream shows always appear.
    /// A Spanish, Italian or French device also searches that language's storefronts (Spanish: Spain and Mexico).
    /// Duplicates are dropped by `DirectoryService`.
    static var searchCountries: [String] {
        var countries = [Locale.current.region?.identifier ?? "us", "gr", "us"]
        switch Locale.current.language.languageCode?.identifier {
        case "es": countries += ["es", "mx"]
        case "it": countries += ["it"]
        case "fr": countries += ["fr"]
        default: break
        }
        return countries
    }

    var directory: DirectoryService {
        let apple = UserDefaults.standard.bool(forKey: SettingsKey.appleDirectory) ? AppleDirectoryClient(http: http) : nil
        return DirectoryService(apple: apple, index: podcastIndexCredentials.map { PodcastIndexClient(credentials: $0, http: http) },
                                countries: Self.searchCountries)
    }

    func isFollowing(_ feedURL: URL) -> Bool {
        let key = DirectorySearch.feedKey(feedURL)
        let _ = libraryVersion
        return store.allShows().contains { $0.feedURL.map(DirectorySearch.feedKey) == key }
    }

    /// Follows a directory result in the background; the listener never sees the feed address.
    func follow(_ feedURL: URL) {
        let key = DirectorySearch.feedKey(feedURL)
        guard !followInFlight.contains(key), !isFollowing(feedURL) else { return }
        followInFlight.insert(key)
        Task {
            defer { followInFlight.remove(key) }
            if (try? await subscribe(to: feedURL.absoluteString)) == nil {
                lastMessage = String(localized: "Couldn't reach this podcast right now. Try again in a moment.")
            }
        }
    }

    /// The followed show for a feed, if any.
    func followedShow(_ feedURL: URL) -> Show? {
        let key = DirectorySearch.feedKey(feedURL)
        return store.allShows().first { $0.feedURL.map(DirectorySearch.feedKey) == key }
    }

    /// Plays an episode of a show the listener hasn't followed (or has: then the library copy is used).
    func playPreview(feed: ParsedFeed, feedURL: URL, guid: String) {
        if let show = followedShow(feedURL), let ep = (show.episodes ?? []).first(where: { $0.guid == guid }) {
            play(ep); return
        }
        let show = previewStore.subscribe(feedURL: feedURL, feed: feed)
        if let ep = (show.episodes ?? []).first(where: { $0.guid == guid }) { play(ep) }
    }

    /// Plays an episode found by a person search: fetches its show's feed first.
    func playPersonEpisode(_ e: PersonEpisode) async {
        guard let feed = try? await preview(e.feedURL.absoluteString) else {
            lastMessage = String(localized: "Couldn't reach this podcast right now."); return
        }
        let guid = feed.episodes.first { $0.guid == e.guid || $0.enclosure?.url == e.enclosureURL }?.guid ?? e.guid
        playPreview(feed: feed, feedURL: e.feedURL, guid: guid)
    }

    // MARK: Value 4 Value

    var boostHistory: [BoostRecord] {
        get {
            let _ = libraryVersion
            return (UserDefaults.standard.data(forKey: SettingsKey.v4vBoostHistory)).flatMap { try? JSONDecoder().decode([BoostRecord].self, from: $0) } ?? []
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(Array(newValue.prefix(200))), forKey: SettingsKey.v4vBoostHistory)
            libraryVersion += 1
        }
    }

    // MARK: Episodes

    func play(_ episode: Episode, from start: TimeInterval? = nil, until end: TimeInterval? = nil) {
        player.play(episode, from: start, until: end)
    }

    func markPlayed(_ episode: Episode, _ played: Bool) {
        store.setPlayed(episode, played)
        #if !os(tvOS)
        if played, UserDefaults.standard.bool(forKey: SettingsKey.removeAfterPlayed) { downloads.remove(episode) }
        #endif
        libraryVersion += 1
    }

    // MARK: OPML

    struct OPMLImportResult {
        var added = 0, failed = 0, alreadyFollowed = 0, unreadable = false

        var message: String {
            if unreadable { return String(localized: "That file isn't a subscription list. Export it again from your other app and choose the new file.") }
            var parts = [String(localized: "Imported \(added) shows", comment: "OPML import result; plural by count")]
            if alreadyFollowed > 0 { parts.append(String(localized: "\(alreadyFollowed) already in your library", comment: "OPML import result: shows already followed; plural by count")) }
            if failed > 0 { parts.append(String(localized: "\(failed) couldn't be reached", comment: "OPML import result: shows that failed; plural by count")) }
            return parts.formatted(.list(type: .and))
        }
    }

    func importOPML(_ data: Data) async -> OPMLImportResult {
        guard let all = try? OPML.parse(data: data), let outlines = try? store.newOutlines(fromOPML: data) else {
            return OPMLImportResult(unreadable: true)
        }
        var r = OPMLImportResult(alreadyFollowed: all.count - outlines.count)
        for o in outlines {
            if (try? await subscribe(to: o.feedURL.absoluteString)) != nil { r.added += 1 } else { r.failed += 1 }
        }
        return r
    }

    // MARK: Self-hosted sync (gPodder API)

    func syncWithGPodderIfEnabled() async {
        let d = UserDefaults.standard
        guard d.bool(forKey: SettingsKey.gpodderEnabled),
              let server = d.string(forKey: SettingsKey.gpodderServer).flatMap(URL.init(string:)),
              let user = d.string(forKey: SettingsKey.gpodderUser),
              let password = Keychain.read("gpodder.\(user)") else { return }
        let client = GPodderSyncClient(account: .init(server: server, username: user), password: password)
        let since = d.integer(forKey: SettingsKey.gpodderSince)
        do {
            let changes = try await client.subscriptionChanges(since: since)
            for url in changes.add where store.show(feedURL: URL(string: url) ?? server) == nil {
                _ = try? await subscribe(to: url)
            }
            let local = store.allShows().map(\.feedURLString)
            try await client.uploadSubscriptionChanges(add: local, remove: [])
            let (actions, ts) = try await client.episodeActions(since: since)
            for a in actions where a.action == "play" {
                if let pos = a.position, let ep = store.episodes(.all, limit: 1000).first(where: { $0.enclosureURLString == a.episode }), Double(pos) > ep.position {
                    ep.position = Double(pos)
                }
            }
            let now = GPodderSyncClient.timestamp(Date())
            let mine = store.episodes(.inProgress).map {
                GPodderSyncClient.EpisodeAction(podcast: $0.show?.feedURLString ?? "", episode: $0.enclosureURLString, guid: $0.guid,
                                                action: "play", timestamp: now, started: 0, position: Int($0.position), total: Int($0.duration))
            }
            try await client.uploadEpisodeActions(mine)
            d.set(max(ts, changes.timestamp), forKey: SettingsKey.gpodderSince)
        } catch {
            lastMessage = String(localized: "Sync with your server failed. Check the address and password in Settings.")
        }
    }
}
