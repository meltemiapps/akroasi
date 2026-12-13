import Foundation
import Testing
import SwiftData
@testable import PodcastStore
import PodcastCore

@MainActor
@Suite("CarPlay menu")
struct CarPlayMenuTests {
    private func makeStore() -> LibraryStore {
        LibraryStore(context: ModelContext(PodcastSchema.makeContainer(iCloud: false, inMemory: true)))
    }

    private static func feed(_ name: String, episodes: Int = 30) -> ParsedFeed {
        var f = ParsedFeed()
        f.title = name
        f.author = "\(name) author"
        f.episodes = (0..<episodes).map { i in
            var p = ParsedEpisode()
            p.guid = "\(name)-\(i)"
            p.title = "\(name) \(i)"
            p.publishedAt = Date(timeIntervalSince1970: TimeInterval(1_000_000 - i))
            p.duration = 1800
            p.enclosure = Enclosure(url: URL(string: "https://example.org/\(name)/\(i).mp3")!)
            return p
        }
        return f
    }

    private func url(_ n: String) -> URL { URL(string: "https://example.org/\(n).xml")! }

    @Test func tabsFitCarPlaysLimit() {
        #expect(CarPlayMenu.tabs(maximum: 5).tabs == [.upNext, .favourites, .library, .stations, .downloaded])
        #expect(CarPlayMenu.tabs(maximum: 5).downloadedInLibrary == false)
        let four = CarPlayMenu.tabs(maximum: 4)
        #expect(four.tabs == [.upNext, .favourites, .library, .stations])
        #expect(four.downloadedInLibrary)
    }

    @Test func favouritesFirstAndCapsRespected() throws {
        let s = makeStore()
        for n in ["alpha", "beta", "gamma"] { s.subscribe(feedURL: url(n), feed: Self.feed(n)) }
        s.setFavourite(try #require(s.show(feedURL: url("gamma"))), true)
        let station = Station(name: "Drive", showFeedURLs: [url("beta").absoluteString])
        s.context.insert(station)
        s.setFavourite(station, true)

        let library = CarPlayMenu.rows(.library, store: s, limit: 12)
        #expect(library.map(\.title) == ["gamma", "alpha", "beta"])
        #expect(library.allSatisfy { $0.opensList })

        let favourites = CarPlayMenu.rows(.favourites, store: s, limit: 12)
        #expect(favourites.map(\.title) == ["gamma", "Drive"])
        #expect(favourites[0].action == .playLatest(feedURL: url("gamma").absoluteString))
        #expect(favourites[0].detail == "gamma 0")
        #expect(favourites[1].action == .playStation(id: station.id))

        let episodes = CarPlayMenu.episodes(of: url("alpha").absoluteString, store: s, limit: 12)
        #expect(episodes.count == 12) // 30 in the feed, capped
        #expect(episodes.first?.title == "alpha 0")
        #expect(CarPlayMenu.rows(.library, store: s, limit: 2).count == 2)
    }

    @Test func upNextMarksThePlayingEpisode() throws {
        let s = makeStore()
        s.subscribe(feedURL: url("alpha"), feed: Self.feed("alpha", episodes: 3))
        let a0 = try #require(s.episode(key: "\(url("alpha").absoluteString)|alpha-0"))
        let a1 = try #require(s.episode(key: "\(url("alpha").absoluteString)|alpha-1"))
        s.enqueue(a0); s.enqueue(a1)
        s.savePosition(a1, 600)
        let rows = CarPlayMenu.rows(.upNext, store: s, limit: 12, playingKey: a1.key)
        #expect(rows.map(\.isPlaying) == [false, true])
        #expect(rows[0].detail == "alpha · 30:00")
        #expect(rows[1].detail == "alpha · 20:00") // time left
        #expect(rows[0].action == .playEpisode(key: a0.key))
    }

    /// Greek and very long titles reach CarPlay whole: CarPlay truncates them itself, so the rows must not.
    @Test func greekAndLongTitlesPassThroughWhole() throws {
        let s = makeStore()
        let greekShow = "Ιστορία μιας πόλης"
        let longTitle = "Τι δικαιώματα είχες αν ήσουν γυναίκα στην Αρχαία Αθήνα; Μια πολύ μεγάλη συζήτηση για το δίκαιο, την οικογένεια και την πόλη"
        var f = Self.feed(greekShow, episodes: 2)
        f.episodes[0].title = longTitle
        s.subscribe(feedURL: url("greek"), feed: f)
        s.subscribe(feedURL: url("long"), feed: Self.feed(String(repeating: "A very long show name ", count: 6)))
        let show = try #require(s.show(feedURL: url("greek")))
        s.setFavourite(show, true)
        let first = try #require(s.episode(key: "\(url("greek").absoluteString)|\(greekShow)-0"))
        s.enqueue(first)

        let library = CarPlayMenu.rows(.library, store: s, limit: 12)
        #expect(library.first?.title == greekShow) // favourite first
        #expect(library.last?.title.count == 132)

        let favourites = CarPlayMenu.rows(.favourites, store: s, limit: 12)
        #expect(favourites.first?.detail == longTitle)

        let upNext = CarPlayMenu.rows(.upNext, store: s, limit: 12, playingKey: first.key)
        #expect(upNext.first?.title == longTitle)
        #expect(upNext.first?.detail == "\(greekShow) · 30:00")
        #expect(upNext.first?.isPlaying == true)
    }

    @Test func downloadedOpensFromLibraryWhenItHasNoTab() throws {
        let s = makeStore()
        s.subscribe(feedURL: url("alpha"), feed: Self.feed("alpha", episodes: 2))
        #expect(CarPlayMenu.rows(.library, store: s, limit: 12, downloadedInLibrary: true, downloadedTitle: "Downloaded").first?.title == "alpha")
        let ep = try #require(s.episode(key: "\(url("alpha").absoluteString)|alpha-0"))
        ep.downloadState = .downloaded
        let rows = CarPlayMenu.rows(.library, store: s, limit: 12, downloadedInLibrary: true, downloadedTitle: "Downloaded")
        #expect(rows.first?.action == .openDownloaded)
        #expect(CarPlayMenu.rows(.downloaded, store: s, limit: 12).map(\.title) == ["alpha 0"])
    }
}
