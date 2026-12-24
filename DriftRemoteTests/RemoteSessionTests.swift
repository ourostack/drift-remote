import XCTest
@testable import DriftRemote

final class RemoteSessionTests: XCTestCase {
    func testCapabilityFixtures() {
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseOnly")?.capabilities, [.pointer, .click, .drag, .scroll])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseKeyboard")?.capabilities, [.pointer, .click, .drag, .scroll, .back, .type])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseConsumer")?.capabilities, [.pointer, .click, .drag, .scroll, .home, .playPause, .volume, .screenOff, .showKeyboard])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedBoot")?.capabilities, [.pointer, .click, .drag, .back, .type])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedBoot")?.protocolMode, .boot)
    }

    func testWordsNameTheDeviceBeingControlled() {
        let looking = RemoteSession(kind: .looking)
        XCTAssertEqual(looking.title(for: .ipad), "Looking for your iPad")
        XCTAssertEqual(looking.title(for: .iphone), "Looking for your iPhone")
        XCTAssertEqual(RemoteSession(kind: .readyToPair).title(for: .ipad), "Keep this open")
    }

    func testEveryStateSaysSomethingWithoutTheWordsOnlyADeveloperKnows() {
        for kind in SessionKind.allCases {
            let session = RemoteSession(kind: kind)
            let words = session.title(for: .ipad) + " " + session.detail(for: .ipad)
            XCTAssertGreaterThan(words.count, 12, kind.rawValue)
            for jargon in ["target", "HID", "service", "Beta", "peripheral", "TestFlight", "controller"] {
                XCTAssertFalse(words.localizedCaseInsensitiveContains(jargon), "\(kind.rawValue) says \(jargon)")
            }
        }
    }

    func testTheRemoteStaysInPlaceWhileTheConnectionComesAndGoes() {
        let shown = SessionKind.allCases.filter { RemoteSession(kind: $0).showsRemote }
        XCTAssertEqual(Set(shown), [.connected, .looking, .lookingLonger, .targetSleeping, .controllerSuspended])
    }

    func testConnectedCapabilitiesFollowIndependentSubscriptions() {
        XCTAssertEqual(RemoteSession.connected(keyboard: false, consumer: false, mode: .report).capabilities, [.pointer, .click, .drag, .scroll])
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: false, mode: .report).capabilities, [.pointer, .click, .drag, .scroll, .back, .type])
        XCTAssertEqual(RemoteSession.connected(keyboard: false, consumer: true, mode: .report).capabilities, [.pointer, .click, .drag, .scroll, .home, .playPause, .volume, .screenOff, .showKeyboard])
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: true, mode: .report).capabilities, Set(RemoteCapability.allCases))
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: true, mode: .boot).capabilities, [.pointer, .click, .drag, .back, .type])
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
            capabilities: [.pointer, .click, .drag, .scroll, .back, .type],
            acceptsUserInput: true
        )
        let connected = RemoteSession(snapshot: snapshot, hadConnectedBefore: false)
        XCTAssertEqual(connected.kind, .connected)
        XCTAssertEqual(connected.capabilities, [.pointer, .click, .drag, .scroll, .back, .type])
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
            RemoteSession(snapshot: .testSnapshot(managerState: .unknown), hadConnectedBefore: false).kind,
            .preparing
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(managerState: .resetting), hadConnectedBefore: false).kind,
            .resetting
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(databasePhase: .rejected), hadConnectedBefore: true).kind,
            .hidServiceRejected
        )
        XCTAssertEqual(
            RemoteSession(snapshot: .testSnapshot(databasePhase: .installing), hadConnectedBefore: false).kind,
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
        XCTAssertEqual(RemoteSession(snapshot: notAdvertising, hadConnectedBefore: true).kind, .looking)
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
