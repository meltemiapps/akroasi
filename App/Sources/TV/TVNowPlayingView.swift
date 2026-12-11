import SwiftUI
import PodcastCore
import PodcastStore
import PodcastPlayback

/// Full-screen Now Playing on Apple TV.
///
/// Siri Remote: the position bar has focus when the screen opens; clickpad left and right skip back and forward by
/// the listener's intervals, a click plays or pauses, and so does the Play/Pause button anywhere on the screen.
/// Menu (Back) closes the screen and the audio keeps playing.
struct TVNowPlayingView: View {
    enum Panel: Hashable, CaseIterable {
        case chapters, transcript, notes
        var title: LocalizedStringKey {
            switch self {
            case .chapters: "Chapters"
            case .transcript: "Transcript"
            case .notes: "Show notes"
            }
        }
    }

    @Environment(PlaybackEngine.self) private var player
    @State private var panel: Panel = .chapters
    @FocusState private var scrubberFocused: Bool

    var body: some View {
        ZStack {
            TVWallpaper()
            if let ep = player.episode {
                VStack(spacing: 40) {
                    HStack(alignment: .top, spacing: 60) {
                        info(ep).frame(width: 620)
                        VStack(alignment: .leading, spacing: 24) {
                            Picker(selection: $panel) {
                                ForEach(Panel.allCases, id: \.self) { Text($0.title).tag($0) }
                            } label: { EmptyView() }
                            .pickerStyle(.segmented)
                            Group {
                                switch panel {
                                case .chapters: TVChaptersPanel()
                                case .transcript: TVTranscriptPanel()
                                case .notes: TVNotesPanel(episode: ep)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    TVScrubber()
                        .focused($scrubberFocused)
                    transport
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 60)
                .onAppear {
                    // Open on the panel that has something to show.
                    if player.chapters.isEmpty, !ep.transcripts.isEmpty { panel = .transcript }
                    else if player.chapters.isEmpty, ep.transcripts.isEmpty { panel = .notes }
                }
            } else {
                ContentUnavailableView("Nothing playing", systemImage: "headphones", description: Text("Choose an episode to start listening."))
            }
        }
        .defaultFocus($scrubberFocused, true)
        .onPlayPauseCommand { player.togglePlayPause() }
    }

    private func info(_ ep: Episode) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ArtworkView(url: player.chapters.imageURL(at: player.position) ?? ep.imageURL, title: ep.show?.title ?? ep.title,
                        size: 460, cornerRadius: 24)
                .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
            if let chapter = player.currentChapter {
                Text(chapter.title).font(.callout.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(ep.title).font(.headline).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Text(ep.show?.title ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var transport: some View {
        HStack(spacing: 30) {
            Button { player.skipBack() } label: { Image(systemName: "gobackward") }
                .accessibilityLabel("Skip back \(Int(player.skipBackSeconds)) seconds")
            Button { player.togglePlayPause() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            Button { player.skipForward() } label: { Image(systemName: "goforward") }
                .accessibilityLabel("Skip forward \(Int(player.skipForwardSeconds)) seconds")
            Menu {
                ForEach([0.8, 1, 1.2, 1.5, 1.75, 2] as [Float], id: \.self) { r in
                    Button(rateLabel(r)) { player.rate = r }
                }
                Divider()
                Button("Use \(rateLabel(player.rate)) for this show") { player.rememberRateForShow() }
            } label: {
                Text(rateLabel(player.rate)).monospacedDigit()
            }
            .accessibilityLabel("Playback speed")
            Menu {
                Button("Off") { player.setSleepTimer(.off) }
                ForEach([5, 15, 30, 45, 60], id: \.self) { m in Button("\(m) minutes") { player.sleep(minutes: m) } }
                Button("End of chapter") { player.setSleepTimer(.endOfChapter) }
                Button("End of episode") { player.setSleepTimer(.endOfEpisode) }
            } label: {
                Label(player.sleepTimer.label, systemImage: "moon")
            }
            .accessibilityLabel("Sleep timer, \(player.sleepTimer.label)")
        }
    }
}

/// The position bar. Focused: left and right skip, a click plays or pauses. VoiceOver adjusts it the same way.
private struct TVScrubber: View {
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        let fraction = player.duration > 0 ? min(1, max(0, player.position / player.duration)) : 0
        VStack(spacing: 10) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(.white).frame(width: g.size.width * fraction)
                }
            }
            .frame(height: 10)
            HStack {
                Text(TimeParsing.format(player.position))
                Spacer()
                if player.isBuffering { ProgressView() }
                Spacer()
                Text("-" + TimeParsing.format(player.remaining))
            }
            .font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .modifier(FocusRing())
        .focusable()
        .onMoveCommand { direction in
            switch direction {
            case .left: player.skipBack()
            case .right: player.skipForward()
            default: break
            }
        }
        .onTapGesture { player.togglePlayPause() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue(TimeParsing.format(player.position))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.skipForward()
            case .decrement: player.skipBack()
            @unknown default: break
            }
        }
    }

    /// Grows the bar and lights its background while it has focus.
    private struct FocusRing: ViewModifier {
        @Environment(\.isFocused) private var isFocused
        func body(content: Content) -> some View {
            content
                .padding(.horizontal, 24).padding(.vertical, 18)
                .background(.white.opacity(isFocused ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .scaleEffect(isFocused ? 1.02 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

// MARK: Panels

private struct TVChaptersPanel: View {
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        let toc = player.chapters.tableOfContents
        if toc.isEmpty {
            ContentUnavailableView("No chapters", systemImage: "list.bullet", description: Text("This episode doesn't publish chapters."))
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(toc) { c in
                            let isCurrent = player.currentChapter?.start == c.start
                            Button { player.seek(to: c.start) } label: {
                                HStack {
                                    Text(c.title).fontWeight(isCurrent ? .bold : .regular).lineLimit(1)
                                    Spacer()
                                    Text(TimeParsing.format(c.start)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .id(c.start)
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 12)
                }
                .onAppear { if let c = player.currentChapter { proxy.scrollTo(c.start, anchor: .center) } }
            }
        }
    }
}

/// The transcript, following playback. Move focus onto a line and click to jump there.
private struct TVTranscriptPanel: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedCue: Int?

    var body: some View {
        if let t = player.transcript {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if !t.isTimed { Text("Not synced").font(.caption).foregroundStyle(.secondary) }
                        ForEach(Array(t.cues.enumerated()), id: \.offset) { i, cue in
                            Button { if t.isTimed { player.seek(to: cue.start) } } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    if let s = cue.speaker {
                                        Text(s).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    }
                                    Text(cue.text)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(i == player.currentCueIndex ? Color.primary : Color.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .focused($focusedCue, equals: i)
                            .id(i)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .onAppear { if let idx = player.currentCueIndex { proxy.scrollTo(idx, anchor: .center) } }
                .onChange(of: player.currentCueIndex) { _, idx in
                    // Follows playback only while the listener is not browsing the lines.
                    guard focusedCue == nil, let idx else { return }
                    if reduceMotion { proxy.scrollTo(idx, anchor: .center) }
                    else { withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(idx, anchor: .center) } }
                }
            }
        } else if player.episode?.transcripts.isEmpty == false {
            ProgressView("Loading transcript…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("No transcript", systemImage: "text.quote", description: Text("This episode doesn't publish a transcript."))
        }
    }
}

/// Show notes as plain text: tvOS has no WebKit.
private struct TVNotesPanel: View {
    let episode: Episode

    var body: some View {
        let notes = HTMLText.plainText(episode.summary)
        ScrollView {
            if notes.isEmpty {
                Text("Nothing here").foregroundStyle(.secondary)
            } else {
                // Focusable so the Siri Remote can scroll long notes.
                Text(notes).font(.callout).frame(maxWidth: .infinity, alignment: .leading).focusable()
            }
        }
    }
}
