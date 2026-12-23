import Foundation

/// A computer this phone has downloaded from.
public struct KnownDiveComputer: Codable, Sendable, Equatable, Identifiable {
    /// `NearbyDiveComputer.id`.
    public var id: String
    public var info: DiveComputerInfo
    /// The newest dive already in the log. The next download stops there.
    public var lastFingerprint: String?
    public var lastDownload: Date

    public init(id: String, info: DiveComputerInfo, lastFingerprint: String?, lastDownload: Date) {
        self.id = id
        self.info = info
        self.lastFingerprint = lastFingerprint
        self.lastDownload = lastDownload
    }
}

/// Remembers dive computers on this device. Not synced: the ids only mean
/// something to this phone, and a new phone simply downloads everything once
/// and skips the dives it has.
@MainActor
public final class KnownDiveComputers {
    private let defaults: UserDefaults
    private static let key = "diveComputers.known"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var all: [KnownDiveComputer] {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([KnownDiveComputer].self, from: $0) } ?? [] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
    }

    public subscript(id: String) -> KnownDiveComputer? { all.first { $0.id == id } }

    public func remember(_ computer: KnownDiveComputer) {
        all = all.filter { $0.id != computer.id } + [computer]
    }
}
