import AppIntents
import PelagicKit

/// The timer's Lock Screen buttons, also in Shortcuts and Siri. The system
/// always runs these in the app, which provides the `DiveTimerStore`; the
/// widget extension only needs the types for its buttons.
struct StartDiveTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Dive Timer"
    static let description = IntentDescription("Starts timing a dive on the Lock Screen.")

    @Dependency private var timer: DiveTimerStore

    func perform() async throws -> some IntentResult {
        await timer.startDive()
        return .result()
    }
}

struct EndDiveTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Dive"
    static let description = IntentDescription("Ends the timed dive, keeps it to be logged and starts the surface interval.")

    @Dependency private var timer: DiveTimerStore

    func perform() async throws -> some IntentResult {
        await timer.endDive()
        return .result()
    }
}

struct StopDiveTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Surface Interval"
    static let description = IntentDescription("Takes the timer off the Lock Screen. Dives you've ended are still there to log.")

    @Dependency private var timer: DiveTimerStore

    func perform() async throws -> some IntentResult {
        // Never throws a running dive away: that is only offered in the app.
        if await !timer.timer.isDiving { await timer.stop() }
        return .result()
    }
}
