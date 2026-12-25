import SwiftUI
import WidgetKit
import PelagicKit

/// Keeps the widgets' snapshot in step with the log, gear and settings.
struct WidgetUpdates: ViewModifier {
    let env: AppEnvironment

    /// Everything the snapshot is made from.
    private struct Inputs: Equatable {
        var revision: Int
        var units: UnitPreferences
        var dateTime: DateTimePreferences
        var gear: GearAutomationSettings
        var gearReminders: Bool
        var diveNumbers: Bool
    }

    private var inputs: Inputs {
        Inputs(
            revision: env.dives.revision,
            units: env.preferences.units,
            dateTime: env.preferences.dateTime,
            gear: env.preferences.gear,
            gearReminders: env.entitlements.access(to: .gearMaintenance).canEdit,
            diveNumbers: env.preferences.logAutomation.diveNumbers
        )
    }

    func body(content: Content) -> some View {
        content.onChange(of: inputs, initial: true) { _, inputs in write(inputs) }
    }

    private func write(_ inputs: Inputs) {
        guard let file = WidgetSnapshotFile(bundleIdentifier: Bundle.main.bundleIdentifier),
              let dives = try? env.dives.allDives() else { return }
        let snapshot = WidgetSnapshot(
            dives: dives,
            numbers: (try? env.dives.numbers(automatic: inputs.diveNumbers)) ?? [:],
            gearItems: inputs.gearReminders ? (try? env.dives.lockerItems()) ?? [] : nil,
            gearSettings: inputs.gear,
            plans: (try? env.dives.divePlans()) ?? [],
            units: inputs.units,
            dateTime: inputs.dateTime
        )
        if (try? file.write(snapshot)) == true { WidgetCenter.shared.reloadAllTimelines() }
    }
}
