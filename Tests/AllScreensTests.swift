import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// Opens every tab and screen with about eight weeks of realistic data, and runs a whole workout (start, log every
/// set, finish) while all the tabs are on screen. Any screen that stalls the main thread fails, and a real hang is
/// stopped by the test time limit in CI.
@MainActor
final class AllScreensTests: XCTestCase {

    private var container: ModelContainer!
    private var person: Person!
    private var windows: [UIWindow] = []

    override func setUp() async throws {
        container = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                       FoodEntry.self, WaterEntry.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        person = Seed.fill(container.mainContext)
        UserDefaults.standard.set(person.id.uuidString, forKey: "activePersonID")
        MainThreadWatchdog.start()
        // Like the app at launch: the graphics driver loads in the background, before a screen needs it. The first
        // test to draw something would otherwise load it on the main thread.
        FigureArtist.warmUp()
    }

    override func tearDown() async throws {
        // Take the screens down completely. A hidden window keeps its views alive, and they'd keep reacting to
        // settings (like the active person) after this test's data is gone, crashing a later test.
        windows.forEach {
            $0.isHidden = true
            $0.rootViewController?.dismiss(animated: false)
            $0.rootViewController = nil
        }
        windows = []
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    // MARK: Helpers

    /// Runs the app for `seconds` and returns how much longer than asked that took, split into the part where the
    /// whole test process was paused (the CI machine freezing the simulator) or iOS waited for the machine's disk to
    /// bring one of its own files, which say nothing about the app, and the rest (the app's main thread busy: a real
    /// stall).
    private struct Measured {
        let extra: TimeInterval
        let paused: TimeInterval
        let disk: TimeInterval
        let start: Date
        let end: Date

        var stall: TimeInterval { extra - paused - disk }
    }

    private func runMeasured(_ seconds: TimeInterval) -> Measured {
        let meter = PauseMeter()
        meter.start()
        let start = Date()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        let paused = meter.stop()
        let end = Date()
        let disk = MainThreadWatchdog.waitForDisk(MainThreadWatchdog.samples(from: start, to: end))
        return Measured(extra: end.timeIntervalSince(start) - seconds, paused: paused, disk: disk, start: start, end: end)
    }

    private func report(_ prefix: String, _ name: String, _ m: Measured) {
        var note = ""
        if m.paused > 0.3 { note += " (\(String(format: "%.2f", m.paused)) s of it the whole machine was paused)" }
        if m.disk > 0.3 { note += " (\(String(format: "%.2f", m.disk)) s of it iOS waited for the disk)" }
        print("\(prefix) \(name): \(String(format: "%.2f", m.extra)) s over\(note)")
        if m.extra - m.paused > 1 { printStacks(name, m) }
        XCTAssertLessThan(m.stall, 3, "\(name) stalled the app")
    }

    /// Where the main thread was while it was stuck: the first, middle and last of the watchdog's samples.
    private func printStacks(_ name: String, _ m: Measured) {
        let samples = MainThreadWatchdog.samples(from: m.start, to: m.end)
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        clock.timeZone = TimeZone(identifier: "UTC")
        var out = ["STALL \(name): \(samples.count) samples of the main thread while it didn't respond (held by the disk in "
                   + "\(samples.filter(\.held).count)), between \(clock.string(from: m.start)) and \(clock.string(from: m.end)) UTC"]
        if let first = samples.first {
            let picks = samples.count < 3 ? samples : [first, samples[samples.count / 2], samples[samples.count - 1]]
            for s in picks {
                out.append("STALL \(name) at +\(String(format: "%.1f", s.at.timeIntervalSince(m.start))) s\(s.held ? ", held by the disk" : ""):")
                out += MainThreadWatchdog.lines(s).map { "STALL   \($0)" }
            }
        }
        // In one go: line by line, each waits its turn in CI's log and the report itself takes a minute.
        print(out.joined(separator: "\n"))
    }

    /// Shows a view in its own window and runs the app for a moment. Returns how much longer than asked it took
    /// (a stall makes this large).
    @discardableResult
    private func show<V: View>(_ name: String, _ view: V, asSheet: Bool = false, seconds: TimeInterval = 1.5) -> TimeInterval {
        let root: AnyView = asSheet ? AnyView(SheetHost(content: AnyView(view))) : AnyView(view)
        let host = UIHostingController(rootView: root.modelContainer(container))
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        windows.append(window)
        let m = runMeasured(seconds)
        let extra = m.extra
        report("SCREEN", name, m)
        // Take this screen down before the next one, so its animations stop and can't slow the next measurement.
        window.isHidden = true
        window.rootViewController?.dismiss(animated: false)
        window.rootViewController = nil
        return extra
    }

    private func spin(_ label: String, _ seconds: TimeInterval = 1) {
        report("STEP", label, runMeasured(seconds))
    }

    // MARK: Tabs

    func testTabsOpen() {
        var tab = AppTab.home
        let binding = Binding(get: { tab }, set: { tab = $0 })
        show("Home", HomeView(tab: binding))
        show("Workout", WorkoutView())
        show("Progress", LiftsView())
        show("Food", FoodView())
        show("Calendar", CalendarView())
        show("Profile", SettingsView(inSheet: true), asSheet: true)
    }

    func testWholeAppOpens() {
        show("App", ContentView(), seconds: 3)
    }

    // MARK: Sheets and pushed screens

    func testWorkoutScreensOpen() {
        let ex = Program.days[0].exercises[0]
        let plank = Program.allExercises.first { $0.isTimed } ?? ex
        show("Workout options", WorkoutOptionsSheet(), asSheet: true)
        show("Coach", CoachView(), asSheet: true)
        show("Calisthenics", NavigationStack { CalisthenicsView() })
        show("Edit program", NavigationStack { ProgramEditorView() })
        show("Form tips", FormTipsSheet(exercise: ex), asSheet: true)
        show("Swap", SwapSheet(slot: ex, current: ex, onPick: { _, _ in }), asSheet: true)
        UserDefaults.standard.set(Date.now.addingTimeInterval(60).timeIntervalSince1970, forKey: "restEnd")
        show("Rest timer", RestTimerSheet(tint: .blue, onAdd: {}, onSkip: {}), asSheet: true)
        UserDefaults.standard.set(0.0, forKey: "restEnd")
        show("Full screen exercise", focus(ex), asSheet: false)
        show("Full screen plank", focus(plank), asSheet: false)
        show("All done", AllDoneSheet(title: "Push", started: .now.addingTimeInterval(-2400), sets: 15, exercises: 5,
                                      tint: .blue, onComplete: {}), asSheet: true)
    }

    func testFinishScreensOpen() {
        let summary = WorkoutSummary(title: "Push + Core", date: .now.addingTimeInterval(-3000), duration: 3000,
                                     volume: 12_400, exercises: 5, sets: 16,
                                     records: [WorkoutRecord(name: "Bench press", detail: "185 lb × 5")],
                                     personID: person.id, previousVolume: 11_000)
        show("Workout complete", WorkoutCompleteSheet(summary: summary), asSheet: true, seconds: 5)
        let noWeight = WorkoutSummary(title: "Legs", date: .now, duration: 1800, volume: 0, exercises: 0, sets: 0,
                                      records: [], personID: nil, previousVolume: nil)
        show("Workout complete (empty)", WorkoutCompleteSheet(summary: noWeight), asSheet: true, seconds: 3)
        show("Body weight", BodyWeightLogSheet(person: person), asSheet: true)
    }

    func testOtherScreensOpen() {
        let ex = Program.days[0].exercises[0]
        show("Plans", PlanPickerSheet(context: PlanContext(goalWeight: 160, bodyWeight: 170, workoutsLast4Weeks: 12,
                                                           avgMinutes: 50, trainingDaysSet: 5, missedLast4Weeks: 3)),
             asSheet: true)
        show("Customize tabs", NavigationStack { TabSectionsView() })
        show("Calorie balance", ScrollView { CalorieBalanceLoader(person: person).padding() })
        show("Lift detail", NavigationStack { LiftDetailView(exercise: ex, color: .blue, points: []) })
        show("Day detail", DayDetailSheet(date: .now.addingTimeInterval(-86_400), person: person), asSheet: true)
        show("Log a meal", MealLogSheet(person: person), asSheet: true)
        let plate = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { c in
            UIColor.orange.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        }
        show("Log a meal with photos", MealLogSheet(person: person, photos: (0..<3).map { _ in MealPhoto(image: plate) }), asSheet: true)
        show("Food settings", FoodSettingsSheet(person: person, suggestedWaterOz: 100, suggestedCalories: 2500,
                                                suggestedProtein: 150), asSheet: true)
        show("Saved meals", NavigationStack { SavedMealsView(person: person) })
        show("Walk or run", LogCardioSheet(bodyWeight: 170), asSheet: true)
        show("Settings", NavigationStack { AppSettingsView() })
        show("Training settings", NavigationStack { TrainingSettingsView() })
        show("Friends page", NavigationStack { FriendsPage(person: person) })
        if let data = try? Backup.data(context: container.mainContext) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("GymLog-Backup.json")
            try? data.write(to: url)
            show("Backup opened from Files", BackupImportSheet(url: url), asSheet: true, seconds: 2.5)
        }
        show("Themes", NavigationStack { ThemePickerView() })
        show("App icons", NavigationStack { AppIconPickerView() })
    }

    func testSetupScreensOpen() {
        for step in OnboardingView.Step.allCases {
            show("Setup \(step)", OnboardingView(start: step, onFinish: {}), seconds: 1.5)
        }
        UserDefaults.standard.removeObject(forKey: Onboarding.inProgressKey)
    }

    // MARK: A whole workout, with every tab on screen

    func testWorkoutFromStartToFinish() {
        var tab = AppTab.home
        let binding = Binding(get: { tab }, set: { tab = $0 })
        let all = ZStack {
            HomeView(tab: binding)
            WorkoutView()
            LiftsView()
            FoodView()
            CalendarView()
        }
        let host = UIHostingController(rootView: all.modelContainer(container))
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        windows.append(window)
        spin("all tabs open", 2)

        let ctx = container.mainContext
        let day = Program.days[0]
        let session = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count)
        ctx.insert(session)
        spin("workout started")

        for ex in day.exercises {
            for i in 1...ex.sets {
                ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: i, weight: 100, reps: 8))
            }
            session.completedIDs = session.completedIDs + [ex.id]
            spin("logged \(ex.name)", 0.5)
        }
        spin("all exercises done")

        session.endedAt = .now
        spin("workout finished", 2)

        BodyWeightLog.save(168.4, person: person, entries: [], context: ctx)
        spin("weighed in", 1)
    }

    /// Runs the real Finish workout (or Complete workout) code with every tab on screen, like tapping the button.
    private func finishForReal(_ how: String) {
        var tab = AppTab.workout
        let binding = Binding(get: { tab }, set: { tab = $0 })
        let day = Program.days[0]
        UserDefaults.standard.set(day.id, forKey: "selectedDayID")
        let ctx = container.mainContext
        let session = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count,
                              startedAt: .now.addingTimeInterval(-50 * 60))
        ctx.insert(session)
        for ex in day.exercises {
            for i in 1...ex.sets {
                ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: i, weight: 135, reps: 8))
            }
        }
        session.completedIDs = day.exercises.map(\.id)

        let all = ZStack {
            HomeView(tab: binding)
            LiftsView()
            FoodView()
            CalendarView()
            WorkoutView()
        }
        let host = UIHostingController(rootView: all.modelContainer(container))
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        windows.append(window)
        spin("\(how): workout on screen", 3)

        NotificationCenter.default.post(name: .testFinishWorkout, object: how)
        spin("\(how): tapped", 2)
        spin("\(how): Workout Complete showing", 5)
        XCTAssertNotNil(session.endedAt, "\(how) didn't end the workout")
        XCTAssertNotNil(host.presentedViewController, "\(how) didn't show the Workout Complete screen")
    }

    func testFinishWorkoutButton() { finishForReal("finish") }

    func testCompleteWorkoutButton() { finishForReal("complete") }

    private func focus(_ ex: Exercise) -> some View {
        ExerciseFocusView(exercise: ex, tint: .blue, current: 100, todaySets: [], bestBefore: 800, position: 1, total: 5,
                          isDone: false, nextName: "Overhead press", onSetWeight: { _ in }, onLogSet: { _, _ in },
                          onDeleteSet: { _ in }, onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {})
    }
}

/// About eight weeks of training, food, water and weigh-ins for one person.
enum Seed {
    static func fill(_ ctx: ModelContext) -> Person {
        let p = Person(name: "Tester", goalWeight: 160)
        p.createdAt = .now.addingTimeInterval(-70 * 86_400)
        ctx.insert(p)
        let cal = Calendar.current
        let days = Program.days
        var dayIndex = 0
        for back in stride(from: 56, through: 1, by: -1) {
            guard let date = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: .now))?.addingTimeInterval(17 * 3600)
            else { continue }
            let weekday = cal.component(.weekday, from: date)
            if (2...6).contains(weekday) && back % 9 != 0 {
                let d = days[dayIndex % days.count]
                dayIndex += 1
                let s = Session(personID: p.id, dayID: d.id, totalCount: d.exercises.count, startedAt: date)
                s.endedAt = date.addingTimeInterval(55 * 60)
                s.completedIDs = d.exercises.map(\.id)
                ctx.insert(s)
                for ex in d.exercises {
                    let w = Double(60 + (56 - back))
                    ctx.insert(WeightEntry(personID: p.id, exerciseID: ex.id, weight: w, date: date))
                    for i in 1...ex.sets {
                        ctx.insert(SetEntry(personID: p.id, exerciseID: ex.id, setIndex: i, weight: w, reps: 8,
                                            date: date.addingTimeInterval(Double(i) * 120)))
                    }
                }
            }
            ctx.insert(FoodEntry(personID: p.id, name: "Chicken and rice", calories: 2300, protein: 140, carbs: 250, fat: 70,
                                 date: date))
            ctx.insert(WaterEntry(personID: p.id, ounces: 96, date: date))
            if back % 3 == 0 {
                ctx.insert(BodyWeight(personID: p.id, weight: 175 - Double(56 - back) * 0.1, date: date))
            }
        }
        return p
    }
}

/// Adds up how long the whole test process was frozen. A background thread sleeps in 50 ms steps; it only
/// oversleeps by a lot when everything was paused (the CI machine stopping the simulator), not when the app's main
/// thread is busy, since it runs on another core. Two CI runs failed a stall check on screens that take a few
/// hundredths of a second everywhere else; this tells those pauses apart from the app hanging.
private final class PauseMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var paused: TimeInterval = 0
    private var running = true

    func start() {
        Thread.detachNewThread { [self] in
            var last = Date()
            while true {
                lock.lock(); let go = running; lock.unlock()
                if !go { return }
                Thread.sleep(forTimeInterval: 0.05)
                let now = Date()
                let over = now.timeIntervalSince(last) - 0.05
                if over > 0.25 { lock.lock(); paused += over; lock.unlock() }
                last = now
            }
        }
    }

    func stop() -> TimeInterval {
        lock.lock(); defer { lock.unlock() }
        running = false
        return paused
    }
}

/// Presents its content as a sheet as soon as it appears, the way the app does.
private struct SheetHost: View {
    let content: AnyView
    @State private var shown = false

    var body: some View {
        Color.clear
            .sheet(isPresented: $shown) { content }
            .onAppear { shown = true }
    }
}
