import Foundation
import SwiftData
import PodcastCore

/// What CarPlay lists, as plain data, so the rules (order, favourites first, item caps) are testable without the
/// CarPlay framework. The app's scene delegate turns these rows into `CPListItem`s.
public enum CarPlayMenu {
    public enum Tab: String, CaseIterable, Sendable { case upNext, favourites, library, stations, downloaded }

    public enum Action: Equatable, Sendable {
        case playEpisode(key: String)
        /// Opens the show's episode list (Library).
        case openShow(feedURL: String)
        /// Plays the show's latest unplayed episode (Favourites: one tap while driving).
        case playLatest(feedURL: String)
        case playStation(id: UUID)
        /// The Downloaded list, when it has no tab of its own.
        case openDownloaded
    }

    public struct Row: Equatable, Sendable {
        public var title: String
        public var detail: String
        public var artworkURL: URL?
        public var action: Action
        public var isPlaying: Bool
        /// Shows and stations open or play a list; CarPlay draws a disclosure arrow for lists.
        public var opensList: Bool

        public init(title: String, detail: String = "", artworkURL: URL? = nil, action: Action, isPlaying: Bool = false, opensList: Bool = false) {
            self.title = title; self.detail = detail; self.artworkURL = artworkURL; self.action = action
            self.isPlaying = isPlaying; self.opensList = opensList
        }
    }

    /// The tabs that fit. Downloaded is the one left out when CarPlay allows four; it then opens from Library.
    public static func tabs(maximum: Int) -> (tabs: [Tab], downloadedInLibrary: Bool) {
        let all = Tab.allCases
        if maximum >= all.count { return (all, false) }
        let kept = Array(all.filter { $0 != .downloaded }.prefix(max(1, maximum)))
        return (kept, kept.contains(.library))
    }

    /// The rows of a tab, at most `limit` (CarPlay's `CPListTemplate.maximumItemCount`).
    @MainActor
    public static func rows(_ tab: Tab, store: LibraryStore, limit: Int, playingKey: String? = nil,
                            downloadedInLibrary: Bool = false, downloadedTitle: String = "") -> [Row] {
        let rows: [Row]
        switch tab {
        case .upNext:
            rows = store.queue().map { episodeRow($0, playingKey: playingKey) }
        case .favourites:
            let shows = store.favouriteShows().map { show in
                Row(title: show.title, detail: store.latestEpisode(of: show)?.title ?? "", artworkURL: show.imageURL,
                    action: .playLatest(feedURL: show.feedURLString))
            }
            let stations = store.allStations().filter(\.isFavourite).map { stationRow($0, store: store) }
            rows = shows + stations
        case .library:
            let all = store.allShows()
            let shows = (all.filter(\.isFavourite) + all.filter { !$0.isFavourite }).map { show in
                Row(title: show.title, detail: show.author, artworkURL: show.imageURL, action: .openShow(feedURL: show.feedURLString), opensList: true)
            }
            let downloads = downloadedInLibrary && !store.downloaded().isEmpty
                ? [Row(title: downloadedTitle, action: .openDownloaded, opensList: true)] : []
            rows = downloads + shows
        case .stations:
            rows = store.allStations().map { stationRow($0, store: store) }
        case .downloaded:
            rows = store.downloaded().map { episodeRow($0, playingKey: playingKey) }
        }
        return Array(rows.prefix(max(0, limit)))
    }

    /// A show's episodes, newest first, at most `limit`.
    @MainActor
    public static func episodes(of feedURL: String, store: LibraryStore, limit: Int, playingKey: String? = nil) -> [Row] {
        guard let show = store.allShows().first(where: { $0.feedURLString == feedURL }) else { return [] }
        let eps = (show.episodes ?? []).sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        return eps.prefix(max(0, limit)).map { episodeRow($0, playingKey: playingKey) }
    }

    @MainActor
    static func episodeRow(_ ep: Episode, playingKey: String?) -> Row {
        var detail = ep.show?.title ?? ""
        let left = ep.isInProgress ? ep.remaining : ep.duration
        if left > 0 { detail += (detail.isEmpty ? "" : " · ") + TimeParsing.format(left) }
        return Row(title: ep.title, detail: detail, artworkURL: ep.imageURL, action: .playEpisode(key: ep.key), isPlaying: ep.key == playingKey)
    }

    @MainActor
    static func stationRow(_ st: Station, store: LibraryStore) -> Row {
        let shows = Dictionary(store.allShows().map { ($0.feedURLString, $0) }, uniquingKeysWith: { a, _ in a })
        let cover = st.showFeedURLs.lazy.compactMap { shows[$0]?.imageURL }.first
        return Row(title: st.name, artworkURL: cover, action: .playStation(id: st.id))
    }
}
