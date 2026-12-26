import SwiftData
import XCTest
@testable import GymLog

/// Compiled into an older version of the app by Tools/probe/upgrade.sh: leaves the data that 40 days of using it would,
/// where that version keeps it. AroundTheAppTests.testDataFromAnOlderVersion looks for it after the update.
@MainActor
final class SeedTests: XCTestCase {
    func testFill() throws {
        let ctx = AppModel.container.mainContext, d = UserDefaults.standard
        for p in try ctx.fetch(FetchDescriptor<Person>()) { ctx.delete(p) }
        let me = Person(name: "Old Me", goalWeight: 165)
        me.waterGoal = 100
        me.calorieTarget = 2400
        ctx.insert(me)
        d.set(me.id.uuidString, forKey: "activePersonID")
        for back in 1...40 {
            let start = Date.now.addingTimeInterval(Double(-back) * 86_400)
            let s = Session(personID: me.id, dayID: "d1", totalCount: 5, startedAt: start)
            s.endedAt = start.addingTimeInterval(3000)
            s.completedIDs = ["bench", "a", "b"]
            s.swaps = ["bench": "dbbench"]
            if back == 1 { s.avgHeartRate = 121 }
            ctx.insert(s)
            for i in 1...3 {
                ctx.insert(SetEntry(personID: me.id, exerciseID: "bench", setIndex: i, weight: 100 + Double(back), reps: 8, date: start))
            }
            ctx.insert(WeightEntry(personID: me.id, exerciseID: "bench", weight: 100 + Double(back), date: start))
            ctx.insert(BodyWeight(personID: me.id, weight: 180 - Double(back) / 10, date: start))
            ctx.insert(WaterEntry(personID: me.id, ounces: 80, date: start))
            ctx.insert(FoodEntry(personID: me.id, name: "Eggs", calories: 500, protein: 40, carbs: 10, fat: 30,
                                 photo: Data(repeating: 7, count: 300_000), date: start))
        }
        try ctx.save()

        // Their own program: a day renamed and an exercise added.
        var days = ProgramStore.shared.days
        days[0].title = "My push day"
        days[0].exercises.append(Exercise(id: "custom-sled", name: "Sled push", sets: 3, reps: "10", weighted: true, rest: 90, step: 10))
        ProgramStore.shared.days = days
        // The app under this test started empty, so a version that has setup is waiting in it. Someone with 40 days of
        // workouts finished it. (The versions before setup don't know these; nothing is written for them.)
        if d.object(forKey: "onboardingInProgress") != nil {
            d.set(true, forKey: "onboardingDone")
            d.removeObject(forKey: "onboardingInProgress")
        }
        d.synchronize()
        // Long enough for the app itself to settle on the person that's active now.
        RunLoop.main.run(until: Date().addingTimeInterval(3))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<SetEntry>()), 120)
        XCTAssertEqual(d.string(forKey: "activePersonID"), me.id.uuidString)
        for p in try ctx.fetch(FetchDescriptor<Person>()) where p.id != me.id { ctx.delete(p) }
        try ctx.save()
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Person>()), 1)
    }
}
