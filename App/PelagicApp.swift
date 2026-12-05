import SwiftUI
import PelagicKit

@main
struct PelagicApp: App {
    @State private var environment = AppEnvironment.live()

    private var colorScheme: ColorScheme? {
        switch environment.preferences.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var body: some Scene {
        WindowGroup {
            LogbookView()
                .environment(environment)
                .environment(environment.entitlements)
                .environment(\.dateTimePreferences, environment.preferences.dateTime)
                .environment(\.locale, environment.preferences.dateTime.locale(adjusting: .current))
                .environment(\.calendar, environment.preferences.firstWeekday.calendar(adjusting: .current))
                .preferredColorScheme(colorScheme)
        }
    }
}
