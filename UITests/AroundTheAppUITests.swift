import XCTest

/// The app's parts that live outside it, on a real Home Screen and Lock Screen, and what happens when iOS asks for permission
/// and the answer is yes or no. Each needs a simulator set up for it, so they only run in the checks in Tools/probe, which
/// say which one it is. They print screenshots.
final class AroundTheAppUITests: XCTestCase {

    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 600
    }

    /// What was on the screen when it failed.
    override func record(_ issue: XCTIssue) {
        Gallery.shoot("Failed: \(name)")
        super.record(issue)
    }

    private func only(in check: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CHECK"] == check, "Only in the \(check) check")
    }

    private func launch(empty: Bool, _ more: [String] = []) {
        app.launchArguments = ["-dbgOffline", "YES", "-dbgReset", empty ? "YES" : "NO"] + more
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 30), "The app didn't open")
    }

    /// The first of these that shows up. When none does, what's there instead goes into the log.
    @discardableResult
    private func find(_ what: String, in place: XCUIApplication, timeout: TimeInterval = 10, _ candidates: XCUIElement...) -> XCUIElement? {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if let e = candidates.first(where: { $0.exists }) { return e }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < end
        print("PROBE no \(what). On screen:")
        for line in place.debugDescription.split(separator: "\n").prefix(140) { print("PROBE   \(line.prefix(200))") }
        Gallery.shoot("No \(what)")
        return nil
    }

    private func goHome() {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Yes or no to iOS asking something.
    private func answer(_ labels: [String], timeout: TimeInterval = 10) -> Bool {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { return false }
        for l in labels where alert.buttons[l].exists {
            alert.buttons[l].tap()
            return true
        }
        print("PROBE the question had: \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        return false
    }

    // MARK: After an update

    /// The data an older version left (see upgrade.sh), in the real app.
    func testAfterAnUpdate() throws {
        try only(in: "upgrade")
        app.launchArguments = ["-dbgOffline", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 30), "No tabs: is it asking to set up again?")
        for tab in ["Home", "Workout", "Progress", "Food", "Calendar"] {
            app.tabBars.buttons[tab].tap()
            Thread.sleep(forTimeInterval: 2)
            Gallery.shoot("\(tab), after the update")
        }
        app.tabBars.buttons["Workout"].tap()
        let day = app.staticTexts["My push day"]
        XCTAssertTrue(day.exists || app.buttons["Day 1"].exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Day '")).count > 0)
    }

    // MARK: Widgets

    /// Adds the widget that's `swipes` pages along in Gym Log's part of the widget gallery.
    private func addWidget(page swipes: Int) {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
        if let edit = find("Edit button", in: springboard, springboard.buttons["Edit"], springboard.buttons["Add Widget"], springboard.navigationBars.buttons.firstMatch) {
            let direct = edit.label == "Add Widget"
            edit.tap()
            if !direct { find("Add Widget in the menu", in: springboard, springboard.buttons["Add Widget"], springboard.cells["Add Widget"], springboard.staticTexts["Add Widget"])?.tap() }
        }
        guard let search = find("widget search", in: springboard, springboard.searchFields.firstMatch, springboard.textFields.firstMatch) else { return XCTFail("No widget gallery") }
        search.tap()
        search.typeText("Gym Log")
        Thread.sleep(forTimeInterval: 1.5)
        guard let row = find("Gym Log in the gallery", in: springboard, springboard.collectionViews.cells.matching(NSPredicate(format: "label CONTAINS 'Gym Log'")).firstMatch,
                             springboard.cells.matching(NSPredicate(format: "label CONTAINS 'Gym Log'")).firstMatch,
                             springboard.staticTexts["Gym Log"]) else { return XCTFail("Gym Log has no widgets") }
        row.tap()
        Thread.sleep(forTimeInterval: 1.5)
        let dots = springboard.pageIndicators.matching(NSPredicate(format: "value CONTAINS 'of 5'")).firstMatch
        func at(_ page: Int) -> Bool { (dots.value as? String)?.lowercased().contains("page \(page) of") ?? false }
        for page in 0..<swipes {
            let from = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.58))
            let to = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.58))
            for way in 0..<3 where !at(page + 2) {
                switch way {
                case 0: from.press(forDuration: 0.01, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
                case 1: springboard.scrollViews.allElementsBoundByIndex.last { $0.isHittable }?.swipeLeft(velocity: .fast)
                default: if dots.exists { dots.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap() }
                }
                Thread.sleep(forTimeInterval: 1)
                print("PROBE widget gallery: way \(way) for page \(page + 2) got to \(dots.exists ? "\(dots.value ?? "?")" : "no dots")")
            }
        }
        if swipes > 0 && dots.exists { XCTAssertTrue(at(swipes + 1), "Still on \(dots.value ?? "?") of the gallery") }
        Gallery.shoot("Widget gallery, page \(swipes + 1)")
        guard let add = find("Add Widget button", in: springboard, springboard.buttons[" Add Widget"], springboard.buttons["Add Widget"],
                             springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch) else { return XCTFail("Can't add it") }
        add.tap()
        Thread.sleep(forTimeInterval: 2)
        let done = springboard.buttons["Done"]
        if done.waitForExistence(timeout: 3) { done.tap() } else { XCUIDevice.shared.press(.home) }
        Thread.sleep(forTimeInterval: 1)
    }

    func testWidgets() throws {
        try only(in: "widgets")
        // iOS only offers an app's widgets once it has been opened.
        launch(empty: true)
        Thread.sleep(forTimeInterval: 5)
        goHome()
        for page in 0..<5 { addWidget(page: page) }
        Gallery.shoot("Widgets just added")
        launch(empty: true, ["-autoRest", "NO", "-restFullScreen", "NO"])
        Thread.sleep(forTimeInterval: 3)
        goHome()
        Thread.sleep(forTimeInterval: 3)
        Gallery.shoot("Widgets, nothing going")

        // The Home Screen opens on the page with the app, the widgets are on one before it.
        let gym = springboard.icons.matching(NSPredicate(format: "label == 'Gym Log'"))
        for _ in 0..<3 where gym.allElementsBoundByIndex.filter(\.isHittable).count < 3 {
            springboard.swipeRight()
            Thread.sleep(forTimeInterval: 1.5)
        }
        Gallery.shoot("Widgets, the first look")

        // A glass of water straight from the widget.
        guard let plus = find("+ on the water widget", in: springboard,
                              springboard.buttons.matching(NSPredicate(format: "label CONTAINS '8 oz' OR label CONTAINS 'glass of water'")).firstMatch) else {
            return XCTFail("No button on the water widget")
        }
        plus.tap()
        Thread.sleep(forTimeInterval: 1)
        plus.tap()
        Thread.sleep(forTimeInterval: 3)
        Gallery.shoot("Widgets, two glasses added")
        launch(empty: false, ["-autoRest", "NO", "-restFullScreen", "NO"])
        app.tabBars.buttons["Food"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '16'")).firstMatch.waitForExistence(timeout: 10), "The two glasses aren't in the app")
        Gallery.shoot("Food after two glasses from the widget")

        // A workout going.
        app.tabBars.buttons["Workout"].tap()
        app.buttons["Log set 1"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        goHome()
        Thread.sleep(forTimeInterval: 4)
        Gallery.shoot("Widgets and island during a workout")
    }

    // MARK: Lock Screen and Dynamic Island

    func testLockScreen() throws {
        try only(in: "lockscreen")
        launch(empty: true, ["-autoRest", "YES", "-restFullScreen", "NO"])
        app.tabBars.buttons["Workout"].tap()
        let check = app.buttons["Log set 1"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        check.tap()
        print("PROBE lock screen: asked about notifications: \(answer(["Allow"]))")
        Thread.sleep(forTimeInterval: 2)
        // Again, now that they're allowed: the rest notification of the first set was planned before the answer.
        app.buttons["Log set 2"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        Gallery.shoot("Resting, in the app")
        goHome()
        Gallery.shoot("Dynamic Island, resting")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
        Thread.sleep(forTimeInterval: 1.5)
        Gallery.shoot("Dynamic Island opened")
        goHome()
        pullDownLockScreen()
        Gallery.shoot("Lock Screen, resting")
        // Bench presses rest for two and a half minutes.
        Thread.sleep(forTimeInterval: 155)
        Gallery.shoot("Lock Screen, rest's up")
        let up = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS \"Rest's up\" OR label CONTAINS 'Rest’s up'")).firstMatch
        XCTAssertTrue(up.waitForExistence(timeout: 20), "No notification when the rest was over")

        // Done: nothing is left on the Lock Screen.
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        app.tabBars.buttons["Workout"].tap()
        let finish = app.buttons["Finish workout"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()
        for text in ["Finish anyway", "Finish", "Finish & save", "Save", "Finish workout"] where app.alerts.buttons[text].exists || app.sheets.buttons[text].exists {
            (app.alerts.buttons[text].exists ? app.alerts.buttons[text] : app.sheets.buttons[text]).tap()
            break
        }
        Thread.sleep(forTimeInterval: 3)
        Gallery.shoot("After Finish workout")
        goHome()
        Gallery.shoot("Home Screen after the workout")
        pullDownLockScreen()
        Gallery.shoot("Lock Screen after the workout")
    }

    private func pullDownLockScreen() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.0))
            .press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.85)))
        Thread.sleep(forTimeInterval: 2)
    }

    // MARK: The Files app

    /// A backup saved in Files, then shared from there to Gym Log, whose settings are still open.
    func testBackupThroughFiles() throws {
        try only(in: "files")
        launch(empty: true, ["-autoRest", "NO", "-restFullScreen", "NO"])
        app.tabBars.buttons["Workout"].tap()
        app.buttons["Log set 1"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10))
        _ = answer(["Allow"], timeout: 5)
        app.tabBars.buttons["Home"].tap()
        openSettings("Backup")
        let export = app.buttons["Export backup file"].firstMatch
        scrollTo(export)
        export.tap()
        guard let save = find("Save button", in: app, timeout: 20, app.navigationBars.buttons["Save"], app.buttons["Save"],
                              app.navigationBars.buttons["Move"], app.buttons["Move"], app.buttons["Export"]) else {
            return XCTFail("Nowhere to save it")
        }
        Thread.sleep(forTimeInterval: 1.5)
        Gallery.shoot("Saving a backup in Files")
        save.tap()
        XCTAssertTrue(app.staticTexts["Backup file saved."].waitForExistence(timeout: 15), "It wasn't saved, or nothing says so")

        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.launch()
        Thread.sleep(forTimeInterval: 3)
        Gallery.shoot("Files")
        let backup = NSPredicate(format: "label CONTAINS 'GymLog-Backup'")
        if !files.cells.matching(backup).firstMatch.exists {
            // From Recents or the list of places to the files on the iPhone.
            let browse = files.tabBars.buttons["Browse"]
            if browse.exists { browse.tap() }
            find("On My iPhone", in: files, timeout: 5, files.cells["On My iPhone"], files.staticTexts["On My iPhone"],
                 files.buttons["On My iPhone"])?.tap()
        }
        guard let file = find("the backup in Files", in: files, files.cells.matching(backup).firstMatch,
                              files.staticTexts.matching(backup).firstMatch) else { return XCTFail("The backup isn't in Files") }
        file.press(forDuration: 1.5)
        guard let share = find("Share", in: files, files.buttons["Share"], files.menuItems["Share"]) else { return XCTFail("No Share") }
        Gallery.shoot("A backup in Files")
        share.tap()
        guard let gymLog = find("Gym Log in the share sheet", in: files, timeout: 20, files.cells["Gym Log"], files.buttons["Gym Log"],
                                files.cells["Open in Gym Log"], files.staticTexts["Gym Log"]) else { return XCTFail("Gym Log isn't offered") }
        Gallery.shoot("Sharing a backup")
        gymLog.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Gym Log didn't open")
        XCTAssertTrue(app.staticTexts["Restore this backup?"].waitForExistence(timeout: 15), "Nothing happened with the file")
        Thread.sleep(forTimeInterval: 1)
        Gallery.shoot("A backup opened from Files, with Settings open")
        app.buttons["Restore"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Everything's back"].waitForExistence(timeout: 10))
        Gallery.shoot("After restoring it")
    }

    private func openSettings(_ page: String) {
        app.buttons["Profile and settings"].firstMatch.tap()
        for row in ["Settings", page] {
            // In the list: there's a Calendar tab too.
            let link = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 10), "No \(row) in the list")
            scrollTo(link)
            link.tap()
            XCTAssertTrue(app.navigationBars[row].waitForExistence(timeout: 10), "\(row) didn't open")
        }
    }

    // MARK: The Watch

    /// After logging on the Watch (see watch.sh): the workout it started is going here too. Then a set and a drink for it to
    /// show.
    func testAfterLoggingOnTheWatch() throws {
        try only(in: "watch")
        launch(empty: false, ["-autoRest", "NO", "-restFullScreen", "NO", "-onboardingDone", "YES"])
        _ = answer(["Allow"], timeout: 4)
        app.tabBars.buttons["Workout"].tap()
        XCTAssertTrue(app.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10), "The Watch's workout isn't going here")
        Gallery.shoot("Workout, after logging on the Watch")
        let set = app.buttons["Log set 1"].firstMatch
        scrollTo(set)
        set.tap()
        XCTAssertTrue(app.buttons["Log set 2"].firstMatch.waitForExistence(timeout: 10))
        app.tabBars.buttons["Food"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '24 oz'")).firstMatch.waitForExistence(timeout: 10), "The Watch's water isn't here")
        let glass = app.buttons.matching(NSPredicate(format: "label ENDSWITH '8 oz'")).firstMatch
        scrollTo(glass)
        glass.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '32 oz'")).firstMatch.waitForExistence(timeout: 10))
        // On disk before the app is stopped.
        Thread.sleep(forTimeInterval: 4)
    }

    // MARK: Permissions

    /// Saying yes to Apple Health, then logging a walk. (AroundTheAppTests.testAppleHealth goes on from here.)
    func testAllowingHealth() throws {
        try only(in: "health")
        launch(empty: true)
        app.tabBars.buttons["Food"].tap()
        let connect = app.buttons["Connect Apple Health"].firstMatch
        scrollTo(connect)
        XCTAssertTrue(connect.exists, "No Connect Apple Health")
        connect.tap()
        guard let all = find("Turn On All", in: app, timeout: 25, app.buttons["Turn On All"], app.cells["Turn On All"], app.staticTexts["Turn On All"],
                             app.tables.cells.firstMatch) else { return XCTFail("iOS didn't ask about Health") }
        Gallery.shoot("Health's question")
        all.tap()
        Thread.sleep(forTimeInterval: 1)
        find("Allow", in: app, app.buttons["Allow"], app.navigationBars.buttons["Allow"], app.buttons["UIA.Health.Allow.Button"])?.tap()
        let log = app.buttons["Log a walk or run"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 15), "Health isn't connected after allowing it")
        scrollTo(log)
        log.tap()
        XCTAssertTrue(app.navigationBars["Log a walk"].waitForExistence(timeout: 10))
        Gallery.shoot("Log a walk")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(app.navigationBars["Log a walk"].exists, "It closed again by itself")
        app.navigationBars["Log a walk"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Log a walk"].waitForNonExistence(timeout: 15), "The walk wasn't saved")
        XCTAssertTrue(app.staticTexts["Walk"].firstMatch.waitForExistence(timeout: 10), "The walk isn't in the list")
        Gallery.shoot("Food with a walk")
    }

    /// Saying no: the switch goes back off and says where to change it. Then yes.
    func testCalendarQuestion() throws {
        try only(in: "calendarAsk")
        launch(empty: true)
        openSettings("Calendar")
        let toggle = app.switches["Add gym days to my calendar"].firstMatch
        guard find("calendar switch", in: app, toggle) != nil else { return XCTFail("No calendar switch") }
        flip(toggle)
        XCTAssertTrue(answer(["Don’t Allow", "Don't Allow"]), "iOS didn't ask about the calendar")
        XCTAssertTrue(app.alerts["Calendar access is off"].waitForExistence(timeout: 10), "Nothing says that it's off")
        Gallery.shoot("Calendar not allowed")
        app.alerts.buttons["OK"].tap()
        XCTAssertEqual(toggle.value as? String, "0", "On, without access")
    }

    /// Saying no to notifications: water reminders stay off, and logging a set works as before.
    func testNotificationsQuestion() throws {
        try only(in: "notificationsAsk")
        launch(empty: true, ["-autoRest", "YES", "-restFullScreen", "NO"])
        app.tabBars.buttons["Workout"].tap()
        app.buttons["Log set 1"].firstMatch.tap()
        XCTAssertTrue(answer(["Don’t Allow", "Don't Allow"]), "iOS didn't ask about notifications")
        XCTAssertTrue(app.buttons["Finish workout"].firstMatch.waitForExistence(timeout: 10))
        Gallery.shoot("A workout without notifications")
    }

    private func flip(_ toggle: XCUIElement) {
        // The switch itself is at the end of its row.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    private func scrollTo(_ element: XCUIElement) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 15 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
    }

}
