import SwiftUI
import PelagicKit

/// Profile: the diver's photo, name and highest certification, lifetime
/// totals, a wallet of certification cards, and the way into Settings.
struct ProfileView: View {
    /// Shown from `ProfileButton`: adds a Done button.
    var isSheet = false
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var totals: LogbookTotals?
    @State private var loadError: String?
    @State private var showingSettings = false
    @State private var editingProfile = false
    @State private var editingCertification: Certification?
    @State private var addingCertification = false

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
                    Button { showingSettings = true } label: {
                        HStack {
                            Label("Settings", systemImage: "gearshape")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                    certifications
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Profile")
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
            .sheet(isPresented: $showingSettings) { LogbookSettingsView() }
            .sheet(isPresented: $editingProfile) { EditProfileView() }
            .sheet(isPresented: $addingCertification) { CertificationEditor() }
            .sheet(item: $editingCertification) { CertificationEditor(editing: $0) }
        }
        .task(id: env.dives.revision) { reload() }
    }

    private func header(_ totals: LogbookTotals) -> some View {
        let profile = env.diver.profile
        return Button { editingProfile = true } label: {
            HStack(spacing: 14) {
                DiverAvatar(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name.isEmpty ? String(localized: "Add your name and photo") : profile.name)
                        .font(.headline)
                        .foregroundStyle(profile.name.isEmpty ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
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
                Spacer()
                Image(systemName: "pencil.circle.fill").font(.title2).foregroundStyle(.tint)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Edit your name and photo"))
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

#Preview("Profile, empty, dark") {
    ProfileView().environment(AppEnvironment.preview(dives: [], diver: DiverProfile())).preferredColorScheme(.dark)
}
