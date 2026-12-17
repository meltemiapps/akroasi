import XCTest

/// Every Settings screen, and an OPML export followed by a re-import.
final class A5_SettingsTests: AkroasiUITestCase {
    func openSettings() {
        // Retry: a tap made while a closing sheet is still animating is ignored.
        for _ in 0..<3 {
            if isPad {
                app.buttons["settings-button"].firstMatch.tap()
            } else {
                app.tabBars.buttons["Listen Now"].firstMatch.tap()
                app.navigationBars.buttons["Settings"].firstMatch.tap()
            }
            if waitFor(app.navigationBars["Settings"].firstMatch, 5) { return }
        }
    }

    /// The system Back button; the first bar button is not always Back (on iPad a screen's own buttons can lead).
    func goBack() {
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        if back.exists { back.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
    }

    func scrollTo(_ element: XCUIElement) {
        var tries = 0
        while !element.isHittable && tries < 6 { app.swipeUp(); tries += 1 }
        tries = 0
        while !element.isHittable && tries < 6 { app.swipeDown(); tries += 1 }
    }

    func test01_everyScreen() {
        launch()
        openSettings()
        shot("20-settings")
        let screens: [(String, String)] = [
            ("Turn on sync (optional)", "Sync (optional)"), ("Value 4 Value", "Value 4 Value"),
            ("Playback", "Playback"), ("Downloads & storage", "Downloads & storage"), ("Cloud sync", "Sync (optional)"),
            ("Advanced", "Advanced"), ("Open Source & Privacy", "Open Source & Privacy"), ("Terms of Service", "Terms of Service"),
            ("Privacy Policy", "Privacy Policy"), ("Licence & credits", "Licence"),
        ]
        for (i, (link, title)) in screens.enumerated() {
            // Back can close the whole sheet on iPad; reopen it so the link is looked for in Settings,
            // not in the window behind (the mini player's "Playback speed" button also contains "Playback").
            if !app.navigationBars["Settings"].firstMatch.exists { openSettings() }
            let query = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT (label CONTAINS 'speed')", link))
            scrollTo(query.firstMatch)
            let cell = query.allElementsBoundByIndex.last(where: { $0.isHittable }) ?? query.firstMatch
            guard cell.exists else { check(false, "Settings link \(link)"); continue }
            cell.tap()
            check(waitFor(app.navigationBars[title].firstMatch, 5) || waitFor(text(title), 2), "Settings › \(link) opens")
            sleep(1)
            shot(String(format: "21-settings-%02d-", i) + title.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "&", with: "and"))
            goBack()
            _ = waitFor(app.navigationBars["Settings"].firstMatch, 5)
        }
        // Second level: Settings › Advanced.
        let advanced = buttonContaining("Advanced")
        scrollTo(advanced)
        advanced.tap()
        _ = waitFor(app.navigationBars["Advanced"].firstMatch, 5)
        for (i, (link, title)) in [("Add by RSS link", "Add with a link"), ("Podcast Index key", "Podcast Index key")].enumerated() {
            let cell = buttonContaining(link)
            guard waitFor(cell, 3) else { check(false, "Advanced link \(link)"); continue }
            cell.tap()
            check(waitFor(app.navigationBars[title].firstMatch, 5), "Settings › Advanced › \(link) opens")
            sleep(1)
            shot(String(format: "21-settings-advanced-%02d-", i) + title.lowercased().replacingOccurrences(of: " ", with: "-"))
            goBack()
            _ = waitFor(app.navigationBars["Advanced"].firstMatch, 5)
        }
    }

    /// The licence the app states: GPLv3 in Open Source & Privacy, and the full text with the App Store
    /// additional permission in Licence & credits; the terms carry their current date.
    func test03_licenceIsGPLv3() {
        launch()
        let screens: [(link: String, title: String, expect: [String])] = [
            ("Open Source & Privacy", "Open Source & Privacy", ["GPLv3"]),
            ("Licence & credits", "Licence", ["GNU General Public License", "Additional permission under GNU GPL version 3 section 7", "Apple's App Store"]),
            ("Terms of Service", "Terms of Service", ["Last updated: 17 December 2026", "GNU General Public License, version 3 (GPLv3)"]),
        ]
        for screen in screens {
            if !app.navigationBars["Settings"].firstMatch.exists { openSettings() }
            let cell = buttonContaining(screen.link)
            scrollTo(cell)
            cell.tap()
            check(waitFor(app.navigationBars[screen.title].firstMatch, 5), "Settings › \(screen.link) opens")
            for part in screen.expect {
                // The list builds rows lazily: scroll until the row exists (Licence sits near the end of Privacy).
                let element = textContaining(part)
                var tries = 0
                while !waitFor(element, 2) && tries < 8 { app.swipeUp(); tries += 1 }
                check(element.exists, "\(screen.title) shows “\(part)”")
            }
            shot("22-licence-" + screen.title.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "&", with: "and"))
            goBack()
            _ = waitFor(app.navigationBars["Settings"].firstMatch, 5)
        }
    }

    /// The system file picker runs out of process and exposes no elements to XCUITest on iOS 27,
    /// so its controls are tapped by position (iPhone 18 Pro, 402 × 874 pt).
    func test02_opmlExportThenImport() {
        guard !isPad else { return }
        launch()
        openSettings()
        let advanced = buttonContaining("Advanced")
        scrollTo(advanced)
        advanced.tap()
        _ = waitFor(app.navigationBars["Advanced"].firstMatch, 5)
        let export = buttonContaining("Export OPML")
        scrollTo(export)
        export.tap()
        sleep(4)
        shot("22-opml-export")
        // The system file picker runs out of process, so its controls can't be queried. Positions were measured on
        // a 402×874-point iPhone and are scaled to this device's screen.
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x / 402, dy: y / 874))
        }
        at(150, 319).tap() // Locations › On My iPhone
        sleep(3)
        at(349, 110).tap() // Save
        sleep(2)
        // iOS 27 asks "Replace Existing Item" mid-screen when an earlier export exists. The picker runs out of
        // process, so the dialog is only visible to the system: tap Replace if the app's own screen is still hidden.
        if !app.navigationBars["Advanced"].firstMatch.isHittable {
            at(201, 461).tap()
            sleep(2)
        }
        check(app.navigationBars["Advanced"].firstMatch.waitForExistence(timeout: 5), "Export OPML saves and returns to Settings")
        shot("22b-opml-after-export")

        let importButton = buttonContaining("Import OPML")
        scrollTo(importButton)
        importButton.tap()
        sleep(4)
        shot("23-opml-import-picker")
        at(70, 255).tap() // the exported "Akroasi Subscriptions" file
        let result = app.alerts.firstMatch
        check(waitFor(result, 20), "Re-importing the exported OPML reports a result")
        print("AKROASI-INFO import alert: \(result.label) \(result.staticTexts.allElementsBoundByIndex.map(\.label))")
        shot("24-opml-import-result")
        app.alerts.buttons.firstMatch.tapIfExists()
    }
}
