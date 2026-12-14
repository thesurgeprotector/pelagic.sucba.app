import SwiftUI
import PelagicKit

/// Every species the diver has logged, grouped like the species list,
/// newest first sighting first in each group.
struct LifeListView: View {
    @Environment(AppEnvironment.self) private var env
    var database: SpeciesDatabase = .bundled
    @State private var state: LoadState = .loading
    @State private var query = ""

    enum LoadState {
        case loading
        case loaded([LifeListEntry])
        case failed(String)
    }

    var body: some View {
        content
            .navigationTitle("Life List")
            .task(id: env.dives.revision) { reload() }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView("Couldn't load your life list", systemImage: "exclamationmark.triangle", description: Text(message))
        case .loaded(let entries) where entries.isEmpty:
            ContentUnavailableView("No species yet", systemImage: "fish", description: Text("Species you add to your dives show up here."))
        case .loaded(let entries):
            LifeListContent(entries: filtered(entries), total: entries.count, database: database)
                .searchable(text: $query, prompt: Text("Search your species"))
        }
    }

    private func filtered(_ entries: [LifeListEntry]) -> [LifeListEntry] {
        let q = DiveMediaMatching.fold(query)
        guard !q.isEmpty else { return entries }
        return entries.filter { entry in
            let names = [entry.name] + (database.profile(id: entry.speciesID).map { [$0.scientificName] + $0.otherNames } ?? [])
            return names.contains { DiveMediaMatching.matches(DiveMediaMatching.fold($0), q) }
        }
    }

    private func reload() {
        do {
            state = .loaded(LifeList.entries(from: try env.dives.allDives(), database: database))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

struct LifeListContent: View {
    let entries: [LifeListEntry]
    let total: Int
    var database: SpeciesDatabase = .bundled

    var body: some View {
        List {
            Section {
                Text("\(total) species").font(.title3.weight(.semibold))
            }
            ForEach(LifeList.grouped(entries, database: database), id: \.category.id) { group in
                Section(group.category.name) {
                    ForEach(group.entries) { entry in
                        if entry.speciesID != nil {
                            NavigationLink {
                                SpeciesDetailLoader(speciesID: entry.speciesID, location: entry.lastLocation, database: database)
                            } label: {
                                LifeListRow(entry: entry, profile: database.profile(id: entry.speciesID), systemImage: group.category.systemImage)
                            }
                        } else {
                            LifeListRow(entry: entry, profile: nil, systemImage: group.category.systemImage)
                        }
                    }
                }
            }
        }
    }
}

private struct LifeListRow: View {
    let entry: LifeListEntry
    let profile: SpeciesProfile?
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            SpeciesThumbnail(profile: profile, systemImage: systemImage, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.body.weight(.medium))
                if let profile { Text(profile.scientificName).font(.caption).italic().foregroundStyle(.secondary) }
                Text("First seen \(entry.firstSeen.formatted(date: .abbreviated, time: .omitted)) · \(entry.diveCount) dive\(entry.diveCount == 1 ? "" : "s")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview("Life list") {
    NavigationStack {
        LifeListContent(entries: LifeList.entries(from: SampleDives.all + [previewCatalina]), total: 4)
    }
}

#Preview("Empty, dark") {
    NavigationStack { LifeListView() }
        .environment(AppEnvironment.preview(dives: [], diver: DiverProfile()))
        .preferredColorScheme(.dark)
}

#Preview("Loading") {
    NavigationStack { ProgressView().navigationTitle("Life List") }
}

#Preview("Error") {
    NavigationStack {
        ContentUnavailableView("Couldn't load your life list", systemImage: "exclamationmark.triangle", description: Text("The store couldn't be opened."))
            .navigationTitle("Life List")
    }
}

private let previewCatalina: DiveLog = {
    var dive = SpeciesPreviewData.catalinaDive
    if let horn = SpeciesDatabase.bundled.findSpecies("horn").first {
        dive.species = [SpeciesSighting(name: horn.commonName, count: 2, speciesID: horn.id)]
    }
    return dive
}()
