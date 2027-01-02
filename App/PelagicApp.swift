import AppIntents
import SwiftUI
import PelagicKit

@main
struct PelagicApp: App {
    @State private var environment: AppEnvironment
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let environment = AppEnvironment.live()
        _environment = State(initialValue: environment)
        // Lock Screen buttons and shortcuts can start the app with no
        // screen, so what they need is ready before any view is.
        let timer = environment.timer
        let router = environment.router
        AppDependencyManager.shared.add(dependency: timer)
        AppDependencyManager.shared.add(dependency: router)
    }

    private var colorScheme: ColorScheme? {
        switch environment.preferences.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    #if DEBUG
    /// Kept, so its in-memory plans survive redraws.
    @State private var planningProbe = PlanningDebugProbe.fromLaunchArguments()
    #endif

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if let probe = SpeciesDebugProbe.fromLaunchArguments() {
            probe
        } else if let probe = SubmissionDebugProbe.fromLaunchArguments() {
            probe
        } else if let probe = planningProbe {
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
                .task { await environment.sites.refresh() }
                .task { await environment.timer.refreshDisplay() }
                .modifier(WidgetUpdates(env: environment))
                .onOpenURL { environment.router.link = AppLink(url: $0) }
                // The big bundled lists (species, sites, outlines) load in
                // the background at launch, not on the first screen that
                // needs them (a first dive page stalled on them, 2026-12-23).
                .task {
                    await Task.detached(priority: .utility) {
                        _ = SpeciesDatabase.bundled
                        _ = DiveSiteRegistry.bundled
                        _ = CountryOutlines.bundled
                        _ = WorldMap.bundled
                        _ = GearCatalog.bundled
                    }.value
                }
                // Sync runs while signed in, and catches up when the app opens.
                .onChange(of: environment.auth.account, initial: true) { _, account in
                    environment.sync.accountChanged(account)
                    Task { await environment.reviews.accountChanged(account) }
                }
                // Only reviewers are asked to allow notifications.
                .onChange(of: environment.reviews.isReviewer, initial: true) { _, isReviewer in
                    delegate.env = environment
                    if isReviewer { Task { await delegate.askForReviewAlerts() } }
                }
                .onChange(of: environment.reviews.badgeCount, initial: true) { _, count in
                    if let count { Task { await AppDelegate.showBadge(count) } }
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    environment.sync.requestSync()
                    Task { await environment.sites.refresh() }
                    Task { await environment.reviews.reload() }
                }
        }
    }
}
