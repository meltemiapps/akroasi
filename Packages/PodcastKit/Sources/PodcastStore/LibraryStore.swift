import Foundation
import SwiftData
import PodcastCore

/// All reads and writes to the library go through here, so de-duplication and ordering rules live in one place.
@MainActor
public final class LibraryStore {
    public let context: ModelContext

    /// Called after any change the library manifest carries (follows, Up Next, resume points, played state).
    /// `ManifestStore` uses it to schedule a debounced write.
    public var onChange: (() -> Void)?
    /// Called with a show's feed URL just before it is unfollowed, so the unfollow reaches the listener's other devices.
    public var onUnsubscribe: ((String) -> Void)?

    public init(context: ModelContext) { self.context = context }

    // MARK: Shows

    public func allShows() -> [Show] {
        (try? context.fetch(FetchDescriptor<Show>(sortBy: [SortDescriptor(\.title)]))) ?? []
    }

    public func show(feedURL: URL) -> Show? {
        let s = feedURL.absoluteString
        var d = FetchDescriptor<Show>(predicate: #Predicate { $0.feedURLString == s })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    public struct ShowGroup: Identifiable {
        public var id: String { category }
        public let category: String
        public let shows: [Show]
    }

    /// Shows grouped by their first iTunes category, groups and shows sorted by name.
    public func showsByCategory() -> [ShowGroup] {
        Dictionary(grouping: allShows(), by: \.primaryCategory)
            .map { ShowGroup(category: $0.key, shows: $0.value.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }) }
            .sorted { $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending }
    }

    @discardableResult
    public func subscribe(feedURL: URL, feed: ParsedFeed, validators: PrivacyHTTPClient.Validators? = nil) -> Show {
        let show = self.show(feedURL: feedURL) ?? {
            let s = Show(feedURL: feedURL)
            s.sortIndex = allShows().count
            context.insert(s)
            return s
        }()
        apply(feed, to: show, validators: validators)
        onChange?()
        return show
    }

    /// Updates show metadata and inserts or updates episodes by GUID. Listening state is never touched.
    public func apply(_ feed: ParsedFeed, to show: Show, validators: PrivacyHTTPClient.Validators? = nil) {
        show.title = feed.title.isEmpty ? (show.feedURL?.host ?? String(localized: "Untitled", bundle: .module, comment: "Title for a show whose feed has no title or address")) : feed.title
        show.author = feed.author
        show.summary = feed.summary
        show.imageURLString = feed.imageURL?.absoluteString
        show.linkString = feed.link?.absoluteString
        show.categories = feed.categories
        show.podcastGUID = feed.podcastGUID
        show.isLocked = feed.locked?.isLocked ?? false
        show.isExplicit = feed.isExplicit
        show.language = feed.language
        show.fundingData = JSONBox.encode(feed.funding)
        show.personsData = JSONBox.encode(feed.persons)
        show.valueData = JSONBox.encode(feed.value)
        show.locationName = feed.location?.name
        show.hasLiveItem = feed.hasLiveItem
        show.lastRefreshedAt = Date()
        if let validators { show.etag = validators.etag; show.lastModified = validators.lastModified }

        var existing: [String: Episode] = [:]
        for ep in show.episodes ?? [] { existing[ep.guid] = ep }
        for p in feed.episodes {
            guard let enclosure = p.enclosure else { continue } // nothing to play
            let ep = existing[p.guid] ?? {
                let e = Episode(key: "\(show.feedURLString)|\(p.guid)")
                e.guid = p.guid
                context.insert(e)
                e.show = show
                return e
            }()
            ep.title = p.title
            ep.summary = p.summary
            ep.publishedAt = p.publishedAt
            if let d = p.duration, d > 0 { ep.duration = d }
            ep.enclosureURLString = enclosure.url.absoluteString
            ep.enclosureType = enclosure.mimeType
            ep.enclosureLength = enclosure.length ?? 0
            ep.imageURLString = p.imageURL?.absoluteString
            ep.linkString = p.link?.absoluteString
            ep.season = p.season
            ep.number = p.episodeNumber
            ep.isExplicit = p.isExplicit
            if ep.chaptersURLString != p.chaptersURL?.absoluteString { ep.chaptersCache = nil }
            ep.chaptersURLString = p.chaptersURL?.absoluteString
            ep.transcriptsData = JSONBox.encode(p.transcripts)
            ep.soundbitesData = JSONBox.encode(p.soundbites)
            ep.personsData = JSONBox.encode(p.persons)
            ep.valueData = JSONBox.encode(p.value)
            ep.alternatesData = JSONBox.encode(p.alternateEnclosures)
            ep.fundingData = JSONBox.encode(p.funding)
            ep.locationName = p.location?.name
        }
        try? context.save()
    }

    public func unsubscribe(_ show: Show) {
        onUnsubscribe?(show.feedURLString)
        context.delete(show)
        try? context.save()
        onChange?()
    }

    // MARK: Episodes

    public enum EpisodeFilter: String, CaseIterable, Sendable { case unplayed, inProgress, played, all }

    public func episodes(_ filter: EpisodeFilter, limit: Int = 200) -> [Episode] {
        var d = FetchDescriptor<Episode>(sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        switch filter {
        case .unplayed: d.predicate = #Predicate { !$0.isPlayed && $0.position < 5 }
        case .inProgress: d.predicate = #Predicate { !$0.isPlayed && $0.position >= 5 }
        case .played: d.predicate = #Predicate { $0.isPlayed }
        case .all: break
        }
        d.fetchLimit = limit
        return (try? context.fetch(d)) ?? []
    }

    public func episode(key: String) -> Episode? {
        var d = FetchDescriptor<Episode>(predicate: #Predicate { $0.key == key })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    public func downloaded() -> [Episode] {
        let done = DownloadState.downloaded.rawValue
        let d = FetchDescriptor<Episode>(predicate: #Predicate { $0.downloadStateRaw == done },
                                         sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        return (try? context.fetch(d)) ?? []
    }

    /// Saves pending changes to disk now, rather than at SwiftData's next autosave.
    public func commit() { try? context.save() }

    public func savePosition(_ episode: Episode, _ seconds: Double) {
        episode.position = max(0, seconds)
        episode.lastPlayedAt = Date()
        if episode.duration > 0, seconds >= episode.duration - 30 { episode.isPlayed = true }
        onChange?()
    }

    public func setPlayed(_ episode: Episode, _ played: Bool) {
        episode.isPlayed = played
        episode.position = played ? episode.duration : 0
        episode.lastPlayedAt = Date() // when it was marked, so the newer state wins on other devices
        if played { dequeue(episode) }
        try? context.save()
        onChange?()
    }

    // MARK: Favourites

    /// Starred shows, by title.
    public func favouriteShows() -> [Show] {
        let d = FetchDescriptor<Show>(predicate: #Predicate { $0.isFavourite }, sortBy: [SortDescriptor(\.title)])
        return (try? context.fetch(d)) ?? []
    }

    public func setFavourite(_ show: Show, _ on: Bool) {
        show.isFavourite = on
        try? context.save()
        onChange?()
    }

    /// Stations, starred ones first, then oldest first.
    public func allStations() -> [Station] {
        let all = (try? context.fetch(FetchDescriptor<Station>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return all.filter(\.isFavourite) + all.filter { !$0.isFavourite }
    }

    public func station(id: UUID) -> Station? {
        var d = FetchDescriptor<Station>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    public func setFavourite(_ station: Station, _ on: Bool) {
        station.isFavourite = on
        try? context.save()
        onChange?()
    }

    /// The newest episode of a show the listener has not finished (in progress counts), else its newest episode.
    public func latestEpisode(of show: Show) -> Episode? {
        let eps = (show.episodes ?? []).sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        return eps.first { !$0.isPlayed } ?? eps.first
    }

    /// A station's episodes, as its detail screen lists them: newest first (or oldest, per the station), unplayed
    /// only unless the station includes played ones.
    public func episodes(of station: Station, limit: Int = 500) -> [Episode] {
        let feeds = Set(station.showFeedURLs)
        let eps = episodes(station.includePlayed ? .all : .unplayed, limit: limit).filter { feeds.contains($0.show?.feedURLString ?? "") }
        return station.newestFirst ? eps : eps.reversed()
    }

    /// Recently played episodes, newest first (finished ones too).
    public func recentlyPlayed(limit: Int = 5) -> [Episode] {
        var d = FetchDescriptor<Episode>(predicate: #Predicate { $0.lastPlayedAt != nil }, sortBy: [SortDescriptor(\.lastPlayedAt, order: .reverse)])
        d.fetchLimit = limit
        return (try? context.fetch(d)) ?? []
    }

    // MARK: Up Next queue

    public func queue() -> [Episode] {
        let d = FetchDescriptor<Episode>(predicate: #Predicate { $0.queueIndex >= 0 }, sortBy: [SortDescriptor(\.queueIndex)])
        return (try? context.fetch(d)) ?? []
    }

    public func enqueue(_ episode: Episode, next: Bool = false) {
        var q = queue().filter { $0.key != episode.key }
        if next { q.insert(episode, at: min(1, q.count)) } else { q.append(episode) }
        renumber(q)
    }

    public func dequeue(_ episode: Episode) {
        renumber(queue().filter { $0.key != episode.key })
        episode.queueIndex = -1
    }

    public func moveQueue(from source: IndexSet, to destination: Int) {
        var q = queue()
        let moving = source.sorted().map { q[$0] }
        for i in source.sorted(by: >) { q.remove(at: i) }
        let insertAt = destination - source.filter { $0 < destination }.count
        q.insert(contentsOf: moving, at: max(0, min(insertAt, q.count)))
        renumber(q)
    }

    private func renumber(_ q: [Episode]) {
        for (i, e) in q.enumerated() { e.queueIndex = i }
        try? context.save()
        onChange?()
    }

    // MARK: Clips

    public func clips() -> [Clip] {
        (try? context.fetch(FetchDescriptor<Clip>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
    }

    /// Publisher soundbites across recent episodes, newest first.
    public func publisherSoundbites(limit: Int = 50) -> [(episode: Episode, soundbite: Soundbite)] {
        episodes(.all, limit: 300).flatMap { ep in ep.soundbites.map { (ep, $0) } }.prefix(limit).map { $0 }
    }

    @discardableResult
    public func addClip(episode: Episode, title: String, start: Double, duration: Double) -> Clip {
        let c = Clip(episodeKey: episode.key, title: title, start: start, duration: min(max(5, duration), 300), isFromPublisher: false)
        context.insert(c)
        try? context.save()
        return c
    }

    public func delete(_ clip: Clip) {
        context.delete(clip)
        try? context.save()
    }

    // MARK: OPML

    public func exportOPML() -> Data {
        OPML.export(allShows().compactMap { s in
            s.feedURL.map { OPMLOutline(title: s.title, feedURL: $0, htmlURL: s.linkString.flatMap(URL.init(string:))) }
        })
    }

    /// Outlines that are not yet subscribed, for the caller to fetch.
    public func newOutlines(fromOPML data: Data) throws -> [OPMLOutline] {
        let known = Set(allShows().map { $0.feedURLString.lowercased() })
        return try OPML.parse(data: data).filter { !known.contains($0.feedURL.absoluteString.lowercased()) }
    }
}
