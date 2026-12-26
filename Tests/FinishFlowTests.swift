import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// The Workout Complete screen (with the weigh-in and progress steps) must open without stalling the app.
@MainActor
final class FinishFlowTests: XCTestCase {

    private func container() throws -> ModelContainer {
        try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                           FoodEntry.self, WaterEntry.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// Shows `content` in a sheet in its own window and lets it run for a few seconds.
    private func present<V: View>(_ content: V, container: ModelContainer, seconds: TimeInterval = 4) -> TimeInterval {
        let host = UIHostingController(rootView: SheetHost(content: AnyView(content)).modelContainer(container))
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        let start = Date()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        let took = Date().timeIntervalSince(start)
        // Take the screen down completely so it can't react to later tests' changes.
        window.isHidden = true
        host.dismiss(animated: false)
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return took
    }

    func testWorkoutCompleteOpensWithoutStalling() throws {
        let c = try container()
        let p = Person(name: "Test", goalWeight: 160)
        c.mainContext.insert(p)
        c.mainContext.insert(BodyWeight(personID: p.id, weight: 171, date: .now.addingTimeInterval(-6 * 86_400)))
        c.mainContext.insert(BodyWeight(personID: p.id, weight: 170, date: .now.addingTimeInterval(-3 * 86_400)))
        let summary = WorkoutSummary(title: "Push + Core", date: .now.addingTimeInterval(-3000), duration: 3000,
                                     volume: 12_400, exercises: 5, sets: 16,
                                     records: [WorkoutRecord(name: "Bench press", detail: "185 lb × 5")],
                                     personID: p.id, previousVolume: 11_000)
        let took = present(WorkoutCompleteSheet(summary: summary), container: c, seconds: 6)
        XCTAssertLessThan(took, 12, "The Workout Complete screen stalled the main thread")
    }

    /// A brand-new user: no weigh-ins, no earlier workouts, no records.
    func testWorkoutCompleteForFirstEverWorkout() throws {
        let c = try container()
        let p = Person(name: "Me", goalWeight: 160)
        c.mainContext.insert(p)
        let summary = WorkoutSummary(title: "Push + Core", date: .now.addingTimeInterval(-600), duration: 600,
                                     volume: 1080, exercises: 5, sets: 1, records: [], personID: p.id, previousVolume: nil)
        let took = present(WorkoutCompleteSheet(summary: summary), container: c, seconds: 6)
        XCTAssertLessThan(took, 12, "Workout Complete stalled for a first-ever workout")
    }

    /// Share Summary: a workout that was only ticked off, or push-ups, isn't "0 lb volume · 0 sets".
    func testTheSharedTextLeavesOutZeros() {
        let ticked = WorkoutSummary(title: "Legs", date: .now, duration: 1800, volume: 0, exercises: 3, sets: 0, records: [])
        XCTAssertEqual(ticked.shareText.components(separatedBy: "\n")[1], "30:00 · 3 exercises")
        let pushUps = WorkoutSummary(title: "Push", date: .now, duration: 65 * 60, volume: 0, exercises: 1, sets: 1, records: [])
        XCTAssertEqual(pushUps.shareText.components(separatedBy: "\n")[1], "1:05:00 · 1 exercise · 1 set")
        let lifted = WorkoutSummary(title: "Push", date: .now, duration: 600, volume: 900, exercises: 2, sets: 4,
                                    records: [WorkoutRecord(name: "Bench press", detail: "185 lb × 5")])
        XCTAssertTrue(lifted.shareText.contains("10:00 · 900 lb volume · 2 exercises · 4 sets\nNew records: Bench press 185 lb × 5\n"),
                      lifted.shareText)
    }

    func testAllDoneScreenOpensWithoutStalling() throws {
        let c = try container()
        let took = present(AllDoneSheet(title: "Push", started: .now.addingTimeInterval(-2400), sets: 15, exercises: 5,
                                        tint: .blue, onComplete: {}), container: c)
        XCTAssertLessThan(took, 10)
    }

    func testBodyWeightSheetOpensWithoutStalling() throws {
        let c = try container()
        let p = Person(name: "Test", goalWeight: 160)
        c.mainContext.insert(p)
        let took = present(BodyWeightLogSheet(person: p), container: c)
        XCTAssertLessThan(took, 10)
    }
}

/// Presents its content as a sheet as soon as it appears, the way the app does.
private struct SheetHost: View {
    let content: AnyView
    @State private var shown = false

    var body: some View {
        Color.clear
            .sheet(isPresented: $shown) { content }
            .onAppear { shown = true }
    }
}
