import Foundation

public enum TranscriptFormat: Sendable, Equatable {
    case srt, vtt, json, html, plain

    public init?(mimeType: String) {
        switch mimeType.lowercased().split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) {
        case "application/srt", "application/x-subrip", "text/srt": self = .srt
        case "text/vtt": self = .vtt
        case "application/json": self = .json
        case "text/html": self = .html
        case "text/plain": self = .plain
        default: return nil
        }
    }
}

/// One timed line of a transcript.
public struct TranscriptCue: Sendable, Equatable, Codable, Hashable, Identifiable {
    public var id: String { "\(start)-\(end)-\(text.hashValue)" }
    public var start: TimeInterval
    public var end: TimeInterval
    public var speaker: String?
    public var text: String
    public init(start: TimeInterval, end: TimeInterval, speaker: String? = nil, text: String) {
        self.start = start; self.end = end; self.speaker = speaker; self.text = text
    }
}

public struct Transcript: Sendable, Equatable, Codable {
    public var cues: [TranscriptCue]
    /// True when the source had timing (SRT, VTT, JSON). HTML and plain text are shown unsynced.
    public var isTimed: Bool
    /// Made on this device by speech recognition (live captions), not published with the episode.
    public var isGenerated: Bool
    public init(cues: [TranscriptCue], isTimed: Bool, isGenerated: Bool = false) {
        self.cues = cues; self.isTimed = isTimed; self.isGenerated = isGenerated
    }

    enum CodingKeys: String, CodingKey { case cues, isTimed, isGenerated }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cues = try c.decode([TranscriptCue].self, forKey: .cues)
        isTimed = try c.decodeIfPresent(Bool.self, forKey: .isTimed) ?? true
        isGenerated = try c.decodeIfPresent(Bool.self, forKey: .isGenerated) ?? false
    }

    /// Index of the cue to highlight at `time`: the latest cue that has started. O(log n).
    public func cueIndex(at time: TimeInterval) -> Int? {
        guard isTimed, let first = cues.first, time >= first.start else { return nil }
        var lo = 0, hi = cues.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if cues[mid].start <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Case- and diacritic-insensitive search. Returns matching cue indices.
    public func search(_ query: String) -> [Int] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return cues.indices.filter {
            cues[$0].text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

public enum TranscriptParser {
    public static func parse(data: Data, format: TranscriptFormat) throws -> Transcript {
        let string = String(decoding: data, as: UTF8.self)
        switch format {
        case .srt: return Transcript(cues: parseSRT(string), isTimed: true)
        case .vtt: return Transcript(cues: parseVTT(string), isTimed: true)
        case .json: return Transcript(cues: try parseJSON(data), isTimed: true)
        case .html: return Transcript(cues: parseHTML(string), isTimed: false)
        case .plain:
            let lines = string.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return Transcript(cues: lines.map { TranscriptCue(start: 0, end: 0, text: $0) }, isTimed: false)
        }
    }

    // MARK: SRT

    static func parseSRT(_ s: String) -> [TranscriptCue] {
        blocks(s).compactMap { lines -> TranscriptCue? in
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }),
                  let (start, end) = timing(lines[timingIndex]) else { return nil }
            let body = lines[(timingIndex + 1)...].joined(separator: " ")
            return cue(start: start, end: end, body: body)
        }
    }

    // MARK: WebVTT

    static func parseVTT(_ s: String) -> [TranscriptCue] {
        blocks(s).compactMap { lines -> TranscriptCue? in
            guard let first = lines.first, !first.hasPrefix("WEBVTT"), !first.hasPrefix("NOTE"),
                  !first.hasPrefix("STYLE"), !first.hasPrefix("REGION"),
                  let timingIndex = lines.firstIndex(where: { $0.contains("-->") }),
                  let (start, end) = timing(lines[timingIndex]) else { return nil }
            var body = lines[(timingIndex + 1)...].joined(separator: " ")
            var speaker: String?
            // <v Speaker Name>text</v>
            if let r = body.range(of: #"<v(?:\.[^ >]+)? ([^>]+)>"#, options: .regularExpression) {
                let tag = String(body[r])
                speaker = tag.replacingOccurrences(of: #"^<v(?:\.[^ >]+)? "#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: ">", with: "")
                body.removeSubrange(r)
            }
            var c = cue(start: start, end: end, body: body)
            if let speaker, c?.speaker == nil { c?.speaker = speaker.trimmingCharacters(in: .whitespaces) }
            return c
        }
    }

    // MARK: JSON (Podcasting 2.0 transcript JSON)

    private struct JSONFile: Decodable {
        struct Segment: Decodable {
            var speaker: String?
            var startTime: Double
            var endTime: Double
            var body: String
        }
        var segments: [Segment]
    }

    static func parseJSON(_ data: Data) throws -> [TranscriptCue] {
        let file = try JSONDecoder().decode(JSONFile.self, from: data)
        // Many JSON transcripts are word-level. Merge consecutive segments from the same speaker into sentences.
        var cues: [TranscriptCue] = []
        for seg in file.segments.sorted(by: { $0.startTime < $1.startTime }) {
            let text = seg.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if var last = cues.last, last.speaker == seg.speaker,
               !(last.text.hasSuffix(".") || last.text.hasSuffix("?") || last.text.hasSuffix("!")),
               seg.startTime - last.end < 1.5, last.text.count < 240 {
                last.text += (text.first.map { ",.;:!?".contains($0) } ?? false) ? text : " " + text
                last.end = seg.endTime
                cues[cues.count - 1] = last
            } else {
                cues.append(TranscriptCue(start: seg.startTime, end: seg.endTime, speaker: seg.speaker, text: text))
            }
        }
        return cues
    }

    // MARK: HTML (untimed)

    static func parseHTML(_ s: String) -> [TranscriptCue] {
        let paragraphs = s.replacingOccurrences(of: #"(?i)<\s*(br|/p|/div|/li|/h\d)\s*/?>"#, with: "\n", options: .regularExpression)
        // Split before stripping: stripTags collapses all whitespace, newlines included.
        return paragraphs.components(separatedBy: "\n")
            .map { stripTags($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { TranscriptCue(start: 0, end: 0, text: $0) }
    }

    /// Show notes as plain text with paragraph breaks kept. In HTML, raw newlines are just whitespace and
    /// breaks come from <p>, <br>, <li> etc.; in plain-text notes the newlines are the breaks.
    public static func plainTextParagraphs(_ s: String) -> String {
        let isHTML = s.range(of: #"<[a-zA-Z/][^>]*>"#, options: .regularExpression) != nil
        let source = isHTML ? s.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression) : s
        return parseHTML(source).map(\.text).joined(separator: "\n\n")
    }

    // MARK: Helpers

    private static func blocks(_ s: String) -> [[String]] {
        let normalised = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        return normalised.components(separatedBy: "\n\n").map {
            $0.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }.filter { !$0.isEmpty }
    }

    private static func timing(_ line: String) -> (TimeInterval, TimeInterval)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return nil }
        let startRaw = parts[0].trimmingCharacters(in: .whitespaces)
        // VTT cue settings may follow the end time: "00:01.000 --> 00:04.000 align:start"
        let endRaw = parts[1].trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        guard let a = TimeParsing.cueTimestamp(startRaw), let b = TimeParsing.cueTimestamp(endRaw) else { return nil }
        return (a, b)
    }

    private static func cue(start: TimeInterval, end: TimeInterval, body: String) -> TranscriptCue? {
        var text = stripTags(body).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        var speaker: String?
        // "Speaker: text" convention used by many SRT files.
        if let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) <= 32 {
            let candidate = text[..<colon].trimmingCharacters(in: .whitespaces)
            if !candidate.isEmpty, candidate.split(separator: " ").count <= 4, candidate.first?.isUppercase == true,
               !candidate.contains(where: { $0.isNumber }) {
                speaker = candidate
                text = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return TranscriptCue(start: start, end: end, speaker: speaker, text: text)
    }

    public static func stripTags(_ s: String) -> String {
        var out = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        out = HTMLEntities.decode(out).replacingOccurrences(of: "\u{00A0}", with: " ")
        return out.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }
}
