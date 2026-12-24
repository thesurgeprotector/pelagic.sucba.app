import ActivityKit
import PelagicKit

/// Puts the dive timer on the Lock Screen and in the Dynamic Island.
/// Without Live Activities (off in Settings) the timer still runs in the app.
@MainActor
final class DiveTimerActivity: DiveTimerDisplay {
    func show(_ timer: DiveTimer) async {
        var running = Activity<DiveTimerAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        if timer.phase != .idle {
            let content = ActivityContent(state: timer.phase, staleDate: nil)
            if running.isEmpty {
                guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
                _ = try? Activity.request(attributes: DiveTimerAttributes(), content: content)
            } else {
                await running.removeFirst().update(content)
            }
        }
        for activity in running { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
