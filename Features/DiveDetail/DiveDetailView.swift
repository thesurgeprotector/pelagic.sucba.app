import SwiftUI
import MapKit
import PelagicKit

/// The dive page. Opens right after saving a new dive, with prompts to add
/// what is still missing (location, gear, buddies, notes).
struct DiveDetailView: View {
    let diveID: UUID
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var editRequest: EditRequest?
    @State private var confirmingDelete = false

    private var units: UnitPreferences { env.preferences.units }

    var body: some View {
        let _ = env.dives.revision // refresh after edits
        Group {
            if let dive = try? env.dives.dive(id: diveID) {
                content(dive)
            } else {
                ContentUnavailableView("Dive not found", systemImage: "questionmark.circle", description: Text("It may have been deleted."))
            }
        }
    }

    private func content(_ dive: DiveLog) -> some View {
        let all = (try? env.dives.allDives()) ?? []
        let number = (try? env.dives.numbers())?[dive.id]
        return List {
            DiveHeader(dive: dive, number: number, units: units)
            if dive.location.coordinate != nil || dive.location.siteName.isEmpty == false {
                LocationSummary(location: dive.location) { editRequest = EditRequest(section: .location) }
            } else {
                AddPrompt(title: "Add location", systemImage: "mappin.and.ellipse") { editRequest = EditRequest(section: .location) }
            }
            DetailsSummary(dive: dive, units: units, surfaceInterval: SurfaceInterval.seconds(for: dive, in: all))
            GasSummary(dive: dive, units: units)
            TechSummary(dive: dive, units: units)
            EnvironmentSummary(environment: dive.environment, units: units)
            if dive.gear == DiveGear() {
                AddPrompt(title: "Add gear", systemImage: "backpack") { editRequest = EditRequest(section: .gear) }
            } else {
                GearSummary(gear: dive.gear, units: units)
            }
            if dive.people == DivePeople() {
                AddPrompt(title: "Add buddies", systemImage: "person.2") { editRequest = EditRequest(section: .people) }
            } else {
                PeopleSummary(people: dive.people)
            }
            PhotosPlaceholder(access: env.entitlements.access(to: .photos))
            if dive.notes == DiveNotes() {
                AddPrompt(title: "Add notes and rating", systemImage: "note.text") { editRequest = EditRequest(section: .notes) }
            } else {
                NotesSummary(notes: dive.notes)
            }
            Section {
                Button("Delete Dive", role: .destructive) { confirmingDelete = true }
            }
        }
        .navigationTitle(number.map { String(localized: "Dive #\($0)") } ?? String(localized: "Dive"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { editRequest = EditRequest(section: nil) }
        }
        .sheet(item: $editRequest) { request in
            LogDiveView(dive: dive, mode: .edit, focus: request.section) { updated in
                try? env.dives.save(updated)
            }
        }
        .confirmationDialog("Delete this dive?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                try? env.dives.delete(id: dive.id)
                dismiss()
            }
        } message: {
            Text("Dives after it that are numbered automatically will move up by one.")
        }
    }

}

/// Which section the edit sheet opens on (nil: none expanded).
private struct EditRequest: Identifiable {
    let section: LogSection?
    var id: String { section?.rawValue ?? "all" }
}

// MARK: - Pieces

private struct DiveHeader: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveLog
    let number: Int?
    let units: UnitPreferences

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dive.displayTitle ?? String(localized: "Untitled dive"))
                        .font(.title2.bold())
                    Text(dateTime.fullDateAndTime(dive.startTime, timeZone: dive.timeZone))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 0) {
                    StatTile(label: "Max depth", value: dive.details.maxDepthMeters.map { Formatting.measure($0, .length, units) })
                    StatTile(label: "Duration", value: dive.details.durationSeconds.map(Formatting.duration))
                    StatTile(label: "Water", value: dive.environment.bottomTemperatureCelsius.map { Formatting.measure($0, .temperature, units) })
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct StatTile: View {
    let label: LocalizedStringKey
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "–")
                .font(.title3.monospacedDigit().weight(.semibold))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AddPrompt: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Section {
            Button(action: action) {
                Label(title, systemImage: systemImage)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }
}

private struct LocationSummary: View {
    let location: DiveLocation
    let edit: () -> Void

    var body: some View {
        Section("Location") {
            if let coordinate = location.coordinate {
                let point = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: point, latitudinalMeters: 8_000, longitudinalMeters: 8_000)), interactionModes: []) {
                    Marker(location.siteName.isEmpty ? String(localized: "Dive site") : location.siteName, coordinate: point)
                }
                .frame(height: 160)
                .listRowInsets(EdgeInsets())
            }
            Row("Site", location.siteName)
            Row("Area", location.region)
            Row("City / town", location.city)
            Row("State / region", location.stateOrRegion)
            Row("Country", location.resolvedCountry().map { "\($0.flag) \($0.name)" } ?? location.country)
            Row("Dive shop or boat", location.operatorName)
            Button(location.coordinate == nil ? "Add map pin" : "Edit location", action: edit)
        }
    }
}

private struct DetailsSummary: View {
    let dive: DiveLog
    let units: UnitPreferences
    let surfaceInterval: TimeInterval?

    var body: some View {
        let d = dive.details
        Section("Dive Details") {
            Row("Bottom time", d.bottomTimeSeconds.map(Formatting.duration))
            Row("Average depth", d.averageDepthMeters.map { Formatting.measure($0, .length, units) })
            Row("Type", d.diveTypes.isEmpty ? nil : d.diveTypes.map(Labels.diveType).sorted().joined(separator: ", "))
            Row("Course", d.course?.displayName)
            Row("Safety stop", d.safetyStop.map { "\(Formatting.duration($0.durationSeconds)) @ \(Formatting.measure($0.depthMeters, .length, units))" })
            Row("Surface interval", surfaceInterval.map(Formatting.duration))
        }
    }
}

private struct GasSummary: View {
    let dive: DiveLog
    let units: UnitPreferences

    var body: some View {
        if let tank = dive.gas.primary {
            Section("Gas & Consumption") {
                Row("Tank", Formatting.tank(tank.tank, units))
                Row("Gas", Formatting.gas(tank.mix))
                Row("Pressure", pressureText(tank))
                ConsumptionRow(result: GasConsumption.forDive(dive), units: units)
            }
        }
    }

    private func pressureText(_ tank: TankUse) -> String? {
        guard let start = tank.startPressureBar else { return nil }
        let end = tank.endPressureBar.map { Formatting.measure($0, .pressure, units) } ?? "–"
        return "\(Formatting.measure(start, .pressure, units)) → \(end)"
    }
}

/// Shown only for dives with tech data. Always visible, even without Pro
/// (lapsed Pro data stays readable).
private struct TechSummary: View {
    let dive: DiveLog
    let units: UnitPreferences

    private var hasTechData: Bool {
        dive.gas.tanks.count > 1 || dive.gas.primary?.tank.isDoubles == true
            || dive.gas.primary.map { !$0.mix.isRecreational } == true
            || !dive.details.decoStops.isEmpty || dive.tech != DiveTech()
    }

    var body: some View {
        if hasTechData {
            Section("Tech Diving") {
                ForEach(Array(dive.gas.tanks.dropFirst().enumerated()), id: \.offset) { index, tank in
                    Row("Stage \(index + 1)", "\(Formatting.tank(tank.tank, units)), \(Formatting.gas(tank.mix))")
                }
                ForEach(Array(dive.details.decoStops.enumerated()), id: \.offset) { index, stop in
                    Row("Deco stop \(index + 1)", "\(Formatting.duration(stop.durationSeconds)) @ \(Formatting.measure(stop.depthMeters, .length, units))")
                }
                if let low = dive.tech.gradientFactorLow, let high = dive.tech.gradientFactorHigh {
                    Row("Gradient factors", "\(low)/\(high)")
                }
                Row("Equipment", dive.tech.equipment.isEmpty ? nil : dive.tech.equipment.joined(separator: ", "))
            }
        }
    }
}

private struct EnvironmentSummary: View {
    let environment: DiveEnvironment
    let units: UnitPreferences

    var body: some View {
        if environment != DiveEnvironment() {
            Section("Environment") {
                Row("Water", environment.water.map(Labels.water))
                Row("Surface temp", environment.surfaceTemperatureCelsius.map { Formatting.measure($0, .temperature, units) })
                Row("Air temp", environment.airTemperatureCelsius.map { Formatting.measure($0, .temperature, units) })
                Row("Visibility", environment.visibilityMeters.map { Formatting.measure($0, .length, units) })
                Row("Current", environment.current.map(Labels.strength))
                Row("Surge", environment.surge.map(Labels.strength))
                Row("Waves", environment.waves.map(Labels.strength))
                Row("Weather", environment.weather.map(Labels.weather))
            }
        }
    }
}

private struct GearSummary: View {
    let gear: DiveGear
    let units: UnitPreferences

    var body: some View {
        Section("Gear") {
            Row("Weight", gear.weightKilograms.map { Formatting.measure($0, .weight, units) })
            Row("Exposure suit", gear.suit.map { Labels.suit($0, units: units) })
            Row("BCD", gear.bcd)
            Row("Regulator", gear.regulator)
            Row("Computers", gear.computers.isEmpty ? nil : gear.computers.joined(separator: ", "))
            Row("Other", gear.other.isEmpty ? nil : gear.other.joined(separator: ", "))
        }
    }
}

private struct PeopleSummary: View {
    let people: DivePeople

    var body: some View {
        Section("Buddies & Guide") {
            Row("Buddies", people.buddies.isEmpty ? nil : people.buddies.joined(separator: ", "))
            Row("Guide", people.guide)
            Row("Dive center", people.guideCenter)
            Row("Instructor number", people.guideNumber.map { number in
                [people.guideAgency.map { $0 == .other ? "" : $0.shortName } ?? "", number].filter { !$0.isEmpty }.joined(separator: " ")
            })
        }
    }
}

private struct NotesSummary: View {
    let notes: DiveNotes

    var body: some View {
        Section("Notes") {
            if let rating = notes.rating {
                Text(String(repeating: "★", count: rating) + String(repeating: "☆", count: 5 - rating))
                    .foregroundStyle(.yellow)
                    .accessibilityLabel(Text("\(rating) of 5 stars"))
            }
            if !notes.text.isEmpty { Text(notes.text) }
            Row("Tags", notes.tags.isEmpty ? nil : notes.tags.joined(separator: ", "))
        }
    }
}

/// Photos are a Pro feature and arrive in a later update.
private struct PhotosPlaceholder: View {
    let access: FeatureAccess

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading) {
                    Text("Photos")
                    Text("Coming soon").font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "photo.on.rectangle")
            }
            .foregroundStyle(.secondary)
        }
    }
}

/// A label/value row that hides itself when there is no value.
private struct Row: View {
    let label: LocalizedStringKey
    let value: String?

    init(_ label: LocalizedStringKey, _ value: String?) {
        self.label = label
        self.value = value.flatMap { $0.isEmpty ? nil : $0 }
    }

    var body: some View {
        if let value { LabeledContent(label, value: value) }
    }
}

#Preview("Full dive") {
    NavigationStack { DiveDetailView(diveID: SampleDives.morningReef.id) }
        .environment(AppEnvironment.preview())
}

#Preview("Just logged, dark") {
    NavigationStack { DiveDetailView(diveID: SampleDives.blank.id) }
        .environment(AppEnvironment.preview(dives: [SampleDives.blank]))
        .preferredColorScheme(.dark)
}

#Preview("Missing") {
    NavigationStack { DiveDetailView(diveID: UUID()) }
        .environment(AppEnvironment.preview(dives: []))
}
