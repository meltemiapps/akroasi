import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One show found in a podcast directory. Only what the result row and Follow need.
public struct DirectoryResult: Sendable, Equatable, Identifiable, Hashable {
    public enum Source: String, Sendable, Hashable { case podcastIndex, apple }

    public var title: String
    public var author: String
    public var feedURL: URL
    public var artworkURL: URL?
    public var genre: String?
    public var episodeCount: Int?
    public var appleID: Int?
    public var podcastGUID: String?
    public var description: String?
    /// True when the Podcast Index reports a `podcast:value` block (only known for Podcast Index results).
    public var valueEnabled: Bool
    public var sources: Set<Source>

    public var id: String { DirectorySearch.feedKey(feedURL) }

    public init(title: String, author: String, feedURL: URL, artworkURL: URL? = nil, genre: String? = nil,
                episodeCount: Int? = nil, appleID: Int? = nil, podcastGUID: String? = nil, description: String? = nil,
                valueEnabled: Bool = false, sources: Set<Source>) {
        self.title = title; self.author = author; self.feedURL = feedURL; self.artworkURL = artworkURL
        self.genre = genre; self.episodeCount = episodeCount; self.appleID = appleID; self.podcastGUID = podcastGUID
        self.description = description; self.valueEnabled = valueEnabled; self.sources = sources
    }
}

/// An episode in which a person appears (Podcast Index `search/byperson`, from `podcast:person` tags and credits).
public struct PersonEpisode: Sendable, Equatable, Identifiable, Hashable {
    public var id: Int
    public var title: String
    public var showTitle: String
    public var showAuthor: String
    public var feedURL: URL
    public var enclosureURL: URL
    public var guid: String
    public var imageURL: URL?
    public var published: Date?
    public var duration: TimeInterval?
}

// MARK: Apple's public podcast directory

/// Apple's iTunes Search API and top-podcasts feed. Keyless and anonymous: only the typed text
/// (or the region code for the top list) is sent, through `PrivacyHTTPClient`.
public struct AppleDirectoryClient: Sendable {
    public let http: PrivacyHTTPClient
    public init(http: PrivacyHTTPClient) { self.http = http }

    struct SearchResponse: Decodable {
        struct Item: Decodable {
            var collectionId: Int?
            var collectionName: String?
            var artistName: String?
            var feedUrl: String?
            var artworkUrl600: String?
            var artworkUrl100: String?
            var primaryGenreName: String?
            var trackCount: Int?
        }
        var results: [Item]
    }

    /// Decodes a search or lookup response, dropping entries without a feed (they cannot be followed).
    public static func decode(_ data: Data) throws -> [DirectoryResult] {
        try JSONDecoder().decode(SearchResponse.self, from: data).results.compactMap { item in
            guard let title = item.collectionName, let feed = item.feedUrl.flatMap(URL.init(string:)), feed.host != nil else { return nil }
            return DirectoryResult(title: title, author: item.artistName ?? "", feedURL: feed,
                                   artworkURL: (item.artworkUrl600 ?? item.artworkUrl100).flatMap(URL.init(string:)),
                                   genre: item.primaryGenreName, episodeCount: item.trackCount, appleID: item.collectionId,
                                   sources: [.apple])
        }
    }

    public static func searchURL(term: String, country: String) -> URL {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "media", value: "podcast"), .init(name: "entity", value: "podcast"),
                        .init(name: "limit", value: "30"), .init(name: "term", value: term),
                        .init(name: "country", value: country.lowercased())]
        return c.url! // URLComponents percent-encodes UTF-8, so Greek and other scripts work
    }

    public func search(_ term: String, country: String) async throws -> [DirectoryResult] {
        try Self.decode(try await http.data(from: Self.searchURL(term: term, country: country)))
    }

    /// The region's top shows: Apple's chart feed gives IDs, one batched lookup gives their feeds.
    public func top(country: String, limit: Int = 25) async throws -> [DirectoryResult] {
        struct Chart: Decodable { struct Feed: Decodable { struct R: Decodable { var id: String }; var results: [R] }; var feed: Feed }
        let cc = country.lowercased()
        let chartURL = URL(string: "https://rss.marketingtools.apple.com/api/v2/\(cc)/podcasts/top/\(limit)/podcasts.json")!
        let ids = try JSONDecoder().decode(Chart.self, from: try await http.data(from: chartURL)).feed.results.map(\.id)
        guard !ids.isEmpty else { return [] }
        var c = URLComponents(string: "https://itunes.apple.com/lookup")!
        c.queryItems = [.init(name: "id", value: ids.joined(separator: ",")), .init(name: "entity", value: "podcast"),
                        .init(name: "country", value: cc)]
        let found = try Self.decode(try await http.data(from: c.url!))
        // Keep the chart order.
        let rank = Dictionary(ids.enumerated().map { (Int($1) ?? -1, $0) }, uniquingKeysWith: { a, _ in a })
        return found.sorted { (rank[$0.appleID ?? -1] ?? .max) < (rank[$1.appleID ?? -1] ?? .max) }
    }
}

// MARK: Podcast Index search

extension PodcastIndexClient {
    struct FeedsResponse: Decodable {
        struct Feed: Decodable {
            var id: Int
            var podcastGuid: String?
            var title: String?
            var url: String?
            var author: String?
            var ownerName: String?
            var image: String?
            var artwork: String?
            var itunesId: Int?
            var episodeCount: Int?
            var categories: [String: String]?
            var description: String?
            /// 1 when the index has given up on the feed (it no longer resolves).
            var dead: Int?
        }
        var feeds: [Feed]?
    }

    struct PersonResponse: Decodable {
        struct Item: Decodable {
            var id: Int
            var title: String?
            var guid: String?
            var datePublished: Int?
            var enclosureUrl: String?
            var duration: Int?
            var image: String?
            var feedImage: String?
            var feedUrl: String?
            var feedTitle: String?
            var feedAuthor: String?
            var description: String?
        }
        var items: [Item]?
    }

    public static func decodeFeeds(_ data: Data, valueEnabled: Bool = false) throws -> [DirectoryResult] {
        (try JSONDecoder().decode(FeedsResponse.self, from: data).feeds ?? []).compactMap { f in
            guard let title = f.title, let url = f.url.flatMap(URL.init(string:)), url.host != nil, (f.dead ?? 0) == 0 else { return nil }
            let art = [f.artwork, f.image].compactMap { $0 }.first { !$0.isEmpty }
            return DirectoryResult(title: title, author: f.author ?? f.ownerName ?? "", feedURL: url,
                                   artworkURL: art.flatMap(URL.init(string:)),
                                   genre: f.categories?.sorted { (Int($0.key) ?? 0) < (Int($1.key) ?? 0) }.first?.value,
                                   episodeCount: f.episodeCount, appleID: f.itunesId,
                                   podcastGUID: f.podcastGuid, description: f.description,
                                   valueEnabled: valueEnabled, sources: [.podcastIndex])
        }
    }

    /// Episodes in the response. With `name`, only those that actually mention every word of it in the episode
    /// title or description, or the show's title or author: the index also returns loose matches.
    public static func decodePersonEpisodes(_ data: Data, name: String? = nil) throws -> [PersonEpisode] {
        let words = (name.map(DirectorySearch.fold) ?? "").split(separator: " ").map(String.init)
        return (try JSONDecoder().decode(PersonResponse.self, from: data).items ?? []).compactMap { i in
            guard let title = i.title, let feed = i.feedUrl.flatMap(URL.init(string:)),
                  let enc = i.enclosureUrl.flatMap(URL.init(string:)) else { return nil }
            if !words.isEmpty {
                let text = DirectorySearch.fold([title, i.description, i.feedTitle, i.feedAuthor].compactMap { $0 }.joined(separator: " "))
                guard words.allSatisfy(text.contains) else { return nil }
            }
            let art = [i.image, i.feedImage].compactMap { $0 }.first { !$0.isEmpty }
            return PersonEpisode(id: i.id, title: title, showTitle: i.feedTitle ?? "", showAuthor: i.feedAuthor ?? "",
                                 feedURL: feed, enclosureURL: enc, guid: i.guid ?? enc.absoluteString,
                                 imageURL: art.flatMap(URL.init(string:)),
                                 published: i.datePublished.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                                 duration: i.duration.map(TimeInterval.init))
        }
    }

    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        var comps = URLComponents(url: credentials.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        comps.queryItems = items
        return try await http.data(from: comps.url!, headers: Self.authHeaders(credentials, now: Date()))
    }

    /// `search/byterm` (title, author, owner). With `valueOnly`, only feeds whose `podcast:value` pays over Lightning
    /// (the API ignores `val=any`; Lightning is also the only method Akroasi's Boost supports).
    public func searchByTerm(_ term: String, valueOnly: Bool = false) async throws -> [DirectoryResult] {
        var q = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "max", value: "30")]
        if valueOnly { q.append(URLQueryItem(name: "val", value: "lightning")) }
        return try Self.decodeFeeds(try await get("search/byterm", q), valueEnabled: valueOnly)
    }

    /// `search/bytitle`.
    public func searchByTitle(_ term: String, valueOnly: Bool = false) async throws -> [DirectoryResult] {
        var q = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "max", value: "20"), URLQueryItem(name: "similar", value: nil)]
        if valueOnly { q.append(URLQueryItem(name: "val", value: "lightning")) }
        return try Self.decodeFeeds(try await get("search/bytitle", q), valueEnabled: valueOnly)
    }

    /// `search/byperson`: episodes with a host or guest of that name.
    public func searchByPerson(_ name: String) async throws -> [PersonEpisode] {
        try Self.decodePersonEpisodes(try await get("search/byperson", [URLQueryItem(name: "q", value: name), URLQueryItem(name: "max", value: "40")]), name: name)
    }
}

// MARK: Merging

public enum DirectorySearch {
    /// Feed identity across directories: scheme, `www.`, case and trailing slash ignored.
    public static func feedKey(_ url: URL) -> String {
        var host = (url.host ?? "").lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        let query = url.query.map { "?" + $0 } ?? ""
        return host + path + query
    }

    /// How well a show matches the query: exact title, title prefix, title contains, author, other.
    public static func rank(_ r: DirectoryResult, query: String) -> Int {
        let q = fold(query), t = fold(r.title), a = fold(r.author)
        if t == q { return 0 }
        if t.hasPrefix(q) || t.hasPrefix("the " + q) { return 1 }
        if t.contains(q) { return 2 }
        if a.contains(q) { return 3 }
        return 4
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Merges result lists (earlier lists win ties), dropping duplicates by Apple ID, podcast GUID or feed URL.
    /// Merged entries keep the richer fields of both. The result is stable-sorted by `rank`.
    public static func merge(_ lists: [[DirectoryResult]], query: String) -> [DirectoryResult] {
        var out: [DirectoryResult] = []
        var byApple: [Int: Int] = [:], byGUID: [String: Int] = [:], byFeed: [String: Int] = [:]
        for list in lists {
            for r in list {
                let existing = r.appleID.flatMap { byApple[$0] } ?? r.podcastGUID.flatMap { byGUID[$0.lowercased()] } ?? byFeed[r.id]
                if let i = existing {
                    var m = out[i]
                    m.sources.formUnion(r.sources)
                    m.valueEnabled = m.valueEnabled || r.valueEnabled
                    if m.artworkURL == nil { m.artworkURL = r.artworkURL }
                    if m.genre == nil { m.genre = r.genre }
                    if m.appleID == nil { m.appleID = r.appleID }
                    if m.podcastGUID == nil { m.podcastGUID = r.podcastGUID }
                    if m.description == nil { m.description = r.description }
                    if m.episodeCount == nil { m.episodeCount = r.episodeCount }
                    if m.author.isEmpty { m.author = r.author }
                    out[i] = m
                    if let id = r.appleID { byApple[id] = i }
                    if let g = r.podcastGUID { byGUID[g.lowercased()] = i }
                    byFeed[r.id] = i
                    continue
                }
                let i = out.count
                out.append(r)
                if let id = r.appleID { byApple[id] = i }
                if let g = r.podcastGUID { byGUID[g.lowercased()] = i }
                byFeed[r.id] = i
            }
        }
        // Within title matches, the directories' own order is kept. Among author and other matches
        // (for example a host's name), the larger shows come first.
        func key(_ e: (offset: Int, element: DirectoryResult)) -> (Int, Int, Int) {
            let r = rank(e.element, query: query)
            return (r, r >= 3 ? -(e.element.episodeCount ?? 0) : 0, e.offset)
        }
        return out.enumerated().sorted { key($0) < key($1) }.map(\.element)
    }
}

/// One search box over every directory the user has switched on. Runs the sources in parallel;
/// a source that fails is skipped so the others still answer.
public struct DirectoryService: Sendable {
    public struct Outcome: Sendable, Equatable {
        public var shows: [DirectoryResult] = []
        public var personEpisodes: [PersonEpisode] = []
        /// Every source failed (usually offline).
        public var allFailed = false
        public init() {}
    }

    public var apple: AppleDirectoryClient?
    public var index: PodcastIndexClient?
    public var countries: [String]

    public init(apple: AppleDirectoryClient?, index: PodcastIndexClient?, countries: [String]) {
        self.apple = apple; self.index = index
        var seen = Set<String>()
        self.countries = countries.map { $0.lowercased() }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public var canSearch: Bool { apple != nil || index != nil }
    public var canSearchPeople: Bool { index != nil }
    public var canFilterValue: Bool { index != nil }

    private enum Part: Sendable { case shows(Int, [DirectoryResult]), people([PersonEpisode]), failed }

    public func search(_ term: String, valueOnly: Bool = false) async -> Outcome {
        let q = term.trimmingCharacters(in: .whitespacesAndNewlines)
        var outcome = Outcome()
        guard !q.isEmpty, canSearch else { return outcome }
        var lists: [Int: [DirectoryResult]] = [:]
        var attempted = 0, failed = 0
        await withTaskGroup(of: Part.self) { group in
            if let index {
                group.addTask { (try? await index.searchByTitle(q, valueOnly: valueOnly)).map { .shows(0, $0) } ?? .failed }
                group.addTask { (try? await index.searchByTerm(q, valueOnly: valueOnly)).map { .shows(1, $0) } ?? .failed }
                // The plain search doesn't say which shows carry podcast:value; this one marks them for the Value badge.
                if !valueOnly { group.addTask { (try? await index.searchByTerm(q, valueOnly: true)).map { .shows(2, $0) } ?? .failed } }
                if !valueOnly { group.addTask { (try? await index.searchByPerson(q)).map { .people($0) } ?? .failed } }
            }
            // Apple doesn't know which shows carry podcast:value, so it sits out the Value filter.
            if let apple, !(valueOnly && index != nil) {
                for (n, cc) in countries.enumerated() {
                    group.addTask { (try? await apple.search(q, country: cc)).map { .shows(10 + n, $0) } ?? .failed }
                }
            }
            for await part in group {
                attempted += 1
                switch part {
                case let .shows(order, list): lists[order] = list
                case let .people(eps): outcome.personEpisodes = eps
                case .failed: failed += 1
                }
            }
        }
        outcome.allFailed = attempted > 0 && failed == attempted
        outcome.shows = DirectorySearch.merge(lists.keys.sorted().compactMap { lists[$0] }, query: q)
        return outcome
    }
}
