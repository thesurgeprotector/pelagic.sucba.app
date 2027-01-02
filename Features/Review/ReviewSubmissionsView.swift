import SwiftUI
import PelagicKit

/// Profile > Review Submissions: dive sites and hand-entered species that
/// divers sent, oldest first. Only shown to reviewer accounts, and the
/// server checks every call (Serge, 2026-12-24).
struct ReviewSubmissionsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime

    private var reviews: SubmissionReviews { env.reviews }

    var body: some View {
        List {
            if case .failed(let message) = reviews.state {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Try Again") { Task { await reviews.reload() } }
                }
            }
            if !reviews.queue.sites.isEmpty {
                Section("Dive sites") {
                    ForEach(reviews.queue.sites) { submission in
                        NavigationLink { SiteReviewView(submission: submission) } label: { siteRow(submission) }
                    }
                }
            }
            if !reviews.queue.edits.isEmpty {
                Section {
                    ForEach(reviews.queue.edits) { edit in
                        NavigationLink { RejectedEditView(edit: edit) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(edit.edited.name)
                                if let note = edit.note { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                            }
                        }
                    }
                } header: {
                    Text("Rejected edits")
                } footer: {
                    Text("The diver didn't agree with your changes. They stay public until you decide.")
                }
            }
            if !reviews.queue.species.isEmpty {
                Section {
                    ForEach(reviews.queue.species) { sighting in
                        NavigationLink { SpeciesReviewView(sighting: sighting) } label: { speciesRow(sighting) }
                    }
                } header: {
                    Text("Species")
                } footer: {
                    Text("Names divers typed because they weren't in the species list.")
                }
            }
            if reviews.queue.unreadable > 0 {
                Section {
                    Label("\(reviews.queue.unreadable) can't be shown by this version of the app.", systemImage: "questionmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if reviews.queue.isEmpty {
                switch reviews.state {
                case .loading:
                    ProgressView()
                case .loaded:
                    ContentUnavailableView("Nothing to Review", systemImage: "checkmark.seal",
                                           description: Text("New dive sites and species that divers submit show up here."))
                case .failed:
                    EmptyView()
                }
            }
        }
        .navigationTitle("Review Submissions")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reviews.reload() }
        .task { await reviews.reload() }
        // Seen here, so no alert for them later.
        .onChange(of: reviews.queue, initial: true) { reviews.markAlerted() }
    }

    private func siteRow(_ submission: SiteForReview) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(submission.site.name.isEmpty ? String(localized: "Unnamed site") : submission.site.name)
            let place = submission.site.location.placeDescription
            if !place.isEmpty { Text(place).font(.caption).foregroundStyle(.secondary) }
            if let sent = submission.site.submission?.submittedAt {
                Text("Sent \(dateTime.date(sent, timeZone: .current))").font(.caption).foregroundStyle(.secondary)
            }
            if let listed = submission.possibleDuplicates(in: env.sites.registry).first {
                Label("May already be listed: \(listed.name)", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func speciesRow(_ sighting: SpeciesForReview) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(sighting.name)
            if let site = sighting.siteName { Text(site).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

#Preview("Queue") {
    NavigationStack { ReviewSubmissionsView() }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
}

#Preview("Queue, dark") {
    NavigationStack { ReviewSubmissionsView() }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
        .preferredColorScheme(.dark)
}

#Preview("Empty, dark") {
    NavigationStack { ReviewSubmissionsView() }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: ReviewQueue())))
        .preferredColorScheme(.dark)
}

#Preview("Loading") {
    NavigationStack { ReviewSubmissionsView() }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: ReviewQueue(), state: .loading)))
}

#Preview("Error") {
    NavigationStack { ReviewSubmissionsView() }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: ReviewQueue(), state: .failed("No connection. Try again when you're online."))))
}
