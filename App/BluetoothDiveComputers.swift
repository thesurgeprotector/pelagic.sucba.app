@preconcurrency import CoreBluetooth
import Foundation
import os
import PelagicKit

/// Finds and connects to dive computers with Core Bluetooth. Only carries
/// packets: what they mean lives in PelagicKit (`ShearwaterDownload`).
///
/// Every property is touched only on `queue`, where Core Bluetooth also
/// calls back, which is what makes the unchecked Sendable safe.
final class BluetoothDiveComputers: NSObject, DiveComputerConnector, @unchecked Sendable {
    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "app", category: "DiveComputer")
    private static let service = CBUUID(string: ShearwaterModel.serviceUUID)

    private let queue = DispatchQueue(label: "dive-computers.bluetooth")
    /// Made on first use, because making it asks for Bluetooth permission.
    private var central: CBCentralManager?
    private var peripherals: [String: CBPeripheral] = [:]

    private struct Search {
        let id: UUID
        let stream: AsyncThrowingStream<[NearbyDiveComputer], any Error>.Continuation
        var found: [NearbyDiveComputer] = []
    }
    private var search: Search?
    private var link: BluetoothLink?

    // MARK: DiveComputerConnector

    func nearbyComputers() -> AsyncThrowingStream<[NearbyDiveComputer], any Error> {
        AsyncThrowingStream { stream in
            let id = UUID()
            stream.onTermination = { [self] _ in
                queue.async { [self] in
                    guard search?.id == id else { return } // a newer search took over
                    search = nil
                    if central?.state == .poweredOn { central?.stopScan() }
                }
            }
            queue.async { [self] in
                search = Search(id: id, stream: stream)
                if central == nil {
                    central = CBCentralManager(delegate: self, queue: queue)
                } else {
                    stateChanged()
                }
            }
        }
    }

    func download(from computer: NearbyDiveComputer, after knownFingerprint: String?) -> AsyncThrowingStream<DiveComputerEvent, any Error> {
        AsyncThrowingStream { stream in
            let task = Task { [self] in
                do {
                    let link = try await connect(to: computer)
                    try await withTaskCancellationHandler {
                        try await ShearwaterDownload(link: link, keepRaw: DiveComputerArchive.keep).run(computer: computer, after: knownFingerprint) { stream.yield($0) }
                    } onCancel: {
                        link.close()
                    }
                    link.close()
                    stream.finish()
                } catch {
                    Self.log.error("Download failed: \(String(describing: error), privacy: .public)")
                    queue.async { [self] in link?.close() }
                    stream.finish(throwing: error)
                }
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Connecting

    private func connect(to computer: NearbyDiveComputer) async throws -> BluetoothLink {
        let link: BluetoothLink = try await withCheckedThrowingContinuation { found in
            queue.async { [self] in
                guard let central, central.state == .poweredOn else { return found.resume(throwing: DiveComputerError.bluetoothOff) }
                guard let peripheral = peripherals[computer.id] else { return found.resume(throwing: DiveComputerError.connectionLost) }
                let link = BluetoothLink(peripheral: peripheral, central: central, queue: queue)
                self.link = link
                found.resume(returning: link)
            }
        }
        try await withTaskCancellationHandler {
            try await link.open()
        } onCancel: {
            link.close()
        }
        return link
    }

    private func stateChanged() {
        guard let central else { return }
        let problem: DiveComputerError
        switch central.state {
        case .poweredOn:
            guard search != nil else { return }
            search?.stream.yield([])
            // Not every computer advertises its service, so names are checked too.
            central.scanForPeripherals(withServices: nil)
            return
        case .poweredOff: problem = .bluetoothOff
        case .unauthorized: problem = .bluetoothNotAllowed
        case .unsupported: problem = .bluetoothUnsupported
        default: return // starting up or restarting: another update follows
        }
        search?.stream.finish(throwing: problem)
        search = nil
        link?.fail(problem)
    }
}

extension BluetoothDiveComputers: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) { stateChanged() }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let id = peripheral.identifier.uuidString
        guard var search, !search.found.contains(where: { $0.id == id }) else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        // A computer that sends no name can still be known by its service;
        // it says which model it is once connected.
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard let model = ShearwaterModel.matching(advertisedName: name)
            ?? (name.isEmpty && services.contains(Self.service) ? "" : nil) else { return }
        peripherals[id] = peripheral
        search.found.append(NearbyDiveComputer(id: id, vendor: ShearwaterModel.vendor, model: model, advertisedName: name))
        self.search = search
        search.stream.yield(search.found)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if link?.peripheral === peripheral { link?.connected() }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        if link?.peripheral === peripheral { link?.fail(.connectionLost) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        if link?.peripheral === peripheral { link?.fail(.connectionLost) }
    }
}

/// One open connection. Touched only on `queue`, like its owner.
final class BluetoothLink: NSObject, DiveComputerLink, @unchecked Sendable {
    private static let openTimeout = 20.0

    let peripheral: CBPeripheral
    private let central: CBCentralManager
    private let queue: DispatchQueue
    private var characteristic: CBCharacteristic?
    private var failure: DiveComputerError?

    private var opening: CheckedContinuation<Void, any Error>?
    private var sending: CheckedContinuation<Void, any Error>?
    private var receiving: (id: UUID, continuation: CheckedContinuation<[UInt8], any Error>)?
    private var inbox: [[UInt8]] = []

    init(peripheral: CBPeripheral, central: CBCentralManager, queue: DispatchQueue) {
        self.peripheral = peripheral
        self.central = central
        self.queue = queue
    }

    /// Connects and finds the channel that carries the computer's messages.
    func open() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async { [self] in
                if let failure { return done.resume(throwing: failure) }
                opening = done
                peripheral.delegate = self
                central.connect(peripheral)
                queue.asyncAfter(deadline: .now() + Self.openTimeout) { [self] in
                    if opening != nil { fail(.connectionLost) }
                }
            }
        }
    }

    func send(_ packet: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async { [self] in
                if let failure { return done.resume(throwing: failure) }
                guard let characteristic else { return done.resume(throwing: DiveComputerError.connectionLost) }
                if characteristic.properties.contains(.write) {
                    sending = done
                    peripheral.writeValue(Data(packet), for: characteristic, type: .withResponse)
                } else {
                    peripheral.writeValue(Data(packet), for: characteristic, type: .withoutResponse)
                    done.resume()
                }
            }
        }
    }

    func receive(timeoutSeconds: Double) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<[UInt8], any Error>) in
            queue.async { [self] in
                if !inbox.isEmpty { return done.resume(returning: inbox.removeFirst()) }
                if let failure { return done.resume(throwing: failure) }
                let id = UUID()
                receiving = (id, done)
                queue.asyncAfter(deadline: .now() + timeoutSeconds) { [self] in
                    guard receiving?.id == id else { return }
                    receiving = nil
                    done.resume(throwing: DiveComputerError.protocolProblem)
                }
            }
        }
    }

    func close() {
        queue.async { [self] in
            fail(.connectionLost)
        }
    }

    // MARK: On the queue

    func connected() { peripheral.discoverServices([CBUUID(string: ShearwaterModel.serviceUUID)]) }

    /// Ends the connection and wakes whoever is waiting on it. Later calls do nothing new.
    func fail(_ error: DiveComputerError) {
        if failure == nil {
            failure = error
            central.cancelPeripheralConnection(peripheral)
        }
        opening?.resume(throwing: error)
        opening = nil
        sending?.resume(throwing: error)
        sending = nil
        receiving?.continuation.resume(throwing: error)
        receiving = nil
    }
}

extension BluetoothLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard error == nil, let service = peripheral.services?.first else { return fail(.protocolProblem) }
        peripheral.discoverCharacteristics([CBUUID(string: ShearwaterModel.characteristicUUID)], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard error == nil, let found = service.characteristics?.first else { return fail(.protocolProblem) }
        characteristic = found
        peripheral.setNotifyValue(true, for: found)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, characteristic.isNotifying else { return fail(.protocolProblem) }
        // The computer needs a moment before its first command.
        queue.asyncAfter(deadline: .now() + 0.5) { [self] in
            inbox = []
            opening?.resume()
            opening = nil
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        if error != nil {
            sending?.resume(throwing: DiveComputerError.connectionLost)
        } else {
            sending?.resume()
        }
        sending = nil
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, let value = characteristic.value, !value.isEmpty else { return }
        let packet = [UInt8](value)
        if let waiting = receiving {
            receiving = nil
            waiting.continuation.resume(returning: packet)
        } else {
            inbox.append(packet)
        }
    }
}

/// Keeps each downloaded dive exactly as the computer sent it, on this
/// device only, so dives can be read again after a fix.
enum DiveComputerArchive {
    static func keep(fingerprint: String, bytes: [UInt8]) {
        do {
            let folder = URL.applicationSupportDirectory.appending(path: "DiveComputerData", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(bytes).write(to: folder.appending(path: "shearwater-\(fingerprint).bin"), options: .atomic)
        } catch {
            BluetoothDiveComputers.log.error("Couldn't keep raw dive: \(error.localizedDescription, privacy: .public)")
        }
    }
}
