import XCTest

/// Favourites (1.1): star a show, find it at the top of the Library, then unstar it.
final class A4_FavouritesTests: AkroasiUITestCase {
    func test01_starShowAppearsInFavourites() {
        launch()
        ensureFeed()
        goLibrary()
        let showTile = buttonContaining(Self.showTitle)
        check(waitFor(showTile, 20), "Show is in the Library")
        let hadFavourites = app.otherElements["favourites-section"].exists || app.staticTexts["Favourites"].exists
        showTile.tap()

        let star = app.buttons["favourite-toggle"].firstMatch
        check(waitFor(star, 10), "Show page has a favourite star")
        if star.label == "Remove from Favourites" { star.tap() } // start from not starred
        star.tap()
        check(waitFor(app.buttons["Remove from Favourites"].firstMatch, 5), "Star turns on")
        shot("20-show-starred")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        check(waitFor(app.staticTexts["Favourites"].firstMatch, 10), "Library shows a Favourites section")
        shot("21-library-favourites")

        // Leave the library as it was.
        if !hadFavourites {
            buttonContaining(Self.showTitle).tap()
            let again = app.buttons["favourite-toggle"].firstMatch
            if waitFor(again, 10), again.label == "Remove from Favourites" { again.tap() }
            check(waitFor(app.buttons["Add to Favourites"].firstMatch, 5), "Star turns off again")
        }
    }
}
