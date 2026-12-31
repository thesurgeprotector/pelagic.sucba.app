import SwiftUI
import PelagicKit

/// The dive site map for a diver with nothing logged yet (Serge, 2026-12-30):
/// opened from the empty Dive Log, so sites can be explored before the first
/// dive. The same globe as the Dive Log's, full screen, with a back button.
struct ExploreSitesView: View {
    /// Pushes this screen onto the Dive Log's navigation stack.
    struct Link: Hashable {}

    @Environment(AppEnvironment.self) private var env
    var dives: [DiveLog] = []
    let openDive: (UUID) -> Void
    let openSite: (RegistrySite) -> Void
    @State private var focused: UUID?
    /// Lifts a tapped site's card clear of the Apple Maps logo and Legal link,
    /// which Apple requires to stay visible.
    private static let attributionHeight: CGFloat = 24

    var body: some View {
        Group {
            if env.sites.registry.sites.isEmpty {
                ContentUnavailableView("Couldn't load dive sites", systemImage: "exclamationmark.triangle", description: Text("The dive site list that comes with the app could not be read. Reinstalling the app should fix it."))
            } else {
                DiveMapView(dives: dives, opensFullScreen: true, focused: $focused, bottomInset: Self.attributionHeight, openDive: openDive, openSite: openSite)
            }
        }
        .navigationTitle("Dive Sites")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Explore sites") {
    NavigationStack { ExploreSitesView(openDive: { _ in }, openSite: { _ in }) }
        .environment(AppEnvironment.preview(dives: []))
}

#Preview("Explore sites, dark") {
    NavigationStack { ExploreSitesView(openDive: { _ in }, openSite: { _ in }) }
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}
