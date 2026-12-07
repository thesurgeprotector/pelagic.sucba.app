import SwiftUI
import PelagicKit

/// What the gear pickers need: choices per kind (gear locker first, then
/// gear typed on past dives), whether "Save to Gear Locker?" is allowed
/// (Pro), and the items the diver asked to add when the dive is saved.
struct GearLockerContext {
    var options: [GearKind: [GearOption]]
    var canSave: Bool
    @Binding var pending: [GearLockerItem]

    func options(for kind: GearKind) -> [GearOption] { options[kind] ?? [] }

    func isPending(_ kind: GearKind, _ name: String) -> Bool {
        pending.contains { $0.kind == kind && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func setPending(_ kind: GearKind, _ name: String, _ on: Bool) {
        pending.removeAll { $0.kind == kind && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if on, !trimmed.isEmpty { pending.append(GearLockerItem(kind: kind, name: trimmed)) }
    }

    static var preview: GearLockerContext { GearLockerContext(
        options: [.computer: [GearOption(name: "Sample Computer")], .other: [GearOption(name: "Primary torch")]],
        canSave: true,
        pending: .constant([])
    ) }
}

/// One piece of gear (BCD, regulator): a pop-up list of the gear locker and
/// past dives, ending in "Other…" to type one, with the option to save it
/// to the gear locker.
struct GearPicker: View {
    let title: LocalizedStringKey
    let kind: GearKind
    @Binding var name: String
    let locker: GearLockerContext

    var body: some View {
        GearMenuRow(title: title, kind: kind, multiple: false, locker: locker, selection: Binding(
            get: { name.isEmpty ? [] : [name] },
            set: { name = $0.last ?? "" }
        ))
    }
}

/// Several pieces of gear (computers, torches, SMB…): the same pop-up with
/// multiple selection.
struct GearListPicker: View {
    let title: LocalizedStringKey
    var kind: GearKind = .other
    @Binding var items: [String]
    let locker: GearLockerContext

    var body: some View {
        GearMenuRow(title: title, kind: kind, multiple: true, locker: locker, selection: $items)
    }
}

private struct GearMenuRow: View {
    let title: LocalizedStringKey
    let kind: GearKind
    let multiple: Bool
    let locker: GearLockerContext
    @Binding var selection: [String]
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            LabeledContent(title) {
                Text(summary)
                    .foregroundStyle(selection.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $open) {
            GearSelectSheet(title: title, kind: kind, multiple: multiple, items: $selection, locker: locker)
                .presentationDetents([.medium, .large])
        }
    }

    private var summary: String {
        switch selection.count {
        case 0: String(localized: "None")
        case 1, 2: selection.joined(separator: ", ")
        default: String(localized: "\(selection.count) items")
        }
    }
}

private struct GearSelectSheet: View {
    let title: LocalizedStringKey
    let kind: GearKind
    let multiple: Bool
    @Binding var items: [String]
    let locker: GearLockerContext
    @Environment(\.dismiss) private var dismiss
    @State private var addingOther = false
    @State private var typed = ""
    @State private var saveTyped = false
    @FocusState private var typing: Bool

    /// Locker and past-dive options, plus anything already on this dive.
    private var choices: [String] {
        var names = locker.options(for: kind).map(\.name)
        for item in items where !names.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
            names.append(item)
        }
        return names
    }

    private var placeholder: LocalizedStringKey {
        switch kind {
        case .other: "Type an item (torch, SMB, reel…)"
        case .camera: "Type the camera, housing or light"
        default: "Type the make and model"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !multiple {
                        Button {
                            setSelection([])
                            dismiss()
                        } label: {
                            HStack {
                                Text("None").foregroundStyle(.primary)
                                Spacer()
                                if items.isEmpty { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                    }
                    if choices.isEmpty {
                        Text("Gear you add here or to your Gear Locker shows up in this list.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(choices, id: \.self) { name in
                        let selected = items.contains(name)
                        Button {
                            toggle(name, selected: selected)
                        } label: {
                            HStack {
                                Text(name).foregroundStyle(.primary)
                                if locker.isPending(kind, name) {
                                    Image(systemName: "archivebox").foregroundStyle(.secondary)
                                        .accessibilityLabel(Text("Saving to Gear Locker"))
                                }
                                Spacer()
                                if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Button {
                        addingOther = true
                        typing = true
                    } label: {
                        Label("Other…", systemImage: "plus.circle")
                    }
                } footer: {
                    if multiple { Text("Choose as many as you used.") }
                }
                if addingOther {
                    Section {
                        TextField(placeholder, text: $typed)
                            .focused($typing)
                            .onSubmit(add)
                            .submitLabel(.done)
                        Toggle(isOn: $saveTyped) {
                            VStack(alignment: .leading) {
                                Text("Save to Gear Locker?")
                                if !locker.canSave {
                                    Text("The Gear Locker is part of \(Brand.proName).").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(!locker.canSave)
                        Button("Add Gear", action: add)
                            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                    } footer: {
                        Text("Yes adds it to your Gear Locker. No keeps it on this dive only.")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func toggle(_ name: String, selected: Bool) {
        if multiple {
            if selected {
                items.removeAll { $0 == name }
                locker.setPending(kind, name, false)
            } else {
                items.append(name)
            }
        } else {
            setSelection(selected ? [] : [name])
            dismiss()
        }
    }

    /// Replaces the selection, dropping locker adds for gear no longer used.
    private func setSelection(_ new: [String]) {
        for old in items where !new.contains(old) { locker.setPending(kind, old, false) }
        items = new
    }

    private func add() {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let existing = items.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        if multiple {
            if existing == nil { items.append(trimmed) }
        } else {
            setSelection([existing ?? trimmed])
        }
        if saveTyped, locker.canSave { locker.setPending(kind, existing ?? trimmed, true) }
        typed = ""
        saveTyped = false
        addingOther = false
        if !multiple { dismiss() }
    }
}

#Preview("Gear pickers") {
    @Previewable @State var gear = SampleDives.morningReef.gear
    Form {
        GearListPicker(title: "Computers", kind: .computer, items: $gear.computers, locker: .preview)
        GearPicker(title: "BCD", kind: .bcd, name: $gear.bcd, locker: .preview)
        GearListPicker(title: "Other gear", items: $gear.other, locker: .preview)
    }
}

#Preview("Gear pickers, dark") {
    @Previewable @State var gear = DiveGear()
    Form {
        GearListPicker(title: "Computers", kind: .computer, items: $gear.computers, locker: .preview)
        GearPicker(title: "Regulator", kind: .regulator, name: $gear.regulator, locker: .preview)
    }
    .preferredColorScheme(.dark)
}
