import CoreGraphics
import Foundation

struct PointerPacket: Equatable {
    let x: Int8
    let y: Int8
}

struct PointerEngine {
    let scale: CGFloat
    private(set) var residualX: CGFloat = 0
    private(set) var residualY: CGFloat = 0

    init(scale: CGFloat = 1.4) {
        self.scale = scale
    }

    mutating func packets(for delta: CGVector) -> [PointerPacket] {
        let scaledX = delta.dx * scale + residualX
        let scaledY = delta.dy * scale + residualY
        var remainingX = Int(scaledX.rounded(.towardZero))
        var remainingY = Int(scaledY.rounded(.towardZero))
        residualX = scaledX - CGFloat(remainingX)
        residualY = scaledY - CGFloat(remainingY)

        var packets: [PointerPacket] = []
        while remainingX != 0 || remainingY != 0 {
            let x = min(127, max(-127, remainingX))
            let y = min(127, max(-127, remainingY))
            packets.append(PointerPacket(x: Int8(x), y: Int8(y)))
            remainingX -= x
            remainingY -= y
        }
        return packets
    }

    mutating func reset() {
        residualX = 0
        residualY = 0
    }
}

enum GestureClassification: Equatable {
    case tap
    case stationary
    case drag
}

enum GestureClassifier {
    static func classify(maximumTravel: CGFloat, elapsed: TimeInterval) -> GestureClassification {
        if maximumTravel > 8 { return .drag }
        return elapsed <= 0.35 ? .tap : .stationary
    }
}
