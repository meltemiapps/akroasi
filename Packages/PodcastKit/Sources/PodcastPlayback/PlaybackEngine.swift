import Foundation
import AVFoundation
import MediaPlayer
import Observation
import PodcastCore
import PodcastStore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Background audio playback with lock screen, Control Center, headphone and CarPlay-style remote controls.
@MainActor
@Observable
public final class PlaybackEngine {
    public enum SleepTimer: Equatable, Sendable {
        case off
        case minutes(Int, endsAt: Date)
        case endOfChapter
        case endOfEpisode

        public var label: String {
            switch self {
            case .off: String(localized: "Off", bundle: .module, comment: "Sleep timer state")
            case let .minutes(_, endsAt): TimeParsing.format(max(0, endsAt.timeIntervalSinceNow))
            case .endOfChapter: String(localized: "End of chapter", bundle: .module, comment: "Sleep timer: stop when the chapter ends")
            case .endOfEpisode: String(localized: "End of episode", bundle: .module, comment: "Sleep timer: stop when the episode ends")
            }
        }
    }

    // Observable state for the UI
    public private(set) var episode: Episode?
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    public private(set) var position: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var chapters: [Chapter] = []
    public private(set) var transcript: Transcript?
    public private(set) var sleepTimer: SleepTimer = .off
    public private(set) var lastError: String?
    public var rate: Float = 1 { didSet { applyRate() } }

    // Settings
    public var defaultRate: Float = 1
    public var skipBackSeconds: Double = 15 {
        didSet { MPRemoteCommandCenter.shared().skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBackSeconds)] }
    }
    public var skipForwardSeconds: Double = 30 {
        didSet { MPRemoteCommandCenter.shared().skipForwardCommand.preferredIntervals = [NSNumber(value: skipForwardSeconds)] }
    }
    public var autoPlayNext = true
    /// Called when the episode, play/pause state or speed changes (the app refreshes its widget snapshot).
    public var onStateChange: (() -> Void)?
    /// Called after every seek with the new position (live captions restart from there).
    public var onSeek: ((TimeInterval) -> Void)?

    public var currentChapterIndex: Int? { chapters.index(at: position) }
    public var currentChapter: Chapter? { currentChapterIndex.map { chapters[$0] } }
    public var currentCueIndex: Int? { transcript?.cueIndex(at: position) }
    public var remaining: TimeInterval { max(0, duration - position) }

    private let player = AVPlayer()
    /// The item playing, for live captions (which tap its audio).
    public var currentItem: AVPlayerItem? { player.currentItem }
    /// Captions made on this device, shown when the publisher has no transcript.
    public let generatedTranscripts = GeneratedTranscriptStore.standard()
    /// Whether the transcript showing came from the publisher (so captions are not offered).
    public var hasPublisherTranscript: Bool { transcript.map { !$0.isGenerated } ?? false }
    /// Silences output without changing anything else (used by UI tests so test runs make no sound).
    public var isMuted: Bool { get { player.isMuted } set { player.isMuted = newValue } }
    private let store: LibraryStore
    private let feeds: FeedService
    #if !os(tvOS)
    private let downloads: DownloadManager
    #endif
    private var timeObserver: Any?
    private var boundaryObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var stopAt: TimeInterval?
    private var lastSaved: TimeInterval = 0
    /// How often the resume point is saved while playing (also on pause, interruption and episode change).
    /// Apple TV saves less often: each save reaches the iCloud key-value manifest, which is rate-limited.
    #if os(tvOS)
    private let saveInterval: TimeInterval = 15
    #else
    private let saveInterval: TimeInterval = 5
    #endif
    private var sleepTask: Task<Void, Never>?
    private var artwork: MPMediaItemArtwork?

    #if os(tvOS)
    public init(store: LibraryStore, feeds: FeedService) {
        self.store = store
        self.feeds = feeds
        setUp()
    }
    #else
    public init(store: LibraryStore, feeds: FeedService, downloads: DownloadManager) {
        self.store = store
        self.feeds = feeds
        self.downloads = downloads
        setUp()
    }
    #endif

    private func setUp() {
        player.automaticallyWaitsToMinimizeStalling = true
        configureSession()
        configureRemoteCommands()
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
    }

    // MARK: Loading

    /// Plays an episode, resuming where the listener left off (or from `start` for clips and chapter links).
    public func play(_ episode: Episode, from start: TimeInterval? = nil, until end: TimeInterval? = nil) {
        if self.episode?.key != episode.key {
            saveProgress()
            load(episode)
        }
        stopAt = end
        let show = episode.show
        var target = start ?? (episode.isPlayed ? 0 : episode.position)
        if start == nil, let intro = show?.skipIntroSeconds, intro > 0, target < intro { target = intro }
        seek(to: target)
        resume()
    }

    /// Loads an episode paused at its saved position, so the player bar is back after a relaunch.
    public func restore(_ episode: Episode) {
        guard self.episode == nil else { return }
        load(episode)
        seek(to: episode.position)
    }

    private func load(_ episode: Episode) {
        self.episode = episode
        chapters = episode.chapters
        transcript = nil
        duration = episode.duration
        position = episode.position
        #if os(tvOS)
        let url = episode.enclosureURL // streamed: tvOS has no downloads
        #else
        let url = downloads.localURL(for: episode) ?? episode.enclosureURL
        #endif
        guard let url else { lastError = String(localized: "This episode has no audio file.", bundle: .module); return }
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: PrivacyHTTPClient.genericAgent])
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain // keeps voices natural at higher speeds
        player.replaceCurrentItem(with: item)

        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishEpisode() }
        }
        let showRate = Float(episode.show?.playbackSpeed ?? 0)
        rate = showRate > 0 ? showRate : defaultRate
        installOutroBoundary()
        updateNowPlaying()
        loadArtwork(episode.imageURL)
        onStateChange?()
        Task { await loadExtras(for: episode) }
    }

    /// Chapters and transcript are fetched only when an episode is opened, straight from the publisher.
    private func loadExtras(for episode: Episode) async {
        if episode.chapters.isEmpty, let url = episode.chaptersURL, let fetched = try? await feeds.fetchChapters(url) {
            episode.chaptersCache = JSONBox.encode(fetched)
            if self.episode?.key == episode.key { chapters = fetched; updateNowPlaying(); onStateChange?() }
        }
        let links = episode.transcripts
        if !links.isEmpty, let t = try? await feeds.fetchTranscript(from: links, preferredLanguage: Locale.current.language.languageCode?.identifier) {
            if self.episode?.key == episode.key { transcript = t }
        } else if self.episode?.key == episode.key, transcript == nil, let saved = generatedTranscripts.transcript(forEpisodeKey: episode.key) {
            transcript = saved
        }
    }

    /// Shows captions made on this device (live, or saved) for the episode playing. Never replaces a publisher
    /// transcript; nil clears live captions.
    public func showGeneratedTranscript(_ t: Transcript?, for episodeKey: String) {
        guard episode?.key == episodeKey, !hasPublisherTranscript else { return }
        transcript = t
    }

    // MARK: Transport

    public func resume() {
        guard player.currentItem != nil else { return }
        activateSession()
        player.playImmediately(atRate: rate)
        isPlaying = true
        updateNowPlaying()
        onStateChange?()
    }

    public func pause() {
        player.pause()
        isPlaying = false
        saveProgress()
        updateNowPlaying()
        onStateChange?()
    }

    public func togglePlayPause() { isPlaying ? pause() : resume() }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, duration > 0 ? min(seconds, duration - 0.5) : seconds)
        position = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
        onStateChange?() // the widgets and Watch show the new position (debounced by the listener)
        onSeek?(clamped)
    }

    public func skipBack() { seek(to: position - skipBackSeconds) }
    public func skipForward() { seek(to: position + skipForwardSeconds) }

    public func nextChapter() {
        let toc = chapters.tableOfContents
        if let next = toc.first(where: { $0.start > position + 1 }) { seek(to: next.start) } else { skipForward() }
    }

    public func previousChapter() {
        let toc = chapters.tableOfContents
        // Within 3 s of a chapter start, go to the one before; otherwise restart the current one.
        if let current = toc.last(where: { $0.start <= position }) {
            if position - current.start > 3 { seek(to: current.start) }
            else if let prev = toc.last(where: { $0.start < current.start }) { seek(to: prev.start) }
            else { seek(to: 0) }
        } else { skipBack() }
    }

    public func cycleRate() {
        let steps: [Float] = [1, 1.2, 1.5, 1.75, 2, 0.8]
        rate = steps[((steps.firstIndex(of: rate) ?? -1) + 1) % steps.count]
    }

    /// Saves the current speed as this show's default.
    public func rememberRateForShow() {
        episode?.show?.playbackSpeed = Double(rate)
    }

    private func applyRate() {
        if isPlaying { player.rate = rate }
        updateNowPlaying()
        onStateChange?()
    }

    // MARK: Sleep timer

    public func setSleepTimer(_ timer: SleepTimer) {
        sleepTask?.cancel()
        sleepTimer = timer
        if case let .minutes(_, endsAt) = timer {
            sleepTask = Task { [weak self] in
                while !Task.isCancelled, Date() < endsAt { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                self?.fadeOutAndPause()
            }
        }
    }

    public func sleep(minutes: Int) {
        setSleepTimer(.minutes(minutes, endsAt: Date().addingTimeInterval(TimeInterval(minutes * 60))))
    }

    private func fadeOutAndPause() {
        let original = player.volume
        Task { [weak self] in
            for step in stride(from: 1.0, through: 0.0, by: -0.1) {
                self?.player.volume = original * Float(step)
                try? await Task.sleep(for: .milliseconds(300))
            }
            self?.pause()
            self?.player.volume = original
            self?.sleepTimer = .off
        }
    }

    // MARK: Ticks and progress

    private var lastChapterIndex: Int?

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        position = seconds
        if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 {
            if abs(d - duration) > 1 { duration = d; episode?.duration = d }
        }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if let stopAt, seconds >= stopAt { self.stopAt = nil; pause() }

        let chapterIndex = currentChapterIndex
        if chapterIndex != lastChapterIndex {
            if sleepTimer == .endOfChapter, lastChapterIndex != nil { fadeOutAndPause() }
            lastChapterIndex = chapterIndex
            updateNowPlaying()
        }
        if abs(seconds - lastSaved) >= saveInterval { saveProgress() }
    }

    /// Writes the current position to the store and saves it to disk, so a pause or a quit right after is never lost.
    public func saveProgress() {
        guard let episode else { return }
        store.savePosition(episode, position)
        lastSaved = position
        store.commit()
    }

    private func installOutroBoundary() {
        if let boundaryObserver { player.removeTimeObserver(boundaryObserver) }
        boundaryObserver = nil
        guard let outro = episode?.show?.skipOutroSeconds, outro > 0, duration > outro + 60 else { return }
        let t = NSValue(time: CMTime(seconds: duration - outro, preferredTimescale: 600))
        boundaryObserver = player.addBoundaryTimeObserver(forTimes: [t], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.finishEpisode() }
        }
    }

    private func finishEpisode() {
        guard let finished = episode else { return }
        store.setPlayed(finished, true)
        if sleepTimer == .endOfEpisode { pause(); sleepTimer = .off; return }
        if autoPlayNext, let next = store.queue().first(where: { $0.key != finished.key }) {
            play(next)
        } else {
            pause()
        }
    }

    // MARK: Audio session

    private func configureSession() {
        #if os(iOS) || os(tvOS)
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                guard let self, let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                if type == .began { self.isPlaying = false; self.saveProgress() }
                else if AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) { self.resume() }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                // Headphones unplugged: pause, as the system expects for spoken audio.
                if reasonRaw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
            }
        }
        #endif
    }

    /// Activation can block while the system sets up the route, so it never runs on the main thread.
    private func activateSession() {
        #if os(tvOS)
        DispatchQueue.global(qos: .userInitiated).async { try? AVAudioSession.sharedInstance().setActive(true) }
        #elseif os(iOS)
        if #available(iOS 27.0, *) {
            AVAudioSession.sharedInstance().activate(options: []) { _, _ in }
        } else {
            DispatchQueue.global(qos: .userInitiated).async { try? AVAudioSession.sharedInstance().setActive(true) }
        }
        #endif
    }

    // MARK: Remote commands and Now Playing

    private func configureRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.togglePlayPause() }; return .success }
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBackSeconds)]
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: skipForwardSeconds)]
        c.skipBackwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skipBack() }; return .success }
        c.skipForwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skipForward() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.nextChapter() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.previousChapter() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(to: e.positionTime) }
            return .success
        }
        c.changePlaybackRateCommand.supportedPlaybackRates = [0.8, 1, 1.2, 1.5, 1.75, 2].map { NSNumber(value: $0) }
        c.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.rate = e.playbackRate }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let episode else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: episode.title,
            MPMediaItemPropertyArtist: currentChapter.map { "\(episode.show?.title ?? "") · \($0.title)" } ?? (episode.show?.title ?? ""),
            MPMediaItemPropertyAlbumTitle: episode.show?.title ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let i = currentChapterIndex {
            info[MPNowPlayingInfoPropertyChapterNumber] = i
            info[MPNowPlayingInfoPropertyChapterCount] = chapters.count
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
    }

    private func loadArtwork(_ url: URL?) {
        artwork = nil
        guard let url else { return }
        let http = feeds.http
        Task { [weak self] in
            guard let data = try? await http.data(from: url) else { return }
            #if canImport(UIKit)
            guard let image = UIImage(data: data) else { return }
            #else
            guard let image = NSImage(data: data) else { return }
            #endif
            let art = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            await MainActor.run {
                self?.artwork = art
                self?.updateNowPlaying()
            }
        }
    }
}
