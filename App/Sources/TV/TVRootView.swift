import SwiftUI
import PodcastCore
import PodcastStore
import PodcastPlayback

// Apple TV: Listen Now (artwork shelves), Library (artwork grid) and Search, over the Akroasi water wallpaper,
// with the system's glass tab bar. Everything is driven by focus and the Siri Remote.

struct TVRootView: View {
    enum TabID: String, Hashable { case listenNow, library, search }
    @Environment(AppModel.self) private var model
    #if DEBUG
    // Screenshots and simulator checks: `-AkroasiTVTab library` (or search) opens on that tab.
    @State private var tab: TabID = TabID(rawValue: UserDefaults.standard.string(forKey: "AkroasiTVTab") ?? "") ?? .listenNow
    #else
    @State private var tab: TabID = .listenNow
    #endif

    var body: some View {
        @Bindable var model = model
        TabView(selection: $tab) {
            Tab("Listen Now", systemImage: "headphones", value: .listenNow) { NavigationStack { TVListenNowView(openSearch: openSearch) } }
            Tab("Library", systemImage: "books.vertical", value: .library) { NavigationStack { TVLibraryView(openSearch: openSearch) } }
            Tab("Search", systemImage: "magnifyingglass", value: .search) { NavigationStack { TVSearchView() } }
        }
        .background { TVWallpaper() }
        // The remote's Play/Pause button works on every screen, not only in Now Playing.
        .onPlayPauseCommand { model.player.togglePlayPause() }
        .fullScreenCover(isPresented: $model.showNowPlaying) { TVNowPlayingView() }
        #if DEBUG
        // Screenshots and simulator checks: `-AkroasiShowNowPlaying YES` opens Now Playing on the restored episode.
        .task {
            guard UserDefaults.standard.bool(forKey: "AkroasiShowNowPlaying") else { return }
            // The sample library restores the player shortly after launch.
            for _ in 0..<40 where model.player.episode == nil { try? await Task.sleep(for: .milliseconds(250)) }
            if model.player.episode != nil { model.showNowPlaying = true }
        }
        #endif
        .alert("Notice", isPresented: Binding(get: { model.lastMessage != nil }, set: { if !$0 { model.lastMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.lastMessage ?? "") }
    }

    private func openSearch() { tab = .search }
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
    let openSearch: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        let _ = model.libraryVersion
        let queue = model.store.queue()
        let inProgress = model.store.episodes(.inProgress, limit: 20).filter { !$0.isQueued }
        let latest = model.store.episodes(.unplayed, limit: 30).filter { !$0.isQueued && !$0.isInProgress }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 50) {
                if let ep = player.episode {
                    Button { model.showNowPlaying = true } label: {
                        HStack(spacing: 30) {
                            ArtworkView(url: ep.imageURL ?? ep.show?.imageURL, title: ep.show?.title ?? ep.title, size: 140, cornerRadius: 16)
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Now Playing", systemImage: player.isPlaying ? "waveform" : "pause.fill")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(ep.title).font(.headline).lineLimit(2)
                                Text(ep.show?.title ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(24)
                        .frame(maxWidth: 1100, alignment: .leading)
                    }
                    .buttonStyle(.card)
                    .accessibilityLabel("Now Playing: \(ep.title)")
                }
                if model.isRebuilding { ProgressView("Adding your shows…").frame(maxWidth: .infinity) }
                if !queue.isEmpty { TVShelf(title: "Up Next", episodes: queue) }
                if !inProgress.isEmpty { TVShelf(title: "Continue Listening", episodes: inProgress) }
                if !latest.isEmpty {
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Unplayed").font(.title3.weight(.semibold))
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48, alignment: .top), count: 5), spacing: 50) {
                            ForEach(latest) { TVEpisodeCard(episode: $0) }
                        }
                    }
                }
                if queue.isEmpty && inProgress.isEmpty && latest.isEmpty && player.episode == nil && !model.isRebuilding {
                    TVEmptyLibrary(openSearch: openSearch)
                }
            }
            .padding(.vertical, 20)
        }
        .scrollClipDisabled()
    }
}

/// A titled row of episode artwork that scrolls sideways.
private struct TVShelf: View {
    let title: LocalizedStringKey
    let episodes: [Episode]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title).font(.title3.weight(.semibold))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 48) {
                    ForEach(episodes) { TVEpisodeCard(episode: $0).frame(width: 300) }
                }
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
    }
}

/// An episode as artwork with its title and show under it. Select plays it and opens Now Playing; press and hold
/// for details and played state.
private struct TVEpisodeCard: View {
    @Environment(AppModel.self) private var model
    let episode: Episode
    @State private var showDetails = false

    var body: some View {
        Button {
            model.play(episode)
            model.showNowPlaying = true
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                ArtworkView(url: episode.imageURL ?? episode.show?.imageURL, title: episode.show?.title ?? episode.title, size: 300, cornerRadius: 18)
                    .overlay(alignment: .bottom) {
                        if episode.isInProgress {
                            ProgressView(value: episode.progress).tint(.white).padding(14)
                        }
                    }
                Text(episode.title).font(.callout.weight(.semibold)).lineLimit(2)
                Text(episode.show?.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 300, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .contextMenu {
            Button("Show notes", systemImage: "text.alignleft") { showDetails = true }
            if episode.isPlayed {
                Button("Mark as Unplayed", systemImage: "circle") { model.markPlayed(episode, false) }
            } else {
                Button("Mark as Played", systemImage: "checkmark.circle") { model.markPlayed(episode, true) }
            }
        }
        .navigationDestination(isPresented: $showDetails) { TVEpisodeView(episode: episode) }
    }
}

/// Shown when this Apple TV has no shows yet: the library comes from the listener's other devices.
private struct TVEmptyLibrary: View {
    let openSearch: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Your library comes from your iPhone, iPad or Mac", systemImage: "icloud")
        } description: {
            Text("Turn on iCloud sync there (Settings › iCloud sync) and the shows you follow appear here. Or find a show and follow it on Apple TV.")
        } actions: {
            Button("Search", systemImage: "magnifyingglass", action: openSearch)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}

// MARK: Library

private struct TVLibraryView: View {
    let openSearch: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.libraryVersion
        let shows = model.store.allShows()
        ScrollView {
            if model.isRebuilding { ProgressView("Adding your shows…").frame(maxWidth: .infinity).padding(.bottom, 30) }
            if shows.isEmpty && !model.isRebuilding {
                TVEmptyLibrary(openSearch: openSearch)
            } else {
                // Starred shows (from iPhone, iPad or Mac through the manifest) first.
                let favourites = shows.filter(\.isFavourite)
                VStack(alignment: .leading, spacing: 20) {
                    if !favourites.isEmpty {
                        Text("Favourites").font(.title3.weight(.semibold))
                        TVShowGrid(shows: favourites)
                        Text("Shows").font(.title3.weight(.semibold))
                    }
                    TVShowGrid(shows: shows)
                }
            }
        }
        .scrollClipDisabled()
    }
}

private struct TVShowGrid: View {
    let shows: [Show]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48, alignment: .top), count: 6), spacing: 50) {
            ForEach(shows) { show in
                NavigationLink { TVShowView(show: show) } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        ArtworkView(url: show.imageURL, title: show.title, size: 250, cornerRadius: 18)
                        Text(show.title).font(.callout.weight(.semibold)).lineLimit(2)
                    }
                    .frame(width: 250, alignment: .leading)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 20)
    }
}

private struct TVShowView: View {
    @Environment(AppModel.self) private var model
    let show: Show

    var body: some View {
        let _ = model.libraryVersion
        let episodes = (show.episodes ?? []).sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        HStack(alignment: .top, spacing: 60) {
            VStack(alignment: .leading, spacing: 20) {
                ArtworkView(url: show.imageURL, title: show.title, size: 400, cornerRadius: 24)
                Text(show.title).font(.headline).lineLimit(3)
                Text(show.author).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                let notes = HTMLText.plainText(show.summary)
                if !notes.isEmpty {
                    ScrollView { Text(notes).font(.caption).foregroundStyle(.secondary).focusable() }
                }
            }
            .frame(width: 420)
            List {
                Section("Episodes") { ForEach(episodes) { TVEpisodeLink(episode: $0) } }
            }
        }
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

/// The same directory search as on iPhone: show names, hosts, producers and guests, in any script (Greek too).
/// Results update as the listener types; a show is followed from here, and an episode with a host or guest plays.
private struct TVSearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var outcome = DirectoryService.Outcome()
    @State private var searching = false
    @State private var searchedFor = ""

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let directory = model.directory
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 40) {
                if !directory.canSearch {
                    ContentUnavailableView {
                        Label("Search is switched off", systemImage: "magnifyingglass")
                    } description: {
                        Text("Turn on “Search Apple's podcast directory” in Settings to find shows by name.")
                    }
                } else if trimmed.isEmpty {
                    ContentUnavailableView("Search for a podcast", systemImage: "magnifyingglass",
                                           description: Text("Search by show name, host or guest. No account needed."))
                } else if searching && searchedFor != trimmed {
                    ProgressView("Searching…").frame(maxWidth: .infinity).padding(.top, 40)
                } else if outcome.allFailed {
                    ContentUnavailableView {
                        Label("You're offline", systemImage: "wifi.slash")
                    } description: { Text("Check your connection and try again.") }
                } else if outcome.shows.isEmpty && outcome.personEpisodes.isEmpty {
                    ContentUnavailableView {
                        Label("No podcasts found", systemImage: "magnifyingglass")
                    } description: {
                        Text("Nothing matches “\(trimmed)”. Check the spelling, or try the host's name.")
                    }
                } else {
                    if !outcome.shows.isEmpty {
                        Text("Podcasts").font(.title3.weight(.semibold))
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48, alignment: .top), count: 6), spacing: 50) {
                            ForEach(outcome.shows) { TVSearchResultCard(result: $0) }
                        }
                    }
                    if !outcome.personEpisodes.isEmpty {
                        Text("Episodes with \(trimmed)").font(.title3.weight(.semibold))
                        ForEach(outcome.personEpisodes.prefix(15)) { e in
                            Button { Task { await model.playPersonEpisode(e); model.showNowPlaying = true } } label: {
                                HStack(spacing: 24) {
                                    ArtworkView(url: e.imageURL, title: e.showTitle, size: 100, cornerRadius: 12)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(e.title).lineLimit(2)
                                        Text(e.showTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                            }
                            .buttonStyle(.card)
                        }
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .scrollClipDisabled()
        .searchable(text: $text, prompt: Text("Shows, hosts or guests"))
        .task(id: trimmed) {
            guard !trimmed.isEmpty else { outcome = .init(); return }
            try? await Task.sleep(for: .milliseconds(450)) // let the listener finish typing
            guard !Task.isCancelled else { return }
            searching = true
            let term = trimmed
            let result = await directory.search(term)
            guard !Task.isCancelled else { return }
            outcome = result
            searchedFor = term
            searching = false
        }
    }
}

/// A directory result as artwork; select follows it (or shows it is followed).
private struct TVSearchResultCard: View {
    @Environment(AppModel.self) private var model
    let result: DirectoryResult

    var body: some View {
        let following = model.isFollowing(result.feedURL)
        Button { model.follow(result.feedURL) } label: {
            VStack(alignment: .leading, spacing: 10) {
                ArtworkView(url: result.artworkURL, title: result.title, size: 250, cornerRadius: 18)
                    .overlay(alignment: .topTrailing) {
                        if following {
                            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .green).padding(12)
                        } else if model.followInFlight.contains(result.id) {
                            ProgressView().padding(12)
                        }
                    }
                Text(result.title).font(.callout.weight(.semibold)).lineLimit(2)
                Text(following ? String(localized: "Following") : result.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 250, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(result.title)
        .accessibilityValue(following ? Text("Following") : Text("Follow"))
    }
}
