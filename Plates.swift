import SwiftUI

// MARK: - Plate math

/// Which plates go on each side of the bar, in the display unit.
enum PlateMath {
    static let barKey = "plateBarWeight"     // stored in the display unit's own number (45 lb or 20 kg)
    static let lbPlates: [Double] = [45, 35, 25, 10, 5, 2.5]
    static let kgPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]

    static var plates: [Double] { Units.isKg ? kgPlates : lbPlates }

    /// The bar's weight in the display unit (45 lb or 20 kg unless changed).
    static var bar: Double {
        let saved = UserDefaults.standard.double(forKey: barKey + (Units.isKg ? "Kg" : "Lb"))
        return saved > 0 ? saved : (Units.isKg ? 20 : 45)
    }

    static func setBar(_ v: Double) {
        UserDefaults.standard.set(v, forKey: barKey + (Units.isKg ? "Kg" : "Lb"))
    }

    /// Plates per side for a total (both in the display unit), biggest first, and what's left over if the plates
    /// can't make it exactly.
    static func perSide(total: Double, bar: Double, plates: [Double]) -> (plates: [Double], leftover: Double) {
        var side = max(0, (total - bar) / 2)
        var out: [Double] = []
        for p in plates.sorted(by: >) {
            while side + 0.0001 >= p {
                out.append(p)
                side -= p
            }
        }
        return (out, (side * 2 * 100).rounded() / 100)
    }

    /// Whether an exercise is done with a barbell (so the plate calculator makes sense).
    static func usesBarbell(_ ex: Exercise) -> Bool {
        guard ex.load == .weight, !ex.isTimed else { return false }
        return namesBarbell(ex.name)
    }

    static func namesBarbell(_ name: String) -> Bool {
        let whole = name.lowercased()
        if whole.contains("barbell") || whole.contains("ez-bar") { return true }
        // What's in brackets is another way to do it: "Bench press (or DB press)" is still a barbell lift.
        let n = whole.prefix { $0 != "(" }
        let notBar = ["dumbbell", " db", "db ", "cable", "machine", "kettlebell", "band", "plate", "pulldown", "pull-up",
                      "chin", "dip", "push-up", "lateral", "fly", "curl", "extension", "pushdown", "face pull", "carry",
                      // One dumbbell, a sled, or a bar loaded at one end only.
                      "goblet", "split squat", "arnold", "leg press", "hack squat", "landmine", "t-bar", "meadows",
                      "chest-supported", "pallof", "seated row", "one-arm", "single-arm", "single-leg"]
        if notBar.contains(where: { n.contains($0) }) { return false }
        let bar = ["bench", "squat", "deadlift", "press", "hip thrust", "good morning"]
        return bar.contains { n.contains($0) }
            || n.split { !$0.isLetter }.contains { $0 == "row" || $0 == "rows" }
    }
}

// MARK: - Warm-up sets

struct WarmupSet: Hashable {
    /// Pounds (stored unit).
    let weight: Double
    let reps: Int
}

enum Warmups {
    static let key = "warmupSuggestions"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// Ramp-up sets before a heavy lift: about 50% × 8, 70% × 5, 85% × 2, rounded to loadable weights, skipping
    /// any that would be lighter than the empty bar. Empty for light working weights.
    static func plan(for ex: Exercise, working lb: Double) -> [WarmupSet] {
        guard on, ex.load == .weight, !ex.isTimed else { return [] }
        let shown = Units.show(lb)
        let barbell = PlateMath.usesBarbell(ex)
        let floor = barbell ? PlateMath.bar : 0
        let minimum: Double = Units.isKg ? (barbell ? 40 : 15) : (barbell ? 95 : 30)
        guard shown >= minimum else { return [] }
        let step: Double = Units.isKg ? 2.5 : 5
        func round(_ v: Double) -> Double { max(floor, (v / step).rounded() * step) }
        var out: [WarmupSet] = []
        if barbell { out.append(WarmupSet(weight: Units.toLb(PlateMath.bar), reps: 10)) }
        for (pct, reps) in [(0.5, 8), (0.7, 5), (0.85, 2)] {
            let w = round(shown * pct)
            guard w > (out.last.map { Units.show($0.weight) } ?? 0) + 0.01, w < shown else { continue }
            out.append(WarmupSet(weight: Units.toLb(w), reps: reps))
        }
        return out
    }

    /// Ticks for today's warm-ups (kept separate from working sets, so PRs and volume aren't affected).
    private static func tickKey(_ person: UUID, _ ex: String) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        return "warmupDone-\(person.uuidString)-\(ex)-\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    static func done(_ person: UUID, _ ex: String) -> Set<Int> {
        Set(UserDefaults.standard.array(forKey: tickKey(person, ex)) as? [Int] ?? [])
    }
    static func toggle(_ i: Int, _ person: UUID, _ ex: String) {
        var s = done(person, ex)
        if s.contains(i) { s.remove(i) } else { s.insert(i) }
        UserDefaults.standard.set(Array(s), forKey: tickKey(person, ex))
    }
}

/// Warm-up sets as tappable chips: tap one when it's done.
struct WarmupStrip: View {
    let exercise: Exercise
    let working: Double
    let person: UUID
    var tint: Color = .orange
    @State private var done: Set<Int> = []

    var body: some View {
        let plan = Warmups.plan(for: exercise, working: working)
        if !plan.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "flame").font(.caption.weight(.bold))
                    Text("WARM-UP").font(.caption2.weight(.heavy))
                    Text("· not counted as working sets").font(.caption2).foregroundStyle(.secondary)
                }
                .foregroundStyle(tint)
                FlowLayout(spacing: 6) {
                    ForEach(Array(plan.enumerated()), id: \.offset) { i, w in
                        let isDone = done.contains(i)
                        Button {
                            Warmups.toggle(i, person, exercise.id)
                            done = Warmups.done(person, exercise.id)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                Text("\(formatWeight(w.weight)) × \(w.reps)").monospacedDigit()
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(isDone ? tint.opacity(0.22) : Design.tileFill, in: Capsule())
                            .foregroundStyle(isDone ? tint : .primary)
                        }
                        .buttonStyle(PressableStyle(scale: 0.95))
                        .accessibilityLabel("Warm-up \(formatWeight(w.weight)) \(Units.unit) for \(w.reps)\(isDone ? ", done" : "")")
                    }
                }
            }
            .onAppear { done = Warmups.done(person, exercise.id) }
        }
    }
}

// MARK: - Plate calculator

struct PlateCalculatorSheet: View {
    /// Pounds (stored unit).
    let totalLb: Double
    @Environment(\.dismiss) private var dismiss
    @State private var total: Double = 0
    @State private var bar: Double = 0

    private static let colors: [Color] = [.red, .blue, .yellow, .green, Color(white: 0.85), .orange, .purple]

    var body: some View {
        let (side, leftover) = PlateMath.perSide(total: total, bar: bar, plates: PlateMath.plates)
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 4) {
                        Text("\(formatShown(total)) \(Units.unit)")
                            .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(value: total))
                            .animation(.snappy, value: total)
                        Text(total <= bar ? "Just the bar" : "\(formatShown(bar)) \(Units.unit) bar + plates")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        stepper("minus", -(Units.isKg ? 2.5 : 5))
                        stepper("plus", Units.isKg ? 2.5 : 5)
                    }

                    barDrawing(side)
                        .frame(height: 130)
                        .card()

                    VStack(alignment: .leading, spacing: 10) {
                        CardHeader(title: "On each side", systemImage: "circle.grid.2x1.fill", tint: .blue)
                        if side.isEmpty {
                            Text("No plates: lift the empty bar.").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Text(side.map(formatShown).joined(separator: " + ") + " \(Units.unit)")
                                .font(.title3.bold().monospacedDigit())
                            Text(counts(side)).font(.caption).foregroundStyle(.secondary)
                        }
                        if leftover > 0.01 {
                            Label("Can't make it exactly: \(formatShown(leftover)) \(Units.unit) short. Closest is \(formatShown(total - leftover)) \(Units.unit).",
                                  systemImage: "exclamationmark.triangle.fill")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 10) {
                        CardHeader(title: "Bar", systemImage: "minus", tint: .gray)
                        Picker("Bar", selection: $bar) {
                            ForEach(Units.isKg ? [20.0, 15, 10] : [45.0, 35, 25, 15], id: \.self) {
                                Text("\(formatShown($0)) \(Units.unit)").tag($0)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: bar) { _, v in PlateMath.setBar(v) }
                    }
                    .card()
                }
                .padding()
            }
            .background(Design.canvas.ignoresSafeArea())
            .navigationTitle("Plate calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear {
                bar = PlateMath.bar
                total = (Units.show(totalLb) * 100).rounded() / 100
            }
        }
        .presentationDetents([.large])
    }

    private func stepper(_ symbol: String, _ delta: Double) -> some View {
        Button {
            total = max(bar, total + delta)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .frame(width: 64, height: 44)
                .background(Design.tileFill, in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(delta < 0 ? "Less weight" : "More weight")
    }

    /// The bar from the side with each side's plates, biggest in the middle.
    private func barDrawing(_ side: [Double]) -> some View {
        let biggest = PlateMath.plates.max() ?? 1
        return GeometryReader { g in
            let mid = g.size.height / 2
            ZStack {
                Capsule().fill(Color.gray.opacity(0.55)).frame(height: 8).position(x: g.size.width / 2, y: mid)
                Capsule().fill(Color.gray).frame(width: 10, height: 26).position(x: g.size.width / 2, y: mid)
                ForEach(Array(side.enumerated()), id: \.offset) { i, p in
                    let h = 36 + 80 * CGFloat(p / biggest)
                    let color = Self.colors[(PlateMath.plates.firstIndex(of: p) ?? 0) % Self.colors.count]
                    let offset = 14 + CGFloat(i) * 11
                    RoundedRectangle(cornerRadius: 3).fill(color.gradient).frame(width: 9, height: h)
                        .position(x: g.size.width / 2 - offset, y: mid)
                    RoundedRectangle(cornerRadius: 3).fill(color.gradient).frame(width: 9, height: h)
                        .position(x: g.size.width / 2 + offset, y: mid)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func counts(_ side: [Double]) -> String {
        var order: [Double] = []
        var n: [Double: Int] = [:]
        for p in side { if n[p] == nil { order.append(p) }; n[p, default: 0] += 1 }
        return order.map { "\(n[$0]!) × \(formatShown($0))" }.joined(separator: ", ") + " per side"
    }

    private func formatShown(_ v: Double) -> String {
        formatNumber(v)
    }
}
