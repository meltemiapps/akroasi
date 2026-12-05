import Foundation

/// The result of parsing one RSS feed. Plain value types, independent of persistence.
public struct ParsedFeed: Sendable, Equatable {
    public var title: String = ""
    public var link: URL?
    public var summary: String = ""
    public var author: String = ""
    public var language: String?
    public var imageURL: URL?
    public var categories: [String] = []
    public var isExplicit: Bool = false
    public var podcastGUID: String?
    public var locked: LockedInfo?
    public var funding: [FundingLink] = []
    public var persons: [PodcastPerson] = []
    public var location: PodcastLocation?
    public var value: ValueBlock?
    /// The feed announces a live stream (`podcast:liveItem`).
    public var hasLiveItem = false
    public var episodes: [ParsedEpisode] = []

    public init() {}
}

public struct ParsedEpisode: Sendable, Equatable, Identifiable {
    public var id: String { guid }
    public var guid: String = ""
    public var title: String = ""
    public var summary: String = ""
    public var link: URL?
    public var publishedAt: Date?
    public var duration: TimeInterval?
    public var imageURL: URL?
    public var season: Int?
    public var episodeNumber: Int?
    public var isExplicit: Bool = false
    public var enclosure: Enclosure?
    public var alternateEnclosures: [AlternateEnclosure] = []
    public var chaptersURL: URL?
    public var chaptersType: String?
    public var transcripts: [TranscriptLink] = []
    public var soundbites: [Soundbite] = []
    public var persons: [PodcastPerson] = []
    public var location: PodcastLocation?
    public var value: ValueBlock?
    public var funding: [FundingLink] = []

    public init() {}
}

public struct Enclosure: Sendable, Equatable, Codable {
    public var url: URL
    public var length: Int64?
    public var mimeType: String?
    public init(url: URL, length: Int64? = nil, mimeType: String? = nil) {
        self.url = url; self.length = length; self.mimeType = mimeType
    }
}

/// `podcast:alternateEnclosure`, with its `podcast:source` URIs.
public struct AlternateEnclosure: Sendable, Equatable, Codable {
    public var mimeType: String?
    public var length: Int64?
    public var bitrate: Double?
    public var height: Int?
    public var language: String?
    public var title: String?
    public var isDefault: Bool = false
    public var sources: [URL] = []
    public init() {}
}

/// `podcast:transcript`
public struct TranscriptLink: Sendable, Equatable, Codable {
    public var url: URL
    public var mimeType: String
    public var language: String?
    public var rel: String?
    public init(url: URL, mimeType: String, language: String? = nil, rel: String? = nil) {
        self.url = url; self.mimeType = mimeType; self.language = language; self.rel = rel
    }

    /// Preference order when several formats are offered: timed formats first.
    public var syncRank: Int {
        switch TranscriptFormat(mimeType: mimeType) {
        case .json: 0
        case .vtt: 1
        case .srt: 2
        case .html: 3
        case .plain, .none: 4
        }
    }
}

/// `podcast:soundbite`
public struct Soundbite: Sendable, Equatable, Codable, Hashable {
    public var start: TimeInterval
    public var duration: TimeInterval
    public var title: String?
    public init(start: TimeInterval, duration: TimeInterval, title: String? = nil) {
        self.start = start; self.duration = duration; self.title = title
    }
}

/// `podcast:person`
public struct PodcastPerson: Sendable, Equatable, Codable, Hashable {
    public var name: String
    public var role: String = "host"
    public var group: String = "cast"
    public var imageURL: URL?
    public var href: URL?
    public init(name: String, role: String = "host", group: String = "cast", imageURL: URL? = nil, href: URL? = nil) {
        self.name = name; self.role = role; self.group = group; self.imageURL = imageURL; self.href = href
    }
}

/// `podcast:location`
public struct PodcastLocation: Sendable, Equatable, Codable {
    public var name: String
    public var geo: String?
    public var osm: String?
    public init(name: String, geo: String? = nil, osm: String? = nil) {
        self.name = name; self.geo = geo; self.osm = osm
    }
}

/// `podcast:funding`
public struct FundingLink: Sendable, Equatable, Codable, Hashable {
    public var url: URL
    public var title: String
    public init(url: URL, title: String) { self.url = url; self.title = title }
}

/// `podcast:locked`
public struct LockedInfo: Sendable, Equatable, Codable {
    public var isLocked: Bool
    public var owner: String?
    public init(isLocked: Bool, owner: String? = nil) { self.isLocked = isLocked; self.owner = owner }
}

/// `podcast:value` and its `podcast:valueRecipient` children.
public struct ValueBlock: Sendable, Equatable, Codable {
    public var type: String
    public var method: String
    public var suggested: String?
    public var recipients: [ValueRecipient] = []
    public init(type: String, method: String, suggested: String? = nil, recipients: [ValueRecipient] = []) {
        self.type = type; self.method = method; self.suggested = suggested; self.recipients = recipients
    }

    /// Recipients' share as a fraction of the total split, fees included.
    public func shares() -> [(recipient: ValueRecipient, fraction: Double)] {
        let total = recipients.reduce(0) { $0 + max(0, $1.split) }
        guard total > 0 else { return recipients.map { ($0, 0) } }
        return recipients.map { ($0, max(0, $0.split) / total) }
    }
}

public struct ValueRecipient: Sendable, Equatable, Codable, Hashable {
    public var name: String
    public var type: String
    public var address: String
    public var split: Double
    public var customKey: String?
    public var customValue: String?
    public var isFee: Bool = false
    public init(name: String, type: String, address: String, split: Double, customKey: String? = nil, customValue: String? = nil, isFee: Bool = false) {
        self.name = name; self.type = type; self.address = address; self.split = split
        self.customKey = customKey; self.customValue = customValue; self.isFee = isFee
    }
}
