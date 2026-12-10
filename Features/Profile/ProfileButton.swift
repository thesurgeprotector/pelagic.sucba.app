import SwiftUI
import PelagicKit

/// Top-right toolbar button that opens the Profile (totals and Settings).
/// Each tab puts one next to its own actions. Shows the diver's photo once
/// they have one, else the plain person symbol.
struct ProfileButton: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            if env.diver.profile.hasPhoto {
                DiverAvatar(size: 30)
            } else {
                Image(systemName: "person.crop.circle")
            }
        }
        .accessibilityLabel(Text("Profile"))
        .sheet(isPresented: $showing) { ProfileView(isSheet: true) }
    }
}

#Preview("Profile button") {
    NavigationStack {
        Text("Dive Log").toolbar { ToolbarItem(placement: .topBarTrailing) { ProfileButton() } }
    }
    .environment(AppEnvironment.preview())
}

#Preview("Profile button, no photo, dark") {
    NavigationStack {
        Text("Dive Log").toolbar { ToolbarItem(placement: .topBarTrailing) { ProfileButton() } }
    }
    .environment(AppEnvironment.preview(diver: DiverProfile()))
    .preferredColorScheme(.dark)
}
