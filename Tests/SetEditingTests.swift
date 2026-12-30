import SwiftData
import SwiftUI
import XCTest
@testable import GymLog

/// Changing a set after it's logged: what's saved, which weight the next set gets, and what's left alone.
@MainActor
final class SetEditingTests: XCTestCase {
    private var stores: [ModelContainer] = []
    private let person = UUID()

    override func setUp() async throws {
        UserDefaults.standard.set(false, forKey: Units.key)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(false, forKey: Units.key)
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

    private func exercise(_ name: String = "My lift", id: String = "edit-test", reps: String = "6–8", load: LoadKind = .weight) -> Exercise {
        Exercise(id: id, name: name, sets: 3, reps: reps, weighted: true, rest: 90, step: 5).with(load: load)
    }

    private func log(_ ctx: ModelContext, _ ex: Exercise, _ numbers: [(Double, Int)], minutesAgo: Double = 30) -> [SetEntry] {
        numbers.enumerated().map { i, n in
            let s = SetEntry(personID: person, exerciseID: ex.id, setIndex: i + 1, weight: n.0, reps: n.1,
                             date: .now.addingTimeInterval((-minutesAgo + Double(i) * 2) * 60), loadKind: ex.load.rawValue)
            ctx.insert(s)
            return s
        }
    }

    func testAnySetChangesAndKeepsItsPlace() throws {
        let ctx = try store(), ex = exercise()
        let sets = log(ctx, ex, [(135, 8), (135, 8), (135, 7)])
        for (i, s) in sets.enumerated() {
            let date = s.date
            _ = SetEditing.apply(SetChange(weight: 140, reps: 5 + i, effort: Effort.hard.rawValue), to: s, today: sets, exercise: ex, working: 135)
            XCTAssertEqual(s.weight, 140)
            XCTAssertEqual(s.reps, 5 + i)
            XCTAssertEqual(s.effort, Effort.hard.rawValue)
            XCTAssertEqual(s.setIndex, i + 1, "It stays where it was")
            XCTAssertEqual(s.date, date, "And when it was")
        }
        _ = SetEditing.apply(SetChange(weight: 140, reps: 5, effort: nil), to: sets[0], today: sets, exercise: ex, working: 140)
        XCTAssertNil(sets[0].effort, "The rating can be taken back")
    }

    func testTheNextSetsWeightFollowsTheTopSet() throws {
        let ctx = try store(), ex = exercise()
        var sets = log(ctx, ex, [(135, 8), (1350, 8)])   // a slip
        XCTAssertEqual(SetEditing.apply(SetChange(weight: 145, reps: 8, effort: nil), to: sets[1], today: sets, exercise: ex, working: 1350), 145)
        // A lighter set isn't what the next one goes by.
        XCTAssertNil(SetEditing.apply(SetChange(weight: 125, reps: 8, effort: nil), to: sets[0], today: sets, exercise: ex, working: 145))
        // Another weight was already put in for the next set: that one stays.
        XCTAssertNil(SetEditing.apply(SetChange(weight: 150, reps: 8, effort: nil), to: sets[1], today: sets, exercise: ex, working: 155))
        // Only the reps: nothing to follow.
        XCTAssertNil(SetEditing.apply(SetChange(weight: 150, reps: 9, effort: nil), to: sets[1], today: sets, exercise: ex, working: 150))

        // Help from a machine: the least is the top.
        let pull = exercise("Pull-ups", id: "edit-pull", load: .assisted)
        sets = log(ctx, pull, [(50, 8), (40, 8)])
        XCTAssertEqual(SetEditing.apply(SetChange(weight: 45, reps: 8, effort: nil), to: sets[1], today: sets, exercise: pull, working: 40), 45)
        XCTAssertNil(SetEditing.apply(SetChange(weight: 60, reps: 8, effort: nil), to: sets[0], today: sets, exercise: pull, working: 45))
    }

    func testTheNextSetsWeightAfterDeletingOne() throws {
        let ctx = try store(), ex = exercise()
        let sets = log(ctx, ex, [(135, 8), (1350, 8)])   // a slip
        XCTAssertEqual(SetEditing.weightAfterDeleting(sets[1], today: sets, exercise: ex, working: 1350), 135)
        // A lighter set isn't what the next one goes by.
        XCTAssertNil(SetEditing.weightAfterDeleting(sets[0], today: sets, exercise: ex, working: 1350))
        // Another weight was already typed for the next set: that one stays.
        XCTAssertNil(SetEditing.weightAfterDeleting(sets[1], today: sets, exercise: ex, working: 145))
        // The only set: its weight stays, to log it again.
        XCTAssertNil(SetEditing.weightAfterDeleting(sets[0], today: [sets[0]], exercise: ex, working: 135))
    }

    /// A set from before the exercise was switched to added weight keeps its own kind, and doesn't move the new weight.
    func testASetOfAnotherKind() throws {
        let ctx = try store()
        let helped = exercise("Pull-ups", id: "edit-switch", load: .assisted), added = helped.with(load: .added)
        let sets = log(ctx, helped, [(20, 8)]) + log(ctx, added, [(10, 6)], minutesAgo: 10)
        XCTAssertEqual(SetToEdit(sets[0], in: added).load, .assisted)
        XCTAssertNil(SetEditing.apply(SetChange(weight: 30, reps: 8, effort: nil), to: sets[0], today: sets, exercise: added, working: 10))
        XCTAssertEqual(sets[0].load(in: added), .assisted)
    }

    func testWhatsTyped() throws {
        let ctx = try store(), ex = exercise()
        let s = log(ctx, ex, [(135, 8)])[0]
        var edit = SetToEdit(s, in: ex)
        XCTAssertEqual(edit.change(weightText: "142.5", reps: 9, effort: 2), SetChange(weight: 142.5, reps: 9, effort: 2))
        XCTAssertEqual(edit.change(weightText: "", reps: 0, effort: nil), SetChange(weight: 135, reps: 8, effort: nil), "Empty means as it was")
        XCTAssertEqual(edit.change(weightText: "abc", reps: 500, effort: nil), SetChange(weight: 135, reps: 100, effort: nil))
        XCTAssertEqual(edit.change(weightText: "0", reps: 8, effort: nil).weight, 0)

        // In kilograms the text is rounded. Not touching it leaves the exact weight, or it would creep with every edit.
        UserDefaults.standard.set(true, forKey: Units.key)
        edit = SetToEdit(s, in: ex)
        XCTAssertEqual(edit.change(weightText: formatWeight(135), reps: 9, effort: nil).weight, 135)
        XCTAssertEqual(edit.change(weightText: "60", reps: 9, effort: nil).weight, 60 * Units.lbPerKg, accuracy: 0.001)

        // Seconds go further than reps.
        let plank = exercise("Plank", id: "edit-plank", reps: "30–60 s")
        let hold = log(ctx, plank, [(0, 45)])[0]
        XCTAssertEqual(SetToEdit(hold, in: plank).change(weightText: "0", reps: 1200, effort: nil).reps, 900)
        XCTAssertEqual(SetToEdit.text(weight: 0, load: .weight, reps: 45, timed: true), "45 s")

        // The stopwatch has no limit. A hold that's past the usual one isn't cut short by changing something else.
        let long = SetToEdit(log(ctx, plank, [(0, 1140)])[0], in: plank)
        XCTAssertEqual(long.change(weightText: "10", reps: 1140, effort: nil), SetChange(weight: 10, reps: 1140, effort: nil))
        XCTAssertEqual(long.change(weightText: "0", reps: 60, effort: nil).reps, 60)
    }

    /// Going over the sets before finishing shows every one of them, also of an exercise that was swapped out.
    func testTodaysSetsByExercise() throws {
        let ctx = try store()
        let a = exercise("A", id: "a"), b = exercise("B", id: "b"), gone = exercise("Gone", id: "gone")
        let sets = log(ctx, b, [(100, 8), (100, 7)]) + log(ctx, a, [(50, 10)], minutesAgo: 20) + log(ctx, gone, [(20, 12)], minutesAgo: 60)
        let groups = SetGroup.all([(a, a), (b, b)], sets: sets.reversed()) { $0 == "gone" ? gone : nil }
        XCTAssertEqual(groups.map(\.id), ["a", "b", "gone"])
        XCTAssertEqual(groups[1].sets.map(\.setIndex), [1, 2])
        XCTAssertNil(groups[2].slot)
        // The workout's numbers count the swapped-out one too.
        XCTAssertEqual(groups.setCount, 4)
        let lifted: Double = 1500 + 500 + 240
        XCTAssertEqual(groups.volume, lifted, accuracy: 0.01)
        XCTAssertTrue(SetGroup.all([(a, a)], sets: []) { _ in nil }.isEmpty)
    }
}
