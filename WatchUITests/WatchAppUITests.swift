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
        app.launch()
        if !rows.firstMatch.waitForExistence(timeout: 90) {
            print("PROBE nothing on the Watch. On screen:")
            for line in app.debugDescription.split(separator: "\n").prefix(80) { print("PROBE   \(line.prefix(200))") }
            Self.shoot("Nothing from the iPhone")
            XCTFail("Nothing came from the iPhone")
        }
    }

    private func scrollTo(_ element: XCUIElement, _ what: String) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 12 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "Couldn't find \(what)")
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Two drinks, and every set of the first exercise.
    func test1LoggingOnTheWatch() {
        open()
        Self.shoot("Today, from the iPhone")
        let eight = app.buttons["+8 oz"]
        scrollTo(eight, "the water buttons")
        eight.tap()
        app.buttons["+16 oz"].tap()
        XCTAssertTrue(text("24 oz").waitForExistence(timeout: 5), "The water didn't add up")

        let first = rows.firstMatch
        scrollTo(first, "the first exercise")
        let name = first.label
        print("PROBE first exercise: \(name)")
        first.tap()
        let log = app.buttons["Log set"]
        XCTAssertTrue(log.waitForExistence(timeout: 10), "The exercise didn't open")
        Self.shoot("An exercise")
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.5)
        Thread.sleep(forTimeInterval: 1)
        Self.shoot("After turning the crown")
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
        scrollTo(second, "the second exercise")
        Self.shoot("After a set on the iPhone")
        XCTAssertTrue(second.label.contains("1/"), "The iPhone's set isn't here: \(second.label)")
    }

    /// Prints the screen into the log, like UITests/Gallery.swift.
    private static var page = Int(ProcessInfo.processInfo.environment["GALLERY_FROM"] ?? "") ?? 0
    private static func shoot(_ name: String) {
        let b64 = XCUIScreen.main.screenshot().pngRepresentation.base64EncodedString()
        print("GALLERY name p\(page) \(name)")
        for _ in 0..<2 {
            var i = b64.startIndex, n = 0
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("GALLERY p\(page) c\(n) \(b64[i..<j])")
                i = j
                n += 1
            }
        }
        page += 1
    }
}
