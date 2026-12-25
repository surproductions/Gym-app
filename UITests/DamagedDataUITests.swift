import XCTest

/// The app can't open what's saved: it says so, trying again changes nothing, and starting fresh gives a working app.
/// (`-dbgDamagedData` gives it a damaged file of its own: see FakeDatabase in DebugServers.swift.)
final class DamagedDataUITests: AppUITestCase {

    func testStartingFresh() {
        let app = XCUIApplication()
        app.launchArguments = ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgOffline", "YES", "-dbgReset", "YES",
                               "-dbgDamagedData", "YES"]
        app.launch()
        let title = app.staticTexts["Gym Log can't open your data"]
        XCTAssertTrue(title.waitForExistence(timeout: 30), "It doesn't say what's wrong")
        Gallery.shoot("Data that can't be opened")
        app.buttons["Try again"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(title.exists, "It's still damaged")

        // Changing one's mind first.
        let fresh = app.buttons.matching(NSPredicate(format: "label == 'Start fresh'"))
        fresh.firstMatch.tap()
        XCTAssertTrue(text("Start with an empty app?", in: app).waitForExistence(timeout: 5), "It should ask first")
        Gallery.shoot("Start with an empty app")
        // iOS 26 shows this as a pop-up without Cancel: a tap next to it closes it.
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists, cancel.isHittable { cancel.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        XCTAssertTrue(text("Start with an empty app?", in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(title.exists, "Nothing should have happened yet")

        fresh.firstMatch.tap()
        XCTAssertTrue(text("Start with an empty app?", in: app).waitForExistence(timeout: 5))
        // The one in the question, not the one under it.
        fresh.allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20), "The app didn't start again")
        for tab in ["Workout", "Progress", "Food", "Calendar", "Home"] {
            app.tabBars.buttons[tab].tap()
            Thread.sleep(forTimeInterval: 1)
        }
        // Away and back, which opens the data again.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        XCTAssertFalse(title.exists)
        Gallery.shoot("After starting fresh")
    }
}
