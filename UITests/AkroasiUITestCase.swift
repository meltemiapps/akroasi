import XCTest

/// Shared helpers for the flow tests. Screenshots are written to $AKROASI_SCREENS (set it with
/// TEST_RUNNER_AKROASI_SCREENS=… on the xcodebuild command line) and attached to the result bundle.
class AkroasiUITestCase: XCTestCase {
    var app: XCUIApplication!
    static let feedURL = "https://feeds.podcastindex.org/pc20.xml"
    static let showTitle = "Podcasting 2.0"

    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    var devicePrefix: String { isPad ? "ipad" : "iphone" }

    override func setUp() {
        continueAfterFailure = true
        if !isPad { XCUIDevice.shared.orientation = .portrait } // an earlier run may have left the device rotated
    }

    func launch(skin: String = "aegean", arguments: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-skin", skin, "-AkroasiMuted", "YES"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
    }

    func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(devicePrefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["AKROASI_SCREENS"] {
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(devicePrefix)-\(name).png")
            try? screenshot.pngRepresentation.write(to: url)
        }
    }

    /// One line per check, so the run log reads as a checklist.
    func check(_ ok: Bool, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        print("AKROASI-CHECK \(ok ? "PASS" : "FAIL"): \(what)")
        XCTAssertTrue(ok, what, file: file, line: line)
    }

    @discardableResult
    func waitFor(_ element: XCUIElement, _ timeout: TimeInterval = 10) -> Bool {
        element.waitForExistence(timeout: timeout)
    }

    func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }
    var miniPlayer: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now Playing:'")).firstMatch }
    func text(_ label: String) -> XCUIElement { app.staticTexts[label].firstMatch }
    func textContaining(_ part: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }
    /// The first matching button the user could actually tap. On iPad the sidebar and the mini player stay in
    /// the tree under a sheet, so a plain first match can be a control hidden behind it.
    func buttonContaining(_ part: String) -> XCUIElement {
        let query = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part))
        if isPad, query.count > 1, let visible = query.allElementsBoundByIndex.last(where: { $0.isHittable }) {
            return visible
        }
        return query.firstMatch
    }

    /// Opens Search (tab on iPhone, sidebar on iPad) and types a query into its field.
    func search(_ query: String) {
        if app.searchFields.firstMatch.exists && app.searchFields.firstMatch.isHittable {
            // Already on Search (for example from the first-launch button).
        } else if isPad {
            app.cells.staticTexts["Search"].firstMatch.tap()
        } else {
            app.tabBars.buttons["Search"].firstMatch.tap()
        }
        let field = app.searchFields.firstMatch
        guard waitFor(field, 10) else { check(false, "Search field exists"); return }
        field.tap()
        app.buttons["Continue"].firstMatch.tapIfExists() // first-run keyboard tip
        if let current = field.value as? String, !current.isEmpty, current != field.placeholderValue {
            field.buttons["Clear text"].firstMatch.tapIfExists()
        }
        field.typeText(query)
    }

    /// The Follow (or Following) button of a search result, by show title.
    func followButton(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Follow \(title)", "Following \(title)")).firstMatch
    }

    /// A search result's row (opens the preview), by show title.
    func resultRow(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + ",")).firstMatch
    }

    /// Follows the test show by searching for it by name, unless it is already in the library.
    func ensureFeed() {
        search(Self.showTitle)
        let follow = followButton(Self.showTitle)
        guard waitFor(follow, 30) else { check(false, "Test show found by name"); return }
        if follow.label.hasPrefix("Follow ") { follow.tap() }
        _ = waitFor(app.buttons["Following \(Self.showTitle)"].firstMatch, 30)
        dismissKeyboard()
    }

    func dismissKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.keyboards.buttons["Return"].firstMatch.tapIfExists()
        if app.keyboards.firstMatch.exists { app.keyboards.buttons["return"].firstMatch.tapIfExists() }
        for key in ["search", "Search"] where app.keyboards.firstMatch.exists { app.keyboards.buttons[key].firstMatch.tapIfExists() }
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 3)
    }

    /// Library root (iPhone: tap the tab twice to pop to root) and an optional segment.
    func goLibrary(_ segment: String? = nil) {
        if isPad {
            // The sidebar row, not the "Podcasts" heading in search results.
            app.cells.staticTexts[segment ?? "Podcasts"].firstMatch.tap()
            return
        }
        let tab = app.tabBars.buttons["Library"].firstMatch
        tab.tap()
        if !app.buttons["Downloads"].firstMatch.waitForExistence(timeout: 2) { tab.tap() } // the section pills mark the root
        if let segment { app.buttons[segment].firstMatch.tap() }
    }

    /// Position in seconds read from the Now Playing slider's value, e.g. "1:02 of 1:35:00".
    func positionSeconds() -> Double? {
        let slider = app.sliders["Playback position"].firstMatch
        guard slider.exists, let v = slider.value as? String else { return nil }
        let first = v.components(separatedBy: " ").first ?? v
        let parts = first.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}
