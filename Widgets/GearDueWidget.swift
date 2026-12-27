import SwiftUI
import WidgetKit
import PelagicKit

/// What needs service next. Gear reminders are Pro, so without it the
/// snapshot carries no gear and the widget says so.
struct GearDueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GearDue", provider: SnapshotProvider()) { GearDueView(entry: $0) }
            .configurationDisplayName("Gear Due")
            .description("Service, tests and warranties coming up.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct GearDueView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                if let gear = snapshot.gear {
                    if gear.isEmpty {
                        WidgetMessage(text: String(localized: "Nothing due"), systemImage: "checkmark.seal")
                    } else {
                        list(gear, snapshot)
                    }
                } else {
                    WidgetMessage(text: String(localized: "Gear reminders are part of \(Brand.proName)."), systemImage: "lock.fill")
                }
            } else {
                WidgetMessage(text: WidgetText.openApp, systemImage: "backpack")
            }
        }
        .diveWidgetStyle(link: .gear)
    }

    private func list(_ gear: [WidgetSnapshot.GearTask], _ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetCaption(text: "Gear due", systemImage: "backpack")
            ForEach(gear.prefix(family == .systemSmall ? 2 : 3)) { task in
                if family == .systemSmall {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.itemName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        due(task, snapshot)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(task.itemName).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(task.title ?? String(localized: "Warranty")).font(.caption2).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        due(task, snapshot)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func due(_ task: WidgetSnapshot.GearTask, _ snapshot: WidgetSnapshot) -> some View {
        let state = task.state(now: entry.date)
        return HStack(spacing: 4) {
            if state > .ok {
                Image(systemName: state == .due ? "exclamationmark.circle.fill" : "clock.fill")
                    .foregroundStyle(state == .due ? .orange : .yellow)
            }
            Text(when(task, state, snapshot)).lineLimit(1)
        }
        .font(.caption.weight(.medium))
    }

    private func when(_ task: WidgetSnapshot.GearTask, _ state: GearMaintenance.State, _ snapshot: WidgetSnapshot) -> String {
        if state == .due { return task.title == nil ? String(localized: "Ended") : String(localized: "Due now") }
        if let left = task.divesLeft, left <= GearMaintenance.soonDives || task.dueDate == nil {
            return left == 1 ? String(localized: "1 dive left") : String(localized: "\(left) dives left")
        }
        return task.dueDate.map { snapshot.dateTime.date($0, timeZone: .current) } ?? ""
    }
}

#Preview("Gear due", as: .systemSmall) { GearDueWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
    SnapshotEntry(date: .now, snapshot: WidgetSnapshot(gear: []))
    SnapshotEntry(date: .now, snapshot: WidgetSnapshot())
}

#Preview("Gear due, medium", as: .systemMedium) { GearDueWidget() } timeline: {
    SnapshotEntry(date: .now, snapshot: .sample())
}
