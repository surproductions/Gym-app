import BackgroundTasks
import CryptoKit
import Foundation
import Observation
import SwiftData
import UIKit
import UserNotifications

// MARK: - What a friend can see (uploaded by each phone, trimmed by the server to what they share)

struct FriendSnapshot: Codable {
    var updated: Date
    var goalWeight: Double?
    var streak: Streak?
    var workouts: [Workout]?
    var prs: [PR]?
    var lifts: [Lift]?
    var body: [Point]?
    var food: [DayFood]?
    var targets: Targets?
    var water: [DayWater]?
    var waterGoal: Double?
    /// The workout going on right now, if any.
    var live: Live?
    /// Walks, runs and other workouts from Apple Health (last 14 days).
    var cardio: [CardioItem]?

    struct Live: Codable { var day: String; var startedAt: Date; var done: Int; var total: Int }
    struct Streak: Codable { var weeks: Int; var weekDone: Int; var weekPlanned: Int }
    struct Workout: Codable, Identifiable {
        var date: Date; var day: String; var done: Int; var total: Int; var minutes: Int; var avgHR: Double?
        var id: Date { date }
    }
    struct PR: Codable, Identifiable {
        var exercise: String; var weight: Double; var reps: Int; var date: Date; var assisted: Bool; var timed: Bool
        var id: String { exercise }

        /// "185 lb × 5", "45s", or "12 reps" with nothing but your body.
        var text: String {
            if timed { return "\(reps)s" }
            if weight <= 0 { return plural(reps, "rep") }
            return "\(formatWeight(weight)) \(Units.unit)\(assisted ? " assist" : "") × \(reps)"
        }
    }
    struct Lift: Codable, Identifiable {
        var exercise: String; var points: [Point]
        var id: String { exercise }
    }
    struct Point: Codable { var date: Date; var value: Double }
    struct DayFood: Codable { var date: Date; var kcal: Double; var protein: Double }
    struct Targets: Codable {
        var kcal: Double; var protein: Double
        /// Losing weight, so calories are a limit. Optional: older versions don't send it.
        var losing: Bool? = nil

        func met(by d: DayFood) -> Bool {
            Goals.caloriesMet(d.kcal, target: kcal, losing: losing ?? false) && d.protein >= protein * 0.95
        }
    }
    struct DayWater: Codable { var date: Date; var oz: Double }

    static func build(person: Person, sessions: [Session], sets: [SetEntry], weights: [WeightEntry],
                      bodies: [BodyWeight], foods: [FoodEntry], water: [WaterEntry],
                      cardio: [CardioItem] = []) -> FriendSnapshot {
        let cal = Calendar.current
        let now = Date.now
        func since(_ days: Int) -> Date { cal.day(-days, from: now) }

        let mine = sessions.filter { $0.personID == person.id && $0.isFinished }.sorted { $0.startedAt < $1.startedAt }
        let workouts = mine.filter { $0.startedAt >= since(90) }.map {
            Workout(date: $0.startedAt, day: Program.day(of: $0).title, done: $0.completedIDs.count,
                    total: $0.totalCount, minutes: Int($0.duration / 60), avgHR: $0.avgHeartRate)
        }

        // Weeks in a row hitting the plan (this week counts once it's reached).
        let planned = max(1, Goals.trainingDays.count)
        var weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        func count(_ start: Date) -> Int {
            let end = cal.day(7, from: start)
            return Set(mine.filter { $0.startedAt >= start && $0.startedAt < end }.map { cal.startOfDay(for: $0.startedAt) }).count
        }
        let thisWeek = count(weekStart)
        var weeks = thisWeek >= planned ? 1 : 0
        for _ in 0..<52 {
            let prev = cal.day(-7, from: weekStart)
            weekStart = prev
            if count(prev) >= planned { weeks += 1 } else { break }
        }

        // Best set per exercise. The same exercise on two days of the program has two IDs but one name, and friends only see
        // the name: together they're one record and one line.
        let mySets = sets.of(person)
        var best: [String: (pr: PR, score: Double)] = [:]
        // (In the order of the IDs: a dictionary's own order is another one every time, and one that differs counts as
        // something new to send.)
        for (id, list) in Dictionary(grouping: mySets, by: \.exerciseID).sorted(by: { $0.key < $1.key }) {
            guard let ex = Program.exercise(id)?.done(by: person.id),
                  let top = list.lazy.map({ (set: $0, score: $0.score(in: ex) ?? -1) }).max(by: {
                      // Done again just as well: the record stays from the first time. (The database gives the sets in any
                      // order, so without this another day could count as the record every time, and as news to send.)
                      ($0.score, $1.set.date, $0.set.weight) < ($1.score, $0.set.date, $1.set.weight)
                  })
            else { continue }
            if let other = best[ex.name], (other.score, top.set.date) >= (top.score, other.pr.date) { continue }
            best[ex.name] = (PR(exercise: ex.name, weight: top.set.weight, reps: top.set.reps, date: top.set.date,
                                assisted: top.set.load(in: ex) == .assisted && top.set.weight > 0, timed: ex.isTimed), top.score)
        }
        let prs = best.values.map(\.pr).sorted { ($0.date, $1.exercise) > ($1.date, $0.exercise) }

        // Working weight over time for each lift.
        let myWeights = weights.filter { $0.personID == person.id && $0.date >= since(180) }
        var lines: [String: (ex: Exercise, entries: [WeightEntry])] = [:]
        for (id, list) in Dictionary(grouping: myWeights, by: \.exerciseID).sorted(by: { $0.key < $1.key }) {
            guard let ex = Program.exercise(id)?.done(by: person.id) else { continue }
            // One kind of weight per line: help and added weight don't belong on the same chart.
            let same = list.filter { $0.load(in: ex) == ex.load }
            guard let other = lines[ex.name] else { lines[ex.name] = (ex, same); continue }
            if other.ex.load == ex.load && other.ex.isTimed == ex.isTimed {
                lines[ex.name] = (ex, other.entries + same)
            } else if same.count > other.entries.count {
                lines[ex.name] = (ex, same)
            }
        }
        var lifts: [Lift] = lines.filter { $0.value.entries.count >= 2 }.map { name, line in
            Lift(exercise: name, points: line.entries.sorted { ($0.date, $0.weight) < ($1.date, $1.weight) }
                .map { Point(date: $0.date, value: $0.weight) })
        }
        lifts.sort { ($0.points.count, $1.exercise) > ($1.points.count, $0.exercise) }

        let body = bodies.filter { $0.personID == person.id && $0.date >= since(180) }
            .sorted { ($0.date, $0.weight) < ($1.date, $1.weight) }.map { Point(date: $0.date, value: $0.weight) }

        /// The same in whatever order they come: added up another way, 0.1 + 0.2 + 0.3 differs in the 16th digit.
        func sum(_ list: [Double]) -> Double { list.sorted().reduce(0, +) }

        let foodDays = Dictionary(grouping: foods.filter { $0.personID == person.id && $0.date >= since(30) }) { cal.startOfDay(for: $0.date) }
        let food = foodDays.map { d, items in
            DayFood(date: d, kcal: sum(items.map(\.calories)), protein: sum(items.map(\.protein)))
        }.sorted { $0.date < $1.date }

        let waterDays = Dictionary(grouping: water.filter { $0.personID == person.id && $0.date >= since(30) }) { cal.startOfDay(for: $0.date) }
        let waterList = waterDays.map { DayWater(date: $0, oz: sum($1.map(\.ounces))) }.sorted { $0.date < $1.date }

        let lastBW = body.last?.value
        let kcal = person.calorieTarget ?? FoodTargets.suggestedCalories(person: person, bodyWeight: lastBW, goal: person.goalWeight)
        let protein = person.proteinTarget ?? FoodTargets.suggestedProtein(person: person, goal: person.goalWeight, bodyWeight: lastBW)

        let liveSession = sessions.filter { $0.personID == person.id && !$0.isFinished && now.timeIntervalSince($0.startedAt) < 4 * 3600 }
            .max { $0.startedAt < $1.startedAt }
        let live = liveSession.map {
            Live(day: Program.day(of: $0).title, startedAt: $0.startedAt, done: $0.completedIDs.count, total: $0.totalCount)
        }

        return FriendSnapshot(
            updated: now, goalWeight: person.goalWeight,
            streak: Streak(weeks: weeks, weekDone: thisWeek, weekPlanned: planned),
            workouts: workouts, prs: Array(prs.prefix(40)), lifts: Array(lifts.prefix(25)),
            body: body, food: food, targets: Targets(kcal: kcal, protein: protein, losing: Goals.isLosing(goal: person.goalWeight, bodyWeight: lastBW)),
            water: waterList, waterGoal: Goals.waterGoal(person: person, bodyWeight: lastBW),
            live: live, cardio: Array(cardio.filter { $0.kind != "Strength" }.prefix(30)))
    }
}

struct FriendMe: Codable, Equatable {
    var id: UUID
    var name: String
    var invite_code: String
    var share_workouts: Bool
    var share_body: Bool
    var share_food: Bool
}

/// Food and water days in a snapshot are midnight in the *sender's* time zone. Read on a phone in another
/// time zone (Eastern friend, phone in California) that midnight lands on the day before, so today showed 0.
/// Decoding moves each day to local midnight of the same calendar date, wherever the phone is.
enum FriendDay {
    static func local(_ senderMidnight: Date) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // The server sends noon UTC for each day; older snapshots hold the sender's midnight. Adding 11½ hours
        // keeps either one on its own date in UTC (midnight from UTC−11 to UTC+11, or noon UTC).
        let c = utc.dateComponents([.year, .month, .day], from: senderMidnight.addingTimeInterval(11.5 * 3600))
        // The same calendar with this phone's zone. Its own may count the years another way: 2026 is long ago in Thailand's.
        var here = Calendar(identifier: .gregorian)
        here.timeZone = Calendar.current.timeZone
        return here.date(from: c) ?? senderMidnight
    }
}

extension FriendSnapshot.DayFood {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(date: FriendDay.local(try c.decode(Date.self, forKey: .date)),
                  kcal: try c.decode(Double.self, forKey: .kcal),
                  protein: try c.decode(Double.self, forKey: .protein))
    }
}

extension FriendSnapshot.DayWater {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(date: FriendDay.local(try c.decode(Date.self, forKey: .date)),
                  oz: try c.decode(Double.self, forKey: .oz))
    }
}

struct FriendRow: Codable, Identifiable {
    var id: UUID
    var name: String
    var status: String
    var incoming: Bool
    var share_workouts: Bool
    var share_body: Bool
    var share_food: Bool
    var snapshot_at: Date?
    var snapshot: FriendSnapshot?

    var accepted: Bool { status == "accepted" }
}

extension FriendRow {
    /// A snapshot this version can't read (sent by a newer app, or damaged) is left out: that friend still shows, and so
    /// does everyone else.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  status: try c.decode(String.self, forKey: .status), incoming: try c.decode(Bool.self, forKey: .incoming),
                  share_workouts: try c.decode(Bool.self, forKey: .share_workouts),
                  share_body: try c.decode(Bool.self, forKey: .share_body),
                  share_food: try c.decode(Bool.self, forKey: .share_food),
                  snapshot_at: try? c.decodeIfPresent(Date.self, forKey: .snapshot_at),
                  snapshot: try? c.decodeIfPresent(FriendSnapshot.self, forKey: .snapshot))
    }
}

struct Cheer: Codable, Identifiable {
    var id: Int
    var from: String
    var emoji: String
    var message: String?
    var at: Date
    /// True when it was already delivered as a push notification.
    var pushed: Bool? = nil
}

// MARK: - Server calls

enum FriendsAPI {
    private static let base = "https://ojhfdyfeaxppvfcfacga.supabase.co/rest/v1/rpc/"
    // Public "anon" key: it can only call the gl_* functions, which check each phone's secret.
    private static let anonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9qaGZkeWZlYXhwcHZmY2ZhY2dhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU3MjM2MDMsImV4cCI6MjExMTI5OTYwM30._IWA25U7iv-UjAX1-YA3c_lxMuZzadeo1v-v2jFszH4"

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let d = Date(iso8601: s) ?? ISO8601DateFormatter().date(from: s) { return d }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "bad date \(s)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = .sortedKeys
        return e
    }()

    @discardableResult
    static func call(_ fn: String, _ params: [String: Any]) async throws -> Data {
        #if DEBUG
        // Tests that tap around must never reach the real server.
        if DebugSwitch.on("dbgOffline") && !FakeServers.isOn { throw FriendsError.server("Offline for a test.") }
        #endif
        var req = URLRequest(url: URL(string: base + fn)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: params)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw FriendsError.server(msg ?? "Couldn't reach the server. Check your connection.")
        }
        return data
    }
}

enum FriendsError: LocalizedError {
    case server(String)
    var errorDescription: String? { if case .server(let m) = self { return m }; return nil }
}

// MARK: - Per-person identity on this phone

enum FriendsIdentity {
    /// The key this person's sharing is tied to. It stays on the phone it was made on: a new iPhone gets the app's other data
    /// from the old one, but not this (a Gym Log backup has it). With `create`, a new one is made and kept when there's
    /// none; nil means the phone didn't let it be kept.
    static func secret(for person: UUID, create: Bool = false) -> String? {
        if let s = Keychain.get(account(person)) { return s }
        guard create else { return nil }
        let s = (0..<2).map { _ in UUID().uuidString.replacingOccurrences(of: "-", with: "") }.joined()
        guard keep(s, for: person) else { return nil }
        UserDefaults.standard.set(true, forKey: unusedKey(person))
        return s
    }

    static func keep(_ secret: String, for person: UUID) -> Bool {
        UserDefaults.standard.removeObject(forKey: unusedKey(person))
        return Keychain.set(secret, for: account(person))
    }

    /// Made here, but the server hasn't answered to it yet (there was no connection when sharing was started).
    static func isUnused(_ person: UUID) -> Bool { UserDefaults.standard.bool(forKey: unusedKey(person)) }
    static func markUsed(_ person: UUID) { UserDefaults.standard.removeObject(forKey: unusedKey(person)) }

    static func forget(_ person: UUID) {
        Keychain.set(nil, for: account(person))
        markUsed(person)
        UserDefaults.standard.removeObject(forKey: meKey(person))
        UserDefaults.standard.removeObject(forKey: "friends-pushhash-\(person.uuidString)")
        FriendsSync.forgetCheers(person)
    }

    private static func account(_ person: UUID) -> String { "friends-secret-\(person.uuidString)" }
    private static func unusedKey(_ person: UUID) -> String { "friends-unused-\(person.uuidString)" }

    static func meKey(_ person: UUID) -> String { "friends-me-\(person.uuidString)" }

    static func cachedMe(_ person: UUID) -> FriendMe? {
        guard let d = UserDefaults.standard.data(forKey: meKey(person)) else { return nil }
        return try? JSONDecoder().decode(FriendMe.self, from: d)
    }

    static func cache(_ me: FriendMe?, for person: UUID) {
        if let me, let d = try? JSONEncoder().encode(me) {
            UserDefaults.standard.set(d, forKey: meKey(person))
        } else {
            UserDefaults.standard.removeObject(forKey: meKey(person))
        }
    }
}

// MARK: - Screen state

@Observable
@MainActor
final class FriendsStore {
    let personID: UUID
    var me: FriendMe?
    var friends: [FriendRow] = []
    var cheers: [Cheer] = []
    var loading = false
    var error: String?
    /// Sharing was set up on another iPhone. This one got the app's data from it, but not the key (see `FriendsIdentity`),
    /// and without that the server doesn't know who's asking.
    private(set) var keyIsElsewhere = false
    static let keyIsElsewhereText = "Your friends are tied to a key that stays on the iPhone you set them up on. Restore a Gym Log backup made there to get them back, or start again with a new code."

    init(personID: UUID) {
        self.personID = personID
        cheers = FriendsSync.recentCheers(personID)
        reload()
    }

    private var secret: String? { FriendsIdentity.secret(for: personID) }

    /// What this phone has about their sharing. Home and Profile have a store each, so what's changed in one (or brought back
    /// by a backup) shows in the other once it looks here.
    func reload() {
        let known = FriendsIdentity.cachedMe(personID), hasKey = secret != nil
        let now = hasKey ? known : nil
        if me != now { me = now }
        if now == nil && !friends.isEmpty { friends = [] }
        if keyIsElsewhere != (known != nil && !hasKey) { keyIsElsewhere.toggle() }
    }

    func join(name: String, workouts: Bool, body: Bool, food: Bool) async {
        guard let s = FriendsIdentity.secret(for: personID, create: true) else {
            error = "This iPhone didn't let the app save your sharing key. Restart it and try again."
            return
        }
        await run {
            let data = try await FriendsAPI.call("gl_join", ["p_secret": s, "p_name": name, "p_workouts": workouts, "p_body": body, "p_food": food])
            let me = try JSONDecoder().decode(FriendMe.self, from: data)
            self.me = me
            self.keyIsElsewhere = false
            FriendsIdentity.markUsed(self.personID)
            FriendsIdentity.cache(me, for: self.personID)
            FriendsSync.requestPush()
        }
    }

    /// Joins and shows who's there. Asks for notifications last, so cheers can show as one.
    func startSharing(name: String, workouts: Bool, body: Bool, food: Bool) async {
        await join(name: name, workouts: workouts, body: body, food: food)
        guard error == nil else { return }
        await refresh()
        if await Reminders.requestPermission() { UIApplication.shared.registerForRemoteNotifications() }
    }

    func updateShares(workouts: Bool, body: Bool, food: Bool) async {
        reload()
        guard let me else { return }
        await join(name: me.name, workouts: workouts, body: body, food: food)
    }

    func refresh() async {
        reload()
        cheers = FriendsSync.recentCheers(personID)
        guard let s = secret, me != nil else { return }
        await run {
            let data = try await FriendsAPI.call("gl_friends", ["p_secret": s])
            // Away from the main thread: friends with years of workouts are a lot to read.
            let rows = try await Task.detached(priority: .userInitiated) {
                try FriendsAPI.decoder.decode(LossyArray<FriendRow>.self, from: data).elements
            }.value
            // Unless sharing was stopped while they were on their way.
            if self.me != nil { self.friends = rows }
        }
        cheers = FriendsSync.recentCheers(personID)
    }

    /// The code in what was typed or pasted: small letters, a space in the middle, or the whole message it was sent in.
    nonisolated static func code(in text: String) -> String {
        let words = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let sent = words.count > 2 ? words.last { $0.count == 6 && $0 == $0.uppercased() } : nil
        return (sent ?? words.joined()).uppercased()
    }

    func add(code typed: String) async -> String? {
        let code = Self.code(in: typed)
        guard let s = secret, !code.isEmpty else { return nil }
        var result: String?
        await run {
            let data = try await FriendsAPI.call("gl_add_friend", ["p_secret": s, "p_code": code])
            result = (try? JSONDecoder().decode(String.self, from: data))
                ?? String(data: data, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n"))
        }
        if let error { return error }   // refreshing would clear it
        await refresh()
        switch result {
        case "requested": return "Request sent. They'll see it next time they open Gym Log."
        case "accepted": return "You're now friends."
        case "already": return "You're already friends."
        case "self": return "That's your own code."
        case "not_found": return "No one has that code. Double-check it."
        default: return "Something went wrong. Try again in a moment."
        }
    }

    func respond(_ f: FriendRow, accept: Bool) async {
        guard let s = secret else { return }
        await run { try await FriendsAPI.call("gl_respond", ["p_secret": s, "p_other": f.id.uuidString, "p_accept": accept]) }
        if error == nil { await refresh() }
    }

    func remove(_ f: FriendRow) async {
        guard let s = secret else { return }
        await run { try await FriendsAPI.call("gl_remove", ["p_secret": s, "p_other": f.id.uuidString]) }
        if error == nil { await refresh() }
    }

    func cheer(_ f: FriendRow, emoji: String, message: String) async -> Bool {
        guard let s = secret else { return false }
        var ok = false
        await run {
            try await FriendsAPI.call("gl_cheer", ["p_secret": s, "p_to": f.id.uuidString, "p_emoji": emoji, "p_message": message])
            ok = true
        }
        return ok
    }

    func leave() async {
        guard let s = secret else { return }
        await run { try await FriendsAPI.call("gl_leave", ["p_secret": s]) }
        if error == nil {
            FriendsIdentity.forget(personID)
            reload()
            cheers = []
        }
    }

    private func run(_ work: () async throws -> Void) async {
        loading = true
        error = nil
        defer { loading = false }
        do { try await work() } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Background upkeep: upload snapshots, pick up cheers

enum FriendsSync {
    static let pushNonceKey = "friendsPushNonce"

    /// Ask the app to upload right away (e.g. just after joining).
    static func requestPush() {
        let d = UserDefaults.standard
        d.set(d.integer(forKey: pushNonceKey) + 1, forKey: pushNonceKey)
    }

    @MainActor
    static func push(people: [Person], sessions: [Session], sets: [SetEntry], weights: [WeightEntry],
                     bodies: [BodyWeight], foods: [FoodEntry], water: [WaterEntry]) async {
        for p in people {
            guard let secret = FriendsIdentity.secret(for: p.id), FriendsIdentity.cachedMe(p.id) != nil else { continue }
            // Apple Health is per phone; only the first person here gets its walks and runs.
            let cardio = p.id == people.first?.id ? HealthStore.shared.recent : []
            let snap = FriendSnapshot.build(person: p, sessions: sessions, sets: sets, weights: weights,
                                            bodies: bodies, foods: foods, water: water, cardio: cardio)
            guard let data = try? FriendsAPI.encoder.encode(snap),
                  let json = try? JSONSerialization.jsonObject(with: data) else { continue }
            // Skip the upload if nothing changed (ignoring the timestamp) and the last one is recent.
            var copy = snap
            copy.updated = .distantPast
            let hash = SHA256.hash(data: (try? FriendsAPI.encoder.encode(copy)) ?? Data())
                .map { String(format: "%02x", $0) }.joined()
            let key = "friends-pushhash-\(p.id.uuidString)"
            let lastKey = "friends-pushat-\(p.id.uuidString)"
            let last = UserDefaults.standard.double(forKey: lastKey)
            if UserDefaults.standard.string(forKey: key) == hash && Date.now.timeIntervalSince1970 - last < 6 * 3600 { continue }
            do {
                try await FriendsAPI.call("gl_push", ["p_secret": secret, "p_snapshot": json])
                UserDefaults.standard.set(hash, forKey: key)
                UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: lastKey)
                await announceStart(snap.live, secret: secret, person: p)
            } catch {
                continue
            }
        }
    }

    /// New cheers become notifications and are kept for the Friends section.
    @MainActor
    static func checkInbox(people: [Person]) async {
        for p in people {
            guard let secret = FriendsIdentity.secret(for: p.id), FriendsIdentity.cachedMe(p.id) != nil,
                  let data = try? await FriendsAPI.call("gl_inbox", ["p_secret": secret]),
                  let new = (try? FriendsAPI.decoder.decode(LossyArray<Cheer>.self, from: data))?.elements, !new.isEmpty else { continue }
            var all = recentCheers(p.id) + new
            all = Array(all.suffix(30))
            if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: cheersKey(p.id)) }
            for c in new where c.pushed != true {
                let content = UNMutableNotificationContent()
                content.title = "\(c.emoji) \(c.from)"
                content.body = (c.message?.isEmpty == false ? c.message! : "sent you a cheer")
                    + (people.count > 1 ? " (for \(p.name))" : "")
                content.sound = .default
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "cheer-\(c.id)", content: content, trigger: nil))
            }
        }
    }

    static let announceKey = "friendsAnnounceStart"

    /// "Alex started Push day 💪" to every friend, once per workout (if turned on).
    @MainActor
    private static func announceStart(_ live: FriendSnapshot.Live?, secret: String, person: Person) async {
        guard let live, UserDefaults.standard.object(forKey: announceKey) as? Bool ?? true else { return }
        let key = "friends-announced-\(person.id.uuidString)"
        let stamp = live.startedAt.timeIntervalSince1970
        guard UserDefaults.standard.double(forKey: key) != stamp else { return }
        UserDefaults.standard.set(stamp, forKey: key)
        let name = FriendsIdentity.cachedMe(person.id)?.name ?? person.name
        _ = try? await FriendsAPI.call("gl_broadcast", ["p_secret": secret, "p_emoji": "🏋️",
                                                        "p_message": "\(name) is at the gym: \(live.day). Join in? 💪"])
    }

    private static let leavingKey = "friendsLeaving"

    /// Someone deleted from the app: their friends don't see them anymore either. Tried again whenever the app is opened
    /// until the server has heard it.
    @MainActor
    static func leave(_ person: UUID, stillHere people: [Person]) async {
        guard FriendsIdentity.secret(for: person) != nil else { return FriendsIdentity.forget(person) }
        let d = UserDefaults.standard
        d.set((d.stringArray(forKey: leavingKey) ?? []).filter { $0 != person.uuidString } + [person.uuidString], forKey: leavingKey)
        await finishLeaving(people: people)
    }

    @MainActor
    static func finishLeaving(people: [Person]) async {
        let d = UserDefaults.standard
        for id in d.stringArray(forKey: leavingKey) ?? [] {
            if let person = UUID(uuidString: id), !people.contains(where: { $0.id == person }) {
                let store = FriendsStore(personID: person)
                await store.leave()
                if store.error != nil { continue }
            }   // or a backup has brought them back since
            d.set((d.stringArray(forKey: leavingKey) ?? []).filter { $0 != id }, forKey: leavingKey)
        }
    }

    static func forgetCheers(_ p: UUID) { UserDefaults.standard.removeObject(forKey: cheersKey(p)) }

    private static func cheersKey(_ p: UUID) -> String { "friends-cheers-\(p.uuidString)" }

    static func recentCheers(_ p: UUID) -> [Cheer] {
        guard let d = UserDefaults.standard.data(forKey: cheersKey(p)),
              let v = try? JSONDecoder().decode([Cheer].self, from: d) else { return [] }
        return v
    }
}

// MARK: - Background refresh: keep your stats fresh for friends and pick up nudges


enum FriendsBackground {
    static let taskID = (Bundle.main.bundleIdentifier ?? "com.surproductions.gymlog") + ".friends"

    /// Call once while the app is launching.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            schedule()
            let work = Task { @MainActor in
                await runOnce()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// Asks iOS to wake the app in about 30 minutes (iOS decides the exact time).
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    static func runOnce() async {
        let ctx = AppDatabase.shared.container.mainContext
        let people = (try? ctx.fetch(FetchDescriptor<Person>())) ?? []
        guard people.contains(where: { FriendsIdentity.cachedMe($0.id) != nil }) else { return }
        await FriendsSync.checkInbox(people: people)
        await FriendsSync.push(
            people: people,
            sessions: (try? ctx.fetch(FetchDescriptor<Session>())) ?? [],
            sets: (try? ctx.fetch(FetchDescriptor<SetEntry>())) ?? [],
            weights: (try? ctx.fetch(FetchDescriptor<WeightEntry>())) ?? [],
            bodies: (try? ctx.fetch(FetchDescriptor<BodyWeight>())) ?? [],
            foods: (try? ctx.fetch(FetchDescriptor<FoodEntry>())) ?? [],
            water: (try? ctx.fetch(FetchDescriptor<WaterEntry>())) ?? [])
    }
}

// MARK: - Push notifications (instant nudges)

enum PushRegistration {
    static let tokenKey = "apnsToken"

    /// Xcode (Debug) builds use Apple's sandbox push server; install-link builds use production.
    static var environment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    /// Ask iOS for a push token if notifications are allowed.
    static func registerIfAllowed() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    static func received(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: tokenKey)
        Task { await upload() }
    }

    /// Tell the server this phone's token for every person here who shares with friends.
    @MainActor
    static func upload() async {
        guard let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        let people = (try? AppDatabase.shared.container.mainContext.fetch(FetchDescriptor<Person>())) ?? []
        for p in people {
            guard let secret = FriendsIdentity.secret(for: p.id), FriendsIdentity.cachedMe(p.id) != nil else { continue }
            _ = try? await FriendsAPI.call("gl_set_push", ["p_secret": secret, "p_token": token, "p_env": environment])
        }
    }
}

// MARK: - New builds from the install link

struct AppRelease: Codable, Equatable {
    var version: String?
    var build: Int?
    var notes: String?
    var install_url: String?
}

enum AppUpdate {
    static let installURL = URL(string: "https://ojhfdyfeaxppvfcfacga.supabase.co/functions/v1/install")!

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }

    /// The newest published build, if it's newer than this one.
    static func check() async -> AppRelease? {
        guard let data = try? await FriendsAPI.call("gl_latest_release", [:]),
              let r = try? JSONDecoder().decode(AppRelease.self, from: data),
              let b = r.build, b > currentBuild else { return nil }
        return r
    }
}
