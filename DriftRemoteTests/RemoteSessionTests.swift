import XCTest
@testable import DriftRemote

final class RemoteSessionTests: XCTestCase {
    func testCapabilityFixtures() {
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseOnly")?.capabilities, [.pointer, .click, .drag, .scroll])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseKeyboard")?.capabilities, [.pointer, .click, .drag, .scroll, .back])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseConsumer")?.capabilities, [.pointer, .click, .drag, .scroll, .home, .playPause])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedBoot")?.capabilities, [.pointer, .click, .drag, .back])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedBoot")?.protocolMode, .boot)
    }

    func testExactFixtureCopy() {
        XCTAssertEqual(RemoteSession.fixture(named: "readyToPair")?.title, "Ready to connect")
        XCTAssertEqual(RemoteSession.fixture(named: "readyToPair")?.detail, "Keep Drift open. Your other device may connect automatically.")
        XCTAssertEqual(RemoteSession.fixture(named: "lookingLonger")?.detail, "Open Connection Help if you need the Bluetooth Settings fallback.")
        XCTAssertEqual(RemoteSession.fixture(named: "permissionDenied")?.detail, "Allow Bluetooth in Settings to use Drift.")
        XCTAssertEqual(RemoteSession.fixture(named: "hidServiceRejected")?.title, "Bluetooth remote unavailable")
    }

    func testConnectedCapabilitiesFollowIndependentSubscriptions() {
        XCTAssertEqual(RemoteSession.connected(keyboard: false, consumer: false, mode: .report).capabilities, [.pointer, .click, .drag, .scroll])
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: false, mode: .report).capabilities, [.pointer, .click, .drag, .scroll, .back])
        XCTAssertEqual(RemoteSession.connected(keyboard: false, consumer: true, mode: .report).capabilities, [.pointer, .click, .drag, .scroll, .home, .playPause])
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: true, mode: .report).capabilities, Set(RemoteCapability.allCases))
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: true, mode: .boot).capabilities, [.pointer, .click, .drag, .back])
    }

    func testCandidateAvailabilityExplainsFailure() throws {
        let mouseOnly = try XCTUnwrap(RemoteSession.fixture(named: "connectedMouseOnly"))
        XCTAssertEqual(mouseOnly.availability(for: .back), .unavailableDevice)
        let boot = try XCTUnwrap(RemoteSession.fixture(named: "connectedBoot"))
        XCTAssertEqual(boot.availability(for: .playPause), .unavailableBoot)
        XCTAssertEqual(boot.availability(for: .home), .unavailableBoot)
        XCTAssertEqual(boot.availability(for: .click), .available)
    }

    func testSnapshotIsTheOnlyReadinessProjection() {
        var snapshot = HIDConnectionSnapshotV1.testSnapshot()
        XCTAssertEqual(RemoteSession(snapshot: snapshot, hadConnectedBefore: false).kind, .readyToPair)
        XCTAssertEqual(RemoteSession(snapshot: snapshot, hadConnectedBefore: true).kind, .looking)

        snapshot = HIDConnectionSnapshotV1.testSnapshot(
            targetControl: .active,
            hasActiveCentral: true,
            activeSubscribedRoles: [.reportMouse, .reportKeyboard],
            capabilities: [.pointer, .click, .drag, .scroll, .back],
            acceptsUserInput: true
        )
        let connected = RemoteSession(snapshot: snapshot, hadConnectedBefore: false)
        XCTAssertEqual(connected.kind, .connected)
        XCTAssertEqual(connected.capabilities, [.pointer, .click, .drag, .scroll, .back])
        XCTAssertEqual(connected.protocolMode, .report)

        snapshot = HIDConnectionSnapshotV1.testSnapshot(
            targetControl: .suspended,
            hasActiveCentral: true,
            activeSubscribedRoles: [.reportMouse],
            capabilities: [],
            acceptsUserInput: false
        )
        XCTAssertEqual(RemoteSession(snapshot: snapshot, hadConnectedBefore: true).kind, .targetSleeping)
    }

    func testManagerAndDatabaseProjectionDoesNotInferATarget() {
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(managerState: .poweredOff), hadConnectedBefore: true).kind,
            .bluetoothOff
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(managerState: .unauthorized), hadConnectedBefore: true).kind,
            .permissionDenied
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(managerState: .unsupported), hadConnectedBefore: true).kind,
            .unsupportedHardware
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(managerState: .unknown), hadConnectedBefore: true).kind,
            .preparing
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(managerState: .resetting), hadConnectedBefore: true).kind,
            .resetting
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(databasePhase: .rejected), hadConnectedBefore: true).kind,
            .hidServiceRejected
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(databasePhase: .installing), hadConnectedBefore: true).kind,
            .preparing
        )
    }

    func testReadyToPairRequiresObservedAdvertising() {
        let notAdvertising = HIDConnectionSnapshotV1(
            sequence: 1,
            connectionEpoch: 1,
            databaseGeneration: 1,
            managerState: .poweredOn,
            databasePhase: .ready,
            databaseOrigin: .installed,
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

        let session = RemoteSession(snapshot: notAdvertising, hadConnectedBefore: false)
        XCTAssertEqual(session.kind, .preparing)
        XCTAssertEqual(session.title, "Preparing remote")
        XCTAssertFalse(session.detail.localizedCaseInsensitiveContains("ready"))
    }
}

extension HIDConnectionSnapshotV1 {
    static func testSnapshot(
        sequence: UInt64 = 1,
        connectionEpoch: UInt64 = 1,
        databaseGeneration: UInt64 = 1,
        managerState: HIDManagerState = .poweredOn,
        databasePhase: HIDDatabasePhase = .ready,
        targetControl: HIDTargetControl = .active,
        hasActiveCentral: Bool = false,
        activeSubscribedRoles: [HIDReportRole] = [],
        capabilities: [RemoteCapability] = [],
        acceptsUserInput: Bool = false
    ) -> HIDConnectionSnapshotV1 {
        HIDConnectionSnapshotV1(
            sequence: sequence,
            connectionEpoch: connectionEpoch,
            databaseGeneration: databaseGeneration,
            managerState: managerState,
            databasePhase: databasePhase,
            databaseOrigin: databasePhase == .ready ? .installed : .none,
            protocolMode: .report,
            targetControl: targetControl,
            isAdvertising: databasePhase == .ready,
            anonymousCentralCount: hasActiveCentral ? 1 : 0,
            hasActiveCentral: hasActiveCentral,
            activeSubscribedRoles: activeSubscribedRoles,
            baselinePendingRoles: [],
            capabilities: capabilities,
            acceptsUserInput: acceptsUserInput
        )
    }
}
