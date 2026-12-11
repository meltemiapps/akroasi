import WidgetKit
import SwiftUI
import AppIntents
import PodcastCore

/// Now playing, or the episode to resume. Small: artwork, title and play/pause. Medium: plus the next two in
/// Up Next. Lock Screen: a circular progress ring with play/pause, and a rectangular title with progress.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NowPlaying", provider: SnapshotProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("What's playing, with play and pause, and what's next.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct NowPlayingWidgetView: View {
    let entry: SnapshotEntry
    /// For previews and checks outside a widget host; widgets use the environment's family.
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var environmentFamily
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var item: SharedSnapshot.EpisodeItem? { entry.snapshot.resumeItem }
    private var isPlaying: Bool { entry.snapshot.nowPlaying?.isPlaying == true }
    private var rate: Double { entry.snapshot.nowPlaying?.rate ?? 1 }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .systemMedium: medium
            default: small
            }
        }
        .containerBackground(for: .widget) { Color.clear.background(.fill.tertiary) }
    }

    // MARK: Home Screen

    @ViewBuilder private var small: some View {
        if let item {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    WidgetArtwork(image: entry.image(item.artwork)).frame(width: 54, height: 54)
                    Spacer(minLength: 4)
                    PlayPauseButton(isPlaying: isPlaying)
                }
                Spacer(minLength: 0)
                Text(item.title).font(.caption.weight(.semibold)).lineLimit(2)
                Text(item.showTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                EpisodeProgress(item: item, isPlaying: isPlaying, rate: rate)
            }
        } else {
            NothingPlaying()
        }
    }

    @ViewBuilder private var medium: some View {
        HStack(spacing: 14) {
            small.frame(maxWidth: .infinity)
            let next = Array(entry.snapshot.upNext.filter { $0.id != item?.id }.prefix(2))
            VStack(alignment: .leading, spacing: 8) {
                Text("Up Next").font(.caption.weight(.semibold)).foregroundStyle(.secondary).widgetAccentable()
                if next.isEmpty {
                    Text("Up Next is empty.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(next) { ep in
                    Button(intent: PlayEpisodeIntent(episodeKey: ep.id)) {
                        HStack(spacing: 8) {
                            WidgetArtwork(image: entry.image(ep.artwork), cornerRadius: 6).frame(width: 34, height: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ep.title).font(.caption2.weight(.semibold)).lineLimit(2)
                                Text(ep.showTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Play \(ep.title)"))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Lock Screen

    @ViewBuilder private var circular: some View {
        if let item {
            Button(intent: TogglePlaybackIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    Gauge(value: item.progress) { EmptyView() }
                        .gaugeStyle(.accessoryCircularCapacity)
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.title3.weight(.bold))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? Text("Pause \(item.title)") : Text("Play \(item.title)"))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "headphones").font(.title3)
            }
            .accessibilityLabel("Nothing playing")
        }
    }

    @ViewBuilder private var rectangular: some View {
        if let item {
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(item.showTitle).lineLimit(1)
                } icon: {
                    Image(systemName: isPlaying ? "waveform" : "pause.fill")
                }
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
                Text(item.title).font(.caption.weight(.semibold)).lineLimit(2)
                EpisodeProgress(item: item, isPlaying: isPlaying, rate: rate)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Label("Nothing playing", systemImage: "headphones").font(.caption)
        }
    }
}
