import XCTest

/// Adds the test feed and walks the main screens. Runs first (test names sort alphabetically).
final class A1_LibraryTests: AkroasiUITestCase {
    func test01_addFeedAndBrowse() {
        launch()
        shot("01-listen-now-empty-or-start")
        // First launch: one big button straight into Search.
        let searchButton = app.buttons["Search for a podcast"].firstMatch
        if searchButton.exists {
            searchButton.tap()
            check(waitFor(app.searchFields.firstMatch, 5), "First-launch button opens Search")
            shot("01b-search-before-typing")
        }
        ensureFeed()
        goLibrary()
        let showTile = buttonContaining(Self.showTitle)
        check(waitFor(showTile, 20), "Feed added: show appears in Library › Podcasts")
        check(text("News & Politics").exists, "Library groups shows by category")
        shot("02-library-podcasts")

        showTile.tap()
        check(waitFor(textContaining("Episode 2"), 10), "Show page lists episodes")
        shot("03-show")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Episode 2'")).firstMatch.tap()
        check(waitFor(buttonContaining("More"), 10), "Episode page opens from its row")
        shot("03b-episode")
    }
}
