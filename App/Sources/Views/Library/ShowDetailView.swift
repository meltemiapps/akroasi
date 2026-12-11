import SwiftUI
import PodcastCore
import PodcastStore
import PodcastPlayback

struct ShowDetailView: View {
    @Bindable var show: Show
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showSettings = false
    @State private var confirmUnsubscribe = false

    var body: some View {
        let _ = model.libraryVersion
        let episodes = (show.episodes ?? []).sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.usesCards ? 10 : 0) {
                // At accessibility text sizes the title gets the full width under the artwork.
                let header = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                header {
                    ArtworkView(url: show.imageURL, title: show.title, size: 120, cornerRadius: 20)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(show.title).font(.title2.weight(.bold))
                        if !show.author.isEmpty { Text(show.author).foregroundStyle(.secondary) }
                        Text(show.categories.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        if show.isLocked { Label("Locked feed", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                        FeatureBadges(show: show)
                        BoostButton(value: show.value, funding: show.funding, showTitle: show.title, episodeTitle: "")
                    }
                }
                Text(TranscriptParser.stripTags(show.summary)).font(.footnote).foregroundStyle(.secondary).lineLimit(4).padding(.vertical, 10)
                if !show.funding.isEmpty {
                    HStack {
                        ForEach(show.funding, id: \.self) { f in
                            Link(destination: f.url) { Label(f.displayTitle, systemImage: "heart") }.glassButton()
                        }
                    }
                }
                SectionHeader("Episodes", trailing: episodes.count.formatted())
                ForEach(episodes) { ep in
                    // The row puts the link and the play button side by side, never the button inside the link.
                    EpisodeRow(episode: ep, showArtwork: false, link: .episode(ep.persistentModelID))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .skinBackdrop()
        .navigationTitle(show.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem {
                FavouriteButton(isOn: show.isFavourite) {
                    model.store.setFavourite(show, !show.isFavourite)
                    model.libraryVersion += 1
                }
            }
            ToolbarItem {
                Menu {
                    Button { showSettings = true } label: { Label("Show Settings", systemImage: "slider.horizontal.3") }
                    if let link = show.linkString.flatMap(URL.init(string:)) { Link(destination: link) { Label("Website", systemImage: "safari") } }
                    if let feed = show.feedURL { ShareLink(item: feed) { Label("Share RSS Link", systemImage: "square.and.arrow.up") } }
                    Button(role: .destructive) { confirmUnsubscribe = true } label: { Label("Unfollow", systemImage: "minus.circle") }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Show options")
            }
        }
        .sheet(isPresented: $showSettings) { ShowSettingsView(show: show) }
        .confirmationDialog("Unfollow \(show.title)?", isPresented: $confirmUnsubscribe) {
            Button("Unfollow and delete downloads", role: .destructive) {
                for ep in show.episodes ?? [] { model.downloads.remove(ep) }
                model.store.unsubscribe(show)
                model.libraryVersion += 1
                dismiss()
            }
        }
    }
}

struct ShowSettingsView: View {
    @Bindable var show: Show
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Playback") {
                    Picker("Speed", selection: $show.playbackSpeed) {
                        Text("App default").tag(0.0)
                        ForEach([0.8, 1.0, 1.2, 1.5, 1.75, 2.0], id: \.self) { Text(rateLabel(Float($0))).tag($0) }
                    }
                    Stepper("Skip intro: \(Int(show.skipIntroSeconds)) s", value: $show.skipIntroSeconds, in: 0...300, step: 5)
                    Stepper("Skip outro: \(Int(show.skipOutroSeconds)) s", value: $show.skipOutroSeconds, in: 0...300, step: 5)
                }
                Section("Downloads") {
                    Toggle("Download new episodes", isOn: $show.autoDownload)
                }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle("Show settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct EpisodeDetailView: View {
    let episode: Episode
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ArtworkView(url: episode.imageURL, title: episode.show?.title ?? "", size: 90, cornerRadius: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(episode.title).font(.title3.weight(.bold))
                        if let d = episode.publishedAt { Text(d.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                HStack {
                    // When this episode is the one loaded, the button controls it rather than restarting it.
                    let isCurrent = player.episode?.key == episode.key
                    Button {
                        if isCurrent { player.togglePlayPause() } else { model.play(episode) }
                    } label: {
                        if isCurrent && player.isPlaying { Label("Pause", systemImage: "pause.fill") }
                        else if episode.isInProgress { Label("Resume", systemImage: "play.fill") }
                        else { Label("Play", systemImage: "play.fill") }
                    }
                    .prominentButton()
                    Menu { EpisodeActions(episode: episode) } label: { Label("More", systemImage: "ellipsis") }
                        .glassButton()
                }
                if !episode.soundbites.isEmpty {
                    Text("Soundbites").font(.headline)
                    ForEach(episode.soundbites, id: \.self) { b in
                        Button { model.play(episode, from: b.start, until: b.start + b.duration) } label: {
                            Label { Text(verbatim: "\(b.title ?? String(localized: "Soundbite")) · \(TimeParsing.format(b.start))") } icon: { Image(systemName: "waveform") }
                        }
                    }
                }
                if !episode.alternates.isEmpty {
                    Text("Other formats").font(.headline)
                    ForEach(Array(episode.alternates.enumerated()), id: \.offset) { _, alt in
                        Text([alt.title, alt.mimeType, alt.bitrate.map { "\(Int($0 / 1000)) kbps" }].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Text(TranscriptParser.plainTextParagraphs(episode.summary)).font(.body)
            }
            .padding(20)
        }
        .skinBackdrop()
        .navigationTitle(episode.show?.title ?? "")
    }
}
