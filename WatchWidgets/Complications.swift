import WidgetKit
import SwiftUI
import AppIntents
import PodcastCore

/// Watch face complications. They read only the snapshot the Watch app keeps (sent by the iPhone); a tap opens
/// the Watch app.
@main
struct AkroasiComplications: WidgetBundle {
    var body: some Widget {
        NowPlayingComplication()
        FavouriteComplication()
    }
}

// MARK: Now playing / resume

struct NowPlayingComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.meltemiapps.akroasi.watch.nowplaying", provider: SnapshotProvider()) { entry in
            NowPlayingComplicationView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(URL(string: "akroasi-watch://nowplaying"))
        }
        .configurationDisplayName("Now Playing")
        .description("What's playing on your iPhone, or the episode to resume.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}

struct NowPlayingComplicationView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    private var item: SharedSnapshot.EpisodeItem? { entry.snapshot.resumeItem }
    private var isPlaying: Bool { entry.snapshot.nowPlaying?.isPlaying ?? false }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: item?.progress ?? 0) {
                Image(systemName: "headphones")
            } currentValueLabel: {
                Image(systemName: isPlaying ? "waveform" : (item == nil ? "headphones" : "play.fill"))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel(item.map { Text($0.title) } ?? Text("Nothing playing"))
        case .accessoryCorner:
            Image(systemName: isPlaying ? "waveform" : "headphones")
                .font(.title3)
                .widgetLabel {
                    Gauge(value: item?.progress ?? 0) { Text(verbatim: "") }
                        .tint(.akroasiTeal)
                }
                .accessibilityLabel(item.map { Text($0.title) } ?? Text("Nothing playing"))
        case .accessoryInline:
            if let item {
                Label(item.title, systemImage: isPlaying ? "waveform" : "headphones")
            } else {
                Label("Akroasi", systemImage: "headphones")
            }
        default:
            if let item {
                VStack(alignment: .leading, spacing: 1) {
                    Label(isPlaying ? "Playing" : "Resume", systemImage: isPlaying ? "waveform" : "play.fill")
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                    Text(item.title).font(.headline).lineLimit(1)
                    Text(item.showTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    ProgressView(value: item.progress).tint(.akroasiTeal)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading) {
                    Label("Akroasi", systemImage: "headphones").font(.headline).widgetAccentable()
                    Text("Nothing playing").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: A favourite

/// A favourite show or station, as the snapshot lists it.
struct FavouriteEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Favourite"
    static let defaultQuery = FavouriteQuery()

    var id: String
    var title: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: LocalizedStringResource(stringLiteral: title)) }

    init(_ f: SharedSnapshot.Favourite) {
        id = f.kind.rawValue + "|" + f.id
        title = f.title
    }
}

struct FavouriteQuery: EntityQuery {
    private var favourites: [SharedSnapshot.Favourite] { SharedSnapshotStore.appGroup()?.read()?.favourites ?? [] }

    func entities(for identifiers: [String]) async throws -> [FavouriteEntity] {
        favourites.map(FavouriteEntity.init).filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [FavouriteEntity] { favourites.map(FavouriteEntity.init) }
}

struct FavouriteConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Favourite"
    static let description = IntentDescription("Choose a favourite show or station.")

    @Parameter(title: "Favourite")
    var favourite: FavouriteEntity?

    init() {}
    init(_ entity: FavouriteEntity) { favourite = entity }
}

struct FavouriteEntry: TimelineEntry {
    var date: Date
    var favourite: SharedSnapshot.Favourite?
    var image: UIImage?
}

struct FavouriteProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FavouriteEntry {
        FavouriteEntry(date: Date(), favourite: .init(kind: .show, id: "", title: "Akroasi"))
    }

    func snapshot(for configuration: FavouriteConfiguration, in context: Context) async -> FavouriteEntry { entry(configuration) }

    func timeline(for configuration: FavouriteConfiguration, in context: Context) async -> Timeline<FavouriteEntry> {
        Timeline(entries: [entry(configuration)], policy: .never)
    }

    /// One suggestion per favourite, so each can be picked when editing a face.
    func recommendations() -> [AppIntentRecommendation<FavouriteConfiguration>] {
        let favourites = SharedSnapshotStore.appGroup()?.read()?.favourites ?? []
        return favourites.map { AppIntentRecommendation(intent: FavouriteConfiguration(FavouriteEntity($0)), description: Text(verbatim: $0.title)) }
    }

    private func entry(_ configuration: FavouriteConfiguration) -> FavouriteEntry {
        let store = SharedSnapshotStore.appGroup()
        let favourites = store?.read()?.favourites ?? []
        let chosen = configuration.favourite.flatMap { c in favourites.first { FavouriteEntity($0).id == c.id } } ?? favourites.first
        let image = chosen?.artwork.flatMap { store?.artworkURL($0) }.flatMap { UIImage(contentsOfFile: $0.path) }
        return FavouriteEntry(date: Date(), favourite: chosen, image: image)
    }
}

struct FavouriteComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "com.meltemiapps.akroasi.watch.favourite", intent: FavouriteConfiguration.self,
                               provider: FavouriteProvider()) { entry in
            FavouriteComplicationView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(entry.favourite.flatMap(Self.url))
        }
        .configurationDisplayName("Favourite")
        .description("Plays a favourite show's latest episode, or a station, on your iPhone.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner])
    }

    static func url(_ f: SharedSnapshot.Favourite) -> URL? {
        guard let id = f.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "akroasi-watch://favourite/\(f.kind.rawValue)/\(id)")
    }
}

struct FavouriteComplicationView: View {
    let entry: FavouriteEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let f = entry.favourite
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let image = entry.image {
                    Image(uiImage: image).resizable().widgetAccentedRenderingMode(.accentedDesaturated).scaledToFill()
                } else {
                    Image(systemName: f?.kind == .station ? "dot.radiowaves.left.and.right" : "star.fill").font(.title3)
                }
            }
            .clipShape(Circle())
            .accessibilityLabel(Text(f?.title ?? "Akroasi"))
        case .accessoryCorner:
            Image(systemName: f?.kind == .station ? "dot.radiowaves.left.and.right" : "star.fill")
                .font(.title3)
                .widgetLabel(f?.title ?? "Akroasi")
        default:
            HStack(spacing: 6) {
                if let image = entry.image {
                    Image(uiImage: image).resizable().widgetAccentedRenderingMode(.accentedDesaturated).scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Label("Favourite", systemImage: f?.kind == .station ? "dot.radiowaves.left.and.right" : "star.fill")
                        .font(.caption2.weight(.semibold)).widgetAccentable()
                    if let f {
                        Text(f.title).font(.headline).lineLimit(2)
                        if f.kind == .show, f.unplayed > 0 {
                            Text("\(f.unplayed) unplayed").font(.caption2).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Star shows in Akroasi to see them here.").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}
