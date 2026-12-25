import XCTest

/// Opening a backup from the Files app, wherever someone is in the app. Settings says to do it that way, so Settings is often
/// what's open. (`-dbgOpenFile` plays the Files app: see FakeFiles in DebugServers.swift.)
final class BackupUITests: AppUITestCase {

    /// To another app, and back with a file.
    private func comeBackWithAFile(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        app.activate()
    }

    private func question(_ app: XCUIApplication) -> XCUIElement { app.staticTexts["Restore this backup?"].firstMatch }

    /// The last thing on top that says this: a screen underneath can have a button with the same words.
    private func tapOnTop(_ label: String, in app: XCUIApplication) {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", label))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 10), "No \(label)")
        let top = all.allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(top, "\(label) can't be tapped")
        top?.tap()
    }

    private func restore(_ app: XCUIApplication) {
        tapOnTop("Restore", in: app)
        allowNotifications()   // its reminders are on
        XCTAssertTrue(app.staticTexts["Everything's back"].waitForExistence(timeout: 10), "It wasn't restored")
        XCTAssertTrue(text("1 workout and 1 weight log, 1 saved meal", in: app).exists)
    }

    private func checkItsAllThere(_ app: XCUIApplication) {
        app.tabBars.buttons["Food"].tap()
        let oats = button("Overnight oats", in: app)
        scrollTo(oats, in: app, "the saved meal")
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(text("kg", in: app).waitForExistence(timeout: 10), "The backup is from someone using kilograms")
        app.tabBars.buttons["Workout"].tap()
        XCTAssertTrue(app.navigationBars["Alex's workout"].waitForExistence(timeout: 10), "It isn't Alex's app")
    }

    func testOpeningABackup() {
        let app = launch(["-dbgOpenFile", "YES"], tab: "Home")
        comeBackWithAFile(app)
        XCTAssertTrue(question(app).waitForExistence(timeout: 15), "Nothing happened with the file")
        tapOnTop("Cancel", in: app)
        XCTAssertTrue(question(app).waitForNonExistence(timeout: 10))
        comeBackWithAFile(app)
        XCTAssertTrue(question(app).waitForExistence(timeout: 15), "Nothing happened the second time")
        restore(app)
        tapOnTop("Open Gym Log", in: app)
        checkItsAllThere(app)
    }

    func testOpeningABackupWhileSettingsIsOpen() {
        let app = launch(["-dbgOpenFile", "YES"], tab: "Home")
        app.buttons["Profile and settings"].firstMatch.tap()
        for page in ["Settings", "Backup"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", page)).firstMatch
            scrollTo(row, in: app, page)
            row.tap()
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 10), "\(page) didn't open")
        }
        comeBackWithAFile(app)
        XCTAssertTrue(question(app).waitForExistence(timeout: 15), "Nothing happened with the file")
        restore(app)
        tapOnTop("Done", in: app)
        XCTAssertTrue(app.staticTexts["Everything's back"].waitForNonExistence(timeout: 10), "It didn't close")
        XCTAssertTrue(app.navigationBars["Backup"].exists, "Settings should still be where it was")
        app.navigationBars["Backup"].buttons.firstMatch.tap()
        app.navigationBars["Settings"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 10))
        app.navigationBars["Profile"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForNonExistence(timeout: 10))
        checkItsAllThere(app)
    }
}
