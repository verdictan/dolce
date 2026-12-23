import CoreGraphics
import Foundation

/// Moves the picture after the fingers lift: it glides, and it returns from beyond its limits.
struct ViewportMotion {
    private static let smallestStretch = 0.001
    private static let smallestExcess = 0.5

    private var glide: Momentum?
    private var horizontal: Spring?
    private var vertical: Spring?
    private var stretch: Spring?
    private let anchor: CGPoint

    init(of viewport: Viewport, velocity: CGPoint, anchor: CGPoint) {
        self.anchor = anchor
        glide = Momentum(velocity: velocity)
        horizontal = Self.spring(viewport.excess.x, velocity.x)
        vertical = Self.spring(viewport.excess.y, velocity.y)
        if viewport.stretch != 0 { stretch = Spring(value: viewport.stretch) }
    }

    /// Returns false when the picture is still.
    mutating func step(_ time: TimeInterval, _ viewport: inout Viewport) -> Bool {
        if var spring = stretch {
            spring.step(time)
            let isStill = spring.isStill(within: Self.smallestStretch)
            viewport.setStretch(isStill ? 0 : spring.value, around: anchor)
            stretch = isStill ? nil : spring
        }
        if var momentum = glide {
            let delta = momentum.step(time)
            viewport.drag(by: CGPoint(x: horizontal == nil ? delta.x : 0, y: vertical == nil ? delta.y : 0))
            horizontal = horizontal ?? Self.spring(viewport.excess.x, momentum.velocity.x)
            vertical = vertical ?? Self.spring(viewport.excess.y, momentum.velocity.y)
            glide = momentum.isStill ? nil : momentum
        }
        viewport.excess.x = Self.step(&horizontal, time)
        viewport.excess.y = Self.step(&vertical, time)
        return glide != nil || horizontal != nil || vertical != nil || stretch != nil
    }

    private static func spring(_ excess: CGFloat, _ velocity: CGFloat) -> Spring? {
        excess == 0 ? nil : Spring(value: excess, velocity: velocity)
    }

    private static func step(_ spring: inout Spring?, _ time: TimeInterval) -> CGFloat {
        guard var next = spring else { return 0 }
        let start = next.value
        next.step(time)
        let isAtEdge = next.isStill(within: smallestExcess) || (next.value > 0) != (start > 0)
        spring = isAtEdge ? nil : next
        return isAtEdge ? 0 : next.value
    }
}
