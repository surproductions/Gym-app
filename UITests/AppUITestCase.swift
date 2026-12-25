import XCTest

/// Starts the app empty, without the internet, and finds things in it the way a person does: by what they say.
class AppUITestCase: XCTestCase {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
    }

    /// `arguments` pick who answers instead of the real servers (see DebugServers.swift).
    func launch(_ arguments: [String], tab: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgOffline", "YES", "-dbgReset", "YES"] + arguments
        app.launch()
        let button = app.tabBars.buttons[tab]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "No \(tab) tab")
        button.tap()
        return app
    }

    func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    func button(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// The only field on the screen. One with several lines is a text view to XCTest.
    func field(in app: XCUIApplication) -> XCUIElement {
        app.textViews.firstMatch.waitForExistence(timeout: 5) ? app.textViews.firstMatch : app.textFields.firstMatch
    }

    func scrollTo(_ element: XCUIElement, in app: XCUIApplication, _ what: String) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 15 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "Couldn't find \(what)")
    }

    /// Flips a switch: a tap in the middle of its row does nothing.
    func flip(_ label: String, in app: XCUIApplication) {
        let row = app.switches[label].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "No switch for \(label)")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func waitFor(_ label: String, toBe value: String, in app: XCUIApplication, _ message: String) {
        let now = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: app.switches[label].firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [now], timeout: 10), .completed, message)
    }

    /// Says yes when iOS asks whether the app may send notifications.
    func allowNotifications() {
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 8) { alert.buttons["Allow"].tap() }
    }
}
