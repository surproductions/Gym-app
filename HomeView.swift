import Charts
import SwiftUI
import SwiftData

/// Home: today at a glance, what's next, your plan and how you're progressing.
struct HomeView: View {
    @Binding var tab: AppTab
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \Session.startedAt) private var sessions: [Session]
    @Query(sort: \SetEntry.date) private var sets: [SetEntry]
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @Query(sort: \WaterEntry.date) private var water: [WaterEntry]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"
    @AppStorage(PlanLibrary.currentKey) private var planIDRaw = PlanLibrary.split5.id
    @State private var store = ProgramStore.shared
    @State private var health = HealthStore.shared
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id
    @AppStorage(HealthSettings.onKey) private var healthOn = false
    @AppStorage(HealthSettings.eatBackKey) private var eatBack = false

    private let cal = Calendar.current

    private var person: Person? { people.first { $0.id.uuidString == activePersonID } ?? people.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                if DebugSwitch.on("dbgNoHome") {
                    Text("Home")
                } else if let p = person {
                    HomeContent(person: p, data: data(for: p), tab: $tab)
                        .id("\(p.id)-\(planIDRaw)-\(trainingDaysRaw)-\(store.days.count)-\(DayClock.shared.day.timeIntervalSince1970)")
                }
            }
            // Design B's sky behind Home (unless the theme has its own background), with glass cards on it.
            // (Mono stays black and white.)
            .modifier(HomeSky(themeHasBackground: Theme.named(themeID).background != nil || themeID == "mono"))
            .navigationTitle("Home")
            .profileToolbar()
        }
    }

    private func data(for p: Person) -> HomeData {
        HomeData(person: p,
                 sessions: sessions.of(p),
                 sets: sets.of(p),
                 foods: foods.of(p),
                 water: water.of(p),
                 bodyWeights: bodyWeights.of(p),
                 // The same goal as Food & Water: with "add burned calories" on, today's burn is added to it.
                 burnedToday: healthOn && eatBack ? health.activeKcalToday.rounded() : 0)
    }

}

/// Home's background: the time-of-day sky with frosted-glass cards, or the theme's own gradient when it has one.
private struct HomeSky: ViewModifier {
    let themeHasBackground: Bool

    // The `if` is around the background only: around `content`, picking a theme would make a new Home, and Profile, which is
    // open over it while a theme is picked, would close.
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { if themeHasBackground { ThemeBackdrop() } else { SkyBackground() } }
            .environment(\.glassCards, !themeHasBackground)
    }
}

extension PlanContext {
    /// What Claude gets to pick a plan: recent workouts, missed days, weights. (Switch plan is in Settings → Training.)
    static func from(person p: Person, data d: HomeData) -> PlanContext {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -28, to: .now) ?? .now
        let recent = d.finished.filter { $0.startedAt >= start }
        let avg = recent.isEmpty ? 0 : recent.reduce(0) { $0 + $1.duration } / Double(recent.count) / 60
        var missed = 0
        for i in 1...28 {
            let day = cal.day(-i, from: .now)
            if Goals.isTrainingDay(day) && !d.trained(day) { missed += 1 }
        }
        return PlanContext(goalWeight: p.goalWeight, bodyWeight: d.bodyWeights.last?.weight, height: p.height,
                           workoutsLast4Weeks: recent.count, avgMinutes: avg,
                           trainingDaysSet: Goals.trainingDays.count, missedLast4Weeks: missed)
    }
}

struct HomeGoal {
    let title: String
    let done: Bool
}

struct LiftSummary: Identifiable {
    let name: String
    let weight: Double
    let change: Double
    let exercise: Exercise
    var id: String { exercise.id }
}

/// Everything the Home cards need for one person, worked out once.
struct HomeData {
    let person: Person
    let sessions: [Session]
    let sets: [SetEntry]
    let foods: [FoodEntry]
    let water: [WaterEntry]
    let bodyWeights: [BodyWeight]
    private let cal = Calendar.current
    /// Worked out once: finished workouts and the days they were on (the cards ask about these a lot).
    let finished: [Session]
    private let trainedDays: Set<Date>
    /// Grouped once: the records and the latest lifts both need it.
    private let setsByExercise: [String: [SetEntry]]
    let waterToday: Double

    /// Calories burned today that count toward the calorie goal (0 unless eat-back is on).
    let burnedToday: Double

    init(person: Person, sessions: [Session], sets: [SetEntry], foods: [FoodEntry], water: [WaterEntry],
         bodyWeights: [BodyWeight], burnedToday: Double = 0) {
        self.burnedToday = burnedToday
        self.person = person
        self.sessions = sessions
        self.sets = sets
        self.foods = foods
        self.water = water
        self.bodyWeights = bodyWeights
        let done = sessions.filter(\.isFinished)
        finished = done
        trainedDays = Set(done.map { Calendar.current.startOfDay(for: $0.startedAt) })
        let cal = Calendar.current
        // All of these are sorted by date: from the end, so years of entries aren't read for today's few.
        let today = cal.startOfDay(for: .now)
        todayFoods = foods.reversed().prefix { $0.date >= today }.reversed().filter { cal.isDateInToday($0.date) }
        waterToday = Goals.ounces(on: .now, Array(water.reversed().prefix { $0.date >= today }))
        setsByExercise = Dictionary(grouping: sets, by: \.exerciseID)
    }

    var live: Session? { sessions.first { !$0.isFinished } }

    func trained(_ d: Date) -> Bool { trainedDays.contains(cal.startOfDay(for: d)) }

    var bodyWeight: Double? { bodyWeights.last?.weight }

    var calorieTarget: Double {
        (person.calorieTarget ?? FoodTargets.suggestedCalories(person: person, bodyWeight: bodyWeight, goal: person.goalWeight))
            + burnedToday
    }
    var proteinTarget: Double {
        person.proteinTarget ?? FoodTargets.suggestedProtein(person: person, goal: person.goalWeight, bodyWeight: bodyWeight)
    }

    /// Today's meals, picked out once (calories, protein and the goals all add them up).
    let todayFoods: [FoodEntry]
    var kcalToday: Double { todayFoods.reduce(0) { $0 + $1.calories } }
    var proteinToday: Double { todayFoods.reduce(0) { $0 + $1.protein } }
    var waterGoal: Double { Goals.waterGoal(person: person, bodyWeight: bodyWeight) }

    /// Today's goals.
    var goals: [HomeGoal] {
        var out = [
            HomeGoal(title: "Water", done: waterToday >= waterGoal),
            HomeGoal(title: "Protein", done: proteinToday >= proteinTarget),
            HomeGoal(title: "Calories", done: Goals.caloriesMet(
                kcalToday, target: calorieTarget, losing: Goals.isLosing(goal: person.goalWeight, bodyWeight: bodyWeight))),
        ]
        if Goals.isTrainingDay(.now) || trained(.now) { out.append(HomeGoal(title: "Workout", done: trained(.now))) }
        return out
    }

    var streak: Int {
        Goals.streak({ trained($0) }, skip: { !Goals.isTrainingDay($0) && !trained($0) })
    }

    var week: DateInterval? { cal.dateInterval(of: .weekOfYear, for: .now) }

    var workoutsThisWeek: Int {
        guard let w = week else { return 0 }
        return Set(finished.filter { w.contains($0.startedAt) }.map { cal.startOfDay(for: $0.startedAt) }).count
    }

    var volumeThisWeek: Double {
        guard let w = week else { return 0 }
        let byExercise = Dictionary(grouping: sets.reversed().prefix { $0.date >= w.start }.filter { w.contains($0.date) }, by: \.exerciseID)
        return byExercise.reduce(0) { total, group in
            // An exercise that's gone: its sets still count as lifted.
            guard let ex = Program.exercise(group.key)?.done(by: person.id) else {
                return total + group.value.reduce(0) { $0 + $1.weight * Double($1.reps) }
            }
            return total + group.value.reduce(0) { $0 + $1.volume(in: ex) }
        }
    }

    var prsThisMonth: Int {
        let start = cal.startOfMonth(for: .now)
        var count = 0
        for (id, list) in setsByExercise where (list.last?.date ?? .distantPast) >= start {
            guard let ex = Program.exercise(id)?.done(by: person.id) else { continue }
            var before: Double?, now = 0.0
            for s in list {
                guard let score = s.score(in: ex) else { continue }
                if s.date >= start { now = max(now, score) } else { before = before.map { max($0, score) } ?? score }
            }
            if let before, now > before { count += 1 }
        }
        return count
    }

    var nextDay: WorkoutDay { Planner.nextDay(finished: finished.sorted { $0.startedAt < $1.startedAt }) }

    /// The three lifts you logged most recently, with the change since you first logged them.
    var recentLifts: [LiftSummary] {
        var seen = Set<String>()
        var out: [LiftSummary] = []
        for s in sets.reversed() where s.weight > 0 && !seen.contains(s.exerciseID) {
            seen.insert(s.exerciseID)
            guard let ex = Program.exercise(s.exerciseID) else { continue }
            let mine = setsByExercise[s.exerciseID] ?? []
            let lastDay = mine.reversed().drop { !cal.isDate($0.date, inSameDayAs: s.date) }.prefix { cal.isDate($0.date, inSameDayAs: s.date) }.map(\.weight).max() ?? s.weight
            let firstDate = mine.first?.date ?? s.date
            let firstDay = mine.prefix { cal.isDate($0.date, inSameDayAs: firstDate) }.map(\.weight).max() ?? lastDay
            out.append(LiftSummary(name: ex.name, weight: lastDay, change: lastDay - firstDay, exercise: ex))
            if out.count == 3 { break }
        }
        return out
    }

    func weekStatus(_ d: Date) -> Color {
        if trained(d) { return .green }
        if d < cal.startOfDay(for: .now) && Goals.isTrainingDay(d) && d >= cal.startOfDay(for: person.createdAt) { return .red }
        return .clear
    }
}

private struct HomeContent: View {
    let person: Person
    let data: HomeData
    @Binding var tab: AppTab

    @AppStorage(SectionPrefs.key) private var sections = ""

    private func on(_ s: AppSection) -> Bool { SectionPrefs.isOn(s, in: sections) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PersonPicker()
            HomeGreeting(name: person.givenName).staggeredAppear(0)
            if on(.homeUpNext) {
                NextWorkoutCard(data: data) {
                    // Start actually starts it (Resume just goes to it).
                    if data.live == nil { WorkoutStart.request(dayID: data.nextDay.id) }
                    tab = .workout
                }
                .staggeredAppear(1)
            }
            // Friends right under Up next, so their progress and activity are the first thing after your own plan.
            if on(.homeFriends) {
                FriendsHomeCard(person: person).id(person.id).staggeredAppear(2)
            }
            if on(.homeGoals) {
                TodayRingsCard(data: data) { tab = .food }.staggeredAppear(3)
            }
            if on(.homeBalance) {
                CalorieBalanceLoader(person: person).id(person.id)
            }
            if on(.homeWeek) {
                WeekStrip(data: data) { tab = .calendar }.staggeredAppear(4)
            }
            if on(.homeProgress) {
                ProgressPreview(data: data) { tab = .progress }
            }
        }
        .padding()
        .padding(.bottom, 20)
    }
}

private struct HomeGreeting: View {
    let name: String?

    private func greeting(_ now: Date) -> String {
        switch Calendar.current.component(.hour, from: now) {
        case 5..<12: return "Good Morning"
        case 12..<17: return "Good Afternoon"
        default: return "Good Evening"
        }
    }

    var body: some View {
        // On the clock, like the sky behind it: left open since last night, it still says Good Morning.
        TimelineView(.everyMinute) { tl in
            VStack(alignment: .leading, spacing: 2) {
                Text(tl.date.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                    .font(.caption.weight(.bold))
                    // Grey can't be read on the blue sky.
                    .foregroundStyle(.primary.opacity(0.75))
                Text(greeting(tl.date) + (name.map { ", \($0)" } ?? "")).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Today at a glance: calories, protein and water as rings with their numbers, the streak, and which goals are left.
private struct TodayRingsCard: View {
    let data: HomeData
    let open: () -> Void
    @AppStorage(WaterSettings.unitKey) private var inML = false

    private func water(_ oz: Double) -> String {
        inML ? "\(Int((oz * 29.5735).rounded()).formatted())" : "\(Int(oz.rounded()))"
    }

    var body: some View {
        let goals = data.goals
        let done = goals.filter(\.done).count
        let left = goals.filter { !$0.done }.map(\.title)
        let kcal = data.kcalToday, kcalGoal = max(1, data.calorieTarget)
        let protein = data.proteinToday, proteinGoal = max(1, data.proteinTarget)
        let waterNow = data.waterToday, waterGoal = max(1, data.waterGoal)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Today").font(.headline).foregroundStyle(.primary)
                    Spacer()
                    if data.streak > 0 {
                        Label("\(data.streak)-day streak", systemImage: "flame.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                    }
                }
                HStack(spacing: 18) {
                    ZStack {
                        ScoreRing(progress: kcal / kcalGoal, tint: .orange, lineWidth: 11).frame(width: 118, height: 118)
                        ScoreRing(progress: protein / proteinGoal, tint: .red, lineWidth: 11).frame(width: 92, height: 92)
                        ScoreRing(progress: waterNow / waterGoal, tint: .cyan, lineWidth: 11).frame(width: 66, height: 66)
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 11) {
                        RingMetric(label: "Calories", value: "\(Int(kcal).formatted())", goal: "/ \(Int(kcalGoal).formatted())",
                                   fraction: kcal / kcalGoal, tint: .orange)
                        RingMetric(label: "Protein", value: "\(Int(protein))", goal: "/ \(Int(proteinGoal)) g",
                                   fraction: protein / proteinGoal, tint: .red)
                        RingMetric(label: "Water", value: water(waterNow), goal: "/ \(water(waterGoal)) \(inML ? "ml" : "oz")",
                                   fraction: waterNow / waterGoal, tint: .cyan)
                    }
                }
                Text(left.isEmpty ? "Every goal hit today. Nice work."
                     : "\(done) of \(goals.count) goals done · \(left.joined(separator: ", ")) left")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .card()
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }
}

/// One number beside the rings: label, value against the goal, and a bar that fills when it appears.
private struct RingMetric: View {
    let label: String
    let value: String
    let goal: String
    let fraction: Double
    let tint: Color
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption.weight(.bold)).foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title3.bold().monospacedDigit()).foregroundStyle(.primary)
                    .contentTransition(.numericText())
                Text(goal).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { g in
                Capsule().fill(tint.opacity(0.15))
                    .overlay(alignment: .leading) {
                        Capsule().fill(tint).frame(width: g.size.width * (shown ? min(1, max(0, fraction)) : 0))
                    }
            }
            .frame(height: 5)
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: fraction)
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.9).delay(0.15)) { shown = true } }
        .accessibilityElement(children: .combine)
    }
}

/// The next workout in its day colour: day number, muscles, how long it takes and when you last did it, with a
/// big Start (or Resume, with progress) button.
private struct NextWorkoutCard: View {
    let data: HomeData
    let start: () -> Void
    @State private var appeared = false
    @State private var sheen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The day's main muscles, most-worked first.
    private func muscles(_ day: WorkoutDay) -> String {
        var counts: [Muscle: Int] = [:]
        var order: [Muscle] = []
        for ex in day.exercises {
            for m in ex.muscleGroups.prefix(2) {
                if counts[m] == nil { order.append(m) }
                counts[m, default: 0] += 1
            }
        }
        return order.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }.prefix(3).map(\.rawValue).joined(separator: " · ")
    }

    private func lastDone(_ day: WorkoutDay) -> String? {
        guard let last = data.finished.filter({ $0.dayID == day.id }).max(by: { $0.startedAt < $1.startedAt }) else {
            return nil
        }
        let cal = Calendar.current
        if cal.isDateInToday(last.startedAt) { return "done today" }
        if cal.isDateInYesterday(last.startedAt) { return "last done yesterday" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: last.startedAt), to: cal.startOfDay(for: .now)).day ?? 0
        return "last done " + (days < 7 ? last.startedAt.formatted(.dateTime.weekday(.wide))
                                        : last.startedAt.formatted(.dateTime.month(.abbreviated).day()))
    }

    var body: some View {
        let live = data.live
        let day = live.map { Program.day(of: $0) } ?? data.nextDay
        // The same estimate as the Workout tab's day card, so both say the same time.
        let minutes = ShortOnTime.estimateMinutes(day.exercises)
        // The day's own colour, the same as its button on the Workout tab (Day 2 is blue, and so on).
        let tint = day.color
        let number = Program.index(of: day.id) + 1
        let progress = live.map { Double($0.completedIDs.count) / Double(max(1, $0.totalCount)) } ?? 0
        let muscleText = muscles(day)
        let detail = live.map { "\($0.completedIDs.count) of \($0.totalCount) exercises done" }
            ?? ([plural(day.exercises.count, "exercise")] + [lastDone(day)].compactMap { $0 }).joined(separator: " · ")
        // A workout left open from an earlier day: not "in progress" for a day and a half; finish or resume it.
        let stale = live?.isStale ?? false

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(live == nil ? "Up next · Day \(number)" : stale ? "Unfinished · Day \(number)" : "In progress · Day \(number)")
                    .font(.footnote.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.2), in: Capsule())
                Spacer()
                if let live, stale {
                    Text("from \(live.startedAt.formatted(.dateTime.weekday(.wide)))")
                        .font(.footnote.weight(.semibold)).opacity(0.9)
                } else if let live {
                    PulseBadge(tint: .white)
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text("\(max(1, Int(Date.now.timeIntervalSince(live.startedAt) / 60))) min")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                    }
                } else {
                    Text("~\(max(10, minutes)) min").font(.footnote.weight(.semibold)).opacity(0.9)
                }
            }
            Text(day.title)
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.top, 14)
            if !muscleText.isEmpty {
                Text(muscleText).font(.subheadline.weight(.medium)).opacity(0.9).padding(.top, 2)
            }
            Text(detail).font(.footnote).opacity(0.95).padding(.top, 8)
            if live != nil {
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.25))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: g.size.width * (appeared ? progress : 0))
                        }
                }
                .frame(height: 6)
                .padding(.top, 10)
            }
            Button(action: start) {
                HStack(spacing: 8) {
                    Image(systemName: live == nil ? "play.fill" : "arrow.right")
                        .symbolEffect(.bounce, value: appeared)
                    Text(live == nil ? "Start workout" : stale ? "Finish or resume" : "Resume workout")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(tint)
                .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 16)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background {
            let shape = RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous)
            ZStack {
                shape.fill(tint)
                // A slightly deeper shade toward the bottom corner, so it isn't flat.
                shape.fill(LinearGradient(colors: [.white.opacity(0.1), .black.opacity(0.3)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                // One soft sweep of light across the card when it first appears.
                GeometryReader { g in
                    LinearGradient(colors: [.clear, .white.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.5)
                        .rotationEffect(.degrees(18))
                        .offset(x: sheen ? g.size.width * 1.2 : -g.size.width * 0.7)
                }
                .clipShape(shape)
                .allowsHitTesting(false)
            }
        }
        .shadow(color: tint.opacity(0.35), radius: 16, y: 8)
        .onAppear {
            guard !appeared else { return }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(0.25)) { appeared = true }
            if !reduceMotion { withAnimation(.easeInOut(duration: 1.3).delay(0.35)) { sheen = true } }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: progress)
    }
}

/// Seven dots for this week: green = trained, red = missed training day, outline = planned.
private struct WeekStrip: View {
    let data: HomeData
    let open: () -> Void
    private let cal = Calendar.current

    var body: some View {
        let start = data.week?.start ?? cal.startOfDay(for: .now)
        let days = (0..<7).map { cal.day($0, from: start) }
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: "This week", systemImage: "calendar", tint: .blue,
                           trailing: "\(data.workoutsThisWeek) of \(Goals.trainingDays.count) workouts")
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { d in
                        dayDot(d).frame(maxWidth: .infinity)
                    }
                }
            }
            .card()
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private func dayDot(_ d: Date) -> some View {
        let color = data.weekStatus(d)
        let today = cal.isDateInToday(d)
        let planned = Goals.isTrainingDay(d)
        return VStack(spacing: 6) {
            Text(d.formatted(.dateTime.weekday(.narrow)))
                .font(.caption2.weight(.bold))
                .foregroundStyle(today ? Color.primary : Color.secondary)
            ZStack {
                Circle()
                    .fill(color == .clear ? Color.clear : color.opacity(0.9))
                Circle()
                    .strokeBorder(color == .clear ? (planned ? Color.secondary.opacity(0.5) : Color.secondary.opacity(0.15)) : .clear,
                                  lineWidth: 2)
                if color == .green {
                    Image(systemName: "checkmark").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                }
            }
            .frame(width: 30, height: 30)
            .overlay(Circle().strokeBorder(today ? Color.primary.opacity(0.8) : .clear, lineWidth: 2).padding(-4))
        }
        .foregroundStyle(.primary)
    }
}

/// Body weight trend, with a link to the Progress tab for everything else.
private struct ProgressPreview: View {
    let data: HomeData
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Progress").font(.title3.bold())
                Spacer()
                Button(action: open) { Text("View all").easyToHit() }
                    .font(.subheadline.weight(.semibold))
                    .padding(-TextButton.reach)
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 14) {
                weightRow
            }
            .card()
        }
        .staggeredAppear(10)
    }

    @ViewBuilder
    private var weightRow: some View {
        let pts = data.bodyWeights.suffix(30)
        HStack(spacing: 12) {
            IconBadge(systemName: "scalemass.fill", tint: .pink, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Body weight").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(pts.last.map { "\(formatWeight($0.weight)) \(Units.unit)" } ?? "Not logged")
                    .font(.headline.monospacedDigit())
                if let goal = data.person.goalWeight, let last = pts.last?.weight {
                    Text(abs(goal - last) < 1 ? "At your goal" : "\(formatWeight(abs(goal - last))) \(Units.unit) to \(formatWeight(goal))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if pts.count >= 2 {
                // The fill starts at the bottom of the chart, not at zero, so it stays inside the chart.
                let floorY = weightDomain(Array(pts)).lowerBound
                Chart(Array(pts)) { b in
                    LineMark(x: .value("Date", b.date), y: .value(Units.unit, Units.show(b.weight)))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Color.pink)
                    AreaMark(x: .value("Date", b.date), yStart: .value(Units.unit, floorY), yEnd: .value(Units.unit, Units.show(b.weight)))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [Color.pink.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom))
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: weightDomain(Array(pts)))
                .frame(width: 96, height: 44)
                .clipped()
                .accessibilityHidden(true)
            }
            LogWeightButton(person: data.person, compact: true)
        }
    }

    private func weightDomain(_ pts: [BodyWeight]) -> ClosedRange<Double> {
        let ws = pts.map { Units.show($0.weight) }
        let lo = ws.min() ?? 0, hi = ws.max() ?? 1
        let pad = max(1, (hi - lo) * 0.2)
        return (lo - pad)...(hi + pad)
    }
}

// MARK: - Friends

/// This week against your friends: a leaderboard by workouts, who's at the gym now, and this week's winners.
struct FriendsHomeCard: View {
    let person: Person
    @State private var store: FriendsStore
    @State private var showJoin = false
    @State private var showAdd = false
    @State private var code = ""
    @State private var addResult: String?
    @State private var reacted: Set<String> = []
    @Query private var sessions: [Session]
    @Query(sort: \SetEntry.date) private var sets: [SetEntry]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(sort: \BodyWeight.date) private var bodies: [BodyWeight]
    @Query private var foods: [FoodEntry]
    @Query(sort: \WaterEntry.date) private var water: [WaterEntry]

    init(person: Person) {
        self.person = person
        _store = State(initialValue: FriendsStore(personID: person.id))
    }

    private struct Row: Identifiable {
        let recap: RecapRow
        let streakWeeks: Int
        let live: FriendSnapshot.Live?
        let today: FriendToday?
        let friend: FriendRow?
        var id: String { recap.id }
    }

    private var accepted: [FriendRow] { store.friends.filter(\.accepted) }
    private var incoming: [FriendRow] { store.friends.filter { !$0.accepted && $0.incoming } }
    private var outgoing: [FriendRow] { store.friends.filter { !$0.accepted && !$0.incoming } }

    private var rows: [Row] {
        let mine = FriendSnapshot.build(person: person, sessions: sessions, sets: sets, weights: weights,
                                        bodies: bodies, foods: foods, water: water, cardio: HealthStore.shared.recent)
        var out = [Row(recap: Recap.row(id: "me", name: "You", isMe: true, s: mine, sharesWorkouts: true, sharesFood: true),
                       streakWeeks: mine.streak?.weeks ?? 0, live: nil, today: FriendToday(mine), friend: nil)]
        for f in accepted {
            out.append(Row(recap: Recap.row(id: f.id.uuidString, name: f.name, isMe: false, s: f.snapshot,
                                            sharesWorkouts: f.share_workouts, sharesFood: f.share_food),
                           streakWeeks: f.snapshot?.streak?.weeks ?? 0, live: f.snapshot?.liveNow,
                           today: FriendToday(f.snapshot), friend: f))
        }
        return out.sorted { ($0.recap.workouts, $0.recap.prs, $0.streakWeeks) > ($1.recap.workouts, $1.recap.prs, $1.streakWeeks) }
    }

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Friends this week").font(.title3.bold())
                Spacer()
                if store.me != nil && !accepted.isEmpty {
                    NavigationLink("Recap") { RecapView(person: person, store: store) }
                        .font(.subheadline.weight(.semibold))
                }
            }
            .padding(.horizontal, 4)
            if store.me == nil {
                invite(title: store.keyIsElsewhere ? "New iPhone?" : "Train with friends",
                       detail: store.keyIsElsewhere ? FriendsStore.keyIsElsewhereText
                           : "Compare workouts, PRs, streaks, food and water each week, and cheer each other on.",
                       button: store.keyIsElsewhere ? "Start again" : "Start sharing", systemImage: "person.2.wave.2.fill") { showJoin = true }
            } else {
                if !incoming.isEmpty { requestsCard }
                if accepted.isEmpty {
                    invite(title: "Add your first friend",
                           detail: "Add a friend's code to see who trains most this week. Yours is in Profile → Friends.",
                           button: "Add a friend", systemImage: "person.badge.plus") { code = ""; showAdd = true }
                } else {
                    leaderboard
                    activityCard
                }
                if !store.cheers.isEmpty { cheersCard }
                actionsCard
            }
            if let e = store.error { Text(e).font(.caption).foregroundStyle(.red).padding(.horizontal, 4) }
        }
        // Again whenever the app is opened, not only when Home comes up, and after Profile, which has these settings too.
        .task(id: DayClock.shared.opens) { await store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .profileClosed)) { _ in Task { await store.refresh() } }
        .sheet(isPresented: $showJoin) {
            JoinFriendsSheet(defaultName: person.givenName ?? "") { name, w, b, f in
                Task { await store.startSharing(name: name, workouts: w, body: b, food: f) }
            }
        }
        .alert("Add a friend", isPresented: $showAdd) {
            TextField("Friend code", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Add") { Task { addResult = await store.add(code: code) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Ask your friend for the 6-letter code under Profile → Friends in Gym Log.")
        }
        .alert(addResult ?? "", isPresented: Binding(get: { addResult != nil }, set: { if !$0 { addResult = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: Requests

    private var requestsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Friend requests", systemImage: "person.crop.circle.badge.plus", tint: .blue,
                       trailing: "\(incoming.count)")
            ForEach(incoming) { f in
                HStack(spacing: 10) {
                    avatar(f.name, size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name).font(.subheadline.weight(.semibold))
                        Text("wants to be friends").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    Button { Task { await store.respond(f, accept: false) } } label: { Text("No") }
                        .buttonStyle(SecondaryButtonStyle(height: 34))
                        .frame(width: 64)
                    Button { Task { await store.respond(f, accept: true) } } label: { Text("Accept") }
                        .buttonStyle(PrimaryButtonStyle(height: 34))
                        .frame(width: 92)
                }
                .disabled(store.loading)
            }
        }
        .card()
    }

    // MARK: Leaderboard

    private var leaderboard: some View {
        let list = rows
        let awards = Recap.awards(list.map(\.recap)).prefix(3)
        let top = max(1, list.map { max($0.recap.workouts, $0.recap.planned) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(list.prefix(8).enumerated()), id: \.element.id) { i, r in
                if let f = r.friend {
                    NavigationLink { FriendDetailView(friend: f, store: store) } label: { rowView(i, r, top: top, chevron: true) }
                        .buttonStyle(.plain)
                } else {
                    rowView(i, r, top: top, chevron: false)
                }
            }
            if !awards.isEmpty {
                Divider()
                FlowLayout(spacing: 6) {
                    ForEach(Array(awards.enumerated()), id: \.offset) { _, a in
                        Text("\(a.0) \(a.1): \(a.2.joined(separator: " & "))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Design.tileFill, in: Capsule())
                    }
                }
            }
        }
        .card()
    }

    private func rowView(_ i: Int, _ r: Row, top: Int, chevron: Bool) -> some View {
        HStack(spacing: 12) {
            Text("\(i + 1)")
                .font(.caption.weight(.heavy).monospacedDigit())
                .foregroundStyle(i == 0 ? Color.yellow : Color.secondary)
                .frame(width: 16)
            avatar(r.recap.isMe ? person.name : r.recap.name, size: 36)
                .overlay(alignment: .bottomTrailing) {
                    if r.live != nil {
                        Circle().fill(Color.green).frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(r.recap.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if r.streakWeeks > 0 {
                        Text("🔥 \(r.streakWeeks)w").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                    }
                    if let live = r.live {
                        Text("At the gym · \(live.day)").font(.caption2.weight(.bold)).foregroundStyle(.green).lineLimit(1)
                    }
                }
                if r.recap.shares.workouts {
                    ProgressCapsule(value: Double(r.recap.workouts) / Double(top),
                                    tint: r.recap.isMe ? .blue : .green, height: 6)
                } else {
                    Text("Not sharing workouts").font(.caption2).foregroundStyle(.secondary)
                }
                if let t = r.today, t.hasAnything { todayChips(t) }
            }
            Spacer(minLength: 6)
            if r.recap.shares.workouts {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(r.recap.workouts)\(r.recap.planned > 0 ? "/\(r.recap.planned)" : "")")
                        .font(.subheadline.bold().monospacedDigit())
                    Text(r.recap.prs > 0 ? "\(r.recap.prs) PR\(r.recap.prs == 1 ? "" : "s")" : "workouts")
                        .font(.caption2).foregroundStyle(r.recap.prs > 0 ? Color.yellow : Color.secondary)
                }
            }
            // Every row keeps the arrow's space (hidden on your own row), so the numbers line up.
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                .opacity(chevron ? 1 : 0)
                .accessibilityHidden(!chevron)
        }
        .padding(.vertical, 4)
        // The same inset on every row, so rank, avatar and name line up with your highlighted row.
        .padding(.horizontal, 6)
        .background(r.recap.isMe ? Color.blue.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }

    /// Today: water, calories and protein against their goals, and whether they trained.
    private func todayChips(_ t: FriendToday) -> some View {
        HStack(spacing: 10) {
            if let oz = t.waterOz, let g = t.waterGoal { goalChip("drop.fill", oz / max(g, 1), .cyan) }
            if let k = t.kcal, let g = t.kcalTarget { goalChip("flame.fill", k / max(g, 1), .orange) }
            if let p = t.protein, let g = t.proteinTarget { goalChip("fork.knife", p / max(g, 1), .pink) }
            if let w = t.workedOut {
                Image(systemName: w ? "checkmark.circle.fill" : "dumbbell")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(w ? Color.green : Color.secondary)
                    .accessibilityLabel(w ? "Trained today" : "Hasn't trained today")
            }
        }
    }

    private func goalChip(_ icon: String, _ fraction: Double, _ color: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: fraction >= 1 ? "checkmark.circle.fill" : icon)
            Text("\(Int(min(fraction, 9.99) * 100))%").monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .font(.caption2.bold())
        .foregroundStyle(fraction >= 1 ? Color.green : color)
    }

    // MARK: Activity

    private var activityCard: some View {
        let events = Feed.events(store.friends, days: 7)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardHeader(title: "Activity", systemImage: "list.bullet.rectangle.portrait", tint: .green)
                Spacer()
                NavigationLink { FeedView(store: store) } label: { Text("See all").easyToHit() }
                    .font(.subheadline.weight(.semibold))
                    .padding(-TextButton.reach)
            }
            if events.isEmpty {
                Text("When friends finish workouts, hit PRs, go for runs or hit their goals, it shows up here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(events.prefix(3)) { e in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: e.icon)
                        .font(.subheadline)
                        .foregroundStyle(e.color)
                        .frame(width: 30, height: 30)
                        .background(e.color.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(e.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Text(e.date.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 6)
                    Button {
                        Task {
                            if await store.cheer(e.friend, emoji: "🔥", message: "🔥 on \(e.reaction)!") {
                                reacted.insert(e.id)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        }
                    } label: {
                        Text(reacted.contains(e.id) ? "✓" : "🔥").font(.title3)
                            .frame(width: 44, height: 34)
                            .background(Design.tileFill, in: Capsule())
                    }
                    .buttonStyle(PressableStyle(scale: 0.92))
                    .disabled(reacted.contains(e.id))
                    .accessibilityLabel("Cheer \(e.friend.name)")
                }
            }
        }
        .card()
    }

    // MARK: Cheers

    private var cheersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Cheers you got", systemImage: "hands.clap.fill", tint: .orange,
                       trailing: "\(store.cheers.count)")
            ForEach(Array(store.cheers.reversed().prefix(3))) { c in
                HStack(alignment: .top, spacing: 10) {
                    Text(c.emoji).font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.from).font(.subheadline.weight(.semibold))
                        if let m = c.message, !m.isEmpty { Text(m).font(.subheadline).foregroundStyle(.secondary) }
                        Text(c.at, style: .relative).font(.caption2).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .card()
    }

    // MARK: Add, privacy, invite (your own code is in Profile → Friends)

    private var actionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(outgoing) { f in
                Label("Waiting for \(f.name) to accept", systemImage: "hourglass")
                    .font(.caption).foregroundStyle(.secondary)
            }
            FlowLayout(spacing: 8) {
                Button { code = ""; showAdd = true } label: {
                    Label("Add a friend", systemImage: "person.badge.plus")
                }
                .buttonStyle(FriendActionStyle())
                NavigationLink { FriendPrivacyView(store: store) } label: {
                    Label("What friends see", systemImage: "eye")
                }
                .buttonStyle(FriendActionStyle())
                ShareLink(item: AppUpdate.installURL,
                          message: Text("Get Gym Log (or update it): open this link on your iPhone and tap Install.")) {
                    Label("Invite", systemImage: "link")
                }
                .buttonStyle(FriendActionStyle())
            }
        }
        .card()
    }

    private func invite(title: String, detail: String, button: String, systemImage: String,
                        action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconBadge(systemName: "person.2.fill", tint: .blue, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(action: action) {
                CenteredLabel(button, systemImage: systemImage)
            }
            .buttonStyle(PrimaryButtonStyle(height: 44))
        }
        .card()
    }

    private func avatar(_ name: String, size: CGFloat) -> some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: avatarColors(name), startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Circle())
    }

    private func avatarColors(_ name: String) -> [Color] {
        let palettes: [[Color]] = [
            [Color(hex: 0x4F6BFF), Color(hex: 0x7B4DEB)], [Color(hex: 0xFF8A4C), Color(hex: 0xE5487F)],
            [Color(hex: 0x34C759), Color(hex: 0x0FB5A6)], [Color(hex: 0xFFB020), Color(hex: 0xFF5E3A)],
            [Color(hex: 0x22C3EE), Color(hex: 0x3B82F6)],
        ]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palettes[sum % palettes.count]
    }
}

/// Small capsule buttons for the friends actions on Home.
private struct FriendActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tint)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color.accentColor.opacity(0.14), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
