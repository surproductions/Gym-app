import SwiftUI
import SwiftData

// MARK: - Calorie balance: eaten minus burned
//
// Positive means you ate more than you burned (a surplus, which tends to add weight); negative means you burned
// more than you ate (a deficit, which tends to take weight off). Burned = calories at rest (from height, age, sex and
// weight) plus movement: Apple Health's active calories when it's connected, otherwise an estimate from everyday
// activity and logged gym workouts.

struct CalorieBalance {
    struct Period {
        var eaten: Double = 0
        var burned: Double = 0
        /// Days that counted (a meal log big enough to be a real day of eating).
        var days = 0
        var balance: Double { eaten - burned }
        var perDay: Double { days == 0 ? 0 : balance / Double(days) }
        /// About 3,500 kcal per pound of body weight.
        var pounds: Double { balance / 3500 }
    }

    /// A past day with less than this logged is probably not fully logged, so it's left out rather than counted as
    /// a huge deficit.
    static let minLoggedKcal: Double = 400
    static let sixMonths = 182

    let person: Person
    let foods: [FoodEntry]
    let sessions: [Session]
    let bodyWeight: Double?
    /// Apple Health active calories by start of day; nil when Health isn't connected.
    let activeByDay: [Date: Double]?
    var now: Date = .now
    private let cal = Calendar.current

    /// Calories burned at rest over a whole day.
    var restingPerDay: Double {
        let bw = bodyWeight ?? person.goalWeight ?? 160
        if let h = person.height, h > 0, let age = person.age {
            return TargetMath.restingCalories(weightLb: bw, heightIn: h, age: age, sex: person.sexChoice)
        }
        // Without height and age, roughly 10.5 kcal per pound at rest.
        return bw * 10.5
    }

    var usesHealth: Bool { activeByDay != nil }

    private var eatenByDay: [Date: Double] {
        var out: [Date: Double] = [:]
        for f in foods { out[cal.startOfDay(for: f.date), default: 0] += f.calories }
        return out
    }

    private var gymMinutesByDay: [Date: Double] {
        var out: [Date: Double] = [:]
        for s in sessions where s.isFinished {
            out[cal.startOfDay(for: s.startedAt), default: 0] += s.duration / 60
        }
        return out
    }

    /// Burned on `day` (the part of today so far, for today).
    func burned(on day: Date, gym: [Date: Double]) -> Double {
        let start = cal.startOfDay(for: day)
        let isToday = cal.isDate(start, inSameDayAs: now)
        let fraction = isToday ? min(1, max(0, now.timeIntervalSince(start) / 86_400)) : 1
        let resting = restingPerDay * fraction
        // A day Apple Health has nothing for (no permission to read it, or the Watch wasn't worn) gets the estimate:
        // nobody burns only what they do lying still.
        if let active = activeByDay?[start], active > 0 { return resting + active }
        // Everyday walking around (about 20% on top of rest) plus lifting at about 5 kcal a minute.
        return resting * 1.2 + (gym[start] ?? 0) * 5
    }

    /// Today so far: everything eaten against what's been burned up to now.
    var today: Period {
        let start = cal.startOfDay(for: now)
        let eaten = eatenByDay[start] ?? 0
        return Period(eaten: eaten, burned: burned(on: start, gym: gymMinutesByDay), days: 1)
    }

    /// The last `days` days including today, counting only days with meals logged (today always counts).
    func period(days: Int) -> Period {
        let eaten = eatenByDay, gym = gymMinutesByDay
        let today = cal.startOfDay(for: now)
        var p = Period()
        for i in 0..<days {
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            let ate = eaten[d] ?? 0
            if i > 0 && ate < Self.minLoggedKcal { continue }
            p.eaten += ate
            p.burned += burned(on: d, gym: gym)
            p.days += 1
        }
        return p
    }

    /// Each of the last `days` days, oldest first, with its balance (nil for a day without a real meal log).
    func daily(days: Int) -> [(day: Date, balance: Double?)] {
        let eaten = eatenByDay, gym = gymMinutesByDay
        let today = cal.startOfDay(for: now)
        return (0..<days).reversed().compactMap { i in
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { return nil }
            let ate = eaten[d] ?? 0
            if i > 0 && ate < Self.minLoggedKcal { return (d, nil) }
            if i == 0 && ate == 0 { return (d, nil) }
            return (d, ate - burned(on: d, gym: gym))
        }
    }

    var week: Period { period(days: 7) }
    var sixMonths: Period { period(days: Self.sixMonths) }
}

// MARK: - The card

struct CalorieBalanceCard: View {
    let balance: CalorieBalance
    @State private var range: Range = .today

    enum Range: String, CaseIterable, Identifiable {
        case today = "Today", week = "This week", sixMonths = "6 months"
        var id: String { rawValue }
    }

    private var period: CalorieBalance.Period {
        switch range {
        case .today: return balance.today
        case .week: return balance.week
        case .sixMonths: return balance.sixMonths
        }
    }

    static func signed(_ v: Double) -> String {
        let n = Int(v.rounded())
        let s = abs(n).formatted(.number.grouping(.automatic))
        return n > 0 ? "+\(s)" : n < 0 ? "−\(s)" : "0"
    }

    private var tint: Color { period.balance > 0 ? .orange : .green }

    var body: some View {
        let p = period
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Calorie balance", systemImage: "plusminus.circle.fill", tint: tint,
                       trailing: balance.usesHealth ? "With Apple Health" : "Estimated")
            Picker("Range", selection: $range) {
                ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            if p.days == 0 || (range != .today && p.eaten == 0) {
                Text("Log meals for a few days to see your balance here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Self.signed(p.balance))
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(tint)
                        .contentTransition(.numericText())
                    Text("kcal").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Text(p.balance > 0 ? "Surplus" : p.balance < 0 ? "Deficit" : "Even")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(tint.opacity(0.15), in: Capsule())
                        .foregroundStyle(tint)
                }
                BalanceStatRow(eaten: p.eaten, burned: p.burned, perDay: range == .today ? nil : p.perDay)
                if range == .week {
                    WeekBalanceBars(days: balance.daily(days: 7))
                }
                Text(caption(p))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(Design.spring, value: range)
    }

    private func caption(_ p: CalorieBalance.Period) -> String {
        let lb = abs(p.pounds)
        let amount = String(format: "%.1f \(Units.unit)", Units.show(lb))
        switch range {
        case .today:
            return p.balance > 0
                ? "So far today you've eaten more than you've burned."
                : "So far today you've burned more than you've eaten."
        case .week, .sixMonths:
            let days = p.days == 1 ? "1 day" : "\(p.days) days"
            let direction = p.balance > 0 ? "gained" : "lost"
            return "Over \(days) with meals logged, about \(amount) \(direction) from food vs. burn. Plus means you ate more than you burned; minus means you burned more than you ate."
        }
    }
}

/// Eaten, burned and (for a week or more) per day, each as a small tile with its icon, number and name on one
/// center line, so a number of any length (0 or 401,234) sits centered under its icon.
struct BalanceStatRow: View {
    let eaten: Double
    let burned: Double
    var perDay: Double? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            tile("Eaten", Int(eaten.rounded()).formatted(), "fork.knife", .orange)
            tile("Burned", Int(burned.rounded()).formatted(), "flame.fill", .pink)
            if let perDay {
                tile("Per day", CalorieBalanceCard.signed(perDay), "calendar", .blue)
            }
        }
    }

    private func tile(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(height: 20)
            Text(value)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The last 7 days as bars around a zero line: deficit days (green) below, surplus days (orange) above.
struct WeekBalanceBars: View {
    let days: [(day: Date, balance: Double?)]
    @State private var shown = false

    var body: some View {
        let peak = max(300, days.compactMap { $0.balance.map(abs) }.max() ?? 300)
        let half: CGFloat = 38
        HStack(alignment: .center, spacing: 8) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                VStack(spacing: 4) {
                    ZStack {
                        Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
                        if let b = d.balance {
                            let h = max(4, CGFloat(abs(b) / peak) * half) * (shown ? 1 : 0.05)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(b > 0 ? Color.orange : Color.green)
                                .frame(width: 16, height: h)
                                .offset(y: b > 0 ? -h / 2 : h / 2)
                        }
                    }
                    .frame(height: half * 2)
                    Text(d.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Calendar.current.isDateInToday(d.day) ? Color.primary : Color.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.85).delay(0.1)) { shown = true } }
        .accessibilityLabel("Calorie balance for each of the last 7 days")
    }
}

/// Everything the card needs, gathered for the active person (used on Home and Food).
struct CalorieBalanceLoader: View {
    let person: Person
    var plain = false
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @Query(sort: \Session.startedAt) private var sessions: [Session]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @State private var health = HealthStore.shared
    @AppStorage(HealthSettings.onKey) private var healthOn = false

    init(person: Person, plain: Bool = false) {
        self.person = person
        self.plain = plain
        let id = person.id
        let since = Calendar.current.date(byAdding: .day, value: -(CalorieBalance.sixMonths + 1), to: .now) ?? .distantPast
        _foods = Query(filter: #Predicate<FoodEntry> { $0.personID == id && $0.date >= since }, sort: \FoodEntry.date)
        _sessions = Query(filter: #Predicate<Session> { $0.personID == id && $0.startedAt >= since }, sort: \Session.startedAt)
        _bodyWeights = Query(filter: #Predicate<BodyWeight> { $0.personID == id }, sort: \BodyWeight.date)
    }

    var body: some View {
        let _ = DayClock.shared.day   // redraws on a new day
        let useHealth = healthOn && health.available && !health.activeKcalByDay.isEmpty
        let card = CalorieBalanceCard(balance: CalorieBalance(person: person, foods: foods, sessions: sessions,
                                                              bodyWeight: bodyWeights.last?.weight,
                                                              activeByDay: useHealth ? health.activeKcalByDay : nil))
        if plain {
            card
        } else {
            card.card()
        }
    }
}

// MARK: - Which sections each tab shows

/// The sections of Home, Progress and Food that can be shown or hidden in Settings → Customize tabs.
enum AppSection: String, CaseIterable, Identifiable {
    case homeUpNext, homeFriends, homeGoals, homeWeek, homeProgress, homeBalance
    case progressTrends, progressStrength, progressBodyWeight, progressCheckIn, progressVolume, progressRecords, progressLifts
    case foodGoals, foodWater, foodCalories, foodBalance, foodActivity, foodQuickAdd, foodWeekChart

    var id: String { rawValue }

    enum Tab: String, CaseIterable, Identifiable {
        case home = "Home", progress = "Progress", food = "Food & Water"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .progress: return "chart.line.uptrend.xyaxis"
            case .food: return "fork.knife"
            }
        }
    }

    var tab: Tab {
        switch self {
        case .homeGoals, .homeUpNext, .homeFriends, .homeWeek, .homeProgress, .homeBalance: return .home
        case .progressTrends, .progressStrength, .progressBodyWeight, .progressCheckIn, .progressVolume, .progressRecords, .progressLifts: return .progress
        default: return .food
        }
    }

    var title: String {
        switch self {
        case .homeGoals: return "Today (calories, protein, water)"
        case .homeUpNext: return "Up next"
        case .homeFriends: return "Friends"
        case .homeWeek: return "This week"
        case .homeProgress: return "Body weight chart"
        case .homeBalance: return "Calorie balance"
        case .progressTrends: return "Trends"
        case .progressStrength: return "Strength (1-rep max)"
        case .progressBodyWeight: return "Body weight"
        case .progressCheckIn: return "AI weekly check-in"
        case .progressVolume: return "Sets per muscle"
        case .progressRecords: return "Personal records"
        case .progressLifts: return "Lifts by day"
        case .foodGoals: return "Daily goals"
        case .foodWater: return "Water"
        case .foodCalories: return "Calories and macros"
        case .foodBalance: return "Calorie balance"
        case .foodActivity: return "Activity (Apple Health)"
        case .foodQuickAdd: return "Quick add"
        case .foodWeekChart: return "Last 7 days chart"
        }
    }

    var icon: String {
        switch self {
        case .homeGoals, .foodGoals: return "checklist"
        case .homeUpNext: return "play.fill"
        case .homeFriends: return "person.2.fill"
        case .homeWeek: return "calendar"
        case .homeProgress, .progressBodyWeight: return "scalemass.fill"
        case .homeBalance, .foodBalance: return "plusminus.circle.fill"
        case .progressTrends: return "chart.line.uptrend.xyaxis"
        case .progressStrength: return "bolt.fill"
        case .progressCheckIn: return "sparkles"
        case .progressVolume: return "chart.bar.fill"
        case .progressRecords: return "trophy.fill"
        case .progressLifts: return "dumbbell.fill"
        case .foodWater: return "drop.fill"
        case .foodCalories: return "flame.fill"
        case .foodActivity: return "heart.fill"
        case .foodQuickAdd: return "star.fill"
        case .foodWeekChart: return "chart.bar.xaxis"
        }
    }

    /// Calorie balance starts hidden on Home (it's on the Food tab), and Food's goals checklist (Home's rings show
    /// the same); everything else starts shown.
    var shownByDefault: Bool { self != .homeBalance && self != .foodGoals }
}

enum SectionPrefs {
    static let key = "sectionPrefs"

    /// Stored as "id=1,id=0" for sections changed from their default.
    static func parse(_ raw: String) -> [String: Bool] {
        var out: [String: Bool] = [:]
        for part in raw.split(separator: ",") {
            let kv = part.split(separator: "=")
            if kv.count == 2 { out[String(kv[0])] = kv[1] == "1" }
        }
        return out
    }

    static func isOn(_ s: AppSection, in raw: String) -> Bool { parse(raw)[s.rawValue] ?? s.shownByDefault }

    static func setting(_ s: AppSection, on: Bool, in raw: String) -> String {
        var map = parse(raw)
        map[s.rawValue] = on == s.shownByDefault ? nil : on
        return map.keys.sorted().map { "\($0)=\(map[$0]! ? 1 : 0)" }.joined(separator: ",")
    }
}

/// Settings → Customize tabs: a switch for each section.
struct TabSectionsView: View {
    @AppStorage(SectionPrefs.key) private var raw = ""

    var body: some View {
        Form {
            ForEach(AppSection.Tab.allCases) { tab in
                Section {
                    ForEach(AppSection.allCases.filter { $0.tab == tab }) { s in
                        Toggle(isOn: Binding(get: { SectionPrefs.isOn(s, in: raw) },
                                             set: { raw = SectionPrefs.setting(s, on: $0, in: raw) })) {
                            Label(s.title, systemImage: s.icon)
                        }
                    }
                } header: {
                    Label(tab.rawValue, systemImage: tab.icon)
                }
            }
            Section {
                Button("Show the usual sections") { withAnimation { raw = "" } }
                    .disabled(raw.isEmpty)
            } footer: {
                Text("Turn sections off to keep a tab simple, or on to see more. Logging buttons and today's meals always show.")
            }
        }
        .labelStyle(BadgeLabelStyle())
        .cleanSections()
        .navigationTitle("Customize tabs")
        .navigationBarTitleDisplayMode(.inline)
        .themedBackground()
    }
}
