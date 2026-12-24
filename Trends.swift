import Charts
import SwiftUI

// MARK: - Food tab: 7-day score

/// A 0–100 score for the last 7 full days (water, protein, calories and gym days), compared with the 7 before.
struct WeekScoreCard: View {
    let person: Person
    let water: [WaterEntry]
    let foods: [FoodEntry]
    let sessions: [Session]
    let bodyWeight: Double?
    let calorieTarget: Double
    let proteinTarget: Double

    /// One day's score, or nil when nothing at all was logged that day.
    private func dayScore(_ d: Date) -> Double? {
        let cal = Calendar.current
        let dayFoods = foods.filter { cal.isDate($0.date, inSameDayAs: d) }
        let oz = Goals.ounces(on: d, water)
        let trained = sessions.contains { $0.isFinished && cal.isDate($0.startedAt, inSameDayAs: d) }
        guard !dayFoods.isEmpty || oz > 0 || trained else { return nil }
        let kcal = dayFoods.reduce(0) { $0 + $1.calories }
        let protein = dayFoods.reduce(0) { $0 + $1.protein }
        let waterGoal: Double = max(1, Goals.waterGoal(person: person, bodyWeight: bodyWeight, on: d))
        var parts: [Double] = []
        parts.append(min(1.0, oz / waterGoal))
        parts.append(min(1.0, protein / max(1.0, proteinTarget)))
        parts.append(min(1.0, kcal / max(1.0, calorieTarget * 0.95)))
        if Goals.isTrainingDay(d) || trained { parts.append(trained ? 1 : 0) }
        return parts.reduce(0, +) / Double(parts.count) * 100
    }

    /// Average over 7 days, starting `from` days ago (1 = yesterday).
    private func average(from start: Int) -> Double? {
        let cal = Calendar.current
        let scores = (start..<(start + 7)).compactMap { i -> Double? in
            guard let d = cal.date(byAdding: .day, value: -i, to: .now) else { return nil }
            return dayScore(d)
        }
        guard !scores.isEmpty else { return nil }
        return scores.reduce(0, +) / Double(scores.count)
    }

    private func scoreLabel(_ s: Double?) -> String {
        guard let s else { return "No score yet" }
        switch s {
        case 85...: return "Great"
        case 70..<85: return "Good"
        case 50..<70: return "Getting there"
        default: return "Needs work"
        }
    }

    private func scoreColor(_ s: Double?) -> Color {
        guard let s else { return .secondary }
        switch s {
        case 85...: return .green
        case 70..<85: return .teal
        case 50..<70: return .orange
        default: return .red
        }
    }

    var body: some View {
        let now = average(from: 1)
        let before = average(from: 8)
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                ScoreRing(progress: (now ?? 0) / 100, tint: scoreColor(now), lineWidth: 10)
                VStack(spacing: 0) {
                    Text(now.map { "\(Int($0.rounded()))" } ?? "–")
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: now ?? 0))
                    Text("of 100").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 6) {
                Text("YOUR 7-DAY SCORE").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(scoreLabel(now)).font(.title2.weight(.bold))
                if let now, let before {
                    let diff = now - before
                    if abs(diff) >= 1 {
                        HStack(spacing: 6) {
                            DeltaChip(text: "\(diff > 0 ? "+" : "−")\(Int(abs(diff).rounded())) pts", up: diff > 0, good: diff > 0)
                            Text("vs last week").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Same as last week").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(now == nil ? "Log water and meals today; your score starts tomorrow."
                                : "From water, protein, calories and gym days.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Progress tab: trends

enum TrendRange: String, CaseIterable, Hashable {
    case week = "Week", month = "Month", half = "6 Months"

    var days: Int {
        switch self {
        case .week: return 7
        case .month: return 30
        case .half: return 182
        }
    }

    var span: String {
        switch self {
        case .week: return "the last 7 days"
        case .month: return "the last 30 days"
        case .half: return "the last 6 months"
        }
    }

    var previous: String {
        switch self {
        case .week: return "the week before"
        case .month: return "the 30 days before"
        case .half: return "the 6 months before"
        }
    }
}

/// Week / Month / 6 Months: workouts, volume, sets, time, PRs and body weight against the period before,
/// a volume chart and a short summary.
struct TrendsSection: View {
    let person: Person
    let sets: [SetEntry]
    let sessions: [Session]
    let bodyWeights: [BodyWeight]
    @State private var range: TrendRange = .week
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    private struct Stats {
        var workouts = 0
        var sets = 0
        var volume = 0.0
        var avgMinutes = 0.0
        var prs = 0
        var weightChange: Double? = nil
    }

    private struct Bucket: Identifiable {
        let start: Date
        let volume: Double
        var id: Date { start }
    }

    /// A logged set as plain values, read from the database once per redraw. Reading the sets again for each
    /// exercise, period and chart bar was most of the Progress tab's time with months of history.
    private struct SetRow {
        let date: Date
        let exerciseID: String
        let weight: Double
        let reps: Int
        let load: LoadKind?

        func score(in ex: Exercise) -> Double? {
            comparableScore(weight: weight, reps: reps, load: load ?? ex.load, exercise: ex)
        }
    }

    private var accent: Color {
        let a = Theme.named(themeID).accent
        return a == .primary ? .blue : a
    }

    private func period(_ offset: Int) -> DateInterval {
        let cal = Calendar.current
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now)) ?? .now
        let end = cal.date(byAdding: .day, value: -range.days * offset, to: endOfToday) ?? endOfToday
        let start = cal.date(byAdding: .day, value: -range.days, to: end) ?? end
        return DateInterval(start: start, end: end)
    }

    private func volume(_ list: [SetRow], _ catalog: [String: Exercise]) -> Double {
        list.reduce(0) { total, e in
            guard let ex = catalog[e.exerciseID], !ex.isTimed, (e.load ?? ex.load) != .assisted else { return total }
            return total + e.weight * Double(e.reps)
        }
    }

    private func stats(_ p: DateInterval, _ catalog: [String: Exercise], _ rows: [SetRow],
                       _ byExercise: [String: [SetRow]]) -> Stats {
        var s = Stats()
        let cal = Calendar.current
        let finished = sessions.filter { $0.isFinished && p.contains($0.startedAt) }
        s.workouts = Set(finished.map { cal.startOfDay(for: $0.startedAt) }).count
        let durations = finished.map { min($0.duration, 4 * 3600) }
        s.avgMinutes = durations.isEmpty ? 0 : durations.reduce(0, +) / Double(durations.count) / 60
        let inPeriod = rows.filter { p.contains($0.date) }
        s.sets = inPeriod.count
        s.volume = volume(inPeriod, catalog)
        // PRs: exercises whose best set in the period beats every earlier set.
        for (id, list) in Dictionary(grouping: inPeriod, by: \.exerciseID) {
            guard let ex = catalog[id] else { continue }
            let before = (byExercise[id] ?? []).filter { $0.date < p.start }
                .compactMap { $0.score(in: ex) }.max()
            let best = list.compactMap { $0.score(in: ex) }.max() ?? 0
            if let before, best > before { s.prs += 1 }
        }
        // Body weight: the last reading in the period against the last one before it (or the first in it).
        let inW = bodyWeights.filter { p.contains($0.date) }.sorted { $0.date < $1.date }
        if let last = inW.last,
           let base = bodyWeights.filter({ $0.date < p.start }).max(by: { $0.date < $1.date }) ?? inW.first,
           base.date != last.date {
            s.weightChange = last.weight - base.weight
        }
        return s
    }

    /// The chart's bars: each day (or week, for 6 months) of the period with its volume, from one pass over the sets.
    private func buckets(_ catalog: [String: Exercise], _ rows: [SetRow]) -> [Bucket] {
        let cal = Calendar.current
        let p = period(0)
        let unit: Calendar.Component = range == .half ? .weekOfYear : .day
        var d = range == .half ? (cal.dateInterval(of: .weekOfYear, for: p.start)?.start ?? p.start) : p.start
        var starts: [Date] = []
        while d < p.end && starts.count < 40 {
            starts.append(d)
            d = cal.date(byAdding: unit, value: 1, to: d) ?? p.end
        }
        guard let first = starts.first else { return [] }
        var totals = [Double](repeating: 0, count: starts.count)
        for r in rows where r.date >= first && r.date < d {
            guard let ex = catalog[r.exerciseID], !ex.isTimed, (r.load ?? ex.load) != .assisted else { continue }
            // The last bar that starts at or before this set.
            var lo = 0, hi = starts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if starts[mid] <= r.date { lo = mid } else { hi = mid - 1 }
            }
            totals[lo] += r.weight * Double(r.reps)
        }
        return zip(starts, totals).map { Bucket(start: $0, volume: $1) }
    }

    /// "+1.2 lb", "−0.8 lb" or "–".
    private func weightText(_ change: Double?) -> String {
        guard let change else { return "–" }
        let sign = change >= 0 ? "+" : "−"
        return sign + String(format: "%.1f", Units.show(abs(change))) + " " + Units.unit
    }

    /// Is a body-weight change heading toward the goal?
    private func towardGoal(_ change: Double) -> Bool? {
        guard let goal = person.goalWeight, let latest = bodyWeights.max(by: { $0.date < $1.date })?.weight else { return nil }
        if goal > latest + 1 { return change > 0 }
        if goal < latest - 1 { return change < 0 }
        return abs(change) < 1
    }

    var body: some View {
        let catalog = Dictionary(Program.allExercises.map { ($0.id, $0.done(by: person.id)) }, uniquingKeysWith: { a, _ in a })
        let rows = sets.map { SetRow(date: $0.date, exerciseID: $0.exerciseID, weight: $0.weight, reps: $0.reps,
                                     load: $0.loadKind.flatMap(LoadKind.init(rawValue:))) }
        let byExercise = Dictionary(grouping: rows, by: \.exerciseID)
        let cur = stats(period(0), catalog, rows, byExercise)
        let prev = stats(period(1), catalog, rows, byExercise)
        Section {
            VStack(alignment: .leading, spacing: 14) {
                SegmentedPills(options: TrendRange.allCases.map { PillOption(value: $0, label: $0.rawValue) },
                               selection: $range)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    BentoStat(title: "Workouts", value: "\(cur.workouts)", systemImage: "figure.strengthtraining.traditional",
                              tint: accent, numeric: Double(cur.workouts)) {
                        countDelta(cur.workouts - prev.workouts)
                    }
                    .staggeredAppear(0)
                    BentoStat(title: "Volume", value: "\(compactNumber(Units.show(cur.volume))) \(Units.unit)", systemImage: "scalemass.fill",
                              tint: accent, numeric: cur.volume) {
                        percentDelta(cur.volume, prev.volume)
                    }
                    .staggeredAppear(1)
                    BentoStat(title: "Sets", value: "\(cur.sets)", systemImage: "checklist", tint: accent,
                              numeric: Double(cur.sets)) {
                        percentDelta(Double(cur.sets), Double(prev.sets))
                    }
                    .staggeredAppear(2)
                    BentoStat(title: "Avg workout", value: cur.avgMinutes > 0 ? "\(Int(cur.avgMinutes.rounded())) min" : "–",
                              systemImage: "clock.fill", tint: accent, numeric: cur.avgMinutes) {
                        minutesDelta(cur.avgMinutes, prev.avgMinutes)
                    }
                    .staggeredAppear(3)
                    BentoStat(title: "PRs", value: "\(cur.prs)", systemImage: "trophy.fill", tint: .yellow,
                              numeric: Double(cur.prs)) {
                        tileNote(cur.prs == 1 ? "new best" : "new bests")
                    }
                    .staggeredAppear(4)
                    BentoStat(title: "Body weight",
                              value: weightText(cur.weightChange),
                              systemImage: "figure", tint: .pink, numeric: cur.weightChange ?? 0) {
                        if let w = cur.weightChange, let good = towardGoal(w) {
                            Text(good ? "toward your goal" : "away from your goal")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(good ? Color.green : Color.orange)
                                .lineLimit(1)
                                .padding(.vertical, 3)
                        } else {
                            tileNote("log weight to track")
                        }
                    }
                    .staggeredAppear(5)
                }

                volumeChart(catalog, rows)

                summaryCard(cur, prev)
            }
            .padding(.vertical, 6)
            .animation(Design.spring, value: range)
        } header: {
            Text("Trends")
        }
    }

    /// A tile's last line when there's no change chip. As tall as the chip, so two tiles side by side match.
    private func tileNote(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.vertical, 3)
    }

    @ViewBuilder
    private func countDelta(_ diff: Int) -> some View {
        if diff == 0 {
            tileNote("same as before")
        } else {
            DeltaChip(text: "\(diff > 0 ? "+" : "−")\(abs(diff))", up: diff > 0, good: diff > 0)
        }
    }

    @ViewBuilder
    private func percentDelta(_ now: Double, _ before: Double) -> some View {
        if let pct = percentChange(now, before), abs(pct) >= 1 {
            DeltaChip(text: "\(pct > 0 ? "+" : "−")\(Int(abs(pct).rounded()))%", up: pct > 0, good: pct > 0)
        } else if now == 0 && before == 0 {
            tileNote("nothing logged")
        } else if before == 0 {
            tileNote("new this period")
        } else {
            tileNote("same as before")
        }
    }

    @ViewBuilder
    private func minutesDelta(_ now: Double, _ before: Double) -> some View {
        let diff = Int((now - before).rounded())
        if now == 0 || before == 0 || diff == 0 {
            tileNote(now == 0 ? "no workouts" : "same as before")
        } else {
            DeltaChip(text: "\(diff > 0 ? "+" : "−")\(abs(diff)) min", up: diff > 0)
        }
    }

    private func volumeChart(_ catalog: [String: Exercise], _ rows: [SetRow]) -> some View {
        let data = buckets(catalog, rows)
        let unit: Calendar.Component = range == .half ? .weekOfYear : .day
        return VStack(alignment: .leading, spacing: 8) {
            Text(range == .half ? "Volume per week" : "Volume per day")
                .font(.subheadline.weight(.semibold))
            Chart(data) { b in
                BarMark(x: .value("Date", b.start, unit: unit), y: .value("Volume", Units.show(b.volume)))
                    .foregroundStyle(accent.gradient)
                    .cornerRadius(4)
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) { Text(compactNumber(v)) }
                    }
                }
            }
            .frame(height: 150)
        }
        .padding(12)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: Design.tileCorner, style: .continuous))
    }

    private func summaryCard(_ c: Stats, _ p: Stats) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolBox(name: "sparkles", size: 16)
                .foregroundStyle(accent)
                .frame(width: 34, height: 34)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Trend summary").font(.subheadline.weight(.bold))
                Text(summary(c, p))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: Design.tileCorner, style: .continuous))
    }

    private func summary(_ c: Stats, _ p: Stats) -> String {
        if c.workouts == 0 && p.workouts == 0 && c.sets == 0 {
            return "No workouts in \(range.span) yet. Your trends fill in after a couple of sessions."
        }
        var parts: [String] = []
        var first = "You trained \(c.workouts) day\(c.workouts == 1 ? "" : "s") in \(range.span)"
        if c.workouts != p.workouts {
            first += ", \(abs(c.workouts - p.workouts)) \(c.workouts > p.workouts ? "more" : "fewer") than \(range.previous)"
        }
        parts.append(first + ".")
        if let pct = percentChange(c.volume, p.volume), abs(pct) >= 3 {
            let prs = c.prs > 0 ? " with \(c.prs) new PR\(c.prs == 1 ? "" : "s")" : ""
            parts.append("Volume is \(pct > 0 ? "up" : "down") \(Int(abs(pct).rounded()))%\(prs).")
        } else if c.prs > 0 {
            parts.append("\(c.prs) new PR\(c.prs == 1 ? "" : "s"). Nice work.")
        }
        if let w = c.weightChange, abs(w) >= 0.2 {
            let dir = towardGoal(w).map { $0 ? ", toward your goal" : ", away from your goal" } ?? ""
            parts.append("Body weight \(w > 0 ? "+" : "−")\(String(format: "%.1f", Units.show(abs(w)))) \(Units.unit)\(dir).")
        }
        return parts.joined(separator: " ")
    }
}
