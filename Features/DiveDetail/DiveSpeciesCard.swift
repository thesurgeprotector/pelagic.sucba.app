import SwiftUI
import PelagicKit

/// Species seen on the dive (Pro). Free-text names with an optional count,
/// suggested from species logged on earlier dives. Without Pro the list
/// stays visible but read-only.
struct DiveSpeciesCard: View {
    let dive: DiveLog
    let otherDives: [DiveLog]
    let access: FeatureAccess
    /// The species database to search. None ships yet; see `SpeciesCatalog`.
    var catalog: any SpeciesCatalog = EmptySpeciesCatalog()
    let save: (DiveLog) -> Void

    @State private var newName = ""
    @State private var editing: SpeciesSighting?
    @FocusState private var fieldFocused: Bool
    @State private var fieldHeight: CGFloat = 44

    private var suggestions: [String] {
        DiveMediaMatching.speciesSuggestions(for: dive, from: otherDives, matching: newName, catalog: catalog, limit: 5)
    }

    var body: some View {
        if dive.species.isEmpty && !access.canEdit {
            Card(title: "Species", systemImage: "fish") {
                HStack(spacing: 14) {
                    Image(systemName: "fish.circle").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep track of what you saw").font(.subheadline.weight(.semibold))
                        Text("Species are part of \(Brand.proName).").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            Card(title: "Species", systemImage: "fish") {
                if !dive.species.isEmpty {
                    FlowLayout {
                        ForEach(dive.species) { sighting in
                            Button { if access.canEdit { editing = sighting } } label: {
                                SightingChip(sighting: sighting)
                            }
                            .buttonStyle(.plain)
                            .disabled(!access.canEdit)
                        }
                    }
                }
                if access.canEdit {
                    addField
                } else {
                    ProBadge(text: String(localized: "Adding species is part of \(Brand.proName)."))
                }
            }
            .sheet(item: $editing) { sighting in
                SightingEditor(sighting: sighting) { result in
                    var copy = dive
                    switch result {
                    case .save(let updated):
                        if let index = copy.species.firstIndex(where: { $0.id == updated.id }) { copy.species[index] = updated }
                    case .delete:
                        copy.species.removeAll { $0.id == sighting.id }
                    }
                    save(copy)
                }
                .presentationDetents([.medium])
            }
        }
    }

    private var dropdownOpen: Bool { fieldFocused && (!suggestions.isEmpty || !typedName.isEmpty) }
    private var typedName: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var addField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search species", text: $newName)
                    .focused($fieldFocused)
                    .submitLabel(.done)
                    .onSubmit { add(newName) }
                    .textInputAutocapitalization(.sentences)
                    .autocorrectionDisabled()
                if !newName.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { newName = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            // The suggestions float over the cards below instead of
            // pushing them down (the dive page raises this card).
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldHeight = $0 }
            .overlay(alignment: .topLeading) {
                if dropdownOpen {
                    dropdown
                        .offset(y: fieldHeight + 6)
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.2), value: dropdownOpen)

            if !dropdownOpen {
                Text("Begin typing to search for species.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var dropdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            if newName.isEmpty {
                Text("Most seen around here")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
                    .padding(.bottom, 2)
            }
            ForEach(Array(suggestions.enumerated()), id: \.element) { index, name in
                if index > 0 { Divider() }
                Button { add(name) } label: {
                    HStack {
                        Text(name).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !typedName.isEmpty, !suggestions.contains(where: { $0.caseInsensitiveCompare(typedName) == .orderedSame }) {
                if !suggestions.isEmpty { Divider() }
                Button { add(typedName) } label: {
                    Label("Add \u{201C}\(typedName)\u{201D}", systemImage: "plus")
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    }

    private func add(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var copy = dive
        if let index = copy.species.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            // Adding the same name again counts one more.
            copy.species[index].count = (copy.species[index].count ?? 1) + 1
        } else {
            copy.species.append(SpeciesSighting(name: trimmed))
        }
        newName = ""
        save(copy)
    }
}

private struct SightingChip: View {
    let sighting: SpeciesSighting

    var body: some View {
        HStack(spacing: 6) {
            Text(sighting.name)
            if let count = sighting.count, count > 1 {
                Text("×\(count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.tint.opacity(0.18), in: Capsule())
                    .foregroundStyle(.tint)
            }
            if !sighting.note.isEmpty {
                Image(systemName: "text.bubble").imageScale(.small).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

private struct SightingEditor: View {
    enum Result { case save(SpeciesSighting), delete }

    @State var sighting: SpeciesSighting
    let done: (Result) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $sighting.name)
                Stepper(value: Binding(get: { sighting.count ?? 1 }, set: { sighting.count = $0 }), in: 1...999) {
                    LabeledContent("How many", value: "\(sighting.count ?? 1)")
                }
                TextField("Note", text: $sighting.note, axis: .vertical)
                    .lineLimit(2...5)
                Section {
                    Button("Remove from Dive", role: .destructive) {
                        done(.delete)
                        dismiss()
                    }
                }
            }
            .navigationTitle(sighting.name.isEmpty ? String(localized: "Species") : sighting.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var trimmed = sighting
                        trimmed.name = trimmed.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        done(.save(trimmed))
                        dismiss()
                    }
                    .disabled(sighting.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

#Preview("Pro") {
    ScrollView {
        DiveSpeciesCard(dive: SampleDives.morningReef, otherDives: SampleDives.all, access: .full, save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Pro, empty, dark") {
    ScrollView {
        DiveSpeciesCard(dive: SampleDives.nightShore, otherDives: SampleDives.all, access: .full, save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}

#Preview("Free") {
    ScrollView {
        VStack(spacing: 12) {
            DiveSpeciesCard(dive: SampleDives.nightShore, otherDives: [], access: .readOnly, save: { _ in })
            DiveSpeciesCard(dive: SampleDives.morningReef, otherDives: [], access: .readOnly, save: { _ in })
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}
