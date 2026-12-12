import SwiftUI
import PelagicKit

/// One species: photos, names, threat status, description, where it's
/// reported (range map) and when (month chart near the dive's place).
struct SpeciesDetailView: View {
    let profile: SpeciesProfile
    /// The dive's pin, ringed on the map.
    var place: Coordinate?
    var area: SpeciesArea?
    var month: Int = Calendar.current.component(.month, from: .now)
    var database: SpeciesDatabase = .bundled
    /// Shown as an "Add to Dive" button when picking.
    var add: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    private var reports: AreaSpeciesReports? { area?.reports(for: profile.id) }
    private var likelihood: Likelihood? {
        guard let point = place ?? area?.center else { return nil }
        return Likelihood.at(point, profile: profile, monthReports: reports?.total(month: month) ?? 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SpeciesPhotoStrip(profile: profile)
                header
                if !profile.description.isEmpty { about }
                rangeSection
                if let reports, let area { monthSection(reports, area: area) }
                sources
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(profile.commonName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let add {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to Dive") { add() }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(profile.commonName).font(.title2.weight(.bold))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(profile.scientificName).italic()
                if !profile.authority.isEmpty { Text(profile.authority).foregroundStyle(.secondary) }
            }
            .font(.subheadline)
            if !profile.otherNames.isEmpty {
                Text("Also called \(profile.otherNames.joined(separator: ", "))").font(.footnote).foregroundStyle(.secondary)
            }
            Text([database.category(id: profile.category)?.name, profile.order, profile.family].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if let iucn = profile.iucn { IUCNBadge(status: iucn) }
                if let likelihood { LikelihoodBadge(likelihood: likelihood) }
            }
            .padding(.top, 4)
        }
    }

    private var about: some View {
        Card(title: "About", systemImage: "text.alignleft") {
            Text(profile.description).font(.callout)
            if let url = profile.descriptionURL {
                Link("From Wikipedia (CC BY-SA)", destination: url).font(.caption)
            }
        }
    }

    @ViewBuilder
    private var rangeSection: some View {
        Card(title: "Where It's Reported", systemImage: "map") {
            if profile.range.isEmpty {
                Text("No range data yet.").font(.callout).foregroundStyle(.secondary)
            } else {
                SpeciesRangeMap(range: profile.range, place: place ?? area?.center)
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                RangeKey()
                Text("From survey and museum records (OBIS), smoothed. Not every reported place is shown.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func monthSection(_ reports: AreaSpeciesReports, area: SpeciesArea) -> some View {
        Card(title: "Reports Near \(area.name)", systemImage: "calendar") {
            MonthReportsChart(reports: reports, currentMonth: month)
            Text("\(reports.total(month: month)) this month · \(reports.yearTotal) all year, within \(Int(area.radiusKm)) km")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sources").font(.footnote.weight(.semibold))
            Group {
                Link("Name: World Register of Marine Species", destination: profile.wormsURL)
                if let url = profile.wikidataURL { Link("Threat status: IUCN Red List via Wikidata", destination: url) }
                if let url = profile.inaturalistURL { Link("Sightings and photos: iNaturalist", destination: url) }
                Link("Range and survey records: OBIS", destination: profile.obisURL)
            }
            .font(.caption)
            Text("Data pulled \(database.pulled).").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Opens a species page from an id, or says it isn't in the list.
struct SpeciesDetailLoader: View {
    let speciesID: String?
    var place: Coordinate?
    var month: Int = Calendar.current.component(.month, from: .now)
    var database: SpeciesDatabase = .bundled

    var body: some View {
        if let profile = database.profile(id: speciesID) {
            let area = place.flatMap { p in database.area(for: DiveLocation(coordinate: p)) }
            SpeciesDetailView(profile: profile, place: place, area: area, month: month, database: database)
        } else {
            ContentUnavailableView("Species not found", systemImage: "exclamationmark.magnifyingglass", description: Text("This species isn't in the species list on this device."))
        }
    }
}

enum SpeciesPreviewData {
    static let catalinaDive = DiveLog(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000D0C1")!,
        startTime: ISO8601DateFormatter().date(from: "2026-12-06T18:00:00Z")!,
        timeZoneIdentifier: "America/Los_Angeles",
        location: DiveLocation(siteName: "Catalina Island (preview)", coordinate: Coordinate(latitude: 33.39, longitude: -118.42), countryCode: "US")
    )
}

#Preview("Horn shark") {
    let db = SpeciesDatabase.bundled
    NavigationStack {
        if let horn = db.findSpecies("horn").first {
            SpeciesDetailView(profile: horn, place: Coordinate(latitude: 33.39, longitude: -118.42), area: db.areas.first, month: 12) {}
        }
    }
}

#Preview("No photo, dark") {
    let db = SpeciesDatabase.bundled
    NavigationStack {
        if let profile = db.species.first(where: { $0.photos.isEmpty }) {
            SpeciesDetailView(profile: profile, place: db.areas.first?.center, area: db.areas.first, month: 12)
        }
    }
    .preferredColorScheme(.dark)
}

#Preview("Not found (error)") {
    NavigationStack { SpeciesDetailLoader(speciesID: "worms:0") }
}
