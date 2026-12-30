import SwiftUI
import SwiftData
import UIKit

@main
struct GymLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    #if DEBUG
    /// UI tests start from an empty app: without what an earlier one picked either (kilograms, another plan, a theme).
    init() {
        guard UserDefaults.standard.bool(forKey: "dbgReset"), let id = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: id)
        UserDefaults(suiteName: AppGroup.id)?.removePersistentDomain(forName: AppGroup.id)
    }
    #endif

    var body: some Scene {
        WindowGroup {
            if Self.hostsUnitTests {
                Color(.systemBackground)
            } else {
                RootView()
            }
        }
    }

    /// Unit tests run inside the app and open the screens they check themselves. The app's own window stays empty then:
    /// its first-launch screens would play behind every test and take time from what's being measured.
    /// UI tests start the app on its own (with "dbgReset"), so they get the real thing.
    private static let hostsUnitTests: Bool = {
        #if DEBUG
        let process = ProcessInfo.processInfo
        if process.arguments.contains("-dbgReset") { return false }
        return ["XCTestBundlePath", "XCTestConfigurationFilePath"].contains { process.environment[$0] != nil }
        #else
        return false
        #endif
    }()
}

/// The app, or what's wrong with its data.
struct RootView: View {
    private let database = AppDatabase.shared

    var body: some View {
        Group {
            if let problem = database.problem {
                DatabaseProblemView(problem: problem)
            } else {
                ContentView()
            }
        }
        .modelContainer(database.container)
        // Also when it's changed while the app is open.
        .onAppear { AppAppearance.limitText() }
        .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in
            AppAppearance.limitText()
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query private var sessions: [Session]
    // Only the latest of what piles up over the years: this view is redrawn, and these are read again, after every set. What
    // needs all of them (the weekly recap, friends) gets them itself with `every`.
    @Query(ContentView.latest(\WeightEntry.date)) private var entries: [WeightEntry]
    @Query(sort: \BodyWeight.date) private var bodies: [BodyWeight]
    @Query(ContentView.latest(\SetEntry.date)) private var loggedSets: [SetEntry]
    @Query(ContentView.latest(\FoodEntry.date)) private var foods: [FoodEntry]
    @Query(ContentView.latest(\WaterEntry.date)) private var water: [WaterEntry]
    @AppStorage(WaterSettings.remindersKey) private var waterReminders = false
    @AppStorage(WaterSettings.startKey) private var waterStart = 8 * 60
    @AppStorage(WaterSettings.endKey) private var waterEnd = 22 * 60
    @AppStorage(WaterSettings.intervalKey) private var waterInterval = 90
    @AppStorage(WaterSettings.unitKey) private var waterInML = false
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 17 * 60
    @AppStorage(SmartReminders.key) private var smartReminders = false
    @AppStorage(CalendarSync.onKey) private var calendarSyncOn = false
    @AppStorage(CalendarSync.minutesKey) private var calendarMinutes = 17 * 60
    @AppStorage(CalendarSync.lengthKey) private var calendarLength = 60
    @AppStorage(CalendarSync.nonceKey) private var calendarNonce = 0
    @AppStorage(FriendsSync.pushNonceKey) private var friendsNonce = 0
    @AppStorage("dismissedUpdateBuild") private var dismissedUpdateBuild = 0
    @State private var update: AppRelease?
    @AppStorage(TrainingSettings.splitModeKey) private var splitMode = SplitMode.shift.rawValue
    @AppStorage(TrainingSettings.travelKey) private var travelMode = false
    @AppStorage(TrainingSettings.travelGearKey) private var travelGear = ""
    @AppStorage(TrainingSettings.shortOnTimeKey) private var shortOnTime = ""
    @AppStorage(TrainingSettings.autoProgressKey) private var autoProgress = true
    @AppStorage(TrainingSettings.autoProgressSessionsKey) private var autoProgressSessions = 1
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id
    @State private var tab = AppTab.first
    @AppStorage(Units.key) private var useKg = false
    /// The unit the tabs were last drawn in; they redraw when it changes (after Profile closes).
    @State private var drawnInKg = UserDefaults.standard.bool(forKey: Units.key)
    /// First-time setup, drawn over the app (decided before the first frame, so the tabs never flash first).
    @State private var showOnboarding = Onboarding.shouldShow
    /// A backup opened from the Files app (Share → Gym Log).
    @State private var incoming: IncomingBackup?

    // Split into a few steps: as one long chain this was too much for the compiler to type-check in time.
    var body: some View {
        let themed = tabs
            .id(drawnInKg)
            .accessibilityHidden(showOnboarding)
            .onReceive(NotificationCenter.default.publisher(for: .profileClosed)) { _ in
                if drawnInKg != useKg { drawnInKg = useKg }
            }
            .modifier(MinimizeTabBarOnScroll())
            .modifier(ResumeAccessory(session: liveSession, show: tab != .workout) { tab = .workout })
            // Finish / still-working-out reminders for the open workout (they arrive even with the app closed).
            .modifier(WorkoutNudgeWatcher(session: liveSession, loggedSets: "\(loggedSets.count)-\(loggedSets.first?.date.timeIntervalSince1970 ?? 0)", tab: $tab))
            // No scroll bars anywhere, for a cleaner look.
            .scrollIndicators(.hidden)
            // Tapping a number field selects its number, so typing replaces it (8 → 12) instead of adding to it (128).
            .modifier(SelectNumbersOnFocus())
            .sensoryFeedback(.selection, trigger: tab)
            .tint(Theme.named(themeID).accent)
            .fontDesign(Theme.named(themeID).font)
            .preferredColorScheme(Theme.named(themeID).scheme)
            // Sheets that are already open (like Settings, where the theme is picked) don't follow
            // preferredColorScheme going back to "system", so set the look on the windows themselves too.
            .onAppear { AppAppearance.apply(Theme.named(themeID).scheme) }
            .onChange(of: themeID) { _, id in AppAppearance.apply(Theme.named(id).scheme) }
            .overlay {
                if showOnboarding {
                    OnboardingView {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { showOnboarding = false }
                        tab = .home
                        // The unit may have changed during setup.
                        drawnInKg = useKg
                    }
                    .fontDesign(Theme.named(themeID).font)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
                    .zIndex(1)
                }
            }
        let opened = themed
            .onOpenURL { openFile($0) }
            // The backup may have brought kilograms with it.
            .sheet(item: $incoming, onDismiss: { drawnInKg = useKg }) { item in
                BackupImportSheet(url: item.url, onRestored: { restoredFromFile() })
            }
            // Opened over something else than Profile: another tab can only be picked once that's closed.
            .onChange(of: tab) { _, _ in if drawnInKg != useKg { drawnInKg = useKg } }
        let started = opened
            // The 3D figure gets ready in the background, so the first exercise shows it right away.
            .task { FigureArtist.warmUp() }
            .task {
                #if DEBUG
                FakeServers.startFromLaunchArguments()
                // UI tests start from an empty app.
                if UserDefaults.standard.bool(forKey: "dbgReset") {
                    try? context.delete(model: Session.self)
                    try? context.delete(model: SetEntry.self)
                    try? context.delete(model: WeightEntry.self)
                    try? context.delete(model: BodyWeight.self)
                    try? context.delete(model: FoodEntry.self)
                    try? context.delete(model: WaterEntry.self)
                    try? context.delete(model: Person.self)
                    let me = Person(name: Person.noName, goalWeight: 160)
                    context.insert(me)
                    activePersonID = me.id.uuidString
                    try? context.save()
                    UserDefaults.standard.set(false, forKey: "dbgReset")
                }
                #endif
                if people.isEmpty {
                    let me = Person(name: Person.noName, goalWeight: 160)
                    context.insert(me)
                    activePersonID = me.id.uuidString
                }
                ingestWidgetWater()
                syncWater()
                AIMoves.shared.autoCreate()
            }
            .onChange(of: people.map(\.id)) { _, ids in
                if !ids.contains(where: { $0.uuidString == activePersonID }), let first = ids.first {
                    activePersonID = first.uuidString
                }
            }
            // New exercises (program edits, swaps) get an AI animation when the option is on.
            .onChange(of: exerciseNames) { _, _ in AIMoves.shared.autoCreate() }
        let synced = started
            .onChange(of: sessionSignature) { _, _ in sync() }
            .onChange(of: activePersonID) { _, _ in sync() }
            .onChange(of: trainingDaysRaw) { _, _ in sync() }
            .onChange(of: remindersOn) { _, _ in syncWater() }   // they share what iOS keeps with the water ones
            .onChange(of: reminderMinutes) { _, _ in sync() }
            .onChange(of: smartReminders) { _, _ in syncWater() }
        let watched = synced
            .onChange(of: calendarSyncOn) { _, _ in sync() }
            .onChange(of: calendarMinutes) { _, _ in sync() }
            .onChange(of: calendarLength) { _, _ in sync() }
            .onChange(of: calendarNonce) { _, _ in sync() }
            .onChange(of: splitMode) { _, _ in sync() }
            .onChange(of: waterSignature) { _, _ in syncWater(); PhoneBridge.shared.pushContext() }
            // The Watch shows weights in the same unit, and the same exercises. A workout that's going counts them too.
            .onChange(of: watchOptions) { _, _ in
                liveSession?.matchExercises()
                PhoneBridge.shared.pushContext()
            }
            // A new day while the app is open: what's up next, today's water and the reminders start over.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                DayClock.shared.refresh()
            }
            .onChange(of: DayClock.shared.day) { _, _ in syncWater() }
        watched
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    DayClock.shared.openedApp()
                    ingestWidgetWater()
                    syncWater()
                    Task {
                        await HealthStore.shared.refresh()
                        await FriendsSync.finishLeaving(people: people)
                        await pushFriends()
                        await FriendsSync.checkInbox(people: people)
                        await PushRegistration.upload()
                        if let r = await AppUpdate.check(), (r.build ?? 0) > dismissedUpdateBuild { update = r }
                    }
                }
                if phase == .background {
                    DayClock.shared.leftApp()
                    AutoBackup.run(context: context)
                    FriendsBackground.schedule()
                }
                #if DEBUG
                if phase == .background { FakeFiles.away = true }
                if phase == .active, let url = FakeFiles.toOpen() { openFile(url) }
                #endif
            }
            // Auto-backup a couple of seconds after anything changes (rapid edits are combined).
            .task(id: dataSignature) {
                // On disk now: iOS gets to it by itself a little later, and a set logged just before the app is stopped
                // was gone.
                try? context.save()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                AutoBackup.run(context: context)
                PhoneBridge.shared.pushContext()
                await pushFriends()
            }
            .task(id: friendsNonce) { await pushFriends() }
            .alert("Gym Log \(update?.version ?? "") is out", isPresented: Binding(get: { update != nil }, set: { if !$0 { update = nil } })) {
                Button("Install") {
                    UIApplication.shared.open(AppUpdate.installURL)
                    update = nil
                }
                Button("Later", role: .cancel) {
                    dismissedUpdateBuild = update?.build ?? 0
                    update = nil
                }
            } message: {
                Text((update?.notes.map { $0 + "\n\n" } ?? "") + "Tap Install, then Install again on the pop-up. Your data stays.")
            }
    }

    /// A backup shared to Gym Log.
    private func openFile(_ url: URL) {
        guard url.isFileURL else { return }
        if !BackupImportSheet.showOverSheet(url, onRestored: { restoredFromFile() }) { incoming = IncomingBackup(url: url) }
    }

    /// Restored during first-time setup: skip the rest of it.
    private func restoredFromFile() {
        guard showOnboarding else { return }
        Onboarding.markDone()
        withAnimation { showOnboarding = false }
    }

    /// The five tabs. While a workout is going, the other tabs show a Resume bar that jumps back to it.
    private var tabs: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab)
                .resumeBar(liveSession) { tab = .workout }
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            WorkoutView()
                .tabItem { Label("Workout", systemImage: "dumbbell") }
                .tag(AppTab.workout)
            LiftsView()
                .resumeBar(liveSession) { tab = .workout }
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.progress)
            FoodView()
                .resumeBar(liveSession) { tab = .workout }
                .tabItem { Label("Food", systemImage: "fork.knife") }
                .tag(AppTab.food)
            CalendarView()
                .resumeBar(liveSession) { tab = .workout }
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(AppTab.calendar)
        }
    }

    /// Uploads what friends can see (only for people who turned on sharing).
    private func pushFriends() async {
        guard people.contains(where: { FriendsIdentity.secret(for: $0.id) != nil }) else { return }
        await FriendsSync.push(people: people, sessions: sessions, sets: every(), weights: every(),
                               bodies: bodies, foods: every(), water: every())
    }

    /// The newest first: enough for today, and to see that something was logged.
    private nonisolated static func latest<T: PersistentModel>(_ date: KeyPath<T, Date> & Sendable) -> FetchDescriptor<T> {
        var d = FetchDescriptor<T>(sortBy: [SortDescriptor(date, order: .reverse)])
        d.fetchLimit = 200
        return d
    }

    /// All there is of something.
    private func every<T: PersistentModel>(_ d: FetchDescriptor<T> = FetchDescriptor<T>()) -> [T] { (try? context.fetch(d)) ?? [] }

    /// Changes whenever a workout starts, finishes, or gets ticked.
    private var sessionSignature: String {
        sessions.map { "\($0.id)-\($0.endedAt?.timeIntervalSince1970 ?? 0)-\($0.completedIDs.count)" }
            .joined(separator: "|")
    }

    /// Changes whenever any logged data changes.
    private var dataSignature: String {
        // These are the latest entries. Something older that's corrected goes along with the next change, and into the backup
        // made when the app is left. The dates tell a new entry that's the same as the one it pushes out.
        func dates(_ all: [Date]) -> Double { all.reduce(0) { $0 + $1.timeIntervalSince1970 } }
        let w = entries.reduce(0.0) { $0 + $1.weight } + dates(entries.map(\.date))
        let b = bodies.reduce(0.0) { $0 + $1.weight } + dates(bodies.map(\.date))
        // Each number on its own: a set that's corrected can weigh the same in the end (10 × 12 to 12 × 10).
        var sets = Hasher()
        for s in loggedSets { sets.combine(s.weight); sets.combine(s.reps); sets.combine(s.effort); sets.combine(s.date) }
        let setSum = sets.finalize()
        let names = people.map(\.name).joined()
        let waterSum: Double = water.reduce(0) { $0 + $1.ounces } + dates(water.map(\.date))
        // A meal corrected afterwards counts too, not only a new one.
        let foodSum: Double = foods.reduce(0) { $0 + $1.calories + $1.protein } + dates(foods.map(\.date))
        return "\(sessionSignature)#\(entries.count)-\(w)#\(bodies.count)-\(b)#\(names)#\(loggedSets.count)-\(setSum)#\(foods.count)-\(foodSum)#\(water.count)-\(waterSum)"
    }

    /// Changes whenever today's water or the water settings change.
    private var waterSignature: String {
        let today = water.filter { Calendar.current.isDateInToday($0.date) }.reduce(0.0) { $0 + $1.ounces }
        let goals = people.map { "\($0.waterGoal ?? 0)" }.joined(separator: ",")
        return "\(today)#\(goals)#\(waterReminders)#\(waterStart)-\(waterEnd)-\(waterInterval)#\(waterInML)#\(activePersonID)#\(trainingDaysRaw)"
    }

    /// What changes the Watch's list of exercises, besides anything logged: workout options, swaps, the program itself
    /// and what a weight means. (The Workout tab tells it when another day is picked.)
    private var watchOptions: String {
        let program = Program.days.map { d in
            "\(d.id)\(d.title)" + d.exercises.map { "\($0.id)\($0.name)\($0.sets)\($0.reps)" }.joined()
        }.joined()
        let swaps = (liveSession?.swaps ?? [:]).sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined()
        let loads = LoadKinds.shared.all.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined()
        return "\(useKg)-\(travelMode)-\(travelGear)-\(shortOnTime)-\(autoProgress)-\(autoProgressSessions)"
            + "-\(program)-\(swaps)-\(loads)"
    }

    private var activePerson: Person? { people.first { $0.id.uuidString == activePersonID } ?? people.first }

    /// The active person's workout in progress, if any.
    private var liveSession: Session? {
        guard let p = activePerson else { return nil }
        return sessions.first { $0.personID == p.id && !$0.isFinished }
    }

    /// Every exercise name the app knows; changes when exercises are added, renamed or swapped in.
    private var exerciseNames: String {
        Program.usedExercises.map(\.name).joined(separator: "|")
    }

    private func latestBodyWeight(_ p: Person) -> Double? { bodies.of(p).max { $0.date < $1.date }?.weight }

    /// Saves water added with the widget's button.
    private func ingestWidgetWater() {
        guard let p = activePerson else { return }
        for glass in WaterShared.takePending() {
            context.insert(WaterEntry(personID: p.id, ounces: glass.oz, date: glass.date))
        }
    }

    private func syncWater() {
        guard let p = activePerson else { return }
        let bw = latestBodyWeight(p)
        let mine = water.of(p)
        let today = Goals.ounces(on: .now, mine)
        WaterReminders.reschedule(todayOz: today, goalOz: Goals.waterGoal(person: p, bodyWeight: bw),
                                  room: WaterReminders.room(gymDays: Set(trainingDaysRaw.split(separator: ",")).count,
                                                            reminders: remindersOn, smart: smartReminders))
        sync()
    }

    private func scheduleRecap(_ p: Person, days: Set<Int>) {
        let cal = Calendar.current
        guard let week = WeeklyRecap.week() else { return }
        let bw = latestBodyWeight(p)
        let workouts = Set(sessions.filter { $0.personID == p.id && $0.isFinished && week.contains($0.startedAt) }
            .map { cal.startOfDay(for: $0.startedAt) }).count
        let from = week.start
        let mineWater = every(FetchDescriptor<WaterEntry>(predicate: #Predicate { $0.date >= from })).of(p)
        let mineFood = every(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.date >= from })).of(p)
        let protein = p.proteinTarget ?? FoodTargets.suggestedProtein(person: p, goal: p.goalWeight, bodyWeight: bw)
        var waterDays = 0, proteinDays = 0
        for i in 0..<7 {
            let d = cal.day(i, from: week.start)
            guard d <= .now else { continue }
            if Goals.ounces(on: d, mineWater) >= Goals.waterGoal(person: p, bodyWeight: bw, on: d) { waterDays += 1 }
            let pr = mineFood.filter { cal.isDate($0.date, inSameDayAs: d) }.reduce(0) { $0 + $1.protein }
            if pr >= protein { proteinDays += 1 }
        }
        let weights = bodies.filter { $0.personID == p.id && week.contains($0.date) }.sorted { $0.date < $1.date }
        let change = weights.count >= 2 ? weights.last!.weight - weights.first!.weight : nil
        // Grouped first, so years of sets are gone through once and not once per exercise.
        let mine = Dictionary(grouping: every(FetchDescriptor<SetEntry>()).of(p), by: \.exerciseID)
        let prs = mine.filter { id, sets in
            let thisWeek = sets.filter { week.contains($0.date) }
            guard !thisWeek.isEmpty, let ex = Program.exercise(id)?.done(by: p.id) else { return false }
            let before = sets.filter { $0.date < week.start }.compactMap { $0.score(in: ex) }.max()
            let now = thisWeek.compactMap { $0.score(in: ex) }.max() ?? 0
            return before.map { now > $0 } ?? false
        }.count
        WeeklyRecap.schedule(workouts: workouts, target: max(1, days.count), waterDays: waterDays,
                             proteinDays: proteinDays, weightChange: change, prs: prs)
    }

    private func sync() {
        if DebugSwitch.on("dbgNoSync") { return }
        let days = Set(trainingDaysRaw.split(separator: ",").compactMap { Int($0) })
        let person = activePerson
        let waterToday = person.map { p in Goals.ounces(on: .now, water.of(p)) } ?? 0
        let waterGoal = person.map { Goals.waterGoal(person: $0, bodyWeight: latestBodyWeight($0)) } ?? 0
        SnapshotWriter.update(people: people, sessions: sessions, activePersonID: activePersonID, trainingDays: days,
                              waterOz: waterToday, waterGoalOz: waterGoal)
        Reminders.reschedule(enabled: remindersOn, minutesOfDay: reminderMinutes,
                             trainingDays: days, person: person, sessions: sessions)
        SmartReminders.reschedule(enabled: smartReminders, trainingDays: days, person: person, sessions: sessions)
        if let person {
            let finished = Planner.finishedSorted(sessions, personID: person.id)
            CalendarSync.sync(trainingDays: days, next: Planner.nextDay(finished: finished),
                              wentToday: finished.contains { Calendar.current.isDateInToday($0.startedAt) })
        }
        // Not after every set of a workout: it goes through all the sets there are, and is worked out again at the end.
        if let person, liveSession?.isStale ?? true { scheduleRecap(person, days: days) }
        PhoneBridge.shared.pushContext()
    }
}

/// iOS 26: the tab bar shrinks away while you scroll down and comes back when you scroll up.
struct MinimizeTabBarOnScroll: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// iOS 26.1+: the workout in progress sits in the tab bar's own accessory slot (like a music mini-player), so iOS
/// lines it up with the tab bar when it's full size and right beside the small tab button when it shrinks.
struct ResumeAccessory: ViewModifier {
    let session: Session?
    let show: Bool
    let onResume: () -> Void

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: show && session != nil) {
                if let session { ResumeAccessoryContent(session: session, onResume: onResume) }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
struct ResumeAccessoryContent: View {
    let session: Session
    let onResume: () -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let day = Program.day(of: session)
        let total = max(1, session.totalCount)
        let done = min(session.completedIDs.count, total)
        let inline = placement == .inline
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(day.color.opacity(0.25), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: Double(done) / Double(total))
                    .stroke(day.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(day.color)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(day.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if !inline {
                    HStack(spacing: 4) {
                        // A workout left open from an earlier day: no day-long timer.
                        if session.isStale {
                            Text("Unfinished, from \(session.startedAt.formatted(.dateTime.weekday(.wide)))")
                        } else {
                            Text("\(done) of \(total) done ·")
                            Text(session.startedAt, style: .timer).monospacedDigit()
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text("Resume")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(day.color)
        }
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .onTapGesture(perform: onResume)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Resume \(day.title), \(done) of \(total) exercises done")
    }
}
#endif

/// The tabs along the bottom. People, friends and settings live behind the profile picture at the top.
enum AppTab: String, Hashable {
    case home, workout, progress, food, calendar

    /// The tab the app opens on.
    static var first: AppTab {
        #if DEBUG
        // The check of an update (Tools/probe/upgrade.sh) can't tap: it opens the app on each tab.
        if let t = AppTab(rawValue: UserDefaults.standard.string(forKey: "dbgTab") ?? "") { return t }
        #endif
        return .home
    }
}

/// Shared "who's lifting" switcher shown at the top of each tab when there's more than one person.
struct PersonPicker: View {
    @Query(sort: \Person.createdAt) private var people: [Person]
    @AppStorage("activePersonID") private var activePersonID = ""

    var body: some View {
        if people.count > 1 {
            SegmentedPills(options: people.map { PillOption(value: $0.id.uuidString, label: $0.name) }, selection: $activePersonID,
                           label: "Who's lifting")
        }
    }
}

/// Sets light, dark or the system look on every window of the app at once, open sheets included.
enum AppAppearance {
    @MainActor
    static func apply(_ scheme: ColorScheme?) {
        let style: UIUserInterfaceStyle = switch scheme {
        case .light: .light
        case .dark: .dark
        default: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windows = (scene as? UIWindowScene)?.windows else { continue }
            for w in windows {
                if w.overrideUserInterfaceStyle != style { w.overrideUserInterfaceStyle = style }
                limitText(in: w)
            }
        }
    }

    /// How big text gets, in everything the window shows: iOS's biggest sizes (up to three times the usual) broke words in
    /// two and pushed buttons off the screen. This is about one and two thirds; crowded screens stop a little earlier.
    /// (A window's maximumContentSizeCategory only reaches UIKit's own views: SwiftUI's text and sheets ignore it.)
    @MainActor
    static func limitText(in window: UIWindow, chosen: UIContentSizeCategory = UIApplication.shared.preferredContentSizeCategory) {
        let most = UIContentSizeCategory.accessibilityMedium
        if chosen > most {
            window.traitOverrides.preferredContentSizeCategory = most
        } else if window.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
            window.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
        }
    }

    @MainActor
    static func limitText() {
        for scene in UIApplication.shared.connectedScenes {
            for w in (scene as? UIWindowScene)?.windows ?? [] { limitText(in: w) }
        }
    }
}
