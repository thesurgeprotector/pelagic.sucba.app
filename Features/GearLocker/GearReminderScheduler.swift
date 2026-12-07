import Foundation
import UserNotifications
import PelagicKit

/// Local notifications for dated gear reminders (service due, warranty
/// ending): one at 9 AM two weeks before, and one on the day. Dive-count
/// reminders show in the Gear Locker instead, since they depend on dives
/// not yet logged.
enum GearReminderScheduler {
    static let leadDays = 14
    private static let prefix = "gear."

    /// Asks for permission the first time gear with a dated reminder is
    /// saved.
    static func requestPermissionIfNeeded(for item: GearLockerItem) async {
        guard !GearMaintenance.upcomingDates(items: [item]).isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Replaces every scheduled gear notification with the current set.
    static func reschedule(items: [GearLockerItem]) {
        let upcoming = GearMaintenance.upcomingDates(items: items)
        Task {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            guard await center.notificationSettings().authorizationStatus == .authorized else { return }
            let calendar = Calendar.current
            // iOS keeps at most 64 pending notifications per app.
            for entry in upcoming.prefix(30) {
                for (suffix, date) in [("soon", calendar.date(byAdding: .day, value: -leadDays, to: entry.date)), ("due", entry.date)] {
                    guard let date, date > .now else { continue }
                    var parts = calendar.dateComponents([.year, .month, .day], from: date)
                    parts.hour = 9
                    let content = UNMutableNotificationContent()
                    content.title = entry.item.name
                    content.body = suffix == "soon"
                        ? String(localized: "\(entry.title) in 2 weeks")
                        : String(localized: "\(entry.title) is due today")
                    content.sound = .default
                    let request = UNNotificationRequest(identifier: "\(prefix)\(entry.id).\(suffix)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                    try? await center.add(request)
                }
            }
        }
    }
}
