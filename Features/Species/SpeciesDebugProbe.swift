#if DEBUG
import SwiftUI
import MapKit
import PelagicKit

/// Debug-only screen for checking a species page's map and month chart on
/// the simulator without tapping through the app. Launch with
/// `-speciesProbe <name or id> -probeLat <lat> -probeLon <lon> [-probeMonth <1-12>]`.
struct SpeciesDebugProbe: View {
    let profile: SpeciesProfile
    let place: Coordinate
    let month: Int
    var database: SpeciesDatabase = .bundled
    @State private var live = "not asked"
    @State private var liveReports: AreaSpeciesReports?

    static func fromLaunchArguments() -> SpeciesDebugProbe? {
        let defaults = UserDefaults.standard
        guard let query = defaults.string(forKey: "speciesProbe") else { return nil }
        let db = SpeciesDatabase.bundled
        guard let profile = db.profile(id: query) ?? db.findSpecies(query).first else { return nil }
        let place = Coordinate(latitude: defaults.double(forKey: "probeLat"), longitude: defaults.double(forKey: "probeLon"))
        let month = defaults.integer(forKey: "probeMonth")
        return SpeciesDebugProbe(profile: profile, place: place, month: (1...12).contains(month) ? month : 12, database: db)
    }

    private var area: SpeciesArea? { database.area(for: DiveLocation(coordinate: place)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(profile.commonName).font(.headline)
                SpeciesRangeMap(range: profile.range, place: place)
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                Text("Bundled area: \(area?.id ?? "none")").font(.caption)
                if let reports = area?.reports(for: profile.id) {
                    Text("Bundled: \(reports.sightings) / \(reports.survey)").font(.caption2)
                    MonthReportsChart(reports: reports, currentMonth: month)
                }
                Text("Live: \(live)").font(.caption2)
                if let liveReports {
                    MonthReportsChart(reports: liveReports, currentMonth: month)
                }
            }
            .padding()
        }
        .task {
            let cut = profile.range.dateLineCut(including: [place])
            print("PROBE species=\(profile.id) area=\(area?.id ?? "none") cut=\(cut.map { String($0) } ?? "nil") polygons=\(profile.range.allPoints.count)")
            do {
                let r = try await SpeciesReportsService(cacheDirectory: nil).reports(for: profile, near: place)
                liveReports = r
                live = "ok \(r.sightings) \(r.unconfirmed) \(r.survey)"
            } catch {
                live = "error \(error)"
            }
            print("PROBE live=\(live)")
        }
    }
}
#endif
