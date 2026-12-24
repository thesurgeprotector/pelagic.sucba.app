import ActivityKit
import PelagicKit

/// Puts the dive timer on the Lock Screen and in the Dynamic Island.
/// Without Live Activities (off in Settings) the timer still runs in the app.
@MainActor
final class DiveTimerActivity: DiveTimerDisplay {
    func show(_ timer: DiveTimer) async { await Self.show(timer.phase) }

    /// Off the main actor, because `Activity` can't be passed between actors.
    private nonisolated static func show(_ phase: DiveTimer.Phase) async {
        var isShown = phase == .idle
        let content = ActivityContent(state: phase, staleDate: nil)
        for activity in Activity<DiveTimerAttributes>.activities {
            let isRunning = activity.activityState == .active || activity.activityState == .stale
            if !isShown, isRunning {
                isShown = true
                await activity.update(content)
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        if !isShown, ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: DiveTimerAttributes(), content: content)
        }
    }
}
