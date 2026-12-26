#if DEBUG
import Foundation

/// `-dbgDamagedData YES`: the app finds data it can't open. A file of its own, made again at every start: the app's real one
/// isn't touched.
enum FakeDatabase {
    static func damaged() -> URL? {
        guard UserDefaults.standard.bool(forKey: "dbgDamagedData") else { return nil }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("damaged-\(UUID())", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("default.store")
        return (try? Data(repeating: 7, count: 20_000).write(to: file)) == nil ? nil : file
    }
}

/// `-dbgOpenFile YES`: coming back to the app opens a backup in it, the way Share → Gym Log in the Files app does (iOS copies
/// the file into the app's Inbox and hands that over). Once for every time the app was left.
enum FakeFiles {
    static var away = false

    static func toOpen() -> URL? {
        guard away, UserDefaults.standard.bool(forKey: "dbgOpenFile") else { return nil }
        away = false
        let inbox = URL.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let url = inbox.appendingPathComponent("GymLog-Backup-2026-11-03.json")
        let alex = "8C4B9E2A-1F3D-4C5B-9A7E-2D6F8B1C3E40"
        let json = """
        {"app":"GymLog","version":8,"exportedAt":"2026-11-03T18:20:00Z",
         "people":[{"id":"\(alex)","name":"Alex","createdAt":"2026-10-01T15:00:00Z","goalWeight":160}],
         "sessions":[{"id":"6E2A1B3C-4D5E-4F60-8172-93A4B5C6D7E8","personID":"\(alex)","dayID":"d1","totalCount":5,
           "completedIDs":["bench","ohp","incdb"],"startedAt":"2026-11-02T22:05:00Z","endedAt":"2026-11-02T23:10:00Z"}],
         "weights":[{"personID":"\(alex)","exerciseID":"bench","weight":135,"date":"2026-11-02T22:10:00Z"}],
         "bodyWeights":[{"personID":"\(alex)","weight":150.5,"date":"2026-11-02T13:00:00Z"}],
         "settings":{"trainingDays":"2,3,5,6","remindersOn":true,"reminderMinutes":1020,"activePersonID":"\(alex)"},
         "savedMeals":{"\(alex)":[{"id":"9D5CAF3B-2E4D-4D6C-8B8F-3E7A9C2D4F51","name":"Overnight oats","kcal":350,"protein":14,
           "carbs":60,"fat":6,"favorite":true,"uses":12}]},
         "preferences":{"useKilograms":true}}
        """
        return (try? Data(json.utf8).write(to: url)) == nil ? nil : url
    }
}

/// Stands in for Claude, the food databases and the friends server in tests, so nothing goes out to the internet, nobody
/// pays for it and no real friend sees it. Unit tests put in their own `answer`; UI tests pick one with `-dbgClaude good`
/// (or slow, cut, declined, busy, offline) and `-dbgFriends good` (or dropped: the connection is lost after joining).
final class FakeServers: URLProtocol {
    struct Reply {
        var status = 200
        var body = Data()
        var wait: TimeInterval = 0
        var failure: URLError.Code?

        /// What the Messages API sends for this text. The thinking comes first, in a block of its own.
        static func text(_ text: String, stop: String = "end_turn", wait: TimeInterval = 0) -> Reply {
            var blocks: [[String: Any]] = [["type": "thinking", "thinking": "", "signature": "c2lnbmF0dXJl"]]
            if !text.isEmpty { blocks.append(["type": "text", "text": text]) }
            return json(["id": "msg_test", "type": "message", "role": "assistant", "content": blocks, "stop_reason": stop], wait: wait)
        }

        static func json(_ object: [String: Any], status: Int = 200, wait: TimeInterval = 0) -> Reply {
            Reply(status: status, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), wait: wait)
        }

        static func error(_ status: Int, _ type: String, _ message: String) -> Reply {
            json(["type": "error", "error": ["type": type, "message": message]], status: status)
        }
    }

    /// Gets each request with its JSON, away from the main thread. Nothing is faked while it's nil.
    static var answer: ((URLRequest, [String: Any]) -> Reply)? {
        didSet {
            if answer != nil { URLProtocol.registerClass(FakeServers.self) } else { URLProtocol.unregisterClass(FakeServers.self) }
        }
    }

    static var isOn: Bool { answer != nil }

    static let claude = "api.anthropic.com", friends = "ojhfdyfeaxppvfcfacga.supabase.co"
    private static let hosts = [claude, "api.nal.usda.gov", "world.openfoodfacts.org", friends]
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { isOn && hosts.contains(request.url?.host ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let json = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any] ?? [:]
        let reply = Self.answer?(request, json) ?? Reply(failure: .notConnectedToInternet)
        DispatchQueue.global().asyncAfter(deadline: .now() + reply.wait) { [self] in
            guard !stopped else { return }
            if let failure = reply.failure {
                // With the words iOS has for it: a made-up error has none.
                let words: [URLError.Code: String] = [.notConnectedToInternet: "The Internet connection appears to be offline.",
                                                      .timedOut: "The request timed out."]
                client?.urlProtocol(self, didFailWithError: URLError(failure, userInfo: [NSLocalizedDescriptionKey: words[failure] ?? "\(failure)"]))
                return
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() { stopped = true }

    /// By the time a request gets here, its body is a stream.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), chunk = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = stream.read(&chunk, maxLength: chunk.count)
            guard n > 0 else { return data }
            data.append(chunk, count: n)
        }
    }

    // MARK: Answers for UI tests

    /// Turns on the answers picked with `-dbgClaude` and `-dbgFriends`, if any.
    static func startFromLaunchArguments() {
        let d = UserDefaults.standard
        let claudeIs = d.string(forKey: "dbgClaude"), friendsAre = d.string(forKey: "dbgFriends")
        guard claudeIs != nil || friendsAre != nil else { return }
        // Keys stay in the app's memory: builds for tests aren't signed, and can't use the phone's Keychain.
        Keychain.inMemory = [:]
        let server = FakeFriends()
        server.dropsAfterJoining = friendsAre == "dropped"
        answer = { request, json in
            switch request.url?.host {
            case claude: return claudeIs.map { reply($0, to: json) } ?? Reply(failure: .notConnectedToInternet)
            case friends: return friendsAre == nil ? Reply(failure: .notConnectedToInternet) : server.reply(to: request, json)
            default: return .json(["status": 0, "foods": [Any]()])
            }
        }
    }

    private static func reply(_ kind: String, to json: [String: Any]) -> Reply {
        switch kind {
        case "slow": return .text(sample(for: question(in: json)), wait: 5)
        case "cut": return .text("", stop: "max_tokens")
        case "declined": return .text("", stop: "refusal")
        case "busy": return .error(529, "overloaded_error", "Overloaded")
        case "offline": return Reply(failure: .notConnectedToInternet)
        default: return .text(sample(for: question(in: json)), wait: 0.3)
        }
    }

    /// The text of the last message in a request.
    static func question(in json: [String: Any]) -> String {
        let last = (json["messages"] as? [[String: Any]])?.last?["content"]
        if let text = last as? String { return text }
        return (last as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    /// A good answer to each thing the app asks.
    static func sample(for question: String) -> String {
        if question.contains("nutrition estimator") {
            return """
            Here it is:
            {"meal_name": "Chicken and rice bowl", "items": [
              {"name": "Chicken thigh", "grams": 200, "calories": 420, "protein_g": 48, "carbs_g": 0, "fat_g": 24, "usda_query": "chicken thigh cooked"},
              {"name": "White rice", "grams": 300, "calories": 390, "protein_g": 8, "carbs_g": 85, "fat_g": 1, "usda_query": "rice white cooked"}
            ], "notes": "Assumed two cups of rice."}
            """
        }
        if question.contains("Pick the best training plan") {
            return "{\"plan\": \"\(PlanLibrary.all.last?.id ?? "")\", \"why\": \"It fits the days you train. You can keep it up.\"}"
        }
        if question.contains("A gym app shows a 3D person") { return "{\"like\": \"goblet squat\", \"muscles\": [\"Quads\", \"Glutes\"]}" }
        if question.contains("form tips") { return "## Do this\n- Brace before you lift\n- Move slowly\n\n## Avoid\n- Holding your breath" }
        if question.contains("lean bulk") { return "- **Greek yogurt and granola**: 420 kcal, 28 g protein, no cooking" }
        return "**Good week.** Add 5 lb to your first press and keep the rest the same."
    }
}

/// The friends server, in memory: one friend at the gym right now, one with a long name who shares only workouts, one who
/// never opened the app again, someone who wants to be friends and someone who hasn't answered yet.
final class FakeFriends: @unchecked Sendable {
    /// Everything it was asked, in order.
    private(set) var calls: [(name: String, given: [String: Any])] = []
    /// Who has joined, by their key.
    private(set) var accounts: [String: [String: Any]] = [:]
    var friends: [[String: Any]] = FakeFriends.samples
    /// The connection is lost once someone has joined: friends still load, nothing else goes through.
    var dropsAfterJoining = false
    private var inbox: [[String: Any]] = [
        ["id": 7, "from": "Sam", "emoji": "\u{1F525}", "message": "Keep it up!", "at": "2026-12-24T18:03:11.123456+00:00", "pushed": true],
    ]
    private let lock = NSLock()

    /// What the app sends to each function, all of it.
    private static let needs: [String: Set<String>] = [
        "gl_join": ["p_secret", "p_name", "p_workouts", "p_body", "p_food"], "gl_friends": ["p_secret"],
        "gl_add_friend": ["p_secret", "p_code"], "gl_respond": ["p_secret", "p_other", "p_accept"], "gl_remove": ["p_secret", "p_other"],
        "gl_cheer": ["p_secret", "p_to", "p_emoji", "p_message"], "gl_leave": ["p_secret"], "gl_push": ["p_secret", "p_snapshot"],
        "gl_inbox": ["p_secret"], "gl_broadcast": ["p_secret", "p_emoji", "p_message"], "gl_set_push": ["p_secret", "p_token", "p_env"],
        "gl_latest_release": [],
    ]

    func reply(to request: URLRequest, _ json: [String: Any]) -> FakeServers.Reply {
        lock.lock()
        defer { lock.unlock() }
        let name = request.url?.lastPathComponent ?? ""
        calls.append((name, json))
        guard let needs = Self.needs[name], Set(json.keys) == needs else {
            return .json(["code": "PGRST202", "message": "Could not find the function public.\(name) with those parameters"], status: 404)
        }
        if name == "gl_latest_release" { return Self.value(NSNull()) }
        let key = json["p_secret"] as? String ?? ""
        if dropsAfterJoining && accounts[key] != nil && name != "gl_friends" { return .init(failure: .notConnectedToInternet) }
        if name == "gl_join" {
            var me = accounts[key] ?? ["id": UUID().uuidString.lowercased(), "invite_code": "K7QX2M"]
            me["name"] = json["p_name"]
            for what in ["workouts", "body", "food"] { me["share_\(what)"] = json["p_\(what)"] }
            accounts[key] = me
            return .json(me, wait: 0.2)
        }
        guard accounts[key] != nil else { return .json(["code": "P0001", "message": "Not signed up"], status: 400) }
        let other = ((json["p_other"] ?? json["p_to"]) as? String)?.lowercased()
        let i = friends.firstIndex { ($0["id"] as? String) == other }
        switch name {
        case "gl_friends": return Self.value(friends, wait: 0.2)
        case "gl_inbox":
            defer { inbox = [] }   // each is handed out once
            return Self.value(inbox)
        case "gl_add_friend":
            switch (json["p_code"] as? String)?.uppercased() {
            case "K7QX2M": return Self.value("self")
            case "SAM123": return Self.value("already")
            case "PRIYA1": return Self.value("accepted")
            case "NEW456": return Self.value("requested")
            default: return Self.value("not_found")
            }
        case "gl_respond":
            guard let i else { return .json(["message": "No such request"], status: 400) }
            if json["p_accept"] as? Bool == true { friends[i]["status"] = "accepted" } else { friends.remove(at: i) }
        case "gl_remove":
            guard let i else { return .json(["message": "Not friends"], status: 400) }
            friends.remove(at: i)
        case "gl_cheer": guard i != nil else { return .json(["message": "Not friends"], status: 400) }
        case "gl_leave": accounts[key] = nil
        default: break
        }
        return .init(status: 204)
    }

    /// Any JSON value on its own, like the text the server answers with.
    private static func value(_ v: Any, wait: TimeInterval = 0) -> FakeServers.Reply {
        .init(body: (try? JSONSerialization.data(withJSONObject: v, options: .fragmentsAllowed)) ?? Data(), wait: wait)
    }

    // MARK: Sample friends

    static let samples: [[String: Any]] = [
        row("Sam", 1, snapshot: full),
        row("Maximiliana Konstantinopoulou-Richardson", 2, body: false, food: false, snapshot: workoutsOnly),
        row("Jo", 3, snapshot: nil),
        row("Priya", 4, status: "pending", incoming: true, snapshot: nil),
        row("Lee", 5, status: "pending", snapshot: nil),
    ]

    static func row(_ name: String, _ number: Int, status: String = "accepted", incoming: Bool = false,
                    body: Bool = true, food: Bool = true, snapshot: FriendSnapshot?) -> [String: Any] {
        var r: [String: Any] = ["id": "00000000-0000-4000-8000-00000000000\(number)", "name": name, "status": status, "incoming": incoming,
                                "share_workouts": true, "share_body": body, "share_food": food]
        if let snapshot, let data = try? FriendsAPI.encoder.encode(snapshot) {
            r["snapshot"] = try? JSONSerialization.jsonObject(with: data)
            // The way Postgres writes the time.
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            r["snapshot_at"] = f.string(from: snapshot.updated).replacingOccurrences(of: "Z", with: "456+00:00")
        } else {
            r["snapshot"] = NSNull()
            r["snapshot_at"] = NSNull()
        }
        return r
    }

    private static func ago(_ days: Int, _ hour: Int = 17) -> Date {
        let cal = Calendar.current
        return cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: .now))!.addingTimeInterval(Double(hour) * 3600)
    }

    private static var full: FriendSnapshot {
        FriendSnapshot(
            updated: .now.addingTimeInterval(-240), goalWeight: 172, streak: .init(weeks: 6, weekDone: 3, weekPlanned: 4),
            workouts: [12, 9, 7, 5, 2, 1].map { .init(date: ago($0), day: $0 % 2 == 0 ? "Pull day" : "Push day", done: 5, total: 6, minutes: 58, avgHR: 128) },
            prs: [.init(exercise: "Barbell bench press", weight: 225, reps: 5, date: ago(1), assisted: false, timed: false),
                  .init(exercise: "Plank", weight: 0, reps: 95, date: ago(5), assisted: false, timed: true),
                  .init(exercise: "Assisted pull-up", weight: 40, reps: 8, date: ago(9), assisted: true, timed: false)],
            lifts: [.init(exercise: "Barbell bench press", points: (0..<8).map { .init(date: ago(56 - $0 * 7), value: 185 + Double($0) * 5) })],
            body: (0..<10).map { .init(date: ago(60 - $0 * 6, 8), value: 181 - Double($0) * 0.7) },
            food: [6, 5, 4, 2, 1, 0].map { .init(date: ago($0, 0), kcal: $0 == 0 ? 1240 : 2580, protein: $0 == 0 ? 82 : 171) },
            targets: .init(kcal: 2600, protein: 170, losing: false),
            water: [3, 2, 1, 0].map { .init(date: ago($0, 0), oz: $0 == 0 ? 48 : 104) }, waterGoal: 100,
            live: .init(day: "Leg day", startedAt: .now.addingTimeInterval(-1500), done: 2, total: 6),
            cardio: [.init(id: UUID(), kind: "Run", start: ago(3, 7), minutes: 31, miles: 3.2, kcal: 340)])
    }

    private static var workoutsOnly: FriendSnapshot {
        FriendSnapshot(updated: .now.addingTimeInterval(-90_000), streak: .init(weeks: 0, weekDone: 1, weekPlanned: 5),
                       workouts: [.init(date: ago(1), day: "Full body and conditioning", done: 7, total: 7, minutes: 74, avgHR: nil)])
    }
}
#endif
