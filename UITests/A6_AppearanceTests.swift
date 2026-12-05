import XCTest

/// Screenshots of the main screens for one skin and one accessibility variant.
/// The host sets the variant (simctl ui / accessibility defaults) and passes
/// TEST_RUNNER_AKROASI_SKIN and TEST_RUNNER_AKROASI_VARIANT.
final class A6_AppearanceTests: AkroasiUITestCase {
    func test01_mainScreens() {
        let env = ProcessInfo.processInfo.environment
        let skin = env["AKROASI_SKIN"] ?? "standard"
        let variant = env["AKROASI_VARIANT"] ?? "default"
        launch(skin: skin)
        let tag = "\(skin)-\(variant)"
        if !isPad { app.tabBars.buttons["Listen Now"].firstMatch.tap() } else { app.staticTexts["Listen Now"].firstMatch.tap() }
        sleep(1); shot("look-\(tag)-1-listen-now")
        goLibrary(); sleep(1); shot("look-\(tag)-2-library")
        buttonContaining(Self.showTitle).tapIfExists(); sleep(2); shot("look-\(tag)-3-show")
        if waitFor(miniPlayer, 3) {
            miniPlayer.tap(); sleep(2); shot("look-\(tag)-4-now-playing")
            button("Close").tapIfExists(); sleep(1)
        }
        if isPad { app.buttons["Settings"].firstMatch.tap() } else {
            app.tabBars.buttons["Listen Now"].firstMatch.tap()
            app.navigationBars.buttons["Settings"].firstMatch.tap()
        }
        sleep(1); shot("look-\(tag)-5-settings")
        check(true, "Appearance pass \(tag)")
    }
}
