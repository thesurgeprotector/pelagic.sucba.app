import SwiftUI
import WidgetKit
import PelagicKit

struct NextDiveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextDive", provider: SnapshotProvider()) { NextDiveView(entry: $0) }
            .configurationDisplayName("Next Dive")
            .description("Your next planned dive: when, where and how deep.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct NextDiveView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    private var dive: WidgetSnapshot.NextDive? { entry.snapshot?.nextDive(at: entry.date) }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                if let dive {
                    content(dive, snapshot)
                } else {
                    WidgetMessage(text: String(localized: "No planned dives"), systemImage: "calendar")
                }
            } else {
                WidgetMessage(text: WidgetText.openApp, systemImage: "calendar")
            }
        }
        .diveWidgetStyle(link: dive.map { .plan($0.planID) } ?? .plans)
    }

    @ViewBuilder
    private func content(_ dive: WidgetSnapshot.NextDive, _ snapshot: WidgetSnapshot) -> some View {
        let title = dive.title ?? String(localized: "Planned dive")
        let days = NextDiveText.days(dive.daysUntil(from: entry.date))
        let time = snapshot.dateTime.time(dive.start, timeZone: dive.timeZone)
        switch family {
        case .accessoryInline:
            if let warning = NextDiveText.shortWarning(dive) {
                Label("\(days): \(warning)", systemImage: "exclamationmark.triangle.fill")
            } else {
                Label("\(days), \(title)", systemImage: "calendar")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label("\(days), \(time)", systemImage: "calendar").font(.caption2).widgetAccentable()
                Text(title).font(.headline).lineLimit(1)
                detail(dive, snapshot.units).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    WidgetCaption(text: "Next dive", systemImage: "calendar")
                    Spacer()
                    if dive.divesInPlan > 1 {
                        Text("\(dive.number) of \(dive.divesInPlan)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.8))
                            .accessibilityLabel(Text("Dive \(dive.number) of \(dive.divesInPlan)"))
                    }
                }
                Spacer(minLength: 4)
                Text(days).font(family == .systemSmall ? .title3.weight(.semibold) : .title.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(title).font(.subheadline.weight(.medium)).lineLimit(family == .systemSmall && dive.warning != nil ? 1 : 2).minimumScaleFactor(0.8)
                detail(dive, snapshot.units).font(.caption.weight(.medium)).lineLimit(2).minimumScaleFactor(0.8)
                Text(snapshot.dateTime.dateAndTime(dive.start, timeZone: dive.timeZone))
                    .font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func detail(_ dive: WidgetSnapshot.NextDive, _ units: UnitPreferences) -> some View {
        if let warning = family == .accessoryRectangular ? NextDiveText.shortWarning(dive) : NextDiveText.warning(dive) {
            Label(warning, systemImage: "exclamationmark.triangle.fill")
        } else {
            let summary = NextDiveText.summary(dive, units)
            if !summary.isEmpty { Text(summary) }
        }
    }
}

private enum NextDiveText {
    static func days(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "Today")
        case 1: String(localized: "Tomorrow")
        default: String(localized: "In \(count) days")
        }
    }

    static func warning(_ dive: WidgetSnapshot.NextDive) -> String? {
        switch dive.warning {
        case .pastSafeDepth: String(localized: "Exceeds safe depth for \(Formatting.gas(dive.mix))")
        case .checkPlan: String(localized: "Past its limits: check the plan")
        case nil: nil
        }
    }

    /// For the Lock Screen's single lines.
    static func shortWarning(_ dive: WidgetSnapshot.NextDive) -> String? {
        switch dive.warning {
        case .pastSafeDepth: String(localized: "Too deep for \(Formatting.gas(dive.mix))")
        case .checkPlan: String(localized: "Check the plan")
        case nil: nil
        }
    }

    /// "18 m · up to 42 min": a time the app worked out is the longest one.
    static func summary(_ dive: WidgetSnapshot.NextDive, _ units: UnitPreferences) -> String {
        let time = dive.durationSeconds.map(Formatting.duration)
        return [dive.maxDepthMeters.map { Formatting.depth($0, units) }, dive.isLongestTime ? time.map { String(localized: "up to \($0)") } : time]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

private extension WidgetSnapshot {
    /// The sample dive planned past its gas's depth.
    static var tooDeep: WidgetSnapshot {
        var shot = sample()
        shot.nextDives?[0].maxDepthMeters = 40
        shot.nextDives?[0].durationSeconds = nil
        shot.nextDives?[0].warning = .pastSafeDepth
        return shot
    }
}

#Preview("Next dive", as: .systemSmall) { NextDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: .tooDeep)
    SnapshotEntry(date: .now, snapshot: WidgetSnapshot())
    SnapshotEntry(date: .now, snapshot: nil)
}

#Preview("Next dive, medium", as: .systemMedium) { NextDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(units: .imperial))
    SnapshotEntry(date: .now, snapshot: .tooDeep)
}

#Preview("Next dive, Lock Screen", as: .accessoryRectangular) { NextDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: .tooDeep)
}

#Preview("Next dive, inline", as: .accessoryInline) { NextDiveWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: .tooDeep)
}
