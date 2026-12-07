import SwiftUI
import PodcastCore
import PodcastStore

/// Search by name: one box over every directory that is switched on (Podcast Index when a key is available, and
/// Apple's public directory). Results appear as you type; Follow fetches the show in the background.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @AppStorage(SettingsKey.appleDirectory) private var appleOn = true
    @State private var query = ""
    @State private var valueOnly = false
    @State private var outcome = DirectoryService.Outcome()
    @State private var searchedFor = ""
    @State private var loading = false
    @State private var popular: [DirectoryResult] = []
    @State private var popularFailed = false
    @FocusState private var focused: Bool

    private struct SearchKey: Equatable { var text: String; var valueOnly: Bool }

    var body: some View {
        let directory = model.directory
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if directory.canFilterValue && !trimmed.isEmpty {
                    Toggle(isOn: $valueOnly) { Label("Value enabled", systemImage: "bolt.fill") }
                        .toggleStyle(.button)
                        .glassButton()
                        .accessibilityHint("Shows only podcasts that accept Value 4 Value support")
                        .accessibilityIdentifier("value-filter")
                }
                if !directory.canSearch {
                    ContentUnavailableView {
                        Label("Search is switched off", systemImage: "magnifyingglass")
                    } description: {
                        Text("Turn on “Search Apple's podcast directory” in Settings to find shows by name.")
                    }
                } else if trimmed.isEmpty {
                    popularSection
                } else if loading && searchedFor != trimmed {
                    ProgressView("Searching…").frame(maxWidth: .infinity).padding(.top, 40)
                } else if outcome.allFailed {
                    ContentUnavailableView {
                        Label("You're offline", systemImage: "wifi.slash")
                    } description: {
                        Text("Search needs an internet connection. Your downloaded episodes still play.")
                    }
                } else if outcome.shows.isEmpty && outcome.personEpisodes.isEmpty {
                    ContentUnavailableView {
                        Label("No podcasts found", systemImage: "magnifyingglass")
                    } description: {
                        Text("Nothing matches “\(trimmed)”. Check the spelling, or try the host's name.")
                    }
                } else {
                    if !outcome.shows.isEmpty {
                        SectionHeader("Podcasts", trailing: outcome.shows.count.formatted())
                        ForEach(outcome.shows) { DirectoryResultRow(result: $0) }
                    }
                    if !outcome.personEpisodes.isEmpty {
                        SectionHeader("Episodes with \(trimmed)").accessibilityIdentifier("person-episodes")
                        ForEach(outcome.personEpisodes.prefix(15)) { PersonEpisodeRow(episode: $0) }
                    }
                }
                MoreWaysToAdd().padding(.top, 24)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .skinBackdrop()
        .navigationTitle("Search")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inlineLarge) // large title beside the toolbar pill, as in the mock-up
        #endif
        .searchable(text: $query, prompt: Text("Shows, hosts or guests"))
        .searchFocused($focused)
        .autocorrectionDisabled()
        .task(id: SearchKey(text: trimmed, valueOnly: valueOnly)) {
            let text = trimmed
            guard !text.isEmpty else { outcome = .init(); searchedFor = ""; return }
            try? await Task.sleep(for: .milliseconds(400)) // debounce; a new keystroke cancels this task
            guard !Task.isCancelled else { return }
            loading = true
            let result = await directory.search(text, valueOnly: valueOnly && directory.canFilterValue)
            guard !Task.isCancelled else { return }
            outcome = result
            searchedFor = text
            loading = false
        }
        .task(id: appleOn) { await loadPopular() }
        .onAppear { focused = true }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var popularSection: some View {
        if !popular.isEmpty {
            SectionHeader("Popular podcasts")
            ForEach(popular) { DirectoryResultRow(result: $0) }
        } else if popularFailed || !appleOn {
            ContentUnavailableView {
                Label("Find a podcast", systemImage: "magnifyingglass")
            } description: {
                Text("Type a show's name, or a host or guest such as “Adam Curry”.")
            }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        }
    }

    private func loadPopular() async {
        guard appleOn, popular.isEmpty else { return }
        let client = AppleDirectoryClient(http: model.http)
        do { popular = try await client.top(country: AppModel.searchCountries[0]) }
        catch { popularFailed = true }
    }
}

/// A show found in a directory: artwork, title, author, genre, and Follow.
struct DirectoryResultRow: View {
    let result: DirectoryResult
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility text sizes Follow goes under the text, so neither the title nor the button
        // (long in Greek and French) is squeezed into a narrow column.
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        RowContainer {
            row {
                NavigationLink(value: Route.preview(result)) {
                    HStack(spacing: 12) {
                        if !typeSize.isAccessibilitySize {
                            ArtworkView(url: result.artworkURL, title: result.title, size: 60, cornerRadius: 12)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.title).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
                            if !result.author.isEmpty {
                                Text(result.author).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            }
                            if !meta.isEmpty { Text(meta).font(.caption2).foregroundStyle(theme.secondaryText).lineLimit(2) }
                            if result.valueEnabled { FeatureBadges(value: true).accessibilityIdentifier("badge-value") }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                FollowButton(feedURL: result.feedURL, title: result.title)
            }
        }
    }

    private var meta: String {
        var parts: [String] = []
        if let g = result.genre { parts.append(g) }
        if let n = result.episodeCount, n > 0 { parts.append(String(localized: "\(n) episodes", comment: "Episode count of a show; plural by count")) }
        return parts.joined(separator: " · ")
    }
}

struct FollowButton: View {
    let feedURL: URL
    let title: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let following = model.isFollowing(feedURL)
        let busy = model.followInFlight.contains(DirectorySearch.feedKey(feedURL))
        Button {
            model.follow(feedURL)
        } label: {
            if busy { ProgressView().controlSize(.small).frame(minWidth: 60) }
            else { (following ? Text("Following") : Text("Follow")).font(.subheadline.weight(.semibold)).lineLimit(1).frame(minWidth: 60) }
        }
        .glassButton()
        .disabled(following || busy)
        .accessibilityIdentifier("follow-button")
        .accessibilityLabel(following ? Text("Following \(title)") : Text("Follow \(title)"))
    }
}

/// An episode in which the searched person appears. Play starts it; the row opens its show.
struct PersonEpisodeRow: View {
    let episode: PersonEpisode
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        RowContainer {
            HStack(spacing: 12) {
                NavigationLink(value: Route.preview(DirectoryResult(title: episode.showTitle, author: episode.showAuthor,
                                                                    feedURL: episode.feedURL, artworkURL: episode.imageURL,
                                                                    sources: [.podcastIndex]))) {
                    HStack(spacing: 12) {
                        ArtworkView(url: episode.imageURL, title: episode.showTitle, size: 48, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(episode.showTitle).font(.caption.weight(.medium)).foregroundStyle(theme.secondaryText).lineLimit(1)
                            Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            if let d = episode.published {
                                Text(d.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(theme.secondaryText)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { Task { await model.playPersonEpisode(episode) } } label: {
                    Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play \(episode.title)")
            }
        }
    }
}

/// Add with a link or from another app's subscription list. Kept small and at the bottom: search comes first.
struct MoreWaysToAdd: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("More ways to add").font(.footnote.weight(.semibold)).foregroundStyle(theme.secondaryText)
                .textCase(.uppercase)
            HStack(spacing: 10) {
                NavigationLink(value: Route.addByLink) { Label("Add with a link", systemImage: "link") }
                NavigationLink(value: Route.importList) { Label("Import from another app", systemImage: "square.and.arrow.down") }
            }
            .font(.footnote.weight(.medium))
            .glassButton()
        }
    }
}

/// Podcasting 2.0 features as small badges.
struct FeatureBadges: View {
    var chapters = false, transcript = false, value = false, live = false
    @Environment(\.theme) private var theme

    var body: some View {
        let items = [(chapters, String(localized: "Chapters"), "list.bullet.rectangle"), (transcript, String(localized: "Transcript"), "text.quote"),
                     (value, String(localized: "Value", comment: "Badge: the show accepts Value 4 Value payments"), "bolt.fill"),
                     (live, String(localized: "Live", comment: "Badge: the show has live episodes"), "dot.radiowaves.left.and.right")].filter(\.0)
        if !items.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(items, id: \.1) { item in
                    Label(item.1, systemImage: item.2)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(theme.rowBackground, in: Capsule())
                        .overlay(Capsule().stroke(theme.hairline))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Supports \(items.map(\.1).formatted(.list(type: .and)))", comment: "VoiceOver: the podcast features a show supports, such as “Supports chapters and transcript”"))
        }
    }
}

extension FeatureBadges {
    init(feed: ParsedFeed) {
        self.init(chapters: feed.episodes.contains { $0.chaptersURL != nil },
                  transcript: feed.episodes.contains { !$0.transcripts.isEmpty },
                  value: feed.value != nil || feed.episodes.contains { $0.value != nil },
                  live: feed.hasLiveItem)
    }

    init(show: Show) {
        let eps = show.episodes ?? []
        self.init(chapters: eps.contains { $0.chaptersURLString != nil },
                  transcript: eps.contains { $0.transcriptsData != nil && !$0.transcripts.isEmpty },
                  value: show.valueData != nil && show.value != nil,
                  live: show.hasLiveItem)
    }
}

/// A show from search, before or after following: description, badges, Follow and the latest episodes,
/// which play straight away.
struct DirectoryPreviewView: View {
    let result: DirectoryResult
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var feed: ParsedFeed?
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                let header = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                header {
                    ArtworkView(url: result.artworkURL ?? feed?.imageURL, title: result.title, size: 120, cornerRadius: 20)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(feed?.title ?? result.title).font(.title2.weight(.bold))
                        let author = feed?.author.isEmpty == false ? feed!.author : result.author
                        if !author.isEmpty { Text(author).foregroundStyle(theme.secondaryText) }
                        if let feed { FeatureBadges(feed: feed) }
                        HStack {
                            FollowButton(feedURL: result.feedURL, title: result.title)
                            if let show = model.followedShow(result.feedURL) {
                                NavigationLink(value: Route.show(show.persistentModelID)) { Text("Open") }.glassButton()
                            }
                        }
                    }
                }
                if let feed {
                    Text(TranscriptParser.stripTags(feed.summary)).font(.footnote).foregroundStyle(theme.secondaryText)
                        .lineLimit(6).padding(.vertical, 6)
                    SectionHeader("Latest episodes")
                    ForEach(feed.episodes.filter { $0.enclosure != nil }.prefix(20)) { ep in
                        RowContainer {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ep.title).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
                                    Text(meta(ep)).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Button { model.playPreview(feed: feed, feedURL: result.feedURL, guid: ep.guid) } label: {
                                    Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(theme.accent)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Play \(ep.title)")
                            }
                        }
                    }
                } else if failed {
                    ContentUnavailableView("Couldn't load this podcast", systemImage: "wifi.slash",
                                           description: Text("Check your connection and try again."))
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .skinBackdrop()
        .navigationTitle(result.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            do { feed = try await model.preview(result.feedURL.absoluteString) } catch { failed = true }
        }
    }

    private func meta(_ ep: ParsedEpisode) -> String {
        var parts: [String] = []
        if let d = ep.publishedAt { parts.append(d.formatted(date: .abbreviated, time: .omitted)) }
        if let d = ep.duration, d > 0 { parts.append(minutesText(d)) }
        return parts.joined(separator: " · ")
    }
}

/// Lays children out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            let r = rows.count - 1
            rows[r].width += rows[r].items.isEmpty ? size.width : size.width + spacing
            rows[r].height = max(rows[r].height, size.height)
            rows[r].items.append(i)
        }
        return rows
    }
}
