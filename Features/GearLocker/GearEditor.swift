import SwiftUI
import PelagicKit

/// One piece of gear: what it is, warranty, and its service schedule.
/// Used both to add gear and to view and edit it. Read-only without Pro.
struct GearEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    /// Dives, for counting uses since the last service.
    let dives: [DiveLog]
    /// The rest of the locker, for linking a computer, regulator and transmitter.
    let locker: [GearLockerItem]
    let isNew: Bool
    let onSave: (GearLockerItem) -> Void
    let onDelete: ((GearLockerItem) -> Void)?
    @State private var item: GearLockerItem
    @State private var confirmingDelete = false
    @State private var confirmingDiscard = false
    @State private var choosingDives = false
    /// Dives the diver chose in "Add Gear to Dives"; nil until they do, so
    /// the item keeps following its kit (Serge, 2026-12-10).
    @State private var chosenDives: Set<UUID>?
    /// The item as it opened, to tell whether anything changed.
    private let original: GearLockerItem

    init(item: GearLockerItem, isNew: Bool, dives: [DiveLog], locker: [GearLockerItem] = [], onSave: @escaping (GearLockerItem) -> Void, onDelete: ((GearLockerItem) -> Void)? = nil) {
        let start = Self.withDefaults(item, locker: locker)
        _item = State(initialValue: start)
        original = start
        self.isNew = isNew
        self.dives = dives
        self.locker = locker
        self.onSave = onSave
        self.onDelete = onDelete
    }

    /// The locker is free; service schedules are Pro (`MaintenanceSection`).
    private let canEdit = true
    private var canSave: Bool { !item.name.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Unsaved edits: leaving asks first (Serge, 2026-12-10).
    /// The dives the item is on now, kit included.
    private var currentDives: Set<UUID> { GearKits.diveIDs(of: item, in: dives, locker: lockerWithItem) }
    private var lockerWithItem: [GearLockerItem] { locker.filter { $0.id != item.id } + [item] }
    private var diveSelection: Binding<Set<UUID>> {
        Binding(get: { chosenDives ?? currentDives }, set: { chosenDives = $0 })
    }
    private var divesChanged: Bool { chosenDives.map { $0 != currentDives } ?? false }
    private var hasChanges: Bool { canEdit && (item != original || divesChanged) }
    @State private var saveError: String?

    /// Saves the item, adds its shop to the profile's My Shops and Dive
    /// Centers, then links or unlinks the dives chosen for it.
    private func save() {
        var saved = item
        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let shop = saved.specs.purchasedFrom {
            env.diver.update { $0.shops = DiveShops.adding(shop, to: $0.shops) }
        }
        var changed: [DiveLog] = []
        if let chosenDives, divesChanged {
            let result = GearKits.applying(selection: chosenDives, to: saved, dives: dives, locker: lockerWithItem)
            saved = result.item
            changed = result.dives
        }
        if !changed.isEmpty {
            do {
                try env.dives.save(changed)
            } catch {
                saveError = error.localizedDescription
                return
            }
        }
        onSave(saved)
        dismiss()
    }

    private func leave() {
        if hasChanges { confirmingDiscard = true } else { dismiss() }
    }

    /// Example name shown in the empty Name field, matched to the category.
    static func namePrompt(_ kind: GearKind) -> String {
        switch kind {
        case .computer: "Name, e.g. Wrist computer"
        case .bcd: "Name, e.g. Travel BCD"
        case .regulator: "Name, e.g. Main regulator"
        case .tank: "Name, e.g. AL80 stage"
        case .suit: "Name, e.g. 5 mm wetsuit"
        case .mask: "Name, e.g. Low-volume mask"
        case .fins: "Name, e.g. Travel fins"
        case .camera: "Name, e.g. Housing and strobes"
        case .gauge: "Name, e.g. Pressure gauge"
        case .tech: "Name, e.g. Rebreather"
        case .other: "Name, e.g. 5 mm boots"
        }
    }

    /// Fills the defaults Serge asked for (2026-12-09): tanks start with a
    /// K valve, and tanks and regulators with DIN in the EU, yoke elsewhere.
    static func withDefaults(_ item: GearLockerItem, locker: [GearLockerItem] = []) -> GearLockerItem {
        var item = item
        if item.kind == .tank, item.specs.valve == nil { item.specs.valve = .k }
        // Regulators saved before parts existed take the part from their model.
        if item.kind == .regulator, item.specs.regulatorPart == nil {
            item.specs.regulatorPart = item.resolvedRegulatorPart
        }
        if item.kind == .bcd, item.specs.bcdPart == nil {
            item.specs.bcdPart = item.resolvedBCDPart
        }
        // A transmitter is usually made by its computer's maker (Serge, 2026-12-10).
        if item.manufacturer.isEmpty, let maker = AirIntegration.suggestedManufacturer(for: item, in: locker) {
            item.manufacturer = maker
        }
        if item.kind == .tank || item.kind == .regulator, item.specs.valveConnection == nil {
            item.specs.valveConnection = .phoneRegionDefault
        }
        return item
    }

    private var catalogModel: GearCatalogItem? { item.catalogItemID.flatMap(GearCatalog.bundled.item(id:)) }
    private var units: UnitPreferences { env.preferences.units }

    var body: some View {
        Form {
            GearPhotoHeader(item: $item)
            Section {
                GearColorRow(color: $item.specs.color, automatic: item.specs.nitrox ? .green : nil)
            }
            Section {
                TextField(Self.namePrompt(item.kind), text: $item.name)
                Picker("Category", selection: kindBinding) {
                    ForEach(GearKind.allCases, id: \.self) { Text(GearLockerView.title($0)).tag($0) }
                }
                if !isNew {
                    LabeledContent("Dives", value: (GearLockerItem.diveCounts(in: dives, locker: locker)[item.id] ?? 0).formatted())
                }
            }
            GearCatalogSection(item: $item)
            if item.kind == .gauge {
                GaugeSection(specs: $item.specs, locker: locker)
            }
            Section("Details") {
                TextField("Manufacturer", text: $item.manufacturer)
                TextField("Model", text: $item.model)
                TextField("Serial number", text: $item.serialNumber)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                OptionalDateRow(title: "Purchase date", date: $item.purchaseDate)
            }
            if item.kind == .tank {
                TankDetailsSection(specs: $item.specs, units: units)
                TankGasSection(specs: $item.specs, units: units, techAccess: env.entitlements.access(to: .techDiving))
            }
            if item.kind == .regulator {
                RegulatorSection(item: $item, locker: locker)
            }
            if item.kind == .suit {
                SuitSection(specs: $item.specs)
            }
            if item.kind == .camera {
                CameraSection(item: $item, locker: locker)
            }
            if item.kind == .mask {
                SnorkelSection(specs: $item.specs)
            }
            if item.kind == .other {
                OtherCategorySection(specs: $item.specs, locker: locker)
                OtherAttachSection(item: $item, locker: locker)
            }
            if item.kind == .bcd {
                BCDSection(item: $item, locker: locker)
            }
            if AirIntegrationSection.applies(to: item, model: catalogModel) {
                AirIntegrationSection(item: $item, locker: locker, model: catalogModel)
            }
            Section {
                Button("Add Gear to Dives", systemImage: "plus.circle") { choosingDives = true }
                    .disabled(dives.isEmpty)
                    .sheet(isPresented: $choosingDives) {
                        DiveSelectionSheet(gearName: item.name, dives: dives, selection: diveSelection, followed: GearKits.inheritedDiveIDs(of: item, in: dives, locker: lockerWithItem), followedName: kitParentName)
                    }
                if let saveError {
                    Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } footer: {
                Text(divesFooter)
            }
            if !isNew, env.preferences.gear.showsUsageStats {
                UsageSection(stats: GearUsage.stats(for: item, dives: dives, locker: lockerWithItem), units: units)
            }
            WarrantySection(item: $item)
            MaintenanceSection(item: $item, dives: dives, locker: locker, access: env.entitlements.access(to: .gearMaintenance))
            PurchasedFromSection(shop: $item.specs.purchasedFrom, savedShops: env.diver.profile.shops)
            Section("Notes") {
                TextField("Notes", text: $item.notes, axis: .vertical).lineLimit(2...6)
            }
            if !isNew, onDelete != nil {
                Section {
                    Button("Delete from Gear Locker", role: .destructive) { confirmingDelete = true }
                }
            }
        }
        .navigationTitle(isNew ? "Add Gear" : (item.name.isEmpty ? String(localized: "Gear") : item.name))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!isNew && hasChanges)
        .interactiveDismissDisabled(hasChanges)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { leave() } }
            } else if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", systemImage: "chevron.backward") { leave() }
                        .labelStyle(.titleAndIcon)
                }
            }
            if canEdit {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") { save() }
                        .disabled(!canSave)
                }
            }
        }
        .confirmationDialog("You have unsaved changes", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            if canSave {
                Button(isNew ? "Add to Gear Locker" : "Save Changes") { save() }
            }
            Button("Discard Changes", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text(canSave ? "Save them before you leave?" : "Give the gear a name to save it, or discard your changes.")
        }
        .confirmationDialog("Delete \(item.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                onDelete?(item)
                dismiss()
            }
        } message: {
            Text("It's removed from the locker. Dives you logged with it keep the gear name.")
        }
    }

    /// What the item follows, for the footer and the dive list.
    private var kitParentName: String? {
        GearKits.parentID(of: item).flatMap { id in locker.first { $0.id == id && $0.id != item.id }?.name }
    }

    private var divesFooter: String {
        if dives.isEmpty { return String(localized: "Log a dive first, then add this gear to it.") }
        let selected = diveSelection.wrappedValue
        let added = selected.subtracting(currentDives).count
        let removed = currentDives.subtracting(selected).count
        var parts = [String(localized: "On \(selected.count) dives.")]
        if let kitParentName { parts.append(String(localized: "Follows \(kitParentName) by default.")) }
        if added > 0 { parts.append(String(localized: "\(added) to add when you save.")) }
        if removed > 0 { parts.append(String(localized: "\(removed) to remove when you save.")) }
        return parts.joined(separator: " ")
    }

    /// Changing the category of gear with no schedule yet offers that
    /// category's suggested schedule.
    private var kindBinding: Binding<GearKind> {
        Binding(
            get: { item.kind },
            set: { newKind in
                let wasSuggested = item.maintenance.map(\.title) == GearMaintenance.suggestedTasks(for: item.kind).map(\.title)
                if newKind != item.kind { item.catalogItemID = nil }
                item.kind = newKind
                item = Self.withDefaults(item)
                if item.maintenance.isEmpty || wasSuggested {
                    item.maintenance = GearMaintenance.suggestedTasks(for: newKind)
                }
            }
        )
    }
}

/// A date that may be unset: a toggle, then the picker.
private struct OptionalDateRow: View {
    let title: LocalizedStringKey
    @Binding var date: Date?

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { date != nil },
            set: { date = $0 ? (date ?? .now) : nil }
        ).animation())
        if let value = date {
            DatePicker(title, selection: Binding(get: { value }, set: { date = $0 }), in: ...Date.now.addingTimeInterval(86_400 * 365), displayedComponents: .date)
        }
    }
}

private struct WarrantySection: View {
    @Binding var item: GearLockerItem
    @State private var customMonths = 18

    private enum Choice: Hashable { case none, months(Int), lifetime, custom }

    private var choice: Binding<Choice> {
        Binding(
            get: {
                switch item.warranty {
                case .none: .none
                case .lifetime: .lifetime
                case .months(let m): Warranty.commonMonths.contains(m) ? .months(m) : .custom
                }
            },
            set: { newValue in
                switch newValue {
                case .none: item.warranty = .none
                case .lifetime: item.warranty = .lifetime
                case .months(let m): item.warranty = .months(m)
                case .custom: item.warranty = .months(customMonths)
                }
            }
        )
    }

    var body: some View {
        Section {
            Picker("Warranty", selection: choice) {
                Text("None").tag(Choice.none)
                ForEach(Warranty.commonMonths, id: \.self) { months in
                    (months % 12 == 0 ? Text("^[\(months / 12) year](inflect: true)") : Text("^[\(months) month](inflect: true)")).tag(Choice.months(months))
                }
                Text("Lifetime").tag(Choice.lifetime)
                Text("Other…").tag(Choice.custom)
            }
            if case .months(let months) = item.warranty, !Warranty.commonMonths.contains(months) {
                Stepper("^[\(months) month](inflect: true)", value: Binding(
                    get: { months },
                    set: { customMonths = $0; item.warranty = .months($0) }
                ), in: 1...240)
            }
            if let end = GearMaintenance.warrantyEnd(of: item) {
                LabeledContent("Ends") {
                    StatusText(state: GearMaintenance.warrantyState(of: item) ?? .ok, text: end.formatted(date: .abbreviated, time: .omitted))
                }
            } else if case .months = item.warranty, item.purchaseDate == nil {
                Text("Add the purchase date to see when it ends.").font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Warranty")
        }
    }
}

private struct MaintenanceSection: View {
    @Binding var item: GearLockerItem
    let dives: [DiveLog]
    let locker: [GearLockerItem]
    let access: FeatureAccess
    @State private var addingTask = false

    var body: some View {
        if access.canEdit { editable } else { locked }
    }

    /// Without Pro: the schedule stays visible, read-only, with no due status.
    private var locked: some View {
        Section {
            ForEach(item.maintenance) { task in
                Text(task.title).foregroundStyle(.secondary)
            }
            ProBadge(text: String(localized: "Service schedules and reminders are part of \(Brand.proName)."))
        } header: {
            Text("Service & Inspections")
        }
    }

    private var editable: some View {
        Section {
            ForEach($item.maintenance) { $task in
                MaintenanceRow(task: $task, status: GearMaintenance.status(of: task, on: item, dives: dives, locker: locker))
            }
            .onDelete { item.maintenance.remove(atOffsets: $0) }
            Button("Add a Reminder", systemImage: "plus") { addingTask = true }
            if item.kind == .tank {
                // Tank alerts need these two; offer them back if removed.
                ForEach(GearMaintenance.suggestedTasks(for: .tank).filter { task in !item.maintenance.contains { $0.resolvedRole == task.role } }) { task in
                    Button("Add \(task.title)", systemImage: "plus") { item.maintenance.append(task) }
                }
            }
            let suggested = GearMaintenance.suggestedTasks(for: item.kind)
            if !suggested.isEmpty, item.maintenance.map(\.title) != suggested.map(\.title) {
                Button("Use the Suggested Schedule", systemImage: "wand.and.stars") {
                    item.maintenance = suggested
                }
            }
        } header: {
            Text("Service & Inspections")
        } footer: {
            Text("Suggested schedules are a starting point. Check your gear's manual and local rules; tank inspection and hydrostatic test intervals differ by country.")
        }
        .sheet(isPresented: $addingTask) {
            TaskEditor(templates: GearMaintenance.optionalTasks(for: item.kind).filter { t in !item.maintenance.contains { $0.title == t.title } }) { item.maintenance.append($0) }
        }
    }
}

private struct MaintenanceRow: View {
    @Binding var task: MaintenanceTask
    let status: GearMaintenance.TaskStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(task.title).font(.body.weight(.medium))
                Spacer()
                StatusText(state: status.state, text: summary)
            }
            Text(interval).font(.caption).foregroundStyle(.secondary)
            HStack {
                // A date can be set back, e.g. the hydro test date stamped on a tank.
                if let done = task.lastDone {
                    DatePicker("Last done", selection: Binding(get: { done }, set: { task.lastDone = $0 }), in: ...Date.now, displayedComponents: .date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not done yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done Today") { task.lastDone = .now }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private var interval: String {
        switch (task.intervalMonths, task.intervalDives) {
        case let (m?, d?): String(localized: "Every \(Self.months(m)) or \(d) dives, whichever comes first")
        case let (m?, nil): String(localized: "Every \(Self.months(m))")
        case let (nil, d?): String(localized: "Every \(d) dives")
        default: String(localized: "No schedule")
        }
    }

    static func months(_ m: Int) -> String {
        m % 12 == 0
            ? (m == 12 ? String(localized: "year") : String(localized: "\(m / 12) years"))
            : String(localized: "\(m) months")
    }

    private var summary: String {
        var parts: [String] = []
        if let due = status.dueDate { parts.append(due.formatted(.dateTime.month(.abbreviated).year())) }
        if let left = status.divesLeft { parts.append(left > 0 ? String(localized: "\(left) dives left") : String(localized: "dive limit reached")) }
        return parts.joined(separator: " · ")
    }
}

/// Colored status text: green when fine, orange when soon, red when due.
struct StatusText: View {
    let state: GearMaintenance.State
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
    }

    private var color: Color {
        switch state {
        case .ok: .green
        case .dueSoon: .orange
        case .due: .red
        }
    }
}

/// A new reminder: a name and how often.
private struct TaskEditor: View {
    /// Common reminders for this kind of gear, one tap to fill in.
    var templates: [MaintenanceTask] = []
    let add: (MaintenanceTask) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var byMonths = true
    @State private var months = 12
    @State private var byDives = false
    @State private var diveCount = 50

    var body: some View {
        NavigationStack {
            Form {
                if !templates.isEmpty {
                    Section {
                        ForEach(templates) { template in
                            Button {
                                title = template.title
                                byMonths = template.intervalMonths != nil
                                months = template.intervalMonths ?? months
                                byDives = template.intervalDives != nil
                                diveCount = template.intervalDives ?? diveCount
                            } label: {
                                HStack {
                                    Text(template.title)
                                    Spacer()
                                    if title == template.title { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    } header: {
                        Text("Common Reminders")
                    } footer: {
                        Text("How often is only a starting point we picked, not the maker's figure. Set it from your gear's manual.")
                    }
                }
                TextField("What, e.g. Service", text: $title)
                Section("How often") {
                    Toggle("By time", isOn: $byMonths)
                    if byMonths { Stepper("^[\(months) month](inflect: true)", value: $months, in: 1...120) }
                    Toggle("By number of dives", isOn: $byDives)
                    if byDives { Stepper("\(diveCount) dives", value: $diveCount, in: 5...1000, step: 5) }
                }
            }
            .navigationTitle("Add Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        add(MaintenanceTask(title: title.trimmingCharacters(in: .whitespaces), intervalMonths: byMonths ? months : nil, intervalDives: byDives ? diveCount : nil))
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || (!byMonths && !byDives))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview("Gear, edit") {
    NavigationStack {
        GearEditor(item: GearLockerItem(kind: .regulator, name: "Main regulator", manufacturer: "Maker (placeholder)", model: "Model R", serialNumber: "SN-0001", purchaseDate: .now.addingTimeInterval(-86_400 * 400), warranty: .months(24), maintenance: GearMaintenance.suggestedTasks(for: .regulator)), isNew: false, dives: SampleDives.all, onSave: { _ in }, onDelete: { _ in })
    }
    .environment(AppEnvironment.preview())
}

#Preview("Gear, new, dark") {
    NavigationStack {
        GearEditor(item: GearLockerItem(kind: .tank, name: "", maintenance: GearMaintenance.suggestedTasks(for: .tank)), isNew: true, dives: [], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
    .preferredColorScheme(.dark)
}

#Preview("Gear, free (read-only)") {
    NavigationStack {
        GearEditor(item: GearLockerItem(kind: .bcd, name: "BCD", maintenance: GearMaintenance.suggestedTasks(for: .bcd)), isNew: false, dives: [], onSave: { _ in })
    }
    .environment(AppEnvironment.preview(tier: .free))
}

#Preview("Gear, nitrox tank, dark") {
    var tank = GearLockerItem(kind: .tank, name: "Stage 1 (placeholder)", manufacturer: "Maker (placeholder)", model: "T80")
    tank.specs.tankLabel = "7"
    tank.specs.setNitrox(true)
    tank.specs.workingPressureBar = 207
    tank.specs.waterCapacityLiters = 11.1
    return NavigationStack {
        GearEditor(item: tank, isNew: false, dives: [], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
    .preferredColorScheme(.dark)
}

#Preview("Gear, computer with air integration") {
    let reg = GearLockerItem(kind: .regulator, name: "Main regulator")
    var computer = GearLockerItem(kind: .computer, name: "Wrist computer", manufacturer: "Maker (placeholder)", model: "Model C")
    computer.specs.airIntegration = true
    computer.specs.airIntegrationPartnerID = reg.id
    computer.specs.color = .orange
    return NavigationStack {
        GearEditor(item: computer, isNew: false, dives: [], locker: [reg, computer], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
}

#Preview("Gear, transmitter gauge") {
    var gauge = GearLockerItem(kind: .gauge, name: "Wrist computer transmitter")
    gauge.specs.gaugeType = .transmitter
    return NavigationStack {
        GearEditor(item: gauge, isNew: false, dives: [], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
}

#Preview("Gear, drysuit, dark") {
    var suit = GearLockerItem(kind: .suit, name: "Drysuit (placeholder)", manufacturer: "Maker (placeholder)", model: "Dry 1")
    suit.specs.suitType = .drysuit
    suit.specs.suitSize = "MT"
    suit.specs.drysuitShell = .trilaminate
    suit.specs.drysuitSeals = .silicone
    return NavigationStack {
        GearEditor(item: suit, isNew: false, dives: [], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
    .preferredColorScheme(.dark)
}

#Preview("Gear, strobe linked to a camera") {
    var camera = GearLockerItem(kind: .camera, name: "Mirrorless (placeholder)", manufacturer: "Maker (placeholder)", model: "M1")
    camera.specs.cameraType = .camera
    var strobe = GearLockerItem(kind: .camera, name: "Left strobe (placeholder)", manufacturer: "Maker (placeholder)", model: "S1")
    strobe.specs.cameraType = .lighting
    strobe.specs.cameraID = camera.id
    return NavigationStack {
        GearEditor(item: strobe, isNew: false, dives: [], locker: [camera, strobe], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
}

#Preview("Gear, camera rig, dark") {
    var camera = GearLockerItem(kind: .camera, name: "Mirrorless (placeholder)", manufacturer: "Maker (placeholder)", model: "M1")
    camera.specs.cameraType = .camera
    var housing = GearLockerItem(kind: .camera, name: "Housing (placeholder)", manufacturer: "Maker (placeholder)", model: "H1")
    housing.specs.cameraType = .housing
    housing.specs.cameraID = camera.id
    return NavigationStack {
        GearEditor(item: camera, isNew: false, dives: [], locker: [camera, housing], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
    .preferredColorScheme(.dark)
}

#Preview("Gear, mask with snorkel") {
    var mask = GearLockerItem(kind: .mask, name: "Mask (placeholder)", manufacturer: "Maker (placeholder)", model: "M1")
    mask.specs.hasSnorkel = true
    mask.specs.snorkelMaker = "Maker (placeholder)"
    return NavigationStack {
        GearEditor(item: mask, isNew: false, dives: [], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
}

#Preview("Gear, other with own category, dark") {
    var boots = GearLockerItem(kind: .other, name: "Boots (placeholder)")
    boots.specs.otherCategory = OtherGearCategory.protection.rawValue
    var light = GearLockerItem(kind: .other, name: "Torch (placeholder)")
    light.specs.otherCategory = "Lights"
    return NavigationStack {
        GearEditor(item: light, isNew: false, dives: [], locker: [boots, light], onSave: { _ in })
    }
    .environment(AppEnvironment.preview())
    .preferredColorScheme(.dark)
}

/// How much the item has been used (Serge, 2026-12-14). Kit gear counts
/// the dives of what it's kept with.
private struct UsageSection: View {
    let stats: GearUsage.Stats
    let units: UnitPreferences

    var body: some View {
        Section("Usage") {
            if stats.dives == 0 {
                Text("Not on any dives yet.").foregroundStyle(.secondary)
            } else {
                LabeledContent("Dives", value: stats.dives.formatted())
                if stats.totalSeconds > 0 {
                    LabeledContent("Time underwater", value: Formatting.duration(stats.totalSeconds))
                }
                if let average = stats.averageSeconds {
                    LabeledContent("Average dive", value: Formatting.duration(average))
                }
                if let deepest = stats.deepestMeters {
                    LabeledContent("Deepest dive", value: Formatting.measure(deepest, .length, units))
                }
                LabeledContent("Dives this year", value: stats.divesThisYear.formatted())
                if stats.sites > 0 {
                    LabeledContent("Dive sites", value: stats.sites.formatted())
                }
                if let first = stats.firstUsed {
                    LabeledContent("First used", value: first.formatted(date: .abbreviated, time: .omitted))
                }
                if let last = stats.lastUsed {
                    LabeledContent("Last used", value: last.formatted(date: .abbreviated, time: .omitted))
                }
            }
        }
    }

}
