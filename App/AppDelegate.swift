import PelagicKit
import UIKit
import UserNotifications

/// Phone notifications about new submissions, for reviewers. SwiftUI has no
/// other way to receive a push token.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var env: AppEnvironment? {
        didSet {
            guard tappedBeforeReady, let env else { return }
            tappedBeforeReady = false
            env.router.link = .review
        }
    }
    /// A notification opened the app before its first screen was there.
    private var tappedBeforeReady = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Asks once; iOS remembers the answer.
    func askForReviewAlerts() async {
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if allowed { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// The number on the app's icon: dive sites waiting for review.
    static func showBadge(_ count: Int) async {
        try? await UNUserNotificationCenter.current().setBadgeCount(count)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        #if DEBUG
        let environment = PushEnvironment.sandbox
        #else
        let environment = PushEnvironment.production
        #endif
        Task { await env?.reviewPush.received(token: deviceToken, environment: environment) }
    }

    // iOS calls these on the main thread and wants the answer there, which the
    // async versions don't promise.

    /// The app is open: its own alert shows instead.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in await env?.reviews.reload() }
        completionHandler([])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        MainActor.assumeIsolated {
            if let env { env.router.link = .review } else { tappedBeforeReady = true }
        }
        completionHandler()
    }
}
