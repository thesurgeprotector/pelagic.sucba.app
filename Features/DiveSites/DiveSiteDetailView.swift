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
    @State private var newPlan: DivePlan?
    @State private var openedPlan: PlanLink?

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
                DivabilityCard(coordinate: site.coordinate, water: site.water, countryCode: site.countryCode)
                planButton
                SiteDetailsCards(details: site.details)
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
                regionSites
                yourDives
                sources
                Text(LocalizedStringKey(PinSource.locationDisclaimer))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: env.dives.revision) { reload() }
        .planEditor($newPlan) { openedPlan = .plan($0) }
        .navigationDestination(item: $openedPlan) { $0.destination }
    }

    @ViewBuilder
    private var planButton: some View {
        if env.entitlements.access(to: .divePlanning).canEdit {
            Button { newPlan = env.newPlan(at: site.location(), water: site.water) } label: {
                Label("Plan a Dive Here", systemImage: "calendar.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        } else {
            ProBadge(text: String(localized: "Planning dives is part of \(Brand.proName)."))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A still header: the camera never moves, so the pin is drawn as
            // an overlay at the centre. Map annotations in a scrolling page
            // only appeared after the map was touched (Mac test, round 4).
            // Polygons are map content and draw without a touch; only
            // annotations had that problem.
            Map(initialPosition: .region(headerRegion), interactionModes: []) {
                ForEach(SiteOutlineRing.rings(of: [site])) { ring in
                    MapPolygon(coordinates: ring.coordinates)
                        .foregroundStyle(.orange.opacity(0.22))
                        .stroke(.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 5]))
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .overlay {
                if site.pin.isExact {
                    Image(systemName: "water.waves")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.orange, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .shadow(radius: 2)
                        .accessibilityLabel(site.name)
                } else if site.outline != nil {
                    // The outline is drawn on the map; a hollow marker at its centre.
                    Image(systemName: "water.waves")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                        .padding(7)
                        .background(.regularMaterial, in: Circle())
                        .overlay(Circle().stroke(.orange, lineWidth: 2))
                        .shadow(radius: 2)
                        .accessibilityLabel(Text("\(site.name), outline of the whole site"))
                } else {
                    // No exact spot published: shade the area, don't drop a
                    // pin that can land on an island or town (Serge, 2026-12-12).
                    Circle()
                        .fill(.orange.opacity(0.22))
                        .overlay(Circle().stroke(.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 5])))
                        .frame(width: 110, height: 110)
                        .accessibilityLabel(Text("\(site.name), exact spot not published"))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !site.pin.isExact {
                    Label(outlineChip, systemImage: site.outline == nil ? "scope" : "circle.dashed")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .padding(10)
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            if !site.media.isEmpty {
                SiteMediaStrip(media: site.media, siteID: site.id)
            } else if let photos = SitePhotoSource(site: site) {
                SitePhotoCarousel(site: site, source: photos)
            }
            Text(site.name).font(.largeTitle.bold())
            Text(site.placeDescription()).font(.subheadline).foregroundStyle(.secondary)
            listBadges
            if let credit = site.credit {
                // Divers' sites credit them by name or as "a <app> user" (Serge, 2026-12-12).
                Label(credit.byline(appName: Brand.appName), systemImage: "person.crop.circle.badge.checkmark")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The site's outline with a margin, else a square around the pin.
    /// What the shading shows: the site's own shape, the park it lies in
    /// (a fallback, so say which), or only a rough area.
    private var outlineChip: LocalizedStringKey {
        if site.outline == nil { return "Exact spot not published" }
        if let park = site.outlineArea { return "Outline of \(park)" }
        return "Outline of the whole site"
    }

    private var headerRegion: MKCoordinateRegion {
        if site.pin.isExact, let bounds = site.outlineBounds {
            // The exact pin is drawn at the centre, so the map centres on it.
            let north = max(bounds.northEast.latitude - site.latitude, site.latitude - bounds.southWest.latitude)
            let east = max(bounds.northEast.longitude - site.longitude, site.longitude - bounds.southWest.longitude)
            return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude),
                                      span: MKCoordinateSpan(latitudeDelta: max(north * 2.6, 0.01), longitudeDelta: max(east * 2.6, 0.01)))
        }
        if let bounds = site.outlineBounds {
            let center = CLLocationCoordinate2D(latitude: (bounds.southWest.latitude + bounds.northEast.latitude) / 2,
                                                longitude: (bounds.southWest.longitude + bounds.northEast.longitude) / 2)
            let span = MKCoordinateSpan(latitudeDelta: max((bounds.northEast.latitude - bounds.southWest.latitude) * 1.8, 0.01),
                                        longitudeDelta: max((bounds.northEast.longitude - bounds.southWest.longitude) * 1.8, 0.01))
            return MKCoordinateRegion(center: center, span: span)
        }
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude),
                                  latitudinalMeters: headerSpan, longitudinalMeters: headerSpan)
    }

    /// Wide enough to show the nearest coast: open-water sites at the
    /// old 8 km showed only water (Mac test, round 6).
    private var headerSpan: CLLocationDistance {
        switch site.pin {
        case .site: 30_000
        case .nearby: 60_000
        case .area: 250_000
        }
    }

    /// The curated lists the site is in, under its location (Serge, 2026-12-12).
    @ViewBuilder
    private var listBadges: some View {
        let lists = registry.lists(for: site)
        if !lists.isEmpty {
            FlowLayout {
                ForEach(lists) { list in
                    Label(list.shortTitle, systemImage: "star.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .accessibilityLabel(Text("On the list: \(list.title)"))
                }
            }
        }
    }

    /// A region's page lists the registry sites inside its outline (Serge, 2026-12-30).
    @ViewBuilder
    private var regionSites: some View {
        let inside = registry.sites(inRegion: site)
        if !inside.isEmpty {
            Card(title: "Dive Sites in This Region", systemImage: "map") {
                ForEach(inside) { other in
                    NavigationLink {
                        DiveSiteDetailView(site: other, registry: registry)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(other.name).font(.subheadline.weight(.semibold))
                            if let summary = other.details?.summary {
                                Text(env.preferences.units.localizingMeasurements(in: summary))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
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
            ForEach(site.sources + (site.details?.sources ?? []).filter { !site.sources.contains($0) }, id: \.self) { source in
                if PinSource(url: source)?.isLink == false {
                    Text(sourceTitle(source)).font(.subheadline)
                } else if let url = URL(string: source) {
                    Link(destination: url) {
                        Text(sourceTitle(source)).font(.subheadline).multilineTextAlignment(.leading)
                    }
                }
            }
            if site.pinSource == .openStreetMap {
                Text(verbatim: PinSource.openStreetMapAttribution + ", ODbL").font(.caption).foregroundStyle(.secondary)
            }
            if site.credit == nil, let checked = registry.checkedOn {
                Text("Checked \(checked).").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func sourceTitle(_ source: String) -> String {
        if let list = registry.list(creditedBy: source) { return String(localized: "Listed in \(list.title)") }
        if let list = registry.list, list.url == source { return String(localized: "Listed in \(list.title)") }
        if source == site.sources.first {
            switch site.pinSource {
            case .openStreetMap: return String(localized: "Pin: OpenStreetMap")
            case .wikipedia: return String(localized: "Pin: Wikipedia")
            case .wikidata: return String(localized: "Pin: Wikidata")
            case .editor: return String(localized: "Pin: confirmed by the \(Brand.appName) team")
            case .diver: return String(localized: "Pin: from the diver who submitted it")
            case .published:
                let host = URL(string: source)?.host().map { $0.replacingOccurrences(of: "www.", with: "") } ?? source
                return String(localized: "Pin: \(host)")
            case nil: break
            }
        }
        return URL(string: source)?.host().map { $0.replacingOccurrences(of: "www.", with: "") } ?? source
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

/// The researched part of a site page: about, diving it, conditions,
/// know before you go and getting there. Also used when reviewing a site. Each card hides when empty.
struct SiteDetailsCards: View {
    let details: SiteDetails?
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        if let details, !details.isEmpty {
            let units = env.preferences.units
            if details.summary != nil || !details.commonlySeen.isEmpty {
                Card(title: "About", systemImage: "text.alignleft") {
                    if let summary = details.summary { Text(units.localizingMeasurements(in: summary)).font(.subheadline) }
                    if !details.commonlySeen.isEmpty {
                        Text("Commonly seen").font(.subheadline.weight(.semibold)).padding(.top, 4)
                        FlowLayout {
                            ForEach(details.commonlySeen, id: \.self) { Chip(text: units.localizingMeasurements(in: $0)) }
                        }
                    }
                }
            }
            Card(title: "Diving It", systemImage: "figure.pool.swim") {
                CardRow("Access", details.access.isEmpty ? nil : ListFormatter.localizedString(byJoining: details.access.map(\.title)))
                CardRow("Best time", details.seasonText())
                CardRow("Level", details.level?.title)
                CardRow("Specialties", details.specialties.isEmpty ? nil : ListFormatter.localizedString(byJoining: details.specialties.map(\.title)))
                CardRow("Nitrox", details.nitroxRecommended == true ? String(localized: "Recommended") : nil)
            }
            if !details.spots.isEmpty {
                Card(title: "Dives Here", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                    ForEach(details.spots, id: \.self) { spot in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(spot.name).font(.subheadline.weight(.semibold))
                                Spacer()
                                if let depth = units.lengthRangeText(min: spot.depthMinMeters, max: spot.depthMaxMeters) {
                                    Text(depth).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            if let note = spot.note {
                                Text(units.localizingMeasurements(in: note)).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            let measured: [Double?] = [details.depthMinMeters, details.depthMaxMeters, details.waterTempMinC, details.waterTempMaxC, details.visibilityMinMeters, details.visibilityMaxMeters]
            if measured.contains(where: { $0 != nil }) || details.current != nil {
                Card(title: "Conditions", systemImage: "thermometer.medium") {
                    CardRow("Depth", units.lengthRangeText(min: details.depthMinMeters, max: details.depthMaxMeters))
                    CardRow("Water", units.temperatureRangeText(min: details.waterTempMinC, max: details.waterTempMaxC))
                    CardRow("Visibility", units.lengthRangeText(min: details.visibilityMinMeters, max: details.visibilityMaxMeters))
                    CardRow("Current", details.current?.title)
                }
            }
            if !details.hazards.isEmpty || details.entryNotes != nil || details.parkRules != nil {
                Card(title: "Know Before You Go", systemImage: "exclamationmark.shield") {
                    ForEach(details.hazards, id: \.self) { hazard in
                        Label(units.localizingMeasurements(in: hazard), systemImage: "exclamationmark.triangle").font(.subheadline)
                    }
                    if let entry = details.entryNotes { Label(units.localizingMeasurements(in: entry), systemImage: "arrow.down.to.line").font(.subheadline) }
                    if let rules = details.parkRules { Label(units.localizingMeasurements(in: rules), systemImage: "checkmark.shield").font(.subheadline) }
                }
            }
            if details.gettingThere != nil || !details.diveShops.isEmpty {
                Card(title: "Getting There", systemImage: "airplane") {
                    if let there = details.gettingThere { Text(units.localizingMeasurements(in: there)).font(.subheadline) }
                    ForEach(details.diveShops, id: \.self) { shop in
                        if let url = shop.url.flatMap(URL.init(string:)) {
                            Link(destination: url) { Label(shop.name, systemImage: "storefront").font(.subheadline) }
                        } else {
                            Label(shop.name, systemImage: "storefront").font(.subheadline)
                        }
                    }
                }
            }
        } else {
            Card(title: "About", systemImage: "text.alignleft") {
                Text("Details for this site (description, season, level and conditions) are still being researched.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private let previewSite = DiveSiteRegistry.bundled.sites.first { $0.name == "SS Yongala" }
    ?? RegistrySite(id: UUID(), name: "Sample Reef (placeholder)", area: "Sample Bay (placeholder)", countryCode: "AU", latitude: -19.3, longitude: 147.6, pin: .site, types: [.reef])

#Preview("Site") {
    NavigationStack { DiveSiteDetailView(site: previewSite) }
        .environment(AppEnvironment.preview())
        .environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .photos))
}

#Preview("Site, area pin, dark") {
    NavigationStack { DiveSiteDetailView(site: DiveSiteRegistry.bundled.sites.first { $0.pin == .area } ?? previewSite) }
        .environment(AppEnvironment.preview(dives: []))
        .environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .failure))
        .preferredColorScheme(.dark)
}

#Preview("Site with your dives") {
    let details = SiteDetails(summary: "Sample description (placeholder).", commonlySeen: ["Sample fish (placeholder)"], access: [.boat], bestMonths: [11, 12, 1, 2], level: .advanced, specialties: [.drift, .deep], depthMinMeters: 5, depthMaxMeters: 30, waterTempMinC: 26, waterTempMaxC: 29, visibilityMinMeters: 15, visibilityMaxMeters: 30, current: .variable, nitroxRecommended: true, hazards: ["Sample hazard (placeholder)"], parkRules: "Sample park fee (placeholder).", gettingThere: "Sample town (placeholder).", diveShops: [SiteShop(name: "Sample Dive Shop (placeholder)")], sources: ["https://example.com"])
    let site = RegistrySite(id: UUID(), name: "Sample Reef (placeholder)", area: "Sample Bay (placeholder)", countryCode: "PH", latitude: 10, longitude: 120, pin: .nearby, types: [.reef, .wall], details: details)
    NavigationStack { DiveSiteDetailView(site: site, registry: DiveSiteRegistry(sites: [site])) }
        .environment(AppEnvironment.preview())
        .environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .photos))
}
