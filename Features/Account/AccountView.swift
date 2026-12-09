import SwiftUI
import PelagicKit

/// Account and sync: sign in to back up and sync dives, or see sync status
/// and sign out. Opened from Profile. The app never requires an account.
struct AccountView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch env.auth.state {
                case .unavailable:
                    ContentUnavailableView {
                        Label("Sync isn't set up", systemImage: "icloud.slash")
                    } description: {
                        Text("This build has no server settings, so your dives stay on this iPhone. Everything else works as usual.")
                    }
                case .loading:
                    ProgressView("Checking your account…")
                case .signedOut:
                    SignInForm()
                case .signedIn(let account):
                    SignedInView(account: account)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Account & Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Signed in: who, sync status, Sync now and Sign out.
private struct SignedInView: View {
    let account: Account
    @Environment(AppEnvironment.self) private var env
    @State private var confirmingSignOut = false

    var body: some View {
        List {
            Section {
                LabeledContent("Signed in as", value: account.email ?? String(localized: "Apple ID (email hidden)"))
            }
            Section {
                SyncStatusRow(status: env.sync.status, lastSyncedAt: env.sync.lastSyncedAt)
                Button {
                    Task { await env.sync.syncNow() }
                } label: {
                    Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(env.sync.status == .syncing)
            } footer: {
                Text("Dives, gear, photos and your profile are saved on this iPhone first, then synced whenever there's a connection.")
            }
            Section {
                Button("Sign out", role: .destructive) { confirmingSignOut = true }
                    .disabled(env.auth.isWorking)
            }
            if let error = env.auth.errorMessage {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
        }
        .confirmationDialog("Sign out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await env.auth.signOut() } }
        } message: {
            Text("Your dives stay on this iPhone. Sign in again to keep syncing.")
        }
    }
}

/// One line of sync status, also used on Profile.
struct SyncStatusRow: View {
    let status: SyncEngine.Status
    let lastSyncedAt: Date?

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icon: some View {
        switch status {
        case .syncing: ProgressView()
        case .idle: Image(systemName: "checkmark.icloud").foregroundStyle(.green)
        case .offline: Image(systemName: "icloud.slash").foregroundStyle(.secondary)
        case .failed: Image(systemName: "exclamationmark.icloud").foregroundStyle(.orange)
        case .signedOut, .off: Image(systemName: "icloud").foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch status {
        case .off: String(localized: "Sync is off")
        case .signedOut: String(localized: "Sign in to back up and sync")
        case .syncing: String(localized: "Syncing…")
        case .idle: String(localized: "Up to date")
        case .offline: String(localized: "Offline. Changes will sync later.")
        case .failed: String(localized: "Couldn't sync")
        }
    }

    private var detail: String? {
        if case .failed(let message) = status { return message }
        guard let lastSyncedAt else { return nil }
        return String(localized: "Last synced \(lastSyncedAt.formatted(.relative(presentation: .named)))")
    }
}

#Preview("Signed out") {
    AccountView().environment(AppEnvironment.preview())
}

#Preview("Signed out, dark") {
    AccountView().environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}

#Preview("Signed in, up to date") {
    AccountView().environment(AppEnvironment.preview(auth: .signedIn(Account(id: UUID(), email: "diver@example.com")), sync: .idle))
}

#Preview("Signed in, syncing, dark") {
    AccountView().environment(AppEnvironment.preview(auth: .signedIn(Account(id: UUID(), email: "diver@example.com")), sync: .syncing))
        .preferredColorScheme(.dark)
}

#Preview("Signed in, offline") {
    AccountView().environment(AppEnvironment.preview(auth: .signedIn(Account(id: UUID(), email: nil)), sync: .offline))
}

#Preview("Signed in, error") {
    AccountView().environment(AppEnvironment.preview(auth: .signedIn(Account(id: UUID(), email: "diver@example.com")), sync: .failed("The server returned an error.")))
}

#Preview("Loading") {
    AccountView().environment(AppEnvironment.preview(auth: .loading))
}

#Preview("Not set up") {
    AccountView().environment(AppEnvironment.preview(auth: .unavailable, sync: .off))
}
