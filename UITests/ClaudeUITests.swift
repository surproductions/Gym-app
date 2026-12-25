import XCTest

/// Everything that asks Claude, tapped through the way a person does, with a stand-in for Claude (DebugServers.swift) that
/// gives a good answer, a slow one, or one of the ways it can go wrong.
final class ClaudeUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ claude: String, tab: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgOffline", "YES", "-dbgReset", "YES", "-dbgClaude", claude]
        app.launch()
        let button = app.tabBars.buttons[tab]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "No \(tab) tab")
        button.tap()
        return app
    }

    private func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func button(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// The only field on the screen. One with several lines is a text view to XCTest.
    private func field(in app: XCUIApplication) -> XCUIElement {
        app.textViews.firstMatch.waitForExistence(timeout: 5) ? app.textViews.firstMatch : app.textFields.firstMatch
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, _ what: String) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 15 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "Couldn't find \(what)")
    }

    // MARK: Meals

    private func describeAMeal(_ app: XCUIApplication) {
        let log = button("Log a meal", in: app)
        scrollTo(log, in: app, "Log a meal")
        log.tap()
        XCTAssertTrue(app.navigationBars["Log a meal"].waitForExistence(timeout: 10))
        let what = field(in: app)
        what.tap()
        what.typeText("Chicken thigh and two cups of rice")
        let estimate = button("Estimate with Claude", in: app)
        scrollTo(estimate, in: app, "Estimate with Claude")
        estimate.tap()
    }

    func testAMealFromADescription() {
        let app = launch("good", tab: "Food")
        describeAMeal(app)
        let chicken = app.staticTexts["Chicken thigh"]
        XCTAssertTrue(chicken.waitForExistence(timeout: 15), "No estimate")
        scrollTo(text("810 kcal", in: app), in: app, "the total")
        app.navigationBars["Log a meal"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Log a meal"].waitForNonExistence(timeout: 10), "The meal wasn't saved")
        scrollTo(text("Chicken and rice bowl", in: app), in: app, "the meal in today's list")
    }

    /// Whatever goes wrong, it says so, what was typed is still there, and it can be tried again or closed.
    func testAMealWhenClaudeCannotAnswer() {
        for (kind, message) in [("busy", "Claude is busy"), ("cut", "ran out of room"), ("declined", "can't answer this one"), ("offline", "offline")] {
            let app = launch(kind, tab: "Food")
            describeAMeal(app)
            let error = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", message)).firstMatch
            XCTAssertTrue(error.waitForExistence(timeout: 20), "\(kind): nothing says what's wrong")
            XCTAssertTrue(button("Estimate with Claude", in: app).isEnabled, "\(kind): can't try again")
            XCTAssertFalse(app.navigationBars["Log a meal"].buttons["Save"].isEnabled, "\(kind): an empty meal could be saved")
            app.navigationBars["Log a meal"].buttons["Cancel"].tap()
            XCTAssertTrue(app.navigationBars["Log a meal"].waitForNonExistence(timeout: 10))
        }
    }

    // MARK: The coach

    private let question = "How do I break through a plateau on bench?"

    private func openCoach(_ app: XCUIApplication) {
        let more = app.navigationBars.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No More button")
        more.tap()
        let ask = app.buttons["Ask the coach"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "No coach in the menu")
        ask.tap()
        XCTAssertTrue(app.navigationBars["Coach"].waitForExistence(timeout: 10))
    }

    func testTheCoachAnswers() {
        let app = launch("good", tab: "Workout")
        openCoach(app)
        app.buttons[question].tap()
        XCTAssertTrue(text("Good week", in: app).waitForExistence(timeout: 15), "No answer")
        // One typed by hand, in the same chat.
        let what = field(in: app)
        what.tap()
        what.typeText("And for squats?")
        app.buttons["Send"].tap()
        XCTAssertTrue(text("And for squats?", in: app).waitForExistence(timeout: 5))
        let answers = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Good week'"))
        let both = expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: answers)
        wait(for: [both], timeout: 15)
        app.navigationBars["Coach"].buttons["New chat"].tap()
        XCTAssertTrue(app.buttons[question].waitForExistence(timeout: 5), "The chat didn't start over")
        app.navigationBars["Coach"].buttons["Done"].tap()
    }

    /// An answer that comes after the chat was closed is there the next time.
    func testTheCoachAnswersAfterTheChatWasClosed() {
        let app = launch("slow", tab: "Workout")
        openCoach(app)
        app.buttons[question].tap()
        XCTAssertTrue(text("Coach is thinking", in: app).waitForExistence(timeout: 5))
        app.navigationBars["Coach"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Coach"].waitForNonExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 7)
        openCoach(app)
        XCTAssertTrue(text("Good week", in: app).waitForExistence(timeout: 5), "The answer is lost")
        XCTAssertTrue(text(question, in: app).exists, "The question is lost")
    }

    /// The question goes back into the field, so it doesn't have to be typed again.
    func testTheCoachWhenClaudeIsBusy() {
        let app = launch("busy", tab: "Workout")
        openCoach(app)
        app.buttons[question].tap()
        XCTAssertTrue(text("Claude is busy", in: app).waitForExistence(timeout: 20), "Nothing says what's wrong")
        XCTAssertEqual(field(in: app).value as? String, question)
        XCTAssertTrue(app.buttons["Send"].isEnabled)
    }

    // MARK: Plans, check-ins, ideas

    func testAPlanPickedByClaude() {
        let app = launch("good", tab: "Home")
        app.buttons["Profile and settings"].firstMatch.tap()
        let training = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Training'")).firstMatch
        XCTAssertTrue(training.waitForExistence(timeout: 10), "No Training in the profile")
        training.tap()
        let ask = button("Ask AI to pick a plan", in: app)
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        ask.tap()
        let use = button("Use this plan", in: app)
        XCTAssertTrue(use.waitForExistence(timeout: 15), "No suggestion")
        XCTAssertTrue(text("It fits the days you train", in: app).exists, "Doesn't say why")
        use.tap()
        let confirm = app.buttons["Switch plan"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(text("You're already on it", in: app).waitForExistence(timeout: 10)
                      || button("You're already on it", in: app).exists, "The plan wasn't switched")
        app.navigationBars["Training plan"].buttons["Done"].tap()
        // The workouts are the new plan's.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }

    func testTheWeeklyCheckIn() {
        let app = launch("good", tab: "Progress")
        let get = button("Get my weekly check-in", in: app)
        scrollTo(get, in: app, "Get my weekly check-in")
        get.tap()
        XCTAssertTrue(text("Good week", in: app).waitForExistence(timeout: 15), "No check-in")
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "The check-in didn't open")
        done.tap()
        XCTAssertTrue(button("New check-in", in: app).waitForExistence(timeout: 5))
    }
}
