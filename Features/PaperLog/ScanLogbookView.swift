import PhotosUI
import SwiftUI
import PelagicKit

/// "Scan Paper Logbook" from the + menu: photograph the pages, check each
/// dive against its page, add them. Free for everyone, and works offline.
struct ScanLogbookView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.paperPageReader) private var reader
    @Environment(\.dismiss) private var dismiss
    @State private var scan: PaperLogScan?
    @State private var path: [UUID] = []
    @State private var confirmingDiscard = false

    init(scan: PaperLogScan? = nil) {
        _scan = State(initialValue: scan)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let scan { content(scan) } else { ProgressView() }
            }
            .navigationTitle("Paper Logbook")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let scan { PaperDraftCheckView(scan: scan, id: id, path: $path) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isDone ? "Done" : "Cancel") {
                        if hasDrafts { confirmingDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("Leave without adding these dives?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                        Button("Discard Scan", role: .destructive) { dismiss() }
                    } message: {
                        Text("The scanned pages aren't kept.")
                    }
                }
            }
        }
        .interactiveDismissDisabled(hasDrafts)
        .onAppear(perform: start)
        .onDisappear { scan?.cancel() }
    }

    private var isDone: Bool {
        if case .saved = scan?.phase { true } else { false }
    }

    private var hasDrafts: Bool { scan?.drafts.isEmpty == false }

    @ViewBuilder
    private func content(_ scan: PaperLogScan) -> some View {
        switch scan.phase {
        case .choosing:
            ChoosePagesView { scan.read($0) }
        case .reading(let done, let total):
            VStack(spacing: 16) {
                ProgressView(value: Double(done), total: Double(total))
                Text(total == 1 ? String(localized: "Reading the page…") : String(localized: "Reading page \(min(done + 1, total)) of \(total)…"))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(40)
            .frame(maxHeight: .infinity)
        case .review:
            PaperDraftList(scan: scan, open: { path = [$0] })
        case .nothingFound:
            ContentUnavailableView {
                Label("No dives found", systemImage: "doc.text.magnifyingglass")
            } description: {
                Text("Nothing on the page looked like a dive. Try again in good light, with the whole page flat and in the frame.")
            } actions: {
                Button("Try Again", action: scan.startOver).buttonStyle(.borderedProminent)
            }
        case .saveFailed(let message):
            ContentUnavailableView {
                Label("Couldn't save your dives", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Back to Your Dives", action: scan.backToReview).buttonStyle(.borderedProminent)
            }
        case .saved(let count):
            ContentUnavailableView {
                Label(count == 1 ? "Added 1 dive" : "Added \(count) dives", systemImage: "checkmark.circle")
            } description: {
                Text("They're in your logbook now. Open one to add the place, gear and photos.")
            } actions: {
                Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
                Button("Scan More Pages", action: scan.startOver)
            }
        }
    }

    private func start() {
        guard scan == nil else { return }
        scan = PaperLogScan(
            reader: reader,
            units: env.preferences.units,
            dayFirst: PaperLogScan.dayFirst(env.preferences.dateTime),
            existingDives: { [env] in try env.dives.allDives() },
            saveDives: { [env] in try env.saveImported($0) }
        )
    }
}

/// First step: the camera, or photos the diver already took.
private struct ChoosePagesView: View {
    let read: ([Data]) -> Void
    @State private var showingCamera = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var isLoading = false
    @State private var problem: String?

    var body: some View {
        ContentUnavailableView {
            Label("Bring in your paper logbook", systemImage: "book.pages")
        } description: {
            Text("Take a photo of each page. The dives are read on your phone, and you check every one before it's added. Clear handwriting and English pages work best.")
            if let problem { Text(problem).foregroundStyle(.red) }
        } actions: {
            if isLoading {
                ProgressView("Getting your photos…")
            } else {
                if DocumentCamera.isAvailable {
                    Button("Scan Pages", systemImage: "doc.viewfinder") { showingCamera = true }
                        .buttonStyle(.borderedProminent)
                }
                PhotosPicker("Choose Photos", selection: $picked, maxSelectionCount: 40, matching: .images)
                #if DEBUG
                Button("Try Sample Pages (debug)") { read(SamplePaperPages.all) }.font(.footnote)
                #endif
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            DocumentCamera { pages in
                showingCamera = false
                if let pages { load { pages.compactMap { $0.jpegData(compressionQuality: 0.9) } } }
            } onError: { error in
                showingCamera = false
                problem = error.localizedDescription
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            load {
                var images: [Data] = []
                for item in items {
                    if let image = try? await item.loadTransferable(type: Data.self) { images.append(image) }
                }
                return images
            }
        }
    }

    private func load(_ images: @escaping () async -> [Data]) {
        problem = nil
        isLoading = true
        Task {
            var pages: [Data] = []
            for image in await images() {
                if let page = await Self.prepare(image) { pages.append(page) }
            }
            isLoading = false
            if pages.isEmpty { problem = String(localized: "Those photos couldn't be opened.") } else { read(pages) }
        }
    }

    nonisolated private static func prepare(_ image: Data) async -> Data? { VisionPageReader.prepared(image) }
}

#Preview("Choose") {
    ScanLogbookView(scan: .preview(.choosing)).environment(AppEnvironment.preview())
}

#Preview("Choose, dark") {
    ScanLogbookView(scan: .preview(.choosing)).environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}

#Preview("Reading") {
    ScanLogbookView(scan: .preview(.reading(done: 2, total: 6))).environment(AppEnvironment.preview())
}

#Preview("Review, dark") {
    ScanLogbookView(scan: .sample).environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}

#Preview("Nothing found") {
    ScanLogbookView(scan: .preview(.nothingFound)).environment(AppEnvironment.preview())
}

#Preview("Save failed") {
    ScanLogbookView(scan: .preview(.saveFailed("Sample error."))).environment(AppEnvironment.preview())
}

#Preview("Saved") {
    ScanLogbookView(scan: .preview(.saved(12))).environment(AppEnvironment.preview())
}
