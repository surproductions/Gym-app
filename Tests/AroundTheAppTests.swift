import EventKit
import HealthKit
import SwiftData
import UserNotifications
import XCTest
@testable import GymLog

/// The parts of iOS the app leans on, for real: the reminders that wait in iOS, events on a calendar, workouts in Apple
/// Health, and data an older version left. Each needs a simulator set up for it, so they only run in the checks in
/// Tools/probe, which say which one it is.
@MainActor
final class AroundTheAppTests: ScreenTestCase {
    /// The older version's data has its own person: setting one up here would change which one is active.
    override func setUp() async throws {
        if ProcessInfo.processInfo.environment["CHECK"] != "upgrade" { try await super.setUp() }
    }
    private func only(in check: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CHECK"] == check, "Only in the \(check) check")
    }

    /// Settings as they were, whatever a test changes.
    private func keepingSettings(_ work: () async throws -> Void) async throws {
        let name = try XCTUnwrap(Bundle.main.bundleIdentifier)
        let before = UserDefaults.standard.persistentDomain(forName: name) ?? [:]
        defer { UserDefaults.standard.setPersistentDomain(before, forName: name) }
        try await work()
    }

    // MARK: Reminders

    func testEveryReminderAtOnce() async throws {
        try only(in: "reminders")
        let center = UNUserNotificationCenter.current()
        // Quietly: this kind of permission doesn't ask anything on screen.
        let allowed = try await center.requestAuthorization(options: [.provisional, .alert, .sound])
        XCTAssertTrue(allowed)
        center.removeAllPendingNotificationRequests()

        // What iOS does when there are more than it keeps.
        for i in (0..<90).shuffled() {
            let content = UNMutableNotificationContent()
            content.title = "\(i)"
            try await center.add(UNNotificationRequest(identifier: "limit-\(i)", content: content,
                                                       trigger: UNCalendarNotificationTrigger.once(at: .now.addingTimeInterval(Double(i + 1) * 3600))))
        }
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let kept = await center.pendingNotificationRequests().compactMap { Int($0.identifier.dropFirst(6)) }.sorted()
        print("PROBE reminders: iOS keeps \(kept.count) of 90: \(kept)")
        center.removeAllPendingNotificationRequests()

        try await keepingSettings {
            let d = UserDefaults.standard
            d.set(true, forKey: WaterSettings.remindersKey)
            d.set(7 * 60, forKey: WaterSettings.startKey)
            d.set(23 * 60, forKey: WaterSettings.endKey)
            d.set(60, forKey: WaterSettings.intervalKey)
            let week = Set(1...7), cal = Calendar.current
            let sessions = try (1...4).map { back -> Session in
                let day = try XCTUnwrap(cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: .now)))
                let s = Session(personID: person.id, dayID: Program.days[0].id, totalCount: 5, startedAt: day.addingTimeInterval(18 * 3600))
                s.endedAt = s.startedAt.addingTimeInterval(3600)
                return s
            }
            let open = Session(personID: person.id, dayID: Program.days[0].id, totalCount: 5)
            WaterReminders.reschedule(todayOz: 0, goalOz: 90, room: WaterReminders.room(gymDays: 7, reminders: true, smart: true))
            Reminders.reschedule(enabled: true, minutesOfDay: 17 * 60, trainingDays: week, person: person, sessions: sessions)
            SmartReminders.reschedule(enabled: true, trainingDays: week, person: person, sessions: sessions)
            WorkoutNudges.update(open)
            WaterReminders.postWorkout()
            RestNotifier.schedule(at: .now.addingTimeInterval(90), body: "Next set: Bench press")
            WeeklyRecap.schedule(workouts: 3, target: 5, waterDays: 4, proteinDays: 5, weightChange: -0.8, prs: 2)
            try await Task.sleep(nanoseconds: 2_000_000_000)

            func when(_ r: UNNotificationRequest) -> Date {
                (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
                    ?? (r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() ?? .distantPast
            }
            let all = await center.pendingNotificationRequests().sorted { when($0) < when($1) }
            for r in all { print("PROBE reminders: \(when(r).formatted(date: .abbreviated, time: .shortened)) \(r.identifier): \(r.content.title) | \(r.content.body)") }
            let ids = Set(all.map(\.identifier))
            XCTAssertLessThanOrEqual(all.count, Reminders.most)
            XCTAssertTrue(ids.contains(Reminders.comebackID), "The last reminder was pushed out")
            XCTAssertTrue(ids.contains("reminder-20"))
            XCTAssertTrue(ids.contains("smart-13"))
            XCTAssertTrue(ids.isSuperset(of: WorkoutNudges.allIDs.dropFirst()), "The still-working-out reminders")
            XCTAssertTrue(ids.isSuperset(of: [RestNotifier.id, WeeklyRecap.id, WaterReminders.postWorkoutID]))
            XCTAssertFalse(all.contains { when($0) == .distantPast }, "One that never comes")

            // The goal is reached: nothing more about water today. The other days' stay.
            WaterReminders.reschedule(todayOz: 95, goalOz: 90, room: 22)
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let water = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("water-") && $0.identifier != WaterReminders.postWorkoutID }
            XCTAssertFalse(water.isEmpty)
            XCTAssertFalse(water.contains { cal.isDateInToday(when($0)) }, "Still reminding of water today")

            // Everything off, and the workout finished: nothing left but what was asked for once.
            d.set(false, forKey: WaterSettings.remindersKey)
            WaterReminders.reschedule(todayOz: 0, goalOz: 90, room: 22)
            Reminders.reschedule(enabled: false, minutesOfDay: 17 * 60, trainingDays: week, person: person, sessions: sessions)
            SmartReminders.reschedule(enabled: false, trainingDays: week, person: person, sessions: sessions)
            WorkoutNudges.update(nil)
            RestNotifier.cancel()
            WeeklyRecap.schedule(workouts: 3, target: 5, waterDays: 4, proteinDays: 5, weightChange: nil, prs: 0)
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let left = await center.pendingNotificationRequests().map(\.identifier)
            XCTAssertEqual(left, [WaterReminders.postWorkoutID])
            center.removeAllPendingNotificationRequests()
        }
    }

    // MARK: Calendar

    func testGymDaysOnTheCalendar() async throws {
        try only(in: "calendar")   // which gives the app access first
        XCTAssertTrue(CalendarSync.hasAccess, "No access to the calendar")
        let store = EKEventStore(), cal = Calendar.current
        let home = try XCTUnwrap(store.defaultCalendarForNewEvents, "No calendar on this simulator")
        let today = cal.startOfDay(for: .now)
        func events() throws -> [EKEvent] {
            store.refreshSourcesIfNecessary()
            store.reset()
            let end = try XCTUnwrap(cal.date(byAdding: .day, value: 40, to: today))
            return store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil)).sorted { $0.startDate < $1.startDate }
        }
        func gym() throws -> [EKEvent] { try events().filter { $0.title.contains("(Gym Log)") } }

        // Something of their own, at the same time as a gym day.
        let dentist = EKEvent(eventStore: store)
        dentist.calendar = home
        dentist.title = "Dentist"
        dentist.startDate = today.addingTimeInterval(3 * 86_400 + 17 * 3600)
        dentist.endDate = dentist.startDate.addingTimeInterval(1800)
        try store.save(dentist, span: .thisEvent)

        try await keepingSettings {
            let d = UserDefaults.standard, week = Set(1...7)
            d.set(true, forKey: CalendarSync.onKey)
            d.set(23 * 60 + 30, forKey: CalendarSync.minutesKey)   // late, so today's is still ahead
            d.set(60, forKey: CalendarSync.lengthKey)
            CalendarSync.sync(trainingDays: week, next: Program.days[1], wentToday: false)
            var mine = try gym()
            for e in mine.prefix(3) { print("PROBE calendar: \(e.startDate.formatted()) to \(e.endDate.formatted()): \(e.title ?? "") | \(e.notes ?? "")") }
            XCTAssertEqual(mine.count, 21)
            XCTAssertEqual(Set(mine.map { cal.startOfDay(for: $0.startDate) }).count, 21, "One a day")
            XCTAssertTrue(mine.allSatisfy { cal.dateComponents([.hour, .minute], from: $0.startDate) == DateComponents(hour: 23, minute: 30) })
            XCTAssertTrue(mine.first?.title.contains(Program.days[1].short) == true)
            XCTAssertTrue(mine.dropFirst().first?.title.contains(Program.days[2].short) == true)
            XCTAssertEqual(d.stringArray(forKey: "calendarEventIDs")?.count, 21, "Without their ids they can't be updated later")

            // Nothing changed: nothing happens. Another time: they all move, none stays behind.
            CalendarSync.sync(trainingDays: week, next: Program.days[1], wentToday: false)
            XCTAssertEqual(try gym().count, 21)
            d.set(23 * 60, forKey: CalendarSync.minutesKey)
            CalendarSync.sync(trainingDays: week, next: Program.days[1], wentToday: false)
            mine = try gym()
            XCTAssertEqual(mine.count, 21, "Moved, not added a second time")
            XCTAssertTrue(mine.allSatisfy { cal.component(.hour, from: $0.startDate) == 23 && cal.component(.minute, from: $0.startDate) == 0 })

            // One deleted and one renamed in the Calendar app.
            try store.remove(try XCTUnwrap(mine.first { cal.isDate($0.startDate, inSameDayAs: today.addingTimeInterval(5.5 * 86_400)) }), span: .thisEvent)
            let renamed = try XCTUnwrap(try gym().last)
            renamed.title = "Legs with Sam"
            try store.save(renamed, span: .thisEvent)
            // Went today, and fewer gym days.
            CalendarSync.sync(trainingDays: [2, 4, 6], next: Program.days[0], wentToday: true)
            mine = try gym()
            XCTAssertTrue(mine.allSatisfy { [2, 4, 6].contains(cal.component(.weekday, from: $0.startDate)) })
            XCTAssertFalse(mine.contains { cal.isDateInToday($0.startDate) })
            XCTAssertEqual(mine.count, [2, 4, 6].contains(cal.component(.weekday, from: today)) ? 8 : 9)
            XCTAssertFalse(try events().contains { $0.title == "Legs with Sam" }, "Ours, whatever it's called now")

            // Off: ours go, theirs stay.
            d.set(false, forKey: CalendarSync.onKey)
            CalendarSync.sync(trainingDays: [2, 4, 6], next: Program.days[0], wentToday: true)
            XCTAssertEqual(try gym().count, 0)
            XCTAssertEqual(try events().map(\.title), ["Dentist"])
        }
        for e in try events() { try store.remove(e, span: .thisEvent) }
    }

    // MARK: Apple Health

    /// After the permission has been given (by AroundTheAppUITests, in the same check).
    func testAppleHealth() async throws {
        try only(in: "health")
        let health = HealthStore.shared
        XCTAssertTrue(health.available)
        try await keepingSettings {
            let ok = await health.requestAccess()
            XCTAssertTrue(ok, health.lastError ?? "")
            let before = health.activeKcalToday, count = health.recent.count
            let now = Date.now
            // Today, or this could be yesterday's just after midnight.
            let start = max(Calendar.current.startOfDay(for: now), now.addingTimeInterval(-40 * 60)), end = start.addingTimeInterval(30 * 60)
            try XCTSkipIf(end > now, "Too soon after midnight")
            let saved = await health.save(kind: .running, start: start, end: end, kcal: 300, miles: 3)
            XCTAssertTrue(saved, health.lastError ?? "")
            // Not simply the newest: the check before this one logged a walk.
            let run = try XCTUnwrap(health.recent.first { $0.kind == "Run" })
            XCTAssertEqual(health.recent.count, count + 1)
            XCTAssertEqual(run.minutes, 30)
            XCTAssertEqual(run.miles ?? 0, 3, accuracy: 0.001)
            XCTAssertEqual(run.kcal ?? 0, 300, accuracy: 0.1)
            XCTAssertEqual(health.activeKcalToday - before, 300, accuracy: 0.5)
            XCTAssertEqual(health.activeKcalByDay[Calendar.current.startOfDay(for: now)] ?? 0, health.activeKcalToday, accuracy: 0.5)
            XCTAssertFalse(health.history.contains { $0.id == run.id }, "It's on the calendar already")
            print("PROBE health: \(run.summary); today \(health.activeKcalToday) kcal; \(health.recent.count) recent, \(health.history.count) from other apps")

            // A gym workout, and one that's too short to keep.
            await health.saveGymWorkout(start: start, end: end, bodyWeightLb: 180)
            XCTAssertEqual(health.recent.filter { $0.kind == "Strength" }.count, 1)
            await health.saveGymWorkout(start: end.addingTimeInterval(-60), end: end, bodyWeightLb: 180)
            XCTAssertEqual(health.recent.filter { $0.kind == "Strength" }.count, 1)
        }
    }

    // MARK: An older version's data

    /// What Tools/probe/old/SeedTests.swift left, after installing this version over the one it ran in.
    func testDataFromAnOlderVersion() throws {
        try only(in: "upgrade")
        XCTAssertNil(AppDatabase.shared.problem)
        let ctx = AppDatabase.shared.container.mainContext
        let people = try ctx.fetch(FetchDescriptor<Person>())
        let me = try XCTUnwrap(people.first { $0.name == "Old Me" }, "People: \(people.map(\.name))")
        XCTAssertEqual(people.count, 1)
        XCTAssertEqual(me.goalWeight, 165)
        XCTAssertEqual(me.waterGoal, 100)
        XCTAssertEqual(me.calorieTarget, 2400)
        XCTAssertNil(me.height)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "activePersonID"), me.id.uuidString)

        let sessions = try ctx.fetch(FetchDescriptor<Session>(sortBy: [SortDescriptor(\.startedAt)]))
        XCTAssertEqual(sessions.count, 40)
        XCTAssertTrue(sessions.allSatisfy { $0.personID == me.id && $0.isFinished && $0.completedIDs.count == 3 && $0.swaps == ["bench": "dbbench"] })
        XCTAssertEqual(sessions.last?.avgHeartRate, 121)
        XCTAssertEqual(sessions.last.map { Int($0.duration) }, 3000)

        let sets = try ctx.fetch(FetchDescriptor<SetEntry>())
        XCTAssertEqual(sets.count, 120)
        XCTAssertEqual(sets.map(\.weight).max(), 140)
        XCTAssertTrue(sets.allSatisfy { $0.reps == 8 && $0.effort == nil && $0.loadKind == nil })
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WeightEntry>()), 40)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<BodyWeight>()), 40)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WaterEntry>()).reduce(0) { $0 + $1.ounces }, 3200)
        let foods = try ctx.fetch(FetchDescriptor<FoodEntry>())
        XCTAssertEqual(foods.count, 40)
        XCTAssertTrue(foods.allSatisfy { $0.photo == Data(repeating: 7, count: 300_000) }, "The photos (files of their own) didn't come along")

        // Their own program.
        XCTAssertEqual(Program.days.first?.title, "My push day")
        XCTAssertTrue(Program.days.first?.exercises.contains { $0.name == "Sled push" } == true)

        for tab in [AppTab.home, .workout, .progress, .food, .calendar] {
            openAllTabs(top: tab, store: AppDatabase.shared.container)
            spin("after the update: \(tab)", 1.5)
            closeAll()
        }
        // And a backup of it can be read again.
        let file = try Backup.read(try Backup.data(context: ctx))
        XCTAssertEqual(file.sets?.count, 120)
        XCTAssertEqual(file.skipped, 0)
        print("PROBE upgrade: \(sessions.count) workouts, \(sets.count) sets, \(foods.count) meals with photos, all there")
    }
}
