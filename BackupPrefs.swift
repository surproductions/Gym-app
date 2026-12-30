import Foundation

/// What someone picked in the app's settings, as a backup keeps it: kilograms, the theme, rest timers and so on.
///
/// Left out on purpose: keys (they stay on the phone), what iOS has to allow on each phone first (Apple Health and the
/// calendar), and what's only for now (travel mode, short on time).
enum BackupPrefs {
    /// A switch, a number or a text, saved in the file as just that.
    enum Value: Codable, Equatable {
        case on(Bool), number(Double), text(String)

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let v = try? c.decode(Bool.self) {
                self = .on(v)
            } else if let v = try? c.decode(Double.self) {
                self = .number(v)
            } else {
                self = .text(try c.decode(String.self))
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .on(let v): try c.encode(v)
            case .number(let v): try c.encode(v)
            case .text(let v): try c.encode(v)
            }
        }
    }

    static let switches: Set<String> = [
        Units.key, WaterSettings.unitKey,
        WaterSettings.remindersKey, SmartReminders.key, WorkoutNudges.onKey,
        "autoRest", "restFullScreen", "exerciseFullScreen", Warmups.key,
        TrainingSettings.autoProgressKey, AIMoves.autoKey, GymMusic.autoKey,
        NutritionSettings.usdaOnKey, ThemeSettings.matchIconKey, FriendsSync.announceKey,
        HealthSettings.eatBackKey, HealthSettings.saveGymKey, HealthSettings.historyKey,
    ]

    /// Numbers and what they can be.
    static let numbers: [String: ClosedRange<Double>] = [
        TrainingSettings.autoProgressSessionsKey: 1...2,
        WaterSettings.startKey: 0...1439, WaterSettings.endKey: 0...1439, WaterSettings.intervalKey: 60...180,
        CalendarSync.minutesKey: 0...1439, CalendarSync.lengthKey: 30...90,
        PlateMath.barKey + "Lb": 1...200, PlateMath.barKey + "Kg": 1...100,
    ]

    static let texts: Set<String> = [
        ThemeSettings.key, TrainingSettings.splitModeKey, TrainingSettings.travelGearKey, GymMusic.appKey, GymMusic.linkKey,
        NutritionSettings.modelKey, SectionPrefs.key,
    ]

    /// Whether this version of the app knows what to do with a text (another one may have more themes, say).
    private static func known(_ text: String, for key: String) -> Bool {
        switch key {
        case ThemeSettings.key: Theme.all.contains { $0.id == text }
        case TrainingSettings.splitModeKey: SplitMode(rawValue: text) != nil
        case TrainingSettings.travelGearKey: TravelGear(rawValue: text) != nil
        case GymMusic.appKey: GymMusic.App(rawValue: text) != nil
        case NutritionSettings.modelKey: NutritionSettings.models.contains { $0.id == text }
        case GymMusic.linkKey, SectionPrefs.key: text.count <= 2000
        default: false
        }
    }

    /// Everything picked on this phone. What was never touched isn't in it.
    static func picked(in d: UserDefaults = .standard) -> [String: Value] {
        var out: [String: Value] = [:]
        for key in switches { if let v = d.object(forKey: key) as? Bool { out[key] = .on(v) } }
        for key in numbers.keys { if let v = d.object(forKey: key) as? Double, v.isFinite { out[key] = .number(v) } }
        for key in texts { if let v = d.object(forKey: key) as? String { out[key] = .text(v) } }
        return out
    }

    /// Puts a backup's choices in place: all of them on a new phone, and only the ones nobody has made here yet on a
    /// phone that's in use.
    static func restore(_ prefs: [String: Value], newPhone: Bool, in d: UserDefaults = .standard) {
        for (key, value) in prefs where newPhone || d.object(forKey: key) == nil {
            switch value {
            case .on(let v):
                if switches.contains(key) { d.set(v, forKey: key) }
            case .number(let v):
                guard let range = numbers[key], range.contains(v) else { continue }
                if v == v.rounded() { d.set(Int(v), forKey: key) } else { d.set(v, forKey: key) }
            case .text(let v):
                if texts.contains(key), known(v, for: key) { d.set(v, forKey: key) }
            }
        }
    }
}
