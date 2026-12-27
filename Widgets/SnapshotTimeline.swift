import WidgetKit
import PelagicKit

struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has run once.
    let snapshot: WidgetSnapshot?
}

/// Every widget draws the app's latest snapshot, again at each midnight.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snapshot = read() ?? (context.isPreview ? .sample() : nil)
        completion(SnapshotEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = read()
        let entries = WidgetSnapshot.refreshDates(from: .now).map { SnapshotEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func read() -> WidgetSnapshot? {
        WidgetSnapshotFile(bundleIdentifier: Bundle.main.bundleIdentifier)?.read()
    }
}
