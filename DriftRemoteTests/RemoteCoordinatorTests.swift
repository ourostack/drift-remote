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
        fake.emitConnected(capabilities: RemoteCapability.allCases)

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
        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll])

        XCTAssertFalse(coordinator.beginDrag())
        coordinator.endDrag()
        XCTAssertEqual(fake.endDragCount, 0)
        XCTAssertEqual(haptics, [.warning])
    }

    func testInactiveBackgroundAndConnectionLossEndDrag() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll])
        XCTAssertTrue(coordinator.beginDrag())
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(fake.endDragCount, 1)

        XCTAssertTrue(coordinator.beginDrag())
        coordinator.scenePhaseChanged(.background)
        XCTAssertEqual(fake.endDragCount, 2)
        XCTAssertEqual(coordinator.session.kind, .controllerSuspended)

        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll])
        XCTAssertTrue(coordinator.beginDrag())
        fake.emit(.testSnapshot(managerState: .poweredOff, databasePhase: .absent))
        XCTAssertEqual(fake.endDragCount, 3)
        XCTAssertEqual(coordinator.session.kind, .bluetoothOff)
    }

    func testConnectionEpochChangeCancelsActiveDragEvenWhenInputRemainsAccepted() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll], connectionEpoch: 1)
        XCTAssertTrue(coordinator.beginDrag())

        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll], connectionEpoch: 2)

        XCTAssertEqual(fake.endDragCount, 1)
        coordinator.endDrag()
        XCTAssertEqual(fake.endDragCount, 1)
    }

    func testScrollRoutesOnlyWhileTheCanonicalSessionAdvertisesScroll() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll])

        coordinator.sendScroll(2)
        XCTAssertEqual(fake.scrollDetents, [2])

        fake.emitConnected(capabilities: [.pointer, .click, .drag])
        coordinator.sendScroll(-1)
        XCTAssertEqual(fake.scrollDetents, [2])
    }

    func testForegroundResumesCanonicalTransportSnapshot() {
        let fake = FakePeripheralController()
        fake.resumeSnapshot = HIDConnectionSnapshotV1(
            sequence: 3,
            connectionEpoch: 3,
            databaseGeneration: 1,
            managerState: .poweredOn,
            databasePhase: .ready,
            databaseOrigin: .installed,
            protocolMode: .boot,
            targetControl: .active,
            isAdvertising: true,
            anonymousCentralCount: 1,
            hasActiveCentral: true,
            activeSubscribedRoles: [.bootMouse, .bootKeyboard],
            baselinePendingRoles: [],
            capabilities: [.pointer, .click, .drag, .back],
            acceptsUserInput: true
        )
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: [.pointer, .click, .drag, .scroll, .home, .playPause])
        coordinator.scenePhaseChanged(.background)
        coordinator.scenePhaseChanged(.active)

        XCTAssertEqual(fake.lifecycleCalls, [true, false, true])
        XCTAssertEqual(coordinator.session.kind, .connected)
        XCTAssertEqual(coordinator.session.protocolMode, .boot)
        XCTAssertEqual(coordinator.session.capabilities, [.pointer, .click, .drag, .back])
    }

    func testIOSStartingDriftByItselfNeverTouchesBluetooth() {
        let fake = FakePeripheralController()
        var made = 0
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])),
            fixtureName: nil,
            peripheralFactory: { made += 1; return fake },
            haptic: { _ in }
        )
        XCTAssertEqual(made, 0, "Bluetooth must wait until Drift is on screen")
        coordinator.scenePhaseChanged(.background)
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(made, 0)

        coordinator.scenePhaseChanged(.active)
        XCTAssertEqual(made, 1)
        XCTAssertEqual(fake.startCount, 1)
        XCTAssertEqual(fake.lifecycleCalls, [true])
        coordinator.scenePhaseChanged(.background)
        coordinator.scenePhaseChanged(.active)
        XCTAssertEqual(made, 1, "leaving and coming back keeps the same connection")
    }

    func testInitialActiveSceneCannotBypassFirstLaunchPermissionPrimer() {
        let fake = FakePeripheralController()
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in }
        )

        XCTAssertEqual(coordinator.session.kind, .permissionPrimer)
        coordinator.scenePhaseChanged(.active)
        XCTAssertEqual(fake.startCount, 0)
        XCTAssertEqual(coordinator.session.kind, .permissionPrimer)

        coordinator.continuePermission()
        XCTAssertEqual(fake.startCount, 1)
        XCTAssertEqual(fake.lifecycleCalls, [true])
    }

    func testFirstLaunchBackgroundRoundTripRestoresPermissionPrimerWithoutStartingBluetooth() {
        let fake = FakePeripheralController()
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in }
        )

        coordinator.scenePhaseChanged(.active)
        coordinator.scenePhaseChanged(.background)
        XCTAssertEqual(coordinator.session.kind, .controllerSuspended)
        coordinator.scenePhaseChanged(.active)

        XCTAssertEqual(coordinator.session.kind, .permissionPrimer)
        XCTAssertEqual(fake.startCount, 0)
        XCTAssertTrue(fake.lifecycleCalls.isEmpty)

        coordinator.continuePermission()
        XCTAssertEqual(fake.startCount, 1)
        XCTAssertEqual(fake.lifecycleCalls, [true])
    }

    func testActiveSceneStartsBluetoothAfterOnboardingCompletes() {
        let fake = FakePeripheralController()
        let backend = MemoryPreferenceBackend()
        let preferences = DriftPreferences(backend: backend)
        let coordinator = RemoteCoordinator(
            preferences: preferences,
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in }
        )

        coordinator.scenePhaseChanged(.active)
        XCTAssertEqual(fake.startCount, 0)

        preferences.onboardingCompleted = true
        coordinator.scenePhaseChanged(.active)
        XCTAssertEqual(fake.startCount, 1)
        XCTAssertEqual(fake.lifecycleCalls, [true])
    }

    func testWaitingSnapshotStartsTheExistingLookingTransition() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)

        fake.emit(.testSnapshot())

        XCTAssertEqual(coordinator.session.kind, .readyToPair)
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
        fake.emitConnected(capabilities: RemoteCapability.allCases)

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

    func testPhysicalReportSaveResetAndExactShareBundleUseCanonicalState() throws {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let store = PhysicalTestReportStore(
            backend: backend,
            controllerContext: {
                .init(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1))
            }
        )
        let fake = FakePeripheralController()
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in },
            physicalReportStore: store
        )
        var report = coordinator.physicalReport
        report.targetClass = .ipad
        report.association = .returning
        report.videoApp = "Safari"

        coordinator.savePhysicalReport(report)
        XCTAssertEqual(coordinator.physicalReport.targetClass, .ipad)
        XCTAssertNotNil(backend.storage[PhysicalTestReportStore.storageKey])

        coordinator.scenePhaseChanged(.active)
        fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 7)
        let bundle = try XCTUnwrap(coordinator.localTestReportBundle())
        XCTAssertEqual(bundle.userProvidedObservations.physical.targetClass, .ipad)
        XCTAssertEqual(bundle.automaticDiagnostics.snapshot.connectionEpoch, 7)
        XCTAssertEqual(try bundle.shareItem(format: .json).data, try bundle.jsonData())

        coordinator.resetPhysicalReport()
        XCTAssertEqual(coordinator.physicalReport.targetClass, .unknown)
        XCTAssertNil(backend.storage[PhysicalTestReportStore.storageKey])
    }

    func testPhysicalReportSaveFailurePublishesErrorWithoutReplacingVisibleState() {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let store = PhysicalTestReportStore(
            backend: backend,
            controllerContext: {
                .init(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1))
            },
            encoder: { _ in throw CocoaError(.fileWriteUnknown) }
        )
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: "readyToPair",
            haptic: { _ in },
            physicalReportStore: store
        )
        var report = coordinator.physicalReport
        report.targetClass = .ipad

        coordinator.savePhysicalReport(report)

        XCTAssertEqual(coordinator.physicalReport.targetClass, .unknown)
        XCTAssertEqual(coordinator.reportErrorMessage, "Couldn’t save this report.")
        coordinator.resetPhysicalReport()
        XCTAssertNil(coordinator.reportErrorMessage)
    }

    func testDiagnosticsShareIsAutomaticOnlyAndClearForwardsToController() throws {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let fake = FakePeripheralController()
        fake.diagnosticJournal = [HIDDiagnosticEntry(
            sequence: 1,
            elapsedDeciseconds: 2,
            connectionEpoch: 3,
            databaseGeneration: 4,
            label: .inputEnabled,
            role: .reportMouse,
            managerState: nil,
            protocolMode: .report,
            semantic: nil,
            isActive: true,
            count: nil
        )]
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: { _ in }
        )
        coordinator.scenePhaseChanged(.active)
        fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 7)

        let report = coordinator.localDiagnosticsReport()
        let share = try XCTUnwrap(coordinator.localDiagnosticsShareItem())
        XCTAssertEqual(share.filename, "Drift-Remote-Diagnostics.json")
        XCTAssertEqual(share.data, try report.canonicalJSONData())
        XCTAssertEqual(report.history.map(\.label), [.inputEnabled])
        XCTAssertFalse(String(decoding: share.data, as: UTF8.self).contains("userProvidedObservations"))

        coordinator.clearDiagnostics()
        XCTAssertEqual(fake.clearDiagnosticJournalCount, 1)
        XCTAssertTrue(coordinator.localDiagnosticsReport().history.isEmpty)
        XCTAssertEqual(coordinator.diagnosticsRevision, 1)
    }

    func testLocalReportTransferWritesExactBytesUnderExactFilename() throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let expected = Data(#"{"local":true}"#.utf8)
        let value = LocalReportTransferItem(item: .init(filename: "Drift-Remote-Test-Report.json", data: expected))

        let file = try value.writeFile(in: parent)

        XCTAssertEqual(file.lastPathComponent, "Drift-Remote-Test-Report.json")
        XCTAssertEqual(try Data(contentsOf: file), expected)
    }

    private func makeCoordinator(
        fake: FakePeripheralController,
        haptics: @escaping (RemoteHapticEvent) -> Void = { _ in }
    ) -> RemoteCoordinator {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: backend),
            fixtureName: nil,
            peripheralFactory: { fake },
            haptic: haptics
        )
        coordinator.scenePhaseChanged(.active)
        return coordinator
    }
}

@MainActor
private final class FakePeripheralController: HIDPeripheralControlling {
    weak var delegate: HIDPeripheralControllerDelegate?
    var latestSnapshot = HIDConnectionSnapshotV1.testSnapshot(databasePhase: .absent)
    var diagnosticJournal: [HIDDiagnosticEntry] = []
    var clearDiagnosticJournalCount = 0
    var acceptsDrag = true
    var beginDragCount = 0
    var dragMotion: [PointerPacket] = []
    var scrollDetents: [Int8] = []
    var endDragCount = 0
    var lifecycleCalls: [Bool] = []
    var resumeSnapshot: HIDConnectionSnapshotV1?
    var acceptsActions = true
    var actions: [RemoteAction] = []
    var startCount = 0
    private var dragActive = false

    func clearDiagnosticJournal() {
        clearDiagnosticJournalCount += 1
        diagnosticJournal.removeAll()
    }

    func start() { startCount += 1 }
    func stop() { dragActive = false }
    func sendMotion(x: Int8, y: Int8) -> Bool { true }
    func sendScroll(detents: Int8) -> Bool { scrollDetents.append(detents); return true }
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
    func setApplicationActive(_ active: Bool) {
        lifecycleCalls.append(active)
        if active, let resumeSnapshot { emit(resumeSnapshot) }
    }
    func republishReadiness() {}
    func emit(_ snapshot: HIDConnectionSnapshotV1) {
        latestSnapshot = snapshot
        delegate?.peripheralController(self, didPublish: snapshot)
    }
    func emitConnected(capabilities: [RemoteCapability], connectionEpoch: UInt64 = 1) {
        emit(.testSnapshot(
            connectionEpoch: connectionEpoch,
            targetControl: .active,
            hasActiveCentral: true,
            activeSubscribedRoles: [.reportMouse, .reportKeyboard, .consumer],
            capabilities: capabilities,
            acceptsUserInput: true
        ))
    }
}
