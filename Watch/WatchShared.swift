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

#if DEBUG
/// Stands in for Apple's link on simulators, which often don't see each other's apps: `-dbgLink FOLDER` passes the same
/// messages through files in a folder on the Mac. (Tools/probe/watch.sh)
enum FileLink {
    static let folder = UserDefaults.standard.string(forKey: "dbgLink").map { URL(fileURLWithPath: $0, isDirectory: true) }
    private static var timer: Timer?
    private static var count = 0

    /// `latest`: only the newest one counts, like an application context.
    static func send(_ message: [String: Any], to other: String, latest: Bool = false) {
        guard let folder else { return }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: message, format: .binary, options: 0)
            count += 1
            let name = latest ? "latest" : String(format: "%014.0f-%04d", Date.now.timeIntervalSince1970 * 1000, count)
            try data.write(to: folder.appendingPathComponent("\(other)-\(name).plist"), options: .atomic)
            watchLog("file for \(other): \(message[WatchKeys.action] as? String ?? "what's current"), \(data.count) bytes")
        } catch {
            watchLog("file for \(other) failed: \(error)")
        }
    }

    static func listen(as me: String, _ handle: @escaping ([String: Any]) -> Void) {
        guard let folder, timer == nil else { return }
        let look = Timer(timeInterval: 0.3, repeats: true) { _ in
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("\(me)-") && $0.pathExtension == "plist" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for file in files {
                guard let data = try? Data(contentsOf: file) else { continue }
                try? FileManager.default.removeItem(at: file)
                guard let message = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { continue }
                handle(message)
            }
        }
        RunLoop.main.add(look, forMode: .common)
        timer = look
    }
}
#endif
