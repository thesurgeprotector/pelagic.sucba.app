import SwiftUI
import PelagicKit

/// Gear Locker tab (Pro): your gear, how many dives each item has been on,
/// and (next) service and warranty reminders. Without Pro, items already
/// saved stay visible and read-only.
struct GearLockerView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var items: [GearLockerItem]?
    @State private var usage: [UUID: Int] = [:]
    @State private var loadError: String?
    @State private var adding = false

    private var access: FeatureAccess { env.entitlements.access(to: .gearLocker) }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Gear Locker")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
                    if access.canEdit {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Add Gear", systemImage: "plus") { adding = true }
                        }
                    }
                }
                .sheet(isPresented: $adding) { AddGearView { item in save(item) } }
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
                         ? "Add your computer, BCD, regulator and more. Each dive you log with them counts toward their use, and service reminders come next."
                         : "The Gear Locker is part of \(Brand.proName). It tracks each item's dives and tells you when it needs service.")
                } actions: {
                    if access.canEdit { Button("Add Gear") { adding = true }.buttonStyle(.borderedProminent) }
                }
            } else {
                List {
                    ForEach(GearKind.allCases, id: \.self) { kind in
                        let group = items.filter { $0.kind == kind }
                        if !group.isEmpty {
                            Section(Self.title(kind)) {
                                ForEach(group) { item in
                                    LabeledContent(item.name) {
                                        Text("\(usage[item.id] ?? 0) dives").monospacedDigit()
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
        } else {
            ProgressView()
        }
    }

    static func title(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .computer: "Computers"
        case .bcd: "BCDs"
        case .regulator: "Regulators"
        case .camera: "Camera(s)"
        case .other: "Other"
        }
    }

    private func reload() {
        do {
            items = try env.dives.lockerItems()
            usage = GearLockerItem.diveCounts(in: try env.dives.allDives())
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func save(_ item: GearLockerItem) {
        do {
            try env.dives.addToLocker([item])
            reload()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

private struct AddGearView: View {
    let add: (GearLockerItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind = GearKind.computer
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) {
                    ForEach(GearKind.allCases, id: \.self) { Text(GearLockerView.title($0)).tag($0) }
                }
                TextField("Name, e.g. brand and model", text: $name)
            }
            .navigationTitle("Add Gear")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        add(GearLockerItem(kind: kind, name: name.trimmingCharacters(in: .whitespacesAndNewlines)))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

#Preview("Locker, empty") {
    GearLockerView().environment(AppEnvironment.preview(dives: []))
}

#Preview("Locker, free, dark") {
    GearLockerView().environment(AppEnvironment.preview(tier: .free)).preferredColorScheme(.dark)
}
