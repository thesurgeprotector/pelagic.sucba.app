import SwiftUI
import PelagicKit

/// The public sites' detail fields (`SiteDetails`) for a diver's own site,
/// so a submitted site's page looks like every other site page. Submitting
/// needs the description and access; the rest is optional. Measurements show in the diver's units and are stored metric.
struct DiverSiteDetailsFields: View {
    @Binding var details: SiteDetails
    let units: UnitPreferences
    /// Marked while submitting the site still needs them.
    var needsDescription = false
    var needsAccess = false

    var body: some View {
        Section {
            TextField("What makes it worth diving?", text: text(\.summary), axis: .vertical)
                .lineLimit(3...8)
            VStack(alignment: .leading, spacing: 8) {
                NeededHeader("Access", needed: needsAccess)
                HStack {
                    ForEach(SiteAccess.allCases, id: \.self) { access in
                        SelectChip(title: access.title, selected: details.access.contains(access)) {
                            if let index = details.access.firstIndex(of: access) { details.access.remove(at: index) } else { details.access.append(access) }
                        }
                    }
                }
            }
            OptionalPicker(title: "Level", selection: $details.level) { $0.title }
            MeasureField(title: "Shallowest", value: $details.depthMinMeters, kind: .length, units: units)
            MeasureField(title: "Deepest", value: $details.depthMaxMeters, kind: .length, units: units)
            OptionalPicker(title: "Current", selection: $details.current) { $0.title }
        } header: {
            NeededHeader("About the site", needed: needsDescription)
        }
        Section {
            TextField("Getting in and out", text: text(\.entryNotes), axis: .vertical)
            TextField("Hazards (currents, boats, depth)", text: hazards, axis: .vertical)
            TextField("Park rules, permits or fees", text: text(\.parkRules), axis: .vertical)
            TextField("Getting there", text: text(\.gettingThere), axis: .vertical)
        } header: {
            Text("Good to know")
        } footer: {
            Text("Write measurements in metric (m, °C). The app shows them in each diver's units.")
        }
    }

    private func text(_ keyPath: WritableKeyPath<SiteDetails, String?>) -> Binding<String> {
        Binding(
            get: { details[keyPath: keyPath] ?? "" },
            set: { details[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    /// Typed as one text; the list's entries joined by lines.
    private var hazards: Binding<String> {
        Binding(
            get: { details.hazards.joined(separator: "\n") },
            set: { details.hazards = $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [$0] }
        )
    }
}

#Preview("Details") {
    @Previewable @State var details = DiverSite.samples[1].details
    Form { DiverSiteDetailsFields(details: $details, units: .metric) }
}

#Preview("Empty, imperial, dark") {
    @Previewable @State var details = SiteDetails()
    Form { DiverSiteDetailsFields(details: $details, units: .imperial) }
        .preferredColorScheme(.dark)
}
