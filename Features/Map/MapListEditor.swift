import SwiftUI
import PelagicKit

/// Create or edit a map list: a name, a pin color, and the dives it holds,
/// picked one by one, by gear (every dive it was used on) or by tag.
struct MapListEditor: View {
    @State var list: MapList
    let isNew: Bool
    let save: (MapList) -> Void
    let delete: () -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var dives: [DiveLog] = []
    @State private var gear: [GearLockerItem]?
    @State private var gearError: String?
    @State private var pickingDives = false
    @State private var confirmingDelete = false

    private var tags: [String] { MapListChoices.tags(in: dives) }
    private var matchCount: Int { list.dives(from: dives).count }
    private var canSave: Bool { !list.name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("List name", text: $list.name)
                    HStack(spacing: 10) {
                        ForEach(MapListColor.allCases, id: \.self) { color in
                            Button {
                                list.color = color
                            } label: {
                                Circle()
                                    .fill(color.color)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if list.color == color {
                                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text(color.title))
                            .accessibilityAddTraits(list.color == color ? .isSelected : [])
                        }
                    }
                } footer: {
                    Text("Dives in this list use this pin color on the map.")
                }

                Section {
                    Button {
                        pickingDives = true
                    } label: {
                        LabeledContent("Picked dives") {
                            Text(list.diveIDs.isEmpty ? String(localized: "Choose") : "\(list.diveIDs.count)")
                        }
                    }
                    .foregroundStyle(.primary)
                    .disabled(dives.isEmpty)
                } header: {
                    Text("Dives")
                }

                Section {
                    if let gearError {
                        Label(gearError, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    } else if let gear {
                        if gear.isEmpty {
                            Text("Add gear to your Gear Locker to build a list from it.").foregroundStyle(.secondary)
                        }
                        let counts = MapListChoices.diveCounts(for: gear, in: dives)
                        ForEach(gear) { item in
                            CheckRow(title: item.name.isEmpty ? item.model : item.name,
                                     detail: counts[item.id] == 1 ? String(localized: "1 dive") : String(localized: "\(counts[item.id] ?? 0) dives"),
                                     isOn: list.gearIDs.contains(item.id)) {
                                toggle(item.id, in: \.gearIDs)
                            }
                        }
                    } else {
                        ProgressView()
                    }
                } header: {
                    Text("Gear")
                } footer: {
                    Text("Adds every dive the gear was used on.")
                }

                Section {
                    if tags.isEmpty {
                        Text("Tags you add to dives show up here.").foregroundStyle(.secondary)
                    }
                    ForEach(tags, id: \.self) { tag in
                        CheckRow(title: tag, detail: nil, isOn: list.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                            if let index = list.tags.firstIndex(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                                list.tags.remove(at: index)
                            } else {
                                list.tags.append(tag)
                            }
                        }
                    }
                } header: {
                    Text("Tags")
                } footer: {
                    Text(matchCount == 1 ? String(localized: "1 dive is in this list.") : String(localized: "\(matchCount) dives are in this list."))
                }

                if !isNew {
                    Section {
                        Button("Delete List", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? String(localized: "New Map List") : list.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") {
                        list.name = list.name.trimmingCharacters(in: .whitespaces)
                        save(list)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $pickingDives) {
                DiveSelectionSheet(gearName: "", dives: dives, selection: Binding(
                    get: { Set(list.diveIDs) },
                    set: { chosen in list.diveIDs = dives.map(\.id).filter(chosen.contains) }
                ), title: String(localized: "Choose Dives"))
            }
            .confirmationDialog("Delete \(list.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete List", role: .destructive) {
                    delete()
                    dismiss()
                }
            } message: {
                Text("Only the list is deleted. Your dives stay in your logbook.")
            }
            .task {
                do {
                    dives = try env.dives.allDives()
                    gear = try env.dives.lockerItems()
                } catch {
                    gearError = String(localized: "Couldn't load your dives and gear: \(error.localizedDescription)")
                }
            }
        }
    }

    private func toggle(_ id: UUID, in keyPath: WritableKeyPath<MapList, [UUID]>) {
        if let index = list[keyPath: keyPath].firstIndex(of: id) {
            list[keyPath: keyPath].remove(at: index)
        } else {
            list[keyPath: keyPath].append(id)
        }
    }
}

private struct CheckRow: View {
    let title: String
    let detail: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                Text(title).foregroundStyle(.primary)
                Spacer()
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#Preview("New list") {
    MapListEditor(list: MapList(name: ""), isNew: true) { _ in } delete: {}
        .environment(AppEnvironment.preview())
}

#Preview("Edit list, dark") {
    MapListEditor(list: MapList(name: "Reef dives (sample)", diveIDs: [SampleDives.all[0].id], color: .green), isNew: false) { _ in } delete: {}
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}

#Preview("No dives or gear") {
    MapListEditor(list: MapList(name: ""), isNew: true) { _ in } delete: {}
        .environment(AppEnvironment.preview(dives: []))
}
