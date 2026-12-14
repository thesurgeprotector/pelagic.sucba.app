import SwiftUI
import PelagicKit

/// Gear Locker tab (Pro): your gear by category with dive counts, what
/// needs service or has a warranty ending, and each item's details. Without
/// Pro, items already saved stay visible and read-only.
struct GearLockerView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var items: [GearLockerItem]?
    @State private var dives: [DiveLog] = []
    @State private var loadError: String?
    @State private var adding: GearLockerItem?
    @State private var showingSettings = false
    @State private var editingCertification: Certification?

    private var access: FeatureAccess { env.entitlements.access(to: .gearLocker) }
    private var usage: [UUID: Int] { GearLockerItem.diveCounts(in: dives, locker: items ?? []) }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Gear Locker")
                .navigationDestination(for: UUID.self) { id in
                    if let item = items?.first(where: { $0.id == id }) {
                        GearEditor(item: item, isNew: false, dives: dives, locker: items ?? [], onSave: save, onDelete: delete)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Gear Settings", systemImage: "gearshape") { showingSettings = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
                    if access.canEdit {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Add Gear", systemImage: "plus") { add(.computer) }
                        }
                    }
                }
                .sheet(isPresented: $showingSettings) { GearSettingsView() }
                .sheet(item: $editingCertification) { CertificationEditor(editing: $0) }
                .sheet(item: $adding) { item in
                    NavigationStack {
                        GearEditor(item: item, isNew: true, dives: dives, locker: items ?? [], onSave: save)
                    }
                }
        }
        .task(id: env.dives.revision) { reload() }
    }

    @ViewBuilder
    private var content: some View {
        if let loadError {
            ContentUnavailableView {
                Label("Couldn't load your gear", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Try Again") { reload() }
            }
        } else if let items {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Your locker is empty", systemImage: "backpack")
                } description: {
                    Text(access.canEdit
                         ? "Add your computer, BCD, regulator, tanks, cameras and more. Each dive you log with them counts toward their use, and you'll get reminders when service or a warranty comes up."
                         : "The Gear Locker is part of \(Brand.proName). It tracks each item's dives and tells you when it needs service.")
                } actions: {
                    if access.canEdit { Button("Add Gear") { add(.computer) }.buttonStyle(.borderedProminent) }
                }
            } else {
                list(items)
            }
        } else {
            ProgressView()
        }
    }

    private func list(_ items: [GearLockerItem]) -> some View {
        List {
            let reminders = GearAlerts.reminders(items: items, dives: dives, settings: env.preferences.gear)
            let certifications = GearAlerts.certifications(env.diver.profile.certifications, settings: env.preferences.gear)
            if !reminders.isEmpty || !certifications.isEmpty {
                Section("Needs Attention") {
                    ForEach(reminders) { reminder in
                        NavigationLink(value: reminder.item.id) { ReminderRow(reminder: reminder) }
                    }
                    ForEach(certifications) { alert in
                        Button { editingCertification = alert.certification } label: { CertificationAlertRow(alert: alert) }
                            .foregroundStyle(.primary)
                    }
                }
            }
            ForEach(GearKind.allCases, id: \.self) { kind in
                let group = items.filter { $0.kind == kind }
                if kind == .other {
                    otherSections(group)
                } else if !group.isEmpty || access.canEdit {
                    Section(Self.title(kind)) {
                        ForEach(group) { item in
                            NavigationLink(value: item.id) {
                                GearRow(item: item, dives: usage[item.id] ?? 0)
                            }
                        }
                        if access.canEdit {
                            Button { add(kind) } label: {
                                Label(Self.addTitle(kind), systemImage: "plus.circle.fill")
                            }
                        }
                    }
                }
            }
            if !access.canEdit {
                Section { ProBadge(text: String(localized: "Adding and editing gear is part of \(Brand.proName). Your items stay here.")) }
            }
        }
    }

    /// Other gear, one section per sub-category in use (Protection, Safety,
    /// Tools, the diver's own, then Other), with the add button last.
    @ViewBuilder
    private func otherSections(_ group: [GearLockerItem]) -> some View {
        let known = OtherGearCategory.all(in: items ?? [])
        let used = known.filter { key in group.contains { OtherGearCategory.key(for: $0, known: known) == key } }
        ForEach(used, id: \.self) { key in
            Section(OtherGearCategory.displayName(key)) {
                ForEach(group.filter { OtherGearCategory.key(for: $0, known: known) == key }) { item in
                    NavigationLink(value: item.id) {
                        GearRow(item: item, dives: usage[item.id] ?? 0)
                    }
                }
            }
        }
        if access.canEdit {
            Section {
                Button { add(.other) } label: {
                    Label(Self.addTitle(.other), systemImage: "plus.circle.fill")
                }
            } header: {
                if used.isEmpty { Text(Self.title(.other)) }
            } footer: {
                if used.isEmpty {
                    Text("Protection, safety, tools and anything else. You can add your own categories.")
                }
            }
        }
    }

    static func addTitle(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .computer: "Add a computer"
        case .bcd: "Add a BCD"
        case .regulator: "Add a regulator"
        case .tank: "Add a tank"
        case .suit: "Add a suit"
        case .mask: "Add a mask"
        case .fins: "Add fins"
        case .camera: "Add a camera"
        case .gauge: "Add a gauge"
        case .tech: "Add tech diving gear"
        case .other: "Add other gear"
        }
    }

    static func title(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .computer: "Computers"
        case .bcd: "BCDs"
        case .regulator: "Regulators"
        case .tank: "Tanks"
        case .suit: "Suits"
        case .mask: "Masks"
        case .fins: "Fins"
        case .camera: "Camera(s)"
        case .gauge: "Gauges"
        case .tech: "Tech Diving"
        case .other: "Other"
        }
    }

    private func add(_ kind: GearKind) {
        adding = GearLockerItem(kind: kind, name: "", maintenance: GearMaintenance.suggestedTasks(for: kind))
    }

    private func reload() {
        do {
            var loaded = try env.dives.lockerItems()
            // Transmitters without a maker take their computer's (Serge, 2026-12-10).
            let backfilled = AirIntegration.backfillingTransmitterMakers(in: loaded)
            if !backfilled.isEmpty {
                for item in backfilled { try env.dives.updateLockerItem(item) }
                loaded = try env.dives.lockerItems()
            }
            items = loaded
            dives = try env.dives.allDives()
            loadError = nil
            GearReminderScheduler.reschedule(items: loaded, certifications: env.diver.profile.certifications, settings: env.preferences.gear)
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Saves the item, then anything air integration links to it: the
    /// transmitter under Gauges and the computer or regulator on its other end.
    private func save(_ item: GearLockerItem) {
        do {
            let linked = AirIntegration.updates(for: item, in: items ?? [])
            try env.dives.updateLockerItem(item)
            for other in linked { try env.dives.updateLockerItem(other) }
            reload()
            Task { await GearReminderScheduler.requestPermissionIfNeeded(for: item) }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func delete(_ item: GearLockerItem) {
        do {
            try env.dives.deleteLockerItem(id: item.id)
            reload()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

private struct GearRow: View {
    let item: GearLockerItem
    let dives: Int

    var body: some View {
        HStack(spacing: 12) {
            GearCatalogArtwork(model: item.catalogItemID.flatMap(GearCatalog.bundled.item(id:)), kind: item.kind, size: 36, color: item.specs.iconColor, gaugeType: item.specs.gaugeType)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                let detail = ([item.manufacturer, item.model] + Self.extras(item)).filter { !$0.isEmpty }.joined(separator: " ")
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("^[\(dives) dive](inflect: true)").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

extension GearRow {
    /// Tank label and gas, e.g. "#7 · EAN32", after maker and model.
    static func extras(_ item: GearLockerItem) -> [String] {
        guard item.kind == .tank else { return [] }
        var parts: [String] = []
        if !item.specs.tankLabel.isEmpty { parts.append("· \(item.specs.tankLabel)") }
        if let gas = item.specs.gasLabel { parts.append("· \(gas)") }
        return parts
    }
}

private struct ReminderRow: View {
    let reminder: GearMaintenance.Reminder

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: reminder.state == .due ? "exclamationmark.circle.fill" : "clock.fill")
                .font(.title3)
                .foregroundStyle(reminder.state == .due ? .red : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(reminder.item.name).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var detail: String {
        switch reminder.kind {
        case .warranty:
            let date = reminder.dueDate?.formatted(date: .abbreviated, time: .omitted) ?? ""
            return reminder.state == .due ? String(localized: "Warranty ended \(date)") : String(localized: "Warranty ends \(date)")
        case .maintenance(let task):
            var parts = [task.title]
            if let left = reminder.divesLeft, left <= GearMaintenance.soonDives {
                parts.append(left > 0 ? String(localized: "\(left) dives left") : String(localized: "dive limit reached"))
            }
            if let due = reminder.dueDate, reminder.state == .due || reminder.divesLeft == nil || (reminder.divesLeft ?? 0) > GearMaintenance.soonDives {
                parts.append(due < .now ? String(localized: "due since \(due.formatted(date: .abbreviated, time: .omitted))") : String(localized: "due \(due.formatted(date: .abbreviated, time: .omitted))"))
            }
            return parts.joined(separator: " · ")
        }
    }
}

/// A certification expiring or expired, under Needs Attention.
private struct CertificationAlertRow: View {
    let alert: CertificationExpiry.Alert

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: alert.state == .due ? "exclamationmark.circle.fill" : "person.text.rectangle")
                .font(.title3)
                .foregroundStyle(alert.state == .due ? .red : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.certification.course.displayName).font(.body.weight(.medium))
                let date = alert.expiresOn.formatted(date: .abbreviated, time: .omitted)
                Text(alert.state == .due ? String(localized: "Certification expired \(date)") : String(localized: "Certification expires \(date)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

#Preview("Locker, empty") {
    GearLockerView().environment(AppEnvironment.preview(dives: []))
}

#Preview("Locker, free, dark") {
    GearLockerView().environment(AppEnvironment.preview(tier: .free)).preferredColorScheme(.dark)
}
