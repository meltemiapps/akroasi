import SwiftUI
import PodcastCore
import PodcastStore
import PodcastPlayback

struct LibraryView: View {
    var fixedSection: LibrarySection? = nil
    @State private var section: LibrarySection = .podcasts
    @Environment(\.theme) private var theme

    var body: some View {
        let current = fixedSection ?? section
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if fixedSection == nil {
                    Picker("Section", selection: $section) {
                        ForEach(LibrarySection.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 8)
                }
                switch current {
                case .podcasts: PodcastsByCategory()
                case .episodes: EpisodesList()
                case .clips: ClipsList()
                case .downloads: DownloadsList()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(fixedSection?.title ?? "Library")
        .toolbar { SettingsToolbar() }
    }
}

private struct PodcastsByCategory: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.libraryVersion
        let groups = model.store.showsByCategory()
        if groups.isEmpty {
            ContentUnavailableView("No podcasts", systemImage: "square.grid.2x2", description: Text("Shows you follow appear here, grouped by category."))
                .padding(.top, 40)
        }
        ForEach(groups) { group in
            SectionHeader(title: group.category, trailing: group.shows.count == 1 ? "1 show" : "\(group.shows.count) shows")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 14) {
                ForEach(group.shows) { show in
                    NavigationLink(value: Route.show(show.persistentModelID)) {
                        VStack(alignment: .leading, spacing: 5) {
                            GeometryReader { geo in ArtworkView(url: show.imageURL, title: show.title, size: geo.size.width, cornerRadius: 14) }
                                .aspectRatio(1, contentMode: .fit)
                            Text(show.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(show.unplayedCount > 0 ? "\(show.unplayedCount) new" : "Up to date").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct EpisodesList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var filter: LibraryStore.EpisodeFilter = .unplayed

    var body: some View {
        let _ = model.libraryVersion
        Picker("Filter", selection: $filter) {
            Text("Unplayed").tag(LibraryStore.EpisodeFilter.unplayed)
            Text("In progress").tag(LibraryStore.EpisodeFilter.inProgress)
            Text("Played").tag(LibraryStore.EpisodeFilter.played)
        }
        .pickerStyle(.segmented)
        .padding(.vertical, 8)
        let eps = model.store.episodes(filter)
        if eps.isEmpty { ContentUnavailableView("Nothing here", systemImage: "list.bullet").padding(.top, 40) }
        LazyVStack(spacing: theme.usesCards ? 10 : 0) {
            ForEach(eps) { EpisodeRow(episode: $0) }
        }
    }
}

private struct ClipsList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let _ = model.libraryVersion
        let mine = model.store.clips()
        let bites = model.store.publisherSoundbites()
        Text("Publisher soundbites from the feed, plus clips you cut yourself. Saved on this device.")
            .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 8)
        LazyVStack(spacing: theme.usesCards ? 10 : 0) {
            ForEach(mine) { clip in
                if let ep = model.store.episode(key: clip.episodeKey) {
                    ClipRow(title: clip.title, subtitle: "\(ep.show?.title ?? "") · \(Int(clip.duration))s · Your clip",
                            artwork: ep.imageURL, artTitle: ep.show?.title ?? "") {
                        model.play(ep, from: clip.start, until: clip.start + clip.duration)
                    } share: { ep.linkString.flatMap(URL.init(string:)) }
                    .contextMenu {
                        Button(role: .destructive) { model.store.delete(clip); model.libraryVersion += 1 } label: { Label("Delete Clip", systemImage: "trash") }
                    }
                }
            }
            ForEach(Array(bites.enumerated()), id: \.offset) { _, item in
                ClipRow(title: item.soundbite.title ?? item.episode.title,
                        subtitle: "\(item.episode.show?.title ?? "") · \(Int(item.soundbite.duration))s · Publisher soundbite",
                        artwork: item.episode.imageURL, artTitle: item.episode.show?.title ?? "") {
                    model.play(item.episode, from: item.soundbite.start, until: item.soundbite.start + item.soundbite.duration)
                } share: { item.episode.linkString.flatMap(URL.init(string:)) }
            }
        }
        if mine.isEmpty && bites.isEmpty {
            ContentUnavailableView("No clips yet", systemImage: "scissors", description: Text("Use the scissors in Now Playing to cut a clip."))
        }
    }
}

private struct ClipRow: View {
    let title: String
    let subtitle: String
    let artwork: URL?
    let artTitle: String
    let play: () -> Void
    let share: () -> URL?
    @Environment(\.theme) private var theme

    var body: some View {
        RowContainer {
            HStack(spacing: 12) {
                Button(action: play) {
                    ZStack {
                        ArtworkView(url: artwork, title: artTitle, size: 48, cornerRadius: 24)
                        Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 3)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play clip \(title)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(subtitle).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let url = share() {
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share")
                }
            }
        }
    }
}

private struct DownloadsList: View {
    @Environment(AppModel.self) private var model
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.theme) private var theme
    @AppStorage(SettingsKey.removeAfterPlayed) private var removeAfterPlayed = true

    var body: some View {
        let _ = model.libraryVersion
        let eps = model.store.downloaded()
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(ByteCountFormatter.string(fromByteCount: downloads.usedBytes(), countStyle: .file) + " used").font(.subheadline.weight(.semibold))
                Spacer()
                Text("Remove after played: \(removeAfterPlayed ? "On" : "Off")").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(theme.usesCards ? theme.rowBackground : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .padding(.vertical, 10)
        if eps.isEmpty { ContentUnavailableView("No downloads", systemImage: "arrow.down.circle", description: Text("Downloaded episodes play without a connection.")) }
        LazyVStack(spacing: theme.usesCards ? 10 : 0) {
            ForEach(eps) { EpisodeRow(episode: $0) }
        }
    }
}
