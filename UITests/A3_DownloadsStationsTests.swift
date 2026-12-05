import XCTest

/// Downloads (download, play from disk, remove) and Stations.
final class A3_DownloadsStationsTests: AkroasiUITestCase {
    func test01_downloadPlayRemove() {
        launch()
        goLibrary()
        buttonContaining(Self.showTitle).tap()
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Episode 2'"))
        guard waitFor(rows.firstMatch, 10), rows.count > 3 else { check(false, "Episode rows present"); return }
        let row = rows.element(boundBy: 3)
        let title = String(row.label.split(separator: ",").first ?? "")
        row.press(forDuration: 1.2)
        if waitFor(button("Remove Download"), 3) { // left over from an earlier run
            button("Remove Download").tap(); sleep(1); row.press(forDuration: 1.2)
        }
        guard waitFor(button("Download"), 5) else { check(false, "Row context menu offers Download"); return }
        button("Download").tap()
        check(waitFor(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Downloaded'")).firstMatch, 300),
              "Episode downloads (\(title))")

        goLibrary("Downloads")
        let dlPlay = buttonContaining("Play \(title)")
        check(waitFor(dlPlay, 10), "Downloaded episode listed in Library › Downloads")
        shot("15-downloads")
        dlPlay.tap()
        check(waitFor(miniPlayer, 10) && miniPlayer.label.contains(title.prefix(12)), "Downloaded episode plays (from the local file)")
        sleep(3)
        button("Close").tapIfExists() // in case Now Playing opened over the list
        sleep(1)

        let dlRow = app.scrollViews.staticTexts[title].firstMatch // Downloads rows have no link, so the title text is the target
        dlRow.press(forDuration: 1.2)
        if waitFor(button("Remove Download"), 5) {
            button("Remove Download").tap()
            check(waitFor(text("No downloads"), 10), "Remove Download clears it from Downloads")
        } else { check(false, "Context menu offers Remove Download") }
        shot("16-downloads-removed")
    }

    func test02_stations() {
        launch()
        if isPad { app.staticTexts["Stations"].firstMatch.tap() } else { app.tabBars.buttons["Stations"].firstMatch.tap() }
        let new = app.buttons.matching(NSPredicate(format: "label ==[c] 'New station'")).firstMatch
        guard waitFor(new, 5) else { check(false, "New station button"); return }
        new.tap()
        let name = app.textFields["Name"].firstMatch
        guard waitFor(name, 5) else { check(false, "Station editor opens"); return }
        name.tap(); name.typeText("Morning\n")
        // The sheet's show row comes after the sidebar's row for the same show in the element tree.
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", Self.showTitle))
        (isPad ? rows.allElementsBoundByIndex.last ?? rows.firstMatch : rows.firstMatch).tap()
        shot("17-station-editor")
        button("Save").tap()
        let station = buttonContaining("Morning")
        check(waitFor(station, 5), "Station saved and listed")
        shot("18-stations")
        sleep(2) // let the editor sheet finish dismissing
        station.tap()
        check(waitFor(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play Episode'")).firstMatch, 10), "Station shows episodes from its shows")
        shot("19-station-detail")
    }
}
