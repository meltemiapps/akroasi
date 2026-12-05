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
    }

    func launch(skin: String = "standard", arguments: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-skin", skin] + arguments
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
    func buttonContaining(_ part: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Adds the test feed unless it is already in the library.
    func ensureFeed() {
        if isPad {
            app.staticTexts["Search & Add"].firstMatch.tap()
        } else {
            app.tabBars.buttons["Search"].firstMatch.tap()
        }
        let field = app.textFields["RSS feed URL"].firstMatch
        guard waitFor(field) else { check(false, "Add podcast field exists"); return }
        field.tap()
        field.typeText(Self.feedURL)
        button("Fetch feed").tap()
        let follow = button("Follow")
        if waitFor(follow, 30) {
            follow.tap()
            // Following resets the form; give the store a moment.
            _ = waitFor(app.textFields["RSS feed URL"].firstMatch, 30)
        }
        dismissKeyboard()
    }

    func dismissKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.keyboards.buttons["Return"].firstMatch.tapIfExists()
        if app.keyboards.firstMatch.exists { app.keyboards.buttons["return"].firstMatch.tapIfExists() }
        if app.keyboards.firstMatch.exists { app.staticTexts["Add a podcast"].firstMatch.tap() }
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 3)
    }

    /// Library root (iPhone: tap the tab twice to pop to root) and an optional segment.
    func goLibrary(_ segment: String? = nil) {
        if isPad {
            app.staticTexts[segment ?? "Podcasts"].firstMatch.tap()
            return
        }
        let tab = app.tabBars.buttons["Library"].firstMatch
        tab.tap()
        if !app.segmentedControls.firstMatch.waitForExistence(timeout: 2) { tab.tap() }
        if let segment { app.segmentedControls.buttons[segment].firstMatch.tap() }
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
