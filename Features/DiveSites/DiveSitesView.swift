import SwiftUI
import PelagicKit

/// Every site in the dive site registry, grouped by country, with search.
/// Pushed onto a navigation stack (the Map tab's).
struct DiveSitesView: View {
    var registry: DiveSiteRegistry = .bundled
    @State private var query = ""

    var body: some View {
        let matches = registry.searchSites(query)
        List {
            if registry.sites.isEmpty {
                ContentUnavailableView("Couldn't load dive sites", systemImage: "exclamationmark.triangle", description: Text("The dive site list that comes with the app could not be read. Reinstalling the app should fix it."))
                    .listRowBackground(Color.clear)
            } else if matches.isEmpty {
                ContentUnavailableView.search(text: query)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(registry.byCountry(matches), id: \.country.code) { group in
                    Section {
                        ForEach(group.sites) { site in
                            NavigationLink {
                                DiveSiteDetailView(site: site, registry: registry)
                            } label: {
                                RegistrySiteRow(site: site)
                            }
                        }
                    } header: {
                        Text("\(group.country.flag) \(group.country.name)")
                    }
                }
                if query.isEmpty, !registry.lists.isEmpty {
                    Section {
                    } footer: {
                        Text("Sites from \(registry.lists.map(\.title).formatted(.list(type: .and))). Pins come from OpenStreetMap (© OpenStreetMap contributors), Wikipedia and Wikidata; some mark the island or area rather than the exact spot. Nearest towns come from GeoNames (geonames.org, CC BY 4.0).")
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Site, island or country")
        .navigationTitle("Dive Sites")
    }
}

/// A site's name, place and type icons, for lists and pickers.
struct RegistrySiteRow: View {
    let site: RegistrySite
    var distanceMeters: Double? = nil

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(site.name).foregroundStyle(.primary)
                Text(site.placeDescription()).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let distanceMeters {
                Text(Measurement(value: distanceMeters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 4) {
                    ForEach(site.types.prefix(2), id: \.self) { type in
                        Image(systemName: type.symbol).accessibilityLabel(Text(type.title))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview("Sites") {
    NavigationStack { DiveSitesView() }
        .environment(AppEnvironment.preview())
}

#Preview("Sites, dark") {
    NavigationStack { DiveSitesView() }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}

#Preview("Couldn't load") {
    NavigationStack { DiveSitesView(registry: DiveSiteRegistry(sites: [])) }
        .environment(AppEnvironment.preview())
}
