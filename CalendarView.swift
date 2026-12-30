import Charts
import SwiftUI
import SwiftData
import UIKit

enum DayStatus {
    case full, partial, other, missed, none

    var color: Color {
        switch self {
        case .full: return .green
        case .partial: return .yellow
        case .other: return .blue
        case .missed: return .red
        case .none: return .clear
        }
    }
}

struct DayKey: Identifiable {
    let date: Date
    var id: Date { date }
}

struct CalendarView: View {
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \Session.startedAt) private var sessions: [Session]
    @Query(sort: \WaterEntry.date) private var water: [WaterEntry]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6" // Calendar weekdays: 1 = Sun … 7 = Sat
    @State private var month = Calendar.current.startOfMonth(for: .now)
    @State private var selected: DayKey?
    @State private var health = HealthStore.shared
    @AppStorage(HealthSettings.onKey) private var healthOn = false
    @AppStorage(HealthSettings.historyKey) private var showHealth = true

    private let cal = Calendar.current
    /// A bright water blue that reads in light and dark mode.
    static let waterDot = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.35, green: 0.85, blue: 1.0, alpha: 1)
        : UIColor(red: 0.10, green: 0.72, blue: 1.0, alpha: 1) })

    private var person: Person? {
        people.first { $0.id.uuidString == activePersonID } ?? people.first
    }

    private var trainingDays: Set<Int> {
        Set(trainingDaysRaw.split(separator: ",").compactMap { Int($0) })
    }

    /// What the grid, summary and stats look up for each day, worked out in one pass over the data. Looking each
    /// day up on its own scanned every session and water entry a few hundred times per redraw, which got slow with
    /// months of history (and the calendar redraws whenever a set is logged).
    private struct DayIndex {
        /// This person's finished workouts, oldest first.
        var finished: [Session] = []
        /// The same workouts by the start of their day.
        var byDay: [Date: [Session]] = [:]
        /// This person's water by the start of each day.
        var waterByDay: [Date: Double] = [:]
        var bodyWeight: Double?
        var trainingDays: Set<Int> = []
    }

    private func makeIndex() -> DayIndex {
        var ix = DayIndex()
        ix.trainingDays = trainingDays
        guard let p = person else { return ix }
        let id = p.id
        ix.finished = sessions.filter { $0.personID == id && $0.isFinished }
        for s in ix.finished { ix.byDay[cal.startOfDay(for: s.startedAt), default: []].append(s) }
        for w in water where w.personID == id { ix.waterByDay[cal.startOfDay(for: w.date), default: 0] += w.ounces }
        ix.bodyWeight = bodyWeights.last { $0.personID == id }?.weight
        return ix
    }

    private var healthApplies: Bool {
        guard let p = person, healthOn, showHealth else { return false }
        return HealthSettings.historyApplies(to: p.id)
    }

    private func healthWorkouts(on date: Date) -> [CardioItem] {
        healthApplies ? health.historyByDay[cal.startOfDay(for: date)] ?? [] : []
    }

    private func status(for date: Date, _ ix: DayIndex) -> DayStatus {
        let s = ix.byDay[cal.startOfDay(for: date)] ?? []
        if !s.isEmpty { return s.contains(where: \.isComplete) ? .full : .partial }
        if !healthWorkouts(on: date).isEmpty { return .other }
        guard let p = person else { return .none }
        let today = cal.startOfDay(for: .now)
        let firstDay = cal.startOfDay(for: min(p.createdAt, ix.finished.first?.startedAt ?? p.createdAt))
        if date < today, date >= firstDay, ix.trainingDays.contains(cal.component(.weekday, from: date)) {
            return .missed
        }
        return .none
    }

    private var daysInMonth: [Date] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        return range.map { cal.day($0 - 1, from: month) }
    }

    private var leadingBlanks: Int {
        (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
    }

    var body: some View {
        let _ = DayClock.shared.day   // redraws on a new day
        let ix = makeIndex()
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    PersonPicker()
                    summaryHero(ix).staggeredAppear(0)
                    VStack(spacing: 14) {
                        monthHeader
                        grid(ix)
                        legend
                    }
                    .card()
                    .staggeredAppear(1)
                    healthPrompt
                    stats(ix)
                    yearChart(ix)
                }
                .padding()
            }
            .navigationTitle("Calendar")
            .profileToolbar()
            .themedBackground(fallback: Color(.systemGroupedBackground))
            .task { await health.refresh() }
            // Showing this month when a new one begins: go along with it.
            .onChange(of: DayClock.shared.day) { old, new in
                if month == cal.startOfMonth(for: old) { month = cal.startOfMonth(for: new) }
            }
            .sheet(item: $selected) { key in
                if let p = person {
                    DayDetailSheet(date: key.date, person: p, healthWorkouts: healthWorkouts(on: key.date))
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }

    private var monthHeader: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.title3.bold())
                .contentTransition(.numericText())
            Spacer()
            monthButton("chevron.left", label: "Previous month") { shift(-1) }
            monthButton("chevron.right", label: "Next month") { shift(1) }
                .disabled(month >= cal.startOfMonth(for: .now))
        }
    }

    private func monthButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .frame(width: 36, height: 36)
                .background(Design.tileFill, in: Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    /// Days in a row on your training days (rest days don't break it; a missed training day does).
    private func streak(_ ix: DayIndex) -> Int {
        // Worked out from sets of days up front, so it stays quick however long the history is.
        let trained = Set(ix.byDay.keys).union(healthApplies ? Set(health.historyByDay.keys) : [])
        let today = cal.startOfDay(for: .now)
        let firstDay = cal.startOfDay(for: min(person?.createdAt ?? today, ix.finished.first?.startedAt ?? today))
        let days = ix.trainingDays
        var count = 0
        var day = today
        while day >= firstDay {
            if trained.contains(day) {
                count += 1
            } else if day < today && days.contains(cal.component(.weekday, from: day)) {
                return count
            }
            day = cal.day(-1, from: day)
        }
        return count
    }

    /// Training days so far this month, and how many of them you made.
    private func monthProgress(_ ix: DayIndex) -> (went: Int, planned: Int) {
        let today = cal.startOfDay(for: .now)
        let thisMonth = cal.startOfMonth(for: .now)
        guard let range = cal.range(of: .day, in: .month, for: thisMonth) else { return (0, 0) }
        var went = 0, planned = 0
        for d in range {
            let date = cal.day(d - 1, from: thisMonth)
            guard date <= today else { continue }
            let st = status(for: date, ix)
            let isTraining = ix.trainingDays.contains(cal.component(.weekday, from: date))
            if st == .full || st == .partial || st == .other { went += 1 }
            if isTraining || st == .full || st == .partial || st == .other { planned += 1 }
        }
        return (went, planned)
    }

    private func summaryHero(_ ix: DayIndex) -> some View {
        let s = streak(ix)
        let m = monthProgress(ix)
        let ratio = m.planned > 0 ? Double(m.went) / Double(m.planned) : 0
        return HStack(spacing: 18) {
            ZStack {
                ScoreRing(progress: ratio, tint: .green, lineWidth: 11)
                VStack(spacing: 0) {
                    Text("\(m.went)")
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    Text("of \(m.planned)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text("THIS MONTH").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(m.planned == 0 ? "Fresh start" : "\(Int((ratio * 100).rounded()))% of training days")
                    .font(.headline)
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill").foregroundStyle(s > 0 ? Color.orange : Color.secondary)
                    Text(s == 1 ? "1 day streak" : "\(s) day streak")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(s > 0 ? 0.14 : 0.06), in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .card(padding: 18)
        .accessibilityElement(children: .combine)
    }

    private func grid(_ ix: DayIndex) -> some View {
        let symbols = shiftedWeekdaySymbols()
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        return LazyVGrid(columns: columns, spacing: 6) {
            // Distinct ids per row: the header and the blank days both counting from 0 made SwiftUI drop S and M.
            ForEach(symbols.indices.map { "head-\($0)" }, id: \.self) { key in
                Text(symbols[Int(key.dropFirst(5)) ?? 0]).font(.caption.bold()).foregroundStyle(.secondary)
            }
            ForEach((0..<leadingBlanks).map { "blank-\($0)" }, id: \.self) { _ in Color.clear.frame(height: 44) }
            ForEach(daysInMonth, id: \.self) { date in
                dayCell(date, ix)
            }
        }
    }

    private func waterHit(_ date: Date, _ ix: DayIndex) -> Bool {
        guard let p = person else { return false }
        let drank = ix.waterByDay[cal.startOfDay(for: date)] ?? 0
        return drank >= Goals.waterGoal(person: p, bodyWeight: ix.bodyWeight, on: date)
    }

    private func dayCell(_ date: Date, _ ix: DayIndex) -> some View {
        let st = status(for: date, ix)
        let drank = !(date > cal.startOfDay(for: .now)) && waterHit(date, ix)
        let isToday = cal.isDateInToday(date)
        let isFuture = date > cal.startOfDay(for: .now)
        return Button {
            selected = DayKey(date: date)
        } label: {
            Text("\(cal.component(.day, from: date))")
                .font(.body.monospacedDigit().weight(isToday ? .bold : .regular))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(st.color.opacity(st == .missed ? 0.25 : 0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isToday ? Color.primary : Color.clear, lineWidth: 2)
                )
                .overlay(alignment: .topTrailing) {
                    if drank {
                        // Tucked in from the corner so it sits inside the day's rounded square, with a thin ring so
                        // it stays crisp on green and in light mode.
                        Circle().fill(Self.waterDot)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                            .padding(.top, 7).padding(.trailing, 8)
                            .accessibilityLabel("Water goal hit")
                    }
                }
                .foregroundStyle(isFuture ? Color.secondary : Color.primary)
                // A day with nothing on it has no colour, and see-through parts of a button don't take taps: only the
                // number did.
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private var legend: some View {
        FlowLayout(spacing: 14) {   // Wraps with big text.
            legendItem(.green, "All done")
            legendItem(.yellow, "Partial")
            if healthApplies { legendItem(.blue, "Other") }
            legendItem(.red.opacity(0.4), "Missed")
            HStack(spacing: 6) {
                Circle().fill(Self.waterDot).frame(width: 9, height: 9)
                Text("Water goal").lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var healthPrompt: some View {
        if !healthOn, health.available {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(systemName: "heart.fill", tint: .pink, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Health").font(.subheadline.weight(.semibold))
                        Text("Add your past workouts from Apple Health and Apple Watch to the calendar.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button {
                    Task { _ = await health.requestAccess() }
                } label: {
                    CenteredLabel("Connect Apple Health", systemImage: "heart.text.square.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: .pink, height: 46))
            }
            .card()
        }
    }

    /// Workouts per month for the last 12 months: Gym Log sessions plus other Health workouts.
    private func yearChart(_ ix: DayIndex) -> some View {
        struct Bar: Identifiable {
            let month: Date
            let source: String
            let count: Int
            var id: String { "\(month.timeIntervalSince1970)-\(source)" }
        }
        let thisMonth = cal.startOfMonth(for: .now)
        let months = (0..<12).reversed().compactMap { cal.date(byAdding: .month, value: -$0, to: thisMonth) }
        var bars: [Bar] = []
        var activeDays: [Int] = []
        for m in months {
            let gymDays = Set(ix.byDay.keys.filter { cal.isDate($0, equalTo: m, toGranularity: .month) })
            let otherDays = healthApplies
                ? Set(health.historyByDay.keys.filter { cal.isDate($0, equalTo: m, toGranularity: .month) }).subtracting(gymDays)
                : []
            bars.append(Bar(month: m, source: "Gym Log", count: gymDays.count))
            if healthApplies { bars.append(Bar(month: m, source: "Apple Health", count: otherDays.count)) }
            activeDays.append(gymDays.count + otherDays.count)
        }
        let recent = activeDays.suffix(3).reduce(0, +)
        let before = activeDays.dropLast(3).suffix(3).reduce(0, +)

        return VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Last 12 months", systemImage: "chart.bar.fill", tint: .green)
            Text(trendLine(recent: recent, before: before))
                .font(.subheadline).foregroundStyle(.secondary)
            Chart(bars) { b in
                BarMark(x: .value("Month", b.month, unit: .month), y: .value("Days", b.count))
                    .foregroundStyle(by: .value("From", b.source))
                    .cornerRadius(4)
            }
            .chartForegroundStyleScale(["Gym Log": Color.green, "Apple Health": Color.blue])
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .frame(height: 180)
            Text("Days you worked out each month.").font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func trendLine(recent: Int, before: Int) -> String {
        if recent == 0 && before == 0 { return "No workouts in the last 6 months yet." }
        let days = recent == 1 ? "1 workout day" : "\(recent) workout days"
        if before == 0 { return "\(days) in the last 3 months." }
        let change = Double(recent - before) / Double(before)
        if change <= -0.15 { return "\(days) in the last 3 months, down \(Int(-change * 100))% from the 3 before. Time to get back at it." }
        if change >= 0.15 { return "\(days) in the last 3 months, up \(Int(change * 100))% from the 3 before." }
        return "\(days) in the last 3 months, about the same as the 3 before."
    }

    private func legendItem(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(label).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func stats(_ ix: DayIndex) -> some View {
        let days = daysInMonth
        let statuses = days.map { status(for: $0, ix) }
        let monthSessions = ix.finished.filter { cal.isDate($0.startedAt, equalTo: month, toGranularity: .month) }
        let total = monthSessions.reduce(0) { $0 + $1.duration }
        let full = statuses.filter { $0 == .full }.count
        let partial = statuses.filter { $0 == .partial }.count
        let other = statuses.filter { $0 == .other }.count
        let missed = statuses.filter { $0 == .missed }.count
        let avg = monthSessions.isEmpty ? 0 : total / Double(monthSessions.count)
        let healthMonth = healthApplies
            ? health.history.filter { cal.isDate($0.start, equalTo: month, toGranularity: .month) }
            : []

        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(cal.isDate(month, equalTo: .now, toGranularity: .month) ? "This month"
                         : month.formatted(.dateTime.month(.wide)))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                statTile("Days went", "\(full + partial + other)", "figure.strengthtraining.traditional", .green, 0)
                statTile("All done", "\(full)", "checkmark.seal.fill", .mint, 1)
                statTile("Partial", "\(partial)", "circle.lefthalf.filled", .yellow, 2)
                statTile("Missed", "\(missed)", "xmark.circle.fill", .red, 3)
                statTile("Time in gym", formatDuration(total), "clock.fill", .blue, 4)
                statTile("Avg workout", monthSessions.isEmpty ? "–" : formatDuration(avg), "timer", .purple, 5)
                if healthApplies {
                    statTile("Health workouts", "\(healthMonth.count)", "heart.fill", .pink, 6)
                    statTile("Health time", formatDuration(Double(healthMonth.reduce(0) { $0 + $1.minutes }) * 60),
                             "heart.circle.fill", .pink, 7)
                }
            }
        }
    }

    private func statTile(_ label: String, _ value: String, _ symbol: String, _ tint: Color, _ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            IconBadge(systemName: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title2.bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .centeredUnderIcon(30)
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .staggeredAppear(index)
    }

    private func shift(_ months: Int) {
        if let m = cal.date(byAdding: .month, value: months, to: month) { month = m }
    }

    private func shiftedWeekdaySymbols() -> [String] {
        let symbols = cal.veryShortWeekdaySymbols
        let start = cal.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }
}

/// Tap a day: see what was done, delete a mistake, or log a workout you forgot to track.
struct DayDetailSheet: View {
    let date: Date
    let person: Person
    var healthWorkouts: [CardioItem] = []

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Session.startedAt) private var sessions: [Session]
    /// Starts on a day of the current program ("d1" only exists in the original one, so with another plan the
    /// picker showed nothing), then on the workout that was due that day (see `pickDueDay`).
    @State private var dayID = Program.days.first?.id ?? "d1"
    @State private var didAll = true
    @State private var doneCount = 3
    @State private var minutes = 45

    private var daySessions: [Session] {
        sessions.filter {
            $0.personID == person.id && $0.isFinished && Calendar.current.isDate($0.startedAt, inSameDayAs: date)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !daySessions.isEmpty {
                    Section("Logged") {
                        ForEach(daySessions) { s in
                            let d = Program.day(of: s)
                            HStack {
                                Circle().fill(d.color).frame(width: 10, height: 10)
                                VStack(alignment: .leading) {
                                    Text(d.title).font(.headline)
                                    Text("\(s.completedIDs.count) of \(s.totalCount) exercises · \(formatDuration(s.duration))")
                                        .font(.caption).foregroundStyle(.secondary)
                                    if let hr = s.avgHeartRate {
                                        Label("avg \(Int(hr)) bpm · max \(Int(s.maxHeartRate ?? hr)) · \(Int(s.activeCalories ?? 0)) kcal",
                                              systemImage: "heart.fill")
                                            .labelStyle(.titleAndIcon)
                                            .font(.caption).foregroundStyle(.red)
                                    }
                                }
                                Spacer()
                                Text(s.isComplete ? "All done" : "Partial")
                                    .font(.caption.bold())
                                    .foregroundStyle(s.isComplete ? .green : .orange)
                            }
                        }
                        .onDelete { idx in idx.map { daySessions[$0] }.forEach { context.delete($0) } }
                    }
                }

                if !healthWorkouts.isEmpty {
                    Section {
                        ForEach(healthWorkouts) { c in
                            Label {
                                VStack(alignment: .leading) {
                                    Text(c.kind).font(.headline)
                                    Text("\(c.start.formatted(date: .omitted, time: .shortened)) · \(c.summary)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: c.icon).foregroundStyle(.blue)
                            }
                        }
                    } header: {
                        Text("From Apple Health")
                    } footer: {
                        Text("Apple Watch and other apps. Edit or delete these in the Health app.")
                    }
                }

                Section("Log a workout for this day") {
                    Picker(selection: $dayID) {
                        ForEach(Program.days) { d in Text(d.title).tag(d.id) }
                    } label: {
                        MenuLabel("Workout", icon: "dumbbell.fill", tint: .orange)
                    }
                    Toggle(isOn: $didAll) { MenuLabel("Did every exercise", icon: "checkmark.circle.fill", tint: .green) }
                    if !didAll {
                        Stepper(value: $doneCount, in: 1...max(1, Program.day(dayID).exercises.count - 1)) {
                            MenuLabel("Exercises done: \(doneCount)", icon: "list.number", tint: .blue)
                        }
                    }
                    Stepper(value: $minutes, in: 5...240, step: 5) {
                        MenuLabel("Time: \(minutes) min", icon: "clock.fill", tint: .teal)
                    }
                    Button { save() } label: { CenteredLabel("Save to calendar", systemImage: "checkmark") }
                        .buttonStyle(PrimaryButtonStyle(height: 46))
                        .listRowSeparator(.hidden)
                }
            }
            .menuPage(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear(perform: pickDueDay)
        }
    }

    /// The workout that was due on this day: the day's own one when training goes by weekday, otherwise the one
    /// after the last workout before it.
    private func pickDueDay() {
        if TrainingSettings.splitMode == .weekdays {
            dayID = MissedDays.weekdayDay(for: date, trainingDays: Goals.trainingDays).id
        } else {
            let start = Calendar.current.startOfDay(for: date)
            let before = Planner.finishedSorted(sessions.filter { $0.startedAt < start }, personID: person.id)
            dayID = Planner.nextDay(finished: before).id
        }
    }

    private func save() {
        let day = Program.day(dayID)
        // 5 PM, or for today, a workout that ended just now: never one in the future.
        let start = min(Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: date) ?? date,
                        max(Calendar.current.startOfDay(for: date), .now.addingTimeInterval(Double(-minutes) * 60)))
        let s = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count, startedAt: start)
        let count = didAll ? day.exercises.count : max(0, min(doneCount, day.exercises.count - 1))
        s.completedIDs = Array(day.exercises.prefix(count).map(\.id))
        s.endedAt = start.addingTimeInterval(Double(minutes) * 60)
        context.insert(s)
        dismiss()
    }
}
