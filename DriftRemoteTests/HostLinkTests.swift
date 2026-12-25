import XCTest
@testable import DriftRemote

@MainActor
final class HostLinkTests: XCTestCase {
    private let ipad = UUID(), other = UUID()

    private func sighting(_ id: UUID, _ name: String?, connectable: Bool = true, apple: Bool = true) -> HostSighting {
        HostSighting(id: id, name: name, connectable: connectable, manufacturer: apple ? Data([0x4C, 0x00, 0x10]) : nil)
    }

    private func searching(remembered: UUID? = nil, patience: Duration = .seconds(60)) -> (HostLink, FakeCentral) {
        let central = FakeCentral()
        let link = HostLink(makeCentral: { central }, patience: patience, retryDelay: { _ in .milliseconds(5) })
        link.remembered = remembered
        link.update(active: true, ready: true, acceptedBy: nil)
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
        link.update(active: true, ready: false, acceptedBy: nil)
        XCTAssertFalse(central.started)
        link.update(active: true, ready: true, acceptedBy: nil)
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
        link.update(active: true, ready: true, acceptedBy: ipad)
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
        link.update(active: true, ready: true, acceptedBy: ipad)
        XCTAssertEqual(link.remembered, ipad)
        XCTAssertEqual(central.closed, [other], "the pending attempt can't take over later")
        XCTAssertTrue(link.record.acceptedByItself)
        link.update(active: true, ready: true, acceptedBy: nil)
        XCTAssertEqual(central.opened, [other, ipad])
    }

    func testADroppedLinkIsTriedAgainOnlyWhileDriftIsWaiting() async throws {
        let (link, central) = searching(remembered: ipad)
        central.onOpened?(ipad)
        central.onEnded?(ipad)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(central.opened, [ipad, ipad])
        link.update(active: false, ready: true, acceptedBy: nil)
        XCTAssertEqual(central.closed, [ipad])
        central.onEnded?(ipad)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(central.opened, [ipad, ipad])
    }

    func testLeavingDriftForgetsWhatWasNearby() {
        let (link, central) = searching()
        central.onSighting?(sighting(ipad, "Sam’s iPad"))
        link.choose(ipad)
        link.update(active: false, ready: true, acceptedBy: nil)
        XCTAssertEqual(link.nearby, [])
        XCTAssertEqual(link.attempt, .none)
        XCTAssertFalse(central.scanning)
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
    var started = false, scanning = false, known = true
    var opened: [UUID] = [], closed: [UUID] = []

    func start() { started = true }
    func scan() { scanning = true }
    func stopScanning() { scanning = false }
    func open(_ id: UUID) -> Bool { if known { opened.append(id) }; return known }
    func close(_ id: UUID) { closed.append(id) }
}
