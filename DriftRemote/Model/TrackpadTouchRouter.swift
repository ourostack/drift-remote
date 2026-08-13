import CoreGraphics
import Foundation

enum TrackpadTouchPhase: Equatable {
    case began
    case moved
    case ended
    case cancelled
}

struct TrackpadTouchEvent: Equatable {
    let id: UInt64
    let location: CGPoint
    let phase: TrackpadTouchPhase
}

struct TrackpadTouchFrame: Equatable {
    let timestamp: TimeInterval
    let events: [TrackpadTouchEvent]
}

enum TrackpadRouterIntent: Equatable {
    case motion(CGVector)
    case beginDrag
    case dragMotion(CGVector)
    case click
    case endDrag
    case scroll(Int8)
}

enum TrackpadScrollCalibration {
    static let verticalLockDistance: CGFloat = 8
    static let verticalLockRatio: CGFloat = 1.25
    static let pointsPerDetent: CGFloat = 12
    static let maximumDetentsPerEvent = 8
    static let throttle: TimeInterval = 0.016
}

struct TrackpadTouchRouter {
    private enum State {
        case idle
        case one(id: UInt64, beganAt: TimeInterval)
        case two(TwoTouchState)
        case suppressed
    }

    private struct TwoTouchState {
        enum Phase {
            case candidate
            case locked
        }

        let ids: Set<UInt64>
        let origin: CGPoint
        var previous: CGPoint
        var lastEmissionAt: TimeInterval
        var accumulatedY: CGFloat = 0
        var phase: Phase = .candidate
    }

    private struct FrameTopology {
        var peakActiveTouchCount: Int
        var firstTwoTouchIDs: Set<UInt64>?
        var endedOrCancelledTouchIDs: Set<UInt64> = []

        func preservesFinalPair(_ finalIDs: Set<UInt64>) -> Bool {
            firstTwoTouchIDs == finalIDs && endedOrCancelledTouchIDs.isDisjoint(with: finalIDs)
        }
    }

    private var state: State = .idle
    private var activeTouches: [UInt64: CGPoint] = [:]
    private var oneTouchEngine = TrackpadInteractionEngine()

    mutating func process(_ frame: TrackpadTouchFrame) -> [TrackpadRouterIntent] {
        var topology = FrameTopology(
            peakActiveTouchCount: activeTouches.count,
            firstTwoTouchIDs: activeTouches.count == 2 ? Set(activeTouches.keys) : nil
        )
        for event in frame.events {
            switch event.phase {
            case .began, .moved:
                activeTouches[event.id] = event.location
            case .ended, .cancelled:
                activeTouches.removeValue(forKey: event.id)
                topology.endedOrCancelledTouchIDs.insert(event.id)
            }
            topology.peakActiveTouchCount = max(topology.peakActiveTouchCount, activeTouches.count)
            if topology.firstTwoTouchIDs == nil, activeTouches.count == 2 {
                topology.firstTwoTouchIDs = Set(activeTouches.keys)
            }
        }

        switch state {
        case .idle:
            return beginCurrentSequence(at: frame.timestamp, topology: topology)
        case .suppressed:
            if activeTouches.isEmpty { state = .idle }
            return []
        case let .one(id, beganAt):
            return processOneTouch(
                id: id,
                beganAt: beganAt,
                frame: frame,
                topology: topology
            )
        case let .two(twoTouchState):
            return processTwoTouches(
                twoTouchState,
                at: frame.timestamp,
                topology: topology
            )
        }
    }

    mutating func hold(at timestamp: TimeInterval) -> [TrackpadRouterIntent] {
        guard case let .one(id, beganAt) = state, activeTouches[id] != nil else { return [] }
        return map(oneTouchEngine.hold(elapsed: normalizedElapsed(from: beganAt, to: timestamp)))
    }

    mutating func resolveDragStart(accepted: Bool) {
        guard case .one = state else { return }
        oneTouchEngine.resolveDragStart(accepted: accepted)
    }

    mutating func cancel() -> [TrackpadRouterIntent] {
        let intents: [TrackpadRouterIntent]
        if case .one = state {
            intents = map(oneTouchEngine.cancel())
        } else {
            intents = []
        }
        state = activeTouches.isEmpty ? .idle : .suppressed
        return intents
    }

    private mutating func beginCurrentSequence(
        at timestamp: TimeInterval,
        topology: FrameTopology
    ) -> [TrackpadRouterIntent] {
        if topology.peakActiveTouchCount >= 3 ||
            (topology.peakActiveTouchCount >= 2 && activeTouches.count < 2) {
            state = activeTouches.isEmpty ? .idle : .suppressed
            return []
        }
        if activeTouches.isEmpty {
            return []
        }
        if activeTouches.count == 1 {
            let touch = activeTouches.first!
            guard !topology.endedOrCancelledTouchIDs.contains(touch.key) else {
                state = .suppressed
                return []
            }
            oneTouchEngine.begin(at: touch.value)
            state = .one(id: touch.key, beganAt: timestamp)
            return []
        }
        guard topology.preservesFinalPair(Set(activeTouches.keys)) else {
            state = .suppressed
            return []
        }
        state = .two(makeTwoTouchState(at: timestamp))
        return []
    }

    private mutating func processOneTouch(
        id: UInt64,
        beganAt: TimeInterval,
        frame: TrackpadTouchFrame,
        topology: FrameTopology
    ) -> [TrackpadRouterIntent] {
        if topology.peakActiveTouchCount >= 3 ||
            (topology.peakActiveTouchCount >= 2 && activeTouches.count < 2) {
            let releases = map(oneTouchEngine.cancel())
            state = activeTouches.isEmpty ? .idle : .suppressed
            return releases
        }
        if !activeTouches.isEmpty,
           activeTouches[id] == nil || topology.endedOrCancelledTouchIDs.contains(id) {
            let releases = map(oneTouchEngine.cancel())
            state = .suppressed
            return releases
        }
        if activeTouches.isEmpty {
            let cancelled = frame.events.contains { $0.id == id && $0.phase == .cancelled }
            let elapsed = normalizedElapsed(from: beganAt, to: frame.timestamp)
            let intents = cancelled ? oneTouchEngine.cancel() : oneTouchEngine.end(elapsed: elapsed)
            state = .idle
            return map(intents)
        }
        if activeTouches.count == 1 {
            let location = activeTouches[id]!
            return map(oneTouchEngine.move(to: location))
        }
        let releases = map(oneTouchEngine.cancel())
        guard topology.preservesFinalPair(Set(activeTouches.keys)) else {
            state = .suppressed
            return releases
        }
        state = .two(makeTwoTouchState(at: frame.timestamp))
        return releases
    }

    private mutating func processTwoTouches(
        _ priorState: TwoTouchState,
        at timestamp: TimeInterval,
        topology: FrameTopology
    ) -> [TrackpadRouterIntent] {
        if topology.peakActiveTouchCount >= 3 {
            state = activeTouches.isEmpty ? .idle : .suppressed
            return []
        }
        guard activeTouches.count == 2,
              Set(activeTouches.keys) == priorState.ids,
              topology.preservesFinalPair(priorState.ids) else {
            state = activeTouches.isEmpty ? .idle : .suppressed
            return []
        }

        var twoTouchState = priorState
        let current = centroid
        switch twoTouchState.phase {
        case .candidate:
            let horizontal = current.x - twoTouchState.origin.x
            let vertical = current.y - twoTouchState.origin.y
            guard max(abs(horizontal), abs(vertical)) >= TrackpadScrollCalibration.verticalLockDistance else {
                state = .two(twoTouchState)
                return []
            }
            guard abs(vertical) >= TrackpadScrollCalibration.verticalLockDistance,
                  abs(vertical) >= TrackpadScrollCalibration.verticalLockRatio * abs(horizontal) else {
                state = .suppressed
                return []
            }
            twoTouchState.phase = .locked
            twoTouchState.previous = current
            twoTouchState.accumulatedY = vertical
        case .locked:
            twoTouchState.accumulatedY += current.y - twoTouchState.previous.y
            twoTouchState.previous = current
        }

        let intent = scrollIntent(from: &twoTouchState, at: timestamp)
        state = .two(twoTouchState)
        return intent.map { [$0] } ?? []
    }

    private mutating func scrollIntent(
        from twoTouchState: inout TwoTouchState,
        at timestamp: TimeInterval
    ) -> TrackpadRouterIntent? {
        guard timestamp - twoTouchState.lastEmissionAt >= TrackpadScrollCalibration.throttle else { return nil }
        let rawDetents = twoTouchState.accumulatedY / TrackpadScrollCalibration.pointsPerDetent
        let bounded = min(
            CGFloat(TrackpadScrollCalibration.maximumDetentsPerEvent),
            max(-CGFloat(TrackpadScrollCalibration.maximumDetentsPerEvent), rawDetents)
        )
        let detents = Int(bounded.rounded(.towardZero))
        guard detents != 0 else { return nil }
        twoTouchState.accumulatedY -= CGFloat(detents) * TrackpadScrollCalibration.pointsPerDetent
        twoTouchState.lastEmissionAt = timestamp
        return .scroll(Int8(detents))
    }

    private func makeTwoTouchState(at timestamp: TimeInterval) -> TwoTouchState {
        let center = centroid
        return TwoTouchState(
            ids: Set(activeTouches.keys),
            origin: center,
            previous: center,
            lastEmissionAt: timestamp
        )
    }

    private var centroid: CGPoint {
        let count = CGFloat(activeTouches.count)
        let sum = activeTouches.values.reduce(CGPoint.zero) { partial, point in
            CGPoint(x: partial.x + point.x, y: partial.y + point.y)
        }
        return CGPoint(x: sum.x / count, y: sum.y / count)
    }

    private func map(_ intents: [TrackpadInteractionIntent]) -> [TrackpadRouterIntent] {
        intents.map {
            switch $0 {
            case let .motion(delta): .motion(delta)
            case .beginDrag: .beginDrag
            case let .dragMotion(delta): .dragMotion(delta)
            case .click: .click
            case .endDrag: .endDrag
            }
        }
    }

    private func normalizedElapsed(from start: TimeInterval, to end: TimeInterval) -> TimeInterval {
        max(0, ((end - start) * 1_000_000_000).rounded() / 1_000_000_000)
    }
}
