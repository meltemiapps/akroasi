#if os(iOS)
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WidgetKit
import PodcastCore
import PodcastStore
import PodcastPlayback

/// Writes `SharedSnapshot` to the App Group container after library and player changes (debounced), with 300 px
/// JPEG thumbnails of the artwork it refers to, prunes thumbnails it no longer needs, and tells the widgets.
/// Artwork comes through the privacy client, once per image: a thumbnail already on disk is never fetched again.
@MainActor
final class SnapshotPublisher {
    nonisolated static let thumbnailSize = 300

    private let store: LibraryStore
    private let player: PlaybackEngine
    private let http: PrivacyHTTPClient
    private let files: SharedSnapshotStore?
    private var pending: Task<Void, Never>?
    /// Called with each snapshot written (the Watch bridge sends it on).
    var onPublish: ((SharedSnapshot) -> Void)?

    init(store: LibraryStore, player: PlaybackEngine, http: PrivacyHTTPClient, files: SharedSnapshotStore? = .appGroup()) {
        self.store = store
        self.player = player
        self.http = http
        self.files = files
    }

    /// The snapshot as it stands now.
    func current() -> (snapshot: SharedSnapshot, artwork: [String: URL]) {
        let state = player.episode.map {
            LibraryStore.PlayerState(episodeKey: $0.key, position: player.position, duration: player.duration,
                                     isPlaying: player.isPlaying, rate: Double(player.rate),
                                     chapters: player.chapters.tableOfContents.map { .init(title: $0.title, start: $0.start) },
                                     skipBack: player.skipBackSeconds, skipForward: player.skipForwardSeconds)
        }
        return store.sharedSnapshot(player: state)
    }

    /// Publishes after a second of quiet, so a burst of changes writes once.
    func schedule() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.publish()
        }
    }

    func publish() async {
        let (snapshot, artwork) = current()
        guard let files else { onPublish?(snapshot); return }
        let wrote = (try? files.write(snapshot)) ?? false
        // Nothing changed and every thumbnail is there (one that failed to load is tried again next time).
        guard wrote || artwork.keys.contains(where: { !files.hasArtwork($0) }) else { return }
        // Widgets reload once the thumbnails are in place.
        for (name, url) in artwork where !files.hasArtwork(name) {
            guard let data = try? await http.data(from: url), let jpeg = Self.thumbnail(data) else { continue }
            try? files.saveArtwork(jpeg, name: name)
        }
        files.pruneArtwork(keeping: snapshot.artworkFiles)
        WidgetCenter.shared.reloadAllTimelines()
        onPublish?(snapshot)
    }

    /// Sends the current snapshot to the Watch even if the widgets already have it (a Watch just paired or woke).
    func publishToWatch() async {
        onPublish?(current().snapshot)
    }

    /// A square-bounded JPEG no larger than `thumbnailSize` pixels, or nil if the data is not an image.
    nonisolated static func thumbnail(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailSize
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
#endif
