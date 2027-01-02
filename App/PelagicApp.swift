import AppIntents
import SwiftUI
import PelagicKit

@main
struct PelagicApp: App {
    @State private var environment: AppEnvironment
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase
    /// The account whose alerts were asked for since the app started.
    @State private var askedFor: UUID?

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
                    Task { await environment.siteEdits.accountChanged(account) }
                }
                // Only reviewers, and divers who sent a site, are asked to
                // allow notifications.
                .task(id: AlertsKey(account: environment.auth.account?.id, reviewer: environment.reviews.isReviewer, sites: environment.dives.revision)) {
                    delegate.env = environment
                    let account = environment.auth.account?.id
                    if account == nil { askedFor = nil }
                    guard account != askedFor, environment.wantsAlerts else { return }
                    askedFor = account
                    await delegate.askForAlerts()
                }
                .onChange(of: AppBadge.count(reviews: environment.reviews, edits: environment.siteEdits), initial: true) { _, count in
                    if let count { Task { await AppDelegate.showBadge(count) } }
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    environment.sync.requestSync()
                    Task { await environment.sites.refresh() }
                    Task { await environment.reviews.reload() }
                    Task { await environment.siteEdits.reload() }
                }
        }
    }

    private struct AlertsKey: Equatable {
        var account: UUID?
        var reviewer: Bool
        var sites: Int
    }
}
