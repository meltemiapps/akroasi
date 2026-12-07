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
        // Keep the button clear of the mini player and tab bar at the bottom before tapping it.
        var scrolls = 0
        while greek.frame.maxY > app.frame.height - 200 && scrolls < 4 { app.swipeUp(velocity: .slow); scrolls += 1 }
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

    /// The rest need the Podcast Index (the app key from Config/Local.xcconfig); skipped in builds without one.
    private func requireIndex() throws {
        _ = waitFor(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Follow'")).firstMatch, 30)
        try XCTSkipUnless(waitFor(app.descendants(matching: .any)["value-filter"].firstMatch, 5),
                          "No Podcast Index key in this build: producer, guest and Value searches not available")
    }

    func test06_producerName() throws {
        launch()
        search("Podcast Index LLC")
        try requireIndex()
        check(waitFor(followButton("Podcasting 2.0"), 30), "Producer search “Podcast Index LLC” finds Podcasting 2.0")
        dismissKeyboard()
        sleep(2)
        shot("search-10-producer")
    }

    func test07_guestEpisodes() throws {
        launch()
        search("Adam Curry")
        try requireIndex()
        let header = app.descendants(matching: .any)["person-episodes"].firstMatch
        dismissKeyboard()
        var tries = 0
        while !(header.exists && header.isHittable) && tries < 8 { app.swipeUp(); tries += 1 }
        check(header.exists, "Guest search lists “Episodes with Adam Curry”")
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
        check(waitFor(play, 5), "Episodes with the guest have Play buttons")
        sleep(1)
        shot("search-11-guest-episodes")
        if play.exists && play.isHittable {
            play.tap()
            check(waitFor(miniPlayer, 30), "A guest episode plays")
        }
    }

    func test08_valueFilter() throws {
        launch()
        search("bitcoin")
        try requireIndex()
        dismissKeyboard()
        let filter = app.descendants(matching: .any)["value-filter"].firstMatch
        filter.tap()
        sleep(4)
        let badges = app.descendants(matching: .any).matching(identifier: "badge-value")
        check(waitFor(badges.firstMatch, 20), "Value filter returns shows marked Value")
        let follows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Follow'"))
        check(follows.count > 0 && badges.count >= min(follows.count, 3), "Value filter results carry the Value badge (\(badges.count) badges, \(follows.count) rows)")
        shot("search-12-value-filter")
    }

    func test09_offline() {
        launch(arguments: ["-AkroasiOffline", "YES"])
        search("No Agenda")
        check(waitFor(text("You're offline"), 30), "Offline search shows “You're offline”")
        dismissKeyboard()
        shot("search-13-offline")
    }
}
