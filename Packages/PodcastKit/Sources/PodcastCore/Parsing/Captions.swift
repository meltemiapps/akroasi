import Foundation

/// Live captions: turning speech-recognition segments into transcript cues, choosing the language, and keeping
/// generated transcripts on this device. Pure Foundation; the recognition itself (Apple's SpeechAnalyzer) is in the app.
public enum Captions {
    /// A recognised stretch of speech: its time range in the episode and its text.
    public struct Segment: Sendable, Equatable {
        public var start: TimeInterval
        public var end: TimeInterval
        public var text: String
        public init(start: TimeInterval, end: TimeInterval, text: String) { self.start = start; self.end = end; self.text = text }
    }

    /// Lines longer than this (seconds) are split at the next segment boundary.
    public static let maxCueLength: TimeInterval = 12
    /// A gap this long (seconds) starts a new line.
    public static let pauseBreak: TimeInterval = 1.5

    /// Joins segments into readable lines: a new line after a sentence ends, after a pause, or once a line has run
    /// `maxCueLength`. Segments are sorted by start; empty ones are dropped.
    public static func cues(from segments: [Segment]) -> [TranscriptCue] {
        var cues: [TranscriptCue] = []
        var current: TranscriptCue?
        for seg in segments.sorted(by: { $0.start < $1.start }) {
            let text = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if var c = current {
                let endsSentence = c.text.last.map { ".!?…;。؟".contains($0) } ?? false
                if endsSentence || seg.start - c.end >= pauseBreak || seg.end - c.start > maxCueLength {
                    cues.append(c)
                    current = TranscriptCue(start: seg.start, end: seg.end, text: text)
                } else {
                    c.text += " " + text
                    c.end = max(c.end, seg.end)
                    current = c
                }
            } else {
                current = TranscriptCue(start: seg.start, end: seg.end, text: text)
            }
        }
        if let current { cues.append(current) }
        return cues
    }

    /// The language to caption in: the feed's `<language>` (such as "en-us" or "el"), else the app's language.
    /// Returns a BCP 47 identifier ("en-US", "el"), or nil when neither is usable.
    public static func language(feed: String?, app: String?) -> String? {
        for raw in [feed, app] {
            guard let raw, let normalised = normalise(raw) else { continue }
            return normalised
        }
        return nil
    }

    /// Speech-model locales to try, best first. A bare language ("es") would otherwise map to whichever region the
    /// system lists first (Chile, Switzerland…): try the device's region, then the language's home region ("es-ES").
    public static func localeCandidates(for tag: String, deviceRegion: String?) -> [String] {
        let parts = tag.split(separator: "-")
        guard parts.count == 1, let lang = parts.first else { return [tag] }
        var out = [tag]
        if let r = deviceRegion, r.count == 2 { out.append("\(lang)-\(r.uppercased())") }
        let home = ["el": "GR", "en": "US", "da": "DK", "sv": "SE", "ja": "JP", "ko": "KR", "zh": "CN", "cs": "CZ", "he": "IL", "uk": "UA", "vi": "VN", "hi": "IN", "ar": "SA"][String(lang)] ?? lang.uppercased()
        out.append("\(lang)-\(home)")
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    /// "en-us" → "en-US", "EL" → "el", "pt_BR" → "pt-BR"; nil for an empty or malformed tag.
    public static func normalise(_ tag: String) -> String? {
        let parts = tag.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-").split(separator: "-")
        guard let lang = parts.first, (2...3).contains(lang.count), lang.allSatisfy(\.isLetter) else { return nil }
        var out = lang.lowercased()
        if parts.count > 1 {
            let region = parts[1]
            out += "-" + (region.count == 2 ? region.uppercased() : String(region))
        }
        return out
    }
}

/// Generated transcripts, one JSON file per episode, in a directory on this device (Application Support). They are
/// not in the synced library: they can be large, and they belong to the device that made them.
public struct GeneratedTranscriptStore: Sendable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    /// Application Support/Captions.
    public static func standard() -> GeneratedTranscriptStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return GeneratedTranscriptStore(directory: base.appendingPathComponent("Captions", isDirectory: true))
    }

    public func url(forEpisodeKey key: String) -> URL {
        // FNV-1a of the episode key: stable, filesystem-safe.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 { hash ^= UInt64(byte); hash = hash &* 0x0000_0100_0000_01b3 }
        return directory.appendingPathComponent("captions-" + String(hash, radix: 16) + ".json")
    }

    public func transcript(forEpisodeKey key: String) -> Transcript? {
        (try? Data(contentsOf: url(forEpisodeKey: key))).flatMap { try? JSONDecoder().decode(Transcript.self, from: $0) }
    }

    public func has(episodeKey key: String) -> Bool { FileManager.default.fileExists(atPath: url(forEpisodeKey: key).path) }

    public func save(_ transcript: Transcript, episodeKey key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var t = transcript
        t.isGenerated = true
        try JSONEncoder().encode(t).write(to: url(forEpisodeKey: key), options: .atomic)
    }

    public func remove(episodeKey key: String) { try? FileManager.default.removeItem(at: url(forEpisodeKey: key)) }
}
