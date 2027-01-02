import PelagicKit
import SwiftUI

/// Tells a reviewer, wherever they are in the app, that a dive site was
/// submitted (Serge, 2026-12-31) or a diver rejected an edit, and a diver
/// that the team edited their site. Shown until opened or closed; the dot on
/// the Profile button stays until nothing waits. When the app is closed, the
/// server sends a phone notification instead; tapping it lands here.
struct NewSubmissionAlert: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewing = false
    @State private var showingEdits = false
    /// A notification asked for the queue.
    @State private var wantsReview = false

    /// How often an open app looks for new submissions.
    private static let checkEvery: Duration = .seconds(300)

    private var reviews: SubmissionReviews { env.reviews }

    func body(content: Content) -> some View {
        // Above the app, not over it, so it never hides a button.
        VStack(spacing: 0) {
            if hasNewReviews, !reviewing {
                banner(title: reviewTitle, names: reviews.newSites.map(\.site.name) + reviews.newEdits.map(\.edited.name), button: "Review",
                       open: { reviewing = true }, close: reviews.markAlerted)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if !env.siteEdits.new.isEmpty, !showingEdits {
                banner(title: editsTitle, names: env.siteEdits.new.map(\.edited.name), button: "See Changes",
                       open: { showingEdits = true }, close: env.siteEdits.markAlerted)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            content
        }
        .background(Color(.systemGroupedBackground))
            .animation(.snappy, value: hasNewReviews)
            .animation(.snappy, value: env.siteEdits.new.isEmpty)
            .sheet(isPresented: $showingEdits) {
                NavigationStack {
                    SiteEditsView()
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingEdits = false } } }
                }
            }
            .sheet(isPresented: $reviewing) {
                NavigationStack {
                    ReviewSubmissionsView()
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { reviewing = false } } }
                }
            }
            .onChange(of: env.router.link, initial: true) { _, link in
                switch link {
                case .review: wantsReview = true
                case .siteEdits: showingEdits = true
                default: return
                }
                env.router.link = nil
            }
            // At launch, whether this account reviews is known a little later.
            .onChange(of: wantsReview && reviews.isReviewer, initial: true) { _, open in
                guard open else { return }
                wantsReview = false
                reviewing = true
            }
            .task(id: scenePhase == .active && env.auth.account != nil) {
                guard scenePhase == .active, env.auth.account != nil else { return }
                while (try? await Task.sleep(for: Self.checkEvery)) != nil {
                    if reviews.isReviewer { await reviews.reload() }
                    await env.siteEdits.reload()
                }
            }
    }

    private var hasNewReviews: Bool { !reviews.newSites.isEmpty || !reviews.newEdits.isEmpty }

    private var editsTitle: String {
        let count = env.siteEdits.new.count
        return count == 1 ? String(localized: "Your dive site was edited") : String(localized: "\(count) of your dive sites were edited")
    }

    private var reviewTitle: String {
        let count = reviews.newSites.count
        if count == 0 { return String(localized: "A diver rejected your edits") }
        return count == 1 ? String(localized: "New dive site to review") : String(localized: "\(count) new dive sites to review")
    }

    private func banner(title: String, names: [String], button: LocalizedStringKey, open: @escaping () -> Void, close: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(ListFormatter.localizedString(byJoining: Array(names.prefix(3))))
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(button).font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: close) {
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

#Preview("Your site was edited") {
    Color(.systemGroupedBackground).modifier(NewSubmissionAlert())
        .environment(AppEnvironment.preview(siteEdits: SiteEditsStore(preview: SiteEdit.samples)))
}

#Preview("New site, dark") {
    Color(.systemGroupedBackground).modifier(NewSubmissionAlert())
        .environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
        .preferredColorScheme(.dark)
}
