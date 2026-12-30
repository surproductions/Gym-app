import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// Opens every tab and screen with about eight weeks of realistic data, and runs a whole workout (start, log every
/// set, finish) while all the tabs are on screen. Any screen that stalls the main thread fails, and a real hang is
/// stopped by the test time limit in CI.
@MainActor
final class AllScreensTests: ScreenTestCase {

    // MARK: Tabs

    func testTabsOpen() {
        var tab = AppTab.home
        let binding = Binding(get: { tab }, set: { tab = $0 })
        show("Home", HomeView(tab: binding))
        show("Workout", WorkoutView())
        show("Progress", LiftsView())
        show("Food", FoodView())
        show("Calendar", CalendarView())
        show("Profile", SettingsView(inSheet: true), asSheet: true)
    }

    func testWholeAppOpens() {
        show("App", ContentView(), seconds: 3)
    }

    // MARK: Sheets and pushed screens

    func testWorkoutScreensOpen() {
        let ex = Program.days[0].exercises[0]
        let plank = Program.allExercises.first { $0.isTimed } ?? ex
        show("Workout options", WorkoutOptionsSheet(), asSheet: true)
        let logged = SetEntry(personID: person.id, exerciseID: ex.id, setIndex: 1, weight: 135, reps: 8)
        container.mainContext.insert(logged)
        show("Edit a set", EditSetSheet(set: SetToEdit(logged, in: ex), tint: .blue, onSave: { _ in }, onDelete: {}), asSheet: true)
        show("Today's sets", TodaysSetsSheet(groups: [SetGroup(exercise: ex, sets: [logged], slot: ex)], tint: .blue,
                                             onSave: { _, _ in }, onDelete: { _ in }), asSheet: true)
        show("Coach", CoachView(), asSheet: true)
        show("Calisthenics", NavigationStack { CalisthenicsView() })
        show("Edit program", NavigationStack { ProgramEditorView() })
        show("Form tips", FormTipsSheet(exercise: ex), asSheet: true)
        show("Swap", SwapSheet(slot: ex, current: ex, onPick: { _, _ in }), asSheet: true)
        UserDefaults.standard.set(Date.now.addingTimeInterval(60).timeIntervalSince1970, forKey: "restEnd")
        show("Rest timer", RestTimerSheet(tint: .blue, onAdd: {}, onSkip: {}), asSheet: true)
        UserDefaults.standard.set(0.0, forKey: "restEnd")
        show("Full screen exercise", focus(ex), asSheet: false)
        show("Full screen plank", focus(plank), asSheet: false)
        show("All done", AllDoneSheet(title: "Push", started: .now.addingTimeInterval(-2400), sets: 15, exercises: 5,
                                      tint: .blue, onComplete: {}), asSheet: true)
    }

    func testFinishScreensOpen() {
        let summary = WorkoutSummary(title: "Push + Core", date: .now.addingTimeInterval(-3000), duration: 3000,
                                     volume: 12_400, exercises: 5, sets: 16,
                                     records: [WorkoutRecord(name: "Bench press", detail: "185 lb × 5")],
                                     personID: person.id, previousVolume: 11_000)
        show("Workout complete", WorkoutCompleteSheet(summary: summary), asSheet: true, seconds: 5)
        let noWeight = WorkoutSummary(title: "Legs", date: .now, duration: 1800, volume: 0, exercises: 0, sets: 0,
                                      records: [], personID: nil, previousVolume: nil)
        show("Workout complete (empty)", WorkoutCompleteSheet(summary: noWeight), asSheet: true, seconds: 3)
        show("Body weight", BodyWeightLogSheet(person: person), asSheet: true)
    }

    func testOtherScreensOpen() {
        let ex = Program.days[0].exercises[0]
        show("Plans", PlanPickerSheet(context: PlanContext(goalWeight: 160, bodyWeight: 170, workoutsLast4Weeks: 12,
                                                           avgMinutes: 50, trainingDaysSet: 5, missedLast4Weeks: 3)),
             asSheet: true)
        show("Customize tabs", NavigationStack { TabSectionsView() })
        show("Calorie balance", ScrollView { CalorieBalanceLoader(person: person).padding() })
        show("Lift detail", NavigationStack { LiftDetailView(exercise: ex, color: .blue, points: []) })
        show("Day detail", DayDetailSheet(date: .now.addingTimeInterval(-86_400), person: person), asSheet: true)
        show("Log a meal", MealLogSheet(person: person), asSheet: true)
        let plate = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { c in
            UIColor.orange.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        }
        show("Log a meal with photos", MealLogSheet(person: person, photos: (0..<3).map { _ in MealPhoto(image: plate) }), asSheet: true)
        show("Food settings", FoodSettingsSheet(person: person, suggestedWaterOz: 100, suggestedCalories: 2500,
                                                suggestedProtein: 150), asSheet: true)
        show("Saved meals", NavigationStack { SavedMealsView(person: person) })
        show("Walk or run", LogCardioSheet(bodyWeight: 170), asSheet: true)
        show("Settings", NavigationStack { AppSettingsView() })
        show("Training settings", NavigationStack { TrainingSettingsView() })
        show("Friends page", NavigationStack { FriendsPage(person: person) })
        if let data = try? Backup.data(context: container.mainContext) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("GymLog-Backup.json")
            try? data.write(to: url)
            show("Backup opened from Files", BackupImportSheet(url: url), asSheet: true, seconds: 2.5)
        }
        show("Themes", NavigationStack { ThemePickerView() })
        show("App icons", NavigationStack { AppIconPickerView() })
    }

    func testSetupScreensOpen() {
        for step in OnboardingView.Step.allCases {
            show("Setup \(step)", OnboardingView(start: step, onFinish: {}), seconds: 1.5)
        }
        UserDefaults.standard.removeObject(forKey: Onboarding.inProgressKey)
    }

    // MARK: A whole workout, with every tab on screen

    func testWorkoutFromStartToFinish() {
        openAllTabs()
        spin("all tabs open", 2)

        let ctx = container.mainContext
        let day = Program.days[0]
        let session = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count)
        ctx.insert(session)
        spin("workout started")

        for ex in day.exercises {
            for i in 1...ex.sets {
                ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: i, weight: 100, reps: 8))
            }
            session.completedIDs = session.completedIDs + [ex.id]
            spin("logged \(ex.name)", 0.5)
        }
        spin("all exercises done")

        session.endedAt = .now
        spin("workout finished", 2)

        BodyWeightLog.save(168.4, person: person, entries: [], context: ctx)
        spin("weighed in", 1)
    }

    /// Runs the real Finish workout (or Complete workout) code with every tab on screen, like tapping the button.
    private func finishForReal(_ how: String) {
        let day = Program.days[0]
        UserDefaults.standard.set(day.id, forKey: "selectedDayID")
        let ctx = container.mainContext
        let session = Session(personID: person.id, dayID: day.id, totalCount: day.exercises.count,
                              startedAt: .now.addingTimeInterval(-50 * 60))
        ctx.insert(session)
        for ex in day.exercises {
            for i in 1...ex.sets {
                ctx.insert(SetEntry(personID: person.id, exerciseID: ex.id, setIndex: i, weight: 135, reps: 8))
            }
        }
        session.completedIDs = day.exercises.map(\.id)

        let host = openAllTabs(top: .workout)
        spin("\(how): workout on screen", 3)

        NotificationCenter.default.post(name: .testFinishWorkout, object: how)
        spin("\(how): tapped", 2)
        spin("\(how): Workout Complete showing", 5)
        XCTAssertNotNil(session.endedAt, "\(how) didn't end the workout")
        XCTAssertNotNil(host.presentedViewController, "\(how) didn't show the Workout Complete screen")
    }

    func testFinishWorkoutButton() { finishForReal("finish") }

    func testCompleteWorkoutButton() { finishForReal("complete") }

    private func focus(_ ex: Exercise) -> some View {
        ExerciseFocusView(exercise: ex, tint: .blue, current: 100, todaySets: [], bestBefore: 800, position: 1, total: 5,
                          isDone: false, nextName: "Overhead press", onSetWeight: { _ in }, onLogSet: { _, _ in },
                          onDeleteSet: { _ in }, onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {})
    }
}
