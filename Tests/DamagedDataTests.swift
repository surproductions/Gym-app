import SwiftData
import SwiftUI
import XCTest
@testable import GymLog

/// Data that can't be right: a damaged backup, a number nobody could lift, a reply cut off halfway, a database that won't
/// open. None of it may stop the app, and whatever is fine in it must still be there.
@MainActor
final class DamagedDataTests: ScreenTestCase {
    private var savedDefaults: [String: Any] = [:]
    private var savedDays: [WorkoutDay] = []
    private var savedExtras: [Exercise] = []
    private var savedPast = ProgramStore.Past()
    private var savedMoves: Set<String> = []
    private var stores: [ModelContainer] = []
    private var savedZone: TimeZone?

    private var domain: String { Bundle.main.bundleIdentifier ?? "" }

    override func setUp() async throws {
        savedDefaults = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        savedDays = ProgramStore.shared.days
        savedExtras = ProgramStore.shared.extras
        savedPast = ProgramStore.shared.past
        savedMoves = Set(AIMoves.shared.specs.keys)
        try await super.setUp()
    }

    override func tearDown() async throws {
        try await super.tearDown()
        if let savedZone { NSTimeZone.default = savedZone }
        ProgramStore.shared.days = savedDays
        ProgramStore.shared.extras = savedExtras
        ProgramStore.shared.setPast(savedPast)
        for k in AIMoves.shared.specs.keys where !savedMoves.contains(k) { AIMoves.shared.remove(k) }
        UserDefaults.standard.setPersistentDomain(savedDefaults, forName: domain)
        stores = []
    }

    private func emptyStore() throws -> ModelContext {
        let c = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                   FoodEntry.self, WaterEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        stores.append(c)
        return c.mainContext
    }

    private func count<T: PersistentModel>(_ type: T.Type, _ ctx: ModelContext) throws -> Int {
        try ctx.fetchCount(FetchDescriptor<T>())
    }

    /// The file as it comes back from being saved and opened.
    private func reread(_ file: BackupFile) throws -> BackupFile { try Backup.read(Backup.encoder.encode(file)) }

    // MARK: Numbers

    func testNumbersPeopleType() {
        let point: [(String, Double?)] = [
            ("12.5", 12.5), ("12,5", 12.5), (" 135 ", 135), ("1,250", 1250), ("1,250.5", 1250.5), ("0,125", 0.125),
            ("١٢٫٥", 12.5), ("۱۲۵", 125), ("५०", 50), ("1'250", 1250), ("5.", 5), (".5", 0.5), ("-5", -5),
            // Not numbers, or longer than anyone means.
            ("", nil), (".", nil), ("nan", nil), ("inf", nil), ("1e9", nil), ("0x10", nil), ("1.2.3", nil),
            ("99999999999999999999", nil), ("100000", nil), ("99999", 99_999),
        ]
        for (text, value) in point { XCTAssertEqual(Typed.number(text, decimal: "."), value, text) }
        for (text, value) in [("12,5", 12.5), ("1,250", 1.25), ("61.2", 61.2), ("1,2,3", nil)] as [(String, Double?)] {
            XCTAssertEqual(Typed.number(text, decimal: ","), value, "\(text) where the decimal mark is a comma")
        }
        XCTAssertEqual(Typed.whole("12"), 12)
        XCTAssertEqual(Typed.whole("99999999999999999999"), 999)
        XCTAssertEqual(Typed.whole("١٢"), 12)
        XCTAssertNil(Typed.whole("reps"))
        for v in [1e20, 1e300, .infinity, -1e300, -.infinity, .nan] as [Double] { XCTAssertLessThan(abs(Int(v)), 2_000_000_000_000_000) }
        XCTAssertEqual([3.9, -3.9, 0.2, 1_795_723_603.7].map { Int($0) }, [3, -3, 0, 1_795_723_603])
    }

    /// Versions before this one took any number that was typed, so these can be in someone's app.
    func testImpossibleNumbersInTheAppDontStopIt() throws {
        UserDefaults.standard.set(true, forKey: Onboarding.doneKey)
        let ctx = container.mainContext, day = Program.days[0]
        for huge in [1e20, 1e300] {
            person.goalWeight = huge
            person.calorieTarget = huge
            person.proteinTarget = huge
            person.waterGoal = huge
            person.height = huge
            person.birthYear = 999_999
            ctx.insert(BodyWeight(personID: person.id, weight: huge))
            ctx.insert(FoodEntry(personID: person.id, name: "Typo", calories: huge, protein: huge, carbs: huge, fat: huge))
            ctx.insert(WaterEntry(personID: person.id, ounces: huge))
            for ex in day.exercises {
                ctx.insert(WeightEntry(personID: person.id, exerciseID: ex.id, weight: huge))
                ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: 1, weight: huge, reps: 999))
            }
            for tab in [AppTab.home, .workout, .progress, .food, .calendar] {
                openAllTabs(top: tab)
                spin("\(tab) with \(huge)", 1.5)
                closeAll()
            }
            show("App with \(huge)", ContentView(), seconds: 2.5)
            show("Day with \(huge)", DayDetailSheet(date: .now, person: person), asSheet: true)
            show("Body weight with \(huge)", BodyWeightLogSheet(person: person), asSheet: true)
            show("Food settings with \(huge)", FoodSettingsSheet(person: person, suggestedWaterOz: huge, suggestedCalories: huge,
                                                                 suggestedProtein: huge), asSheet: true)
            show("Profile with \(huge)", SettingsView(inSheet: true), asSheet: true)
            show("Lift with \(huge)", NavigationStack { LiftDetailView(exercise: day.exercises[0], color: .blue, points: []) })
        }
        XCTAssertNoThrow(try Backup.csv(context: ctx))
    }

    // MARK: Backups

    private let someone = BackupFile.PersonRec(id: UUID(), name: "Me", goalWeight: 160, createdAt: Date(timeIntervalSince1970: 1_793_000_000))
    private let at = Date(timeIntervalSince1970: 1_793_606_400)

    private func workout(_ day: String = "d1", after seconds: Double = 0) -> BackupFile.SessionRec {
        .init(id: UUID(), personID: someone.id, dayID: day, startedAt: at.addingTimeInterval(seconds),
              endedAt: at.addingTimeInterval(seconds + 3000), completedIDs: ["bench"], totalCount: 5)
    }

    private func set(_ weight: Double, reps: Int = 8) -> BackupFile.SetRec {
        .init(id: UUID(), personID: someone.id, exerciseID: "bench", date: at, setIndex: 1, weight: weight, reps: reps)
    }

    private func meal(_ kcal: Double) -> BackupFile.FoodRec {
        .init(id: UUID(), personID: someone.id, date: at, name: "Rice", calories: kcal, protein: 5, carbs: 50, fat: 1, itemsJSON: "[]")
    }

    func testAnEntryThatIsInTheFileTwiceIsRestoredOnce() throws {
        let s = workout(), one = set(135), m = meal(300)
        let water = BackupFile.WaterRec(id: UUID(), personID: someone.id, date: at, ounces: 16)
        let weight = BackupFile.WeightRec(personID: someone.id, exerciseID: "bench", weight: 135, date: at)
        let body = BackupFile.BodyRec(personID: someone.id, weight: 170, date: at)
        var file = BackupFile(people: [someone, someone], sessions: [s, s], weights: [weight, weight], bodyWeights: [body, body], settings: nil)
        file.sets = [one, one]
        file.foods = [m, m]
        file.water = [water, water]
        let ctx = try emptyStore()
        try Backup.restore(reread(file), into: ctx)
        XCTAssertEqual(try count(Person.self, ctx), 1)
        XCTAssertEqual(try count(Session.self, ctx), 1)
        XCTAssertEqual(try count(SetEntry.self, ctx), 1)
        XCTAssertEqual(try count(FoodEntry.self, ctx), 1)
        XCTAssertEqual(try count(WaterEntry.self, ctx), 1)
        XCTAssertEqual(try count(WeightEntry.self, ctx), 1)
        XCTAssertEqual(try count(BodyWeight.self, ctx), 1)
        XCTAssertTrue(try Backup.csv(context: ctx).contains("Me"))
    }

    func testTwoWorkoutsOfTheSameKindOnOneDayAreBothRestored() throws {
        let file = try reread(BackupFile(people: [someone], sessions: [workout(), workout(after: 6 * 3600)], weights: [], bodyWeights: [], settings: nil))
        let ctx = try emptyStore()
        try Backup.restore(file, into: ctx)
        XCTAssertEqual(try count(Session.self, ctx), 2)
        // Again, and from a spreadsheet of the same (its workouts have no ids): nothing twice.
        try Backup.restore(file, into: ctx)
        let sheet = try Backup.csv(context: ctx)
        XCTAssertTrue(sheet.contains("2026-11-0"), "The usual years, also on a phone with another calendar:\n\(sheet)")
        try Backup.restore(Backup.readCSV(sheet, context: ctx), into: ctx)
        XCTAssertEqual(try count(Session.self, ctx), 2)
        // One of them was already back, from an earlier backup.
        let half = try emptyStore()
        try Backup.restore(BackupFile(people: [someone], sessions: [file.sessions[0]], weights: [], bodyWeights: [], settings: nil), into: half)
        try Backup.restore(file, into: half)
        XCTAssertEqual(try count(Session.self, half), 2)
    }

    /// Weighed in on Sunday evening and Monday morning in New York, restored on a phone in London, where both are Monday.
    func testWeighInsKeepApartInAnotherTimeZone() throws {
        savedZone = NSTimeZone.default
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        let iso = ISO8601DateFormatter()
        let evening = try XCTUnwrap(iso.date(from: "2026-11-02T01:00:00Z")), morning = try XCTUnwrap(iso.date(from: "2026-11-02T12:00:00Z"))
        let file = BackupFile(people: [someone], sessions: [],
                              weights: [.init(personID: someone.id, exerciseID: "bench", weight: 130, date: evening),
                                        .init(personID: someone.id, exerciseID: "bench", weight: 135, date: morning)],
                              bodyWeights: [.init(personID: someone.id, weight: 171, date: evening),
                                            .init(personID: someone.id, weight: 170, date: morning)], settings: nil)
        let ctx = try emptyStore()
        for _ in 1...2 { try Backup.restore(reread(file), into: ctx) }
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<BodyWeight>()).map(\.weight).sorted(), [170, 171])
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeightEntry>()).map(\.weight).sorted(), [130, 135])
    }

    func testMealsLoggedBeforeRestoringStayWithTheirPerson() throws {
        let ctx = try emptyStore()
        let me = Person(name: "Me")
        ctx.insert(me)
        ctx.insert(FoodEntry(personID: me.id, name: "Eggs", calories: 200, protein: 18, carbs: 1, fat: 14))
        try Backup.restore(reread(BackupFile(people: [someone], sessions: [workout()], weights: [], bodyWeights: [], settings: nil)), into: ctx)
        let people = Set(try ctx.fetch(FetchDescriptor<Person>()).map(\.id))
        XCTAssertTrue(people.contains(me.id), "Their meals would be nobody's")
        XCTAssertTrue(people.contains(someone.id))
    }

    func testImpossibleEntriesAreLeftOutAndCounted() throws {
        var file = BackupFile(people: [someone], sessions: [workout(), workout()], weights: [], bodyWeights: [], settings: nil)
        file.people[0].goalWeight = 1e30
        file.sessions[1].startedAt = Date(timeIntervalSince1970: -9e9)
        file.sets = [set(135), set(1e30), set(-20), set(100, reps: -3), set(100, reps: 1_000_000_000)]
        file.foods = [meal(300), meal(1e200)]
        file.water = [.init(id: UUID(), personID: someone.id, date: at, ounces: 1e18)]
        file.bodyWeights = [.init(personID: someone.id, weight: 0, date: at)]
        file.program = [WorkoutDay(id: "d1", short: "Push", title: "Push",
                                   exercises: [Exercise(id: "bench", name: "Bench", sets: -4, reps: "8", weighted: true, rest: -5, step: .greatestFiniteMagnitude),
                                               Exercise(id: "bench", name: "Bench", sets: 3, reps: "8", weighted: true, rest: 90, step: 5)])]
        file.settings = .init(trainingDays: "2,9,x,4", remindersOn: false, reminderMinutes: 99_999, activePersonID: "")
        let back = try reread(file)
        XCTAssertNil(back.people[0].goalWeight)
        XCTAssertEqual(back.sessions.count, 1)
        XCTAssertEqual(back.sets?.map(\.weight), [135])
        XCTAssertEqual(back.foods?.count, 1)
        XCTAssertEqual(back.water?.count, 0)
        XCTAssertEqual(back.bodyWeights.count, 0)
        XCTAssertEqual(back.skipped, 8)
        let bench = try XCTUnwrap(back.program?.first?.exercises)
        XCTAssertEqual(bench.count, 1, "The same exercise twice in a day")
        XCTAssertEqual(bench[0].sets, 1)
        XCTAssertEqual(bench[0].rest, 15)
        XCTAssertEqual(bench[0].step, 5)
        XCTAssertEqual(back.settings?.trainingDays, "2,4")
        XCTAssertEqual(back.settings?.reminderMinutes, 1439)
    }

    func testOddSpreadsheets() throws {
        let ctx = try emptyStore()
        let day = Program.days[0], ex = day.exercises[0]
        let text = """
        WEIGHTS
        Date,Person,Exercise,Weight (lb),Kind
        11/2/26,Sam,\(ex.name),135,weight
        2026-11-03,Sam,\(ex.name),99999999999999999999,weight
        2569-11-04,Sam,\(ex.name),140,weight
        WORKOUTS
        Date,Person,Workout,Exercises done,Total exercises,Status,Minutes
        2026-11-02,Sam,"\(day.title)",-3,5,Partial,-10
        2026-11-03,Sam,"\(day.title)",1e30,5,All done,nan
        BODY WEIGHT
        Date,Person,Weight (lb)
        2026-11-02,Sam,"1,170"
        """
        let file = try Backup.readCSV(text, context: ctx)
        XCTAssertEqual(file.weights.map(\.weight), [135])
        XCTAssertEqual(file.weights.first.map { Calendar(identifier: .gregorian).component(.year, from: $0.date) }, 2026)
        XCTAssertEqual(file.sessions.count, 2)
        XCTAssertEqual(file.sessions.first?.completedIDs, [])
        XCTAssertEqual(file.bodyWeights.first?.weight, 1170)
        XCTAssertNoThrow(try Backup.restore(file, into: ctx))
    }

    /// A real backup with things changed at random, a few hundred times. Whatever still reads must restore, export, read
    /// back in full, and be shareable with friends. A seed that fails, fails again.
    func testBackupsDamagedAtRandom() throws {
        var whole = try XCTUnwrap(JSONSerialization.jsonObject(with: Backup.data(context: container.mainContext)) as? [String: Any])
        // A few of everything: the damage counts, not the amount.
        for (key, value) in whole { if let list = value as? [Any] { whole[key] = Array(list.prefix(key == "program" ? 5 : 8)) } }
        whole["exerciseNotes"] = ["a|bench": "Elbows in"]
        whole["past"] = ["days": whole["program"] ?? [], "exercises": [Any]()]
        var read = 0
        for seed in 1...300 {
            var dice = Dice(seed: UInt64(seed))
            let chance = [0.002, 0.01, 0.05, 0.2][seed % 4]
            guard let damaged = damage(whole, &dice, chance) as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: damaged), let file = try? Backup.read(data) else { continue }
            read += 1
            let ctx = try emptyStore()
            do {
                try Backup.restore(file, into: ctx)
                let again = try Backup.read(Backup.data(context: ctx))
                XCTAssertEqual(again.skipped, 0, "seed \(seed): something impossible got into the app")
                _ = try Backup.readCSV(Backup.csv(context: ctx), context: ctx)
            } catch BackupError.notGymLog {
                // Nothing left in it to export.
            } catch { XCTFail("seed \(seed): \(error)") }
            let people = try ctx.fetch(FetchDescriptor<Person>())
            for p in people {
                let snap = FriendSnapshot.build(person: p, sessions: try ctx.fetch(FetchDescriptor<Session>()),
                                                sets: try ctx.fetch(FetchDescriptor<SetEntry>()), weights: try ctx.fetch(FetchDescriptor<WeightEntry>()),
                                                bodies: try ctx.fetch(FetchDescriptor<BodyWeight>()), foods: try ctx.fetch(FetchDescriptor<FoodEntry>()),
                                                water: try ctx.fetch(FetchDescriptor<WaterEntry>()))
                XCTAssertNoThrow(try FriendsAPI.encoder.encode(snap), "seed \(seed)")
            }
            // And on screen, for some of them.
            if seed % 50 == 0, let first = people.first {
                UserDefaults.standard.set(first.id.uuidString, forKey: "activePersonID")
                for tab in [AppTab.home, .workout, .progress, .food, .calendar] {
                    openAllTabs(top: tab, store: ctx.container)
                    spin("damaged backup \(seed): \(tab)", 1)
                    closeAll()
                }
            }
        }
        print("PROBE damaged backups: \(read) of 300 could still be read")
        XCTAssertGreaterThan(read, 200)
    }

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func damage(_ v: Any, _ dice: inout Dice, _ chance: Double) -> Any {
        if Double.random(in: 0..<1, using: &dice) < chance {
            let junk: [Any] = [NSNull(), "", "abc", -1, 0, 7, 1e300, -1e300, Int.max, Int.min, true, [Any](), [String: Any](),
                               "2026-13-45T99:00:00Z", "0001-01-01T00:00:00Z", "9999-12-31T23:59:59Z", "2026-11-02T22:05:00Z",
                               UUID().uuidString, "💪🏽\u{0}\u{202E}", String(repeating: "x", count: 5000)]
            return junk.randomElement(using: &dice) ?? 0
        }
        if let d = v as? [String: Any] {
            var out: [String: Any] = [:]
            // In order, so a seed always does the same.
            for k in d.keys.sorted() where Double.random(in: 0..<1, using: &dice) >= chance / 4 { out[k] = damage(d[k] ?? 0, &dice, chance) }
            return out
        }
        if let a = v as? [Any] {
            var out = a.map { damage($0, &dice, chance) }
            if Double.random(in: 0..<1, using: &dice) < chance * 4, let twice = out.randomElement(using: &dice) { out.append(twice) }
            return out
        }
        return v
    }

    // MARK: Claude's replies

    func testRepliesThatArentWhatWasAskedFor() throws {
        for text in ["", "Sorry, I can't help with that.", "}", "{", "} and {", "{}", "{\"items\": 3}", "{\"items\": []}",
                     "{\"meal_name\": \"Rice\", \"items\": [{\"name\": \"Rice\", \"grams\": 20", "{\"items\": [{\"grams\": 20}]}"] {
            XCTAssertThrowsError(try NutritionService.parse(text), text)
        }
        let odd = try NutritionService.parse("""
        Here you go! {"items": [{"name": "Rice", "grams": "200 g", "calories": "about 1,260 kcal", "protein_g": -5, "carbs_g": 1e300, "fat_g": null},
        {"name": "Air", "grams": 0, "calories": "none"}], "notes": 5} Enjoy.
        """)
        XCTAssertEqual(odd.name, "Meal")
        XCTAssertEqual(odd.items[0].grams, 200)
        XCTAssertEqual(odd.items[0].kcalPerGram * 200, 1260, accuracy: 0.001)
        XCTAssertEqual(odd.items[0].proteinPerGram, 0)
        XCTAssertEqual(odd.items[0].carbsPerGram * 200, 10_000, accuracy: 0.001)
        XCTAssertEqual(odd.items[1].kcalPerGram, 0)
    }

    // MARK: Friends

    func testOneUnreadableFriendDoesntHideTheOthers() throws {
        let good = """
        {"id":"\(UUID())","name":"Sam","status":"accepted","incoming":false,"share_workouts":true,"share_body":true,"share_food":true,
         "snapshot_at":"2026-11-02T22:05:00.123456+00:00","snapshot":{"updated":"2026-11-02T22:05:00Z","goalWeight":150}}
        """
        // From a newer version of the app, say, with a field that means something else there.
        let changed = good.replacingOccurrences(of: "\"goalWeight\":150", with: "\"goalWeight\":{\"lb\":150}").replacingOccurrences(of: "Sam", with: "Kim")
        let broken = "{\"id\":\"nobody\",\"name\":7}"
        let rows = try FriendsAPI.decoder.decode(LossyArray<FriendRow>.self, from: Data("[\(broken),\(changed),\(good)]".utf8)).elements
        XCTAssertEqual(rows.map(\.name), ["Kim", "Sam"])
        XCTAssertNil(rows.first?.snapshot)
        XCTAssertEqual(rows.last?.snapshot?.goalWeight, 150)
        let cheers = "[{\"id\":1,\"from\":\"Sam\",\"emoji\":\"💪\",\"at\":\"2026-11-02T22:05:00Z\"},{\"id\":\"x\"}]"
        XCTAssertEqual(try FriendsAPI.decoder.decode(LossyArray<Cheer>.self, from: Data(cheers.utf8)).elements.map(\.from), ["Sam"])
    }

    // MARK: The database

    func testADatabaseThatWontOpen() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("db-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("default.store")
        let garbage = Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try garbage.write(to: file)

        let db = AppDatabase(file: file)
        XCTAssertNotNil(db.problem, "This isn't a database")
        XCTAssertEqual(try count(Person.self, db.container.mainContext), 0, "Something to run on, with nobody in it")
        db.retry()
        XCTAssertNotNil(db.problem, "Still damaged")
        XCTAssertEqual(try Data(contentsOf: file), garbage, "Trying again leaves it as it is")
        show("Database problem", DatabaseProblemView(problem: db.problem ?? ""))

        db.startFresh()
        XCTAssertNil(db.problem)
        db.container.mainContext.insert(Person(name: "Me"))
        try db.container.mainContext.save()
        XCTAssertEqual(try count(Person.self, AppDatabase(file: file).container.mainContext), 1, "Saved in the new one")
        let aside = try XCTUnwrap(fm.contentsOfDirectory(atPath: folder.path).first { $0.hasPrefix("Unopened data") })
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(aside).appendingPathComponent("default.store")), garbage,
                       "The old one is kept")
    }

    func testStartingFreshPutsTheDataBackWhenItDoesntHelp() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("db-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("default.store")
        let garbage = Data(repeating: 7, count: 5000)
        try garbage.write(to: file)
        let db = AppDatabase(file: file)
        XCTAssertNotNil(db.problem)
        // Nothing can be written there, as on a full phone.
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? fm.removeItem(at: folder)
        }
        db.startFresh()
        XCTAssertNotNil(db.problem)
        XCTAssertEqual(try Data(contentsOf: file), garbage)
    }

    /// Where the app's data is must never change by accident: it would open empty.
    func testTheDatabaseIsWhereItAlwaysWas() throws {
        let url = try XCTUnwrap(ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                               FoodEntry.self, WaterEntry.self).configurations.first?.url)
        XCTAssertEqual(ModelConfiguration().url, url)
        XCTAssertEqual(url.lastPathComponent, "default.store")
        XCTAssertNil(AppDatabase.shared.problem)
        XCTAssertEqual(AppDatabase.shared.container.configurations.first?.url, url)
    }
}
