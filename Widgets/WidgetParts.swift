import SwiftUI
import WidgetKit
import PelagicKit

/// Deep water behind white text, in light and dark alike.
struct WaterBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.05, green: 0.42, blue: 0.62), Color(red: 0.02, green: 0.13, blue: 0.29)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

/// A caption with a symbol, at the top of a widget.
struct WidgetCaption: View {
    let text: LocalizedStringKey
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(1)
            .widgetAccentable()
    }
}

/// A big number with its caption, filling a small widget.
struct BigNumber: View {
    let caption: LocalizedStringKey
    let systemImage: String
    let value: String
    let unit: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetCaption(text: caption, systemImage: systemImage)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(unit).font(.subheadline.weight(.medium))
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// A message in place of data, e.g. an empty logbook.
struct WidgetMessage: View {
    let text: String
    let systemImage: String
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline, .accessoryCircular:
            Label(text, systemImage: systemImage).labelStyle(InlineOrIcon(inline: family == .accessoryInline))
        case .accessoryRectangular:
            Text(text).font(.caption)
        default:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage).font(.title2).widgetAccentable()
                Text(text).font(.subheadline)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private struct InlineOrIcon: LabelStyle {
        let inline: Bool
        func makeBody(configuration: Configuration) -> some View {
            if inline { configuration.title } else { configuration.icon.font(.title2) }
        }
    }
}

extension View {
    /// Water on the Home Screen, the system's own look on the Lock Screen.
    func diveWidgetStyle(link: AppLink) -> some View {
        modifier(DiveWidgetStyle(link: link))
    }
}

private struct DiveWidgetStyle: ViewModifier {
    let link: AppLink
    @Environment(\.widgetFamily) private var family

    private var isAccessory: Bool {
        [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family)
    }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isAccessory ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .containerBackground(for: .widget) {
                if isAccessory { Color.clear } else { WaterBackground() }
            }
            .widgetURL(link.url)
    }
}

enum WidgetText {
    static let openApp = String(localized: "Open \(Brand.appName) once to fill this widget.")
    static let noDives = String(localized: "No dives yet")

    static func dives(_ count: Int) -> String {
        count == 1 ? String(localized: "dive") : String(localized: "dives")
    }

    static func days(_ count: Int) -> String {
        count == 1 ? String(localized: "day") : String(localized: "days")
    }

    /// "24.4 m · 52 min", leaving out what isn't known.
    static func summary(_ dive: WidgetSnapshot.LastDive, _ units: UnitPreferences) -> String {
        [dive.maxDepthMeters.map { Formatting.depth($0, units) }, dive.durationSeconds.map(Formatting.duration)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    static func title(_ dive: WidgetSnapshot.LastDive) -> String {
        dive.title ?? dive.number.map { String(localized: "Dive \($0)") } ?? String(localized: "Untitled dive")
    }
}
