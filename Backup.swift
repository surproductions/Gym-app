import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Backup file format

struct BackupFile: Codable {
    struct PersonRec: Codable {
        var id: UUID; var name: String; var goalWeight: Double?; var createdAt: Date
        var calorieTarget: Double? = nil; var proteinTarget: Double? = nil
        var waterGoal: Double? = nil
        /// Inches. Added in 2.0 setup; older backups don't have it.
        var height: Double? = nil
        var birthYear: Int? = nil
        var sex: String? = nil
    }
    struct WaterRec: Codable { var id: UUID; var personID: UUID; var date: Date; var ounces: Double }
    struct SessionRec: Codable {
        var id: UUID; var personID: UUID; var dayID: String
        var startedAt: Date; var endedAt: Date?; var completedIDs: [String]; var totalCount: Int
        var swaps: [String: String]? = nil
        /// From the Apple Watch, when heart rate was tracked. Older versions of the app skip these.
        var avgHeartRate: Double? = nil
        var maxHeartRate: Double? = nil
        var activeCalories: Double? = nil
    }
    struct SetRec: Codable {
        var id: UUID; var personID: UUID; var exerciseID: String; var date: Date
        var setIndex: Int; var weight: Double; var reps: Int
        /// Version 5: how hard the set felt (reps left), when rated.
        var effort: Int? = nil
        /// Version 6: whether the weight was lifted, added to the body or help.
        var loadKind: String? = nil
    }
    struct FoodRec: Codable {
        var id: UUID; var personID: UUID; var date: Date; var name: String
        var calories: Double; var protein: Double; var carbs: Double; var fat: Double; var itemsJSON: String
    }
    struct WeightRec: Codable { var personID: UUID; var exerciseID: String; var weight: Double; var date: Date; var loadKind: String? = nil }
    struct BodyRec: Codable { var personID: UUID; var weight: Double; var date: Date }
    /// A person's friends key, so friends reconnect after restoring on a new phone.
    struct FriendKeyRec: Codable {
        var personID: UUID
        var secret: String
        var me: FriendMe?
    }
    struct SettingsRec: Codable {
        var trainingDays: String; var remindersOn: Bool; var reminderMinutes: Int; var activePersonID: String
    }

    var app = "GymLog"
    var version = 1
    var exportedAt = Date()
    var people: [PersonRec]
    var sessions: [SessionRec]
    var weights: [WeightRec]
    var bodyWeights: [BodyRec]
    var settings: SettingsRec?
    // Added in version 2 (older backups simply don't have these).
    var sets: [SetRec]? = nil
    var foods: [FoodRec]? = nil
    var program: [WorkoutDay]? = nil
    var extras: [Exercise]? = nil
    var water: [WaterRec]? = nil
    // Added in version 3: animations Claude made for your exercises.
    var aiAnimations: [String: MoveSpec]? = nil
    // Added in version 4: friends keys (restoring on a new phone keeps your friends).
    var friends: [FriendKeyRec]? = nil
    // Added in version 5: a note per person and exercise ("personID|exerciseID" → text).
    var exerciseNotes: [String: String]? = nil
    // Added in version 6: what each person's weight means per exercise ("personID|exerciseID" → LoadKind).
    var exerciseLoads: [String: String]? = nil
    // Added in version 7: days and exercises no longer in the program, for the names and charts of past workouts.
    var past: ProgramStore.Past? = nil
    // Added in version 8: each person's meals for one-tap logging (person ID → meals), and the choices in Settings.
    var savedMeals: [String: [SavedMeal]]? = nil
    var preferences: [String: BackupPrefs.Value]? = nil
    /// Damaged entries left out while reading the file (never saved in it).
    var skipped = 0

    /// Everything that goes in the file. New sections are always optional, so every older backup still reads,
    /// and older versions of the app ignore sections they don't know.
    enum CodingKeys: String, CodingKey {
        case app, version, exportedAt, people, sessions, weights, bodyWeights, settings
        case sets, foods, program, extras, water, aiAnimations, friends, exerciseNotes, exerciseLoads, past
        case savedMeals, preferences
    }

    var summary: String {
        let workouts = sessions.filter { $0.endedAt != nil }.count
        var parts = ["\(people.count) \(people.count == 1 ? "person" : "people")", plural(workouts, "workout"),
                     plural(weights.count, "weight log")]
        if let n = sets?.count, n > 0 { parts.append(plural(n, "set")) }
        if let n = foods?.count, n > 0 { parts.append(plural(n, "meal")) }
        if let n = savedMeals?.values.map(\.count).reduce(0, +), n > 0 { parts.append(plural(n, "saved meal")) }
        if let n = aiAnimations?.count, n > 0 { parts.append(plural(n, "AI animation")) }
        if let n = friends?.count, n > 0 { parts.append("friends for \(n) \(n == 1 ? "person" : "people")") }
        if skipped > 0 { parts.append("\(skipped) damaged \(skipped == 1 ? "entry" : "entries") skipped") }
        return parts.joined(separator: ", ")
    }
}

extension BackupFile {
    /// Reads a backup from any version of the app. Sections an older version didn't write come back empty,
    /// and an entry that can't be read is skipped instead of failing the whole file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var skippedCount = 0
        func list<T: Decodable>(_ key: CodingKeys) -> [T]? {
            guard c.contains(key), let lossy = try? c.decode(LossyArray<T>.self, forKey: key) else { return nil }
            skippedCount += lossy.skipped
            return lossy.elements
        }
        app = (try? c.decodeIfPresent(String.self, forKey: .app)) ?? ""
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        exportedAt = (try? c.decodeIfPresent(Date.self, forKey: .exportedAt)) ?? Date()
        people = list(.people) ?? []
        sessions = list(.sessions) ?? []
        weights = list(.weights) ?? []
        bodyWeights = list(.bodyWeights) ?? []
        settings = try? c.decodeIfPresent(SettingsRec.self, forKey: .settings)
        sets = list(.sets)
        foods = list(.foods)
        // The program is all or nothing, so a damaged one never replaces yours with part of it.
        program = try? c.decodeIfPresent([WorkoutDay].self, forKey: .program)
        extras = list(.extras)
        water = list(.water)
        if let raw = try? c.decodeIfPresent([String: LossyValue<MoveSpec>].self, forKey: .aiAnimations) {
            aiAnimations = raw.compactMapValues(\.value)
        } else {
            aiAnimations = nil
        }
        friends = list(.friends)
        exerciseNotes = try? c.decodeIfPresent([String: String].self, forKey: .exerciseNotes)
        exerciseLoads = try? c.decodeIfPresent([String: String].self, forKey: .exerciseLoads)
        past = try? c.decodeIfPresent(ProgramStore.Past.self, forKey: .past)
        if let raw = try? c.decodeIfPresent([String: LossyValue<LossyArray<SavedMeal>>].self, forKey: .savedMeals) {
            savedMeals = raw.compactMapValues(\.value?.elements)
            skippedCount += raw.values.reduce(0) { $0 + ($1.value?.skipped ?? 1) }
        } else {
            savedMeals = nil
        }
        preferences = (try? c.decodeIfPresent([String: LossyValue<BackupPrefs.Value>].self, forKey: .preferences))?
            .compactMapValues(\.value)
        skipped = skippedCount
        leaveOutTheImpossible()
    }

    /// Entries with an amount or a date nobody could have logged are damage too (a changed digit in the file, not a
    /// heavy lift), and one of them would throw off every total and chart it's in.
    fileprivate mutating func leaveOutTheImpossible() {
        let first = Date(timeIntervalSince1970: 946_684_800), last = Date(timeIntervalSince1970: 4_102_444_800)   // 2000 to 2100
        func real(_ d: Date) -> Bool { d >= first && d <= last }
        func keep<T>(_ list: inout [T], _ fine: (T) -> Bool) {
            let good = list.filter(fine)
            skipped += list.count - good.count
            list = good
        }
        func keep<T>(_ list: inout [T]?, _ fine: (T) -> Bool) {
            guard var some = list else { return }
            keep(&some, fine)
            list = some
        }
        keep(&sessions) { real($0.startedAt) && $0.endedAt.map(real) != false && (0...1000).contains($0.totalCount) }
        keep(&weights) { real($0.date) && Typed.fits($0.weight) }
        keep(&bodyWeights) { real($0.date) && Typed.fits($0.weight) && $0.weight > 0 }
        keep(&sets) { real($0.date) && Typed.fits($0.weight) && (0...100_000).contains($0.reps) && (0...100_000).contains($0.setIndex) }
        keep(&foods) { f in real(f.date) && [f.calories, f.protein, f.carbs, f.fat].allSatisfy(Typed.fits) }
        keep(&water) { real($0.date) && Typed.fits($0.ounces) }
        for (person, meals) in savedMeals ?? [:] {
            var some = meals
            keep(&some) { m in
                [m.kcal, m.protein, m.carbs, m.fat].allSatisfy(Typed.fits) && (0...1_000_000).contains(m.uses)
                    && m.lastUsed.map(real) != false
            }
            savedMeals?[person] = some
        }
        for i in people.indices {
            func amount(_ v: Double?) -> Double? { v.flatMap { $0 > 0 && Typed.fits($0) ? $0 : nil } }
            people[i].goalWeight = amount(people[i].goalWeight)
            people[i].calorieTarget = amount(people[i].calorieTarget)
            people[i].proteinTarget = amount(people[i].proteinTarget)
            people[i].waterGoal = amount(people[i].waterGoal)
            people[i].height = amount(people[i].height).flatMap { $0 < 120 ? $0 : nil }
        }
        if let s = settings {
            let days = Set(s.trainingDays.split(separator: ",").compactMap { Int($0) }.filter { (1...7).contains($0) })
            settings?.trainingDays = days.sorted().map(String.init).joined(separator: ",")
            settings?.reminderMinutes = min(24 * 60 - 1, max(0, s.reminderMinutes))
        }
        // The same limits as the program editor.
        func tidy(_ e: Exercise) -> Exercise {
            var e = e
            e.sets = min(10, max(1, e.sets))
            e.rest = min(600, max(15, e.rest))
            if !(e.step > 0 && e.step <= 100) { e.step = 5 }
            return e
        }
        func tidy(_ d: WorkoutDay) -> WorkoutDay {
            var d = d
            d.exercises = once(d.exercises).map(tidy)
            return d
        }
        func once<T: Identifiable>(_ list: [T]) -> [T] {
            var seen: Set<T.ID> = []
            return list.filter { seen.insert($0.id).inserted }
        }
        program = program.map { once($0).map(tidy) }
        extras = extras.map { once($0).map(tidy) }
        past = past.map { .init(days: once($0.days).map(tidy), exercises: once($0.exercises).map(tidy)) }
    }
}

/// An array read one entry at a time: entries that can't be read are counted and skipped.
struct LossyArray<Element: Decodable>: Decodable {
    var elements: [Element] = []
    var skipped = 0

    /// Decodes from any value, so the reader can step past a bad entry.
    private struct Skip: Decodable {
        init(from decoder: Decoder) throws {}
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd {
            if (try? c.decodeNil()) == true { skipped += 1; continue }   // a null entry
            if let e = try? c.decode(Element.self) {
                elements.append(e)
            } else {
                skipped += 1
                if (try? c.decode(Skip.self)) == nil { break }   // can't move past it: keep what was read
            }
        }
    }
}

/// A value that's nil instead of an error when it can't be read.
struct LossyValue<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

enum BackupError: LocalizedError {
    case notGymLog
    var errorDescription: String? {
        "That file isn't a Gym Log backup. Pick GymLog-Backup.json, or a spreadsheet you exported from Gym Log."
    }
}

enum Backup {
    static let fileName = "GymLog-Backup.json"

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom(Backup.flexibleDate)
        return d
    }()

    /// Dates as every version wrote them (ISO 8601), and also with fractions of a second, a time-zone offset,
    /// a date only, or a plain timestamp, so a file edited or made by another tool still reads.
    static func flexibleDate(_ decoder: Decoder) throws -> Date {
        let c = try decoder.singleValueContainer()
        if let raw = try? c.decode(String.self) {
            let text = raw.trimmingCharacters(in: .whitespaces)
            if let d = try? Date.ISO8601FormatStyle().parse(text) { return d }
            if let d = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return d }
            let f = ISO8601DateFormatter()
            let tries: [ISO8601DateFormatter.Options] = [[.withInternetDateTime],
                                                          [.withInternetDateTime, .withFractionalSeconds],
                                                          [.withFullDate]]
            for options in tries {
                f.formatOptions = options
                if let d = f.date(from: text) { return d }
            }
            if let t = Double(text) { return timestamp(t) }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unrecognized date: \(raw)")
        }
        return timestamp(try c.decode(Double.self))
    }

    /// Milliseconds or seconds since 1970, or seconds since 2001 (Swift's own default).
    private static func timestamp(_ t: Double) -> Date {
        if t > 100_000_000_000 { return Date(timeIntervalSince1970: t / 1000) }
        if t > 978_307_200 { return Date(timeIntervalSince1970: t) }
        return Date(timeIntervalSinceReferenceDate: t)
    }

    // MARK: Build

    static func make(context: ModelContext) throws -> BackupFile {
        let people = try context.fetch(FetchDescriptor<Person>())
        let sessions = try context.fetch(FetchDescriptor<Session>())
        let weights = try context.fetch(FetchDescriptor<WeightEntry>())
        let bodies = try context.fetch(FetchDescriptor<BodyWeight>())
        let sets = try context.fetch(FetchDescriptor<SetEntry>())
        let foods = try context.fetch(FetchDescriptor<FoodEntry>())
        let d = UserDefaults.standard
        return BackupFile(
            version: 8,
            people: people.map(record),
            sessions: sessions.map {
                .init(id: $0.id, personID: $0.personID, dayID: $0.dayID, startedAt: $0.startedAt,
                      endedAt: $0.endedAt, completedIDs: $0.completedIDs, totalCount: $0.totalCount,
                      swaps: $0.swaps.isEmpty ? nil : $0.swaps, avgHeartRate: $0.avgHeartRate,
                      maxHeartRate: $0.maxHeartRate, activeCalories: $0.activeCalories)
            },
            weights: weights.map { .init(personID: $0.personID, exerciseID: $0.exerciseID, weight: $0.weight, date: $0.date, loadKind: $0.loadKind) },
            bodyWeights: bodies.map { .init(personID: $0.personID, weight: $0.weight, date: $0.date) },
            settings: .init(
                trainingDays: d.string(forKey: "trainingDays") ?? "2,3,4,5,6",
                remindersOn: d.bool(forKey: "remindersOn"),
                reminderMinutes: d.object(forKey: "reminderMinutes") as? Int ?? 17 * 60,
                activePersonID: d.string(forKey: "activePersonID") ?? ""
            ),
            sets: sets.map {
                .init(id: $0.id, personID: $0.personID, exerciseID: $0.exerciseID, date: $0.date,
                      setIndex: $0.setIndex, weight: $0.weight, reps: $0.reps, effort: $0.effort,
                      loadKind: $0.loadKind)
            },
            // Meal photos are left out to keep the backup small.
            foods: foods.map {
                .init(id: $0.id, personID: $0.personID, date: $0.date, name: $0.name, calories: $0.calories,
                      protein: $0.protein, carbs: $0.carbs, fat: $0.fat, itemsJSON: $0.itemsJSON)
            },
            program: ProgramStore.shared.days,
            extras: ProgramStore.shared.extras,
            water: try context.fetch(FetchDescriptor<WaterEntry>()).map {
                .init(id: $0.id, personID: $0.personID, date: $0.date, ounces: $0.ounces)
            },
            aiAnimations: AIMoves.shared.specs.isEmpty ? nil : AIMoves.shared.specs,
            friends: friendKeys(people.map(\.id)),
            exerciseNotes: ExerciseNotes.shared.all.isEmpty ? nil : ExerciseNotes.shared.all,
            exerciseLoads: LoadKinds.shared.all.isEmpty ? nil : LoadKinds.shared.all,
            past: ProgramStore.shared.past == .init() ? nil : ProgramStore.shared.past,
            savedMeals: savedMeals(people.map(\.id)),
            preferences: BackupPrefs.picked()
        )
    }

    private static func savedMeals(_ people: [UUID]) -> [String: [SavedMeal]]? {
        let all = Dictionary(people.map { ($0.uuidString, SavedMealStore.load($0)) }) { a, _ in a }.filter { !$0.value.isEmpty }
        return all.isEmpty ? nil : all
    }

    private static func record(_ p: Person) -> BackupFile.PersonRec {
        .init(id: p.id, name: p.name, goalWeight: p.goalWeight, createdAt: p.createdAt,
              calorieTarget: p.calorieTarget, proteinTarget: p.proteinTarget, waterGoal: p.waterGoal,
              height: p.height, birthYear: p.birthYear, sex: p.sex)
    }

    /// Friends keys for people who joined friends on this phone.
    static func friendKeys(_ people: [UUID]) -> [BackupFile.FriendKeyRec]? {
        let keys = people.compactMap { id -> BackupFile.FriendKeyRec? in
            guard let secret = FriendsIdentity.secret(for: id) else { return nil }
            return .init(personID: id, secret: secret, me: FriendsIdentity.cachedMe(id))
        }
        return keys.isEmpty ? nil : keys
    }

    /// Puts friends keys back for people who don't have one on this phone yet (never replaces one in use).
    @discardableResult
    static func restoreFriendKeys(_ keys: [BackupFile.FriendKeyRec]) -> Int {
        var restored = 0
        for k in keys where !k.secret.isEmpty {
            let here = FriendsIdentity.secret(for: k.personID)
            if here == k.secret {
                // iOS keeps the key when the app is deleted. Only whose it is got lost.
                guard k.me != nil, FriendsIdentity.cachedMe(k.personID) == nil else { continue }
            } else {
                guard here == nil || FriendsIdentity.isUnused(k.personID), FriendsIdentity.keep(k.secret, for: k.personID) else { continue }
            }
            if let me = k.me { FriendsIdentity.cache(me, for: k.personID) }
            restored += 1
        }
        if restored > 0 { FriendsSync.requestPush() }
        return restored
    }

    static func data(context: ModelContext) throws -> Data {
        try encoder.encode(make(context: context))
    }

    static func read(_ data: Data) throws -> BackupFile {
        guard let file = try? decoder.decode(BackupFile.self, from: data) else { throw BackupError.notGymLog }
        // Every version writes "app": "GymLog". Without it, accept the file only if it holds Gym Log records.
        let hasRecords = !(file.people.isEmpty && file.sessions.isEmpty && file.weights.isEmpty && file.bodyWeights.isEmpty)
        guard file.app == "GymLog" || (file.app.isEmpty && hasRecords) else { throw BackupError.notGymLog }
        return file
    }

    /// What the backup picker accepts: a folder (for auto-backup) or a backup file or spreadsheet. Always all of
    /// them, so the backup file is never greyed out.
    static let pickerTypes: [UTType] = [.folder, .json, .commaSeparatedText, .plainText, .data]

    /// A picked URL is a folder (not a file).
    static func isFolder(_ url: URL) -> Bool {
        if url.hasDirectoryPath { return true }
        if let v = try? url.resourceValues(forKeys: [.isDirectoryKey]), let dir = v.isDirectory { return dir }
        return url.pathExtension.isEmpty
    }

    /// Reads a file picked in Files, waiting for iCloud to download it first if the phone only has a placeholder.
    static func loadPicked(_ url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            var data: Data?
            var readError: Error?
            var coordError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
                do { data = try Data(contentsOf: u) } catch { readError = error }
            }
            if let data { return data }
            if let e = readError ?? coordError { throw e }
            return try Data(contentsOf: url)
        }.value
    }

    // MARK: Spreadsheet import (the CSV that "Export spreadsheet" makes)

    static func readCSV(_ text: String, context: ModelContext) throws -> BackupFile {
        let existing = try context.fetch(FetchDescriptor<Person>())
        var peopleByName: [String: BackupFile.PersonRec] = [:]
        for p in existing {
            peopleByName[p.name.lowercased()] = .init(id: p.id, name: p.name, goalWeight: p.goalWeight, createdAt: p.createdAt)
        }
        func person(_ name: String) -> UUID {
            let key = name.trimmingCharacters(in: .whitespaces).lowercased()
            if let p = peopleByName[key] { return p.id }
            let rec = BackupFile.PersonRec(id: UUID(), name: name.trimmingCharacters(in: .whitespaces),
                                           goalWeight: nil, createdAt: .now)
            peopleByName[key] = rec
            return rec.id
        }

        let exercises = Program.allExercises
        func exerciseID(_ name: String) -> String? {
            exercises.first { $0.name.lowercased() == name.lowercased() || $0.id == name }?.id
        }
        let days = Program.days + ProgramStore.shared.past.days + PlanLibrary.all.flatMap(\.days)
        func day(_ name: String) -> WorkoutDay? {
            days.first { $0.title.lowercased() == name.lowercased() || $0.id == name }
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        let formats = ["yyyy-MM-dd", "M/d/yyyy", "M/d/yy", "MM/dd/yyyy"]
        func date(_ str: String, hour: Int) -> Date? {
            for f in formats {
                df.dateFormat = f
                // "11/2/26" also reads as the year 26 with the four-digit formats.
                if let d = df.date(from: str.trimmingCharacters(in: .whitespaces)), d.timeIntervalSince1970 > 0 {
                    return Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: d)
                }
            }
            return nil
        }
        // The app writes these with a point, whatever the phone's region.
        func number(_ str: String) -> Double? { Typed.number(str, decimal: ".") }

        var weights: [BackupFile.WeightRec] = []
        var sessions: [BackupFile.SessionRec] = []
        var bodies: [BackupFile.BodyRec] = []
        var section = ""
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n") {
            let cols = parseCSVLine(raw)
            guard let first = cols.first?.trimmingCharacters(in: .whitespaces), !first.isEmpty else { continue }
            switch first.uppercased() {
            case "WEIGHTS", "WORKOUTS", "BODY WEIGHT": section = first.uppercased(); continue
            case "DATE": continue   // column headers
            default: break
            }
            switch section {
            case "WEIGHTS" where cols.count >= 4:
                if let d = date(cols[0], hour: 12), let ex = exerciseID(cols[2]), let w = number(cols[3]) {
                    // Spreadsheets from before version 6 don't say what kind of weight it was.
                    let kind = cols.count >= 5 ? LoadKind(rawValue: cols[4].trimmingCharacters(in: .whitespaces)) : nil
                    weights.append(.init(personID: person(cols[1]), exerciseID: ex, weight: w, date: d, loadKind: kind?.rawValue))
                }
            case "WORKOUTS" where cols.count >= 4:
                if let start = date(cols[0], hour: 17), let dd = day(cols[2]) {
                    let done = max(0, min(Int(number(cols[3]) ?? 0), dd.exercises.count))
                    let minutes = max(0, cols.count >= 7 ? (number(cols[6]) ?? 45) : 45)
                    sessions.append(.init(id: UUID(), personID: person(cols[1]), dayID: dd.id, startedAt: start,
                                          endedAt: start.addingTimeInterval(minutes * 60),
                                          completedIDs: Array(dd.exercises.prefix(done).map(\.id)),
                                          totalCount: dd.exercises.count))
                }
            case "BODY WEIGHT" where cols.count >= 3:
                if let d = date(cols[0], hour: 8), let w = number(cols[2]) {
                    bodies.append(.init(personID: person(cols[1]), weight: w, date: d))
                }
            default: break
            }
        }
        guard !weights.isEmpty || !sessions.isEmpty || !bodies.isEmpty else { throw BackupError.notGymLog }
        var file = BackupFile(people: Array(peopleByName.values), sessions: sessions, weights: weights,
                              bodyWeights: bodies, settings: nil)
        file.leaveOutTheImpossible()
        return file
    }

    /// Splits one CSV line, handling quoted fields with commas and doubled quotes.
    static func parseCSVLine(_ line: String) -> [String] {
        var out: [String] = [], cur = "", inQuotes = false
        var chars = Array(line)[...]
        while let c = chars.popFirst() {
            if inQuotes {
                if c == "\"" {
                    if chars.first == "\"" { cur.append("\""); chars.removeFirst() } else { inQuotes = false }
                } else { cur.append(c) }
            } else if c == "\"" { inQuotes = true }
            else if c == "," { out.append(cur); cur = "" }
            else { cur.append(c) }
        }
        out.append(cur)
        return out
    }

    /// When a workout still going in a backup was over: like `Session.staleEnd`, two minutes after its last set that day.
    private static func lastSet(of s: BackupFile.SessionRec, in file: BackupFile) -> Date {
        let sets = (file.sets ?? []).filter {
            $0.personID == s.personID && $0.date >= s.startedAt && Calendar.current.isDate($0.date, inSameDayAs: s.startedAt)
        }
        return sets.map(\.date).max().map { $0.addingTimeInterval(120) } ?? s.startedAt.addingTimeInterval(60 * 60)
    }

    // MARK: Restore (merges: nothing already in the app is deleted or duplicated)

    /// "Restored 3 workouts, 9 sets and 1 meal.": what came back, without the zeros.
    static func restoredText(_ added: [(count: Int, word: String)]) -> String {
        let parts = added.filter { $0.count > 0 }.map { plural($0.count, $0.word) }
        guard let last = parts.last else { return "The workouts, sets and meals in this backup were already here." }
        let list = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + last : last
        return "Restored \(list)."
    }

    @discardableResult
    static func restore(_ file: BackupFile, into context: ModelContext) throws -> String {
        let cal = Calendar.current
        var people = try context.fetch(FetchDescriptor<Person>())
        let sessions = try context.fetch(FetchDescriptor<Session>())
        let weights = try context.fetch(FetchDescriptor<WeightEntry>())
        let bodies = try context.fetch(FetchDescriptor<BodyWeight>())

        // A fresh install creates an empty "Me". If that's all there is, swap it for the backup's people.
        let hasHistory = try !sessions.isEmpty || !weights.isEmpty || !bodies.isEmpty
            || context.fetchCount(FetchDescriptor<SetEntry>()) > 0 || context.fetchCount(FetchDescriptor<FoodEntry>()) > 0
            || context.fetchCount(FetchDescriptor<WaterEntry>()) > 0
        if !hasHistory && !file.people.isEmpty {
            people.forEach { context.delete($0) }
            people = []
        }

        var addedWorkouts = 0, addedWeights = 0
        var personIDs = Set(people.map(\.id))
        for p in file.people where personIDs.insert(p.id).inserted {
            let person = Person(name: p.name, goalWeight: p.goalWeight)
            person.id = p.id
            person.createdAt = p.createdAt
            person.calorieTarget = p.calorieTarget
            person.proteinTarget = p.proteinTarget
            person.waterGoal = p.waterGoal
            person.height = p.height
            person.birthYear = p.birthYear
            person.sex = p.sex
            context.insert(person)
        }

        func dayKey(_ person: UUID, _ thing: String, _ date: Date) -> String {
            "\(person)|\(thing)|\(cal.startOfDay(for: date).timeIntervalSince1970)"
        }
        // The same workout can be in the app under another id (one from a spreadsheet gets a new one each time), so a
        // workout like it on that day counts as the same. Not when that one is in the file too: then the file has both,
        // and they're two workouts.
        let inFile = Set(file.sessions.map(\.id))
        let sessionKeys = Set(sessions.filter { !inFile.contains($0.id) }.map { dayKey($0.personID, $0.dayID, $0.startedAt) })
        var sessionIDs = Set(sessions.map(\.id))
        // One workout at a time: with one going here already, one that was still going when the backup was made is saved
        // the way it was. (Two at once, and the app picked either.)
        var going = Set(sessions.filter { !$0.isFinished }.map(\.personID))
        for s in file.sessions.sorted(by: { $0.startedAt > $1.startedAt })
            where !sessionKeys.contains(dayKey(s.personID, s.dayID, s.startedAt)) && sessionIDs.insert(s.id).inserted {
            let session = Session(personID: s.personID, dayID: s.dayID, totalCount: s.totalCount, startedAt: s.startedAt)
            session.id = s.id
            session.endedAt = s.endedAt
            if s.endedAt == nil, !going.insert(s.personID).inserted { session.endedAt = lastSet(of: s, in: file) }
            session.completedIDs = s.completedIDs
            session.swaps = s.swaps ?? [:]
            session.avgHeartRate = s.avgHeartRate
            session.maxHeartRate = s.maxHeartRate
            session.activeCalories = s.activeCalories
            context.insert(session)
            if s.endedAt != nil { addedWorkouts += 1 }
        }

        // Weights have no id. One from a day the app already has a weight for isn't added. Within the file only the same
        // moment is the same entry (the last one counts): an evening and the next morning are one day in some time zones.
        func moment(_ person: UUID, _ thing: String, _ date: Date) -> String {
            "\(person)|\(thing)|\(Int(date.timeIntervalSince1970))"
        }
        var moments: Set<String> = []
        let weightKeys = Set(weights.map { dayKey($0.personID, $0.exerciseID, $0.date) })
        for w in file.weights.reversed() where !weightKeys.contains(dayKey(w.personID, w.exerciseID, w.date))
            && moments.insert(moment(w.personID, w.exerciseID, w.date)).inserted {
            context.insert(WeightEntry(personID: w.personID, exerciseID: w.exerciseID, weight: w.weight, date: w.date,
                                       loadKind: w.loadKind))
            addedWeights += 1
        }
        let bodyKeys = Set(bodies.map { dayKey($0.personID, "", $0.date) })
        for b in file.bodyWeights.reversed() where !bodyKeys.contains(dayKey(b.personID, "", b.date))
            && moments.insert(moment(b.personID, "", b.date)).inserted {
            context.insert(BodyWeight(personID: b.personID, weight: b.weight, date: b.date))
        }

        var setIDs = Set(try context.fetch(FetchDescriptor<SetEntry>()).map(\.id))
        var addedSets = 0
        for r in file.sets ?? [] where setIDs.insert(r.id).inserted {
            let e = SetEntry(personID: r.personID, exerciseID: r.exerciseID, setIndex: r.setIndex,
                             weight: r.weight, reps: r.reps, date: r.date, loadKind: r.loadKind)
            e.id = r.id
            e.effort = r.effort
            context.insert(e)
            addedSets += 1
        }
        var foodIDs = Set(try context.fetch(FetchDescriptor<FoodEntry>()).map(\.id))
        var addedFoods = 0
        for r in file.foods ?? [] where foodIDs.insert(r.id).inserted {
            let e = FoodEntry(personID: r.personID, name: r.name, calories: r.calories, protein: r.protein,
                              carbs: r.carbs, fat: r.fat, itemsJSON: r.itemsJSON, date: r.date)
            e.id = r.id
            context.insert(e)
            addedFoods += 1
        }
        var waterIDs = Set(try context.fetch(FetchDescriptor<WaterEntry>()).map(\.id))
        for r in file.water ?? [] where waterIDs.insert(r.id).inserted {
            let e = WaterEntry(personID: r.personID, ounces: r.ounces, date: r.date)
            e.id = r.id
            context.insert(e)
        }
        let store = ProgramStore.shared
        var switched = false
        if let program = file.program, !program.isEmpty, program != store.days {
            // On a phone that's in use the program it had isn't lost: Switch plan can go back to it.
            if hasHistory {
                PlanLibrary.keepForSwitchingBack()
                switched = true
            }
            store.days = program
        }
        for ex in file.extras ?? [] where !Program.allExercises.contains(where: { $0.id == ex.id }) {
            store.extras.append(ex)
        }
        // Version 7: what earlier programs had, for past workouts.
        if let past = file.past { store.mergePast(past) }
        // Version 3: AI animations (ones already on this phone are kept).
        let addedAnimations = AIMoves.shared.merge(file.aiAnimations ?? [:])
        // Version 5: exercise notes (notes already on this phone are kept).
        ExerciseNotes.shared.merge(file.exerciseNotes ?? [:])
        // Version 6: what each exercise's weight means (picks already on this phone are kept).
        LoadKinds.shared.merge(file.exerciseLoads ?? [:])
        // Version 8: saved meals (ones already on this phone are kept) and what was picked in Settings.
        var addedMeals = 0
        for (person, meals) in file.savedMeals ?? [:] {
            if let id = UUID(uuidString: person), personIDs.contains(id) { addedMeals += SavedMealStore.merge(meals, for: id) }
        }
        BackupPrefs.restore(file.preferences ?? [:], newPhone: !hasHistory)
        // Version 4: friends keys, for people in this backup.
        let reconnected = restoreFriendKeys((file.friends ?? []).filter { k in file.people.contains { $0.id == k.personID } })

        if let s = file.settings {
            let d = UserDefaults.standard
            // A phone that's in use keeps its own reminders. Its gym days only change along with the program.
            func mayChange(_ key: String) -> Bool { !hasHistory || d.object(forKey: key) == nil }
            if switched || mayChange("trainingDays") { d.set(s.trainingDays, forKey: "trainingDays") }
            if mayChange("reminderMinutes") { d.set(s.reminderMinutes, forKey: "reminderMinutes") }
            if mayChange("remindersOn") { d.set(s.remindersOn, forKey: "remindersOn") }
            if file.people.contains(where: { $0.id.uuidString == s.activePersonID }) {
                d.set(s.activePersonID, forKey: "activePersonID")
            }
        }
        try context.save()
        var msg = restoredText([(addedWorkouts, "workout"), (addedWeights, "weight log"), (addedSets, "set"), (addedFoods, "meal"),
                                (addedMeals, "saved meal"), (addedAnimations, "AI animation")])
        if reconnected > 0 { msg += " Your friends are connected again." }
        if switched {
            msg += " Your program is the one from the backup now. To go back to the one before: Profile → Training → Switch plan."
        }
        if file.skipped > 0 {
            msg += " \(file.skipped) damaged \(file.skipped == 1 ? "entry was" : "entries were") skipped."
        }
        return msg
    }

    // MARK: Spreadsheet export

    static func csv(context: ModelContext) throws -> String {
        let people = Dictionary(try context.fetch(FetchDescriptor<Person>()).map { ($0.id, $0.name) }) { a, _ in a }
        let exercises = Dictionary(Program.allExercises.map { ($0.id, $0.name) }) { a, _ in a }
        let weights = try context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date)]))
        let sessions = try context.fetch(FetchDescriptor<Session>(sortBy: [SortDescriptor(\.startedAt)]))
        let bodies = try context.fetch(FetchDescriptor<BodyWeight>(sortBy: [SortDescriptor(\.date)]))

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")   // the usual years, whatever calendar the phone uses
        df.dateFormat = "yyyy-MM-dd"
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

        var out = "WEIGHTS\nDate,Person,Exercise,Weight (lb),Kind\n"
        let known = Dictionary(Program.allExercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for w in weights {
            out += [df.string(from: w.date), q(people[w.personID] ?? "?"), q(exercises[w.exerciseID] ?? w.exerciseID),
                    formatPounds(w.weight),
                    known[w.exerciseID].map { w.load(in: $0.done(by: w.personID)).rawValue } ?? w.loadKind ?? ""]
                .joined(separator: ",") + "\n"
        }
        out += "\nWORKOUTS\nDate,Person,Workout,Exercises done,Total exercises,Status,Minutes\n"
        for s in sessions where s.isFinished {
            out += [df.string(from: s.startedAt), q(people[s.personID] ?? "?"), q(Program.pastDay(s.dayID)?.title ?? s.dayID),
                    "\(s.completedIDs.count)", "\(s.totalCount)", s.isComplete ? "All done" : "Partial",
                    "\(Int((s.duration / 60).rounded()))"].joined(separator: ",") + "\n"
        }
        out += "\nBODY WEIGHT\nDate,Person,Weight (lb)\n"
        for b in bodies {
            out += [df.string(from: b.date), q(people[b.personID] ?? "?"), formatPounds(b.weight)].joined(separator: ",") + "\n"
        }
        return out
    }
}

// MARK: - Automatic backup to a folder you pick (iCloud Drive survives the app being deleted)

enum AutoBackup {
    private static let bookmarkKey = "backupFolderBookmark"
    /// Backing up straight into one file (picked or created in Files) instead of a folder. Picking a file works
    /// everywhere; the Files folder picker's Open button doesn't respond for everyone.
    private static let fileBookmarkKey = "backupFileBookmark"
    private static let lastKey = "lastAutoBackup"
    private static let errorKey = "lastAutoBackupError"
    /// Set once this phone's data is at least as complete as the backup already in the folder.
    private static let verifiedKey = "backupFolderVerified"

    /// Where auto-backup saves, for showing: "Gym App" for a folder, "Gym App/GymLog-Backup.json" for a file.
    static var folderName: String? {
        if let f = resolve(fileBookmarkKey) {
            return f.deletingLastPathComponent().lastPathComponent + "/" + f.lastPathComponent
        }
        return resolveFolder()?.lastPathComponent
    }

    /// Auto-backup into this file from now on (one picked in Files, or just created there).
    static func setFile(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: fileBookmarkKey)
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.set(false, forKey: verifiedKey)
        UserDefaults.standard.removeObject(forKey: errorKey)
    }

    /// Marks the current target as holding this phone's own data (right after creating it or restoring from it).
    static func markVerified() {
        UserDefaults.standard.set(true, forKey: verifiedKey)
    }

    /// The next backup first checks that what's in the folder isn't fuller than what's in the app.
    static func unverify() {
        UserDefaults.standard.set(false, forKey: verifiedKey)
    }

    /// The file auto-backup writes, the URL whose access covers it, and whether it's written in place (a single
    /// file the app may only change, not replace).
    private static func target() -> (file: URL, scope: URL, inPlace: Bool)? {
        if let f = resolve(fileBookmarkKey) { return (f, f, true) }
        if let folder = resolveFolder() { return (folder.appendingPathComponent(Backup.fileName), folder, false) }
        return nil
    }

    private static func resolve(_ key: String) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: key)
        }
        return url
    }

    static var lastBackup: Date? {
        let t = UserDefaults.standard.double(forKey: lastKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static var lastError: String? { UserDefaults.standard.string(forKey: errorKey) }

    static func setFolder(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: fileBookmarkKey)
        UserDefaults.standard.set(false, forKey: verifiedKey)
    }

    static func clearFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: fileBookmarkKey)
        UserDefaults.standard.removeObject(forKey: errorKey)
    }

    private static func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
        return url
    }

    /// The backup file inside the chosen folder, if there is one (for restoring). Downloads it from iCloud first
    /// when the phone only has a placeholder, so this can take a moment: call `loadExisting()` from the screen.
    static func existingBackupData() -> Data? {
        guard let t = target() else { return nil }
        let file = t.file, scope = t.scope
        let ok = scope.startAccessingSecurityScopedResource()
        defer { if ok { scope.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.startDownloadingUbiquitousItem(at: file)
        var result: Data?
        var coordError: NSError?
        // A coordinated read waits for iCloud to finish downloading the file.
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordError) { url in
            result = try? Data(contentsOf: url)
        }
        return result ?? (try? Data(contentsOf: file))
    }

    enum FolderRead {
        case found(Data, name: String)
        case missing(seen: [String])
        case failed(String)
    }

    /// Looks for a backup in a folder just picked in Files (while access to it is fresh) and reads it, waiting for
    /// iCloud to download it if needed. Takes GymLog-Backup.json, or the newest other Gym Log backup file there.
    static func readBackup(inFolder folder: URL) async -> FolderRead {
        let once = Once()
        return await withCheckedContinuation { (cont: CheckedContinuation<FolderRead, Never>) in
            Task.detached(priority: .userInitiated) {
                let r = readNow(folder)
                if once.claim() { cont.resume(returning: r) }
            }
            // Don't wait forever if iCloud never delivers the file.
            Task.detached {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if once.claim() {
                    cont.resume(returning: .failed("Timed out waiting for iCloud to download the backup. Check you're online, or open the file in the Files app once, then try again."))
                }
            }
        }
    }

    private static func readNow(_ folder: URL) -> FolderRead {
        let ok = folder.startAccessingSecurityScopedResource()
        defer { if ok { folder.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        // iCloud placeholders for files not downloaded yet are named ".Name.icloud".
        let real = names.map { n -> String in
            n.hasPrefix(".") && n.hasSuffix(".icloud") ? String(n.dropFirst().dropLast(".icloud".count)) : n
        }
        let candidates = real.filter { $0.lowercased().hasPrefix("gymlog") && $0.lowercased().hasSuffix(".json") }
        guard let name = candidates.contains(Backup.fileName) ? Backup.fileName : candidates.sorted().last else {
            return .missing(seen: real.filter { !$0.hasPrefix(".") })
        }
        let file = folder.appendingPathComponent(name)
        try? fm.startDownloadingUbiquitousItem(at: file)
        var data: Data?
        var readError: Error?
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordError) { u in
            do { data = try Data(contentsOf: u) } catch { readError = error }
        }
        if data == nil { data = try? Data(contentsOf: file) }
        if let data { return .found(data, name: name) }
        return .failed("Found \(name) but couldn't read it: \((readError ?? coordError)?.localizedDescription ?? "unknown error").")
    }

    /// Lets only the first of two racing tasks finish a continuation.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    /// `existingBackupData()` off the main thread, so the screen stays responsive while iCloud downloads.
    static func loadExisting() async -> Data? {
        await Task.detached(priority: .userInitiated) { existingBackupData() }.value
    }

    /// Records in a backup, to tell a fuller backup from a newer but emptier phone.
    private static func size(_ f: BackupFile) -> Int {
        f.sessions.count + f.weights.count + f.bodyWeights.count + (f.sets?.count ?? 0) + (f.foods?.count ?? 0)
    }

    /// Before the first write to a folder: is the backup already there fuller than this phone? Never overwrite it.
    /// Returns a reason to hold off, or nil when it's safe to write.
    private static func holdOff(file: URL, snapshot: BackupFile) -> String? {
        let d = UserDefaults.standard
        if d.bool(forKey: verifiedKey) { return nil }
        // Already backing up from this phone before this check existed: the file there is this phone's own.
        if d.object(forKey: verifiedKey) == nil && d.double(forKey: lastKey) > 0 { return nil }
        let placeholder = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).icloud")
        if let data = try? Data(contentsOf: file) {
            guard let existing = try? Backup.read(data) else {
                return "There's a \(Backup.fileName) in this folder that Gym Log can't read, so it wasn't replaced. Rename it or pick another folder."
            }
            if size(existing) > size(snapshot) {
                return "This folder already has a fuller backup, so it wasn't replaced. Restore it first: Settings → Backup & restore → Restore."
            }
            return nil
        }
        if FileManager.default.fileExists(atPath: file.path) {
            return "Couldn't read the backup already in this folder, so it wasn't replaced. Try choosing the folder again."
        }
        if FileManager.default.fileExists(atPath: placeholder.path) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: file)
            return "Waiting for the backup already in this folder to download from iCloud before saving over it."
        }
        return nil
    }

    /// Writes GymLog-Backup.json into the chosen folder. Quietly does nothing if no folder is set.
    static func run(context: ModelContext) {
        guard let t = target() else { return }
        let target = t.file, scope = t.scope, inPlace = t.inPlace
        let defaults = UserDefaults.standard
        do {
            // Never let an empty app overwrite a good backup (e.g. right after a reinstall).
            let snapshot = try Backup.make(context: context)
            if snapshot.sessions.isEmpty && snapshot.weights.isEmpty && snapshot.bodyWeights.isEmpty { return }
            let data = try Backup.encoder.encode(snapshot)

            let ok = scope.startAccessingSecurityScopedResource()
            defer { if ok { scope.stopAccessingSecurityScopedResource() } }
            if let reason = holdOff(file: target, snapshot: snapshot) {
                defaults.set(reason, forKey: errorKey)
                return
            }
            var coordError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: target, options: inPlace ? [] : .forReplacing, error: &coordError) { url in
                // A single picked file can be changed but not replaced (that needs access to its folder), so it's
                // rewritten in place; a folder gets a safe replace-all-at-once write.
                do { try data.write(to: url, options: inPlace ? [] : .atomic) } catch { writeError = error }
            }
            if let e = coordError { throw e }
            if let e = writeError { throw e }
            defaults.set(Date.now.timeIntervalSince1970, forKey: lastKey)
            defaults.set(true, forKey: verifiedKey)
            defaults.removeObject(forKey: errorKey)
        } catch {
            defaults.set("Couldn't save the backup: \(error.localizedDescription). Try choosing the folder again.",
                         forKey: errorKey)
        }
    }
}

// MARK: - File wrappers for the share/export sheet

struct JSONBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(data: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
