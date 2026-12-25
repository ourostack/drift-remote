@preconcurrency import CoreBluetooth
import Foundation
import UIKit

@MainActor
protocol HIDPeripheralEventSource: AnyObject {}

@MainActor
protocol HIDPeripheralControllerDelegate: AnyObject {
    func peripheralController(_ controller: any HIDPeripheralEventSource, didPublish snapshot: HIDConnectionSnapshotV1)
    /// Everything sent so far has gone out and every key is up, so the next typed key may go.
    func peripheralControllerDidBecomeIdle(_ controller: any HIDPeripheralEventSource)
}

@MainActor
protocol HIDPeripheralControlling: HIDPeripheralEventSource {
    var delegate: HIDPeripheralControllerDelegate? { get set }
    var latestSnapshot: HIDConnectionSnapshotV1 { get }
    var diagnosticJournal: [HIDDiagnosticEntry] { get }
    /// The device whose input this is, by CoreBluetooth's own identifier for this app.
    var activeCentral: UUID? { get }
    func start()
    func stop()
    func sendMotion(x: Int8, y: Int8) -> Bool
    func sendScroll(detents: Int8) -> Bool
    func sendClick() -> Bool
    /// Presses a key and lets it go. False when nothing would be sent.
    func send(_ press: HIDPress) -> Bool
    /// Nothing is waiting to go and no key is down.
    var isIdle: Bool { get }
    func beginDrag() -> Bool
    func sendDragMotion(x: Int8, y: Int8) -> Bool
    func endDrag() -> Bool
    func setApplicationActive(_ active: Bool)
    func republishReadiness()
}

extension HIDPeripheralControlling {
    var diagnosticJournal: [HIDDiagnosticEntry] { [] }
    var activeCentral: UUID? { nil }
}

@MainActor
protocol PeripheralManaging: AnyObject {
    var state: CBManagerState { get }
    var callbackSource: CBPeripheralManager? { get }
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

extension PeripheralManaging {
    var callbackSource: CBPeripheralManager? { nil }
}

extension CBPeripheralManager: PeripheralManaging {
    var callbackSource: CBPeripheralManager? { self }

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

    var publicRole: HIDReportRole? {
        switch self {
        case .mouse: .reportMouse
        case .bootMouse: .bootMouse
        case .keyboardInput: .reportKeyboard
        case .bootKeyboardInput: .bootKeyboard
        case .consumer: .consumer
        case .battery: .battery
        default: nil
        }
    }
}

private enum ServiceRole {
    case battery
    case hid
}

private struct ExpectedServiceAdd {
    let generation: UInt64
    let role: ServiceRole
    let identity: ObjectIdentifier
}

private struct SubscriptionRecord {
    let generation: UInt64
    let connectionSource: ObjectIdentifier?
}

private struct WorkStamp: Equatable {
    let databaseGeneration: UInt64
    let connectionEpoch: UInt64
    let subscriptionGeneration: UInt64
}

private struct ReportTarget {
    let centralID: UUID
    let central: CBCentral?
    let characteristic: CBMutableCharacteristic
    let role: CharacteristicRole
    let stamp: WorkStamp
}

private struct QueuedReport {
    enum Semantic: Equatable {
        case motion
        case scroll
        case action
        case requiredNeutral
        case baseline
        case dragPress
        case dragMotion
        case dragRelease
        case takeoverRelease
        case battery

        var isCoalescibleMotion: Bool { self == .motion || self == .dragMotion }
        var isReservedRelease: Bool { self == .dragRelease || self == .takeoverRelease }
        var isSafetyBarrier: Bool { self == .requiredNeutral || isReservedRelease }

        var diagnostic: HIDDiagnosticSemantic {
            switch self {
            case .motion: .motion
            case .scroll: .motion
            case .action: .action
            case .requiredNeutral: .requiredNeutral
            case .baseline: .baseline
            case .dragPress: .dragPress
            case .dragMotion: .dragMotion
            case .dragRelease: .dragRelease
            case .takeoverRelease: .takeoverRelease
            case .battery: .battery
            }
        }
    }

    let id: UInt64
    let data: Data
    let target: ReportTarget
    let neutral: Data?
    let semantic: Semantic
}

private struct DragOrigin {
    let target: ReportTarget
    let mode: HIDProtocolMode
    var releasePending = false
}

private struct PendingTakeover {
    let centralID: UUID
}

private struct PendingActionNeutral {
    let data: Data
    let target: ReportTarget
}

struct HIDQueueCapacity: Equatable {
    let ordinary: Int
    let ordinaryWhileHolding: Int
    let maximum: Int

    static let production = HIDQueueCapacity(
        ordinary: 56,
        ordinaryWhileHolding: 55,
        maximum: 57
    )
}

private struct HIDReadinessPayload: Equatable {
    let connectionEpoch: UInt64
    let databaseGeneration: UInt64
    let managerState: HIDManagerState
    let databasePhase: HIDDatabasePhase
    let databaseOrigin: HIDDatabaseOrigin
    let protocolMode: HIDProtocolMode
    let targetControl: HIDTargetControl
    let isAdvertising: Bool
    let anonymousCentralCount: UInt16
    let hasActiveCentral: Bool
    let activeSubscribedRoles: [HIDReportRole]
    let baselinePendingRoles: [HIDReportRole]
    let capabilities: [RemoteCapability]
    let acceptsUserInput: Bool
}

@MainActor
final class HIDPeripheralController: NSObject, HIDPeripheralControlling, @preconcurrency CBPeripheralManagerDelegate {
    weak var delegate: HIDPeripheralControllerDelegate?

    private(set) var latestSnapshot = HIDConnectionSnapshotV1(
        sequence: 0,
        connectionEpoch: 0,
        databaseGeneration: 0,
        managerState: .unknown,
        databasePhase: .absent,
        databaseOrigin: .none,
        protocolMode: .report,
        targetControl: .active,
        isAdvertising: false,
        anonymousCentralCount: 0,
        hasActiveCentral: false,
        activeSubscribedRoles: [],
        baselinePendingRoles: [],
        capabilities: [],
        acceptsUserInput: false
    )
    private(set) var diagnosticJournal: [HIDDiagnosticEntry] = []

    private var manager: (any PeripheralManaging)?
    private let managerFactory: @MainActor (CBPeripheralManagerDelegate) -> any PeripheralManaging
    private let monotonicNow: @MainActor () -> TimeInterval
    private let queueCapacity: HIDQueueCapacity
    private let actionNeutralScheduler: @MainActor (@escaping @MainActor () -> Void) -> Void
    private let batteryMonitor = DeviceBatteryMonitor()

    private var started = false
    private var applicationActive = true
    private var targetRequestedActive = true
    private var managerState: HIDManagerState = .unknown
    private var databasePhase: HIDDatabasePhase = .absent
    private var databaseOrigin: HIDDatabaseOrigin = .none
    private var isAdvertising = false
    private var advertisingRequestGeneration: UInt64?
    private var databaseGeneration: UInt64 = 0
    private var connectionEpoch: UInt64 = 0
    private var snapshotSequence: UInt64 = 0
    private var lastReadinessPayload: HIDReadinessPayload?
    private var lastPublishedInputAcceptance = false

    private var batteryService: CBMutableService?
    private var hidService: CBMutableService?
    private var expectedServiceAdd: ExpectedServiceAdd?
    private var roles: [ObjectIdentifier: CharacteristicRole] = [:]
    private var characteristics: [CharacteristicRole: CBMutableCharacteristic] = [:]

    private var subscriptions: [UUID: [CharacteristicRole: SubscriptionRecord]] = [:]
    private var centrals: [UUID: CBCentral?] = [:]
    private var mouseSequence: [UUID: UInt64] = [:]
    private var subscriptionCounter: UInt64 = 0
    private var nextMouseSequence: UInt64 = 0
    private var activeCentralID: UUID?
    var activeCentral: UUID? { activeCentralID }
    private var pendingTakeover: PendingTakeover?
    private var baselinePendingRoles: Set<CharacteristicRole> = []

    private var mode: HIDProtocolMode = .report
    private var queue: [QueuedReport] = []
    private var nextWorkID: UInt64 = 0
    private var actionBarrier: WorkStamp?
    private var pendingActionNeutral: PendingActionNeutral?
    /// Releases iOS refused while Drift was being left. The other device still thinks the key is down, so these go
    /// out as soon as iOS takes them, in the background too.
    private var refusedReleases: [PendingActionNeutral] = []
    private var pendingRoleEpochRefresh = false
    private var isDraining = false
    private var drainRequested = false
    private var destructiveTransitionInProgress = false
    private var deferredMutations: [@MainActor () -> Void] = []
    private var isReplayingDeferredMutations = false
    private var logicalValues: [CharacteristicRole: Data] = [:]
    private var dragOrigin: DragOrigin?
    private var keyboardLED: UInt8 = 0
    private var bootKeyboardLED: UInt8 = 0

    private var journalStartedAt: TimeInterval = 0
    private var journalSequence: UInt64 = 0

    init(
        managerFactory: @escaping @MainActor (CBPeripheralManagerDelegate) -> any PeripheralManaging = { delegate in
            // No restore identifier. With one, iOS saves these services and starts Drift again later to hand them back,
            // and CoreBluetooth can raise while rebuilding them, before Drift is asked, where nothing here can catch it.
            CBPeripheralManager(delegate: delegate, queue: .main)
        },
        monotonicNow: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        queueCapacity: HIDQueueCapacity = .production,
        actionNeutralScheduler: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { action in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(32))
                action()
            }
        }
    ) {
        self.managerFactory = managerFactory
        self.monotonicNow = monotonicNow
        self.queueCapacity = queueCapacity
        self.actionNeutralScheduler = actionNeutralScheduler
        super.init()
        seedLogicalValues()
    }

    func start() {
        if deferMutationIfTransitioning({ [weak self] in self?.start() }) { return }
        guard !started else { return }
        started = true
        applicationActive = false
        targetRequestedActive = true
        diagnosticJournal.removeAll()
        journalSequence = 0
        journalStartedAt = monotonicNow()
        appendJournal(.controllerStarted)
        batteryMonitor.onChange = { [weak self] byte in self?.batteryChanged(byte) }
        batteryMonitor.start()
        manager = managerFactory(self)
        publishSnapshot()
    }

    func stop() {
        if deferMutationIfTransitioning({ [weak self] in self?.stop() }) { return }
        guard started, let canNotify = beginDestructiveTransition() else { return }
        started = false
        refusedReleases.removeAll()
        neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
        manager?.stopAdvertising()
        manager?.removeAllServices()
        isAdvertising = false
        advertisingRequestGeneration = nil
        advanceDatabaseAndEpoch()
        databasePhase = .absent
        databaseOrigin = .none
        expectedServiceAdd = nil
        purgeConnectionState(clearSubscriptions: true)
        roles.removeAll()
        characteristics.removeAll()
        batteryService = nil
        hidService = nil
        batteryMonitor.stop()
        manager = nil
        managerState = .unknown
        publishSnapshot()
        appendJournal(.controllerStopped)
        endDestructiveTransition()
    }

    func reset() {
        if deferMutationIfTransitioning({ [weak self] in self?.reset() }) { return }
        guard started, let canNotify = beginDestructiveTransition() else { return }
        databasePhase = .absent
        neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
        manager?.stopAdvertising()
        manager?.removeAllServices()
        isAdvertising = false
        advertisingRequestGeneration = nil
        advanceDatabaseAndEpoch()
        databaseOrigin = .none
        expectedServiceAdd = nil
        purgeConnectionState(clearSubscriptions: true)
        roles.removeAll()
        characteristics.removeAll()
        batteryService = nil
        hidService = nil
        publishSnapshot()
        if managerState == .poweredOn, let manager {
            endDestructiveTransition(replayDeferred: false)
            beginInstall(on: manager, resetPeripheralDatabase: false, advanceGeneration: false)
        } else {
            endDestructiveTransition()
        }
    }

    func republishReadiness() {
        if deferMutationIfTransitioning({ [weak self] in self?.republishReadiness() }) { return }
        guard started else { return }
        publishSnapshot()
    }

    func setApplicationActive(_ active: Bool) {
        if deferMutationIfTransitioning({ [weak self] in self?.setApplicationActive(active) }) { return }
        guard started else { return }
        guard applicationActive != active else { return }
        if active {
            applicationActive = true
            appendJournal(.resumed, isActive: true)
            startConnectionEpoch(selecting: activeCentralID, preserveSubscriptions: true)
            if databasePhase == .ready, !isAdvertising { requestAdvertising() }
        } else {
            guard let canNotify = beginDestructiveTransition() else { return }
            applicationActive = false
            neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
            appendJournal(.suspended, isActive: false)
            startConnectionEpoch(selecting: activeCentralID, preserveSubscriptions: true)
            endDestructiveTransition()
        }
    }

    @discardableResult
    func sendMotion(x: Int8, y: Int8) -> Bool {
        guard !destructiveTransitionInProgress else { return false }
        let role = currentMouseRole
        guard readinessPayload().acceptsUserInput, let target = currentTarget(for: role) else { return false }
        let data = mode == .report
            ? HIDReport.mouse(x: x, y: y).data
            : HIDReport.bootMouseReport(buttons: 0, x: x, y: y).data
        return enqueueOrSend(data, target: target, neutral: nil, semantic: .motion)
    }

    @discardableResult
    func sendScroll(detents: Int8) -> Bool {
        guard !destructiveTransitionInProgress,
              mode == .report,
              detents != 0,
              dragOrigin == nil,
              readinessPayload().acceptsUserInput,
              let target = currentTarget(for: .mouse) else { return false }
        let bounded = Int8(min(8, max(-8, Int(detents))))
        let data = HIDReport.mouseReport(buttons: 0, x: 0, y: 0, wheel: bounded).data
        return enqueueOrSend(data, target: target, neutral: nil, semantic: .scroll)
    }

    @discardableResult
    func sendClick() -> Bool {
        guard !destructiveTransitionInProgress else { return false }
        let role = currentMouseRole
        guard readinessPayload().acceptsUserInput, let target = currentTarget(for: role) else { return false }
        let press = mode == .report ? HIDReport.primaryClick.data : HIDReport.bootPrimaryClick.data
        return enqueueOrSend(press, target: target, neutral: baseline(for: role), semantic: .action)
    }

    @discardableResult
    func send(_ press: HIDPress) -> Bool {
        guard !destructiveTransitionInProgress else { return false }
        let role: CharacteristicRole
        switch press {
        case .keyboard: role = currentKeyboardRole
        case .consumer:
            guard mode == .report else { return false }
            role = .consumer
        }
        guard readinessPayload().acceptsUserInput, let target = currentTarget(for: role) else { return false }
        return enqueueOrSend(press.data, target: target, neutral: press.neutral, semantic: .action)
    }

    var isIdle: Bool { queue.isEmpty && actionBarrier == nil && pendingActionNeutral == nil }

    @discardableResult
    func beginDrag() -> Bool {
        guard !destructiveTransitionInProgress else { return false }
        guard readinessPayload().acceptsUserInput, dragOrigin == nil else { return false }
        let role = currentMouseRole
        guard let target = currentTarget(for: role) else { return false }
        let origin = DragOrigin(target: target, mode: mode)
        dragOrigin = origin
        let press = mode == .report ? HIDReport.primaryClick.data : HIDReport.bootPrimaryClick.data
        guard enqueueOrSend(press, target: target, neutral: nil, semantic: .dragPress, reservingRelease: true) else {
            dragOrigin = nil
            return false
        }
        return true
    }

    @discardableResult
    func sendDragMotion(x: Int8, y: Int8) -> Bool {
        guard !destructiveTransitionInProgress else { return false }
        guard readinessPayload().acceptsUserInput, let origin = dragOrigin, !origin.releasePending,
              stampIsCurrent(origin.target.stamp, centralID: origin.target.centralID, role: origin.target.role) else { return false }
        let data = origin.mode == .report
            ? HIDReport.mouseReport(buttons: 1, x: x, y: y).data
            : HIDReport.bootMouseReport(buttons: 1, x: x, y: y).data
        return enqueueOrSend(data, target: origin.target, neutral: nil, semantic: .dragMotion)
    }

    @discardableResult
    func endDrag() -> Bool {
        guard !destructiveTransitionInProgress else { return false }
        guard var origin = dragOrigin, !origin.releasePending else { return false }
        origin.releasePending = true
        dragOrigin = origin
        let admitted = enqueueOrSend(
            baseline(for: origin.target.role),
            target: origin.target,
            neutral: nil,
            semantic: .dragRelease
        )
        if !admitted,
           var current = dragOrigin,
           current.releasePending,
           current.target.centralID == origin.target.centralID,
           current.target.role == origin.target.role,
           current.target.stamp == origin.target.stamp {
            current.releasePending = false
            dragOrigin = current
        }
        return admitted
    }

    var pendingReportCount: Int { queue.count }
    var hasPendingDragRelease: Bool {
        queue.contains { $0.semantic == .dragRelease || $0.semantic == .takeoverRelease }
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        managerStateDidChange(peripheral.state)
    }

    func managerStateDidChange(_ state: CBManagerState) {
        if deferMutationIfTransitioning({ [weak self] in self?.managerStateDidChange(state) }) { return }
        guard started, let manager else { return }
        let next = HIDManagerState(state)
        guard next != managerState else { return }
        guard let canNotify = beginDestructiveTransition() else { return }
        managerState = next
        if next != .poweredOn {
            neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
        }
        increment(&connectionEpoch)
        appendJournal(.managerChanged, managerState: next)

        guard next == .poweredOn else {
            if databasePhase != .absent || !characteristics.isEmpty {
                increment(&databaseGeneration)
                increment(&connectionEpoch)
            }
            databasePhase = .absent
            databaseOrigin = .none
            expectedServiceAdd = nil
            isAdvertising = false
            advertisingRequestGeneration = nil
            purgeConnectionState(clearSubscriptions: true)
            roles.removeAll()
            characteristics.removeAll()
            batteryService = nil
            hidService = nil
            publishSnapshot()
            endDestructiveTransition()
            return
        }

        publishSnapshot()
        if databasePhase == .ready, databaseOrigin == .restored {
            if !isAdvertising { requestAdvertising() }
            startConnectionEpoch(selecting: activeCentralID, preserveSubscriptions: true)
            endDestructiveTransition()
            beginBaselinesForCurrentEpoch()
        } else {
            endDestructiveTransition(replayDeferred: false)
            beginInstall(on: manager)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        serviceDidAdd(service, error: error)
    }

    func serviceDidAdd(_ service: CBService, error: Error?) {
        if deferMutationIfTransitioning({ [weak self] in self?.serviceDidAdd(service, error: error) }) { return }
        guard started else { return }
        guard databasePhase == .installing,
              let expectedServiceAdd,
              expectedServiceAdd.generation == databaseGeneration,
              expectedServiceAdd.identity == ObjectIdentifier(service) else {
            appendJournal(.staleWorkDropped, semantic: .serviceCallback)
            return
        }

        if let error {
            rejectDatabase(error: error)
            return
        }

        switch expectedServiceAdd.role {
        case .battery:
            guard let manager, let hidService else { return }
            self.expectedServiceAdd = ExpectedServiceAdd(
                generation: databaseGeneration,
                role: .hid,
                identity: ObjectIdentifier(hidService)
            )
            manager.add(hidService)
        case .hid:
            self.expectedServiceAdd = nil
            databasePhase = .ready
            databaseOrigin = .installed
            appendJournal(.databaseReady)
            publishSnapshot()
            requestAdvertising()
            beginBaselinesForCurrentEpoch()
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        advertisingDidStart(error: error)
    }

    func advertisingDidStart(error: Error?) {
        if deferMutationIfTransitioning({ [weak self] in self?.advertisingDidStart(error: error) }) { return }
        guard started else { return }
        guard advertisingRequestGeneration == databaseGeneration,
              databasePhase == .ready else {
            appendJournal(.staleWorkDropped, semantic: .serviceCallback)
            return
        }
        advertisingRequestGeneration = nil
        isAdvertising = error == nil
        publishSnapshot()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        subscribe(
            centralID: central.identifier,
            central: central,
            connectionSource: central,
            characteristic: characteristic
        )
    }

    func subscribe(
        centralID: UUID,
        central: CBCentral? = nil,
        connectionSource: AnyObject? = nil,
        characteristic: CBCharacteristic
    ) {
        if deferMutationIfTransitioning({ [weak self] in
            self?.subscribe(
                centralID: centralID,
                central: central,
                connectionSource: connectionSource,
                characteristic: characteristic
            )
        }) { return }
        guard started,
              databasePhase == .ready,
              let role = roles[ObjectIdentifier(characteristic)] else { return }
        let sourceIdentity = connectionSource.map(ObjectIdentifier.init)
            ?? central.map(ObjectIdentifier.init)
        let replacedActiveConnection = replaceConnectionIfNeeded(
            centralID: centralID,
            central: central,
            sourceIdentity: sourceIdentity
        )
        guard subscriptions[centralID]?[role] == nil else { return }
        increment(&subscriptionCounter)
        subscriptions[centralID, default: [:]][role] = SubscriptionRecord(
            generation: subscriptionCounter,
            connectionSource: sourceIdentity
        )
        centrals[centralID] = .some(central)
        appendJournal(.subscriptionAdded, role: role.publicRole, isActive: centralID == activeCentralID)

        if replacedActiveConnection, role != currentMouseRole {
            let next = mostRecentCentralSubscribed(to: currentMouseRole)
            activeCentralID = next
            appendJournal(.activeCentralChanged, isActive: next != nil)
            startConnectionEpoch(selecting: next, preserveSubscriptions: true)
        }

        if role == .battery {
            publishSnapshot()
            sendBatteryIfPossible(to: centralID)
            return
        }

        if role == .mouse || role == .bootMouse {
            increment(&nextMouseSequence)
            mouseSequence[centralID] = nextMouseSequence
            guard role == currentMouseRole else {
                publishSnapshot()
                return
            }
            if activeCentralID == nil {
                activeCentralID = centralID
                appendJournal(.activeCentralChanged, isActive: true)
                startConnectionEpoch(selecting: centralID, preserveSubscriptions: true)
            } else {
                beginTakeover(by: centralID)
            }
            return
        }

        if centralID == activeCentralID, roleIsCurrentInput(role), pendingTakeover == nil {
            if pendingActionNeutral != nil {
                pendingRoleEpochRefresh = true
                baselinePendingRoles.insert(role)
                publishSnapshot()
            } else {
                startConnectionEpoch(selecting: centralID, preserveSubscriptions: true)
            }
        } else {
            publishSnapshot()
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        unsubscribe(
            centralID: central.identifier,
            connectionSource: central,
            characteristic: characteristic
        )
    }

    func unsubscribe(
        centralID: UUID,
        connectionSource: AnyObject? = nil,
        characteristic: CBCharacteristic
    ) {
        if deferMutationIfTransitioning({ [weak self] in
            self?.unsubscribe(
                centralID: centralID,
                connectionSource: connectionSource,
                characteristic: characteristic
            )
        }) { return }
        guard started,
              databasePhase == .ready,
              let role = roles[ObjectIdentifier(characteristic)],
              let subscription = subscriptions[centralID]?[role] else { return }
        if let connectionSource,
           let owningSource = subscription.connectionSource,
           ObjectIdentifier(connectionSource) != owningSource {
            appendJournal(.staleWorkDropped, role: role.publicRole, semantic: .serviceCallback)
            return
        }
        subscriptions[centralID]?.removeValue(forKey: role)
        increment(&subscriptionCounter)
        appendJournal(.subscriptionRemoved, role: role.publicRole, isActive: centralID == activeCentralID)
        let removedPendingAction = discardActionNeutralIfTargetWasRemoved(centralID: centralID, role: role)

        if subscriptions[centralID]?.isEmpty == true {
            subscriptions.removeValue(forKey: centralID)
            centrals.removeValue(forKey: centralID)
            mouseSequence.removeValue(forKey: centralID)
        }

        if removedPendingAction, pendingTakeover != nil {
            resumeDeferredTransitionAfterActionNeutral()
            return
        }

        if pendingTakeover?.centralID == centralID {
            queue.removeAll { $0.target.centralID == centralID }
            publishSnapshot()
            return
        }

        if pendingTakeover == nil,
           pendingActionNeutral != nil,
           centralID == activeCentralID,
           roleIsCurrentInput(role) {
            pendingRoleEpochRefresh = true
            baselinePendingRoles.remove(role)
            publishSnapshot()
            return
        }

        if pendingTakeover != nil, centralID == activeCentralID, role == currentMouseRole {
            neutralizeDragLocally()
            if pendingActionNeutral == nil {
                finalizeTakeover()
            } else {
                publishSnapshot()
            }
            return
        }

        if centralID == activeCentralID, role == currentMouseRole {
            neutralizeDragLocally()
            let next = mostRecentCentralSubscribed(to: currentMouseRole)
            activeCentralID = next
            appendJournal(.activeCentralChanged, isActive: next != nil)
            startConnectionEpoch(selecting: next, preserveSubscriptions: true)
        } else if centralID == activeCentralID, roleIsCurrentInput(role), pendingTakeover == nil {
            startConnectionEpoch(selecting: centralID, preserveSubscriptions: true)
        } else {
            publishSnapshot()
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        managerReady()
    }

    func managerReady() {
        if deferMutationIfTransitioning({ [weak self] in self?.managerReady() }) { return }
        guard started else { return }
        retryRefusedReleases()
        drain()
    }

    private func retryRefusedReleases() {
        guard let manager else { return }
        while let release = refusedReleases.first {
            let subscription = subscriptions[release.target.centralID]?[release.target.role]
            if release.target.stamp.databaseGeneration == databaseGeneration,
               subscription?.generation == release.target.stamp.subscriptionGeneration,
               !manager.notify(
                   release.data,
                   characteristic: release.target.characteristic,
                   centralID: release.target.centralID,
                   central: release.target.central
               ) { return }
            refusedReleases.removeFirst()
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard callbackSourceIsCurrent(peripheral) else { return }
        guard databasePhase == .ready,
              let role = roles[ObjectIdentifier(request.characteristic)] else {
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
        guard callbackSourceIsCurrent(peripheral) else { return }
        guard let first = requests.first else { return }
        guard databasePhase == .ready else {
            peripheral.respond(to: first, withResult: .requestNotSupported)
            return
        }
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
        guard callbackSourceIsCurrent(peripheral) else { return }
        if let restored = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] {
            restore(
                services: restored,
                advertisementData: dict[CBPeripheralManagerRestoredStateAdvertisementDataKey] as? [String: Any]
            )
        }
    }

    func restore(services: [CBMutableService], advertisementData: [String: Any]? = nil) {
        if deferMutationIfTransitioning({ [weak self] in
            self?.restore(services: services, advertisementData: advertisementData)
        }) { return }
        guard started else { return }
        let restoredAdvertising = restoredAdvertisementIsOurs(advertisementData)
        if restoredGraphIsCurrent(services) {
            guard isAdvertising != restoredAdvertising else { return }
            isAdvertising = restoredAdvertising
            if restoredAdvertising { advertisingRequestGeneration = nil }
            publishSnapshot()
            if managerState == .poweredOn, !isAdvertising { requestAdvertising() }
            return
        }
        guard let canNotify = beginDestructiveTransition() else { return }
        neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
        increment(&databaseGeneration)
        increment(&connectionEpoch)
        expectedServiceAdd = nil
        advertisingRequestGeneration = nil
        isAdvertising = restoredAdvertising
        purgeConnectionState(clearSubscriptions: true)

        guard rebuildReferences(from: services) else {
            databasePhase = .absent
            databaseOrigin = .none
            clearDatabaseReferences()
            appendJournal(.restorationDiscarded)
            publishSnapshot()
            if managerState == .poweredOn, let manager {
                endDestructiveTransition(replayDeferred: false)
                beginInstall(on: manager)
            } else {
                endDestructiveTransition()
            }
            return
        }

        databasePhase = .ready
        databaseOrigin = .restored
        appendJournal(.restorationAdopted)
        publishSnapshot()
        #if !targetEnvironment(simulator)
        for characteristic in characteristics.values {
            for central in characteristic.subscribedCentrals ?? [] {
                subscribe(centralID: central.identifier, central: central, characteristic: characteristic)
            }
        }
        #endif
        if managerState == .poweredOn, !isAdvertising { requestAdvertising() }
        endDestructiveTransition()
        beginBaselinesForCurrentEpoch()
    }

    func writeControlPoint(_ byte: UInt8) {
        guard started else { return }
        guard byte <= 1 else { return }
        applyWrite(byte, to: .controlPoint)
    }

    func writeProtocolMode(_ byte: UInt8) {
        guard started else { return }
        guard byte <= 1 else { return }
        applyWrite(byte, to: .protocolMode)
    }

    func batteryChanged(_ byte: UInt8) {
        if deferMutationIfTransitioning({ [weak self] in self?.batteryChanged(byte) }) { return }
        guard started else { return }
        logicalValues[.battery] = Data([byte])
        guard notificationsAllowed else { return }
        for centralID in subscriptions.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            sendBatteryIfPossible(to: centralID)
        }
    }

    private var currentMouseRole: CharacteristicRole { mode == .report ? .mouse : .bootMouse }
    private var currentKeyboardRole: CharacteristicRole { mode == .report ? .keyboardInput : .bootKeyboardInput }
    private var notificationsAllowed: Bool {
        started && !destructiveTransitionInProgress && applicationActive && targetRequestedActive && managerState == .poweredOn && databasePhase == .ready
    }

    private func uuid(_ value: String) -> CBUUID { CBUUID(string: value) }

    func callbackSourceIsCurrent(_ peripheral: CBPeripheralManager) -> Bool {
        guard started, let manager else { return false }
        guard let source = manager.callbackSource else { return true }
        return source === peripheral
    }

    private func beginDestructiveTransition() -> Bool? {
        guard !destructiveTransitionInProgress else { return nil }
        let canNotify = notificationsAllowed
        destructiveTransitionInProgress = true
        return canNotify
    }

    private func endDestructiveTransition(replayDeferred: Bool = true) {
        precondition(destructiveTransitionInProgress)
        destructiveTransitionInProgress = false
        if replayDeferred { replayDeferredMutations() }
    }

    private func deferMutationIfTransitioning(_ mutation: @escaping @MainActor () -> Void) -> Bool {
        guard destructiveTransitionInProgress else { return false }
        deferredMutations.append(mutation)
        return true
    }

    private func replayDeferredMutations() {
        guard !destructiveTransitionInProgress,
              !isReplayingDeferredMutations,
              !deferredMutations.isEmpty else { return }
        isReplayingDeferredMutations = true
        defer {
            isReplayingDeferredMutations = false
            if !destructiveTransitionInProgress, !deferredMutations.isEmpty {
                replayDeferredMutations()
            }
        }
        while !destructiveTransitionInProgress, !deferredMutations.isEmpty {
            let mutation = deferredMutations.removeFirst()
            mutation()
        }
    }

    private func requestAdvertising() {
        guard databasePhase == .ready,
              advertisingRequestGeneration == nil,
              let manager else { return }
        advertisingRequestGeneration = databaseGeneration
        manager.startAdvertising([
            CBAdvertisementDataLocalNameKey: HIDContract.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [uuid(HIDContract.hidServiceUUID)]
        ])
    }

    private func restoredAdvertisementIsOurs(_ advertisementData: [String: Any]?) -> Bool {
        guard let advertisementData,
              advertisementData[CBAdvertisementDataLocalNameKey] as? String == HIDContract.advertisedName,
              let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] else {
            return false
        }
        return serviceUUIDs.contains(uuid(HIDContract.hidServiceUUID))
    }

    private func restoredGraphIsCurrent(_ services: [CBMutableService]) -> Bool {
        guard databasePhase == .ready,
              databaseOrigin == .restored,
              services.count == 2,
              let batteryService,
              let hidService,
              services.contains(where: { $0 === batteryService }),
              services.contains(where: { $0 === hidService }),
              batteryService.isPrimary,
              hidService.isPrimary,
              (batteryService.includedServices ?? []).isEmpty,
              let includedServices = hidService.includedServices,
              includedServices.count == 1,
              includedServices[0] === batteryService,
              let batteryCharacteristics = batteryService.characteristics as? [CBMutableCharacteristic],
              batteryCharacteristics.count == 1,
              let currentBattery = characteristics[.battery],
              batteryCharacteristics[0] === currentBattery,
              let hidCharacteristics = hidService.characteristics as? [CBMutableCharacteristic],
              hidCharacteristics.count == 11,
              characteristics.count == 12,
              roles.count == 12 else { return false }
        let currentHIDIdentities = Set(characteristics.compactMap { role, characteristic in
            role == .battery ? nil : ObjectIdentifier(characteristic)
        })
        guard Set(hidCharacteristics.map(ObjectIdentifier.init)) == currentHIDIdentities else { return false }
        return characteristics.allSatisfy { role, characteristic in
            roles[ObjectIdentifier(characteristic)] == role &&
                restoredCharacteristicMatchesContract(characteristic, role: role)
        }
    }

    private func beginInstall(
        on peripheral: any PeripheralManaging,
        resetPeripheralDatabase: Bool = true,
        advanceGeneration: Bool = true
    ) {
        guard started, let canNotify = beginDestructiveTransition() else { return }
        databasePhase = .installing
        neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
        if resetPeripheralDatabase {
            peripheral.stopAdvertising()
            peripheral.removeAllServices()
        }
        isAdvertising = false
        advertisingRequestGeneration = nil
        if advanceGeneration { advanceDatabaseAndEpoch() }
        databaseOrigin = .none
        expectedServiceAdd = nil
        purgeConnectionState(clearSubscriptions: true)
        roles.removeAll()
        characteristics.removeAll()
        appendJournal(.databaseInstallStarted)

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
        expectedServiceAdd = ExpectedServiceAdd(
            generation: databaseGeneration,
            role: .battery,
            identity: ObjectIdentifier(batteryService)
        )
        publishSnapshot()
        peripheral.add(batteryService)
        endDestructiveTransition()
    }

    private func rejectDatabase(error: Error) {
        guard started, let canNotify = beginDestructiveTransition() else { return }
        databasePhase = .rejected
        neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
        manager?.stopAdvertising()
        manager?.removeAllServices()
        isAdvertising = false
        advertisingRequestGeneration = nil
        advanceDatabaseAndEpoch()
        databaseOrigin = .none
        expectedServiceAdd = nil
        purgeConnectionState(clearSubscriptions: true)
        clearDatabaseReferences()
        appendJournal(.databaseRejected)
        publishSnapshot()
        endDestructiveTransition()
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

    private func roleIsCurrentInput(_ role: CharacteristicRole) -> Bool {
        role == currentMouseRole || role == currentKeyboardRole || (mode == .report && role == .consumer)
    }

    private func currentInputRoles(for centralID: UUID) -> [CharacteristicRole] {
        var result: [CharacteristicRole] = []
        let subscribed = subscriptions[centralID] ?? [:]
        if subscribed[currentMouseRole] != nil { result.append(currentMouseRole) }
        if subscribed[currentKeyboardRole] != nil { result.append(currentKeyboardRole) }
        if mode == .report, subscribed[.consumer] != nil { result.append(.consumer) }
        return result
    }

    private func startConnectionEpoch(selecting centralID: UUID?, preserveSubscriptions: Bool) {
        increment(&connectionEpoch)
        if !preserveSubscriptions { purgeConnectionState(clearSubscriptions: true) }
        else { purgeEpochWork() }
        activeCentralID = centralID
        baselinePendingRoles = centralID.map { Set(currentInputRoles(for: $0)) } ?? []
        publishSnapshot()
        beginBaselinesForCurrentEpoch()
    }

    private func beginBaselinesForCurrentEpoch() {
        guard notificationsAllowed, let activeCentralID, !baselinePendingRoles.isEmpty else { return }
        queue.removeAll { $0.semantic == .baseline }
        // These send every key up, so a release still waiting has nothing left to do.
        refusedReleases.removeAll()
        for role in currentInputRoles(for: activeCentralID) where baselinePendingRoles.contains(role) {
            guard let target = currentTarget(for: role) else { continue }
            queue.append(makeQueuedReport(data: baseline(for: role), target: target, neutral: nil, semantic: .baseline))
            appendJournal(.baselineQueued, role: role.publicRole)
        }
        drain()
    }

    private func beginTakeover(by centralID: UUID) {
        pendingTakeover = PendingTakeover(centralID: centralID)
        publishSnapshot()
        guard actionBarrier == nil, pendingActionNeutral == nil else { return }
        guard let origin = dragOrigin,
              stampIsCurrent(origin.target.stamp, centralID: origin.target.centralID, role: origin.target.role) else {
            neutralizeDragLocally()
            finalizeTakeover()
            return
        }
        let release = makeQueuedReport(
            data: baseline(for: origin.target.role),
            target: origin.target,
            neutral: nil,
            semantic: .takeoverRelease
        )
        _ = enqueueReservedRelease(release, prioritizing: true)
    }

    private func finalizeTakeover() {
        let candidate = pendingTakeover?.centralID
        pendingTakeover = nil
        neutralizeDragLocally()
        let selected = candidate.flatMap { subscriptions[$0]?[currentMouseRole] != nil ? $0 : nil }
            ?? activeCentralID.flatMap { subscriptions[$0]?[currentMouseRole] != nil ? $0 : nil }
            ?? mostRecentCentralSubscribed(to: currentMouseRole)
        activeCentralID = selected
        appendJournal(.activeCentralChanged, isActive: selected != nil)
        startConnectionEpoch(selecting: selected, preserveSubscriptions: true)
    }

    private func replaceConnectionIfNeeded(
        centralID: UUID,
        central: CBCentral?,
        sourceIdentity: ObjectIdentifier?
    ) -> Bool {
        guard let sourceIdentity,
              let existing = subscriptions[centralID],
              !existing.isEmpty,
              !existing.values.allSatisfy({ $0.connectionSource == sourceIdentity }) else {
            return false
        }
        let replacedActiveConnection = activeCentralID == centralID
        for role in existing.keys {
            appendJournal(.subscriptionRemoved, role: role.publicRole, isActive: replacedActiveConnection)
        }
        subscriptions.removeValue(forKey: centralID)
        centrals[centralID] = .some(central)
        mouseSequence.removeValue(forKey: centralID)
        if replacedActiveConnection {
            neutralizeDragLocally()
            activeCentralID = nil
        }
        return replacedActiveConnection
    }

    private func mostRecentCentralSubscribed(to role: CharacteristicRole) -> UUID? {
        mouseSequence
            .filter { subscriptions[$0.key]?[role] != nil }
            .max(by: { $0.value < $1.value })?.key
    }

    private func currentTarget(for role: CharacteristicRole) -> ReportTarget? {
        guard let activeCentralID,
              let subscription = subscriptions[activeCentralID]?[role],
              let characteristic = characteristics[role] else { return nil }
        return ReportTarget(
            centralID: activeCentralID,
            central: centrals[activeCentralID] ?? nil,
            characteristic: characteristic,
            role: role,
            stamp: WorkStamp(
                databaseGeneration: databaseGeneration,
                connectionEpoch: connectionEpoch,
                subscriptionGeneration: subscription.generation
            )
        )
    }

    private func stampIsCurrent(_ stamp: WorkStamp, centralID: UUID, role: CharacteristicRole) -> Bool {
        stamp.databaseGeneration == databaseGeneration &&
            stamp.connectionEpoch == connectionEpoch &&
            subscriptions[centralID]?[role]?.generation == stamp.subscriptionGeneration
    }

    private func makeQueuedReport(
        data: Data,
        target: ReportTarget,
        neutral: Data?,
        semantic: QueuedReport.Semantic
    ) -> QueuedReport {
        increment(&nextWorkID)
        return QueuedReport(id: nextWorkID, data: data, target: target, neutral: neutral, semantic: semantic)
    }

    private func enqueueOrSend(
        _ data: Data,
        target: ReportTarget,
        neutral: Data?,
        semantic: QueuedReport.Semantic,
        reservingRelease: Bool = false
    ) -> Bool {
        if semantic == .scroll, coalesceAdjacentScroll(data, target: target) {
            drain()
            return true
        }
        let report = makeQueuedReport(data: data, target: target, neutral: neutral, semantic: semantic)
        if semantic.isReservedRelease {
            return enqueueReservedRelease(report, prioritizing: semantic == .takeoverRelease)
        }

        let normalCapacity = dragOrigin == nil && !reservingRelease
            ? queueCapacity.ordinary
            : queueCapacity.ordinaryWhileHolding
        if reservingRelease, queue.count >= queueCapacity.ordinaryWhileHolding { return false }
        if queue.count >= normalCapacity {
            if semantic.isCoalescibleMotion,
               let oldestMotion = queue.firstIndex(where: { $0.semantic.isCoalescibleMotion }) {
                queue.remove(at: oldestMotion)
            } else {
                appendJournal(.queueBackpressured, role: target.role.publicRole, semantic: semantic.diagnostic, count: queue.count)
                return false
            }
            guard queue.count < normalCapacity else { return false }
        }

        queue.append(report)
        drain()
        return true
    }

    private func enqueueReservedRelease(_ report: QueuedReport, prioritizing: Bool) -> Bool {
        precondition(report.semantic.isReservedRelease)
        if let existingIndex = queue.firstIndex(where: {
            $0.semantic.isReservedRelease &&
                $0.target.centralID == report.target.centralID &&
                $0.target.role == report.target.role &&
                $0.target.stamp == report.target.stamp
        }) {
            if prioritizing, queue[existingIndex].semantic != .takeoverRelease {
                queue.remove(at: existingIndex)
                queue.insert(report, at: 0)
            }
            drain()
            return true
        }

        guard reserveSafetySlot(for: report) else { return false }
        if prioritizing {
            queue.insert(report, at: 0)
        } else {
            queue.append(report)
        }
        drain()
        return true
    }

    private func reserveSafetySlot(for report: QueuedReport) -> Bool {
        guard queue.count >= queueCapacity.maximum else { return true }
        guard let disposable = queue.lastIndex(where: { !$0.semantic.isSafetyBarrier }) else {
            appendJournal(
                .queueBackpressured,
                role: report.target.role.publicRole,
                semantic: report.semantic.diagnostic,
                count: queue.count
            )
            return false
        }
        let dropped = queue.remove(at: disposable)
        appendJournal(
            .queueBackpressured,
            role: dropped.target.role.publicRole,
            semantic: dropped.semantic.diagnostic,
            count: queue.count
        )
        return queue.count < queueCapacity.maximum
    }

    private func coalesceAdjacentScroll(_ data: Data, target: ReportTarget) -> Bool {
        guard !isDraining,
              data.count == 4,
              let lastIndex = queue.indices.last,
              queue[lastIndex].semantic == .scroll,
              queue[lastIndex].target.centralID == target.centralID,
              queue[lastIndex].target.role == target.role,
              queue[lastIndex].target.stamp == target.stamp,
              queue[lastIndex].data.count == 4 else { return false }
        let prior = Int(Int8(bitPattern: queue[lastIndex].data[3]))
        let incoming = Int(Int8(bitPattern: data[3]))
        let combined = min(32, max(-32, prior + incoming))
        if combined == 0 {
            queue.remove(at: lastIndex)
        } else {
            queue[lastIndex] = makeQueuedReport(
                data: HIDReport.mouseReport(buttons: 0, x: 0, y: 0, wheel: Int8(combined)).data,
                target: target,
                neutral: nil,
                semantic: .scroll
            )
        }
        return true
    }

    private func drain() {
        if isDraining {
            drainRequested = true
            return
        }
        isDraining = true
        drainRequested = false
        defer {
            isDraining = false
            if drainRequested {
                drainRequested = false
                drain()
            }
        }
        guard actionBarrier == nil, notificationsAllowed, let manager else { return }
        while let report = queue.first {
            guard stampIsCurrent(report.target.stamp, centralID: report.target.centralID, role: report.target.role) else {
                queue.removeFirst()
                appendJournal(.staleWorkDropped, role: report.target.role.publicRole, semantic: report.semantic.diagnostic)
                continue
            }

            if let neutral = report.neutral {
                actionBarrier = report.target.stamp
                pendingActionNeutral = PendingActionNeutral(data: neutral, target: report.target)
            }

            let accepted = manager.notify(
                report.data,
                characteristic: report.target.characteristic,
                centralID: report.target.centralID,
                central: report.target.central
            )
            guard accepted else {
                if report.neutral != nil, actionBarrier == report.target.stamp {
                    actionBarrier = nil
                    pendingActionNeutral = nil
                }
                return
            }
            guard stampIsCurrent(report.target.stamp, centralID: report.target.centralID, role: report.target.role),
                  queue.first?.id == report.id else {
                appendJournal(.staleWorkDropped, role: report.target.role.publicRole, semantic: report.semantic.diagnostic)
                continue
            }

            queue.removeFirst()
            logicalValues[report.target.role] = report.data
            switch report.semantic {
            case .baseline:
                baselinePendingRoles.remove(report.target.role)
                appendJournal(.baselineAccepted, role: report.target.role.publicRole)
                publishSnapshot()
            case .dragRelease:
                finishDragRelease()
            case .takeoverRelease:
                neutralizeDragLocally()
                finalizeTakeover()
                return
            case .requiredNeutral:
                pendingActionNeutral = nil
                resumeDeferredTransitionAfterActionNeutral()
                return
            default:
                break
            }

            if let neutral = report.neutral {
                let target = report.target
                actionNeutralScheduler { [weak self] in
                    self?.sendRequiredNeutral(neutral, target: target)
                }
                return
            }
        }
        if isIdle { delegate?.peripheralControllerDidBecomeIdle(self) }
    }

    private func sendRequiredNeutral(_ data: Data, target: ReportTarget) {
        guard started, !destructiveTransitionInProgress else { return }
        guard actionBarrier == target.stamp else {
            appendJournal(.staleWorkDropped, role: target.role.publicRole, semantic: .requiredNeutral)
            return
        }
        let manager = self.manager!

        if manager.notify(data, characteristic: target.characteristic, centralID: target.centralID, central: target.central) {
            guard stampIsCurrent(target.stamp, centralID: target.centralID, role: target.role), actionBarrier == target.stamp else {
                appendJournal(.staleWorkDropped, role: target.role.publicRole, semantic: .requiredNeutral)
                actionBarrier = nil
                pendingActionNeutral = nil
                resumeDeferredTransitionAfterActionNeutral()
                return
            }
            logicalValues[target.role] = data
            actionBarrier = nil
            pendingActionNeutral = nil
            resumeDeferredTransitionAfterActionNeutral()
        } else {
            let report = makeQueuedReport(
                data: data,
                target: target,
                neutral: nil,
                semantic: .requiredNeutral
            )
            guard reserveSafetySlot(for: report) else { return }
            actionBarrier = nil
            queue.insert(report, at: 0)
        }
    }

    private func discardActionNeutralIfTargetWasRemoved(
        centralID: UUID,
        role: CharacteristicRole
    ) -> Bool {
        guard let pendingActionNeutral,
              pendingActionNeutral.target.centralID == centralID,
              pendingActionNeutral.target.role == role else { return false }
        logicalValues[role] = pendingActionNeutral.data
        actionBarrier = nil
        self.pendingActionNeutral = nil
        queue.removeAll {
            $0.semantic == .requiredNeutral &&
                $0.target.centralID == centralID &&
                $0.target.role == role
        }
        return true
    }

    private func resumeDeferredTransitionAfterActionNeutral() {
        if let pendingTakeover {
            beginTakeover(by: pendingTakeover.centralID)
            return
        }
        if pendingRoleEpochRefresh {
            pendingRoleEpochRefresh = false
            let selected = activeCentralID.flatMap {
                subscriptions[$0]?[currentMouseRole] != nil ? $0 : nil
            } ?? mostRecentCentralSubscribed(to: currentMouseRole)
            if selected != activeCentralID {
                activeCentralID = selected
                appendJournal(.activeCentralChanged, isActive: selected != nil)
            }
            startConnectionEpoch(selecting: selected, preserveSubscriptions: true)
            return
        }
        drain()
    }

    private func sendBatteryIfPossible(to centralID: UUID) {
        guard notificationsAllowed,
              let subscription = subscriptions[centralID]?[.battery],
              let characteristic = characteristics[.battery],
              let manager else { return }
        let target = ReportTarget(
            centralID: centralID,
            central: centrals[centralID] ?? nil,
            characteristic: characteristic,
            role: .battery,
            stamp: WorkStamp(
                databaseGeneration: databaseGeneration,
                connectionEpoch: connectionEpoch,
                subscriptionGeneration: subscription.generation
            )
        )
        let data = logicalValues[.battery] ?? Data([batteryMonitor.current])
        if manager.notify(data, characteristic: characteristic, centralID: centralID, central: target.central) {
            if stampIsCurrent(target.stamp, centralID: centralID, role: .battery) { logicalValues[.battery] = data }
        } else if queue.count < (dragOrigin == nil
            ? queueCapacity.ordinary
            : queueCapacity.ordinaryWhileHolding) {
            queue.append(makeQueuedReport(data: data, target: target, neutral: nil, semantic: .battery))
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

    private func seedLogicalValues() {
        logicalValues[.battery] = Data([batteryMonitor.current])
        logicalValues[.mouse] = HIDReport.mouseNeutral.data
        logicalValues[.bootMouse] = HIDReport.bootMouseNeutral.data
        logicalValues[.keyboardInput] = HIDReport.keyboardNeutral.data
        logicalValues[.bootKeyboardInput] = HIDReport.keyboardNeutral.data
        logicalValues[.consumer] = HIDReport.consumerNeutral.data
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
        if deferMutationIfTransitioning({ [weak self] in self?.applyWrite(byte, to: role) }) { return }
        guard started else { return }
        switch role {
        case .controlPoint:
            let active = byte == 1
            guard targetRequestedActive != active else { return }
            if active {
                targetRequestedActive = true
                appendJournal(.resumed, isActive: true)
                startConnectionEpoch(selecting: activeCentralID, preserveSubscriptions: true)
            } else {
                guard let canNotify = beginDestructiveTransition() else { return }
                targetRequestedActive = false
                neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
                appendJournal(.suspended, isActive: false)
                startConnectionEpoch(selecting: activeCentralID, preserveSubscriptions: true)
                endDestructiveTransition()
            }
        case .protocolMode:
            let newMode: HIDProtocolMode = byte == 0 ? .boot : .report
            guard newMode != mode else { return }
            guard let canNotify = beginDestructiveTransition() else { return }
            mode = newMode
            neutralizeHeldInputsBeforeDestructiveTransition(canNotify: canNotify)
            let selected = activeCentralID.flatMap { subscriptions[$0]?[currentMouseRole] != nil ? $0 : nil }
                ?? mostRecentCentralSubscribed(to: currentMouseRole)
            appendJournal(.modeChanged, protocolMode: mode)
            startConnectionEpoch(selecting: selected, preserveSubscriptions: true)
            endDestructiveTransition()
            beginBaselinesForCurrentEpoch()
        case .keyboardOutput:
            keyboardLED = byte & 0x1F
        case .bootKeyboardOutput:
            bootKeyboardLED = byte & 0x1F
        default:
            break
        }
    }

    private func neutralizeHeldInputsBeforeDestructiveTransition(canNotify: Bool) {
        releaseActionBeforeDestructiveTransition(canNotify: canNotify)
        releaseDragBeforeDestructiveTransition(canNotify: canNotify)
    }

    private func releaseActionBeforeDestructiveTransition(canNotify: Bool) {
        guard let pending = pendingActionNeutral else { return }
        if canNotify,
           stampIsCurrent(
               pending.target.stamp,
               centralID: pending.target.centralID,
               role: pending.target.role
           ),
           let manager,
           !manager.notify(
               pending.data,
               characteristic: pending.target.characteristic,
               centralID: pending.target.centralID,
               central: pending.target.central
           ) {
            refusedReleases.append(pending)
        }
        logicalValues[pending.target.role] = pending.data
        pendingActionNeutral = nil
        actionBarrier = nil
        queue.removeAll { $0.semantic == .requiredNeutral }
    }

    private func releaseDragBeforeDestructiveTransition(canNotify: Bool) {
        guard let origin = dragOrigin else { return }
        if canNotify,
           stampIsCurrent(origin.target.stamp, centralID: origin.target.centralID, role: origin.target.role),
           let manager,
           !manager.notify(
               baseline(for: origin.target.role),
               characteristic: origin.target.characteristic,
               centralID: origin.target.centralID,
               central: origin.target.central
           ) {
            refusedReleases.append(PendingActionNeutral(data: baseline(for: origin.target.role), target: origin.target))
        }
        neutralizeDragLocally()
    }

    private func finishDragRelease() {
        guard let origin = dragOrigin else { return }
        logicalValues[origin.target.role] = baseline(for: origin.target.role)
        dragOrigin = nil
    }

    private func neutralizeDragLocally() {
        guard let origin = dragOrigin else {
            queue.removeAll { [.dragPress, .dragMotion, .dragRelease].contains($0.semantic) }
            return
        }
        logicalValues[origin.target.role] = baseline(for: origin.target.role)
        dragOrigin = nil
        queue.removeAll { [.dragPress, .dragMotion, .dragRelease].contains($0.semantic) }
        appendJournal(.dragLocallyNeutralized, role: origin.target.role.publicRole)
    }

    private func purgeEpochWork() {
        neutralizeDragLocally()
        queue.removeAll()
        actionBarrier = nil
        pendingActionNeutral = nil
        pendingRoleEpochRefresh = false
        pendingTakeover = nil
        baselinePendingRoles.removeAll()
        seedLogicalValues()
    }

    private func purgeConnectionState(clearSubscriptions: Bool) {
        purgeEpochWork()
        activeCentralID = nil
        if clearSubscriptions {
            subscriptions.removeAll()
            centrals.removeAll()
            mouseSequence.removeAll()
        }
    }

    private func advanceDatabaseAndEpoch() {
        increment(&databaseGeneration)
        increment(&connectionEpoch)
    }

    private func increment(_ value: inout UInt64) {
        precondition(value < UInt64.max, "Drift state counter exhausted")
        value += 1
    }

    private func rebuildReferences(from services: [CBMutableService]) -> Bool {
        guard services.count == 2,
              let batteryService = services.first(where: { $0.uuid == uuid(HIDContract.batteryServiceUUID) }),
              let hidService = services.first(where: { $0.uuid == uuid(HIDContract.hidServiceUUID) }),
              batteryService !== hidService,
              batteryService.isPrimary,
              hidService.isPrimary,
              (batteryService.includedServices ?? []).isEmpty,
              let included = hidService.includedServices,
              included.count == 1,
              included[0] === batteryService,
              let batteryCharacteristics = batteryService.characteristics as? [CBMutableCharacteristic],
              batteryCharacteristics.count == 1,
              let hidCharacteristics = hidService.characteristics as? [CBMutableCharacteristic],
              hidCharacteristics.count == 11 else { return false }

        var restoredRoles: [ObjectIdentifier: CharacteristicRole] = [:]
        var restoredCharacteristics: [CharacteristicRole: CBMutableCharacteristic] = [:]
        guard registerRestored(
            batteryCharacteristics[0],
            expectedRole: .battery,
            roles: &restoredRoles,
            characteristics: &restoredCharacteristics
        ) else { return false }
        for characteristic in hidCharacteristics {
            guard let role = inferRole(for: characteristic), role != .battery,
                  registerRestored(
                    characteristic,
                    expectedRole: role,
                    roles: &restoredRoles,
                    characteristics: &restoredCharacteristics
                  ) else { return false }
        }
        let required: Set<CharacteristicRole> = [
            .battery, .hidInformation, .reportMap, .controlPoint, .protocolMode,
            .mouse, .keyboardInput, .keyboardOutput, .consumer,
            .bootMouse, .bootKeyboardInput, .bootKeyboardOutput
        ]
        guard Set(restoredCharacteristics.keys) == required else { return false }
        roles = restoredRoles
        characteristics = restoredCharacteristics
        self.batteryService = batteryService
        self.hidService = hidService
        return true
    }

    private func registerRestored(
        _ characteristic: CBMutableCharacteristic,
        expectedRole: CharacteristicRole,
        roles: inout [ObjectIdentifier: CharacteristicRole],
        characteristics: inout [CharacteristicRole: CBMutableCharacteristic]
    ) -> Bool {
        guard characteristics[expectedRole] == nil,
              inferRole(for: characteristic) == expectedRole,
              restoredCharacteristicMatchesContract(characteristic, role: expectedRole) else { return false }
        roles[ObjectIdentifier(characteristic)] = expectedRole
        characteristics[expectedRole] = characteristic
        return true
    }

    private func clearDatabaseReferences() {
        roles.removeAll()
        characteristics.removeAll()
        batteryService = nil
        hidService = nil
    }

    private func restoredCharacteristicMatchesContract(
        _ characteristic: CBMutableCharacteristic,
        role: CharacteristicRole
    ) -> Bool {
        let expected: (CBCharacteristicProperties, CBAttributePermissions, Data?, [(String, Data)]) = switch role {
        case .battery:
            ([.read, .notifyEncryptionRequired], [.readEncryptionRequired], nil, [(HIDContract.reportReferenceUUID, Data([0x05, 0x01]))])
        case .hidInformation:
            ([.read], [.readEncryptionRequired], HIDContract.hidInformation, [])
        case .reportMap:
            ([.read], [.readEncryptionRequired], HIDContract.reportMap, [(HIDContract.externalReportReferenceUUID, Data([0x19, 0x2A]))])
        case .controlPoint:
            ([.writeWithoutResponse], [.writeEncryptionRequired], nil, [])
        case .protocolMode:
            ([.read, .writeWithoutResponse], [.readEncryptionRequired, .writeEncryptionRequired], nil, [])
        case .mouse:
            ([.read, .notifyEncryptionRequired], [.readEncryptionRequired], nil, [(HIDContract.reportReferenceUUID, Data([0x01, 0x01]))])
        case .keyboardInput:
            ([.read, .notifyEncryptionRequired], [.readEncryptionRequired], nil, [(HIDContract.reportReferenceUUID, Data([0x02, 0x01]))])
        case .keyboardOutput:
            ([.read, .write, .writeWithoutResponse], [.readEncryptionRequired, .writeEncryptionRequired], nil, [(HIDContract.reportReferenceUUID, Data([0x03, 0x02]))])
        case .consumer:
            ([.read, .notifyEncryptionRequired], [.readEncryptionRequired], nil, [(HIDContract.reportReferenceUUID, Data([0x04, 0x01]))])
        case .bootMouse:
            ([.read, .notifyEncryptionRequired], [.readEncryptionRequired], nil, [])
        case .bootKeyboardInput:
            ([.read, .notifyEncryptionRequired], [.readEncryptionRequired], nil, [])
        case .bootKeyboardOutput:
            ([.read, .write, .writeWithoutResponse], [.readEncryptionRequired, .writeEncryptionRequired], nil, [])
        }
        guard characteristic.properties == expected.0,
              characteristic.permissions == expected.1,
              characteristic.value == expected.2 else { return false }
        let descriptors = characteristic.descriptors ?? []
        guard descriptors.count == expected.3.count else { return false }
        return zip(descriptors, expected.3).allSatisfy { descriptor, expectedDescriptor in
            descriptor.uuid == uuid(expectedDescriptor.0) && descriptor.value as? Data == expectedDescriptor.1
        }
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
            guard let descriptors = characteristic.descriptors,
                  descriptors.count == 1,
                  let descriptor = descriptors.first,
                  descriptor.uuid == uuid(HIDContract.reportReferenceUUID),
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

    private func readinessPayload() -> HIDReadinessPayload {
        let activeRoles: [HIDReportRole]
        if let activeCentralID {
            activeRoles = (subscriptions[activeCentralID]?.keys.compactMap(\.publicRole) ?? [])
        } else {
            activeRoles = []
        }
        let publicPending = baselinePendingRoles.compactMap(\.publicRole)
        var capabilities: [RemoteCapability] = []
        if let activeCentralID {
            let subscribed = subscriptions[activeCentralID] ?? [:]
            if subscribed[currentMouseRole] != nil, !baselinePendingRoles.contains(currentMouseRole) {
                capabilities += [.pointer, .click, .drag]
                if mode == .report { capabilities.append(.scroll) }
            }
            if subscribed[currentKeyboardRole] != nil, !baselinePendingRoles.contains(currentKeyboardRole) {
                capabilities += [.back, .type]
            }
            if mode == .report, subscribed[.consumer] != nil, !baselinePendingRoles.contains(.consumer) {
                capabilities += [.home, .playPause, .volume, .screenOff, .showKeyboard]
            }
        }
        let hasMouse = activeCentralID.flatMap { subscriptions[$0]?[currentMouseRole] } != nil
        let accepts = notificationsAllowed && activeCentralID != nil && hasMouse && baselinePendingRoles.isEmpty && pendingTakeover == nil && !pendingRoleEpochRefresh
        let control: HIDTargetControl = applicationActive && targetRequestedActive ? .active : .suspended
        return HIDReadinessPayload(
            connectionEpoch: connectionEpoch,
            databaseGeneration: databaseGeneration,
            managerState: managerState,
            databasePhase: databasePhase,
            databaseOrigin: databaseOrigin,
            protocolMode: mode,
            targetControl: control,
            isAdvertising: isAdvertising,
            anonymousCentralCount: UInt16(clamping: subscriptions.count),
            hasActiveCentral: activeCentralID != nil,
            activeSubscribedRoles: HIDConnectionSnapshotV1(
                sequence: 0,
                connectionEpoch: 0,
                databaseGeneration: 0,
                managerState: .unknown,
                databasePhase: .absent,
                databaseOrigin: .none,
                protocolMode: .report,
                targetControl: .active,
                isAdvertising: false,
                anonymousCentralCount: 0,
                hasActiveCentral: false,
                activeSubscribedRoles: activeRoles,
                baselinePendingRoles: publicPending,
                capabilities: capabilities,
                acceptsUserInput: false
            ).activeSubscribedRoles,
            baselinePendingRoles: HIDConnectionSnapshotV1(
                sequence: 0,
                connectionEpoch: 0,
                databaseGeneration: 0,
                managerState: .unknown,
                databasePhase: .absent,
                databaseOrigin: .none,
                protocolMode: .report,
                targetControl: .active,
                isAdvertising: false,
                anonymousCentralCount: 0,
                hasActiveCentral: false,
                activeSubscribedRoles: [],
                baselinePendingRoles: publicPending,
                capabilities: capabilities,
                acceptsUserInput: false
            ).baselinePendingRoles,
            capabilities: HIDConnectionSnapshotV1(
                sequence: 0,
                connectionEpoch: 0,
                databaseGeneration: 0,
                managerState: .unknown,
                databasePhase: .absent,
                databaseOrigin: .none,
                protocolMode: .report,
                targetControl: .active,
                isAdvertising: false,
                anonymousCentralCount: 0,
                hasActiveCentral: false,
                activeSubscribedRoles: [],
                baselinePendingRoles: [],
                capabilities: capabilities,
                acceptsUserInput: false
            ).capabilities,
            acceptsUserInput: accepts
        )
    }

    private func publishSnapshot() {
        let payload = readinessPayload()
        if payload.acceptsUserInput != lastPublishedInputAcceptance {
            appendJournal(payload.acceptsUserInput ? .inputEnabled : .inputDisabled)
            lastPublishedInputAcceptance = payload.acceptsUserInput
        }
        guard payload != lastReadinessPayload else { return }
        increment(&snapshotSequence)
        let snapshot = HIDConnectionSnapshotV1(
            sequence: snapshotSequence,
            connectionEpoch: payload.connectionEpoch,
            databaseGeneration: payload.databaseGeneration,
            managerState: payload.managerState,
            databasePhase: payload.databasePhase,
            databaseOrigin: payload.databaseOrigin,
            protocolMode: payload.protocolMode,
            targetControl: payload.targetControl,
            isAdvertising: payload.isAdvertising,
            anonymousCentralCount: payload.anonymousCentralCount,
            hasActiveCentral: payload.hasActiveCentral,
            activeSubscribedRoles: payload.activeSubscribedRoles,
            baselinePendingRoles: payload.baselinePendingRoles,
            capabilities: payload.capabilities,
            acceptsUserInput: payload.acceptsUserInput
        )
        lastReadinessPayload = payload
        latestSnapshot = snapshot
        delegate?.peripheralController(self, didPublish: snapshot)
    }

    private func appendJournal(
        _ label: HIDDiagnosticLabel,
        role: HIDReportRole? = nil,
        managerState: HIDManagerState? = nil,
        protocolMode: HIDProtocolMode? = nil,
        semantic: HIDDiagnosticSemantic? = nil,
        isActive: Bool? = nil,
        count: Int? = nil
    ) {
        increment(&journalSequence)
        let elapsed = max(0, monotonicNow() - journalStartedAt)
        let deciseconds = UInt32(clamping: Int((elapsed * 10).rounded(.down)))
        diagnosticJournal.append(HIDDiagnosticEntry(
            sequence: journalSequence,
            elapsedDeciseconds: deciseconds,
            connectionEpoch: connectionEpoch,
            databaseGeneration: databaseGeneration,
            label: label,
            role: role,
            managerState: managerState,
            protocolMode: protocolMode,
            semantic: semantic,
            isActive: isActive,
            count: count.map { UInt16(clamping: $0) }
        ))
        if diagnosticJournal.count > 32 {
            diagnosticJournal.removeFirst(diagnosticJournal.count - 32)
        }
    }
}

private extension HIDManagerState {
    init(_ state: CBManagerState) {
        self = switch state {
        case .unknown: .unknown
        case .resetting: .resetting
        case .unsupported: .unsupported
        case .unauthorized: .unauthorized
        case .poweredOff: .poweredOff
        case .poweredOn: .poweredOn
        @unknown default: .unsupported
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
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(batteryLevelDidChange),
            name: UIDevice.batteryLevelDidChangeNotification,
            object: nil
        )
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
