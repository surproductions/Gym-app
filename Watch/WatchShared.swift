import Foundation
import os

/// What the iPhone sends the Watch: today's workout and water. Compiled into both apps.
struct WatchExercise: Codable, Identifiable, Hashable {
    var id: String            // program slot id
    var exerciseID: String    // what's actually being done (a swap if one is set)
    var name: String
    var scheme: String
    var weight: Double?
    var setsDone: Int
    var targetSets: Int
    var rest: Int
    var timed: Bool
    var assisted: Bool
    var lastReps: Int?
    var repTop: Int?
    var done: Bool
    /// Muscles worked, main one first. Optional so data from an older iPhone app still loads.
    var muscles: [String]? = nil
}

struct WatchContext: Codable {
    var personName: String
    var dayTitle: String
    var colorIndex: Int
    var inProgress: Bool
    var exercises: [WatchExercise]
    var waterOz: Double
    var waterGoalOz: Double
    var inML: Bool
    var updated: Date
    /// Weights in kilograms on the iPhone (they're always sent in pounds). Optional so data from an older iPhone app
    /// still loads.
    var inKg: Bool? = nil
}

extension WatchContext {
    /// This on a later day, before the iPhone has sent anything new: no water yet and, unless the workout is still
    /// going (past midnight), nothing logged or ticked. nil when it's from today.
    func onNewDay(_ now: Date = .now) -> WatchContext? {
        guard updated < now, !Calendar.current.isDate(updated, inSameDayAs: now) else { return nil }
        var c = self
        c.updated = now
        c.waterOz = 0
        if !inProgress || now.timeIntervalSince(updated) > 3 * 3600 {
            c.inProgress = false
            for i in c.exercises.indices {
                c.exercises[i].setsDone = 0
                c.exercises[i].done = false
            }
        }
        return c
    }
}

enum WatchKeys {
    static let context = "ctx"
    static let action = "action"
    /// "What's current?", asked when the Watch app is opened; the answer comes back in the reply.
    static let refresh = "refresh"
    static let logSet = "logSet"
    static let addWater = "addWater"
    static let toggleDone = "toggleDone"
    static let slotID = "slotID"
    static let exerciseID = "exerciseID"
    static let weight = "weight"
    static let reps = "reps"
    static let ounces = "oz"
    /// When it happened, a name of its own (so a repeat is recognised), and ticked or not.
    static let date = "date"
    static let id = "id"
    static let done = "done"
    // heart rate from the Watch's workout
    static let heartLive = "heartLive"
    static let heartSummary = "heartSummary"
    static let bpm = "bpm"
    static let avgHR = "avgHR"
    static let maxHR = "maxHR"
    static let kcal = "kcal"
    static let start = "start"
    static let end = "end"
}

/// How the link between the iPhone and the Watch is doing, in iOS's log (for Tools/probe/watch.sh; not in the app that's given out).
func watchLog(_ what: @autoclosure () -> String) {
    #if DEBUG
    let text = what()
    Logger(subsystem: "gymlog.link", category: "watch").notice("\(text, privacy: .public)")
    #endif
}
