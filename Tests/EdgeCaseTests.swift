import SwiftData
import XCTest
@testable import GymLog

/// Things that only go wrong in a corner: options switched on, a message from the Watch that arrives late, a day that
/// turns over, a number that doesn't survive being shown and saved again.
@MainActor
final class EdgeCaseTests: XCTestCase {
    private var stores: [ModelContainer] = []
    private var saved: [String: Any?] = [:]
    private let keys = [TrainingSettings.travelKey, TrainingSettings.travelGearKey, TrainingSettings.shortOnTimeKey,
                        TrainingSettings.splitModeKey, TrainingSettings.autoProgressKey,
                        TrainingSettings.autoProgressSessionsKey, Units.key, "trainingDays"]

    override func setUp() async throws {
        try await super.setUp()
        for k in keys {
            saved[k] = UserDefaults.standard.object(forKey: k)
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    override func tearDown() async throws {
        for (k, v) in saved {
            if let v { UserDefaults.standard.set(v, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) }
        }
        stores = []
        try await super.tearDown()
    }

    private func store() throws -> ModelContext {
        let c = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                   FoodEntry.self, WaterEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        stores.append(c)
        return c.mainContext
    }

    private func daysAgo(_ n: Int) -> Date {
        Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(-n) * 86_400 + 12 * 3600)
    }

    // MARK: Going up (and down)

    private func exercise(_ kind: LoadKind) -> Exercise {
        Exercise(id: "edge-test", name: "Edge", sets: 3, reps: "6–8", weighted: true, rest: 90, step: 5).with(load: kind)
    }

    private func suggestion(_ ex: Exercise, did: Double, current: Double) -> Double? {
        let p = UUID()
        let sets = (1...3).map { SetEntry(personID: p, exerciseID: ex.id, setIndex: $0, weight: did, reps: 8, date: daysAgo(2)) }
        let weights = [WeightEntry(personID: p, exerciseID: ex.id, weight: did, date: daysAgo(2)),
                       WeightEntry(personID: p, exerciseID: ex.id, weight: current, date: daysAgo(1))]
        return Progression.suggestion(for: ex, sets: sets, weights: weights, sessions: [], since: daysAgo(0))
    }

    func testAWeightAlreadyChangedIsNotUndone() {
        let plain = exercise(.weight), assisted = exercise(.assisted)
        XCTAssertEqual(suggestion(plain, did: 100, current: 100), 105)
        XCTAssertNil(suggestion(plain, did: 100, current: 110), "Already higher")
        XCTAssertEqual(suggestion(assisted, did: 35, current: 35), 30)
        XCTAssertNil(suggestion(assisted, did: 35, current: 25), "Already less help: never back up to 30")
    }

    func testTheSameWeightInKilogramsAndPounds() {
        // 135 lb from the Watch, then 61.2 kg typed on the iPhone.
        XCTAssertTrue(Progression.same(135, 61.2 / 0.45359237))
        XCTAssertFalse(Progression.same(135, 135.5))
        XCTAssertFalse(Progression.same(135, 137.5))
    }

    // MARK: Today's exercises

    func testTodayFollowsSwapsTravelAndShortOnTime() throws {
        let day = try XCTUnwrap(Program.days.first { $0.exercises.count > 3 })
        let normal = TodayPlan(day: day, session: nil, person: nil)
        XCTAssertEqual(normal.slots.map(\.id), day.exercises.map(\.id))
        XCTAssertEqual(normal.slots.map { normal.exercise(for: $0).sets }, day.exercises.map(\.sets))

        ShortOnTime.setToday(30)
        let short = TodayPlan(day: day, session: nil, person: nil)
        let expected = ShortOnTime.plan(day.exercises, minutes: 30)
        XCTAssertEqual(short.slots.map(\.id), expected.map(\.id))
        XCTAssertEqual(short.slots.map { short.exercise(for: $0).sets }, expected.map(\.sets))
        ShortOnTime.setToday(nil)

        UserDefaults.standard.set(true, forKey: TrainingSettings.travelKey)
        let travel = TravelCatalog.plan(for: day.exercises, gear: TrainingSettings.travelGear)
        XCTAssertFalse(travel.isEmpty)
        let away = TodayPlan(day: day, session: nil, person: nil)
        for slot in day.exercises { XCTAssertEqual(away.exercise(for: slot).id, travel[slot.id]?.id ?? slot.id) }

        // A swap made for this workout beats the travel version.
        let session = Session(personID: UUID(), dayID: day.id, totalCount: day.exercises.count)
        session.swaps = [day.exercises[0].id: day.exercises[1].id]
        XCTAssertEqual(TodayPlan(day: day, session: session, person: nil).exercise(for: day.exercises[0]).id, day.exercises[1].id)
    }

    func testWhichSetsAreThisWorkouts() {
        let today = Calendar.current.startOfDay(for: .now)
        XCTAssertEqual(Session.currentSets(from: nil), today)
        XCTAssertEqual(Session.earlierSets(before: nil), today)
        let going = Session(personID: UUID(), dayID: "d1", totalCount: 5, startedAt: .now.addingTimeInterval(-40 * 60))
        XCTAssertEqual(Session.currentSets(from: going), going.startedAt)
        XCTAssertEqual(Session.earlierSets(before: going), min(today, going.startedAt), "Also right just after midnight")
        let left = Session(personID: UUID(), dayID: "d1", totalCount: 5, startedAt: daysAgo(2))
        XCTAssertEqual(Session.currentSets(from: left), today)
        XCTAssertEqual(Session.earlierSets(before: left), today)
    }

    func testOnWeekdaysTheNextWorkoutMovesOnOnceTodaysIsDone() {
        UserDefaults.standard.set(SplitMode.weekdays.rawValue, forKey: TrainingSettings.splitModeKey)
        UserDefaults.standard.set("1,2,3,4,5,6,7", forKey: "trainingDays")
        let all = Set(1...7), tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now)!
        XCTAssertEqual(Planner.nextDay(finished: []).id, MissedDays.weekdayDay(for: .now, trainingDays: all).id)
        let done = Session(personID: UUID(), dayID: "d1", totalCount: 1)
        done.endedAt = .now
        XCTAssertEqual(Planner.nextDay(finished: [done]).id, MissedDays.weekdayDay(for: tomorrow, trainingDays: all).id)
    }

    // MARK: The Watch

    func testASetThatArrivesLateGoesToItsWorkout() throws {
        let ctx = try store()
        let p = Person(name: "Test")
        ctx.insert(p)
        let slot = try XCTUnwrap(Program.days.first?.exercises.first)
        let now = Date.now
        let old = Session(personID: p.id, dayID: Program.days[0].id, totalCount: 5, startedAt: now.addingTimeInterval(-5 * 3600))
        old.endedAt = now.addingTimeInterval(-4 * 3600)
        ctx.insert(old)
        let open = Session(personID: p.id, dayID: Program.days[0].id, totalCount: 5, startedAt: now.addingTimeInterval(-600))
        ctx.insert(open)
        try ctx.save()

        XCTAssertEqual(PhoneBridge.session(ctx, person: p).id, open.id)
        XCTAssertEqual(PhoneBridge.session(ctx, person: p, at: now.addingTimeInterval(-4.5 * 3600)).id, old.id)
        // Just after it was finished on the iPhone: still that workout, which ended a little later then.
        let after = now.addingTimeInterval(-4 * 3600 + 300)
        XCTAssertEqual(PhoneBridge.session(ctx, person: p, at: after).id, old.id)
        XCTAssertEqual(old.endedAt, after)
        // In between the two: a workout of its own that is over, so the open one keeps going.
        let between = now.addingTimeInterval(-2 * 3600)
        let own = PhoneBridge.session(ctx, person: p, at: between)
        XCTAssertFalse([old.id, open.id].contains(own.id))
        XCTAssertTrue(own.isFinished)
        XCTAssertFalse(open.isFinished)

        // The set and its weight are dated when it was done.
        let id = UUID(), at = now.addingTimeInterval(-4.6 * 3600)
        PhoneBridge.logSet(ctx, in: old, person: p, slotID: slot.id, ex: slot, weight: 100, reps: 8, at: at, id: id)
        let set = try XCTUnwrap(try ctx.fetch(FetchDescriptor<SetEntry>()).first)
        XCTAssertEqual(set.id, id)
        XCTAssertEqual(set.date, at)
        XCTAssertEqual(set.setIndex, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeightEntry>()).map(\.date), [at])
    }

    // MARK: Numbers

    func testSmallPlatesKeepTheirQuarters() {
        XCTAssertEqual(formatWeight(135), "135")
        XCTAssertEqual(formatWeight(136.25), "136.25")
        XCTAssertEqual(formatNumber(2.5), "2.5")
        XCTAssertEqual(formatNumber(1.25), "1.25")
        XCTAssertEqual(formatNumber(5), "5")
        UserDefaults.standard.set(true, forKey: Units.key)
        XCTAssertEqual(formatWeight(Units.toLb(11.25)), "11.25")
        XCTAssertEqual(formatWeight(Units.toLb(61.75)), "61.75")
        XCTAssertEqual(formatWeight(Units.toLb(62.5)), "62.5")
        XCTAssertEqual(formatWeight(135), "61.2")
        // Up in 1.25 kg steps, shown and read back each time, without drifting.
        var lb = Units.toLb(10)
        for _ in 0..<8 { lb = Units.parse(formatWeight(lb))! + Units.toLb(1.25) }
        XCTAssertEqual(Units.show(lb), 20, accuracy: 0.001)
        // Ounces of water aren't a weight.
        XCTAssertEqual(WaterSettingsSection.goalText(128, ml: false), "128")
        XCTAssertEqual(WaterSettingsSection.goalText(100, ml: true), "2957")
    }

    // MARK: Food and water

    func testCaloriesAreALimitWhenLosingWeight() {
        XCTAssertTrue(Goals.isLosing(goal: 170, bodyWeight: 190))
        XCTAssertFalse(Goals.isLosing(goal: 190, bodyWeight: 170))
        XCTAssertFalse(Goals.isLosing(goal: nil, bodyWeight: 170))
        for (kcal, losing, gaining) in [(500.0, false, false), (1800, true, false), (1950, true, true),
                                        (2090, true, true), (3000, false, true)] {
            XCTAssertEqual(Goals.caloriesMet(kcal, target: 2000, losing: true), losing, "\(kcal) losing")
            XCTAssertEqual(Goals.caloriesMet(kcal, target: 2000, losing: false), gaining, "\(kcal) gaining")
        }
    }

    func testWaterFromTheWidgetKeepsItsTime() throws {
        let name = "edge-water-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        d.set(["1000|8.0", "2000|8.45", "broken", "3000|0"], forKey: WaterShared.pendingKey)
        d.set(16.0, forKey: WaterShared.oldPendingKey)     // from the version before
        let taken = WaterShared.takePending(from: d)
        XCTAssertEqual(taken.map(\.oz), [8, 8.45, 16])
        XCTAssertEqual(taken.prefix(2).map(\.date), [Date(timeIntervalSince1970: 1000), Date(timeIntervalSince1970: 2000)])
        XCTAssertTrue(WaterShared.takePending(from: d).isEmpty, "Only once")
        XCTAssertEqual(WaterShared.glassOz(ml: true) * WaterShared.mlPerOz, 250, accuracy: 0.001)
    }

    func testScannedFoodsAreLeftToTheirLabels() throws {
        let with = NutritionService.mealContent(images: [], description: "rice", scanned: ["Protein bar", "Milk"])
        XCTAssertTrue(try XCTUnwrap(with.last?["text"] as? String).contains("Already logged from their labels"))
        XCTAssertTrue(try XCTUnwrap(with.last?["text"] as? String).contains("Protein bar; Milk"))
        let without = NutritionService.mealContent(images: [], description: "rice")
        XCTAssertFalse(try XCTUnwrap(without.last?["text"] as? String).contains("Already logged"))
        // Everything on the photo was scanned already: nothing to add isn't an error.
        let nothing = #"{"meal_name":"Snack","items":[]}"#
        XCTAssertThrowsError(try NutritionService.parse(nothing))
        XCTAssertTrue(try NutritionService.parse(nothing, emptyIsFine: true).items.isEmpty)
    }
}
