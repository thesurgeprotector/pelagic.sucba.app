import SwiftUI
import PelagicKit

/// "Connect Dive Computer" from the + menu. Free for everyone. Without a
/// Bluetooth connector it explains what's coming and points to file import.
struct ConnectComputerView: View {
    let importInstead: () -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var download: DiveComputerDownload?

    init(download: DiveComputerDownload? = nil, importInstead: @escaping () -> Void) {
        self.importInstead = importInstead
        _download = State(initialValue: download)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let download {
                    DiveComputerDownloadView(download: download, importInstead: importInstead)
                } else {
                    BluetoothComingView(importInstead: importInstead)
                }
            }
            .navigationTitle("Dive Computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .onAppear(perform: start)
        .onDisappear { download?.stop() }
    }

    private var isBusy: Bool {
        switch download?.phase {
        case .connecting, .downloading: true
        case .review(let review): !review.new.isEmpty
        default: false
        }
    }

    private func start() {
        guard download == nil, let connector = env.diveComputers else { return }
        let download = DiveComputerDownload(
            connector: connector,
            known: KnownDiveComputers(),
            existingDives: { [env] in try env.dives.allDives() },
            saveDives: { [env] in try env.saveImported($0) }
        )
        self.download = download
        download.search()
    }
}

private struct BluetoothComingView: View {
    let importInstead: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.tint)
                    .padding(.top, 32)
                Text("Bluetooth sync is coming")
                    .font(.title2.bold())
                Text("Soon you'll download dives straight from your dive computer over Bluetooth, with no typing. Until then, export a file from your computer's app or another logbook and import it.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    Label("UDDF, Subsurface and MacDive exports", systemImage: "doc")
                    Label("Garmin FIT files", systemImage: "applewatch")
                    Label("CSV spreadsheets", systemImage: "tablecells")
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button(action: importInstead) {
                    Label("Import from File", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(24)
        }
        .background(Color(.systemGroupedBackground))
    }
}

#Preview("Coming") {
    ConnectComputerView(importInstead: {}).environment(AppEnvironment.preview())
}

#Preview("Coming, dark") {
    ConnectComputerView(importInstead: {}).environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}
