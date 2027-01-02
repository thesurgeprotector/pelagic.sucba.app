import MapKit
import PelagicKit
import SwiftUI

/// What differs between two versions of a dive site, before and after.
/// Used by the reviewer and by the diver who sent the site.
struct SiteChangesCard: View {
    var title: LocalizedStringKey = "What Changed"
    let before: SiteFields
    let after: SiteFields
    @Environment(AppEnvironment.self) private var env

    private var units: UnitPreferences { env.preferences.units }

    var body: some View {
        let changes = SiteChange.changes(from: before, to: after, units: units)
        Card(title: title, systemImage: "pencil.line") {
            if changes.isEmpty {
                Text("Nothing that shows on the page.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(changes) { change in
                if change.id != changes.first?.id { Divider() }
                row(change)
            }
        }
    }

    private func row(_ change: SiteChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(change.field.title).font(.subheadline.weight(.semibold))
            version("Before", change.before, color: .secondary)
            version("After", change.after, color: .primary)
            if let moved = change.movedMeters, let a = before.location.coordinate, let b = after.location.coordinate {
                NavigationLink { MovedPinMap(before: a, after: b) } label: {
                    HStack(spacing: 4) {
                        Text("Moved \(Formatting.measure(moved, .length, units)). See both pins")
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.footnote.weight(.medium))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func version(_ label: LocalizedStringKey, _ value: String?, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
            Text(value ?? String(localized: "Empty")).font(.subheadline).foregroundStyle(value == nil ? .secondary : color).italic(value == nil)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The old and the new pin on satellite.
private struct MovedPinMap: View {
    let before: Coordinate
    let after: Coordinate

    var body: some View {
        Map {
            Marker("Before", systemImage: "mappin", coordinate: point(before)).tint(.gray)
            Marker("After", systemImage: "water.waves", coordinate: point(after)).tint(.orange)
        }
        .mapStyle(.hybrid)
        .navigationTitle("Pin")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func point(_ c: Coordinate) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude) }
}

/// Asks for a reason before something goes back to the other side.
struct ReasonSheet: View {
    let title: LocalizedStringKey
    let prompt: LocalizedStringKey
    let footer: LocalizedStringKey
    let button: LocalizedStringKey
    let error: String?
    let busy: Bool
    /// Returns whether it was saved; the sheet then closes.
    let send: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""

    private var trimmed: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(prompt, text: $reason, axis: .vertical).lineLimit(3...8)
                } footer: {
                    Text(footer)
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(button) { Task { if await send(trimmed) { dismiss() } } }
                        .disabled(trimmed.isEmpty || busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview("Changes") {
    NavigationStack { ScrollView { SiteChangesCard(before: SiteEdit.samples[0].original, after: SiteEdit.samples[0].edited).padding() } }
        .environment(AppEnvironment.preview())
}

#Preview("Changes, imperial, dark") {
    NavigationStack { ScrollView { SiteChangesCard(before: SiteEdit.samples[0].original, after: SiteEdit.samples[0].edited).padding() } }
        .environment(AppEnvironment.preview(units: .imperial))
        .preferredColorScheme(.dark)
}
