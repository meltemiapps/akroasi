import Foundation
import Testing
@testable import PodcastCore

@Suite("Shared snapshot")
struct SharedSnapshotTests {
    private func item(_ i: Int, title: String = "Episode") -> SharedSnapshot.EpisodeItem {
        .init(id: "https://example.org/feed\(i).xml|guid-\(i)", title: "\(title) \(i)", showTitle: "Show \(i)",
              feedURL: "https://example.org/feed\(i).xml", position: 61.4, duration: 3600,
              artwork: SharedSnapshot.artworkFileName(for: URL(string: "https://example.org/art\(i).jpg")!))
    }

    @Test func roundTrip() throws {
        let s = SharedSnapshot(updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
                               nowPlaying: .init(episode: item(0), isPlaying: true, rate: 1.5),
                               upNext: [item(1), item(2)],
                               favourites: [.init(kind: .show, id: "https://example.org/feed1.xml", title: "Ακρόαση", unplayed: 3),
                                            .init(kind: .station, id: UUID().uuidString, title: "Morning")],
                               recent: [item(3)])
        let back = try SharedSnapshot.decode(s.encoded())
        #expect(back == s)
        #expect(back.nowPlaying?.episode.position == 61) // whole seconds
        #expect(back.favourites.first?.title == "Ακρόαση")
        #expect(back.resumeItem?.id == item(0).id)
    }

    @Test func listsAreCappedAndSizeIsBounded() throws {
        let long = String(repeating: "Λ", count: 5000)
        let many = (0..<50).map { item($0, title: long) }
        let favs = (0..<50).map { SharedSnapshot.Favourite(kind: .show, id: "https://example.org/\($0).xml", title: long,
                                                            artwork: SharedSnapshot.artworkFileName(for: URL(string: "https://example.org/\($0).png")!)) }
        let s = SharedSnapshot(nowPlaying: .init(episode: item(99, title: long), isPlaying: false), upNext: many, favourites: favs, recent: many)
        #expect(s.upNext.count == SharedSnapshot.maxUpNext)
        #expect(s.favourites.count == SharedSnapshot.maxFavourites)
        #expect(s.recent.count == SharedSnapshot.maxRecent)
        #expect(s.upNext[0].title.count == SharedSnapshot.maxTitleLength)
        // Small enough for a widget timeline and a WatchConnectivity application context (65 KB) with room to spare.
        let size = try s.encoded().count
        #expect(size < 24_000, "snapshot is \(size) bytes")
    }

    @Test func artworkNamesAreStableAndDistinct() {
        let a = URL(string: "https://example.org/a.jpg")!
        let b = URL(string: "https://example.org/b.jpg")!
        #expect(SharedSnapshot.artworkFileName(for: a) == SharedSnapshot.artworkFileName(for: a))
        #expect(SharedSnapshot.artworkFileName(for: a) != SharedSnapshot.artworkFileName(for: b))
        #expect(SharedSnapshot.artworkFileName(for: a).hasPrefix("art-"))
        #expect(SharedSnapshot.artworkFileName(for: a).count == "art-".count + 16 + ".jpg".count)
    }

    @Test func storeWritesOnlyChangesAndPrunesArtwork() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SharedSnapshotStore(directory: dir)
        #expect(store.read() == nil)

        let s = SharedSnapshot(nowPlaying: .init(episode: item(0), isPlaying: true), upNext: [item(1)])
        #expect(try store.write(s))
        #expect(store.read() == s)
        var later = s
        later.updatedAt = s.updatedAt.addingTimeInterval(60)
        #expect(try store.write(later) == false) // same content, only the date differs

        for name in s.artworkFiles.union(["art-stale1.jpg", "art-stale2.jpg"]) { try store.saveArtwork(Data([0xFF, 0xD8]), name: name) }
        let removed = store.pruneArtwork(keeping: s.artworkFiles)
        #expect(removed == ["art-stale1.jpg", "art-stale2.jpg"])
        for name in s.artworkFiles { #expect(store.hasArtwork(name)) }
        #expect(!store.hasArtwork("art-stale1.jpg"))
    }
}
