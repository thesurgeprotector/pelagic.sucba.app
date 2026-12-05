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

/// One piece of gear: pick from the list, or "Other…" to type it, with the
/// option to save it to the gear locker.
struct GearPicker: View {
    let title: LocalizedStringKey
    let kind: GearKind
    @Binding var name: String
    let locker: GearLockerContext
    @State private var typing = false

    private enum Choice: Hashable { case none, option(String), other }

    var body: some View {
        Picker(title, selection: choice) {
            Text("None").tag(Choice.none)
            ForEach(locker.options(for: kind)) { option in
                Text(option.name).tag(Choice.option(option.name))
            }
            Text("Other…").tag(Choice.other)
        }
        if choice.wrappedValue == .other {
            TextField("Type the make and model", text: $name)
                .onChange(of: name) { oldValue, newValue in
                    // Keep a pending locker add in step with the typed name.
                    if locker.isPending(kind, oldValue) {
                        locker.setPending(kind, oldValue, false)
                        locker.setPending(kind, newValue, true)
                    }
                }
            SaveToLockerToggle(kind: kind, name: name, locker: locker)
        }
    }

    private var choice: Binding<Choice> {
        Binding(
            get: {
                if typing { return .other }
                if name.isEmpty { return .none }
                if locker.options(for: kind).contains(where: { $0.name == name }) { return .option(name) }
                return .other
            },
            set: { newValue in
                switch newValue {
                case .none:
                    typing = false
                    locker.setPending(kind, name, false)
                    name = ""
                case .option(let picked):
                    typing = false
                    locker.setPending(kind, name, false)
                    name = picked
                case .other:
                    typing = true
                    if locker.options(for: kind).contains(where: { $0.name == name }) { name = "" }
                }
            }
        )
    }
}

/// Extra gear (torch, SMB, camera…): a dropdown with multiple selection
/// from the gear locker's "Other gear" and past dives, ending in "Other…"
/// to type a new item.
struct GearListPicker: View {
    let title: LocalizedStringKey
    @Binding var items: [String]
    let locker: GearLockerContext
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            LabeledContent(title) {
                Text(summary)
                    .foregroundStyle(items.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $open) {
            GearMultiSelectSheet(title: title, items: $items, locker: locker)
                .presentationDetents([.medium, .large])
        }
    }

    private var summary: String {
        switch items.count {
        case 0: String(localized: "None")
        case 1, 2: items.joined(separator: ", ")
        default: String(localized: "\(items.count) items")
        }
    }
}

private struct GearMultiSelectSheet: View {
    let title: LocalizedStringKey
    @Binding var items: [String]
    let locker: GearLockerContext
    @Environment(\.dismiss) private var dismiss
    @State private var addingOther = false
    @State private var typed = ""
    @State private var saveTyped = false
    @FocusState private var typing: Bool

    /// Locker and past-dive options, plus anything already on this dive.
    private var choices: [String] {
        var names = locker.options(for: .other).map(\.name)
        for item in items where !names.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
            names.append(item)
        }
        return names
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if choices.isEmpty {
                        Text("Gear you add here or to your Gear Locker shows up in this list.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(choices, id: \.self) { name in
                        let selected = items.contains(name)
                        Button {
                            if selected {
                                items.removeAll { $0 == name }
                                locker.setPending(.other, name, false)
                            } else {
                                items.append(name)
                            }
                        } label: {
                            HStack {
                                Text(name).foregroundStyle(.primary)
                                if locker.isPending(.other, name) {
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
                }
                if addingOther {
                    Section {
                        TextField("Type an item (torch, SMB, camera…)", text: $typed)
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

    private func add() {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !items.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) { items.append(trimmed) }
        if saveTyped, locker.canSave { locker.setPending(.other, trimmed, true) }
        typed = ""
        saveTyped = false
        addingOther = false
    }
}

/// "Save to Gear Locker?" Yes saves the item to the locker when the dive is
/// saved; No keeps it on this dive only. The locker is part of Pro.
struct SaveToLockerToggle: View {
    let kind: GearKind
    let name: String
    let locker: GearLockerContext

    var body: some View {
        Toggle(isOn: Binding(get: { locker.isPending(kind, name) }, set: { locker.setPending(kind, name, $0) })) {
            VStack(alignment: .leading) {
                Text("Save to Gear Locker?")
                if !locker.canSave {
                    Text("The Gear Locker is part of \(Brand.proName).").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(!locker.canSave || name.trimmingCharacters(in: .whitespaces).isEmpty)
    }
}

#Preview("Gear pickers") {
    @Previewable @State var gear = SampleDives.morningReef.gear
    Form {
        GearPicker(title: "Computer", kind: .computer, name: $gear.computer, locker: .preview)
        GearPicker(title: "BCD", kind: .bcd, name: $gear.bcd, locker: .preview)
        GearListPicker(title: "Other gear", items: $gear.other, locker: .preview)
    }
}

#Preview("Gear pickers, dark") {
    @Previewable @State var gear = DiveGear()
    Form {
        GearPicker(title: "Computer", kind: .computer, name: $gear.computer, locker: .preview)
    }
    .preferredColorScheme(.dark)
}
