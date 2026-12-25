import Foundation

/// A dive computer in range.
public struct NearbyDiveComputer: Sendable, Equatable, Hashable, Identifiable {
    /// Stable for this phone and computer (Core Bluetooth's peripheral id on Apple devices).
    public var id: String
    public var vendor: String
    public var model: String
    /// What the computer calls itself over the air.
    public var advertisedName: String

    public init(id: String, vendor: String, model: String, advertisedName: String = "") {
        self.id = id
        self.vendor = vendor
        self.model = model
        self.advertisedName = advertisedName
    }

    public var displayName: String {
        let name = DiveComputerInfo(vendor: vendor, model: model).displayName
        return name.isEmpty ? advertisedName : name
    }
}

/// What happens during a download, in order.
public enum DiveComputerEvent: Sendable, Equatable {
    /// Connected; the computer said who it is.
    case identified(DiveComputerInfo)
    /// How far along the download is, 0...1.
    case progress(Double)
    /// One dive arrived. Computers send the newest dive first.
    case dive(DownloadedDive)
    /// A dive arrived that couldn't be read.
    case unreadableDive
}

public enum DiveComputerError: Error, Equatable, Sendable {
    case bluetoothOff
    case bluetoothNotAllowed
    /// This device has no Bluetooth LE (the simulator, some Macs).
    case bluetoothUnsupported
    /// The computer went out of range or left its Bluetooth screen.
    case connectionLost
    /// Connected, but the computer didn't answer as expected.
    case protocolProblem
    /// The computer stores dives in an old format this app can't read; its
    /// maker's firmware update fixes that.
    case firmwareTooOld
}

/// Finds dive computers and downloads from them. The Bluetooth work is
/// behind this protocol so the steps around it can be tested without a radio,
/// and Android or the Mac can supply their own.
public protocol DiveComputerConnector: Sendable {
    /// The computers in range, sent again whenever the list changes. Ends
    /// when the caller stops listening.
    func nearbyComputers() -> AsyncThrowingStream<[NearbyDiveComputer], any Error>
    /// Downloads dives newer than `knownFingerprint`, or all when nil.
    /// Finishes when done; cancelling the caller's task disconnects.
    func download(from computer: NearbyDiveComputer, after knownFingerprint: String?) -> AsyncThrowingStream<DiveComputerEvent, any Error>
}

/// Finds nothing. For previews and tests.
public struct OfflineDiveComputers: DiveComputerConnector {
    public init() {}
    public func nearbyComputers() -> AsyncThrowingStream<[NearbyDiveComputer], any Error> { AsyncThrowingStream { _ in } }
    public func download(from computer: NearbyDiveComputer, after knownFingerprint: String?) -> AsyncThrowingStream<DiveComputerEvent, any Error> { AsyncThrowingStream { _ in } }
}
