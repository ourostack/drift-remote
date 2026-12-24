import CoreGraphics
import OuroHX
import XCTest
@testable import DriftRemote

@MainActor
final class RemoteLayoutTests: XCTestCase {
    func testButtonsAreNeverSmallerThanAThumbInTheDarkNeeds() {
        // An SE to a 13-inch iPad, both ways up, the Duo's cover, and its panes.
        let screens: [(CGFloat, CGFloat)] = [(375, 647), (647, 355), (402, 778), (778, 381), (440, 860), (860, 419),
                                             (1024, 1322), (1366, 980), (744, 1089), (466, 640), (640, 466), (620, 430)]
        for (width, height) in screens {
            let layout = RemoteLayout(size: CGSize(width: width, height: height))
            XCTAssertGreaterThanOrEqual(layout.topRow, 60, "\(width)x\(height)")
            XCTAssertGreaterThanOrEqual(layout.bottomRow, layout.topRow, "\(width)x\(height)")
            let buttons = (layout.beside ? layout.panelWidth : min(width - 32, layout.maxWidth)) - ControlPad.gap * 2
            XCTAssertGreaterThanOrEqual(buttons / 3.3, 60, "\(width)x\(height)")
        }
    }

    func testButtonsStandBesideTheTrackpadOnlyWhereItIsWide() {
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 402, height: 778)).beside)
        XCTAssertTrue(RemoteLayout(size: CGSize(width: 778, height: 381)).beside)
        XCTAssertTrue(RemoteLayout(size: CGSize(width: 1366, height: 980)).beside)
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 500, height: 400)).beside, "a narrow iPad window")
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 778, height: 200), typing: true).beside, "the keyboard needs the width")
    }

    func testTheTrackpadGivesWayOnlyWhenTheKeyboardLeavesNoRoom() {
        XCTAssertTrue(RemoteLayout(size: CGSize(width: 402, height: 440), typing: true).showsTrackpad)
        XCTAssertFalse(RemoteLayout(size: CGSize(width: 778, height: 170), typing: true).showsTrackpad)
        XCTAssertTrue(RemoteLayout(size: CGSize(width: 647, height: 240)).showsTrackpad)
    }

    /// Issue 20: the Duo open flat and tall reports its fold inactive, and still nothing may lie on it.
    func testAFlatFoldStillPartsTheRemote() throws {
        let size = CGSize(width: 660, height: 940)
        let fold = OuroFoldRegion(frame: CGRect(x: 0, y: 462, width: 660, height: 16), isActive: false)
        let posture = OuroFoldPosture.resolve(size: size, hinge: .fullyOpen, regions: [fold], rules: RemoteLayout.foldRules)
        let split = try XCTUnwrap(posture.tabletop)
        XCTAssertLessThanOrEqual(split.first.maxY, fold.frame.minY)
        XCTAssertGreaterThanOrEqual(split.second.minY, fold.frame.maxY)
    }
}
