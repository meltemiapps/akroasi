import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import PodcastCore
import PodcastStore
import PodcastPlayback

struct NowPlayingView: View {
    enum Panel: String, CaseIterable, Identifiable {
        case chapters, transcript, people, value
        var id: Self { self }
        var title: String {
            switch self {
            case .chapters: String(localized: "Chapters")
            case .transcript: String(localized: "Transcript")
            case .people: String(localized: "People", comment: "Now Playing panel: hosts and guests")
            case .value: String(localized: "Value", comment: "Now Playing panel: Value 4 Value splits and support links")
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var panel: Panel = .chapters
    @State private var scrubbing: Double?
    @State private var showClipSheet = false

    var body: some View {
        if let ep = player.episode {
            // A phone on its side has no height for the panels under the player, so they go beside it.
            let sideBySide = verticalSizeClass == .compact
            let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
            // At accessibility text sizes the whole player scrolls, so titles can wrap and the panel keeps a usable height.
            let scrolls = typeSize.isAccessibilitySize && !sideBySide
            ScrollsWhen(scrolls) {
            layout {
                VStack(spacing: 16) {
                    header(ep)
                    scrubber
                    transport
                }
                VStack(spacing: 16) {
                    PillPicker(selection: $panel, options: Panel.allCases.map { ($0, $0.title) })
                        // Four segments share one row; past this size the names no longer fit.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    Group {
                        switch panel {
                        case .chapters: ChaptersPanel()
                        case .transcript: TranscriptPanel()
                        case .people: PeoplePanel(episode: ep)
                        case .value: ValuePanel(episode: ep)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .frame(height: scrolls ? 560 : nil)
                }
            }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .background(SkinBackground().ignoresSafeArea())
            .onChange(of: model.transcriptSearchRequested, initial: true) { _, requested in
                if requested { panel = .transcript }
            }
            .sheet(isPresented: $showClipSheet) { ClipEditor(episode: ep, start: player.position) }
        } else {
            ContentUnavailableView("Nothing playing", systemImage: "headphones", description: Text("Choose an episode to start listening."))
        }
    }

    private func header(_ ep: Episode) -> some View {
        VStack(spacing: 14) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.headline).frame(width: 44, height: 44) }
                    .glassButton()
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("close-player")
                Spacer()
                if !typeSize.isAccessibilitySize { // the episode title below already says it at large sizes
                    Text([ep.show?.title, ep.number.map { String(localized: "Ep. \($0)", comment: "Episode number, abbreviated") }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote.weight(.medium)).foregroundStyle(theme.secondaryText).lineLimit(1)
                    Spacer()
                }
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        BoostButton(value: ep.value, funding: ep.funding + (ep.show?.funding ?? []),
                                    showTitle: ep.show?.title ?? "", episodeTitle: ep.title, compact: true)
                        Button { showClipSheet = true } label: { Image(systemName: "scissors").frame(width: 44, height: 44) }
                            .glassButton()
                            .accessibilityLabel("Cut a clip")
                    }
                }
            }
            // Icon buttons are already 44 pt; growing them further pushes them off screen.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // At accessibility text sizes the artwork goes above the text so titles can wrap.
            let stacked = typeSize.isAccessibilitySize && verticalSizeClass != .compact
            let headerLayout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
            headerLayout {
                ArtworkView(url: player.chapters.imageURL(at: player.position) ?? ep.imageURL, title: ep.show?.title ?? ep.title, size: stacked ? 88 : 116, cornerRadius: 18)
                    .overlay(alignment: .bottomLeading) {
                        if let i = player.currentChapterIndex {
                            Text("CH \(i + 1)").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                                .dynamicTypeSize(...DynamicTypeSize.xLarge).fixedSize()
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.black.opacity(0.55), in: Capsule())
                                .padding(8)
                                .accessibilityLabel("Chapter \(i + 1)")
                        }
                    }
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                VStack(alignment: .leading, spacing: 4) {
                    if let chapter = player.currentChapter {
                        Text(chapter.title).font(.caption.weight(.semibold)).foregroundStyle(theme.accent).lineLimit(stacked ? 2 : 1)
                    }
                    Text(ep.title).font(.title3.weight(.bold)).lineLimit(3).minimumScaleFactor(stacked ? 0.8 : 1)
                    if !ep.persons.isEmpty {
                        Text(ep.persons.map(\.name).joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if ep.show?.isLocked == true {
                        Label("Locked feed", systemImage: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("The publisher has locked this feed against copying to other platforms")
                    }
                }
                // Keep the title's lines: the panel below gives way instead.
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private var scrubber: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { scrubbing ?? player.position }, set: { scrubbing = $0 }),
                   in: 0...max(1, player.duration), onEditingChanged: { editing in
                if !editing, let s = scrubbing { player.seek(to: s); scrubbing = nil }
            })
            .tint(theme.skin == .aegean ? .white : theme.accent)
            .accessibilityLabel("Playback position")
            .accessibilityValue(TimeParsing.format(player.position))
            HStack {
                Text(TimeParsing.format(scrubbing ?? player.position))
                Spacer()
                Text("-" + TimeParsing.format(max(0, player.duration - (scrubbing ?? player.position))))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(theme.secondaryText)
        }
    }

    /// One glass bar, as in the mock-up: speed, back, a solid play button, forward, sleep.
    private var transport: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach([0.8, 1, 1.2, 1.5, 1.75, 2] as [Float], id: \.self) { r in
                    Button(rateLabel(r)) { player.rate = r }
                }
                Divider()
                Button("Use \(rateLabel(player.rate)) for this show") { player.rememberRateForShow() }
            } label: {
                Text(rateLabel(player.rate)).font(.subheadline.weight(.bold))
                    .frame(minWidth: 52, minHeight: 44)
                    .background(theme.rowBackground, in: Capsule())
            }
            .accessibilityLabel("Playback speed")

            Spacer(minLength: 0)
            Button { player.skipBack() } label: { Image(systemName: "gobackward.15").font(.title2).frame(width: 48, height: 48) }
                .accessibilityLabel("Skip back \(Int(player.skipBackSeconds)) seconds")
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title)
                    .foregroundStyle(theme.skin == .aegean ? Color(hex: 0x12172B) : .white)
                    .frame(width: 64, height: 64)
                    .background(theme.skin == .aegean ? Color.white : theme.accent, in: Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            Button { player.skipForward() } label: { Image(systemName: "goforward.30").font(.title2).frame(width: 48, height: 48) }
                .accessibilityLabel("Skip forward \(Int(player.skipForwardSeconds)) seconds")
            Spacer(minLength: 0)

            Menu {
                Button("Off") { player.setSleepTimer(.off) }
                ForEach([5, 15, 30, 45, 60], id: \.self) { m in Button("\(m) minutes") { player.sleep(minutes: m) } }
                Button("End of chapter") { player.setSleepTimer(.endOfChapter) }
                Button("End of episode") { player.setSleepTimer(.endOfEpisode) }
            } label: {
                Label(player.sleepTimer.label, systemImage: "moon")
                    .labelStyle(SleepLabelStyle(iconOnly: typeSize >= .xxLarge && player.sleepTimer == .off))
                    .font(.footnote.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .background(theme.rowBackground, in: Capsule())
            }
            .accessibilityLabel("Sleep timer, \(player.sleepTimer.label)")
        }
        .buttonStyle(.plain)
        .padding(8)
        .controlGlass(in: Capsule(), interactive: false)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The sleep button shows "Off" beside its moon, or only the moon when space is short.
private struct SleepLabelStyle: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        if iconOnly { configuration.icon.frame(minWidth: 24) } else { HStack(spacing: 4) { configuration.icon; configuration.title.lineLimit(1).minimumScaleFactor(0.8) } }
    }
}

// MARK: Panels

struct ChaptersPanel: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.theme) private var theme

    var body: some View {
        let toc = player.chapters.tableOfContents
        if toc.isEmpty {
            ContentUnavailableView("No chapters", systemImage: "list.bullet", description: Text("This episode doesn't publish chapters."))
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(toc) { c in
                            let isCurrent = player.currentChapter?.start == c.start
                            Button { player.seek(to: c.start) } label: {
                                RowContainer(cards: false) {
                                    HStack(spacing: 12) {
                                        Text(c.title).font(.body.weight(isCurrent ? .bold : .regular))
                                            .foregroundStyle(isCurrent ? theme.accent : .primary)
                                        Spacer()
                                        if let link = c.url {
                                            Link(destination: link) { Image(systemName: "link") }.accessibilityLabel("Open chapter link")
                                        }
                                        Text(TimeParsing.format(c.start)).font(.footnote.monospacedDigit()).foregroundStyle(theme.secondaryText)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .id(c.start)
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        }
                    }
                }
                .onAppear { if let c = player.currentChapter { proxy.scrollTo(c.start, anchor: .center) } }
            }
        }
    }
}

struct TranscriptPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var followPlayback = true
    @FocusState private var searchFocused: Bool

    var body: some View {
        if let t = player.transcript {
            VStack(spacing: 8) {
                HStack {
                    // Own field background: the rounded-border style drew a solid black bar on iPad.
                    TextField("Search transcript", text: $query)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .focused($searchFocused)
                    if !t.isTimed {
                        Text("Not synced").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if t.isGenerated { GeneratedCaptionsBar() }
                let matches = Set(t.search(query))
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(t.cues.enumerated()), id: \.offset) { i, cue in
                                if query.isEmpty || matches.contains(i) {
                                    Button { if t.isTimed { player.seek(to: cue.start); followPlayback = true } } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            if let s = cue.speaker {
                                                Text(t.isTimed ? "\(s) · \(TimeParsing.format(cue.start))" : s)
                                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                            }
                                            Text(cue.text)
                                                .font(.title3.weight(.semibold))
                                                .foregroundStyle(i == player.currentCueIndex ? Color.primary : Color.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                    .id(i)
                                }
                            }
                        }
                    }
                    .simultaneousGesture(DragGesture().onChanged { _ in followPlayback = false })
                    // Opening the panel mid-episode should land on the line being spoken, not the first line.
                    .onAppear { if let idx = player.currentCueIndex { proxy.scrollTo(idx, anchor: .center) } }
                    .onChange(of: player.currentCueIndex) { _, idx in
                        guard followPlayback, query.isEmpty, let idx else { return }
                        if reduceMotion { proxy.scrollTo(idx, anchor: .center) }
                        else { withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(idx, anchor: .center) } }
                    }
                }
            }
            .onChange(of: model.transcriptSearchRequested, initial: true) { _, requested in
                if requested { searchFocused = true; model.transcriptSearchRequested = false }
            }
        } else if player.episode?.transcripts.isEmpty == false {
            ProgressView("Loading transcript…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let ep = player.episode {
            CaptionsOffer(episode: ep)
        } else {
            ContentUnavailableView("No transcript", systemImage: "text.quote", description: Text("This episode doesn't publish a transcript."))
        }
    }
}

/// Above captions made on this device: says so, and while live captions run, offers to keep or stop them.
private struct GeneratedCaptionsBar: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        let live = model.captions.liveEpisodeKey == player.episode?.key && model.captions.isLive
        HStack(spacing: 10) {
            Label(live ? "Live captions" : "Generated on this device", systemImage: live ? "captions.bubble" : "iphone")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            if live {
                Button("Keep") { model.captions.stopLive(keep: true) }
                    .font(.caption.weight(.semibold))
                    .accessibilityHint("Saves these captions for this episode")
                Button("Stop") { model.captions.stopLive(keep: false) }
                    .font(.caption)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .contain)
    }
}

/// No publisher transcript: offers captions made on this device, or says the language has no speech model.
private struct CaptionsOffer: View {
    let episode: Episode
    @Environment(AppModel.self) private var model
    @State private var availability: CaptionService.Availability = .checking

    var body: some View {
        let captions = model.captions
        let downloaded = episode.downloadState == .downloaded
        ContentUnavailableView {
            Label("No transcript", systemImage: "text.quote")
        } description: {
            switch availability {
            case .checking:
                Text("This episode doesn't publish a transcript.")
            case .available:
                Text(downloaded
                     ? "This episode doesn't publish a transcript. Akroasi can create captions on this device; the audio never leaves it."
                     : "This episode doesn't publish a transcript. Akroasi can show live captions as it plays, made on this device; the audio never leaves it.")
            case let .unsupported(language):
                Text("This episode doesn't publish a transcript, and captions in \(language) aren't available on this device.")
            }
        } actions: {
            if availability == .available {
                if downloaded {
                    switch captions.jobs[episode.key] {
                    case .queued?:
                        ProgressView("Waiting to create captions…")
                    case let .running(fraction)?:
                        ProgressView(value: fraction) { Text("Creating captions…") }.frame(maxWidth: 260)
                    case .failed?:
                        Button("Try again") { captions.createCaptions(for: episode) }.prominentButton()
                        Text("Couldn't create captions.").font(.caption).foregroundStyle(.secondary)
                    case nil:
                        Button("Create captions") { captions.createCaptions(for: episode) }.prominentButton()
                    }
                } else if captions.liveStarting {
                    ProgressView("Starting live captions…")
                } else {
                    Button("Show live captions") { Task { await captions.startLive() } }.prominentButton()
                }
            }
        }
        // Re-checked when a language's model fails to install, so the offer turns into the "not available" message.
        .task(id: "\(episode.key)|\(captions.failedLanguages.count)") { availability = await captions.availability(for: episode) }
    }
}

struct PeoplePanel: View {
    let episode: Episode
    @Environment(\.theme) private var theme

    var body: some View {
        let people = episode.persons.isEmpty ? (episode.show?.persons ?? []) : episode.persons + (episode.show?.persons ?? []).filter { p in !episode.persons.contains(where: { $0.name == p.name }) }
        ScrollView {
            LazyVStack(spacing: theme.usesCards ? 8 : 0) {
                ForEach(people, id: \.self) { p in
                    RowContainer {
                        HStack(spacing: 12) {
                            ArtworkView(url: p.imageURL, title: p.name, size: 40, cornerRadius: 20)
                            VStack(alignment: .leading) {
                                Text(p.name).font(.body.weight(.semibold))
                                Text(p.localizedRole).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let href = p.href { Link(destination: href) { Image(systemName: "arrow.up.right.square") }.accessibilityLabel("Open profile") }
                        }
                    }
                }
                if let place = episode.locationName ?? episode.show?.locationName {
                    Label(place, systemImage: "mappin.and.ellipse").font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                }
                if people.isEmpty && episode.locationName == nil {
                    ContentUnavailableView("No credits", systemImage: "person.2", description: Text("The publisher hasn't listed hosts or guests."))
                }
            }
        }
    }
}

struct ValuePanel: View {
    let episode: Episode
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let funding = episode.funding + (episode.show?.funding ?? [])
                if let value = episode.value {
                    Text("Value 4 Value · \(value.type.capitalized) · splits set by the publisher")
                        .font(.caption).foregroundStyle(theme.secondaryText)
                    ForEach(Array(value.shares().enumerated()), id: \.offset) { _, share in
                        let percent = Text(share.fraction.formatted(.percent.precision(.fractionLength(0)))).font(.footnote.monospacedDigit())
                        Group {
                        if typeSize.isAccessibilitySize {
                            // Name on its own line so it is not cut to a few letters.
                            VStack(alignment: .leading, spacing: 4) {
                                Text(share.recipient.displayName).lineLimit(2)
                                HStack(spacing: 10) { ProgressView(value: share.fraction).tint(theme.accent); percent }
                            }
                        } else {
                            HStack(spacing: 10) {
                                Text(share.recipient.displayName).frame(width: 140, alignment: .leading).lineLimit(1)
                                ProgressView(value: share.fraction).tint(theme.accent)
                                percent.frame(minWidth: 40, alignment: .trailing)
                            }
                        }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    // Side by side when both fit on one line each; stacked otherwise (long in French and Greek).
                    ViewThatFits(in: .horizontal) {
                        HStack { valueButtons(value: value, funding: funding) }.fixedSize()
                        VStack(alignment: .leading, spacing: 10) { valueButtons(value: value, funding: funding) }
                    }
                    Text("Opens your own wallet app. This app never holds money or sees payments.")
                        .font(.caption).foregroundStyle(theme.secondaryText)
                }
                if !funding.isEmpty {
                    Text("Support the show").font(.headline).padding(.top, 8)
                    ForEach(funding, id: \.self) { f in
                        Link(destination: f.url) { Label(f.displayTitle, systemImage: "heart") }
                    }
                }
                if episode.value == nil && funding.isEmpty {
                    ContentUnavailableView("No support links", systemImage: "heart", description: Text("This show doesn't publish value or funding tags."))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func valueButtons(value: ValueBlock, funding: [FundingLink]) -> some View {
        BoostButton(value: value, funding: funding, showTitle: episode.show?.title ?? "", episodeTitle: episode.title, prominent: true)
        if let first = funding.first {
            Link(destination: first.url) { Text("Support the show").font(.subheadline.weight(.semibold)) }
                .glassButton()
        }
    }
}

enum Clipboard {
    static func copy(_ s: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = s
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #endif
    }
}

struct ClipEditor: View {
    let episode: Episode
    @State var start: Double
    @State private var length: Double = 30
    @State private var title = ""
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Clip title", text: $title)
                LabeledContent("Starts at", value: TimeParsing.format(start))
                Stepper("Start \(TimeParsing.format(start))", value: $start, in: 0...max(0, episode.duration), step: 5)
                Stepper("Length \(Int(length)) seconds", value: $length, in: 5...300, step: 5)
                Button("Preview") { model.play(episode, from: start, until: start + length) }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle("New clip")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.store.addClip(episode: episode, title: title.isEmpty ? episode.title : title, start: start, duration: length)
                        model.libraryVersion += 1
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Wraps its content in a vertical scroll view only when asked; otherwise lays it out as is.
private struct ScrollsWhen<Content: View>: View {
    let on: Bool
    @ViewBuilder var content: Content
    init(_ on: Bool, @ViewBuilder content: () -> Content) { self.on = on; self.content = content() }
    var body: some View {
        if on { ScrollView { content } } else { content }
    }
}
