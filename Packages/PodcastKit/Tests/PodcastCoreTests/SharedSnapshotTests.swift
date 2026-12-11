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

    @Test func snapshotsWrittenBeforeTheWatchFieldsStillDecode() throws {
        let json = #"{"favourites":[],"nowPlaying":{"episode":{"duration":100,"feedURL":"f","id":"k","position":10,"showTitle":"S","title":"T"},"isPlaying":true,"rate":1},"recent":[],"upNext":[],"updatedAt":1000}"#
        let s = try SharedSnapshot.decode(Data(json.utf8))
        #expect(s.stations.isEmpty)
        #expect(s.nowPlaying?.chapters.isEmpty == true)
        #expect(s.nowPlaying?.skipForward == 30)
    }

    @Test func watchPositionRunsOnWhilePlayingAndFindsTheChapter() throws {
        let ep = SharedSnapshot.EpisodeItem(id: "k", title: "T", showTitle: "S", feedURL: "f", position: 100, duration: 300)
        let chapters = [SharedSnapshot.ChapterMark(title: "Intro", start: 0), .init(title: "News", start: 120), .init(title: "End", start: 250)]
        let np = SharedSnapshot.NowPlaying(episode: ep, isPlaying: true, rate: 1.5, chapters: chapters)
        let t0 = Date(timeIntervalSince1970: 1000)
        #expect(np.position(at: t0.addingTimeInterval(20), since: t0) == 130)
        #expect(np.position(at: t0.addingTimeInterval(1000), since: t0) == 300) // not past the end
        #expect(np.chapterIndex(at: 130) == 1)
        #expect(np.chapterIndex(at: 10) == 0)
        var paused = np; paused.isPlaying = false
        #expect(paused.position(at: t0.addingTimeInterval(20), since: t0) == 100)
        let many = SharedSnapshot.NowPlaying(episode: ep, isPlaying: false,
                                             chapters: (0..<100).map { .init(title: "c\($0)", start: Double($0)) })
        #expect(many.chapters.count == SharedSnapshot.maxChapters)
        let back = try SharedSnapshot.decode(SharedSnapshot(nowPlaying: np, stations: [.init(kind: .station, id: "s", title: "Morning", artwork: "art-1.jpg")]).encoded())
        #expect(back.nowPlaying == np)
        #expect(back.artworkFiles.contains("art-1.jpg"))
    }

    @Test func watchCommandsSurviveTheMessageDictionary() {
        let all: [WatchCommand] = [.togglePlayPause, .resume, .skipBack, .skipForward, .playEpisode(key: "f|g"),
                                   .playLatest(feedURL: "https://x/feed"), .playStation(id: UUID().uuidString), .seek(to: 61.5),
                                   .sendArtwork(names: ["art-1.jpg"])]
        for c in all { #expect(WatchCommand(message: c.message) == c) }
        #expect(WatchCommand(message: ["command": Data("nonsense".utf8)]) == nil)
        #expect(WatchCommand(message: [:]) == nil)
    }
}
