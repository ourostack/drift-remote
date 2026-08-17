import SwiftUI
import XCTest
@testable import DriftRemote

@MainActor
final class IdleTimerPolicyOwnerTests: XCTestCase {
    func testFalsePriorStateIsAcquiredAndRestoredIdempotently() {
        let endpoint = FakeIdleTimerEndpoint(initial: false)
        let owner = IdleTimerPolicyOwner(endpoint: endpoint)

        owner.setDemand(true)
        owner.setDemand(true)
        XCTAssertTrue(endpoint.isIdleTimerDisabled)
        XCTAssertEqual(endpoint.assignments, [true])

        owner.setDemand(false)
        owner.setDemand(false)
        XCTAssertFalse(endpoint.isIdleTimerDisabled)
        XCTAssertEqual(endpoint.assignments, [true, false])
    }

    func testTruePriorStateRemainsTrueAfterOwnershipEnds() {
        let endpoint = FakeIdleTimerEndpoint(initial: true)
        let owner = IdleTimerPolicyOwner(endpoint: endpoint)

        owner.setDemand(true)
        owner.setDemand(false)

        XCTAssertTrue(endpoint.isIdleTimerDisabled)
        XCTAssertTrue(endpoint.assignments.isEmpty)
    }

    func testOverlappingOwnersHoldTheSharedLeaseUntilFinalRelease() {
        let endpoint = FakeIdleTimerEndpoint(initial: false)
        let leaseCoordinator = IdleTimerLeaseCoordinator(endpoint: endpoint)
        let first = IdleTimerPolicyOwner(leaseCoordinator: leaseCoordinator)
        let second = IdleTimerPolicyOwner(leaseCoordinator: leaseCoordinator)

        first.setDemand(true)
        second.setDemand(true)
        XCTAssertTrue(endpoint.isIdleTimerDisabled)
        XCTAssertEqual(endpoint.assignments, [true])

        first.setDemand(false)
        XCTAssertTrue(endpoint.isIdleTimerDisabled)
        XCTAssertEqual(endpoint.assignments, [true])

        second.setDemand(false)
        XCTAssertFalse(endpoint.isIdleTimerDisabled)
        XCTAssertEqual(endpoint.assignments, [true, false])
    }

    func testOwnerTeardownReleasesAnOutstandingLease() {
        let endpoint = FakeIdleTimerEndpoint(initial: false)
        let leaseCoordinator = IdleTimerLeaseCoordinator(endpoint: endpoint)
        var owner: IdleTimerPolicyOwner? = IdleTimerPolicyOwner(leaseCoordinator: leaseCoordinator)

        owner?.setDemand(true)
        XCTAssertTrue(endpoint.isIdleTimerDisabled)
        owner = nil

        XCTAssertFalse(endpoint.isIdleTimerDisabled)
        XCTAssertEqual(endpoint.assignments, [true, false])
    }

    func testDefaultOwnersUseTheProcessGlobalProductionLease() {
        let original = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = false
        defer { UIApplication.shared.isIdleTimerDisabled = original }
        let first = IdleTimerPolicyOwner()
        let second = IdleTimerPolicyOwner()

        first.setDemand(true)
        second.setDemand(true)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        first.setDemand(false)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        second.setDemand(false)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testPeripheralDiagnosticDefaultsAreEmptyAndSafelyClearable() {
        let fake = IdleTimerFakePeripheralController()

        XCTAssertTrue(fake.diagnosticJournal.isEmpty)
        fake.clearDiagnosticJournal()
        XCTAssertTrue(fake.diagnosticJournal.isEmpty)
    }

    func testCoordinatorDemandsOnlyWhileVisibleActiveAndInputAccepted() {
        let endpoint = FakeIdleTimerEndpoint(initial: false)
        let owner = IdleTimerPolicyOwner(endpoint: endpoint)
        let fake = IdleTimerFakePeripheralController()
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in },
            idleTimerOwner: owner
        )

        coordinator.viewAppeared()
        coordinator.scenePhaseChanged(.active)
        XCTAssertTrue(endpoint.assignments.isEmpty)

        fake.emit(acceptedSnapshot(epoch: 1))
        XCTAssertEqual(endpoint.assignments, [true])

        fake.emit(acceptedSnapshot(epoch: 1, sequence: 2))
        coordinator.viewAppeared()
        XCTAssertEqual(endpoint.assignments, [true])

        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(endpoint.assignments, [true, false])

        coordinator.scenePhaseChanged(.active)
        fake.emit(acceptedSnapshot(epoch: 2, sequence: 3))
        XCTAssertEqual(endpoint.assignments, [true, false, true])

        fake.emit(.testSnapshot(managerState: .poweredOff, databasePhase: .absent))
        XCTAssertEqual(endpoint.assignments, [true, false, true, false])
    }

    func testViewTeardownAndControllerStopRestorePriorState() {
        let endpoint = FakeIdleTimerEndpoint(initial: false)
        let owner = IdleTimerPolicyOwner(endpoint: endpoint)
        let fake = IdleTimerFakePeripheralController()
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in },
            idleTimerOwner: owner
        )
        coordinator.viewAppeared()
        coordinator.scenePhaseChanged(.active)
        fake.emit(acceptedSnapshot(epoch: 1))

        coordinator.viewDisappeared()
        XCTAssertEqual(endpoint.assignments, [true, false])

        coordinator.viewAppeared()
        XCTAssertEqual(endpoint.assignments, [true, false, true])
        coordinator.stop()
        XCTAssertEqual(endpoint.assignments, [true, false, true, false])
        XCTAssertEqual(fake.stopCount, 1)
    }

    func testProductionEndpointTracksConnectLifecycleAndStopFromFalsePrior() {
        let original = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = false
        defer { UIApplication.shared.isIdleTimerDisabled = original }
        let owner = IdleTimerPolicyOwner(endpoint: ApplicationIdleTimerEndpoint())
        let fake = IdleTimerFakePeripheralController()
        let coordinator = makeCoordinator(fake: fake, owner: owner)

        coordinator.viewAppeared()
        coordinator.viewAppeared()
        coordinator.scenePhaseChanged(.active)
        fake.emit(acceptedSnapshot(epoch: 1))
        fake.emit(acceptedSnapshot(epoch: 1, sequence: 2))
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        coordinator.scenePhaseChanged(.inactive)
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)

        coordinator.scenePhaseChanged(.active)
        fake.emit(acceptedSnapshot(epoch: 2, sequence: 3))
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        coordinator.viewDisappeared()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)

        coordinator.viewAppeared()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        coordinator.stop()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testProductionEndpointRestoresTruePriorAcrossDisconnectAndBackground() {
        let original = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = original }
        let owner = IdleTimerPolicyOwner(endpoint: ApplicationIdleTimerEndpoint())
        let fake = IdleTimerFakePeripheralController()
        let coordinator = makeCoordinator(fake: fake, owner: owner)

        fake.emit(.testSnapshot(managerState: .poweredOff, databasePhase: .absent))
        coordinator.viewAppeared()
        coordinator.scenePhaseChanged(.active)
        fake.emit(acceptedSnapshot(epoch: 1))
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        fake.emit(.testSnapshot(managerState: .poweredOff, databasePhase: .absent))
        coordinator.scenePhaseChanged(.background)
        coordinator.viewDisappeared()
        coordinator.stop()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
    }

    private func acceptedSnapshot(epoch: UInt64, sequence: UInt64 = 1) -> HIDConnectionSnapshotV1 {
        .testSnapshot(
            sequence: sequence,
            connectionEpoch: epoch,
            targetControl: .active,
            hasActiveCentral: true,
            activeSubscribedRoles: [.reportMouse],
            capabilities: [.pointer, .click, .drag, .scroll],
            acceptsUserInput: true
        )
    }

    private func makeCoordinator(
        fake: IdleTimerFakePeripheralController,
        owner: IdleTimerPolicyOwner
    ) -> RemoteCoordinator {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        return RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in },
            idleTimerOwner: owner
        )
    }
}

@MainActor
private final class FakeIdleTimerEndpoint: IdleTimerApplying {
    private var value: Bool
    private(set) var assignments: [Bool] = []

    init(initial: Bool) { value = initial }

    var isIdleTimerDisabled: Bool {
        get { value }
        set {
            value = newValue
            assignments.append(newValue)
        }
    }
}

@MainActor
private final class IdleTimerFakePeripheralController: HIDPeripheralControlling {
    weak var delegate: HIDPeripheralControllerDelegate?
    var latestSnapshot = HIDConnectionSnapshotV1.testSnapshot(databasePhase: .absent)
    private(set) var stopCount = 0

    func start() {}
    func stop() { stopCount += 1 }
    func sendMotion(x: Int8, y: Int8) -> Bool { true }
    func sendScroll(detents: Int8) -> Bool { true }
    func sendClick() -> Bool { true }
    func sendBack() -> Bool { true }
    func sendHome() -> Bool { true }
    func sendPlayPause() -> Bool { true }
    func beginDrag() -> Bool { true }
    func sendDragMotion(x: Int8, y: Int8) -> Bool { true }
    func endDrag() -> Bool { true }
    func setApplicationActive(_ active: Bool) {}
    func republishReadiness() {}

    func emit(_ snapshot: HIDConnectionSnapshotV1) {
        latestSnapshot = snapshot
        delegate?.peripheralController(self, didPublish: snapshot)
    }
}
