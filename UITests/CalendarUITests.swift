import XCTest

final class CalendarUITests: AppUITestCase {

    /// A day with nothing on it opens wherever its square is tapped, not only on the small number in the middle.
    func testAnEmptyDayOpensFromItsCorner() {
        let app = launch([], tab: "Calendar")
        let first = app.buttons["1"].firstMatch   // Every month has one, and it's never in the future.
        XCTAssertTrue(first.waitForExistence(timeout: 10), "No 1st of the month")
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 14, dy: 14)).tap()
        let day = app.navigationBars.matching(NSPredicate(format: "identifier ENDSWITH ' 1'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10), "The 1st doesn't open from its corner")
    }
}
