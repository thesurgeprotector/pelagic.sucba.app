import SwiftUI
import PelagicKit

/// Profile > My Dive Sites: sites the diver added, each private or sent to
/// the public list, and the sites from their dives they can add here.
struct MyDiveSitesView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var sites: [DiverSite]?
    @State private var fromDives: [DiveSiteOption] = []
    @State private var loadError: String?
    @State private var editing: DiverSite?

    var body: some View {
        List {
            if let loadError {
                Section { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            if !env.siteEdits.edits.isEmpty {
                Section {
                    NavigationLink { SiteEditsView() } label: {
                        LabeledContent {
                            let waiting = env.siteEdits.waiting.count
                            if waiting > 0 { Text("\(waiting) to answer").foregroundStyle(.orange) }
                        } label: {
                            Label("Edits to Your Sites", systemImage: "pencil.line")
                        }
                    }
                }
            }
            if let sites {
                if sites.isEmpty {
                    ContentUnavailableView {
                        Label("No Sites Yet", systemImage: "mappin.and.ellipse")
                    } description: {
                        Text("Add a spot you dive. Keep it to yourself, or submit it to the public dive site list.")
                    } actions: {
                        Button("Add a Site") { editing = DiverSite() }
                    }
                } else {
                    Section {
                        ForEach(sites) { site in
                            Button { editing = site } label: { DiverSiteRow(site: site) }
                                .foregroundStyle(.primary)
                        }
                        .onDelete(perform: delete)
                    } footer: {
                        Text("Deleting a site removes it from your list only. A published site stays public.")
                    }
                }
                if !fromDives.isEmpty {
                    Section {
                        ForEach(fromDives) { option in
                            Button { editing = DiverSite(from: option) } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(option.name).foregroundStyle(.primary)
                                        let place = option.location.placeDescription
                                        if !place.isEmpty { Text(place).font(.caption).foregroundStyle(.secondary) }
                                    }
                                } icon: {
                                    Image(systemName: "plus.circle")
                                }
                            }
                        }
                    } header: {
                        Text("From your dives")
                    } footer: {
                        Text("Sites you've logged that aren't in the public list. Add one to describe it or submit it.")
                    }
                }
            } else if loadError == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("My Dive Sites")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { editing = DiverSite() }
            }
        }
        .sheet(item: $editing) { DiverSiteEditor(site: $0) }
        .task(id: env.dives.revision) { reload() }
    }

    private func reload() {
        do {
            let saved = try env.dives.diverSites()
            sites = saved
            fromDives = MyDiveSites.unsavedSites(dives: try env.dives.allDives(), saved: saved, registry: env.sites.registry)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func delete(at offsets: IndexSet) {
        guard let sites else { return }
        do {
            for index in offsets {
                try env.dives.deleteDiverSite(id: sites[index].id)
                sites[index].media.forEach(env.siteMedia.store.delete)
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// One site with its public status.
struct DiverSiteRow: View {
    let site: DiverSite

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(site.name.isEmpty ? String(localized: "Unnamed site") : site.name)
                let place = site.location.placeDescription
                if !place.isEmpty { Text(place).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            SubmissionBadge(submission: site.submission, needsInfo: !site.canSubmit)
        }
    }
}

/// "Private", "Needs info", "In review", "Public" or "Not accepted".
struct SubmissionBadge: View {
    let submission: SiteSubmission?
    /// Something required is missing, so it doesn't reach the team.
    var needsInfo = false

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var title: LocalizedStringKey {
        switch submission?.status {
        case nil: "Private"
        case .pending: needsInfo ? "Needs info" : "In review"
        case .approved: "Public"
        case .rejected: "Not accepted"
        }
    }

    private var symbol: String {
        switch submission?.status {
        case nil: "lock"
        case .pending: needsInfo ? "exclamationmark.circle" : "hourglass"
        case .approved: "checkmark.seal.fill"
        case .rejected: "xmark.circle"
        }
    }

    private var color: Color {
        switch submission?.status {
        case nil: .secondary
        case .pending: .orange
        case .approved: .green
        case .rejected: .red
        }
    }
}

extension AppEnvironment {
    /// Puts sample sites in a preview's store as if they came from the
    /// server, so their reviews show.
    @MainActor
    func withSampleSites(_ sites: [DiverSite] = DiverSite.samples) -> AppEnvironment {
        _ = try? dives.apply(sites.map { try! SyncRow.encoding($0, id: $0.id, modifiedAt: $0.createdAt) }, table: .diverSites)
        return self
    }
}

#Preview("Sites") {
    NavigationStack { MyDiveSitesView() }
        .environment(AppEnvironment.preview().withSampleSites())
}

#Preview("Empty, dark") {
    NavigationStack { MyDiveSitesView() }
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}

#Preview("Only dives, dark") {
    NavigationStack { MyDiveSitesView() }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}
