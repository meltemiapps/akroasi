import Foundation
import Testing
@testable import PodcastCore

@Suite("Library manifest")
struct LibraryManifestTests {
    private func date(_ s: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + s)) }
    private func ref(_ feed: String, _ ep: String) -> LibraryManifest.EpisodeRef { .init(feedURL: feed, episodeID: ep) }

    @Test func roundTrip() throws {
        let m = LibraryManifest(
            updatedAt: date(100),
            subscriptions: [
                .init(feedURL: "https://a.example/feed", podcastGUID: "guid-a", addedAt: date(1), playbackSpeed: 1.5, skipIntroSeconds: 30, skipOutroSeconds: 10),
                .init(feedURL: "https://b.example/rss", addedAt: date(2))
            ],
            queue: [ref("https://a.example/feed", "ep1"), ref("https://b.example/rss", "https://b.example/2.mp3")],
            positions: [.init(episode: ref("https://a.example/feed", "ep1"), seconds: 754, updatedAt: date(90))]
        )
        let back = try LibraryManifest.decode(m.encoded())
        #expect(back == m)
        #expect(back.schemaVersion == LibraryManifest.currentSchemaVersion)
        #expect(back.queue.first?.key == "https://a.example/feed|ep1")
    }

    @Test func positionsAreCappedToTheMostRecent() {
        let positions = (0..<250).map { LibraryManifest.Position(episode: ref("f", "e\($0)"), seconds: 60, updatedAt: date($0)) }
        let m = LibraryManifest(positions: positions)
        #expect(m.positions.count == LibraryManifest.maxPositions)
        #expect(m.positions.first?.episode.episodeID == "e249")
        #expect(!m.positions.contains { $0.episode.episodeID == "e49" })
        #expect(m.positions.contains { $0.episode.episodeID == "e50" })
    }

    @Test func mergeUnionsSubscriptions() {
        let a = LibraryManifest(updatedAt: date(10), subscriptions: [
            .init(feedURL: "https://a.example/feed", addedAt: date(5), playbackSpeed: 1.2),
            .init(feedURL: "https://shared.example/feed", addedAt: date(3))
        ])
        let b = LibraryManifest(updatedAt: date(20), subscriptions: [
            .init(feedURL: "https://SHARED.example/feed", podcastGUID: "g", addedAt: date(8), playbackSpeed: 2),
            .init(feedURL: "https://b.example/feed", addedAt: date(9))
        ])
        let merged = a.merge(b)
        #expect(merged.subscriptions.count == 3)
        let shared = merged.subscriptions.first { $0.feedURL.lowercased() == "https://shared.example/feed" }
        #expect(shared?.addedAt == date(3))          // earliest date added
        #expect(shared?.playbackSpeed == 2)          // settings from the newer manifest
        #expect(shared?.podcastGUID == "g")
        #expect(merged.subscriptions.map(\.feedURL).contains("https://a.example/feed"))
        #expect(merged.updatedAt == date(20))
        // Merging is symmetric for subscriptions.
        #expect(Set(b.merge(a).subscriptions.map { $0.feedURL.lowercased() }) == Set(merged.subscriptions.map { $0.feedURL.lowercased() }))
    }

    @Test func mergeKeepsNewestPositionPerEpisode() {
        let e1 = ref("f", "1"), e2 = ref("f", "2"), e3 = ref("f", "3")
        let a = LibraryManifest(updatedAt: date(50), positions: [
            .init(episode: e1, seconds: 100, updatedAt: date(10)),
            .init(episode: e2, seconds: 500, updatedAt: date(40))
        ])
        let b = LibraryManifest(updatedAt: date(30), positions: [
            .init(episode: e1, seconds: 300, updatedAt: date(20)),
            .init(episode: e2, seconds: 200, updatedAt: date(15)),
            .init(episode: e3, seconds: 60, updatedAt: date(25))
        ])
        let merged = a.merge(b)
        let byKey = Dictionary(uniqueKeysWithValues: merged.positions.map { ($0.episode, $0.seconds) })
        #expect(byKey == [e1: 300, e2: 500, e3: 60])
        #expect(b.merge(a).positions == merged.positions)
    }

    @Test func mergeTakesQueueFromNewerManifest() {
        let older = LibraryManifest(updatedAt: date(10), queue: [ref("f", "old1"), ref("f", "old2")])
        let newer = LibraryManifest(updatedAt: date(20), queue: [ref("f", "new1")])
        #expect(older.merge(newer).queue == newer.queue)
        #expect(newer.merge(older).queue == newer.queue)
        // An empty queue that is newer means the listener cleared it.
        let cleared = LibraryManifest(updatedAt: date(30), queue: [])
        #expect(newer.merge(cleared).queue.isEmpty)
    }

    @Test func mergeCapsPositions() {
        let a = LibraryManifest(positions: (0..<150).map { .init(episode: ref("a", "\($0)"), seconds: 1, updatedAt: date($0)) })
        let b = LibraryManifest(positions: (0..<150).map { .init(episode: ref("b", "\($0)"), seconds: 1, updatedAt: date($0 * 2)) })
        #expect(a.merge(b).positions.count == LibraryManifest.maxPositions)
    }

    @Test func fiveHundredSubscriptionsStayWellUnder400KB() throws {
        let subs = (0..<500).map { i in
            LibraryManifest.Subscription(
                feedURL: "https://feeds.some-podcast-host.example.com/shows/\(i)/a-fairly-long-show-name-\(i)/rss.xml?format=audio",
                podcastGUID: "917393e3-1b1e-5cef-ace4-\(String(format: "%012d", i))",
                addedAt: date(i), playbackSpeed: i % 3 == 0 ? 1.5 : 0, skipIntroSeconds: i % 5 == 0 ? 45 : 0)
        }
        let feed = subs[0].feedURL
        let queue = (0..<100).map { ref(feed, "https://media.some-podcast-host.example.com/episodes/\($0)/episode-\($0).mp3") }
        let positions = (0..<300).map {
            LibraryManifest.Position(episode: ref(subs[$0 % 500].feedURL, "tag:host.example,2026:episode-\($0)-a1b2c3d4"),
                                     seconds: Double($0 * 37), updatedAt: date($0))
        }
        let m = LibraryManifest(updatedAt: date(1000), subscriptions: subs, queue: queue, positions: positions)
        let data = try m.encoded()
        #expect(data.count < 400_000)
        #expect(try LibraryManifest.decode(data) == m)
    }

    @Test func migratesSchemaVersion1() throws {
        let v1 = #"{"v":1,"d":1700000100,"s":["https://a.example/feed","https://b.example/rss"],"q":[{"f":"https://a.example/feed","e":"ep1"}],"p":[{"r":{"f":"https://a.example/feed","e":"ep1"},"t":120,"u":1700000050}]}"#
        let m = try LibraryManifest.decode(Data(v1.utf8))
        #expect(m.schemaVersion == LibraryManifest.currentSchemaVersion)
        #expect(m.updatedAt == date(100))
        #expect(m.subscriptions.map(\.feedURL) == ["https://a.example/feed", "https://b.example/rss"])
        #expect(m.subscriptions.allSatisfy { $0.playbackSpeed == 0 && $0.podcastGUID == nil })
        #expect(m.queue == [ref("https://a.example/feed", "ep1")])
        #expect(m.positions.first?.seconds == 120)
        // Written back as the current version.
        let again = try LibraryManifest.decode(m.encoded())
        #expect(again == m)
        #expect(String(decoding: try m.encoded(), as: UTF8.self).contains("\"v\":\(LibraryManifest.currentSchemaVersion)"))
    }

    @Test func versionMissingIsTreatedAsVersion1AndUnknownKeysAreIgnored() throws {
        let m = try LibraryManifest.decode(Data(#"{"s":["https://a.example/feed"],"x":"future"}"#.utf8))
        #expect(m.subscriptions.count == 1)
        #expect(m.queue.isEmpty && m.positions.isEmpty)
    }
}
