import SwiftUI
import WidgetKit

@main
struct DiveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LastDiveWidget()
        DiveCountWidget()
        DaysSinceWidget()
        GearDueWidget()
        DiveTimerLiveActivity()
    }
}
