import XCTest
@testable import DriftRemote

@MainActor
final class HostLinkTests: XCTestCase {
    private let ipad = UUID(), other = UUID()

    private func sighting(_ id: UUID, _ name: String?, connectable: Bool = true, apple: Bool = true) -> HostSighting {
        HostSighting(id: id, name: name, connectable: connectable, manufacturer: apple ? Data([0x4C, 0x00, 0x10]) : nil)
    }

    private func searching(remembered: UUID? = nil, patience: Duration = .seconds(60), retry: Duration = .milliseconds(5)) -> (HostLink, FakeCentral) {
        let central = FakeCentral()
        let link = HostLink(makeCentral: { central }, patience: patience, rescanEvery: .milliseconds(20), retryDelay: { _ in retry })
        link.remembered = remembered
        link.update(present: true, ready: true, acceptedBy: nil)
        central.onPower?(true)
        return (link, central)
    }

    func testOnlyNamedAppleDevicesThatCanBeConnectedToAreOffered() {
        XCTAssertTrue(sighting(ipad, "Sam’s iPad").isOffered)
        XCTAssertTrue(sighting(ipad, "Sam’s iPad", apple: false).isOffered)
        XCTAssertTrue(sighting(ipad, "Bedroom").isOffered, "a renamed iPad")
        XCTAssertFalse(sighting(ipad, nil).isOffered, "a stranger's")
        XCTAssertFalse(sighting(ipad, "Sam’s iPad", connectable: false).isOffered)
        XCTAssertFalse(sighting(ipad, "[TV] Room 12", apple: false).isOffered)
        XCTAssertFalse(sighting(ipad, "Sam’s MacBook Pro").isOffered)
    }

    func testFindingADeviceNeverConnectsToItUntilItIsTapped() {
        let (link, central) = searching()
        central.onSighting?(sighting(ipad, "Sam’s iPad"))
        XCTAssertEqual(link.nearby, [NearbyDevice(id: ipad, name: "Sam’s iPad")])
        XCTAssertEqual(central.opened, [])
        link.choose(ipad)
        XCTAssertEqual(central.opened, [ipad])
        XCTAssertEqual(link.attempt, .trying(ipad))
    }

    func testNothingIsOpenedBeforeTheKeyboardIsPublished() {
        let central = FakeCentral()
        let link = HostLink(makeCentral: { central })
        link.remembered = ipad
        link.update(present: true, ready: false, acceptedBy: nil)
        XCTAssertFalse(central.started)
        link.update(present: true, ready: true, acceptedBy: nil)
        central.onPower?(true)
        XCTAssertEqual(central.opened, [ipad])
    }

    func testALinkAloneIsNotAnAnswer() async throws {
        let (link, central) = searching(patience: .milliseconds(20))
        central.onSighting?(sighting(ipad, "Sam’s iPad"))
        link.choose(ipad)
        central.onOpened?(ipad)
        XCTAssertEqual(link.attempt, .trying(ipad))
        XCTAssertNil(link.remembered)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(link.attempt, .noAnswer(ipad))
        XCTAssertNil(link.remembered)
    }

    func testAcceptanceIsRememberedAndKeepsTheLink() {
        let (link, central) = searching()
        central.onSighting?(sighting(ipad, "Sam’s iPad"))
        link.choose(ipad)
        central.onOpened?(ipad)
        link.update(present: true, ready: true, acceptedBy: ipad)
        XCTAssertEqual(link.remembered, ipad)
        XCTAssertEqual(link.attempt, .none)
        XCTAssertFalse(central.scanning)
        XCTAssertEqual(central.closed, [], "the iPad may be using that link")
        XCTAssertTrue(link.record.acceptedOnOurLink)
        XCTAssertFalse(link.record.acceptedByItself)
    }

    func testADeviceThatConnectedByItselfIsReachedForNextTime() {
        let (link, central) = searching(remembered: other)
        XCTAssertEqual(central.opened, [other])
        link.update(present: true, ready: true, acceptedBy: ipad)
        XCTAssertEqual(link.remembered, ipad)
        XCTAssertEqual(central.closed, [other], "the pending attempt can't take over later")
        XCTAssertTrue(link.record.acceptedByItself)
        link.update(present: true, ready: true, acceptedBy: nil)
        XCTAssertEqual(central.opened, [other, ipad])
    }

    func testADroppedLinkIsTriedAgainOnlyWhileDriftIsWaiting() async throws {
        let (link, central) = searching(remembered: ipad)
        central.onOpened?(ipad)
        central.onEnded?(ipad)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(central.opened, [ipad, ipad])
        link.update(present: false, ready: true, acceptedBy: nil)
        XCTAssertEqual(central.closed, [ipad])
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(central.opened, [ipad, ipad])
    }

    func testLeavingDriftForgetsWhatWasNearby() {
        let (link, central) = searching()
        central.onSighting?(sighting(ipad, "Sam’s iPad"))
        link.choose(ipad)
        link.update(present: false, ready: true, acceptedBy: nil)
        XCTAssertEqual(link.nearby, [])
        XCTAssertEqual(link.attempt, .none)
        XCTAssertFalse(central.scanning)
    }

    func testAnotherDeviceConnectingIsNotTakenForTheOneTapped() {
        let (link, central) = searching()
        link.choose(ipad)
        central.onOpened?(ipad)
        link.update(present: true, ready: true, acceptedBy: other)
        XCTAssertEqual(link.remembered, other)
        XCTAssertEqual(central.closed, [ipad], "or it could take over later")
        XCTAssertFalse(link.record.acceptedOnOurLink)
        XCTAssertTrue(link.record.acceptedByItself)
    }

    func testAnUnknownIdentifierNeverCostsAWorkingLink() {
        let (link, central) = searching()
        central.strangers = [other]
        link.choose(ipad)
        central.onOpened?(ipad)
        link.update(present: true, ready: true, acceptedBy: other)
        XCTAssertEqual(link.remembered, ipad)
        XCTAssertEqual(central.closed, [])
        XCTAssertTrue(link.record.acceptedUnderAnotherIdentifier)
    }

    func testTheDeviceThatTakesOverIsTheOneRemembered() {
        let (link, _) = searching()
        link.update(present: true, ready: true, acceptedBy: ipad)
        link.update(present: true, ready: true, acceptedBy: other)
        XCTAssertEqual(link.remembered, other)
    }

    func testTheRememberedDeviceNeverReplacesOneBeingPaired() {
        let (link, central) = searching(remembered: other)
        link.choose(ipad)
        central.onOpened?(ipad)
        link.update(present: true, ready: false, acceptedBy: nil)
        link.update(present: true, ready: true, acceptedBy: nil)
        XCTAssertEqual(central.opened, [other, ipad])
        XCTAssertEqual(link.attempt, .trying(ipad))
    }

    func testADeviceThatDidNotAnswerIsLeftAloneUntilTappedAgain() async throws {
        let (link, central) = searching(patience: .milliseconds(20))
        link.choose(ipad)
        central.onOpened?(ipad)
        try await Task.sleep(for: .milliseconds(200))
        central.onEnded?(ipad)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(central.opened, [ipad])
        link.choose(ipad)
        XCTAssertEqual(central.opened, [ipad, ipad])
    }

    func testRetriesWaitLongerEachTimeEvenWhenTheLinkOpensInBetween() async throws {
        let central = FakeCentral()
        var asked: [Int] = []
        let link = HostLink(makeCentral: { central }, retryDelay: { asked.append($0); return .milliseconds(5) })
        link.remembered = ipad
        link.update(present: true, ready: true, acceptedBy: nil)
        central.onPower?(true)
        for _ in 0..<3 {
            central.onOpened?(ipad)
            central.onEnded?(ipad)
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(asked, [1, 2, 3])
    }

    func testALinkNobodyAskedForIsClosedWhenTheIPadDoesNotUseIt() async throws {
        let (link, central) = searching(remembered: ipad, patience: .milliseconds(20), retry: .seconds(60))
        central.onOpened?(ipad)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(central.closed, [ipad])
        XCTAssertEqual(link.attempt, .none, "nobody tapped, so there is nothing to say")
    }

    func testItKeepsLookingSoAnIPadThatWakesUpIsFound() async throws {
        let (link, central) = searching()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertGreaterThan(central.scans, 2)
        link.update(present: false, ready: true, acceptedBy: nil)
    }

    func testAnIPadThatAcceptsBeforeTheLinkIsReportedKeepsIt() {
        let (link, central) = searching(remembered: ipad)
        link.update(present: true, ready: true, acceptedBy: ipad)
        XCTAssertEqual(central.closed, [], "cancelling would end the connection just accepted")
        XCTAssertFalse(link.record.acceptedByItself)
        central.onOpened?(ipad)
        XCTAssertEqual(central.closed, [])
        XCTAssertTrue(link.record.acceptedOnOurLink)
    }

    func testAnUnusedLinkIsStillClosedAfterLeavingAndComingBack() async throws {
        let (link, central) = searching(remembered: ipad, patience: .milliseconds(150), retry: .seconds(60))
        central.onOpened?(ipad)
        link.update(present: false, ready: true, acceptedBy: nil)
        XCTAssertEqual(central.closed, [], "a link that's up stays while Drift is away")
        link.update(present: true, ready: true, acceptedBy: nil)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(central.closed, [ipad])
    }

    func testNoRetryFollowsNoAnswer() async throws {
        let (link, central) = searching(patience: .milliseconds(50), retry: .milliseconds(200))
        link.choose(ipad)
        central.onOpened?(ipad)
        central.onEnded?(ipad)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(link.attempt, .noAnswer(ipad))
        XCTAssertEqual(central.opened, [ipad])
    }

    func testALateEndingAfterReopeningIsRecoveredFrom() async throws {
        let (link, central) = searching()
        link.choose(ipad)
        link.choose(ipad)
        central.onEnded?(ipad)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(central.opened, [ipad, ipad, ipad])
        central.onOpened?(ipad)
        link.update(present: true, ready: true, acceptedBy: ipad)
        XCTAssertTrue(link.record.acceptedOnOurLink)
    }

    func testADeviceIOSNoLongerKnowsSaysSoAtOnce() {
        let (link, central) = searching()
        central.known = false
        link.choose(ipad)
        XCTAssertEqual(link.attempt, .noAnswer(ipad))
    }
}

@MainActor
private final class FakeCentral: CentralLinking {
    var onPower: ((Bool) -> Void)?
    var onSighting: ((HostSighting) -> Void)?
    var onOpened: ((UUID) -> Void)?
    var onEnded: ((UUID) -> Void)?
    var started = false, scanning = false, known = true, scans = 0
    var strangers: Set<UUID> = []
    var opened: [UUID] = [], closed: [UUID] = []

    func start() { started = true }
    func scan() { scanning = true; scans += 1 }
    func stopScanning() { scanning = false }
    func open(_ id: UUID) -> Bool { if known { opened.append(id) }; return known }
    func close(_ id: UUID) { closed.append(id); onEnded?(id) }
    func knows(_ id: UUID) -> Bool { !strangers.contains(id) }
}
