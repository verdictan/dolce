import CoreGraphics
import Foundation

/// Movement that continues after the fingers lift. It slows down as a scroll view does.
struct Momentum {
    private static let decayPerSecond = 1000 * log(0.998)
    private static let smallestStart: CGFloat = 50
    private static let smallestSpeed: CGFloat = 15

    private(set) var velocity: CGPoint
    var isStill: Bool { hypot(velocity.x, velocity.y) < Self.smallestSpeed }

    init?(velocity: CGPoint) {
        guard hypot(velocity.x, velocity.y) >= Self.smallestStart else { return nil }
        self.velocity = velocity
    }

    mutating func step(_ time: TimeInterval) -> CGPoint {
        let remaining = exp(Self.decayPerSecond * time)
        let distance = (remaining - 1) / Self.decayPerSecond
        defer { velocity = CGPoint(x: velocity.x * remaining, y: velocity.y * remaining) }
        return CGPoint(x: velocity.x * distance, y: velocity.y * distance)
    }
}
