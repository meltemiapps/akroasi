import Foundation
import SwiftData
import PodcastCore

// Schema rules so the same models work with or without iCloud (CloudKit) sync:
// every stored property has a default, relationships are optional, and nothing is `.unique`.
// Uniqueness is enforced by `LibraryStore` instead.

@Model
public final class Show {
    public var feedURLString: String = ""
    public var title: String = ""
    public var author: String = ""
    public var summary: String = ""
    public var imageURLString: String?
    public var linkString: String?
    public var categories: [String] = []
    public var podcastGUID: String?
    public var isLocked: Bool = false
    public var isExplicit: Bool = false
    public var language: String?
    public var subscribedAt: Date = Date()
    public var lastRefreshedAt: Date?
    public var etag: String?
    public var lastModified: String?
    public var sortIndex: Int = 0

    // Per-show listening settings
    public var playbackSpeed: Double = 0          // 0 = use the app default
    public var skipIntroSeconds: Double = 0
    public var skipOutroSeconds: Double = 0
    public var autoDownload: Bool = false
    /// Starred: listed first in Library, CarPlay, the widgets and the Watch.
    public var isFavourite: Bool = false

    // Podcasting 2.0 channel metadata stored as JSON
    public var fundingData: Data?
    public var personsData: Data?
    public var valueData: Data?
    public var locationName: String?
    /// The feed announces a live stream (`podcast:liveItem`).
    public var hasLiveItem: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \Episode.show)
    public var episodes: [Episode]? = []

    public init(feedURL: URL) { self.feedURLString = feedURL.absoluteString }

    public var feedURL: URL? { URL(string: feedURLString) }
    public var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }
    /// The first category as the publisher wrote it, or a localised "Other".
    public var primaryCategory: String { categories.first ?? String(localized: "Other", bundle: .module, comment: "Library group for shows whose feed names no category") }
    public var funding: [FundingLink] { JSONBox.decode(fundingData) ?? [] }
    public var persons: [PodcastPerson] { JSONBox.decode(personsData) ?? [] }
    public var value: ValueBlock? { JSONBox.decode(valueData) }
    public var unplayedCount: Int { (episodes ?? []).filter { !$0.isPlayed }.count }
}

@Model
public final class Episode {
    /// "<feed URL>|<guid>", the identity used for de-duplication and sync.
    public var key: String = ""
    public var guid: String = ""
    public var title: String = ""
    public var summary: String = ""
    public var publishedAt: Date?
    public var duration: Double = 0
    public var enclosureURLString: String = ""
    public var enclosureType: String?
    public var enclosureLength: Int64 = 0
    public var imageURLString: String?
    public var linkString: String?
    public var season: Int?
    public var number: Int?
    public var isExplicit: Bool = false

    // Podcasting 2.0
    public var chaptersURLString: String?
    public var transcriptsData: Data?
    public var soundbitesData: Data?
    public var personsData: Data?
    public var valueData: Data?
    public var alternatesData: Data?
    public var fundingData: Data?
    public var locationName: String?
    /// Cached chapters, fetched on first open.
    public var chaptersCache: Data?

    // Listening state
    public var position: Double = 0
    public var isPlayed: Bool = false
    public var lastPlayedAt: Date?
    public var queueIndex: Int = -1               // -1 = not queued

    // Downloads
    public var localFileName: String?
    public var downloadStateRaw: Int = 0

    public var show: Show?

    public init(key: String) { self.key = key }

    public var enclosureURL: URL? { URL(string: enclosureURLString) }
    public var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) ?? show?.imageURL }
    public var chaptersURL: URL? { chaptersURLString.flatMap(URL.init(string:)) }
    public var transcripts: [TranscriptLink] { JSONBox.decode(transcriptsData) ?? [] }
    public var soundbites: [Soundbite] { JSONBox.decode(soundbitesData) ?? [] }
    public var persons: [PodcastPerson] { JSONBox.decode(personsData) ?? [] }
    public var value: ValueBlock? { JSONBox.decode(valueData) ?? show?.value }
    public var alternates: [AlternateEnclosure] { JSONBox.decode(alternatesData) ?? [] }
    public var funding: [FundingLink] { JSONBox.decode(fundingData) ?? [] }
    public var chapters: [Chapter] { JSONBox.decode(chaptersCache) ?? [] }
    public var progress: Double { duration > 0 ? min(1, position / duration) : 0 }
    public var remaining: Double { max(0, duration - position) }
    public var isInProgress: Bool { position > 5 && !isPlayed }
    public var isQueued: Bool { queueIndex >= 0 }

    public var downloadState: DownloadState {
        get { DownloadState(rawValue: downloadStateRaw) ?? .none }
        set { downloadStateRaw = newValue.rawValue }
    }
}

public enum DownloadState: Int, Sendable {
    case none = 0, queued, downloading, downloaded, failed
}

/// A saved clip: either a publisher `podcast:soundbite` or one the listener cut.
@Model
public final class Clip {
    public var id: UUID = UUID()
    public var episodeKey: String = ""
    public var title: String = ""
    public var start: Double = 0
    public var duration: Double = 30
    public var isFromPublisher: Bool = false
    public var createdAt: Date = Date()

    public init(episodeKey: String, title: String, start: Double, duration: Double, isFromPublisher: Bool) {
        self.episodeKey = episodeKey; self.title = title; self.start = start
        self.duration = duration; self.isFromPublisher = isFromPublisher
    }
}

/// A custom playlist ("station") built from chosen shows.
@Model
public final class Station {
    public var id: UUID = UUID()
    public var name: String = ""
    public var showFeedURLs: [String] = []
    public var includePlayed: Bool = false
    public var newestFirst: Bool = true
    public var createdAt: Date = Date()
    /// Starred: listed first in CarPlay, the widgets and the Watch.
    public var isFavourite: Bool = false

    public init(name: String, showFeedURLs: [String] = []) {
        self.name = name; self.showFeedURLs = showFeedURLs
    }
}

public enum JSONBox {
    public static func encode<T: Encodable>(_ value: T?) -> Data? {
        guard let value else { return nil }
        return try? JSONEncoder().encode(value)
    }
    public static func decode<T: Decodable>(_ data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

public enum PodcastSchema {
    public static let models: [any PersistentModel.Type] = [Show.self, Episode.self, Clip.self, Station.self]

    /// Local-only store, or the user's private iCloud database when they turn sync on.
    /// Falls back to local storage if CloudKit is unavailable, so the app always launches.
    public static func makeContainer(iCloud: Bool, inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(models)
        if iCloud && !inMemory {
            let config = ModelConfiguration("Library", schema: schema, cloudKitDatabase: .automatic)
            if let c = try? ModelContainer(for: schema, configurations: config) { return c }
        }
        let config = ModelConfiguration("Library", schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            // Last resort: in-memory, so a corrupt store never stops the app from opening.
            let mem = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: mem)
        }
    }
}
