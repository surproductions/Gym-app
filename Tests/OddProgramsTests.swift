import SwiftData
import SwiftUI
import XCTest
@testable import GymLog

/// Programs nobody planned for (a day with nothing on it, a single day, thirty exercises, names that are empty or never
/// end) on every screen, and what changes in the middle of a workout: an edit of the program, another plan, the clock
/// going past midnight, a backup that has a workout going too.
@MainActor
final class OddProgramsTests: ChangedAppTestCase {

    override func setUp() async throws {
        try await super.setUp()
        let d = UserDefaults.standard
        d.set(true, forKey: Onboarding.doneKey)
        for k in [TrainingSettings.shortOnTimeKey, TrainingSettings.travelKey, "selectedDayID"] { d.removeObject(forKey: k) }
        ProgramStore.shared.days = ProgramStore.defaultDays
    }

    private func day(_ id: String, _ title: String, _ exercises: [Exercise]) -> WorkoutDay {
        WorkoutDay(id: id, short: String(title.prefix(8)), title: title, exercises: exercises)
    }

    private func exercise(_ id: String, _ name: String = "Press", sets: Int = 3, reps: String = "8") -> Exercise {
        Exercise(id: id, name: name, sets: sets, reps: reps, weighted: true, rest: 90, step: 5)
    }

    private func start(_ day: WorkoutDay, minutesAgo: Double = 20) -> Session {
        let s = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count,
                        startedAt: .now.addingTimeInterval(-minutesAgo * 60))
        container.mainContext.insert(s)
        return s
    }

    private static let names = [
        "", " ", "🏋️‍♀️🔥", "تمرين الضغط على المقعد", "ベンチプレス", "Line\nbreak", String(repeating: "W", count: 300),
        String(repeating: "Supercalifragilistic ", count: 12),
    ]

    private static let reps = [
        "", "max", "999999999999 s", "AMRAP", "5/3/1", "10–", "–8", "0", "0 s", "1", "30–60 s / side", "٨–١٢",
        String(repeating: "8, ", count: 60),
    ]

    private var oddPrograms: [(String, [WorkoutDay])] {
        let usual = ProgramStore.defaultDays
        return [
            ("one empty day", [day("o1", "Day 1", [])]),
            ("only one day", [usual[0]]),
            ("an empty day among others", [day("o2", "Day 1", []), usual[1], usual[2]]),
            ("seven days", (0..<7).map { day("o3\($0)", "Day \($0 + 1)", usual[$0 % usual.count].exercises) }),
            ("thirty exercises", [day("o4", "Everything", (0..<30).map { exercise("o4-\($0)", "Exercise \($0 + 1)", sets: 1 + $0 % 10) })]),
            ("odd names", [day("o5", Self.names[7], Self.names.enumerated().map { exercise("o5-\($0.offset)", $0.element) }),
                           day("o5b", "", [exercise("o5-b")]), day("o5c", "🏋️‍♀️", [exercise("o5-c")])]),
            ("odd reps", [day("o6", "Reps", Self.reps.enumerated().map { exercise("o6-\($0.offset)", "Reps \($0.offset)", reps: $0.element) })]),
        ]
    }

    func testOddProgramsOnEveryScreen() {
        let ctx = container.mainContext
        for (what, days) in oddPrograms {
            autoreleasepool {
                ProgramStore.shared.days = days
                open(ContentView())
                spin("\(what): the app", 1)
                closeAll()
                let s = start(days[0])
                openAllTabs(top: .workout)
                spin("\(what): a workout", 1)
                for ex in days[0].exercises {
                    ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: 1, weight: 100, reps: 8))
                }
                s.completedIDs = days[0].exercises.map(\.id)
                spin("\(what): all of it done", 0.7)
                s.matchExercises()
                XCTAssertEqual(s.totalCount, days[0].exercises.count, what)
                s.endedAt = .now
                spin("\(what): finished", 0.7)
                closeAll()
                show("\(what): the day in the calendar", DayDetailSheet(date: .now, person: person), asSheet: true, seconds: 0.7)
                show("\(what): its editor", NavigationStack { DayEditorView(day: .constant(days[0])) }, seconds: 0.7)
                show("\(what): Edit program", NavigationStack { ProgramEditorView() }, seconds: 0.7)
                show("\(what): Training", NavigationStack { TrainingSettingsView() }, seconds: 0.7)
                for ex in days[0].exercises where ex.reps != "8" || ex.name.count > 100 || ex.name.isEmpty {
                    show("\(what): \(ex.id) full screen", FocusScreen(ex), seconds: 0.4)
                }
                ctx.delete(s)
            }
        }
    }

    /// The full-screen exercise, the way the Workout tab opens it.
    private struct FocusScreen: View {
        let ex: Exercise
        init(_ ex: Exercise) { self.ex = ex }

        var body: some View {
            ExerciseFocusView(exercise: ex, tint: .blue, current: 100, todaySets: [], bestBefore: 800, position: 1, total: 5,
                              isDone: false, nextName: "Overhead press", onSetWeight: { _ in }, onLogSet: { _, _ in },
                              onDeleteSet: { _ in }, onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {})
        }
    }

    func testPeopleWithOddNames() {
        XCTAssertEqual(Person(name: " Sam ").whose("workout"), "Sam's workout")
        for none in ["", "  ", "Me"] { XCTAssertEqual(Person(name: none).whose("daily targets"), "My daily targets") }
        for name in Self.names {
            person.name = name
            openAllTabs(top: .home)
            spin("named \(name.prefix(20))", 0.6)
            closeAll()
            show("Profile of \(name.prefix(20))", SettingsView(inSheet: true), asSheet: true, seconds: 0.6)
        }
    }

    // MARK: In the middle of a workout

    /// The workout's number of exercises follows the program, so it's all done when everything on the list is.
    func testEditingTheProgramDuringAWorkout() {
        let ids = Program.days[0].exercises.map(\.id), s = start(Program.days[0])
        XCTAssertEqual(ids.count, 5)
        open(ContentView())
        spin("the app with a workout going", 1.5)
        s.completedIDs = Array(ids.prefix(3))
        ProgramStore.shared.days[0].exercises.removeLast()
        spin("one taken off", 0.7)
        XCTAssertEqual(s.totalCount, 4)
        XCTAssertFalse(s.isComplete)

        ProgramStore.shared.days[0].exercises.removeFirst()
        spin("one that's done taken off", 0.7)
        XCTAssertEqual(s.totalCount, 4, "It was done, so it counts")
        s.completedIDs.append(ids[3])
        XCTAssertTrue(s.isComplete, "Everything on the list is ticked off")

        ProgramStore.shared.days[0].exercises.append(exercise("odd-new"))
        spin("one added", 0.7)
        XCTAssertEqual(s.totalCount, 5)
        XCTAssertFalse(s.isComplete)

        ProgramStore.shared.days.removeFirst()
        spin("the whole day taken off", 0.7)
        XCTAssertEqual(Program.day(of: s).exercises.last?.id, "odd-new", "The workout that's going lost its exercises")
        XCTAssertEqual(s.totalCount, 5)

        ProgramStore.shared.resetToDefault()
        spin("back to the original program", 0.7)
        XCTAssertEqual(s.totalCount, 5)

        // One left open from an earlier day keeps its numbers.
        s.completedIDs = [ids[0]]
        s.startedAt = .now.addingTimeInterval(-3 * 86_400)
        ProgramStore.shared.days[0].exercises.removeLast()
        spin("an old workout", 0.7)
        XCTAssertEqual(s.totalCount, 5)
    }

    func testShortOnTimeDuringAWorkout() {
        let d = Program.days[0], s = start(d)
        open(ContentView())
        spin("the app with a workout going", 1.5)
        ShortOnTime.setToday(30)
        spin("short on time", 0.7)
        let listed = TodayPlan(day: d, session: s, person: person.id).slots.count
        XCTAssertLessThan(listed, d.exercises.count)
        XCTAssertEqual(s.totalCount, listed)
        ShortOnTime.setToday(nil)
        spin("time enough", 0.7)
        XCTAssertEqual(s.totalCount, d.exercises.count)
    }

    func testShortOnTimeLastsPastMidnight() throws {
        let began = try XCTUnwrap(Calendar.current.date(bySettingHour: 23, minute: 30, second: 0, of: .now))
        let later = began.addingTimeInterval(50 * 60)
        UserDefaults.standard.set("\(TrainingSettings.dayKey(began))|30", forKey: TrainingSettings.shortOnTimeKey)
        let s = Session(personID: UUID(), dayID: "d1", totalCount: 3, startedAt: began)
        XCTAssertEqual(ShortOnTime.minutes(during: s, now: began), 30)
        XCTAssertEqual(ShortOnTime.minutes(during: s, now: later), 30, "The exercises left out came back")
        XCTAssertNil(ShortOnTime.minutes(now: later), "It's for one day")
        XCTAssertNil(ShortOnTime.minutes(during: s, now: later.addingTimeInterval(8 * 3600)), "Left open overnight")
        s.endedAt = later
        XCTAssertNil(ShortOnTime.minutes(during: s, now: later))
    }

    func testSwapping() throws {
        let store = ProgramStore.shared
        // From now on: in the program, and what was ticked off stays ticked off.
        let s = start(Program.days[0]), slot = Program.days[0].exercises[1]
        s.completedIDs = [slot.id]
        let choice = store.exerciseNamed("Landmine press", like: slot)
        s.swap(slot, for: choice, fromNowOn: true)
        XCTAssertEqual(Program.days[0].exercises[1].id, choice.id)
        XCTAssertEqual(s.completedIDs, [choice.id])
        XCTAssertTrue(s.swaps.isEmpty)

        // For today: the program stays as it is. And back again.
        let third = Program.days[0].exercises[2], other = store.exerciseNamed("Low-to-high cable fly", like: third)
        s.swap(third, for: other, fromNowOn: false)
        XCTAssertEqual(s.swaps, [third.id: other.id])
        XCTAssertEqual(Program.days[0].exercises[2].id, third.id)
        s.swap(third, for: third, fromNowOn: false)
        XCTAssertTrue(s.swaps.isEmpty)

        // Another plan was picked since the workout started: the day isn't there to change, so the workout itself does.
        store.days = [day("o7", "Another plan", [exercise("o7-a")])]
        s.swap(third, for: other, fromNowOn: true)
        XCTAssertEqual(TodayPlan(day: Program.day(of: s), session: s, person: person.id).exercise(for: third).id, other.id,
                       "Nothing happened")
    }

    /// Two workouts at once would be one too many for every screen.
    func testABackupThatHasAWorkoutGoing() throws {
        let began = Calendar.current.startOfDay(for: .now.addingTimeInterval(-200 * 86_400)).addingTimeInterval(12 * 3600)
        let tester = BackupFile.PersonRec(id: person.id, name: "Tester", goalWeight: 160, createdAt: person.createdAt)
        func going(_ after: Double) -> BackupFile.SessionRec {
            .init(id: UUID(), personID: person.id, dayID: "d3", startedAt: began.addingTimeInterval(after), endedAt: nil,
                  completedIDs: ["squat"], totalCount: 5)
        }
        let old = going(0), older = going(-86_400)
        var file = BackupFile(people: [tester], sessions: [older, old], weights: [], bodyWeights: [], settings: nil)
        file.sets = [.init(id: UUID(), personID: person.id, exerciseID: "squat", date: began.addingTimeInterval(600), setIndex: 1,
                           weight: 200, reps: 5)]

        func workouts(_ ctx: ModelContext) throws -> [Session] { try ctx.fetch(FetchDescriptor<Session>()) }
        let fresh = try emptyStore()
        try Backup.restore(file, into: fresh)
        XCTAssertEqual(try workouts(fresh).filter { !$0.isFinished }.map(\.id), [old.id], "The newest one goes on")

        let here = start(Program.days[0])
        try Backup.restore(file, into: container.mainContext)
        let all = try workouts(container.mainContext)
        XCTAssertEqual(all.filter { !$0.isFinished }.map(\.id), [here.id], "Two workouts at once")
        let saved = try XCTUnwrap(all.first { $0.id == old.id }?.endedAt)
        XCTAssertEqual(saved.timeIntervalSince(began), 720, accuracy: 1, "It ended after its last set")
        XCTAssertNotNil(all.first { $0.id == older.id }?.endedAt)
    }
}
