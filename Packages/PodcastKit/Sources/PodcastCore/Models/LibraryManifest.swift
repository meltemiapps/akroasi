import Foundation

/// A compact copy of the listener's library, small enough for iCloud key-value storage (1 MB in all):
/// what they follow, Up Next and where they stopped. Episodes, artwork and show notes are not in it; a device
/// rebuilds those from the feeds themselves.
///
/// Encoded as JSON with one- or two-letter keys and dates in whole seconds since 1970.
/// Use `encoded()` and `decode(_:)`: they apply the date format and migrate older schema versions.
public struct LibraryManifest: Codable, Equatable, Sendable {
    /// Version 1 listed subscriptions as bare feed-URL strings. Version 2 adds the GUID, date added and
    /// per-show speed and trims.
    public static let currentSchemaVersion = 2
    /// Resume points kept: the most recently updated ones.
    public static let maxPositions = 200

    public var schemaVersion: Int
    /// When this manifest last changed. The newer manifest's queue wins a merge.
    public var updatedAt: Date
    public var subscriptions: [Subscription]
    public var queue: [EpisodeRef]
    public var positions: [Position]

    public init(updatedAt: Date = Date(), subscriptions: [Subscription] = [], queue: [EpisodeRef] = [], positions: [Position] = []) {
        self.schemaVersion = Self.currentSchemaVersion
        self.updatedAt = updatedAt
        self.subscriptions = subscriptions
        self.queue = queue
        self.positions = positions
        capPositions()
    }

    public var isEmpty: Bool { subscriptions.isEmpty && queue.isEmpty && positions.isEmpty }

    // MARK: Parts

    public struct Subscription: Codable, Equatable, Sendable {
        public var feedURL: String
        public var podcastGUID: String?
        public var addedAt: Date
        /// 0 = the app default.
        public var playbackSpeed: Double
        public var skipIntroSeconds: Double
        public var skipOutroSeconds: Double

        public init(feedURL: String, podcastGUID: String? = nil, addedAt: Date, playbackSpeed: Double = 0,
                    skipIntroSeconds: Double = 0, skipOutroSeconds: Double = 0) {
            self.feedURL = feedURL; self.podcastGUID = podcastGUID; self.addedAt = addedAt
            self.playbackSpeed = playbackSpeed; self.skipIntroSeconds = skipIntroSeconds; self.skipOutroSeconds = skipOutroSeconds
        }

        enum CodingKeys: String, CodingKey { case feedURL = "f", podcastGUID = "g", addedAt = "a", playbackSpeed = "s", skipIntroSeconds = "i", skipOutroSeconds = "o" }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            feedURL = try c.decode(String.self, forKey: .feedURL)
            podcastGUID = try c.decodeIfPresent(String.self, forKey: .podcastGUID)
            addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
            playbackSpeed = try c.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 0
            skipIntroSeconds = try c.decodeIfPresent(Double.self, forKey: .skipIntroSeconds) ?? 0
            skipOutroSeconds = try c.decodeIfPresent(Double.self, forKey: .skipOutroSeconds) ?? 0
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

    /// Where the listener stopped in an episode they have not finished.
    public struct Position: Codable, Equatable, Sendable {
        public var episode: EpisodeRef
        public var seconds: Double
        public var updatedAt: Date

        public init(episode: EpisodeRef, seconds: Double, updatedAt: Date) {
            self.episode = episode; self.seconds = seconds; self.updatedAt = updatedAt
        }

        enum CodingKeys: String, CodingKey { case episode = "r", seconds = "t", updatedAt = "u" }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            episode = try c.decode(EpisodeRef.self, forKey: .episode)
            seconds = try c.decode(Double.self, forKey: .seconds)
            updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(episode, forKey: .episode)
            try c.encode(seconds.rounded(), forKey: .seconds) // whole seconds are plenty to resume
            try c.encode(updatedAt, forKey: .updatedAt)
        }
    }

    enum CodingKeys: String, CodingKey { case schemaVersion = "v", updatedAt = "d", subscriptions = "s", queue = "q", positions = "p" }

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
    /// - positions: the newest per episode by `updatedAt`, then the most recent `maxPositions`
    /// - queue: from the newer manifest (this one when both are equally new)
    public func merge(_ other: LibraryManifest) -> LibraryManifest {
        let otherIsNewer = other.updatedAt > updatedAt
        let (older, newer) = otherIsNewer ? (self, other) : (other, self)

        var subs: [Subscription] = []
        var index: [String: Int] = [:]
        for s in newer.subscriptions + older.subscriptions {
            let k = s.feedURL.lowercased()
            if let i = index[k] {
                subs[i].addedAt = min(subs[i].addedAt, s.addedAt)
                if subs[i].podcastGUID == nil { subs[i].podcastGUID = s.podcastGUID }
            } else {
                index[k] = subs.count
                subs.append(s)
            }
        }
        // Keep a stable order: by date added, then URL.
        subs.sort { ($0.addedAt, $0.feedURL) < ($1.addedAt, $1.feedURL) }

        var latest: [EpisodeRef: Position] = [:]
        for p in positions + other.positions {
            if let have = latest[p.episode], have.updatedAt >= p.updatedAt { continue }
            latest[p.episode] = p
        }

        return LibraryManifest(updatedAt: max(updatedAt, other.updatedAt), subscriptions: subs,
                               queue: newer.queue, positions: Array(latest.values))
    }

    /// Newest first, at most `maxPositions`.
    private mutating func capPositions() {
        positions.sort { ($0.updatedAt, $0.episode.key) > ($1.updatedAt, $1.episode.key) }
        if positions.count > Self.maxPositions { positions.removeLast(positions.count - Self.maxPositions) }
    }
}
