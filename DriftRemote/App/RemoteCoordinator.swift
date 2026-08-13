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
    @Published private(set) var compatibility: [CompatibilityCheck: CompatibilityResult]
    @Published var selectedTarget: TargetKind {
        didSet { preferences.selectedTarget = selectedTarget }
    }

    private var preferences: DriftPreferences
    private var peripheral: (any HIDPeripheralControlling)?
    private let peripheralFactory: @MainActor () -> any HIDPeripheralControlling
    private let haptic: (RemoteHapticEvent) -> Void
    private var lookupTask: Task<Void, Never>?
    private var pointerEngine = PointerEngine()
    private var dragActive = false
    private let fixtureMode: Bool

    init(
        preferences: DriftPreferences = DriftPreferences(),
        fixtureName: String? = RemoteCoordinator.launchFixture,
        peripheralFactory: @escaping @MainActor () -> any HIDPeripheralControlling = { HIDPeripheralController() },
        haptic: ((RemoteHapticEvent) -> Void)? = nil
    ) {
        self.preferences = preferences
        self.peripheralFactory = peripheralFactory
        self.haptic = haptic ?? Haptics.play
        self.selectedTarget = Self.launchTarget ?? preferences.selectedTarget
        self.compatibility = preferences.compatibility

        if let fixtureName, let fixture = RemoteSession.fixture(named: fixtureName) {
            self.session = fixture
            self.fixtureMode = true
            if fixtureName == "compatibilityMixed" {
                self.compatibility = [.pointer: .passed, .click: .failed, .drag: .unverified, .back: .unverified, .home: .unverified, .playPause: .unverified]
            }
        } else {
            self.fixtureMode = false
            self.session = preferences.onboardingCompleted
                ? RemoteSession.fixture(named: "preparing")!
                : RemoteSession.fixture(named: "permissionPrimer")!
            if preferences.onboardingCompleted { beginBluetooth() }
        }
    }

    var opensPairingHelpInitially: Bool { session.fixtureName == "pairingHelp" }
    var opensCompatibilityInitially: Bool { session.fixtureName == "compatibilityMixed" }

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

    func beginDrag() -> Bool {
        guard session.availability(for: .pointer) == .available, !dragActive else { return false }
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

    func scenePhaseChanged(_ phase: ScenePhase) {
        if phase != .active { cancelTrackpadInteraction() }
        guard !fixtureMode else { return }
        switch phase {
        case .inactive:
            break
        case .background:
            lookupTask?.cancel()
            session = RemoteSession.fixture(named: "controllerSuspended")!
        case .active:
            if peripheral == nil { beginBluetooth() } else { peripheral?.republishReadiness() }
        @unknown default:
            assertionFailure("Unhandled scene phase")
        }
    }

    private func beginBluetooth() {
        let controller = peripheralFactory()
        controller.delegate = self
        peripheral = controller
        controller.start()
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
    func peripheralController(_ controller: any HIDPeripheralEventSource, didChange event: HIDPeripheralEvent) {
        if case .connected = event {} else { cancelTrackpadInteraction() }
        switch event {
        case .preparing:
            lookupTask?.cancel()
            session = RemoteSession.fixture(named: "preparing")!
        case .ready, .disconnected, .targetResumed:
            enterWaiting()
        case let .connected(_, keyboard, consumer, mode):
            lookupTask?.cancel()
            preferences.hadConnectedBefore = true
            session = RemoteSession.connected(keyboard: keyboard, consumer: consumer, mode: mode)
        case .poweredOff:
            lookupTask?.cancel(); session = RemoteSession.fixture(named: "bluetoothOff")!
        case .unauthorized:
            lookupTask?.cancel(); session = RemoteSession.fixture(named: "permissionDenied")!
        case .unsupported:
            lookupTask?.cancel(); session = RemoteSession.fixture(named: "unsupportedHardware")!
        case .resetting:
            lookupTask?.cancel(); session = RemoteSession.fixture(named: "resetting")!
        case .hidServiceRejected:
            lookupTask?.cancel(); session = RemoteSession.fixture(named: "hidServiceRejected")!
        case .targetSuspended:
            lookupTask?.cancel(); session = RemoteSession.fixture(named: "targetSleeping")!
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
