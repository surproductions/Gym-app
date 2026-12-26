import SwiftUI
import SwiftData
import UIKit

// Full-screen moments in a workout: the rest timer (a ring of ticks counting down, with what's up next) and the
// "Workout Complete" summary with a badge, the numbers and any new records.

// MARK: - Rest timer

struct RestTimerSheet: View {
    let tint: Color
    let onAdd: () -> Void
    let onSkip: () -> Void

    @AppStorage("restEnd") private var restEnd: Double = 0
    @AppStorage("restTotal") private var restTotal: Double = 90
    @AppStorage("restLabel") private var restLabel = ""
    @AppStorage("restKind") private var restKind = "set"
    @AppStorage("restDetail") private var restDetail = ""
    @Environment(\.dismiss) private var dismiss

    private var upNextTitle: String {
        switch restKind {
        case "next": return "Next exercise"
        case "done": return "Last exercise done"
        default: return "Next set"
        }
    }

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left = max(0, restEnd - ctx.date.timeIntervalSince1970)
            let secs = Int(left.rounded(.up))
            let fraction = restTotal > 0 ? left / restTotal : 0
            VStack(spacing: 22) {
                HStack {
                    Text("Rest timer").font(.headline)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.bold))
                            .frame(width: 34, height: 34)
                            .background(Design.tileFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                ZStack {
                    TickRing(progress: fraction, tint: tint)
                    VStack(spacing: 4) {
                        Text(secs > 0 ? formatClock(secs) : "Go!")
                            .font(.system(size: 58, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: secs)
                        Text(secs > 0 ? "Time remaining" : "Rest's up")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: 290)
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 12) {
                    Text("UP NEXT").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        SymbolBox(name: restKind == "done" ? "flag.checkered" : "dumbbell.fill", size: 16)
                            .foregroundStyle(tint)
                            .frame(width: 40, height: 40)
                            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(restLabel.isEmpty ? "Your next set" : restLabel)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text(restDetail.isEmpty ? upNextTitle : "\(upNextTitle) · \(restDetail)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    Divider()
                    HStack(spacing: 12) {
                        SymbolBox(name: "lightbulb.max.fill", size: 15)
                            .foregroundStyle(.yellow)
                            .frame(width: 40, height: 40)
                            .background(Color.yellow.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Rest tip").font(.subheadline.weight(.semibold))
                            Text("Breathe slowly, sip some water and get set for a controlled first rep.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(16)
                .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                Spacer(minLength: 0)

                HStack(spacing: 10) {
                    if secs > 0 {
                        Button("+30s", action: onAdd)
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    Button(secs > 0 ? "Skip rest" : restKind == "next" ? "Start next exercise"
                           : restKind == "done" ? "Done" : "Start next set") {
                        onSkip()
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: tint))
                }
            }
            .padding(24)
            .sensoryFeedback(.success, trigger: secs == 0)
        }
        .background {
            LinearGradient(colors: [.clear, tint.opacity(0.18)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .presentationDetents([.large])
        .presentationCornerRadius(32)
    }
}

// MARK: - Workout complete

struct WorkoutRecord: Hashable {
    let name: String
    /// "185 lb × 5"
    let detail: String
}

struct WorkoutSummary: Identifiable {
    let id = UUID()
    let title: String
    let date: Date
    let duration: TimeInterval
    let volume: Double
    let exercises: Int
    let sets: Int
    let records: [WorkoutRecord]
    /// Who did it, for the body weight step.
    var personID: UUID? = nil
    /// Volume the last time this same day was done, for "vs last time".
    var previousVolume: Double? = nil

    var shareText: String {
        // Only what there is: a workout of push-ups has no volume, and one that was only ticked off has no sets.
        var done = [clock(duration)]
        if volume > 0 { done.append("\(compactNumber(Units.show(volume))) \(Units.unit) volume") }
        if exercises > 0 { done.append(plural(exercises, "exercise")) }
        if sets > 0 { done.append(plural(sets, "set")) }
        var lines = ["Workout complete: \(title) (\(date.formatted(date: .abbreviated, time: .omitted)))", done.joined(separator: " · ")]
        if !records.isEmpty { lines.append("New records: " + records.map { "\($0.name) \($0.detail)" }.joined(separator: "; ")) }
        lines.append("Logged with Gym Log")
        return lines.joined(separator: "\n")
    }
}

/// "45:32", or "1:05:12" past an hour.
func clock(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                     : String(format: "%d:%02d", s / 60, s % 60)
}

/// Text whose number counts up when `value` animates (0 → final).
struct CountUpText: View, Animatable {
    var value: Double
    let format: (Double) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View { Text(format(value)) }
}

/// The finish screen from the reference: a hexagon trophy badge, stats that count up one tile after another,
/// then a "New record" card with a sticker that pops in.
struct WorkoutCompleteSheet: View {
    let summary: WorkoutSummary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var badge = false
    @State private var counted = false
    @State private var shownTiles = 0
    @State private var recordShown = false
    @State private var stickerShown = false
    @State private var weightShown = false
    @State private var weightValue: Double = 0
    @State private var weightSaved = false
    @State private var weightSkipped = false
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]

    private var person: Person? { people.first { $0.id == summary.personID } }
    private var myWeights: [BodyWeight] { bodyWeights.filter { $0.personID == summary.personID } }

    private let warm = [Color(hex: 0xFF9A3D), Color(hex: 0xE8432E)]

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        ScrollView {
            VStack(spacing: 18) {
                badgeView
                    .padding(.top, 16)

                VStack(spacing: 4) {
                    Text("Workout Complete").font(.title2.weight(.bold))
                    Text("\(summary.title)   \(summary.date.formatted(.dateTime.month(.abbreviated).day().year()))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .opacity(badge ? 1 : 0)

                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        tile(0, "Duration", "clock.fill", Color(hex: 0x3D8BFF), summary.duration) { clock($0) }
                        tile(1, "Volume (\(Units.unit))", "dumbbell.fill", Color(hex: 0x8B6CFF), Units.show(summary.volume)) { compactNumber($0) }
                    }
                    GridRow {
                        tile(2, "Exercises", "figure.strengthtraining.traditional", Color(hex: 0x2EC4D6), Double(summary.exercises)) { "\(Int($0.rounded()))" }
                        tile(3, "Total sets", "flame.fill", Color(hex: 0xFF6A2B), Double(summary.sets)) { "\(Int($0.rounded()))" }
                    }
                }

                if let prev = summary.previousVolume, prev > 0, summary.volume > 0 {
                    volumeCompare(prev)
                        .opacity(counted ? 1 : 0)
                }

                if let record = summary.records.first {
                    recordCard(record)
                        .opacity(recordShown ? 1 : 0)
                        .offset(y: recordShown ? 0 : 24)
                }

                if person != nil {
                    weightStep
                        .opacity(weightShown ? 1 : 0)
                        .offset(y: weightShown ? 0 : 24)
                }

                HStack(spacing: 10) {
                    Button("Done") { dismiss() }
                        .buttonStyle(SecondaryButtonStyle())
                    ShareLink(item: summary.shareText) {
                        Text("Share Summary").foregroundStyle(.black)
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Color(white: 0.92)))
                }
                .padding(.top, 6)
                .opacity(counted ? 1 : 0)
            }
            .padding(24)
        }
        .background {
            ZStack {
                Color(hex: 0x0E0F12)
                RadialGradient(colors: [warm[1].opacity(0.35), .clear], center: .top, startRadius: 10, endRadius: 420)
                RadialGradient(colors: [warm[0].opacity(0.18), .clear], center: .bottom, startRadius: 10, endRadius: 380)
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .presentationDetents([.large])
        .presentationCornerRadius(32)
        .task {
            // Already weighed in today: go straight to the progress card.
            if let p = person, BodyWeightLog.loggedToday(bodyWeights, person: p) { weightSaved = true }
            await play()
        }
        .sensoryFeedback(.success, trigger: badge)
        .sensoryFeedback(.impact(weight: .heavy), trigger: stickerShown)
    }

    // MARK: Pieces

    private func volumeCompare(_ prev: Double) -> some View {
        let change = (summary.volume - prev) / prev
        return HStack(spacing: 10) {
            Image(systemName: change >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .font(.title2)
                .foregroundStyle(change >= 0 ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(change >= 0 ? "More volume than last time" : "Less volume than last time")
                    .font(.subheadline.weight(.semibold))
                Text("\(compactNumber(Units.show(summary.volume))) \(Units.unit) vs \(compactNumber(Units.show(prev))) \(Units.unit) last \(summary.title)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text("\(change >= 0 ? "+" : "−")\(Int((abs(change) * 100).rounded()))%")
                .font(.headline.monospacedDigit())
                .foregroundStyle(change >= 0 ? Color.green : Color.orange)
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// After the stats: log today's weight, then see how it's moving.
    @ViewBuilder
    private var weightStep: some View {
        if weightSaved {
            WeightProgressCard(entries: myWeights, goal: person?.goalWeight, tint: Color(hex: 0xFF6A8A))
                .padding(16)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else if !weightSkipped {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(systemName: "scalemass.fill", tint: Color(hex: 0xFF6A8A), size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Log today's weight").font(.headline)
                        Text("Takes a second and keeps your progress on track.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                WeightInput(value: $weightValue, tint: Color(hex: 0xFF6A8A))
                HStack(spacing: 10) {
                    Button("Skip") { withAnimation(Design.spring) { weightSkipped = true } }
                        .buttonStyle(SecondaryButtonStyle(height: 48))
                        .frame(width: 110)
                    Button {
                        if let p = person { BodyWeightLog.save(weightValue, person: p, entries: bodyWeights, context: context) }
                        withAnimation(Design.spring) { weightSaved = true }
                    } label: {
                        CenteredLabel("Save weight", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Color(hex: 0xFF6A8A), height: 48))
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .onAppear {
                if weightValue == 0 { weightValue = myWeights.last?.weight ?? person?.goalWeight ?? 150 }
            }
        }
    }

    private var badgeView: some View {
        ZStack {
            Hexagon().fill(LinearGradient(colors: warm, startPoint: .top, endPoint: .bottom))
            Hexagon()
                .stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                .padding(7)
            VStack(spacing: -4) {
                Image(systemName: "trophy.fill").font(.system(size: 34, weight: .bold))
                Image(systemName: "dumbbell.fill").font(.system(size: 22, weight: .bold))
            }
            .foregroundStyle(.white)
            .symbolEffect(.bounce, value: badge)
            Sparkles(color: .white.opacity(0.9))
        }
        .frame(width: 112, height: 112)
        .shadow(color: warm[1].opacity(0.5), radius: 24, y: 10)
        .scaleEffect(badge ? 1 : 0.3)
        .rotationEffect(.degrees(badge ? 0 : -35))
        .opacity(badge ? 1 : 0)
    }

    private func tile(_ index: Int, _ label: String, _ icon: String, _ color: Color, _ value: Double,
                      format: @escaping (Double) -> String) -> some View {
        HStack(spacing: 10) {
            SymbolBox(name: icon, size: 20).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                CountUpText(value: counted ? value : 0, format: format)
                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .opacity(shownTiles > index ? 1 : 0.25)
        .scaleEffect(shownTiles > index ? 1 : 0.96)
    }

    private func recordCard(_ r: WorkoutRecord) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 10) {
                Label("New record", systemImage: "medal.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .labelStyle(TintedIconLabel(tint: warm[0]))
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(r.detail).font(.subheadline.weight(.bold).monospacedDigit())
                }
                if summary.records.count > 1 {
                    Text("+\(summary.records.count - 1) more").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            RecordSticker()
                .frame(width: 112, height: 84)
                .scaleEffect(stickerShown ? 1 : 0.2)
                .rotationEffect(.degrees(stickerShown ? -6 : -40))
                .opacity(stickerShown ? 1 : 0)
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(warm[0].opacity(0.25)))
    }

    // MARK: Choreography

    @MainActor
    private func play() async {
        if reduceMotion {
            badge = true; counted = true; shownTiles = 4; recordShown = true; stickerShown = true; weightShown = true
            return
        }
        try? await Task.sleep(nanoseconds: 150_000_000)
        withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { badge = true }
        try? await Task.sleep(nanoseconds: 450_000_000)
        withAnimation(.easeOut(duration: 1.4)) { counted = true }
        for i in 1...4 {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { shownTiles = i }
            try? await Task.sleep(nanoseconds: 220_000_000)
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        if !summary.records.isEmpty {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { recordShown = true }
            try? await Task.sleep(nanoseconds: 300_000_000)
            withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { stickerShown = true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { weightShown = true }
    }
}

/// Label with its icon in a color of its own.
private struct TintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

/// Little stars that twinkle around a badge.
private struct Sparkles: View {
    let color: Color
    private let spots: [(x: CGFloat, y: CGFloat, size: CGFloat, delay: Double)] = [
        (-0.36, -0.30, 9, 0), (0.38, -0.22, 7, 0.4), (-0.30, 0.34, 6, 0.8), (0.34, 0.30, 8, 0.2),
    ]

    var body: some View {
        GeometryReader { geo in
            ForEach(Array(spots.enumerated()), id: \.offset) { _, s in
                Image(systemName: "sparkle")
                    .font(.system(size: s.size, weight: .bold))
                    .foregroundStyle(color)
                    .position(x: geo.size.width * (0.5 + s.x), y: geo.size.height * (0.5 + s.y))
                    .phaseAnimator([0.25, 1.0]) { star, phase in
                        star.opacity(phase).scaleEffect(0.7 + 0.3 * phase)
                    } animation: { _ in .easeInOut(duration: 0.9).delay(s.delay) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The "NEW RECORD" sticker: a gold trophy, an orange dumbbell and a tilted banner, drawn with SF Symbols.
struct RecordSticker: View {
    private let gold = [Color(hex: 0xFFE27A), Color(hex: 0xF5A623)]
    private let orange = [Color(hex: 0xFF8A3D), Color(hex: 0xE8432E)]

    var body: some View {
        ZStack {
            Image(systemName: "trophy.fill")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(LinearGradient(colors: gold, startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                .offset(x: 14, y: -14)
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(LinearGradient(colors: orange, startPoint: .top, endPoint: .bottom))
                .rotationEffect(.degrees(-28))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                .offset(x: -26, y: 6)
            Image(systemName: "arrow.up.right")
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(orange[0])
                .offset(x: 46, y: -30)
            Text("NEW\nRECORD")
                .font(.system(size: 13, weight: .black, design: .rounded))
                .multilineTextAlignment(.center)
                .lineSpacing(-3)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(LinearGradient(colors: orange, startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                .rotationEffect(.degrees(-10))
                .offset(x: 12, y: 20)
            Image(systemName: "sparkle")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .offset(x: -44, y: 28)
        }
        .accessibilityLabel("New record")
    }
}

// MARK: - All exercises done

/// Shown when the last exercise of the day is ticked off: a clean nudge to complete the workout.
struct AllDoneSheet: View {
    let title: String
    let started: Date
    let sets: Int
    let exercises: Int
    let tint: Color
    let onComplete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pop = false

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        VStack(spacing: Design.shortScreen ? 14 : 22) {
            Spacer(minLength: 10)
            ZStack {
                Circle().fill(Color.green.opacity(0.14)).frame(width: 170, height: 170)
                Circle().strokeBorder(Color.green.opacity(0.35), lineWidth: 2).frame(width: 200, height: 200)
                    .scaleEffect(pop ? 1 : 0.8)
                    .opacity(pop ? 1 : 0)
                Image(systemName: "checkmark")
                    .font(.system(size: 70, weight: .heavy))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: pop)
            }
            .scaleEffect(pop ? 1 : 0.4)
            .opacity(pop ? 1 : 0)

            VStack(spacing: 6) {
                Text("All exercises done").font(.title.bold())
                Text("\(title) · great work").font(.subheadline).foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    stat(clock(ctx.date.timeIntervalSince(started)), "Time", "clock.fill", .blue)
                }
                stat("\(sets)", "Sets", "flame.fill", .orange)
                stat("\(exercises)", "Exercises", "figure.strengthtraining.traditional", .green)
            }

            Spacer(minLength: 10)

            VStack(spacing: 10) {
                Button {
                    dismiss()
                    onComplete()
                } label: {
                    CenteredLabel("Complete workout", systemImage: "flag.checkered")
                }
                .buttonStyle(PrimaryButtonStyle(tint: .green, height: 58))
                Button("Not yet, keep going") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(height: 50))
            }
            Text("Completing saves today to your calendar, shows your summary and lets you log your weight.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .background {
            ZStack {
                Design.canvas
                RadialGradient(colors: [Color.green.opacity(0.25), .clear], center: .top, startRadius: 10, endRadius: 420)
            }
            .ignoresSafeArea()
        }
        .presentationDetents([.large])
        .presentationCornerRadius(32)
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.6).delay(0.1)) { pop = true } }
        .sensoryFeedback(.success, trigger: pop)
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            IconBadge(systemName: symbol, tint: color, size: 30)
            Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 14)
    }
}
