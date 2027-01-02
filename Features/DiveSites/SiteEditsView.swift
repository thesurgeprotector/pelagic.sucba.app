import PelagicKit
import SwiftUI

/// Changes the team made to the diver's submitted sites: the ones to answer
/// first, then the earlier ones (Serge, 2027-01-01).
struct SiteEditsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime

    private var store: SiteEditsStore { env.siteEdits }

    var body: some View {
        List {
            if case .failed(let message) = store.state {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Try Again") { Task { await store.reload() } }
                }
            }
            if !store.waiting.isEmpty {
                Section {
                    ForEach(store.waiting, content: row)
                } header: {
                    Text("Waiting for you")
                } footer: {
                    Text("The changes are already public. Accept them, or say what's wrong.")
                }
            }
            if !store.answered.isEmpty {
                Section("Earlier") { ForEach(store.answered, content: row) }
            }
        }
        .overlay {
            if store.edits.isEmpty {
                switch store.state {
                case .loading where env.auth.account == nil:
                    ContentUnavailableView("Sign In to See Edits", systemImage: "person.crop.circle",
                                           description: Text("Changes to sites you submitted show up here."))
                case .loading:
                    ProgressView()
                case .loaded:
                    ContentUnavailableView("No Edits", systemImage: "checkmark.seal",
                                           description: Text("If the \(Brand.appName) team changes a site you submitted, you'll see it here."))
                case .failed:
                    EmptyView()
                }
            }
        }
        .navigationTitle("Edits to Your Sites")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.reload() }
        .task { await store.reload() }
        .onChange(of: store.edits, initial: true) { store.markAlerted() }
    }

    private func row(_ edit: SiteEdit) -> some View {
        NavigationLink { SiteEditView(id: edit.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(edit.edited.name)
                Group {
                    if edit.needsAnswer() {
                        Text("Answer by \(dateTime.date(edit.answerBy, timeZone: .current))")
                    } else {
                        Text(SiteEditView.statusText(edit))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// One edited site, before and after, with Accept and Reject.
struct SiteEditView: View {
    let id: UUID
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime
    @State private var rejecting = false

    private var store: SiteEditsStore { env.siteEdits }

    var body: some View {
        Group {
            if let edit = store.edits.first(where: { $0.id == id }) {
                page(edit)
            } else {
                ContentUnavailableView("No Longer Here", systemImage: "questionmark.circle")
            }
        }
        .background(Color(.systemGroupedBackground))
        .onAppear { store.answerError = nil }
    }

    private func page(_ edit: SiteEdit) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error = store.answerError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Text(edit.needsAnswer()
                     ? String(localized: "The \(Brand.appName) team published your site with the changes below. If you don't answer by \(dateTime.date(edit.answerBy, timeZone: .current)), they count as accepted.")
                     : Self.statusText(edit))
                    .foregroundStyle(.secondary)
                if let note = edit.note {
                    Card(title: "Your Reason", systemImage: "text.bubble") { Text(note) }
                }
                SiteChangesCard(before: edit.original, after: edit.edited)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(edit.edited.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { if edit.needsAnswer() { buttons(edit) } }
        .sheet(isPresented: $rejecting) {
            ReasonSheet(title: "Reject Changes", prompt: "What's wrong?",
                        footer: "The team reads this and decides what the public page shows. Nothing changes until then.",
                        button: "Reject", error: store.answerError, busy: store.isAnswering) {
                await store.answer(edit, accept: false, note: $0)
            }
        }
    }

    private func buttons(_ edit: SiteEdit) -> some View {
        HStack(spacing: 12) {
            Button(role: .destructive) { rejecting = true } label: { Text("Reject").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
                .tint(.red)
            Button { Task { await store.answer(edit, accept: true) } } label: { Text("Accept").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
        .disabled(store.isAnswering)
        .padding()
        .background(.bar)
    }

    static func statusText(_ edit: SiteEdit) -> String {
        switch (edit.status, edit.outcome) {
        case (.sent, _), (.accepted, _): String(localized: "Accepted")
        case (.rejected, _): String(localized: "Rejected. The team is deciding.")
        case (.settled, .restored?): String(localized: "The team went back to your version.")
        case (.settled, .changed?): String(localized: "The team changed the site again.")
        case (.settled, _): String(localized: "The team kept the changes.")
        }
    }
}

#Preview("Edits") {
    NavigationStack { SiteEditsView() }
        .environment(AppEnvironment.preview(siteEdits: SiteEditsStore(preview: SiteEdit.samples)))
}

#Preview("One edit, dark") {
    NavigationStack { SiteEditView(id: SiteEdit.samples[0].id) }
        .environment(AppEnvironment.preview(siteEdits: SiteEditsStore(preview: SiteEdit.samples)))
        .preferredColorScheme(.dark)
}

#Preview("Empty, dark") {
    NavigationStack { SiteEditsView() }
        .environment(AppEnvironment.preview(siteEdits: SiteEditsStore(preview: [])))
        .preferredColorScheme(.dark)
}

#Preview("Loading") {
    NavigationStack { SiteEditsView() }
        .environment(AppEnvironment.preview(auth: .signedIn(Account(id: UUID())), siteEdits: SiteEditsStore(preview: [], state: .loading)))
}

#Preview("Error") {
    NavigationStack { SiteEditsView() }
        .environment(AppEnvironment.preview(siteEdits: SiteEditsStore(preview: [], state: .failed("No connection. Try again when you're online."))))
}
