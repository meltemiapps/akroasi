import WidgetKit
import SwiftUI
import AppIntents
import PodcastCore

/// Artwork from the shared thumbnails, or a tinted square with a headphones glyph.
struct WidgetArtwork: View {
    let image: UIImage?
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().widgetAccentedRenderingMode(.accentedDesaturated).scaledToFill()
            } else {
                ZStack {
                    Color.akroasiTeal.opacity(0.35)
                    Image(systemName: "headphones").font(.title2).foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Progress of an episode: running on its own while playing, still while paused.
struct EpisodeProgress: View {
    let item: SharedSnapshot.EpisodeItem
    let isPlaying: Bool
    var rate: Double = 1

    var body: some View {
        if isPlaying, item.duration > 0, rate > 0 {
            let start = Date().addingTimeInterval(-item.position / rate)
            let end = start.addingTimeInterval(item.duration / rate)
            ProgressView(timerInterval: start...max(end, start.addingTimeInterval(1)), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(.akroasiTeal)
        } else {
            ProgressView(value: item.progress).tint(.akroasiTeal)
        }
    }
}

/// Play/pause for the episode loaded, or Resume when the app has nothing loaded but something to carry on with.
struct PlayPauseButton: View {
    let isPlaying: Bool
    var size: CGFloat = 36

    var body: some View {
        Button(intent: TogglePlaybackIntent()) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .frame(width: size, height: size)
                .background(.tint.opacity(0.25), in: Circle())
                .widgetAccentable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
    }
}

/// The empty state: nothing loaded and nothing to resume.
struct NothingPlaying: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "headphones").font(.title2).widgetAccentable()
            Text("Nothing playing").font(.headline)
            Text("Choose an episode to start listening.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
