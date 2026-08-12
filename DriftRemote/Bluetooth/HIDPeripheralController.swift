@preconcurrency import CoreBluetooth
import Foundation
import UIKit

@MainActor
protocol HIDPeripheralControllerDelegate: AnyObject {
    func peripheralController(_ controller: HIDPeripheralController, didChange event: HIDPeripheralEvent)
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
    let data: Data
    let characteristic: CBMutableCharacteristic
    let central: CBCentral
    let role: CharacteristicRole
    let neutral: Data?
}

@MainActor
final class HIDPeripheralController: NSObject, @preconcurrency CBPeripheralManagerDelegate {
    weak var delegate: HIDPeripheralControllerDelegate?

    private var manager: CBPeripheralManager?
    private var batteryService: CBMutableService?
    private var hidService: CBMutableService?
    private var roles: [ObjectIdentifier: CharacteristicRole] = [:]
    private var characteristics: [CharacteristicRole: CBMutableCharacteristic] = [:]
    private var subscriptions: [UUID: Set<CharacteristicRole>] = [:]
    private var centrals: [UUID: CBCentral] = [:]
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
    private let batteryMonitor = DeviceBatteryMonitor()

    override init() {
        super.init()
        seedLogicalValues()
    }

    func start() {
        guard manager == nil else { return }
        delegate?.peripheralController(self, didChange: .preparing)
        batteryMonitor.onChange = { [weak self] byte in self?.batteryChanged(byte) }
        batteryMonitor.start()
        manager = CBPeripheralManager(
            delegate: self,
            queue: .main,
            options: [CBPeripheralManagerOptionRestoreIdentifierKey: "app.driftremote.peripheral"]
        )
    }

    func stop() {
        acceptsUserInput = false
        manager?.stopAdvertising()
        manager?.removeAllServices()
        queue.removeAll()
        subscriptions.removeAll()
        centrals.removeAll()
        activeCentralID = nil
        batteryMonitor.stop()
        manager = nil
    }

    @discardableResult
    func sendMotion(x: Int8, y: Int8) -> Bool {
        guard acceptsUserInput,
              let target = currentTarget(for: mode == .report ? .mouse : .bootMouse) else { return false }
        let report = mode == .report ? HIDReport.mouse(x: x, y: y).data : Data([0, UInt8(bitPattern: x), UInt8(bitPattern: y)])
        return enqueueOrSend(report, role: mode == .report ? .mouse : .bootMouse, target: target, neutral: nil)
    }

    @discardableResult
    func sendClick() -> Bool {
        let role: CharacteristicRole = mode == .report ? .mouse : .bootMouse
        let press = mode == .report ? HIDReport.primaryClick.data : HIDReport.bootPrimaryClick.data
        let neutral = mode == .report ? HIDReport.mouseNeutral.data : HIDReport.bootMouseNeutral.data
        guard let target = currentTarget(for: role) else { return false }
        return enqueueOrSend(press, role: role, target: target, neutral: neutral)
    }

    @discardableResult
    func sendBack() -> Bool {
        let role: CharacteristicRole = mode == .report ? .keyboardInput : .bootKeyboardInput
        guard let target = currentTarget(for: role) else { return false }
        return enqueueOrSend(HIDReport.escape.data, role: role, target: target, neutral: HIDReport.keyboardNeutral.data)
    }

    @discardableResult
    func sendHome() -> Bool {
        let role: CharacteristicRole = mode == .report ? .keyboardInput : .bootKeyboardInput
        guard let target = currentTarget(for: role) else { return false }
        return enqueueOrSend(HIDReport.home.data, role: role, target: target, neutral: HIDReport.keyboardNeutral.data)
    }

    @discardableResult
    func sendPlayPause() -> Bool {
        guard mode == .report, let target = currentTarget(for: .consumer) else { return false }
        return enqueueOrSend(HIDReport.playPause.data, role: .consumer, target: target, neutral: HIDReport.consumerNeutral.data)
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            installServices(on: peripheral)
        case .poweredOff:
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .poweredOff)
        case .unauthorized:
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .unauthorized)
        case .unsupported:
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .unsupported)
        case .resetting:
            resetConnectionState()
            delegate?.peripheralController(self, didChange: .resetting)
        case .unknown:
            delegate?.peripheralController(self, didChange: .preparing)
        @unknown default:
            delegate?.peripheralController(self, didChange: .unsupported)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            peripheral.stopAdvertising()
            peripheral.removeAllServices()
            let cbError = error as? CBError
            delegate?.peripheralController(self, didChange: cbError?.code == .uuidNotAllowed ? .hidServiceRejected : .unsupported)
            return
        }
        if service.uuid == uuid(HIDContract.batteryServiceUUID), let hidService {
            peripheral.add(hidService)
        } else if service.uuid == uuid(HIDContract.hidServiceUUID) {
            peripheral.startAdvertising([
                CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
                CBAdvertisementDataServiceUUIDsKey: [uuid(HIDContract.hidServiceUUID)]
            ])
            delegate?.peripheralController(self, didChange: .ready)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard let role = roles[ObjectIdentifier(characteristic)] else { return }
        centrals[central.identifier] = central
        subscriptions[central.identifier, default: []].insert(role)
        sendBaseline(role: role, to: central)
        if role == currentMouseRole {
            nextSequence &+= 1
            mouseSequence[central.identifier] = nextSequence
            activeCentralID = central.identifier
        }
        publishReadiness()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard let role = roles[ObjectIdentifier(characteristic)] else { return }
        subscriptions[central.identifier]?.remove(role)
        queue.removeAll { $0.central.identifier == central.identifier && $0.role == role }
        if role == currentMouseRole, activeCentralID == central.identifier {
            activeCentralID = mouseSequence
                .filter { subscriptions[$0.key, default: []].contains(currentMouseRole) }
                .max(by: { $0.value < $1.value })?.key
        }
        if subscriptions[central.identifier]?.isEmpty == true {
            subscriptions.removeValue(forKey: central.identifier)
            centrals.removeValue(forKey: central.identifier)
            mouseSequence.removeValue(forKey: central.identifier)
        }
        publishReadiness()
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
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
            rebuildReferences(from: restored)
        }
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

    private func installServices(on peripheral: CBPeripheralManager) {
        peripheral.stopAdvertising()
        peripheral.removeAllServices()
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

    private func currentTarget(for role: CharacteristicRole) -> (CBCentral, CBMutableCharacteristic)? {
        guard let id = activeCentralID,
              subscriptions[id, default: []].contains(role),
              let central = centrals[id],
              let characteristic = characteristics[role] else { return nil }
        return (central, characteristic)
    }

    private func enqueueOrSend(
        _ data: Data,
        role: CharacteristicRole,
        target: (CBCentral, CBMutableCharacteristic),
        neutral: Data?
    ) -> Bool {
        if queue.count >= 56 {
            if neutral == nil, let oldestMotion = queue.firstIndex(where: { $0.neutral == nil && ($0.role == .mouse || $0.role == .bootMouse) }) {
                queue.remove(at: oldestMotion)
            } else { return false }
            guard queue.count < 56 else { return false }
        }
        let report = QueuedReport(data: data, characteristic: target.1, central: target.0, role: role, neutral: neutral)
        queue.append(report)
        drain()
        return true
    }

    private func drain() {
        guard !userBarrier, let manager else { return }
        while let report = queue.first {
            guard subscriptions[report.central.identifier, default: []].contains(report.role) else {
                queue.removeFirst(); continue
            }
            guard manager.updateValue(report.data, for: report.characteristic, onSubscribedCentrals: [report.central]) else { return }
            queue.removeFirst()
            logicalValues[report.role] = report.data
            if let neutral = report.neutral {
                userBarrier = true
                Task { @MainActor [weak self, weak central = report.central, weak characteristic = report.characteristic] in
                    try? await Task.sleep(for: .milliseconds(32))
                    guard let self, let central, let characteristic else { return }
                    self.sendRequiredNeutral(neutral, role: report.role, central: central, characteristic: characteristic)
                }
                return
            }
        }
    }

    private func sendRequiredNeutral(_ data: Data, role: CharacteristicRole, central: CBCentral, characteristic: CBMutableCharacteristic) {
        guard subscriptions[central.identifier, default: []].contains(role), let manager else {
            userBarrier = false
            logicalValues[role] = baseline(for: role)
            drain()
            return
        }
        if manager.updateValue(data, for: characteristic, onSubscribedCentrals: [central]) {
            logicalValues[role] = data
            userBarrier = false
            drain()
        } else {
            queue.insert(QueuedReport(data: data, characteristic: characteristic, central: central, role: role, neutral: nil), at: 0)
            userBarrier = false
        }
    }

    private func sendBaseline(role: CharacteristicRole, to central: CBCentral) {
        guard let characteristic = characteristics[role], let manager else { return }
        let value = baseline(for: role)
        if !manager.updateValue(value, for: characteristic, onSubscribedCentrals: [central]) {
            guard queue.count < 56 else { return }
            queue.append(QueuedReport(data: value, characteristic: characteristic, central: central, role: role, neutral: nil))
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
            acceptsUserInput = byte == 1
            delegate?.peripheralController(self, didChange: byte == 0 ? .targetSuspended : .targetResumed)
        case .protocolMode:
            let newMode: HIDProtocolMode = byte == 0 ? .boot : .report
            guard newMode != mode else { return }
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

    private func batteryChanged(_ byte: UInt8) {
        guard let manager, let characteristic = characteristics[.battery] else { return }
        for (id, subscribed) in subscriptions where subscribed.contains(.battery) {
            guard let central = centrals[id] else { continue }
            if !manager.updateValue(Data([byte]), for: characteristic, onSubscribedCentrals: [central]), queue.count < 56 {
                queue.append(QueuedReport(data: Data([byte]), characteristic: characteristic, central: central, role: .battery, neutral: nil))
            }
        }
    }

    private func resetConnectionState() {
        activeCentralID = nil
        subscriptions.removeAll()
        centrals.removeAll()
        queue.removeAll()
        userBarrier = false
        seedLogicalValues()
    }

    private func rebuildReferences(from services: [CBMutableService]) {
        roles.removeAll()
        characteristics.removeAll()
        for service in services {
            if service.uuid == uuid(HIDContract.batteryServiceUUID) { batteryService = service }
            if service.uuid == uuid(HIDContract.hidServiceUUID) { hidService = service }
            for characteristic in service.characteristics ?? [] {
                guard let mutable = characteristic as? CBMutableCharacteristic else { continue }
                let role = inferRole(for: mutable)
                roles[ObjectIdentifier(mutable)] = role
                characteristics[role] = mutable
            }
        }
        publishReadiness()
    }

    private func inferRole(for characteristic: CBMutableCharacteristic) -> CharacteristicRole {
        switch characteristic.uuid {
        case uuid(HIDContract.batteryLevelUUID): .battery
        case uuid(HIDContract.hidInformationUUID): .hidInformation
        case uuid(HIDContract.reportMapUUID): .reportMap
        case uuid(HIDContract.hidControlPointUUID): .controlPoint
        case uuid(HIDContract.protocolModeUUID): .protocolMode
        case uuid(HIDContract.bootMouseInputUUID): .bootMouse
        case uuid(HIDContract.bootKeyboardInputUUID): .bootKeyboardInput
        case uuid(HIDContract.bootKeyboardOutputUUID): .bootKeyboardOutput
        default: .mouse
        }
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
