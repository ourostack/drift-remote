import Combine
import CoreBluetooth
import SwiftUI
import UIKit

enum RemoteAction {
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

@MainActor
final class RemoteCoordinator: ObservableObject {
    @Published private(set) var session: RemoteSession
    @Published private(set) var compatibility: [RemoteCapability: CompatibilityResult]
    @Published var selectedTarget: TargetKind {
        didSet { preferences.selectedTarget = selectedTarget }
    }

    private var preferences: DriftPreferences
    private var peripheral: HIDPeripheralController?
    private var lookupTask: Task<Void, Never>?
    private var pointerEngine = PointerEngine()
    private let fixtureMode: Bool

    init(preferences: DriftPreferences = DriftPreferences(), fixtureName: String? = RemoteCoordinator.launchFixture) {
        self.preferences = preferences
        self.selectedTarget = Self.launchTarget ?? preferences.selectedTarget
        self.compatibility = preferences.compatibility

        if let fixtureName, let fixture = RemoteSession.fixture(named: fixtureName) {
            self.session = fixture
            self.fixtureMode = true
            if fixtureName == "compatibilityMixed" {
                self.compatibility = [.pointer: .passed, .click: .failed, .back: .unverified, .home: .unverified, .playPause: .unverified]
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

    func endGesture() {
        pointerEngine.reset()
    }

    func perform(_ action: RemoteAction) {
        guard session.availability(for: action.capability) == .available else {
            Haptics.warning()
            return
        }
        if fixtureMode {
            Haptics.accepted(for: action)
            return
        }
        let accepted: Bool
        switch action {
        case .click: accepted = peripheral?.sendClick() ?? false
        case .back: accepted = peripheral?.sendBack() ?? false
        case .home: accepted = peripheral?.sendHome() ?? false
        case .playPause: accepted = peripheral?.sendPlayPause() ?? false
        }
        accepted ? Haptics.accepted(for: action) : Haptics.warning()
    }

    func unavailableTrackpadTap() {
        guard !session.isConnected else { return }
        Haptics.warning()
    }

    func setCompatibility(_ result: CompatibilityResult, for capability: RemoteCapability) {
        compatibility[capability] = result
        guard !fixtureMode else { return }
        preferences.setCompatibility(result, for: capability)
    }

    func resetCompatibility() {
        compatibility = Dictionary(uniqueKeysWithValues: RemoteCapability.allCases.map { ($0, .unverified) })
        guard !fixtureMode else { return }
        preferences.resetCompatibility()
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        guard !fixtureMode else { return }
        switch phase {
        case .background:
            lookupTask?.cancel()
            session = RemoteSession.fixture(named: "controllerSuspended")!
        case .active:
            if peripheral == nil { beginBluetooth() }
        default:
            break
        }
    }

    private func beginBluetooth() {
        let controller = HIDPeripheralController()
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
    func peripheralController(_ controller: HIDPeripheralController, didChange event: HIDPeripheralEvent) {
        switch event {
        case .preparing:
            lookupTask?.cancel()
            session = RemoteSession.fixture(named: "preparing")!
        case .ready, .disconnected, .targetResumed:
            enterWaiting()
        case let .connected(_, keyboard, consumer, mode):
            lookupTask?.cancel()
            preferences.hadConnectedBefore = true
            var capabilities: Set<RemoteCapability> = [.pointer, .click]
            if keyboard { capabilities.formUnion([.back, .home]) }
            if consumer { capabilities.insert(.playPause) }
            session = RemoteSession(
                kind: .connected,
                title: "Connected",
                detail: "Glide to move. Tap to click.",
                capabilities: capabilities,
                protocolMode: mode,
                fixtureName: "connected"
            )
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
    static func accepted(for action: RemoteAction) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle = switch action {
        case .click: .soft
        case .back, .home: .light
        case .playPause: .medium
        }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
