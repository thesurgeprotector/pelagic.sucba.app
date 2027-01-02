import PelagicKit
import UIKit
import UserNotifications

/// Phone notifications about submissions (reviewers) and edits to a diver's
/// sites. SwiftUI has no other way to receive a push token.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var env: AppEnvironment? {
        didSet {
            guard let link = tappedBeforeReady, let env else { return }
            tappedBeforeReady = nil
            env.router.link = link
        }
    }
    /// Where a notification leads that opened the app before its first
    /// screen was there.
    private var tappedBeforeReady: AppLink?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Asks once; iOS remembers the answer.
    func askForAlerts() async {
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if allowed { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// The number on the app's icon (`AppBadge`).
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
        Task { @MainActor in
            await env?.reviews.reload()
            await env?.siteEdits.reload()
        }
        completionHandler([])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        // Older notifications carry no link; they were all about the queue.
        let link = (response.notification.request.content.userInfo["link"] as? String).flatMap(URL.init(string:)).flatMap(AppLink.init(url:)) ?? .review
        MainActor.assumeIsolated {
            if let env { env.router.link = link } else { tappedBeforeReady = link }
        }
        completionHandler()
    }
}
