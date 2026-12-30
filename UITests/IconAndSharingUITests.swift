import XCTest

/// The app's icon, which iOS changes (and says so itself), and what opens iOS's share sheet.
final class IconAndSharingUITests: AppUITestCase {

    /// iOS's own message about the icon, when it shows one: some versions of the simulator don't. It belongs to the app on
    /// some versions and to the home screen on others. Whether the icon changed is what the app says afterwards.
    private func iconMessage(_ app: XCUIApplication) {
        for _ in 0..<10 {
            for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.exists {
                alert.buttons["OK"].firstMatch.tap()
                XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        Gallery.shoot("No message about the icon")
    }

    /// iOS 26.1 to 26.3 can get stuck and refuse every new icon until the iPhone is restarted. There, the app has to say so.
    /// Anywhere else the icon has to change.
    private func iOSRefused(_ app: XCUIApplication) -> Bool {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        guard v.majorVersion == 26, (1...3).contains(v.minorVersion), text("Couldn't change the icon", in: app).exists else { return false }
        Gallery.shoot("iOS refused the icon")
        print("PROBE iOS \(v.majorVersion).\(v.minorVersion) refused the icon, and the app says so")
        return true
    }

    func testChangingTheAppIcon() {
        let app = launch([], tab: "Home")
        openProfile(["Settings", "Appearance", "App icon"], in: app)
        XCTAssertTrue(app.staticTexts["Your icon"].waitForExistence(timeout: 5), "It should start at the icon in use")
        XCTAssertTrue(app.staticTexts["Classic"].exists)

        app.scrollViews.firstMatch.swipeLeft(velocity: .slow)
        let use = app.buttons["Use this icon"].firstMatch
        XCTAssertTrue(use.waitForExistence(timeout: 5), "Swiping didn't get to another icon")
        Gallery.shoot("App icons")
        use.tap()
        iconMessage(app)
        // iOS sometimes refuses at first, and the app keeps trying for 15 seconds.
        let changed = app.staticTexts["Your icon"].waitForExistence(timeout: 25)
        XCTAssertTrue(changed || iOSRefused(app), "The new icon isn't marked as the one in use")
        XCTAssertNotEqual(changed, text("Couldn't change", in: app).exists, "It has to say one or the other")
        app.navigationBars["App icon"].buttons.firstMatch.tap()

        // A theme brings its own icon along, and the list says so right away.
        let theme = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Theme'")).firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        theme.tap()
        XCTAssertTrue(app.navigationBars["Theme"].waitForExistence(timeout: 10))
        let toggle = app.switches["Change the app icon to match"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        // The page underneath has a row for the icon as well: the one on top is the one that can be tapped.
        func icon() -> String {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'App icon'")).allElementsBoundByIndex.last { $0.isHittable }?.label ?? "nothing"
        }
        // Back to the first rows in short, slow steps: a whole swipe at the top closes the window.
        func toTheTop() {
            for _ in 0..<25 where icon() == "nothing" {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            Thread.sleep(forTimeInterval: 1)
        }
        let page = app.navigationBars["Theme"]
        let mono = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mono'")).firstMatch
        scrollTo(mono, in: app, "the Mono theme")
        mono.tap()
        iconMessage(app)
        XCTAssertTrue(page.exists, "Picking a theme closed the page")
        toTheTop()
        XCTAssertTrue(page.exists, "Scrolling back up closed the page")
        for _ in 0..<25 where !icon().contains("Mono") && !text("Couldn't change", in: app).exists { Thread.sleep(forTimeInterval: 1) }
        Gallery.shoot("A theme with its icon")
        XCTAssertTrue(icon().contains("Mono") || iOSRefused(app), "The list still says “\(icon())”")
        let before = icon()

        // With the switch off, a theme leaves the icon alone.
        flip("Change the app icon to match", in: app)
        waitFor("Change the app icon to match", toBe: "0", in: app, "The switch didn't go off")
        let crimson = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Crimson'")).firstMatch
        scrollTo(crimson, in: app, "the Crimson theme")
        crimson.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.alerts.firstMatch.exists || springboard.alerts.firstMatch.exists, "The icon changed anyway")
        XCTAssertTrue(page.exists, "Picking a theme closed the page")
        toTheTop()
        XCTAssertEqual(icon(), before, "The icon changed anyway")
    }

    // MARK: Sharing

    /// Opens iOS's share sheet with a button, checks it's sharing something, and closes it with Copy.
    private func share(_ button: XCUIElement, _ expected: String, in app: XCUIApplication) {
        button.tap()
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Copy'")).firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 20), "Nothing opened")
        let what = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", expected)).firstMatch
        XCTAssertTrue(what.waitForExistence(timeout: 5), "It isn't sharing “\(expected)…”")
        Thread.sleep(forTimeInterval: 1)
        Gallery.shoot("Sharing: \(expected)")
        copy.tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 10), "The share sheet stays open")
    }

    func testSharingAWorkout() {
        let app = launch([], tab: "Workout")
        let log = app.buttons["Log set 1"].firstMatch
        scrollTo(log, in: app, "the first set")
        log.tap()
        let markAll = button("Mark all exercises done", in: app)
        scrollTo(markAll, in: app, "Mark all exercises done")
        markAll.tap()
        let complete = button("Complete workout", in: app)
        XCTAssertTrue(complete.waitForExistence(timeout: 10), "The all-done screen didn't come up")
        complete.tap()
        XCTAssertTrue(app.staticTexts["Workout Complete"].waitForExistence(timeout: 15))
        let button = app.buttons["Share Summary"].firstMatch
        scrollTo(button, in: app, "Share Summary")
        share(button, "Workout complete:", in: app)
        XCTAssertTrue(app.staticTexts["Workout Complete"].exists, "The summary should still be there")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Workout Complete"].waitForNonExistence(timeout: 10))
    }

    /// (The link to install the app isn't tried: the share sheet looks at the page itself, on the real server.)
    func testSharingAFriendCode() {
        let app = startSharing("good")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        openProfile(["Friends"], in: app)
        let code = app.buttons["Share your friend code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 15), "No friend code to share")
        share(code, "My friend code is", in: app)
        XCTAssertTrue(app.staticTexts["Your friend code"].exists)
    }
}
