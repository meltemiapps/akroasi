import Foundation
import Testing
import SwiftData
@testable import PodcastStore
import PodcastCore

@MainActor
@Suite("Unfollows and finished episodes across devices")
struct ManifestRemovalSyncTests {
    private func makeStore() -> LibraryStore {
        LibraryStore(context: ModelContext(PodcastSchema.makeContainer(iCloud: false, inMemory: true)))
    }

    private func freshDefaults() -> UserDefaults {
        let name = "removal-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    nonisolated private static func feed(_ name: String) -> ParsedFeed {
        var f = ParsedFeed()
        f.title = name
        f.episodes = (0..<2).map { i in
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

    @Test func unfollowIsNotUndoneByTheNextWriteAndReachesTheOtherDevice() async throws {
        // Device A follows two shows and publishes.
        let a = makeStore()
        let manifests = ManifestStore(defaults: freshDefaults(), cloud: nil, debounce: .milliseconds(50))
        manifests.source = { a.manifest() }
        a.onChange = { manifests.scheduleWrite() }
        a.onUnsubscribe = { manifests.recordRemoval(feedURL: $0) }
        let alphaURL = URL(string: "https://example.org/alpha.xml")!
        a.subscribe(feedURL: alphaURL, feed: Self.feed("alpha"))
        a.subscribe(feedURL: URL(string: "https://example.org/beta.xml")!, feed: Self.feed("beta"))
        try await Task.sleep(for: .milliseconds(200))
        #expect(manifests.manifest.subscriptions.count == 2)

        // Device B (Apple TV) has both.
        let b = makeStore()
        b.subscribe(feedURL: alphaURL, feed: Self.feed("alpha"))
        b.subscribe(feedURL: URL(string: "https://example.org/beta.xml")!, feed: Self.feed("beta"))
        b.show(feedURL: alphaURL)?.subscribedAt = Date(timeIntervalSinceNow: -3600)

        // A unfollows alpha; the debounced write must not bring it back from the stored manifest.
        a.unsubscribe(try #require(a.show(feedURL: alphaURL)))
        try await Task.sleep(for: .milliseconds(200))
        #expect(manifests.manifest.subscriptions.map(\.feedURL) == ["https://example.org/beta.xml"])
        #expect(manifests.manifest.removed.map(\.feedURL) == [alphaURL.absoluteString])

        // B applies the manifest and drops alpha.
        b.applyManifestState(manifests.manifest, includeQueue: false)
        #expect(b.allShows().map(\.feedURLString) == ["https://example.org/beta.xml"])
    }

    @Test func finishedOnOneDeviceIsPlayedOnTheOther() throws {
        let url = URL(string: "https://example.org/alpha.xml")!
        let a = makeStore(), b = makeStore()
        a.subscribe(feedURL: url, feed: Self.feed("alpha"))
        b.subscribe(feedURL: url, feed: Self.feed("alpha"))
        let onB = try #require(b.episode(key: "\(url.absoluteString)|alpha-0"))
        b.savePosition(onB, 600)
        onB.lastPlayedAt = Date(timeIntervalSinceNow: -600)

        let onA = try #require(a.episode(key: "\(url.absoluteString)|alpha-0"))
        a.setPlayed(onA, true)
        let m = a.manifest()
        #expect(m.positions.contains { $0.finished && $0.episode.episodeID == "alpha-0" })

        b.applyManifestState(m, includeQueue: false)
        #expect(onB.isPlayed)
        #expect(!b.episodes(.inProgress).contains { $0.key == onB.key })
    }
}
