import PelagicKit
import SwiftUI

/// Tells a reviewer, wherever they are in the app, that a dive site was
/// submitted (Serge, 2026-12-31). Shown until opened or closed; the badge on
/// the Profile button stays until the queue is empty. When the app is closed,
/// `ReviewPush` sends a phone notification instead; tapping it lands here.
struct NewSubmissionAlert: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewing = false
    /// A notification asked for the queue.
    @State private var wantsReview = false

    /// How often an open app looks for new submissions.
    private static let checkEvery: Duration = .seconds(300)

    private var reviews: SubmissionReviews { env.reviews }

    func body(content: Content) -> some View {
        // Above the app, not over it, so it never hides a button.
        VStack(spacing: 0) {
            if !reviews.newSites.isEmpty, !reviewing {
                banner.transition(.move(edge: .top).combined(with: .opacity))
            }
            content
        }
        .background(Color(.systemGroupedBackground))
            .animation(.snappy, value: reviews.newSites.isEmpty)
            .sheet(isPresented: $reviewing) {
                NavigationStack {
                    ReviewSubmissionsView()
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { reviewing = false } } }
                }
            }
            .onChange(of: env.router.link, initial: true) { _, link in
                guard link == .review else { return }
                env.router.link = nil
                wantsReview = true
            }
            // At launch, whether this account reviews is known a little later.
            .onChange(of: wantsReview && reviews.isReviewer, initial: true) { _, open in
                guard open else { return }
                wantsReview = false
                reviewing = true
            }
            .task(id: scenePhase == .active && reviews.isReviewer) {
                guard scenePhase == .active, reviews.isReviewer else { return }
                while (try? await Task.sleep(for: Self.checkEvery)) != nil { await reviews.reload() }
            }
    }

    private var title: String {
        let count = reviews.newSites.count
        return count == 1 ? String(localized: "New dive site to review") : String(localized: "\(count) new dive sites to review")
    }

    private var banner: some View {
        HStack(spacing: 12) {
            Button { reviewing = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(ListFormatter.localizedString(byJoining: reviews.newSites.prefix(3).map(\.site.name)))
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text("Review").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { reviews.markAlerted() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

#Preview("New site") {
    Color(.systemGroupedBackground).modifier(NewSubmissionAlert())
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
}

#Preview("New site, dark") {
    Color(.systemGroupedBackground).modifier(NewSubmissionAlert())
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
        .preferredColorScheme(.dark)
}
