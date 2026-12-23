import SwiftUI
import UIKit
import PelagicKit

/// A stats card (after Flighty's): a title, a Share button that sends the
/// card as an image, and the content. Lists inside can grow with Show More.
struct StatsCard<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder let content: Content
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var shareImage: SharedImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Button {
                    shareImage = render()
                } label: {
                    Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Share"))
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(item: $shareImage) { ShareSheet(items: [$0.image]) }
    }

    @MainActor private func render() -> SharedImage? {
        let card = VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage).font(.headline)
            content
            Text(Brand.appName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 380, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .environment(\.colorScheme, colorScheme)
        let renderer = ImageRenderer(content: card)
        renderer.scale = max(displayScale, 2)
        return renderer.uiImage.map(SharedImage.init)
    }
}

struct SharedImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// The system share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// A big number with a small caption under it.
struct BigNumber: View {
    let value: String
    let caption: LocalizedStringKey
    var size: Font = .system(.title, design: .rounded).weight(.bold)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(size).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A ranked list with bars (Flighty's top routes), five rows, then Show More.
struct RankedBars: View {
    let items: [RankedItem]
    var showFlags = false
    /// Text after the count, e.g. "dives" or "species".
    var unit: LocalizedStringKey = "dives"
    var tint: Color = .accentColor
    @State private var expanded = false

    private var shown: [RankedItem] { expanded ? items : Array(items.prefix(5)) }

    var body: some View {
        let top = Double(items.map(\.dives).max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 18, alignment: .leading)
                        if showFlags, let code = item.countryCode { Text(verbatim: Countries.flag(for: code)) }
                        Text(item.name).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text("\(item.dives)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    GeometryReader { proxy in
                        Capsule().fill(tint.opacity(0.85))
                            .frame(width: max(6, proxy.size.width * Double(item.dives) / max(top, 1)))
                    }
                    .frame(height: 6)
                    .padding(.leading, 18)
                }
                .accessibilityElement(children: .combine)
            }
            if items.count > 5 {
                Button(expanded ? "Show Less" : "Show More") { withAnimation { expanded.toggle() } }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
    }
}

/// A Pro-only part of a card, shown as a lock line when Pro is off.
struct ProLocked<Content: View>: View {
    let access: FeatureAccess
    /// What is locked, e.g. "Monthly charts".
    let what: String
    @ViewBuilder let content: Content

    var body: some View {
        if access.canEdit {
            content
        } else {
            ProBadge(text: String(localized: "\(what) are part of \(Brand.proName)."))
        }
    }
}

/// A tile in the records grid (Slopes): taps through to the dive.
struct RecordTile: View {
    let title: LocalizedStringKey
    let systemImage: String
    let value: String
    let date: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(date?.formatted(date: .abbreviated, time: .omitted) ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

enum StatsFormat {
    /// "6d 2h", or "5h 20m" under a day.
    static func daysHours(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
        if days > 0 { return String(localized: "\(days)d \(hours)h") }
        return String(localized: "\(hours)h \(mins)m")
    }

    static func sac(_ barPerMinute: Double, _ units: UnitPreferences) -> String {
        Formatting.measure(barPerMinute, .pressure, units) + "/min"
    }

    static func percent(_ part: Int, of whole: Int) -> String {
        guard whole > 0 else { return "0%" }
        return (Double(part) / Double(whole)).formatted(.percent.precision(.fractionLength(0)))
    }

    /// "Jan", "Feb"… (Serge, 2026-12-18: three letters).
    static func month(_ index: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        return calendar.shortMonthSymbols[index]
    }

    /// Monday first.
    static func weekday(_ index: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        let symbols = calendar.shortWeekdaySymbols
        return symbols[(index + 1) % 7]
    }

    static func moon(_ phase: MoonPhase.Name) -> String {
        switch phase {
        case .new: String(localized: "New moon")
        case .waxingCrescent: String(localized: "Waxing crescent")
        case .firstQuarter: String(localized: "First quarter")
        case .waxingGibbous: String(localized: "Waxing gibbous")
        case .full: String(localized: "Full moon")
        case .waningGibbous: String(localized: "Waning gibbous")
        case .lastQuarter: String(localized: "Last quarter")
        case .waningCrescent: String(localized: "Waning crescent")
        }
    }

    static func gearRole(_ role: GearUse.Role) -> String {
        switch role {
        case .computer: String(localized: "Computer")
        case .regulator: String(localized: "Regulator")
        case .bcd: String(localized: "BCD")
        case .suit: String(localized: "Suit")
        }
    }
}
