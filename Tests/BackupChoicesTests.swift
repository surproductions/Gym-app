import SwiftData
import XCTest
@testable import GymLog

/// "Everything comes back": also the saved meals and what was picked in Settings, on a new phone and on one that's in use.
final class BackupChoicesTests: ChangedAppTestCase {

    /// Settings of a phone of its own, untouched so far.
    private func suite(_ name: String) throws -> UserDefaults {
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        d.removePersistentDomain(forName: name)
        return d
    }

    /// Through a file, the way it really goes.
    private func inAFile(_ prefs: [String: BackupPrefs.Value]) throws -> [String: BackupPrefs.Value] {
        var file = BackupFile(people: [], sessions: [], weights: [], bodyWeights: [])
        file.preferences = prefs
        return try XCTUnwrap(try Backup.read(try Backup.encoder.encode(file)).preferences)
    }

    func testEveryChoiceComesBack() throws {
        let old = try suite("backup-old-phone"), new = try suite("backup-new-phone")
        // Everything different from what a new phone starts with.
        for key in BackupPrefs.switches { old.set(key == Units.key || key == WaterSettings.unitKey, forKey: key) }
        for (key, range) in BackupPrefs.numbers { old.set(range.upperBound, forKey: key) }
        old.set(17.5, forKey: PlateMath.barKey + "Kg")
        let texts = [ThemeSettings.key: try XCTUnwrap(Theme.all.last).id, TrainingSettings.splitModeKey: SplitMode.weekdays.rawValue,
                     TrainingSettings.travelGearKey: TravelGear.none.rawValue, GymMusic.appKey: GymMusic.App.apple.rawValue,
                     GymMusic.linkKey: "https://example.com/playlist", NutritionSettings.modelKey: NutritionSettings.models[1].id,
                     SectionPrefs.key: "foodQuickAdd=0,homeWater=1"]
        XCTAssertEqual(Set(texts.keys), BackupPrefs.texts, "A text that isn't checked here")
        texts.forEach { old.set($0.value, forKey: $0.key) }

        let file = try inAFile(BackupPrefs.picked(in: old))
        XCTAssertEqual(file.count, BackupPrefs.switches.count + BackupPrefs.numbers.count + BackupPrefs.texts.count)
        BackupPrefs.restore(file, newPhone: true, in: new)
        XCTAssertEqual(BackupPrefs.picked(in: new), BackupPrefs.picked(in: old))
        XCTAssertEqual(new.object(forKey: WaterSettings.startKey) as? Int, 1439, "A whole number, as the app reads it")
        XCTAssertEqual(new.double(forKey: PlateMath.barKey + "Kg"), 17.5)
        // Being told is on unless it's turned off: after a new phone, friends mustn't suddenly hear about every workout.
        XCTAssertEqual(new.object(forKey: FriendsSync.announceKey) as? Bool, false)
    }

    func testNothingPickedNothingSaved() throws {
        XCTAssertTrue(BackupPrefs.picked(in: try suite("backup-untouched")).isEmpty)
    }

    func testOnlyWhatMakesSenseComesBack() throws {
        let d = try suite("backup-odd")
        let json = """
        {"app":"GymLog","version":99,"people":[],"preferences":{"themeID":"from-the-future","waterStartMinutes":1e99,
         "waterEndMinutes":-5,"waterIntervalMinutes":"90","useKilograms":"yes","autoRest":[1,2],"foodModel":"claude-0",
         "splitMode":null,"somethingNew":true,"claudeKey":"sk-secret","trainingDays":"1","musicApp":"apple"}}
        """
        BackupPrefs.restore(try XCTUnwrap(try Backup.read(Data(json.utf8)).preferences), newPhone: true, in: d)
        XCTAssertEqual(BackupPrefs.picked(in: d), [GymMusic.appKey: .text("apple")])
        XCTAssertNil(d.object(forKey: "claudeKey"))
        XCTAssertNil(d.object(forKey: "somethingNew"))
        XCTAssertNil(d.object(forKey: "trainingDays"), "Only what's listed can be changed by a file")
    }

    func testAPhoneInUseKeepsItsChoices() throws {
        let d = try suite("backup-in-use")
        d.set(false, forKey: Units.key)
        BackupPrefs.restore([Units.key: .on(true), "autoRest": .on(false)], newPhone: false, in: d)
        XCTAssertFalse(d.bool(forKey: Units.key), "Pounds were picked here")
        XCTAssertEqual(d.object(forKey: "autoRest") as? Bool, false, "Nobody had picked this one yet")
    }

    func testAWholeBackupOnANewPhone() throws {
        let old = try emptyStore()
        let me = Seed.fill(old)
        let d = UserDefaults.standard
        d.set(true, forKey: Units.key)
        d.set(false, forKey: "autoRest")
        let oats = SavedMeal(name: "Oats", kcal: 350, protein: 14, carbs: 60, fat: 6, favorite: true, uses: 12, lastUsed: .now)
        let shake = SavedMeal(name: "Shake", kcal: 210, protein: 40, carbs: 6, fat: 3)
        SavedMealStore.save([oats, shake], for: me.id)
        let program = PlanLibrary.ppl6.days
        ProgramStore.shared.days = program
        let data = try Backup.data(context: old)

        // The new phone.
        for key in [Units.key, "autoRest", PlanLibrary.currentKey, PlanLibrary.backupKey] { d.removeObject(forKey: key) }
        SavedMealStore.forget(me.id)
        ProgramStore.shared.days = ProgramStore.defaultDays
        let new = try emptyStore()
        new.insert(Person(name: Person.noName))
        let file = try Backup.read(data)
        XCTAssertTrue(file.summary.contains("2 saved meals"), file.summary)
        let message = try Backup.restore(file, into: new)
        XCTAssertTrue(message.contains("2 saved meals"), message)
        XCTAssertTrue(d.bool(forKey: Units.key))
        XCTAssertEqual(d.object(forKey: "autoRest") as? Bool, false)
        XCTAssertEqual(SavedMealStore.load(me.id).map(\.name), ["Oats", "Shake"])
        XCTAssertEqual(SavedMealStore.load(me.id).first?.uses, 12)
        XCTAssertEqual(ProgramStore.shared.days, program)
        XCTAssertEqual(PlanLibrary.currentID, PlanLibrary.ppl6.id, "It's a plan the app knows, not a custom one")
        XCTAssertFalse(PlanLibrary.hasBackup, "A new phone had no program of its own to go back to")

        // Again, after a change here: nothing twice, and the change stays.
        var meals = SavedMealStore.load(me.id)
        meals[0].kcal = 400
        SavedMealStore.save(meals, for: me.id)
        XCTAssertFalse(try Backup.restore(file, into: new).contains("saved meal"))
        XCTAssertEqual(SavedMealStore.load(me.id).map(\.kcal), [400, 210])
    }

    /// Restoring an old backup to get something back mustn't cost the program that's used now.
    func testTheProgramItReplacesCanComeBack() throws {
        let old = try emptyStore()
        _ = Seed.fill(old, weeks: 2)
        ProgramStore.shared.days = PlanLibrary.fullBody3.days
        UserDefaults.standard.set("2,4,6", forKey: "trainingDays")
        UserDefaults.standard.removeObject(forKey: "remindersOn")
        let file = try Backup.read(try Backup.data(context: old))

        let here = try emptyStore()
        _ = Seed.fill(here, weeks: 1)
        var mine = PlanLibrary.split5.days
        mine[0].title = "My own day"
        ProgramStore.shared.days = mine
        UserDefaults.standard.set("2,3,4,5,6", forKey: "trainingDays")
        let message = try Backup.restore(file, into: here)
        XCTAssertEqual(ProgramStore.shared.days, PlanLibrary.fullBody3.days)
        XCTAssertTrue(message.contains("Switch plan"), message)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "trainingDays"), "2,4,6", "They go with the program")
        PlanLibrary.restoreBackup()
        XCTAssertEqual(ProgramStore.shared.days, mine)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "trainingDays"), "2,3,4,5,6")

        // The same program: nothing to say about it, and gym days and reminders changed since stay.
        let d = UserDefaults.standard
        ProgramStore.shared.days = PlanLibrary.fullBody3.days
        d.set("1,3,5", forKey: "trainingDays")
        d.set(true, forKey: "remindersOn")
        d.set(7 * 60, forKey: "reminderMinutes")
        XCTAssertEqual(file.settings?.remindersOn, false)
        XCTAssertFalse(try Backup.restore(file, into: here).contains("Switch plan"))
        XCTAssertEqual(d.string(forKey: "trainingDays"), "1,3,5")
        XCTAssertTrue(d.bool(forKey: "remindersOn"))
        XCTAssertEqual(d.integer(forKey: "reminderMinutes"), 7 * 60)
    }

    func testDamagedSavedMealsAreLeftOut() throws {
        let id = UUID().uuidString
        let good = "{\"id\":\"\(UUID().uuidString)\",\"name\":\"Oats\",\"kcal\":350,\"protein\":14,\"carbs\":60,\"fat\":6,\"favorite\":false,\"uses\":3}"
        let json = """
        {"app":"GymLog","version":8,"people":[],"savedMeals":{"\(id)":[\(good),{"name":"No numbers"},null,
         \(good.replacingOccurrences(of: "350", with: "1e300"))],"\(UUID().uuidString)":"not a list"}}
        """
        let file = try Backup.read(Data(json.utf8))
        XCTAssertEqual(file.savedMeals?[id]?.map(\.name), ["Oats"])
        XCTAssertEqual(file.skipped, 4)
    }

    /// iOS leaves the copy it makes of an opened file in the app for good.
    func testTheOpenedCopyIsCleared() throws {
        let fm = FileManager.default
        let documents = fm.temporaryDirectory.appendingPathComponent("Documents-\(UUID().uuidString)")
        let inbox = documents.appendingPathComponent("Inbox")
        try fm.createDirectory(at: inbox, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: documents) }
        let opened = inbox.appendingPathComponent("GymLog-Backup.json"), coming = inbox.appendingPathComponent("GymLog-Backup-2.json")
        let old = inbox.appendingPathComponent("GymLog-Backup-0.json"), elsewhere = documents.appendingPathComponent("mine.json")
        for f in [opened, coming, old, elsewhere] { try Data("{}".utf8).write(to: f) }
        try fm.setAttributes([.creationDate: Date.now.addingTimeInterval(-3 * 86_400)], ofItemAtPath: old.path)

        Backup.clearInbox(after: elsewhere, in: documents)
        XCTAssertTrue(fm.fileExists(atPath: elsewhere.path), "Somebody's own file")
        XCTAssertTrue(fm.fileExists(atPath: opened.path))
        Backup.clearInbox(after: opened, in: documents)
        XCTAssertFalse(fm.fileExists(atPath: opened.path))
        XCTAssertFalse(fm.fileExists(atPath: old.path), "Left by an earlier version")
        XCTAssertTrue(fm.fileExists(atPath: coming.path), "Another one that was just opened")
    }

    func testDeletingSomeoneTakesTheirThingsAlong() {
        let sam = UUID(), me = UUID()
        for p in [sam, me] {
            SavedMealStore.save([SavedMeal(name: "Oats", kcal: 350, protein: 14, carbs: 60, fat: 6)], for: p)
            ExerciseNotes.shared.set("Seat on 4", person: p, exercise: "bench")
            LoadKinds.shared.set(.assisted, person: p, exercise: "pullup")
        }
        SavedMealStore.forget(sam)
        ExerciseNotes.shared.forget(sam)
        LoadKinds.shared.forget(sam)
        XCTAssertTrue(SavedMealStore.load(sam).isEmpty)
        XCTAssertNil(ExerciseNotes.shared.note(person: sam, exercise: "bench"))
        XCTAssertNil(LoadKinds.shared.kind(person: sam, exercise: "pullup"))
        XCTAssertEqual(SavedMealStore.load(me).count, 1)
        XCTAssertEqual(ExerciseNotes.shared.note(person: me, exercise: "bench"), "Seat on 4")
        XCTAssertEqual(LoadKinds.shared.kind(person: me, exercise: "pullup"), .assisted)
        SavedMealStore.forget(me)
        ExerciseNotes.shared.forget(me)
        LoadKinds.shared.forget(me)
    }
}
