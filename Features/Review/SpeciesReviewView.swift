import SwiftUI
import PelagicKit

/// One hand-entered species name: where it was seen, and what the species
/// list already has under a similar name. Accepting or dismissing it only
/// records the decision for now; the diver's own log never changes.
struct SpeciesReviewView: View {
    let sighting: SpeciesForReview
    var database: SpeciesDatabase = .bundled
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let error = env.reviews.decisionError {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section("Sighting") {
                LabeledContent("Name", value: sighting.name)
                if let count = sighting.count { LabeledContent("Count", value: count.formatted()) }
                if let site = sighting.siteName { LabeledContent("Dive site", value: site) }
                if let code = sighting.countryCode, let country = Countries.name(for: code) { LabeledContent("Country", value: country) }
                if let date = sighting.startTime { LabeledContent("Date", value: dateTime.date(date, timeZone: .current)) }
                if let note = sighting.note { Text(note) }
            }
            Section {
                let similar = database.findSpecies(sighting.name, limit: 5)
                if similar.isEmpty {
                    Text("Nothing in the species list matches this name.").foregroundStyle(.secondary)
                }
                ForEach(similar) { species in
                    NavigationLink {
                        SpeciesDetailView(profile: species, place: sighting.coordinate, placeName: sighting.siteName)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(species.commonName)
                            Text(species.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Already in the species list?")
            }
            Section {
                Button("Accept", systemImage: "checkmark.circle") { decide(true) }
                Button("Dismiss", systemImage: "xmark.circle", role: .destructive) { decide(false) }
                    .tint(.red)
            } footer: {
                Text("This clears it from the queue and keeps your decision. Accepted names aren't public yet, and the diver's log stays as it is.")
            }
            .disabled(env.reviews.isDeciding)
        }
        .navigationTitle(sighting.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { env.reviews.decisionError = nil }
    }

    private func decide(_ accept: Bool) {
        Task { if await env.reviews.decide(sighting, accept: accept) { dismiss() } }
    }
}

#Preview("Species") {
    NavigationStack { SpeciesReviewView(sighting: ReviewQueue.sample.species[0]) }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
}

#Preview("Species, dark") {
    NavigationStack { SpeciesReviewView(sighting: ReviewQueue.sample.species[0]) }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
        .preferredColorScheme(.dark)
}
