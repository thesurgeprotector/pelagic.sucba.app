import SwiftUI
import PelagicKit

/// Pick a species from one group at the dive's place: the top 5 reported
/// there this month that aren't on the dive yet (falling back as
/// `SpeciesSiteList` explains), a name search, and hand entry with "Submit
/// species for public record". A row's + adds and keeps the list open; a
/// species page's "Add to Dive" adds and closes.
struct SpeciesPickerSheet: View {
    let category: SpeciesCategory
    let dive: DiveLog
    let otherDives: [DiveLog]
    var database: SpeciesDatabase = .bundled
    /// Called with each new sighting.
    let add: (SpeciesSighting) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var manualName: String?

    private var area: SpeciesArea? { database.area(for: dive.location) }
    private var month: Int { dive.localMonth }

    /// The dive's pin, else its reports area's centre.
    private var point: Coordinate? { dive.location.coordinate ?? area?.center }

    /// Worked out off the main thread when the sheet opens and again after
    /// each + (2026-12-23: in `body` it ran on every keystroke).
    @State private var siteList: SpeciesSiteList?
    /// Species added with + while the sheet stays open (Serge, 2026-12-30:
    /// + adds and keeps the list open; "Add to Dive" on a species page
    /// adds and closes).
    @State private var added: Set<String> = []

    private func makeSiteList() async {
        guard let point else { return }
        let area = area, dives = otherDives.filter { $0.id != dive.id } + [dive]
        let category = category.id, month = month, database = database, dive = dive, added = added
        let made = await Task.detached(priority: .userInitiated) {
            let own = area.map { LifeList.ownSightings(in: $0, dives: dives, database: database) } ?? [:]
            // Species already on this dive leave the top list and the next
            // ones move up (Serge, 2026-12-30); search still finds them.
            let logged = LikelySpecies.loggedIDs(on: dive, database: database).union(added)
            return SpeciesSiteList.make(area: area, point: point, category: category, month: month, database: database, ownSightings: own, excluding: logged)
        }.value
        withAnimation(.snappy) { siteList = made }
    }

    private var results: [SpeciesProfile] {
        database.findSpecies(query, category: category.id)
    }

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var alreadyLogged: Set<String> { Set(dive.species.compactMap(\.speciesID)).union(added) }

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
            .task(id: added) { await makeSiteList() }
            .navigationTitle(category.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(added.isEmpty ? "Cancel" : "Done") { dismiss() } }
            }
            .navigationDestination(for: SpeciesProfile.self) { profile in
                SpeciesDetailView(profile: profile, place: dive.location.coordinate ?? area?.center, area: area, placeName: dive.location.siteName, month: month, database: database) {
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
                    row(entry.profile, count: entry.inRangeOnly ? nil : entry.count, likelihood: entry.likelihood, inRangeOnly: entry.inRangeOnly)
                }
            } header: {
                if let area = siteList.area, siteList.step != .range {
                    Text("Top reported near \(area.name)")
                } else {
                    Text("In range here")
                }
            } footer: {
                Text(footer(for: siteList))
            }
        } else if point != nil, siteList == nil {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding what's here…").foregroundStyle(.secondary)
                }
            }
        } else {
            Section {
                ContentUnavailableView {
                    SpeciesSymbolLabel(title: point == nil ? "Add a map pin to see what's here" : "No \(category.name.lowercased()) reported or in range here", symbol: category.systemImage)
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
                    row(profile, count: nil, likelihood: point.map { Likelihood.at($0, profile: profile, month: month, reports: reports) })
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

    private func row(_ profile: SpeciesProfile, count: Int?, likelihood: Likelihood?, inRangeOnly: Bool = false) -> some View {
        // Tapping the row opens the species, with "Add to Dive"; the +
        // adds it straight away (Serge, 2026-12-23: look before adding).
        HStack(spacing: 12) {
            NavigationLink(value: profile) {
                HStack(spacing: 12) {
                    SpeciesThumbnail(profile: profile, systemImage: category.systemImage)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.commonName).font(.body.weight(.medium)).foregroundStyle(.primary)
                        Text(profile.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            if let likelihood { LikelihoodBadge(likelihood: likelihood, compact: true) }
                            if let count {
                                Text("\(count) report\(count == 1 ? "" : "s")").font(.caption2).foregroundStyle(.secondary)
                            } else if inRangeOnly {
                                Text("In its range, no reports here yet").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityHint(Text("Shows the species"))
            Button { addKeepingOpen(profile) } label: {
                Image(systemName: alreadyLogged.contains(profile.id) ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityLabel(Text("Add \(profile.commonName)"))
        }
    }

    private func footer(for list: SpeciesSiteList) -> String {
        let monthName = Calendar.current.monthSymbols[max(0, min(11, list.month - 1))]
        let radius = Int(list.area?.radiusKm ?? 20)
        let base: String
        switch list.step {
        case .confirmed: base = String(localized: "Confirmed sightings in \(monthName), within \(radius) km.")
        case .allSightings: base = String(localized: "Few confirmed sightings in \(monthName), so this adds unconfirmed sightings and your own logs.")
        case .survey: base = String(localized: "Few sightings in \(monthName), so this adds survey records too.")
        case .yearRound: base = String(localized: "Too few reports in \(monthName). Showing reports from the whole year.")
        case .range: return String(localized: "No reports within \(radius) km yet. These species' ranges cover this place.")
        }
        if list.entries.contains(where: \.inRangeOnly) {
            return base + " " + String(localized: "The rest have no reports here, but their range covers this place.")
        }
        return base
    }

    /// The + on a row: adds it and keeps the sheet open; in the top list
    /// the next species slides into its place. Already on the dive: nothing.
    private func addKeepingOpen(_ profile: SpeciesProfile) {
        guard !alreadyLogged.contains(profile.id) else { return }
        add(SpeciesSighting(name: profile.commonName, speciesID: profile.id))
        added.insert(profile.id)
    }

    /// "Add to Dive" on a species page: adds it and closes the sheet.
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
