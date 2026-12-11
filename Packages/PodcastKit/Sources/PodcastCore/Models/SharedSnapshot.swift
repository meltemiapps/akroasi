import Foundation

/// A small summary of the listener's library and player, written by the iPhone app to its App Group container for
/// the widgets, and sent to the Apple Watch. The SwiftData store never moves into the group: this file is all the
/// widgets and the Watch read, so they never touch the library itself.
///
/// It holds what is playing (with its chapters), the first five of Up Next, up to twelve favourites, the five most
/// recently played episodes and up to twelve stations. Artwork is referenced by file name: 300 px JPEG thumbnails beside the snapshot (`SharedSnapshotStore`).
public struct SharedSnapshot: Codable, Equatable, Sendable {
    public static let appGroup = "group.com.meltemiapps.akroasi"
    public static let maxUpNext = 5
    public static let maxFavourites = 12
    public static let maxRecent = 5
    public static let maxStations = 12
    public static let maxChapters = 60
    /// Titles are cut to this many characters, which keeps the snapshot small whatever the feeds contain.
    public static let maxTitleLength = 160

    public var updatedAt: Date
    public var nowPlaying: NowPlaying?
    public var upNext: [EpisodeItem]
    public var favourites: [Favourite]
    public var recent: [EpisodeItem]
    /// Every station, starred first (for the Watch).
    public var stations: [Favourite]

    public init(updatedAt: Date = Date(), nowPlaying: NowPlaying? = nil, upNext: [EpisodeItem] = [],
                favourites: [Favourite] = [], recent: [EpisodeItem] = [], stations: [Favourite] = []) {
        self.updatedAt = Date(timeIntervalSince1970: updatedAt.timeIntervalSince1970.rounded(.down)) // whole seconds, as stored
        self.nowPlaying = nowPlaying
        self.upNext = Array(upNext.prefix(Self.maxUpNext))
        self.favourites = Array(favourites.prefix(Self.maxFavourites))
        self.recent = Array(recent.prefix(Self.maxRecent))
        self.stations = Array(stations.prefix(Self.maxStations))
    }

    enum CodingKeys: String, CodingKey { case updatedAt, nowPlaying, upNext, favourites, recent, stations }

    /// Fields added after 1.1's first widgets decode as empty when absent.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        nowPlaying = try c.decodeIfPresent(NowPlaying.self, forKey: .nowPlaying)
        upNext = try c.decodeIfPresent([EpisodeItem].self, forKey: .upNext) ?? []
        favourites = try c.decodeIfPresent([Favourite].self, forKey: .favourites) ?? []
        recent = try c.decodeIfPresent([EpisodeItem].self, forKey: .recent) ?? []
        stations = try c.decodeIfPresent([Favourite].self, forKey: .stations) ?? []
    }

    public static let empty = SharedSnapshot(updatedAt: Date(timeIntervalSince1970: 0))

    /// An episode: its key (`Episode.key`, "feedURL|guid"), titles, where the listener is, and its artwork file.
    public struct EpisodeItem: Codable, Equatable, Hashable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var showTitle: String
        public var feedURL: String
        public var position: Double
        public var duration: Double
        public var artwork: String?

        public init(id: String, title: String, showTitle: String, feedURL: String, position: Double = 0, duration: Double = 0, artwork: String? = nil) {
            self.id = id
            self.title = SharedSnapshot.trim(title)
            self.showTitle = SharedSnapshot.trim(showTitle)
            self.feedURL = feedURL
            self.position = position.isFinite ? max(0, position.rounded()) : 0
            self.duration = duration.isFinite ? max(0, duration.rounded()) : 0
            self.artwork = artwork
        }

        public var progress: Double { duration > 0 ? min(1, position / duration) : 0 }
        public var remaining: Double { max(0, duration - position) }
    }

    /// The episode in the player, whether it is playing, its chapters and the listener's skip intervals.
    public struct NowPlaying: Codable, Equatable, Sendable {
        public var episode: EpisodeItem
        public var isPlaying: Bool
        public var rate: Double
        public var chapters: [ChapterMark]
        public var skipBack: Double
        public var skipForward: Double

        public init(episode: EpisodeItem, isPlaying: Bool, rate: Double = 1, chapters: [ChapterMark] = [],
                    skipBack: Double = 15, skipForward: Double = 30) {
            self.episode = episode; self.isPlaying = isPlaying; self.rate = rate
            self.chapters = Array(chapters.prefix(SharedSnapshot.maxChapters))
            self.skipBack = skipBack; self.skipForward = skipForward
        }

        enum CodingKeys: String, CodingKey { case episode, isPlaying, rate, chapters, skipBack, skipForward }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            episode = try c.decode(EpisodeItem.self, forKey: .episode)
            isPlaying = try c.decode(Bool.self, forKey: .isPlaying)
            rate = try c.decodeIfPresent(Double.self, forKey: .rate) ?? 1
            chapters = try c.decodeIfPresent([ChapterMark].self, forKey: .chapters) ?? []
            skipBack = try c.decodeIfPresent(Double.self, forKey: .skipBack) ?? 15
            skipForward = try c.decodeIfPresent(Double.self, forKey: .skipForward) ?? 30
        }

        /// Where playback is at `date`: the snapshot's position, run on at the playback rate while playing.
        public func position(at date: Date, since updatedAt: Date) -> Double {
            guard isPlaying else { return episode.position }
            let p = episode.position + max(0, date.timeIntervalSince(updatedAt)) * rate
            return episode.duration > 0 ? min(p, episode.duration) : p
        }

        /// The chapter playing at `position`: the last one that has started.
        public func chapterIndex(at position: Double) -> Int? {
            chapters.lastIndex { $0.start <= position + 0.5 }
        }
    }

    /// A chapter in the table of contents: its title and where it starts.
    public struct ChapterMark: Codable, Equatable, Hashable, Sendable, Identifiable {
        public var id: Double { start }
        public var title: String
        public var start: Double
        public init(title: String, start: Double) { self.title = SharedSnapshot.trim(title); self.start = start }
    }

    /// A favourite show (id: its feed URL) or station (id: its UUID).
    public struct Favourite: Codable, Equatable, Hashable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable { case show, station }
        public var kind: Kind
        public var id: String
        public var title: String
        public var artwork: String?
        /// Unplayed episodes waiting (shows only).
        public var unplayed: Int

        public init(kind: Kind, id: String, title: String, artwork: String? = nil, unplayed: Int = 0) {
            self.kind = kind; self.id = id; self.title = SharedSnapshot.trim(title); self.artwork = artwork; self.unplayed = unplayed
        }
    }

    /// Every artwork file the snapshot refers to; thumbnails not in this set can be deleted.
    public var artworkFiles: Set<String> {
        var files = Set<String>()
        if let a = nowPlaying?.episode.artwork { files.insert(a) }
        for i in upNext + recent { if let a = i.artwork { files.insert(a) } }
        for f in favourites + stations { if let a = f.artwork { files.insert(a) } }
        return files
    }

    /// The episode to offer when nothing is loaded: the one playing, else the most recent one not finished.
    public var resumeItem: EpisodeItem? { nowPlaying?.episode ?? recent.first ?? upNext.first }

    // MARK: Encoding

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> SharedSnapshot {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try d.decode(SharedSnapshot.self, from: data)
    }

    // MARK: Artwork names

    /// A stable file name for an artwork URL: the same image always gets the same thumbnail, so it is fetched once.
    /// FNV-1a over the URL's bytes (pure Swift, the same on every platform).
    public static func artworkFileName(for url: URL) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in url.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return "art-" + String(repeating: "0", count: 16 - hex.count) + hex + ".jpg"
    }

    static func trim(_ s: String) -> String {
        s.count > maxTitleLength ? String(s.prefix(maxTitleLength - 1)) + "…" : s
    }
}

/// Reads and writes the snapshot and its artwork thumbnails in a directory (the App Group container on iPhone).
public struct SharedSnapshotStore: Sendable {
    public static let fileName = "snapshot.json"
    public static let artworkFolder = "Artwork"
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    /// The App Group container, or nil where the group is not available (no entitlement, or not on iPhone).
    public static func appGroup() -> SharedSnapshotStore? {
        #if os(iOS) || os(macOS) || os(watchOS)
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedSnapshot.appGroup) else { return nil }
        return SharedSnapshotStore(directory: url)
        #else
        return nil
        #endif
    }

    public var snapshotURL: URL { directory.appendingPathComponent(Self.fileName) }
    public var artworkDirectory: URL { directory.appendingPathComponent(Self.artworkFolder, isDirectory: true) }

    public func read() -> SharedSnapshot? {
        (try? Data(contentsOf: snapshotURL)).flatMap { try? SharedSnapshot.decode($0) }
    }

    /// Writes the snapshot when its content changed (the date aside). Returns whether it wrote.
    @discardableResult
    public func write(_ snapshot: SharedSnapshot) throws -> Bool {
        if var old = read() {
            old.updatedAt = snapshot.updatedAt
            if old == snapshot { return false }
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try snapshot.encoded().write(to: snapshotURL, options: .atomic)
        return true
    }

    public func artworkURL(_ name: String) -> URL { artworkDirectory.appendingPathComponent(name) }

    public func hasArtwork(_ name: String) -> Bool { FileManager.default.fileExists(atPath: artworkURL(name).path) }

    public func saveArtwork(_ jpeg: Data, name: String) throws {
        try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        try jpeg.write(to: artworkURL(name), options: .atomic)
    }

    /// Deletes thumbnails the snapshot no longer refers to. Returns the names removed.
    @discardableResult
    public func pruneArtwork(keeping: Set<String>) -> [String] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: artworkDirectory.path) else { return [] }
        var removed: [String] = []
        for name in names where !keeping.contains(name) {
            if (try? fm.removeItem(at: artworkURL(name))) != nil { removed.append(name) }
        }
        return removed.sorted()
    }
}
