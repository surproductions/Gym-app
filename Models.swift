import Foundation
import SwiftData

@Model
final class Person {
    var id: UUID
    var name: String
    var goalWeight: Double?
    var createdAt: Date
    /// Daily food targets; nil means "use the suggested target".
    var calorieTarget: Double? = nil
    var proteinTarget: Double? = nil
    /// Daily water goal in ounces; nil = suggested from body weight.
    var waterGoal: Double? = nil
    /// Height in inches (shown in cm when using kilograms); nil until set.
    var height: Double? = nil
    /// From first-time setup, for calorie targets; nil until set.
    var birthYear: Int? = nil
    /// "male" or "female"; nil means not given.
    var sex: String? = nil

    init(name: String, goalWeight: Double? = nil) {
        self.id = UUID()
        self.name = name
        self.goalWeight = goalWeight
        self.createdAt = .now
    }

    /// What someone is called when setup was skipped.
    static let noName = "Me"

    /// The name, or nil when none was given.
    var givenName: String? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty || n == Person.noName ? nil : n
    }

    /// "Sam's workout", or "My workout" without a name.
    func whose(_ thing: String) -> String { givenName.map { "\($0)'s \(thing)" } ?? "My \(thing)" }
}

/// Something one person logged.
protocol Logged { var personID: UUID { get } }
extension Session: Logged {}
extension WeightEntry: Logged {}
extension BodyWeight: Logged {}
extension SetEntry: Logged {}
extension FoodEntry: Logged {}
extension WaterEntry: Logged {}

extension Sequence where Element: Logged {
    /// What this person logged. The person is looked up once: asking for the id again with each of thousands of entries
    /// takes as long as going through them.
    func of(_ person: Person) -> [Element] {
        let id = person.id
        return filter { $0.personID == id }
    }
}

/// One gym visit for one person. `endedAt == nil` means it's in progress.
@Model
final class Session {
    var id: UUID
    var personID: UUID
    var dayID: String
    var startedAt: Date
    var endedAt: Date?
    var completedIDs: [String]
    var totalCount: Int
    /// Program exercise id → the exercise done in its place this session.
    var swaps: [String: String] = [:]
    /// From the Apple Watch, when heart rate was tracked.
    var avgHeartRate: Double? = nil
    var maxHeartRate: Double? = nil
    var activeCalories: Double? = nil

    init(personID: UUID, dayID: String, totalCount: Int, startedAt: Date = .now) {
        self.id = UUID()
        self.personID = personID
        self.dayID = dayID
        self.startedAt = startedAt
        self.endedAt = nil
        self.completedIDs = []
        self.totalCount = totalCount
    }

    var isFinished: Bool { endedAt != nil }
    var isComplete: Bool { completedIDs.count >= totalCount }
    /// Never below 0, also when the phone's clock was set back during the workout.
    var duration: TimeInterval { max(0, (endedAt ?? .now).timeIntervalSince(startedAt)) }
    /// Still open but started on an earlier day, more than a few hours ago: left unfinished, not in progress.
    var isStale: Bool { isStale(at: .now) }
    func isStale(at now: Date) -> Bool {
        !isFinished && !Calendar.current.isDate(startedAt, inSameDayAs: now) && now.timeIntervalSince(startedAt) > 3 * 3600
    }

    /// Whether a set belongs to this workout, not to one done earlier the same day.
    func includes(_ set: SetEntry) -> Bool { set.date >= startedAt }

    /// From when sets count as this workout's: its start, also when it runs past midnight. With no workout going
    /// (or one left open from an earlier day), from the start of today.
    static func currentSets(from open: Session?) -> Date {
        let today = Calendar.current.startOfDay(for: .now)
        guard let open, !open.isStale else { return today }
        return open.startedAt
    }

    /// Before when sets count as an earlier day's: today's start, or this workout's when it began before midnight.
    static func earlierSets(before open: Session?) -> Date {
        min(Calendar.current.startOfDay(for: .now), currentSets(from: open))
    }

    /// When a workout left open from an earlier day ended, for saving it as it was: two minutes after its last set
    /// that day, or an hour after it started.
    func staleEnd(sets: [SetEntry]) -> Date {
        let cal = Calendar.current
        let last = sets.filter { $0.personID == personID && $0.date >= startedAt && cal.isDate($0.date, inSameDayAs: startedAt) }
            .map(\.date).max()
        return last.map { $0.addingTimeInterval(120) } ?? startedAt.addingTimeInterval(60 * 60)
    }
}

/// The weight someone used on an exercise on a given day (one per day per exercise).
@Model
final class WeightEntry {
    var personID: UUID
    var exerciseID: String
    var weight: Double
    var date: Date
    /// What the weight meant (a `LoadKind`); nil = logged before anyone picked, so it's whatever the exercise is.
    var loadKind: String? = nil

    init(personID: UUID, exerciseID: String, weight: Double, date: Date = .now, loadKind: String? = nil) {
        self.loadKind = loadKind
        self.personID = personID
        self.exerciseID = exerciseID
        self.weight = weight
        self.date = date
    }
}

@Model
final class BodyWeight {
    var personID: UUID
    var weight: Double
    var date: Date

    init(personID: UUID, weight: Double, date: Date = .now) {
        self.personID = personID
        self.weight = weight
        self.date = date
    }
}

/// One logged set. `reps` holds seconds for timed holds.
@Model
final class SetEntry {
    var id: UUID
    var personID: UUID
    var exerciseID: String
    var date: Date
    var setIndex: Int
    var weight: Double
    var reps: Int
    /// How hard it felt, as reps left in the tank: 3 = easy (3+ left), 2 = good, 1 = hard, 0 = max. nil = not rated.
    var effort: Int? = nil
    /// What the weight meant (a `LoadKind`); nil = logged before anyone picked, so it's whatever the exercise is.
    var loadKind: String? = nil

    init(personID: UUID, exerciseID: String, setIndex: Int, weight: Double, reps: Int, date: Date = .now,
         loadKind: String? = nil) {
        self.loadKind = loadKind
        self.id = UUID()
        self.personID = personID
        self.exerciseID = exerciseID
        self.setIndex = setIndex
        self.weight = weight
        self.reps = reps
        self.date = date
    }
}

/// One meal or snack.
@Model
final class FoodEntry {
    var id: UUID
    var personID: UUID
    var date: Date
    var name: String
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    /// JSON of the individual items, so a meal can be reviewed later.
    var itemsJSON: String
    @Attribute(.externalStorage) var photo: Data?

    init(personID: UUID, name: String, calories: Double, protein: Double, carbs: Double, fat: Double,
         itemsJSON: String = "[]", photo: Data? = nil, date: Date = .now) {
        self.id = UUID()
        self.personID = personID
        self.name = name
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.itemsJSON = itemsJSON
        self.photo = photo
        self.date = date
    }
}

/// Water drunk, always stored in fluid ounces.
@Model
final class WaterEntry {
    var id: UUID
    var personID: UUID
    var date: Date
    var ounces: Double

    init(personID: UUID, ounces: Double, date: Date = .now) {
        self.id = UUID()
        self.personID = personID
        self.ounces = ounces
        self.date = date
    }
}
