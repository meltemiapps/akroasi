import SwiftUI
import PodcastStore

struct ListenNowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let _ = model.libraryVersion
        let queue = model.store.queue()
        let inProgress = model.store.episodes(.inProgress, limit: 10).filter { !$0.isQueued }
        let latest = model.store.episodes(.unplayed, limit: 12)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.usesCards ? 10 : 0) {
                Text("On this device only · no trackers").font(.footnote).foregroundStyle(theme.secondaryText)

                if model.store.allShows().isEmpty { SearchPrompt().padding(.top, 60) }

                if !queue.isEmpty {
                    SectionHeader("Up Next", trailing: queue.count.formatted())
                    ForEach(queue) { EpisodeRow(episode: $0) }
                }
                if !inProgress.isEmpty {
                    SectionHeader("Continue Listening")
                    ForEach(inProgress) { EpisodeRow(episode: $0) }
                }
                if !latest.isEmpty {
                    SectionHeader("New from your shows")
                    ForEach(latest.prefix(8)) { EpisodeRow(episode: $0) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .skinBackdrop()
        .refreshable { await model.refreshAll() }
        .navigationTitle("Listen Now")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inlineLarge) // large title beside the toolbar pill, as in the mock-up
        #endif
        .toolbar { SettingsToolbar() }
    }
}

struct NewEpisodeTile: View {
    let episode: Episode
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.play(episode) } label: {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    ArtworkView(url: episode.imageURL, title: episode.show?.title ?? "", size: geo.size.width, cornerRadius: 16)
                }
                .aspectRatio(1, contentMode: .fit)
                Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(episode.show?.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .contextMenu { EpisodeActions(episode: episode) }
    }
}

/// First-launch empty state: one big way in.
struct SearchPrompt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "headphones").font(.system(size: 44)).foregroundStyle(theme.accent)
            Text("Find your first podcast").font(.title2.weight(.bold))
            Text("Search by show name, host or guest. No account needed.")
                .font(.callout).foregroundStyle(theme.secondaryText).multilineTextAlignment(.center)
            Button { model.searchRequested = true } label: {
                Label("Search for a podcast", systemImage: "magnifyingglass")
                    .font(.headline).frame(maxWidth: 320).padding(.vertical, 6)
            }
            .prominentButton()
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Settings and Search, grouped in one glass pill as on Tessera's main screen.
struct SettingsToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        #if os(iOS)
        ToolbarItemGroup(placement: .topBarTrailing) {
            // On iPad the sidebar carries Settings; a second gear in the detail column would duplicate it.
            if UIDevice.current.userInterfaceIdiom != .pad {
                Button { model.showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("settings-button")
            }
            Button { model.searchRequested = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add a podcast")
        }
        #else
        ToolbarItem {
            Button { Task { await model.refreshAll() } } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh all podcasts")
        }
        #endif
    }
}
