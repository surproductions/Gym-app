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
        let container = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                           FoodEntry.self, WaterEntry.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let me = Person(name: "Me", goalWeight: 160)
        ctx.insert(me)
        UserDefaults.standard.set(me.id.uuidString, forKey: "activePersonID")

        Onboarding.save(name: "  Sam ", weightLb: 182, goalLb: 175, heightIn: 70, planID: PlanLibrary.fullBody3.id, context: ctx)

        let people = try ctx.fetch(FetchDescriptor<Person>())
        XCTAssertEqual(people.count, 1, "Setup fills in the person the app made, not a second one")
        XCTAssertEqual(people[0].name, "Sam")
        XCTAssertEqual(people[0].goalWeight, 175)
        XCTAssertEqual(people[0].height, 70)
        let bodies = try ctx.fetch(FetchDescriptor<BodyWeight>())
        XCTAssertEqual(bodies.map(\.weight), [182])
        XCTAssertEqual(PlanLibrary.currentID, PlanLibrary.fullBody3.id)
        XCTAssertEqual(Program.days.count, 3)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "selectedDayID"), PlanLibrary.fullBody3.days[0].id)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: Onboarding.doneKey))
    }

    func testBlankNameKeepsTheDefault() throws {
        let container = try ModelContainer(for: Person.self, BodyWeight.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        Onboarding.save(name: "   ", weightLb: nil, goalLb: nil, heightIn: nil, planID: nil, context: ctx)
        let people = try ctx.fetch(FetchDescriptor<Person>())
        XCTAssertEqual(people.map(\.name), ["Me"], "With no one yet, setup makes a person called Me")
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
