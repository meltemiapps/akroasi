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
        Captions.language(feed: episode.show?.language, app: Bundle.main.preferredLocalizations.first)
    }

    /// The speech model locale for an episode's language, or nil where SpeechTranscriber has none.
    func supportedLocale(for episode: Episode) async -> Locale? {
        guard SpeechTranscriber.isAvailable, let tag = language(for: episode) else { return nil }
        if let cached = locales[tag] { return cached }
        let supported = await SpeechTranscriber.supportedLocales
        let ids = Dictionary(supported.map { ($0.identifier(.bcp47), $0) }, uniquingKeysWith: { a, _ in a })
        var locale = Captions.localeCandidates(for: tag, deviceRegion: Locale.current.region?.identifier).lazy.compactMap { ids[$0] }.first
        if locale == nil { locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: tag)) }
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
            try await ensureModel([transcriber], locale: locale)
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
              let locale = await supportedLocale(for: episode) else { return }
        liveStarting = true
        defer { liveStarting = false }
        let key = episode.key
        do {
            let transcriber = SpeechTranscriber(locale: locale, preset: .timeIndexedProgressiveTranscription)
            try await ensureModel([transcriber], locale: locale)
            guard player.episode?.key == key else { return }
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)
            let tap = PlayerAudioTap()
            try await tap.attach(to: item)
            let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
            liveEpisodeKey = key
            self.tap = tap
            liveAnalyzer = analyzer
            liveFinal = []
            liveVolatile = nil
            // Convert the player's audio to the analyser's format off the main thread. A jump in time (a seek)
            // ends this run; it restarts from the new position, keeping what was already captioned.
            let feed = Task.detached {
                var converter: AVAudioConverter?
                var expected: Double?
                for await chunk in tap.chunks {
                    let start = chunk.time.seconds
                    if let e = expected, abs(start - e) > 2 { break }
                    expected = start + Double(chunk.buffer.frameLength) / chunk.buffer.format.sampleRate
                    guard let out = Self.convert(chunk.buffer, to: format, using: &converter) else { continue }
                    continuation.yield(AnalyzerInput(buffer: out, bufferStartTime: chunk.time))
                }
                continuation.finish()
            }
            let results = Task { @MainActor [weak self] in
                do {
                    for try await r in transcriber.results { self?.liveResult(r, key: key) }
                } catch {}
                self?.liveRunEnded(key: key)
            }
            liveTasks = [feed, results]
            try await analyzer.start(inputSequence: inputs)
        } catch {
            stopLive(keep: false)
        }
    }

    private func liveResult(_ r: SpeechTranscriber.Result, key: String) {
        guard liveEpisodeKey == key else { return }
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
        guard liveEpisodeKey == key else { return }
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
        guard let key = liveEpisodeKey ?? (liveStarting ? player.episode?.key : nil) else { return }
        liveEpisodeKey = nil
        if keep, !liveFinal.isEmpty {
            try? player.generatedTranscripts.save(liveTranscript(), episodeKey: key)
            model.libraryVersion += 1
        } else {
            player.showGeneratedTranscript(nil, for: key)
        }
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
        if let live = liveEpisodeKey, live != key { stopLive(keep: false) }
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
#endif
