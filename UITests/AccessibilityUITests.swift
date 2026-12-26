import XCTest

/// Apple's accessibility audit on the main screens: text too faint to read, buttons too small to hit or without a name for
/// VoiceOver, text that doesn't grow or gets cut off. Only runs in the "audit" check (Tools/probe/audit.sh), which lists
/// what it finds.
final class AccessibilityUITests: XCTestCase {

    func testAudit() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AUDIT"] != nil, "Only in the audit check")
        executionTimeAllowance = 1800   // Each screen takes a minute or so.
        let app = XCUIApplication()
        app.launchArguments = ["-autoRest", "NO", "-restFullScreen", "NO", "-dbgOffline", "YES", "-dbgReset", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20))
        for tab in ["Home", "Workout", "Progress", "Food", "Calendar"] {
            app.tabBars.buttons[tab].tap()
            Thread.sleep(forTimeInterval: 1.5)
            try audit(tab, app)
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            try audit(tab + ", further down", app)
            app.swipeDown()
            app.swipeDown()
        }
        app.tabBars.buttons["Workout"].tap()
        app.buttons["Log set 1"].firstMatch.tap()
        // Asked for the rest alert. The audit can't look at the app behind the question.
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 8) { question.buttons["Allow"].tap() }
        Thread.sleep(forTimeInterval: 1.5)
        try audit("A workout", app)
        app.tabBars.buttons["Food"].tap()
        app.buttons["Log a meal"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1.5)
        try audit("Log a meal", app)
    }

    private func audit(_ screen: String, _ app: XCUIApplication) throws {
        var found: [String] = []
        try app.performAccessibilityAudit { issue in
            let e = issue.element
            found.append("\(issue.compactDescription) | \(e.map { "\($0.elementType.rawValue) “\($0.label.prefix(60))” \($0.frame.integral)" } ?? "?")")
            return true
        }
        print("PROBE audit \(screen): \(found.count) found")
        for f in found { print("PROBE audit \(screen): \(f.replacingOccurrences(of: "\n", with: " "))") }
    }
}
