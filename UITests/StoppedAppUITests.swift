import XCTest

/// The app being stopped in the middle of things, without a warning: iOS needs the memory, or it crashes.
final class StoppedAppUITests: AppUITestCase {

    private func launch(empty: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgOffline", "YES", "-dbgReset", empty ? "YES" : "NO"]
        app.launch()
        let tab = app.tabBars.buttons["Workout"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "No Workout tab")
        tab.tap()
        return app
    }

    /// A set is kept from the moment it's logged. The "stopped" check (Tools/probe) tries other moments.
    func testALoggedSetIsStillThereAfterTheAppIsStopped() {
        let app = launch(empty: true)
        let check = app.buttons["Log set 1"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10), "No Log set 1")
        check.tap()
        Thread.sleep(forTimeInterval: Double(ProcessInfo.processInfo.environment["STOP_AFTER"] ?? "") ?? 0.5)
        app.terminate()

        let again = launch(empty: false)
        XCTAssertTrue(again.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10), "The workout is gone")
        // The set's check reads "Set 1, … × 8, done".
        let logged = again.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1,' AND label CONTAINS 'done'")).firstMatch
        var tries = 0
        while !logged.waitForExistence(timeout: 2) && tries < 6 {
            again.swipeUp()
            tries += 1
        }
        XCTAssertTrue(logged.exists, "The set is gone")
    }

    /// The same for a set that was changed: it comes back as it was saved, once.
    func testAChangedSetIsStillThereAfterTheAppIsStopped() {
        let app = launch(empty: true)
        let check = app.buttons["Log set 1"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10), "No Log set 1")
        check.tap()
        let line = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit set 1,'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "The set wasn't logged")
        // Long enough for the logged set itself to be saved.
        Thread.sleep(forTimeInterval: 3)
        line.tap()
        let save = app.buttons["Save set 1"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "The set didn't open")
        for _ in 0..<3 { app.buttons["More reps"].firstMatch.tap() }
        let reps = app.textFields.matching(identifier: "Reps").allElementsBoundByIndex.last(where: \.isHittable)?.value as? String ?? "?"
        save.tap()
        Thread.sleep(forTimeInterval: Double(ProcessInfo.processInfo.environment["STOP_AFTER"] ?? "") ?? 0.5)
        app.terminate()

        let again = launch(empty: false)
        XCTAssertTrue(again.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10), "The workout is gone")
        let kept = again.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit set 1,'"))
        var tries = 0
        while !kept.firstMatch.waitForExistence(timeout: 2) && tries < 6 {
            again.swipeUp()
            tries += 1
        }
        XCTAssertTrue(kept.firstMatch.exists, "The set is gone")
        XCTAssertTrue(kept.firstMatch.label.hasSuffix("× \(reps)"), "Changed to \(reps) reps, but it says \(kept.firstMatch.label)")
        XCTAssertEqual(kept.count, 1)
    }
}
