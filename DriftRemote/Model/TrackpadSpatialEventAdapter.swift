import CoreGraphics
import Foundation

enum TrackpadSpatialInputKind: Equatable {
    case touch
    case pencil
    case pointer
}

enum TrackpadSpatialInputPhase: Equatable {
    case active
    case ended
    case cancelled
}

struct TrackpadSpatialInput<SourceID: Hashable>: Equatable {
    let id: SourceID
    let timestamp: TimeInterval
    let kind: TrackpadSpatialInputKind
    let location: CGPoint
    let phase: TrackpadSpatialInputPhase
}

struct TrackpadSpatialEventAdapter<SourceID: Hashable> {
    private var router = TrackpadTouchRouter()
    private var routedIDs: [SourceID: UInt64] = [:]
    private var nextRoutedID: UInt64 = 0
    private(set) var activeTouchCount = 0

    mutating func process(_ inputs: [TrackpadSpatialInput<SourceID>]) -> [TrackpadRouterIntent] {
        var timestamp: TimeInterval?
        var events: [TrackpadTouchEvent] = []

        for input in inputs where input.kind == .touch {
            let routedEvent: TrackpadTouchEvent?
            switch input.phase {
            case .active:
                let routedID: UInt64
                let phase: TrackpadTouchPhase
                if let existing = routedIDs[input.id] {
                    routedID = existing
                    phase = .moved
                } else {
                    routedID = allocateRoutedID()
                    routedIDs[input.id] = routedID
                    phase = .began
                }
                routedEvent = TrackpadTouchEvent(id: routedID, location: input.location, phase: phase)
            case .ended, .cancelled:
                guard let routedID = routedIDs.removeValue(forKey: input.id) else { continue }
                routedEvent = TrackpadTouchEvent(
                    id: routedID,
                    location: input.location,
                    phase: input.phase == .ended ? .ended : .cancelled
                )
            }

            timestamp = max(timestamp ?? input.timestamp, input.timestamp)
            if let routedEvent { events.append(routedEvent) }
        }

        activeTouchCount = routedIDs.count
        guard let timestamp, !events.isEmpty else { return [] }
        return router.process(TrackpadTouchFrame(timestamp: timestamp, events: events))
    }

    mutating func hold(at timestamp: TimeInterval) -> [TrackpadRouterIntent] {
        router.hold(at: timestamp)
    }

    mutating func resolveDragStart(accepted: Bool) {
        router.resolveDragStart(accepted: accepted)
    }

    mutating func cancelActiveSequence() -> [TrackpadRouterIntent] {
        router.cancel()
    }

    mutating func resetAtGestureBoundary() {
        router = TrackpadTouchRouter()
        routedIDs.removeAll(keepingCapacity: true)
        activeTouchCount = 0
    }

    private mutating func allocateRoutedID() -> UInt64 {
        repeat {
            nextRoutedID &+= 1
        } while nextRoutedID == 0 || routedIDs.values.contains(nextRoutedID)
        return nextRoutedID
    }
}
