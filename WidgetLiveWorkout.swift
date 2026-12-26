import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Rest timer text shared by the Lock Screen and the widget

struct RestCountdown: View {
    let info: LiveWorkoutInfo
    var stale = false
    var font: Font = .system(size: 34, weight: .bold, design: .rounded)

    var body: some View {
        if let end = info.restEnd, !stale, end > .now {
            // The rest can run out between the check above and here.
            Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                .font(font.monospacedDigit())
                .foregroundStyle(.orange)
        } else {
            Text(info.startedAt, style: .timer)
                .font(font.monospacedDigit())
                .foregroundStyle(.white)
        }
    }
}

private func restLabel(_ info: LiveWorkoutInfo, stale: Bool) -> String {
    if let end = info.restEnd {
        return (!stale && end > .now) ? "REST" : "REST'S UP · GO"
    }
    return "WORKOUT TIME"
}

// MARK: - Lock Screen + Dynamic Island

/// Resting into a new exercise (the last one was just finished).
private func isUpNext(_ info: LiveWorkoutInfo, stale: Bool) -> Bool {
    guard info.nextUp == true, let end = info.restEnd else { return false }
    return !stale && end > .now
}

struct WorkoutLockScreenView: View {
    let info: LiveWorkoutInfo
    let stale: Bool

    var body: some View {
        let color = DayPalette.color(info.colorIndex)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(info.dayTitle.uppercased() + (isUpNext(info, stale: stale) ? " · UP NEXT" : ""))
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(color)
                    .lineLimit(1)
                Text(info.exercise)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                // It shrinks a little first, so the reps at the end aren't what's cut off.
                Text(info.setText)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                ProgressView(value: Double(info.done), total: Double(max(1, info.total)))
                    .tint(color)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(restLabel(info, stale: stale))
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                // Wide enough for "1:07:34", and it shrinks instead of wrapping onto a second line.
                RestCountdown(info: info, stale: stale)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 136, alignment: .trailing)
            }
        }
        .padding(16)
        .widgetText()
    }
}

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(info: context.state.info, stale: context.isStale)
                .activityBackgroundTint(Color(red: 0.07, green: 0.08, blue: 0.10))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let info = context.state.info
            let color = DayPalette.color(info.colorIndex)
            // Opened, its corners are very round: without the extra margin they cut off the first and last letters.
            return DynamicIsland {
                // First pick of the width: the camera leaves little beside it, and the time needs less than its half.
                DynamicIslandExpandedRegion(.leading, priority: 1) {
                    Label(info.dayTitle, systemImage: "dumbbell.fill")
                        .font(.caption.bold())
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.leading, 10)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestCountdown(info: info, stale: context.isStale, font: .title3.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: 90, alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                        .padding(.trailing, 10)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text((isUpNext(info, stale: context.isStale) ? "Up next: " : "") + info.exercise)
                            .font(.headline).lineLimit(1)
                        Text(info.setText).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                Image(systemName: info.restEnd != nil && !context.isStale ? "timer" : "dumbbell.fill")
                    .foregroundStyle(color)
            } compactTrailing: {
                RestCountdown(info: info, stale: context.isStale, font: .caption.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: info.restEnd != nil && !context.isStale ? "timer" : "dumbbell.fill")
                    .foregroundStyle(color)
            }
        }
    }
}

// MARK: - Home screen "Workout" widget

struct WorkoutWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> GymEntry { GymEntry(date: .now, snap: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (GymEntry) -> Void) {
        completion(GymEntry(date: .now, snap: WidgetSnapshot.load() ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GymEntry>) -> Void) {
        let snap = WidgetSnapshot.load(), dates = Self.dates(snap, from: .now)
        // The app says when something changed. (Asking for the next entries right away, all day long, uses up the number
        // of times iOS lets a widget draw itself again.)
        completion(Timeline(entries: dates.map { GymEntry(date: $0, snap: snap) }, policy: .after(dates.last ?? .now)))
    }

    /// Now, at midnight, and when it changes: "Rest's up" when the rest ends, and back to what's up next when a workout
    /// was left open overnight.
    static func dates(_ snap: WidgetSnapshot?, from now: Date) -> [Date] {
        let changes = [snap?.live?.restEnd, snap?.live?.leftOpen].compactMap { $0 }.filter { $0 > now }
        return Set(GymProvider.dates(from: now) + changes).sorted()
    }
}

extension GymEntry {
    /// The workout going on at this time; one left open the day before isn't.
    var live: LiveWorkoutInfo? { snap?.live.flatMap { date < $0.leftOpen ? $0 : nil } }
}

struct WorkoutWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GymEntry

    var body: some View {
        Group {
            if let info = entry.live {
                live(info)
            } else {
                idle
            }
        }
        .widgetText()
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular {
                Color.clear
            } else {
                LinearGradient(colors: [Color(red: 0.13, green: 0.16, blue: 0.20), Color(red: 0.05, green: 0.06, blue: 0.08)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private func resting(_ info: LiveWorkoutInfo) -> Bool {
        guard let end = info.restEnd else { return false }
        return end > entry.date
    }

    @ViewBuilder
    private func live(_ info: LiveWorkoutInfo) -> some View {
        let color = DayPalette.color(info.colorIndex)
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                Text(info.exercise).font(.headline).lineLimit(1)
                Text(info.setText).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                if resting(info), let end = info.restEnd {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true).font(.caption.bold().monospacedDigit())
                } else {
                    Text(info.restEnd != nil ? "Rest's up · next set" : "\(info.done) of \(info.total) done").font(.caption)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(info.dayTitle.uppercased() + (info.nextUp == true && resting(info) ? " · UP NEXT" : ""))
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(color)
                    .lineLimit(1)
                Text(info.exercise)
                    .font(family == .systemSmall ? .subheadline.bold() : .headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(info.setText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                HStack(alignment: .lastTextBaseline) {
                    if resting(info), let end = info.restEnd {
                        Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                            .font(.system(size: family == .systemSmall ? 26 : 30, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.orange)
                    } else {
                        Text(info.restEnd != nil ? "Rest's up!" : "\(info.done)/\(info.total) done")
                            .font(.headline)
                            .foregroundStyle(info.restEnd != nil ? Color.green : Color.white)
                    }
                    Spacer(minLength: 0)
                }
                ProgressView(value: Double(info.done), total: Double(max(1, info.total))).tint(color)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var idle: some View {
        if family == .accessoryRectangular {
            VStack(alignment: .leading) {
                Text("Gym Log").font(.headline)
                Text("Next: \(entry.snap?.next(on: entry.date).short ?? "workout")").font(.caption)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "dumbbell.fill").foregroundStyle(.white.opacity(0.6))
                Text("No workout going")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("Next up: \(entry.snap?.next(on: entry.date).short ?? "your workout")")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text("Start a workout to see your current lift and rest timer here.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct WorkoutWidget: Widget {
    let kind = "GymLogWorkoutWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WorkoutWidgetProvider()) { entry in
            WorkoutWidgetView(entry: entry)
        }
        .configurationDisplayName("Current lift")
        .description("Your current exercise, next set and rest timer during a workout.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
