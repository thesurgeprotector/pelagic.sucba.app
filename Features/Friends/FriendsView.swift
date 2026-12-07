import SwiftUI

/// Friends tab. Social features need accounts and sync (Supabase), which
/// come later; this says what's planned.
struct FriendsView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Friends are coming", systemImage: "person.2")
            } description: {
                Text("Add friends, tag buddies on your dives, and log shared trips where everyone logs their own dives. This arrives with accounts and sync.")
            }
            .navigationTitle("Friends")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { ProfileButton() } }
        }
    }
}

#Preview("Friends") { FriendsView() }
#Preview("Friends, dark") { FriendsView().preferredColorScheme(.dark) }
