import SwiftData
import SwiftUI
import XCTest
@testable import GymLog

/// Everything the app asks the friends server, and the screens with what comes back. A stand-in answers: nothing here
/// reaches the real server, and no real friend sees any of it.
@MainActor
final class FriendsTests: ScreenTestCase {
    private var server = FakeFriends()
    private var pushes: Int { server.calls.filter { $0.name == "gl_push" }.count }

    override func setUp() async throws {
        try await super.setUp()
        Keychain.inMemory = [:]
        let server = FakeFriends()
        self.server = server
        FakeServers.answer = { server.reply(to: $0, $1) }
    }

    override func tearDown() async throws {
        closeAll()
        FriendsIdentity.forget(person.id)
        FakeServers.answer = nil
        Keychain.inMemory = nil
        UserDefaults.standard.removeObject(forKey: "friendsLeaving")
        try await super.tearDown()
    }

    private func joined() async -> FriendsStore {
        let store = FriendsStore(personID: person.id)
        await store.join(name: "Alex", workouts: true, body: true, food: true)
        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertNotNil(store.me)
        return store
    }

    private func push() async throws {
        let ctx = container.mainContext
        await FriendsSync.push(people: [person], sessions: try ctx.fetch(FetchDescriptor<Session>()), sets: try ctx.fetch(FetchDescriptor<SetEntry>()),
                               weights: try ctx.fetch(FetchDescriptor<WeightEntry>()), bodies: try ctx.fetch(FetchDescriptor<BodyWeight>()),
                               foods: try ctx.fetch(FetchDescriptor<FoodEntry>()), water: try ctx.fetch(FetchDescriptor<WaterEntry>()))
    }

    private func friend(_ name: String, in store: FriendsStore) throws -> FriendRow {
        try XCTUnwrap(store.friends.first { $0.name.hasPrefix(name) }, "\(name) isn't there")
    }

    // MARK: What's asked

    func testFromStartingToStopping() async throws {
        let store = FriendsStore(personID: person.id)
        XCTAssertNil(store.me)
        XCTAssertFalse(store.keyIsElsewhere)
        await store.refresh()
        XCTAssertEqual(server.calls.count, 0, "Asked about someone who doesn't share")

        await store.join(name: "Alex", workouts: true, body: false, food: true)
        XCTAssertNil(store.error)
        XCTAssertEqual(store.me?.name, "Alex")
        XCTAssertEqual(store.me?.invite_code, "K7QX2M")
        XCTAssertEqual(store.me?.share_body, false)
        await store.refresh()
        XCTAssertEqual(store.friends.map { String($0.name.prefix(3)) }, ["Sam", "Max", "Jo", "Pri", "Lee"])
        XCTAssertEqual(store.friends.filter(\.accepted).count, 3)

        for (code, answer) in [("k7qx2m", "That's your own code."), ("SAM 123", "You're already friends."), ("priya1", "You're now friends."),
                               ("Add me on Gym Log! My friend code is NEW456", "Request sent. They'll see it next time they open Gym Log."),
                               ("ABCDEF", "No one has that code. Double-check it.")] {
            let said = await store.add(code: code)
            XCTAssertEqual(said, answer, code)
        }
        let nothing = await store.add(code: "  ")
        XCTAssertNil(nothing)

        await store.respond(try friend("Priya", in: store), accept: true)
        XCTAssertNil(store.error)
        XCTAssertTrue(try friend("Priya", in: store).accepted)
        server.friends.append(FakeFriends.row("Kim", 6, status: "pending", incoming: true, snapshot: nil))
        await store.refresh()
        await store.respond(try friend("Kim", in: store), accept: false)
        XCTAssertNil(store.error)
        XCTAssertFalse(store.friends.contains { $0.name == "Kim" })
        await store.remove(try friend("Max", in: store))
        XCTAssertNil(store.error)
        XCTAssertFalse(store.friends.contains { $0.name.hasPrefix("Max") })

        let cheered = await store.cheer(try friend("Sam", in: store), emoji: "🔥", message: "Keep it up!")
        XCTAssertTrue(cheered, store.error ?? "")
        await store.updateShares(workouts: true, body: true, food: false)
        XCTAssertEqual([store.me?.share_workouts, store.me?.share_body, store.me?.share_food], [true, true, false])
        XCTAssertEqual(server.accounts.values.first?["share_food"] as? Bool, false)

        await store.leave()
        XCTAssertNil(store.error)
        XCTAssertNil(store.me)
        XCTAssertTrue(store.friends.isEmpty)
        XCTAssertTrue(server.accounts.isEmpty)
        XCTAssertNil(FriendsIdentity.secret(for: person.id))
        XCTAssertFalse(FriendsStore(personID: person.id).keyIsElsewhere)
    }

    /// Without a connection nothing changes, and it says so. Each of these looked as if it had worked.
    func testWithoutAConnection() async throws {
        let store = await joined()
        let before = store.me, jo = try friend("Jo", in: store), priya = try friend("Priya", in: store)
        server.dropsAfterJoining = true
        let offline = "The Internet connection appears to be offline."

        await store.updateShares(workouts: false, body: false, food: false)
        XCTAssertEqual(store.error, offline)
        XCTAssertEqual(store.me, before)
        let cheered = await store.cheer(jo, emoji: "🔥", message: "Hi")
        XCTAssertFalse(cheered)
        XCTAssertEqual(store.error, offline)
        let added = await store.add(code: "NEW456")
        XCTAssertEqual(added, offline)
        await store.respond(priya, accept: true)
        XCTAssertEqual(store.error, offline)
        XCTAssertFalse(try friend("Priya", in: store).accepted)
        await store.remove(jo)
        XCTAssertEqual(store.error, offline)
        XCTAssertNoThrow(try friend("Jo", in: store))
        await store.leave()
        XCTAssertEqual(store.error, offline)
        XCTAssertEqual(store.me, before)
        XCTAssertNotNil(FriendsIdentity.secret(for: person.id))
    }

    func testAnswersThatArentWhatWasAsked() async throws {
        let store = await joined()
        let friends = store.friends.map(\.id), jo = try friend("Jo", in: store)
        let noServer = "Couldn't reach the server. Check your connection."
        for (reply, words) in [(FakeServers.Reply.json(["message": "Too many cheers today."], status: 400), "Too many cheers today."),
                               (.init(status: 502, body: Data("<html>Bad gateway</html>".utf8)), noServer),
                               (.init(status: 500), noServer), (.init(failure: .timedOut), "The request timed out.")] {
            FakeServers.answer = { _, _ in reply }
            let cheered = await store.cheer(jo, emoji: "🔥", message: "Hi")
            XCTAssertFalse(cheered)
            XCTAssertEqual(store.error, words)
            await store.refresh()
            XCTAssertEqual(store.error, words)
            XCTAssertEqual(store.friends.map(\.id), friends, "The friends are gone")
        }
        // A sign-in page of a hotel's Wi-Fi, say.
        for page in ["<html>Welcome</html>", "", "{}", "null", "3"] {
            FakeServers.answer = { _, _ in .init(body: Data(page.utf8)) }
            await store.refresh()
            XCTAssertNotNil(store.error, page)
            XCTAssertEqual(store.friends.map(\.id), friends, page)
            let before = store.me
            await store.updateShares(workouts: false, body: false, food: false)
            XCTAssertNotNil(store.error, page)
            XCTAssertEqual(store.me, before, page)
        }
    }

    func testCodesTheWayPeopleTypeThem() {
        for text in ["K7QX2M", "k7qx2m", " K7Q X2M ", "k7qx-2m\n", "\"K7QX2M\"", "Add me on Gym Log! My friend code is K7QX2M", "MY FRIEND CODE IS K7QX2M"] {
            XCTAssertEqual(FriendsStore.code(in: text), "K7QX2M", text)
        }
        for text in ["", "  ", "?!"] { XCTAssertEqual(FriendsStore.code(in: text), "") }
    }

    /// Home and Profile have these settings each. What was turned off in one was still on in the other, and the next change
    /// made there shared it again.
    func testWhatsTurnedOffStaysOff() async {
        let home = await joined()
        let profile = FriendsStore(personID: person.id)
        await profile.updateShares(workouts: true, body: true, food: false)
        XCTAssertNil(profile.error)
        home.reload()   // what the switches do when they come up
        XCTAssertEqual(home.me, profile.me)
        XCTAssertEqual(home.me?.share_food, false)
        // Stopped in Profile: Home doesn't go on showing friends.
        await profile.leave()
        await home.refresh()
        XCTAssertNil(home.me)
        XCTAssertTrue(home.friends.isEmpty)
        XCTAssertFalse(home.keyIsElsewhere)
    }

    // MARK: Another iPhone, a reinstalled app

    func testANewIPhone() async throws {
        _ = await joined()
        Keychain.inMemory = [:]   // it got everything else from the old one
        let store = FriendsStore(personID: person.id)
        XCTAssertNil(store.me)
        XCTAssertTrue(store.keyIsElsewhere)
        let asked = server.calls.count
        await store.refresh()
        try await push()
        await FriendsSync.checkInbox(people: [person])
        XCTAssertEqual(server.calls.count, asked)
        await store.join(name: "Alex", workouts: true, body: true, food: true)
        XCTAssertNil(store.error)
        XCTAssertNotNil(store.me)
        XCTAssertFalse(store.keyIsElsewhere)
        XCTAssertEqual(server.accounts.count, 2)
    }

    func testABackupBringsFriendsBack() async throws {
        let first = await joined()
        let key = FriendsIdentity.secret(for: person.id)
        let keys = try XCTUnwrap(Backup.read(Backup.data(context: container.mainContext)).friends)
        XCTAssertEqual(keys.count, 1)

        // On a new iPhone.
        Keychain.inMemory = [:]
        let store = FriendsStore(personID: person.id)
        XCTAssertTrue(store.keyIsElsewhere)
        XCTAssertEqual(Backup.restoreFriendKeys(keys), 1)
        await store.refresh()
        XCTAssertEqual(store.me, first.me)
        XCTAssertFalse(store.friends.isEmpty)
        XCTAssertFalse(store.keyIsElsewhere)

        // Deleted and installed again: iOS keeps the key, nothing else.
        FriendsIdentity.cache(nil, for: person.id)
        XCTAssertNil(FriendsStore(personID: person.id).me)
        XCTAssertEqual(Backup.restoreFriendKeys(keys), 1)
        XCTAssertEqual(FriendsStore(personID: person.id).me, first.me)

        // Started again before restoring, but without a connection: that key was never used, so nothing is lost with it.
        FriendsIdentity.forget(person.id)
        FakeServers.answer = { _, _ in .init(failure: .notConnectedToInternet) }
        let offline = FriendsStore(personID: person.id)
        await offline.join(name: "Alex", workouts: true, body: true, food: true)
        XCTAssertNotNil(offline.error)
        let unused = try XCTUnwrap(FriendsIdentity.secret(for: person.id))
        await offline.join(name: "Alex", workouts: true, body: true, food: true)
        XCTAssertEqual(FriendsIdentity.secret(for: person.id), unused, "Trying again must reach the same account")
        XCTAssertEqual(Backup.restoreFriendKeys(keys), 1)
        XCTAssertEqual(FriendsIdentity.secret(for: person.id), key)

        // One in use stays.
        FriendsIdentity.forget(person.id)
        let server = self.server
        FakeServers.answer = { server.reply(to: $0, $1) }
        _ = await joined()
        let inUse = FriendsIdentity.secret(for: person.id)
        XCTAssertNotEqual(inUse, key)
        XCTAssertEqual(Backup.restoreFriendKeys(keys), 0)
        XCTAssertEqual(FriendsIdentity.secret(for: person.id), inUse)
    }

    /// Their friends kept seeing someone who was deleted from the app, and there was no way left to stop it.
    func testDeletingAPersonStopsTheirSharing() async throws {
        _ = await joined()
        let other = Person(name: "Kim")
        server.dropsAfterJoining = true
        await FriendsSync.leave(person.id, stillHere: [other])
        XCTAssertEqual(server.accounts.count, 1)
        server.dropsAfterJoining = false
        await FriendsSync.finishLeaving(people: [other])
        XCTAssertTrue(server.accounts.isEmpty, "Still on the server")
        XCTAssertNil(FriendsIdentity.secret(for: person.id))
        let asked = server.calls.count
        await FriendsSync.finishLeaving(people: [other])
        XCTAssertEqual(server.calls.count, asked)

        // Back from a backup before the server heard of it: they stay.
        _ = await joined()
        server.dropsAfterJoining = true
        await FriendsSync.leave(person.id, stillHere: [other])
        server.dropsAfterJoining = false
        await FriendsSync.finishLeaving(people: [other, person])
        await FriendsSync.finishLeaving(people: [other])
        XCTAssertEqual(server.accounts.count, 1)
    }

    // MARK: What friends get

    func testWhatFriendsGet() async throws {
        let ctx = container.mainContext
        let day = Program.days[0]
        ctx.insert(FoodEntry(personID: person.id, name: "Oats", calories: 400, protein: 20, carbs: 60, fat: 8, date: .now))
        ctx.insert(WaterEntry(personID: person.id, ounces: 24, date: .now))
        let session = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count, startedAt: .now.addingTimeInterval(-600))
        ctx.insert(session)
        try await push()
        XCTAssertEqual(pushes, 0, "Sent something before sharing was on")

        _ = await joined()
        try await push()
        XCTAssertEqual(pushes, 1)
        let sent = try XCTUnwrap(server.calls.last { $0.name == "gl_push" }?.given["p_snapshot"])
        let got = try FriendsAPI.decoder.decode(FriendSnapshot.self, from: JSONSerialization.data(withJSONObject: sent))
        XCTAssertGreaterThan(got.workouts?.count ?? 0, 20)
        XCTAssertFalse(got.prs?.isEmpty ?? true)
        XCTAssertFalse(got.lifts?.isEmpty ?? true)
        XCTAssertEqual(got.live?.day, day.title)
        XCTAssertNotNil(got.liveNow)
        let today = try XCTUnwrap(FriendToday(got))
        XCTAssertEqual(today.kcal, 400)
        XCTAssertEqual(today.waterOz, 24)
        XCTAssertEqual(today.workedOut, false)
        XCTAssertFalse(Feed.events([try friendRow(got)]).isEmpty)

        // "Alex is at the gym", once.
        let told = server.calls.filter { $0.name == "gl_broadcast" }.compactMap { $0.given["p_message"] as? String }
        XCTAssertEqual(told, ["Alex is at the gym: \(day.title). Join in? 💪"])

        // Only when there's something new.
        try await push()
        let both = server.calls.filter { $0.name == "gl_push" }.compactMap { $0.given["p_snapshot"] as? [String: Any] }
        let differ = both.first?.keys.filter { $0 != "updated" && !(both[0][$0] as AnyObject).isEqual(both.last?[$0]) } ?? []
        XCTAssertEqual(pushes, 1, "Sent again: \(differ.map { "\($0): \(both[0][$0] ?? "") → \(both.last?[$0] ?? "")".prefix(1500) })")
        ctx.insert(FoodEntry(personID: person.id, name: "Eggs", calories: 200, protein: 18, carbs: 1, fat: 14, date: .now))
        try await push()
        XCTAssertEqual(pushes, 2)
        XCTAssertEqual(server.calls.filter { $0.name == "gl_broadcast" }.count, 1)
    }

    /// The database gives everything in any order. That's not news, and a record stays from the first time.
    func testTheSameThingInAnotherOrderIsNotNews() throws {
        let ctx = container.mainContext
        let ex = try XCTUnwrap(Program.days.flatMap(\.exercises).first { $0.weighted && !$0.isTimed })
        let first = Date.now.addingTimeInterval(-40 * 86_400)
        for days in [0.0, 7, 21] {
            ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: 0, weight: 5000, reps: 5,
                                date: first.addingTimeInterval(days * 86_400)))
        }
        for part in [0.1, 0.2, 0.3, 33.3] {
            ctx.insert(FoodEntry(personID: person.id, name: "Bite", calories: part, protein: part, carbs: 0, fat: 0, date: .now))
            ctx.insert(WaterEntry(personID: person.id, ounces: part, date: .now))
        }
        // The same exercise on two days of the program: two IDs, one name.
        let twins = Dictionary(grouping: Program.days.flatMap(\.exercises), by: \.name).values.first { Set($0.map(\.id)).count > 1 }
        let twin = try XCTUnwrap(twins, "Nothing in the program is there twice any more")
        for (n, one) in twin.enumerated() {
            for days in [0.0, 14] {
                ctx.insert(WeightEntry(personID: person.id, exerciseID: one.id, weight: 60,
                                       date: first.addingTimeInterval((days + Double(n) * 3) * 86_400)))
            }
            ctx.insert(SetEntry(personID: person.id, exerciseID: one.id, setIndex: 0, weight: 6000 + Double(n), reps: 5,
                                date: first.addingTimeInterval(Double(n) * 86_400)))
        }
        let sessions = try ctx.fetch(FetchDescriptor<Session>()), sets = try ctx.fetch(FetchDescriptor<SetEntry>())
        let weights = try ctx.fetch(FetchDescriptor<WeightEntry>()), bodies = try ctx.fetch(FetchDescriptor<BodyWeight>())
        let foods = try ctx.fetch(FetchDescriptor<FoodEntry>()), water = try ctx.fetch(FetchDescriptor<WaterEntry>())
        var seen: Set<Data> = []
        for _ in 0..<12 {
            var s = FriendSnapshot.build(person: person, sessions: sessions.shuffled(), sets: sets.shuffled(), weights: weights.shuffled(),
                                         bodies: bodies.shuffled(), foods: foods.shuffled(), water: water.shuffled())
            s.updated = .distantPast
            let record = try XCTUnwrap(s.prs?.first { $0.weight == 5000 })
            XCTAssertEqual(record.date.timeIntervalSince(first), 0, accuracy: 1, "The record moved to another day")
            XCTAssertEqual(s.lifts?.filter { $0.exercise == twin[0].name }.count, 1, "A friend would see the exercise twice")
            XCTAssertEqual(s.prs?.filter { $0.exercise == twin[0].name }.map(\.weight), [6000 + Double(twin.count - 1)])
            seen.insert(try FriendsAPI.encoder.encode(s))
        }
        XCTAssertEqual(seen.count, 1, "The same data makes \(seen.count) different updates")
    }

    private func friendRow(_ snapshot: FriendSnapshot) throws -> FriendRow {
        let json = FakeFriends.row("Sam", 1, snapshot: snapshot)
        return try FriendsAPI.decoder.decode(FriendRow.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testCheersAreKeptAndShownOnce() async {
        let store = await joined()
        await FriendsSync.checkInbox(people: [person])
        await FriendsSync.checkInbox(people: [person])
        XCTAssertEqual(FriendsSync.recentCheers(person.id).map(\.message), ["Keep it up!"])
        await store.refresh()
        XCTAssertEqual(store.cheers.count, 1)
        await store.leave()
        XCTAssertTrue(store.cheers.isEmpty)
        XCTAssertTrue(FriendsSync.recentCheers(person.id).isEmpty)
    }

    func testWhatACheerIsAbout() {
        for (day, words) in [("Push + Core", "Push + Core workout"), ("Arms, Shoulders + Core", "Arms, Shoulders + Core workout"), ("Full Body A", "Full Body A workout"),
                             ("Leg day", "Leg day"), ("Morning Workout", "Morning Workout"), ("Workout", "workout"), ("", "workout")] {
            XCTAssertEqual(Feed.workout(day), words)
        }
    }

    // MARK: Odd data

    func testTimes() {
        let f = ISO8601DateFormatter()
        for i in 0..<2000 {
            let at = Date(timeIntervalSince1970: Double(i) * 1_500_137)
            XCTAssertEqual(Date(iso8601: f.string(from: at)), at)
        }
        XCTAssertEqual(Date(iso8601: "2026-11-02T22:05:00.5+00:00")?.timeIntervalSince1970 ?? 0, 1_793_657_100.5, accuracy: 0.0001)
        XCTAssertEqual(Date(iso8601: "2026-11-02T22:05:00-05:30"), Date(iso8601: "2026-11-03T03:35:00Z"))
        for bad in ["", "2026", "2026-11-02", "2026-02-29T00:00:00Z", "2026-13-01T00:00:00Z", "2026-11-02T24:00:00Z", "2026-11-02T22:05:00", "2026-11-02T22:05:00.Z",
                    "2026-11-02T22:05:00Z ", "2026-11-02T22:05:00+5:00", "2026-11-02T22:05:00+05", "٢٠٢٦-11-02T22:05:00Z", "0000-01-01T00:00:00Z"] {
            XCTAssertNil(Date(iso8601: bad), bad)
        }
    }

    /// Friends whose data is damaged, a thousand ways: whatever can be read must show up without stopping the app.
    func testDamagedFriends() async throws {
        let store = await joined()
        let mine = FriendSnapshot.build(person: person, sessions: [], sets: [], weights: [], bodies: [], foods: [], water: [])
        var read = 0, lists: [[FriendRow]] = []
        for seed in 1...1000 {
            var dice = SeededDice(seed: UInt64(seed))
            let chance = [0.002, 0.01, 0.05, 0.2][seed % 4]
            let data = try JSONSerialization.data(withJSONObject: damage(FakeFriends.samples, &dice, chance), options: .fragmentsAllowed)
            guard let rows = (try? FriendsAPI.decoder.decode(LossyArray<FriendRow>.self, from: data))?.elements, !rows.isEmpty else { continue }
            read += 1
            for days in [7, 14] { _ = Feed.events(rows, days: days) }
            var recap = [Recap.row(id: "me", name: "You", isMe: true, s: mine, sharesWorkouts: true, sharesFood: true)]
            for f in rows {
                recap.append(Recap.row(id: f.id.uuidString, name: f.name, isMe: false, s: f.snapshot, sharesWorkouts: f.share_workouts, sharesFood: f.share_food))
                _ = FriendToday(f.snapshot)
                _ = f.snapshot?.liveNow
                _ = f.snapshot?.prs?.map(\.text)
            }
            _ = Recap.awards(recap)
            if seed % 125 == 0 { lists.append(rows) }
        }
        print("PROBE damaged friends: \(read) of 1000 lists could still be read")
        XCTAssertGreaterThan(read, 800)
        damagedLists = lists
        damagedStore = store
    }

    private var damagedLists: [[FriendRow]] = []
    private var damagedStore: FriendsStore?

    // MARK: On screen

    /// Runs async work from a test that isn't: the screens only load while the main thread is free, which it isn't during an
    /// async test.
    private func wait(_ work: @escaping @MainActor () async throws -> Void) {
        let done = expectation(description: "done")
        Task {
            do { try await work() } catch { XCTFail("\(error)") }
            done.fulfill()
        }
        wait(for: [done], timeout: 60)
    }

    func testFriendsScreens() throws {
        var loaded: FriendsStore?
        wait { loaded = await self.joined() }
        let store = try XCTUnwrap(loaded)
        show("Friends: Home", HomeView(tab: .constant(.home)))
        show("Friends: in Profile", NavigationStack { Form { FriendsSection(person: person) } })
        for f in store.friends.filter(\.accepted) { show("Friend: \(f.name)", NavigationStack { FriendDetailView(friend: f, store: store) }) }
        show("Friends: activity", NavigationStack { FeedView(store: store) })
        show("Friends: recap", NavigationStack { RecapView(person: person, store: store) })
        show("Friends: what they see", NavigationStack { FriendPrivacyView(store: store) })
        show("Friends: joining", JoinFriendsSheet(defaultName: "Alex") { _, _, _, _ in }, asSheet: true)
        XCTAssertNil(store.error)
        // Each screen asks once or twice, not over and over.
        XCTAssertLessThan(server.calls.filter { $0.name == "gl_friends" }.count, 15)
    }

    func testDamagedFriendsOnScreen() throws {
        wait { try await self.testDamagedFriends() }
        let store = try XCTUnwrap(damagedStore)
        for (i, rows) in damagedLists.enumerated() {
            store.friends = rows
            show("Damaged friends \(i): leaderboard", ScrollView { VStack { ForEach(rows) { FriendRowView(friend: $0) } } }, seconds: 0.7)
            for f in rows.prefix(2) { show("Damaged friends \(i): \(f.name.prefix(12))", NavigationStack { FriendDetailView(friend: f, store: store) }, seconds: 0.7) }
        }
    }

    /// Ten friends who've trained for years: opening the app reads all of them.
    func testManyFriendsWithLongHistories() throws {
        let big = try XCTUnwrap(longHistory())
        server.friends = (0..<10).map { i in
            var row = big
            row["id"] = "00000000-0000-4000-8000-0000000000\(10 + i)"
            row["name"] = "Friend \(i)"
            return row
        }
        let data = try JSONSerialization.data(withJSONObject: server.friends)
        let start = Date()
        let rows = try FriendsAPI.decoder.decode(LossyArray<FriendRow>.self, from: data).elements
        let took = Date().timeIntervalSince(start)
        print("STEP Ten friends, \(data.count / 1024) KB: read in \(String(format: "%.3f", took)) s")
        XCTAssertEqual(rows.count, 10)
        XCTAssertLessThan(took, 1.5)
        wait { _ = await self.joined() }
        show("Ten friends: Home", HomeView(tab: .constant(.home)), seconds: 2)
        show("Ten friends: activity", NavigationStack { FeedView(store: FriendsStore(personID: person.id)) }, seconds: 2)
    }

    private func longHistory() throws -> [String: Any]? {
        func points(_ n: Int, _ every: Int) -> [FriendSnapshot.Point] {
            (0..<n).map { .init(date: .now.addingTimeInterval(Double(-($0 * every)) * 86_400), value: 150 + Double($0 % 40)) }.reversed()
        }
        var s = FriendSnapshot(updated: .now, goalWeight: 170, streak: .init(weeks: 52, weekDone: 5, weekPlanned: 5))
        s.workouts = (0..<78).map { .init(date: .now.addingTimeInterval(Double($0 - 78) * 86_400), day: "Push + Core", done: 6, total: 6, minutes: 61, avgHR: 121) }
        s.prs = (0..<40).map { .init(exercise: "Exercise \($0)", weight: 100, reps: 8, date: .now.addingTimeInterval(Double(-$0) * 86_400), assisted: false, timed: false) }
        s.lifts = (0..<25).map { .init(exercise: "Exercise \($0)", points: points(52, 3)) }
        s.body = points(180, 1)
        s.food = (0..<30).map { .init(date: .now.addingTimeInterval(Double($0 - 29) * 86_400), kcal: 2500, protein: 160) }
        s.water = (0..<30).map { .init(date: .now.addingTimeInterval(Double($0 - 29) * 86_400), oz: 100) }
        s.targets = .init(kcal: 2500, protein: 160, losing: false)
        s.waterGoal = 90
        return FakeFriends.row("Friend", 1, snapshot: s)
    }

    func testTheScreensOnANewIPhone() throws {
        wait { _ = await self.joined() }
        Keychain.inMemory = [:]
        show("New iPhone: Home", HomeView(tab: .constant(.home)))
        show("New iPhone: Friends in Profile", NavigationStack { Form { FriendsSection(person: person) } })
    }
}
