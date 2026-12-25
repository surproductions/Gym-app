import Charts
import SwiftUI
import SwiftData

/// Saving body weight: one entry per day (logging again today updates it).
enum BodyWeightLog {
    static func save(_ weight: Double, person: Person, entries: [BodyWeight], context: ModelContext) {
        guard weight > 0 else { return }
        if let today = entries.last(where: { $0.personID == person.id && Calendar.current.isDateInToday($0.date) }) {
            today.weight = weight
            today.date = .now
        } else {
            context.insert(BodyWeight(personID: person.id, weight: weight))
        }
    }

    static func loggedToday(_ entries: [BodyWeight], person: Person) -> Bool {
        entries.contains { $0.personID == person.id && Calendar.current.isDateInToday($0.date) }
    }
}

/// A big number with − and + (0.2 lb or 0.1 kg steps). Tap the number to type one in.
///
/// The text field only exists while you're typing: a text field in a sheet that's sliding up made the sheet and
/// the field keep re-measuring each other forever, which froze the app on Workout Complete.
struct WeightInput: View {
    @Binding var value: Double
    var tint: Color = .pink
    /// Bigger −/+ steps (1 lb or 0.5 kg) for setting a weight from scratch, like during first-time setup.
    var coarse = false
    @State private var text = ""
    @State private var editing = false
    @FocusState private var focused: Bool
    @AppStorage(Units.key) private var useKg = false

    var body: some View {
        HStack(spacing: 14) {
            stepButton("minus", -1)
            VStack(spacing: 2) {
                if editing {
                    TextField("0", text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                        .frame(width: 150, height: 56)
                        .focused($focused)
                        .onAppear { focused = true }
                        .onSubmit(finishEditing)
                        // As it's typed, so Save or Continue tapped without Done first takes the new number.
                        .onChange(of: text) { _, t in if let lb = Units.parseAboveZero(t) { value = lb } }
                    Button("Done", action: finishEditing)
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .background(tint.opacity(0.16), in: Capsule())
                        .foregroundStyle(tint)
                } else {
                    Button {
                        text = formatWeight(value)
                        editing = true
                    } label: {
                        Text(formatWeight(value))
                            .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                            .contentTransition(.numericText(value: value))
                            .animation(.snappy, value: value)
                            .frame(width: 150, height: 56)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(formatWeight(value)) \(Units.isKg ? "kilograms" : "pounds"). Tap to type a weight")
                    Text("\(Units.unit) · tap to type").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            stepButton("plus", 1)
        }
        // Typing 80, seeing it says lb and picking kg means 80 kg, like it says on the screen then.
        .onChange(of: useKg) { _, _ in
            if editing, let lb = Units.parseAboveZero(text) { value = lb }
        }
        // On to another field without tapping Done.
        .onChange(of: focused) { _, on in if !on && editing { finishEditing() } }
    }

    private func finishEditing() {
        if let lb = Units.parseAboveZero(text) { value = lb }
        focused = false
        editing = false
    }

    private func stepButton(_ symbol: String, _ delta: Double) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if editing { finishEditing() }
            // One small step in the display unit: 0.2 lb or 0.1 kg (1 lb or 0.5 kg when coarse).
            let step = coarse ? (Units.isKg ? 0.5 : 1) : (Units.isKg ? 0.1 : 0.2)
            let shown = ((Units.show(value) + delta * step) * 10).rounded() / 10
            value = max(0, Units.toLb(shown))
        } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .frame(width: 54, height: 54)
                .background(tint.opacity(0.16), in: Circle())
                .foregroundStyle(tint)
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(delta < 0 ? "Less" : "More")
    }

    static func format(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}

/// How body weight is moving: a chart, the change since last time, the distance to the goal and a projected date.
struct WeightProgressCard: View {
    let entries: [BodyWeight]
    let goal: Double?
    var tint: Color = .pink

    private var points: [BodyWeight] {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -90, to: .now) ?? .now
        return entries.filter { $0.date >= start }.sorted { $0.date < $1.date }
    }

    var body: some View {
        let pts = points
        let last = pts.last
        let previous = pts.dropLast().last
        let change = (last?.weight ?? 0) - (previous?.weight ?? last?.weight ?? 0)
        // By day, the same as on the Progress tab, so both say the same pace and goal date.
        let trend = weightTrend(pts.map { (date: Calendar.current.startOfDay(for: $0.date), weight: $0.weight) })
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Body weight", systemImage: "scalemass.fill", tint: tint,
                       trailing: last.map { $0.date.formatted(.dateTime.month(.abbreviated).day()) })
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(last.map { formatWeight($0.weight) } ?? "–")
                    .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                Text(Units.unit).font(.headline).foregroundStyle(.secondary)
                if let previous, abs(change) >= 0.05 {
                    DeltaChip(text: "\(formatWeight(abs(change))) since \(previous.date.formatted(.dateTime.month(.abbreviated).day()))",
                              up: change > 0, good: goodChange(change))
                }
                Spacer(minLength: 0)
            }
            if pts.count >= 2 {
                // The fill starts at the bottom of the chart, not at zero, so it stays inside the chart.
                let floorY = domain(pts).lowerBound
                Chart {
                    ForEach(pts) { b in
                        AreaMark(x: .value("Date", b.date), yStart: .value(Units.unit, floorY), yEnd: .value(Units.unit, Units.show(b.weight)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0)],
                                                            startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Date", b.date), y: .value(Units.unit, Units.show(b.weight)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(tint)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    if let l = last {
                        PointMark(x: .value("Date", l.date), y: .value(Units.unit, Units.show(l.weight)))
                            .foregroundStyle(tint)
                            .symbolSize(90)
                    }
                    if let goal {
                        RuleMark(y: .value("Goal", Units.show(goal)))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(Color.green.opacity(0.7))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Goal \(formatWeight(goal))").font(.caption2.bold()).foregroundStyle(.green)
                            }
                    }
                }
                .chartYScale(domain: domain(pts))
                // Labels kept inside the chart, so the last date isn't cut to one letter.
                .chartXAxis {
                    AxisMarks(preset: .aligned, values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
                .frame(height: 150)
            } else {
                Text("Log your weight a few more times to see the trend.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                stat(goalText(last?.weight), "To goal", "flag.checkered", .green)
                stat(trend.map { "\($0.slope >= 0 ? "+" : "−")\(String(format: "%.1f", Units.show(abs($0.slope * 7)))) \(Units.unit)" } ?? "–",
                     "Per week", "chart.line.uptrend.xyaxis", .blue)
                stat(goalDate(goal, trend: trend, from: last?.date).map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "–",
                     "Goal date", "calendar", .purple)
            }
        }
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IconBadge(systemName: symbol, tint: color, size: 26)
            Text(value).font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func goalText(_ w: Double?) -> String {
        guard let goal, let w else { return goal == nil ? "Set a goal" : "–" }
        let d = goal - w
        if abs(d) < 0.5 { return "Reached" }
        return "\(formatWeight(abs(d))) \(Units.unit)"
    }

    private func goodChange(_ change: Double) -> Bool? {
        guard let goal, let w = points.last?.weight else { return nil }
        if abs(goal - w) < 0.5 { return abs(change) < 1 }
        return (goal > w) == (change > 0)
    }

    private func domain(_ pts: [BodyWeight]) -> ClosedRange<Double> {
        var ws = pts.map { Units.show($0.weight) }
        if let goal { ws.append(Units.show(goal)) }
        let lo = ws.min() ?? 0, hi = ws.max() ?? 1
        let pad = max(1, (hi - lo) * 0.15)
        return (lo - pad)...(hi + pad)
    }
}

/// Log today's weight (and set the goal), then see how it's moving.
struct BodyWeightLogSheet: View {
    let person: Person
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BodyWeight.date) private var all: [BodyWeight]
    @State private var value: Double = 0
    @State private var goalText = ""
    @State private var editingHeight = false
    @State private var saved = false

    private var mine: [BodyWeight] { all.filter { $0.personID == person.id } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 14) {
                        Text(saved ? "Saved for today" : BodyWeightLog.loggedToday(all, person: person) ? "Update today's weight" : "Today's weight")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(saved ? Color.green : Color.secondary)
                        WeightInput(value: $value)
                        Button {
                            BodyWeightLog.save(value, person: person, entries: all, context: context)
                            withAnimation(Design.spring) { saved = true }
                        } label: {
                            CenteredLabel(saved ? "Update" : "Save weight", systemImage: "checkmark.circle.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: .pink, height: 52))
                        .disabled(value <= 0)
                    }
                    .card(padding: 20)

                    WeightProgressCard(entries: mine, goal: person.goalWeight)
                        .card()

                    HStack {
                        IconBadge(systemName: "flag.checkered", tint: .green, size: 32)
                        Text("Goal weight").font(.subheadline.weight(.semibold))
                        Spacer()
                        TextField(Units.unit, text: $goalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.headline.monospacedDigit())
                            .frame(width: 90)
                            .onChange(of: goalText) { _, t in
                                person.goalWeight = Units.parseAboveZero(t)
                            }
                        Text(Units.unit).foregroundStyle(.secondary)
                    }
                    .card()
                    Text("Set the goal above your weight to gain, or below it to lose. Food targets follow it.")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        Button {
                            withAnimation(Design.spring) { editingHeight.toggle() }
                        } label: {
                            HStack {
                                IconBadge(systemName: "ruler.fill", tint: .purple, size: 32)
                                Text("Height").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Spacer()
                                Text(Height.format(person.height)).font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                                Image(systemName: "chevron.down")
                                    .font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                                    .rotationEffect(.degrees(editingHeight ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if editingHeight {
                            HeightWheel(inches: Binding(get: { person.height ?? 69 }, set: { person.height = $0 }))
                                .frame(height: 150)
                                .transition(.opacity)
                        }
                    }
                    .card()
                }
                .padding()
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Design.canvas.ignoresSafeArea())
            // Opened from Home too: solid cards here, not Home's glass ones.
            .environment(\.glassCards, false)
            .navigationTitle("Body weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sensoryFeedback(.success, trigger: saved)
            .onAppear {
                value = mine.last?.weight ?? person.goalWeight ?? 150
                goalText = formatWeight(person.goalWeight)
            }
        }
    }
}

/// "Log weight" button that opens the sheet; drop it anywhere.
struct LogWeightButton: View {
    let person: Person
    var compact = false
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            if compact {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(Color.pink.opacity(0.16), in: Circle())
                    .foregroundStyle(.pink)
            } else {
                CenteredLabel("Log weight", systemImage: "scalemass.fill")
            }
        }
        .buttonStyle(compact ? AnyButtonStyle(PressableStyle()) : AnyButtonStyle(PrimaryButtonStyle(tint: .pink, height: 44)))
        .accessibilityLabel("Log body weight")
        .sheet(isPresented: $show) { BodyWeightLogSheet(person: person) }
    }
}

/// Lets one button switch between two styles.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
