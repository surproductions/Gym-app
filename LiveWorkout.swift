import ActivityKit
import Foundation
import WidgetKit

/// Keeps the Lock Screen / Dynamic Island timer and the Workout widget in step with the workout in progress.
enum LiveWorkout {
    static let widgetKind = "GymLogWorkoutWidget"
    private static var last: LiveWorkoutInfo?
    /// What's being done about the Lock Screen: one thing after the other, so an older set never ends up on top.
    private static var working: Task<Void, Never>?

    /// Off the main thread: every question to iOS about its Lock Screen waits for an answer, and the app stood still for
    /// that after each set.
    private static func next(_ work: @escaping @Sendable () async -> Void) {
        let before = working
        working = Task.detached(priority: .userInitiated) {
            await before?.value
            await work()
        }
    }

    static func update(_ info: LiveWorkoutInfo) {
        if DebugSwitch.on("dbgNoLive") { return }
        guard info != last else { return }
        last = info

        var snap = WidgetSnapshot.load() ?? .placeholder
        snap.live = info
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)

        let content = ActivityContent(state: WorkoutActivityAttributes.ContentState(info: info), staleDate: info.restEnd)
        next {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            if let activity = Activity<WorkoutActivityAttributes>.activities.first {
                await activity.update(content)
            } else {
                _ = try? Activity.request(attributes: WorkoutActivityAttributes(dayTitle: info.dayTitle),
                                          content: content, pushType: nil)
            }
        }
    }

    static func end() {
        if DebugSwitch.on("dbgNoLive") { return }
        last = nil
        if var snap = WidgetSnapshot.load(), snap.live != nil {
            snap.live = nil
            snap.save()
            WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        }
        next {
            for activity in Activity<WorkoutActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
