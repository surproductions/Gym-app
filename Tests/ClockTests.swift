import XCTest
@testable import GymLog

/// Days that aren't 24 hours long, nights that go past midnight, weeks that start on another day.
@MainActor
final class ClockTests: XCTestCase {
    private var zone = NSTimeZone.default

    override func setUp() {
        super.setUp()
        zone = NSTimeZone.default
    }

    override func tearDown() {
        NSTimeZone.default = zone
        super.tearDown()
    }

    private func go(to id: String) throws {
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: id))
        XCTAssertEqual(Calendar.current.timeZone.identifier, id, "The app doesn't see the zone this test is about")
    }

    /// A date on the usual calendar, in the zone the test is in.
    private func on(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) throws -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = NSTimeZone.default
        return try XCTUnwrap(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min)))
    }

    /// "7:30" for each date.
    private func times(_ dates: [Date]) -> [String] {
        dates.map { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            return "\(c.hour ?? -1):" + String(format: "%02d", c.minute ?? -1)
        }
    }

    // MARK: The goal date

    func testTheGoalDateIsNotADayOffAfterTheClocksChange() throws {
        try go(to: "America/New_York")
        // 10 lb at half a pound a day: 20 days. The clocks go back on November 1, 2026.
        let autumn = try on(2026, 10, 25, 7)
        XCTAssertEqual(goalDate(160, trend: (slope: -0.5, current: 170), from: autumn, now: autumn), try on(2026, 11, 14))
        // And forward on March 14, 2027.
        let spring = try on(2027, 3, 10, 22)
        XCTAssertEqual(goalDate(160, trend: (slope: -0.5, current: 170), from: spring, now: spring), try on(2027, 3, 30))
    }

    // MARK: Water reminders

    func testWaterRemindersAreOnTimeWhenTheClocksChange() throws {
        try go(to: "America/New_York")
        let expected = ["10:00", "12:00", "14:00", "16:00", "18:00", "20:00", "22:00"]
        for (what, now) in [("the day before the clocks go forward", try on(2027, 3, 13, 7)),
                            ("the night they go forward", try on(2027, 3, 14, 0, 30)),
                            ("the night they go back", try on(2027, 11, 7, 1, 30))] {
            let slots = WaterReminders.slots(start: 8 * 60, end: 22 * 60, interval: 120, now: now)
            XCTAssertEqual(times(slots.map(\.date)), expected + expected + expected, what)
            XCTAssertEqual(slots.filter(\.today).count, 7, what)
        }
        // Where the clocks change at midnight, that day has no midnight at all.
        try go(to: "Africa/Cairo")
        let slots = WaterReminders.slots(start: 8 * 60, end: 22 * 60, interval: 120, now: try on(2027, 4, 29, 23))
        XCTAssertEqual(times(slots.map(\.date)), expected + expected)
    }

    func testWaterRemindersThatGoPastMidnight() throws {
        try go(to: "Europe/Berlin")
        // "Until 12 AM" used to mean the midnight before: no reminders at all.
        let evening = WaterReminders.slots(start: 8 * 60, end: 0, interval: 120, now: try on(2026, 12, 25, 19))
        XCTAssertEqual(times(evening.filter(\.today).map(\.date)), ["20:00", "22:00", "0:00"])
        XCTAssertEqual(evening.first { $0.today }?.share ?? 0, 0.75, accuracy: 0.001)
        // A night shift, at 1 AM: the rest of last night's, then tonight's, tomorrow's and the day after's.
        let night = WaterReminders.slots(start: 20 * 60, end: 4 * 60, interval: 120, now: try on(2026, 12, 25, 1))
        XCTAssertEqual(times(night.map(\.date)), ["2:00", "4:00"] + ["22:00", "0:00", "2:00", "4:00"] + ["22:00", "0:00", "2:00", "4:00"]
                       + ["22:00", "0:00", "2:00", "4:00"])
        XCTAssertEqual(night.prefix(2).map(\.today), [false, false], "They were for yesterday's goal")
        XCTAssertEqual(night.map(\.date), night.map(\.date).sorted())
    }

    // MARK: The weekly recap

    /// Whatever day weeks start on, Sunday evening's recap is about a whole week, also when the app is opened that Sunday.
    func testTheRecapIsAboutTheWeekThatEnds() throws {
        try go(to: "America/New_York")
        // November 8, 2026 is a Sunday.
        for (first, start, next) in [(1, try on(2026, 11, 1), try on(2026, 11, 8)), (2, try on(2026, 11, 2), try on(2026, 11, 9)),
                                     (7, try on(2026, 10, 31), try on(2026, 11, 7))] {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = NSTimeZone.default
            cal.firstWeekday = first
            for now in [try on(2026, 11, 6, 9), try on(2026, 11, 8, 12), try on(2026, 11, 8, 18, 59)] {
                XCTAssertEqual(WeeklyRecap.week(for: now, calendar: cal)?.start, start, "Weeks starting on day \(first), at \(now)")
            }
            XCTAssertEqual(WeeklyRecap.week(for: try on(2026, 11, 8, 20), calendar: cal)?.start, next, "That one has been sent")
        }
    }

    // MARK: Birth years

    func testAgesAreInTheUsualCalendar() {
        let p = Person(name: "Me")
        p.birthYear = Calendar(identifier: .gregorian).component(.year, from: .now) - 30
        XCTAssertEqual(p.age, 30)
        p.birthYear = 2569   // saved by a phone with the Thai calendar
        XCTAssertNil(p.age)
    }
}
