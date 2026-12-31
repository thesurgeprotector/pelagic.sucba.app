import SwiftUI
import PelagicKit

/// "Connect Dive Computer" from the + menu. Free for everyone.
/// Previews for each step are in `DiveComputerDownloadView.swift`.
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
                    ProgressView()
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
        guard download == nil else { return }
        let download = DiveComputerDownload(
            connector: env.diveComputers,
            known: KnownDiveComputers(),
            existingDives: { [env] in try env.dives.allDives() },
            saveDives: { [env] in try env.saveImported($0) }
        )
        self.download = download
        download.search()
    }
}
