import SwiftUI
import PelagicKit

/// Species seen on the dive (free for everyone). Pick a group to see the
/// top species reported at the dive's place this month, or type a name.
/// Names not in the species list can be added by hand and sent for review.
struct DiveSpeciesCard: View {
    let dive: DiveLog
    let otherDives: [DiveLog]
    var database: SpeciesDatabase = .bundled
    /// Settings > Automatic Details > Likely species.
    var showsLikely = true
    let save: (DiveLog) -> Void

    @State private var newName = ""
    @State private var editing: SpeciesSighting?
    @State private var picking: SpeciesCategory?
    @State private var manualName: String?
    @FocusState private var fieldFocused: Bool
    @State private var fieldHeight: CGFloat = 44

    private var suggestions: [String] {
        DiveMediaMatching.speciesSuggestions(for: dive, from: otherDives, matching: newName, catalog: database, limit: 5)
    }

    var body: some View {
        Card(title: "Species", systemImage: "fish") {
            if !dive.species.isEmpty {
                FlowLayout {
                    ForEach(dive.species) { sighting in
                        Button { editing = sighting } label: {
                            SightingChip(sighting: sighting)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if showsLikely {
                LikelySpeciesChecklist(dive: dive, otherDives: otherDives, database: database, save: save)
            }
            categoryChips
            addField
        }
        .sheet(item: $editing) { sighting in
            SightingEditor(sighting: sighting, location: dive.location, month: dive.localMonth) { result in
                var copy = dive
                switch result {
                case .save(let updated):
                    if let index = copy.species.firstIndex(where: { $0.id == updated.id }) { copy.species[index] = updated }
                case .delete:
                    copy.species.removeAll { $0.id == sighting.id }
                }
                save(copy)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $picking) { category in
            SpeciesPickerSheet(category: category, dive: dive, otherDives: otherDives, database: database) { add($0) }
        }
        .sheet(isPresented: Binding(get: { manualName != nil }, set: { if !$0 { manualName = nil } })) {
            ManualSpeciesSheet(name: manualName ?? "") { add($0) }
                .presentationDetents([.medium])
        }
    }

    /// One chip per group, groups with reports at this place first.
    private var categoryChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(orderedCategories) { category in
                    Button { picking = category } label: {
                        SpeciesSymbolLabel(title: category.name, symbol: category.systemImage)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.tint.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var orderedCategories: [SpeciesCategory] {
        let area = database.area(for: dive.location)
        let withData = database.categories.filter { !(area?.categories[$0.id]?.isEmpty ?? true) }
        return withData + database.categories.filter { c in !withData.contains(c) }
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

    /// Adds a typed or suggested name: linked when it's in the species list,
    /// otherwise opens hand entry so the diver can send it for review.
    private func add(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        newName = ""
        if let profile = database.profile(named: trimmed) {
            add(SpeciesSighting(name: profile.commonName, speciesID: profile.id))
        } else if otherDives.contains(where: { $0.species.contains { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame } })
                    || dive.species.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            // A name from the diver's own earlier logs: add it as is.
            add(SpeciesSighting(name: trimmed))
        } else {
            fieldFocused = false
            manualName = trimmed
        }
    }

    private func add(_ sighting: SpeciesSighting) {
        var copy = dive
        if let index = copy.species.firstIndex(where: {
            ($0.speciesID != nil && $0.speciesID == sighting.speciesID) || $0.name.caseInsensitiveCompare(sighting.name) == .orderedSame
        }) {
            // Adding the same species again counts one more.
            copy.species[index].count = (copy.species[index].count ?? 1) + 1
            if copy.species[index].speciesID == nil { copy.species[index].speciesID = sighting.speciesID }
        } else {
            copy.species.append(sighting)
        }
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
            if sighting.submitForReview {
                Image(systemName: "clock.badge.checkmark").imageScale(.small).foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Sent for review"))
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
    var location: DiveLocation?
    var month: Int = Calendar.current.component(.month, from: .now)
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
                if sighting.speciesID != nil {
                    Section {
                        NavigationLink {
                            SpeciesDetailLoader(speciesID: sighting.speciesID, location: location, month: month)
                        } label: {
                            Label("About this species", systemImage: "info.circle")
                        }
                    }
                } else {
                    Section {
                        Toggle("Submit species for public record", isOn: $sighting.submitForReview)
                    } footer: {
                        Text("Not in the species list. We'll check it and, once confirmed, list it as a public sighting.")
                    }
                }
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

#Preview("Logged") {
    ScrollView {
        DiveSpeciesCard(dive: SampleDives.morningReef, otherDives: SampleDives.all, save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Catalina, empty, dark") {
    ScrollView {
        DiveSpeciesCard(dive: SpeciesPreviewData.catalinaDive, otherDives: SampleDives.all, save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
