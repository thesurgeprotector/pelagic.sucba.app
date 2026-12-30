#if DEBUG
import SwiftUI
import PelagicKit

/// Opens one divability or planning screen straight away, for screenshots:
/// `-planningProbe <screen>`, plus `-probeForecast sample|warning|offline|empty|live`,
/// `-probeFree`, `-probeImperial` and `-probeTooDeep` (past the gas's depth). Uses sample dives and plans in memory.
struct PlanningDebugProbe: View {
    enum Screen: String { case site, plan, plans, noPlans, editor, log, emptyLog }

    let screen: Screen
    let env: AppEnvironment
    private static let plans = ProcessInfo.processInfo.arguments.contains("-probeTooDeep") ? [SampleForecast.tooDeepPlan()] : SampleForecast.plans()

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> PlanningDebugProbe? {
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        guard let screen = value("-planningProbe").flatMap(Screen.init(rawValue:)) else { return nil }
        let units: UnitPreferences = arguments.contains("-probeImperial") ? .imperial : .metric
        let tier: Tier = arguments.contains("-probeFree") ? .free : .pro
        let plans = screen == .noPlans || screen == .emptyLog ? [] : Self.plans
        let mode: PreviewForecasts.Mode = switch value("-probeForecast") {
        case "warning": .warning
        case "offline": .offline
        case "empty": .empty
        default: .sample
        }
        let live = value("-probeForecast") == "live"
            ? ForecastService(provider: OpenMeteoProvider(), alerts: NationalWeatherServiceProvider()) : nil
        return PlanningDebugProbe(screen: screen, env: .preview(dives: screen == .emptyLog ? [] : SampleDives.all, units: units, tier: tier, forecasts: mode, plans: plans, forecastService: live))
    }

    var body: some View {
        content.environment(env).environment(env.entitlements)
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        case .site: NavigationStack { DiveSiteDetailView(site: Self.site) }
        case .plan: NavigationStack { PlanView(planID: Self.plans[0].id) }
        case .plans, .noPlans: NavigationStack { PlannedDivesView() }
        case .editor: PlanEditor(plan: Self.plans[0], mode: .edit) { _ in }
        case .log, .emptyLog: MainTabView()
        }
    }

    /// A US site from the registry, so live warnings can be checked.
    private static var site: RegistrySite {
        let sites = DiveSiteRegistry.bundled.sites
        return sites.first { $0.countryCode == "US" && $0.water == .salt } ?? sites[0]
    }
}
#endif
