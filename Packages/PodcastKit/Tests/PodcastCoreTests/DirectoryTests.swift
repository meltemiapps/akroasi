import Foundation
import Testing
@testable import PodcastCore

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite("Podcast directories")
struct DirectoryTests {
    @Test func appleDecoderReadsFieldsAndDropsFeedless() throws {
        let results = try AppleDirectoryClient.decode(fixture("itunes-search.json"))
        #expect(!results.isEmpty)
        #expect(!results.contains { $0.title == "Feedless show" })
        let na = try #require(results.first { $0.appleID == 269169796 })
        #expect(na.title == "No Agenda Show")
        #expect(na.author.contains("Adam Curry"))
        #expect(na.feedURL.absoluteString == "https://feeds.noagendaassets.com/noagenda.xml")
        #expect(na.artworkURL?.absoluteString.hasSuffix("600x600bb.jpg") == true)
        #expect(na.genre == "News")
        #expect(na.sources == [.apple])
    }

    @Test func appleDecoderGreek() throws {
        let results = try AppleDirectoryClient.decode(fixture("itunes-search-greek.json"))
        #expect(results.count == 3)
        #expect(results.allSatisfy { $0.title.unicodeScalars.contains { (0x0370...0x03FF).contains($0.value) } })
    }

    @Test func searchURLEncodesUTF8() {
        let url = AppleDirectoryClient.searchURL(term: "ιστορία & μύθοι", country: "GR")
        #expect(url.absoluteString.contains("term=%CE%B9%CF%83%CF%84%CE%BF%CF%81%CE%AF%CE%B1%20%26%20"))
        #expect(url.absoluteString.contains("country=gr"))
        #expect(url.absoluteString.contains("media=podcast"))
    }

    @Test func podcastIndexDecoders() throws {
        let feeds = try PodcastIndexClient.decodeFeeds(fixture("pi-byterm.json"), valueEnabled: true)
        #expect(feeds.count == 1)
        #expect(feeds[0].podcastGUID == "917393e3-1b1e-5cef-ace4-edaa54e1f810")
        #expect(feeds[0].appleID == 1584274529)
        #expect(feeds[0].genre == "Business") // lowest category ID first, stable across runs
        #expect(feeds[0].artworkURL?.absoluteString == "https://noagendaassets.com/enc/pc20-art.png")
        #expect(feeds[0].valueEnabled)
        let eps = try PodcastIndexClient.decodePersonEpisodes(fixture("pi-byperson.json"))
        #expect(eps.count == 1)
        #expect(eps[0].showTitle == "Podcasting 2.0")
        #expect(eps[0].imageURL?.absoluteString == "https://example.org/feed.png") // empty episode image falls back
        #expect(eps[0].duration == 3600)
        // Loose matches from the index are dropped: every word of the name must appear somewhere in the episode or show.
        #expect(try PodcastIndexClient.decodePersonEpisodes(fixture("pi-byperson.json"), name: "Podcast Index").count == 1)
        #expect(try PodcastIndexClient.decodePersonEpisodes(fixture("pi-byperson.json"), name: "adam").count == 1)
        #expect(try PodcastIndexClient.decodePersonEpisodes(fixture("pi-byperson.json"), name: "Paul McCartney").isEmpty)
    }

    private func show(_ title: String, _ author: String = "", feed: String, apple: Int? = nil, guid: String? = nil,
                      source: DirectoryResult.Source = .apple) -> DirectoryResult {
        DirectoryResult(title: title, author: author, feedURL: URL(string: feed)!, appleID: apple, podcastGUID: guid, sources: [source])
    }

    @Test func mergeDropsDuplicatesAcrossSources() {
        let us = [show("No Agenda Show", "Adam Curry", feed: "https://feeds.noagendaassets.com/noagenda.xml", apple: 269169796)]
        let gr = [show("No Agenda Show", "Adam Curry", feed: "https://feeds.noagendaassets.com/noagenda.xml", apple: 269169796),
                  show("Other", feed: "https://a.example/feed")]
        // Same show from the Podcast Index: different scheme and trailing slash, no Apple ID at first.
        var pi = show("No Agenda Show", "Adam Curry", feed: "http://www.feeds.noagendaassets.com/noagenda.xml/", guid: "G-1", source: .podcastIndex)
        pi.valueEnabled = true
        let merged = DirectorySearch.merge([[pi], us, gr], query: "no agenda")
        #expect(merged.count == 2)
        #expect(merged[0].sources == [.apple, .podcastIndex])
        #expect(merged[0].valueEnabled)
        #expect(merged[0].appleID == 269169796)
    }

    @Test func mergeDedupesByAppleIDEvenWhenFeedsDiffer() {
        let a = show("Show", feed: "https://old.example/rss", apple: 5)
        let b = show("Show", feed: "https://new.example/rss", apple: 5)
        #expect(DirectorySearch.merge([[a], [b]], query: "show").count == 1)
    }

    @Test func rankingPutsTitleMatchesBeforeAuthorMatches() {
        let byAuthor = show("Moe Factz", "Adam Curry", feed: "https://a.example/1")
        let contains = show("Best of No Agenda clips", feed: "https://a.example/2")
        let prefix = show("No Agenda Show", "Adam Curry & John C. Dvorak", feed: "https://a.example/3")
        let exact = show("No Agenda", feed: "https://a.example/4")
        let merged = DirectorySearch.merge([[byAuthor, contains, prefix, exact]], query: "no agenda")
        #expect(merged.map(\.title) == ["No Agenda", "No Agenda Show", "Best of No Agenda clips", "Moe Factz"])
        // Host search: among author matches, the bigger show first.
        var small = show("Moe Factz", "Adam Curry", feed: "https://a.example/6"); small.episodeCount = 40
        var big = show("No Agenda Show", "Adam Curry & John C. Dvorak", feed: "https://a.example/7"); big.episodeCount = 1900
        #expect(DirectorySearch.merge([[small, big]], query: "adam curry").map(\.title) == ["No Agenda Show", "Moe Factz"])
        #expect(DirectorySearch.rank(show("Ιστορία", feed: "https://a.example/5"), query: "ιστορια") == 0) // accents folded
    }
}
