import SwiftUI
import MapKit
import PelagicKit

/// One submitted dive site: check the pin, what's already listed nearby and
/// the details, then publish it or decline it with a note for the diver.
struct SiteReviewView: View {
    let submission: SiteForReview
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingPublish = false
    @State private var declining = false

    private var site: DiverSite { submission.site }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error = env.reviews.decisionError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if let pin = site.location.coordinate {
                    ReviewPinMap(name: site.name, pin: pin)
                }
                Card(title: "Submission", systemImage: "tray.and.arrow.down") {
                    CardRow("Name", site.name)
                    CardRow("Area", site.location.region)
                    CardRow("State / region", site.location.stateOrRegion)
                    CardRow("Country", site.location.resolvedCountry().map { "\($0.flag) \($0.name)" } ?? site.location.country)
                    if let pin = site.location.coordinate {
                        CardRow("Pin", "\(pin.latitude.formatted(.number.precision(.fractionLength(5)))), \(pin.longitude.formatted(.number.precision(.fractionLength(5))))")
                    }
                    CardRow("Kind of dive", site.types.isEmpty ? nil : ListFormatter.localizedString(byJoining: site.types.map(\.title)))
                    CardRow("Credit", site.submission?.credit.byline(appName: Brand.appName))
                    if submission.republishing {
                        Label("Already public. Publishing again updates its page.", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(site.submissionProblems, id: \.self) { problem in
                        Label(problem.message, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
                    }
                }
                if !submission.nearby.isEmpty { nearby }
                SiteDetailsCards(details: site.details.isEmpty ? SiteDetails(summary: String(localized: "The diver added no details.")) : site.details)
                if let page = site.publicPreview() {
                    NavigationLink {
                        DiveSiteDetailView(site: page, registry: env.sites.registry)
                    } label: {
                        Label("Preview the Public Page", systemImage: "eye").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { buttons }
        .sheet(isPresented: $declining) {
            DeclineSiteSheet(submission: submission) { dismiss() }
        }
        .onAppear { env.reviews.decisionError = nil }
    }

    private var nearby: some View {
        Card(title: "Already Listed Nearby", systemImage: "exclamationmark.magnifyingglass") {
            ForEach(submission.nearby) { listed in
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: listed.name)
                    Spacer(minLength: 16)
                    Text(Formatting.measure(listed.meters, .length, env.preferences.units))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            Text("If it's the same site, decline this one and say which to use.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            Button(role: .destructive) { declining = true } label: { Text("Decline").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
                .tint(.red)
            Button { confirmingPublish = true } label: { Text("Publish").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .disabled(!site.canSubmit)
                .confirmationDialog("Publish \(site.name)?", isPresented: $confirmingPublish, titleVisibility: .visible) {
                    Button("Publish") { Task { if await env.reviews.decide(submission, approve: true) { dismiss() } } }
                } message: {
                    Text("Every diver will be able to find it. You can't take it down from the app.")
                }
        }
        .controlSize(.large)
        .disabled(env.reviews.isDeciding)
        .padding()
        .background(.bar)
    }
}

/// The submitted pin on satellite, movable so the reviewer can zoom in and
/// see whether it sits in the water.
private struct ReviewPinMap: View {
    let name: String
    let pin: Coordinate

    var body: some View {
        let center = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        NavigationLink {
            Map(initialPosition: .region(MKCoordinateRegion(center: center, latitudinalMeters: 2_000, longitudinalMeters: 2_000))) {
                Marker(name, systemImage: "water.waves", coordinate: center).tint(.orange)
            }
            .mapStyle(.hybrid)
            .navigationTitle("Pin")
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            // Still, with the pin as an overlay: annotations in a scrolling
            // page don't draw until touched (see DiveSiteDetailView).
            Map(initialPosition: .region(MKCoordinateRegion(center: center, latitudinalMeters: 20_000, longitudinalMeters: 20_000)), interactionModes: [])
                .mapStyle(.hybrid)
                .allowsHitTesting(false)
                .overlay {
                    Image(systemName: "water.waves")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.orange, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
                .overlay(alignment: .bottomTrailing) {
                    Label("Zoom In", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .padding(10)
                }
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Map of the pin, opens larger"))
    }
}

/// Why a site isn't published. The diver reads the note, so it is required.
private struct DeclineSiteSheet: View {
    let submission: SiteForReview
    let declined: () -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""

    private var trimmed: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Note to the diver", text: $note, axis: .vertical).lineLimit(3...8)
                } footer: {
                    Text("The diver sees this note, and can fix the site and send it again.")
                }
                if let error = env.reviews.decisionError {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Decline Site")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Decline") {
                        Task {
                            if await env.reviews.decide(submission, approve: false, note: trimmed) {
                                dismiss()
                                declined()
                            }
                        }
                    }
                    .disabled(trimmed.isEmpty || env.reviews.isDeciding)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview("Site") {
    NavigationStack { SiteReviewView(submission: ReviewQueue.sample.sites[0]) }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
}

#Preview("Site missing a pin, dark") {
    NavigationStack { SiteReviewView(submission: SiteForReview(site: DiverSite(name: "Sample Reef (placeholder)"), version: "1")) }
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
        .preferredColorScheme(.dark)
}
