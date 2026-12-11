import Foundation
import Testing
@testable import PodcastCore

@Suite("Manifest unfollows and finished episodes")
struct ManifestRemovalTests {
    private func date(_ t: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + t)) }
    private func ref(_ f: String, _ e: String) -> LibraryManifest.EpisodeRef { .init(feedURL: f, episodeID: e) }
    private let show = "https://a.example/feed"

    @Test func unfollowOnOneDeviceRemovesShowEverywhere() {
        // Device A unfollows; device B still lists the show with its original date.
        var a = LibraryManifest(updatedAt: date(100), subscriptions: [.init(feedURL: show, addedAt: date(1))])
        a.recordRemoval(feedURL: show, at: date(100))
        let b = LibraryManifest(updatedAt: date(200), subscriptions: [.init(feedURL: show, addedAt: date(1))])
        #expect(a.merge(b).subscriptions.isEmpty)
        #expect(b.merge(a).subscriptions.isEmpty)
        #expect(a.merge(b).removed.map(\.feedURL) == [show])
    }

    @Test func followingAgainAfterUnfollowWins() {
        var a = LibraryManifest(updatedAt: date(100))
        a.recordRemoval(feedURL: show, at: date(100))
        let b = LibraryManifest(updatedAt: date(300), subscriptions: [.init(feedURL: "https://A.example/feed", addedAt: date(250))])
        let merged = a.merge(b)
        #expect(merged.subscriptions.count == 1)
        #expect(merged.subscriptions.first?.addedAt == date(250))
        #expect(merged.removed.isEmpty)
    }

    @Test func latestUnfollowKept() {
        var a = LibraryManifest(updatedAt: date(10)); a.recordRemoval(feedURL: show, at: date(10))
        var b = LibraryManifest(updatedAt: date(20)); b.recordRemoval(feedURL: show, at: date(20))
        #expect(a.merge(b).removed.first?.removedAt == date(20))
        #expect(b.merge(a).removed.first?.removedAt == date(20))
    }

    @Test func oldUnfollowsExpire() {
        var a = LibraryManifest(updatedAt: date(0)); a.recordRemoval(feedURL: show, at: date(0))
        let later = LibraryManifest(updatedAt: date(Int(LibraryManifest.removalRetention) + 10))
        #expect(a.merge(later).removed.isEmpty)
    }

    @Test func finishedEpisodeBeatsOlderResumePoint() {
        let e = ref(show, "ep1")
        let a = LibraryManifest(updatedAt: date(10), positions: [.init(episode: e, seconds: 1200, updatedAt: date(10))])
        let b = LibraryManifest(updatedAt: date(20), positions: [.init(episode: e, seconds: 0, updatedAt: date(20), finished: true)])
        #expect(a.merge(b).positions.first?.finished == true)
        #expect(b.merge(a).positions.first?.finished == true)
    }

    @Test func removalsAndFinishedRoundTrip() throws {
        var m = LibraryManifest(updatedAt: date(50), subscriptions: [.init(feedURL: "https://b.example/feed", addedAt: date(1))],
                                positions: [.init(episode: ref(show, "x"), seconds: 0, updatedAt: date(40), finished: true)])
        m.recordRemoval(feedURL: show, at: date(45))
        let back = try LibraryManifest.decode(try m.encoded())
        #expect(back == m)
        #expect(back.schemaVersion == 3)
    }

    @Test func version2ManifestStillDecodes() throws {
        let v2 = #"{"v":2,"d":1700000100,"s":[{"f":"https://a.example/feed","a":1700000000}],"q":[],"p":[{"r":{"f":"https://a.example/feed","e":"ep1"},"t":120,"u":1700000050}]}"#
        let m = try LibraryManifest.decode(Data(v2.utf8))
        #expect(m.removed.isEmpty)
        #expect(m.positions.first?.finished == false)
        #expect(m.subscriptions.count == 1)
    }
}
