import SwiftUI
import WidgetKit

/// Every widget there is. In a file of its own, so the widgets' tests can use the rest.
@main
struct GymLogWidgetBundle: WidgetBundle {
    var body: some Widget {
        GymLogWidget()
        WaterWidget()
        WorkoutWidget()
        WorkoutLiveActivity()
    }
}
