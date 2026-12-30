import XCTest
@testable import GymLog

/// A workout left open from an earlier day is "unfinished", not "in progress": no live header, clock or Finish
/// that would save it as a day-long workout.
final class SessionStaleTests: XCTestCase {
    func testOpenSinceYesterdayIsStale() {
        let s = Session(personID: UUID(), dayID: "d1", totalCount: 5, startedAt: .now.addingTimeInterval(-26 * 3600))
        XCTAssertTrue(s.isStale)
    }

    func testOpenSinceThisMorningIsNotStale() {
        let s = Session(personID: UUID(), dayID: "d1", totalCount: 5, startedAt: .now.addingTimeInterval(-20 * 60))
        XCTAssertFalse(s.isStale)
    }

    func testFinishedIsNeverStale() {
        let s = Session(personID: UUID(), dayID: "d1", totalCount: 5, startedAt: .now.addingTimeInterval(-50 * 3600))
        s.endedAt = s.startedAt.addingTimeInterval(3600)
        XCTAssertFalse(s.isStale)
    }

    /// The widget decides on its own while the app is closed, and must say the same from the same second.
    func testTheWidgetAgrees() {
        let midnight = Calendar.current.startOfDay(for: .now)
        for half in -52...52 {
            let start = midnight.addingTimeInterval(Double(half) * 1800 + 7)
            let s = Session(personID: UUID(), dayID: "d1", totalCount: 5, startedAt: start)
            let end = LiveWorkoutInfo(dayTitle: "Push", colorIndex: 0, startedAt: start, exercise: "", setText: "", done: 0, total: 5).leftOpen
            XCTAssertFalse(s.isStale(at: end.addingTimeInterval(-1)), "Started at \(start)")
            XCTAssertTrue(s.isStale(at: end.addingTimeInterval(1)), "Started at \(start)")
        }
    }
}
