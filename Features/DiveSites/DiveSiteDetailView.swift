import SwiftUI
import MapKit
import PelagicKit

/// A dive site's page: map, place, what kind of dive it is, your dives
/// there, and where the details come from.
struct DiveSiteDetailView: View {
    let site: RegistrySite
    var registry: DiveSiteRegistry = .bundled
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime
    @State private var dives: [DiveLog]?
    @State private var loadError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !site.types.isEmpty {
                    FlowLayout {
                        ForEach(site.types, id: \.self) { type in
                            Chip(text: type.title, systemImage: type.symbol)
                        }
                    }
                }
                Card(title: "Place", systemImage: "mappin.and.ellipse") {
                    CardRow("Area", site.area == site.name ? nil : site.area)
                    CardRow("State / region", site.state)
                    CardRow("Country", "\(Countries.flag(for: site.countryCode)) \(site.countryName())")
                    CardRow("Pin", "\(site.latitude.formatted(.number.precision(.fractionLength(4)))), \(site.longitude.formatted(.number.precision(.fractionLength(4))))")
                    if let note = site.pin.note {
                        Label(note, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                yourDives
                sources
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: env.dives.revision) { reload() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude),
                latitudinalMeters: site.pin == .area ? 40_000 : 8_000,
                longitudinalMeters: site.pin == .area ? 40_000 : 8_000))) {
                Marker(site.name, systemImage: "water.waves", coordinate: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude))
                    .tint(.orange)
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text(site.name).font(.largeTitle.bold())
            Text(site.placeDescription()).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var yourDives: some View {
        Card(title: "Your dives here", systemImage: "book.pages") {
            if let loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.secondary)
            } else if let dives {
                let here = DiveSiteRegistry.dives(at: site, in: dives)
                if here.isEmpty {
                    Text("You haven't logged a dive here yet. Choose this site when you log a dive and it shows up here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(here) { dive in
                        NavigationLink {
                            DiveDetailView(diveID: dive.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dive.displayTitle ?? String(localized: "Dive")).foregroundStyle(.primary)
                                    Text(dateTime.date(dive.startTime, timeZone: dive.timeZone)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
    }

    private var sources: some View {
        Card(title: "Sources", systemImage: "link") {
            ForEach(site.sources, id: \.self) { source in
                if let url = URL(string: source) {
                    Link(destination: url) {
                        Text(sourceTitle(source)).font(.subheadline).multilineTextAlignment(.leading)
                    }
                }
            }
            if let checked = registry.checkedOn {
                Text("Checked \(checked).").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func sourceTitle(_ source: String) -> String {
        if let list = registry.list, list.url == source { return String(localized: "Listed in \(list.title)") }
        if source.contains("wikidata.org") { return String(localized: "Pin: Wikidata") }
        if source.contains("wikipedia.org") { return String(localized: "Pin: Wikipedia") }
        return source
    }

    private func reload() {
        do {
            dives = try env.dives.allDives()
            loadError = nil
        } catch {
            loadError = String(localized: "Couldn't load your dives: \(error.localizedDescription)")
        }
    }
}

private let previewSite = DiveSiteRegistry.bundled.sites.first { $0.name == "SS Yongala" }
    ?? RegistrySite(id: UUID(), name: "Sample Reef (placeholder)", area: "Sample Bay (placeholder)", countryCode: "AU", latitude: -19.3, longitude: 147.6, pin: .site, types: [.reef])

#Preview("Site") {
    NavigationStack { DiveSiteDetailView(site: previewSite) }
        .environment(AppEnvironment.preview())
}

#Preview("Site, area pin, dark") {
    NavigationStack { DiveSiteDetailView(site: DiveSiteRegistry.bundled.sites.first { $0.pin == .area } ?? previewSite) }
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}

#Preview("Site with your dives") {
    let site = RegistrySite(id: UUID(), name: "Sample Reef (placeholder)", area: "Sample Bay (placeholder)", countryCode: "PH", latitude: 10, longitude: 120, pin: .nearby, types: [.reef, .wall])
    NavigationStack { DiveSiteDetailView(site: site, registry: DiveSiteRegistry(sites: [site])) }
        .environment(AppEnvironment.preview())
}
