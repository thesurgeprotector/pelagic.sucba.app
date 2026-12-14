import SwiftUI
import PelagicKit

/// Settings > Automatic Details: one switch for each detail the app works
/// out for a dive. Switching one off never deletes anything typed.
struct AutomationSettingsView: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        @Bindable var preferences = env.preferences
        let isPro = env.entitlements.access(to: .conditions).canEdit
        Form {
            Section {
                Toggle("Dive numbers", isOn: $preferences.logAutomation.diveNumbers)
                Toggle("Surface interval", isOn: $preferences.logAutomation.surfaceInterval)
            } header: {
                Text("From Your Previous Dive")
            } footer: {
                Text("Numbers dives in date order from your first dive number, and works out the time since your last dive. Off: only numbers and intervals you type are shown.")
            }

            Section {
                Toggle("Gas used and SAC", isOn: $preferences.logAutomation.gasConsumption)
            } footer: {
                Text("Works out the gas you breathed, your SAC and RMV from the tank size, start and end pressure, dive time and average depth.")
            }

            Section {
                Toggle("Night and early morning tags", isOn: $preferences.logAutomation.sunTags)
                Toggle("Moon phase", isOn: $preferences.logAutomation.moonPhase)
                Toggle("Tide stage", isOn: $preferences.logAutomation.tideStage)
            } header: {
                Text("Sun, Moon and Tide")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Uses the dive's pin or site, in the site's own time zone. A dive entered after sunset, up to 3 hours before sunrise, is tagged Night; from 3 hours before sunrise until sunrise, Early Morning. Remove a tag and it stays removed unless you change the dive's time or place.")
                    Text("Tide stage (rising, falling, high or low) comes with the weather and sea lookup, from about 2022 on.")
                    if !isPro {
                        Text("Sunrise, sunset, moon and tide on the dive page are part of \(Brand.proName). Tags are free.")
                    }
                }
            }

            Section {
                Toggle("Likely species", isOn: $preferences.logAutomation.likelySpecies)
            } footer: {
                Text("Shows the top 10 species likely at the dive's place in its month on the dive page, then possible ones. Tap one to add it; the next one moves up.")
            }
        }
        .navigationTitle("Automatic Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Automatic details") {
    NavigationStack { AutomationSettingsView() }
        .environment(AppEnvironment.preview())
}

#Preview("Free, dark") {
    NavigationStack { AutomationSettingsView() }
        .environment(AppEnvironment.preview(tier: .free))
        .preferredColorScheme(.dark)
}
