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
                        TrainingSettings.autoProgressSessionsKey, Units.key, "trainingDays", "selectedDayID", "dayPickedOn"]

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

    // MARK: A new day

    func testTheScreensMoveOnToANewDay() {
        let today = Calendar.current.startOfDay(for: .now)
        let clock = DayClock(now: daysAgo(1))
        XCTAssertEqual(clock.day, Calendar.current.startOfDay(for: daysAgo(1)))
        clock.openedApp()
        XCTAssertEqual(clock.day, today)
        XCTAssertEqual(clock.opens, 0, "Something was only in front of the app for a moment")
        clock.leftApp()
        clock.openedApp()
        clock.openedApp()
        XCTAssertEqual(clock.opens, 1)
    }

    func testTheDayToStart() throws {
        let days = Program.days
        try XCTSkipIf(days.count < 3)
        let yesterday = Session(personID: UUID(), dayID: days[0].id, totalCount: 1, startedAt: daysAgo(1))
        yesterday.endedAt = daysAgo(1).addingTimeInterval(3600)
        // Still on yesterday's day from last night: up next is the one after it.
        XCTAssertEqual(Planner.dayToStart(finished: [yesterday], picked: days[0].id, pickedOn: "2020-1-1").id, days[1].id)
        // Picked by hand today: that one.
        XCTAssertEqual(Planner.dayToStart(finished: [yesterday], picked: days[2].id, pickedOn: TrainingSettings.todayKey).id,
                       days[2].id)
        // Done today: it stays on the one you did.
        let done = Session(personID: UUID(), dayID: days[1].id, totalCount: 1)
        done.endedAt = .now
        XCTAssertEqual(Planner.dayToStart(finished: [yesterday, done], picked: days[1].id, pickedOn: "").id, days[1].id)
    }

    // MARK: Friends

    func testAFriendsCardioReadsLikeASentence() {
        func sentence(_ kind: String) -> String {
            CardioItem(id: UUID(), kind: kind, start: .now, minutes: 30, miles: nil, kcal: nil).sentence
        }
        XCTAssertEqual(sentence("Run"), "went for a run")
        XCTAssertEqual(sentence("Bike"), "went for a bike ride")
        XCTAssertEqual(sentence("Yoga"), "did a yoga workout")
        XCTAssertEqual(sentence("Elliptical"), "did an elliptical workout")
        XCTAssertEqual(sentence("Workout"), "did a workout")
    }

    // MARK: Swapping from now on

    func testASwapFromNowOnReachesEveryDay() throws {
        let store = ProgramStore.shared
        let days = store.days, extras = store.extras, past = store.past
        defer { store.days = days; store.extras = extras; store.setPast(past) }
        store.days = PlanLibrary.ppl6.days
        store.extras = []
        // On both push days, and one of them has its own number of sets.
        let slot = try XCTUnwrap(store.days[3].exercises.first { $0.id == "incdb" })
        store.days[3].exercises[0].sets = 5
        let other = store.exerciseNamed("Incline machine press", like: slot)
        store.replace(slot, with: other)
        XCTAssertEqual(store.days[0].exercises.map(\.id), ["bench", "ohp", other.id, "lateral", "pushdown"])
        XCTAssertEqual(store.days[3].exercises.map(\.id), [other.id, "dbohp", "pushup", "lateral", "ohext"])
        XCTAssertEqual(store.days[0].exercises[2].sets, 3)
        XCTAssertEqual(store.days[3].exercises[0].sets, 5)
        XCTAssertEqual(store.extras.map(\.id), ["incdb"], "The old one's history stays")

        // A day never gets the same exercise twice.
        let bench = store.days[0].exercises[0]
        store.replace(bench, with: other)
        XCTAssertEqual(store.days[0].exercises[0].id, "bench")
        XCTAssertFalse(store.extras.contains { $0.id == "bench" }, "It's still in the program")
    }

    func testAnEditCountsOnEveryDay() throws {
        let store = ProgramStore.shared
        let days = store.days, past = store.past
        defer { store.days = days; store.setPast(past) }
        store.days = PlanLibrary.ppl6.days
        store.days[0].exercises[2].name = "Incline smith press"
        store.days[0].exercises[2].step = 2.5
        store.days[0].exercises[2].sets = 6
        store.matchOtherDays(store.days[0].exercises[2])
        XCTAssertEqual(store.days[3].exercises[0].name, "Incline smith press")
        XCTAssertEqual(store.days[3].exercises[0].step, 2.5)
        XCTAssertEqual(store.days[3].exercises[0].sets, 3, "Sets are each day's own")
    }

    // MARK: History after changing the program

    func testHistoryStaysWhenTheProgramChanges() throws {
        let store = ProgramStore.shared
        let days = store.days, extras = store.extras, past = store.past
        defer { store.days = days; store.extras = extras; store.setPast(past) }
        store.extras = []
        store.setPast(.init())
        let own = Exercise.custom(name: "Zercher carry test")
        store.days = [WorkoutDay(id: "d-mine", short: "Mine", title: "My own day", exercises: [own])]
        store.setPast(.init())
        // Another plan: the old day and its exercise are out of the program, but not forgotten.
        store.days = PlanLibrary.ppl6.days
        XCTAssertEqual(store.past.days.map(\.id), ["d-mine"])
        XCTAssertEqual(Program.exercise(own.id)?.name, own.name)
        XCTAssertTrue(Program.allExercises.contains { $0.id == own.id })
        XCTAssertFalse(Program.usedExercises.contains { $0.id == own.id })
        XCTAssertEqual(store.exerciseNamed("zercher carry test", like: own).id, own.id, "Used again, its history goes on")

        func title(_ dayID: String, finished: Bool = true) -> String {
            let s = Session(personID: UUID(), dayID: dayID, totalCount: 1)
            if finished { s.endedAt = .now }
            return Program.day(of: s).title
        }
        XCTAssertEqual(title("d-mine"), "My own day")
        XCTAssertEqual(title("ppl-legs1"), "Legs (heavy)")
        XCTAssertEqual(title("ul-u2"), "Upper Volume", "From another plan, switched before days were kept")
        XCTAssertEqual(title("gone"), "Workout")
        XCTAssertEqual(title("gone", finished: false), "Push (heavy)")

        // It travels with a backup, and doesn't replace what the phone already knows.
        let file = try Backup.read(Backup.encoder.encode(Backup.make(context: self.store())))
        XCTAssertEqual(file.past, store.past)
        store.setPast(.init())
        store.mergePast(try XCTUnwrap(file.past))
        store.mergePast(try XCTUnwrap(file.past))
        XCTAssertEqual(store.past.days.map(\.id), ["d-mine"])
        XCTAssertEqual(store.past.exercises.map(\.id), [own.id])

        // Back in the program, there's nothing to keep for it twice.
        store.days[0].exercises.append(own)
        XCTAssertEqual(Program.allExercises.filter { $0.id == own.id }.count, 1)
    }

    // MARK: The Watch

    func testTheWatchStartsANewDayClean() throws {
        let done = WatchExercise(id: "bench", exerciseID: "bench", name: "Bench press", scheme: "3 × 8", weight: 135,
                                 setsDone: 3, targetSets: 3, rest: 90, timed: false, assisted: false, lastReps: 8,
                                 repTop: 8, done: true)
        var c = WatchContext(personName: "Test", dayTitle: "Push", colorIndex: 0, inProgress: false, exercises: [done],
                             waterOz: 40, waterGoalOz: 90, inML: false, updated: .now)
        XCTAssertNil(c.onNewDay(), "From today: as it is")
        let midnight = Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400)
        c.updated = midnight.addingTimeInterval(-3600)
        let morning = try XCTUnwrap(c.onNewDay(midnight.addingTimeInterval(8 * 3600)))
        XCTAssertEqual(morning.waterOz, 0)
        XCTAssertEqual(morning.exercises[0].setsDone, 0)
        XCTAssertFalse(morning.exercises[0].done)
        XCTAssertEqual(morning.exercises[0].weight, 135)
        XCTAssertNil(morning.onNewDay(midnight.addingTimeInterval(9 * 3600)), "Only once")
        // Past midnight in the middle of a workout: only the water starts over.
        c.inProgress = true
        let late = try XCTUnwrap(c.onNewDay(midnight.addingTimeInterval(600)))
        XCTAssertTrue(late.inProgress)
        XCTAssertEqual(late.exercises[0].setsDone, 3)
        XCTAssertEqual(late.waterOz, 0)
    }

    func testASetFromTheWatchOpensTheDayItBelongsTo() throws {
        let ctx = try store()
        let p = Person(name: "Test")
        ctx.insert(p)
        try ctx.save()
        let days = Program.days
        UserDefaults.standard.set(days[0].id, forKey: "selectedDayID")
        UserDefaults.standard.set(TrainingSettings.todayKey, forKey: "dayPickedOn")
        // The Watch was still showing another day than the iPhone would start.
        let only = try XCTUnwrap(days[1].exercises.first { e in !days[0].exercises.contains { $0.id == e.id } })
        let s = PhoneBridge.session(ctx, person: p, slotID: only.id)
        XCTAssertEqual(s.dayID, days.first { $0.exercises.contains { $0.id == only.id } }?.id)
        // From then on it's the workout that's going.
        XCTAssertEqual(PhoneBridge.session(ctx, person: p, slotID: days[0].exercises[0].id).id, s.id)
    }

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

    func testTheGoalDateCountsFromTheLastWeighIn() throws {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        func day(_ ago: Int) throws -> Date { try XCTUnwrap(cal.date(byAdding: .day, value: -ago, to: today)) }
        // Losing 1 lb every 3 days; the last weigh-in, 3 days ago, was 170.
        let points = try (0..<10).map { i in (date: try day(3 + 3 * (9 - i)), weight: 179 - Double(i)) }
        let trend = weightTrend(points)
        let last = points.last?.date
        let date = try XCTUnwrap(goalDate(160, trend: trend, from: last))
        XCTAssertEqual(date.timeIntervalSince(today) / 86_400, 27, accuracy: 0.2, "30 days from that weigh-in, not from today")
        XCTAssertNil(goalDate(185, trend: trend, from: last), "Going the other way")
        XCTAssertNil(goalDate(nil, trend: trend, from: last), "No goal")
        XCTAssertNil(goalDate(160, trend: nil, from: last), "No pace yet")
        XCTAssertNil(goalDate(160, trend: trend, from: try day(60)), "That day has passed: the last weigh-in is too old")
    }

    func testTheWaterWidgetStartsTheDayAtZero() throws {
        var snap = WidgetSnapshot.placeholder
        snap.waterOz = 64
        snap.waterDay = .now
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: .now))
        XCTAssertEqual(snap.ounces(on: .now), 64)
        XCTAssertEqual(snap.ounces(on: tomorrow), 0, "Drawn ahead of time for after midnight")
    }

    /// With "Stick to weekdays" the widget is right on days the app isn't opened, too.
    func testTheWidgetKnowsEveryDaysWorkout() throws {
        let person = Person(name: "Alex"), week: Set<Int> = [2, 4, 6]   // Monday, Wednesday and Friday
        UserDefaults.standard.set("2,4,6", forKey: "trainingDays")
        XCTAssertNil(SnapshotWriter.snapshot(for: person, sessions: [], trainingDays: week).weekdays)
        UserDefaults.standard.set(SplitMode.weekdays.rawValue, forKey: TrainingSettings.splitModeKey)
        let snap = SnapshotWriter.snapshot(for: person, sessions: [], trainingDays: week)
        for n in 0..<15 {
            let day = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: n, to: .now))
            let expected = MissedDays.weekdayDay(for: day, trainingDays: week)
            XCTAssertEqual(snap.next(on: day).title, expected.title, "In \(n) days")
            XCTAssertEqual(snap.next(on: day).count, expected.exercises.count, "In \(n) days")
        }
        XCTAssertEqual(Set((snap.weekdays ?? []).map(\.title)).count, 3, "Three gym days, three workouts")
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
