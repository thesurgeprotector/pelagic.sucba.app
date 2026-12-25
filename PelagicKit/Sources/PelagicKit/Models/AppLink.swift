import Foundation

/// A place in the app that a widget, the Lock Screen timer or a shortcut
/// opens.
public enum AppLink: Sendable, Equatable {
    case log
    case dive(UUID)
    case newDive
    case diveTimer
    case gear
    case plan(UUID)
    case plans

    /// Not the display name, which may change; this is never shown.
    public static let scheme = "divelog"

    public var url: URL {
        let path = switch self {
        case .log: "log"
        case .dive(let id): "dive/\(id.uuidString)"
        case .newDive: "new-dive"
        case .diveTimer: "dive-timer"
        case .gear: "gear"
        case .plan(let id): "plan/\(id.uuidString)"
        case .plans: "plans"
        }
        return URL(string: "\(Self.scheme)://\(path)")!
    }

    public init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch (url.host(), url.pathComponents.dropFirst().first) {
        case ("log", nil): self = .log
        case ("dive", let id?):
            guard let id = UUID(uuidString: id) else { return nil }
            self = .dive(id)
        case ("new-dive", nil): self = .newDive
        case ("dive-timer", nil): self = .diveTimer
        case ("gear", nil): self = .gear
        case ("plan", let id?):
            guard let id = UUID(uuidString: id) else { return nil }
            self = .plan(id)
        case ("plans", nil): self = .plans
        default: return nil
        }
    }
}
