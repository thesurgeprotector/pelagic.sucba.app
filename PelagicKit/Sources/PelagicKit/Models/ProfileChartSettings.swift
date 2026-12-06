import Foundation

/// A line that can be drawn with the depth profile. Each is recorded by
/// the dive computer, except RMV, which is worked out from tank pressure
/// and tank size.
public enum ProfileOverlay: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case heartRate
    case deco
    case ndl
    case ppo2
    case pressure
    case rmv
    case temperature

    public var id: String { rawValue }
}

extension DiveProfile.Point {
    /// The point's value for an overlay, metric: beats per minute, meters
    /// (deco stop), seconds (NDL), bar (ppO2), bar (pressure: the
    /// lowest-numbered tank, or `tank`), liters per minute (RMV), °C.
    public func value(of overlay: ProfileOverlay, tank: Int? = nil) -> Double? {
        switch overlay {
        case .heartRate: heartRateBPM
        case .deco: decoStopDepthMeters
        case .ndl: ndlSeconds
        case .ppo2: ppo2Bar
        case .pressure:
            if let tank { tankPressuresBar[tank] } else { tankPressuresBar.min { $0.key < $1.key }?.value }
        case .rmv: rmvLitersPerMinute
        case .temperature: temperatureCelsius
        }
    }
}

/// How the profile chart shows its overlays. Stored in preferences.
public struct ProfileChartSettings: Codable, Sendable, Equatable {
    public enum Style: String, Codable, Sendable, CaseIterable {
        /// Every overlay as a colored line on the depth chart.
        case combined
        /// One small chart per overlay under the depth chart.
        case separate
    }

    /// Chosen overlays, always in `ProfileOverlay.allCases` order.
    public private(set) var overlays: [ProfileOverlay]
    public var style: Style

    public static let defaultOverlays: [ProfileOverlay] = [.pressure, .temperature]

    public init(overlays: [ProfileOverlay] = ProfileChartSettings.defaultOverlays, style: Style = .separate) {
        self.overlays = ProfileOverlay.allCases.filter(overlays.contains)
        self.style = style
    }

    public func shows(_ overlay: ProfileOverlay) -> Bool { overlays.contains(overlay) }

    public mutating func set(_ overlay: ProfileOverlay, shown: Bool) {
        var chosen = Set(overlays)
        if shown { chosen.insert(overlay) } else { chosen.remove(overlay) }
        overlays = ProfileOverlay.allCases.filter(chosen.contains)
    }

    /// Where a value sits on the combined chart, in depth units, so that
    /// each overlay fills the chart's height whatever its own units:
    /// `range.upperBound` at the top (`height * margin`), `range.lowerBound`
    /// at the bottom (`height * (1 - margin)`). The depth axis points down,
    /// so a smaller result is higher on screen. A flat range sits mid-chart.
    public static func chartPosition(of value: Double, in range: ClosedRange<Double>, height: Double, margin: Double = 0.08) -> Double {
        let top = height * margin
        let bottom = height * (1 - margin)
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return (top + bottom) / 2 }
        let f = min(1, max(0, (value - range.lowerBound) / span))
        return bottom - f * (bottom - top)
    }

    private enum CodingKeys: String, CodingKey { case overlays, style }

    /// Lenient: unknown overlays and styles from newer versions are skipped.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let names = (try? container.decodeIfPresent([String].self, forKey: .overlays)) ?? ProfileChartSettings.defaultOverlays.map(\.rawValue)
        let style = (try? container.decodeIfPresent(String.self, forKey: .style)).flatMap(Style.init(rawValue:)) ?? .separate
        self.init(overlays: names.compactMap(ProfileOverlay.init(rawValue:)), style: style)
    }
}
