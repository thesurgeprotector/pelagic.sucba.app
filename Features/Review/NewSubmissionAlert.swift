import PelagicKit
import SwiftUI

/// Tells a reviewer, wherever they are in the app, that a dive site was
/// submitted (Serge, 2026-12-31). Shown until opened or closed; the badge on
/// the Profile button stays until the queue is empty. Phone notifications
/// come later: they need the paid Apple account.
struct NewSubmissionAlert: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewing = false

    /// How often an open app looks for new submissions.
    private static let checkEvery: Duration = .seconds(300)

    private var reviews: SubmissionReviews { env.reviews }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if !reviews.newSites.isEmpty, !reviewing {
                    banner.transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: reviews.newSites.isEmpty)
            .sheet(isPresented: $reviewing) {
                NavigationStack {
                    ReviewSubmissionsView()
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { reviewing = false } } }
                }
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
                    Image(systemName: "mappin.circle.fill").font(.title2).foregroundStyle(.orange)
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
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .padding(.horizontal, 12)
        .padding(.top, 4)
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
