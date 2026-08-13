import XCTest
@testable import DriftRemote

final class RemoteSessionTests: XCTestCase {
    func testCapabilityFixtures() {
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseOnly")?.capabilities, [.pointer, .click])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseKeyboard")?.capabilities, [.pointer, .click, .back])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedMouseConsumer")?.capabilities, [.pointer, .click, .home, .playPause])
        XCTAssertEqual(RemoteSession.fixture(named: "connectedBoot")?.capabilities, [.pointer, .click, .back])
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
        XCTAssertEqual(RemoteSession.connected(keyboard: false, consumer: false, mode: .report).capabilities, [.pointer, .click])
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: false, mode: .report).capabilities, [.pointer, .click, .back])
        XCTAssertEqual(RemoteSession.connected(keyboard: false, consumer: true, mode: .report).capabilities, [.pointer, .click, .home, .playPause])
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: true, mode: .report).capabilities, Set(RemoteCapability.allCases))
        XCTAssertEqual(RemoteSession.connected(keyboard: true, consumer: true, mode: .boot).capabilities, [.pointer, .click, .back])
    }

    func testCandidateAvailabilityExplainsFailure() throws {
        let mouseOnly = try XCTUnwrap(RemoteSession.fixture(named: "connectedMouseOnly"))
        XCTAssertEqual(mouseOnly.availability(for: .back), .unavailableDevice)
        let boot = try XCTUnwrap(RemoteSession.fixture(named: "connectedBoot"))
        XCTAssertEqual(boot.availability(for: .playPause), .unavailableBoot)
        XCTAssertEqual(boot.availability(for: .home), .unavailableBoot)
        XCTAssertEqual(boot.availability(for: .click), .available)
    }
}
