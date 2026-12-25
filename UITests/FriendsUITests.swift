import XCTest

/// Sharing with friends, from starting it to stopping it, with a stand-in for the server and its sample friends
/// (DebugServers.swift).
final class FriendsUITests: AppUITestCase {

    private func startSharing(_ server: String) -> XCUIApplication {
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

    func testFriendsFromStartToStop() {
        let app = startSharing("good")
        let accept = app.buttons["Accept"].firstMatch
        scrollTo(accept, in: app, "Priya's request")
        accept.tap()
        XCTAssertTrue(accept.waitForNonExistence(timeout: 10), "The request is still there")

        // A friend: a nudge and a cheer.
        let sam = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sam' AND label CONTAINS 'At the gym'")).firstMatch
        scrollTo(sam, in: app, "Sam")
        sam.tap()
        XCTAssertTrue(app.navigationBars["Sam"].waitForExistence(timeout: 10))
        let nudge = app.buttons["Nudge"].firstMatch
        scrollTo(nudge, in: app, "a nudge")
        nudge.tap()
        XCTAssertTrue(app.buttons["Sent"].firstMatch.waitForExistence(timeout: 10), "The nudge wasn't sent")
        let cheer = button("Keep it up!", in: app)
        scrollTo(cheer, in: app, "the cheers")
        cheer.tap()
        XCTAssertTrue(text("Sent 🔥 to Sam", in: app).waitForExistence(timeout: 10), "The cheer wasn't sent")
        app.navigationBars["Sam"].buttons.firstMatch.tap()

        // One more friend, by code.
        let add = button("Add a friend", in: app)
        scrollTo(add, in: app, "Add a friend")
        add.tap()
        let code = app.alerts["Add a friend"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.textFields.firstMatch.typeText("sam 123")
        code.buttons["Add"].tap()
        let answer = app.alerts["You're already friends."]
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "No answer about the code")
        answer.buttons["OK"].tap()

        // What they see: off stays off.
        openPrivacy(app)
        flip("Food and water", in: app)
        waitFor("Food and water", toBe: "0", in: app, "It can't be turned off")
        app.navigationBars.buttons.firstMatch.tap()
        openPrivacy(app)
        waitFor("Food and water", toBe: "0", in: app, "It turned itself on again")

        let stop = button("Stop sharing and delete", in: app)
        scrollTo(stop, in: app, "Stop sharing")
        stop.tap()
        let sure = app.buttons["Stop sharing"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5))
        sure.tap()
        XCTAssertTrue(button("Start sharing", in: app).waitForExistence(timeout: 10), "Still sharing")
    }

    private func openPrivacy(_ app: XCUIApplication) {
        let see = button("What friends see", in: app)
        scrollTo(see, in: app, "What friends see")
        see.tap()
        XCTAssertTrue(app.switches["Food and water"].waitForExistence(timeout: 10))
    }

    /// The switches must say what friends really see, not what was tapped.
    func testChangingWhatFriendsSeeWithoutAConnection() {
        let app = startSharing("dropped")
        openPrivacy(app)
        flip("Food and water", in: app)
        XCTAssertTrue(text("That wasn't changed", in: app).waitForExistence(timeout: 10), "Nothing says it didn't work")
        waitFor("Food and water", toBe: "1", in: app, "It says food is hidden, and it isn't")
        let stop = button("Stop sharing and delete", in: app)
        scrollTo(stop, in: app, "Stop sharing")
        stop.tap()
        app.buttons["Stop sharing"].firstMatch.tap()
        // Still here: the server hasn't deleted anything.
        XCTAssertTrue(app.switches["Food and water"].waitForExistence(timeout: 5))
        waitFor("Food and water", toBe: "1", in: app, "It looks as if sharing stopped")
    }
}
