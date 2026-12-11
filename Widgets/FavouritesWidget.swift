import WidgetKit
import SwiftUI
import AppIntents
import PodcastCore

/// Large: a grid of favourite shows and stations. A tap plays the latest unplayed episode of that show (or the
/// station), without opening the app.
struct FavouritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Favourites", provider: SnapshotProvider()) { entry in
            FavouritesWidgetView(entry: entry)
        }
        .configurationDisplayName("Favourites")
        .description("Your favourite shows. Tap one to play its latest episode.")
        .supportedFamilies([.systemLarge])
    }
}

struct FavouritesWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let favourites = entry.snapshot.favourites
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Favourites", systemImage: "star.fill").font(.headline).widgetAccentable()
                Spacer()
                if let np = entry.snapshot.nowPlaying {
                    PlayPauseButton(isPlaying: np.isPlaying, size: 30)
                }
            }
            if favourites.isEmpty {
                Spacer()
                Text("Star shows in Akroasi to see them here.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(favourites) { fav in tile(fav) }
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(for: .widget) { Color.clear.background(.fill.tertiary) }
    }

    @ViewBuilder private func tile(_ fav: SharedSnapshot.Favourite) -> some View {
        let label = VStack(spacing: 4) {
            WidgetArtwork(image: entry.image(fav.artwork), cornerRadius: 12)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    if fav.kind == .station {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.caption2.weight(.bold))
                            .padding(4).background(.ultraThinMaterial, in: Circle()).padding(3)
                    }
                }
            Text(fav.title).font(.caption2).lineLimit(1)
        }
        switch fav.kind {
        case .show:
            Button(intent: PlayLatestEpisodeIntent(show: ShowEntity(id: fav.id, title: fav.title))) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Play the latest \(fav.title)"))
        case .station:
            Button(intent: PlayStationIntent(station: StationEntity(id: fav.id, title: fav.title))) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Play \(fav.title)"))
        }
    }
}
