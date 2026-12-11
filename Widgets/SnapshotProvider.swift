import WidgetKit
import SwiftUI
import UIKit
import PodcastCore

/// One timeline entry: the snapshot the app last wrote. While an episode plays, its progress bar runs on its own
/// (`ProgressView(timerInterval:)`), so a single entry stays right until the app writes the next snapshot.
struct SnapshotEntry: TimelineEntry {
    var date: Date
    var snapshot: SharedSnapshot
    var store: SharedSnapshotStore?

    func image(_ name: String?) -> UIImage? {
        guard let name, let url = store?.artworkURL(name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: Date(), snapshot: .placeholder, store: nil) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(current(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads the timelines whenever it writes; no polling.
        completion(Timeline(entries: [current(preview: false)], policy: .never))
    }

    private func current(preview: Bool) -> SnapshotEntry {
        let store = SharedSnapshotStore.appGroup()
        let snapshot = store?.read() ?? (preview ? .placeholder : .empty)
        return SnapshotEntry(date: Date(), snapshot: snapshot, store: store)
    }
}

extension SharedSnapshot {
    /// Shown in the widget gallery before the app has written anything.
    static let placeholder = SharedSnapshot(
        nowPlaying: .init(episode: .init(id: "placeholder", title: String(localized: "Your episode"), showTitle: "Akroasi",
                                         feedURL: "", position: 900, duration: 2700), isPlaying: false),
        upNext: [.init(id: "p1", title: String(localized: "Next episode"), showTitle: "Akroasi", feedURL: "", duration: 1800)])
}

/// Akroasi's Aegean teal, for accents in full-colour mode.
extension Color {
    static let akroasiTeal = Color(red: 0.24, green: 0.66, blue: 0.68)
}
