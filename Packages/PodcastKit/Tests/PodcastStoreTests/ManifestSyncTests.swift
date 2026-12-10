import Foundation
import Testing
import SwiftData
@testable import PodcastStore
import PodcastCore

@MainActor
@Suite("Manifest sync and rebuild")
struct ManifestSyncTests {
    private func makeStore() -> LibraryStore {
        LibraryStore(context: ModelContext(PodcastSchema.makeContainer(iCloud: false, inMemory: true)))
    }

    nonisolated private static func feed(_ name: String, episodes: Int = 3) -> ParsedFeed {
        var f = ParsedFeed()
        f.title = name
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

    private func freshDefaults() -> UserDefaults {
        let name = "manifest-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// Counts fetches and the most running at once.
    private actor FetchLog {
        var urls: [URL] = []
        var running = 0, peak = 0
        func start(_ u: URL) { urls.append(u); running += 1; peak = max(peak, running) }
        func end() { running -= 1 }
    }

    @Test func snapshotThenRebuildRestoresLibrary() async throws {
        // Device A: three shows, a resume point, a queue and a per-show speed.
        let a = makeStore()
        let feeds = ["alpha", "beta", "gamma"]
        for n in feeds { a.subscribe(feedURL: URL(string: "https://example.org/\(n).xml")!, feed: Self.feed(n)) }
        let alpha = try #require(a.show(feedURL: URL(string: "https://example.org/alpha.xml")!))
        alpha.playbackSpeed = 1.5
        alpha.skipIntroSeconds = 20
        let ep = try #require(a.episode(key: "https://example.org/beta.xml|beta-1"))
        a.savePosition(ep, 900)
        a.enqueue(try #require(a.episode(key: "https://example.org/gamma.xml|gamma-0")))
        a.enqueue(ep)
        let manifest = a.manifest()
        #expect(manifest.subscriptions.count == 3)
        #expect(manifest.positions.map(\.episode.key) == ["https://example.org/beta.xml|beta-1"])
        #expect(manifest.queue.map(\.episodeID) == ["gamma-0", "beta-1"])

        // Device B: empty, rebuilt from the manifest through a fake fetch.
        let b = makeStore()
        #expect(LibraryRebuild.isNeeded(store: b, manifest: manifest))
        let log = FetchLog()
        let rebuild = LibraryRebuild(store: b) { url in
            await log.start(url)
            try await Task.sleep(for: .milliseconds(20))
            await log.end()
            let name = url.deletingPathExtension().lastPathComponent
            return (Self.feed(name), nil)
        }
        let result = await rebuild.run(manifest)
        #expect(result.added == 3 && result.failed.isEmpty)
        #expect(Set(b.allShows().map(\.feedURLString)) == Set(feeds.map { "https://example.org/\($0).xml" }))
        #expect(b.show(feedURL: URL(string: "https://example.org/alpha.xml")!)?.playbackSpeed == 1.5)
        #expect(b.show(feedURL: URL(string: "https://example.org/alpha.xml")!)?.skipIntroSeconds == 20)
        #expect(b.episode(key: "https://example.org/beta.xml|beta-1")?.position == 900)
        #expect(b.queue().map(\.guid) == ["gamma-0", "beta-1"])
        #expect(!LibraryRebuild.isNeeded(store: b, manifest: manifest))

        // Running again fetches nothing and changes nothing.
        let fetchedBefore = await log.urls.count
        let again = await rebuild.run(manifest)
        #expect(again.added == 0 && again.alreadyFollowed == 3)
        #expect(await log.urls.count == fetchedBefore)
        #expect(b.allShows().count == 3)
        #expect(b.queue().map(\.guid) == ["gamma-0", "beta-1"])
    }

    @Test func rebuildFetchesAtMostFourAtATimeAndReportsFailures() async {
        let manifest = LibraryManifest(subscriptions: (0..<12).map {
            .init(feedURL: "https://example.org/show\($0).xml", addedAt: Date(timeIntervalSince1970: TimeInterval($0)))
        })
        let store = makeStore()
        let log = FetchLog()
        let result = await LibraryRebuild(store: store) { url in
            await log.start(url)
            try? await Task.sleep(for: .milliseconds(30))
            await log.end()
            if url.lastPathComponent == "show5.xml" { throw URLError(.timedOut) }
            return (Self.feed(url.deletingPathExtension().lastPathComponent, episodes: 1), nil)
        }.run(manifest)
        #expect(result.added == 11)
        #expect(result.failed == ["https://example.org/show5.xml"])
        #expect(await log.peak <= LibraryRebuild.maxConcurrentFetches)
        #expect(await log.peak > 1)
        #expect(store.allShows().count == 11)
    }

    @Test func olderResumePointDoesNotOverwriteNewerLocalOne() throws {
        let store = makeStore()
        let url = URL(string: "https://example.org/alpha.xml")!
        store.subscribe(feedURL: url, feed: Self.feed("alpha"))
        let ep = try #require(store.episode(key: "\(url.absoluteString)|alpha-0"))
        store.savePosition(ep, 600) // lastPlayedAt = now
        let stale = LibraryManifest(positions: [.init(episode: .init(feedURL: url.absoluteString, episodeID: "alpha-0"),
                                                      seconds: 30, updatedAt: Date(timeIntervalSinceNow: -3600))])
        store.applyManifestState(stale, includeQueue: false)
        #expect(ep.position == 600)
    }

    @Test func manifestStoreDebouncesWritesAndKeepsOtherDevicesPositions() async throws {
        let defaults = freshDefaults()
        let store = makeStore()
        let manifests = ManifestStore(defaults: defaults, cloud: nil, debounce: .milliseconds(100))
        var snapshots = 0
        manifests.source = { snapshots += 1; return store.manifest() }
        store.onChange = { manifests.scheduleWrite() }

        // A resume point from another device arrives first.
        let elsewhere = LibraryManifest(updatedAt: Date(timeIntervalSinceNow: -60), positions: [
            .init(episode: .init(feedURL: "https://example.org/other.xml", episodeID: "x"), seconds: 42, updatedAt: Date(timeIntervalSinceNow: -60))
        ])
        var external: LibraryManifest?
        manifests.onExternalChange = { external = $0 }
        manifests.receive(elsewhere)
        #expect(external?.positions.count == 1)

        // Several quick changes, one write.
        for n in ["alpha", "beta", "gamma"] { store.subscribe(feedURL: URL(string: "https://example.org/\(n).xml")!, feed: Self.feed(n)) }
        #expect(snapshots == 0)
        try await Task.sleep(for: .milliseconds(400))
        #expect(snapshots == 1)
        #expect(manifests.manifest.subscriptions.count == 3)
        #expect(manifests.manifest.positions.map(\.seconds) == [42])

        // Persisted, and read back by a new store.
        let reopened = ManifestStore(defaults: defaults, cloud: nil)
        #expect(reopened.manifest == manifests.manifest)
    }

    @Test func flushWritesAPendingChangeAtOnce() {
        let defaults = freshDefaults()
        let store = makeStore()
        let manifests = ManifestStore(defaults: defaults, cloud: nil, debounce: .seconds(60))
        manifests.source = { store.manifest() }
        store.onChange = { manifests.scheduleWrite() }
        store.subscribe(feedURL: URL(string: "https://example.org/alpha.xml")!, feed: Self.feed("alpha"))
        #expect(defaults.data(forKey: ManifestStore.key) == nil)
        manifests.flush()
        #expect(defaults.data(forKey: ManifestStore.key) != nil)
        #expect(manifests.manifest.subscriptions.map(\.feedURL) == ["https://example.org/alpha.xml"])
    }
}
