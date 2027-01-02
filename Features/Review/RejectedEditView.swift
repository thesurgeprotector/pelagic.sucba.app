import PelagicKit
import SwiftUI

/// Edits of ours that the diver rejected, with their reason. The reviewer
/// keeps them, goes back to the diver's version, or edits again.
struct RejectedEditView: View {
    let edit: SiteEdit
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmingRestore = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error = env.reviews.decisionError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Card(title: "The Diver's Reason", systemImage: "text.bubble", iconColor: .orange) {
                    Text(edit.note ?? String(localized: "No reason given."))
                    Text("Your edits are still public. Nothing changes until you decide.").font(.footnote).foregroundStyle(.secondary)
                }
                SiteChangesCard(title: "Your Edits", before: edit.original, after: edit.edited)
                if let page = env.sites.registry.site(id: edit.siteID) {
                    NavigationLink { DiveSiteDetailView(site: page, registry: env.sites.registry) } label: {
                        Label("Open the Public Page", systemImage: "eye").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(edit.edited.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { buttons }
        .sheet(isPresented: $editing) {
            DiverSiteEditor(reviewing: DiverSite(id: edit.siteID, fields: edit.edited), saveTitle: "Publish") { fields in
                settle(.changed, fields: fields)
            }
        }
        .onAppear { env.reviews.decisionError = nil }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button { settle(.kept) } label: { Text("Keep My Edits").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
            HStack(spacing: 10) {
                Button { confirmingRestore = true } label: { Text("Use Their Version").frame(maxWidth: .infinity) }
                    .disabled(!edit.canRestore)
                    .confirmationDialog("Publish the diver's version?", isPresented: $confirmingRestore, titleVisibility: .visible) {
                        Button("Use Their Version") { settle(.restored) }
                    } message: {
                        Text("The public page goes back to what the diver sent.")
                    }
                Button { editing = true } label: { Text("Edit Again").frame(maxWidth: .infinity) }
            }
            .buttonStyle(.bordered)
            if !edit.canRestore {
                Text("Their version has no name, pin or country, so it can't be published as it was.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .controlSize(.large)
        .disabled(env.reviews.isDeciding)
        .padding()
        .background(.bar)
    }

    private func settle(_ outcome: SiteEdit.Outcome, fields: SiteFields? = nil) {
        Task { if await env.reviews.settle(edit, outcome, fields: fields) { dismiss() } }
    }
}

#Preview("Rejected edit") {
    NavigationStack { RejectedEditView(edit: SiteEdit.samples[2]) }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
}

#Preview("Can't go back, dark") {
    var edit = SiteEdit.samples[2]
    edit.original.location.countryCode = nil
    return NavigationStack { RejectedEditView(edit: edit) }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
        .preferredColorScheme(.dark)
}
