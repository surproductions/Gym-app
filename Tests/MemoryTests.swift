import Darwin
import SwiftUI
import XCTest
@testable import GymLog

/// Opens and closes the same screens over and over. What a screen used has to be free again when it's closed, or a long
/// evening of logging ends with iOS stopping the app for taking too much memory.
@MainActor
final class MemoryTests: ScreenTestCase {
    /// More in the "tests" check with TEST_RUNNER_TIMES.
    private var times: Int { ProcessInfo.processInfo.environment["TIMES"].flatMap(Int.init) ?? 8 }

    /// In MB: what iOS goes by when it picks an app to stop.
    private func used() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    private struct Weak { weak var object: AnyObject? }

    private func figures(in view: UIView) -> [UIView] {
        (view is FigureCanvas || view is FigureThumbView ? [view] : []) + view.subviews.flatMap { figures(in: $0) }
    }

    private func overAndOver<V: View>(_ name: String, _ view: () -> V) {
        var screens: [Weak] = [], drawn: [Weak] = []
        func once() {
            autoreleasepool {
                let host = open(view())
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                screens.append(Weak(object: host))
                drawn += figures(in: host.view).map { Weak(object: $0) }
                closeAll()
            }
        }
        // What's kept on purpose (thumbnails, iOS's own symbols) comes with the first few.
        for _ in 0..<3 { once() }
        let before = used()
        for _ in 0..<times { once() }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let after = used(), left = screens.filter { $0.object != nil }.count, still = drawn.filter { $0.object != nil }.count
        print(String(format: "PROBE memory %@: %.1f MB, %d times later %.1f MB; %d of %d screens and %d of %d figures still there",
                     name, before, times, after, left, screens.count, still, drawn.count))
        // iOS can hold on to the last one for a while.
        XCTAssertLessThanOrEqual(left, 2, "\(name) stays in memory after it's closed")
        XCTAssertLessThanOrEqual(still, max(2, drawn.count / screens.count * 2), "\(name) leaves figures behind")
        XCTAssertLessThan((after - before) / Double(times), 2, "\(name) takes more memory every time")
    }

    func testAnExerciseInFullScreen() {
        let ex = Program.days[0].exercises[0]
        overAndOver("An exercise in full screen") {
            ExerciseFocusView(exercise: ex, tint: .blue, current: 100, todaySets: [], bestBefore: 800, position: 1, total: 5,
                              isDone: false, nextName: "Overhead press", onSetWeight: { _ in }, onLogSet: { _, _ in },
                              onDeleteSet: { _ in }, onStartRest: {}, onAddRest: {}, onSkipRest: {}, onNext: {}, onClose: {})
        }
    }

    func testTheWorkoutTab() { overAndOver("The Workout tab") { WorkoutView() } }

    func testHome() { overAndOver("Home") { HomeView(tab: .constant(.home)) } }

    func testProgressAndFood() {
        overAndOver("Progress") { LiftsView() }
        overAndOver("Food") { FoodView() }
    }
}
