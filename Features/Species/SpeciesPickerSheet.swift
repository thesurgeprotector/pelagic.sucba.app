import SwiftUI
import PelagicKit

/// Pick a species from one group at the dive's place: the top 5 reported
/// there this month (falling back as `SpeciesSiteList` explains), a name
/// search, and hand entry with "Submit species for public record".
struct SpeciesPickerSheet: View {
    let category: SpeciesCategory
    let dive: DiveLog
    let otherDives: [DiveLog]
    var database: SpeciesDatabase = .bundled
    /// Called with the new sighting; the sheet closes after.
    let add: (SpeciesSighting) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var manualName: String?

    private var area: SpeciesArea? { database.area(for: dive.location) }
    private var month: Int { dive.localMonth }

    private var siteList: SpeciesSiteList? {
        guard let area else { return nil }
        let own = LifeList.ownSightings(in: area, dives: otherDives.filter { $0.id != dive.id } + [dive], database: database)
        return SpeciesSiteList.make(area: area, category: category.id, month: month, database: database, ownSightings: own)
    }

    private var results: [SpeciesProfile] {
        database.findSpecies(query, category: category.id)
    }

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var alreadyLogged: Set<String> { Set(dive.species.compactMap(\.speciesID)) }

    var body: some View {
        NavigationStack {
            List {
                if typed.isEmpty {
                    topSection
                } else {
                    searchSection
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search \(category.name.lowercased())"))
            .autocorrectionDisabled()
            .navigationTitle(category.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .navigationDestination(for: SpeciesProfile.self) { profile in
                SpeciesDetailView(profile: profile, place: dive.location.coordinate ?? area?.center, area: area, month: month, database: database) {
                    pick(profile)
                }
            }
            .sheet(isPresented: Binding(get: { manualName != nil }, set: { if !$0 { manualName = nil } })) {
                ManualSpeciesSheet(name: manualName ?? "") { sighting in
                    add(sighting)
                    dismiss()
                }
                .presentationDetents([.medium])
            }
        }
    }

    @ViewBuilder
    private var topSection: some View {
        if let siteList, !siteList.entries.isEmpty {
            Section {
                ForEach(siteList.entries) { entry in
                    row(entry.profile, count: entry.count, likelihood: entry.likelihood)
                }
            } header: {
                Text("Top reported near \(siteList.area.name)")
            } footer: {
                Text(footer(for: siteList))
            }
        } else {
            Section {
                ContentUnavailableView {
                    Label(area == nil ? "No reports for this place yet" : "No \(category.name.lowercased()) reported here", systemImage: category.systemImage)
                } description: {
                    Text("Search by name above, or add a species by hand.")
                }
            }
        }
        Section {
            Button {
                manualName = ""
            } label: {
                Label("Add a species by hand", systemImage: "square.and.pencil")
            }
        }
    }

    @ViewBuilder
    private var searchSection: some View {
        if !results.isEmpty {
            Section("Results") {
                ForEach(results) { profile in
                    let reports = area?.reports(for: profile.id)
                    row(profile, count: nil, likelihood: area.map { Likelihood.at(dive.location.coordinate ?? $0.center, profile: profile, monthReports: reports?.total(month: month) ?? 0) })
                }
            }
        }
        Section {
            Button {
                manualName = typed
            } label: {
                Label("Add \u{201C}\(typed)\u{201D} by hand", systemImage: "square.and.pencil")
            }
        } footer: {
            if results.isEmpty {
                Text("No match in the species list. You can add it by hand and send it for review.")
            }
        }
    }

    private func row(_ profile: SpeciesProfile, count: Int?, likelihood: Likelihood?) -> some View {
        HStack(spacing: 12) {
            Button { pick(profile) } label: {
                HStack(spacing: 12) {
                    SpeciesThumbnail(profile: profile, systemImage: category.systemImage)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.commonName).font(.body.weight(.medium)).foregroundStyle(.primary)
                        Text(profile.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            if let likelihood { LikelihoodBadge(likelihood: likelihood, compact: true) }
                            if let count {
                                Text("\(count) report\(count == 1 ? "" : "s")").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: alreadyLogged.contains(profile.id) ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            NavigationLink(value: profile) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
            }
            .fixedSize()
            .accessibilityLabel(Text("About \(profile.commonName)"))
        }
    }

    private func footer(for list: SpeciesSiteList) -> String {
        let monthName = Calendar.current.monthSymbols[max(0, min(11, list.month - 1))]
        switch list.step {
        case .confirmed: return String(localized: "Confirmed sightings in \(monthName), within \(Int(list.area.radiusKm)) km.")
        case .allSightings: return String(localized: "Few confirmed sightings in \(monthName), so this adds unconfirmed sightings and your own logs.")
        case .survey: return String(localized: "Few sightings in \(monthName), so this adds survey records too.")
        case .yearRound: return String(localized: "Too few reports in \(monthName). Showing reports from the whole year.")
        }
    }

    private func pick(_ profile: SpeciesProfile) {
        add(SpeciesSighting(name: profile.commonName, speciesID: profile.id))
        dismiss()
    }
}

/// A name that isn't in the species list, typed by the diver.
struct ManualSpeciesSheet: View {
    @State var name: String
    @State private var submit = true
    let add: (SpeciesSighting) -> Void
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Species name", text: $name)
                        .textInputAutocapitalization(.sentences)
                }
                Section {
                    Toggle("Submit species for public record", isOn: $submit)
                } footer: {
                    Text("We'll check the name and, once it's confirmed, list it as a public sighting for this place.")
                }
            }
            .navigationTitle("Add by Hand")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        add(SpeciesSighting(name: trimmed, submitForReview: submit))
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
        }
    }
}

#Preview("Sharks at Catalina") {
    SpeciesPickerSheet(category: SpeciesDatabase.bundled.categories[0], dive: SpeciesPreviewData.catalinaDive, otherDives: []) { _ in }
}

#Preview("Turtles, dark") {
    SpeciesPickerSheet(category: SpeciesDatabase.bundled.category(id: "turtles") ?? SpeciesDatabase.bundled.categories[0], dive: SpeciesPreviewData.catalinaDive, otherDives: []) { _ in }
        .preferredColorScheme(.dark)
}

#Preview("No area (empty)") {
    SpeciesPickerSheet(category: SpeciesDatabase.bundled.categories[0], dive: SampleDives.nightShore, otherDives: []) { _ in }
}

#Preview("Manual") {
    ManualSpeciesSheet(name: "Giant sea bass") { _ in }
}
