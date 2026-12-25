import SwiftUI
import PelagicKit

/// One scanned dive under the page it came from. Anything the reader wasn't
/// sure of says why.
struct PaperDraftCheckView: View {
    @Environment(AppEnvironment.self) private var env
    let scan: PaperLogScan
    let id: UUID
    @Binding var path: [UUID]
    @State private var page: UIImage?
    @State private var past = PastPeople(dives: [])
    @State private var editingAll = false

    var body: some View {
        if let draft = scan.draft(id) {
            VStack(spacing: 0) {
                if let page {
                    ZoomablePage(image: page).containerRelativeFrame(.vertical) { height, _ in height * 0.36 }
                    Divider()
                }
                form(draft)
            }
            .navigationTitle(position)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("All Fields") { editingAll = true }
                }
            }
            .safeAreaInset(edge: .bottom) { buttons(draft) }
            .sheet(isPresented: $editingAll) {
                LogDiveView(dive: draft.dive, mode: .edit) { edited in scan.change(id) { $0.update(edited) } }
            }
            .task(id: id) {
                page = scan.pages.indices.contains(draft.page) ? UIImage(data: scan.pages[draft.page]) : nil
                past = PastPeople(dives: (try? env.dives.allDives()) ?? [])
            }
        }
    }

    private var position: String {
        let index = (scan.drafts.firstIndex { $0.id == id } ?? 0) + 1
        return String(localized: "Dive \(index) of \(scan.drafts.count)")
    }

    private var dive: Binding<DiveLog> {
        Binding(
            get: { scan.draft(id)?.dive ?? DiveLog(startTime: .now) },
            set: { edited in scan.change(id) { $0.update(edited) } }
        )
    }

    private func form(_ draft: PaperLogDraft) -> some View {
        Form {
            if draft.mayBeLogged {
                Section {
                    Label("A dive like this one is already in your logbook. Skip it if it's the same dive.", systemImage: "square.on.square")
                        .foregroundStyle(.orange)
                }
            }
            PaperDraftFields(dive: dive, doubts: draft.doubts, units: env.preferences.units, needsDate: draft.needsDate) {
                scan.change(id) { $0.confirmDate() }
            }
            Section("People") {
                PeopleFields(people: dive.people, past: past)
                PaperDoubtNote(doubt: draft.doubts[.buddies] ?? draft.doubts[.guide])
            }
            Section("Notes") {
                TextField("Notes", text: dive.notes.text, axis: .vertical)
                PaperDoubtNote(doubt: draft.doubts[.notes])
            }
            if !draft.leftover.isEmpty {
                Section {
                    ForEach(Array(draft.leftover.enumerated()), id: \.offset) { _, line in
                        HStack {
                            Text(line)
                            Spacer()
                            Button("Add to Notes") { scan.change(id) { $0.addLeftoverToNotes(line) } }
                                .font(.footnote)
                                .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("Also on the page")
                } footer: {
                    Text("These didn't fit a field. They're dropped unless you add them.")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .id(id)
    }

    private func buttons(_ draft: PaperLogDraft) -> some View {
        VStack(spacing: 6) {
            if draft.needsDate {
                Text("Set the date first.").font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Button {
                    scan.skip(id)
                    advance()
                } label: { Text("Skip").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button {
                    scan.markChecked(id)
                    advance()
                } label: { Text("Looks Right").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.needsDate)
            }
            .controlSize(.large)
        }
        .padding()
        .background(.bar)
    }

    /// On to the next unchecked dive, or back to the list.
    private func advance() {
        path = scan.nextToCheck(after: id).map { [$0] } ?? []
    }
}

/// The fields a logbook page usually has.
private struct PaperDraftFields: View {
    @Binding var dive: DiveLog
    let doubts: [PaperLogDraft.Field: PaperLogDraft.Doubt]
    let units: UnitPreferences
    let needsDate: Bool
    let confirmDate: () -> Void

    var body: some View {
        Section("Dive") {
            checked(.site) { LabeledContent("Site") { TextField("Name", text: $dive.location.siteName).multilineTextAlignment(.trailing) } }
            checked(.date) {
                DatePicker("Date", selection: $dive.startTime, displayedComponents: .date)
                if needsDate { Button("Use This Date", action: confirmDate) }
            }
            checked(.time) { DatePicker("Entry time", selection: $dive.startTime, displayedComponents: .hourAndMinute) }
            checked(.maxDepth) { MeasureField(title: "Max depth", value: $dive.details.maxDepthMeters, kind: .length, units: units) }
            checked(.duration) { MinutesField(title: "Dive time", seconds: $dive.details.durationSeconds) }
            if dive.details.bottomTimeSeconds != nil {
                MinutesField(title: "Bottom time", seconds: $dive.details.bottomTimeSeconds)
            }
            if dive.details.averageDepthMeters != nil {
                checked(.averageDepth) { MeasureField(title: "Average depth", value: $dive.details.averageDepthMeters, kind: .length, units: units) }
            }
            if dive.details.surfaceIntervalOverrideSeconds != nil {
                checked(.surfaceInterval) { MinutesField(title: "Surface interval", seconds: $dive.details.surfaceIntervalOverrideSeconds) }
            }
        }
        .environment(\.timeZone, dive.timeZone)
        Section("Tank") {
            checked(.startPressure) { MeasureField(title: "Start pressure", value: tank(\.startPressureBar), kind: .pressure, units: units) }
            checked(.endPressure) { MeasureField(title: "End pressure", value: tank(\.endPressureBar), kind: .pressure, units: units) }
            checked(.gas) { NumberField(title: "Oxygen", value: oxygenPercent, suffix: "%", placeholder: "21", fractionDigits: 0) }
        }
        Section("Conditions") {
            checked(.waterTemperature) { MeasureField(title: "Water temperature", value: $dive.environment.bottomTemperatureCelsius, kind: .temperature, units: units) }
            if dive.environment.surfaceTemperatureCelsius != nil {
                checked(.surfaceTemperature) { MeasureField(title: "Surface temperature", value: $dive.environment.surfaceTemperatureCelsius, kind: .temperature, units: units) }
            }
            if dive.environment.airTemperatureCelsius != nil {
                checked(.airTemperature) { MeasureField(title: "Air temperature", value: $dive.environment.airTemperatureCelsius, kind: .temperature, units: units) }
            }
            checked(.visibility) { MeasureField(title: "Visibility", value: $dive.environment.visibilityMeters, kind: .length, units: units) }
            checked(.weight) { MeasureField(title: "Weight", value: $dive.gear.weightKilograms, kind: .weight, units: units) }
        }
    }

    private func checked(_ field: PaperLogDraft.Field, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
            PaperDoubtNote(doubt: doubts[field])
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    private func tank(_ value: WritableKeyPath<TankUse, Double?>) -> Binding<Double?> {
        Binding(get: { dive.gas.primary?[keyPath: value] }, set: { new in
            guard new != dive.gas.primary?[keyPath: value] else { return }
            var tank = dive.gas.primary ?? TankUse()
            tank[keyPath: value] = new
            dive.gas.primary = tank
        })
    }

    private var oxygenPercent: Binding<Double?> {
        Binding(get: { dive.gas.primary.map { ($0.mix.oxygen * 100).rounded() } }, set: { new in
            guard let new, new != dive.gas.primary.map({ ($0.mix.oxygen * 100).rounded() }), (1...100).contains(new) else { return }
            var tank = dive.gas.primary ?? TankUse()
            tank.mix = .nitrox(new)
            dive.gas.primary = tank
        })
    }
}

/// Why a value needs a second look, in one short line. Empty without a doubt.
private struct PaperDoubtNote: View {
    let doubt: PaperLogDraft.Doubt?

    var body: some View {
        if let doubt {
            // Not a Label: forms indent those and space out the icon.
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                Text(text(doubt))
            }
            .font(.caption)
            .foregroundStyle(.orange)
        }
    }

    private func text(_ doubt: PaperLogDraft.Doubt) -> LocalizedStringKey {
        switch doubt {
        case .missing: "Not found on the page"
        case .unclear: "Hard to read"
        case .corrected: "Spelling corrected"
        case .dayOrMonth: "The day and month could be the other way round"
        case .yearAssumed: "No year on the page"
        case .amOrPm: "Morning or afternoon?"
        case .unitAssumed: "No unit on the page"
        case .inferred: "Worked out from the rest of the page"
        case .unlikely: "Looks unusual"
        }
    }
}

extension PaperLogScan {
    /// Placeholder drafts for previews.
    static var sample: PaperLogScan {
        var first = PaperLogDraft(dive: SampleDives.morningReef, doubts: [.date: .dayOrMonth, .maxDepth: .unitAssumed], leftover: ["Rode the current back"], mayBeLogged: true)
        first.dive.id = UUID()
        let second = PaperLogDraft(dive: SampleDives.afternoonReef, status: .checked)
        let third = PaperLogDraft(dive: DiveLog(startTime: .now), doubts: [.date: .missing, .site: .missing, .time: .missing, .maxDepth: .missing])
        return .preview(.review, drafts: [first, second, third], pages: samplePages, emptyPages: [1, 3])
    }

    private static var samplePages: [Data] {
        #if DEBUG
        SamplePaperPages.all
        #else
        []
        #endif
    }
}

@MainActor
private func checkPreview(_ index: Int) -> some View {
    let scan = PaperLogScan.sample
    return NavigationStack { PaperDraftCheckView(scan: scan, id: scan.drafts[index].id, path: .constant([])) }
        .environment(AppEnvironment.preview())
}

#Preview("Check") { checkPreview(0) }
#Preview("Check, no date, dark") { checkPreview(2).preferredColorScheme(.dark) }
