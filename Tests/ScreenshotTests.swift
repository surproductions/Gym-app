import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// Takes screenshots of the main screens (with eight weeks of sample data, light and dark) and prints them into the
/// test log as base64 JPEG between GALLERY markers, for reviewing the design without a phone. Only run on request
/// (the "screens" option of the Build IPA workflow).
@MainActor
final class ScreenshotTests: XCTestCase {
    private var container: ModelContainer!
    private var person: Person!
    private var page = 0

    override func setUp() async throws {
        container = try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                       FoodEntry.self, WaterEntry.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        person = Seed.fill(container.mainContext)
        person.name = "Alex"
        UserDefaults.standard.set(person.id.uuidString, forKey: "activePersonID")
        UserDefaults.standard.set(true, forKey: Onboarding.doneKey)
    }

    /// The app's tab bar around one screen, like the real app.
    private struct Tabs: View {
        let selected: AppTab
        var body: some View {
            TabView(selection: .constant(selected)) {
                HomeView(tab: .constant(.home))
                    .tabItem { Label("Home", systemImage: "house.fill") }.tag(AppTab.home)
                WorkoutView()
                    .tabItem { Label("Workout", systemImage: "dumbbell") }.tag(AppTab.workout)
                LiftsView()
                    .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(AppTab.progress)
                FoodView()
                    .tabItem { Label("Food", systemImage: "fork.knife") }.tag(AppTab.food)
                CalendarView()
                    .tabItem { Label("Calendar", systemImage: "calendar") }.tag(AppTab.calendar)
            }
        }
    }

    private func shoot<V: View>(_ name: String, _ view: V, dark: Bool, scroll: CGFloat = 0) {
        let host = UIHostingController(rootView: view.modelContainer(container))
        // A window on the app's own screen, so it's really drawn (one without a scene stays blank).
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        window.frame = UIScreen.main.bounds
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(2.5))
        if scroll > 0, let sv = firstScrollView(in: host.view) {
            sv.setContentOffset(CGPoint(x: 0, y: scroll), animated: false)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil
        guard let data = image.jpegData(compressionQuality: 0.7) else { return XCTFail("No image for \(name)") }
        let b64 = data.base64EncodedString()
        print("GALLERY name p\(page) \(name)\(dark ? " (dark)" : "")")
        for _ in 0..<2 {
            var i = b64.startIndex, n = 0
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("GALLERY p\(page) c\(n) \(b64[i..<j])")
                i = j
                n += 1
            }
        }
        page += 1
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        if let s = view as? UIScrollView, s.contentSize.height > s.bounds.height { return s }
        for v in view.subviews { if let s = firstScrollView(in: v) { return s } }
        return nil
    }

    func testScreens() {
        let ex = Program.days[0].exercises[0]
        for dark in [false, true] {
            shoot("Home", Tabs(selected: .home), dark: dark)
            shoot("Home, scrolled", Tabs(selected: .home), dark: dark, scroll: 700)
            shoot("Workout", Tabs(selected: .workout), dark: dark)
            shoot("Progress", Tabs(selected: .progress), dark: dark)
            shoot("Food", Tabs(selected: .food), dark: dark)
            shoot("Food, scrolled", Tabs(selected: .food), dark: dark, scroll: 700)
            shoot("Calendar", Tabs(selected: .calendar), dark: dark)
            shoot("Exercise", ExerciseFocusView(exercise: ex, tint: .red, current: 135, todaySets: [], bestBefore: 800,
                                                position: 1, total: 5, isDone: false, nextName: "Overhead press",
                                                onSetWeight: { _ in }, onLogSet: { _, _ in }, onDeleteSet: { _ in },
                                                onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {}),
                  dark: dark)
        }
        shoot("Settings", NavigationStack { AppSettingsView() }, dark: false)
        XCTAssertGreaterThan(page, 0)
    }
}
