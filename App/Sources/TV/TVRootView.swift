import SwiftUI
import PodcastCore
import PodcastStore
import PodcastPlayback

// Apple TV, Milestone 1: plain focusable lists, enough to see the library rebuilt from the manifest and to play
// an episode. The real focus-driven interface is Milestone 3.
// Text here reuses strings the iPhone, iPad and Mac app already have, so the catalogs stay fully translated.

struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView {
            Tab("Listen Now", systemImage: "headphones") { NavigationStack { TVListenNowView() } }
            Tab("Library", systemImage: "books.vertical") { NavigationStack { TVLibraryView() } }
            Tab("Search", systemImage: "magnifyingglass") { NavigationStack { TVSearchView() } }
        }
        .background { TVWallpaper() }
        // The remote's Play/Pause button works on every screen, not only in Now Playing.
        .onPlayPauseCommand { model.player.togglePlayPause() }
        .fullScreenCover(isPresented: $model.showNowPlaying) { TVNowPlayingView() }
        #if DEBUG
        // Screenshots and simulator checks: `-AkroasiShowNowPlaying YES` opens Now Playing on the restored episode.
        .task {
            if UserDefaults.standard.bool(forKey: "AkroasiShowNowPlaying"), model.player.episode != nil { model.showNowPlaying = true }
        }
        #endif
        .alert("Notice", isPresented: Binding(get: { model.lastMessage != nil }, set: { if !$0 { model.lastMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.lastMessage ?? "") }
    }
}

/// The Akroasi water wallpaper behind every Apple TV screen, dimmed so text and focus effects stay readable
/// (more so with Reduce Transparency or Increase Contrast).
struct TVWallpaper: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Image("TVWallpaper")
            .resizable()
            .scaledToFill()
            .overlay(Color.black.opacity(reduceTransparency || contrast == .increased ? 0.65 : 0.42))
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

// MARK: Listen Now

private struct TVListenNowView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        let _ = model.libraryVersion
        let queue = model.store.queue()
        let inProgress = model.store.episodes(.inProgress, limit: 20).filter { !$0.isQueued }
        let latest = model.store.episodes(.unplayed, limit: 30)
        List {
            if let ep = player.episode {
                Section {
                    Button { model.showNowPlaying = true } label: {
                        Label(ep.title, systemImage: player.isPlaying ? "waveform" : "play.fill")
                    }
                    .accessibilityLabel("Now Playing: \(ep.title)")
                }
            }
            if model.isRebuilding { Section { ProgressView() } }
            if !queue.isEmpty { Section("Up Next") { ForEach(queue) { TVEpisodeLink(episode: $0) } } }
            if !inProgress.isEmpty { Section("Continue Listening") { ForEach(inProgress) { TVEpisodeLink(episode: $0) } } }
            if !latest.isEmpty { Section("Unplayed") { ForEach(latest) { TVEpisodeLink(episode: $0) } } }
        }
        .navigationTitle("Listen Now")
    }
}

// MARK: Library

private struct TVLibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.libraryVersion
        let shows = model.store.allShows()
        List {
            if model.isRebuilding { Section { ProgressView() } }
            ForEach(shows) { show in
                NavigationLink {
                    TVShowView(show: show)
                } label: {
                    HStack(spacing: 24) {
                        ArtworkView(url: show.imageURL, title: show.title, size: 80, cornerRadius: 10)
                        VStack(alignment: .leading) {
                            Text(show.title)
                            Text(show.author).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .overlay { if shows.isEmpty && !model.isRebuilding { ContentUnavailableView("No podcasts found", systemImage: "books.vertical") } }
        .navigationTitle("Library")
    }
}

private struct TVShowView: View {
    @Environment(AppModel.self) private var model
    let show: Show

    var body: some View {
        let _ = model.libraryVersion
        let episodes = (show.episodes ?? []).sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        List {
            let notes = HTMLText.plainText(show.summary)
            if !notes.isEmpty { Section { Text(notes).font(.callout).lineLimit(6).focusable() } }
            Section("Episodes") { ForEach(episodes) { TVEpisodeLink(episode: $0) } }
        }
        .navigationTitle(show.title)
    }
}

// MARK: Episodes

private struct TVEpisodeLink: View {
    let episode: Episode

    var body: some View {
        NavigationLink { TVEpisodeView(episode: episode) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(episode.title).lineLimit(2)
                Text(episode.show?.title ?? "").font(.caption).foregroundStyle(.secondary)
                if episode.isInProgress { ProgressView(value: episode.progress) }
            }
        }
    }
}

/// An episode's show notes as plain text (no WebKit on tvOS) and a play button.
private struct TVEpisodeView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player
    let episode: Episode

    var body: some View {
        let isCurrent = player.episode?.key == episode.key
        List {
            Section {
                Button {
                    if !isCurrent { model.play(episode) }
                    model.showNowPlaying = true
                } label: {
                    Label(isCurrent ? "Show Now Playing" : "Play",
                          systemImage: isCurrent ? "waveform" : "play.fill")
                }
                if isCurrent || episode.isInProgress {
                    ProgressView(value: isCurrent && player.duration > 0 ? player.position / player.duration : episode.progress)
                }
            }
            // Wallet hand-off (lightning: links) has no target on Apple TV.
            // TODO(tvOS Milestone 4): show a QR code for boosts instead of opening a wallet app.
            let notes = HTMLText.plainText(episode.summary)
            if !notes.isEmpty { Section { Text(notes).font(.callout).focusable() } }
        }
        .navigationTitle(episode.title)
    }
}

// MARK: Search

private struct TVSearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var results: [DirectoryResult] = []
    @State private var searching = false
    @State private var searchedOnce = false

    var body: some View {
        List {
            if searching { Section { Text("Searching…") } }
            ForEach(results) { r in
                Button { model.follow(r.feedURL) } label: {
                    HStack(spacing: 24) {
                        ArtworkView(url: r.artworkURL, title: r.title, size: 80, cornerRadius: 10)
                        VStack(alignment: .leading) {
                            Text(r.title)
                            Text(r.author).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.isFollowing(r.feedURL) { Text("Following").foregroundStyle(.secondary) }
                        else if model.followInFlight.contains(r.id) { ProgressView() }
                        else { Text("Follow") }
                    }
                }
            }
        }
        .overlay { if searchedOnce && !searching && results.isEmpty { ContentUnavailableView("No podcasts found", systemImage: "magnifyingglass") } }
        .searchable(text: $text, prompt: Text("Search for a podcast"))
        .onSubmit(of: .search) { Task { await search() } }
        .navigationTitle("Search")
    }

    private func search() async {
        searching = true
        defer { searching = false; searchedOnce = true }
        results = await model.directory.search(text).shows
    }
}
