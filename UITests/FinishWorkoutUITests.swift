import XCTest

/// Taps through a workout the way a person does and makes sure finishing it never freezes the app:
/// Workout tab → log a set → mark everything done → Complete workout (or Finish workout) → Workout Complete.
final class FinishWorkoutUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ switches: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // No rest timer, so no notification permission pop-up gets in the way; start from an empty app.
        app.launchArguments += ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgReset", "YES"]
        for s in ["dbgNoResumeBar", "dbgNoSync", "dbgNoLive", "dbgNoSummary", "dbgNoHome"] {
            app.launchArguments += ["-\(s)", switches.contains(s) ? "YES" : "NO"]
        }
        app.launch()
        return app
    }

    private func button(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 20 {
            app.swipeUp()
            tries += 1
        }
    }

    /// Starts a workout by logging one set, then ticks off every exercise.
    private func startAndMarkAllDone(_ app: XCUIApplication) {
        let workoutTab = app.tabBars.buttons["Workout"]
        XCTAssertTrue(workoutTab.waitForExistence(timeout: 20))
        workoutTab.tap()
        let log = app.buttons.matching(NSPredicate(format: "label ENDSWITH[c] 'Log' OR label CONTAINS[c] 'Log set'")).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 10), "No Log button on the Workout tab")
        log.tap()
        let markAll = button(app, containing: "Mark all exercises done")
        scrollTo(markAll, in: app)
        XCTAssertTrue(markAll.exists, "Couldn't find Mark all exercises done")
        markAll.tap()
    }

    private func assertWorkoutComplete(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Workout Complete"].waitForExistence(timeout: 15),
                      "Workout Complete didn't show (the app may have frozen)")
        // Still responsive: the weigh-in can be skipped and the screen closed.
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 8) { skip.tap() }
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        done.tap()
        // Still responding after closing: the summary is gone and the Workout tab answers.
        XCTAssertTrue(app.staticTexts["Workout Complete"].waitForNonExistence(timeout: 10), "Workout Complete didn't close")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10), "The app stopped responding after closing")
    }

    func testCompleteWorkoutFromAllDoneScreen() {
        let app = launch()
        startAndMarkAllDone(app)
        let complete = button(app, containing: "Complete workout")
        XCTAssertTrue(complete.waitForExistence(timeout: 10), "The all-done screen didn't come up")
        complete.tap()
        assertWorkoutComplete(app)
    }

    /// Finish with one suspect switched off at a time: whichever stops the freeze points at the cause.
    private func finishInList(_ switches: [String]) {
        let app = launch(switches)
        startAndMarkAllDone(app)
        let notYet = button(app, containing: "Not yet")
        if notYet.waitForExistence(timeout: 10) { notYet.tap() }
        let finish = button(app, containing: "Finish workout")
        scrollTo(finish, in: app)
        XCTAssertTrue(finish.exists, "Couldn't find Finish workout")
        finish.tap()
        if switches.contains("dbgNoSummary") {
            XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20), "Froze with \(switches)")
            app.tabBars.buttons["Home"].tap()
            XCTAssertTrue(app.tabBars.buttons["Workout"].waitForExistence(timeout: 20), "Froze with \(switches)")
        } else {
            XCTAssertTrue(app.staticTexts["Workout Complete"].waitForExistence(timeout: 20), "Froze with \(switches)")
        }
    }

    /// The full-screen exercise mode opens, logs a set and closes without freezing.
    func testFullScreenExerciseOpensAndLogs() {
        let app = launch()
        let workoutTab = app.tabBars.buttons["Workout"]
        XCTAssertTrue(workoutTab.waitForExistence(timeout: 20))
        workoutTab.tap()
        let start = button(app, containing: "Start exercise")
        XCTAssertTrue(start.waitForExistence(timeout: 10), "No Start exercise button")
        start.tap()
        let logSet = button(app, containing: "Log set")
        XCTAssertTrue(logSet.waitForExistence(timeout: 15), "Full-screen mode didn't open (the app may have frozen)")
        logSet.tap()
        let close = app.buttons["Close full screen"]
        XCTAssertTrue(close.waitForExistence(timeout: 15), "The app stopped responding after logging a set")
        close.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 15))
    }

    /// Log weight from the Progress tab opens and saves without freezing.
    func testLogWeightFromProgress() {
        let app = launch()
        let progress = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 20))
        progress.tap()
        let log = button(app, containing: "Log body weight")
        scrollTo(log, in: app)
        XCTAssertTrue(log.exists, "No Log weight button on Progress")
        log.tap()
        let save = button(app, containing: "Save weight")
        XCTAssertTrue(save.waitForExistence(timeout: 15), "Body weight screen didn't open (the app may have frozen)")
        save.tap()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), "The app stopped responding after saving")
        done.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "Body weight screen didn't close")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 15))
    }

    func testFinishWorkoutButtonInList() {
        let app = launch()
        startAndMarkAllDone(app)
        let notYet = button(app, containing: "Not yet")
        if notYet.waitForExistence(timeout: 10) { notYet.tap() }
        let finish = button(app, containing: "Finish workout")
        scrollTo(finish, in: app)
        XCTAssertTrue(finish.exists, "Couldn't find Finish workout")
        finish.tap()
        assertWorkoutComplete(app)
    }
}
