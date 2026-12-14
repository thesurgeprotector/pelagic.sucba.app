import SwiftUI
import PelagicKit

/// Settings for looking up weather and sea conditions (Pro): the auto-fill
/// switch and "Fill conditions for past dives".
struct ConditionsSettingsSection: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        @Bindable var preferences = env.preferences
        let canEdit = env.entitlements.access(to: .conditions).canEdit
        Section {
            Toggle("Fill in conditions automatically", isOn: $preferences.autoFillConditions)
                .disabled(!canEdit)
            FillPastDivesRow(progress: env.conditions.progress, enabled: canEdit) {
                env.conditions.fillPastDives()
            }
        } header: {
            Text("Weather and Sea Conditions")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if canEdit {
                    Text("Uses each dive's pin or site and the middle of the dive to look up air and sea temperature, weather, wind, waves, swell and current. Only empty fields are filled; anything you type stays. Needs a connection; dives logged offline are filled on their next save.")
                } else {
                    Text("Looking up conditions is part of \(Brand.proName). Conditions already on your dives stay visible.")
                }
                Link(OpenMeteo.attribution, destination: OpenMeteo.homepage)
            }
        }
    }
}

private struct FillPastDivesRow: View {
    let progress: ConditionsService.Progress
    let enabled: Bool
    let start: () -> Void

    var body: some View {
        switch progress {
        case .running(let done, let total):
            HStack {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text("\(done) of \(total)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        case .idle:
            button
        case .finished(let filled, let noLocation, let failed):
            button
            VStack(alignment: .leading, spacing: 2) {
                Text("Filled \(filled) dives.")
                if noLocation > 0 { Text("\(noLocation) dives have no pin or site, so they were skipped.") }
                if failed > 0 { Text("\(failed) couldn't be looked up. Check your connection and try again.") }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private var button: some View {
        Button("Fill Conditions for Past Dives", action: start)
            .disabled(!enabled)
    }
}

#Preview("Pro") {
    NavigationStack { Form { ConditionsSettingsSection() } }
        .environment(AppEnvironment.preview())
}

#Preview("Free, dark") {
    NavigationStack { Form { ConditionsSettingsSection() } }
        .environment(AppEnvironment.preview(tier: .free))
        .preferredColorScheme(.dark)
}
