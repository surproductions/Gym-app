import XCTest

/// Drives the Workout tab's day rail, day card, folding exercises, the More menu and the set table the way a person
/// does, so a crash or freeze in any of them fails the build.
final class WorkoutTabUITests: AppUITestCase {

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // Same as the finish tests: no rest timer pop-ups, an empty app, the usual screens.
        app.launchArguments += ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgOffline", "YES", "-dbgReset", "YES"]
        for s in ["dbgNoResumeBar", "dbgNoSync", "dbgNoLive", "dbgNoSummary", "dbgNoHome"] {
            app.launchArguments += ["-\(s)", "NO"]
        }
        app.launch()
        return app
    }

    private func button(_ app: XCUIApplication, beginning text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    private func openWorkoutTab(_ app: XCUIApplication) {
        let tab = app.tabBars.buttons["Workout"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "No Workout tab")
        tab.tap()
        if !app.buttons["More"].waitForExistence(timeout: 20) {
            // Which it was: the tap that got lost, or a tab that doesn't come up.
            XCTFail("The Workout tab didn't open. It's \(tab.isSelected ? "" : "not ")selected, alerts: \(app.alerts.count), "
                + "texts: \(app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label))")
        }
    }

    /// Tapping a day on the rail shows that day's card; swiping the card moves to the next day.
    func testDayRailAndSwipe() {
        let app = launch()
        openWorkoutTab(app)
        let day3 = button(app, beginning: "Day 3,")
        XCTAssertTrue(day3.waitForExistence(timeout: 10), "No day rail")
        day3.tap()
        XCTAssertTrue(app.staticTexts["Day 3 of 5"].waitForExistence(timeout: 5), "The card didn't switch to day 3")
        XCTAssertTrue(app.staticTexts["Legs + Core"].exists)

        app.staticTexts["Legs + Core"].swipeLeft()
        XCTAssertTrue(app.staticTexts["Day 4 of 5"].waitForExistence(timeout: 5), "Swiping the card didn't move to day 4")
        app.staticTexts["Upper Strength"].swipeRight()
        XCTAssertTrue(app.staticTexts["Day 3 of 5"].waitForExistence(timeout: 5), "Swiping back didn't return to day 3")
    }

    /// Only the first exercise is open; Open all opens the rest, Fold all folds them, and the app keeps responding.
    func testFoldingExercises() {
        let app = launch()
        openWorkoutTab(app)
        let openAll = app.buttons["Open all"]
        XCTAssertTrue(openAll.waitForExistence(timeout: 10), "No Open all")
        // One set table is showing (the first exercise's), so one Log set 1 check.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Log set 1'")).count, 1)
        openAll.tap()
        let foldAll = app.buttons["Fold all"]
        XCTAssertTrue(foldAll.waitForExistence(timeout: 5), "Open all didn't open everything")
        foldAll.tap()
        XCTAssertTrue(app.buttons["Open all"].waitForExistence(timeout: 5), "Fold all didn't fold")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Log set 1'")).count, 0)
    }

    /// Typed reps go into the set that's logged with the check, and logging starts the workout.
    func testTypedRepsAreLogged() {
        let app = launch()
        openWorkoutTab(app)
        let reps = app.textFields["Reps"].firstMatch
        if !reps.waitForExistence(timeout: 10) {
            XCTFail("No reps field in the set table. Texts: \(app.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label))")
        }
        reps.tap()
        // Tapping selects the number, so typing replaces it (the deletes are harmless either way).
        reps.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "12")
        XCTAssertEqual(reps.value as? String, "12", "The reps field should read 12 after typing")
        let check = app.buttons["Log set 1"].firstMatch
        XCTAssertTrue(check.exists)
        check.tap()
        // The workout started (the live header's Finish)...
        XCTAssertTrue(app.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10), "Logging didn't start the workout")
        // ...and the logged set is 12 reps: its check says "Set 1, … × 12, done". Starting the workout swaps the day
        // card for the workout card, which moves the list, so look for it from the top down.
        let logged = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "× 12,")).firstMatch
        var tries = 0
        while !logged.waitForExistence(timeout: 2) && tries < 8 {
            if tries == 0 { app.swipeDown() } else { app.swipeUp() }
            tries += 1
        }
        XCTAssertTrue(logged.exists, "The typed 12 reps weren't logged")
    }

    /// The number of reps in a set's label ("Set 1, 135 lb × 8, done. …").
    private func reps(in label: String) -> Int? {
        label.components(separatedBy: "× ").last.flatMap { Int($0.prefix { $0.isNumber }) }
    }

    /// Logs the first set and gives back its line in the table.
    private func logFirstSet(_ app: XCUIApplication) -> XCUIElement {
        let check = app.buttons["Log set 1"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10), "No set to log")
        var tries = 0
        while !check.isHittable && tries < 6 { app.swipeUp(velocity: .slow); tries += 1 }
        check.tap()
        let line = button(app, beginning: "Edit set 1,")
        XCTAssertTrue(line.waitForExistence(timeout: 10), "The logged set can't be opened")
        tries = 0
        while !line.isHittable && tries < 6 {
            if tries < 3 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            tries += 1
        }
        return line
    }

    /// A finished set opens from its line, changes when it's saved, stays as it was when it isn't, and can be deleted.
    func testEditingAFinishedSet() {
        let app = launch()
        openWorkoutTab(app)
        let line = logFirstSet(app)
        guard let before = reps(in: line.label) else { return XCTFail("No reps in \(line.label)") }
        line.tap()
        let save = app.buttons["Save set 1"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "The set didn't open")
        app.buttons["More reps"].firstMatch.tap()
        app.buttons["More reps"].firstMatch.tap()
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "Saving didn't close it")
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        XCTAssertEqual(reps(in: line.label), before + 2, "The change wasn't saved")

        line.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10), "It didn't open again")
        app.buttons["Fewer reps"].firstMatch.tap()
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "It didn't close")
        XCTAssertEqual(reps(in: line.label), before + 2, "Closing it saved the change")

        line.tap()
        let delete = app.buttons["Delete set 1"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 10), "The set wasn't deleted")
        XCTAssertTrue(app.buttons["Log set 1"].firstMatch.waitForExistence(timeout: 5), "Set 1 can't be logged again")
    }

    /// The same from the full screen, on the set's chip.
    func testEditingASetInFullScreen() {
        let app = launch()
        openWorkoutTab(app)
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Start exercise'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "No way into the full screen")
        start.tap()
        let close = app.buttons["Close full screen"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "The full screen didn't open")
        let log = app.buttons.matching(NSPredicate(format: "label == 'Log set 1'"))
        XCTAssertTrue(log.firstMatch.waitForExistence(timeout: 5))
        var tries = 0
        while !log.allElementsBoundByIndex.contains(where: \.isHittable) && tries < 4 { app.swipeUp(velocity: .slow); tries += 1 }
        log.allElementsBoundByIndex.last { $0.isHittable }?.tap()
        let chip = button(app, beginning: "Edit set 1,")
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "The done set can't be opened")
        guard let before = reps(in: chip.label) else { return XCTFail("No reps in \(chip.label)") }
        chip.tap()
        let save = app.buttons["Save set 1"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "The set didn't open")
        let more = app.buttons.matching(NSPredicate(format: "label == 'More reps'")).allElementsBoundByIndex.last { $0.isHittable }
        more?.tap()
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "Saving didn't close it")
        XCTAssertEqual(reps(in: chip.label), before + 1, "The change wasn't saved")
        XCTAssertTrue(close.exists, "It left the full screen")
    }

    /// A workout started from further down, where the workout card comes in out of sight, still shows its clock: the
    /// small floating timer is there right away, and leaves once the card itself is back.
    func testTimerFloatsWhenStartedFurtherDown() {
        let app = launch()
        openWorkoutTab(app)
        let openAll = app.buttons["Open all"]
        XCTAssertTrue(openAll.waitForExistence(timeout: 10), "No Open all")
        openAll.tap()
        XCTAssertTrue(app.buttons["Fold all"].waitForExistence(timeout: 5), "Open all didn't open everything")
        let floating = app.descendants(matching: .any).matching(identifier: "Floating timer").firstMatch
        XCTAssertFalse(floating.exists, "A timer without a workout")
        app.swipeUp()
        app.swipeUp()
        // The first check that's on screen, whichever exercise it belongs to.
        let checks = app.buttons.matching(NSPredicate(format: "label == 'Log set 1'"))
        var tries = 0
        var check = checks.allElementsBoundByIndex.first { $0.isHittable }
        while check == nil && tries < 6 {
            app.swipeUp(velocity: .slow)
            check = checks.allElementsBoundByIndex.first { $0.isHittable }
            tries += 1
        }
        guard let check else { return XCTFail("No Log set 1 further down the list") }
        let dayCard = app.staticTexts["Day 1 of 5"]
        XCTAssertFalse(dayCard.exists && dayCard.isHittable, "The day card should have scrolled away")
        let before = check.frame
        check.tap()
        if !floating.waitForExistence(timeout: 10) {
            // What is there instead, for the log.
            let clock = app.staticTexts["Workout time"].firstMatch
            let finish = app.buttons.matching(NSPredicate(format: "label == 'Finish workout'")).count
            let first = checks.allElementsBoundByIndex.first { $0.isHittable }
            let clockAt = clock.exists ? "\(clock.frame)" : "none", firstAt = first.map { "\($0.frame)" } ?? "none"
            return XCTFail("The workout started, but its clock is nowhere on screen. Card's clock: \(clockAt), Finish: \(finish), "
                + "day card: \(dayCard.exists), first check: \(firstAt), tapped at \(before)")
        }
        tries = 0
        while floating.exists && tries < 10 {
            app.swipeDown()
            tries += 1
        }
        XCTAssertTrue(floating.waitForNonExistence(timeout: 5), "The floating timer stayed beside the workout card")
        XCTAssertTrue(app.staticTexts["Workout time"].firstMatch.waitForExistence(timeout: 5), "No clock in the workout card")
    }

    /// A few sets and nothing ticked off yet is a workout too: it could only be thrown away.
    func testFinishingWithOnlyASetLogged() {
        let app = launch()
        openWorkoutTab(app)
        let start = app.buttons["Start workout"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let finish = app.buttons["Finish workout"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 10), "The workout didn't start")
        XCTAssertFalse(finish.isEnabled, "There's nothing to finish")
        let check = app.buttons["Log set 1"].firstMatch
        var tries = 0
        while !(check.exists && check.isHittable) && tries < 6 { app.swipeUp(velocity: .slow); tries += 1 }
        check.tap()
        XCTAssertTrue(app.buttons["Log set 2"].firstMatch.waitForExistence(timeout: 5), "The set wasn't logged")
        XCTAssertTrue(finish.isEnabled, "It can only be thrown away")
        finish.tap()
        // It asks first, with a button of the same name.
        XCTAssertTrue(app.staticTexts["Finish this workout?"].waitForExistence(timeout: 5), "It doesn't ask first")
        let same = NSPredicate(format: "label == 'Finish workout'")
        let inFront = [app.sheets, app.popovers, app.alerts].map { $0.buttons.matching(same).firstMatch }.first { $0.exists }
        (inFront ?? app.buttons.matching(same).allElementsBoundByIndex.last { $0.isHittable })?.tap()
        XCTAssertTrue(app.staticTexts["Workout Complete"].waitForExistence(timeout: 15), "It didn't finish")
    }

    /// The More menu opens each of its pages and they close again.
    func testMoreMenu() {
        let app = launch()
        openWorkoutTab(app)
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No More menu")
        more.tap()
        let cal = app.buttons["Calisthenics"]
        XCTAssertTrue(cal.waitForExistence(timeout: 5), "No Calisthenics in the menu")
        cal.tap()
        let calBar = app.navigationBars["Calisthenics"]
        XCTAssertTrue(calBar.waitForExistence(timeout: 10), "Calisthenics didn't open")
        calBar.buttons.firstMatch.tap()   // back
        XCTAssertTrue(calBar.waitForNonExistence(timeout: 10), "Couldn't go back from Calisthenics")

        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        let options = app.buttons["Workout options"]
        XCTAssertTrue(options.waitForExistence(timeout: 5), "No Workout options in the menu")
        options.tap()
        let optionsBar = app.navigationBars["Workout options"]
        XCTAssertTrue(optionsBar.waitForExistence(timeout: 10), "Workout options didn't open")
        // Close the sheet (its Done button, or a swipe down) and the Workout tab answers again.
        let done = optionsBar.buttons["Done"]
        if done.exists { done.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(optionsBar.waitForNonExistence(timeout: 10), "Workout options didn't close")
        XCTAssertTrue(app.buttons["Open all"].waitForExistence(timeout: 10), "The Workout tab stopped responding")
    }
}
