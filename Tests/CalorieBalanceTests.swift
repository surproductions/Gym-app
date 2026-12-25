import SwiftData
import XCTest
@testable import GymLog

@MainActor
final class CalorieBalanceTests: XCTestCase {
    private var stores: [ModelContainer] = []
    private let cal = Calendar.current

    private func makeStore() throws -> ModelContainer {
        let c = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                   FoodEntry.self, WaterEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        stores.append(c)
        return c
    }

    /// How much of today is over at noon: half, except on the day the clocks change.
    private var half: Double { noon.timeIntervalSince(cal.startOfDay(for: noon)) / 86_400 }
    private var noon: Date { cal.date(bySettingHour: 12, minute: 0, second: 0, of: .now)! }
    private func day(_ offset: Int, hour: Int = 9) -> Date {
        cal.date(byAdding: .day, value: offset, to: cal.date(bySettingHour: hour, minute: 0, second: 0, of: .now)!)!
    }

    private func person(_ ctx: ModelContext) -> Person {
        let p = Person(name: "Test", goalWeight: 170)
        p.height = 70
        p.birthYear = TargetMath.currentYear - 30
        p.sex = "male"
        ctx.insert(p)
        return p
    }

    private func meal(_ p: Person, _ kcal: Double, _ date: Date, _ ctx: ModelContext) -> FoodEntry {
        let f = FoodEntry(personID: p.id, name: "Meal", calories: kcal, protein: 0, carbs: 0, fat: 0, date: date)
        ctx.insert(f)
        return f
    }

    func testRestingCaloriesUseSetupDetails() throws {
        let ctx = try makeStore().mainContext
        let p = person(ctx)
        let b = CalorieBalance(person: p, foods: [], sessions: [], bodyWeight: 180, activeByDay: nil, now: noon)
        let expected = TargetMath.restingCalories(weightLb: 180, heightIn: 70, age: 30, sex: .male)
        XCTAssertEqual(b.restingPerDay, expected, accuracy: 0.01)
        XCTAssertGreaterThan(b.restingPerDay, 1700)
        XCTAssertLessThan(b.restingPerDay, 1900)
    }

    func testTodayAndWeekWithAppleHealth() throws {
        let ctx = try makeStore().mainContext
        let p = person(ctx)
        let foods = [meal(p, 1000, day(0), ctx),
                     meal(p, 2500, day(-1), ctx),
                     meal(p, 100, day(-2), ctx)]      // too little to be a real day: left out
        let active: [Date: Double] = [cal.startOfDay(for: day(0)): 200, cal.startOfDay(for: day(-1)): 500]
        let b = CalorieBalance(person: p, foods: foods, sessions: [], bodyWeight: 180, activeByDay: active, now: noon)
        let r = b.restingPerDay

        let today = b.today
        XCTAssertEqual(today.eaten, 1000)
        XCTAssertEqual(today.burned, r * half + 200, accuracy: 1)
        XCTAssertEqual(today.balance, 1000 - (r * half + 200), accuracy: 1)

        let week = b.week
        XCTAssertEqual(week.days, 2)
        XCTAssertEqual(week.eaten, 3500)
        XCTAssertEqual(week.burned, (r * half + 200) + (r + 500), accuracy: 1)
        XCTAssertEqual(week.pounds, week.balance / 3500, accuracy: 0.0001)
        XCTAssertTrue(b.usesHealth)
    }

    /// Health is on but has nothing for the day (reading not allowed, or the Watch not worn): the estimate.
    func testADayWithoutHealthDataIsEstimated() throws {
        let ctx = try makeStore().mainContext
        let p = person(ctx)
        let foods = [meal(p, 2500, day(-1), ctx)]
        let b = CalorieBalance(person: p, foods: foods, sessions: [], bodyWeight: 180, activeByDay: [:], now: noon)
        XCTAssertEqual(b.week.burned, b.restingPerDay * (1 + half) * 1.2, accuracy: 1)
    }

    func testEstimateWithoutHealthCountsWorkouts() throws {
        let ctx = try makeStore().mainContext
        let p = person(ctx)
        let s = Session(personID: p.id, dayID: "d1", totalCount: 5, startedAt: day(-1, hour: 17))
        s.endedAt = s.startedAt.addingTimeInterval(60 * 60)
        ctx.insert(s)
        let foods = [meal(p, 3000, day(-1), ctx)]
        let b = CalorieBalance(person: p, foods: foods, sessions: [s], bodyWeight: 180, activeByDay: nil, now: noon)
        let r = b.restingPerDay
        let week = b.week
        // Today (nothing eaten yet) plus yesterday.
        XCTAssertEqual(week.days, 2)
        XCTAssertEqual(week.burned, r * half * 1.2 + r * 1.2 + 60 * 5, accuracy: 1)
        XCTAssertFalse(b.usesHealth)
        // Positive means more eaten than burned.
        let surplus = CalorieBalance(person: p, foods: [meal(p, 6000, day(-1), ctx)], sessions: [], bodyWeight: 180,
                                     activeByDay: nil, now: noon).week
        XCTAssertGreaterThan(surplus.balance, 0)
    }

    func testSixMonthsLeavesOutOlderDays() throws {
        let ctx = try makeStore().mainContext
        let p = person(ctx)
        let foods = [meal(p, 2000, day(-10), ctx), meal(p, 2000, day(-100), ctx), meal(p, 2000, day(-200), ctx)]
        let b = CalorieBalance(person: p, foods: foods, sessions: [], bodyWeight: 180, activeByDay: [:], now: noon)
        XCTAssertEqual(b.sixMonths.eaten, 4000)
        XCTAssertEqual(b.sixMonths.days, 3)    // today plus the two logged days
        XCTAssertEqual(CalorieBalanceCard.signed(-450.4), "−450")
        // The way the phone's region writes it: 1,234 or 1.234.
        XCTAssertEqual(CalorieBalanceCard.signed(1234), "+" + 1234.formatted())
    }

    func testSectionSwitches() {
        var raw = ""
        XCTAssertTrue(SectionPrefs.isOn(.homeGoals, in: raw))
        XCTAssertFalse(SectionPrefs.isOn(.homeBalance, in: raw))
        raw = SectionPrefs.setting(.homeGoals, on: false, in: raw)
        raw = SectionPrefs.setting(.homeBalance, on: true, in: raw)
        XCTAssertFalse(SectionPrefs.isOn(.homeGoals, in: raw))
        XCTAssertTrue(SectionPrefs.isOn(.homeBalance, in: raw))
        XCTAssertTrue(SectionPrefs.isOn(.progressRecords, in: raw))
        // Back to the defaults stores nothing.
        raw = SectionPrefs.setting(.homeGoals, on: true, in: raw)
        raw = SectionPrefs.setting(.homeBalance, on: false, in: raw)
        XCTAssertEqual(raw, "")
        XCTAssertEqual(Set(AppSection.allCases.map(\.tab)).count, 3)
    }
}
