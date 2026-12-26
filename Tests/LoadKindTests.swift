import SwiftData
import XCTest
@testable import GymLog

/// Assisted, added and plain weights: which way progress goes, and what happens to history when the kind changes.
@MainActor
final class LoadKindTests: XCTestCase {
    private var stores: [ModelContainer] = []

    override func tearDown() async throws {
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

    private func exercise(_ name: String, weighted: Bool = true, reps: String = "6–8", sets: Int = 3) -> Exercise {
        Exercise(id: "load-test", name: name, sets: sets, reps: reps, weighted: weighted, rest: 90, step: 5)
    }

    private func day(_ ctx: ModelContext, _ ex: Exercise, person: UUID, back: Int, weight: Double, reps: [Int],
                     kind: LoadKind? = nil) -> [SetEntry] {
        let date = Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(-back) * 86_400 + 12 * 3600)
        return reps.enumerated().map { i, r in
            let s = SetEntry(personID: person, exerciseID: ex.id, setIndex: i + 1, weight: weight, reps: r, date: date,
                             loadKind: kind?.rawValue)
            ctx.insert(s)
            return s
        }
    }

    func testWhatEachExerciseStartsAs() {
        let assisted = ["Pull-ups (or lat pulldown)", "Chin-ups", "Pull ups", "Wide-grip pullups", "Assisted pull-up", "Assisted dips",
                        "Band-assisted or machine-assisted pull-ups", "Banded pull-ups", "Assisted pistol squat", "Machine pull-up"]
        let added = ["Weighted pull-ups", "Weighted chin-ups", "Negative chin-ups", "Unassisted pull-ups", "Scapular pull-ups",
                     "Dips", "Ring dips", "Weighted dips", "Bench dips", "Push-ups", "Muscle-up", "Pistol squat",
                     "Nordic curl", "Inverted table row", "Hanging knee / leg raise", "Plank", "Decline sit-up"]
        let weight = ["Bench press (or DB press)", "Lat pulldown", "Lat pulldown (underhand)", "Machine dip", "Cable crunch",
                      "Weighted dips or close-grip bench", "Ab wheel or cable crunch", "Cable pull-through", "Band pull-apart",
                      "Dumbbell pullover", "Face pull", "Triceps pushdown", "Squat (or leg press)", "Hip thrust"]
        for n in assisted { XCTAssertEqual(exercise(n).load, .assisted, n) }
        for n in added { XCTAssertEqual(exercise(n).load, .added, n) }
        for n in weight { XCTAssertEqual(exercise(n).load, .weight, n) }
        // Whatever was picked beats the name, and a custom exercise can be any of them.
        for kind in LoadKind.allCases {
            for n in ["Pull-ups", "Dips", "My own move"] { XCTAssertEqual(exercise(n).with(load: kind).load, kind, n) }
            XCTAssertEqual(Exercise.custom(name: "My own move").with(load: kind).load, kind)
        }
        XCTAssertEqual(Exercise.custom(name: "My own move").load, .weight)
    }

    func testEveryBuiltInExerciseIsSensible() {
        for ex in ProgramStore.defaultDays.flatMap(\.exercises) + TravelCatalog.all {
            let n = ex.name.lowercased()
            XCTAssertEqual(ex.load == .assisted, n.contains("pull-up") || n.contains("chin-up"), ex.name)
            if !ex.weighted { XCTAssertNotEqual(ex.load, .weight, ex.name) }
        }
    }

    func testAssistedGoesDownAndTheRestGoUp() {
        UserDefaults.standard.set(false, forKey: Units.key)
        let pull = exercise("Pull-ups")
        XCTAssertEqual(Progression.next(after: 50, for: pull), 45, "Less help is harder")
        XCTAssertEqual(Progression.next(after: 3, for: pull), 0, "Never below no help")
        XCTAssertNil(Progression.next(after: 0, for: pull))
        XCTAssertEqual(Progression.next(after: 25, for: pull.with(load: .added)), 30, "A dumbbell between the feet goes up")
        XCTAssertNil(Progression.next(after: 0, for: exercise("Push-ups")), "Just your body: no weight to add to")
        XCTAssertEqual(Progression.next(after: 135, for: exercise("Bench press")), 140)
        XCTAssertEqual(Progression.working([50, 40, 45], for: pull), 40)
        XCTAssertEqual(Progression.working([50, 40, 45], for: pull.with(load: .added)), 50)
    }

    func testOnlyMovesOnAfterEveryRep() throws {
        let ctx = try store(), me = UUID(), pull = exercise("Pull-ups")
        let good = day(ctx, pull, person: me, back: 3, weight: 50, reps: [8, 8, 8])
        XCTAssertEqual(Progression.mastered(good, for: pull), 50)
        XCTAssertNil(Progression.mastered(good, for: pull, sessions: 2))
        let short = day(ctx, pull, person: me, back: 1, weight: 45, reps: [8, 8, 6])
        XCTAssertNil(Progression.mastered(good + short, for: pull))
        good[2].effort = Effort.max.rawValue
        XCTAssertNil(Progression.mastered(good, for: pull), "Nothing left in the tank: stay here")
    }

    func testRecordsRunFromHelpToAddedWeight() throws {
        let pull = exercise("Pull-ups")
        func score(_ w: Double, _ r: Int, _ k: LoadKind) throws -> Double {
            try XCTUnwrap(comparableScore(weight: w, reps: r, load: k, exercise: pull))
        }
        let climb = [try score(50, 8, .assisted), try score(45, 6, .assisted), try score(45, 8, .assisted),
                     try score(0, 5, .assisted), try score(0, 6, .added), try score(5, 3, .added), try score(10, 3, .added)]
        XCTAssertEqual(climb, climb.sorted())
        XCTAssertEqual(Set(climb).count, climb.count)
        XCTAssertNil(comparableScore(weight: 120, reps: 8, load: .weight, exercise: pull), "A pulldown stack isn't comparable")
    }

    func testChangingTheKindKeepsHistoryRight() throws {
        let ctx = try store(), me = UUID(), other = UUID(), pull = exercise("Pull-ups")
        defer { LoadKinds.shared.clear(exercise: pull.id) }
        let mine = day(ctx, pull, person: me, back: 3, weight: 50, reps: [8])[0]
        let theirs = day(ctx, pull, person: other, back: 3, weight: 25, reps: [8])[0]
        XCTAssertNil(LoadKinds.shared.stamp(for: pull, person: me), "Nobody has picked yet")
        XCTAssertTrue(LoadHistory.needsAnswer(ctx, exercise: pull.id, person: me))

        // Off the machine and onto a belt: the 50 lb stays help.
        LoadHistory.change(pull, to: .added, person: me, past: .assisted, context: ctx)
        XCTAssertEqual(pull.done(by: me).load, .added)
        XCTAssertEqual(mine.load(in: pull.done(by: me)), .assisted)
        XCTAssertEqual(mine.volume(in: pull.done(by: me)), 0, "Help isn't weight moved")
        XCTAssertFalse(LoadHistory.needsAnswer(ctx, exercise: pull.id, person: me), "Only asks once")
        XCTAssertEqual(LoadKinds.shared.stamp(for: pull.done(by: me), person: me), "added")

        // The other person isn't affected, and theirs was a belt all along.
        XCTAssertEqual(pull.done(by: other).load, .assisted)
        LoadHistory.change(pull, to: .added, person: other, past: .added, context: ctx)
        XCTAssertEqual(theirs.load(in: pull.done(by: other)), .added)
        XCTAssertEqual(theirs.volume(in: pull.done(by: other)), 200)
    }

    func testChartGoesFromHelpToAddedWeight() {
        func points(_ list: [(Double, LoadKind)], now: LoadKind) -> [LiftPoint] {
            LiftPoint.series(list.enumerated().map { i, e in
                (date: Date(timeIntervalSince1970: Double(i) * 86_400), weight: e.0, load: e.1)
            }, now: now)
        }
        let help = points([(50, .assisted), (40, .assisted), (0, .assisted)], now: .assisted)
        XCTAssertEqual(help.map(\.weight), [50, 40, 0])
        XCTAssertTrue(LiftPoint.lessIsBetter(help))
        let both = points([(50, .assisted), (0, .assisted), (10, .added)], now: .added)
        XCTAssertEqual(both.map(\.weight), [-50, 0, 10])
        XCTAssertFalse(LiftPoint.lessIsBetter(both))
        XCTAssertLessThan(yDomain(both, pad: 0.2).lowerBound, -50)
        XCTAssertEqual(points([(120, .weight), (40, .assisted)], now: .assisted).map(\.weight), [40])
    }

    func testBackupKeepsTheKind() throws {
        let ctx = try store()
        let p = Person(name: "Tester")
        ctx.insert(p)
        ctx.insert(SetEntry(personID: p.id, exerciseID: "pullup", setIndex: 1, weight: 40, reps: 8, loadKind: "assisted"))
        ctx.insert(WeightEntry(personID: p.id, exerciseID: "pullup", weight: 40, loadKind: "assisted"))
        LoadKinds.shared.set(.added, person: p.id, exercise: "pullup")
        defer { LoadKinds.shared.set(nil, person: p.id, exercise: "pullup") }
        let file = try Backup.read(try Backup.data(context: ctx))
        XCTAssertEqual(file.exerciseLoads?["\(p.id.uuidString)|pullup"], "added")

        LoadKinds.shared.set(nil, person: p.id, exercise: "pullup")
        let fresh = try store()
        _ = try Backup.restore(file, into: fresh)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<SetEntry>()).first?.loadKind, "assisted")
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<WeightEntry>()).first?.loadKind, "assisted")
        XCTAssertEqual(LoadKinds.shared.kind(person: p.id, exercise: "pullup"), .added)
    }
}
