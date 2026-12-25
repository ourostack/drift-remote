import Combine
import CoreBluetooth
import SwiftUI
import UIKit

enum RemoteAction: Equatable {
    case click
    case back
    case home
    case playPause

    var capability: RemoteCapability {
        switch self {
        case .click: .click
        case .back: .back
        case .home: .home
        case .playPause: .playPause
        }
    }
}

enum RemoteHapticEvent: Equatable {
    case accepted(RemoteAction)
    case dragBegan
    case warning
}

@MainActor
final class RemoteCoordinator: ObservableObject {
    @Published private(set) var session: RemoteSession
    @Published private(set) var interactionEpoch: UInt64 = 0
    @Published private(set) var compatibility: [CompatibilityCheck: CompatibilityResult]
    @Published private(set) var physicalReport: PhysicalTestReportV1
    @Published private(set) var reportErrorMessage: String? = nil
    @Published private(set) var diagnosticsRevision: UInt64 = 0
    @Published var selectedTarget: TargetKind {
        didSet { preferences.selectedTarget = selectedTarget }
    }

    private var preferences: DriftPreferences
    private var peripheral: (any HIDPeripheralControlling)?
    private let peripheralFactory: @MainActor () -> any HIDPeripheralControlling
    private let haptic: (RemoteHapticEvent) -> Void
    private let idleTimerOwner: IdleTimerPolicyOwner
    private let physicalReportStore: PhysicalTestReportStore
    private var lookupTask: Task<Void, Never>?
    private var pointerEngine = PointerEngine()
    private var dragActive = false
    private var applicationActive = false
    private var viewVisible = false
    private var inputAccepted = false
    private var latestSnapshot = HIDConnectionSnapshotV1(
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
    private let fixtureMode: Bool

    init(
        preferences: DriftPreferences = DriftPreferences(),
        fixtureName: String? = RemoteCoordinator.launchFixture,
        peripheralFactory: @escaping @MainActor () -> any HIDPeripheralControlling = { HIDPeripheralController() },
        haptic: ((RemoteHapticEvent) -> Void)? = nil,
        idleTimerOwner: IdleTimerPolicyOwner = IdleTimerPolicyOwner(),
        physicalReportStore: PhysicalTestReportStore = PhysicalTestReportStore()
    ) {
        self.preferences = preferences
        self.peripheralFactory = peripheralFactory
        self.haptic = haptic ?? Haptics.play
        self.idleTimerOwner = idleTimerOwner
        self.physicalReportStore = physicalReportStore
        self.physicalReport = physicalReportStore.load()
        self.selectedTarget = Self.launchTarget ?? preferences.selectedTarget
        self.compatibility = preferences.compatibility

        if let fixtureName, let fixture = RemoteSession.fixture(named: fixtureName) {
            self.session = fixture
            self.fixtureMode = true
            self.inputAccepted = fixture.isConnected
            self.latestSnapshot = Self.fixtureSnapshot(for: fixture)
            if fixtureName == "compatibilityMixed" {
                self.compatibility = [.pointer: .passed, .click: .failed, .drag: .unverified, .back: .unverified, .home: .unverified, .playPause: .unverified]
            }
        } else {
            self.fixtureMode = false
            self.session = preferences.onboardingCompleted
                ? RemoteSession.fixture(named: "preparing")!
                : RemoteSession.fixture(named: "permissionPrimer")!
        }
    }

    var opensPairingHelpInitially: Bool { session.fixtureName == "pairingHelp" }
    var opensCompatibilityInitially: Bool { session.fixtureName == "compatibilityMixed" }
    var opensTestReportInitially: Bool { session.fixtureName == "testReport" }
    var opensDiagnosticsInitially: Bool { session.fixtureName == "diagnostics" }

    func viewAppeared() {
        viewVisible = true
        updateIdleTimerDemand()
    }

    func viewDisappeared() {
        viewVisible = false
        updateIdleTimerDemand()
    }

    func stop() {
        inputAccepted = false
        viewVisible = false
        updateIdleTimerDemand()
        cancelTrackpadInteraction()
        lookupTask?.cancel()
        lookupTask = nil
        peripheral?.delegate = nil
        peripheral?.stop()
        peripheral = nil
    }

    func continuePermission() {
        guard !fixtureMode else {
            session = RemoteSession.fixture(named: "preparing")!
            return
        }
        preferences.onboardingCompleted = true
        session = RemoteSession.fixture(named: "preparing")!
        beginBluetooth()
    }

    func sendMotion(_ delta: CGVector) {
        guard session.availability(for: .pointer) == .available else { return }
        for packet in pointerEngine.packets(for: delta) {
            _ = peripheral?.sendMotion(x: packet.x, y: packet.y)
        }
    }

    func sendScroll(_ detents: Int8) {
        guard detents != 0, session.availability(for: .scroll) == .available else { return }
        if !fixtureMode { _ = peripheral?.sendScroll(detents: detents) }
    }

    func beginDrag() -> Bool {
        guard session.availability(for: .drag) == .available, !dragActive else { return false }
        #if DEBUG
        let fixtureAcceptsDrag = !ProcessInfo.processInfo.arguments.contains("-drift-reject-drag")
        #else
        let fixtureAcceptsDrag = true
        #endif
        let accepted = fixtureMode ? fixtureAcceptsDrag : (peripheral?.beginDrag() ?? false)
        if accepted {
            dragActive = true
            haptic(.dragBegan)
        } else {
            haptic(.warning)
        }
        return accepted
    }

    func sendDragMotion(_ delta: CGVector) {
        guard dragActive, session.availability(for: .pointer) == .available else { return }
        for packet in pointerEngine.packets(for: delta) {
            if !fixtureMode { _ = peripheral?.sendDragMotion(x: packet.x, y: packet.y) }
        }
    }

    func endDrag() {
        guard dragActive else { return }
        if !fixtureMode { _ = peripheral?.endDrag() }
        dragActive = false
        pointerEngine.reset()
    }

    func cancelTrackpadInteraction() {
        endDrag()
        pointerEngine.reset()
    }

    func perform(_ action: RemoteAction) {
        guard session.availability(for: action.capability) == .available else {
            haptic(.warning)
            return
        }
        if fixtureMode {
            haptic(.accepted(action))
            return
        }
        let accepted: Bool
        switch action {
        case .click: accepted = peripheral?.sendClick() ?? false
        case .back: accepted = peripheral?.sendBack() ?? false
        case .home: accepted = peripheral?.sendHome() ?? false
        case .playPause: accepted = peripheral?.sendPlayPause() ?? false
        }
        haptic(accepted ? .accepted(action) : .warning)
    }

    func unavailableTrackpadTap() {
        guard !session.isConnected else { return }
        haptic(.warning)
    }

    func setCompatibility(_ result: CompatibilityResult, for check: CompatibilityCheck) {
        compatibility[check] = result
        guard !fixtureMode else { return }
        preferences.setCompatibility(result, for: check)
    }

    func resetCompatibility() {
        compatibility = Dictionary(uniqueKeysWithValues: CompatibilityCheck.allCases.map { ($0, .unverified) })
        guard !fixtureMode else { return }
        preferences.resetCompatibility()
    }

    func savePhysicalReport(_ report: PhysicalTestReportV1) {
        do {
            try physicalReportStore.save(report)
            physicalReport = physicalReportStore.load()
            reportErrorMessage = nil
        } catch {
            reportErrorMessage = "Couldn’t save this report."
        }
    }

    func resetPhysicalReport() {
        physicalReportStore.reset()
        physicalReport = physicalReportStore.load()
        reportErrorMessage = nil
    }

    func localTestReportBundle() -> LocalTestReportBundle? {
        let automatic = localDiagnosticsReport()
        return LocalTestReportBundle(
            physical: physicalReport,
            compatibility: compatibility,
            automatic: automatic
        )
    }

    func localDiagnosticsReport() -> AutomaticDiagnosticReportV1 {
        let info = Bundle.main.infoDictionary ?? [:]
        return AutomaticDiagnosticReportV1(
            appVersion: info["CFBundleShortVersionString"] as? String ?? "unknown",
            buildNumber: info["CFBundleVersion"] as? String ?? "unknown",
            controllerClass: physicalReport.controllerClass,
            controllerOS: physicalReport.controllerOS,
            snapshot: latestSnapshot,
            history: peripheral?.diagnosticJournal ?? []
        )
    }

    func localDiagnosticsShareItem() -> LocalReportShareItem? {
        guard let data = try? localDiagnosticsReport().canonicalJSONData() else { return nil }
        return LocalReportShareItem(filename: "Drift-Remote-Diagnostics.json", data: data)
    }

    func clearDiagnostics() {
        peripheral?.clearDiagnosticJournal()
        diagnosticsRevision &+= 1
    }

    #if DEBUG
    func advanceInteractionEpochForTesting() {
        guard fixtureMode else { return }
        interactionEpoch &+= 1
    }

    func disconnectInteractionForTesting() {
        guard fixtureMode else { return }
        cancelTrackpadInteraction()
        session = RemoteSession.fixture(named: "readyToPair")!
    }
    #endif

    func scenePhaseChanged(_ phase: ScenePhase) {
        applicationActive = phase == .active
        if phase != .active {
            inputAccepted = false
            cancelTrackpadInteraction()
        }
        updateIdleTimerDemand()
        guard !fixtureMode else { return }
        switch phase {
        case .inactive:
            peripheral?.setApplicationActive(false)
        case .background:
            lookupTask?.cancel()
            peripheral?.setApplicationActive(false)
            session = RemoteSession.fixture(named: "controllerSuspended")!
        case .active:
            if !preferences.onboardingCompleted {
                session = RemoteSession.fixture(named: "permissionPrimer")!
            } else if peripheral == nil {
                beginBluetooth()
            } else {
                peripheral?.setApplicationActive(true)
            }
        @unknown default:
            assertionFailure("Unhandled scene phase")
        }
    }

    /// Only once Drift is on screen. iOS can still start Drift by itself for what an older build saved, and touching
    /// Bluetooth then can crash it, over and over.
    private func beginBluetooth() {
        guard peripheral == nil else { return }
        let controller = peripheralFactory()
        controller.delegate = self
        peripheral = controller
        controller.start()
        if applicationActive { controller.setApplicationActive(true) }
    }

    private func enterWaiting() {
        let name = preferences.hadConnectedBefore ? "disconnected" : "readyToPair"
        session = RemoteSession.fixture(named: name)!
        lookupTask?.cancel()
        lookupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, !self.session.isConnected else { return }
            self.session = RemoteSession.fixture(named: "lookingLonger")!
        }
    }

    private func updateIdleTimerDemand() {
        idleTimerOwner.setDemand(viewVisible && applicationActive && inputAccepted)
    }

    private static func fixtureSnapshot(for session: RemoteSession) -> HIDConnectionSnapshotV1 {
        let connected = session.isConnected
        var roles: [HIDReportRole] = connected ? [.reportMouse] : []
        if session.capabilities.contains(.back) { roles.append(.reportKeyboard) }
        if session.capabilities.contains(.home) || session.capabilities.contains(.playPause) { roles.append(.consumer) }
        return HIDConnectionSnapshotV1(
            sequence: connected ? 1 : 0,
            connectionEpoch: connected ? 1 : 0,
            databaseGeneration: 1,
            managerState: .poweredOn,
            databasePhase: .ready,
            databaseOrigin: .installed,
            protocolMode: session.protocolMode,
            targetControl: .active,
            isAdvertising: true,
            anonymousCentralCount: connected ? 1 : 0,
            hasActiveCentral: connected,
            activeSubscribedRoles: roles,
            baselinePendingRoles: [],
            capabilities: Array(session.capabilities),
            acceptsUserInput: connected
        )
    }

    #if DEBUG
    private static var launchFixture: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-drift-fixture"), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private static var launchTarget: TargetKind? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-drift-target"), arguments.indices.contains(index + 1) else { return nil }
        return TargetKind(rawValue: arguments[index + 1])
    }
    #else
    private static let launchFixture: String? = nil
    private static let launchTarget: TargetKind? = nil
    #endif
}

@MainActor
extension RemoteCoordinator: HIDPeripheralControllerDelegate {
    func peripheralController(_ controller: any HIDPeripheralEventSource, didPublish snapshot: HIDConnectionSnapshotV1) {
        latestSnapshot = snapshot
        if snapshot.connectionEpoch != interactionEpoch {
            cancelTrackpadInteraction()
            interactionEpoch = snapshot.connectionEpoch
        } else if !snapshot.acceptsUserInput {
            cancelTrackpadInteraction()
        }
        lookupTask?.cancel()
        session = RemoteSession(snapshot: snapshot, hadConnectedBefore: preferences.hadConnectedBefore)
        inputAccepted = snapshot.acceptsUserInput
        updateIdleTimerDemand()
        if snapshot.acceptsUserInput {
            preferences.hadConnectedBefore = true
        } else if session.kind == .readyToPair || session.kind == .looking {
            enterWaiting()
        }
    }
}

@MainActor
private enum Haptics {
    static func play(_ event: RemoteHapticEvent) {
        switch event {
        case let .accepted(action):
            let style: UIImpactFeedbackGenerator.FeedbackStyle = switch action {
            case .click: .soft
            case .back, .home: .light
            case .playPause: .medium
            }
            UIImpactFeedbackGenerator(style: style).impactOccurred()
        case .dragBegan:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
}
