import SwiftUI
import PelagicKit

/// The app's tab bar. Profile is a button at the top right of each tab
/// (`ProfileButton`), which keeps room in the bar for a feed later.
struct MainTabView: View {
    enum TabID: Hashable { case log, map, gear, friends }
    @State private var selection = TabID.log
    @Environment(AppEnvironment.self) private var env
    /// Gear due for service, warranty, tank inspections and expiring
    /// certifications, for the tab badge.
    @State private var gearAttention = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab("Dive Log", systemImage: "book.pages", value: .log) {
                LogbookView()
            }
            Tab("Map", systemImage: "map", value: .map) {
                DiveMapView()
            }
            Tab("Gear Locker", systemImage: "backpack", value: .gear) {
                GearLockerView()
            }
            .badge(gearAttention)
            Tab("Friends", systemImage: "person.2", value: .friends) {
                FriendsView()
            }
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
}

#Preview("Tabs") {
    MainTabView().environment(AppEnvironment.preview())
}

#Preview("Tabs, dark, empty") {
    MainTabView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
}
