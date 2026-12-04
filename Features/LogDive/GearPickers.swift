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

/// A list of extra gear (torch, SMB, camera…) picked the same way.
struct GearListPicker: View {
    let title: LocalizedStringKey
    @Binding var items: [String]
    let locker: GearLockerContext
    @State private var typed = ""
    @State private var saveTyped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            ForEach(items, id: \.self) { item in
                HStack {
                    Text(item)
                    if locker.isPending(.other, item) {
                        Image(systemName: "archivebox").foregroundStyle(.secondary).accessibilityLabel(Text("Saving to Gear Locker"))
                    }
                    Spacer()
                    Button {
                        items.removeAll { $0 == item }
                        locker.setPending(.other, item, false)
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Remove \(item)"))
                }
            }
            let unused = locker.options(for: .other).filter { !items.contains($0.name) }
            if !unused.isEmpty {
                Menu {
                    ForEach(unused) { option in
                        Button(option.name) { items.append(option.name) }
                    }
                } label: {
                    Label("Add from your gear", systemImage: "plus.circle")
                }
            }
        }
        HStack {
            TextField("Other… (type an item)", text: $typed)
                .onSubmit(add)
                .submitLabel(.done)
            Button("Add", action: add)
                .buttonStyle(.borderless)
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if !typed.isEmpty {
            Toggle("Save to Gear Locker?", isOn: $saveTyped)
                .disabled(!locker.canSave)
        }
    }

    private func add() {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !items.contains(trimmed) { items.append(trimmed) }
        if saveTyped, locker.canSave { locker.setPending(.other, trimmed, true) }
        typed = ""
        saveTyped = false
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
