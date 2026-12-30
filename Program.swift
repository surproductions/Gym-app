import SwiftUI
import UIKit
import Observation

struct Exercise: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var sets: Int
    /// Rep target as written, e.g. "6–8", "10", "max", "30–60 s".
    var reps: String
    /// false = bodyweight move; the weight box means "added weight"
    var weighted: Bool
    /// suggested rest between sets, in seconds
    var rest: Int
    /// how much to add when it's time to go up
    var step: Double
    /// With `weighted`, says what the weight means (see `load`). true = a machine or band helps, so less weight is
    /// harder; nil = nobody has picked, so the name decides.
    var assisted: Bool? = nil
    /// Muscle groups this works, for weekly volume. nil = use the built-in guess.
    var muscles: [String]? = nil

    var scheme: String { "\(sets) × \(reps)" }

    var muscleGroups: [Muscle] {
        if let muscles { return muscles.compactMap(Muscle.init(rawValue:)) }
        let guess = Muscle.guess(id: id, name: name)
        // A custom exercise the name doesn't give away: use the muscles Claude listed with its animation.
        if guess.isEmpty, let fromAI = AIMoves.shared.muscles(named: name) { return fromAI }
        return guess
    }

    /// Time-based holds (plank, carries) log seconds instead of reps: a number with an "s" after it ("45 s", "30–60s").
    /// It's asked for every set in the history when records are worked out, so it just reads through the letters;
    /// with a regular expression, ticking off the last exercise held the app up.
    var isTimed: Bool {
        var found = 0   // 1 after a number (and spaces), 2 after the "s" that follows it
        for c in reps.unicodeScalars {
            let digit = c.isASCII ? ("0"..."9").contains(c) : c.properties.numericType == .decimal
            if found == 2 {
                // "45 sets" isn't a time: the "s" has to end the word.
                if !digit && c != "_" && !c.properties.isAlphabetic { return true }
                found = 0
            }
            if digit { found = 1 } else if found == 1, c == "s" { found = 2 } else if found == 1, c.properties.isWhitespace { continue } else { found = 0 }
        }
        return found == 2
    }

    /// Highest rep number in the target ("6–8" → 8, "10 / leg" → 10). nil for timed or "max" targets.
    var repTop: Int? {
        if isTimed { return nil }
        return reps.split(whereSeparator: { !$0.isNumber }).compactMap { Typed.whole(String($0), digits: 4) }.max()
    }

    static func custom(name: String) -> Exercise {
        // Weighted unless the name says it's a bodyweight move; the program editor can change it.
        Exercise(id: "x-" + UUID().uuidString.prefix(8).lowercased(), name: name, sets: 3, reps: "8–12",
                 weighted: LoadKind.guess(name) != .added, rest: 90, step: 5)
    }
}

struct WorkoutDay: Identifiable, Codable, Hashable {
    var id: String
    var short: String
    var title: String
    var exercises: [Exercise]
}

/// The editable training program, saved on the phone. Views read it through `Program`.
@Observable
final class ProgramStore {
    static let shared = ProgramStore()

    private static let key = "programV1"
    private static let extrasKey = "programExtrasV1"

    var days: [WorkoutDay] { didSet { keepRemoved(from: oldValue); save() } }
    /// Exercises used as swaps that aren't in the program, kept so their history and charts stay.
    var extras: [Exercise] { didSet { save() } }

    /// Days and exercises that were in the program before (another plan, deleted, reset): past workouts keep their
    /// name, and what was logged on those exercises stays in Progress.
    struct Past: Codable, Equatable {
        var days: [WorkoutDay] = []
        var exercises: [Exercise] = []
    }
    private static let pastKey = "programPastV1"
    private(set) var past = Past()

    private func keepRemoved(from old: [WorkoutDay]) {
        let dayIDs = Set(days.map(\.id)), exerciseIDs = Set(days.flatMap(\.exercises).map(\.id))
        var new = past
        for d in old where !dayIDs.contains(d.id) {
            new.days.removeAll { $0.id == d.id }
            new.days.append(d)
        }
        for e in old.flatMap(\.exercises) where !exerciseIDs.contains(e.id) {
            new.exercises.removeAll { $0.id == e.id }
            new.exercises.append(e)
        }
        setPast(new)
    }

    /// Adds what a backup kept, without replacing anything this phone knows.
    func mergePast(_ other: Past) {
        var new = past
        new.days += other.days.filter { d in !(days + past.days).contains { $0.id == d.id } }
        new.exercises += other.exercises.filter { e in
            !(days.flatMap(\.exercises) + extras + past.exercises).contains { $0.id == e.id }
        }
        setPast(new)
    }

    func setPast(_ new: Past) {
        guard new != past else { return }
        past = new
        if let data = try? JSONEncoder().encode(new) { UserDefaults.standard.set(data, forKey: Self.pastKey) }
    }

    private init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: Self.key), let saved = try? JSONDecoder().decode([WorkoutDay].self, from: data),
           !saved.isEmpty {
            days = saved
        } else {
            // Never lose a custom program: if saved data can't be read, keep a copy before falling back.
            if let data = d.data(forKey: Self.key) {
                d.set(data, forKey: Self.key + "-unreadable-\(Int(Date.now.timeIntervalSince1970))")
            }
            days = ProgramStore.defaultDays
        }
        if let data = d.data(forKey: Self.extrasKey), let saved = try? JSONDecoder().decode([Exercise].self, from: data) {
            extras = saved
        } else {
            extras = []
        }
        if let data = d.data(forKey: Self.pastKey), let saved = try? JSONDecoder().decode(Past.self, from: data) {
            past = saved
        }

        // One-time move to the 5-day, Monday–Friday split.
        if !d.bool(forKey: "migratedTo5Day") {
            if !days.contains(where: { $0.id == ProgramStore.day5.id }) && days.count < 7 {
                days.append(ProgramStore.day5)
            }
            d.set("2,3,4,5,6", forKey: "trainingDays")
            d.set(true, forKey: "migratedTo5Day")
            save()
        }
    }

    private func save() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(days) { d.set(data, forKey: Self.key) }
        if let data = try? JSONEncoder().encode(extras) { d.set(data, forKey: Self.extrasKey) }
    }

    func resetToDefault() { days = ProgramStore.defaultDays }

    /// The same exercise can be on several days: they all change together.
    func setLoad(_ kind: LoadKind, exercise id: String) {
        var new = days
        for d in new.indices {
            for e in new[d].exercises.indices where new[d].exercises[e].id == id { new[d].exercises[e].load = kind }
        }
        if new != days { days = new }
        for i in extras.indices where extras[i].id == id && extras[i].load != kind { extras[i].load = kind }
    }

    /// Its name, muscles and weight jumps are about the exercise, not the day: an edit counts on every day it's on.
    /// Sets, reps and rest are each day's own.
    func matchOtherDays(_ ex: Exercise) {
        var new = days
        for d in new.indices {
            for e in new[d].exercises.indices where new[d].exercises[e].id == ex.id {
                new[d].exercises[e].name = ex.name
                new[d].exercises[e].muscles = ex.muscles
                new[d].exercises[e].step = ex.step
            }
        }
        if new != days { days = new }
    }

    /// Swaps an exercise for another from now on, on every day it's on (a 6-day split has some on two). A day that has
    /// the other one already keeps both as they are.
    func replace(_ slot: Exercise, with choice: Exercise) {
        guard choice.id != slot.id else { return }
        var new = days
        for d in new.indices where !new[d].exercises.contains(where: { $0.id == choice.id }) {
            for e in new[d].exercises.indices where new[d].exercises[e].id == slot.id {
                var updated = choice
                updated.sets = new[d].exercises[e].sets
                new[d].exercises[e] = updated
            }
        }
        guard new != days else { return }
        days = new
        extras.removeAll { $0.id == choice.id }
        // Keep the old exercise's history visible.
        if !new.contains(where: { $0.exercises.contains { $0.id == slot.id } }), !extras.contains(where: { $0.id == slot.id }) {
            extras.append(slot)
        }
    }

    /// Finds an existing exercise by name (program or extras) or creates a new extra for it.
    func exerciseNamed(_ name: String, like template: Exercise) -> Exercise {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let e = (days.flatMap(\.exercises) + extras + past.exercises)
            .first(where: { $0.name.lowercased() == trimmed.lowercased() }) {
            return e
        }
        var e = Exercise.custom(name: trimmed)
        e.sets = template.sets
        e.reps = template.reps
        // The name says what the weight means when it can; otherwise it's like the exercise it stands in for.
        if LoadKind.guess(trimmed) == nil { e.weighted = template.weighted }
        e.rest = template.rest
        e.step = template.step
        extras.append(e)
        return e
    }

    static let defaultDays: [WorkoutDay] = [
        WorkoutDay(id: "d1", short: "Push", title: "Push + Core", exercises: [
            Exercise(id: "bench", name: "Bench press (or DB press)", sets: 4, reps: "6–8", weighted: true, rest: 150, step: 5),
            Exercise(id: "ohp", name: "Overhead press", sets: 3, reps: "8", weighted: true, rest: 120, step: 5),
            Exercise(id: "incdb", name: "Incline dumbbell press", sets: 3, reps: "10", weighted: true, rest: 90, step: 5),
            Exercise(id: "pushdown", name: "Triceps pushdown", sets: 3, reps: "10–12", weighted: true, rest: 75, step: 5),
            Exercise(id: "hang", name: "Hanging knee / leg raise", sets: 3, reps: "10–15", weighted: false, rest: 60, step: 5),
        ]),
        WorkoutDay(id: "d2", short: "Pull", title: "Pull + Core", exercises: [
            Exercise(id: "pullup", name: "Pull-ups (or lat pulldown)", sets: 4, reps: "6–8", weighted: true, rest: 150, step: 5),
            Exercise(id: "row", name: "Barbell or cable row", sets: 4, reps: "8", weighted: true, rest: 120, step: 5),
            Exercise(id: "facepull", name: "Face pull", sets: 3, reps: "12–15", weighted: true, rest: 75, step: 5),
            Exercise(id: "curl", name: "Biceps curl", sets: 3, reps: "10–12", weighted: true, rest: 75, step: 5),
            Exercise(id: "plank", name: "Plank", sets: 3, reps: "30–60 s", weighted: false, rest: 60, step: 5),
        ]),
        WorkoutDay(id: "d3", short: "Legs", title: "Legs + Core", exercises: [
            Exercise(id: "squat", name: "Squat (or leg press)", sets: 4, reps: "6–8", weighted: true, rest: 150, step: 10),
            Exercise(id: "rdl", name: "Romanian deadlift", sets: 3, reps: "8", weighted: true, rest: 120, step: 10),
            Exercise(id: "lunge", name: "Walking lunge", sets: 3, reps: "10 / leg", weighted: true, rest: 90, step: 5),
            Exercise(id: "abwheel", name: "Ab wheel or cable crunch", sets: 3, reps: "10–12", weighted: true, rest: 60, step: 5),
            Exercise(id: "sideplank", name: "Side plank", sets: 3, reps: "30 s / side", weighted: false, rest: 45, step: 5),
        ]),
        WorkoutDay(id: "d4", short: "Upper", title: "Upper Strength", exercises: [
            Exercise(id: "dips", name: "Weighted dips or close-grip bench", sets: 3, reps: "8", weighted: true, rest: 120, step: 5),
            Exercise(id: "chin", name: "Chin-ups", sets: 3, reps: "max", weighted: true, rest: 120, step: 5),
            Exercise(id: "dbohp", name: "Dumbbell shoulder press", sets: 3, reps: "10", weighted: true, rest: 90, step: 5),
            Exercise(id: "dbrow", name: "Dumbbell row", sets: 3, reps: "10 / arm", weighted: true, rest: 90, step: 5),
            Exercise(id: "lateral", name: "Lateral raise", sets: 3, reps: "12–15", weighted: true, rest: 60, step: 5),
            Exercise(id: "carry", name: "Farmer's carry", sets: 3, reps: "30–40 s", weighted: true, rest: 75, step: 10),
        ]),
        day5,
    ]

    static let day5 = WorkoutDay(id: "d5", short: "Arms", title: "Arms, Shoulders + Core", exercises: [
        Exercise(id: "seatedpress", name: "Seated dumbbell shoulder press", sets: 3, reps: "8–10", weighted: true, rest: 120, step: 5),
        Exercise(id: "cablelat", name: "Cable or dumbbell lateral raise", sets: 4, reps: "12–15", weighted: true, rest: 60, step: 2.5),
        Exercise(id: "ezcurl", name: "EZ-bar or barbell curl", sets: 3, reps: "8–12", weighted: true, rest: 90, step: 5),
        Exercise(id: "cgpush", name: "Close-grip push-ups or dips", sets: 3, reps: "10–12", weighted: false, rest: 75, step: 5),
        Exercise(id: "inclinecurl", name: "Incline dumbbell curl", sets: 3, reps: "10–12", weighted: true, rest: 60, step: 5),
        Exercise(id: "ohext", name: "Overhead triceps extension", sets: 3, reps: "10–12", weighted: true, rest: 60, step: 5),
        Exercise(id: "legraise5", name: "Hanging leg raise or L-sit hold", sets: 3, reps: "max", weighted: false, rest: 60, step: 5),
        Exercise(id: "crunch5", name: "Ab wheel or cable crunch", sets: 3, reps: "10–12", weighted: true, rest: 60, step: 5),
    ])

    /// Ready-made swaps offered for each program exercise.
    static let suggestedSwaps: [String: [String]] = [
        "bench": ["Dumbbell bench press", "Machine chest press", "Push-ups"],
        "ohp": ["Seated dumbbell press", "Machine shoulder press", "Landmine press"],
        "incdb": ["Incline barbell press", "Incline machine press", "Low-to-high cable fly"],
        "pushdown": ["Overhead cable extension", "Skull crushers", "Close-grip push-ups"],
        "hang": ["Captain's chair leg raise", "Lying leg raise", "Reverse crunch"],
        "pullup": ["Lat pulldown", "Assisted pull-up", "Single-arm cable pulldown"],
        "row": ["Seated cable row", "Chest-supported row", "T-bar row"],
        "facepull": ["Rear delt fly", "Band pull-apart", "Reverse pec deck"],
        "curl": ["Hammer curl", "Cable curl", "Preacher curl"],
        "plank": ["Dead bug", "Hollow hold", "Ab wheel"],
        "squat": ["Leg press", "Hack squat", "Goblet squat"],
        "rdl": ["Lying leg curl", "Seated leg curl", "Hip thrust", "Single-leg DB RDL", "Cable pull-through"],
        "lunge": ["Bulgarian split squat", "Step-ups", "Reverse lunge"],
        "abwheel": ["Cable crunch", "Decline sit-up", "Hanging leg raise"],
        "sideplank": ["Pallof press", "Suitcase carry", "Side bend"],
        "dips": ["Close-grip bench press", "Assisted dips", "Machine dip", "Bench dips"],
        "chin": ["Lat pulldown (underhand)", "Assisted chin-up", "Negative chin-ups"],
        "dbohp": ["Arnold press", "Machine shoulder press", "Seated barbell press"],
        "dbrow": ["Seated cable row", "Machine row", "Meadows row"],
        "lateral": ["Cable lateral raise", "Machine lateral raise", "Upright row"],
        "carry": ["Suitcase carry", "Trap bar hold", "Plate pinch hold"],
        "seatedpress": ["Machine shoulder press", "Arnold press", "Pike push-ups"],
        "cablelat": ["Machine lateral raise", "Lean-away lateral raise", "Upright row"],
        "ezcurl": ["Dumbbell curl", "Cable curl", "Hammer curl"],
        "cgpush": ["Assisted dips", "Bench dips", "Diamond push-ups"],
        "inclinecurl": ["Preacher curl", "Bayesian cable curl", "Spider curl"],
        "ohext": ["Skull crushers", "Cable pushdown", "Single-arm overhead extension"],
        "legraise5": ["Captain's chair leg raise", "Hollow hold", "Dead bug"],
        "crunch5": ["Decline sit-up", "Cable crunch", "Dragon flag negatives"],
    ]
}

enum Program {
    static var days: [WorkoutDay] { ProgramStore.shared.days }

    /// Every exercise the app knows, including swaps and ones no longer in the program.
    static var allExercises: [Exercise] {
        let store = ProgramStore.shared
        var seen = Set<String>()
        return (store.days.flatMap(\.exercises) + store.extras + store.past.exercises + builtIn)
            .filter { seen.insert($0.id).inserted }
    }

    /// The ones in use: the program's, swaps and the travel versions.
    static var usedExercises: [Exercise] {
        var seen = Set<String>()
        return (ProgramStore.shared.days.flatMap(\.exercises) + ProgramStore.shared.extras + TravelCatalog.all)
            .filter { seen.insert($0.id).inserted }
    }

    /// The ones that come with the app: every plan's and the travel versions.
    private static let builtIn: [Exercise] = PlanLibrary.all.flatMap(\.days).flatMap(\.exercises) + TravelCatalog.all
    private static let builtInByID = Dictionary(builtIn.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static func day(_ id: String) -> WorkoutDay {
        days.first { $0.id == id } ?? days.first ?? ProgramStore.defaultDays[0]
    }

    /// The day a workout was, also when that day isn't in the program any more (`day` gives the first one then, and
    /// every workout from before a plan switch had that day's name).
    static func day(of s: Session) -> WorkoutDay {
        if let known = pastDay(s.dayID) { return known }
        return s.isFinished ? WorkoutDay(id: s.dayID, short: "Workout", title: "Workout", exercises: []) : day(s.dayID)
    }

    /// A day by id: this program's, one it had before or another plan's. nil when nothing has it.
    static func pastDay(_ id: String) -> WorkoutDay? {
        days.first { $0.id == id } ?? ProgramStore.shared.past.days.first { $0.id == id }
            ?? PlanLibrary.all.lazy.flatMap(\.days).first { $0.id == id }
    }

    /// Its place in the program, for its number and colour (in its own plan, for a day from another one).
    static func index(of id: String) -> Int {
        days.firstIndex { $0.id == id }
            ?? PlanLibrary.all.lazy.compactMap { $0.days.firstIndex { $0.id == id } }.first ?? 0
    }

    /// The same exercise `allExercises` has, without making the whole list: it's asked for once per logged set.
    static func exercise(_ id: String) -> Exercise? {
        let store = ProgramStore.shared
        for d in store.days { if let e = d.exercises.first(where: { $0.id == id }) { return e } }
        return store.extras.first { $0.id == id } ?? store.past.exercises.first { $0.id == id } ?? builtInByID[id]
    }
}

extension WorkoutDay {
    var color: Color { DayPalette.color(Program.index(of: id)) }
}

// MARK: - Small helpers

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? startOfDay(for: date)
    }
}

/// Weights are always stored in pounds; this shows and reads them in the unit picked in Settings.
enum Units {
    static let key = "useKilograms"
    static let lbPerKg = 2.2046226218

    static var isKg: Bool { UserDefaults.standard.bool(forKey: key) }
    /// "lb" or "kg".
    static var unit: String { isKg ? "kg" : "lb" }
    /// A stored pound value in the display unit.
    static func show(_ lb: Double) -> Double { isKg ? lb / lbPerKg : lb }
    /// A value typed in the display unit, back to pounds for storage.
    static func toLb(_ shown: Double) -> Double { isKg ? shown * lbPerKg : shown }
    /// The −/+ step on weight controls, in the display unit.
    static func stepShown(forLbStep lb: Double) -> Double {
        isKg ? kgStep(lb) : (lb < 5 ? lb : 5)
    }
    /// The step auto-progression adds, in pounds (2.5 kg rather than 5 lb when using kilograms).
    static func progressionStepLb(_ lb: Double) -> Double {
        isKg ? toLb(kgStep(lb)) : lb
    }
    /// 2.5 lb → 1.25 kg, 5 lb → 2.5 kg, 10 lb → 5 kg.
    private static func kgStep(_ lb: Double) -> Double { lb < 5 ? 1.25 : (lb < 10 ? 2.5 : 5) }
    /// Text typed in the display unit, as pounds (nil if it isn't a number).
    static func parse(_ text: String) -> Double? { Typed.number(text).map(toLb) }
    /// The same for something that can't be 0, like body weight or a goal.
    static func parseAboveZero(_ text: String) -> Double? { parse(text).flatMap { $0 > 0 ? $0 : nil } }

    // Distances are kept in miles. Kilograms in Settings means kilometers too, like centimeters for height.
    static let kmPerMile = 1.609344
    static var distance: String { isKg ? "km" : "mi" }
    static func showDistance(_ miles: Double) -> Double { isKg ? miles * kmPerMile : miles }
    static func toMiles(_ shown: Double) -> Double { isKg ? shown / kmPerMile : shown }
}

/// A stored (pound) weight as text in the display unit: "135" or "61.2". Quarters keep both decimals ("11.25"), since
/// that's how small plates add up: rounded, each tap of + would drift a little further off.
func formatWeight(_ value: Double?) -> String {
    guard let lb = value else { return "" }
    let shown = Units.show(lb), quarter = (shown * 4).rounded() / 4
    return formatNumber(abs(shown - quarter) < 0.005 ? quarter : (shown * 10).rounded() / 10)
}

/// A number with only the decimals it needs, two at most: "5", "2.5", "1.25".
func formatNumber(_ v: Double) -> String {
    let hundredths = Int((v * 100).rounded())
    if hundredths % 100 == 0 { return String(hundredths / 100) }
    return String(format: hundredths % 10 == 0 ? "%.1f" : "%.2f", Double(hundredths) / 100)
}

/// A weight in pounds, whatever the display unit (for text sent to Claude and spreadsheet exports, which say "lb").
func formatPounds(_ value: Double?) -> String {
    guard let v = value else { return "" }
    return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600
    let m = (total % 3600) / 60
    if h > 0 { return "\(h)h \(m)m" }
    return "\(m)m"
}

func formatClock(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return "\(s / 60):" + String(format: "%02d", s % 60)
}

/// Estimated one-rep max (Epley). Used to compare sets with different reps.
func estimatedMax(weight: Double, reps: Int) -> Double {
    guard reps > 0 else { return 0 }
    return reps == 1 ? weight : weight * (1 + Double(reps) / 30)
}

/// Closes the keyboard from anywhere (used by the floating "Done" buttons).
func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// The day a goal weight is reached at the pace of `trend`, counted from the last weigh-in (the trend's own "now").
/// The same everywhere it's shown. nil when it's moving away from the goal, years off, or already behind us (the last
/// weigh-in is too old to say).
func goalDate(_ goal: Double?, trend: (slope: Double, current: Double)?, from last: Date?, now: Date = .now) -> Date? {
    guard let goal, let trend, let last else { return nil }
    // Works for gaining (goal above, trending up) and losing (goal below, trending down).
    let gaining = goal > trend.current
    guard gaining ? trend.slope > 0.005 : trend.slope < -0.005 else { return nil }
    let days = (goal - trend.current) / trend.slope, cal = Calendar.current
    // Whole days on the calendar: counted in seconds, a date past the clocks going back came out a day early.
    guard days < 3 * 365,
          let date = cal.date(byAdding: .day, value: Int(days.rounded()), to: cal.startOfDay(for: last)) else { return nil }
    return date >= cal.startOfDay(for: now) ? date : nil
}

/// Pounds per day from a least-squares line through recent points; also returns the fitted value at the last date.
func weightTrend(_ points: [(date: Date, weight: Double)], days: Int = 56) -> (slope: Double, current: Double)? {
    guard let lastDate = points.last?.date,
          let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: lastDate) else { return nil }
    let recent = points.filter { $0.date >= cutoff }
    guard recent.count >= 2, let first = recent.first?.date, lastDate.timeIntervalSince(first) >= 3 * 86_400 else { return nil }
    let xs = recent.map { $0.date.timeIntervalSince(first) / 86_400 }
    let ys = recent.map(\.weight)
    let n = Double(xs.count)
    let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
    var sxx = 0.0, sxy = 0.0
    for (x, y) in zip(xs, ys) { sxx += (x - mx) * (x - mx); sxy += (x - mx) * (y - my) }
    guard sxx > 0 else { return nil }
    let slope = sxy / sxx
    let lastX = lastDate.timeIntervalSince(first) / 86_400
    return (slope, my + slope * (lastX - mx))
}

/// How good a set is, for PRs. Bodyweight moves are on one scale from the most help, through none, to the most added
/// weight, then more reps/seconds. Timed: more weight, then more seconds. Anything else: estimated one-rep max.
func setScore(weight: Double, reps: Int, exercise ex: Exercise) -> Double {
    switch ex.load {
    case .assisted: return (1000 - weight) * 1000 + Double(reps)
    case .added: return (1000 + weight) * 1000 + Double(reps)
    case .weight: break
    }
    if ex.isTimed || weight <= 0 { return weight * 1000 + Double(reps) }
    return estimatedMax(weight: weight, reps: reps)
}
