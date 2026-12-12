#if os(iOS) || os(macOS)
import Foundation
import AVFoundation
import Speech
import Observation
import PodcastCore
import PodcastStore
import PodcastPlayback
#if os(iOS)
import UIKit
#endif

/// Captions for episodes whose publisher has no transcript, made on this device with Apple's SpeechAnalyzer.
/// Audio never leaves the device. The only network use is the system downloading the speech model for a language
/// from Apple the first time it is needed (a row on the privacy screen).
///
/// - Downloaded episodes: "Create captions" transcribes the file (and, when the listener turns it on, new
///   downloads are captioned automatically, one at a time). The result is saved on this device as a generated
///   transcript, so synced highlighting and tap-to-seek work as with a publisher's.
/// - Streaming: live captions from the player's audio while it plays, shown in the transcript panel and discarded
///   when the episode changes, unless the listener keeps them.
@MainActor
@Observable
final class CaptionService {
    enum Availability: Equatable {
        case checking
        case available
        /// The language (a display name) has no on-device speech model.
        case unsupported(String)
    }

    enum Job: Equatable {
        case queued
        case running(Double)
        case failed
    }

    /// File transcriptions by episode key.
    private(set) var jobs: [String: Job] = [:]
    /// The episode with live captions running, if any.
    private(set) var liveEpisodeKey: String?
    /// Languages (BCP 47 tags) whose speech model could not be installed on this device this session: the offer
    /// is withdrawn and the panel says captions in that language aren't available.
    private(set) var failedLanguages: Set<String> = []
    private(set) var liveStarting = false

    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var player: PlaybackEngine { model.player }
    @ObservationIgnored private var locales: [String: Locale?] = [:]
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var running: Task<Void, Never>?
    // Live
    @ObservationIgnored private var tap: PlayerAudioTap?
    @ObservationIgnored private var liveTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var liveAnalyzer: SpeechAnalyzer?
    @ObservationIgnored private var liveFinal: [Captions.Segment] = []
    @ObservationIgnored private var liveVolatile: Captions.Segment?
    @ObservationIgnored private var liveRestarts: [Date] = []

    init(model: AppModel) {
        self.model = model
    }

    // MARK: Language

    /// The language name for messages ("Greek").
    func languageName(for episode: Episode) -> String {
        let tag = language(for: episode) ?? "en"
        return Locale.current.localizedString(forIdentifier: tag) ?? tag
    }

    private func language(for episode: Episode) -> String? {
        // Titles first: they are short and nearly always in the show's language. Descriptions add letters when a
        // title is brief, but can carry English boilerplate, so only their start is used.
        let text = [episode.show?.title ?? "", episode.title, String(episode.summary.prefix(300))].joined(separator: " ")
        return Captions.language(feed: episode.show?.language, app: Bundle.main.preferredLocalizations.first, text: text)
    }

    /// The speech model locale for an episode's language, or nil where SpeechTranscriber has none.
    func supportedLocale(for episode: Episode) async -> Locale? {
        guard SpeechTranscriber.isAvailable, let tag = language(for: episode), !failedLanguages.contains(tag) else { return nil }
        if let cached = locales[tag] { return cached }
        let supported = await SpeechTranscriber.supportedLocales
        let ids = Dictionary(supported.map { ($0.identifier(.bcp47), $0) }, uniquingKeysWith: { a, _ in a })
        var locale = Captions.localeCandidates(for: tag, deviceRegion: Locale.current.region?.identifier).lazy.compactMap { ids[$0] }.first
        if locale == nil { locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: tag)) }
        // Listed is not the same as installable: ask the asset inventory too, so the offer only appears where the
        // model is installed or can be downloaded.
        if let l = locale, await AssetInventory.status(forModules: [SpeechTranscriber(locale: l, preset: .transcription)]) == .unsupported {
            locale = nil
        }
        locales[tag] = locale
        return locale
    }

    func availability(for episode: Episode) async -> Availability {
        await supportedLocale(for: episode) == nil ? .unsupported(languageName(for: episode)) : .available
    }

    /// Downloads the speech model from Apple through the system, the first time a language is used.
    private func ensureModel(_ modules: [any SpeechModule], locale: Locale) async throws {
        _ = try? await AssetInventory.reserve(locale: locale)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
    }

    // MARK: Downloaded episodes

    func hasCaptions(_ episode: Episode) -> Bool { player.generatedTranscripts.has(episodeKey: episode.key) }

    /// Queues a downloaded episode for captioning (no-op if it is queued, running or already captioned).
    func createCaptions(for episode: Episode) {
        let key = episode.key
        guard jobs[key] == nil || jobs[key] == .failed, !hasCaptions(episode), episode.transcripts.isEmpty else { return }
        jobs[key] = .queued
        queue.append(key)
        runNext()
    }

    /// For the "automatically" setting: called when a download finishes.
    func downloadFinished(_ episode: Episode) {
        guard UserDefaults.standard.bool(forKey: SettingsKey.autoCaptions), episode.transcripts.isEmpty else { return }
        Task {
            guard await supportedLocale(for: episode) != nil else { return }
            createCaptions(for: episode)
        }
    }

    private func runNext() {
        guard running == nil, !queue.isEmpty else { return }
        let key = queue.removeFirst()
        running = Task {
            await transcribeFile(key)
            running = nil
            runNext()
        }
    }

    private func transcribeFile(_ key: String) async {
        guard let episode = model.store.episode(key: key), let url = model.downloads.localURL(for: episode),
              let locale = await supportedLocale(for: episode) else { jobs[key] = .failed; return }
        jobs[key] = .running(0)
        #if os(iOS)
        // Finish even if the listener leaves the app; iOS gives a short grace period.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Captions")
        defer { UIApplication.shared.endBackgroundTask(background) }
        #endif
        do {
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
            do { try await ensureModel([transcriber], locale: locale) } catch { markFailed(episode); throw error }
            let file = try AVAudioFile(forReading: url)
            let duration = max(1, Double(file.length) / file.processingFormat.sampleRate)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let collect = Task { @MainActor [weak self] () throws -> [Captions.Segment] in
                var segments: [Captions.Segment] = []
                for try await r in transcriber.results {
                    segments.append(.init(start: r.range.start.seconds, end: r.range.end.seconds, text: String(r.text.characters)))
                    self?.jobs[key] = .running(min(0.99, r.range.end.seconds / duration))
                }
                return segments
            }
            if let end = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            let transcript = Transcript(cues: Captions.cues(from: try await collect.value), isTimed: true, isGenerated: true)
            try player.generatedTranscripts.save(transcript, episodeKey: key)
            player.showGeneratedTranscript(transcript, for: key)
            jobs[key] = nil
            model.libraryVersion += 1
        } catch {
            jobs[key] = .failed
        }
    }

    // MARK: Live captions

    var isLive: Bool { liveEpisodeKey != nil }

    /// Starts live captions for the episode playing.
    func startLive() async {
        guard !isLive, !liveStarting, let episode = player.episode, let item = player.currentItem,
              let locale = await supportedLocale(for: episode) else { debugLog("start skipped"); return }
        debugLog("start \(locale.identifier) for \(language(for: episode) ?? "-")")
        liveStarting = true
        defer { liveStarting = false }
        let key = episode.key
        do {
            let transcriber = SpeechTranscriber(locale: locale, preset: .timeIndexedProgressiveTranscription)
            try await ensureModel([transcriber], locale: locale)
            debugLog("model ready")
            guard player.episode?.key == key else { return }
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)
            let tap = PlayerAudioTap()
            try await tap.attach(to: item)
            debugLog("tap attached, analyser format \(String(describing: format))")
            let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
            liveEpisodeKey = key
            self.tap = tap
            liveAnalyzer = analyzer
            liveFinal = []
            liveVolatile = nil
            // A seek ends this run (closing the tap ends the stream); it restarts from the new position, keeping
            // what was already captioned.
            player.onSeek = { [weak self] to in
                guard let self, self.liveEpisodeKey == key else { return }
                self.debugLog("seek to \(to): restarting")
                self.liveRestarts = []
                self.tap?.detach()
            }
            let startPosition = player.position
            // Convert the player's audio to the analyser's format off the main thread, and stamp each buffer with
            // its place in the episode. The tap's own time stamp is used only when it is a valid, finite time: on
            // a streamed item it often is not, and SpeechAnalyzer traps on an invalid time (the 1.1 TestFlight
            // crash). Otherwise the time is counted from where captions started, buffer by buffer.
            let feed = Task.detached {
                var converter: AVAudioConverter?
                var expected: Double?        // where the next tap buffer should start, to spot a jump (a seek)
                var origin: Double?          // the episode time of the first sample fed to the analyser
                var outFrames: Int64 = 0     // samples fed to the analyser so far, at its sample rate
                var fed = 0
                for await chunk in tap.chunks {
                    let length = Double(chunk.buffer.frameLength) / chunk.buffer.format.sampleRate
                    guard length.isFinite, length > 0 else { continue }
                    if let t = Self.validSeconds(chunk.time) {
                        if let e = expected, abs(t - e) > 2 { captionsDebugLog("feed: time jump \(e) -> \(t)"); break }
                        if origin == nil { origin = t }
                        expected = t + length
                    } else {
                        expected = (expected ?? startPosition) + length
                    }
                    if origin == nil { origin = startPosition }
                    guard let out = Self.convert(chunk.buffer, to: format, using: &converter), let origin else { continue }
                    // Stamp by the samples actually fed, not by the tap buffer's time: resampling changes each
                    // buffer's length slightly, and SpeechAnalyzer rejects a buffer that overlaps the one before
                    // ("Audio input timestamp overlaps or precedes prior audio input"), which ended every run.
                    // In whole samples at the analyser's rate, so each buffer starts exactly where the last one ended:
                    // a time rounded to microseconds can land a hair before the previous buffer's end, which the
                    // analyser also rejects as an overlap.
                    let rate = out.format.sampleRate
                    guard rate > 0, rate <= Double(Int32.max), origin.isFinite else { continue }
                    let originSamples = Int64((origin * rate).rounded())
                    let stamp = CMTime(value: originSamples + outFrames, timescale: CMTimeScale(rate))
                    guard stamp.isValid, stamp.isNumeric else { continue }
                    outFrames += Int64(out.frameLength)
                    continuation.yield(AnalyzerInput(buffer: out, bufferStartTime: stamp))
                    fed += 1
                    #if DEBUG
                    if fed == 1 || fed % 200 == 0 { captionsDebugLog("fed \(fed) at \(stamp.seconds) tap time valid: \(Self.validSeconds(chunk.time) != nil)") }
                    #endif
                }
                captionsDebugLog("feed ended after \(fed) buffers")
                continuation.finish()
                // An analyser started on an input sequence keeps waiting after the sequence ends; finishing it
                // ends the results, so the run ends and (after a seek) restarts from the new position.
                if !Task.isCancelled { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
            }
            let results = Task { @MainActor [weak self] in
                do {
                    for try await r in transcriber.results { self?.liveResult(r, key: key) }
                    self?.debugLog("results ended normally")
                } catch {
                    self?.debugLog("results error: \(error)")
                }
                self?.liveRunEnded(key: key)
            }
            liveTasks = [feed, results]
            try await analyzer.start(inputSequence: inputs)
        } catch {
            debugLog("start failed: \(error)")
            markFailed(episode)
            stopLive(keep: false)
        }
    }

    /// The model for this episode's language could not be set up: withdraw the offer for that language.
    private func markFailed(_ episode: Episode) {
        guard let tag = language(for: episode) else { return }
        locales[tag] = .some(nil)
        failedLanguages.insert(tag)
    }

    private func debugLog(_ message: @autoclosure () -> String) {
        captionsDebugLog(message())
    }

    private func liveResult(_ r: SpeechTranscriber.Result, key: String) {
        guard liveEpisodeKey == key else { return }
        debugLog("result \(r.isFinal ? "final" : "volatile") \(r.range.start.seconds): \(String(r.text.characters).prefix(60))")
        let seg = Captions.Segment(start: r.range.start.seconds, end: r.range.end.seconds, text: String(r.text.characters))
        if r.isFinal {
            // A segment replaces anything it overlaps (after a seek back, the same words come again).
            liveFinal.removeAll { $0.end > seg.start + 0.05 && $0.start < seg.end - 0.05 }
            liveFinal.append(seg)
            liveVolatile = nil
        } else {
            liveVolatile = seg
        }
        player.showGeneratedTranscript(liveTranscript(), for: key)
    }

    private func liveTranscript() -> Transcript {
        let segments = liveFinal + (liveVolatile.map { [$0] } ?? [])
        return Transcript(cues: Captions.cues(from: segments), isTimed: true, isGenerated: true)
    }

    /// A run ended (seek, or the stream closed): restart if the same episode is still playing.
    private func liveRunEnded(key: String) {
        debugLog("run ended")
        guard liveEpisodeKey == key else { return }
        // A seek ends a run on purpose. Runs ending over and over on their own mean something is wrong: stop,
        // keeping what was captioned, rather than restart in a loop.
        let now = Date()
        liveRestarts = liveRestarts.filter { now.timeIntervalSince($0) < 15 } + [now]
        if liveRestarts.count > 4 {
            debugLog("too many restarts: stopping")
            liveRestarts = []
            stopLive(keep: !liveFinal.isEmpty)
            return
        }
        tap?.detach()
        tap = nil
        liveEpisodeKey = nil
        let kept = liveFinal
        Task {
            guard player.episode?.key == key else { liveFinal = []; return }
            await startLive()
            if liveEpisodeKey == key { liveFinal = kept + liveFinal }
        }
    }

    /// Stops live captions. With `keep`, saves them as this episode's captions; otherwise they are discarded.
    func stopLive(keep: Bool) {
        debugLog("stopLive keep=\(keep)")
        guard let key = liveEpisodeKey ?? (liveStarting ? player.episode?.key : nil) else { return }
        liveEpisodeKey = nil
        if keep, !liveFinal.isEmpty {
            try? player.generatedTranscripts.save(liveTranscript(), episodeKey: key)
            model.libraryVersion += 1
        } else {
            player.showGeneratedTranscript(nil, for: key)
        }
        player.onSeek = nil
        liveTasks.forEach { $0.cancel() }
        liveTasks = []
        tap?.detach()
        tap = nil
        if let analyzer = liveAnalyzer { Task { await analyzer.cancelAndFinishNow() } }
        liveAnalyzer = nil
        liveFinal = []
        liveVolatile = nil
    }

    /// Called when the player moves to another episode: live captions of the old one are discarded.
    func episodeChanged(to key: String?) {
        debugLog("episodeChanged to \(key ?? "nil")")
        if let live = liveEpisodeKey, live != key { stopLive(keep: false) }
    }

    /// The time in seconds, or nil unless it is a valid, numeric, finite, non-negative time.
    nonisolated static func validSeconds(_ time: CMTime) -> Double? {
        guard time.isValid, time.isNumeric, !time.isIndefinite else { return nil }
        let s = time.seconds
        return s.isFinite && s >= 0 ? s : nil
    }

    nonisolated private static func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat?, using converter: inout AVAudioConverter?) -> AVAudioPCMBuffer? {
        guard let format, buffer.format != format else { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}

/// Debug builds only: prints and appends to captions-debug.log in the app's temporary folder.
func captionsDebugLog(_ message: String) {
    #if DEBUG
    let line = "\(Date().timeIntervalSince1970) [Captions] \(message)\n"
    print(line, terminator: "")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("captions-debug.log")
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
        try? Data(line.utf8).write(to: url)
    }
    #endif
}
#endif
