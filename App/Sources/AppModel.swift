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
    static let v4vStreamEnabled = "v4v.streamEnabled"
    static let v4vStreamSatsPerMinute = "v4v.streamSatsPerMinute"
    static let v4vWalletURI = "v4v.walletURI"
}

@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let store: LibraryStore
    let http: PrivacyHTTPClient
    let feeds: FeedService
    let downloads: DownloadManager
    let player: PlaybackEngine

    var isRefreshing = false
    var lastMessage: String?
    var showNowPlaying = false
    var showSettings = false
    var transcriptSearchRequested = false
    /// Bumped after library changes so views that call `store` directly re-read.
    var libraryVersion = 0

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            SettingsKey.defaultSpeed: 1.0, SettingsKey.skipBack: 15.0, SettingsKey.skipForward: 30.0,
            SettingsKey.autoPlayNext: true, SettingsKey.removeAfterPlayed: true,
            SettingsKey.v4vBoostSats: 1000, SettingsKey.v4vStreamSatsPerMinute: 10,
            SettingsKey.skin: Skin.standard.rawValue
        ])
        container = PodcastSchema.makeContainer(iCloud: defaults.bool(forKey: SettingsKey.iCloudSync))
        store = LibraryStore(context: container.mainContext)
        let mode = PrivacyHTTPClient.UserAgent(rawValue: defaults.string(forKey: SettingsKey.userAgentMode) ?? "") ?? .generic
        http = PrivacyHTTPClient(userAgent: mode, customUserAgent: defaults.string(forKey: SettingsKey.customUserAgent) ?? "")
        feeds = FeedService(http: http)
        downloads = DownloadManager()
        player = PlaybackEngine(store: store, feeds: feeds, downloads: downloads)
        applyPlaybackSettings()

        downloads.onFinished = { [weak self] key, fileName in
            guard let self, let ep = self.store.episode(key: key) else { return }
            ep.localFileName = fileName
            ep.downloadState = fileName == nil ? .failed : .downloaded
            try? self.store.context.save()
            self.libraryVersion += 1
        }
    }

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
    }

    private func autoDownloadNewEpisodes() {
        for show in store.allShows() where show.autoDownload {
            for ep in (show.episodes ?? []).sorted(by: { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }).prefix(2)
            where !ep.isPlayed && ep.downloadState == .none {
                downloads.download(ep)
            }
        }
    }

    // MARK: Episodes

    func play(_ episode: Episode, from start: TimeInterval? = nil, until end: TimeInterval? = nil) {
        player.play(episode, from: start, until: end)
    }

    func markPlayed(_ episode: Episode, _ played: Bool) {
        store.setPlayed(episode, played)
        if played, UserDefaults.standard.bool(forKey: SettingsKey.removeAfterPlayed) { downloads.remove(episode) }
        libraryVersion += 1
    }

    // MARK: OPML

    struct OPMLImportResult {
        var added = 0, failed = 0, alreadyFollowed = 0, unreadable = false

        var message: String {
            if unreadable { return "That file isn't a readable OPML subscription list." }
            var parts = ["Imported \(added) \(added == 1 ? "show" : "shows")"]
            if alreadyFollowed > 0 { parts.append("\(alreadyFollowed) already in your library") }
            if failed > 0 { parts.append("\(failed) couldn't be reached") }
            return parts.joined(separator: ", ") + "."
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
            lastMessage = "Sync with your server failed. Check the address and password in Settings."
        }
    }
}
