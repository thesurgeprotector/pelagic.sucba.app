import SwiftUI
import PelagicKit

/// Every dive found on the pages, and how far the checking has got.
struct PaperDraftList: View {
    @Environment(AppEnvironment.self) private var env
    let scan: PaperLogScan
    let open: (UUID) -> Void

    private var checked: Int { scan.checked.count }

    var body: some View {
        List {
            Section {
                ForEach(scan.drafts) { draft in
                    Button { open(draft.id) } label: {
                        PaperDraftRow(draft: draft, units: env.preferences.units)
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button("Skip") { scan.skip(draft.id) }
                    }
                }
            } header: {
                Text(scan.drafts.count == 1 ? "1 dive found" : "\(scan.drafts.count) dives found")
            } footer: {
                Text("Handwriting is easy to misread, so compare each dive with its page. Only the ones you've checked are added.")
            }
            if !scan.emptyPages.isEmpty {
                Section {
                    Label("No dive found on page \(scan.emptyPages.map { ($0 + 1).formatted() }.formatted(.list(type: .and)))", systemImage: "doc.questionmark")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if let next = scan.nextToCheck() {
                    button(checked == 0 ? "Start Checking" : "Check Next Dive", prominent: true) { open(next) }
                    if checked > 0 { button(addTitle, prominent: false, action: scan.save) }
                } else {
                    button(addTitle, prominent: true, action: scan.save).disabled(checked == 0)
                }
            }
            .padding()
            .background(.bar)
        }
    }

    private var addTitle: LocalizedStringKey {
        checked == 1 ? "Add 1 Checked Dive" : "Add \(checked) Checked Dives"
    }

    @ViewBuilder
    private func button(_ title: LocalizedStringKey, prominent: Bool, action: @escaping () -> Void) -> some View {
        let label = Text(title).frame(maxWidth: .infinity)
        if prominent {
            Button(action: action) { label }.buttonStyle(.borderedProminent).controlSize(.large)
        } else {
            Button(action: action) { label }.buttonStyle(.bordered).controlSize(.large)
        }
    }
}

private struct PaperDraftRow: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let draft: PaperLogDraft
    let units: UnitPreferences

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.dive.displayTitle ?? String(localized: "No site")).font(.headline)
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
                if let note { Text(note).font(.caption).foregroundStyle(.orange) }
            }
            Spacer()
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(draft.status == .checked ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .accessibilityLabel(statusLabel)
        }
        .opacity(draft.status == .skipped ? 0.45 : 1)
        .contentShape(.rect)
    }

    private var symbol: String {
        switch draft.status {
        case .toCheck: "chevron.right"
        case .checked: "checkmark.circle.fill"
        case .skipped: "minus.circle"
        }
    }

    private var statusLabel: Text {
        switch draft.status {
        case .toCheck: Text("To check")
        case .checked: Text("Checked")
        case .skipped: Text("Skipped")
        }
    }

    private var summary: String {
        let dive = draft.dive
        var parts = [draft.needsDate ? String(localized: "No date") : dateTime.date(dive.startTime, timeZone: dive.timeZone)]
        if let depth = dive.details.maxDepthMeters { parts.append(Formatting.measure(depth, .length, units)) }
        if let duration = dive.details.durationSeconds { parts.append(Formatting.duration(duration)) }
        return parts.joined(separator: " · ")
    }

    private var note: String? {
        guard draft.status == .toCheck else { return nil }
        if draft.mayBeLogged { return String(localized: "May already be in your logbook") }
        let count = draft.doubts.count
        return count == 0 ? nil : count == 1 ? String(localized: "1 thing to look at") : String(localized: "\(count) things to look at")
    }
}
