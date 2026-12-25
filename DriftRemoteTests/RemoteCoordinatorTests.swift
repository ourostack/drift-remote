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
        XCTAssertEqual(haptics, [.connected, .dragBegan])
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
        XCTAssertEqual(haptics, [.connected, .warning])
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
        let fake = FakePeripheralController(), link = FakeHostLink()
        var made = 0
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend(storage: [
                "drift.onboardingCompleted": true, "drift.hadConnectedBefore": true
            ])),
            fixtureName: nil,
            peripheralFactory: { made += 1; return fake },
            hostLink: link,
            haptic: { _ in }
        )
        XCTAssertEqual(made, 0, "build 8 crashed here, before anything was on screen")
        coordinator.scenePhaseChanged(.background)
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(made, 0)
        XCTAssertFalse(link.updates.contains { $0.present })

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
        XCTAssertEqual(coordinator.session.kind, .permissionPrimer)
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

    func testTheDeviceThatAcceptedDriftIsSavedAndReachedForNextTime() {
        let device = UUID(), sam = NearbyDevice(id: UUID(), name: "Sam’s iPad"), phone = NearbyDevice(id: UUID(), name: "Alex’s iPhone")
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let fake = FakePeripheralController(), link = FakeHostLink()
        let coordinator = RemoteCoordinator(preferences: DriftPreferences(backend: backend), fixtureName: nil,
                                            peripheralFactory: { fake }, hostLink: link, haptic: { _ in })
        coordinator.scenePhaseChanged(.active)
        fake.emit(.testSnapshot())
        XCTAssertEqual(link.updates.last, .init(present: true, ready: true, central: nil))
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(link.updates.last?.present, true, "a pairing alert must not end the pairing")
        coordinator.scenePhaseChanged(.background)
        XCTAssertEqual(link.updates.last?.present, false)
        coordinator.scenePhaseChanged(.active)
        fake.emit(.testSnapshot())

        link.nearby = [phone, sam]
        link.onChange?()
        XCTAssertEqual(coordinator.nearby, [sam], "a phone is no iPad to tap")
        XCTAssertEqual(coordinator.setupTitle, "Tap your iPad")
        coordinator.connect(to: sam)
        XCTAssertEqual(link.chosen, [sam.id])

        fake.activeCentral = device
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        XCTAssertEqual(link.updates.last?.central, device)
        XCTAssertFalse(coordinator.offersDevices)
        link.remembered = device
        link.onChange?()
        XCTAssertEqual(DriftPreferences(backend: backend).lastDevice, device)

        let next = FakeHostLink()
        _ = RemoteCoordinator(preferences: DriftPreferences(backend: backend), fixtureName: nil,
                              peripheralFactory: { FakePeripheralController() }, hostLink: next, haptic: { _ in })
        XCTAssertEqual(next.remembered, device)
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

        for action in [RemoteAction.click, .key(.back), .key(.home), .key(.playPause)] { coordinator.perform(action) }
        XCTAssertEqual(fake.actions, [.click, .key(.back), .key(.home), .key(.playPause)])
        XCTAssertEqual(haptics, [.connected, .accepted(.click), .accepted(.key(.back)), .accepted(.key(.home)), .accepted(.key(.playPause))])

        fake.acceptsActions = false
        coordinator.perform(.click)
        XCTAssertEqual(haptics.last, .warning)
        XCTAssertTrue(fake.sendMotion(x: 1, y: 1))
        fake.stop()
    }

    func testUnavailableInputWarns() {
        var haptics: [RemoteHapticEvent] = []
        let unavailable = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "readyToPair",
            haptic: { haptics.append($0) }
        )
        unavailable.perform(.click)
        unavailable.unavailableTrackpadTap()
        XCTAssertEqual(haptics, [.warning, .warning])
    }

    func testDefaultWarningHapticPathIsSafe() {
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend()),
            fixtureName: "readyToPair"
        )
        coordinator.perform(.click)
    }

    func testSupportDetailsSayTypeWasUsedAndNeverWhatWasTyped() throws {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 7)
        XCTAssertFalse(coordinator.supportDetails().typeUsed)
        coordinator.beginTyping()
        coordinator.type("moonstruck")
        let details = coordinator.supportDetails()
        XCTAssertTrue(details.typeUsed)
        XCTAssertEqual(details.snapshot.connectionEpoch, 7)
        let sent = String(decoding: try details.canonicalJSONData(), as: UTF8.self)
        XCTAssertFalse(sent.contains("moonstruck"))
    }

    // MARK: Typing

    private func typed(_ text: String) -> [HIDPress] { text.compactMap(KeyStroke.press) }

    func testTypingSendsOneKeyAtATimeInOrder() {
        let fake = FakePeripheralController()
        fake.finishesAtOnce = false
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        coordinator.beginTyping()
        coordinator.type("Moon")
        XCTAssertEqual(fake.presses, typed("M"), "the rest wait")
        fake.finish()
        XCTAssertEqual(fake.presses, typed("Mo"))
        fake.acceptsActions = false
        fake.finish()
        fake.acceptsActions = true
        fake.finish()
        fake.finish()
        XCTAssertEqual(fake.presses, typed("Moon"), "a refused key goes again, once")
        XCTAssertEqual(coordinator.typing?.line, "Moon")
    }

    func testReturnSendsAndClosesAndWhatWasTypedStillArrives() {
        let fake = FakePeripheralController()
        fake.finishesAtOnce = false
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        coordinator.beginTyping()
        coordinator.type("ab\ncd")
        XCTAssertNil(coordinator.typing)
        for _ in 0..<6 { fake.finish() }
        XCTAssertEqual(fake.presses, typed("ab") + [KeyStroke.returnKey])
        XCTAssertNil(coordinator.notice)
    }

    func testDeleteGoesEvenWhenTheLineIsEmptyAndUnsendableCharactersAreRefused() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        coordinator.beginTyping()
        coordinator.deleteBackward()
        coordinator.type("caf\u{e9}")
        XCTAssertEqual(fake.presses, [KeyStroke.deleteBackward] + typed("caf"))
        XCTAssertEqual(coordinator.typing, .init(line: "caf", refused: "\u{e9}"))
        coordinator.type("e")
        XCTAssertNil(coordinator.typing?.refused)
        coordinator.deleteBackward()
        XCTAssertEqual(coordinator.typing?.line, "caf")
    }

    func testAnotherConnectionNeverGetsKeysMeantForTheLast() {
        for change in ["reconnected", "lost", "left"] {
            let fake = FakePeripheralController()
            fake.finishesAtOnce = false
            let coordinator = makeCoordinator(fake: fake)
            fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 1)
            coordinator.beginTyping()
            coordinator.type("secret")
            switch change {
            case "reconnected": fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 2)
            case "lost": fake.emit(.testSnapshot())
            default: coordinator.scenePhaseChanged(.inactive)
            }
            XCTAssertNil(coordinator.typing, change)
            XCTAssertEqual(coordinator.notice, .typingStopped, change)
            fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 3)
            for _ in 0..<8 { fake.finish() }
            XCTAssertEqual(fake.presses, typed("s"), change)
        }
    }

    // MARK: Volume

    func testHeldVolumeWaitsForEachPressAndStopsWithTheConnection() {
        let fake = FakePeripheralController()
        fake.finishesAtOnce = false
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        coordinator.beginVolume(.volumeUp)
        coordinator.repeatVolume(.volumeUp)
        XCTAssertEqual(fake.presses, [RemoteKey.volumeUp.press], "the first is still down")
        fake.finish()
        coordinator.repeatVolume(.volumeUp)
        XCTAssertEqual(fake.presses.count, 2)
        coordinator.endVolume()
        fake.finish()
        fake.emit(.testSnapshot())
        coordinator.repeatVolume(.volumeUp)
        XCTAssertEqual(fake.presses.count, 2)
    }

    func testTheTVVolumeNoteShowsOncePerConnection() {
        let fake = FakePeripheralController()
        let coordinator = makeCoordinator(fake: fake)
        fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 1)
        coordinator.beginVolume(.volumeDown)
        coordinator.endVolume()
        XCTAssertEqual(coordinator.notice, .volumeMayBelongToTheTV)
        coordinator.beginTyping()
        coordinator.type("a")
        coordinator.scenePhaseChanged(.inactive)
        XCTAssertEqual(coordinator.notice, .typingStopped)
        coordinator.scenePhaseChanged(.active)
        fake.emitConnected(capabilities: RemoteCapability.allCases, connectionEpoch: 1)
        coordinator.beginVolume(.volumeDown)
        coordinator.endVolume()
        XCTAssertEqual(coordinator.notice, .typingStopped, "said once already on this connection")
    }

    // MARK: Night

    func testThePhoneGoesDarkWhenLeftAloneButNotWhileTypingReadingHelpOrWithVoiceOver() {
        var time = Date(timeIntervalSince1970: 0)
        var voiceOver = false
        let fake = FakePeripheralController()
        let coordinator = RemoteCoordinator(
            preferences: DriftPreferences(backend: MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])),
            fixtureName: nil, peripheralFactory: { fake }, haptic: { _ in }, now: { time }, screenReaderRunning: { voiceOver }
        )
        coordinator.viewAppeared()
        coordinator.scenePhaseChanged(.active)
        func waitAMinute() -> Bool {
            time += 60
            coordinator.updateNight()
            return coordinator.isDark
        }
        XCTAssertFalse(waitAMinute(), "the setup steps stay lit")
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        XCTAssertTrue(waitAMinute())
        fake.emit(.testSnapshot())
        XCTAssertTrue(coordinator.isDark, "losing the iPad at night doesn't light the room")
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        coordinator.touched()
        XCTAssertFalse(coordinator.isDark)

        coordinator.beginTyping()
        XCTAssertFalse(waitAMinute())
        coordinator.endTyping()
        coordinator.helpShown = true
        XCTAssertFalse(waitAMinute())
        coordinator.helpShown = false
        voiceOver = true
        XCTAssertFalse(waitAMinute())
        voiceOver = false
        XCTAssertTrue(waitAMinute())
    }

    func testGesturesAreShownUntilTheyAreUsedOnce() {
        let backend = MemoryPreferenceBackend(storage: ["drift.onboardingCompleted": true])
        let fake = FakePeripheralController()
        let coordinator = RemoteCoordinator(preferences: DriftPreferences(backend: backend), fixtureName: nil, peripheralFactory: { fake }, haptic: { _ in })
        coordinator.scenePhaseChanged(.active)
        fake.emitConnected(capabilities: RemoteCapability.allCases)
        XCTAssertFalse(coordinator.gesturesLearned)
        coordinator.sendMotion(CGVector(dx: 4, dy: 0))
        XCTAssertTrue(coordinator.gesturesLearned)
        XCTAssertTrue(DriftPreferences(backend: backend).gesturesLearned)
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
private final class FakeHostLink: HostLinking {
    struct Update: Equatable { let present: Bool, ready: Bool, central: UUID? }
    var onChange: (() -> Void)?
    var nearby: [NearbyDevice] = []
    var attempt: HostAttempt = .none
    var record = HostLinkRecord()
    var remembered: UUID?
    var updates: [Update] = [], chosen: [UUID] = []
    func update(present: Bool, ready: Bool, acceptedBy device: UUID?) { updates.append(.init(present: present, ready: ready, central: device)) }
    func choose(_ id: UUID) { chosen.append(id) }
    func stop() {}
}

@MainActor
private final class FakePeripheralController: HIDPeripheralControlling {
    var activeCentral: UUID?
    weak var delegate: HIDPeripheralControllerDelegate?
    var latestSnapshot = HIDConnectionSnapshotV1.testSnapshot(databasePhase: .absent)
    var diagnosticJournal: [HIDDiagnosticEntry] = []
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

    func start() { startCount += 1 }
    func stop() { dragActive = false }
    func sendMotion(x: Int8, y: Int8) -> Bool { true }
    func sendScroll(detents: Int8) -> Bool { scrollDetents.append(detents); return true }
    func sendClick() -> Bool { actions.append(.click); return acceptsActions }
    var presses: [HIDPress] = []
    /// False leaves each key down until `finish`, as iOS does for a moment.
    var finishesAtOnce = true
    var isIdle = true
    func send(_ press: HIDPress) -> Bool {
        if let key = RemoteKey.allCases.first(where: { $0.press == press }) { actions.append(.key(key)) }
        guard acceptsActions else { return false }
        presses.append(press)
        isIdle = false
        if finishesAtOnce { finish() }
        return true
    }
    func finish() {
        isIdle = true
        delegate?.peripheralControllerDidBecomeIdle(self)
    }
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
