import CoreGraphics
import SwiftUI
import XCTest
@testable import DriftRemote

@MainActor
final class RemoteCoordinatorTests: XCTestCase {
    func testAcceptedDragRoutesPacketsAndExactlyOneSuccessHaptic() {
        let fake = FakePeripheralController()
        var haptics: [RemoteHapticEvent] = []
        let coordinator = makeCoordinator(fake: fake, haptics: { haptics.append($0) })
        fake.emit(.connected(mouse: true, keyboard: true, consumer: true, mode: .report))

        XCTAssertTrue(coordinator.beginDrag())
        coordinator.sendDragMotion(CGVector(dx: 1, dy: -1))
        coordinator.endDrag()
        XCTAssertEqual(fake.beginDragCount, 1)
        XCTAssertEqual(fake.dragMotion, [PointerPacket(x: 1, y: -1)])
        XCTAssertEqual(fake.endDragCount, 1)
        XCTAssertEqual(haptics, [.dragBegan])
    }

    func testRejectedDragWarnsAndNeverEndsUnacceptedButton() {
        let fake = FakePeripheralController()
        fake.acceptsDrag = false
        var haptics: [RemoteHapticEvent] = []
        let coordinator = makeCoordinator(fake: fake, haptics: { haptics.append($0) })
        fake.emit(.connected(mouse: true, keyboard: false, consumer: false, mode: .report))

        XCTAssertFalse(coordinator.beginDrag())
        coordinator.endDrag()
        XCTAssertEqual(fake.endDragCount, 0)
        XCTAssertEqual(haptics, [.warning])
    }

    func testInactiveBackgroundAndConnectionLossEndDrag() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emit(.connected(mouse: true, keyboard: false, consumer: false, mode: .report))
        XCTAssertTrue(coordinator.beginDrag())
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(fake.endDragCount, 1)

        XCTAssertTrue(coordinator.beginDrag())
        coordinator.scenePhaseChanged(.background)
        XCTAssertEqual(fake.endDragCount, 2)
        XCTAssertEqual(coordinator.session.kind, .controllerSuspended)

        fake.emit(.connected(mouse: true, keyboard: false, consumer: false, mode: .report))
        XCTAssertTrue(coordinator.beginDrag())
        fake.emit(.poweredOff)
        XCTAssertEqual(fake.endDragCount, 3)
        XCTAssertEqual(coordinator.session.kind, .bluetoothOff)
    }

    func testForegroundRepublishesLiveCapabilitiesAndMode() {
        let fake = FakePeripheralController()
        fake.republishedEvent = .connected(mouse: true, keyboard: true, consumer: false, mode: .boot)
        let coordinator = makeCoordinator(fake: fake)
        fake.emit(.connected(mouse: true, keyboard: false, consumer: true, mode: .report))
        coordinator.scenePhaseChanged(.background)
        coordinator.scenePhaseChanged(.active)

        XCTAssertEqual(fake.republishCount, 1)
        XCTAssertEqual(coordinator.session.kind, .connected)
        XCTAssertEqual(coordinator.session.protocolMode, .boot)
        XCTAssertEqual(coordinator.session.capabilities, [.pointer, .click, .back])
    }

    func testFixtureDragIsDeterministicAndCancellationResetsMotion() {
        var haptics: [RemoteHapticEvent] = []
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "connected",
            haptic: { haptics.append($0) }
        )
        XCTAssertTrue(coordinator.beginDrag())
        coordinator.sendDragMotion(CGVector(dx: 1, dy: 0))
        coordinator.cancelTrackpadInteraction()
        coordinator.scenePhaseChanged(.background)
        XCTAssertEqual(haptics, [.dragBegan])
    }

    func testPhysicalActionsRouteAcceptanceAndRefusalHaptics() {
        let fake = FakePeripheralController()
        var haptics: [RemoteHapticEvent] = []
        let coordinator = makeCoordinator(fake: fake, haptics: { haptics.append($0) })
        fake.emit(.connected(mouse: true, keyboard: true, consumer: true, mode: .report))

        for action in [RemoteAction.click, .back, .home, .playPause] { coordinator.perform(action) }
        XCTAssertEqual(fake.actions, [.click, .back, .home, .playPause])
        XCTAssertEqual(haptics, [.accepted(.click), .accepted(.back), .accepted(.home), .accepted(.playPause)])

        fake.acceptsActions = false
        coordinator.perform(.click)
        XCTAssertEqual(haptics.last, .warning)
        XCTAssertTrue(fake.sendMotion(x: 1, y: 1))
        fake.stop()
    }

    func testUnavailableInputAndCompatibilityMutationWarnAndPersist() {
        var haptics: [RemoteHapticEvent] = []
        let unavailable = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "readyToPair",
            haptic: { haptics.append($0) }
        )
        unavailable.perform(.click)
        unavailable.unavailableTrackpadTap()
        XCTAssertEqual(haptics, [.warning, .warning])

        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { FakePeripheralController() },
            haptic: { _ in }
        )
        coordinator.perform(.click)
        coordinator.setCompatibility(.passed, for: .drag)
        XCTAssertEqual(coordinator.compatibility[.drag], .passed)
        XCTAssertEqual(backend.object(forKey: "drift.compatibility.drag") as? String, CompatibilityResult.passed.rawValue)
        coordinator.resetCompatibility()
        XCTAssertTrue(coordinator.compatibility.values.allSatisfy { $0 == .unverified })
    }

    func testDefaultWarningHapticPathIsSafe() {
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "readyToPair"
        )
        coordinator.perform(.click)
    }

    private func makeCoordinator(
        fake: FakePeripheralController,
        haptics: @escaping (RemoteHapticEvent) -> Void = { _ in }
    ) -> RemoteCoordinator {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        return RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: haptics
        )
    }
}

@MainActor
private final class FakePeripheralController: HIDPeripheralControlling {
    weak var delegate: HIDPeripheralControllerDelegate?
    var acceptsDrag = true
    var beginDragCount = 0
    var dragMotion: [PointerPacket] = []
    var endDragCount = 0
    var republishCount = 0
    var republishedEvent: HIDPeripheralEvent?
    var acceptsActions = true
    var actions: [RemoteAction] = []
    private var dragActive = false

    func start() {}
    func stop() { dragActive = false }
    func sendMotion(x: Int8, y: Int8) -> Bool { true }
    func sendClick() -> Bool { actions.append(.click); return acceptsActions }
    func sendBack() -> Bool { actions.append(.back); return acceptsActions }
    func sendHome() -> Bool { actions.append(.home); return acceptsActions }
    func sendPlayPause() -> Bool { actions.append(.playPause); return acceptsActions }
    func beginDrag() -> Bool {
        beginDragCount += 1
        dragActive = acceptsDrag
        return acceptsDrag
    }
    func sendDragMotion(x: Int8, y: Int8) -> Bool {
        guard dragActive else { return false }
        dragMotion.append(PointerPacket(x: x, y: y))
        return true
    }
    func endDrag() -> Bool {
        guard dragActive else { return false }
        dragActive = false
        endDragCount += 1
        return true
    }
    func republishReadiness() {
        republishCount += 1
        if let republishedEvent { emit(republishedEvent) }
    }
    func emit(_ event: HIDPeripheralEvent) {
        delegate?.peripheralController(self, didChange: event)
    }
}
