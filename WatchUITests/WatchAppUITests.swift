import XCTest

/// The Watch app on a simulated Watch, paired with a simulated iPhone that has the app open. Tools/probe/watch.sh sets both
/// up, runs these in order, and looks into the iPhone's data in between.
final class WatchAppUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 600
    }

    private var rows: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "label CONTAINS ' sets'")) }

    private func open() {
        if let folder = ProcessInfo.processInfo.environment["LINK"], !folder.isEmpty { app.launchArguments = ["-dbgLink", folder] }
        app.launch()
        // The water is there as soon as anything is. The exercises under it aren't made until they're scrolled to.
        if !app.buttons["+8 oz"].waitForExistence(timeout: 90) {
            print("PROBE nothing on the Watch. On screen:")
            for line in app.debugDescription.split(separator: "\n").prefix(80) { print("PROBE   \(line.prefix(200))") }
            Self.shoot("Nothing from the iPhone")
            XCTFail("Nothing came from the iPhone")
        }
    }

    private func seen(_ element: XCUIElement) -> Bool { element.exists && element.isHittable }

    /// `crown`: in the list the crown scrolls, a bit at a time. In an exercise it changes the weight, so that's swiped.
    private func scrollTo(_ element: XCUIElement, _ what: String, crown: Bool = false) {
        if crown {
            for turn in [0.15, -0.15] {   // down to the end, then back up
                for _ in 0..<20 where !seen(element) {
                    XCUIDevice.shared.rotateDigitalCrown(delta: turn)
                    Thread.sleep(forTimeInterval: 0.4)
                }
            }
        }
        for _ in 0..<12 where !seen(element) { app.swipeUp(velocity: .slow) }
        for _ in 0..<12 where !seen(element) { app.swipeDown(velocity: .slow) }
        if seen(element) { return }
        print("PROBE couldn't find \(what). On screen:")
        for line in app.debugDescription.split(separator: "\n").prefix(150) { print("PROBE   \(line.prefix(200))") }
        Self.shoot("Couldn't find \(what)")
        XCTFail("Couldn't find \(what)")
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Two drinks, and every set of the first exercise.
    func test1LoggingOnTheWatch() {
        open()
        Self.shoot("Today, from the iPhone")
        let eight = app.buttons["+8 oz"]
        scrollTo(eight, "the water buttons", crown: true)
        eight.tap()
        XCTAssertTrue(text("8 oz").waitForExistence(timeout: 5))
        XCTAssertFalse(text("24 oz").waitForExistence(timeout: 2), "One tap counted for both buttons")
        app.buttons["+16 oz"].tap()
        XCTAssertTrue(text("24 oz").waitForExistence(timeout: 5), "The water didn't add up")

        let first = rows.firstMatch
        scrollTo(first, "the first exercise", crown: true)
        let name = first.label
        print("PROBE first exercise: \(name)")
        first.tap()
        let log = app.buttons["Log set"]
        XCTAssertTrue(log.waitForExistence(timeout: 10), "The exercise didn't open")
        Self.shoot("An exercise")
        // Without tapping the weight first.
        let weight = app.staticTexts["weight"].firstMatch
        let before = weight.label
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.5)
        Thread.sleep(forTimeInterval: 1)
        if weight.exists && weight.label == before {
            XCUIDevice.shared.rotateDigitalCrown(delta: -0.5)
            Thread.sleep(forTimeInterval: 1)
        }
        Self.shoot("After turning the crown")
        XCTAssertTrue(weight.exists, "The crown scrolled the weight away")
        XCTAssertNotEqual(weight.label, before, "The crown doesn't change the weight")
        print("PROBE weight on the Watch: \(weight.label)")
        // As many as planned, and no more than ten if the count is off.
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Next: '")).firstMatch
        var sets = 0
        while !next.exists && sets < 10 {
            scrollTo(log, "Log set")
            log.tap()
            sets += 1
            Thread.sleep(forTimeInterval: 2)
        }
        print("PROBE sets logged on the Watch: \(sets)")
        XCTAssertTrue(next.exists, "Doesn't go on to the next exercise")
        XCTAssertTrue(app.buttons["Mark not done"].exists, "Every set is logged and it isn't ticked")
        Self.shoot("Every set logged")
        scrollTo(next, "Next")
        next.tap()
        XCTAssertTrue(app.buttons["Mark done"].waitForExistence(timeout: 10), "The next exercise didn't open")
        Self.shoot("The next exercise")
        // Everything has to have arrived before the iPhone is looked at.
        Thread.sleep(forTimeInterval: 8)
    }

    /// What was done on the iPhone since: another drink there, and a set of the second exercise.
    func test2WhatTheIPhoneDid() {
        open()
        XCTAssertTrue(text("32 oz").waitForExistence(timeout: 30), "The iPhone's water isn't here")
        let second = rows.element(boundBy: 1)
        scrollTo(second, "the second exercise", crown: true)
        Self.shoot("After a set on the iPhone")
        XCTAssertTrue(second.label.contains("1/"), "The iPhone's set isn't here: \(second.label)")
    }

    private static func shoot(_ name: String) {
        GalleryLog.add(XCUIScreen.main.screenshot().image, name, quality: 0.8)
    }
}
