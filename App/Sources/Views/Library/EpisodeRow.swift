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
                Text(meta).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                if episode.isInProgress {
                    ProgressView(value: episode.progress).tint(theme.accent)
                        .accessibilityLabel("\(Int(episode.progress * 100)) percent played")
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var meta: String {
        var parts: [String] = []
        if let d = episode.publishedAt { parts.append(d.formatted(.relative(presentation: .named))) }
        if episode.isInProgress { parts.append("\(TimeParsing.format(episode.remaining)) left") }
        else if episode.duration > 0 { parts.append("\(Int(episode.duration / 60)) min") }
        if episode.isPlayed { parts.append("Played") }
        if episode.chaptersURL != nil { parts.append("Chapters") }
        if !episode.transcripts.isEmpty { parts.append("Transcript") }
        switch episode.downloadState {
        case .downloaded: parts.append("Downloaded")
        case .downloading: parts.append("Downloading \(Int((downloads.progress[episode.key] ?? 0) * 100))%")
        case .failed: parts.append("Download failed")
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
            Label(episode.isPlayed ? "Mark as Unplayed" : "Mark as Played", systemImage: episode.isPlayed ? "circle" : "checkmark.circle")
        }
        if let link = episode.linkString.flatMap(URL.init(string:)) {
            ShareLink(item: link) { Label("Share Episode", systemImage: "square.and.arrow.up") }
        }
    }
}

/// Section heading used in scroll views.
struct SectionHeader: View {
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            if let trailing { Text(trailing).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.top, 20)
        .padding(.bottom, 6)
        .accessibilityAddTraits(.isHeader)
    }
}
