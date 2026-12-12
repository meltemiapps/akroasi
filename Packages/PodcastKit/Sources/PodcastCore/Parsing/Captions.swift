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
    ///
    /// `text` (show and episode titles, descriptions) corrects a feed that declares the wrong language: many Greek
    /// shows publish `<language>en</language>`. When most of the letters in the text are in a script that belongs to
    /// one language (Greek, Hebrew, Korean, Japanese kana, Thai…) and the declared language does not use that script,
    /// the script's language wins.
    public static func language(feed: String?, app: String?, text: String? = nil) -> String? {
        let declared = [feed, app].lazy.compactMap { $0.flatMap(normalise) }.first
        if let text, let fromScript = scriptLanguage(of: text) {
            let declaredBase = declared.map { String($0.split(separator: "-")[0]) }
            if declaredBase != fromScript { return fromScript }
        }
        return declared
    }

    /// The language whose script makes up most of the letters in `text`, for scripts used by one language only.
    /// Nil for Latin, Cyrillic or Arabic script (shared by many languages), mixed text, or too few letters.
    public static func scriptLanguage(of text: String) -> String? {
        var counts: [String: Int] = [:]
        var letters = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            let v = scalar.value
            let lang: String?
            switch v {
            case 0x0370...0x03FF, 0x1F00...0x1FFF: lang = "el"   // Greek and extended Greek
            case 0x0590...0x05FF: lang = "he"                    // Hebrew
            case 0x0E00...0x0E7F: lang = "th"                    // Thai
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: lang = "ko" // Hangul
            case 0x3040...0x30FF: lang = "ja"                    // Hiragana and katakana
            case 0x0530...0x058F: lang = "hy"                    // Armenian
            case 0x10A0...0x10FF: lang = "ka"                    // Georgian
            default: lang = nil
            }
            if let lang { counts[lang, default: 0] += 1 }
        }
        guard letters >= 8, let (lang, n) = counts.max(by: { $0.value < $1.value }), Double(n) / Double(letters) >= 0.6 else {
            return nil
        }
        return lang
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
