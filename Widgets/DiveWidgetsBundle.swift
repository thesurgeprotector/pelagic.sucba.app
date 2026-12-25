import SwiftUI
import WidgetKit

@main
struct DiveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextDiveWidget()
        LastDiveWidget()
        DiveCountWidget()
        DaysSinceWidget()
        GearDueWidget()
        DiveTimerLiveActivity()
    }
}
