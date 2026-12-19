import SwiftUI
import PelagicKit

/// Dive numbering, units, and date and time format.
struct LogbookSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var startingNumber = DiveNumbering.defaultStartingNumber
    @State private var confirmingReset = false
    @State private var errorMessage: String?

    var body: some View {
        @Bindable var preferences = env.preferences
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $preferences.mapLayers.appearance) {
                        ForEach(GlobeAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Label("Globe Look", systemImage: preferences.mapLayers.appearance == .night ? "moon.stars" : "sun.max")
                    }
                    Picker(selection: $preferences.mapLayers.start) {
                        ForEach(GlobeStart.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Label("Globe Starts On", systemImage: "globe")
                    }
                } header: {
                    Text("Globe")
                } footer: {
                    Text("Day shows the map in daylight everywhere. Night shows satellite imagery with the real day and night.")
                }

                Section {
                    Stepper(value: $startingNumber, in: 0...99_999) {
                        LabeledContent("First dive number") {
                            TextField("1", value: $startingNumber, format: .number.grouping(.never))
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 90)
                        }
                    }
                    Button("Number every dive automatically") { confirmingReset = true }
                } header: {
                    Text("Dive Numbers")
                } footer: {
                    Text("Coming from another logbook? Set the number of your first dive here and every dive renumbers to match.")
                }

                Section {
                    Picker("Depth and distance", selection: $preferences.units.depth) {
                        Text("Meters").tag(UnitPreferences.DistanceSystem.metric)
                        Text("Feet").tag(UnitPreferences.DistanceSystem.imperial)
                    }
                    Picker("Temperature", selection: $preferences.units.temperature) {
                        Text(verbatim: "°C").tag(UnitPreferences.TemperatureUnit.celsius)
                        Text(verbatim: "°F").tag(UnitPreferences.TemperatureUnit.fahrenheit)
                    }
                    Picker("Tank pressure", selection: $preferences.units.pressure) {
                        Text(verbatim: "bar").tag(UnitPreferences.PressureUnit.bar)
                        Text(verbatim: "psi").tag(UnitPreferences.PressureUnit.psi)
                    }
                    Picker("Weight", selection: $preferences.units.weight) {
                        Text(verbatim: "kg").tag(UnitPreferences.WeightUnit.kilograms)
                        Text(verbatim: "lb").tag(UnitPreferences.WeightUnit.pounds)
                    }
                    Picker("Gas volume", selection: $preferences.units.volume) {
                        Text("Liters").tag(UnitPreferences.VolumeUnit.liters)
                        Text("Cubic feet").tag(UnitPreferences.VolumeUnit.cubicFeet)
                    }
                    Button("Use All Metric") { preferences.units = .metric }
                        .disabled(preferences.units == .metric)
                    Button("Use All Imperial") { preferences.units = .imperial }
                        .disabled(preferences.units == .imperial)
                } header: {
                    Text("Units")
                } footer: {
                    Text("Dives are saved in metric, so switching units never changes your data.")
                }

                Section {
                    Picker("Clock", selection: $preferences.dateTime.clock) {
                        Text("Phone Setting").tag(DateTimePreferences.Clock.system)
                        Text("12-hour").tag(DateTimePreferences.Clock.twelveHour)
                        Text("24-hour").tag(DateTimePreferences.Clock.twentyFourHour)
                    }
                    Picker("Date format", selection: $preferences.dateTime.dateOrder) {
                        Text("Phone Setting").tag(DateTimePreferences.DateOrder.system)
                        ForEach([DateTimePreferences.DateOrder.dayMonthYear, .monthDayYear, .yearMonthDay], id: \.self) { order in
                            Text(verbatim: DateTimePreferences(dateOrder: order).date(Self.sampleDate, timeZone: .current)).tag(order)
                        }
                    }
                    Picker("First day of week", selection: $preferences.firstWeekday) {
                        Text("Phone Setting").tag(FirstWeekday.system)
                        Text("Sunday").tag(FirstWeekday.sunday)
                        Text("Monday").tag(FirstWeekday.monday)
                        Text("Saturday").tag(FirstWeekday.saturday)
                    }
                    LabeledContent("Example", value: preferences.dateTime.dateAndTime(Self.sampleDate, timeZone: .current))
                } header: {
                    Text("Date and Time")
                } footer: {
                    Text("Dive times always show in the time zone where you dived.")
                }

                Section {
                    NavigationLink("New Dive Defaults") {
                        NewDiveDefaultsView(defaults: $preferences.logging, units: preferences.units)
                    }
                } footer: {
                    Text("Dive type, water, tank, gas and safety stop that every new dive starts with.")
                }

                Section {
                    NavigationLink("Dive Page") {
                        DivePageSettingsView(layout: $preferences.divePage)
                    }
                } footer: {
                    Text("Choose the order of the cards on each dive and the numbers in the stat cards.")
                }

                ConditionsSettingsSection()

                Section {
                    NavigationLink("Automatic Details") { AutomationSettingsView() }
                } footer: {
                    Text("Dive numbers, surface interval, gas and SAC, night and early morning tags, moon, tide and likely species. Switch each on or off.")
                }

                Section {
                    NavigationLink("Backup and Restore") { BackupView() }
                } footer: {
                    Text("Save all your dives and gear in one file, or move them to a new device.")
                }

                Section {
                    Picker("Highlight ascents faster than", selection: $preferences.ascentRateLimitMetersPerMinute) {
                        ForEach(Self.ascentLimits(for: preferences.units, including: preferences.ascentRateLimitMetersPerMinute), id: \.self) { limit in
                            Text(verbatim: Formatting.rate(limit, preferences.units)).tag(limit)
                        }
                    }
                } header: {
                    Text("Profile Chart")
                } footer: {
                    Text("The dive profile colors faster ascents. Training agencies commonly teach about 9 to 10 m (30 ft) a minute; follow your own training and computer.")
                }

                Section("Appearance") {
                    Picker("Appearance", selection: $preferences.appearance) {
                        Text("Phone Setting").tag(AppAppearance.system)
                        Text("Light").tag(AppAppearance.light)
                        Text("Dark").tag(AppAppearance.dark)
                    }
                    .pickerStyle(.segmented)
                }

                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { startingNumber = env.dives.startingNumber }
            .onChange(of: startingNumber) { _, newValue in
                guard newValue != env.dives.startingNumber else { return }
                perform { try env.dives.setStartingNumber(newValue) }
            }
            .confirmationDialog("Number every dive automatically?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Clear Typed Numbers", role: .destructive) {
                    perform { try env.dives.clearManualNumbers() }
                }
            } message: {
                Text("Numbers you typed on single dives are cleared, and every dive counts on from the first dive number.")
            }
        }
    }

    /// Ascent highlight choices in m/min: round numbers in the diver's
    /// depth unit, plus the saved value if it is not one of them.
    private static func ascentLimits(for units: UnitPreferences, including current: Double) -> [Double] {
        let round: [Double] = units.depth == .metric
            ? [6, 9, 10, 12, 18]
            : [20, 30, 40, 60].map(UnitConversion.meters(fromFeet:))
        let hasCurrent = round.contains { abs($0 - current) < 0.001 }
        return (hasCurrent ? round : round + [current]).sorted()
    }

    /// 5 December, mid-afternoon, so day and month can't be mixed up.
    private static let sampleDate = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 14, minute: 7)) ?? .now

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview("Settings") {
    LogbookSettingsView().environment(AppEnvironment.preview())
}

#Preview("Settings, dark") {
    LogbookSettingsView().environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}
