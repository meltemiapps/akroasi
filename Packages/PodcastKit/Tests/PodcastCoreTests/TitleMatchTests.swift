import Testing
@testable import PodcastCore

@Suite("Title matching for Siri and Shortcuts")
struct TitleMatchTests {
    @Test func ignoresCaseAccentsAndGreekTonos() {
        #expect(TitleMatch.matches("ακροαση", title: "Ακρόαση"))
        #expect(TitleMatch.matches("ΙΣΤΟΡΙΕΣ", title: "Ιστορίες της θάλασσας"))
        #expect(TitleMatch.matches("ιστοριες θαλασσας", title: "Ιστορίες της Θάλασσας"))
        #expect(TitleMatch.matches("cafe", title: "Café Europa"))
        #expect(TitleMatch.matches("planet money", title: "Planet Money"))
        #expect(TitleMatch.matches("podcasting 2.0", title: "Podcasting 2.0"))
        #expect(!TitleMatch.matches("", title: "Anything"))
        #expect(!TitleMatch.matches("money talks", title: "Planet Money"))
    }

    @Test func rankingPrefersExactThenPrefix() {
        let titles = ["The Daily Money", "Money", "Money Box", "Planet Money"]
        #expect(TitleMatch.ranked(titles, query: "money") { $0 } == ["Money", "Money Box", "The Daily Money", "Planet Money"])
        #expect(TitleMatch.ranked(["Ιστορίες", "Άλλο"], query: "ιστοριες") { $0 } == ["Ιστορίες"])
    }

    @Test func finalSigmaMatchesMedialSigma() {
        #expect(TitleMatch.matches("ιστοριεσ", title: "Ιστορίες"))
    }
}
