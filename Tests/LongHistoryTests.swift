import SwiftData
import SwiftUI
import XCTest
@testable import GymLog

/// Three years of training five days a week, with every meal and glass of water logged: the app must be as quick as it was
/// in the first week.
@MainActor
final class LongHistoryTests: ScreenTestCase {
    override func fill(_ ctx: ModelContext) -> Person {
        UserDefaults.standard.set(true, forKey: Onboarding.doneKey)
        return Seed.fill(ctx, weeks: 156, mealsPerDay: 3, drinksPerDay: 6)
    }

    func testScreensWithThreeYears() {
        var tab = AppTab.home
        let binding = Binding(get: { tab }, set: { tab = $0 })
        show("3 years: Home", HomeView(tab: binding))
        show("3 years: Workout", WorkoutView())
        show("3 years: Progress", LiftsView())
        show("3 years: Food", FoodView())
        show("3 years: Calendar", CalendarView())
        show("3 years: App", ContentView(), seconds: 3)
        show("3 years: Lift detail", NavigationStack { LiftDetailView(exercise: Program.days[0].exercises[0], color: .blue, points: []) })
        show("3 years: Day detail", DayDetailSheet(date: .now.addingTimeInterval(-86_400), person: person), asSheet: true)
        show("3 years: Calorie balance", ScrollView { CalorieBalanceLoader(person: person).padding() })
        show("3 years: Coach", CoachView(), asSheet: true)
        show("3 years: Profile", SettingsView(inSheet: true), asSheet: true)
    }

    /// A workout in the whole app, with auto-backup on: what each tap costs.
    func testLoggingWithThreeYears() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try AutoBackup.setFolder(folder)
        defer {
            AutoBackup.clearFolder()
            try? FileManager.default.removeItem(at: folder)
        }
        open(ContentView())
        spin("3 years: app open, first backup", 5)
        let ctx = container.mainContext, day = Program.days[0], ex = day.exercises[0]
        let session = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count)
        ctx.insert(session)
        spin("3 years: workout started", 1.5)
        for i in 1...3 {
            ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: i, weight: 100, reps: 8))
            spin("3 years: set \(i) logged", 1)
        }
        spin("3 years: backed up after the sets", 4)
        ctx.insert(WaterEntry(personID: person.id, ounces: 8))
        spin("3 years: water added", 1.5)
        session.completedIDs = day.exercises.map(\.id)
        session.endedAt = .now
        spin("3 years: workout finished", 2)
        spin("3 years: backed up", 4)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(Backup.fileName).path), "No backup was made")
    }

    func testBackingUpAndRestoringThreeYears() throws {
        func timed<T>(_ what: String, _ work: () throws -> T) rethrows -> T {
            let start = Date()
            defer { print("STEP 3 years: \(what) took \(String(format: "%.2f", Date().timeIntervalSince(start))) s") }
            return try work()
        }
        let ctx = container.mainContext
        let data = try timed("making a backup") { try Backup.data(context: ctx) }
        print("STEP 3 years: the backup is \(data.count / 1024) KB")
        let file = try timed("reading it") { try Backup.read(data) }
        let other = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                       FoodEntry.self, WaterEntry.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        _ = try timed("restoring it") { try Backup.restore(file, into: other.mainContext) }
        XCTAssertEqual(try other.mainContext.fetchCount(FetchDescriptor<SetEntry>()), try ctx.fetchCount(FetchDescriptor<SetEntry>()))
        _ = try timed("the spreadsheet") { try Backup.csv(context: ctx) }
        let all = (try ctx.fetch(FetchDescriptor<Session>()), try ctx.fetch(FetchDescriptor<SetEntry>()), try ctx.fetch(FetchDescriptor<WeightEntry>()),
                   try ctx.fetch(FetchDescriptor<BodyWeight>()), try ctx.fetch(FetchDescriptor<FoodEntry>()), try ctx.fetch(FetchDescriptor<WaterEntry>()))
        print("STEP 3 years: \(all.0.count) workouts, \(all.1.count) sets, \(all.2.count) weights, \(all.4.count) meals, \(all.5.count) drinks")
        _ = timed("what friends see") {
            FriendSnapshot.build(person: person, sessions: all.0, sets: all.1, weights: all.2, bodies: all.3, foods: all.4, water: all.5)
        }
    }
}
