import XCTest

/// Sets up the iPhone's library with real public podcasts for the Apple Watch App Store screenshots:
/// five shows (English and Greek), two favourites, three episodes in Up Next, and a paused episode in the player.
/// It changes the device's real library, so it runs only when asked: TEST_RUNNER_AKROASI_WATCH_SETUP=1.
/// Then open the Watch app with `-AkroasiWatchScreen nowplaying|favourites|upnext` (Debug builds).
final class A11_WatchScreenshotSetup: AkroasiUITestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AKROASI_WATCH_SETUP"] == "1", "Set TEST_RUNNER_AKROASI_WATCH_SETUP=1 to run")
    }

    static let feeds = [
        "podcast://feeds.simplecast.com/9PdxBfXu",                          // Ιστορία μιας πόλης
        "podcast://feeds.simplecast.com/l2i9YnTd",                          // Hard Fork
        "podcast://feeds.npr.org/510289/podcast.xml",                       // Planet Money
        "podcast://feeds.npr.org/510318/podcast.xml",                       // Up First
        "podcast://feeds.acast.com/public/shows/69429ff6e0aa901b33725fd9",  // Εκλογές με ιστορία
    ]

    func test01_subscribe() {
        launch()
        for feed in Self.feeds {
            app.open(URL(string: feed)!)
            let ok = app.alerts.buttons["OK"].firstMatch
            check(waitFor(ok, 45), "Alert after adding \(feed)")
            check(app.alerts.staticTexts["Podcast added."].exists, "Added \(feed)")
            ok.tap()
        }
    }

    func test02_favouritesUpNextAndPlayer() {
        launch()
        queueNewest("Planet Money")
        queueNewest("Εκλογές με ιστορία")
        queueNewest("Up First")
    }

    func test03_playThenPause() {
        launch()
        // Start the newest Hard Fork episode, let it load, then pause it.
        openShow("Hard Fork")
        let play = app.buttons["play-episode"].firstMatch
        check(waitFor(play, 20), "Hard Fork episode row")
        print("AKROASI-INFO row: \(play.label)")
        play.tap()
        check(waitFor(miniPlayer, 30), "Mini player appears")
        let switched = NSPredicate(format: "NOT (label CONTAINS 'Αθήνα')")
        check(XCTWaiter.wait(for: [expectation(for: switched, evaluatedWith: miniPlayer)], timeout: 20) == .completed,
              "Mini player shows the Hard Fork episode")
        print("AKROASI-INFO mini: \(miniPlayer.label)")
        sleep(8)
        miniPlayer.tap()
        let pause = app.buttons["Pause"].firstMatch
        check(waitFor(pause, 10), "Pause button in Now Playing")
        pause.tap()
        check(waitFor(app.buttons["Play"].firstMatch, 5), "Paused")
        sleep(3)
        shot("watch-setup-phone")
    }

    /// Library root, scrolled until the show's tile is visible, then opens it.
    private func openShow(_ title: String) {
        goLibrary()
        let tile = buttonContaining(title)
        _ = waitFor(app.buttons["show-tile"].firstMatch, 10)
        for _ in 0..<4 where !(tile.exists && tile.isHittable) { app.swipeDown() } // back to the top
        for _ in 0..<6 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        if !tile.exists { print(app.debugDescription) }
        check(tile.exists, "\(title) in the Library")
        tile.tap()
    }

    private func star(_ title: String) {
        openShow(title)
        let star = app.buttons["favourite-toggle"].firstMatch
        check(waitFor(star, 10), "Star on \(title)")
        if star.label == "Add to Favourites" { star.tap() }
        check(waitFor(app.buttons["Remove from Favourites"].firstMatch, 5), "\(title) starred")
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    private func queueNewest(_ title: String) {
        openShow(title)
        let row = app.buttons["play-episode"].firstMatch
        check(waitFor(row, 20), "\(title) episode row")
        // The context menu is on the row, which holds the play button.
        let cell = app.cells.containing(.button, identifier: "play-episode").firstMatch
        (cell.exists ? cell : row).press(forDuration: 1.2)
        let add = app.buttons["Add to Up Next"].firstMatch
        check(waitFor(add, 5), "Add to Up Next for \(title)")
        add.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }
}
