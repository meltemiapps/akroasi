import Foundation

/// A compact copy of the listener's library, small enough for iCloud key-value storage (1 MB in all):
/// what they follow, Up Next and where they stopped. Episodes, artwork and show notes are not in it; a device
/// rebuilds those from the feeds themselves.
///
/// Encoded as JSON with one- or two-letter keys and dates in whole seconds since 1970.
/// Use `encoded()` and `decode(_:)`: they apply the date format and migrate older schema versions.
public struct LibraryManifest: Codable, Equatable, Sendable {
    /// Version 1 listed subscriptions as bare feed-URL strings. Version 2 adds the GUID, date added and
    /// per-show speed and trims. Version 3 adds unfollows (`removed`) and finished episodes, so both reach every device.
    public static let currentSchemaVersion = 3
    /// Unfollows are kept this long, long enough for every device to have seen them, then dropped.
    public static let removalRetention: TimeInterval = 90 * 86_400
    /// Unfollows kept at most.
    public static let maxRemovals = 300
    /// Resume points kept: the most recently updated ones.
    public static let maxPositions = 200

    public var schemaVersion: Int
    /// When this manifest last changed. The newer manifest's queue wins a merge.
    public var updatedAt: Date
    public var subscriptions: [Subscription]
    public var queue: [EpisodeRef]
    public var positions: [Position]
    /// Shows the listener unfollowed, and when. A show followed again later than its unfollow is kept.
    public var removed: [Removal]

    public init(updatedAt: Date = Date(), subscriptions: [Subscription] = [], queue: [EpisodeRef] = [], positions: [Position] = [],
                removed: [Removal] = []) {
        self.schemaVersion = Self.currentSchemaVersion
        self.updatedAt = updatedAt
        self.subscriptions = subscriptions
        self.queue = queue
        self.positions = positions
        self.removed = removed
        capPositions()
    }

    public var isEmpty: Bool { subscriptions.isEmpty && queue.isEmpty && positions.isEmpty && removed.isEmpty }

    /// Records an unfollow and drops the show from `subscriptions`.
    public mutating func recordRemoval(feedURL: String, at date: Date = Date()) {
        let k = feedURL.lowercased()
        removed.removeAll { $0.feedURL.lowercased() == k }
        removed.append(Removal(feedURL: feedURL, removedAt: date))
        subscriptions.removeAll { $0.feedURL.lowercased() == k }
    }

    // MARK: Parts

    public struct Subscription: Codable, Equatable, Sendable {
        public var feedURL: String
        public var podcastGUID: String?
        public var addedAt: Date
        /// 0 = the app default.
        public var playbackSpeed: Double
        public var skipIntroSeconds: Double
        public var skipOutroSeconds: Double
        /// Starred by the listener. Optional in the JSON (written only when true), so schema 3 still applies.
        public var isFavourite: Bool

        public init(feedURL: String, podcastGUID: String? = nil, addedAt: Date, playbackSpeed: Double = 0,
                    skipIntroSeconds: Double = 0, skipOutroSeconds: Double = 0, isFavourite: Bool = false) {
            self.feedURL = feedURL; self.podcastGUID = podcastGUID; self.addedAt = addedAt
            self.playbackSpeed = playbackSpeed; self.skipIntroSeconds = skipIntroSeconds; self.skipOutroSeconds = skipOutroSeconds
            self.isFavourite = isFavourite
        }

        enum CodingKeys: String, CodingKey {
            case feedURL = "f", podcastGUID = "g", addedAt = "a", playbackSpeed = "s", skipIntroSeconds = "i", skipOutroSeconds = "o", isFavourite = "fav"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            feedURL = try c.decode(String.self, forKey: .feedURL)
            podcastGUID = try c.decodeIfPresent(String.self, forKey: .podcastGUID)
            addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
            playbackSpeed = try c.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 0
            skipIntroSeconds = try c.decodeIfPresent(Double.self, forKey: .skipIntroSeconds) ?? 0
            skipOutroSeconds = try c.decodeIfPresent(Double.self, forKey: .skipOutroSeconds) ?? 0
            isFavourite = try c.decodeIfPresent(Bool.self, forKey: .isFavourite) ?? false
        }

        // Defaults are left out, which keeps a typical subscription to its URL and date.
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(feedURL, forKey: .feedURL)
            try c.encodeIfPresent(podcastGUID, forKey: .podcastGUID)
            try c.encode(addedAt, forKey: .addedAt)
            if playbackSpeed != 0 { try c.encode(playbackSpeed, forKey: .playbackSpeed) }
            if skipIntroSeconds != 0 { try c.encode(skipIntroSeconds, forKey: .skipIntroSeconds) }
            if skipOutroSeconds != 0 { try c.encode(skipOutroSeconds, forKey: .skipOutroSeconds) }
            if isFavourite { try c.encode(true, forKey: .isFavourite) }
        }
    }

    /// An episode, by its show's feed URL and its GUID (the feed parser falls back to the enclosure URL when an
    /// item has no GUID). `key` matches `Episode.key` in PodcastStore.
    public struct EpisodeRef: Codable, Hashable, Sendable {
        public var feedURL: String
        public var episodeID: String

        public init(feedURL: String, episodeID: String) { self.feedURL = feedURL; self.episodeID = episodeID }
        public var key: String { "\(feedURL)|\(episodeID)" }

        enum CodingKeys: String, CodingKey { case feedURL = "f", episodeID = "e" }
    }

    /// Where the listener stopped in an episode, or that they finished it (`finished`, seconds then unused).
    public struct Position: Codable, Equatable, Sendable {
        public var episode: EpisodeRef
        public var seconds: Double
        public var updatedAt: Date
        public var finished: Bool

        public init(episode: EpisodeRef, seconds: Double, updatedAt: Date, finished: Bool = false) {
            self.episode = episode; self.seconds = seconds; self.updatedAt = updatedAt; self.finished = finished
        }

        enum CodingKeys: String, CodingKey { case episode = "r", seconds = "t", updatedAt = "u", finished = "z" }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            episode = try c.decode(EpisodeRef.self, forKey: .episode)
            seconds = try c.decode(Double.self, forKey: .seconds)
            updatedAt = try c.decode(Date.self, forKey: .updatedAt)
            finished = try c.decodeIfPresent(Bool.self, forKey: .finished) ?? false
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(episode, forKey: .episode)
            try c.encode(finished ? 0 : seconds.rounded(), forKey: .seconds) // whole seconds are plenty to resume
            try c.encode(updatedAt, forKey: .updatedAt)
            if finished { try c.encode(true, forKey: .finished) }
        }
    }

    /// An unfollow: the show's feed URL and when the listener unfollowed it.
    public struct Removal: Codable, Equatable, Sendable {
        public var feedURL: String
        public var removedAt: Date

        public init(feedURL: String, removedAt: Date) { self.feedURL = feedURL; self.removedAt = removedAt }

        enum CodingKeys: String, CodingKey { case feedURL = "f", removedAt = "a" }
    }

    enum CodingKeys: String, CodingKey { case schemaVersion = "v", updatedAt = "d", subscriptions = "s", queue = "q", positions = "p", removed = "rm" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date(timeIntervalSince1970: 0)
        if version <= 1 {
            // Version 1: subscriptions were plain feed-URL strings.
            let urls = try c.decodeIfPresent([String].self, forKey: .subscriptions) ?? []
            subscriptions = urls.map { Subscription(feedURL: $0, addedAt: Date(timeIntervalSince1970: 0)) }
        } else {
            subscriptions = try c.decodeIfPresent([Subscription].self, forKey: .subscriptions) ?? []
        }
        queue = try c.decodeIfPresent([EpisodeRef].self, forKey: .queue) ?? []
        positions = try c.decodeIfPresent([Position].self, forKey: .positions) ?? []
        removed = try c.decodeIfPresent([Removal].self, forKey: .removed) ?? []
        // Newer versions decode as far as this build understands them and are written back as the current one.
        schemaVersion = Self.currentSchemaVersion
        capPositions()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(subscriptions, forKey: .subscriptions)
        try c.encode(queue, forKey: .queue)
        try c.encode(positions, forKey: .positions)
        if !removed.isEmpty { try c.encode(removed, forKey: .removed) }
    }

    // MARK: Encoding

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(Int64(date.timeIntervalSince1970.rounded()))
        }
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> LibraryManifest {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try d.decode(LibraryManifest.self, from: data)
    }

    // MARK: Merging

    /// Combines two devices' manifests:
    /// - subscriptions: the union by feed URL (case-insensitive); for a show in both, the earlier date added,
    ///   and the speed and trims from the newer manifest
    /// - unfollows: the latest per show; a show is dropped when its unfollow is later than every device's date
    ///   followed, and the unfollow is dropped when the show was followed again after it
    /// - positions: the newest per episode by `updatedAt` (a finished episode is a position too), then the most
    ///   recent `maxPositions`
    /// - queue: from the newer manifest (this one when both are equally new)
    public func merge(_ other: LibraryManifest) -> LibraryManifest {
        let otherIsNewer = other.updatedAt > updatedAt
        let (older, newer) = otherIsNewer ? (self, other) : (other, self)

        var removals: [String: Removal] = [:]
        for r in removed + other.removed {
            let k = r.feedURL.lowercased()
            if let have = removals[k], have.removedAt >= r.removedAt { continue }
            removals[k] = r
        }

        var subs: [Subscription] = []
        var index: [String: Int] = [:]
        var lastFollowed: [String: Date] = [:]
        for s in newer.subscriptions + older.subscriptions {
            let k = s.feedURL.lowercased()
            lastFollowed[k] = max(lastFollowed[k] ?? s.addedAt, s.addedAt)
            if let i = index[k] {
                subs[i].addedAt = min(subs[i].addedAt, s.addedAt)
                if subs[i].podcastGUID == nil { subs[i].podcastGUID = s.podcastGUID }
            } else {
                index[k] = subs.count
                subs.append(s)
            }
        }
        // Unfollow against follow: whichever happened last wins.
        subs = subs.compactMap { s in
            let k = s.feedURL.lowercased()
            guard let r = removals[k], let followed = lastFollowed[k] else { return s }
            if followed > r.removedAt {
                removals[k] = nil
                var again = s
                again.addedAt = followed // the earlier follow ended with the unfollow
                return again
            }
            return nil
        }
        // Keep a stable order: by date added, then URL.
        subs.sort { ($0.addedAt, $0.feedURL) < ($1.addedAt, $1.feedURL) }

        var latest: [EpisodeRef: Position] = [:]
        for p in positions + other.positions {
            if let have = latest[p.episode], have.updatedAt >= p.updatedAt { continue }
            latest[p.episode] = p
        }

        let newest = max(updatedAt, other.updatedAt)
        let keptRemovals = removals.values
            .filter { newest.timeIntervalSince($0.removedAt) <= Self.removalRetention }
            .sorted { ($0.removedAt, $0.feedURL) > ($1.removedAt, $1.feedURL) }
            .prefix(Self.maxRemovals)

        return LibraryManifest(updatedAt: newest, subscriptions: subs,
                               queue: newer.queue, positions: Array(latest.values), removed: Array(keptRemovals))
    }

    /// Newest first, at most `maxPositions`.
    private mutating func capPositions() {
        positions.sort { ($0.updatedAt, $0.episode.key) > ($1.updatedAt, $1.episode.key) }
        if positions.count > Self.maxPositions { positions.removeLast(positions.count - Self.maxPositions) }
    }
}
