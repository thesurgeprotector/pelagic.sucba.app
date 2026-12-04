import SwiftUI

/// Placeholder root screen until the dive list exists.
struct HomeView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No dives yet", systemImage: "water.waves")
            } description: {
                Text("Your logged dives will appear here.")
            }
            .navigationTitle(Brand.appName)
        }
    }
}

#Preview("Empty") {
    HomeView()
        .environment(AppEnvironment.preview())
}

#Preview("Empty, dark") {
    HomeView()
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}
