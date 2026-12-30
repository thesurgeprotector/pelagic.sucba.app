import SwiftUI
import PelagicKit

/// Every stamp on one screen (free), grouped by kind: earned ones in ink with
/// their date, locked ones faint with what earns them. All tiles are one size;
/// tapping a stamp opens its full design, and "Open Passport" shows them
/// pressed into the logbook (Serge, 2026-12-15).
struct StampsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var stamps: [Stamp]?
    @State private var loadError: String?
    @State private var selected: Stamp?
    @State private var showingPassport = false

    var body: some View {
        content
            .navigationTitle("Stamps")
            .sheet(item: $selected) { StampDetailView(stamp: $0) }
            .fullScreenCover(isPresented: $showingPassport) { PassportView(stamps: stamps ?? [], diverName: env.diver.profile.name) }
            .task(id: env.dives.revision) { reload() }
    }

    @ViewBuilder
    private var content: some View {
        if let loadError {
            ContentUnavailableView {
                Label("Couldn't load your stamps", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Try Again") { reload() }
            }
        } else if let stamps {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    StampsHeader(summary: StampSummary(stamps), units: env.preferences.units) { showingPassport = true }
                    if !stamps.contains(where: \.isEarned) {
                        ContentUnavailableView {
                            Label("No stamps yet", systemImage: "seal")
                        } description: {
                            Text("Log your first dive to get your first stamp. Every dive, country and certification adds to your passport.")
                        }
                    }
                    ForEach(Stamp.Category.allCases, id: \.self) { category in
                        let group = stamps.filter { $0.category == category }
                        if !group.isEmpty {
                            StampSection(title: StampText.category(category), stamps: group, units: env.preferences.units) { selected = $0 }
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
        } else {
            ProgressView()
        }
    }

    private func reload() {
        do {
            stamps = StampBook.stamps(dives: try env.dives.allDives(), certifications: env.diver.profile.certifications)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

private struct StampsHeader: View {
    let summary: StampSummary
    let units: UnitPreferences
    let openPassport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(summary.earned)").font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
                Text("of \(summary.total) stamped").font(.title3).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(summary.earned), total: Double(max(summary.total, 1)))
            if let next = summary.next {
                HStack {
                    Image(systemName: "seal").foregroundStyle(.tint)
                    Text("Next: \(StampText.title(next))").font(.subheadline.weight(.medium))
                    Spacer()
                    if let progress = StampText.progress(next, units: units) {
                        Text(progress).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            Button(action: openPassport) {
                Label("Open Passport", systemImage: "book.closed")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(summary.earned == 0)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct StampSection: View {
    let title: String
    let stamps: [Stamp]
    let units: UnitPreferences
    let select: (Stamp) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("\(stamps.filter(\.isEarned).count) of \(stamps.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: 3), alignment: .center, spacing: 16) {
                ForEach(stamps) { stamp in
                    Button { select(stamp) } label: { StampTile(stamp: stamp, units: units) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

/// One standard-size tile, whatever the stamp's passport size: the art,
/// then the name (always shown), then the date or what earns it. The art
/// stays level across a row however many lines the text takes.
private struct StampTile: View {
    let stamp: Stamp
    let units: UnitPreferences

    var body: some View {
        VStack(spacing: 6) {
            StampArtwork(stamp: stamp, width: 96, locked: !stamp.isEarned)
                .frame(width: 100, height: 100)
            VStack(spacing: 2) {
                Text(StampText.label(stamp))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var detail: String {
        if stamp.isEarned {
            return stamp.earnedOn?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "Stamped")
        }
        return StampText.requirement(stamp.requirement, units: units)
    }
}

enum StampFlag {
    /// Flag emoji from an ISO 3166-1 alpha-2 code.
    static func emoji(_ code: String) -> String {
        var flag = String.UnicodeScalarView()
        for scalar in code.uppercased().unicodeScalars {
            if let regional = Unicode.Scalar(127_397 + scalar.value) { flag.append(regional) }
        }
        return String(flag)
    }
}

#Preview("Stamps") {
    NavigationStack { StampsView() }.environment(AppEnvironment.preview())
}

#Preview("Stamps, empty, dark") {
    NavigationStack { StampsView() }
        .environment(AppEnvironment.preview(dives: [], diver: DiverProfile()))
        .preferredColorScheme(.dark)
}

#Preview("Stamps, imperial") {
    NavigationStack { StampsView() }.environment(AppEnvironment.preview(units: .imperial))
}
