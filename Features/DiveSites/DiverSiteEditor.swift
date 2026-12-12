import SwiftUI
import PelagicKit

/// Add or edit one of the diver's own sites: name, pin and place, what kind
/// of dive it is, the same details as the public sites, and whether to
/// submit it to the public list (Serge, 2026-12-12).
struct DiverSiteEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var site: DiverSite
    private let original: DiverSite
    @State private var pickingPin = false
    @State private var autofill = PlaceAutofill()
    @State private var droppedPin: Coordinate?
    @State private var lookingUp = false
    @State private var saveError: String?
    @State private var confirmingDiscard = false
    /// Called with the saved site, e.g. to use it on the dive being logged.
    private let onSave: ((DiverSite) -> Void)?

    init(site: DiverSite, onSave: ((DiverSite) -> Void)? = nil) {
        _site = State(initialValue: site)
        original = site
        self.onSave = onSave
    }

    private var units: UnitPreferences { env.preferences.units }
    private var isNew: Bool { (try? env.dives.diverSite(id: original.id)) == nil }
    private var submitting: Bool { site.submission != nil }
    private var canSave: Bool {
        !site.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!submitting || site.isPublished || site.canSubmit)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let saveError {
                    Section { Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                Section("Site") {
                    TextField("Site name", text: $site.name)
                        .textInputAutocapitalization(.words)
                }
                locationSection
                Section("Kind of dive") {
                    FlowLayout {
                        ForEach(SiteType.allCases, id: \.self) { type in
                            SelectChip(title: type.title, selected: site.types.contains(type)) { toggle(type) }
                        }
                    }
                    .padding(.vertical, 4)
                }
                DiverSiteDetailsFields(details: $site.details, units: units)
                PublicSubmissionSection(site: $site, registry: .bundled)
            }
            .navigationTitle(isNew ? "New Dive Site" : "Edit Dive Site")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if site != original { confirmingDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave)
                }
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .interactiveDismissDisabled(site != original)
            .sheet(isPresented: $pickingPin) {
                PinPickerView(coordinate: Binding(
                    get: { site.location.coordinate },
                    set: { pin in
                        site.location.coordinate = pin
                        autofill.diverPlacedPin(nil, on: &site.location)
                        droppedPin = pin
                    }
                ))
            }
            .task(id: droppedPin) { await fillFromPin() }
        }
    }

    private var locationSection: some View {
        Section {
            Button { pickingPin = true } label: {
                HStack {
                    Label(site.location.coordinate == nil ? "Drop a pin on the spot" : "Move the pin", systemImage: "mappin")
                    Spacer()
                    if lookingUp {
                        ProgressView().accessibilityLabel(Text("Finding the place"))
                    } else if let pin = site.location.coordinate {
                        Text("\(pin.latitude.formatted(.number.precision(.fractionLength(4)))), \(pin.longitude.formatted(.number.precision(.fractionLength(4))))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            CountryPicker(location: $site.location)
            StatePicker(location: $site.location)
            TextField("Area (island, bay, reef…)", text: $site.location.region)
        } header: {
            Text("Location")
        } footer: {
            Text("Put the pin where you go in, or over the spot you dive.")
        }
    }

    private func toggle(_ type: SiteType) {
        if let index = site.types.firstIndex(of: type) { site.types.remove(at: index) } else { site.types.append(type) }
    }

    /// A dropped pin fills in the country and state not chosen yet.
    private func fillFromPin() async {
        guard let pin = droppedPin else { return }
        lookingUp = true
        defer { lookingUp = false }
        let place = await PlaceGeocoder.place(at: pin)
        guard !Task.isCancelled, site.location.coordinate == pin else { return }
        autofill.diverPlacedPin(place, on: &site.location)
    }

    private func save() {
        do {
            site.name = site.name.trimmingCharacters(in: .whitespacesAndNewlines)
            try env.dives.saveDiverSite(site)
            onSave?(site)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

/// A tappable chip that shows whether it is selected.
struct SelectChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1))
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview("New site") {
    DiverSiteEditor(site: DiverSite())
        .environment(AppEnvironment.preview())
}

#Preview("Submitted, dark") {
    DiverSiteEditor(site: DiverSite.samples[1])
        .environment(AppEnvironment.preview(units: .imperial))
        .preferredColorScheme(.dark)
}

#Preview("Not accepted") {
    DiverSiteEditor(site: DiverSite.samples[3])
        .environment(AppEnvironment.preview())
}
