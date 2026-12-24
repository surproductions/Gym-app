import SwiftData
import XCTest
@testable import GymLog

/// kg/lb, the plate calculator, warm-up sets, effort ratings and exercise notes.
final class PhaseOneTests: XCTestCase {
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: Units.key)
        stores = []
        super.tearDown()
    }

    func testPoundsAndKilogramsRoundTrip() {
        UserDefaults.standard.set(false, forKey: Units.key)
        XCTAssertEqual(formatWeight(135), "135")
        XCTAssertEqual(Units.parse("135"), 135)
        UserDefaults.standard.set(true, forKey: Units.key)
        XCTAssertEqual(Units.unit, "kg")
        XCTAssertEqual(formatWeight(Units.toLb(60)), "60")
        XCTAssertEqual(formatWeight(135), "61.2")
        XCTAssertEqual(Units.parse("100")!, 220.46, accuracy: 0.01)
        XCTAssertEqual(Units.stepShown(forLbStep: 5), 2.5)
        XCTAssertEqual(Units.stepShown(forLbStep: 2.5), 1.25)
        XCTAssertEqual(formatPounds(135), "135", "Text for Claude and spreadsheets stays in pounds")
    }

    /// Targets in seconds ("45 s") are timed; reps, distances and longer words that start with an s aren't.
    func testTimedTargets() {
        func timed(_ reps: String) -> Bool { Exercise(id: "x", name: "x", sets: 3, reps: reps, weighted: false, rest: 60, step: 5).isTimed }
        for reps in ["45 s", "45s", "30–60s", "30–45 s", "60 s / side", "3 x 30s", "20s hold"] { XCTAssertTrue(timed(reps), reps) }
        for reps in ["8–12", "10 / leg", "max", "", "20 m", "3 sets", "30 sec", "5 steps", "12 S", "s"] { XCTAssertFalse(timed(reps), reps) }
    }

    func testDayPickerFitsEveryDayOnScreen() {
        XCTAssertEqual(DayGridLayout.perRow(3), 3)
        XCTAssertEqual(DayGridLayout.perRow(5), 5, "Up to five share one row")
        XCTAssertEqual(DayGridLayout.perRow(6), 3, "Six: two rows of three")
        XCTAssertEqual(DayGridLayout.perRow(7), 4, "Seven: four on top, three underneath")
    }

    func testPlatesPerSide() {
        let lb = PlateMath.perSide(total: 225, bar: 45, plates: PlateMath.lbPlates)
        XCTAssertEqual(lb.plates, [45, 45])
        XCTAssertEqual(lb.leftover, 0)
        let odd = PlateMath.perSide(total: 187.5, bar: 45, plates: PlateMath.lbPlates)
        XCTAssertEqual(odd.plates, [45, 25])
        XCTAssertEqual(odd.leftover, 2.5, accuracy: 0.01, "2.5 lb plates can't make 1.25 per side")
        let kg = PlateMath.perSide(total: 100, bar: 20, plates: PlateMath.kgPlates)
        XCTAssertEqual(kg.plates, [25, 15])
        XCTAssertEqual(PlateMath.perSide(total: 45, bar: 45, plates: PlateMath.lbPlates).plates, [])
    }

    /// The program's own bench press is "Bench press (or DB press)": that used to count as a dumbbell lift.
    func testWhichLiftsUseABarbell() {
        for name in ["Bench press (or DB press)", "Overhead press", "Barbell or cable row", "Squat (or leg press)",
                     "Romanian deadlift", "EZ-bar or barbell curl", "Hip thrust", "Incline barbell press",
                     "Close-grip bench press", "Upright row"] {
            XCTAssertTrue(PlateMath.namesBarbell(name), name)
        }
        for name in ["Incline dumbbell press", "Dumbbell bench press (or floor press)", "Machine chest press", "Goblet squat",
                     "Leg press", "Hack squat", "Bulgarian split squat", "Arnold press", "T-bar row", "Seated cable row",
                     "Chest-supported row", "Landmine press", "Lat pulldown", "Biceps curl", "Medicine ball throw"] {
            XCTAssertFalse(PlateMath.namesBarbell(name), name)
        }
    }

    func testWarmupsRampUpUnderTheWorkingWeight() {
        UserDefaults.standard.set(false, forKey: Units.key)
        let bench = Exercise(id: "bench", name: "Bench press", sets: 4, reps: "6–8", weighted: true, rest: 150, step: 5)
        let plan = Warmups.plan(for: bench, working: 225)
        XCTAssertFalse(plan.isEmpty)
        XCTAssertEqual(plan.first?.weight, 45, "Starts with the empty bar")
        XCTAssertTrue(zip(plan, plan.dropFirst()).allSatisfy { $0.weight < $1.weight }, "Each one heavier")
        XCTAssertTrue(plan.allSatisfy { $0.weight < 225 })
        XCTAssertTrue(Warmups.plan(for: bench, working: 65).isEmpty, "No warm-ups for light weights")
        let plank = Exercise(id: "plank", name: "Plank", sets: 3, reps: "30–60 s", weighted: false, rest: 60, step: 5)
        XCTAssertTrue(Warmups.plan(for: plank, working: 25).isEmpty)
    }

    /// Kept for the whole test: a model context doesn't keep its container alive.
    private var stores: [ModelContainer] = []

    @MainActor
    private func memoryStore() throws -> ModelContainer {
        let c = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                   FoodEntry.self, WaterEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        stores.append(c)
        return c
    }

    @MainActor
    func testBackupKeepsEffortAndNotes() throws {
        let container = try memoryStore()
        let ctx = container.mainContext
        let p = Person(name: "Tester")
        ctx.insert(p)
        let set = SetEntry(personID: p.id, exerciseID: "bench", setIndex: 1, weight: 185, reps: 5)
        set.effort = Effort.hard.rawValue
        ctx.insert(set)
        ExerciseNotes.shared.set("Use the left rack", person: p.id, exercise: "bench")
        defer { ExerciseNotes.shared.set(nil, person: p.id, exercise: "bench") }

        let file = try Backup.read(try Backup.data(context: ctx))
        XCTAssertEqual(file.version, 6)
        XCTAssertEqual(file.sets?.first?.effort, Effort.hard.rawValue)
        XCTAssertEqual(file.exerciseNotes?["\(p.id.uuidString)|bench"], "Use the left rack")

        // Restore into a second, empty app (a new phone).
        let other = try memoryStore()
        let fresh = other.mainContext
        _ = try Backup.restore(file, into: fresh)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<SetEntry>()).first?.effort, Effort.hard.rawValue)
    }
}
