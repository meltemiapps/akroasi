import XCTest

/// Playback, Now Playing panels, clips, background audio and system controls (iPhone).
final class A2_PlayerTests: AkroasiUITestCase {

    /// Opens the show and starts its newest episode with the row's play button.
    func startNewestEpisode() {
        goLibrary()
        let tile = buttonContaining(Self.showTitle)
        guard waitFor(tile, 20) else { check(false, "Show tile present"); return }
        tile.tap()
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play Episode'")).firstMatch
        guard waitFor(play, 15) else { check(false, "Row play button present"); return }
        play.tap()
    }

    func openNowPlaying() {
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now Playing:'")).firstMatch
        if waitFor(mini, 15) { mini.tap() }
        _ = waitFor(app.sliders["Playback position"].firstMatch, 10)
    }

    func test01_playbackAndPanels() {
        launch()
        startNewestEpisode()
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now Playing:'")).firstMatch
        check(waitFor(mini, 20), "Mini player appears in the tab bar accessory after tapping a row's play button")
        sleep(3)
        shot("04-mini-player")

        openNowPlaying()
        check(app.sliders["Playback position"].exists, "Now Playing sheet opens from the mini player")
        let p0 = positionSeconds() ?? 0
        sleep(6)
        let p1 = positionSeconds() ?? 0
        check(p1 > p0, "Playback position advances (\(p0) → \(p1) s)")
        shot("05-now-playing-chapters")

        // Skip forward 30 s.
        let beforeSkip = positionSeconds() ?? 0
        buttonContaining("Skip forward").tap()
        sleep(1)
        check((positionSeconds() ?? 0) >= beforeSkip + 25, "Skip forward moves ~30 s")

        // Chapters: rows end in their start time, e.g. "Some chapter, 2:36".
        let chapterRows = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*, [0-9]+:[0-9][0-9]$"))
        check(chapterRows.count >= 3, "Chapters listed (\(chapterRows.count))")
        if chapterRows.count >= 4 {
            let row = chapterRows.element(boundBy: 3)
            let stamp = row.label.components(separatedBy: ", ").last ?? ""
            let target = stamp.split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 }
            // The list scrolls to follow the current chapter; let it settle and find the row again before tapping.
            let label = row.label
            sleep(1)
            app.buttons[label].firstMatch.tap()
            sleep(2)
            let now = positionSeconds() ?? 0
            check(abs(now - target) < 6, "Tapping a chapter jumps to it (\(stamp) → \(now) s)")
        }

        // Transcript: highlight follows playback, search filters, tapping a line seeks.
        app.buttons["Transcript"].firstMatch.tap()
        let search = app.textFields["Search transcript"].firstMatch
        check(waitFor(search, 30), "Transcript loads")
        sleep(2)
        shot("06-now-playing-transcript")
        search.tap()
        search.typeText("podcast")
        sleep(1)
        let hits = app.scrollViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'podcast'"))
        check(hits.count > 0, "Transcript search finds lines (\(hits.count))")
        shot("07-transcript-search")
        if let hit = (0..<hits.count).map({ hits.element(boundBy: $0) }).dropFirst().first(where: { $0.isHittable }) {
            let before = positionSeconds() ?? 0
            hit.tap()
            sleep(2)
            let after = positionSeconds() ?? 0
            check(abs(after - before) > 2, "Tapping a transcript line seeks (\(before) → \(after) s)")
        }
        if let clear = app.textFields["Search transcript"].buttons["Clear text"].firstMatch as XCUIElement?, clear.exists { clear.tap() }
        app.keyboards.buttons["return"].firstMatch.tapIfExists()

        app.buttons["People"].firstMatch.tap()
        check(waitFor(textContaining("Adam Curry"), 5), "People panel lists the hosts")
        shot("08-now-playing-people")

        app.buttons["Value"].firstMatch.tap()
        sleep(1)
        check(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'sats' OR label CONTAINS[c] 'value' OR label CONTAINS[c] 'wallet'")).count > 0,
              "Value panel shows the value block")
        shot("09-now-playing-value")

        // Cut a clip.
        button("Cut a clip").tap()
        let title = app.textFields["Clip title"].firstMatch
        if waitFor(title, 5) {
            title.tap(); title.typeText("Test clip")
            shot("10-clip-editor")
            button("Save").tap()
        } else { check(false, "Clip editor opens") }
        sleep(1)
        button("Close").tapIfExists()
        sleep(1)
        goLibrary("Clips")
        check(waitFor(textContaining("Test clip"), 5), "Saved clip appears in Library › Clips")
        let bites = textContaining("Publisher soundbite").exists
        print("AKROASI-INFO publisher soundbites listed: \(bites)")
        shot("11-library-clips")
        buttonContaining("Play clip Test clip").tap()
        sleep(3)
        check(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now Playing:'")).firstMatch.exists, "Playing a clip starts playback")
    }

    func test02_backgroundAndSystemControls() {
        launch()
        // Make sure something is playing.
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now Playing:'")).firstMatch
        if !waitFor(mini, 5) { startNewestEpisode() }
        if app.buttons["Play"].firstMatch.exists { app.buttons["Play"].firstMatch.tap() }
        openNowPlaying()
        if button("Play").exists { button("Play").tap() }
        let before = positionSeconds() ?? 0

        XCUIDevice.shared.press(.home)
        sleep(12)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Control Center: swipe down from the top-right corner.
        let start = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.005))
        start.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.6)))
        sleep(2)
        shot("12-control-center")
        let ccMedia = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS 'Episode' OR label CONTAINS 'Podcasting'")).count
            + springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Episode'")).count
        // The headless simulator draws no media module here; the host confirms registration in the mediaremoted log.
        print("AKROASI-INFO Control Center media elements visible: \(ccMedia)")
        XCUIDevice.shared.press(.home)
        sleep(1)

        // Lock screen (simulator lock button; not public API, used only in this test).
        let lock = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: lock) {
            XCUIDevice.shared.perform(lock)
            sleep(2)
            XCUIDevice.shared.press(.home) // wake to the lock screen
            sleep(2)
            shot("13-lock-screen")
            let lockMedia = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Episode'")).count
            print("AKROASI-INFO lock-screen media elements visible: \(lockMedia)")
            let pause = springboard.buttons["Pause"].firstMatch
            if pause.exists { pause.tap(); sleep(1); check(springboard.buttons["Play"].firstMatch.exists, "Lock-screen pause works"); springboard.buttons["Play"].firstMatch.tap() }
            // Unlock.
            springboard.swipeUp()
            sleep(2)
        } else {
            print("AKROASI-INFO lock button not available on this runtime")
        }

        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 10)
        openNowPlaying()
        let after = positionSeconds() ?? 0
        check(after >= before + 10, "Audio kept playing in the background (\(before) → \(after) s)")
        shot("14-back-from-background")
    }

    /// 1.1.1: the position is saved the moment you pause, so quitting straight after keeps it.
    func test03_positionSurvivesQuitRightAfterPause() {
        launch()
        if !waitFor(miniPlayer, 5) { startNewestEpisode() }
        check(waitFor(miniPlayer, 20), "Mini player appears")
        sleep(2)
        let title = miniPlayerTitle()
        openNowPlaying()
        if button("Play").exists { button("Play").tap() }
        sleep(10)
        button("Pause").tap()
        let paused = positionSeconds() ?? 0
        app.terminate() // within a second of pausing, no chance to background first
        print("AKROASI-INFO paused at \(paused) s in \(title)")
        check(paused >= 5, "Played for a while before pausing (\(paused) s)")

        launch()
        check(waitFor(miniPlayer, 15), "Mini player is back after relaunch")
        sleep(1)
        check(miniPlayerTitle() == title, "Same episode after relaunch (\(miniPlayerTitle()))")
        openNowPlaying()
        let restored = positionSeconds() ?? -100
        print("AKROASI-INFO restored at \(restored) s")
        check(abs(restored - paused) <= 2, "Same position after relaunch (\(paused) → \(restored) s)")
        shot("15-position-after-relaunch")
    }

    private func miniPlayerTitle() -> String {
        let mini = app.buttons["mini-player"].firstMatch
        return mini.exists ? mini.label.replacingOccurrences(of: "Now Playing: ", with: "") : ""
    }
}

extension XCUIElement {
    func tapIfExists() { if exists && isHittable { tap() } }
}
