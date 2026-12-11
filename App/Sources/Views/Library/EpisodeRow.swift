import SwiftUI
import PodcastCore
import PodcastStore
import PodcastPlayback

struct EpisodeRow: View {
    let episode: Episode
    var showArtwork = true
    /// When set, the row's text opens this route; the play button stays a separate sibling.
    var link: Route? = nil
    @Environment(AppModel.self) private var model
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RowContainer {
            HStack(spacing: 12) {
                if let link {
                    NavigationLink(value: link) { info }.buttonStyle(.plain)
                } else {
                    info
                }
                Button { model.play(episode) } label: {
                    Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play \(episode.title)")
                .accessibilityIdentifier("play-episode")
            }
        }
        .contentShape(Rectangle())
        .contextMenu { EpisodeActions(episode: episode) }
    }

    private var info: some View {
        HStack(spacing: 12) {
            // At accessibility text sizes the artwork gives its width to the text.
            if showArtwork && !typeSize.isAccessibilitySize {
                ArtworkView(url: episode.imageURL, title: episode.show?.title ?? episode.title, size: 56, cornerRadius: 12)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let show = episode.show?.title, showArtwork {
                    Text(show).font(.caption.weight(.medium)).foregroundStyle(theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                }
                Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
                Text(meta).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                if episode.isInProgress {
                    ProgressView(value: episode.progress).tint(theme.accent)
                        .accessibilityLabel(Text("\(episode.progress.formatted(.percent.precision(.fractionLength(0)))) played", comment: "VoiceOver: share of an episode already heard, such as “40% played”"))
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var meta: String {
        var parts: [String] = []
        if let d = episode.publishedAt { parts.append(d.formatted(.relative(presentation: .named))) }
        if episode.isInProgress { parts.append(String(localized: "\(TimeParsing.format(episode.remaining)) left", comment: "Time left in an episode, such as “12:30 left”")) }
        else if episode.duration > 0 { parts.append(minutesText(episode.duration)) }
        if episode.isPlayed { parts.append(String(localized: "Played", comment: "Episode state")) }
        if episode.chaptersURL != nil { parts.append(String(localized: "Chapters")) }
        if !episode.transcripts.isEmpty { parts.append(String(localized: "Transcript")) }
        switch episode.downloadState {
        case .downloaded: parts.append(String(localized: "Downloaded"))
        case .downloading: parts.append(String(localized: "Downloading \((downloads.progress[episode.key] ?? 0).formatted(.percent.precision(.fractionLength(0))))", comment: "Download progress, such as “Downloading 40%”"))
        case .failed: parts.append(String(localized: "Download failed"))
        default: break
        }
        return parts.joined(separator: " · ")
    }
}

struct EpisodeActions: View {
    let episode: Episode
    @Environment(AppModel.self) private var model
    @Environment(DownloadManager.self) private var downloads

    var body: some View {
        Button { model.play(episode) } label: { Label("Play", systemImage: "play") }
        Button { model.store.enqueue(episode, next: true); model.libraryVersion += 1 } label: { Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { model.store.enqueue(episode); model.libraryVersion += 1 } label: { Label("Add to Up Next", systemImage: "text.append") }
        Divider()
        switch episode.downloadState {
        case .downloaded:
            Button(role: .destructive) { downloads.remove(episode); model.libraryVersion += 1 } label: { Label("Remove Download", systemImage: "trash") }
        case .downloading:
            Button { downloads.cancel(episode) } label: { Label("Cancel Download", systemImage: "xmark.circle") }
        default:
            Button { downloads.download(episode) } label: { Label("Download", systemImage: "arrow.down.circle") }
        }
        Button { model.markPlayed(episode, !episode.isPlayed) } label: {
            if episode.isPlayed { Label("Mark as Unplayed", systemImage: "circle") }
            else { Label("Mark as Played", systemImage: "checkmark.circle") }
        }
        if let link = episode.linkString.flatMap(URL.init(string:)) {
            ShareLink(item: link) { Label("Share Episode", systemImage: "square.and.arrow.up") }
        }
    }
}

/// Section heading used in scroll views.
struct SectionHeader: View {
    let title: Text
    var trailing: String? = nil
    init(_ title: LocalizedStringKey, trailing: String? = nil) { self.title = Text(title); self.trailing = trailing }
    /// For text that is not the app's own, such as a category name from a feed.
    init(verbatim title: String, trailing: String? = nil) { self.title = Text(verbatim: title); self.trailing = trailing }
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        // At accessibility sizes the count goes under the title so neither is broken mid-word.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            title.font(.title3.weight(.bold))
            if !typeSize.isAccessibilitySize { Spacer() }
            if let trailing { Text(trailing).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 20)
        .padding(.bottom, 6)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A duration in whole minutes (hours and minutes when long), in the listener's language, such as “45 min”.
func minutesText(_ seconds: TimeInterval) -> String {
    let d = Duration.seconds((seconds / 60).rounded() * 60)
    return d.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

/// A short length in seconds, in the listener's language, such as “30 s”.
func secondsText(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.seconds], width: .narrow))
}

/// The star that makes a show or station a favourite (listed first in Library, CarPlay, the widgets and the Watch).
struct FavouriteButton: View {
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isOn ? "star.fill" : "star")
                .foregroundStyle(isOn ? Color.yellow : Color.primary)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(isOn ? Text("Remove from Favourites") : Text("Add to Favourites"))
        .accessibilityIdentifier("favourite-toggle")
    }
}
