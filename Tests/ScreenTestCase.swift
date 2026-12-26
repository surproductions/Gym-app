import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// Shows the app's screens in a real window and measures how long the main thread takes over them. The tests that need
/// screens on, with their own data in the app, build on this.
@MainActor
class ScreenTestCase: XCTestCase {

    private(set) var container: ModelContainer!
    private(set) var person: Person!
    private var windows: [UIWindow] = []

    /// How many times longer things may take: in the "sanitize" check (Tools/probe/sanitize.sh) everything is slow.
    static let patience = ProcessInfo.processInfo.environment["PATIENCE"].flatMap(Double.init) ?? 1

    /// Puts this test's data in the app: eight weeks of training, unless a test class has its own.
    func fill(_ ctx: ModelContext) -> Person { Seed.fill(ctx) }

    override func setUp() async throws {
        container = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                       FoodEntry.self, WaterEntry.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        person = fill(container.mainContext)
        // On disk already, as it is on an iPhone: the first save of thousands of entries redraws every screen that's open.
        try container.mainContext.save()
        UserDefaults.standard.set(person.id.uuidString, forKey: "activePersonID")
        if Self.patience == 1 { MainThreadWatchdog.start() }
        // Like the app at launch: the graphics driver loads in the background, before a screen needs it. The first
        // test to draw something would otherwise load it on the main thread.
        FigureArtist.warmUp()
        loadIOS()
    }

    private static var loadedIOS = false

    /// The first screens of a run make iOS load its own files and fonts. On a simulator that has just started, that once
    /// took 18 seconds instead of none, and it counted as the first test's. The limits are for the app, so all the tabs
    /// open once before anything is measured.
    private func loadIOS() {
        guard !Self.loadedIOS else { return }
        Self.loadedIOS = true
        openAllTabs()
        print("PROBE first screens of the run: \(String(format: "%.2f", runMeasured(2).extra)) s over, not counted")
        closeAll()
    }

    override func tearDown() async throws { closeAll() }

    /// Takes the screens down completely. A hidden window keeps its views alive, and they'd keep reacting to settings
    /// (like the active person) after this test's data is gone, crashing a later test.
    func closeAll() {
        // In a pool of its own, like `open`: otherwise they live on until the test ends, and every later step also pays for
        // redrawing them.
        autoreleasepool {
            windows.forEach {
                $0.isHidden = true
                $0.rootViewController?.dismiss(animated: false)
                $0.rootViewController = nil
            }
            windows = []
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        hosts.removeAll { $0.value == nil }
        if !hosts.isEmpty { print("PROBE \(hosts.count) closed screens are still there") }
    }

    private struct Weak { weak var value: UIViewController? }
    private var hosts: [Weak] = []

    // MARK: Helpers

    /// Runs the app for `seconds` and returns how much longer than asked that took, split into the part where the
    /// whole test process was paused (the CI machine freezing the simulator) or iOS waited for the machine's disk to
    /// bring one of its own files, which say nothing about the app, and the rest (the app's main thread busy: a real
    /// stall).
    struct Measured {
        let extra: TimeInterval
        let paused: TimeInterval
        let disk: TimeInterval
        let start: Date
        let end: Date

        var stall: TimeInterval { extra - paused - disk }
    }

    func runMeasured(_ seconds: TimeInterval) -> Measured {
        let meter = PauseMeter()
        meter.start()
        let start = Date()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        let paused = meter.stop()
        let end = Date()
        let disk = MainThreadWatchdog.waitForDisk(MainThreadWatchdog.samples(from: start, to: end))
        return Measured(extra: end.timeIntervalSince(start) - seconds, paused: paused, disk: disk, start: start, end: end)
    }

    func report(_ prefix: String, _ name: String, _ m: Measured) {
        var note = ""
        if m.paused > 0.3 { note += " (\(String(format: "%.2f", m.paused)) s of it the whole machine was paused)" }
        if m.disk > 0.3 { note += " (\(String(format: "%.2f", m.disk)) s of it iOS waited for the disk)" }
        print("\(prefix) \(name): \(String(format: "%.2f", m.extra)) s over\(note)")
        if m.extra - m.paused > 1 { printStacks(name, m) }
        XCTAssertLessThan(m.stall, 3 * Self.patience, "\(name) stalled the app")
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
    func show<V: View>(_ name: String, _ view: V, asSheet: Bool = false, seconds: TimeInterval = 1.5) -> TimeInterval {
        // In a pool of its own: otherwise every screen shown so far stays alive until the test ends, redrawing with each
        // change, and its work counts as the next one's.
        let extra: TimeInterval = autoreleasepool {
            let root: AnyView = asSheet ? AnyView(SheetHost(content: AnyView(view))) : AnyView(view)
            let host = open(root), window = host.view.window
            let m = runMeasured(seconds)
            report("SCREEN", name, m)
            // Take this screen down before the next one, so its animations stop and can't slow the next measurement.
            window?.isHidden = true
            host.dismiss(animated: false)
            window?.rootViewController = nil
            windows.removeAll { $0 === window }
            return m.extra
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        return extra
    }

    /// Puts a view in a window of its own, until the test ends.
    @discardableResult
    func open<V: View>(_ view: V, store: ModelContainer? = nil) -> UIViewController {
        autoreleasepool {
            let host = UIHostingController(rootView: view.modelContainer(store ?? container))
            let window = UIWindow(frame: UIScreen.main.bounds)
            AppAppearance.limitText(in: window)
            window.rootViewController = host
            window.makeKeyAndVisible()
            windows.append(window)
            hosts.append(Weak(value: host))
            return host
        }
    }

    /// Every tab at once, the way they're all alive in the app, with `top` in front.
    @discardableResult
    func openAllTabs(top: AppTab = .calendar, store: ModelContainer? = nil) -> UIViewController {
        var tab = top
        let binding = Binding(get: { tab }, set: { tab = $0 })
        return open(ZStack {
            HomeView(tab: binding).zIndex(top == .home ? 1 : 0)
            WorkoutView().zIndex(top == .workout ? 1 : 0)
            LiftsView().zIndex(top == .progress ? 1 : 0)
            FoodView().zIndex(top == .food ? 1 : 0)
            CalendarView().zIndex(top == .calendar ? 1 : 0)
        }, store: store)
    }

    func spin(_ label: String, _ seconds: TimeInterval = 1) {
        report("STEP", label, runMeasured(seconds))
    }
}

/// Screens with settings, the program or animations that the test changes: all of it goes back at the end.
@MainActor
class ChangedAppTestCase: ScreenTestCase {
    private var savedDefaults: [String: Any] = [:]
    private var savedDays: [WorkoutDay] = []
    private var savedExtras: [Exercise] = []
    private var savedPast = ProgramStore.Past()
    private var savedMoves: Set<String> = []
    private var stores: [ModelContainer] = []

    private var domain: String { Bundle.main.bundleIdentifier ?? "" }

    override func setUp() async throws {
        savedDefaults = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        savedDays = ProgramStore.shared.days
        savedExtras = ProgramStore.shared.extras
        savedPast = ProgramStore.shared.past
        savedMoves = Set(AIMoves.shared.specs.keys)
        try await super.setUp()
    }

    override func tearDown() async throws {
        try await super.tearDown()
        ProgramStore.shared.days = savedDays
        ProgramStore.shared.extras = savedExtras
        ProgramStore.shared.setPast(savedPast)
        for k in AIMoves.shared.specs.keys where !savedMoves.contains(k) { AIMoves.shared.remove(k) }
        UserDefaults.standard.setPersistentDomain(savedDefaults, forName: domain)
        stores = []
    }

    /// Another phone, with nothing on it.
    func emptyStore() throws -> ModelContext {
        let c = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                   FoodEntry.self, WaterEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        stores.append(c)
        return c.mainContext
    }
}

/// Training, food, water and weigh-ins for one person: about eight weeks, or as many as asked for.
enum Seed {
    static func fill(_ ctx: ModelContext, weeks: Int = 8, mealsPerDay: Int = 1, drinksPerDay: Int = 1) -> Person {
        let p = Person(name: "Tester", goalWeight: 160)
        let total = weeks * 7
        p.createdAt = .now.addingTimeInterval(-Double(total + 14) * 86_400)
        ctx.insert(p)
        let cal = Calendar.current
        let days = Program.days
        var dayIndex = 0
        for back in stride(from: total, through: 1, by: -1) {
            // 0 on the first day, 1 today.
            let along = Double(total - back) / Double(total)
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
                    let w = (60 + along * 56).rounded()
                    ctx.insert(WeightEntry(personID: p.id, exerciseID: ex.id, weight: w, date: date))
                    for i in 1...ex.sets {
                        ctx.insert(SetEntry(personID: p.id, exerciseID: ex.id, setIndex: i, weight: w, reps: 8,
                                            date: date.addingTimeInterval(Double(i) * 120)))
                    }
                }
            }
            for i in 0..<mealsPerDay {
                let share = 1 / Double(mealsPerDay)
                ctx.insert(FoodEntry(personID: p.id, name: "Chicken and rice", calories: 2300 * share, protein: 140 * share,
                                     carbs: 250 * share, fat: 70 * share, date: date.addingTimeInterval(Double(-i) * 3600)))
            }
            for i in 0..<drinksPerDay {
                ctx.insert(WaterEntry(personID: p.id, ounces: 96 / Double(drinksPerDay), date: date.addingTimeInterval(Double(-i) * 1800)))
            }
            if back % 3 == 0 {
                ctx.insert(BodyWeight(personID: p.id, weight: 175 - along * 5.6, date: date))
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
