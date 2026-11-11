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

    func testIPhoneKeepsTheButtonRowUnderTheTrackpad() {
        let layout = RemoteLayout(size: CGSize(width: 440, height: 880), idiom: .phone)
        XCTAssertEqual(layout, RemoteLayout(size: CGSize(width: 440, height: 880), idiom: .phone))
        XCTAssertFalse(layout.controlsBeside)
        XCTAssertEqual(layout.maxWidth, 420)
        XCTAssertEqual(layout.buttonDiameter, 64)
        XCTAssertFalse(layout.largeHeader)
        XCTAssertEqual(RemoteLayout(size: CGSize(width: 900, height: 400), idiom: .phone).buttonDiameter, 56, "short window")
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 956, height: 700), idiom: .phone).controlsBeside, "phone landscape")
    }

    func testIPadPortraitGetsLargerButtonsBelowTheTrackpad() {
        let layout = RemoteLayout(size: CGSize(width: 1032, height: 1300), idiom: .pad)
        XCTAssertFalse(layout.controlsBeside)
        XCTAssertEqual(layout.maxWidth, 880)
        XCTAssertEqual(layout.buttonDiameter, 88)
        XCTAssertTrue(layout.largeHeader, "the status line and help button grow with the buttons")
        XCTAssertEqual(layout.iconSize, 30)
    }

    func testIPadLandscapePutsTheButtonsBesideATallerTrackpad() {
        let layout = RemoteLayout(size: CGSize(width: 1376, height: 960), idiom: .pad)
        XCTAssertTrue(layout.controlsBeside)
        XCTAssertEqual(layout.maxWidth, 1240, "13-inch landscape")
        XCTAssertEqual(RemoteLayout(size: CGSize(width: 1194, height: 780), idiom: .pad).maxWidth, 1066, "11-inch landscape")
    }

    func testCrampedIPadWindowsFallBackToTheIPhoneArrangement() {
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 700, height: 600), idiom: .pad).controlsBeside, "Split View")
        XCTAssertEqual(RemoteLayout(size: CGSize(width: 1376, height: 500), idiom: .pad).buttonDiameter, 56, "short")
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 1376, height: 500), idiom: .pad).controlsBeside)
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 1376, height: 500), idiom: .pad).largeHeader)
    }
}
