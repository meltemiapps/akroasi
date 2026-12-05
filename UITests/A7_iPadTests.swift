import XCTest

/// iPad: split view and sidebar, the window-wide mini player on pushed pages, Now Playing,
/// and keyboard shortcuts sent as hardware-keyboard events. Skipped on iPhone.
final class A7_iPadTests: AkroasiUITestCase {
    override func setUp() {
        super.setUp()
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    func sidebar(_ label: String) -> XCUIElement { app.cells.staticTexts[label].firstMatch } // sidebar rows are list cells

    func test01_splitViewMiniPlayerAndShortcuts() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        launch()
        for item in ["Listen Now", "Search", "Podcasts", "Episodes", "Clips", "Downloads", "Stations"] {
            check(waitFor(sidebar(item), 5), "Sidebar shows \(item)")
        }
        shot("01-split-view")

        // Every sidebar destination opens in the detail column.
        for item in ["Episodes", "Clips", "Downloads", "Stations", "Listen Now"] {
            sidebar(item).tap()
            sleep(1)
            shot("02-sidebar-\(item.lowercased().replacingOccurrences(of: " ", with: "-"))")
        }

        // Show from the sidebar's category section, then play its newest episode.
        let showItem = sidebar(Self.showTitle)
        check(waitFor(showItem, 5), "Followed show listed in the sidebar under its category")
        showItem.tap()
        let showHeader = text("Podcast Index LLC")
        if !waitFor(showHeader, 5) { showItem.tap() } // the first tap can land while the sidebar is still settling
        check(waitFor(showHeader, 10), "Show opens in the detail column")
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play Episode'")).firstMatch
        play.tap()
        check(waitFor(miniPlayer, 15), "Window-wide mini player appears")
        shot("03-show-with-mini-player")

        // Push the episode page: the bar must stay.
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Episode 2'")).element(boundBy: 1)
        row.tap()
        check(waitFor(buttonContaining("More"), 10), "Episode page pushed in the detail column")
        sleep(1)
        check(miniPlayer.exists && miniPlayer.isHittable, "Mini player stays visible on a pushed page")
        shot("04-pushed-episode-with-mini-player")

        // Sidebar change pops the pushed page.
        sidebar("Podcasts").tap()
        check(!buttonContaining("More").waitForExistence(timeout: 2), "Changing the sidebar selection pops the detail stack")

        // Keyboard: Space toggles playback.
        let pauseInBar = app.buttons["Pause"].firstMatch
        let wasPlaying = pauseInBar.exists
        app.typeKey(" ", modifierFlags: [])
        sleep(1)
        check(app.buttons[wasPlaying ? "Play" : "Pause"].firstMatch.exists, "Space toggles play/pause")
        if !app.buttons["Pause"].firstMatch.exists { app.typeKey(" ", modifierFlags: []); sleep(1) }

        // Now Playing sheet; arrows skip; Cmd-F opens the transcript search.
        miniPlayer.tap()
        check(waitFor(app.sliders["Playback position"].firstMatch, 10), "Now Playing sheet opens")
        sleep(1)
        shot("05-now-playing")
        let p0 = positionSeconds() ?? 0
        app.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
        sleep(1)
        let p1 = positionSeconds() ?? 0
        check(p1 >= p0 + 25, "Right arrow skips forward (\(p0) → \(p1) s)")
        app.typeKey(XCUIKeyboardKey.leftArrow, modifierFlags: [])
        sleep(1)
        let p2 = positionSeconds() ?? 0
        check(p2 <= p1 - 10, "Left arrow skips back (\(p1) → \(p2) s)")
        app.typeKey("f", modifierFlags: .command)
        let search = app.textFields["Search transcript"].firstMatch
        check(waitFor(search, 20), "Cmd-F opens the transcript search")
        sleep(1)
        shot("06-now-playing-transcript-search")
        button("Close").tapIfExists()
    }
}
