import CoreGraphics
import XCTest
@testable import DriftRemote

final class TrackpadTouchRouterTests: XCTestCase {
    func testOneTouchPreservesPointerTapAndAcceptedHoldDrag() {
        var router = TrackpadTouchRouter()

        XCTAssertEqual(router.process(frame(0, began(1, 0, 0))), [])
        XCTAssertEqual(router.process(frame(0.1, moved(1, 8, 0))), [])
        XCTAssertEqual(router.process(frame(0.2, moved(1, 9, 0))), [.motion(CGVector(dx: 9, dy: 0))])
        XCTAssertEqual(router.process(frame(0.21, ended(1, 9, 0))), [])

        XCTAssertEqual(router.process(frame(1, began(2, 5, 5))), [])
        XCTAssertEqual(router.process(frame(1.35, ended(2, 5, 5))), [.click])

        XCTAssertEqual(router.process(frame(2, began(3, 10, 10))), [])
        XCTAssertEqual(router.hold(at: 2.4), [.beginDrag])
        router.resolveDragStart(accepted: true)
        XCTAssertEqual(router.process(frame(2.5, moved(3, 13, 8))), [.dragMotion(CGVector(dx: 3, dy: -2))])
        XCTAssertEqual(router.process(frame(2.6, ended(3, 13, 8))), [.endDrag])
    }

    func testSecondTouchCancelsPendingHoldAndUsesCentroidWithoutFingerSpacingMinimum() {
        var router = TrackpadTouchRouter()
        XCTAssertEqual(router.process(frame(0, began(1, 10, 10))), [])
        XCTAssertEqual(router.process(frame(0.39, began(2, 10, 10))), [])
        XCTAssertEqual(router.hold(at: 0.4), [])

        XCTAssertEqual(router.process(frame(0.41, moved(1, 10, 18), moved(2, 10, 18))), [])
        XCTAssertEqual(router.process(frame(0.416, moved(1, 10, 22), moved(2, 10, 22))), [.scroll(1)])
        XCTAssertFalse(router.process(frame(0.432, moved(1, 30, 34), moved(2, -10, 34))).contains {
            if case .motion = $0 { true } else { false }
        })
    }

    func testSecondTouchReleasesAcceptedDragExactlyOnceBeforeScrollCandidate() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, 0, 0)))
        XCTAssertEqual(router.hold(at: 0.4), [.beginDrag])
        router.resolveDragStart(accepted: true)

        XCTAssertEqual(router.process(frame(0.5, began(2, 0, 0))), [.endDrag])
        XCTAssertEqual(router.process(frame(0.51, moved(1, 0, 4), moved(2, 0, 4))), [])
        XCTAssertEqual(router.cancel(), [])
        XCTAssertEqual(router.process(frame(0.52, ended(1, 0, 4), ended(2, 0, 4))), [])
        XCTAssertEqual(router.cancel(), [])
    }

    func testVerticalLockRatioDistanceThrottleAndPerEventClampBoundaries() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, -1, 0), began(2, 1, 0)))

        XCTAssertEqual(router.process(frame(0.008, moved(1, 5.4, 8), moved(2, 7.4, 8))), [])
        XCTAssertEqual(router.process(frame(0.015, moved(1, 5.4, 12), moved(2, 7.4, 12))), [])
        XCTAssertEqual(router.process(frame(0.016, moved(1, 5.4, 12), moved(2, 7.4, 12))), [.scroll(1)])
        XCTAssertEqual(router.process(frame(0.032, moved(1, 5.4, 212), moved(2, 7.4, 212))), [.scroll(8)])
        XCTAssertEqual(router.process(frame(0.048, moved(1, 5.4, 212), moved(2, 7.4, 212))), [.scroll(8)])
    }

    func testHorizontalCandidateSuppressesWholeSequenceUntilAllTouchesLift() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, 0, 0), began(2, 0, 2)))
        XCTAssertEqual(router.process(frame(0.02, moved(1, 8, 6.4), moved(2, 8, 8.4))), [])
        XCTAssertEqual(router.process(frame(0.04, moved(1, 8, 30), moved(2, 8, 32))), [])
        XCTAssertEqual(router.process(frame(0.05, ended(2, 8, 32))), [])
        XCTAssertEqual(router.process(frame(0.06, moved(1, 30, 30))), [])
        XCTAssertEqual(router.process(frame(0.07, began(3, 30, 30))), [])
        XCTAssertEqual(router.process(frame(0.08, moved(1, 30, 50), moved(3, 30, 50))), [])
        XCTAssertEqual(router.process(frame(0.09, ended(1, 30, 50), ended(3, 30, 50))), [])

        XCTAssertEqual(router.process(frame(1, began(4, 0, 0))), [])
        XCTAssertEqual(router.process(frame(1.1, moved(4, 9, 0))), [.motion(CGVector(dx: 9, dy: 0))])
    }

    func testDirectionReversalCancelsRemainderAndEndDiscardsSubdetent() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, -1, 0), began(2, 1, 0)))
        XCTAssertEqual(router.process(frame(0.016, moved(1, -1, 8), moved(2, 1, 8))), [])
        XCTAssertEqual(router.process(frame(0.032, moved(1, -1, 7), moved(2, 1, 7))), [])
        XCTAssertEqual(router.process(frame(0.048, moved(1, -1, -12), moved(2, 1, -12))), [.scroll(-1)])
        XCTAssertEqual(router.process(frame(0.064, moved(1, -1, -17), moved(2, 1, -17))), [])
        XCTAssertEqual(router.process(frame(0.08, ended(1, -1, -17), ended(2, 1, -17))), [])

        _ = router.process(frame(1, began(3, -1, 0), began(4, 1, 0)))
        XCTAssertEqual(router.process(frame(1.016, moved(3, -1, 11), moved(4, 1, 11))), [])
        XCTAssertEqual(router.process(frame(1.032, ended(3, -1, 11), ended(4, 1, 11))), [])
    }

    func testThreeTouchesAndCancellationSuppressUntilWhollyNewSequence() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, 0, 0)))
        XCTAssertEqual(router.hold(at: 0.4), [.beginDrag])
        router.resolveDragStart(accepted: true)
        XCTAssertEqual(router.process(frame(0.5, began(2, 0, 0), began(3, 0, 0))), [.endDrag])
        XCTAssertEqual(router.process(frame(0.6, ended(2, 0, 0), ended(3, 0, 0))), [])
        XCTAssertEqual(router.process(frame(0.7, moved(1, 20, 0))), [])
        XCTAssertEqual(router.process(frame(0.8, ended(1, 20, 0))), [])

        _ = router.process(frame(1, began(4, 0, 0)))
        XCTAssertEqual(router.cancel(), [])
        XCTAssertEqual(router.process(frame(1.1, moved(4, 20, 0))), [])
        XCTAssertEqual(router.process(frame(1.2, ended(4, 20, 0))), [])
        XCTAssertEqual(router.process(frame(2, began(5, 0, 0))), [])
        XCTAssertEqual(router.process(frame(2.1, ended(5, 0, 0))), [.click])
    }

    func testTransientExtraTouchesInOneFrameStillCancelTheSequence() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, 0, 0)))
        XCTAssertEqual(router.process(frame(0.2, began(2, 0, 0), ended(2, 0, 0))), [])
        XCTAssertEqual(router.hold(at: 0.4), [])
        XCTAssertEqual(router.process(frame(0.5, moved(1, 20, 0))), [])
        XCTAssertEqual(router.process(frame(0.6, ended(1, 20, 0))), [])

        _ = router.process(frame(1, began(3, -1, 0), began(4, 1, 0)))
        XCTAssertEqual(router.process(frame(1.1, began(5, 0, 0), ended(5, 0, 0))), [])
        XCTAssertEqual(router.process(frame(1.2, moved(3, -1, 24), moved(4, 1, 24))), [])
        XCTAssertEqual(router.process(frame(1.3, ended(3, -1, 24), ended(4, 1, 24))), [])
    }

    func testIdleAndWhollyTransientFramesDoNotCreateASequence() {
        var router = TrackpadTouchRouter()

        XCTAssertEqual(router.process(frame(0)), [])
        XCTAssertEqual(router.process(frame(
            0.1,
            began(1, 0, 0),
            began(2, 0, 0),
            ended(1, 0, 0),
            ended(2, 0, 0)
        )), [])
        XCTAssertEqual(router.process(frame(1, began(3, 0, 0))), [])
        XCTAssertEqual(router.process(frame(1.1, ended(3, 0, 0))), [.click])
    }

    func testReplacingTheTrackedFingerSuppressesUntilEveryTouchLifts() {
        var router = TrackpadTouchRouter()
        XCTAssertEqual(router.process(frame(0, began(1, 0, 0))), [])

        XCTAssertEqual(router.process(frame(0.1, ended(1, 0, 0), began(2, 5, 0))), [])
        XCTAssertEqual(router.process(frame(0.2, moved(2, 20, 0))), [])
        XCTAssertEqual(router.process(frame(0.3, ended(2, 20, 0))), [])

        XCTAssertEqual(router.process(frame(1, began(3, 0, 0))), [])
        XCTAssertEqual(router.process(frame(1.1, moved(3, 9, 0))), [.motion(CGVector(dx: 9, dy: 0))])
    }

    func testReplacingAnAcceptedDragFingerReleasesExactlyOnce() {
        var router = TrackpadTouchRouter()
        XCTAssertEqual(router.process(frame(0, began(1, 0, 0))), [])
        XCTAssertEqual(router.hold(at: 0.4), [.beginDrag])
        router.resolveDragStart(accepted: true)

        XCTAssertEqual(
            router.process(frame(0.5, ended(1, 0, 0), began(2, 5, 0))),
            [.endDrag]
        )
        XCTAssertEqual(router.cancel(), [])
        XCTAssertEqual(router.process(frame(0.6, ended(2, 5, 0))), [])
    }

    func testTwoReplacementFingersReleaseDragThenSuppressUntilAllLift() {
        var router = TrackpadTouchRouter()
        XCTAssertEqual(router.process(frame(0, began(1, 0, 0))), [])
        XCTAssertEqual(router.hold(at: 0.4), [.beginDrag])
        router.resolveDragStart(accepted: true)

        XCTAssertEqual(
            router.process(frame(0.5, began(2, -1, 0), ended(1, 0, 0), began(3, 1, 0))),
            [.endDrag]
        )
        XCTAssertEqual(router.process(frame(0.52, moved(2, -1, 12), moved(3, 1, 12))), [])
        XCTAssertEqual(router.process(frame(0.54, ended(2, -1, 12), ended(3, 1, 12))), [])

        XCTAssertEqual(router.process(frame(1, began(4, 0, 0))), [])
        XCTAssertEqual(router.process(frame(1.1, ended(4, 0, 0))), [.click])
    }

    func testBrokenTransientPairCannotBecomeAReplacementScrollPair() {
        var router = TrackpadTouchRouter()
        XCTAssertEqual(router.process(frame(0, began(1, 0, 0))), [])
        XCTAssertEqual(router.hold(at: 0.4), [.beginDrag])
        router.resolveDragStart(accepted: true)

        XCTAssertEqual(
            router.process(frame(0.5, began(2, -1, 0), ended(2, -1, 0), began(3, 1, 0))),
            [.endDrag]
        )
        XCTAssertEqual(router.process(frame(0.52, moved(1, -1, 12), moved(3, 1, 12))), [])
        XCTAssertEqual(router.process(frame(0.54, ended(1, -1, 12), ended(3, 1, 12))), [])

        XCTAssertEqual(router.process(frame(1, began(4, 0, 0))), [])
        XCTAssertEqual(router.process(frame(1.1, ended(4, 0, 0))), [.click])
    }

    func testIdleFrameCannotAdoptAnEndedOrReplacementTouchSequence() {
        var router = TrackpadTouchRouter()

        XCTAssertEqual(router.process(frame(0, began(1, 0, 0), ended(1, 0, 0), began(1, 1, 0))), [])
        XCTAssertEqual(router.process(frame(0.1, moved(1, 20, 0))), [])
        XCTAssertEqual(router.process(frame(0.2, ended(1, 20, 0))), [])

        XCTAssertEqual(router.process(frame(1, began(2, 0, 0), ended(2, 0, 0), began(3, 1, 0))), [])
        XCTAssertEqual(router.process(frame(1.1, moved(3, 20, 0))), [])
        XCTAssertEqual(router.process(frame(1.2, ended(3, 20, 0))), [])
    }

    func testIdleFrameCannotAdoptAReplacementPairAfterFirstPairBreaks() {
        var router = TrackpadTouchRouter()

        XCTAssertEqual(router.process(frame(
            0,
            began(1, -1, 0),
            began(2, 1, 0),
            ended(2, 1, 0),
            began(3, 1, 0)
        )), [])
        XCTAssertEqual(router.process(frame(0.02, moved(1, -1, 12), moved(3, 1, 12))), [])
        XCTAssertEqual(router.process(frame(0.04, ended(1, -1, 12), ended(3, 1, 12))), [])
    }

    func testExplicitCancellationReleasesAcceptedDragExactlyOnce() {
        var router = TrackpadTouchRouter()
        _ = router.process(frame(0, began(1, 0, 0)))
        XCTAssertEqual(router.hold(at: 0.4), [.beginDrag])
        router.resolveDragStart(accepted: true)

        XCTAssertEqual(router.cancel(), [.endDrag])
        XCTAssertEqual(router.cancel(), [])
        XCTAssertEqual(router.process(frame(0.5, moved(1, 10, 0))), [])
        XCTAssertEqual(router.process(frame(0.6, ended(1, 10, 0))), [])
    }

    private func frame(_ timestamp: TimeInterval, _ touches: TrackpadTouchEvent...) -> TrackpadTouchFrame {
        TrackpadTouchFrame(timestamp: timestamp, events: touches)
    }

    private func began(_ id: UInt64, _ x: CGFloat, _ y: CGFloat) -> TrackpadTouchEvent {
        TrackpadTouchEvent(id: id, location: CGPoint(x: x, y: y), phase: .began)
    }

    private func moved(_ id: UInt64, _ x: CGFloat, _ y: CGFloat) -> TrackpadTouchEvent {
        TrackpadTouchEvent(id: id, location: CGPoint(x: x, y: y), phase: .moved)
    }

    private func ended(_ id: UInt64, _ x: CGFloat, _ y: CGFloat) -> TrackpadTouchEvent {
        TrackpadTouchEvent(id: id, location: CGPoint(x: x, y: y), phase: .ended)
    }
}
