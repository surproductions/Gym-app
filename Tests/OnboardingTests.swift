import SwiftData
import XCTest
@testable import GymLog

/// First-time setup: who sees it, and that it saves what was picked.
@MainActor
final class OnboardingTests: XCTestCase {
    private let keys = ["activePersonID", Onboarding.doneKey, Onboarding.inProgressKey, PlanLibrary.currentKey,
                        "trainingDays", "selectedDayID", Units.key]
    private var saved: [String: Any] = [:]
    private var savedDays: [WorkoutDay] = []
    /// Kept for the whole test: a model context doesn't keep its container alive, and using it after the
    /// container is freed crashes.
    private var stores: [ModelContainer] = []

    private func makeStore() throws -> ModelContainer {
        let c = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                   FoodEntry.self, WaterEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        stores.append(c)
        return c
    }

    override func setUp() async throws {
        let d = UserDefaults.standard
        for k in keys { saved[k] = d.object(forKey: k) }
        savedDays = ProgramStore.shared.days
    }

    override func tearDown() async throws {
        let d = UserDefaults.standard
        for k in keys {
            if let v = saved[k] { d.set(v, forKey: k) } else { d.removeObject(forKey: k) }
        }
        ProgramStore.shared.days = savedDays
        stores = []
    }

    func testOnlyNewInstallsSeeSetup() {
        let d = UserDefaults.standard
        d.removeObject(forKey: Onboarding.doneKey)
        d.removeObject(forKey: Onboarding.inProgressKey)
        d.set(UUID().uuidString, forKey: "activePersonID")
        XCTAssertFalse(Onboarding.shouldShow, "Someone updating from an older version skips setup")
        d.set(true, forKey: Onboarding.inProgressKey)
        XCTAssertTrue(Onboarding.shouldShow, "Closing the app halfway through setup brings it back")
        d.removeObject(forKey: Onboarding.inProgressKey)
        d.set("", forKey: "activePersonID")
        XCTAssertTrue(Onboarding.shouldShow, "A new install sees setup")
        Onboarding.markDone()
        XCTAssertFalse(Onboarding.shouldShow, "Never again once it's finished or skipped")
    }

    func testSetupSavesEverything() throws {
        let container = try makeStore()
        let ctx = container.mainContext
        let me = Person(name: "Me", goalWeight: 160)
        ctx.insert(me)
        UserDefaults.standard.set(me.id.uuidString, forKey: "activePersonID")

        Onboarding.save(name: "  Sam ", weightLb: 182, goalLb: 175, heightIn: 70, planID: PlanLibrary.fullBody3.id,
                        birthYear: 1995, sex: .female, context: ctx)

        let people = try ctx.fetch(FetchDescriptor<Person>())
        XCTAssertEqual(people.count, 1, "Setup fills in the person the app made, not a second one")
        XCTAssertEqual(people[0].name, "Sam")
        XCTAssertEqual(people[0].goalWeight, 175)
        XCTAssertEqual(people[0].height, 70)
        XCTAssertEqual(people[0].birthYear, 1995)
        XCTAssertEqual(people[0].sex, "female")
        XCTAssertNil(people[0].calorieTarget, "Calories stay calculated, so they follow your weight")
        let bodies = try ctx.fetch(FetchDescriptor<BodyWeight>())
        XCTAssertEqual(bodies.map(\.weight), [182])
        XCTAssertEqual(PlanLibrary.currentID, PlanLibrary.fullBody3.id)
        XCTAssertEqual(Program.days.count, 3)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "selectedDayID"), PlanLibrary.fullBody3.days[0].id)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: Onboarding.doneKey))
    }

    func testBlankNameKeepsTheDefault() throws {
        let container = try makeStore()
        let ctx = container.mainContext
        Onboarding.save(name: "   ", weightLb: nil, goalLb: nil, heightIn: nil, planID: nil, context: ctx)
        let people = try ctx.fetch(FetchDescriptor<Person>())
        XCTAssertEqual(people.map(\.name), ["Me"], "With no one yet, setup makes a person called Me")
    }

    func testCaloriesProteinAndWater() {
        let m = TargetMath.restingCalories(weightLb: 180, heightIn: 70, age: 30, sex: .male)
        XCTAssertEqual(m, 1782.7, accuracy: 1, "Mifflin-St Jeor for a 180 lb, 5'10\" 30-year-old man")
        let f = TargetMath.restingCalories(weightLb: 140, heightIn: 65, age: 30, sex: .female)
        XCTAssertEqual(f, 1355.9, accuracy: 1)
        func kcal(_ goal: Double?) -> Double {
            TargetMath.calories(weightLb: 180, heightIn: 70, age: 30, sex: .male, trainingDays: 4, goalLb: goal)
        }
        XCTAssertEqual(kcal(180), 2650, "Maintain: what you burn")
        XCTAssertEqual(kcal(170), 2150, "Lose: about 20% under")
        XCTAssertEqual(kcal(195), 2950, "Gain: about 300 over")
        XCTAssertEqual(kcal(nil), 2650)
        let light = TargetMath.calories(weightLb: 110, heightIn: 70, age: 25, sex: .male, trainingDays: 3, goalLb: 100)
        let lightBurn = TargetMath.restingCalories(weightLb: 110, heightIn: 70, age: 25, sex: .male) * TargetMath.activityFactor(trainingDays: 3)
        XCTAssertEqual(light, (lightBurn / 50).rounded() * 50, "No deficit when already under BMI 18.5")
        XCTAssertGreaterThanOrEqual(TargetMath.calories(weightLb: 100, heightIn: 60, age: 80, sex: .female, trainingDays: 2, goalLb: 90), 1200)

        XCTAssertEqual(TargetMath.protein(weightLb: 200, goalLb: 180), 180)
        XCTAssertEqual(TargetMath.protein(weightLb: 150, goalLb: 165), 135)
        XCTAssertEqual(TargetMath.protein(weightLb: 150, goalLb: 150), 120)
        XCTAssertEqual(TargetMath.water(weightLb: 180).rest, 90)
        XCTAssertEqual(TargetMath.water(weightLb: 180).training, 106)
        XCTAssertEqual(TargetMath.bmi(weightLb: 180, heightIn: 70), 25.8, accuracy: 0.1)
    }

    func testRecommendedPlans() {
        func plan(_ d: Int, _ e: TargetMath.Experience) -> String {
            TargetMath.recommendedPlan(days: d, experience: e, direction: .gain).plan.id
        }
        XCTAssertEqual(plan(2, .new), PlanLibrary.minimal2.id)
        XCTAssertEqual(plan(3, .some), PlanLibrary.fullBody3.id)
        XCTAssertEqual(plan(4, .experienced), PlanLibrary.upperLower4.id)
        XCTAssertEqual(plan(5, .new), PlanLibrary.upperLower4.id, "New lifters start with four days")
        XCTAssertEqual(plan(5, .some), PlanLibrary.split5.id)
        XCTAssertEqual(plan(6, .some), PlanLibrary.split5.id)
        XCTAssertEqual(plan(6, .experienced), PlanLibrary.ppl6.id)
    }

    func testFoodTargetsUseSetupAnswers() {
        UserDefaults.standard.set("2,3,5,6", forKey: "trainingDays")
        let p = Person(name: "Sam", goalWeight: 170)
        let before = FoodTargets.suggestedCalories(person: p, bodyWeight: 180, goal: 170)
        XCTAssertEqual(before, FoodTargets.suggestedCalories(bodyWeight: 180, goal: 170), "No setup answers: the old estimate")
        p.height = 70
        p.birthYear = TargetMath.currentYear - 30
        p.sex = "male"
        XCTAssertEqual(FoodTargets.suggestedCalories(person: p, bodyWeight: 180, goal: 170), 2150)
        XCTAssertEqual(FoodTargets.suggestedProtein(person: p, goal: 170, bodyWeight: 180), 170)
    }

    func testBackupPickerTakesFoldersAndFiles() {
        XCTAssertTrue(Backup.pickerTypes.contains(.folder))
        XCTAssertTrue(Backup.pickerTypes.contains(.json), "The backup file must never be greyed out")
        XCTAssertTrue(Backup.isFolder(URL(fileURLWithPath: "/tmp/Gym App/", isDirectory: true)))
        XCTAssertFalse(Backup.isFolder(URL(fileURLWithPath: "/tmp/Gym App/GymLog-Backup.json", isDirectory: false)))
    }

    func testReadsBackupFromAFolder() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GymLogFolderTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        if case .missing(let seen) = await AutoBackup.readBackup(inFolder: dir) {
            XCTAssertTrue(seen.isEmpty)
        } else {
            XCTFail("An empty folder has no backup")
        }
        try Data(#"{"app":"GymLog","version":5}"#.utf8).write(to: dir.appendingPathComponent("GymLog-Backup-2026-01-01.json"))
        try Data(#"{"app":"GymLog","version":5,"people":[]}"#.utf8).write(to: dir.appendingPathComponent("GymLog-Backup.json"))
        guard case .found(let data, let name) = await AutoBackup.readBackup(inFolder: dir) else {
            return XCTFail("The backup in the folder wasn't found")
        }
        XCTAssertEqual(name, "GymLog-Backup.json", "The auto-backup file wins over exported copies")
        XCTAssertNoThrow(try Backup.read(data))
    }

    func testAutoBackupToAFileNeverReplacesAFullerOne() throws {
        let d = UserDefaults.standard
        let keys = ["backupFolderBookmark", "backupFileBookmark", "lastAutoBackup", "lastAutoBackupError", "backupFolderVerified"]
        var before: [String: Any] = [:]
        for k in keys { before[k] = d.object(forKey: k) }
        defer { for k in keys { if let v = before[k] { d.set(v, forKey: k) } else { d.removeObject(forKey: k) } } }

        // A full backup from "the old phone".
        let old = try makeStore()
        _ = Seed.fill(old.mainContext)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("AutoBackupTest-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let fullData = try Backup.data(context: old.mainContext)
        try fullData.write(to: file)

        // A new phone with one weigh-in picks that file for auto-backup.
        let new = try makeStore()
        let p = Person(name: "Me")
        new.mainContext.insert(p)
        new.mainContext.insert(BodyWeight(personID: p.id, weight: 170))
        d.removeObject(forKey: "lastAutoBackup")
        try AutoBackup.setFile(file)
        XCTAssertEqual(AutoBackup.folderName?.hasSuffix(file.lastPathComponent), true)
        AutoBackup.run(context: new.mainContext)
        XCTAssertEqual(try Data(contentsOf: file), fullData, "A fuller backup must not be replaced")
        XCTAssertNotNil(AutoBackup.lastError)

        // After restoring it, the phone is at least as full, so backing up goes ahead (written in place).
        _ = try Backup.restore(try Backup.read(fullData), into: new.mainContext)
        AutoBackup.run(context: new.mainContext)
        XCTAssertNil(AutoBackup.lastError)
        XCTAssertNotNil(AutoBackup.lastBackup)
        let written = try Backup.read(try Data(contentsOf: file))
        XCTAssertGreaterThanOrEqual(written.bodyWeights.count, try Backup.read(fullData).bodyWeights.count)
        AutoBackup.clearFolder()
    }

    func testHeightText() {
        UserDefaults.standard.set(false, forKey: Units.key)
        XCTAssertEqual(Height.format(70), "5′ 10″")
        XCTAssertEqual(Height.format(nil), "Not set")
        UserDefaults.standard.set(true, forKey: Units.key)
        XCTAssertEqual(Height.format(70), "178 cm")
    }

    func testBackupsKeepHeightAndOldOnesStillRead() throws {
        let old = #"{"version":5,"people":[{"id":"8A1B6C59-1F0B-4E55-9F3D-3E0A3D8B1A11","name":"Al","createdAt":"2025-01-01T00:00:00Z"}]}"#
        XCTAssertNil(try Backup.read(Data(old.utf8)).people.first?.height)
        let new = #"{"version":5,"people":[{"id":"8A1B6C59-1F0B-4E55-9F3D-3E0A3D8B1A11","name":"Al","createdAt":"2025-01-01T00:00:00Z","height":71}]}"#
        XCTAssertEqual(try Backup.read(Data(new.utf8)).people.first?.height, 71)
    }
}
