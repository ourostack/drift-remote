import CoreGraphics
import SwiftUI
import XCTest
@testable import DriftRemote

final class TrackpadSpatialEventAdapterTests: XCTestCase {
    func testSwiftUISpatialKindsAndPhasesMapWithoutGuessing() {
        XCTAssertEqual(TrackpadSpatialInputKind(spatialKind: .touch), .touch)
        XCTAssertEqual(TrackpadSpatialInputKind(spatialKind: .pencil), .pencil)
        XCTAssertEqual(TrackpadSpatialInputKind(spatialKind: .pointer), .pointer)
        XCTAssertEqual(TrackpadSpatialInputPhase(spatialPhase: .active), .active)
        XCTAssertEqual(TrackpadSpatialInputPhase(spatialPhase: .ended), .ended)
        XCTAssertEqual(TrackpadSpatialInputPhase(spatialPhase: .cancelled), .cancelled)
    }

    func testOpaqueIDRemainsStableAcrossActiveUpdatesAndIsReallocatedAfterEnd() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.process([touch("opaque", 0, 0, 0)]), [])
        XCTAssertEqual(adapter.activeTouchCount, 1)
        XCTAssertEqual(adapter.process([touch("opaque", 0.1, 9, 0)]), [.motion(CGVector(dx: 9, dy: 0))])
        XCTAssertEqual(adapter.process([touch("opaque", 0.2, 9, 0, .ended)]), [])
        XCTAssertEqual(adapter.activeTouchCount, 0)

        XCTAssertEqual(adapter.process([touch("opaque", 1, 4, 4)]), [])
        XCTAssertEqual(adapter.process([touch("opaque", 1.1, 4, 4, .ended)]), [.click])
    }

    func testTwoTouchInputRoutesOnlyScrollAndIgnoresPencilAndPointerEvents() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.process([
            touch("one", 0, -1, 0),
            touch("two", 0, 1, 0),
            input("pencil", 0, 30, 30, .pencil),
            input("pointer", 0, 40, 40, .pointer)
        ]), [])
        XCTAssertEqual(adapter.activeTouchCount, 2)
        XCTAssertEqual(adapter.process([
            touch("one", 0.016, -1, 12),
            touch("two", 0.016, 1, 12)
        ]), [.scroll(1)])
    }

    func testUnknownTerminalEventIsIgnoredAndCancellationResetsAcceptedDragExactlyOnce() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.process([touch("unknown", 0, 0, 0, .ended)]), [])
        XCTAssertEqual(adapter.activeTouchCount, 0)
        XCTAssertEqual(adapter.process([touch("finger", 1, 0, 0)]), [])
        XCTAssertEqual(adapter.hold(at: 1.4), [.beginDrag])
        adapter.resolveDragStart(accepted: true)
        XCTAssertEqual(adapter.cancelActiveSequence(), [.endDrag])
        XCTAssertEqual(adapter.cancelActiveSequence(), [])

        XCTAssertEqual(adapter.process([touch("finger", 1.5, 0, 0, .ended)]), [])
        XCTAssertEqual(adapter.activeTouchCount, 0)

        XCTAssertEqual(adapter.process([touch("fresh", 2, 0, 0)]), [])
        XCTAssertEqual(adapter.process([touch("fresh", 2.1, 0, 0, .ended)]), [.click])
    }

    func testCancellationSuppressesContinuingSingleTouchUntilItEnds() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.process([touch("finger", 0, 0, 0)]), [])
        XCTAssertEqual(adapter.cancelActiveSequence(), [])

        XCTAssertEqual(adapter.process([touch("finger", 0.1, 8, 0)]), [])
        XCTAssertEqual(adapter.hold(at: 0.5), [])
        XCTAssertEqual(adapter.process([touch("finger", 0.6, 8, 0, .ended)]), [])
        XCTAssertEqual(adapter.activeTouchCount, 0)

        XCTAssertEqual(adapter.process([touch("finger", 1, 4, 4)]), [])
        XCTAssertEqual(adapter.process([touch("finger", 1.1, 4, 4, .ended)]), [.click])
    }

    func testCancellationSuppressesContinuingTouchPairUntilBothEnd() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.process([
            touch("one", 0, -1, 0),
            touch("two", 0, 1, 0)
        ]), [])
        XCTAssertEqual(adapter.cancelActiveSequence(), [])

        XCTAssertEqual(adapter.process([
            touch("one", 0.1, -1, 12),
            touch("two", 0.1, 1, 12)
        ]), [])
        XCTAssertEqual(adapter.process([
            touch("one", 0.116, -1, 24),
            touch("two", 0.116, 1, 24)
        ]), [])
        XCTAssertEqual(adapter.process([touch("one", 0.2, -1, 24, .ended)]), [])
        XCTAssertEqual(adapter.process([touch("two", 0.2, 1, 24, .ended)]), [])
        XCTAssertEqual(adapter.activeTouchCount, 0)

        XCTAssertEqual(adapter.process([
            touch("one", 1, -1, 0),
            touch("two", 1, 1, 0)
        ]), [])
        XCTAssertEqual(adapter.process([
            touch("one", 1.016, -1, 12),
            touch("two", 1.016, 1, 12)
        ]), [.scroll(1)])
    }

    func testGestureBoundaryResetDiscardsAbandonedSourceIDs() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.process([touch("abandoned", 0, 0, 0)]), [])
        XCTAssertEqual(adapter.cancelActiveSequence(), [])
        XCTAssertEqual(adapter.activeTouchCount, 1)

        adapter.resetAtGestureBoundary()
        XCTAssertEqual(adapter.activeTouchCount, 0)
        XCTAssertEqual(adapter.process([touch("fresh", 1, 0, 0)]), [])
        XCTAssertEqual(adapter.process([touch("fresh", 1.1, 0, 0, .ended)]), [.click])
    }

    func testTouchArrivingDuringCancellationIsSuppressedBeforeReconnect() {
        var adapter = TrackpadSpatialEventAdapter<String>()

        XCTAssertEqual(adapter.cancelActiveSequence(), [])
        XCTAssertEqual(adapter.process([touch("finger", 0, 0, 0)]), [])
        XCTAssertEqual(adapter.cancelActiveSequence(), [])
        XCTAssertEqual(adapter.process([touch("finger", 0.1, 10, 0)]), [])
        XCTAssertEqual(adapter.hold(at: 0.5), [])
        XCTAssertEqual(adapter.process([touch("finger", 0.6, 10, 0, .ended)]), [])

        XCTAssertEqual(adapter.process([touch("fresh", 1, 0, 0)]), [])
        XCTAssertEqual(adapter.process([touch("fresh", 1.1, 0, 0, .ended)]), [.click])
    }

    private func touch(
        _ id: String,
        _ timestamp: TimeInterval,
        _ x: CGFloat,
        _ y: CGFloat,
        _ phase: TrackpadSpatialInputPhase = .active
    ) -> TrackpadSpatialInput<String> {
        input(id, timestamp, x, y, .touch, phase)
    }

    private func input(
        _ id: String,
        _ timestamp: TimeInterval,
        _ x: CGFloat,
        _ y: CGFloat,
        _ kind: TrackpadSpatialInputKind,
        _ phase: TrackpadSpatialInputPhase = .active
    ) -> TrackpadSpatialInput<String> {
        TrackpadSpatialInput(
            id: id,
            timestamp: timestamp,
            kind: kind,
            location: CGPoint(x: x, y: y),
            phase: phase
        )
    }
}
