import CoreGraphics
import Foundation

enum TrackpadInteractionIntent: Equatable {
    case motion(CGVector)
    case beginDrag
    case dragMotion(CGVector)
    case click
    case endDrag
}

struct TrackpadInteractionEngine {
    private enum Phase {
        case idle
        case tracking
        case moving
        case awaitingDragResult
        case dragging
        case consumedHold
    }

    private static let movementThreshold: CGFloat = 8
    private static let holdDelay: TimeInterval = 0.4
    private static let tapDuration: TimeInterval = 0.35

    private var phase: Phase = .idle
    private var origin = CGPoint.zero
    private var previous = CGPoint.zero
    private var maximumTravel: CGFloat = 0

    mutating func begin(at location: CGPoint) {
        origin = location
        previous = location
        maximumTravel = 0
        phase = .tracking
    }

    mutating func move(to location: CGPoint) -> [TrackpadInteractionIntent] {
        guard phase != .idle else { return [] }
        let prior = previous
        previous = location
        maximumTravel = max(maximumTravel, hypot(location.x - origin.x, location.y - origin.y))

        switch phase {
        case .tracking:
            guard maximumTravel > Self.movementThreshold else { return [] }
            phase = .moving
            return motionIntent(CGVector(dx: location.x - origin.x, dy: location.y - origin.y), dragging: false)
        case .moving, .consumedHold:
            return motionIntent(CGVector(dx: location.x - prior.x, dy: location.y - prior.y), dragging: false)
        case .dragging:
            return motionIntent(CGVector(dx: location.x - prior.x, dy: location.y - prior.y), dragging: true)
        case .awaitingDragResult, .idle:
            return []
        }
    }

    mutating func hold(elapsed: TimeInterval) -> [TrackpadInteractionIntent] {
        guard phase == .tracking,
              maximumTravel <= Self.movementThreshold,
              elapsed >= Self.holdDelay else { return [] }
        phase = .awaitingDragResult
        return [.beginDrag]
    }

    mutating func resolveDragStart(accepted: Bool) {
        guard phase == .awaitingDragResult else { return }
        phase = accepted ? .dragging : .consumedHold
    }

    mutating func end(elapsed: TimeInterval) -> [TrackpadInteractionIntent] {
        let intents: [TrackpadInteractionIntent]
        switch phase {
        case .tracking where maximumTravel <= Self.movementThreshold && elapsed <= Self.tapDuration:
            intents = [.click]
        case .dragging:
            intents = [.endDrag]
        default:
            intents = []
        }
        reset()
        return intents
    }

    mutating func cancel() -> [TrackpadInteractionIntent] {
        let intents: [TrackpadInteractionIntent] = phase == .dragging ? [.endDrag] : []
        reset()
        return intents
    }

    private mutating func reset() {
        phase = .idle
        origin = .zero
        previous = .zero
        maximumTravel = 0
    }

    private func motionIntent(_ delta: CGVector, dragging: Bool) -> [TrackpadInteractionIntent] {
        guard delta != .zero else { return [] }
        return [dragging ? .dragMotion(delta) : .motion(delta)]
    }
}
