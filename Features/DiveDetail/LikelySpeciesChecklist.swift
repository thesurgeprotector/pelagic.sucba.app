import SwiftUI
import PelagicKit

/// "Likely here this month": the top 10 species likely (then possible) at
/// the dive's place in its month, across every group. Tap a name to open
/// the species (with "Add to Dive"), or its + to add it straight away
/// (Serge, 2026-12-23: look first, then add); the next one moves up.
/// Hidden when the place has no list.
struct LikelySpeciesChecklist: View {
    let dive: DiveLog
    let otherDives: [DiveLog]
    var database: SpeciesDatabase = .bundled
    let save: (DiveLog) -> Void

    /// Worked out ahead, off the main thread, by `LikelySpeciesLoader`.
    var precomputed: [SpeciesSiteList.Entry]? = nil
    @State private var opened: SpeciesProfile?

    private var entries: [SpeciesSiteList.Entry] {
        precomputed ?? LikelySpecies.list(for: dive, otherDives: otherDives, database: database)
    }

    var body: some View {
        let entries = entries
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                // Only Possible species (no reports here this month): say so.
                Text(entries.contains { $0.likelihood == .likely } ? "Likely here this month" : "Possible here this month")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(entries) { entry in
                        HStack(spacing: 0) {
                            Button { add(entry.profile) } label: {
                                Image(systemName: "plus.circle")
                                    .foregroundStyle(.tint)
                                    .padding(.leading, 10)
                                    .padding(.trailing, 5)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(Text("Add \(entry.profile.commonName)"))
                            Button { opened = entry.profile } label: {
                                HStack(spacing: 5) {
                                    Text(entry.profile.commonName)
                                    if entry.likelihood == .possible {
                                        Text("Possible")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.trailing, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .accessibilityHint(Text("Shows the species"))
                        }
                        .buttonStyle(.plain)
                        .font(.subheadline)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                }
            }
            .sheet(item: $opened) { profile in
                NavigationStack {
                    SpeciesDetailView(profile: profile, place: dive.location.coordinate, area: database.area(for: dive.location), placeName: dive.location.siteName, month: dive.localMonth, database: database) {
                        add(profile)
                        opened = nil
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { opened = nil } }
                    }
                }
            }
        }
    }

    private func add(_ profile: SpeciesProfile) {
        withAnimation(.snappy) { save(LikelySpecies.toggling(profile, on: dive)) }
    }
}

#Preview("Likely species") {
    ScrollView {
        Card(title: "Species", systemImage: "fish") {
            LikelySpeciesChecklist(dive: SampleDives.morningReef, otherDives: SampleDives.all) { _ in }
            Text("Empty when the dive has no place with a species list.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Likely species, dark") {
    ScrollView {
        Card(title: "Species", systemImage: "fish") {
            LikelySpeciesChecklist(dive: SampleDives.morningReef, otherDives: SampleDives.all) { _ in }
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}

/// Works out the likely species in the background and keeps them for the
/// session, then shows the checklist (2026-12-23: worked out in the view
/// on the main thread, it froze a dive page for 3 s on the phone).
struct LikelySpeciesLoader: View {
    let dive: DiveLog
    let otherDives: [DiveLog]
    var database: SpeciesDatabase = .bundled
    let save: (DiveLog) -> Void
    @State private var loaded: (key: String, entries: [SpeciesSiteList.Entry])?

    private var key: String {
        let pin = dive.location.coordinate.map { "\($0.latitude),\($0.longitude)" } ?? dive.location.placeDescription
        return "\(pin)|\(dive.localMonth)|\(dive.species.map(\.id.uuidString).sorted().joined(separator: ","))|\(otherDives.count)"
    }

    var body: some View {
        let key = key
        let ready = LikelySpeciesCache.shared.entries[key] ?? loaded?.entries
        Group {
            if let ready {
                LikelySpeciesChecklist(dive: dive, otherDives: otherDives, database: database, save: save, precomputed: ready)
            }
        }
        .task(id: key) {
            if let cached = LikelySpeciesCache.shared.entries[key] {
                loaded = (key, cached)
                return
            }
            let dive = dive, others = otherDives, database = database
            let entries = await Task.detached(priority: .userInitiated) {
                LikelySpecies.list(for: dive, otherDives: others, database: database)
            }.value
            LikelySpeciesCache.shared.entries[key] = entries
            withAnimation(.easeOut(duration: 0.2)) { loaded = (key, entries) }
        }
    }
}

@MainActor
final class LikelySpeciesCache {
    static let shared = LikelySpeciesCache()
    var entries: [String: [SpeciesSiteList.Entry]] = [:]
}
