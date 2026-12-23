import OuroHX
import XCTest
@testable import DriftRemote

/// Where the remote's parts go on an iPhone Duo. The sizes are the Duo's own, in points: the cover screen is
/// 466 x 678 and the inner screen 669 x 951 (1398 x 2034 and 2007 x 2853 pixels at 3x), less the safe areas.
final class FoldRemoteArrangementTests: XCTestCase {
    private let wide = CGSize(width: 951, height: 620)
    private let tall = CGSize(width: 669, height: 860)
    private let cover = CGSize(width: 466, height: 590)

    private func verticalFold(in size: CGSize, active: Bool = false) -> [OuroFoldRegion] {
        [OuroFoldRegion(frame: CGRect(x: size.width / 2, y: 0, width: 0, height: size.height), isActive: active)]
    }

    private func horizontalFold(in size: CGSize, active: Bool = false) -> [OuroFoldRegion] {
        [OuroFoldRegion(frame: CGRect(x: 0, y: size.height / 2, width: size.width, height: 0), isActive: active)]
    }

    private func arrangement(_ size: CGSize, hinge: OuroHinge, regions: [OuroFoldRegion] = []) -> FoldRemoteArrangement {
        let posture = OuroFoldPosture.resolve(size: size, hinge: hinge, regions: regions)
        return FoldRemoteArrangement.resolve(size: size, posture: posture, hinge: hinge)
    }

    func testAnOrdinaryIPhoneKeepsTheOneRemote() {
        XCTAssertEqual(arrangement(CGSize(width: 440, height: 880), hinge: .none), .column(fills: false))
        XCTAssertEqual(arrangement(CGSize(width: 956, height: 400), hinge: .none), .column(fills: false), "sideways")
        XCTAssertFalse(arrangement(CGSize(width: 440, height: 880), hinge: .none).hasPanes)
    }

    func testFoldedShutTheCoverScreenIsOneRemoteThatFillsIt() {
        XCTAssertEqual(arrangement(cover, hinge: .closed), .column(fills: true))
        XCTAssertEqual(RemoteLayout(size: cover, idiom: .phone, fills: true).maxWidth, 466, "the cover screen has no spare width to leave")
        XCTAssertEqual(RemoteLayout(size: cover, idiom: .phone, fills: true).buttonDiameter, 56)
        XCTAssertEqual(RemoteLayout(size: cover, idiom: .phone).maxWidth, 420, "an ordinary iPhone is unchanged")
    }

    func testOpenWideThePagesSitEitherSideOfTheFold() throws {
        guard case let .book(leading, fold, trailing) = arrangement(wide, hinge: .fullyOpen, regions: verticalFold(in: wide)) else {
            return XCTFail("open wide, the Duo is a book")
        }
        XCTAssertEqual(leading, CGRect(x: 0, y: 0, width: 451.5, height: 620))
        XCTAssertEqual(fold, CGRect(x: 451.5, y: 0, width: 48, height: 620))
        XCTAssertEqual(trailing, CGRect(x: 499.5, y: 0, width: 451.5, height: 620))
        XCTAssertTrue(arrangement(wide, hinge: .fullyOpen, regions: verticalFold(in: wide)).hasPanes)
    }

    func testTheBookHeldHalfOpenIsStillABook() {
        let flat = arrangement(wide, hinge: .fullyOpen, regions: verticalFold(in: wide))
        XCTAssertEqual(arrangement(wide, hinge: .partiallyOpen(angleDegrees: 100), regions: verticalFold(in: wide)), flat)
        XCTAssertEqual(arrangement(wide, hinge: .partiallyOpen(angleDegrees: 30), regions: verticalFold(in: wide)), flat)
    }

    func testStoodOnATableTheHalvesSitAboveAndBelowTheFold() {
        guard case let .tabletop(upper, fold, lower) = arrangement(tall, hinge: .partiallyOpen(angleDegrees: 100), regions: horizontalFold(in: tall)) else {
            return XCTFail("half open and tall, the Duo stands like a small laptop")
        }
        XCTAssertEqual(upper, CGRect(x: 0, y: 0, width: 669, height: 406))
        XCTAssertEqual(fold, CGRect(x: 0, y: 406, width: 669, height: 48))
        XCTAssertEqual(lower, CGRect(x: 0, y: 454, width: 669, height: 406))
    }

    /// Ouro HX 1.13 leaves a tall, flat Duo as one page, which would put the trackpad across the crease.
    func testOpenFlatAndTallStillSplitsAtTheFold() {
        let stood = arrangement(tall, hinge: .partiallyOpen(angleDegrees: 100), regions: horizontalFold(in: tall))
        XCTAssertEqual(arrangement(tall, hinge: .fullyOpen, regions: horizontalFold(in: tall)), stood)
        XCTAssertEqual(arrangement(tall, hinge: .fullyOpen), stood, "with no region reported, the Duo folds at its middle")
        XCTAssertEqual(arrangement(tall, hinge: .partiallyOpen(angleDegrees: 40)), stood, "barely open is still two halves")
    }

    func testAScreenTooShortForTwoHalvesStaysOneRemote() {
        XCTAssertEqual(arrangement(CGSize(width: 669, height: 500), hinge: .fullyOpen), .column(fills: false))
    }

    func testTheHalvesGiveTheirWholeWidthToTheRemote() {
        let lower = RemoteLayout(size: CGSize(width: 669, height: 406), idiom: .phone, fills: true)
        XCTAssertEqual(lower.maxWidth, 669)
        XCTAssertFalse(lower.controlsBeside)
        XCTAssertEqual(lower.buttonDiameter, 56, "a half is short, so it takes the short remote's buttons")
    }
}
