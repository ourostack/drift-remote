@preconcurrency import CoreBluetooth
import Foundation
import UIKit

@MainActor
protocol HIDPeripheralEventSource: AnyObject {}

@MainActor
protocol HIDPeripheralControllerDelegate: AnyObject {
    func peripheralController(_ controller: any HIDPeripheralEventSource, didChange event: HIDPeripheralEvent)
}

enum HIDPeripheralEvent {
    case preparing
    case ready
    case connected(mouse: Bool, keyboard: Bool, consumer: Bool, mode: HIDProtocolMode)
    case disconnected
    case poweredOff
    case unauthorized
    case unsupported
    case resetting
    case hidServiceRejected
    case targetSuspended
    case targetResumed
}

@MainActor
protocol HIDPeripheralControlling: HIDPeripheralEventSource {
    var delegate: HIDPeripheralControllerDelegate? { get set }
    func start()
    func stop()
    func sendMotion(x: Int8, y: Int8) -> Bool
    func sendClick() -> Bool
    func sendBack() -> Bool
    func sendHome() -> Bool
    func sendPlayPause() -> Bool
    func beginDrag() -> Bool
    func sendDragMotion(x: Int8, y: Int8) -> Bool
    func endDrag() -> Bool
    func republishReadiness()
}

@MainActor
protocol PeripheralManaging: AnyObject {
    var state: CBManagerState { get }
    func stopAdvertising()
    func removeAllServices()
    func add(_ service: CBMutableService)
    func startAdvertising(_ advertisementData: [String: Any]?)
    func notify(
        _ data: Data,
        characteristic: CBMutableCharacteristic,
        centralID: UUID,
        central: CBCentral?
    ) -> Bool
}

extension CBPeripheralManager: PeripheralManaging {
    func notify(
        _ data: Data,
        characteristic: CBMutableCharacteristic,
        centralID: UUID,
        central: CBCentral?
    ) -> Bool {
        #if targetEnvironment(simulator)
        false
        #else
        guard let central else { return false }
        return updateValue(data, for: characteristic, onSubscribedCentrals: [central])
        #endif
    }
}

private enum CharacteristicRole: Hashable {
    case battery
    case hidInformation
    case reportMap
    case controlPoint
    case protocolMode
    case mouse
    case keyboardInput
    case keyboardOutput
    case consumer
    case bootMouse
    case bootKeyboardInput
    case bootKeyboardOutput

    var readable: Bool { self != .controlPoint }
    var writable: Bool {
        [.controlPoint, .protocolMode, .keyboardOutput, .bootKeyboardOutput].contains(self)
    }
}

private struct QueuedReport {
    enum Semantic: Equatable {
        case motion
        case action
        case requiredNeutral
        case baseline
        case dragPress
        case dragMotion
        case dragRelease
        case battery

        var isCoalescibleMotion: Bool { self == .motion || self == .dragMotion }
    }

    let data: Data
    let characteristic: CBMutableCharacteristic
    let centralID: UUID
    let central: CBCentral?
    let role: CharacteristicRole
    let neutral: Data?
    let semantic: Semantic
}

private struct ReportTarget {
    let centralID: UUID
    let central: CBCentral?
    let characteristic: CBMutableCharacteristic
}

private struct DragOrigin {
    let target: ReportTarget
    let role: CharacteristicRole
    let mode: HIDProtocolMode
    var releasePending: Bool = false
}

@MainActor
final class HIDPeripheralController: NSObject, HIDPeripheralControlling, @preconcurrency CBPeripheralManagerDelegate {
    weak var delegate: HIDPeripheralControllerDelegate?

    private var manager: (any PeripheralManaging)?
    private let managerFactory: @MainActor (CBPeripheralManagerDelegate) -> any PeripheralManaging
    private var batteryService: CBMutableService?
    private var hidService: CBMutableService?
    private var roles: [ObjectIdentifier: CharacteristicRole] = [:]
    private var characteristics: [CharacteristicRole: CBMutableCharacteristic] = [:]
    private var subscriptions: [UUID: Set<CharacteristicRole>] = [:]
    private var centrals: [UUID: CBCentral?] = [:]
    private var mouseSequence: [UUID: UInt64] = [:]
    private var nextSequence: UInt64 = 0
    private var activeCentralID: UUID?
    private var mode: HIDProtocolMode = .report
    private var queue: [QueuedReport] = []
    private var userBarrier = false
    private var acceptsUserInput = true
    private var keyboardLED: UInt8 = 0
    private var bootKeyboardLED: UInt8 = 0
    private var logicalValues: [CharacteristicRole: Data] = [:]
    private var dragOrigin: DragOrigin?
    private var hasInstalledDatabase = false
    private let batteryMonitor = DeviceBatteryMonitor()

    init(
        managerFactory: @escaping @MainActor (CBPeripheralManagerDelegate) -> any PeripheralManaging = { delegate in
            CBPeripheralManager(
                delegate: delegate,
                queue: .main,
                options: [CBPeripheralManagerOptionRestoreIdentifierKey: "app.driftremote.peripheral"]
            )
        }
    ) {
        self.managerFactory = managerFactory
        super.init()
        seedLogicalValues()
    }

    func start() {
        guard manager == nil else { return }
        delegate?.peripheralController(self, didChange: .preparing)
        batteryMonitor.onChange = { [weak self] byte in self?.batteryChanged(byte) }
        batteryMonitor.start()
        manager = managerFactory(self)
    }

    func stop() {
        acceptsUserInput = false
        releaseDragBeforeDestructiveTransition()
        manager?.stopAdvertising()
        manager?.removeAllServices()
        hasInstalledDatabase = false
        resetConnectionState()
        batteryMonitor.stop()
        manager = nil
    }

    @discardableResult
    func sendMotion(x: Int8, y: Int8) -> Bool {
        guard acceptsUserInput,
              let target = currentTarget(for: mode == .report ? .mouse : .bootMouse) else { return false }
        let report = mode == .report ? HIDReport.mouse(x: x, y: y).data : Data([0, UInt8(bitPattern: x), UInt8(bitPattern: y)])
        return enqueueOrSend(report, role: mode == .report ? .mouse : .bootMouse, target: target, neutral: nil, semantic: .motion)
    }

    @discardableResult
    func beginDrag() -> Bool {
        guard acceptsUserInput, dragOrigin == nil else { return false }
        let role: CharacteristicRole = mode == .report ? .mouse : .bootMouse
        guard let target = currentTarget(for: role) else { return false }
        let press = mode == .report ? HIDReport.primaryClick.data : HIDReport.bootPrimaryClick.data
        guard enqueueOrSend(press, role: role, target: target, neutral: nil, semantic: .dragPress, reservingRelease: true) else {
            return false
        }
        dragOrigin = DragOrigin(target: target, role: role, mode: mode)
        return true
    }

    @discardableResult
    func sendDragMotion(x: Int8, y: Int8) -> Bool {
        guard acceptsUserInput, let origin = dragOrigin, !origin.releasePending else { return false }
        let report = origin.mode == .report
            ? HIDReport.mouseReport(buttons: 1, x: x, y: y).data
            : HIDReport.bootMouseReport(buttons: 1, x: x, y: y).data
        return enqueueOrSend(report, role: origin.role, target: origin.target, neutral: nil, semantic: .dragMotion)
    }

    @discardableResult
    func endDrag() -> Bool {
        guard var origin = dragOrigin, !origin.releasePending else { return false }
        origin.releasePending = true
        dragOrigin = origin
        let neutral = baseline(for: origin.role)
        precondition(
            enqueueOrSend(neutral, role: origin.role, target: origin.target, neutral: nil, semantic: .dragRelease),
            "An accepted drag always reserves its release capacity"
        )
        return true
    }

    @discardableResult
    func sendClick() -> Bool {
        let role: CharacteristicRole = mode == .report ? .mouse : .bootMouse
        let press = mode == .report ? HIDReport.primaryClick.data : HIDReport.bootPrimaryClick.data
        let neutral = mode == .report ? HIDReport.mouseNeutral.data : HIDReport.bootMouseNeutral.data
        guard let target = currentTarget(for: role) else { return false }
        return enqueueOrSend(press, role: role, target: target, neutral: neutral, semantic: .action)
    }

    @discardableResult
    func sendBack() -> Bool {
        let role: CharacteristicRole = mode == .report ? .keyboardInput : .bootKeyboardInput
        guard let target = currentTarget(for: role) else { return false }
        return enqueueOrSend(HIDReport.escape.data, role: role, target: target, neutral: HIDReport.keyboardNeutral.data, semantic: .action)
    }

    @discardableResult
    func sendHome() -> Bool {
        guard mode == .report, let target = currentTarget(for: .consumer) else { return false }
        return enqueueOrSend(HIDReport.home.data, role: .consumer, target: target, neutral: HIDReport.consumerNeutral.data, semantic: .action)
    }

    @discardableResult
    func sendPlayPause() -> Bool {
        guard mode == .report, let target = currentTarget(for: .consumer) else { return false }
        return enqueueOrSend(HIDReport.playPause.data, role: .consumer, target: target, neutral: HIDReport.consumerNeutral.data, semantic: .action)
    }

    var pendingReportCount: Int { queue.count }
    var hasPendingDragRelease: Bool { queue.contains { $0.semantic == .dragRelease } }

    func republishReadiness() {
        publishReadiness()
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        managerStateDidChange(peripheral.state)
    }

    func managerStateDidChange(_ state: CBManagerState) {
        switch state {
        case .poweredOn:
            if hasInstalledDatabase {
                publishReadiness()
                return
            }
            guard let manager else { return }
            installServices(on: manager)
        case .poweredOff:
            hasInstalledDatabase = false
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .poweredOff)
        case .unauthorized:
            hasInstalledDatabase = false
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .unauthorized)
        case .unsupported:
            hasInstalledDatabase = false
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .unsupported)
        case .resetting:
            hasInstalledDatabase = false
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .resetting)
        case .unknown:
            delegate?.peripheralController(self, didChange: .preparing)
        @unknown default:
            delegate?.peripheralController(self, didChange: .unsupported)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        serviceDidAdd(service, error: error)
    }

    func serviceDidAdd(_ service: CBService, error: Error?) {
        guard let manager else { return }
        if let error {
            releaseDragBeforeDestructiveTransition()
            manager.stopAdvertising()
            manager.removeAllServices()
            hasInstalledDatabase = false
            resetConnectionState()
            let cbError = error as? CBError
            delegate?.peripheralController(self, didChange: cbError?.code == .uuidNotAllowed ? .hidServiceRejected : .unsupported)
            return
        }
        if service.uuid == uuid(HIDContract.batteryServiceUUID), let hidService {
            manager.add(hidService)
        } else if service.uuid == uuid(HIDContract.hidServiceUUID) {
            manager.startAdvertising([
                CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
                CBAdvertisementDataServiceUUIDsKey: [uuid(HIDContract.hidServiceUUID)]
            ])
            delegate?.peripheralController(self, didChange: .ready)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        subscribe(centralID: central.identifier, central: central, characteristic: characteristic)
    }

    func subscribe(centralID: UUID, central: CBCentral? = nil, characteristic: CBCharacteristic) {
        guard let role = roles[ObjectIdentifier(characteristic)] else { return }
        centrals[centralID] = .some(central)
        subscriptions[centralID, default: []].insert(role)
        sendBaseline(role: role, centralID: centralID, central: central)
        if role == currentMouseRole {
            nextSequence &+= 1
            mouseSequence[centralID] = nextSequence
            if dragOrigin == nil { activeCentralID = centralID }
        }
        publishReadiness()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        unsubscribe(centralID: central.identifier, characteristic: characteristic)
    }

    func unsubscribe(centralID: UUID, characteristic: CBCharacteristic) {
        guard let role = roles[ObjectIdentifier(characteristic)] else { return }
        subscriptions[centralID]?.remove(role)
        queue.removeAll { $0.centralID == centralID && $0.role == role }
        if dragOrigin?.target.centralID == centralID, dragOrigin?.role == role {
            neutralizeDragLocally()
        }
        if role == currentMouseRole, activeCentralID == centralID {
            activeCentralID = mouseSequence
                .filter { subscriptions[$0.key, default: []].contains(currentMouseRole) }
                .max(by: { $0.value < $1.value })?.key
        }
        if subscriptions[centralID]?.isEmpty == true {
            subscriptions.removeValue(forKey: centralID)
            centrals.removeValue(forKey: centralID)
            mouseSequence.removeValue(forKey: centralID)
        }
        publishReadiness()
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        managerReady()
    }

    func managerReady() {
        drain()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard let role = roles[ObjectIdentifier(request.characteristic)] else {
            peripheral.respond(to: request, withResult: .requestNotSupported)
            return
        }
        guard role.readable else {
            peripheral.respond(to: request, withResult: .readNotPermitted)
            return
        }
        let value = readValue(for: role)
        guard request.offset >= 0, request.offset <= value.count else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = Data(value.dropFirst(request.offset))
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        var assembled: [CharacteristicRole: Data] = [:]
        var orderedRoles: [CharacteristicRole] = []

        for request in requests {
            guard let role = roles[ObjectIdentifier(request.characteristic)] else {
                peripheral.respond(to: first, withResult: .requestNotSupported); return
            }
            guard role.writable else {
                peripheral.respond(to: first, withResult: .writeNotPermitted); return
            }
            let priorCount = assembled[role]?.count ?? 0
            guard request.offset == priorCount else {
                peripheral.respond(to: first, withResult: .invalidOffset); return
            }
            guard let segment = request.value, !segment.isEmpty else {
                peripheral.respond(to: first, withResult: .invalidAttributeValueLength); return
            }
            if assembled[role] == nil { orderedRoles.append(role) }
            assembled[role, default: Data()].append(segment)
            if assembled[role]!.count > 1 {
                peripheral.respond(to: first, withResult: .invalidAttributeValueLength); return
            }
        }

        for role in orderedRoles {
            guard let value = assembled[role], value.count == 1 else {
                peripheral.respond(to: first, withResult: .invalidAttributeValueLength); return
            }
            let byte = value[0]
            if (role == .controlPoint || role == .protocolMode), byte > 1 {
                peripheral.respond(to: first, withResult: .requestNotSupported); return
            }
        }

        for role in orderedRoles {
            applyWrite(assembled[role]![0], to: role)
        }
        peripheral.respond(to: first, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        if let restored = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] {
            restore(services: restored)
        }
    }

    func restore(services: [CBMutableService]) {
        resetConnectionState()
        guard rebuildReferences(from: services) else {
            guard let manager else { return }
            installServices(on: manager)
            return
        }
        hasInstalledDatabase = true
        #if !targetEnvironment(simulator)
        for characteristic in characteristics.values {
            for central in characteristic.subscribedCentrals ?? [] {
                subscribe(centralID: central.identifier, central: central, characteristic: characteristic)
            }
        }
        #endif
        publishReadiness()
    }

    private var currentMouseRole: CharacteristicRole { mode == .report ? .mouse : .bootMouse }

    private func uuid(_ value: String) -> CBUUID { CBUUID(string: value) }

    private func seedLogicalValues() {
        logicalValues[.mouse] = HIDReport.mouseNeutral.data
        logicalValues[.bootMouse] = HIDReport.bootMouseNeutral.data
        logicalValues[.keyboardInput] = HIDReport.keyboardNeutral.data
        logicalValues[.bootKeyboardInput] = HIDReport.keyboardNeutral.data
        logicalValues[.consumer] = HIDReport.consumerNeutral.data
    }

    private func installServices(on peripheral: any PeripheralManaging) {
        resetConnectionState()
        acceptsUserInput = true
        peripheral.stopAdvertising()
        peripheral.removeAllServices()
        hasInstalledDatabase = true
        roles.removeAll()
        characteristics.removeAll()

        let battery = makeCharacteristic(
            .battery,
            uuid: HIDContract.batteryLevelUUID,
            properties: [.read, .notifyEncryptionRequired],
            permissions: [.readEncryptionRequired],
            descriptors: [reportReference([0x05, 0x01])]
        )
        let batteryService = CBMutableService(type: uuid(HIDContract.batteryServiceUUID), primary: true)
        batteryService.characteristics = [battery]
        self.batteryService = batteryService

        let hidInfo = makeCharacteristic(.hidInformation, uuid: HIDContract.hidInformationUUID, properties: [.read], value: HIDContract.hidInformation, permissions: [.readEncryptionRequired])
        let reportMap = makeCharacteristic(.reportMap, uuid: HIDContract.reportMapUUID, properties: [.read], value: HIDContract.reportMap, permissions: [.readEncryptionRequired], descriptors: [CBMutableDescriptor(type: uuid(HIDContract.externalReportReferenceUUID), value: Data([0x19, 0x2A]))])
        let control = makeCharacteristic(.controlPoint, uuid: HIDContract.hidControlPointUUID, properties: [.writeWithoutResponse], permissions: [.writeEncryptionRequired])
        let protocolMode = makeCharacteristic(.protocolMode, uuid: HIDContract.protocolModeUUID, properties: [.read, .writeWithoutResponse], permissions: [.readEncryptionRequired, .writeEncryptionRequired])
        let mouse = makeCharacteristic(.mouse, uuid: HIDContract.reportUUID, properties: [.read, .notifyEncryptionRequired], permissions: [.readEncryptionRequired], descriptors: [reportReference([0x01, 0x01])])
        let keyboard = makeCharacteristic(.keyboardInput, uuid: HIDContract.reportUUID, properties: [.read, .notifyEncryptionRequired], permissions: [.readEncryptionRequired], descriptors: [reportReference([0x02, 0x01])])
        let keyboardOutput = makeCharacteristic(.keyboardOutput, uuid: HIDContract.reportUUID, properties: [.read, .write, .writeWithoutResponse], permissions: [.readEncryptionRequired, .writeEncryptionRequired], descriptors: [reportReference([0x03, 0x02])])
        let consumer = makeCharacteristic(.consumer, uuid: HIDContract.reportUUID, properties: [.read, .notifyEncryptionRequired], permissions: [.readEncryptionRequired], descriptors: [reportReference([0x04, 0x01])])
        let bootMouse = makeCharacteristic(.bootMouse, uuid: HIDContract.bootMouseInputUUID, properties: [.read, .notifyEncryptionRequired], permissions: [.readEncryptionRequired])
        let bootKeyboard = makeCharacteristic(.bootKeyboardInput, uuid: HIDContract.bootKeyboardInputUUID, properties: [.read, .notifyEncryptionRequired], permissions: [.readEncryptionRequired])
        let bootKeyboardOutput = makeCharacteristic(.bootKeyboardOutput, uuid: HIDContract.bootKeyboardOutputUUID, properties: [.read, .write, .writeWithoutResponse], permissions: [.readEncryptionRequired, .writeEncryptionRequired])

        let hidService = CBMutableService(type: uuid(HIDContract.hidServiceUUID), primary: true)
        hidService.characteristics = [hidInfo, reportMap, control, protocolMode, mouse, keyboard, keyboardOutput, consumer, bootMouse, bootKeyboard, bootKeyboardOutput]
        hidService.includedServices = [batteryService]
        self.hidService = hidService
        peripheral.add(batteryService)
    }

    private func makeCharacteristic(
        _ role: CharacteristicRole,
        uuid uuidString: String,
        properties: CBCharacteristicProperties,
        value: Data? = nil,
        permissions: CBAttributePermissions,
        descriptors: [CBDescriptor]? = nil
    ) -> CBMutableCharacteristic {
        let characteristic = CBMutableCharacteristic(type: uuid(uuidString), properties: properties, value: value, permissions: permissions)
        characteristic.descriptors = descriptors
        roles[ObjectIdentifier(characteristic)] = role
        characteristics[role] = characteristic
        return characteristic
    }

    private func reportReference(_ bytes: [UInt8]) -> CBMutableDescriptor {
        CBMutableDescriptor(type: uuid(HIDContract.reportReferenceUUID), value: Data(bytes))
    }

    private func currentTarget(for role: CharacteristicRole) -> ReportTarget? {
        guard let id = activeCentralID,
              subscriptions[id, default: []].contains(role),
              let characteristic = characteristics[role] else { return nil }
        let central = centrals[id] ?? nil
        return ReportTarget(centralID: id, central: central, characteristic: characteristic)
    }

    private func enqueueOrSend(
        _ data: Data,
        role: CharacteristicRole,
        target: ReportTarget,
        neutral: Data?,
        semantic: QueuedReport.Semantic,
        reservingRelease: Bool = false
    ) -> Bool {
        let normalCapacity = dragOrigin == nil && !reservingRelease ? 56 : 55
        if reservingRelease, queue.count >= 55 { return false }
        if semantic == .dragRelease {
            // One slot is reserved for a delayed action neutral and one for an
            // accepted drag's release. Normal admission never consumes either.
            guard queue.count < 57 else { return false }
        } else if queue.count >= normalCapacity {
            if semantic.isCoalescibleMotion,
               let oldestMotion = queue.firstIndex(where: { $0.semantic.isCoalescibleMotion }) {
                queue.remove(at: oldestMotion)
            } else { return false }
            guard queue.count < normalCapacity else { return false }
        }
        let report = QueuedReport(
            data: data,
            characteristic: target.characteristic,
            centralID: target.centralID,
            central: target.central,
            role: role,
            neutral: neutral,
            semantic: semantic
        )
        queue.append(report)
        drain()
        return true
    }

    private func drain() {
        guard !userBarrier, let manager else { return }
        while let report = queue.first {
            guard subscriptions[report.centralID, default: []].contains(report.role) else {
                queue.removeFirst(); continue
            }
            guard manager.notify(
                report.data,
                characteristic: report.characteristic,
                centralID: report.centralID,
                central: report.central
            ) else { return }
            queue.removeFirst()
            logicalValues[report.role] = report.data
            if report.semantic == .dragRelease { finishDragRelease() }
            if let neutral = report.neutral {
                userBarrier = true
                Task { @MainActor [weak self, weak central = report.central, weak characteristic = report.characteristic] in
                    try? await Task.sleep(for: .milliseconds(32))
                    guard let self, let characteristic else { return }
                    self.sendRequiredNeutral(
                        neutral,
                        role: report.role,
                        centralID: report.centralID,
                        central: central,
                        characteristic: characteristic
                    )
                }
                return
            }
        }
    }

    private func sendRequiredNeutral(
        _ data: Data,
        role: CharacteristicRole,
        centralID: UUID,
        central: CBCentral?,
        characteristic: CBMutableCharacteristic
    ) {
        guard subscriptions[centralID, default: []].contains(role), let manager else {
            userBarrier = false
            logicalValues[role] = baseline(for: role)
            drain()
            return
        }
        if manager.notify(data, characteristic: characteristic, centralID: centralID, central: central) {
            logicalValues[role] = data
            userBarrier = false
            drain()
        } else {
            queue.insert(
                QueuedReport(
                    data: data,
                    characteristic: characteristic,
                    centralID: centralID,
                    central: central,
                    role: role,
                    neutral: nil,
                    semantic: .requiredNeutral
                ),
                at: 0
            )
            userBarrier = false
        }
    }

    private func sendBaseline(role: CharacteristicRole, centralID: UUID, central: CBCentral?) {
        guard let characteristic = characteristics[role], let manager else { return }
        let value = baseline(for: role)
        if !manager.notify(value, characteristic: characteristic, centralID: centralID, central: central) {
            guard queue.count < 56 else { return }
            queue.append(
                QueuedReport(
                    data: value,
                    characteristic: characteristic,
                    centralID: centralID,
                    central: central,
                    role: role,
                    neutral: nil,
                    semantic: .baseline
                )
            )
        }
    }

    private func baseline(for role: CharacteristicRole) -> Data {
        switch role {
        case .battery: Data([batteryMonitor.current])
        case .mouse: HIDReport.mouseNeutral.data
        case .bootMouse: HIDReport.bootMouseNeutral.data
        case .keyboardInput, .bootKeyboardInput: HIDReport.keyboardNeutral.data
        case .consumer: HIDReport.consumerNeutral.data
        default: Data()
        }
    }

    private func readValue(for role: CharacteristicRole) -> Data {
        switch role {
        case .battery: Data([batteryMonitor.current])
        case .hidInformation: HIDContract.hidInformation
        case .reportMap: HIDContract.reportMap
        case .protocolMode: Data([mode == .report ? 1 : 0])
        case .keyboardOutput: Data([keyboardLED])
        case .bootKeyboardOutput: Data([bootKeyboardLED])
        default: logicalValues[role] ?? baseline(for: role)
        }
    }

    private func applyWrite(_ byte: UInt8, to role: CharacteristicRole) {
        switch role {
        case .controlPoint:
            if byte == 0 { releaseDragBeforeDestructiveTransition() }
            acceptsUserInput = byte == 1
            delegate?.peripheralController(self, didChange: byte == 0 ? .targetSuspended : .targetResumed)
        case .protocolMode:
            let newMode: HIDProtocolMode = byte == 0 ? .boot : .report
            guard newMode != mode else { return }
            releaseDragBeforeDestructiveTransition()
            mode = newMode
            activeCentralID = nil
            queue.removeAll()
            userBarrier = false
            publishReadiness()
        case .keyboardOutput:
            keyboardLED = byte & 0x1F
        case .bootKeyboardOutput:
            bootKeyboardLED = byte & 0x1F
        default:
            break
        }
    }

    func writeControlPoint(_ byte: UInt8) {
        guard byte <= 1 else { return }
        applyWrite(byte, to: .controlPoint)
    }

    func writeProtocolMode(_ byte: UInt8) {
        guard byte <= 1 else { return }
        applyWrite(byte, to: .protocolMode)
    }

    private func publishReadiness() {
        if activeCentralID == nil {
            activeCentralID = mouseSequence
                .filter { subscriptions[$0.key, default: []].contains(currentMouseRole) }
                .max(by: { $0.value < $1.value })?.key
        }
        guard let id = activeCentralID, subscriptions[id, default: []].contains(currentMouseRole) else {
            delegate?.peripheralController(self, didChange: .disconnected)
            return
        }
        let subscribed = subscriptions[id, default: []]
        let keyboard = subscribed.contains(mode == .report ? .keyboardInput : .bootKeyboardInput)
        let consumer = mode == .report && subscribed.contains(.consumer)
        delegate?.peripheralController(self, didChange: .connected(mouse: true, keyboard: keyboard, consumer: consumer, mode: mode))
    }

    func batteryChanged(_ byte: UInt8) {
        guard let manager, let characteristic = characteristics[.battery] else { return }
        for (id, subscribed) in subscriptions where subscribed.contains(.battery) {
            let central = centrals[id] ?? nil
            if !manager.notify(Data([byte]), characteristic: characteristic, centralID: id, central: central), queue.count < 56 {
                queue.append(
                    QueuedReport(
                        data: Data([byte]),
                        characteristic: characteristic,
                        centralID: id,
                        central: central,
                        role: .battery,
                        neutral: nil,
                        semantic: .battery
                    )
                )
            }
        }
    }

    private func resetConnectionState() {
        neutralizeDragLocally()
        activeCentralID = nil
        subscriptions.removeAll()
        centrals.removeAll()
        queue.removeAll()
        userBarrier = false
        seedLogicalValues()
    }

    @discardableResult
    private func rebuildReferences(from services: [CBMutableService]) -> Bool {
        roles.removeAll()
        characteristics.removeAll()
        for service in services {
            if service.uuid == uuid(HIDContract.batteryServiceUUID) { batteryService = service }
            if service.uuid == uuid(HIDContract.hidServiceUUID) { hidService = service }
            for characteristic in service.characteristics ?? [] {
                guard let mutable = characteristic as? CBMutableCharacteristic else { continue }
                guard let role = inferRole(for: mutable) else { return false }
                roles[ObjectIdentifier(mutable)] = role
                characteristics[role] = mutable
            }
        }
        return characteristics[.mouse] != nil && characteristics[.consumer] != nil
    }

    private func inferRole(for characteristic: CBMutableCharacteristic) -> CharacteristicRole? {
        switch characteristic.uuid {
        case uuid(HIDContract.batteryLevelUUID): return .battery
        case uuid(HIDContract.hidInformationUUID): return .hidInformation
        case uuid(HIDContract.reportMapUUID): return .reportMap
        case uuid(HIDContract.hidControlPointUUID): return .controlPoint
        case uuid(HIDContract.protocolModeUUID): return .protocolMode
        case uuid(HIDContract.bootMouseInputUUID): return .bootMouse
        case uuid(HIDContract.bootKeyboardInputUUID): return .bootKeyboardInput
        case uuid(HIDContract.bootKeyboardOutputUUID): return .bootKeyboardOutput
        case uuid(HIDContract.reportUUID):
            guard let descriptor = characteristic.descriptors?.first(where: { $0.uuid == uuid(HIDContract.reportReferenceUUID) }),
                  let data = descriptor.value as? Data,
                  data.count == 2 else { return nil }
            return switch (data[0], data[1]) {
            case (0x01, 0x01): .mouse
            case (0x02, 0x01): .keyboardInput
            case (0x03, 0x02): .keyboardOutput
            case (0x04, 0x01): .consumer
            default: nil
            }
        default: return nil
        }
    }

    private func releaseDragBeforeDestructiveTransition() {
        guard let origin = dragOrigin else { return }
        let neutral = baseline(for: origin.role)
        if subscriptions[origin.target.centralID, default: []].contains(origin.role), let manager {
            _ = manager.notify(
                neutral,
                characteristic: origin.target.characteristic,
                centralID: origin.target.centralID,
                central: origin.target.central
            )
        }
        neutralizeDragLocally()
    }

    private func finishDragRelease() {
        guard let origin = dragOrigin else { return }
        logicalValues[origin.role] = baseline(for: origin.role)
        dragOrigin = nil
        selectMostRecentMouseCentral()
    }

    private func neutralizeDragLocally() {
        if let origin = dragOrigin { logicalValues[origin.role] = baseline(for: origin.role) }
        dragOrigin = nil
        queue.removeAll { [.dragPress, .dragMotion, .dragRelease].contains($0.semantic) }
        selectMostRecentMouseCentral()
    }

    private func selectMostRecentMouseCentral() {
        activeCentralID = mouseSequence
            .filter { subscriptions[$0.key, default: []].contains(currentMouseRole) }
            .max(by: { $0.value < $1.value })?.key
    }
}

@MainActor
private final class DeviceBatteryMonitor: NSObject {
    private(set) var current: UInt8 = 100
    var onChange: ((UInt8) -> Void)?
    private var priorMonitoring = false
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        priorMonitoring = UIDevice.current.isBatteryMonitoringEnabled
        UIDevice.current.isBatteryMonitoringEnabled = true
        current = BatteryLevel.byte(from: UIDevice.current.batteryLevel)
        NotificationCenter.default.addObserver(self, selector: #selector(batteryLevelDidChange), name: UIDevice.batteryLevelDidChangeNotification, object: nil)
    }

    func stop() {
        guard running else { return }
        NotificationCenter.default.removeObserver(self)
        UIDevice.current.isBatteryMonitoringEnabled = priorMonitoring
        running = false
    }

    @objc private func batteryLevelDidChange() {
        let next = BatteryLevel.byte(from: UIDevice.current.batteryLevel)
        guard next != current else { return }
        current = next
        onChange?(next)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
