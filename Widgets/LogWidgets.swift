import SwiftUI
import WidgetKit
import PelagicKit

// MARK: Last dive

struct LastDiveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LastDive", provider: SnapshotProvider()) { LastDiveView(entry: $0) }
            .configurationDisplayName("Last Dive")
            .description("Where you last dived, how deep and how long.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct LastDiveView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                if let dive = snapshot.lastDive {
                    content(dive, snapshot)
                } else {
                    WidgetMessage(text: WidgetText.noDives, systemImage: "water.waves")
                }
            } else {
                WidgetMessage(text: WidgetText.openApp, systemImage: "water.waves")
            }
        }
        .diveWidgetStyle(link: entry.snapshot?.lastDive.map { .dive($0.id) } ?? .log)
    }

    @ViewBuilder
    private func content(_ dive: WidgetSnapshot.LastDive, _ snapshot: WidgetSnapshot) -> some View {
        let summary = WidgetText.summary(dive, snapshot.units)
        let day = snapshot.dateTime.date(dive.startTime, timeZone: dive.timeZone)
        if family == .accessoryRectangular {
            VStack(alignment: .leading) {
                Label("Last dive", systemImage: "water.waves").font(.caption2).widgetAccentable()
                Text(WidgetText.title(dive)).font(.headline).lineLimit(1)
                Text(summary.isEmpty ? day : summary).font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    WidgetCaption(text: "Last dive", systemImage: "water.waves")
                    Spacer()
                    if let number = dive.number {
                        Text(verbatim: "#\(number)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                    }
                }
                Spacer(minLength: 4)
                Text(WidgetText.title(dive))
                    .font(family == .systemSmall ? .headline : .title2.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if family == .systemMedium, let place = dive.place {
                    Text(place).font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                if !summary.isEmpty { Text(summary).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8) }
                Text(day).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: Dive count

struct DiveCountWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DiveCount", provider: SnapshotProvider()) { DiveCountView(entry: $0) }
            .configurationDisplayName("Dive Count")
            .description("All the dives in your log, and this year's.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline])
    }
}

struct DiveCountView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                let count = snapshot.diveCount.formatted()
                switch family {
                case .accessoryInline:
                    Label("\(count) \(WidgetText.dives(snapshot.diveCount))", systemImage: "water.waves")
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 0) {
                            Text(count).font(.title2.weight(.semibold).monospacedDigit()).minimumScaleFactor(0.5).lineLimit(1).widgetAccentable()
                            Text(WidgetText.dives(snapshot.diveCount)).font(.caption2)
                        }
                        .padding(4)
                    }
                default:
                    BigNumber(
                        caption: "Dive log", systemImage: "water.waves", value: count, unit: WidgetText.dives(snapshot.diveCount),
                        detail: String(localized: "\(snapshot.dives(inYearOf: entry.date).formatted()) this year")
                    )
                }
            } else {
                WidgetMessage(text: WidgetText.openApp, systemImage: "water.waves")
            }
        }
        .diveWidgetStyle(link: .log)
    }
}

// MARK: Days since the last dive

struct DaysSinceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DaysSince", provider: SnapshotProvider()) { DaysSinceView(entry: $0) }
            .configurationDisplayName("Days Since Last Dive")
            .description("How long you've been dry.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline])
    }
}

struct DaysSinceView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                if let days = snapshot.daysSinceLastDive(on: entry.date) {
                    content(days, snapshot)
                } else {
                    WidgetMessage(text: WidgetText.noDives, systemImage: "calendar")
                }
            } else {
                WidgetMessage(text: WidgetText.openApp, systemImage: "calendar")
            }
        }
        .diveWidgetStyle(link: .log)
    }

    @ViewBuilder
    private func content(_ days: Int, _ snapshot: WidgetSnapshot) -> some View {
        switch family {
        case .accessoryInline:
            Label(days == 0 ? String(localized: "Dived today") : String(localized: "\(days.formatted()) \(WidgetText.days(days)) since a dive"), systemImage: "calendar")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(days.formatted()).font(.title2.weight(.semibold).monospacedDigit()).minimumScaleFactor(0.5).lineLimit(1).widgetAccentable()
                    Text("days dry").font(.caption2).minimumScaleFactor(0.7)
                }
                .padding(4)
            }
        default:
            BigNumber(
                caption: "Since last dive", systemImage: "calendar",
                value: days.formatted(), unit: WidgetText.days(days),
                detail: days == 0 ? String(localized: "You dived today") : snapshot.lastDive.map(WidgetText.title)
            )
        }
    }
}

#Preview("Last dive", as: .systemSmall) { LastDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: WidgetSnapshot())
    SnapshotEntry(date: .now, snapshot: nil)
}

#Preview("Last dive, medium", as: .systemMedium) { LastDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(units: .imperial))
}

#Preview("Last dive, Lock Screen", as: .accessoryRectangular) { LastDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
}

#Preview("Dive count", as: .systemSmall) { DiveCountWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: WidgetSnapshot())
}

#Preview("Days since", as: .systemSmall) { DaysSinceWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: WidgetSnapshot())
}
