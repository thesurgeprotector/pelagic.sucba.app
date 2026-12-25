import AppIntents
import Observation
import PelagicKit

/// Where a widget, shortcut or the Lock Screen timer asked to go. The
/// screen that can show it clears `link`.
@MainActor
@Observable
final class AppRouter {
    var link: AppLink?
}

/// "Log a dive" in Siri and Shortcuts: opens the form.
struct LogDiveIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Dive"
    static let description = IntentDescription("Opens a new dive, ready to fill in.")
    static let openAppWhenRun = true

    @Dependency private var router: AppRouter

    @MainActor
    func perform() async throws -> some IntentResult {
        router.link = .newDive
        return .result()
    }
}

/// Phrases Siri knows without any setup.
struct DiveShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogDiveIntent(),
            phrases: ["Log a dive in \(.applicationName)", "New dive in \(.applicationName)"],
            shortTitle: "Log a Dive",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: StartDiveTimerIntent(),
            phrases: ["Start the dive timer in \(.applicationName)", "Start a dive in \(.applicationName)"],
            shortTitle: "Start Dive Timer",
            systemImageName: "stopwatch"
        )
        AppShortcut(
            intent: EndDiveTimerIntent(),
            phrases: ["End the dive in \(.applicationName)", "Stop the dive timer in \(.applicationName)"],
            shortTitle: "End Dive",
            systemImageName: "stop.circle"
        )
    }
}
