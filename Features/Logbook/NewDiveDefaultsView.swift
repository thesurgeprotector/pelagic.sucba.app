import SwiftUI
import PelagicKit

/// What every new dive starts with. Copy Last Dive and the most-used
/// suggestions still work on top of these.
struct NewDiveDefaultsView: View {
    @Binding var defaults: LoggingDefaults
    let units: UnitPreferences

    private enum GasChoice: Hashable { case notSet, air, nitrox }

    var body: some View {
        Form {
            Section {
                DiveTypePicker(selection: $defaults.diveTypes, suggested: [])
                Picker("Water", selection: $defaults.water) {
                    Text("Most Used").tag(WaterType?.none)
                    ForEach(WaterType.allCases, id: \.self) { water in
                        Text(Labels.water(water)).tag(Optional(water))
                    }
                }
            } footer: {
                Text("Most Used follows your past dives, and salt water until you have some.")
            }

            Section("Gas") {
                Picker("Tank", selection: $defaults.tankPresetID) {
                    Text("Not Set").tag(String?.none)
                    ForEach(TankPreset.all) { preset in
                        Text(preset.name).tag(Optional(preset.id))
                    }
                }
                Picker("Gas", selection: gasChoice) {
                    Text("Not Set").tag(GasChoice.notSet)
                    Text("Air").tag(GasChoice.air)
                    Text("Nitrox (EAN)").tag(GasChoice.nitrox)
                }
                .pickerStyle(.segmented)
                if gasChoice.wrappedValue == .nitrox {
                    NumberField(title: "Oxygen", value: oxygenPercent, suffix: "%", placeholder: "32", fractionDigits: 0)
                }
            }

            Section {
                Toggle("Log a safety stop on new dives", isOn: $defaults.logsSafetyStop)
                MeasureField(title: "Stop depth", value: stopDepth, kind: .length, units: units)
                MinutesField(title: "Stop time", seconds: stopTime)
                if defaults.safetyStop != nil {
                    Button("Use the Standard Stop") { defaults.safetyStop = nil }
                }
            } header: {
                Text("Safety Stop")
            } footer: {
                Text("The standard stop is 3 minutes at 5 m (15 ft).")
            }
        }
        .navigationTitle("New Dive Defaults")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var gasChoice: Binding<GasChoice> {
        Binding(
            get: {
                guard let gas = defaults.gas else { return .notSet }
                return gas.kind == .air ? .air : .nitrox
            },
            set: { choice in
                switch choice {
                case .notSet: defaults.gas = nil
                case .air: defaults.gas = .air
                case .nitrox: if defaults.gas?.kind != .nitrox { defaults.gas = .nitrox(32) }
                }
            }
        )
    }

    private var oxygenPercent: Binding<Double?> {
        Binding(
            get: { defaults.gas.map { $0.oxygen * 100 } },
            set: { if let value = $0 { defaults.gas = .nitrox(min(100, max(21, value))) } }
        )
    }

    private var stopDepth: Binding<Double?> {
        Binding(
            get: { defaults.safetyStop(for: units).depthMeters },
            set: { if let value = $0 { defaults.safetyStop = SafetyStop(depthMeters: value, durationSeconds: defaults.safetyStop(for: units).durationSeconds) } }
        )
    }

    private var stopTime: Binding<TimeInterval?> {
        Binding(
            get: { defaults.safetyStop(for: units).durationSeconds },
            set: { if let value = $0 { defaults.safetyStop = SafetyStop(depthMeters: defaults.safetyStop(for: units).depthMeters, durationSeconds: value) } }
        )
    }
}

#Preview("Defaults") {
    @Previewable @State var defaults = LoggingDefaults()
    NavigationStack { NewDiveDefaultsView(defaults: $defaults, units: .metric) }
}

#Preview("Defaults set, dark") {
    @Previewable @State var defaults = LoggingDefaults(diveTypes: [.boat, .reef], water: .salt, gas: .nitrox(32), tankPresetID: "al80", logsSafetyStop: true)
    NavigationStack { NewDiveDefaultsView(defaults: $defaults, units: .imperial) }
        .preferredColorScheme(.dark)
}
