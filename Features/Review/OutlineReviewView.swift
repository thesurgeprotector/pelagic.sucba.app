import SwiftUI
import PelagicKit

/// Profile > Dive Site Outlines: every site's outline, to check, adjust or
/// draw by hand, then submit as a file for the team to add (Serge,
/// 2026-12-31). A team tool: needs no account and no signal.
struct OutlineReviewView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showing: Group
    @State private var query = ""
    @State private var opened: OutlineRoute?

    enum Group: Hashable { case outlines, without }

    init(showing: Group = .outlines) { _showing = State(initialValue: showing) }

    private var store: OutlineReviewStore { env.outlines }

    /// Every curated site with its status, by name.
    private var rows: [(site: RegistrySite, status: OutlineStatus)] {
        env.sites.registry.sites
            .filter { $0.credit == nil }
            .map { ($0, store.status(of: $0)) }
            .sorted { $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }
    }

    var body: some View {
        let rows = rows
        let group = rows.filter { isOutlined($0.site, $0.status) == (showing == .outlines) }
        let shown = group.filter { matches($0.site) }
        let toCheck = shown.filter { !$0.status.isChecked }
        let checked = shown.filter { $0.status.isChecked }
        let order = (toCheck + checked).map(\.site)
        List {
            if let error = store.saveError {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            submitSection
            Section {
                Picker("Show", selection: $showing) {
                    Text("Outlines").tag(Group.outlines)
                    Text("No Outline").tag(Group.without)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(group.count { $0.status.isChecked }) of \(group.count) checked")
                    if showing == .without { Text("These show as a pin or a circle. Open one to check it or draw an outline.") }
                }
            }
            section("To check", toCheck, order)
            section("Checked", checked, order)
        }
        .overlay {
            if env.sites.registry.sites.isEmpty {
                ContentUnavailableView("Couldn't load dive sites", systemImage: "exclamationmark.triangle", description: Text("The dive site list that comes with the app could not be read. Reinstalling the app should fix it."))
            } else if shown.isEmpty, !query.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query, prompt: "Site, island or country")
        .navigationTitle("Dive Site Outlines")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { OutlineStepper(route: $0) }
    }

    /// Sites with an outline now, or one drawn and waiting to be added.
    private func isOutlined(_ site: RegistrySite, _ status: OutlineStatus) -> Bool { site.outline != nil || status == .changed }

    private func matches(_ site: RegistrySite) -> Bool {
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty || "\(site.name) \(site.placeDescription())".localizedStandardContains(words)
    }

    @ViewBuilder
    private var submitSection: some View {
        let waiting = store.unsubmitted.count
        Section {
            if waiting > 0 {
                Button { store.submit() } label: {
                    Label("Submit ^[\(waiting) Site](inflect: true)", systemImage: "paperplane.fill").font(.headline).frame(maxWidth: .infinity)
                }
            }
            if let file = store.lastSubmission {
                ShareLink(item: file) { Label("Share the Last Submission", systemImage: "square.and.arrow.up") }
            }
        } footer: {
            if waiting > 0 {
                Text("Your work is saved on this device as you go. Submit whenever you like; you can still change an outline and send it again.")
            } else if store.lastSubmission != nil {
                Label("Everything is submitted. Now tell Claude it's ready.", systemImage: "checkmark.circle.fill")
            } else {
                Text("Open a site to check its outline. What you approve or draw collects here until you submit it.")
            }
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ rows: [(site: RegistrySite, status: OutlineStatus)], _ order: [RegistrySite]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows, id: \.site.id) { row in
                    Button { opened = OutlineRoute(sites: order, start: row.site.id) } label: { OutlineRow(site: row.site, status: row.status) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

/// The sites to step through, in the list's order when it was opened.
struct OutlineRoute: Hashable {
    let sites: [RegistrySite]
    let start: UUID

    static func == (a: Self, b: Self) -> Bool { a.start == b.start && a.sites.count == b.sites.count }
    func hash(into hasher: inout Hasher) { hasher.combine(start) }
}

private struct OutlineRow: View {
    let site: RegistrySite
    let status: OutlineStatus

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(site.name)
                Text("\(Countries.flag(for: site.countryCode)) \(site.placeDescription())").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            badge
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var badge: some View {
        switch status {
        case .toCheck, .noOutline: EmptyView()
        case .approved: Label("Approved", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(.green)
        case .changed: Text("Changed").font(.caption.weight(.semibold)).foregroundStyle(.orange)
        case .added: Text("In the app").font(.caption.weight(.semibold)).foregroundStyle(.green)
        }
    }
}

/// One site at a time, with the next one a tap away.
private struct OutlineStepper: View {
    let route: OutlineRoute
    @Environment(\.dismiss) private var dismiss
    @State private var current: UUID?

    private var index: Int { route.sites.firstIndex { $0.id == (current ?? route.start) } ?? 0 }

    var body: some View {
        let site = route.sites[index]
        OutlineEditorView(site: site, position: "\(index + 1) of \(route.sites.count)",
                          previous: index > 0 ? { current = route.sites[index - 1].id } : nil,
                          next: index + 1 < route.sites.count ? { current = route.sites[index + 1].id } : nil,
                          close: { dismiss() })
            .id(site.id)
    }
}

#Preview("Outlines") {
    NavigationStack { OutlineReviewView() }.environment(AppEnvironment.preview())
}

#Preview("Some done, dark") {
    let sites = DiveSiteRegistry.bundled.sites.filter { $0.outline != nil }
    NavigationStack { OutlineReviewView() }
        .environment(AppEnvironment.preview(outlines: .temporary([
            OutlineDecision(site: sites[0], shape: OutlineShape(sites[0].outline)),
            OutlineDecision(site: sites[1], shape: OutlineShape()),
        ])))
        .preferredColorScheme(.dark)
}

#Preview("No outline") {
    NavigationStack { OutlineReviewView(showing: .without) }.environment(AppEnvironment.preview())
}

#Preview("Sites unreadable, dark") {
    let env = AppEnvironment(entitlements: .defaultForBuild(), backend: .unavailable(.fileMissing), dives: .inMemory(), preferences: PreferencesStore(),
                             sites: SiteRegistryStore(remote: nil, base: { DiveSiteRegistry(sites: []) }))
    NavigationStack { OutlineReviewView() }.environment(env).preferredColorScheme(.dark)
}
