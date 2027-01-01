#if DEBUG
import PelagicKit
import SwiftUI

/// Opens one submission screen with placeholder data, to check it in the
/// simulator without an account: `-submissionProbe form`, `new`, `alert`,
/// `queue` or `review`. Add `-probeBottom YES` to open `review` at its end (forms ignore it).
struct SubmissionDebugProbe: View {
    enum Screen: String { case form, new, alert, queue, review }
    let screen: Screen
    @State private var env = AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample))

    static func fromLaunchArguments() -> SubmissionDebugProbe? {
        UserDefaults.standard.string(forKey: "submissionProbe").flatMap(Screen.init(rawValue:)).map { SubmissionDebugProbe(screen: $0) }
    }

    var body: some View {
        Group {
            switch screen {
            case .form: DiverSiteEditor(site: DiverSite.samples[1])
            case .new: DiverSiteEditor(site: DiverSite(submission: SiteSubmission(credit: .anonymous)))
            case .alert: MainTabView()
            case .queue: NavigationStack { ReviewSubmissionsView() }
            case .review: NavigationStack { SiteReviewView(submission: ReviewQueue.sample.sites[0]) }
            }
        }
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "probeBottom") ? .bottom : nil)
        .environment(env)
        .environment(env.entitlements)
    }
}
#endif
