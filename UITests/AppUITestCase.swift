import XCTest

/// Starts the app empty, without the internet, and finds things in it the way a person does: by what they say.
class AppUITestCase: XCTestCase {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
        // A slow Mac needs longer than the usual 3 minutes for the long ones.
        executionTimeAllowance = 600
    }

    /// What was on the screen when it failed.
    override func record(_ issue: XCTIssue) {
        Gallery.shoot("Failed: \(name)")
        super.record(issue)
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
        // Half a small iPhone's screen at a time, so nothing is passed by, starting above where a keyboard would be.
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 25 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)),
                       withVelocity: .default, thenHoldForDuration: 0.1)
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

    /// Starts sharing with the sample friends, from Home.
    func startSharing(_ server: String) -> XCUIApplication {
        let app = launch(["-dbgFriends", server], tab: "Home")
        let start = button("Start sharing", in: app)
        scrollTo(start, in: app, "Start sharing")
        start.tap()
        let sheet = app.navigationBars["Share with friends"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let name = app.textFields["Name friends will see"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertFalse(sheet.buttons["Start"].isEnabled, "Friends would see someone without a name")
        name.tap()
        name.typeText("Alex")
        sheet.buttons["Start"].tap()
        allowNotifications()
        XCTAssertTrue(button("Recap", in: app).waitForExistence(timeout: 15), "No friends")
        return app
    }

    /// Profile, then these pages one after another. (Home must be open, at the top.)
    func openProfile(_ pages: [String], in app: XCUIApplication) {
        let me = app.buttons["Profile and settings"].firstMatch
        XCTAssertTrue(me.waitForExistence(timeout: 30), "No profile picture")
        me.tap()
        // A simulator that was just made can take long over the first tap. Still nothing: say whether another tap helps.
        if !app.navigationBars["Profile"].waitForExistence(timeout: 30) {
            print("PROBE Profile didn't open. Its button: \(me.debugDescription.prefix(300)), can be tapped: \(me.isHittable)")
            me.tap()
            let opened = app.navigationBars["Profile"].waitForExistence(timeout: 30)
            XCTFail("Profile didn't open; tapping again \(opened ? "worked" : "didn't help")")
        }
        for page in pages {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", page)).firstMatch
            scrollTo(row, in: app, page)
            row.tap()
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 10), "\(page) didn't open")
        }
    }

    /// Says yes when iOS asks whether the app may send notifications.
    func allowNotifications() {
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 8) { alert.buttons["Allow"].tap() }
    }
}
