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

                if model.store.allShows().isEmpty {
                    ContentUnavailableView {
                        Label("No podcasts yet", systemImage: "antenna.radiowaves.left.and.right")
                    } description: {
                        Text("Add a show by its RSS link, or import an OPML file from another app.")
                    } actions: {
                        NavigationLink("Add a podcast", value: Route.addPodcast).buttonStyle(.glassProminent)
                    }
                    .padding(.top, 60)
                }

                if !queue.isEmpty {
                    SectionHeader(title: "Up Next", trailing: "\(queue.count)")
                    ForEach(queue) { EpisodeRow(episode: $0) }
                }
                if !inProgress.isEmpty {
                    SectionHeader(title: "Continue Listening")
                    ForEach(inProgress) { EpisodeRow(episode: $0) }
                }
                if !latest.isEmpty {
                    SectionHeader(title: "New from your shows")
                    if theme.showsDecorations {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                            ForEach(latest.prefix(6)) { NewEpisodeTile(episode: $0) }
                        }
                    } else {
                        ForEach(latest.prefix(8)) { EpisodeRow(episode: $0) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.refreshAll() }
        .navigationTitle("Listen Now")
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

/// Settings and Add, grouped in one glass pill as on Tessera's main screen.
struct SettingsToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        #if os(iOS)
        ToolbarItemGroup(placement: .topBarTrailing) {
            NavigationLink(value: Route.addPodcast) { Image(systemName: "plus") }
                .accessibilityLabel("Add a podcast")
            // On iPad the sidebar carries Settings; a second gear in the detail column would duplicate it.
            if UIDevice.current.userInterfaceIdiom != .pad {
                Button { model.showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        #else
        ToolbarItem {
            Button { Task { await model.refreshAll() } } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh all podcasts")
        }
        #endif
    }
}
