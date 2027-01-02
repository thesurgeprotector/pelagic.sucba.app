#if DEBUG
import PelagicKit
import SwiftUI

/// Opens one submission screen with placeholder data, to check it in the
/// simulator without an account: `-submissionProbe form`, `new`, `alert`,
/// `queue`, `review`, `edited` (a review with edits), `editing`, `rejected`,
/// `edits`, `edit` or `editAlert` (the diver's side). Add `-probeBottom YES` to open `review` at its end (forms ignore it).
struct SubmissionDebugProbe: View {
    enum Screen: String { case form, new, alert, queue, review, edited, editing, rejected, edits, edit, editAlert }
    let screen: Screen
    @State private var env: AppEnvironment

    private init(screen: Screen) {
        self.screen = screen
        let reviews = SubmissionReviews(previewQueue: .sample)
        if screen == .edited {
            var fields = SiteEdit.samples[0].edited
            fields.details.summary = "Placeholder description, made longer by the reviewer."
            reviews.setDraft(fields, for: ReviewQueue.sample.sites[0])
        }
        _env = State(initialValue: screen == .editAlert
            ? AppEnvironment.preview(siteEdits: SiteEditsStore(preview: SiteEdit.samples))
            : AppEnvironment.preview(reviews: reviews, siteEdits: SiteEditsStore(preview: SiteEdit.samples)))
    }

    static func fromLaunchArguments() -> SubmissionDebugProbe? {
        UserDefaults.standard.string(forKey: "submissionProbe").flatMap(Screen.init(rawValue:)).map { SubmissionDebugProbe(screen: $0) }
    }

    var body: some View {
        Group {
            switch screen {
            case .form: DiverSiteEditor(site: DiverSite.samples[1])
            case .new: DiverSiteEditor(site: DiverSite(submission: SiteSubmission(credit: .anonymous)))
            case .alert, .editAlert: MainTabView()
            case .queue: NavigationStack { ReviewSubmissionsView() }
            case .review, .edited: NavigationStack { SiteReviewView(submission: ReviewQueue.sample.sites[0]) }
            case .editing: DiverSiteEditor(reviewing: DiverSite.samples[1]) { _ in }
            case .rejected: NavigationStack { RejectedEditView(edit: SiteEdit.samples[2]) }
            case .edits: NavigationStack { SiteEditsView() }
            case .edit: NavigationStack { SiteEditView(id: SiteEdit.samples[0].id) }
            }
        }
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "probeBottom") ? .bottom : nil)
        .environment(env)
        .environment(env.entitlements)
    }
}
#endif
