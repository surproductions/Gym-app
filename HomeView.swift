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
    @State private var planSheet: PlanSheetMode?
    @State private var store = ProgramStore.shared

    enum PlanSheetMode: String, Identifiable {
        case browse, ask
        var id: String { rawValue }
    }

    private let cal = Calendar.current

    private var person: Person? { people.first { $0.id.uuidString == activePersonID } ?? people.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                if DebugSwitch.on("dbgNoHome") {
                    Text("Home")
                } else if let p = person {
                    HomeContent(person: p, data: data(for: p), tab: $tab, planSheet: $planSheet)
                        .id("\(p.id)-\(planIDRaw)-\(trainingDaysRaw)-\(store.days.count)")
                }
            }
            .themedBackground()
            .navigationTitle("Home")
            .profileToolbar()
            .sheet(item: $planSheet) { mode in
                if let p = person {
                    PlanPickerSheet(context: planContext(p), autoAsk: mode == .ask)
                }
            }
        }
    }

    private func data(for p: Person) -> HomeData {
        HomeData(person: p,
                 sessions: sessions.filter { $0.personID == p.id },
                 sets: sets.filter { $0.personID == p.id },
                 foods: foods.filter { $0.personID == p.id },
                 water: water.filter { $0.personID == p.id },
                 bodyWeights: bodyWeights.filter { $0.personID == p.id })
    }

    private func planContext(_ p: Person) -> PlanContext {
        let d = data(for: p)
        let start = cal.date(byAdding: .day, value: -28, to: .now) ?? .now
        let recent = d.finished.filter { $0.startedAt >= start }
        let avg = recent.isEmpty ? 0 : recent.reduce(0) { $0 + $1.duration } / Double(recent.count) / 60
        var missed = 0
        for i in 1...28 {
            guard let day = cal.date(byAdding: .day, value: -i, to: cal.startOfDay(for: .now)) else { continue }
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

    init(person: Person, sessions: [Session], sets: [SetEntry], foods: [FoodEntry], water: [WaterEntry],
         bodyWeights: [BodyWeight]) {
        self.person = person
        self.sessions = sessions
        self.sets = sets
        self.foods = foods
        self.water = water
        self.bodyWeights = bodyWeights
        let done = sessions.filter(\.isFinished)
        finished = done
        trainedDays = Set(done.map { Calendar.current.startOfDay(for: $0.startedAt) })
    }

    var live: Session? { sessions.first { !$0.isFinished } }

    func trained(_ d: Date) -> Bool { trainedDays.contains(cal.startOfDay(for: d)) }

    var bodyWeight: Double? { bodyWeights.last?.weight }

    var calorieTarget: Double {
        person.calorieTarget ?? FoodTargets.suggestedCalories(person: person, bodyWeight: bodyWeight, goal: person.goalWeight)
    }
    var proteinTarget: Double {
        person.proteinTarget ?? FoodTargets.suggestedProtein(person: person, goal: person.goalWeight, bodyWeight: bodyWeight)
    }

    var todayFoods: [FoodEntry] { foods.filter { cal.isDateInToday($0.date) } }
    var kcalToday: Double { todayFoods.reduce(0) { $0 + $1.calories } }
    var proteinToday: Double { todayFoods.reduce(0) { $0 + $1.protein } }
    var waterToday: Double { Goals.ounces(on: .now, water) }
    var waterGoal: Double { Goals.waterGoal(person: person, bodyWeight: bodyWeight) }

    /// Today's goals.
    var goals: [HomeGoal] {
        var out = [
            HomeGoal(title: "Water", done: waterToday >= waterGoal),
            HomeGoal(title: "Protein", done: proteinToday >= proteinTarget),
            HomeGoal(title: "Calories", done: kcalToday >= calorieTarget * 0.95),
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
        return sets.filter { w.contains($0.date) }.reduce(0) { $0 + $1.weight * Double($1.reps) }
    }

    var prsThisMonth: Int {
        let start = cal.startOfMonth(for: .now)
        let byExercise = Dictionary(grouping: sets, by: \.exerciseID)
        var count = 0
        for (id, list) in byExercise where list.contains(where: { $0.date >= start }) {
            guard let ex = Program.exercise(id) else { continue }
            var before: Double?, now = 0.0
            for s in list {
                let score = setScore(weight: s.weight, reps: s.reps, exercise: ex)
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
            let mine = sets.filter { $0.exerciseID == s.exerciseID }
            let lastDay = mine.filter { cal.isDate($0.date, inSameDayAs: s.date) }.map(\.weight).max() ?? s.weight
            let firstDate = mine.first?.date ?? s.date
            let firstDay = mine.filter { cal.isDate($0.date, inSameDayAs: firstDate) }.map(\.weight).max() ?? lastDay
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
    @Binding var planSheet: HomeView.PlanSheetMode?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PersonPicker()
            HomeGreeting(name: person.name).staggeredAppear(0)
            TodayGoalsCard(data: data) { tab = .food }.staggeredAppear(1)
            NextWorkoutCard(data: data) { tab = .workout }.staggeredAppear(2)
            // Friends right under Up next, so their progress and activity are the first thing after your own plan.
            FriendsHomeCard(person: person).id(person.id).staggeredAppear(3)
            WeekStrip(data: data) { tab = .calendar }.staggeredAppear(4)
            HomeBento(data: data)
            HStack(spacing: 12) {
                GradientTile(title: "Volume", value: "\(compactNumber(Units.show(data.volumeThisWeek))) \(Units.unit)", subtitle: "Lifted this week",
                             systemImage: "chart.bar.fill", colors: [Color(hex: 0x4F6BFF), Color(hex: 0x7B4DEB)],
                             numeric: data.volumeThisWeek)
                GradientTile(title: "Records", value: "\(data.prsThisMonth)", subtitle: "PRs this month",
                             systemImage: "trophy.fill", colors: [Color(hex: 0xFF8A4C), Color(hex: 0xE5487F)],
                             numeric: Double(data.prsThisMonth))
            }
            .staggeredAppear(8)
            PlanCard(data: data, planSheet: $planSheet)
            ProgressPreview(data: data) { tab = .progress }
        }
        .padding()
        .padding(.bottom, 20)
    }
}

private struct HomeGreeting: View {
    let name: String

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            Text("\(greeting), \(name)").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 4)
    }
}

/// "Needs attention" style: today's goals with a percent ring.
private struct TodayGoalsCard: View {
    let data: HomeData
    let open: () -> Void

    var body: some View {
        let goals = data.goals
        let done = goals.filter { $0.done }.count
        let left = goals.filter { !$0.done }.map { $0.title }
        let ratio = goals.isEmpty ? 0 : Double(done) / Double(goals.count)
        let allDone = left.isEmpty
        Button(action: open) {
            HStack(spacing: 14) {
                IconBadge(systemName: allDone ? "checkmark.seal.fill" : "target", tint: allDone ? .green : .orange, size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(allDone ? "All goals hit" : "Today's goals").font(.headline).foregroundStyle(.primary)
                    Text(allDone ? "Nice work. Rest up." : "\(done) of \(goals.count) done · \(left.joined(separator: ", ")) left")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                ZStack {
                    ScoreRing(progress: ratio, tint: allDone ? .green : .blue, lineWidth: 7)
                    Text("\(Int((ratio * 100).rounded()))%").font(.caption.bold().monospacedDigit()).foregroundStyle(.primary)
                }
                .frame(width: 60, height: 60)
            }
            .card()
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }
}

/// The next workout on a bold gradient, with a Start (or Resume) button.
private struct NextWorkoutCard: View {
    let data: HomeData
    let start: () -> Void

    var body: some View {
        let live = data.live
        let day = live.map { Program.day($0.dayID) } ?? data.nextDay
        let minutes = day.exercises.reduce(0) { $0 + $1.sets * ($1.rest + 45) } / 60
        let colors = PlanLibrary.plan(PlanLibrary.currentID)?.colors ?? [Color(hex: 0x4F6BFF), Color(hex: 0x7B4DEB)]
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(live == nil ? "UP NEXT" : "IN PROGRESS")
                    .font(.caption.weight(.heavy))
                    .opacity(0.85)
                Spacer()
                if live != nil { PulseBadge(tint: .white) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(day.title).font(.title2.bold())
                Text(live.map { "\($0.completedIDs.count) of \($0.totalCount) exercises done" }
                     ?? "\(day.exercises.count) exercises · about \(max(10, minutes)) min")
                    .font(.subheadline).opacity(0.9)
            }
            FlowLayout(spacing: 6) {
                ForEach(day.exercises.prefix(4)) { ex in
                    Text(ex.name.components(separatedBy: " (").first ?? ex.name)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.2), in: Capsule())
                }
                if day.exercises.count > 4 {
                    Text("+\(day.exercises.count - 4)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.2), in: Capsule())
                }
            }
            Button(action: start) {
                HStack(spacing: 8) {
                    Image(systemName: live == nil ? "play.fill" : "arrow.right")
                    Text(live == nil ? "Start workout" : "Resume workout")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .foregroundStyle(colors[0])
                .background(.white, in: Capsule())
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .shadow(color: colors[0].opacity(0.35), radius: 16, y: 8)
    }
}

/// Seven dots for this week: green = trained, red = missed training day, outline = planned.
private struct WeekStrip: View {
    let data: HomeData
    let open: () -> Void
    private let cal = Calendar.current

    var body: some View {
        let start = data.week?.start ?? cal.startOfDay(for: .now)
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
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

private struct HomeBento: View {
    let data: HomeData

    var body: some View {
        let planned = Goals.trainingDays.count
        let toGo = max(0, planned - data.workoutsThisWeek)
        let waterLeft = max(0, data.waterGoal - data.waterToday)
        let proteinLeft = max(0, data.proteinTarget - data.proteinToday)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            DashTile(value: "\(data.workoutsThisWeek)", label: "Workouts this week",
                     systemImage: "figure.strengthtraining.traditional", tint: .green,
                     note: toGo == 0 ? "Week complete" : "\(toGo) to go", noteColor: toGo == 0 ? .green : .orange)
                .staggeredAppear(4)
            DashTile(value: "\(data.streak)", label: "Day streak", systemImage: "flame.fill", tint: .orange,
                     note: data.streak > 0 ? "Keep it going" : "Start one today", noteColor: .secondary)
                .staggeredAppear(5)
            DashTile(value: WaterShared.format(data.waterToday, ml: false), label: "Water today",
                     systemImage: "drop.fill", tint: .cyan,
                     note: waterLeft <= 0 ? "Goal hit" : "\(WaterShared.format(waterLeft, ml: false)) to go",
                     noteColor: waterLeft <= 0 ? .green : .cyan)
                .staggeredAppear(6)
            DashTile(value: "\(Int(data.proteinToday)) g", label: "Protein today",
                     systemImage: "bolt.heart.fill", tint: .red,
                     note: proteinLeft <= 0 ? "Goal hit" : "\(Int(proteinLeft)) g to go",
                     noteColor: proteinLeft <= 0 ? .green : .red)
                .staggeredAppear(7)
        }
    }
}

/// Current plan, its days, and quick ways to switch or ask AI.
private struct PlanCard: View {
    let data: HomeData
    @Binding var planSheet: HomeView.PlanSheetMode?

    var body: some View {
        let plan = PlanLibrary.plan(PlanLibrary.currentID)
        let colors = plan?.colors ?? [Color(hex: 0x8E8E93), Color(hex: 0x636366)]
        let next = data.live.map(\.dayID) ?? data.nextDay.id
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Training plan")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: plan?.symbol ?? "list.bullet.rectangle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PlanLibrary.currentName).font(.headline)
                        Text("\(Program.days.count) workouts · \(Goals.trainingDays.count) days a week")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                FlowLayout(spacing: 6) {
                    ForEach(Program.days) { d in
                        let isNext = d.id == next
                        Text(isNext ? "Next: \(d.short)" : d.short)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(isNext ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                                               : AnyShapeStyle(Design.tileFill), in: Capsule())
                            .foregroundStyle(isNext ? Color.white : Color.primary)
                    }
                }
                HStack(spacing: 10) {
                    Button { planSheet = .browse } label: {
                        CenteredLabel("Switch plan", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(SecondaryButtonStyle(height: 44))
                    Button { planSheet = .ask } label: {
                        CenteredLabel("Ask AI", systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Color(hex: 0x6D5DF6), height: 44))
                }
            }
            .card()
        }
        .staggeredAppear(9)
    }
}

/// Body weight trend and your latest lifts, with a link to the Progress tab.
private struct ProgressPreview: View {
    let data: HomeData
    let open: () -> Void

    var body: some View {
        let lifts = data.recentLifts
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Progress").font(.title3.bold())
                Spacer()
                Button("View all", action: open).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 14) {
                weightRow
                if !lifts.isEmpty {
                    Divider()
                    ForEach(lifts) { l in
                        HStack(spacing: 12) {
                            IconBadge(systemName: "dumbbell.fill", tint: .blue, size: 34)
                            Text(l.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text("\(formatWeight(l.weight)) \(Units.unit)").font(.subheadline.bold().monospacedDigit())
                            if l.change != 0 {
                                DeltaChip(text: "\(formatWeight(abs(l.change)))", up: l.change > 0,
                                          good: isImprovement(l.change, for: l.exercise))
                            }
                        }
                    }
                } else {
                    Text("Log a workout to see your lifts climb here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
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
                    LineMark(x: .value("Date", b.date), y: .value("lb", Units.show(b.weight)))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Color.pink)
                    AreaMark(x: .value("Date", b.date), yStart: .value("lb", floorY), yEnd: .value("lb", Units.show(b.weight)))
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

    var body: some View {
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
                invite(title: "Train with friends",
                       detail: "Compare workouts, PRs, streaks, food and water each week, and cheer each other on.",
                       button: "Start sharing", systemImage: "person.2.wave.2.fill") { showJoin = true }
            } else {
                if !incoming.isEmpty { requestsCard }
                if accepted.isEmpty {
                    invite(title: "Add your first friend",
                           detail: "Share your code or add theirs to see who trains most this week.",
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
        .task { await store.refresh() }
        .sheet(isPresented: $showJoin) {
            JoinFriendsSheet(defaultName: person.name) { name, w, b, f in
                Task { await store.join(name: name, workouts: w, body: b, food: f); await store.refresh() }
            }
        }
        .alert("Add a friend", isPresented: $showAdd) {
            TextField("Friend code", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Add") { Task { addResult = await store.add(code: code) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Ask your friend for the 6-letter code on their Home screen.")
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
            if chevron {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, r.recap.isMe ? 6 : 0)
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
            Text("\(Int(min(fraction, 9.99) * 100))%").monospacedDigit()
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
                NavigationLink("See all") { FeedView(store: store) }
                    .font(.subheadline.weight(.semibold))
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

    // MARK: Code, add, privacy, invite

    private var actionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let me = store.me {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your friend code").font(.caption).foregroundStyle(.secondary)
                        Text(me.invite_code).font(.title3.bold().monospaced())
                    }
                    Spacer()
                    ShareLink(item: "Add me on Gym Log! My friend code is \(me.invite_code)") {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).frame(height: 34)
                            .background(Design.tileFill, in: Capsule())
                    }
                }
            }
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
