import SwiftUI
import PelagicKit

/// Gear Locker settings (Serge, 2026-12-14): the default kit new dives
/// start with, saved kits, weight suggestions, which alerts show, and
/// usage stats.
struct GearSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var locker: [GearLockerItem] = []
    @State private var dives: [DiveLog] = []
    @State private var editingKit: SavedKit?
    @State private var loadError: String?

    /// Kits are free with the locker (Serge chose a free locker, 2026-12-15).
    private let canEditKits = true
    private var maintenance: FeatureAccess { env.entitlements.access(to: .gearMaintenance) }

    var body: some View {
        @Bindable var preferences = env.preferences
        NavigationStack {
            Form {
                Section {
                    Picker("New dives start with", selection: $preferences.gear.kitMode) {
                        Text("No gear").tag(GearAutomationSettings.KitMode.off)
                        Text("Last dive's gear").tag(GearAutomationSettings.KitMode.lastDive)
                        Text("Gear used at the site").tag(GearAutomationSettings.KitMode.perSite)
                        Text("A kit I choose").tag(GearAutomationSettings.KitMode.chosenKit)
                    }
                    if preferences.gear.kitMode == .chosenKit {
                        Picker("Kit", selection: $preferences.gear.activeKitID) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(preferences.gear.kits) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        Toggle("Only until a date", isOn: untilBinding.animation())
                        if let until = preferences.gear.activeKitUntil {
                            DatePicker("Use until", selection: Binding(get: { until }, set: { preferences.gear.activeKitUntil = $0 }), displayedComponents: .date)
                        }
                    }
                } header: {
                    Text("Default Kit")
                } footer: {
                    Text(kitFooter(preferences.gear))
                }

                Section {
                    ForEach(preferences.gear.kits) { kit in
                        Button { editingKit = kit } label: {
                            LabeledContent(kit.name, value: KitSummary.text(kit.gear, locker: locker, units: env.preferences.units))
                        }
                        .foregroundStyle(.primary)
                        .disabled(!canEditKits)
                    }
                    .onDelete { offsets in
                        let removed = offsets.map { preferences.gear.kits[$0].id }
                        preferences.gear.kits.remove(atOffsets: offsets)
                        if let active = preferences.gear.activeKitID, removed.contains(active) { preferences.gear.activeKitID = nil }
                    }
                    .deleteDisabled(!canEditKits)
                    if canEditKits {
                        Button("New Kit", systemImage: "plus") { editingKit = SavedKit(name: "", gear: DiveGear()) }
                        if let last = GearDefaults.startingGear(on: .now, history: dives, settings: GearAutomationSettings(kitMode: .lastDive), locker: locker) {
                            Button("New Kit from Last Dive", systemImage: "doc.on.doc") { editingKit = SavedKit(name: "", gear: last.gear) }
                        }
                    }
                } header: {
                    Text("My Kits")
                } footer: {
                    if canEditKits {
                        Text("A kit is the gear, suit and weight you take together, like \"Cold water\" or a trip's travel gear.")
                    } else {
                        Text("Saved kits are part of \(Brand.proName). Kits you saved stay here and still fill new dives.")
                    }
                }

                Section {
                    Toggle("Suggest weight on new dives", isOn: $preferences.gear.suggestsWeight)
                    MeasureField(title: "My body weight", value: $preferences.gear.bodyWeightKilograms, kind: .weight, units: env.preferences.units)
                    NavigationLink("Weight Calculator") { WeightCalculatorView(setup: .init(), history: dives) }
                } header: {
                    Text("Weight")
                } footer: {
                    Text("Suggestions come from your own dives in the same suit and tank, corrected for salt or fresh water. Your body weight stays on this phone and is only used for the calculator.")
                }

                Section {
                    Group {
                        Toggle("Service and warranty reminders", isOn: $preferences.gear.serviceReminders)
                        Toggle("Tank inspection and hydro test", isOn: $preferences.gear.tankAlerts)
                    }
                    .disabled(!maintenance.canEdit)
                    Toggle("Certification expiry", isOn: $preferences.gear.certificationAlerts)
                } header: {
                    Text("Alerts")
                } footer: {
                    if maintenance.canEdit {
                        Text("Shown under Needs Attention and as notifications. Turning one off hides the alert only; each item still shows its status.")
                    } else {
                        Text("Service, warranty and tank alerts are part of \(Brand.proName). Certification expiry alerts are free.")
                    }
                }

                Section {
                    Toggle("Usage stats on each item", isOn: $preferences.gear.showsUsageStats)
                } footer: {
                    Text("Dives, hours underwater, deepest dive and last use.")
                }

                if let loadError {
                    Section { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Gear Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editingKit) { kit in
                KitEditor(kit: kit, locker: locker, units: env.preferences.units) { saved in
                    if let index = preferences.gear.kits.firstIndex(where: { $0.id == saved.id }) {
                        preferences.gear.kits[index] = saved
                    } else {
                        preferences.gear.kits.append(saved)
                    }
                }
            }
            .onChange(of: env.preferences.gear) { _, _ in GearReminderScheduler.reschedule(env: env) }
            .task {
                do {
                    locker = try env.dives.lockerItems()
                    dives = try env.dives.allDives()
                } catch {
                    loadError = error.localizedDescription
                }
            }
        }
    }

    private var untilBinding: Binding<Bool> {
        Binding(
            get: { env.preferences.gear.activeKitUntil != nil },
            set: { env.preferences.gear.activeKitUntil = $0 ? Calendar.current.date(byAdding: .day, value: 7, to: .now) : nil }
        )
    }

    private func kitFooter(_ settings: GearAutomationSettings) -> String {
        switch settings.kitMode {
        case .off: String(localized: "New dives start with no gear. You can still tap Copy Last Dive.")
        case .lastDive: String(localized: "New dives start with the gear, suit and weight from your last dive.")
        case .perSite: String(localized: "New dives start with your last dive's gear. When you pick a site you've dived before, the gear you used there takes its place.")
        case .chosenKit: String(localized: "Good for a trip: every new dive starts with this kit. After the end date, new dives go back to your last dive's gear.")
        }
    }
}

/// One line about a kit: weight, suit and how many items.
enum KitSummary {
    static func text(_ gear: DiveGear, locker: [GearLockerItem], units: UnitPreferences) -> String {
        var parts: [String] = []
        let count = gear.lockerItemIDs.filter { id in locker.contains { $0.id == id } }.count
        if count > 0 { parts.append(String(localized: "^[\(count) item](inflect: true)")) }
        if let suit = gear.suit { parts.append(Labels.suit(suit, units: units)) }
        if let kg = gear.weightKilograms { parts.append(Formatting.measure(kg, .weight, units)) }
        return parts.joined(separator: " · ")
    }
}

/// A saved kit: its name, weight, suit and locker items.
struct KitEditor: View {
    @Environment(\.dismiss) private var dismiss
    let locker: [GearLockerItem]
    let units: UnitPreferences
    let onSave: (SavedKit) -> Void
    @State private var kit: SavedKit

    init(kit: SavedKit, locker: [GearLockerItem], units: UnitPreferences, onSave: @escaping (SavedKit) -> Void) {
        _kit = State(initialValue: kit)
        self.locker = locker
        self.units = units
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Cold water", text: $kit.name)
                }
                Section("Weight and Suit") {
                    MeasureField(title: "Weight", value: $kit.gear.weightKilograms, kind: .weight, units: units)
                    OptionalPicker(title: "Exposure suit", selection: suitKind, label: Labels.suit)
                    if let kind = kit.gear.suit?.kind, [ExposureSuit.Kind.shorty, .wetsuit, .semiDry].contains(kind) {
                        NumberField(title: "Thickness", value: Binding(get: { kit.gear.suit?.thicknessMillimeters }, set: { kit.gear.suit?.thicknessMillimeters = $0 }), suffix: "mm")
                    }
                }
                if locker.isEmpty {
                    Section {
                        Text("Add gear to your locker to put it in a kit.").foregroundStyle(.secondary)
                    }
                }
                ForEach(GearKind.allCases, id: \.self) { kind in
                    let items = locker.filter { $0.kind == kind }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                    if !items.isEmpty {
                        Section { ForEach(items) { item in Toggle(item.name, isOn: binding(for: item)) } } header: { Text(GearLockerView.title(kind)) }
                    }
                }
            }
            .navigationTitle(kit.name.isEmpty ? String(localized: "New Kit") : kit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = kit
                        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(saved)
                        dismiss()
                    }
                    .disabled(kit.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var suitKind: Binding<ExposureSuit.Kind?> {
        Binding(
            get: { kit.gear.suit?.kind },
            set: { kind in kit.gear.suit = kind.map { ExposureSuit(kind: $0, thicknessMillimeters: kit.gear.suit?.thicknessMillimeters) } }
        )
    }

    /// Ticking an item links it and fills its name where the dive form has
    /// a field for it (as Add Gear to Dives does); unticking unlinks it and
    /// takes its name back out.
    private func binding(for item: GearLockerItem) -> Binding<Bool> {
        Binding(
            get: { kit.gear.lockerItemIDs.contains(item.id) },
            set: { on in
                var dive = DiveLog(startTime: .now, gear: kit.gear)
                if on {
                    dive = DiveGearLinking.adding(item, to: dive)
                } else {
                    dive = DiveGearLinking.removing(item, from: dive)
                    let name = item.name
                    func drop(_ list: inout [String]) { list.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame } }
                    drop(&dive.gear.computers)
                    drop(&dive.gear.cameras)
                    drop(&dive.gear.other)
                    if dive.gear.bcd.caseInsensitiveCompare(name) == .orderedSame { dive.gear.bcd = "" }
                    if dive.gear.regulator.caseInsensitiveCompare(name) == .orderedSame { dive.gear.regulator = "" }
                }
                kit.gear = dive.gear
            }
        )
    }
}

#Preview("Gear settings") {
    GearSettingsView().environment(AppEnvironment.preview())
}

#Preview("Gear settings, free, dark") {
    GearSettingsView().environment(AppEnvironment.preview(tier: .free)).preferredColorScheme(.dark)
}

#Preview("Kit editor, empty locker") {
    KitEditor(kit: SavedKit(name: "", gear: DiveGear()), locker: [], units: .metric) { _ in }
}

#Preview("Kit editor, dark") {
    KitEditor(
        kit: SavedKit(name: "Cold water", gear: DiveGear(weightKilograms: 8, suit: ExposureSuit(kind: .drysuit))),
        locker: [GearLockerItem(kind: .bcd, name: "Wing (placeholder)"), GearLockerItem(kind: .regulator, name: "Reg (placeholder)")],
        units: .metric
    ) { _ in }
    .preferredColorScheme(.dark)
}
