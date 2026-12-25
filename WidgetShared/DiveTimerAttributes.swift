import ActivityKit
import PelagicKit

/// The dive timer's Live Activity. In both the app, which starts it, and
/// the widget extension, which draws it.
struct DiveTimerAttributes: ActivityAttributes {
    typealias ContentState = DiveTimer.Phase
}
