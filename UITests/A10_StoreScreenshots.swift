import XCTest

/// App Store screenshots from the debug-only sample library (fictional shows only; see SampleLibrary.swift).
/// Runs only when TEST_RUNNER_AKROASI_STORE is set; also takes TEST_RUNNER_AKROASI_LANG, _LOCALE, _TAG and _SCREENS.
/// iPad screenshots are taken in landscape, so the sidebar shows.
final class A10_StoreScreenshots: AkroasiUITestCase {
    func test01_storeScreens() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["AKROASI_STORE"] != nil, "Store screenshots run only on request")
        let lang = env["AKROASI_LANG"] ?? "en"
        let tag = env["AKROASI_TAG"] ?? lang
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        launch(arguments: ["-AppleLanguages", "(\(lang))", "-AppleLocale", env["AKROASI_LOCALE"] ?? "en_GB",
                           "-AkroasiSampleLibrary", "YES"])
        func snap(_ n: Int, _ name: String) { shot(String(format: "store-%@-%d-%@", tag, n, name)) }

        // The sample library is seeded on launch; wait for the restored player.
        let mini = app.buttons["mini-player"].firstMatch
        check(waitFor(mini, 30), "[\(tag)] sample library seeded")
        sleep(4) // artwork

        go(.listenNow); sleep(2); snap(1, "listen-now")

        go(.search)
        let field = app.searchFields.firstMatch
        if waitFor(field) {
            field.tap()
            field.typeText((lang == "el" ? "Ιστορίες" : "Stories") + "\n")
            sleep(4)
            dismissKeyboard()
            snap(2, "search-results")
        }

        mini.tap(); sleep(3)
        app.buttons["pill-chapters"].firstMatch.tapIfExists(); sleep(2); snap(3, "now-playing-chapters")
        app.buttons["pill-transcript"].firstMatch.tapIfExists(); sleep(3); snap(4, "transcript")
        app.buttons["pill-value"].firstMatch.tapIfExists(); sleep(1)
        let boost = app.buttons["boost-button"].firstMatch
        if waitFor(boost, 5) && boost.isHittable { boost.tap(); sleep(2); snap(6, "boost") }
        app.buttons["boost-close"].firstMatch.tapIfExists(); sleep(1)
        app.buttons["close-player"].firstMatch.tapIfExists(); sleep(1)

        go(.library)
        if !isPad { app.buttons["pill-podcasts"].firstMatch.tapIfExists() }
        sleep(2); snap(5, "library")
        check(true, "[\(tag)] store screens")
    }

    private enum Place: Int { case listenNow, library, stations, search }

    private func go(_ place: Place) {
        if isPad {
            let id = "sidebar-" + ["listen-now", "podcasts", "stations", "search"][place.rawValue]
            var row = app.cells[id].firstMatch
            if !row.exists { row = app.descendants(matching: .any)[id].firstMatch }
            row.tapIfExists()
        } else {
            let bar = app.tabBars.firstMatch
            if bar.buttons.count < 4 { app.swipeDown(); sleep(1) }
            if bar.buttons.count < 4 { bar.buttons.element(boundBy: 0).tapIfExists(); sleep(1) }
            let tab = bar.buttons.element(boundBy: place.rawValue)
            if waitFor(tab, 5) { tab.tap(); if place != .search, tab.exists { tab.tap() } } // a second tap pops to the root
        }
        sleep(1)
    }
}
