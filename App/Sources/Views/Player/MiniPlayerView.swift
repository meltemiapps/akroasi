import SwiftUI
import PodcastCore
import PodcastPlayback

/// Floating control layer. On iPhone it sits in the tab bar's bottom accessory, which the system renders in
/// Liquid Glass; on iPad and Mac it is a glass capsule over the detail column.
struct MiniPlayerView: View {
    var isWide = false
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        if let ep = player.episode {
            HStack(spacing: 12) {
                Button { model.showNowPlaying = true } label: {
                    HStack(spacing: 10) {
                        ArtworkView(url: player.currentChapter?.imageURL ?? ep.imageURL, title: ep.show?.title ?? ep.title, size: isWide ? 44 : 32, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ep.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(player.currentChapter?.title ?? ep.show?.title ?? "")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Now Playing: \(ep.title)")
                .accessibilityIdentifier("mini-player")
                .accessibilityHint("Opens the full player")

                if isWide {
                    Text(TimeParsing.format(player.position)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    ProgressTrack(fraction: player.duration > 0 ? player.position / player.duration : 0)
                        .frame(maxWidth: 260)
                    Text("-" + TimeParsing.format(player.remaining)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button { player.skipBack() } label: { Image(systemName: "gobackward.15") }
                        .accessibilityLabel("Skip back")
                }
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
                Button { player.skipForward() } label: { Image(systemName: "goforward.30").font(.title3) }
                    .accessibilityLabel("Skip forward")
                if isWide {
                    Button { player.cycleRate() } label: { Text(rateLabel(player.rate)).font(.subheadline.weight(.bold)) }
                        .accessibilityLabel("Playback speed \(rateLabel(player.rate))")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, isWide ? 16 : 12)
            .padding(.vertical, isWide ? 10 : 4)
            .modifier(WideGlass(isWide: isWide))
            // The tab bar accessory has a fixed height; larger text would be clipped.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}

/// A thin progress line drawn by the app, so its track stays visible on dark glass (the system one nearly vanishes).
struct ProgressTrack: View {
    let fraction: Double
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.hairline.opacity(2.5))
                Capsule().fill(theme.accent).frame(width: max(4, g.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0)))))
    }
}

private struct WideGlass: ViewModifier {
    var isWide: Bool
    func body(content: Content) -> some View {
        if isWide { content.controlGlass(in: Capsule()) } else { content }
    }
}

/// A playback speed such as “1.5×”, with the listener's decimal separator (“1,5×” in Greek, Spanish, Italian and French).
func rateLabel(_ rate: Float) -> String {
    let r = (Double(rate) * 100).rounded() / 100
    return r.formatted(.number.precision(.fractionLength(0...2))) + "×"
}

