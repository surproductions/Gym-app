import SwiftUI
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
    @Environment(\.dismiss) private var dismiss

    private var upNextTitle: String {
        switch restKind {
        case "next": return "Next exercise"
        case "done": return "Last exercise done"
        default: return "Next set"
        }
    }

    var body: some View {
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
                            Text(upNextTitle).font(.caption).foregroundStyle(.secondary)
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
                    Button(secs > 0 ? "Skip rest" : "Start next set") {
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

struct WorkoutSummary: Identifiable {
    let id = UUID()
    let title: String
    let date: Date
    let duration: TimeInterval
    let volume: Double
    let exercises: Int
    let sets: Int
    /// "Bench press: 185 lb × 5"
    let records: [String]

    var shareText: String {
        var lines = ["Workout complete: \(title) (\(date.formatted(date: .abbreviated, time: .omitted)))",
                     "\(formatDuration(duration)) · \(compactNumber(volume)) lb volume · \(exercises) exercises · \(sets) sets"]
        if !records.isEmpty { lines.append("New records: " + records.joined(separator: "; ")) }
        lines.append("Logged with Gym Log")
        return lines.joined(separator: "\n")
    }
}

struct WorkoutCompleteSheet: View {
    let summary: WorkoutSummary
    @Environment(\.dismiss) private var dismiss
    @State private var shown = false

    private let warm = [Color(hex: 0xFF9A3D), Color(hex: 0xE8432E)]

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    Hexagon()
                        .fill(LinearGradient(colors: warm, startPoint: .top, endPoint: .bottom))
                    Hexagon()
                        .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                        .padding(8)
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce, value: shown)
                }
                .frame(width: 112, height: 112)
                .shadow(color: warm[1].opacity(0.45), radius: 22, y: 10)
                .scaleEffect(shown ? 1 : 0.3)
                .rotationEffect(.degrees(shown ? 0 : -40))
                .opacity(shown ? 1 : 0)
                .padding(.top, 12)

                VStack(spacing: 4) {
                    Text("Workout Complete").font(.title2.weight(.bold))
                    Text("\(summary.title) · \(summary.date.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        BentoStat(title: "Duration", value: formatDuration(summary.duration), systemImage: "clock.fill",
                                  tint: .blue).staggeredAppear(0)
                        BentoStat(title: "Volume", value: "\(compactNumber(summary.volume)) lb", systemImage: "scalemass.fill",
                                  tint: .purple, numeric: summary.volume).staggeredAppear(1)
                    }
                    GridRow {
                        BentoStat(title: "Exercises", value: "\(summary.exercises)", systemImage: "figure.strengthtraining.traditional",
                                  tint: .teal, numeric: Double(summary.exercises)).staggeredAppear(2)
                        BentoStat(title: "Total sets", value: "\(summary.sets)", systemImage: "flame.fill",
                                  tint: .orange, numeric: Double(summary.sets)).staggeredAppear(3)
                    }
                }

                if !summary.records.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("New record\(summary.records.count == 1 ? "" : "s")", systemImage: "trophy.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(warm[1])
                        ForEach(summary.records, id: \.self) { r in
                            Text(r).font(.subheadline.monospacedDigit())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(warm[0].opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .staggeredAppear(4)
                }

                HStack(spacing: 10) {
                    Button("Done") { dismiss() }
                        .buttonStyle(SecondaryButtonStyle())
                    ShareLink(item: summary.shareText) {
                        Text("Share summary")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: warm[1]))
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.62).delay(0.1)) { shown = true }
        }
        .sensoryFeedback(.success, trigger: shown)
        .presentationDetents([.large])
        .presentationCornerRadius(32)
    }
}
