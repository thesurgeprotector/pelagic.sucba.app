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
    /// Logbook dives and the ones assigned to this site (Serge, 2026-12-23).
    @State private var allDives: [DiveLog] = []
    @State private var assigned: Set<UUID> = []
    @State private var originalAssigned: Set<UUID> = []
    @State private var choosingDives = false
    /// Photo and video files copied while editing, and how many still are.
    @State private var addedMedia: [SiteMedia] = []
    @State private var importingMedia = 0
    /// Called with the saved site, e.g. to use it on the dive being logged.
    private let onSave: ((DiverSite) -> Void)?
    /// A reviewer edits somebody's submission: nothing is stored here, and
    /// the diver's dives, credit and photos aren't theirs to change.
    private let reviewed: ((SiteFields) -> Void)?
    private let saveTitle: LocalizedStringKey

    init(site: DiverSite, onSave: ((DiverSite) -> Void)? = nil) {
        _site = State(initialValue: site)
        original = site
        self.onSave = onSave
        reviewed = nil
        saveTitle = "Save"
    }

    /// Edits a submission before it is published (or a rejected edit).
    /// `onDone` gets the changed fields.
    init(reviewing site: DiverSite, saveTitle: LocalizedStringKey = "Save", onDone: @escaping (SiteFields) -> Void) {
        _site = State(initialValue: site)
        original = site
        onSave = nil
        reviewed = onDone
        self.saveTitle = saveTitle
    }

    private var units: UnitPreferences { env.preferences.units }
    private var isNew: Bool { (try? env.dives.diverSite(id: original.id)) == nil }
    private var submitting: Bool { site.submission != nil }
    /// Whether submitting still waits for one of these.
    private func needs(_ problems: DiverSite.Problem...) -> Bool {
        if reviewed != nil { return !Set(site.submissionProblems).isDisjoint(with: problems) }
        return submitting && !site.isPublished && !Set(site.submissionProblems).isDisjoint(with: problems)
    }
    private var canSave: Bool {
        if reviewed != nil { return site.canPublish && hasChanges }
        return savable
    }
    private var savable: Bool {
        importingMedia == 0 && !site.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!submitting || site.isPublished || site.canSubmit)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let saveError {
                    Section { Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                Section {
                    TextField("Site name", text: $site.name)
                        .textInputAutocapitalization(.words)
                } header: {
                    NeededHeader("Site", needed: needs(.missingName))
                }
                locationSection
                Section {
                    FlowLayout {
                        ForEach(SiteType.diverChoices, id: \.self) { type in
                            SelectChip(title: type.title, selected: site.types.contains(type)) { toggle(type) }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    NeededHeader("Kind of dive", needed: needs(.missingType))
                }
                DiverSiteDetailsFields(details: $site.details, units: units, needsDescription: needs(.shortDescription), needsAccess: needs(.missingAccess))
                if reviewed == nil {
                    divesSection
                    PublicSubmissionSection(site: $site, registry: env.sites.registry)
                    if submitting, !site.isPublished {
                        SiteMediaSection(site: $site, added: $addedMedia, importing: $importingMedia)
                    }
                }
            }
            .navigationTitle(reviewed != nil ? "Edit Submission" : isNew ? "New Dive Site" : "Edit Dive Site")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { confirmingDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveTitle, action: save).disabled(!canSave)
                }
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) {
                    addedMedia.forEach(env.siteMedia.store.delete)
                    dismiss()
                }
                Button("Keep Editing", role: .cancel) {}
            }
            .interactiveDismissDisabled(hasChanges)
            .sheet(isPresented: $choosingDives) {
                AssignDivesSheet(dives: allDives, assigned: $assigned, siteName: site.name)
            }
            .task {
                guard reviewed == nil, allDives.isEmpty, let dives = try? env.dives.allDives() else { return }
                allDives = dives.sorted { $0.startTime > $1.startTime }
                let here = Set(MyDiveSites.dives(at: original, in: dives).map(\.id))
                assigned = here
                originalAssigned = here
            }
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

    private var hasChanges: Bool { site != original || assigned != originalAssigned || importingMedia > 0 }

    /// The logbook dives at this site, and a way to assign more.
    private var divesSection: some View {
        Section {
            let here = allDives.filter { assigned.contains($0.id) }
            ForEach(here.prefix(5)) { dive in
                VStack(alignment: .leading, spacing: 2) {
                    Text(dive.displayTitle ?? String(localized: "Untitled dive"))
                    Text(dive.startTime.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if here.count > 5 {
                Text("and \(here.count - 5) more").font(.caption).foregroundStyle(.secondary)
            }
            Button(here.isEmpty ? "Assign Dives" : "Change Dives", systemImage: "checklist") { choosingDives = true }
                .disabled(allDives.isEmpty)
        } header: {
            Text("Dives Here")
        } footer: {
            Text("Assigned dives take this site's name, pin and place; their dive shop stays.")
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
            NeededHeader("Location", needed: needs(.missingPin, .missingCountry, .missingPlace))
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
        site.name = site.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // The server goes by the code, and only queues a complete submission.
        if submitting || reviewed != nil { site.fillCountryCode() }
        if let reviewed {
            reviewed(site.fields)
            dismiss()
            return
        }
        do {
            try env.dives.saveDiverSite(site)
            // Assigned dives, and edits to the site, carry onto the logbook.
            let changed = MyDiveSites.applying(site, assigned: assigned, to: allDives)
            if !changed.isEmpty { try env.dives.save(changed) }
            for item in original.media + addedMedia where !site.media.contains(where: { $0.id == item.id }) {
                env.siteMedia.store.delete(item)
            }
            onSave?(site)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

/// A section title that says when submitting the site still needs something
/// in that section.
struct NeededHeader: View {
    let title: LocalizedStringKey
    let needed: Bool

    init(_ title: LocalizedStringKey, needed: Bool) {
        self.title = title
        self.needed = needed
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if needed { Text("Needed to submit").font(.footnote).foregroundStyle(.orange) }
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

#Preview("Reviewer") {
    DiverSiteEditor(reviewing: DiverSite.samples[1]) { _ in }
        .environment(AppEnvironment.preview())
}

#Preview("Not accepted") {
    DiverSiteEditor(site: DiverSite.samples[3])
        .environment(AppEnvironment.preview())
}

/// Pick logbook dives for a site: newest first, searchable, with ticks.
struct AssignDivesSheet: View {
    let dives: [DiveLog]
    @Binding var assigned: Set<UUID>
    let siteName: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                let shown = DiveSearch.filter(dives, query: query)
                if shown.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(shown) { dive in
                    Button {
                        if assigned.contains(dive.id) { assigned.remove(dive.id) } else { assigned.insert(dive.id) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dive.displayTitle ?? String(localized: "Untitled dive")).foregroundStyle(.primary)
                                Text([dive.startTime.formatted(date: .abbreviated, time: .omitted), dive.location.siteName]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: assigned.contains(dive.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(assigned.contains(dive.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                                .font(.title3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(assigned.contains(dive.id) ? .isSelected : [])
                }
            }
            .searchable(text: $query, prompt: "Search your dives")
            .navigationTitle(siteName.isEmpty ? String(localized: "Choose Dives") : siteName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

#Preview("Assign dives") {
    AssignDivesSheet(dives: SampleDives.all, assigned: .constant([SampleDives.all[0].id]), siteName: "Sample Wall (placeholder)")
}

#Preview("Assign dives, empty, dark") {
    AssignDivesSheet(dives: [], assigned: .constant([]), siteName: "")
        .preferredColorScheme(.dark)
}
