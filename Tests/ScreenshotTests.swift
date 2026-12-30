import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// Takes screenshots of the main screens (with eight weeks of sample data, light and dark) and prints them into the
/// test log as base64 JPEG between GALLERY markers, for reviewing the design without a phone. Only run on request
/// (the "screens" option of the Build IPA workflow).
@MainActor
final class ScreenshotTests: XCTestCase {
    private var container: ModelContainer!
    private var person: Person!
    /// The checks in Tools/probe take the same screens on several phones in one go, each with numbers of its own.
    private let firstPage = Int(ProcessInfo.processInfo.environment["GALLERY_FROM"] ?? "") ?? 0

    override func setUp() async throws {
        container = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                       FoodEntry.self, WaterEntry.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        GalleryLog.page = firstPage
        person = Seed.fill(container.mainContext)
        person.name = "Alex"
        UserDefaults.standard.set(person.id.uuidString, forKey: "activePersonID")
        UserDefaults.standard.set(true, forKey: Onboarding.doneKey)
    }

    /// The app's tab bar around one screen, like the real app.
    private struct Tabs: View {
        let selected: AppTab
        var body: some View {
            TabView(selection: .constant(selected)) {
                HomeView(tab: .constant(.home))
                    .tabItem { Label("Home", systemImage: "house.fill") }.tag(AppTab.home)
                WorkoutView()
                    .tabItem { Label("Workout", systemImage: "dumbbell") }.tag(AppTab.workout)
                LiftsView()
                    .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(AppTab.progress)
                FoodView()
                    .tabItem { Label("Food", systemImage: "fork.knife") }.tag(AppTab.food)
                CalendarView()
                    .tabItem { Label("Calendar", systemImage: "calendar") }.tag(AppTab.calendar)
            }
        }
    }

    private func shoot<V: View>(_ name: String, _ view: V, dark: Bool, scroll: CGFloat = 0, after wait: TimeInterval = 2.5) {
        let host = UIHostingController(rootView: view.modelContainer(container))
        // A window on the app's own screen, so it's really drawn (one without a scene stays blank).
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        window.frame = UIScreen.main.bounds
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        AppAppearance.limitText(in: window)
        window.rootViewController = host
        window.makeKeyAndVisible()
        // That long with the app free to draw: what a pause takes from it doesn't count, or things that fade in are missed.
        // Something that still isn't there never comes.
        var free: TimeInterval = 0, longest: TimeInterval = 0
        let start = Date()
        while free < wait, Date().timeIntervalSince(start) < wait + 30 {
            let began = Date()
            RunLoop.main.run(until: began.addingTimeInterval(0.05))
            let took = Date().timeIntervalSince(began)
            free += min(took, 0.1)
            longest = max(longest, took)
        }
        if longest > 0.5 { print("SCREEN \(name)\(dark ? " (dark)" : ""): longest pause \(String(format: "%.2f", longest)) s, picture after \(String(format: "%.1f", Date().timeIntervalSince(start))) s") }
        if scroll > 0, let sv = firstScrollView(in: host.view) {
            // The way a finger does it, a bit at a time: what shows can depend on what scrolls by.
            for y in stride(from: 0, through: scroll, by: 40) {
                sv.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil
        XCTAssertTrue(GalleryLog.add(image, name + (dark ? " (dark)" : ""), quality: 0.7), "No image for \(name)")
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        if let s = view as? UIScrollView, s.contentSize.height > s.bounds.height { return s }
        for v in view.subviews { if let s = firstScrollView(in: v) { return s } }
        return nil
    }

    func testScreens() {
        let ex = Program.days[0].exercises[0]
        for dark in [false, true] {
            shoot("Home", Tabs(selected: .home), dark: dark)
            shoot("Home, scrolled", Tabs(selected: .home), dark: dark, scroll: 700)
            shoot("Workout", Tabs(selected: .workout), dark: dark)
            shoot("Progress", Tabs(selected: .progress), dark: dark)
            shoot("Food", Tabs(selected: .food), dark: dark)
            shoot("Food, scrolled", Tabs(selected: .food), dark: dark, scroll: 700)
            shoot("Calendar", Tabs(selected: .calendar), dark: dark)
            shoot("Exercise", ExerciseFocusView(exercise: ex, tint: .red, current: 135, todaySets: [], bestBefore: 800,
                                                position: 1, total: 5, isDone: false, nextName: "Overhead press",
                                                onSetWeight: { _ in }, onLogSet: { _, _ in }, onDeleteSet: { _ in },
                                                onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {}),
                  dark: dark)
        }
        shoot("Settings", NavigationStack { AppSettingsView() }, dark: false)
        let plates = [UIColor.systemOrange, .systemGreen, .systemBrown].map { color in
            MealPhoto(image: UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { c in
                color.setFill()
                c.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            })
        }
        for count in [1, 3] {
            shoot("Log a meal, photos: \(count)", SheetHost(content: MealLogSheet(person: person, photos: Array(plates.prefix(count)))), dark: count == 3)
        }
        XCTAssertGreaterThan(GalleryLog.page, firstPage)
    }

    /// Screens with the 3D figure on them. It takes a moment to get ready.
    func testFigureScreens() throws {
        GalleryLog.page = firstPage + 200
        FigureArtist.warmUp()
        for (name, dark) in [("Bench press", true), ("Lat pulldown", false), ("Barbell squat", true)] {
            shoot("Form tips: \(name)", SheetHost(content: FormTipsSheet(exercise: .custom(name: name))), dark: dark, after: 5)
        }
        let welcome = try XCTUnwrap(OnboardingView.Step.allCases.first)
        for dark in [true, false] { shoot("Welcome", OnboardingView(start: welcome, onFinish: {}), dark: dark, after: 5) }
        UserDefaults.standard.removeObject(forKey: Onboarding.inProgressKey)
    }

    /// The calorie balance tiles with numbers from one digit to six, to check each stays centered under its icon.
    private struct BalanceSamples: View {
        let samples: [(String, Double, Double, Double?)] = [
            ("Today, nothing eaten yet", 0, 681, nil),
            ("Today, a big day", 3_450, 12, nil),
            ("This week", 14_210, 16_890, -383),
            ("6 months", 401_234, 389_120, 1_234),
            ("Single digits", 7, 9, -1),
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(s.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        BalanceStatRow(eaten: s.1, burned: s.2, perDay: s.3)
                    }
                    .card()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal)
            .padding(.top, 60)
            .background(Design.canvas.ignoresSafeArea())
        }
    }

    /// The four Home skies side by side, each with a glass card on it.
    private struct SkyStrip: View {
        var body: some View {
            HStack(spacing: 2) {
                ForEach(SkyTime.allCases, id: \.self) { t in
                    ZStack(alignment: .top) {
                        SkyBackground(height: 620, fixed: t)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(t)".capitalized).font(.title3.bold())
                            Text("Glass card").font(.headline)
                            Text("The sky shows through").font(.caption).foregroundStyle(.secondary)
                        }
                        .card()
                        .padding(.horizontal, 6)
                        .padding(.top, 120)
                    }
                }
            }
            .environment(\.glassCards, true)
            .ignoresSafeArea()
        }
    }

    private struct SheetHost<Content: View>: View {
        let content: Content
        @State private var shown = false
        var body: some View {
            Color.clear.sheet(isPresented: $shown) { content }.onAppear { shown = true }
        }
    }

    /// The pull-up card as assisted (on its way down), out of help, and with added weight.
    private struct LoadRows: View {
        let pull: Exercise
        @FocusState private var field: String?

        private func row(_ ex: Exercise, _ current: Double?, note: String? = nil, first: Double? = nil) -> some View {
            ExerciseRow(exercise: ex, replacing: nil, isDone: false, current: current, lastTime: nil, todaySets: [],
                        bestBefore: nil, suggestion: nil, autoNote: note, firstAdded: first, tint: .blue, focus: $field,
                        onToggle: {}, onSetWeight: { _ in }, onRest: {}, onLogSet: { _, _ in }, onDeleteSet: { _ in }, onSwap: {})
        }

        var body: some View {
            List {
                row(pull.with(load: .assisted), 45, note: "Auto: less help, 50 → 45 lb (you hit every rep last time)")
                row(pull.with(load: .assisted), 0, first: 5)
                row(pull.with(load: .added), 10)
            }
            .crowded()   // Like the list these are in.
        }
    }

    private func focus(_ ex: Exercise, sets: Int = 0) -> some View {
        ExerciseFocusView(exercise: ex, tint: .red, current: 135, todaySets: [], bestBefore: 800, position: 2, total: 5,
                          isDone: false, nextName: "Overhead press", onSetWeight: { _ in }, onLogSet: { _, _ in },
                          onDeleteSet: { _ in }, onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {},
                          onSetLoad: { _, _ in })
    }

    /// Everything about friends, with the sample ones of the stand-in for the server.
    func testFriendsScreens() throws {
        GalleryLog.page = firstPage + 300
        Keychain.inMemory = [:]
        let server = FakeFriends()
        FakeServers.answer = { server.reply(to: $0, $1) }
        defer {
            FriendsIdentity.forget(person.id)
            FakeServers.answer = nil
            Keychain.inMemory = nil
            UserDefaults.standard.set(false, forKey: WaterSettings.unitKey)
        }
        let me: Person = person
        shoot("Friends in Profile, not sharing", NavigationStack { FriendsPage(person: me) }, dark: false)
        let store = FriendsStore(personID: me.id)
        let joined = expectation(description: "joined")
        Task {
            await store.join(name: "Alex", workouts: true, body: true, food: true)
            await FriendsSync.checkInbox(people: [me])
            await store.refresh()
            joined.fulfill()
        }
        wait(for: [joined], timeout: 30)
        XCTAssertNil(store.error)
        for dark in [false, true] {
            shoot("Home, friends", Tabs(selected: .home), dark: dark, scroll: 1000)
            shoot("Friends in Profile", NavigationStack { FriendsPage(person: me) }, dark: dark)
        }
        shoot("Friends in Profile, scrolled", NavigationStack { FriendsPage(person: me) }, dark: false, scroll: 500)
        let friends = store.friends.filter(\.accepted)
        XCTAssertEqual(friends.count, 3)
        shoot("A friend", NavigationStack { FriendDetailView(friend: friends[0], store: store) }, dark: true)
        shoot("A friend, scrolled", NavigationStack { FriendDetailView(friend: friends[0], store: store) }, dark: true, scroll: 700)
        UserDefaults.standard.set(true, forKey: WaterSettings.unitKey)
        shoot("A friend, further down, water in ml", NavigationStack { FriendDetailView(friend: friends[0], store: store) }, dark: false, scroll: 1500)
        UserDefaults.standard.set(false, forKey: WaterSettings.unitKey)
        shoot("A friend with a long name who shares only workouts", NavigationStack { FriendDetailView(friend: friends[1], store: store) }, dark: false)
        shoot("A friend who hasn't synced", NavigationStack { FriendDetailView(friend: friends[2], store: store) }, dark: false)
        shoot("Friends' activity", NavigationStack { FeedView(store: store) }, dark: true)
        shoot("Weekly recap", NavigationStack { RecapView(person: me, store: store) }, dark: false)
        shoot("What friends can see", NavigationStack { FriendPrivacyView(store: store) }, dark: false)
        shoot("Joining", SheetHost(content: JoinFriendsSheet(defaultName: "Alex") { _, _, _, _ in }), dark: false)
        Keychain.inMemory = [:]   // a new iPhone: everything but the key
        shoot("Friends in Profile, new iPhone", NavigationStack { FriendsPage(person: me) }, dark: true)
        shoot("Home, friends, new iPhone", Tabs(selected: .home), dark: false, scroll: 1000)
    }

    /// Every menu and form, one after the other: they should look like pages of the same app.
    func testMenus() {
        GalleryLog.page = firstPage + 400
        let ctx = container.mainContext
        let ex = Program.days[0].exercises[0], plank = Program.allExercises.first { $0.isTimed } ?? ex
        let sets = (1...3).map { i -> SetEntry in
            let s = SetEntry(personID: person.id, exerciseID: ex.id, setIndex: i, weight: 135, reps: 9 - i)
            s.effort = i == 2 ? Effort.hard.rawValue : nil
            ctx.insert(s)
            return s
        }
        let hold = SetEntry(personID: person.id, exerciseID: plank.id, setIndex: 1, weight: 0, reps: 45)
        ctx.insert(hold)
        func edit(_ s: SetEntry, _ e: Exercise) -> some View {
            SheetHost(content: EditSetSheet(set: SetToEdit(s, in: e), tint: .red, onSave: { _ in }, onDelete: {}))
        }
        shoot("Edit a set", edit(sets[1], ex), dark: true)
        shoot("Edit a set", edit(sets[0], ex), dark: false)
        shoot("Edit a hold", edit(hold, plank), dark: true)
        let groups = [SetGroup(exercise: ex, sets: sets, slot: ex), SetGroup(exercise: plank, sets: [hold], slot: plank)]
        shoot("Today's sets", SheetHost(content: TodaysSetsSheet(groups: groups, tint: .red, onSave: { _, _ in }, onDelete: { _ in })), dark: true)

        for dark in [true, false] {
            shoot("Workout options", SheetHost(content: WorkoutOptionsSheet()), dark: dark)
            shoot("Food settings", SheetHost(content: FoodSettingsSheet(person: person, suggestedWaterOz: 100, suggestedCalories: 2500,
                                                                        suggestedProtein: 150)), dark: dark)
            shoot("Settings menu", NavigationStack { AppSettingsView() }, dark: dark)
        }
        // Without the sheet, so the rest of the page can be scrolled up.
        shoot("Workout options, scrolled", WorkoutOptionsSheet(), dark: true, scroll: 700)
        shoot("Food settings, scrolled", FoodSettingsSheet(person: person, suggestedWaterOz: 100, suggestedCalories: 2500,
                                                           suggestedProtein: 150), dark: true, scroll: 500)
        shoot("Form tips", SheetHost(content: FormTipsSheet(exercise: ex)), dark: true)
        shoot("Form tips, scrolled", FormTipsSheet(exercise: ex), dark: false, scroll: 420)
        shoot("Swap", SheetHost(content: SwapSheet(slot: ex, current: ex, onPick: { _, _ in })), dark: true)
        shoot("Log a meal", SheetHost(content: MealLogSheet(person: person)), dark: true)
        shoot("Saved meals", NavigationStack { SavedMealsView(person: person) }, dark: true)
        shoot("New meal", SheetHost(content: SavedMealEditor(meal: SavedMeal(name: "", kcal: 0, protein: 0, carbs: 0, fat: 0)) { _ in }), dark: true)
        shoot("Add water", SheetHost(content: CustomWaterSheet(inML: false) { _ in }), dark: true)
        shoot("Walk or run", SheetHost(content: LogCardioSheet(bodyWeight: 170)), dark: true)
        shoot("Day detail", SheetHost(content: DayDetailSheet(date: .now.addingTimeInterval(-86_400), person: person)), dark: true)
        shoot("Coach", SheetHost(content: CoachView()), dark: true)
        shoot("Plate calculator", SheetHost(content: PlateCalculatorSheet(totalLb: 185)), dark: true)
        shoot("Calisthenics", NavigationStack { CalisthenicsView() }, dark: true)
        shoot("Edit program", NavigationStack { ProgramEditorView() }, dark: true)
        shoot("Edit a day", NavigationStack { DayEditorView(day: .constant(Program.days[0])) }, dark: true)
        shoot("Training", NavigationStack { TrainingSettingsView() }, dark: true)
        shoot("Customize tabs", NavigationStack { TabSectionsView() }, dark: true)
        shoot("Units", NavigationStack { SettingsPage("Units") { UnitsSection() } }, dark: true)
        shoot("Reminders", NavigationStack { SettingsPage("Reminders") { ReminderSection() } }, dark: true)
        shoot("Claude AI", NavigationStack { SettingsPage("Claude AI") { ClaudeKeySection() } }, dark: true)
        shoot("Apple Health", NavigationStack { SettingsPage("Apple Health") { HealthSettingsSection(titled: false) } }, dark: true)
        shoot("Backup", NavigationStack { BackupPage() }, dark: true)
        shoot("Exercise editor", NavigationStack { ExerciseEditorView(exercise: .constant(ex)) }, dark: true)
        shoot("Exercise editor, scrolled", NavigationStack { ExerciseEditorView(exercise: .constant(ex)) }, dark: false, scroll: 1400)
        shoot("Appearance", NavigationStack { SettingsPage("Appearance") { ThemeSection() } }, dark: true)
        shoot("Calendar", NavigationStack { SettingsPage("Calendar") { CalendarSyncSection() } }, dark: true)
        shoot("Themes", NavigationStack { ThemePickerView() }, dark: true)
        shoot("Training plans", SheetHost(content: PlanPickerSheet(context: PlanContext(
            goalWeight: 160, bodyWeight: 170, workoutsLast4Weeks: 12, avgMinutes: 50, trainingDaysSet: 5, missedLast4Weeks: 3))), dark: true)
    }

    /// The smaller screens: profile menu, settings, rest timer, timed exercise, finishing, body weight.
    func testMoreScreens() {
        GalleryLog.page = firstPage + 100
        let ex = Program.days[0].exercises[0]
        let pull = Program.allExercises.first { $0.id == "pullup" } ?? ex
        shoot("Pull-ups: assisted and added", LoadRows(pull: pull), dark: true)
        shoot("Pull-ups, full screen", focus(pull), dark: false)
        let climb: [Double] = [60, 50, 40, 25, 10, 0, 5, 10, 15]
        let days = climb.enumerated().map { i, w -> (date: Date, weight: Double, load: LoadKind) in
            let kind: LoadKind = i < 6 ? .assisted : .added
            return (date: Date.now.addingTimeInterval(Double(i - 9) * 7 * 86_400), weight: w, load: kind)
        }
        shoot("Pull-ups, help to added", NavigationStack {
            LiftDetailView(exercise: pull, color: .blue, points: LiftPoint.series(days, now: .added))
        }, dark: false)
        shoot("Exercise editor", NavigationStack { ExerciseEditorView(exercise: .constant(pull)) }, dark: false)
        let timed = Program.allExercises.first { $0.isTimed } ?? ex
        shoot("Profile menu", SheetHost(content: SettingsView(inSheet: true)), dark: true)
        shoot("Settings", NavigationStack { AppSettingsView() }, dark: true)
        shoot("Settings, scrolled", NavigationStack { AppSettingsView() }, dark: true, scroll: 900)
        UserDefaults.standard.set(Date.now.addingTimeInterval(75).timeIntervalSince1970, forKey: "restEnd")
        shoot("Rest timer", SheetHost(content: RestTimerSheet(tint: .red, onAdd: {}, onSkip: {})), dark: true)
        UserDefaults.standard.set(0.0, forKey: "restEnd")
        shoot("Timed exercise", focus(timed), dark: true)
        shoot("All done", SheetHost(content: AllDoneSheet(title: "Push", started: .now.addingTimeInterval(-2400), sets: 15,
                                                          exercises: 5, tint: .red, onComplete: {})), dark: true)
        let summary = WorkoutSummary(title: "Push", date: .now.addingTimeInterval(-3000), duration: 3000,
                                     volume: 12_400, exercises: 5, sets: 16,
                                     records: [WorkoutRecord(name: "Bench press", detail: "185 lb × 5")],
                                     personID: person.id, previousVolume: 11_000)
        shoot("Workout complete", SheetHost(content: WorkoutCompleteSheet(summary: summary)), dark: true)
        shoot("Body weight", SheetHost(content: BodyWeightLogSheet(person: person)), dark: true)
        shoot("Workout, scrolled", Tabs(selected: .workout), dark: true, scroll: 560)
        shoot("Home, middle", Tabs(selected: .home), dark: true, scroll: 380)
        shoot("Progress, scrolled", Tabs(selected: .progress), dark: true, scroll: 760)
        shoot("Calorie balance numbers, short to long", BalanceSamples(), dark: true)
        shoot("Calorie balance numbers (light)", BalanceSamples(), dark: false)
        shoot("Home sky at dawn, day, dusk, night", SkyStrip(), dark: true)
        shoot("Home sky (light)", SkyStrip(), dark: false)

        // A workout in progress: the live header, one exercise ticked off and two sets of the next one logged.
        let ctx = container.mainContext
        let day = Program.days[0]
        let live = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count,
                           startedAt: .now.addingTimeInterval(-24 * 60))
        live.completedIDs = [day.exercises[0].id]
        ctx.insert(live)
        for (i, ex) in day.exercises.prefix(2).enumerated() {
            for set in 1...(i == 0 ? ex.sets : 2) {
                ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: set, weight: i == 0 ? 155 : 95,
                                    reps: 8, date: .now.addingTimeInterval(Double(-20 + set * 2) * 60)))
            }
        }
        try? ctx.save()
        for dark in [true, false] {
            shoot("Workout live", Tabs(selected: .workout), dark: dark)
            shoot("Workout live, scrolled a little", Tabs(selected: .workout), dark: dark, scroll: 120)
            shoot("Workout live, scrolled", Tabs(selected: .workout), dark: dark, scroll: 640)
        }
    }
}
