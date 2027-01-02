import SwiftUI
import PelagicKit

/// Profile: the diver's photo, name and highest certification, lifetime
/// totals and a wallet of certification cards. Settings live on the Dive
/// Log tab.
struct ProfileView: View {
    /// Shown from `ProfileButton`: adds a Done button.
    var isSheet = false
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var totals: LogbookTotals?
    @State private var loadError: String?
    @State private var editingProfile = false
    @State private var editingCertification: Certification?
    @State private var addingCertification = false
    @State private var showingAccount = false

    private var units: UnitPreferences { env.preferences.units }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let loadError {
                        Label(loadError, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let totals {
                        header(totals)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            StatCard(label: "Dives", value: totals.diveCount.formatted(), systemImage: "number")
                            StatCard(label: "Time underwater", value: Formatting.duration(totals.totalTimeSeconds), systemImage: "clock")
                            StatCard(label: "Deepest", value: totals.deepestMeters.map { Formatting.measure($0, .length, units) } ?? "–", systemImage: "arrow.down.to.line")
                            StatCard(label: "Longest", value: totals.longestSeconds.map(Formatting.duration) ?? "–", systemImage: "timer")
                            StatCard(label: "Coldest", value: totals.coldestCelsius.map { Formatting.measure($0, .temperature, units) } ?? "–", systemImage: "thermometer.snowflake")
                            StatCard(label: "Countries", value: totals.countryCount.formatted(), systemImage: "globe", detail: String(localized: "\(totals.siteCount) sites"))
                        }
                    } else if loadError == nil {
                        ProgressView().padding(.top, 60)
                    }
                    accountCard
                    if env.reviews.isReviewer { reviewCard }
                    if showsOutlines { outlinesCard }
                    certifications
                    stampsCard
                    lifeListCard
                    sitesCard
                    shopsCard
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Profile")
            .toolbar {
                // Always reachable, however long the page gets.
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingAccount = true } label: {
                        Image(systemName: syncSymbol)
                    }
                    .accessibilityLabel(Text("Account & Sync"))
                }
                if isSheet {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
            .sheet(isPresented: $editingProfile) { EditProfileView() }
            .sheet(isPresented: $addingCertification) { CertificationEditor() }
            .sheet(item: $editingCertification) { CertificationEditor(editing: $0) }
            .sheet(isPresented: $showingAccount) { AccountView() }
        }
        .task(id: env.dives.revision) { reload() }
        .task { await env.reviews.reload() }
        .task { await env.siteEdits.reload() }
    }

    /// Submissions waiting for the team. Only reviewer accounts see it.
    private var reviewCard: some View {
        NavigationLink { ReviewSubmissionsView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal").font(.title3).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review Submissions").font(.headline).foregroundStyle(.primary)
                    Text(reviewSummary).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    /// The outline tool is for the team. Debug builds always show it: the
    /// phone can't sign in yet (Serge, 2026-12-31).
    private var showsOutlines: Bool {
        #if DEBUG
        true
        #else
        env.reviews.isReviewer
        #endif
    }

    private var outlinesCard: some View {
        NavigationLink { OutlineReviewView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "lasso").font(.title3).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dive Site Outlines").font(.headline).foregroundStyle(.primary)
                    Text("Check, adjust and draw them").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var reviewSummary: String {
        let count = env.reviews.queue.count
        switch env.reviews.state {
        case .loading: return String(localized: "Checking…")
        case .failed where count == 0: return String(localized: "Couldn't check for submissions")
        default: return count == 0 ? String(localized: "Nothing waiting") : String(localized: "\(count) waiting")
        }
    }

    private func header(_ totals: LogbookTotals) -> some View {
        let profile = env.diver.profile
        return VStack(spacing: 14) {
            Button { editingProfile = true } label: {
                DiverAvatar(size: 104)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .tint)
                            .background(Circle().fill(Color(.systemGroupedBackground)).padding(-2))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Edit your name, tagline and photo"))

            Button { editingProfile = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name.isEmpty ? String(localized: "Add your name and photo") : profile.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(profile.name.isEmpty ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    if !profile.tagline.isEmpty {
                        Text(profile.tagline)
                            .font(.subheadline.italic())
                            .foregroundStyle(.secondary)
                    }
                    if let top = profile.highestCertification {
                        Label(top.course.displayName, systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.tint)
                    }
                    if let first = totals.firstDive {
                        Text("Diving since \(first.formatted(.dateTime.year()))").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Log your first dive to start your stats.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if env.entitlements.isPro {
                        Text(Brand.proName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var certifications: some View {
        let cards = env.diver.profile.sortedCertifications
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Certifications").font(.title3.weight(.bold))
                Spacer()
                Button("Add", systemImage: "plus") { addingCertification = true }
                    .font(.subheadline.weight(.medium))
            }
            if cards.isEmpty {
                Button { addingCertification = true } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "creditcard").font(.largeTitle).foregroundStyle(.tint)
                        Text("Add your certification cards").font(.headline)
                        Text("Keep your card numbers with you on every trip.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.tint.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    )
                }
                .buttonStyle(.plain)
            } else {
                CertificationWallet(certifications: cards) { editingCertification = $0 }
            }
        }
        .padding(.top, 8)
    }

    /// My Dive Sites: sites the diver added, and their submissions to the
    /// public list (Serge, 2026-12-12).
    private var sitesCard: some View {
        NavigationLink { MyDiveSitesView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "mappin.and.ellipse").font(.title3).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("My Dive Sites").font(.headline).foregroundStyle(.primary)
                    Text(sitesSummary).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    /// Every species logged (free for everyone).
    private var stampsCard: some View {
        NavigationLink { StampsView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "seal").font(.title3).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stamps").font(.headline).foregroundStyle(.primary)
                    Text(stampsSummary).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var stampsSummary: String {
        _ = env.dives.revision
        let stamps = StampBook.stamps(dives: (try? env.dives.allDives()) ?? [], certifications: env.diver.profile.certifications)
        let summary = StampSummary(stamps)
        return summary.earned == 0 ? String(localized: "Log a dive to earn your first stamp") : String(localized: "\(summary.earned) of \(summary.total) stamped")
    }

    private var lifeListCard: some View {
        NavigationLink { LifeListView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "fish").font(.title3).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Life List").font(.headline).foregroundStyle(.primary)
                    Text(lifeListSummary).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var lifeListSummary: String {
        _ = env.dives.revision
        let count = LifeList.entries(from: (try? env.dives.allDives()) ?? []).count
        return count == 0 ? String(localized: "Species you log show up here") : String(localized: "\(count) species")
    }

    private var sitesSummary: String {
        _ = env.dives.revision
        let sites = (try? env.dives.diverSites()) ?? []
        if sites.isEmpty { return String(localized: "Add your spots, and submit them to the public list") }
        let edited = env.siteEdits.waiting.count
        if edited > 0 { return String(localized: "\(sites.count) saved, \(edited) edited by the team") }
        let inReview = sites.filter { $0.submission?.status == .pending }.count
        return inReview == 0 ? String(localized: "\(sites.count) saved") : String(localized: "\(sites.count) saved, \(inReview) in review")
    }

    /// My Shops and Dive Centers (Serge, 2026-12-10).
    private var shopsCard: some View {
        NavigationLink { MyShopsView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "storefront").font(.title3).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("My Shops and Dive Centers").font(.headline).foregroundStyle(.primary)
                    Text(shopsSummary).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var shopsSummary: String {
        let count = env.diver.profile.shops.count
        return count == 0 ? String(localized: "Where you buy gear and who you dive with") : String(localized: "\(count) saved")
    }

    private var syncSymbol: String {
        switch env.sync.status {
        case .idle, .syncing: "checkmark.icloud"
        case .offline: "icloud.slash"
        case .failed: "exclamationmark.icloud"
        case .signedOut, .off: "person.crop.circle.badge.plus"
        }
    }

    /// Account & Sync: sign-in state and sync status; opens `AccountView`.
    private var accountCard: some View {
        Button { showingAccount = true } label: {
            HStack {
                SyncStatusRow(status: env.sync.status, lastSyncedAt: env.sync.lastSyncedAt)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .accessibilityHint(Text("Opens Account & Sync"))
    }

    private func reload() {
        do {
            totals = LogbookTotals(dives: try env.dives.allDives())
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

#Preview("Profile") {
    ProfileView().environment(AppEnvironment.preview())
}

#Preview("Profile, reviewer") {
    ProfileView().environment(AppEnvironment.preview(reviews: SubmissionReviews(previewQueue: .sample)))
}

#Preview("Profile, empty, dark") {
    ProfileView().environment(AppEnvironment.preview(dives: [], diver: DiverProfile())).preferredColorScheme(.dark)
}
