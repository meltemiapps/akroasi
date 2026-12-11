import Foundation
import SwiftData
import PodcastCore

extension LibraryStore {
    /// What is playing, as the app's player knows it.
    public struct PlayerState: Sendable {
        public var episodeKey: String
        public var position: Double
        public var duration: Double
        public var isPlaying: Bool
        public var rate: Double
        public var chapters: [SharedSnapshot.ChapterMark]
        public var skipBack: Double
        public var skipForward: Double

        public init(episodeKey: String, position: Double, duration: Double, isPlaying: Bool, rate: Double = 1,
                    chapters: [SharedSnapshot.ChapterMark] = [], skipBack: Double = 15, skipForward: Double = 30) {
            self.episodeKey = episodeKey; self.position = position; self.duration = duration
            self.isPlaying = isPlaying; self.rate = rate
            self.chapters = chapters; self.skipBack = skipBack; self.skipForward = skipForward
        }
    }

    /// The shared snapshot for the widgets and the Watch, and the artwork it needs (thumbnail name → source URL).
    /// Favourites: starred shows by title, then starred stations (artwork from their first show).
    public func sharedSnapshot(player: PlayerState?, updatedAt: Date = Date()) -> (snapshot: SharedSnapshot, artwork: [String: URL]) {
        var artwork: [String: URL] = [:]
        func art(_ url: URL?) -> String? {
            guard let url else { return nil }
            let name = SharedSnapshot.artworkFileName(for: url)
            artwork[name] = url
            return name
        }
        func item(_ ep: Episode, position: Double? = nil, duration: Double? = nil) -> SharedSnapshot.EpisodeItem {
            .init(id: ep.key, title: ep.title, showTitle: ep.show?.title ?? "", feedURL: ep.show?.feedURLString ?? "",
                  position: position ?? ep.position, duration: duration ?? ep.duration, artwork: art(ep.imageURL))
        }

        var nowPlaying: SharedSnapshot.NowPlaying?
        if let p = player, let ep = episode(key: p.episodeKey) {
            nowPlaying = .init(episode: item(ep, position: p.position, duration: p.duration > 0 ? p.duration : ep.duration),
                               isPlaying: p.isPlaying, rate: p.rate, chapters: p.chapters,
                               skipBack: p.skipBack, skipForward: p.skipForward)
        }
        let playingKey = nowPlaying?.episode.id
        let upNext = queue().filter { $0.key != playingKey }.prefix(SharedSnapshot.maxUpNext).map { item($0) }

        var favourites: [SharedSnapshot.Favourite] = favouriteShows().map {
            .init(kind: .show, id: $0.feedURLString, title: $0.title, artwork: art($0.imageURL), unplayed: $0.unplayedCount)
        }
        // Stations, starred first (allStations' order); artwork from their first show.
        let shows = Dictionary(allShows().map { ($0.feedURLString, $0) }, uniquingKeysWith: { a, _ in a })
        let stationItems = allStations().prefix(SharedSnapshot.maxStations).map { st in
            (st.isFavourite, SharedSnapshot.Favourite(kind: .station, id: st.id.uuidString, title: st.name,
                                                       artwork: art(st.showFeedURLs.lazy.compactMap { shows[$0]?.imageURL }.first)))
        }
        favourites += stationItems.filter(\.0).map(\.1)
        favourites = Array(favourites.prefix(SharedSnapshot.maxFavourites))

        // Recently played: unfinished ones, so "resume" always has something to resume.
        let recent = recentlyPlayed(limit: 20).filter { !$0.isPlayed && $0.key != playingKey }
            .prefix(SharedSnapshot.maxRecent).map { item($0) }

        let snapshot = SharedSnapshot(updatedAt: updatedAt, nowPlaying: nowPlaying, upNext: Array(upNext),
                                      favourites: favourites, recent: Array(recent), stations: stationItems.map(\.1))
        // Only artwork the capped snapshot still refers to.
        let used = snapshot.artworkFiles
        return (snapshot, artwork.filter { used.contains($0.key) })
    }
}
