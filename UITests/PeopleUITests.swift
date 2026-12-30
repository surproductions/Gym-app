import XCTest

/// More than one person in the app: adding someone, deleting them in the middle of their workout, and a name left empty.
final class PeopleUITests: AppUITestCase {

    private func openProfile(_ app: XCUIApplication) {
        app.buttons["Profile and settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 10), "Profile didn't open")
    }

    private func closeProfile(_ app: XCUIApplication) {
        app.navigationBars["Profile"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForNonExistence(timeout: 10), "Profile didn't close")
    }

    func testDeletingSomeoneInTheMiddleOfTheirWorkout() {
        let app = launch([], tab: "Workout")
        XCTAssertTrue(app.navigationBars["My workout"].waitForExistence(timeout: 10), "Nobody gave a name yet")
        openProfile(app)
        let add = app.textFields["Add a friend's name"].firstMatch
        scrollTo(add, in: app, "the field for a name")
        add.tap()
        add.typeText("Sam\n")
        let sam = app.buttons["Log for Sam"].firstMatch
        XCTAssertTrue(sam.waitForExistence(timeout: 5), "Sam wasn't added")
        sam.tap()
        closeProfile(app)

        XCTAssertTrue(app.navigationBars["Sam's workout"].waitForExistence(timeout: 10), "It isn't Sam's turn")
        let start = app.buttons["Start workout"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let finish = app.buttons["Finish workout"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 10), "Sam's workout didn't start")
        let log = app.buttons["Log set 1"].firstMatch
        scrollTo(log, in: app, "the first set")
        log.tap()

        openProfile(app)
        let row = app.cells.containing(NSPredicate(format: "label == 'Log for Sam'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let sure = app.buttons["Delete person and their history"].firstMatch
        if !sure.waitForExistence(timeout: 3) { app.buttons["Delete"].firstMatch.tap() }
        XCTAssertTrue(sure.waitForExistence(timeout: 5), "It doesn't ask first")
        sure.tap()
        XCTAssertTrue(sam.waitForNonExistence(timeout: 10), "Sam is still there")
        closeProfile(app)

        XCTAssertTrue(app.navigationBars["My workout"].waitForExistence(timeout: 10), "It isn't my turn again")
        // The list stays as far down as Sam's first set was, and what's above the screen isn't there for a test.
        for _ in 0..<4 where !start.exists { app.swipeDown() }
        XCTAssertTrue(start.waitForExistence(timeout: 10), "No workout to start")
        XCTAssertFalse(finish.exists, "Sam's workout goes on")
    }

    func testANameLeftEmptyComesBack() {
        let app = launch([], tab: "Home")
        openProfile(app)
        let name = app.textFields["Name"].firstMatch
        scrollTo(name, in: app, "the name")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "Robin")
        closeProfile(app)
        XCTAssertTrue(text(", Robin", in: app).waitForExistence(timeout: 10), "Home doesn't say the new name")

        openProfile(app)
        XCTAssertEqual(name.value as? String, "Robin")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
        closeProfile(app)
        XCTAssertTrue(text(", Robin", in: app).waitForExistence(timeout: 10), "The name is gone")
    }
}
