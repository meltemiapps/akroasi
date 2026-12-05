import XCTest

/// Search by name, live against the real directories: follow, play, author and Greek queries.
final class A8_SearchTests: AkroasiUITestCase {
    /// Opens a result's preview and plays its newest episode.
    func previewAndPlay(_ title: String, shotName: String) {
        let row = resultRow(title)
        guard waitFor(row, 20) else { check(false, "\(title) row present"); return }
        row.tap()
        check(waitFor(text("Latest episodes"), 30), "Preview of \(title) shows its latest episodes")
        sleep(1)
        shot(shotName)
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
        guard waitFor(play, 10) else { check(false, "Preview has playable episodes"); return }
        play.tap()
        check(waitFor(miniPlayer, 30), "An episode of \(title) plays from the preview")
    }

    func test01_noAgendaFollowAndPlay() {
        launch()
        search("No Agenda")
        let follow = followButton("No Agenda Show")
        check(waitFor(follow, 30), "“No Agenda” finds No Agenda Show")
        dismissKeyboard()
        sleep(2)
        shot("search-01-no-agenda")
        if follow.label.hasPrefix("Follow ") { follow.tap() }
        check(waitFor(app.buttons["Following No Agenda Show"].firstMatch, 30), "Follow changes to Following")
        previewAndPlay("No Agenda Show", shotName: "search-02-no-agenda-preview")
        sleep(3)
        shot("search-03-no-agenda-playing")
    }

    func test02_joeRogan() {
        launch()
        search("Joe Rogan")
        check(waitFor(followButton("The Joe Rogan Experience"), 30), "“Joe Rogan” finds The Joe Rogan Experience")
        dismissKeyboard()
        sleep(2)
        shot("search-04-joe-rogan")
    }

    func test03_adamCurryFindsNoAgenda() {
        launch()
        search("Adam Curry")
        let na = followButton("No Agenda Show")
        _ = waitFor(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Follow'")).firstMatch, 30)
        dismissKeyboard()
        var tries = 0
        while !na.exists && tries < 5 { app.swipeUp(); tries += 1 }
        check(na.exists, "Host search “Adam Curry” lists No Agenda Show")
        dismissKeyboard()
        sleep(2)
        shot("search-05-adam-curry")
    }

    func test04_greekQueryFollowAndPlay() {
        launch()
        search("ιστορία")
        let greek = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Follow ' AND label MATCHES %@", ".*[α-ωΑ-Ωά-ώΆ-Ώ].*")).firstMatch
        check(waitFor(greek, 30), "A Greek query lists Greek shows")
        dismissKeyboard()
        sleep(2)
        shot("search-06-greek")
        guard greek.exists else { return }
        let title = String(greek.label.dropFirst("Follow ".count))
        greek.tap()
        check(waitFor(app.buttons["Following \(title)"].firstMatch, 30), "Greek show followed: \(title)")
        previewAndPlay(title, shotName: "search-07-greek-preview")
    }

    func test05_noResultsState() {
        launch()
        search("zzqxv qqzxw nothing")
        check(waitFor(text("No podcasts found"), 30), "Clear “No podcasts found” state")
        shot("search-08-no-results")
    }

    func test06_personAndValueSearch() throws {
        launch()
        search("Adam Curry")
        _ = waitFor(followButton("No Agenda Show"), 30)
        // Needs the Podcast Index; skipped in builds without a key.
        try XCTSkipUnless(app.switches["Value enabled"].exists || app.buttons["Value enabled"].exists,
                          "No Podcast Index key in this build: person and Value searches not available")
        check(waitFor(textContaining("Episodes with Adam Curry"), 20), "Guest search lists episodes with that person")
        app.buttons["Value enabled"].firstMatch.tap()
        sleep(3)
        check(textContaining("Value").exists, "Value filter returns shows with podcast:value")
        shot("search-09-value-filter")
    }
}
