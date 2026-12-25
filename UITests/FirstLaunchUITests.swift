import XCTest

/// Someone new: all of setup by hand, the first workout, and everything still there the next time. The other tests start
/// past setup. Tools/probe/release.sh runs this (with CHECK=release) on the app the way it's given out, on an iPhone that
/// has never had it: optimized, without any of the switches for tests.
final class FirstLaunchUITests: AppUITestCase {
    private var asGivenOut: Bool { ProcessInfo.processInfo.environment["CHECK"] == "release" }

    private func open(_ app: XCUIApplication, setup: Bool) {
        if setup && !asGivenOut {
            // Other tests may have used the app before: empty it first.
            _ = launch([], tab: "Home")
            app.terminate()
        }
        // Arguments count over what's saved, so this is setup again.
        app.launchArguments = asGivenOut ? []
            : ["-dbgOffline", "YES", "-dbgReset", "NO"] + (setup ? ["-onboardingDone", "NO", "-onboardingInProgress", "YES"] : [])
        app.launch()
    }

    private func next(_ app: XCUIApplication, _ label: String = "Continue") {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No \(label)")
        // The page slides in.
        let ready = expectation(for: NSPredicate(format: "isHittable == true AND isEnabled == true"), evaluatedWith: button)
        if XCTWaiter().wait(for: [ready], timeout: 30) != .completed {
            // What a finger would do there, and what's around it, to tell the app's fault from XCTest's.
            print("PROBE \(label): enabled \(button.isEnabled), \(button.frame) in \(app.frame)")
            print(app.debugDescription.split(separator: "\n").map { "PROBE   \($0)" }.joined(separator: "\n"))
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 2)
            print("PROBE after a tap there: \(label) is \(app.buttons[label].firstMatch.exists ? "still there" : "gone, so it worked")")
            XCTFail("\(label) can't be tapped")
        }
        Thread.sleep(forTimeInterval: 0.7)
        button.tap()
    }

    private func page(_ title: String, _ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10), "“\(title)” didn't come up")
        Thread.sleep(forTimeInterval: 1)
        Gallery.shoot("Setup: \(title)")
    }

    func testSettingUpAndTheFirstWorkout() {
        let app = XCUIApplication()
        open(app, setup: true)
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 30), "Setup didn't come up")
        page("Gym Log", app)
        next(app, "Get started")

        page("What should we call you?", app)
        XCTAssertFalse(app.buttons["Continue"].firstMatch.isEnabled, "There's no name yet")
        let name = app.textFields["Your name"].firstMatch
        name.tap()
        name.typeText("Alex")
        next(app)

        // 80, typed before noticing it says pounds. Then a goal, and the weight once more.
        page("Your weight", app)
        let weight = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Tap to type a weight'"))
        app.buttons["Lose"].firstMatch.tap()
        XCTAssertTrue(app.buttons["160 pounds. Tap to type a weight"].waitForExistence(timeout: 5), "The goal doesn't follow the weight")
        weight.firstMatch.tap()
        app.textFields.firstMatch.typeText("80")
        app.buttons["Kilograms (kg)"].firstMatch.tap()
        let done = app.buttons["Done"].firstMatch
        if done.exists { done.tap() }
        XCTAssertTrue(app.buttons["80 kilograms. Tap to type a weight"].waitForExistence(timeout: 5), "It isn't 80 kg")
        XCTAssertTrue(app.buttons["75 kilograms. Tap to type a weight"].waitForExistence(timeout: 5), "The goal should be 5 kg less")
        Gallery.shoot("Setup: weight and goal in kg")
        next(app)

        page("How tall are you?", app)
        next(app)
        page("A bit about you", app)
        next(app)
        page("Pick a program", app)
        app.buttons["3 days a week"].firstMatch.tap()
        next(app)
        page("Your daily targets", app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'under what you burn'")).firstMatch.exists,
                      "The targets aren't for losing weight")
        next(app)

        XCTAssertTrue(app.staticTexts["Quick tour"].waitForExistence(timeout: 10))
        var pages = 0
        while app.buttons["Next"].firstMatch.waitForExistence(timeout: 2) && pages < 12 {
            Gallery.shoot("Setup: tour \(pages + 1)")
            next(app, "Next")
            pages += 1
        }
        next(app)
        page("You're all set, Alex", app)
        XCTAssertTrue(app.staticTexts["80 kg"].exists, "Another weight than the one on the screen")
        XCTAssertTrue(app.staticTexts["Lose to 75 kg"].exists)
        next(app, "Start training")

        // Setup is over: the first workout.
        let workout = app.tabBars.buttons["Workout"]
        XCTAssertTrue(workout.waitForExistence(timeout: 15), "The app didn't come up after setup")
        Thread.sleep(forTimeInterval: 1.5)
        Gallery.shoot("The first time on Home")
        workout.tap()
        XCTAssertTrue(app.navigationBars["Alex's workout"].waitForExistence(timeout: 10))
        let log = app.buttons["Log set 1"].firstMatch
        scrollTo(log, in: app, "the first set")
        log.tap()
        allowNotifications()
        let skip = app.buttons["Skip rest"].firstMatch
        if skip.waitForExistence(timeout: 5) {
            Gallery.shoot("The first rest")
            skip.tap()
            XCTAssertTrue(skip.waitForNonExistence(timeout: 10))
        }
        XCTAssertTrue(app.buttons["Log set 2"].firstMatch.waitForExistence(timeout: 10), "The set wasn't logged")
        Gallery.shoot("The first set")
        // It's saved a moment later.
        Thread.sleep(forTimeInterval: 3)

        app.terminate()
        open(app, setup: false)
        XCTAssertTrue(workout.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Get started"].exists, "Setup again")
        workout.tap()
        XCTAssertTrue(app.navigationBars["Alex's workout"].waitForExistence(timeout: 10), "The name is gone")
        XCTAssertTrue(app.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10), "The workout is gone")
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.navigationBars["Progress"].waitForExistence(timeout: 10))
        // Below the charts of a workout or two.
        scrollTo(app.staticTexts["80 kg"].firstMatch, in: app, "the weight from setup")
        Gallery.shoot("Progress on the first day")
    }

    func testSkippingSetup() {
        let app = XCUIApplication()
        open(app, setup: true)
        next(app, "I've used Gym Log before")
        XCTAssertTrue(button("Import a backup file", in: app).waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        Gallery.shoot("Setup: bringing back a backup")
        next(app, "Skip for now")
        for tab in ["Home", "Workout", "Progress", "Food", "Calendar"] {
            XCTAssertTrue(app.tabBars.buttons[tab].waitForExistence(timeout: 15))
            app.tabBars.buttons[tab].tap()
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(app.state, .runningForeground, "\(tab) stops the app")
        }
    }
}
