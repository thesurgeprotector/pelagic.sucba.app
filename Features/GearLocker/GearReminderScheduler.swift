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
        await requestPermission()
    }

    /// Asks for permission if the diver hasn't been asked yet.
    static func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Reschedules from the app's current gear, profile and settings.
    @MainActor
    static func reschedule(env: AppEnvironment) {
        // Gear reminders are Pro; certification expiry is free.
        let items = env.entitlements.access(to: .gearMaintenance).canEdit ? (try? env.dives.lockerItems()) ?? [] : []
        reschedule(items: items, certifications: env.diver.profile.certifications, settings: env.preferences.gear)
    }

    /// Replaces every scheduled gear notification with the current set,
    /// following the alert settings: service and warranty dates, tank
    /// inspection and hydro test dates, and certification expiry.
    static func reschedule(items: [GearLockerItem], certifications: [Certification] = [], settings: GearAutomationSettings = .init()) {
        var upcoming = GearAlerts.upcomingDates(items: items, settings: settings).map { (id: $0.id, name: $0.item.name, title: $0.title, date: $0.date) }
        if settings.certificationAlerts {
            for cert in certifications {
                guard let end = cert.expiresOn, end > .now else { continue }
                upcoming.append((id: "cert-\(cert.id.uuidString)", name: cert.course.displayName, title: String(localized: "Certification expires"), date: end))
            }
            upcoming.sort { $0.date < $1.date }
        }
        let entries = upcoming
        Task {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            guard await center.notificationSettings().authorizationStatus == .authorized else { return }
            let calendar = Calendar.current
            // iOS keeps at most 64 pending notifications per app.
            for entry in entries.prefix(30) {
                for (suffix, date) in [("soon", calendar.date(byAdding: .day, value: -leadDays, to: entry.date)), ("due", entry.date)] {
                    guard let date, date > .now else { continue }
                    var parts = calendar.dateComponents([.year, .month, .day], from: date)
                    parts.hour = 9
                    let content = UNMutableNotificationContent()
                    content.title = entry.name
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
