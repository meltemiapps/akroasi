import Foundation
import Testing
import SwiftData
@testable import PodcastStore
import PodcastCore

@MainActor
@Suite("Persistence")
struct LibraryStoreTests {
    private func makeStore() -> LibraryStore {
        LibraryStore(context: ModelContext(PodcastSchema.makeContainer(iCloud: false, inMemory: true)))
    }

    private func feed(episodes: [(String, String)]) -> ParsedFeed {
        var f = ParsedFeed()
        f.title = "Show"
        f.categories = ["Technology"]
        f.episodes = episodes.enumerated().map { i, e in
            var p = ParsedEpisode()
            p.guid = e.0
            p.title = e.1
            p.publishedAt = Date(timeIntervalSince1970: TimeInterval(1_000_000 - i))
            p.duration = 600
            p.enclosure = Enclosure(url: URL(string: "https://example.org/\(e.0).mp3")!)
            p.soundbites = [Soundbite(start: 10, duration: 20, title: "Bite \(e.0)")]
            return p
        }
        return f
    }

    @Test func subscribeIsIdempotentAndKeepsListeningState() {
        let store = makeStore()
        let url = URL(string: "https://example.org/feed.xml")!
        let show = store.subscribe(feedURL: url, feed: feed(episodes: [("a", "One"), ("b", "Two")]))
        #expect(show.episodes?.count == 2)

        let a = store.episode(key: "\(url.absoluteString)|a")!
        store.savePosition(a, 120)

        // Refresh with a renamed episode and a new one.
        store.subscribe(feedURL: url, feed: feed(episodes: [("c", "Three"), ("a", "One (edited)"), ("b", "Two")]))
        #expect(store.allShows().count == 1)
        #expect(show.episodes?.count == 3)
        #expect(a.title == "One (edited)")
        #expect(a.position == 120)
    }

    /// A paused episode's position is committed to disk at once, so it is there even if the app is quit straight after.
    @Test func committedPositionSurvivesAFreshContextOnTheSameStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("akroasi-commit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("Library.store")
        let schema = Schema(PodcastSchema.models)
        func container() throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        }

        let feedURL = URL(string: "https://example.org/disk.xml")!
        let key = "\(feedURL.absoluteString)|a"
        do {
            let store = LibraryStore(context: ModelContext(try container()))
            store.subscribe(feedURL: feedURL, feed: feed(episodes: [("a", "One")]))
            store.savePosition(store.episode(key: key)!, 42.5)
            store.commit()
        }

        let fresh = LibraryStore(context: ModelContext(try container()))
        let episode = try #require(fresh.episode(key: key))
        #expect(episode.position == 42.5)
        #expect(episode.lastPlayedAt != nil)
    }

    @Test func filtersAndPlayedThreshold() {
        let store = makeStore()
        let url = URL(string: "https://example.org/f.xml")!
        store.subscribe(feedURL: url, feed: feed(episodes: [("a", "A"), ("b", "B"), ("c", "C")]))
        let a = store.episode(key: "\(url.absoluteString)|a")!
        let b = store.episode(key: "\(url.absoluteString)|b")!
        store.savePosition(a, 60)
        store.savePosition(b, 590) // within 30 s of the end counts as played
        #expect(store.episodes(.inProgress).map(\.guid) == ["a"])
        #expect(store.episodes(.played).map(\.guid) == ["b"])
        #expect(store.episodes(.unplayed).map(\.guid) == ["c"])
    }

    @Test func queueOrdering() {
        let store = makeStore()
        let url = URL(string: "https://example.org/q.xml")!
        store.subscribe(feedURL: url, feed: feed(episodes: [("a", "A"), ("b", "B"), ("c", "C")]))
        let e = ["a", "b", "c"].map { store.episode(key: "\(url.absoluteString)|\($0)")! }
        e.forEach { store.enqueue($0) }
        #expect(store.queue().map(\.guid) == ["a", "b", "c"])
        store.moveQueue(from: IndexSet(integer: 2), to: 0)
        #expect(store.queue().map(\.guid) == ["c", "a", "b"])
        store.dequeue(e[0])
        #expect(store.queue().map(\.guid) == ["c", "b"])
        store.setPlayed(e[2], true)
        #expect(store.queue().map(\.guid) == ["b"])
    }

    @Test func categoriesClipsAndOPML() throws {
        let store = makeStore()
        store.subscribe(feedURL: URL(string: "https://example.org/1.xml")!, feed: feed(episodes: [("a", "A")]))
        var other = feed(episodes: [("x", "X")])
        other.title = "Another"
        other.categories = ["Arts"]
        store.subscribe(feedURL: URL(string: "https://example.org/2.xml")!, feed: other)

        #expect(store.showsByCategory().map(\.category) == ["Arts", "Technology"])
        #expect(store.publisherSoundbites().count == 2)

        let ep = store.episode(key: "https://example.org/1.xml|a")!
        store.addClip(episode: ep, title: "Mine", start: 30, duration: 1000)
        #expect(store.clips().first?.duration == 300)

        let opml = store.exportOPML()
        #expect(try OPML.parse(data: opml).count == 2)
        #expect(try store.newOutlines(fromOPML: opml).isEmpty)
    }
}
