import XCTest
@testable import GymLog

/// Moving on to the next exercise never passes one that hasn't been done.
@MainActor
final class NextExerciseTests: XCTestCase {
    func testRestGoesToTheExerciseItNamed() {
        XCTAssertEqual(NextExercise.afterRest(open: "a", named: "b", done: ["a"], next: "b"), "b")
        // B was opened from the list while its rest was still running: Start stays on B, not C.
        XCTAssertEqual(NextExercise.afterRest(open: "b", named: "b", done: ["a"], next: "c"), "b")
        // B got ticked off meanwhile.
        XCTAssertEqual(NextExercise.afterRest(open: "a", named: "b", done: ["a", "b"], next: "c"), "c")
        XCTAssertNil(NextExercise.afterRest(open: "c", named: nil, done: ["a", "b", "c"], next: nil))
    }

    func testSetsFromAnEarlierWorkoutDontCount() {
        let me = UUID(), now = Date.now
        let s = Session(personID: me, dayID: "d1", totalCount: 5, startedAt: now)
        let before = SetEntry(personID: me, exerciseID: "bench", setIndex: 1, weight: 100, reps: 8, date: now.addingTimeInterval(-3600))
        let after = SetEntry(personID: me, exerciseID: "bench", setIndex: 1, weight: 100, reps: 8, date: now.addingTimeInterval(60))
        XCTAssertFalse(s.includes(before))
        XCTAssertTrue(s.includes(after))
    }

    func testTravelDoesntRepeatAnExercise() {
        for day in ProgramStore.defaultDays {
            let ids = day.exercises.compactMap { TravelCatalog.plan(for: day.exercises, gear: .dumbbells)[$0.id]?.id }
            XCTAssertEqual(Set(ids).count, ids.count, "\(day.title): \(ids)")
        }
    }
}
