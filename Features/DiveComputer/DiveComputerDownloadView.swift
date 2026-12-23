import SwiftUI
import PelagicKit

/// The steps of a Bluetooth download, drawn from `DiveComputerDownload.phase`.
struct DiveComputerDownloadView: View {
    let download: DiveComputerDownload
    let importInstead: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content
            // A long download must not stop because the screen locked.
            .onChange(of: isDownloading, initial: true) { _, busy in
                UIApplication.shared.isIdleTimerDisabled = busy
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var isDownloading: Bool {
        switch download.phase {
        case .connecting, .downloading: true
        default: false
        }
    }

    @ViewBuilder
    private var content: some View {
        switch download.phase {
        case .idle:
            ProgressView()
        case .searching(let computers):
            NearbyComputersList(computers: computers, download: download, importInstead: importInstead)
        case .connecting(let computer):
            DownloadProgress(title: String(localized: "Connecting to \(computer.displayName)…"), progress: nil, dives: 0)
        case .downloading(let computer, let progress, let dives):
            DownloadProgress(title: computer.displayName, progress: progress, dives: dives)
        case .review(let review):
            DownloadReview(review: review) { download.save(review) } downloadEverything: {
                download.download(from: review.computer, everything: true)
            }
        case .failed(let error):
            DownloadFailed(error: error, tryAgain: download.search, importInstead: importInstead)
        case .saveFailed(let message):
            ContentUnavailableView {
                Label("Couldn't save your dives", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again", action: download.search)
            }
        case .saved(let count):
            ContentUnavailableView {
                Label("Added \(count) dives", systemImage: "checkmark.circle")
            } description: {
                Text("They're in your logbook now. Open one to add the site, gear and photos.")
            } actions: {
                Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct NearbyComputersList: View {
    let computers: [NearbyDiveComputer]
    let download: DiveComputerDownload
    let importInstead: () -> Void

    var body: some View {
        List {
            Section {
                ForEach(computers) { computer in
                    Button { download.download(from: computer) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(computer.displayName).font(.headline)
                                Text(download.hasDownloaded(from: computer) ? "Get new dives" : "Get all dives")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.down.circle").foregroundStyle(.tint)
                        }
                        .contentShape(.rect)
                    }
                    .foregroundStyle(.primary)
                }
                HStack(spacing: 12) {
                    ProgressView()
                    Text(computers.isEmpty ? "Looking for dive computers…" : "Still looking…")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Turn on Bluetooth on your dive computer, in its menu, and keep it next to your phone.")
            }
            Section {
                Button("Import from File Instead", systemImage: "square.and.arrow.down", action: importInstead)
            } footer: {
                Text("Shearwater computers work here for now, except the Perdix 3. For any other computer, export a file from its app and import it.")
            }
        }
    }
}

private struct DownloadProgress: View {
    let title: String
    /// Nil while connecting.
    let progress: Double?
    let dives: Int

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.tint)
                .symbolEffect(.variableColor.iterative)
            Text(title).font(.title3.bold()).multilineTextAlignment(.center)
            if let progress {
                ProgressView(value: progress)
                Text("\(dives) dives so far").foregroundStyle(.secondary).monospacedDigit()
            } else {
                ProgressView()
            }
            Text("Keep the computer close and leave this screen open.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DownloadReview: View {
    let review: DiveComputerDownload.Review
    let save: () -> Void
    let downloadEverything: () -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                LabeledContent("Computer", value: review.info.displayName)
                LabeledContent("New dives", value: "\(review.new.count)")
                if review.duplicates > 0 {
                    LabeledContent("Already in your logbook", value: "\(review.duplicates)")
                }
                if review.unreadable > 0 {
                    LabeledContent("Couldn't be read", value: "\(review.unreadable)")
                }
            } footer: {
                if review.interruption != nil {
                    Text("The connection dropped before every dive arrived. Add these now, then download again to get the rest.")
                }
            }
            if review.new.isEmpty {
                Section {
                    Button("Download All Dives Again", action: downloadEverything)
                } footer: {
                    Text("Use this if you deleted a dive here and want it back. Dives you already have are skipped.")
                }
            } else {
                Section("New dives") {
                    ForEach(review.new) { ImportedDiveRow(dive: $0, units: env.preferences.units) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: review.new.isEmpty ? { dismiss() } : save) {
                Text(review.new.isEmpty ? "You're Up to Date" : "Add \(review.new.count) Dives")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
            .background(.bar)
        }
    }
}

private struct DownloadFailed: View {
    let error: DiveComputerError
    let tryAgain: () -> Void
    let importInstead: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            if error == .bluetoothNotAllowed, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(settings) }.buttonStyle(.borderedProminent)
            } else if error != .bluetoothUnsupported {
                Button("Try Again", action: tryAgain).buttonStyle(.borderedProminent)
            }
            Button("Import from File Instead", action: importInstead)
        }
    }

    private var title: LocalizedStringKey {
        switch error {
        case .bluetoothOff: "Bluetooth is off"
        case .bluetoothNotAllowed: "Bluetooth isn't allowed"
        case .bluetoothUnsupported: "No Bluetooth here"
        case .connectionLost: "The connection dropped"
        case .protocolProblem: "The computer didn't answer"
        case .firmwareTooOld: "The computer needs an update"
        }
    }

    private var message: LocalizedStringKey {
        switch error {
        case .bluetoothOff: "Turn on Bluetooth in Control Center or Settings, then try again."
        case .bluetoothNotAllowed: "Allow Bluetooth for \(Brand.appName) in Settings to download from your dive computer."
        case .bluetoothUnsupported: "This device can't connect to dive computers. You can still import a file."
        case .connectionLost: "Make sure the computer's Bluetooth screen is still open, move it closer and try again."
        case .protocolProblem: "Close Bluetooth on the computer, open it again and try once more. Close other dive apps that may be connected to it."
        case .firmwareTooOld: "Its software is too old to download from. Update it with the maker's app, then try again."
        }
    }
}

// MARK: - Previews

private let sampleComputer = NearbyDiveComputer(id: "sample", vendor: "Sample", model: "Computer (placeholder)")

@MainActor
private func downloadPreview(_ phase: DiveComputerDownload.Phase) -> some View {
    ConnectComputerView(download: .preview(phase), importInstead: {}).environment(AppEnvironment.preview())
}

@MainActor
private func sampleReview(new: [DiveLog], duplicates: Int = 0, interruption: DiveComputerError? = nil) -> DiveComputerDownload.Phase {
    .review(.init(computer: sampleComputer, info: DiveComputerInfo(vendor: "Sample", model: "Computer (placeholder)"), new: new, duplicates: duplicates, interruption: interruption))
}

#Preview("Searching") { downloadPreview(.searching([])) }
#Preview("Found, dark") { downloadPreview(.searching([sampleComputer])).preferredColorScheme(.dark) }
#Preview("Connecting") { downloadPreview(.connecting(sampleComputer)) }
#Preview("Downloading, dark") { downloadPreview(.downloading(sampleComputer, progress: 0.4, dives: 6)).preferredColorScheme(.dark) }
#Preview("Review") { downloadPreview(sampleReview(new: Array(SampleDives.all.prefix(3)), duplicates: 2)) }
#Preview("Interrupted, dark") { downloadPreview(sampleReview(new: Array(SampleDives.all.prefix(1)), interruption: .connectionLost)).preferredColorScheme(.dark) }
#Preview("Up to date") { downloadPreview(sampleReview(new: [], duplicates: 4)) }
#Preview("Bluetooth off, dark") { downloadPreview(.failed(.bluetoothOff)).preferredColorScheme(.dark) }
#Preview("Not allowed") { downloadPreview(.failed(.bluetoothNotAllowed)) }
#Preview("Saved") { downloadPreview(.saved(3)) }
