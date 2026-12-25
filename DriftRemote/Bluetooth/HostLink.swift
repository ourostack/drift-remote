@preconcurrency import CoreBluetooth
import Foundation

/// An iPad or iPhone this one already knows by name, close enough to connect to.
struct NearbyDevice: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
}

/// What came of the device someone tapped.
enum HostAttempt: Equatable, Sendable {
    case none
    case trying(UUID)
    case noAnswer(UUID)

    var device: UUID? {
        switch self {
        case .none: nil
        case let .trying(id), let .noAnswer(id): id
        }
    }
}

/// Counts for the support file, so a connection that didn't happen can be read afterwards. No names, no identifiers.
struct HostLinkRecord: Equatable, Codable, Sendable {
    var devicesSeen: UInt16 = 0
    var devicesNamed: UInt16 = 0
    var devicesOffered: UInt16 = 0
    var taps: UInt16 = 0
    var linksOpened: UInt16 = 0
    var linksEnded: UInt16 = 0
    /// The other device took Drift as its keyboard and mouse while a link Drift opened was up.
    var acceptedOnOurLink = false
    /// It did so without one.
    var acceptedByItself = false
}

/// One advertisement, without the parts of CoreBluetooth a test can't make.
struct HostSighting: Equatable, Sendable {
    let id: UUID
    let name: String?
    let connectable: Bool
    let manufacturer: Data?

    /// Strangers' devices have no name here: iOS knows the name of a device on the same Apple Account, or one it has
    /// met before. Televisions and speakers do have one, so something must also say Apple made it.
    var isOffered: Bool {
        guard connectable, let name, !name.isEmpty else { return false }
        if TargetKind.allCases.contains(where: { name.localizedCaseInsensitiveContains($0.label) }) { return true }
        let isApple = manufacturer?.starts(with: [0x4C, 0x00]) == true
        return isApple && !Self.otherProducts.contains { name.localizedCaseInsensitiveContains($0) }
    }

    private static let otherProducts = ["Mac", "Watch", "AirPods", "Apple TV", "HomePod", "Pencil", "Beats", "Keyboard", "Mouse", "Trackpad"]
}

/// Opens Bluetooth links to other devices. Nothing here decides anything; HostLink does.
@MainActor
protocol CentralLinking: AnyObject {
    var onPower: ((Bool) -> Void)? { get set }
    var onSighting: ((HostSighting) -> Void)? { get set }
    var onOpened: ((UUID) -> Void)? { get set }
    var onEnded: ((UUID) -> Void)? { get set }
    func start()
    func scan()
    func stopScanning()
    /// False when iOS no longer knows the device.
    func open(_ id: UUID) -> Bool
    func close(_ id: UUID)
}

@MainActor
protocol HostLinking: AnyObject {
    var onChange: (() -> Void)? { get set }
    var nearby: [NearbyDevice] { get }
    var attempt: HostAttempt { get }
    var record: HostLinkRecord { get }
    /// The device to reach for by itself, and the one to save for next time.
    var remembered: UUID? { get set }
    func update(active: Bool, ready: Bool, acceptedBy central: UUID?)
    func choose(_ id: UUID)
    func stop()
}

/// Drift's side of starting a connection.
///
/// Drift is the keyboard and mouse, so it can only wait to be connected to, and an iPad on the same Apple Account may
/// never list it in Settings (docs/connecting.md). This opens an ordinary Bluetooth link to that iPad instead, and
/// leaves pairing and the keyboard to iPadOS. A link alone is never called connected: only the iPad subscribing to
/// Drift's reports is, and HIDPeripheralController sees that.
///
/// It opens a link only to a device someone tapped, or one that accepted Drift before.
@MainActor
final class HostLink: HostLinking {
    var onChange: (() -> Void)?
    private(set) var nearby: [NearbyDevice] = []
    private(set) var attempt: HostAttempt = .none
    private(set) var record = HostLinkRecord()
    var remembered: UUID?

    private let makeCentral: @MainActor () -> any CentralLinking
    private let patience: Duration
    private let retryDelay: (Int) -> Duration
    private var central: (any CentralLinking)?
    private var powered = false
    private var searching = false
    private var accepted = false
    /// The one device Drift wants a link to, and whether it has it.
    private var target: UUID?
    private var linkOpen = false
    private var retries = 0
    private var retryTask: Task<Void, Never>?
    private var patienceTask: Task<Void, Never>?
    private var seen: Set<UUID> = []
    private var named: Set<UUID> = []
    private var offered: Set<UUID> = []

    init(
        makeCentral: @escaping @MainActor () -> any CentralLinking = { SystemCentral() },
        patience: Duration = .seconds(20),
        retryDelay: @escaping (Int) -> Duration = { .seconds(min(30, 1 << min($0, 5))) }
    ) {
        self.makeCentral = makeCentral
        self.patience = patience
        self.retryDelay = retryDelay
    }

    /// `ready` means Drift's own services are published: a link opened before that would find no keyboard.
    func update(active: Bool, ready: Bool, acceptedBy central: UUID?) {
        if let central {
            settle(on: central)
        } else {
            accepted = false
        }
        let search = active && ready && central == nil
        if search, !searching {
            searching = true
            startCentralIfNeeded()
            begin()
        } else if !search, searching {
            searching = false
            self.central?.stopScanning()
            retryTask?.cancel()
            // An attempt nobody is watching stops. A link that's up stays: the iPad may be using it.
            if !active || central != nil { dropUnopenedTarget() }
        }
        if !active, !nearby.isEmpty || attempt != .none {
            nearby = []
            endAttempt()
            onChange?()
        }
    }

    func choose(_ id: UUID) {
        guard searching, powered else { return }
        count(\.taps)
        if let target { central?.close(target) }
        target = id
        linkOpen = false
        retries = 0
        retryTask?.cancel()
        attempt = .trying(id)
        onChange?()
        patienceTask?.cancel()
        patienceTask = Task { [weak self, patience] in
            do { try await Task.sleep(for: patience) } catch { return }
            self?.giveUpWaiting(for: id)
        }
        open(id)
    }

    func stop() {
        searching = false
        retryTask?.cancel()
        central?.stopScanning()
        if let target { central?.close(target) }
        target = nil
        linkOpen = false
        endAttempt()
        nearby = []
        central = nil
        powered = false
    }

    // MARK: Inside

    private func startCentralIfNeeded() {
        guard central == nil else { return }
        let central = makeCentral()
        self.central = central
        central.onPower = { [weak self] in self?.powerChanged($0) }
        central.onSighting = { [weak self] in self?.saw($0) }
        central.onOpened = { [weak self] in self?.opened($0) }
        central.onEnded = { [weak self] in self?.ended($0) }
        central.start()
    }

    private func begin() {
        guard searching, powered else { return }
        central?.scan()
        guard attempt == .none, let remembered, !(target == remembered && linkOpen) else { return }
        if let target, target != remembered { central?.close(target) }
        target = remembered
        linkOpen = false
        retries = 0
        open(remembered)
    }

    private func open(_ id: UUID) {
        guard central?.open(id) == false else { return }
        // iOS has forgotten it, so waiting won't help. A scan can still find it again under a new identifier.
        target = nil
        if attempt == .trying(id) { giveUpWaiting(for: id) }
    }

    private func powerChanged(_ on: Bool) {
        powered = on
        if on {
            begin()
        } else {
            linkOpen = false
            target = nil
            retryTask?.cancel()
            nearby = []
            endAttempt()
            onChange?()
        }
    }

    private func saw(_ sighting: HostSighting) {
        guard searching else { return }
        seen.insert(sighting.id)
        if sighting.name?.isEmpty == false { named.insert(sighting.id) }
        if sighting.isOffered { offered.insert(sighting.id) }
        record.devicesSeen = UInt16(clamping: seen.count)
        record.devicesNamed = UInt16(clamping: named.count)
        record.devicesOffered = UInt16(clamping: offered.count)
        guard sighting.isOffered, let name = sighting.name else { return }
        let device = NearbyDevice(id: sighting.id, name: name)
        guard !nearby.contains(device) else { return }
        nearby.removeAll { $0.id == device.id }
        nearby.append(device)
        nearby.sort { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        onChange?()
    }

    private func opened(_ id: UUID) {
        guard id == target else {
            central?.close(id)
            return
        }
        linkOpen = true
        retries = 0
        count(\.linksOpened)
    }

    private func ended(_ id: UUID) {
        guard id == target else { return }
        if linkOpen { count(\.linksEnded) }
        linkOpen = false
        guard searching else { return }
        retries += 1
        let delay = retryDelay(retries)
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, self.searching, self.target == id, !self.linkOpen else { return }
            self.open(id)
        }
    }

    /// The other device is using Drift. Remembers which, so the next time needs no tap.
    private func settle(on central: UUID) {
        guard !accepted else { return }
        accepted = true
        if let target, linkOpen {
            record.acceptedOnOurLink = true
            remembered = target
        } else {
            record.acceptedByItself = true
            remembered = central
        }
        endAttempt()
        onChange?()
    }

    private func dropUnopenedTarget() {
        guard let target, !linkOpen else { return }
        central?.close(target)
        self.target = nil
    }

    private func giveUpWaiting(for id: UUID) {
        guard attempt == .trying(id) else { return }
        attempt = .noAnswer(id)
        onChange?()
    }

    private func endAttempt() {
        patienceTask?.cancel()
        attempt = .none
    }

    private func count(_ field: WritableKeyPath<HostLinkRecord, UInt16>) {
        if record[keyPath: field] < .max { record[keyPath: field] += 1 }
    }
}

/// CoreBluetooth's central role, passed straight through.
@MainActor
final class SystemCentral: NSObject, CentralLinking, @preconcurrency CBCentralManagerDelegate {
    var onPower: ((Bool) -> Void)?
    var onSighting: ((HostSighting) -> Void)?
    var onOpened: ((UUID) -> Void)?
    var onEnded: ((UUID) -> Void)?

    private var manager: CBCentralManager?
    /// CoreBluetooth drops a link when nobody holds its peripheral.
    private var held: [UUID: CBPeripheral] = [:]

    func start() {
        // The keyboard side already says when Bluetooth is off.
        manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    /// Unfiltered, because an iPad with no app of ours advertises no service to look for.
    func scan() { manager?.scanForPeripherals(withServices: nil) }

    func stopScanning() {
        guard manager?.state == .poweredOn else { return }
        manager?.stopScan()
    }

    func open(_ id: UUID) -> Bool {
        guard let manager, manager.state == .poweredOn,
              let peripheral = held[id] ?? manager.retrievePeripherals(withIdentifiers: [id]).first else { return false }
        held[id] = peripheral
        manager.connect(peripheral)
        return true
    }

    func close(_ id: UUID) {
        guard let manager, manager.state == .poweredOn, let peripheral = held[id] else { return }
        manager.cancelPeripheralConnection(peripheral)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) { onPower?(central.state == .poweredOn) }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let sighting = HostSighting(
            id: peripheral.identifier,
            name: peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String,
            connectable: advertisementData[CBAdvertisementDataIsConnectable] as? Bool ?? true,
            manufacturer: advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        )
        if sighting.isOffered { held[sighting.id] = peripheral }
        onSighting?(sighting)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { onOpened?(peripheral.identifier) }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) { onEnded?(peripheral.identifier) }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) { onEnded?(peripheral.identifier) }
}
