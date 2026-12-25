import SwiftUI
import ActivityKit

/// Shared by the app and the widget (both targets compile this file).
enum AppGroup {
    /// From Info.plist, so the test copy of the app ("Gym Log Test") keeps its own shared data.
    static let id: String = {
        if let s = Bundle.main.object(forInfoDictionaryKey: "GymLogAppGroup") as? String, !s.isEmpty, !s.hasPrefix("$(") {
            return s
        }
        return "group.com.surproductions.gymlog"
    }()
}

enum DayPalette {
    static let colors: [Color] = [.red, .blue, .orange, .green, .purple, .teal, .pink]
    static func color(_ index: Int) -> Color {
        colors[((index % colors.count) + colors.count) % colors.count]
    }
}

/// A small summary the app writes and the widget reads.
struct WidgetSnapshot: Codable {
    enum Status: Int, Codable { case none = 0, partial = 1, full = 2, inProgress = 3 }

    var personName: String
    // today's workout, when there is activity today
    var currentShort: String
    var currentTitle: String
    var currentColor: Int
    var status: Status
    /// When this was written: the day the status is about, and the week the days done are of.
    var statusDay: Date
    // next workout in the rotation
    var nextShort: String
    var nextTitle: String
    var nextColor: Int
    var nextCount: Int
    // this week
    var weekDone: Int
    var weekTarget: Int
    // water (optional so older saved snapshots still load)
    var waterOz: Double? = nil
    var waterGoalOz: Double? = nil
    var waterDay: Date? = nil
    var waterInML: Bool? = nil
    // the workout going on right now (nil when none)
    var live: LiveWorkoutInfo? = nil
    /// With "Stick to weekdays" each day of the week has its own workout (Sunday's first), so what's up next changes
    /// overnight, with the app closed.
    var weekdays: [Upcoming]? = nil

    struct Upcoming: Codable, Equatable {
        var short: String
        var title: String
        var color: Int
        var count: Int
    }

    /// The workout that's up next on a day.
    func next(on date: Date) -> Upcoming {
        let cal = Calendar.current, i = cal.component(.weekday, from: date) - 1
        if let weekdays, weekdays.indices.contains(i), !cal.isDate(statusDay, inSameDayAs: date) { return weekdays[i] }
        return Upcoming(short: nextShort, title: nextTitle, color: nextColor, count: nextCount)
    }

    static let key = "widgetSnapshot"

    /// Ounces drunk on a day: an earlier day's total counts as zero. The widget's midnight entry is drawn hours ahead,
    /// so this goes by the entry's day and not by the day it is while drawing.
    func ounces(on date: Date) -> Double {
        Calendar.current.isDate(waterDay ?? .distantPast, inSameDayAs: date) ? (waterOz ?? 0) : 0
    }

    static func load() -> WidgetSnapshot? {
        guard let data = UserDefaults(suiteName: AppGroup.id)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let defaults = UserDefaults(suiteName: AppGroup.id),
              let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    static let placeholder = WidgetSnapshot(
        personName: "Me",
        currentShort: "Push", currentTitle: "Push + Core", currentColor: 0,
        status: .none, statusDay: .now,
        nextShort: "Push", nextTitle: "Push + Core", nextColor: 0, nextCount: 5,
        weekDone: 2, weekTarget: 4
    )
}

/// Water shared between the app and the widget's "+ glass" button.
enum WaterShared {
    /// Older builds kept one number here, without the days it was drunk on.
    static let oldPendingKey = "pendingWaterOz"
    /// "seconds since 1970|ounces" for each glass.
    static let pendingKey = "pendingWaterList"
    static let mlPerOz = 29.5735
    /// What the widget's button adds: the amount written on it.
    static func glassOz(ml: Bool) -> Double { ml ? 250 / mlPerOz : 8 }

    /// Called by the widget: remembers water to add and bumps the widget's own number right away.
    static func addFromWidget() {
        guard let d = UserDefaults(suiteName: AppGroup.id) else { return }
        let snap = WidgetSnapshot.load()
        let oz = glassOz(ml: snap?.waterInML ?? false)
        d.set((d.stringArray(forKey: pendingKey) ?? []) + ["\(Date.now.timeIntervalSince1970)|\(oz)"], forKey: pendingKey)
        if var snap {
            let today = Calendar.current.isDateInToday(snap.waterDay ?? .distantPast)
            snap.waterOz = (today ? (snap.waterOz ?? 0) : 0) + oz
            snap.waterDay = .now
            snap.save()
        }
    }

    /// Called by the app: takes the water added from the widget so it can be saved for real, each glass at the time
    /// it was tapped (the app may not open until the next day).
    static func takePending(from defaults: UserDefaults? = UserDefaults(suiteName: AppGroup.id)) -> [(date: Date, oz: Double)] {
        guard let d = defaults else { return [] }
        var out = (d.stringArray(forKey: pendingKey) ?? []).compactMap { line -> (date: Date, oz: Double)? in
            let parts = line.split(separator: "|").compactMap { Double($0) }
            guard parts.count == 2, parts[1] > 0 else { return nil }
            return (Date(timeIntervalSince1970: parts[0]), parts[1])
        }
        d.removeObject(forKey: pendingKey)
        let old = d.double(forKey: oldPendingKey)
        if old > 0 {
            d.removeObject(forKey: oldPendingKey)
            out.append((.now, old))
        }
        return out
    }

    static func format(_ oz: Double, ml: Bool) -> String {
        ml ? "\(Int((oz * mlPerOz).rounded())) ml" : "\(Int(oz.rounded())) oz"
    }
}

/// The workout in progress, shown on the Lock Screen, Dynamic Island and the Workout widget.
struct LiveWorkoutInfo: Codable, Hashable {
    var dayTitle: String
    var colorIndex: Int
    var startedAt: Date
    var exercise: String
    var setText: String
    var restEnd: Date?
    var done: Int
    var total: Int
    /// The rest leads into a new exercise (the previous one was just finished). Optional so older data still loads.
    var nextUp: Bool? = nil

    /// From here on it was left open rather than going on, like the app's `Session.isStale`: the next day, and more than
    /// three hours after it started. The app may not have been opened since.
    var leftOpen: Date {
        let cal = Calendar.current
        let nextDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: startedAt)) ?? startedAt.addingTimeInterval(86_400)
        return max(nextDay, startedAt.addingTimeInterval(3 * 3600))
    }
}

struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var info: LiveWorkoutInfo
    }
    var dayTitle: String
}
