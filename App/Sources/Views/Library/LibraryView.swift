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
                    PillPicker(selection: $section, options: LibrarySection.allCases.map { ($0, $0.title) })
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
        .skinBackdrop()
        .navigationTitle(fixedSection?.title ?? String(localized: "Library"))
        #if os(iOS)
        .toolbarTitleDisplayMode(.inlineLarge) // large title beside the toolbar pill, as in the mock-up
        #endif
        .toolbar { SettingsToolbar() }
    }
}

private struct PodcastsByCategory: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = model.libraryVersion
        let groups = model.store.showsByCategory()
        let favourites = model.store.favouriteShows()
        let favouriteStations = model.store.allStations().filter(\.isFavourite)
        if groups.isEmpty { SearchPrompt().padding(.top, 40) }
        if !favourites.isEmpty || !favouriteStations.isEmpty {
            SectionHeader("Favourites")
                .accessibilityIdentifier("favourites-section")
            showGrid(favourites)
            ForEach(favouriteStations) { station in
                NavigationLink(value: Route.station(station.persistentModelID)) {
                    RowContainer {
                        Label(station.name, systemImage: "dot.radiowaves.left.and.right").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        ForEach(groups) { group in
            SectionHeader(verbatim: group.category, trailing: String(localized: "\(group.shows.count) shows", comment: "Number of shows in a library category; plural by count"))
            showGrid(group.shows)
        }
    }

    private func showGrid(_ shows: [Show]) -> some View {
        // Wider tiles at accessibility text sizes, so show titles have room to wrap whole words.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 220 : 100), spacing: 12)], spacing: 14) {
            ForEach(shows) { show in
                NavigationLink(value: Route.show(show.persistentModelID)) {
                    VStack(alignment: .leading, spacing: 5) {
                        GeometryReader { geo in ArtworkView(url: show.imageURL, title: show.title, size: geo.size.width, cornerRadius: 14) }
                            .aspectRatio(1, contentMode: .fit)
                        Text(show.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        (show.unplayedCount > 0 ? Text("\(show.unplayedCount) new", comment: "Unplayed episodes of a show; plural by count") : Text("Up to date")).font(.caption2).foregroundStyle(theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("show-tile")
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
        PillPicker(selection: $filter, options: [(.unplayed, String(localized: "Unplayed")), (.inProgress, String(localized: "In progress")), (.played, String(localized: "Played", comment: "Episode filter"))], compact: true)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                    ClipRow(title: clip.title, subtitle: [ep.show?.title ?? "", secondsText(clip.duration), String(localized: "Your clip")].joined(separator: " · "),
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
                        subtitle: [item.episode.show?.title ?? "", secondsText(item.soundbite.duration), String(localized: "Publisher soundbite")].joined(separator: " · "),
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
                Text("\(ByteCountFormatter.string(fromByteCount: downloads.usedBytes(), countStyle: .file)) used", comment: "Storage used by downloads, such as “120 MB used”").font(.subheadline.weight(.semibold))
                Spacer()
                (removeAfterPlayed ? Text("Remove after played: On") : Text("Remove after played: Off")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(theme.rowBackground, in: RoundedRectangle(cornerRadius: 14))
        .padding(.vertical, 10)
        if eps.isEmpty { ContentUnavailableView("No downloads", systemImage: "arrow.down.circle", description: Text("Downloaded episodes play without a connection.")) }
        LazyVStack(spacing: theme.usesCards ? 10 : 0) {
            ForEach(eps) { EpisodeRow(episode: $0) }
        }
    }
}
