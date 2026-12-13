import SwiftUI
import PelagicKit

/// One species: photos, names, threat status, description, where it's
/// reported (range map) and when (month chart near the dive's place).
struct SpeciesDetailView: View {
    let profile: SpeciesProfile
    /// The dive's pin, ringed on the map.
    var place: Coordinate?
    /// A bundled place with pulled reports, when the dive is in one.
    var area: SpeciesArea?
    /// The dive's site name, for the month chart's title when reports are
    /// looked up live.
    var placeName: String?
    var month: Int = Calendar.current.component(.month, from: .now)
    var database: SpeciesDatabase = .bundled
    var reportsService = SpeciesReportsService()
    /// Shown as an "Add to Dive" button when picking.
    var add: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var live: LiveReports = .idle

    enum LiveReports: Equatable {
        case idle, loading
        case loaded(AreaSpeciesReports)
        case failed
    }

    /// Bundled reports for a bundled place (none there means none
    /// reported), else what the live lookup found.
    private var reports: AreaSpeciesReports? {
        if let area { return area.reports(for: profile.id) ?? AreaSpeciesReports(species: profile.id) }
        if case .loaded(let found) = live { return found }
        return nil
    }

    /// Where to look reports up live: only outside the bundled places.
    private var lookupPoint: Coordinate? { area == nil ? place : nil }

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
                monthSection
                sources
            }
            .padding()
        }
        .task(id: lookupPoint.map { "\($0.latitude),\($0.longitude)" }) { await lookUp() }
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

    private var monthTitle: String {
        if let area { return String(localized: "Reports Near \(area.name)") }
        if let placeName, !placeName.isEmpty { return String(localized: "Reports Near \(placeName)") }
        return String(localized: "Reports Near This Dive")
    }

    @ViewBuilder
    private var monthSection: some View {
        Card(title: LocalizedStringKey(monthTitle), systemImage: "calendar") {
            if let reports {
                if reports.yearTotal == 0 {
                    Text("No reports within \(Int(area?.radiusKm ?? SpeciesReportsLookup.radiusKm)) km yet. Your own sighting would be one of the first.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    MonthReportsChart(reports: reports, currentMonth: month)
                    Text("\(reports.total(month: month)) this month · \(reports.yearTotal) all year, within \(Int(area?.radiusKm ?? SpeciesReportsLookup.radiusKm)) km")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if lookupPoint == nil {
                Text("Add a map pin to the dive to see reports by month near it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if live == .failed {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Couldn't load reports near this dive. They load when you're online.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Try Again") { Task { await lookUp() } }
                        .font(.callout.weight(.semibold))
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking up reports near this dive…").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
    }

    private func lookUp() async {
        guard let point = lookupPoint else { return }
        if let cached = reportsService.cached(for: profile, near: point) { live = .loaded(cached.reports) } else { live = .loading }
        do {
            live = .loaded(try await reportsService.reports(for: profile, near: point))
        } catch is CancellationError {
        } catch {
            if case .loaded = live { return }
            live = .failed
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

/// Opens a species page from an id, at a dive's location (its registry
/// site, pin or typed place), or says it isn't in the list.
struct SpeciesDetailLoader: View {
    let speciesID: String?
    var location: DiveLocation?
    var month: Int = Calendar.current.component(.month, from: .now)
    var database: SpeciesDatabase = .bundled

    var body: some View {
        if let profile = database.profile(id: speciesID) {
            let area = location.flatMap { database.area(for: $0) }
            SpeciesDetailView(profile: profile, place: location?.coordinate ?? area?.center, area: area,
                              placeName: location?.siteName, month: month, database: database)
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

#Preview("Live reports loading") {
    let db = SpeciesDatabase.bundled
    NavigationStack {
        if let horn = db.findSpecies("horn").first {
            SpeciesDetailView(profile: horn, place: Coordinate(latitude: 36.6, longitude: -121.9), placeName: "Monterey (preview)",
                              month: 12, reportsService: SpeciesReportsService(fetcher: NeverFetcher(), cacheDirectory: nil))
        }
    }
}

#Preview("Live reports failed, dark") {
    let db = SpeciesDatabase.bundled
    NavigationStack {
        if let horn = db.findSpecies("horn").first {
            SpeciesDetailView(profile: horn, place: Coordinate(latitude: 36.6, longitude: -121.9), placeName: "Monterey (preview)",
                              month: 12, reportsService: SpeciesReportsService(fetcher: FailingFetcher(), cacheDirectory: nil))
        }
    }
    .preferredColorScheme(.dark)
}

/// Preview fetchers: one that never answers, one that fails.
private struct NeverFetcher: SpeciesReportsFetching {
    func data(from url: URL) async throws -> Data {
        try await Task.sleep(for: .seconds(3600))
        throw CancellationError()
    }
}

private struct FailingFetcher: SpeciesReportsFetching {
    func data(from url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
}

#Preview("Not found (error)") {
    NavigationStack { SpeciesDetailLoader(speciesID: "worms:0") }
}
