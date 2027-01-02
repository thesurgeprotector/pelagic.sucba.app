import SwiftUI
import PelagicKit

/// The app's tab bar: Dive Log (globe + list), Stats, Gear Locker, Friends
/// (Serge, 2026-12-15: no Map tab; the globe on the Dive Log opens full
/// screen instead). Profile is a button at the top right of each tab
/// (`ProfileButton`), which keeps room in the bar for a feed later.
struct MainTabView: View {
    enum TabID: Hashable { case log, stats, gear, friends }
    @State private var selection = TabID.log
    @Environment(AppEnvironment.self) private var env
    /// Gear due for service, warranty, tank inspections and expiring
    /// certifications, for the tab badge.
    @State private var gearAttention = 0
    @Environment(\.scenePhase) private var scenePhase
    /// Timed dives already offered for logging since launch.
    @State private var offered: Set<UUID> = []

    var body: some View {
        TabView(selection: $selection) {
            Tab("Dive Log", systemImage: "globe.americas.fill", value: .log) {
                LogbookView()
            }
            Tab("Stats", systemImage: "chart.bar.xaxis", value: .stats) {
                StatsView()
            }
            Tab("Gear Locker", systemImage: "backpack", value: .gear) {
                GearLockerView()
            }
            .badge(gearAttention)
            Tab("Friends", systemImage: "person.2", value: .friends) {
                FriendsView()
            }
        }
        .modifier(NewSubmissionAlert())
        .onChange(of: env.router.link, initial: true) { _, link in
            guard let link, link != .review, link != .siteEdits else { return } // `NewSubmissionAlert` opens those
            selection = link == .gear ? .gear : .log
            if link == .gear { env.router.link = nil } // the rest is up to the Dive Log
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { offerTimedDives() }
        }
        .task(id: env.dives.revision) {
            let items = (try? env.dives.lockerItems()) ?? []
            let dives = items.isEmpty ? [] : ((try? env.dives.allDives()) ?? [])
            gearAttention = GearAlerts.count(items: items, dives: dives, certifications: env.diver.profile.certifications, settings: env.preferences.gear)
        }
        .onChange(of: env.preferences.gear) { _, settings in
            let items = (try? env.dives.lockerItems()) ?? []
            let dives = items.isEmpty ? [] : ((try? env.dives.allDives()) ?? [])
            gearAttention = GearAlerts.count(items: items, dives: dives, certifications: env.diver.profile.certifications, settings: settings)
        }
    }

    /// A dive ended on the Lock Screen is offered for logging the next time
    /// the app opens, once.
    private func offerTimedDives() {
        let waiting = Set(env.timer.timer.unlogged.map(\.id)).subtracting(offered)
        guard !waiting.isEmpty, !env.timer.timer.isDiving, env.router.link == nil else { return }
        offered.formUnion(waiting)
        env.router.link = .diveTimer
    }
}

#Preview("Tabs") {
    MainTabView().environment(AppEnvironment.preview())
}

#Preview("Tabs, dark, empty") {
    MainTabView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
}
