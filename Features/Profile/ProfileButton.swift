import SwiftUI

/// Top-right toolbar button that opens the Profile (totals and Settings).
/// Each tab puts one next to its own actions.
struct ProfileButton: View {
    @State private var showing = false

    var body: some View {
        Button("Profile", systemImage: "person.crop.circle") { showing = true }
            .sheet(isPresented: $showing) { ProfileView(isSheet: true) }
    }
}
