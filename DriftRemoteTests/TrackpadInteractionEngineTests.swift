import CoreGraphics
import XCTest
@testable import DriftRemote

final class TrackpadInteractionEngineTests: XCTestCase {
    func testMovementWaitsThroughExactThresholdThenBecomesOrdinaryMotion() {
        var engine = TrackpadInteractionEngine()
        engine.begin(at: .zero)
        XCTAssertEqual(engine.move(to: CGPoint(x: 4.8, y: 6.4)), [])
        XCTAssertEqual(engine.hold(elapsed: 0.399), [])
        XCTAssertEqual(engine.move(to: CGPoint(x: 8.01, y: 0)), [.motion(CGVector(dx: 8.01, dy: 0))])
        XCTAssertEqual(engine.move(to: CGPoint(x: 8.01, y: 0)), [])
        XCTAssertEqual(engine.hold(elapsed: 0.4), [])
        XCTAssertEqual(engine.move(to: CGPoint(x: 10.01, y: 2)), [.motion(CGVector(dx: 2, dy: 2))])
        XCTAssertEqual(engine.end(elapsed: 0.2), [])
    }

    func testEuclideanTravelNotAxisTravelCancelsHold() {
        var engine = TrackpadInteractionEngine()
        engine.begin(at: .zero)
        XCTAssertEqual(engine.move(to: CGPoint(x: 6, y: 6)), [.motion(CGVector(dx: 6, dy: 6))])
        XCTAssertEqual(engine.hold(elapsed: 1), [])
    }

    func testHoldAtBoundaryBeginsAcceptedDragAndHoldsButtonThroughMotion() {
        var engine = TrackpadInteractionEngine()
        engine.begin(at: .zero)
        XCTAssertEqual(engine.move(to: CGPoint(x: 8, y: 0)), [])
        XCTAssertEqual(engine.hold(elapsed: 0.4), [.beginDrag])
        XCTAssertEqual(engine.hold(elapsed: 1), [])
        XCTAssertEqual(engine.move(to: CGPoint(x: 8, y: 0)), [])
        engine.resolveDragStart(accepted: true)
        XCTAssertEqual(engine.move(to: CGPoint(x: 11, y: -2)), [.dragMotion(CGVector(dx: 3, dy: -2))])
        XCTAssertEqual(engine.end(elapsed: 0.8), [.endDrag])
        XCTAssertEqual(engine.end(elapsed: 1), [])
    }

    func testRejectedDragConsumesHoldThenFallsBackToOrdinaryMotion() {
        var engine = TrackpadInteractionEngine()
        engine.begin(at: CGPoint(x: 2, y: 2))
        XCTAssertEqual(engine.hold(elapsed: 0.4), [.beginDrag])
        engine.resolveDragStart(accepted: false)
        XCTAssertEqual(engine.move(to: CGPoint(x: 3, y: 4)), [.motion(CGVector(dx: 1, dy: 2))])
        XCTAssertEqual(engine.end(elapsed: 0.5), [])
    }

    func testTapAndStationaryReleaseBoundaries() {
        var engine = TrackpadInteractionEngine()
        engine.begin(at: .zero)
        XCTAssertEqual(engine.end(elapsed: 0.35), [.click])
        engine.begin(at: .zero)
        XCTAssertEqual(engine.end(elapsed: 0.350_001), [])
    }

    func testCancellationReleasesOnlyAnAcceptedDrag() {
        var engine = TrackpadInteractionEngine()
        engine.begin(at: .zero)
        XCTAssertEqual(engine.hold(elapsed: 0.4), [.beginDrag])
        engine.resolveDragStart(accepted: true)
        XCTAssertEqual(engine.cancel(), [.endDrag])
        XCTAssertEqual(engine.cancel(), [])

        engine.begin(at: .zero)
        XCTAssertEqual(engine.move(to: CGPoint(x: 9, y: 0)), [.motion(CGVector(dx: 9, dy: 0))])
        XCTAssertEqual(engine.cancel(), [])
    }

    func testOutOfOrderEventsAreNoOpsAndBeginResetsPriorState() {
        var engine = TrackpadInteractionEngine()
        XCTAssertEqual(engine.move(to: CGPoint(x: 1, y: 1)), [])
        XCTAssertEqual(engine.hold(elapsed: 1), [])
        engine.resolveDragStart(accepted: true)
        XCTAssertEqual(engine.end(elapsed: 0.1), [])

        engine.begin(at: .zero)
        _ = engine.move(to: CGPoint(x: 20, y: 0))
        engine.begin(at: CGPoint(x: 100, y: 100))
        XCTAssertEqual(engine.move(to: CGPoint(x: 101, y: 101)), [])
        XCTAssertEqual(engine.end(elapsed: 0.1), [.click])
    }
}
