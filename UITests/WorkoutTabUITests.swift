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

    /// Swapping an exercise after logging a set of it: the workout can still be finished, and the set still counts.
    func testASetOfASwappedExerciseStillCounts() {
        let app = launch()
        openWorkoutTab(app)
        _ = logFirstSet(app)
        let swap = button(app, beginning: "Swap ")
        XCTAssertTrue(swap.waitForExistence(timeout: 5), "No Swap")
        var tries = 0
        while !swap.isHittable && tries < 6 { app.swipeDown(velocity: .slow); tries += 1 }
        swap.tap()
        let other = button(app, beginning: "Dumbbell bench press")
        XCTAssertTrue(other.waitForExistence(timeout: 10), "Nothing to swap for")
        other.tap()
        XCTAssertTrue(app.buttons["Swap Dumbbell bench press"].firstMatch.waitForExistence(timeout: 10), "It wasn't swapped")
        let finish = app.buttons["Finish workout"].firstMatch
        tries = 0
        while !finish.isHittable && tries < 6 { app.swipeDown(velocity: .slow); tries += 1 }
        XCTAssertTrue(finish.isEnabled, "One set was logged, so there's a workout to finish")
    }

    /// Earlier sets can be changed after later ones went in, by typing, and from the list of all of today's sets.
    func testTypingIntoAnEarlierSet() {
        let app = launch()
        openWorkoutTab(app)
        let first = logFirstSet(app)
        let second = app.buttons["Log set 2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10), "No second set")
        second.tap()
        let secondLine = button(app, beginning: "Edit set 2,")
        XCTAssertTrue(secondLine.waitForExistence(timeout: 10), "The second set wasn't logged")
        let untouched = secondLine.label

        XCTAssertTrue(first.isHittable, "Set 1 is out of reach")
        first.tap()
        let save = app.buttons["Save set 1"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "The first set didn't open")
        type("137.5", into: "Weight", app)
        type("11", into: "Reps", app)
        Gallery.shoot("Editing a set, keyboard up")
        XCTAssertTrue(save.isHittable, "The keyboard covers Save")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "Saving didn't close it")
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.contains("137.5") && reps(in: first.label) == 11, "It says \(first.label)")
        XCTAssertEqual(secondLine.label, untouched, "Another set changed too")

        // The list of all sets, at the bottom.
        let all = app.buttons["Edit today's sets"].firstMatch
        var tries = 0
        while !(all.exists && all.isHittable) && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(all.isHittable, "No list of today's sets")
        all.tap()
        XCTAssertTrue(app.navigationBars["Today's sets"].waitForExistence(timeout: 10), "The list didn't open")
        let rows = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit set 2,'"))
        guard let row = rows.allElementsBoundByIndex.last(where: \.isHittable) else { return XCTFail("Set 2 isn't in the list") }
        row.tap()
        let delete = app.buttons["Delete set 2"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10), "It didn't open from the list")
        delete.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Today's sets"].exists, "The list went away with the set")
        XCTAssertFalse(rows.allElementsBoundByIndex.contains { $0.isHittable }, "The deleted set is still in the list")
        Gallery.shoot("Today's sets after deleting one")
        app.navigationBars["Today's sets"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Today's sets"].waitForNonExistence(timeout: 10))
    }

    /// Replaces what's in the editor's field.
    private func type(_ text: String, into field: String, _ app: XCUIApplication) {
        guard let f = app.textFields.matching(identifier: field).allElementsBoundByIndex.last(where: \.isHittable) else {
            return XCTFail("No \(field) to type in")
        }
        f.tap()
        let old = f.value as? String ?? ""
        // From the end, wherever the tap put the cursor.
        f.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 1) + text)
        XCTAssertEqual(f.value as? String, text, "\(field) should read \(text)")
    }

    /// Targets typed in Food settings are kept however it's closed, and going to the Claude page and back loses nothing.
    func testFoodSettingsKeepWhatsTyped() {
        let app = launch()
        app.tabBars.buttons["Food"].tap()
        let open = app.buttons["Food settings"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let bar = app.navigationBars["Food settings"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "Food settings didn't open")
        type("2750", into: "Calories", app)
        app.swipeUp()
        let claude = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Claude AI'")).firstMatch
        XCTAssertTrue(claude.waitForExistence(timeout: 5), "No way to the Claude key")
        claude.tap()
        XCTAssertTrue(app.navigationBars["Claude AI"].waitForExistence(timeout: 10), "The Claude page didn't open")
        app.navigationBars["Claude AI"].buttons.firstMatch.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        // Pulled down instead of Done.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.98)), withVelocity: .fast, thenHoldForDuration: 0)
        if !bar.waitForNonExistence(timeout: 5) { bar.buttons["Done"].tap() }
        XCTAssertTrue(bar.waitForNonExistence(timeout: 10), "It didn't close")
        open.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["Calories"].firstMatch.value as? String, "2750", "The target wasn't kept")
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
