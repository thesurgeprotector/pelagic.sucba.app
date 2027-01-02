import Foundation

/// A place in the app that a widget, the Lock Screen timer or a shortcut
/// opens.
public enum AppLink: Sendable, Equatable {
    case log
    case dive(UUID)
    case newDive
    case diveTimer
    case gear
    /// The team's queue, from a new submission's notification.
    case review
    /// Changes the team made to the diver's submitted sites.
    case siteEdits

    /// Not the display name, which may change; this is never shown.
    public static let scheme = "divelog"

    public var url: URL {
        let path = switch self {
        case .log: "log"
        case .dive(let id): "dive/\(id.uuidString)"
        case .newDive: "new-dive"
        case .diveTimer: "dive-timer"
        case .gear: "gear"
        case .review: "review"
        case .siteEdits: "site-edits"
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
        case ("review", nil): self = .review
        case ("site-edits", nil): self = .siteEdits
        default: return nil
        }
    }
}
