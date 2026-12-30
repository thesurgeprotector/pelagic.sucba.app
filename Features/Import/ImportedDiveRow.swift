import SwiftUI
import PelagicKit

/// A dive about to be added to the log, from a file or a dive computer.
struct ImportedDiveRow: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveLog
    let units: UnitPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(dive.displayTitle ?? String(localized: "Untitled dive")).font(.headline)
            Text(summary).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        var parts = [dateTime.dateAndTime(dive.startTime, timeZone: dive.timeZone)]
        if let depth = dive.details.maxDepthMeters { parts.append(Formatting.measure(depth, .length, units)) }
        if let duration = dive.details.durationSeconds { parts.append(Formatting.duration(duration)) }
        return parts.joined(separator: " · ")
    }
}
