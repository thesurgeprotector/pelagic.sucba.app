import SwiftUI
import PelagicKit

/// Profile tab: lifetime totals and the way into Settings. Accounts and
/// the diver's own profile come with sync.
struct ProfileView: View {
    /// Shown from `ProfileButton`: adds a Done button.
    var isSheet = false
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var totals: LogbookTotals?
    @State private var loadError: String?
    @State private var showingSettings = false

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
        }
        .task(id: env.dives.revision) { reload() }
    }

    private func header(_ totals: LogbookTotals) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(env.entitlements.isPro ? Brand.proName : Brand.appName).font(.headline)
                if let first = totals.firstDive {
                    Text("Diving since \(first.formatted(.dateTime.year()))").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("Log your first dive to start your stats.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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
    ProfileView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
}
