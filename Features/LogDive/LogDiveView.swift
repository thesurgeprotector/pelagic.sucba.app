import SwiftUI
import PelagicKit

/// The sections of the log form. Each one collapses.
enum LogSection: String, CaseIterable, Identifiable {
    case details, gas, tech, environment, gear, location, people, notes
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .details: "Dive Details"
        case .gas: "Gas & Consumption"
        case .tech: "Tech Diving"
        case .environment: "Environment"
        case .gear: "Gear"
        case .location: "Location"
        case .people: "Buddies & Guide"
        case .notes: "Notes & Rating"
        }
    }

    var symbol: String {
        switch self {
        case .details: "gauge.with.dots.needle.33percent"
        case .gas: "aqi.medium"
        case .tech: "dial.high"
        case .environment: "thermometer.and.liquid.waves"
        case .gear: "backpack"
        case .location: "mappin.and.ellipse"
        case .people: "person.2"
        case .notes: "note.text"
        }
    }
}

/// Manual entry and editing of a dive. Only the date is required.
struct LogDiveView: View {
    enum Mode { case new, edit }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    let onSave: (DiveLog) -> Void

    @State private var draft: DiveLog
    @State private var expanded: Set<LogSection>
    @State private var history: [DiveLog] = []
    @State private var lockerItems: [GearLockerItem] = []
    @State private var pendingLocker: [GearLockerItem] = []
    @State private var copiedFromLast = false
    /// The gear the default kit filled in, while the diver hasn't changed
    /// it: picking a site can then swap in the gear used there.
    @State private var autoGear: DiveGear?
    /// The dive as it was opened, so sun tags only change when the time or place does.
    private let original: DiveLog?

    init(dive: DiveLog, mode: Mode, focus: LogSection? = nil, onSave: @escaping (DiveLog) -> Void) {
        self.mode = mode
        self.onSave = onSave
        _draft = State(initialValue: dive)
        original = mode == .edit ? dive : nil
        let initial: Set<LogSection> = if let focus { [focus] } else if mode == .new { [.details] } else { [] }
        _expanded = State(initialValue: initial)
        _autoGear = State(initialValue: mode == .new ? dive.gear : nil)
    }

    private var units: UnitPreferences { env.preferences.units }
    private var others: [DiveLog] { history.filter { $0.id != draft.id } }
    private var suggestions: DiveSuggestions { DiveAutofill.suggestions(from: others) }
    private var lastDive: DiveLog? { DiveAutofill.lastDive(before: draft.startTime, in: others) }
    private var automation: LogAutomationSettings { env.preferences.logAutomation }
    /// Nil when automatic numbering is off in Settings.
    private var autoNumber: Int? {
        guard automation.diveNumbers else { return nil }
        return DiveNumbering.number(forNewDiveAt: draft.startTime, among: others.map(DiveNumbering.Entry.init), startingNumber: env.dives.startingNumber)
    }
    private var autoSurfaceInterval: TimeInterval? {
        guard automation.surfaceInterval else { return nil }
        var withoutTyped = draft
        withoutTyped.details.surfaceIntervalOverrideSeconds = nil
        return SurfaceInterval.seconds(for: withoutTyped, in: others)
    }

    var body: some View {
        NavigationStack {
            Form {
                if mode == .new, let lastDive {
                    CopyLastDiveRow(last: lastDive, copied: copiedFromLast) {
                        withAnimation {
                            draft = DiveAutofill.copyingLastDive(lastDive, into: draft)
                            copiedFromLast = true
                        }
                    }
                }
                HeaderFields(draft: $draft, autoNumber: autoNumber)
                ForEach(LogSection.allCases) { section in
                    Section {
                        DisclosureGroup(isExpanded: binding(for: section)) {
                            fields(for: section)
                        } label: {
                            Label(section.title, systemImage: section.symbol).font(.headline)
                        }
                    }
                }
                WarningsSection(warnings: DiveValidation.warnings(for: draft))
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mode == .new ? "Log a Dive" : "Edit Dive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(savingPendingGear(withSunTags(draft)))
                        dismiss()
                    }
                    .bold()
                }
            }
            .task {
                history = (try? env.dives.allDives()) ?? []
                lockerItems = (try? env.dives.lockerItems()) ?? []
            }
            .onChange(of: draft.location.siteName) { _, _ in useSiteGear() }
            .onChange(of: draft.location.siteID) { _, _ in useSiteGear() }
        }
    }

    @ViewBuilder
    private func fields(for section: LogSection) -> some View {
        switch section {
        case .details: DetailsFields(details: $draft.details, units: units, suggestedTypes: suggestions.diveTypes, defaultStop: env.preferences.logging.safetyStop, autoSurfaceInterval: autoSurfaceInterval)
        case .gas: GasFields(dive: $draft, units: units, suggestions: suggestions, showsConsumption: automation.gasConsumption)
        case .tech: TechDivingFields(dive: $draft, units: units, access: env.entitlements.access(to: .techDiving))
        case .environment: EnvironmentFields(environment: $draft.environment, units: units)
        case .gear: GearFields(gear: $draft.gear, units: units, suggestions: suggestions, locker: lockerContext, help: gearHelp)
        case .location: LocationFields(location: $draft.location, suggestions: suggestions, sites: PastDiveSites(dives: others))
        case .people: PeopleFields(people: $draft.people, past: PastPeople(dives: others))
        case .notes: NotesFields(notes: $draft.notes, suggestedTags: suggestions.tags)
        }
    }

    /// Weight suggestion, the calculator and tank alerts for the Gear section.
    private var gearHelp: GearHelp {
        let settings = env.preferences.gear
        let setup = WeightCalculator.Setup(dive: draft)
        let weight = settings.suggestsWeight
            ? WeightCalculator.suggestion(for: setup, history: others, bodyWeightKilograms: settings.bodyWeightKilograms, estimateWithoutHistory: false)?.kilograms
            : nil
        return GearHelp(
            weightSuggestion: weight ?? suggestions.weightKilograms,
            weightSetup: setup,
            history: others,
            tankWarnings: settings.tankAlerts ? TankInspections.outOfDate(on: draft, locker: lockerItems) : []
        )
    }

    /// Default kit "per site": once a site the diver has dived before is
    /// picked, its gear replaces the starting gear, unless the diver has
    /// changed the gear since.
    private func useSiteGear() {
        guard mode == .new, env.preferences.gear.kitMode == .perSite, let autoGear, draft.gear == autoGear,
              let site = GearDefaults.siteGear(for: draft.location, before: draft.startTime, history: others, excluding: draft.id, locker: lockerItems)
        else { return }
        withAnimation {
            draft.gear = site.gear
            self.autoGear = site.gear
        }
    }

    private var lockerContext: GearLockerContext {
        var options: [GearKind: [GearOption]] = [:]
        for kind in GearKind.allCases {
            options[kind] = GearOptions.options(for: kind, locker: lockerItems, dives: others)
        }
        return GearLockerContext(options: options, canSave: env.entitlements.access(to: .gearLocker).canEdit, pending: $pendingLocker)
    }

    /// Night or early morning tag from the sun at the dive's place (Settings >
    /// Automatic Details).
    private func withSunTags(_ dive: DiveLog) -> DiveLog {
        guard automation.sunTags else { return dive }
        return SunTags.applying(to: dive, previous: original)
    }

    /// Saves gear marked "Save to Gear Locker?" that is still on the dive,
    /// and links the locker items to the dive.
    private func savingPendingGear(_ dive: DiveLog) -> DiveLog {
        let stillUsed = pendingLocker.filter { item in
            GearOptions.names(of: item.kind, in: dive.gear).contains { $0.caseInsensitiveCompare(item.name) == .orderedSame }
        }
        guard !stillUsed.isEmpty, let ids = try? env.dives.addToLocker(stillUsed) else { return dive }
        var result = dive
        for id in ids where !result.gear.lockerItemIDs.contains(id) { result.gear.lockerItemIDs.append(id) }
        return result
    }

    private func binding(for section: LogSection) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(section) },
            set: { isOpen in
                if isOpen { expanded.insert(section) } else { expanded.remove(section) }
            }
        )
    }
}

/// "Copy last dive" button with a one-line summary of that dive.
private struct CopyLastDiveRow: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let last: DiveLog
    let copied: Bool
    let action: () -> Void

    var body: some View {
        Section {
            Button(action: action) {
                HStack {
                    Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.title3)
                    VStack(alignment: .leading) {
                        Text(copied ? "Copied from last dive" : "Copy last dive")
                            .font(.headline)
                        Text(summary).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } footer: {
            Text("Fills site, conditions, gear, gas and buddies. Times and depths stay yours.")
        }
    }

    private var summary: String {
        let date = dateTime.date(last.startTime, timeZone: last.timeZone)
        return [last.displayTitle, date].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Number, title and date: always visible.
private struct HeaderFields: View {
    @Binding var draft: DiveLog
    /// Nil when automatic numbering is off.
    let autoNumber: Int?

    var body: some View {
        Section {
            LabeledContent("Dive number") {
                TextField(autoNumber.map { String($0) } ?? String(localized: "None"), value: $draft.manualNumber, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            TextField("Title (optional)", text: $draft.title)
            DatePicker("Entry time", selection: $draft.startTime)
                .environment(\.timeZone, draft.timeZone)
        } footer: {
            if let autoNumber {
                if draft.manualNumber == nil {
                    Text("Numbered automatically as #\(autoNumber). Type a number to set it yourself.")
                } else {
                    Text("Dives after this one count on from #\(draft.manualNumber ?? autoNumber). Clear it to number automatically.")
                }
            } else {
                Text("Automatic dive numbers are off in Settings. Type a number to give this dive one.")
            }
        }
    }
}

private struct WarningsSection: View {
    let warnings: [DiveValidation.Warning]

    var body: some View {
        if !warnings.isEmpty {
            Section {
                ForEach(warnings, id: \.self) { warning in
                    Label(Labels.warning(warning), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("You can still save.")
            }
        }
    }
}

#Preview("New dive") {
    LogDiveView(dive: DiveLog(startTime: .now), mode: .new) { _ in }
        .environment(AppEnvironment.preview())
}

#Preview("New dive, no history, dark") {
    LogDiveView(dive: DiveLog(startTime: .now), mode: .new) { _ in }
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}

#Preview("Edit, imperial") {
    LogDiveView(dive: SampleDives.morningReef, mode: .edit, focus: .gas) { _ in }
        .environment(AppEnvironment.preview(units: .imperial))
}
