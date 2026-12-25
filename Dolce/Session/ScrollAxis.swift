import CoreGraphics

enum ScrollAxis {
    case vertical, horizontal

    private static let dominance: CGFloat = 2

    /// Nil if the slide is diagonal. Such a slide scrolls in the two directions.
    init?(of slide: CGPoint) {
        let (x, y) = (abs(slide.x), abs(slide.y))
        guard max(x, y) > min(x, y) * Self.dominance else { return nil }
        self = y > x ? .vertical : .horizontal
    }

    func part(of vector: CGPoint) -> CGPoint {
        switch self {
        case .vertical: CGPoint(x: 0, y: vector.y)
        case .horizontal: CGPoint(x: vector.x, y: 0)
        }
    }
}
