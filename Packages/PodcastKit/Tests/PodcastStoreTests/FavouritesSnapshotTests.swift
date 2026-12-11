import Foundation
import Testing
import SwiftData
@testable import PodcastStore
import PodcastCore

@MainActor
@Suite("Favourites and the shared snapshot")
struct FavouritesSnapshotTests {
    private func makeStore() -> LibraryStore {
        LibraryStore(context: ModelContext(PodcastSchema.makeContainer(iCloud: false, inMemory: true)))
    }

    private static func feed(_ name: String, episodes: Int = 3) -> ParsedFeed {
        var f = ParsedFeed()
        f.title = name
        f.imageURL = URL(string: "https://example.org/\(name).jpg")
        f.episodes = (0..<episodes).map { i in
            var p = ParsedEpisode()
            p.guid = "\(name)-\(i)"
            p.title = "\(name) \(i)"
            p.publishedAt = Date(timeIntervalSince1970: TimeInterval(1_000_000 - i))
            p.duration = 3600
            p.enclosure = Enclosure(url: URL(string: "https://example.org/\(name)/\(i).mp3")!)
            return p
        }
        return f
    }

    private func url(_ n: String) -> URL { URL(string: "https://example.org/\(n).xml")! }

    @Test func favouriteTravelsInTheManifestOnlyWhenSet() throws {
        let a = makeStore()
        for n in ["alpha", "beta"] { a.subscribe(feedURL: url(n), feed: Self.feed(n)) }
        let alpha = try #require(a.show(feedURL: url("alpha")))
        var changes = 0
        a.onChange = { changes += 1 }
        a.setFavourite(alpha, true)
        #expect(changes == 1)
        #expect(a.favouriteShows().map(\.title) == ["alpha"])

        let m = a.manifest()
        let json = String(decoding: try m.encoded(), as: UTF8.self)
        #expect(json.components(separatedBy: "\"fav\":true").count == 2) // once, for alpha only
        #expect(json.contains("\"v\":3"))
        #expect(try LibraryManifest.decode(m.encoded()).subscriptions.first { $0.feedURL.contains("alpha") }?.isFavourite == true)

        // Another device (Apple TV) picks it up.
        let b = makeStore()
        for n in ["alpha", "beta"] { b.subscribe(feedURL: url(n), feed: Self.feed(n)) }
        b.applyManifestState(try LibraryManifest.decode(m.encoded()), includeQueue: false)
        #expect(b.favouriteShows().map(\.title) == ["alpha"])

        // The newer manifest's star wins a merge.
        var older = m
        older.updatedAt = m.updatedAt.addingTimeInterval(-60)
        var newer = m
        newer.subscriptions = newer.subscriptions.map { var s = $0; s.isFavourite = false; return s }
        #expect(older.merge(newer).subscriptions.allSatisfy { !$0.isFavourite })
    }

    @Test func snapshotListsPlayerUpNextFavouritesAndRecent() throws {
        let s = makeStore()
        for n in ["alpha", "beta", "gamma"] { s.subscribe(feedURL: url(n), feed: Self.feed(n)) }
        let alpha = try #require(s.show(feedURL: url("alpha")))
        s.setFavourite(alpha, true)
        let station = Station(name: "Mornings", showFeedURLs: [url("gamma").absoluteString])
        s.context.insert(station)
        s.setFavourite(station, true)
        s.context.insert(Station(name: "Evenings", showFeedURLs: [url("alpha").absoluteString]))

        let playing = try #require(s.episode(key: "\(url("beta").absoluteString)|beta-0"))
        s.savePosition(playing, 120)
        let resumed = try #require(s.episode(key: "\(url("gamma").absoluteString)|gamma-1"))
        s.savePosition(resumed, 300)
        for i in 0..<3 { s.enqueue(try #require(s.episode(key: "\(url("alpha").absoluteString)|alpha-\(i)"))) }
        s.enqueue(playing)

        let (snap, art) = s.sharedSnapshot(player: .init(episodeKey: playing.key, position: 130, duration: 3600, isPlaying: true, rate: 1.2,
                                                          chapters: [.init(title: "Intro", start: 0)], skipBack: 10, skipForward: 45))
        #expect(snap.nowPlaying?.episode.id == playing.key)
        #expect(snap.nowPlaying?.episode.position == 130)
        #expect(snap.nowPlaying?.isPlaying == true)
        #expect(snap.upNext.map(\.title) == ["alpha 0", "alpha 1", "alpha 2"]) // not the one playing
        #expect(snap.favourites.map(\.title) == ["alpha", "Mornings"])
        #expect(snap.favourites.map(\.kind) == [.show, .station])
        #expect(snap.favourites[1].artwork == SharedSnapshot.artworkFileName(for: URL(string: "https://example.org/gamma.jpg")!))
        #expect(snap.recent.map(\.title) == ["gamma 1"])
        // The Watch: every station, starred first; the chapters and the listener's skip intervals.
        #expect(snap.stations.map(\.title) == ["Mornings", "Evenings"])
        #expect(snap.nowPlaying?.chapters.map(\.title) == ["Intro"])
        #expect(snap.nowPlaying?.skipForward == 45)
        // Every artwork file the snapshot names has a source, and nothing else.
        #expect(Set(art.keys) == snap.artworkFiles)
    }

    @Test func latestEpisodeAndStationEpisodes() throws {
        let s = makeStore()
        s.subscribe(feedURL: url("alpha"), feed: Self.feed("alpha"))
        let alpha = try #require(s.show(feedURL: url("alpha")))
        #expect(s.latestEpisode(of: alpha)?.title == "alpha 0")
        s.setPlayed(try #require(s.episode(key: "\(url("alpha").absoluteString)|alpha-0")), true)
        #expect(s.latestEpisode(of: alpha)?.title == "alpha 1")
        let st = Station(name: "All", showFeedURLs: [url("alpha").absoluteString])
        s.context.insert(st)
        #expect(s.episodes(of: st).map(\.title) == ["alpha 1", "alpha 2"])
        st.newestFirst = false
        #expect(s.episodes(of: st).map(\.title) == ["alpha 2", "alpha 1"])
        #expect(s.station(id: st.id) === st)
    }
}
