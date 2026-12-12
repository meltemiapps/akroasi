import SwiftUI
import WatchKit
import PodcastCore

@main
struct AkroasiWatchApp: App {
    @State private var model = WatchModel.shared

    init() { WatchModel.shared.activate() }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .onOpenURL { model.open($0) }
        }
    }
}

extension WatchModel {
    /// Complication taps: akroasi-watch://nowplaying, or …/favourite/show/<feed URL> and …/favourite/station/<id>.
    func open(_ url: URL) {
        guard url.scheme == "akroasi-watch" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host == "favourite", parts.count == 2, let id = parts[1].removingPercentEncoding {
            send(parts[0] == "station" ? .playStation(id: id) : .playLatest(feedURL: id))
        } else {
            showNowPlaying = snapshot.nowPlaying != nil || snapshot.resumeItem != nil
        }
    }
}

/// The home list: what's playing, then Up Next, Favourites and Stations.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                Section {
                    NowPlayingRow()
                }
                Section {
                    NavigationLink { UpNextScreen() } label: { Label("Up Next", systemImage: "text.line.first.and.arrowtriangle.forward") }
                    NavigationLink { FavouritesScreen() } label: { Label("Favourites", systemImage: "star.fill") }
                    NavigationLink { StationsScreen() } label: { Label("Stations", systemImage: "dot.radiowaves.left.and.right") }
                }
                if let problem = model.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Akroasi")
            .navigationDestination(isPresented: $model.showNowPlaying) { NowPlayingScreen() }
            #if DEBUG
            .navigationDestination(isPresented: $debugFavourites) { FavouritesScreen() }
            .navigationDestination(isPresented: $debugUpNext) { UpNextScreen() }
            .task { await openDebugScreen() }
            #endif
        }
        .tint(.akroasiTeal)
    }

    #if DEBUG
    @State private var debugFavourites = false
    @State private var debugUpNext = false

    /// Debug builds only, for App Store screenshots: `-AkroasiWatchScreen nowplaying|favourites|upnext`
    /// opens that screen once the iPhone's snapshot has arrived.
    private func openDebugScreen() async {
        guard let screen = UserDefaults.standard.string(forKey: "AkroasiWatchScreen") else { return }
        for _ in 0..<40 where model.nowPlaying == nil && model.snapshot.favourites.isEmpty {
            try? await Task.sleep(for: .milliseconds(500))
        }
        switch screen {
        case "nowplaying": model.showNowPlaying = true
        case "favourites": debugFavourites = true
        case "upnext": debugUpNext = true
        default: break
        }
    }
    #endif
}

private struct NowPlayingRow: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        if let np = model.nowPlaying {
            Button { model.showNowPlaying = true } label: {
                HStack(spacing: 8) {
                    Artwork(image: model.image(np.episode.artwork), size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(np.episode.title).font(.footnote.weight(.semibold)).lineLimit(2)
                        Label(np.isPlaying ? "Playing" : "Paused", systemImage: np.isPlaying ? "waveform" : "pause.fill")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityHint("Opens Now Playing")
        } else if let item = model.snapshot.resumeItem {
            Button { model.send(.playEpisode(key: item.id)) } label: {
                HStack(spacing: 8) {
                    Artwork(image: model.image(item.artwork), size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Resume").font(.caption2).foregroundStyle(.secondary)
                        Text(item.title).font(.footnote.weight(.semibold)).lineLimit(2)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing playing").font(.headline)
                Text("Play something in Akroasi on your iPhone.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Now Playing

struct NowPlayingScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var showChapters = false

    var body: some View {
        if let np = model.nowPlaying {
            VStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let position = np.position(at: context.date, since: model.snapshot.updatedAt)
                    VStack(spacing: 3) {
                        Text(np.episode.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                        if let i = np.chapterIndex(at: position) {
                            Text(np.chapters[i].title).font(.caption2).foregroundStyle(.akroasiTeal).lineLimit(1)
                        } else {
                            Text(np.episode.showTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        ProgressView(value: np.episode.duration > 0 ? min(1, position / np.episode.duration) : 0)
                            .tint(.akroasiTeal)
                            .accessibilityValue(Text(TimeParsing.format(position)))
                    }
                }
                HStack {
                    Button { model.send(.skipBack) } label: { Image(systemName: Self.skipSymbol("gobackward", np.skipBack)) }
                        .accessibilityLabel(Text("Skip back \(Int(np.skipBack)) seconds"))
                    Button { model.send(.togglePlayPause) } label: {
                        Image(systemName: np.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                    }
                    .accessibilityLabel(np.isPlaying ? Text("Pause") : Text("Play"))
                    Button { model.send(.skipForward) } label: { Image(systemName: Self.skipSymbol("goforward", np.skipForward)) }
                        .accessibilityLabel(Text("Skip forward \(Int(np.skipForward)) seconds"))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                // The Digital Crown sets the iPhone's volume.
                CompanionVolume()
                    .frame(height: 22)
            }
            .navigationTitle("Now Playing")
            .toolbar {
                if !np.chapters.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showChapters = true } label: { Image(systemName: "list.bullet") }
                            .accessibilityLabel(Text("Chapters"))
                    }
                }
            }
            .sheet(isPresented: $showChapters) { ChaptersScreen() }
        } else {
            ContentUnavailableView("Nothing playing", systemImage: "headphones", description: Text("Play something in Akroasi on your iPhone."))
        }
    }

    static func skipSymbol(_ base: String, _ seconds: Double) -> String {
        [5, 10, 15, 30, 45, 60, 75, 90].contains(Int(seconds)) ? "\(base).\(Int(seconds))" : base
    }
}

private struct ChaptersScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let np = model.nowPlaying
        let current = np.flatMap { $0.chapterIndex(at: $0.position(at: .now, since: model.snapshot.updatedAt)) }
        List(Array((np?.chapters ?? []).enumerated()), id: \.offset) { i, chapter in
            Button {
                model.send(.seek(to: chapter.start))
                dismiss()
            } label: {
                VStack(alignment: .leading) {
                    Text(chapter.title).font(.footnote.weight(i == current ? .bold : .regular)).lineLimit(2)
                    Text(TimeParsing.format(chapter.start)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .listItemTint(i == current ? .akroasiTeal : nil)
        }
        .navigationTitle("Chapters")
    }
}

/// The system volume control for the paired iPhone, turned with the Digital Crown.
private struct CompanionVolume: WKInterfaceObjectRepresentable {
    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        let control = WKInterfaceVolumeControl(origin: .companion)
        control.setTintColor(UIColor(Color.akroasiTeal))
        return control
    }

    func updateWKInterfaceObject(_ control: WKInterfaceVolumeControl, context: Context) {}
}

// MARK: Lists

private struct UpNextScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let items = model.snapshot.upNext
        Group {
            if items.isEmpty {
                ContentUnavailableView("Up Next is empty.", systemImage: "text.line.first.and.arrowtriangle.forward")
            } else {
                List(items) { item in
                    Button { model.send(.playEpisode(key: item.id)) } label: {
                        ItemRow(title: item.title, detail: item.showTitle, image: model.image(item.artwork))
                    }
                }
            }
        }
        .navigationTitle("Up Next")
    }
}

private struct FavouritesScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let items = model.snapshot.favourites
        Group {
            if items.isEmpty {
                ContentUnavailableView("No favourites", systemImage: "star", description: Text("Star shows in Akroasi to see them here."))
            } else {
                List(items) { f in
                    Button { model.send(f.kind == .station ? .playStation(id: f.id) : .playLatest(feedURL: f.id)) } label: {
                        ItemRow(title: f.title, detail: f.kind == .station ? String(localized: "Station") : Self.unplayed(f.unplayed),
                                image: model.image(f.artwork))
                    }
                    .accessibilityHint(f.kind == .station ? Text("Plays the station") : Text("Plays the latest episode"))
                }
            }
        }
        .navigationTitle("Favourites")
    }

    static func unplayed(_ n: Int) -> String {
        n == 0 ? "" : String(localized: "\(n) unplayed")
    }
}

private struct StationsScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let items = model.snapshot.stations
        Group {
            if items.isEmpty {
                ContentUnavailableView("No stations", systemImage: "dot.radiowaves.left.and.right", description: Text("Make stations in Akroasi on your iPhone."))
            } else {
                List(items) { s in
                    Button { model.send(.playStation(id: s.id)) } label: {
                        ItemRow(title: s.title, detail: "", image: model.image(s.artwork))
                    }
                }
            }
        }
        .navigationTitle("Stations")
    }
}

private struct ItemRow: View {
    let title: String
    let detail: String
    let image: UIImage?

    var body: some View {
        HStack(spacing: 8) {
            Artwork(image: image, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.footnote).lineLimit(2)
                if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct Artwork: View {
    let image: UIImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.akroasiTeal.opacity(0.35)
                    Image(systemName: "headphones").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
        .accessibilityHidden(true)
    }
}

extension Color {
    static let akroasiTeal = Color(red: 0.24, green: 0.66, blue: 0.68)
}

extension ShapeStyle where Self == Color {
    static var akroasiTeal: Color { Color.akroasiTeal }
}
