import SwiftUI
import PelagicKit

@main
struct PelagicApp: App {
    @State private var environment = AppEnvironment.live()
    @Environment(\.scenePhase) private var scenePhase

    private var colorScheme: ColorScheme? {
        switch environment.preferences.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if let probe = SpeciesDebugProbe.fromLaunchArguments() {
            probe
        } else {
            MainTabView()
        }
        #else
        MainTabView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(environment)
                .environment(environment.entitlements)
                .environment(\.dateTimePreferences, environment.preferences.dateTime)
                .environment(\.locale, environment.preferences.dateTime.locale(adjusting: .current))
                .environment(\.calendar, environment.preferences.firstWeekday.calendar(adjusting: .current))
                .preferredColorScheme(colorScheme)
                .task { await environment.start() }
                // Sync runs while signed in, and catches up when the app opens.
                .onChange(of: environment.auth.account, initial: true) { _, account in
                    environment.sync.accountChanged(account)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { environment.sync.requestSync() }
                }
        }
    }
}
