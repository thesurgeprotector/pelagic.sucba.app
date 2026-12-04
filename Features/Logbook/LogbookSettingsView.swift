import SwiftUI
import PelagicKit

/// Dive numbering and units.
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

                Section("Units") {
                    Picker("Depth, temperature, weight", selection: $preferences.units.system) {
                        Text("Metric").tag(UnitPreferences.DistanceSystem.metric)
                        Text("Imperial").tag(UnitPreferences.DistanceSystem.imperial)
                    }
                    Picker("Tank pressure", selection: $preferences.units.pressure) {
                        Text("bar").tag(UnitPreferences.PressureUnit.bar)
                        Text("psi").tag(UnitPreferences.PressureUnit.psi)
                    }
                }

                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Logbook")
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
