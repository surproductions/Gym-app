import Foundation
import Observation

/// The day the screens are drawn for. iOS keeps the app in memory overnight, and nothing redraws just because it's a new
/// day, so in the morning the tabs would still show yesterday's workout, meals and water. A view that reads `day` in its
/// body redraws when the day turns over.
@Observable
final class DayClock {
    static let shared = DayClock()

    private(set) var day: Date
    /// Goes up each time the app is opened again after being in the background.
    private(set) var opens = 0
    @ObservationIgnored private var away = false

    init(now: Date = .now) { day = Calendar.current.startOfDay(for: now) }

    func refresh(now: Date = .now) {
        let today = Calendar.current.startOfDay(for: now)
        if today != day { day = today }
    }

    func leftApp() { away = true }

    func openedApp(now: Date = .now) {
        refresh(now: now)
        guard away else { return }   // only something in front for a moment, like Control Center
        away = false
        opens += 1
    }
}
