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
    /// It did so while that link was up, but under an identifier iOS can't connect to.
    var acceptedUnderAnotherIdentifier = false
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
    /// Whether iOS has a device by this identifier that Drift could connect to.
    func knows(_ id: UUID) -> Bool
}

@MainActor
protocol HostLinking: AnyObject {
    var onChange: (() -> Void)? { get set }
    var nearby: [NearbyDevice] { get }
    var attempt: HostAttempt { get }
    var record: HostLinkRecord { get }
    /// The device to reach for by itself, and the one to save for next time.
    var remembered: UUID? { get set }
    func update(present: Bool, ready: Bool, acceptedBy device: UUID?)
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
    private let rescanEvery: Duration
    private let retryDelay: (Int) -> Duration
    private var central: (any CentralLinking)?
    private var powered = false
    private var searching = false
    private var accepted: UUID?
    /// The one device Drift wants a link to, and whether it has it.
    private var target: UUID?
    private var linkOpen = false
    private var retries = 0
    private var retryTask: Task<Void, Never>?
    private var rescanTask: Task<Void, Never>?
    private var answerTask: Task<Void, Never>?
    private var seen: Set<UUID> = []
    private var named: Set<UUID> = []
    private var offered: Set<UUID> = []

    init(
        makeCentral: @escaping @MainActor () -> any CentralLinking = { SystemCentral() },
        patience: Duration = .seconds(20),
        rescanEvery: Duration = .seconds(5),
        retryDelay: @escaping (Int) -> Duration = { .seconds(min(60, 5 << min($0 - 1, 4))) }
    ) {
        self.makeCentral = makeCentral
        self.patience = patience
        self.rescanEvery = rescanEvery
        self.retryDelay = retryDelay
    }

    /// `present` stays true through a moment's interruption, such as a pairing alert or a glance at a notification.
    /// `ready` means Drift's own services are published: a link opened before that would find no keyboard.
    func update(present: Bool, ready: Bool, acceptedBy device: UUID?) {
        if let device, accepted != device { settle(on: device) }
        accepted = device
        let search = present && ready && device == nil
        if search, !searching {
            searching = true
            startCentralIfNeeded()
            begin()
        } else if !search, searching {
            searching = false
            central?.stopScanning()
            rescanTask?.cancel()
            retryTask?.cancel()
        }
        // A link that's up stays: the iPad may be using it.
        if !present, device == nil { dropUnopenedTarget() }
        if !present, !nearby.isEmpty || attempt != .none {
            nearby = []
            endAttempt()
            onChange?()
        }
    }

    func choose(_ id: UUID) {
        guard searching, powered else { return }
        count(\.taps)
        // Its link may be up already, with the iPad about to answer. Only a tap after "No answer" starts over.
        let keepsLink = target == id && linkOpen && attempt != .noAnswer(id)
        attempt = .trying(id)
        onChange?()
        waitForAnswer(from: id)
        guard !keepsLink else { return }
        reach(for: id)
    }

    func stop() {
        searching = false
        retryTask?.cancel()
        rescanTask?.cancel()
        central?.stopScanning()
        letGoOfTarget()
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
        keepScanning()
        // Whatever is being tried, or already linked, comes before the device from last time.
        guard attempt == .none else { return }
        if linkOpen, let target {
            waitForAnswer(from: target)
        } else if let remembered {
            reach(for: remembered)
        }
    }

    /// iOS reports each device once per scan, and a sleeping iPad may have had no name yet, so it asks again.
    private func keepScanning() {
        rescanTask?.cancel()
        rescanTask = Task { [weak self, rescanEvery] in
            while !Task.isCancelled {
                guard let self, self.searching, self.powered else { return }
                self.central?.scan()
                do { try await Task.sleep(for: rescanEvery) } catch { return }
            }
        }
    }

    private func reach(for id: UUID) {
        letGoOfTarget()
        target = id
        retries = 0
        retryTask?.cancel()
        open(id)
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
            rescanTask?.cancel()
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
        count(\.linksOpened)
        if let accepted {
            // iOS told the keyboard side first. This is the link in use.
            acceptedOverLink(to: id, as: accepted)
        } else if attempt.device != id {
            waitForAnswer(from: id)
        }
    }

    private func ended(_ id: UUID) {
        guard id == target else { return }
        if linkOpen { count(\.linksEnded) }
        linkOpen = false
        // After "No answer" the next try is the person's: retrying could keep asking someone to pair.
        guard searching, attempt != .noAnswer(id) else { return }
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
    private func settle(on device: UUID) {
        remembered = device
        if let target, target == device || central?.knows(device) != true {
            // Closing or cancelling this link could end the connection that was just accepted. If it isn't up yet,
            // iOS may be about to say so.
            if linkOpen { acceptedOverLink(to: target, as: device) }
        } else {
            record.acceptedByItself = true
            letGoOfTarget()
        }
        retries = 0
        nearby = []
        endAttempt()
        onChange?()
    }

    /// Apple doesn't say a device has one identifier in both roles. Where the two differ and iOS can't connect to the
    /// accepting one, it's most likely the device Drift linked to, and that identifier is the one to reach for.
    private func acceptedOverLink(to id: UUID, as device: UUID) {
        if id == device {
            record.acceptedOnOurLink = true
        } else {
            record.acceptedUnderAnotherIdentifier = true
            remembered = id
            onChange?()
        }
    }

    private func dropUnopenedTarget() { if !linkOpen { letGoOfTarget() } }

    /// Forgets it first, so its ending isn't taken for a dropped link.
    private func letGoOfTarget() {
        guard let old = target else { return }
        target = nil
        linkOpen = false
        central?.close(old)
    }

    /// A tapped device that doesn't answer is said to have not answered. A link Drift opened by itself is closed, so
    /// it can't stand in the way of the iPad connecting its own way, and tried again after a pause.
    private func waitForAnswer(from id: UUID) {
        answerTask?.cancel()
        answerTask = Task { [weak self, patience] in
            do { try await Task.sleep(for: patience) } catch { return }
            guard let self else { return }
            if self.attempt == .trying(id) {
                self.giveUpWaiting(for: id)
            } else if self.searching, self.attempt == .none, self.target == id, self.linkOpen {
                self.central?.close(id)
            }
        }
    }

    private func giveUpWaiting(for id: UUID) {
        guard attempt == .trying(id) else { return }
        attempt = .noAnswer(id)
        retryTask?.cancel()
        onChange?()
    }

    private func endAttempt() {
        answerTask?.cancel()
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
    func scan() {
        // Starting afresh is what makes iOS report a device again.
        manager?.stopScan()
        manager?.scanForPeripherals(withServices: nil)
    }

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

    func knows(_ id: UUID) -> Bool {
        guard let manager, manager.state == .poweredOn else { return false }
        return !manager.retrievePeripherals(withIdentifiers: [id]).isEmpty
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // Turning off or restarting Bluetooth makes every peripheral from before invalid.
        if central.state != .poweredOn { held.removeAll() }
        onPower?(central.state == .poweredOn)
    }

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
