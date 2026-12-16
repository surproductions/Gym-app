import UserNotifications
import XCTest
@testable import GymLog

final class WorkoutNudgeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testIdleRemindersAfterTenAndThirtyMinutes() {
        let plan = WorkoutNudges.plan(dayTitle: "Push", completed: 2, total: 5, lastActivity: now, now: now)
        XCTAssertEqual(plan.map(\.id), WorkoutNudges.idleIDs)
        XCTAssertEqual(plan[0].fireAt.timeIntervalSince(now), 10 * 60)
        XCTAssertEqual(plan[1].fireAt.timeIntervalSince(now), 30 * 60)
        XCTAssertEqual(plan[0].title, "Still working out?")
        XCTAssertTrue(plan[0].body.contains("Push"))
        XCTAssertTrue(plan[0].body.contains("10 minutes"))
    }

    func testFinishReminderOnceEveryExerciseIsDone() {
        let plan = WorkoutNudges.plan(dayTitle: "Legs", completed: 5, total: 5, lastActivity: now, now: now)
        XCTAssertEqual(plan.first?.id, WorkoutNudges.doneID)
        XCTAssertEqual(plan.first?.fireAt.timeIntervalSince(now), 2 * 60)
        XCTAssertTrue(plan.first?.body.contains("Finish workout") ?? false)
        // The idle reminders still follow, worded as "don't forget to finish".
        XCTAssertEqual(plan.count, 3)
        XCTAssertTrue(plan[1].title.contains("finish"))
    }

    func testRemindersAlreadyPastAreSkipped() {
        // Last activity 15 minutes ago: the 10-minute one has passed, only the 30-minute one is left.
        let plan = WorkoutNudges.plan(dayTitle: "Pull", completed: 1, total: 5,
                                      lastActivity: now.addingTimeInterval(-15 * 60), now: now)
        XCTAssertEqual(plan.map(\.id), ["workout-idle-2"])
        XCTAssertEqual(plan[0].fireAt.timeIntervalSince(now), 15 * 60)
    }

    /// Keep going (which can run with the app closed) counts as activity on the open workout, so a later
    /// reschedule keeps the pushed-back reminders instead of going back to the workout's start.
    func testKeepGoingCountsAsActivityOnTheOpenWorkout() {
        let s = Session(personID: UUID(), dayID: Program.days[0].id, totalCount: 5,
                        startedAt: .now.addingTimeInterval(-40 * 60))
        WorkoutNudges.remember(s)
        XCTAssertEqual(WorkoutNudges.lastActivity(s), s.startedAt)
        WorkoutNudges.snooze()
        XCTAssertLessThan(Date.now.timeIntervalSince(WorkoutNudges.lastActivity(s)), 5)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: WorkoutNudges.allIDs)
    }

    func testTappingRemindersSetsTheRequest() {
        let d = UserDefaults.standard
        let saved = d.string(forKey: WorkoutNudges.requestKey)
        defer { d.set(saved, forKey: WorkoutNudges.requestKey) }

        XCTAssertTrue(WorkoutNudges.handle(identifier: "workout-idle-1", action: WorkoutNudges.finishAction))
        XCTAssertEqual(d.string(forKey: WorkoutNudges.requestKey), "finish")
        XCTAssertTrue(WorkoutNudges.handle(identifier: WorkoutNudges.doneID,
                                           action: UNNotificationDefaultActionIdentifier))
        XCTAssertEqual(d.string(forKey: WorkoutNudges.requestKey), "open")
        // Other notifications (rest timer, water) are left alone.
        d.set("", forKey: WorkoutNudges.requestKey)
        XCTAssertFalse(WorkoutNudges.handle(identifier: "rest-timer", action: WorkoutNudges.finishAction))
        XCTAssertEqual(d.string(forKey: WorkoutNudges.requestKey), "")
    }
}
