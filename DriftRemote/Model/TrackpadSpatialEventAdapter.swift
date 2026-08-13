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
    private(set) var activeTouchCount = 0

    mutating func process(_ inputs: [TrackpadSpatialInput<SourceID>]) -> [TrackpadRouterIntent] {
        []
    }

    mutating func hold(at timestamp: TimeInterval) -> [TrackpadRouterIntent] {
        []
    }

    mutating func resolveDragStart(accepted: Bool) {}

    mutating func cancelAndReset() -> [TrackpadRouterIntent] {
        activeTouchCount = 0
        return []
    }
}
