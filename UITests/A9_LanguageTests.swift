import XCTest

/// Screenshots of every main screen in one language, for checking translations and layout (truncation,
/// clipping, overlap). Navigation uses accessibility identifiers and positions only, so it works in any language.
/// The host passes TEST_RUNNER_AKROASI_LANG (e.g. el, es-MX), TEST_RUNNER_AKROASI_LOCALE (e.g. el_GR),
/// TEST_RUNNER_AKROASI_TAG (file name prefix) and TEST_RUNNER_AKROASI_SCREENS (output folder); it sets the
/// text size with `simctl ui … content_size` before the run.
final class A9_LanguageTests: AkroasiUITestCase {
    private var tag = "en"
    private var n = 0

    func test01_everyScreen() {
        let env = ProcessInfo.processInfo.environment
        let lang = env["AKROASI_LANG"] ?? "en"
        tag = env["AKROASI_TAG"] ?? lang
        launch(arguments: ["-AppleLanguages", "(\(lang))", "-AppleLocale", env["AKROASI_LOCALE"] ?? "en_GB"])

        // Make sure the library has a show and the player an episode, whatever earlier runs left.
        go(.library)
        if !waitFor(app.buttons["show-tile"].firstMatch, 4) {
            go(.search)
            let field = app.searchFields.firstMatch
            if waitFor(field) { field.tap(); field.typeText(Self.showTitle + "\n") }
            let follow = app.buttons["follow-button"].firstMatch
            if waitFor(follow, 30), follow.isEnabled { follow.tap() }
            sleep(4)
            go(.library)
        }

        go(.listenNow); snap("listen-now")
        go(.library)
        for pill in ["podcasts", "episodes", "clips", "downloads"] where !isPad {
            app.buttons["pill-\(pill)"].firstMatch.tapIfExists(); sleep(1); snap("library-\(pill)")
        }
        if isPad {
            for item in ["podcasts", "episodes", "clips", "downloads"] { sidebar(item); snap("library-\(item)") }
            sidebar("podcasts")
        } else {
            app.buttons["pill-podcasts"].firstMatch.tapIfExists()
        }
        // The Podcasting 2.0 test show has chapters, transcripts, credits and value splits for every panel.
        let pc20 = app.buttons.matching(NSPredicate(format: "identifier == 'show-tile' AND label CONTAINS %@", Self.showTitle)).firstMatch
        let tile = pc20.exists ? pc20 : app.buttons["show-tile"].firstMatch
        check(waitFor(tile, 10), "[\(tag)] library has a show")
        tile.tapIfExists(); sleep(2); snap("show")
        app.buttons["play-episode"].firstMatch.tapIfExists(); sleep(3)
        if !isPad { app.swipeUp(); sleep(1); snap("show-episodes") }

        // Now Playing and its four panels, then the Boost sheet.
        let mini = app.buttons["mini-player"].firstMatch
        if waitFor(mini, 10) {
            mini.tap(); sleep(2)
            for panel in ["chapters", "transcript", "people", "value"] {
                app.buttons["pill-\(panel)"].firstMatch.tapIfExists(); sleep(1); snap("now-playing-\(panel)")
            }
            let boost = app.buttons["boost-button"].firstMatch
            if boost.exists && boost.isHittable {
                boost.tap(); sleep(2); snap("boost")
                app.buttons["boost-close"].firstMatch.tapIfExists(); sleep(1)
            }
            app.buttons["close-player"].firstMatch.tapIfExists(); sleep(1)
        } else {
            check(false, "[\(tag)] mini player shown")
        }

        go(.stations); snap("stations")
        go(.search); sleep(2); snap("search")
        let field = app.searchFields.firstMatch
        if waitFor(field) {
            field.tap(); field.typeText("Podcasting\n"); sleep(4); snap("search-results")
        }

        // Settings and the screens under it.
        openSettings(); snap("settings")
        app.swipeUp(); sleep(1); snap("settings-2")
        for (id, name) in [("settings-playback", "settings-playback"), ("settings-privacy", "settings-privacy"),
                           ("settings-privacy-policy", "settings-privacy-policy")] {
            let row = app.buttons[id].firstMatch
            var tries = 0
            while !(row.exists && row.isHittable) && tries < 4 { app.swipeUp(); tries += 1 }
            row.tapIfExists(); sleep(1); snap(name)
            back()
        }
        app.buttons["settings-done"].firstMatch.tapIfExists()
        check(true, "[\(tag)] language pass")
    }

    private enum Place: Int { case listenNow, library, stations, search }

    /// Tab (iPhone, by position) or sidebar row (iPad, by identifier).
    private func go(_ place: Place) {
        if isPad {
            sidebar(["listen-now", "podcasts", "stations", "search"][place.rawValue])
        } else {
            // After scrolling, iOS shrinks the tab bar to the current tab and Search; scroll back up and,
            // if it is still small, tap the current tab to bring the full bar back.
            let bar = app.tabBars.firstMatch
            if bar.buttons.count < 4 { app.swipeDown(); sleep(1) }
            if bar.buttons.count < 4 { bar.buttons.element(boundBy: 0).tapIfExists(); sleep(1) }
            let tab = bar.buttons.element(boundBy: place.rawValue)
            if waitFor(tab, 5) { tab.tap(); tab.tap() } // a second tap pops to the root
        }
        sleep(1)
    }

    private func sidebar(_ id: String) {
        var row = app.cells["sidebar-\(id)"].firstMatch
        if !row.exists { row = app.descendants(matching: .any)["sidebar-\(id)"].firstMatch }
        row.tapIfExists(); sleep(1)
    }

    private func openSettings() {
        if !isPad { go(.listenNow) }
        let gear = app.buttons["settings-button"].firstMatch
        if waitFor(gear, 5) { gear.tap() }
        sleep(1)
    }

    private func back() {
        let b = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        // Only the system Back button: the first bar button at the Settings root is Close, which would end the pass.
        if b.exists { b.tap() }
        sleep(1)
    }

    private func snap(_ name: String) {
        n += 1
        shot(String(format: "l10n-%@-%02d-%@", tag, n, name))
    }
}
