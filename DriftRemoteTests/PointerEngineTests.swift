import CoreGraphics
import XCTest
@testable import DriftRemote

final class PointerEngineTests: XCTestCase {
    func testScaleRetainsResidualTowardZero() {
        var engine = PointerEngine()
        XCTAssertEqual(engine.packets(for: CGVector(dx: 1, dy: 0)), [PointerPacket(x: 1, y: 0)])
        XCTAssertEqual(engine.packets(for: CGVector(dx: 1, dy: 0)), [PointerPacket(x: 1, y: 0)])
        XCTAssertEqual(engine.packets(for: CGVector(dx: 1, dy: 0)), [PointerPacket(x: 2, y: 0)])
        XCTAssertEqual(engine.residualX, 0.2, accuracy: 0.0001)
    }

    func testLargePositiveAndMixedAxisMovementSplitsDeterministically() {
        var engine = PointerEngine(scale: 1)
        XCTAssertEqual(
            engine.packets(for: CGVector(dx: 300, dy: 100)),
            [PointerPacket(x: 127, y: 100), PointerPacket(x: 127, y: 0), PointerPacket(x: 46, y: 0)]
        )
    }

    func testLargeNegativeMovementSplitsDeterministically() {
        var engine = PointerEngine(scale: 1)
        XCTAssertEqual(
            engine.packets(for: CGVector(dx: -300, dy: 200)),
            [PointerPacket(x: -127, y: 127), PointerPacket(x: -127, y: 73), PointerPacket(x: -46, y: 0)]
        )
    }

    func testGestureClassifiesTapLongTouchAndDrag() {
        XCTAssertEqual(GestureClassifier.classify(maximumTravel: 8, elapsed: 0.35), .tap)
        XCTAssertEqual(GestureClassifier.classify(maximumTravel: 8, elapsed: 0.351), .stationary)
        XCTAssertEqual(GestureClassifier.classify(maximumTravel: 8.01, elapsed: 0.1), .drag)
    }
}
