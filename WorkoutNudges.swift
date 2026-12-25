import Foundation
import SwiftUI
import UserNotifications

/// Reminders while a workout is open:
/// - once every exercise is ticked off but the workout isn't finished, a nudge to finish it;
/// - after 10 minutes with nothing logged or ticked (and again at 30), "Still working out?".
/// They're scheduled ahead as local notifications, so they arrive even with the app closed. Logging anything pushes
/// them back; finishing or discarding the workout clears them. Each has Finish workout and Keep going buttons.
enum WorkoutNudges {
    static let onKey = "workoutNudgesOn"
    /// Set when a nudge is tapped: "open" (the notification itself) or "finish" (its Finish workout button).
    static let requestKey = "workoutNudgeRequest"
    static let category = "WORKOUT_NUDGE"
    static let finishAction = "WORKOUT_FINISH"
    static let keepAction = "WORKOUT_KEEP"

    static let doneID = "workout-done"
    static let idleIDs = ["workout-idle-1", "workout-idle-2"]
    static var allIDs: [String] { [doneID] + idleIDs }

    /// Minutes after the last logged set or tick.
    static let doneDelay: TimeInterval = 2 * 60
    static let idleDelays: [TimeInterval] = [10 * 60, 30 * 60]

    private static let activityKey = "workoutLastActivity"
    private static let activitySessionKey = "workoutLastActivitySession"
    private static let titleKey = "workoutNudgeTitle"
    /// The open workout and whether everything in it is ticked off, saved at each reschedule so Keep going (which
    /// can run with the app closed) knows what it's snoozing.
    private static let openSessionKey = "workoutNudgeSession"
    private static let allDoneKey = "workoutNudgeAllDone"

    static var isOn: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }

    struct Planned: Equatable {
        let id: String
        let fireAt: Date
        let title: String
        let body: String
    }

    /// What to schedule for an open workout, given when something was last logged. Only reminders still ahead.
    static func plan(dayTitle: String, completed: Int, total: Int, lastActivity: Date, now: Date = .now) -> [Planned] {
        let allDone = total > 0 && completed >= total
        var out: [Planned] = []
        if allDone {
            out.append(Planned(id: doneID, fireAt: lastActivity.addingTimeInterval(doneDelay),
                               title: "All exercises done ✅",
                               body: "\(dayTitle) is complete. Tap Finish workout to save it to your calendar."))
        }
        for (id, delay) in zip(idleIDs, idleDelays) {
            let minutes = Int(delay / 60)
            out.append(Planned(
                id: id, fireAt: lastActivity.addingTimeInterval(delay),
                title: allDone ? "Don't forget to finish \(dayTitle)" : "Still working out?",
                body: allDone
                    ? "Every exercise is done. Finish the workout so it counts on your calendar."
                    : "Nothing logged on \(dayTitle) for \(minutes) minutes. Keep going, or finish if you're done."))
        }
        return out.filter { $0.fireAt.timeIntervalSince(now) > 1 }
    }

    // MARK: Activity

    /// Something was logged or ticked on this workout just now.
    static func noteActivity(_ s: Session, at date: Date = .now) {
        let d = UserDefaults.standard
        d.set(date.timeIntervalSince1970, forKey: activityKey)
        d.set(s.id.uuidString, forKey: activitySessionKey)
    }

    /// The last logged set or tick on this workout (its start, when nothing is recorded yet).
    static func lastActivity(_ s: Session) -> Date {
        let d = UserDefaults.standard
        guard d.string(forKey: activitySessionKey) == s.id.uuidString else { return s.startedAt }
        let t = d.double(forKey: activityKey)
        return t > 0 ? max(s.startedAt, Date(timeIntervalSince1970: t)) : s.startedAt
    }

    // MARK: Scheduling

    /// Replaces the pending reminders for the open workout (or clears them when there isn't one).
    static func update(_ s: Session?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allIDs)
        guard isOn, let s, !s.isFinished else {
            center.removeDeliveredNotifications(withIdentifiers: allIDs)
            return
        }
        let title = remember(s)
        let reminders = plan(dayTitle: title, completed: s.completedIDs.count, total: s.totalCount,
                             lastActivity: lastActivity(s))
        Task {
            guard await Reminders.requestPermission() else { return }
            for r in reminders { add(r) }
        }
    }

    /// Saves what Keep going needs (the workout's name, which workout, whether it's all done) and returns the name.
    @discardableResult
    static func remember(_ s: Session) -> String {
        let title = Program.day(of: s).title
        let d = UserDefaults.standard
        d.set(title, forKey: titleKey)
        d.set(s.id.uuidString, forKey: openSessionKey)
        d.set(s.totalCount > 0 && s.completedIDs.count >= s.totalCount, forKey: allDoneKey)
        return title
    }

    /// Keep going: push the idle reminders back from now.
    static func snooze() {
        let d = UserDefaults.standard
        d.set(Date.now.timeIntervalSince1970, forKey: activityKey)
        // Counted as activity on the open workout, so the next reschedule (the app going to the background, say)
        // keeps the pushed-back times instead of going back to the old ones.
        if let open = d.string(forKey: openSessionKey) { d.set(open, forKey: activitySessionKey) }
        let title = d.string(forKey: titleKey) ?? "your workout"
        let allDone = d.bool(forKey: allDoneKey)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allIDs)
        // Only the idle ones (worded for an all-done workout when it is): Keep going shouldn't bring the
        // all-done reminder straight back.
        for r in plan(dayTitle: title, completed: allDone ? 1 : 0, total: allDone ? 1 : 0, lastActivity: .now)
            where r.id != doneID { add(r) }
    }

    private static func add(_ r: Planned) {
        let content = UNMutableNotificationContent()
        content.title = r.title
        content.body = r.body
        content.sound = .default
        content.categoryIdentifier = category
        let wait = max(1, r.fireAt.timeIntervalSinceNow)
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: r.id, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }

    static func registerCategory() {
        let finish = UNNotificationAction(identifier: finishAction, title: "Finish workout", options: [.foreground])
        let keep = UNNotificationAction(identifier: keepAction, title: "Keep going", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [finish, keep], intentIdentifiers: [], options: [])
        ])
    }

    /// Handles a tap on a workout reminder or one of its buttons. Returns false for other notifications.
    @discardableResult
    static func handle(identifier: String, action: String) -> Bool {
        guard allIDs.contains(identifier) else { return false }
        switch action {
        case finishAction: UserDefaults.standard.set("finish", forKey: requestKey)
        case keepAction: snooze()
        default: UserDefaults.standard.set("open", forKey: requestKey)
        }
        return true
    }
}

/// Keeps the workout reminders in step with the open workout: pushed back whenever a set is logged or an exercise
/// ticked, cleared when it's finished, and switching to the Workout tab when a reminder is tapped.
struct WorkoutNudgeWatcher: ViewModifier {
    let session: Session?
    /// Changes with every set.
    let loggedSets: String
    @Binding var tab: AppTab
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(WorkoutNudges.onKey) private var on = true
    @AppStorage(WorkoutNudges.requestKey) private var request = ""

    private var activity: String {
        guard let s = session else { return "" }
        return "\(s.id)-\(s.completedIDs.count)-\(s.totalCount)-\(s.isFinished)-\(loggedSets)"
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: activity) { old, new in
                if let s = session, !s.isFinished, !old.isEmpty { WorkoutNudges.noteActivity(s) }
                WorkoutNudges.update(session)
            }
            .onChange(of: on) { _, _ in WorkoutNudges.update(session) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { WorkoutNudges.update(session) }
                if phase == .active, !request.isEmpty { tab = .workout }
            }
            .onChange(of: request) { _, r in if !r.isEmpty { tab = .workout } }
            .onAppear {
                WorkoutNudges.update(session)
                if !request.isEmpty { tab = .workout }
            }
    }
}
