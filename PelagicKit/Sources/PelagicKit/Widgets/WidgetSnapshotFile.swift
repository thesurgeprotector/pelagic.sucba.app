import Foundation

/// The file the app leaves for its widgets, in the container they share.
public struct WidgetSnapshotFile: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// Nil when the build has no shared container, e.g. signed without the
    /// App Groups capability. The app then runs on without widgets.
    public init?(bundleIdentifier: String?) {
        guard let group = Self.groupID(bundleIdentifier: bundleIdentifier),
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        self.init(url: container.appendingPathComponent("widgets.json"))
    }

    /// What the widget extension adds to the app's bundle ID.
    public static let extensionSuffix = ".widgets"

    /// The app and its widgets work out the same group from their own bundle
    /// IDs, so it follows `PELAGIC_BUNDLE_ID`. Must match the entitlements.
    static func groupID(bundleIdentifier: String?) -> String? {
        guard var id = bundleIdentifier, !id.isEmpty else { return nil }
        if id.hasSuffix(extensionSuffix) { id.removeLast(extensionSuffix.count) }
        return "group.\(id)"
    }

    public func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Saves, and says whether anything changed: widgets may only redraw so
    /// often a day.
    @discardableResult
    public func write(_ snapshot: WidgetSnapshot) throws -> Bool {
        guard read() != snapshot else { return false }
        // Readable on the Lock Screen after the first unlock.
        #if os(iOS)
        try JSONEncoder().encode(snapshot).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        #endif
        return true
    }
}
