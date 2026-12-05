import SwiftUI
import PelagicKit

/// The app's tab bar. Profile is a button at the top right of each tab
/// (`ProfileButton`), which keeps room in the bar for a feed later.
struct MainTabView: View {
    enum TabID: Hashable { case log, map, gear, friends }
    @State private var selection = TabID.log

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
            Tab("Friends", systemImage: "person.2", value: .friends) {
                FriendsView()
            }
        }
    }
}

#Preview("Tabs") {
    MainTabView().environment(AppEnvironment.preview())
}

#Preview("Tabs, dark, empty") {
    MainTabView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
}
