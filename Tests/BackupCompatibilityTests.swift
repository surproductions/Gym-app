import SwiftData
import XCTest
@testable import GymLog

/// Backups written by every earlier version of Gym Log must still import into this one, and backups this
/// version writes must still be readable by older versions. The fixtures below are written exactly the way
/// each version encoded them (sorted keys, ISO 8601 dates, optional fields left out when empty).
final class BackupCompatibilityTests: XCTestCase {

    static let personID = "8C4B9E2A-1F3D-4C5B-9A7E-2D6F8B1C3E40"
    static let friendID = "9D5CAF3B-2E4D-4D6C-8B8F-3E7A9C2D4F51"

    // MARK: Fixtures

    /// Version 1 (Nov 3, 2026): people, workouts, exercise weights, body weight and settings.
    static let v1 = """
    {
      "app" : "GymLog",
      "bodyWeights" : [
        { "date" : "2026-11-02T13:00:00Z", "personID" : "\(personID)", "weight" : 150.5 }
      ],
      "exportedAt" : "2026-11-03T18:20:00Z",
      "people" : [
        { "createdAt" : "2026-11-01T15:00:00Z", "goalWeight" : 160, "id" : "\(personID)", "name" : "Me" },
        { "createdAt" : "2026-11-01T15:05:00Z", "id" : "\(friendID)", "name" : "Sam" }
      ],
      "sessions" : [
        {
          "completedIDs" : [ "bench", "ohp", "incdb" ], "dayID" : "d1", "endedAt" : "2026-11-02T23:10:00Z",
          "id" : "6E2A1B3C-4D5E-4F60-8172-93A4B5C6D7E8", "personID" : "\(personID)",
          "startedAt" : "2026-11-02T22:05:00Z", "totalCount" : 5
        }
      ],
      "settings" : { "activePersonID" : "\(personID)", "reminderMinutes" : 1020, "remindersOn" : false, "trainingDays" : "2,3,5,6" },
      "version" : 1,
      "weights" : [
        { "date" : "2026-11-02T22:30:00Z", "exerciseID" : "bench", "personID" : "\(personID)", "weight" : 135 }
      ]
    }
    """

    /// Version 2 (Nov 5): adds sets, meals, the program, extra exercises, food targets and swaps.
    static let v2 = """
    {
      "app" : "GymLog",
      "bodyWeights" : [ ],
      "exportedAt" : "2026-11-05T20:00:00Z",
      "extras" : [
        { "id" : "x-1a2b3c4d", "name" : "Machine chest press", "reps" : "8–12", "rest" : 90, "sets" : 3, "step" : 5, "weighted" : true }
      ],
      "foods" : [
        {
          "calories" : 650, "carbs" : 70, "date" : "2026-11-05T19:00:00Z", "fat" : 18,
          "id" : "2B3C4D5E-6F70-4182-93A4-B5C6D7E8F901", "itemsJSON" : "[]", "name" : "Chicken and rice",
          "personID" : "\(personID)", "protein" : 45
        }
      ],
      "people" : [
        { "calorieTarget" : 2600, "createdAt" : "2026-11-01T15:00:00Z", "goalWeight" : 160, "id" : "\(personID)", "name" : "Me", "proteinTarget" : 130 }
      ],
      "program" : [
        {
          "exercises" : [
            { "id" : "bench", "name" : "Bench press (or DB press)", "reps" : "6–8", "rest" : 150, "sets" : 4, "step" : 5, "weighted" : true },
            { "id" : "plank", "name" : "Plank", "reps" : "30–60 s", "rest" : 60, "sets" : 3, "step" : 5, "weighted" : false }
          ],
          "id" : "d1", "short" : "Push", "title" : "Push + Core"
        }
      ],
      "sessions" : [
        {
          "completedIDs" : [ "bench" ], "dayID" : "d1", "endedAt" : "2026-11-05T18:00:00Z",
          "id" : "7F3B2C4D-5E6F-4071-8293-A4B5C6D7E8F0", "personID" : "\(personID)",
          "startedAt" : "2026-11-05T17:00:00Z", "swaps" : { "bench" : "x-1a2b3c4d" }, "totalCount" : 2
        }
      ],
      "sets" : [
        {
          "date" : "2026-11-05T17:10:00Z", "exerciseID" : "x-1a2b3c4d", "id" : "1A2B3C4D-5E6F-4071-8293-A4B5C6D7E8F9",
          "personID" : "\(personID)", "reps" : 10, "setIndex" : 1, "weight" : 120
        }
      ],
      "settings" : { "activePersonID" : "\(personID)", "reminderMinutes" : 1020, "remindersOn" : true, "trainingDays" : "2,3,4,5,6" },
      "version" : 2,
      "weights" : [ ]
    }
    """

    /// Versions 1.5 to 1.7 (Nov 26 to Dec 2): adds water, a water goal, and assisted/muscles on exercises.
    static let v17 = """
    {
      "app" : "GymLog",
      "bodyWeights" : [ { "date" : "2026-12-01T13:00:00Z", "personID" : "\(personID)", "weight" : 152 } ],
      "exportedAt" : "2026-12-02T21:00:00Z",
      "extras" : [
        { "assisted" : true, "id" : "x-5e6f7081", "muscles" : [ "Back", "Biceps" ], "name" : "Assisted pull-up", "reps" : "6–8", "rest" : 120, "sets" : 3, "step" : 5, "weighted" : true }
      ],
      "foods" : [ ],
      "people" : [
        { "createdAt" : "2026-11-01T15:00:00Z", "goalWeight" : 160, "id" : "\(personID)", "name" : "Me", "waterGoal" : 96 }
      ],
      "program" : [
        {
          "exercises" : [
            { "id" : "pullup", "muscles" : [ "Back", "Biceps" ], "name" : "Pull-ups (or lat pulldown)", "reps" : "6–8", "rest" : 150, "sets" : 4, "step" : 5, "weighted" : true }
          ],
          "id" : "d2", "short" : "Pull", "title" : "Pull + Core"
        }
      ],
      "sessions" : [ ],
      "sets" : [ ],
      "settings" : { "activePersonID" : "\(personID)", "reminderMinutes" : 1050, "remindersOn" : true, "trainingDays" : "2,3,4,5,6" },
      "version" : 2,
      "water" : [
        { "date" : "2026-12-02T15:00:00Z", "id" : "3C4D5E6F-7081-4293-A4B5-C6D7E8F90123", "ounces" : 16.9, "personID" : "\(personID)" },
        { "date" : "2026-12-02T18:00:00Z", "id" : "4D5E6F70-8192-43A4-B5C6-D7E8F9012345", "ounces" : 8, "personID" : "\(personID)" }
      ],
      "weights" : [ ]
    }
    """

    // MARK: Snapshot what restoring touches, and put it back afterwards

    private var savedDays: [WorkoutDay] = []
    private var savedExtras: [Exercise] = []
    private var savedDefaults: [String: Any] = [:]
    private let defaultsKeys = ["trainingDays", "reminderMinutes", "remindersOn", "activePersonID"]
    private var addedAnimations: [String] = []

    override func setUp() {
        super.setUp()
        savedDays = ProgramStore.shared.days
        savedExtras = ProgramStore.shared.extras
        for k in defaultsKeys { savedDefaults[k] = UserDefaults.standard.object(forKey: k) }
    }

    override func tearDown() {
        ProgramStore.shared.days = savedDays
        ProgramStore.shared.extras = savedExtras
        for k in defaultsKeys {
            if let v = savedDefaults[k] { UserDefaults.standard.set(v, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) }
        }
        addedAnimations.forEach { AIMoves.shared.remove($0) }
        super.tearDown()
    }

    private func read(_ json: String) throws -> BackupFile {
        try Backup.read(Data(json.utf8))
    }

    private func emptyStore() throws -> ModelContext {
        let container = try ModelContainer(
            for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self, FoodEntry.self, WaterEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    // MARK: Reading old files

    func testReadsVersion1Backup() throws {
        let file = try read(Self.v1)
        XCTAssertEqual(file.version, 1)
        XCTAssertEqual(file.people.count, 2)
        XCTAssertNil(file.people[1].goalWeight)
        XCTAssertEqual(file.sessions.count, 1)
        XCTAssertNil(file.sessions[0].swaps)
        XCTAssertEqual(file.weights.count, 1)
        XCTAssertEqual(file.bodyWeights.count, 1)
        XCTAssertEqual(file.settings?.trainingDays, "2,3,5,6")
        XCTAssertNil(file.sets)
        XCTAssertNil(file.program)
        XCTAssertNil(file.water)
        XCTAssertNil(file.aiAnimations)
        XCTAssertEqual(file.skipped, 0)
    }

    func testReadsVersion2Backup() throws {
        let file = try read(Self.v2)
        XCTAssertEqual(file.people.first?.calorieTarget, 2600)
        XCTAssertEqual(file.sessions.first?.swaps?["bench"], "x-1a2b3c4d")
        XCTAssertEqual(file.sets?.count, 1)
        XCTAssertEqual(file.foods?.count, 1)
        XCTAssertEqual(file.program?.first?.exercises.count, 2)
        XCTAssertNil(file.program?.first?.exercises.first?.assisted)
        XCTAssertTrue(file.program?.first?.exercises.last?.isTimed ?? false)
        XCTAssertEqual(file.extras?.first?.name, "Machine chest press")
        XCTAssertEqual(file.skipped, 0)
    }

    func testReadsVersion17Backup() throws {
        let file = try read(Self.v17)
        XCTAssertEqual(file.people.first?.waterGoal, 96)
        XCTAssertEqual(file.water?.count, 2)
        XCTAssertEqual(file.extras?.first?.assisted, true)
        XCTAssertEqual(file.program?.first?.exercises.first?.muscleGroups, [.back, .biceps])
        XCTAssertEqual(file.skipped, 0)
    }

    // MARK: Damaged or unusual files

    func testSkipsDamagedEntriesAndKeepsTheRest() throws {
        let json = """
        {
          "app" : "GymLog",
          "bodyWeights" : [ ],
          "exportedAt" : "2026-11-03T18:20:00Z",
          "foods" : [
            { "calories" : "lots", "carbs" : 1, "date" : "2026-11-05T19:00:00Z", "fat" : 1, "id" : "2B3C4D5E-6F70-4182-93A4-B5C6D7E8F901", "itemsJSON" : "[]", "name" : "Bad", "personID" : "\(Self.personID)", "protein" : 1 },
            { "calories" : 300, "carbs" : 30, "date" : "2026-11-05T12:00:00Z", "fat" : 9, "id" : "5E6F7081-92A3-44B5-C6D7-E8F901234567", "itemsJSON" : "[]", "name" : "Oats", "personID" : "\(Self.personID)", "protein" : 12 }
          ],
          "people" : [ { "createdAt" : "2026-11-01T15:00:00Z", "id" : "\(Self.personID)", "name" : "Me" } ],
          "program" : [ { "exercises" : [ { "id" : "bench", "name" : "Bench", "reps" : "8" } ], "id" : "d1", "short" : "Push", "title" : "Push" } ],
          "sessions" : [
            { "completedIDs" : [ ], "dayID" : "d1", "personID" : "\(Self.personID)", "startedAt" : "2026-11-02T22:05:00Z", "totalCount" : 5 },
            { "completedIDs" : [ ], "dayID" : "d1", "id" : "6E2A1B3C-4D5E-4F60-8172-93A4B5C6D7E8", "personID" : "\(Self.personID)", "startedAt" : "not a date", "totalCount" : 5 },
            null,
            { "completedIDs" : [ "bench" ], "dayID" : "d1", "endedAt" : "2026-11-03T23:00:00Z", "id" : "7F3B2C4D-5E6F-4071-8293-A4B5C6D7E8F0", "personID" : "\(Self.personID)", "startedAt" : "2026-11-03T22:00:00Z", "totalCount" : 5 }
          ],
          "settings" : { "trainingDays" : 23 },
          "version" : 2,
          "weights" : [ ]
        }
        """
        let file = try read(json)
        XCTAssertEqual(file.sessions.count, 1, "the one good workout is kept")
        XCTAssertEqual(file.foods?.count, 1, "the good meal is kept")
        XCTAssertEqual(file.skipped, 4, "three bad workouts and one bad meal are skipped")
        XCTAssertNil(file.program, "a damaged program is left out instead of half-restored")
        XCTAssertNil(file.settings, "damaged settings are ignored")
        XCTAssertEqual(file.people.count, 1)
    }

    func testReadsOtherDateFormats() throws {
        let json = """
        {
          "app" : "GymLog",
          "bodyWeights" : [ { "date" : 1793606400, "personID" : "\(Self.personID)", "weight" : 150 } ],
          "exportedAt" : "2026-11-03T18:20:00.123Z",
          "people" : [ { "createdAt" : "2026-11-01T15:00:00+02:00", "id" : "\(Self.personID)", "name" : "Me" } ],
          "sessions" : [ ],
          "version" : 1,
          "weights" : [ { "date" : "2026-11-02", "exerciseID" : "bench", "personID" : "\(Self.personID)", "weight" : 135 } ]
        }
        """
        let file = try read(json)
        XCTAssertEqual(file.people.count, 1)
        XCTAssertEqual(file.people[0].createdAt, ISO8601DateFormatter().date(from: "2026-11-01T13:00:00Z"))
        XCTAssertEqual(file.bodyWeights.first?.date, Date(timeIntervalSince1970: 1_793_606_400))
        XCTAssertEqual(file.weights.count, 1)
        XCTAssertEqual(file.skipped, 0)
    }

    func testMissingHeaderStillReads() throws {
        // No "app", "version" or "exportedAt", but clearly Gym Log records.
        let json = """
        { "people" : [ { "createdAt" : "2026-11-01T15:00:00Z", "id" : "\(Self.personID)", "name" : "Me" } ], "sessions" : [ ] }
        """
        let file = try read(json)
        XCTAssertEqual(file.version, 1)
        XCTAssertEqual(file.people.count, 1)
    }

    func testRejectsFilesThatArentGymLogBackups() {
        for json in ["{ \"foo\" : 1 }", "[1, 2, 3]", "\"hello\"", "not json",
                     "{ \"app\" : \"SomethingElse\", \"people\" : [ { \"createdAt\" : \"2026-11-01T15:00:00Z\", \"id\" : \"\(Self.personID)\", \"name\" : \"Me\" } ] }"] {
            XCTAssertThrowsError(try read(json), json)
        }
    }

    // MARK: Restoring old files

    func testRestoresVersion1IntoEmptyApp() throws {
        let context = try emptyStore()
        _ = try Backup.restore(try read(Self.v1), into: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Person>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Session>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WeightEntry>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<BodyWeight>()), 1)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "trainingDays"), "2,3,5,6")
    }

    func testRestoresVersion2And17WithoutDuplicates() throws {
        let context = try emptyStore()
        _ = try Backup.restore(try read(Self.v2), into: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SetEntry>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FoodEntry>()), 1)
        XCTAssertEqual(ProgramStore.shared.days.first?.id, "d1")
        XCTAssertTrue(ProgramStore.shared.extras.contains { $0.id == "x-1a2b3c4d" })

        _ = try Backup.restore(try read(Self.v17), into: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WaterEntry>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Person>()), 1, "same person isn't added twice")

        // Restoring the same file again adds nothing.
        _ = try Backup.restore(try read(Self.v17), into: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WaterEntry>()), 2)
    }

    // MARK: Today's files, both ways

    func testCurrentBackupRoundTripsWithAIAnimations() throws {
        let name = "Backup test lunge \(UUID().uuidString.prefix(6))"
        addedAnimations.append(name)
        let spec = MoveSpec(frames: [
            .init(hip: [60, 54], lean: 0, arm: .init(angles: [2, 6]), leg: .init(reach: [62, 92], bend: [10, 0])),
            .init(hip: [60, 70], lean: 6, arm: .init(angles: [2, 6]), leg: .init(reach: [72, 92], bend: [14, -2])),
        ], muscles: ["Quads", "Glutes"])
        var file = try read(Self.v17)
        file.version = 3
        file.aiAnimations = [AIMoves.key(name): spec]
        let data = try Backup.encoder.encode(file)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"skipped\""), "bookkeeping isn't saved in the file")

        let back = try Backup.read(data)
        XCTAssertEqual(back.version, 3)
        XCTAssertEqual(back.aiAnimations?.count, 1)
        XCTAssertEqual(back.water?.count, 2)

        let context = try emptyStore()
        let message = try Backup.restore(back, into: context)
        XCTAssertTrue(AIMoves.shared.has(name))
        XCTAssertEqual(AIMoves.shared.muscles(named: name), [.quads, .glutes])
        XCTAssertTrue(message.contains("AI animations"))
    }

    /// The backup format as version 1 read it: a file this version writes must still open there.
    private struct Version1Reader: Decodable {
        struct PersonRec: Decodable { var id: UUID; var name: String; var goalWeight: Double?; var createdAt: Date }
        struct SessionRec: Decodable {
            var id: UUID; var personID: UUID; var dayID: String
            var startedAt: Date; var endedAt: Date?; var completedIDs: [String]; var totalCount: Int
        }
        struct WeightRec: Decodable { var personID: UUID; var exerciseID: String; var weight: Double; var date: Date }
        struct BodyRec: Decodable { var personID: UUID; var weight: Double; var date: Date }
        struct SettingsRec: Decodable {
            var trainingDays: String; var remindersOn: Bool; var reminderMinutes: Int; var activePersonID: String
        }
        var app: String
        var version: Int
        var exportedAt: Date
        var people: [PersonRec]
        var sessions: [SessionRec]
        var weights: [WeightRec]
        var bodyWeights: [BodyRec]
        var settings: SettingsRec?
    }

    /// Version 4: the friends key travels with the backup, so a new phone reconnects to your friends.
    func testFriendsKeyRestoresOnANewPhone() throws {
        let person = UUID(uuidString: Self.personID)!
        let account = "friends-secret-\(person.uuidString)"
        // Unsigned test builds can't use the Keychain; the file part is still checked below.
        Keychain.set("probe", for: "keychain-probe")
        let keychainWorks = Keychain.get("keychain-probe") == "probe"
        Keychain.set(nil, for: "keychain-probe")
        let before = Keychain.get(account)
        Keychain.set(nil, for: account)
        defer { Keychain.set(before, for: account) }

        var file = try read(Self.v1)
        file.version = 4
        file.friends = [.init(personID: person, secret: "test-secret-123", me: nil)]
        let reread = try Backup.read(try Backup.encoder.encode(file))
        XCTAssertEqual(reread.friends?.first?.secret, "test-secret-123")
        guard keychainWorks else { throw XCTSkip("Keychain isn't available in this test build") }

        _ = try Backup.restore(reread, into: try emptyStore())
        XCTAssertEqual(Keychain.get(account), "test-secret-123")

        // A key already in use on this phone is never replaced.
        file.friends = [.init(personID: person, secret: "someone-else", me: nil)]
        _ = try Backup.restore(file, into: try emptyStore())
        XCTAssertEqual(Keychain.get(account), "test-secret-123")
    }

    func testNewBackupsStillOpenInOlderVersions() throws {
        var file = try read(Self.v1)
        file.version = 3
        file.aiAnimations = ["squat": MoveSpec(view: "front", front: [.init(abduct: 8), .init(abduct: 86)])]
        let data = try Backup.encoder.encode(file)
        let old = JSONDecoder()
        old.dateDecodingStrategy = .iso8601
        let decoded = try old.decode(Version1Reader.self, from: data)
        XCTAssertEqual(decoded.app, "GymLog")
        XCTAssertEqual(decoded.people.count, 2)
        XCTAssertEqual(decoded.sessions.count, 1)
    }
}
