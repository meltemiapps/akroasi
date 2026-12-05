import Foundation
import Testing
@testable import PodcastCore

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite("RSS and Podcasting 2.0")
struct FeedParserTests {
    @Test func channelMetadata() throws {
        let feed = try FeedParser.parse(data: fixture("feed.xml"))
        #expect(feed.title == "Signal & Noise")
        #expect(feed.author == "Maya Okafor")
        #expect(feed.language == "en-gb")
        #expect(feed.imageURL?.absoluteString == "https://example.org/art.jpg")
        #expect(feed.categories == ["Technology", "Society & Culture"])
        #expect(feed.podcastGUID == "917393e3-1b1e-5cef-ace4-edaa54e1f810")
        #expect(feed.locked == LockedInfo(isLocked: true, owner: "maya@example.org"))
        #expect(feed.funding.first?.title == "Support the show")
        #expect(feed.persons.first?.name == "Maya Okafor")
        #expect(feed.location?.name == "Bristol, UK")
        #expect(feed.location?.geo == "geo:51.45,-2.58")
    }

    @Test func valueSplits() throws {
        let value = try #require(try FeedParser.parse(data: fixture("feed.xml")).value)
        #expect(value.type == "lightning")
        #expect(value.recipients.count == 3)
        #expect(value.recipients[2].isFee)
        let shares = value.shares()
        #expect(abs(shares[0].fraction - 40.0 / 85.0) < 0.0001)
    }

    @Test func episodes() throws {
        let feed = try FeedParser.parse(data: fixture("feed.xml"))
        #expect(feed.episodes.count == 2)
        let ep = feed.episodes[0]
        #expect(ep.guid == "sn-112")
        #expect(ep.title == "Owning your feed: RSS in 2026")
        #expect(ep.duration == 2832)
        #expect(ep.season == 3)
        #expect(ep.episodeNumber == 112)
        #expect(ep.summary.contains("show notes"))
        #expect(ep.enclosure?.length == 45_123_456)
        #expect(ep.enclosure?.mimeType == "audio/mpeg")
        #expect(ep.chaptersURL?.absoluteString == "https://example.org/sn112-chapters.json")
        #expect(ep.transcripts.count == 2)
        #expect(ep.transcripts.sorted { $0.syncRank < $1.syncRank }.first?.mimeType == "text/vtt")
        #expect(ep.soundbites == [Soundbite(start: 761.5, duration: 22, title: "Nothing phones home")])
        #expect(ep.persons.first?.role == "guest")
        #expect(ep.alternateEnclosures.first?.sources.count == 2)
        #expect(ep.alternateEnclosures.first?.bitrate == 64000)
        #expect(ep.publishedAt == TimeParsing.date("Wed, 02 Dec 2026 06:00:00 +0000"))
    }

    @Test func missingGUIDFallsBackToEnclosure() throws {
        let ep = try FeedParser.parse(data: fixture("feed.xml")).episodes[1]
        #expect(ep.guid == "https://cdn.example.org/sn111.mp3")
        #expect(ep.duration == 2460)
    }

    @Test func atom() throws {
        let feed = try FeedParser.parse(data: fixture("atom.xml"))
        #expect(feed.title == "Atom Show")
        #expect(feed.author == "Ada")
        #expect(feed.episodes.first?.enclosure?.url.absoluteString == "https://atom.example.org/1.m4a")
        #expect(feed.episodes.first?.guid == "urn:uuid:1")
    }

    @Test func rejectsNonFeeds() {
        #expect(throws: (any Error).self) { try FeedParser.parse(data: Data("<html><body/></html>".utf8)) }
        #expect(throws: (any Error).self) { try FeedParser.parse(data: Data("not xml".utf8)) }
    }
}

@Suite("Time parsing")
struct TimeParsingTests {
    @Test(arguments: [("3600", 3600.0), ("59:30", 3570.0), ("1:02:03", 3723.0), ("1:02:03.5", 3723.5), (" 90 ", 90.0)])
    func durations(raw: String, expected: Double) {
        #expect(TimeParsing.duration(raw) == expected)
    }

    @Test func invalidDurations() {
        #expect(TimeParsing.duration("") == nil)
        #expect(TimeParsing.duration("abc") == nil)
        #expect(TimeParsing.duration("1:2:3:4") == nil)
    }

    @Test func dates() {
        #expect(TimeParsing.date("Wed, 02 Dec 2026 06:00:00 +0000") != nil)
        #expect(TimeParsing.date("Thu, 26 Nov 2026 06:00:00 GMT") != nil)
        #expect(TimeParsing.date("2026-11-01T10:00:00Z") != nil)
        #expect(TimeParsing.date("someday") == nil)
    }

    @Test func formatting() {
        #expect(TimeParsing.format(65) == "1:05")
        #expect(TimeParsing.format(3723) == "1:02:03")
    }
}

@Suite("Chapters")
struct ChaptersTests {
    @Test func parsesAndSorts() throws {
        let chapters = try ChaptersParser.parse(data: fixture("chapters.json"))
        #expect(chapters.map(\.start) == [0, 134, 700, 900, 1445])
        #expect(chapters.tableOfContents.count == 4)
        #expect(chapters[2].url?.host == "podcastindex.org")
    }

    @Test func lookup() throws {
        let chapters = try ChaptersParser.parse(data: fixture("chapters.json"))
        #expect(chapters.index(at: 0) == 0)
        #expect(chapters.index(at: 133.9) == 0)
        #expect(chapters.index(at: 134) == 1)
        #expect(chapters.index(at: 812) == 2)
        #expect(chapters.index(at: 99_999) == 4)
        #expect([Chapter]().index(at: 10) == nil)
        // Artwork carries forward from the last chapter with an image, including toc:false markers.
        #expect(chapters.imageURL(at: 812)?.absoluteString == "https://example.org/c2.jpg")
        #expect(chapters.imageURL(at: 1000)?.absoluteString == "https://example.org/c3.jpg")
    }
}

@Suite("Transcripts")
struct TranscriptTests {
    @Test func srt() throws {
        let t = try TranscriptParser.parse(data: fixture("sample.srt"), format: .srt)
        #expect(t.cues.count == 3)
        #expect(t.cues[0].speaker == "Maya")
        #expect(t.cues[0].text == "Welcome back.")
        #expect(t.cues[1].text == "Today we talk feeds.")
        #expect(t.cues[2].start == 62.25)
        #expect(t.cues[2].speaker == "Tom Reyes")
    }

    @Test func vtt() throws {
        let t = try TranscriptParser.parse(data: fixture("sample.vtt"), format: .vtt)
        #expect(t.cues.count == 3)
        #expect(t.cues[0].speaker == "Maya Okafor")
        #expect(t.cues[0].text == "Welcome back.")
        #expect(t.cues[1].text == "Today we talk feeds & files.")
        #expect(t.cues[2].start == 3723)
        #expect(t.cues[2].speaker == "Tom Reyes")
    }

    @Test func jsonMergesWords() throws {
        let t = try TranscriptParser.parse(data: fixture("transcript.json"), format: .json)
        #expect(t.cues.count == 2)
        #expect(t.cues[0].text == "Welcome back.")
        #expect(t.cues[0].end == 1.6)
        #expect(t.cues[1].speaker == "Tom")
    }

    @Test func syncAndSearch() throws {
        let t = try TranscriptParser.parse(data: fixture("sample.srt"), format: .srt)
        #expect(t.cueIndex(at: 0.5) == nil)
        #expect(t.cueIndex(at: 1) == 0)
        #expect(t.cueIndex(at: 4.8) == 0) // between cues, keep the last one highlighted
        #expect(t.cueIndex(at: 30) == 1)
        #expect(t.cueIndex(at: 63) == 2)
        #expect(t.search("PHONES") == [2])
    }

    @Test func htmlIsUntimed() throws {
        let html = Data("<p>First line</p><p>Second &amp; last</p>".utf8)
        let t = try TranscriptParser.parse(data: html, format: .html)
        #expect(!t.isTimed)
        #expect(t.cues.map(\.text) == ["First line", "Second & last"])
        #expect(t.cueIndex(at: 10) == nil)
    }

    @Test func showNotesKeepParagraphs() {
        #expect(TranscriptParser.plainTextParagraphs("<p>One\ntwo</p><p>Three &amp; four</p>") == "One two\n\nThree & four")
        #expect(TranscriptParser.plainTextParagraphs("Line one\n\nLine  two") == "Line one\n\nLine two")
    }

    @Test func showNotesDecodeEntities() {
        let html = "<p>Part one&mdash;part two&hellip; it&rsquo;s &ldquo;fine&rdquo;&nbsp;now</p>"
            + "<p>Numeric: it&#8217;s, it&#x2019;s, caf&#233; &copy; &euro;5</p>"
            + "<p>Kept: &amp;lt; &bogus; &#xZZ; AT&T 5 &lt; 6</p>"
        #expect(TranscriptParser.plainTextParagraphs(html) == """
            Part one\u{2014}part two\u{2026} it\u{2019}s \u{201C}fine\u{201D} now

            Numeric: it\u{2019}s, it\u{2019}s, caf\u{E9} \u{A9} \u{20AC}5

            Kept: &lt; &bogus; &#xZZ; AT&T 5 < 6
            """)
    }

    @Test func entityDecoderEdgeCases() {
        #expect(HTMLEntities.decode("no entities") == "no entities")
        #expect(HTMLEntities.decode("&amp;amp;") == "&amp;")
        #expect(HTMLEntities.decode("&#0;") == "\u{FFFD}")
        #expect(HTMLEntities.decode("&#x110000;") == "\u{FFFD}")
        #expect(HTMLEntities.decode("trailing &") == "trailing &")
        #expect(HTMLEntities.decode("&mdash") == "&mdash")
        #expect(HTMLEntities.decode("&#128512;") == "\u{1F600}")
    }

    @Test func mimeTypes() {
        #expect(TranscriptFormat(mimeType: "application/srt") == .srt)
        #expect(TranscriptFormat(mimeType: "text/vtt; charset=utf-8") == .vtt)
        #expect(TranscriptFormat(mimeType: "application/json") == .json)
        #expect(TranscriptFormat(mimeType: "audio/mpeg") == nil)
    }
}

@Suite("OPML")
struct OPMLTests {
    @Test func importNestedAndDeduplicate() throws {
        let outlines = try OPML.parse(data: fixture("subs.opml"))
        #expect(outlines.count == 2)
        #expect(outlines[0].title == "Signal & Noise")
        #expect(outlines[1].feedURL.absoluteString == "https://example.org/spectrum.xml")
    }

    @Test func roundTrip() throws {
        let original = [
            OPMLOutline(title: "Quotes \"&\" <tags>", feedURL: URL(string: "https://example.org/a.xml?x=1&y=2")!),
            OPMLOutline(title: "Plain", feedURL: URL(string: "https://example.org/b.xml")!, htmlURL: URL(string: "https://example.org/b")!)
        ]
        let parsed = try OPML.parse(data: OPML.export(original))
        #expect(parsed == original)
    }
}

@Suite("Podcast Index auth")
struct PodcastIndexTests {
    @Test func headers() {
        let c = PodcastIndexClient.Credentials(apiKey: "key", apiSecret: "secret")
        let h = PodcastIndexClient.authHeaders(c, now: Date(timeIntervalSince1970: 1_700_000_000))
        #expect(h["X-Auth-Date"] == "1700000000")
        #expect(h["Authorization"] == PodcastIndexClient.sha1Hex("keysecret1700000000"))
        #expect(PodcastIndexClient.sha1Hex("abc") == "a9993e364706816aba3e25717850c26c9cd0d89d")
    }
}
