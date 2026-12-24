import SwiftUI
import SwiftData
import Charts

struct LiftPoint: Identifiable {
    let date: Date
    /// Below zero is help, on charts that go from assisted to added weight.
    let weight: Double
    var load: LoadKind = .weight
    var id: Date { date }

    /// Every point is help, so the line going down is progress.
    static func lessIsBetter(_ points: [LiftPoint]) -> Bool {
        points.contains { $0.load == .assisted && $0.weight > 0 }
    }

    var text: String { loadText(abs(weight), load) }

    /// An exercise's log as chart points. Bodyweight moves done both ways go on one line, help below zero and added
    /// weight above it, so going from 40 lb of help to a belt keeps climbing. A plain weight (a pulldown's stack) has
    /// its own scale, so only entries like the exercise is now are kept.
    static func series(_ days: [(date: Date, weight: Double, load: LoadKind)], now: LoadKind) -> [LiftPoint] {
        let same = days.filter { ($0.load == .weight) == (now == .weight) }
        let help = same.contains { $0.load == .assisted && $0.weight > 0 }
        let extra = same.contains { $0.load == .added && $0.weight > 0 }
        return same.map {
            LiftPoint(date: $0.date, weight: help && extra && $0.load == .assisted ? -$0.weight : $0.weight, load: $0.load)
        }
        .sorted { $0.date < $1.date }
    }
}

/// Progress tab: body weight toward the goal, personal records, then every lift with its trend.
struct LiftsView: View {
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \WeightEntry.date) private var entries: [WeightEntry]
    @Query(sort: \SetEntry.date) private var sets: [SetEntry]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @Query private var sessions: [Session]
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @Query(sort: \WaterEntry.date) private var water: [WaterEntry]
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage(SectionPrefs.key) private var sectionPrefs = ""

    private var person: Person? {
        people.first { $0.id.uuidString == activePersonID } ?? people.first
    }

    /// Every exercise's chart points, one per day (the weight logged that day), worked out in one pass over the
    /// weight log. Looked up per exercise it read the whole log again for each of the program's and past
    /// exercises, over a hundred times per redraw, and the tab redraws as each set is logged.
    private func pointsByExercise() -> [String: [LiftPoint]] {
        guard let p = person else { return [:] }
        let cal = Calendar.current
        var byExercise: [String: [Date: WeightEntry]] = [:]
        for e in entries where e.personID == p.id {
            byExercise[e.exerciseID, default: [:]][cal.startOfDay(for: e.date)] = e   // sorted: the day's last wins
        }
        let known = Dictionary(Program.allExercises.map { ($0.id, $0.done(by: p.id)) }, uniquingKeysWith: { a, _ in a })
        var out: [String: [LiftPoint]] = [:]
        for (id, days) in byExercise {
            guard let ex = known[id] else { continue }
            out[id] = LiftPoint.series(days.map { (date: $0.key, weight: $0.value.weight, load: $0.value.load(in: ex)) },
                                       now: ex.load)
        }
        return out
    }

    /// Swaps and retired exercises that have history.
    private func otherExercises(_ points: [String: [LiftPoint]]) -> [Exercise] {
        let programIDs = Set(Program.days.flatMap(\.exercises).map(\.id))
        return Program.allExercises.filter { !programIDs.contains($0.id) && !(points[$0.id] ?? []).isEmpty }
    }

    // This person's data, worked out outside `body` so the compiler can type-check `body` quickly
    // (many inline filter closures in one expression made it time out before).
    private var personID: UUID? { person?.id }
    private var mySets: [SetEntry] { sets.filter { $0.personID == personID } }
    private var mySessions: [Session] { sessions.filter { $0.personID == personID } }
    private var myWeights: [WeightEntry] { entries.filter { $0.personID == personID } }
    private var myBodyWeights: [BodyWeight] { bodyWeights.filter { $0.personID == personID } }
    private var myFoods: [FoodEntry] { foods.filter { $0.personID == personID } }
    private var myWater: [WaterEntry] { water.filter { $0.personID == personID } }

    var body: some View {
        let _ = DayClock.shared.day   // redraws on a new day
        NavigationStack {
            List {
                if people.count > 1 {
                    Section { PersonPicker() }
                }
                if let p = person {
                    personSections(p)
                }
                // Every exercise, by day, with its chart.
                if on(.progressLifts) {
                    let points = pointsByExercise()
                    let others = otherExercises(points)
                    ForEach(Program.days) { day in
                        Section(day.title) {
                            ForEach(day.exercises) { ex in
                                let pts = points[ex.id] ?? []
                                NavigationLink {
                                    LiftDetailView(exercise: ex, color: day.color, points: pts)
                                } label: {
                                    LiftRow(exercise: ex, color: day.color, points: pts)
                                }
                            }
                        }
                    }
                    if !others.isEmpty {
                        Section("Swaps & past exercises") {
                            ForEach(others) { ex in
                                let pts = points[ex.id] ?? []
                                NavigationLink {
                                    LiftDetailView(exercise: ex, color: .gray, points: pts)
                                } label: {
                                    LiftRow(exercise: ex, color: .gray, points: pts)
                                }
                            }
                        }
                    }
                }
            }
            .cleanSections()
            .navigationTitle("Progress")
            .profileToolbar()
            .themedBackground()
        }
    }

    @ViewBuilder
    private func personSections(_ p: Person) -> some View {
        let sets = mySets, sessions = mySessions, bodies = myBodyWeights
        if on(.progressTrends) {
            TrendsSection(person: p, sets: sets, sessions: sessions, bodyWeights: bodies)
        }
        if on(.progressStrength) {
            StrengthSection(person: p.id, sets: sets)
        }
        if on(.progressBodyWeight) {
            BodyWeightProgress(person: p, entries: bodies)
        }
        if on(.progressCheckIn) {
            CheckInSection(person: p, sets: sets, sessions: sessions, weights: myWeights,
                           bodyWeights: bodies, foods: myFoods, water: myWater)
        }
        if on(.progressVolume) {
            VolumeSection(sets: sets, sessions: sessions)
        }
        if on(.progressRecords) {
            PRSection(person: p.id, sets: sets)
        }
    }

    private func on(_ s: AppSection) -> Bool { SectionPrefs.isOn(s, in: sectionPrefs) }
}

// MARK: - Body weight toward the goal

struct BodyWeightProgress: View {
    let person: Person
    let entries: [BodyWeight]

    private var points: [LiftPoint] {
        let cal = Calendar.current
        var byDay: [Date: Double] = [:]
        for e in entries { byDay[cal.startOfDay(for: e.date)] = e.weight }
        return byDay.map { LiftPoint(date: $0.key, weight: $0.value) }.sorted { $0.date < $1.date }
    }

    /// Pounds per day from a least-squares line through the last 8 weeks.
    private var trend: (slope: Double, intercept: Double)? {
        guard let lastDate = points.last?.date,
              let cutoff = Calendar.current.date(byAdding: .day, value: -56, to: lastDate) else { return nil }
        let recent = points.filter { $0.date >= cutoff }
        guard recent.count >= 2, let first = recent.first?.date,
              lastDate.timeIntervalSince(first) >= 3 * 86_400 else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(first) / 86_400 }
        let ys = recent.map(\.weight)
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let sxx = zip(xs, xs).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - mx) }
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let slope = sxy / sxx
        // Express the line relative to the latest date so projections start from "now".
        let lastX = lastDate.timeIntervalSince(first) / 86_400
        return (slope, my + slope * (lastX - mx))
    }

    private var projectedDate: Date? {
        guard let goal = person.goalWeight, let t = trend, let lastDate = points.last?.date else { return nil }
        // Works for gaining (goal above, trending up) and losing (goal below, trending down).
        let gaining = goal > t.intercept
        guard (gaining && t.slope > 0.005) || (!gaining && t.slope < -0.005) else { return nil }
        let days = (goal - t.intercept) / t.slope
        guard days < 3 * 365 else { return nil }
        return lastDate.addingTimeInterval(days * 86_400)
    }

    var body: some View {
        Section {
            if points.isEmpty {
                HStack(spacing: 12) {
                    IconBadge(systemName: "scalemass.fill", tint: .pink, size: 40)
                    Text("Log your body weight to see your progress toward \(formatWeight(person.goalWeight ?? 160)) \(Units.unit) here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                summary
                chart
                    .frame(height: 200)
                    .padding(.vertical, 4)
            }
            LogWeightButton(person: person)
                .listRowSeparator(.hidden)
        } header: {
            Text("Body weight")
        } footer: {
            if !points.isEmpty, projectedDate == nil, person.goalWeight != nil {
                Text(trend == nil
                     ? "Log your weight a few times over at least 3 days to get a projected goal date."
                     : (person.goalWeight ?? 0) >= (points.last?.weight ?? 0)
                        ? "You're not trending up yet, so there's no projected date. Eat a bit more each day to start gaining."
                        : "You're not trending down yet, so there's no projected date. Eat a bit less each day to start losing.")
            }
        }
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Now").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("\(formatWeight(points.last?.weight)) \(Units.unit)").font(.title2.bold().monospacedDigit())
            }
            Spacer()
            if let t = trend {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Per week").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("\(t.slope >= 0 ? "+" : "−")\(String(format: "%.1f", Units.show(abs(t.slope * 7)))) \(Units.unit)")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(((person.goalWeight ?? 0) >= (points.last?.weight ?? 0)) == (t.slope > 0)
                                         ? Color.green : Color.secondary)
                }
                Spacer()
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text("Goal \(formatWeight(person.goalWeight ?? 160)) \(Units.unit)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if let d = projectedDate {
                    Text(d.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(.title3.bold())
                        .foregroundStyle(.green)
                } else {
                    Text("–").font(.title3.bold()).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Weight", Units.show(p.weight)), series: .value("Series", "Logged"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.blue)
                PointMark(x: .value("Date", p.date), y: .value("Weight", Units.show(p.weight)))
                    .foregroundStyle(.blue)
                    .symbolSize(p.id == points.last?.id ? 80 : 20)
            }
            if let d = projectedDate, let t = trend, let last = points.last {
                LineMark(x: .value("Date", last.date), y: .value("Weight", Units.show(t.intercept)), series: .value("Series", "Projection"))
                    .foregroundStyle(.green)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                LineMark(x: .value("Date", d), y: .value("Weight", Units.show(person.goalWeight ?? 160)), series: .value("Series", "Projection"))
                    .foregroundStyle(.green)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
            }
            if let goal = person.goalWeight {
                RuleMark(y: .value("Goal", Units.show(goal)))
                    .foregroundStyle(.green.opacity(0.5))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Goal").font(.caption2).foregroundStyle(.green)
                    }
            }
        }
        .chartYScale(domain: bodyDomain)
        .chartYAxisLabel(Units.unit)
    }

    private var bodyDomain: ClosedRange<Double> {
        let ws = (points.map(\.weight) + [person.goalWeight].compactMap { $0 }).map(Units.show)
        let lo = (ws.min() ?? 0) - 3, hi = (ws.max() ?? 0) + 3
        return max(0, lo)...hi
    }
}

// MARK: - Personal records

struct PRSection: View {
    let person: UUID
    let sets: [SetEntry]

    private struct PR: Identifiable {
        let exercise: Exercise
        let best: SetEntry
        var id: String { exercise.id }
    }

    private var records: [PR] {
        let byExercise = Dictionary(grouping: sets, by: \.exerciseID)
        return byExercise.compactMap { id, list -> PR? in
            guard let ex = Program.exercise(id)?.done(by: person) else { return nil }
            let best = list.max { a, b in (a.score(in: ex) ?? -1) < (b.score(in: ex) ?? -1) }
            return best.map { PR(exercise: ex, best: $0) }
        }
        .sorted { $0.best.date > $1.best.date }
    }

    var body: some View {
        let records = self.records
        if !records.isEmpty {
            Section {
                ForEach(records.prefix(8)) { r in
                    HStack(spacing: 12) {
                        IconBadge(systemName: "trophy.fill", tint: .yellow, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.exercise.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(r.best.date.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(r.exercise.isTimed
                                 ? "\(r.best.reps) s"
                                 : "\(formatWeight(r.best.weight)) × \(r.best.reps)")
                                .font(.subheadline.bold().monospacedDigit())
                            let kind = r.best.load(in: r.exercise)
                            if kind != .weight {
                                if r.best.weight > 0 {
                                    Text(kind == .assisted ? "assisted" : "added").font(.caption).foregroundStyle(.secondary)
                                }
                            } else if !r.exercise.isTimed && r.best.weight > 0 && r.best.reps > 1 {
                                Text("≈ \(formatWeight(estimatedMax(weight: r.best.weight, reps: r.best.reps).rounded())) \(Units.unit) max")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Personal records")
            } footer: {
                Text("Best set per exercise. Sets with different reps are compared by estimated one-rep max; for bodyweight moves, less help or more added weight wins.")
            }
        }
    }
}

struct LiftRow: View {
    let exercise: Exercise
    let color: Color
    let points: [LiftPoint]

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: exercise.isTimed ? "stopwatch.fill" : "dumbbell.fill", tint: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let last = points.last {
                    HStack(spacing: 6) {
                        Text(last.text)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if let first = points.first, last.weight != first.weight {
                            let diff = last.weight - first.weight
                            Text("\(diff > 0 ? "▲ +" : "▼ −")\(formatWeight(abs(diff)))")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle((diff < 0) == LiftPoint.lessIsBetter(points) ? Color.green : Color.red)
                        }
                    }
                } else {
                    Text("Not logged yet").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if points.count >= 2 {
                Chart(points) { p in
                    LineMark(x: .value("Date", p.date), y: .value("Weight", Units.show(p.weight)))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(color)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: yDomain(points, pad: 0.15))
                .frame(width: 72, height: 30)
                .accessibilityHidden(true)
            }
        }
    }
}

struct LiftDetailView: View {
    let exercise: Exercise
    let color: Color
    let points: [LiftPoint]

    var body: some View {
        List {
            if points.isEmpty {
                Section {
                    Text("Log a weight for this exercise on the Workout tab and your progress chart will show up here.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    let floorY = yDomain(points, pad: 0.25).lowerBound
                    Chart(points) { p in
                        AreaMark(x: .value("Date", p.date), yStart: .value("Weight", floorY), yEnd: .value("Weight", Units.show(p.weight)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(color.opacity(0.15))
                        LineMark(x: .value("Date", p.date), y: .value("Weight", Units.show(p.weight)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: 3))
                        PointMark(x: .value("Date", p.date), y: .value("Weight", Units.show(p.weight)))
                            .foregroundStyle(color)
                            .symbolSize(p.id == points.last?.id ? 90 : 30)
                    }
                    .chartYScale(domain: yDomain(points, pad: 0.25))
                    .chartYAxisLabel(Units.unit)
                    .frame(height: 240)
                    .padding(.vertical, 8)
                }

                Section {
                    statsGrid
                }

                Section("History") {
                    ForEach(Array(newestFirst.enumerated()), id: \.element.id) { i, p in
                        let older: LiftPoint? = i + 1 < newestFirst.count ? newestFirst[i + 1] : nil
                        HStack {
                            Text(p.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            Spacer()
                            if let older, p.weight != older.weight {
                                let d = p.weight - older.weight
                                Text("\(d > 0 ? "+" : "−")\(formatWeight(abs(d)))")
                                    .font(.caption.bold())
                                    .foregroundStyle((d < 0) == LiftPoint.lessIsBetter(points) ? Color.green : Color.red)
                            }
                            Text(p.text)
                                .monospacedDigit()
                                .bold()
                        }
                    }
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var newestFirst: [LiftPoint] { Array(points.reversed()) }

    private var statsGrid: some View {
        let less = LiftPoint.lessIsBetter(points)
        let best = points.max { less ? $0.weight > $1.weight : $0.weight < $1.weight }
        let change = (points.last?.weight ?? 0) - (points.first?.weight ?? 0)
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            stat("Started", points.first?.text ?? "–")
            stat("Now", points.last?.text ?? "–")
            stat("Best", best?.text ?? "–")
            stat("Change", change == 0 ? "0 \(Units.unit)" : "\(change > 0 ? "+" : "−")\(formatWeight(abs(change))) \(Units.unit)",
                 tint: change == 0 ? .primary : ((change < 0) == LiftPoint.lessIsBetter(points) ? .green : .red))
        }
        .padding(.vertical, 4)
    }

    private func stat(_ label: String, _ value: String, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold().monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Y range with some breathing room so a flat line isn't stuck to an edge.
func yDomain(_ points: [LiftPoint], pad: Double) -> ClosedRange<Double> {
    let ws = points.map { Units.show($0.weight) }
    let lo = ws.min() ?? 0, hi = ws.max() ?? 0
    let span = max(hi - lo, max(10, hi * 0.1))
    let bottom = lo - span * pad
    // Only charts with help below zero go under it.
    return (lo < 0 ? bottom : max(0, bottom))...(hi + span * pad)
}


// MARK: - Strength (estimated 1-rep max)

/// One clean line per lift: the best estimated 1-rep max each day it was trained, with a switch between your
/// most-trained lifts and the change over the range.
struct StrengthSection: View {
    let person: UUID
    let sets: [SetEntry]
    @State private var pickedID: String?
    @State private var months = 3

    private struct Point: Identifiable {
        let day: Date
        let value: Double
        var id: Date { day }
    }

    /// Weighted lifts you've logged most often (up to 5).
    private var lifts: [Exercise] {
        let counts = Dictionary(grouping: sets.filter { $0.weight > 0 }, by: \.exerciseID).mapValues(\.count)
        // Ties go by id, so the lift shown first doesn't change from one redraw to the next.
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .compactMap { Program.exercise($0.key)?.done(by: person) }
            .filter { !$0.isTimed && !$0.isAssisted }
            .prefix(5).map { $0 }
    }

    private func points(_ ex: Exercise) -> [Point] {
        let cal = Calendar.current
        let start = cal.date(byAdding: .month, value: -months, to: .now) ?? .distantPast
        let mine = sets.filter {
            $0.exerciseID == ex.id && $0.weight > 0 && $0.date >= start && $0.load(in: ex) == ex.load
        }
        let byDay = Dictionary(grouping: mine) { cal.startOfDay(for: $0.date) }
        return byDay.map { day, list in
            Point(day: day, value: Units.show(list.map { estimatedMax(weight: $0.weight, reps: $0.reps) }.max() ?? 0))
        }
        .sorted { $0.day < $1.day }
    }

    var body: some View {
        let all = lifts
        if let ex = all.first(where: { $0.id == pickedID }) ?? all.first {
            let pts = points(ex)
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    // The range stays here even when a range has no sets, so you can always switch back.
                    HStack {
                        // The lift's name on one line with a chevron; tapping lists your top lifts.
                        Menu {
                            Picker("Lift", selection: Binding(get: { ex.id }, set: { pickedID = $0 })) {
                                ForEach(all, id: \.id) { Text($0.name).tag($0.id) }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(ex.name).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold))
                            }
                        }
                        .accessibilityLabel("Lift: \(ex.name)")
                        Spacer(minLength: 8)
                        Picker("Range", selection: $months) {
                            Text("1M").tag(1); Text("3M").tag(3); Text("1Y").tag(12)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 132)
                    }
                    if let last = pts.last {
                        let change = last.value - (pts.first?.value ?? last.value)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(formatShown(last.value)).font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                                .contentTransition(.numericText(value: last.value))
                            Text(Units.unit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            if abs(change) >= 0.5 {
                                Text("\(change > 0 ? "+" : "−")\(formatShown(abs(change)))")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(change > 0 ? .green : .red)
                            }
                        }
                    }
                    if pts.count >= 2 {
                        Chart(pts) { p in
                            AreaMark(x: .value("Day", p.day), yStart: .value(Units.unit, yDomain(pts).lowerBound),
                                     yEnd: .value(Units.unit, p.value))
                                .interpolationMethod(.monotone)
                                .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.3), .clear],
                                                                startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Day", p.day), y: .value(Units.unit, p.value))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            if p.id == pts.last?.id {
                                PointMark(x: .value("Day", p.day), y: .value(Units.unit, p.value)).symbolSize(70)
                            }
                        }
                        .chartYScale(domain: yDomain(pts))
                        // Labels kept inside the chart, so the last date isn't cut to one letter.
                        .chartXAxis {
                            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 4)) { _ in
                                AxisGridLine()
                                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            }
                        }
                        .frame(height: 160)
                        .animation(Design.spring, value: months)
                        .animation(Design.spring, value: ex.id)
                    } else {
                        Text(pts.isEmpty ? "No \(ex.name) in this range yet. Try a longer range."
                                         : "Log \(ex.name) on a couple of days to see your strength line.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Strength")
            } footer: {
                Text("Estimated 1-rep max: what your best set that day says you could lift once.")
            }
        }
    }

    private func yDomain(_ pts: [Point]) -> ClosedRange<Double> {
        let v = pts.map(\.value)
        let lo = v.min() ?? 0, hi = v.max() ?? 1
        let pad = max(2, (hi - lo) * 0.2)
        return (lo - pad)...(hi + pad)
    }

    private func formatShown(_ v: Double) -> String {
        v.rounded() == v ? "\(Int(v))" : String(format: "%.1f", v)
    }
}
