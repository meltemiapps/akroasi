import Foundation
import Testing
@testable import PodcastCore

@Suite("Live captions")
struct CaptionsTests {
    @Test func segmentsJoinIntoLinesAtSentencesPausesAndLength() {
        let segs: [Captions.Segment] = [
            .init(start: 0, end: 1, text: "Welcome back"),
            .init(start: 1, end: 2, text: "to the show."),
            .init(start: 2.2, end: 3, text: "Today"),
            .init(start: 3, end: 4, text: "we talk boats"),
            .init(start: 7, end: 8, text: "after a pause"),
            .init(start: 8, end: 9, text: " "),
        ] + (0..<8).map { Captions.Segment(start: 9 + Double($0) * 2, end: 11 + Double($0) * 2, text: "word\($0)") }
        let cues = Captions.cues(from: segs.shuffled())
        #expect(cues[0] == TranscriptCue(start: 0, end: 2, text: "Welcome back to the show."))
        #expect(cues[1] == TranscriptCue(start: 2.2, end: 4, text: "Today we talk boats"))
        #expect(cues[2].start == 7)
        #expect(cues[2].text.hasPrefix("after a pause word0"))
        #expect(cues.allSatisfy { $0.end - $0.start <= Captions.maxCueLength })
        #expect(cues.map(\.text).joined(separator: " ").contains("word7"))
        #expect(Captions.cues(from: []).isEmpty)
    }

    @Test func languageComesFromTheFeedThenTheApp() {
        #expect(Captions.language(feed: "en-us", app: "el") == "en-US")
        #expect(Captions.language(feed: "EL", app: "en") == "el")
        #expect(Captions.language(feed: nil, app: "fr") == "fr")
        #expect(Captions.language(feed: "", app: "es_MX") == "es-MX")
        #expect(Captions.language(feed: "english", app: "it") == "it") // not a language tag
        #expect(Captions.language(feed: nil, app: nil) == nil)
        #expect(Captions.normalise("zh-Hant") == "zh-Hant")
    }

    @Test func bareLanguagesPreferTheDeviceRegionThenTheHomeRegion() {
        #expect(Captions.localeCandidates(for: "es", deviceRegion: "MX") == ["es", "es-MX", "es-ES"])
        #expect(Captions.localeCandidates(for: "fr", deviceRegion: "GB") == ["fr", "fr-GB", "fr-FR"])
        #expect(Captions.localeCandidates(for: "el", deviceRegion: "GR") == ["el", "el-GR"])
        #expect(Captions.localeCandidates(for: "en-AU", deviceRegion: "GB") == ["en-AU"])
    }

    @Test func generatedTranscriptsAreSavedPerEpisode() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("captions-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = GeneratedTranscriptStore(directory: dir)
        let key = "https://example.org/feed.xml|ep-1"
        #expect(store.transcript(forEpisodeKey: key) == nil)
        let t = Transcript(cues: [TranscriptCue(start: 0, end: 2, text: "Γεια σας")], isTimed: true)
        try store.save(t, episodeKey: key)
        let back = try #require(store.transcript(forEpisodeKey: key))
        #expect(back.cues == t.cues)
        #expect(back.isGenerated) // marked "Generated on this device"
        #expect(back.cueIndex(at: 1) == 0)
        #expect(store.has(episodeKey: key))
        #expect(!store.has(episodeKey: key + "x"))
        store.remove(episodeKey: key)
        #expect(!store.has(episodeKey: key))
    }

    @Test func transcriptDecodesWithoutTheGeneratedFlag() throws {
        let json = #"{"cues":[{"start":0,"end":1,"text":"hi"}],"isTimed":true}"#
        let t = try JSONDecoder().decode(Transcript.self, from: Data(json.utf8))
        #expect(t.isGenerated == false)
    }
}
