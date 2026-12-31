import SwiftUI
import PelagicKit

/// Top-right toolbar button that opens the Profile (totals and Settings).
/// Each tab puts one next to its own actions. Shows the diver's photo once
/// they have one, else the plain person symbol.
struct ProfileButton: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showing = false
    /// 30 in a toolbar; bigger on the Dive Log sheet.
    var size: CGFloat = 30

    /// Submissions waiting for this reviewer; 0 for everyone else.
    private var waiting: Int { env.reviews.isReviewer ? env.reviews.queue.count : 0 }

    var body: some View {
        Button { showing = true } label: {
            if env.diver.profile.hasPhoto {
                DiverAvatar(size: size)
            } else if size > 30 {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
                    .background(Color(.secondarySystemBackground), in: Circle())
            } else {
                Image(systemName: "person.crop.circle")
            }
        }
        .overlay(alignment: .topTrailing) {
            if waiting > 0 {
                Circle().fill(.red).frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(waiting > 0 ? Text("Profile, submissions to review") : Text("Profile"))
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
