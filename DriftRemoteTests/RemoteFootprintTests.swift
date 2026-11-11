import XCTest
@testable import DriftRemote

final class RemoteFootprintTests: XCTestCase {
    func testIPhoneKeepsAHandSizedRemote() {
        XCTAssertEqual(RemoteFootprint.maxWidth(in: 440, idiom: .phone), 420)
        XCTAssertEqual(RemoteFootprint.maxWidth(in: 956, idiom: .phone), 420)
    }

    func testIPadGivesTheTrackpadTheScreen() {
        XCTAssertEqual(RemoteFootprint.maxWidth(in: 1032, idiom: .pad), 880, "13-inch portrait")
        XCTAssertEqual(RemoteFootprint.maxWidth(in: 834, idiom: .pad), 706, "11-inch portrait")
        XCTAssertEqual(RemoteFootprint.maxWidth(in: 1376, idiom: .pad), 880, "13-inch landscape")
    }

    func testNarrowIPadWindowsNeverShrinkBelowTheIPhoneRemote() {
        XCTAssertEqual(RemoteFootprint.maxWidth(in: 375, idiom: .pad), 420)
    }
}
