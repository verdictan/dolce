import Foundation

/// Large areas in motion arrive in 15-bit color. Exact pixels replace them after the motion stops.
final class MotionPolicy: @unchecked Sendable {
    enum Change {
        case startReducedColor
        case restoreExactColor(PixelRectangle?)
    }

    private static let tick: DispatchTimeInterval = .milliseconds(100)
    private static let motionPixelsPerTick = 700_000
    private static let ticksBeforeReducedColor = 2
    private static let ticksBeforeExactColor = 3

    private let lock = NSLock()
    private let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "dolce.motion", qos: .userInteractive))
    private var pixelsThisTick = 0
    private var busyTicks = 0
    private var quietTicks = 0
    private var usesReducedColor = false
    private var reducedArea: PixelRectangle?
    private var pixelsBeingRestored = 0

    init(onChange: @escaping @Sendable (Change) -> Void) {
        timer.schedule(deadline: .now() + Self.tick, repeating: Self.tick)
        timer.setEventHandler { [weak self] in
            if let change = self?.evaluate() { onChange(change) }
        }
        timer.activate()
    }

    deinit { timer.cancel() }

    func received(_ rectangle: PixelRectangle, inReducedColor isReduced: Bool) {
        lock.withLock {
            let pixels = rectangle.width * rectangle.height
            if isReduced {
                pixelsThisTick += pixels
                reducedArea = reducedArea?.union(rectangle) ?? rectangle
            } else {
                let restored = min(pixels, pixelsBeingRestored)
                pixelsBeingRestored -= restored
                pixelsThisTick += pixels - restored
            }
        }
    }

    func forgetArea() {
        lock.withLock {
            reducedArea = nil
            pixelsBeingRestored = 0
        }
    }

    private func evaluate() -> Change? {
        lock.withLock {
            let isMoving = pixelsThisTick >= Self.motionPixelsPerTick
            pixelsThisTick = 0
            quietTicks = isMoving ? 0 : quietTicks + 1
            if isMoving { busyTicks += 1 } else if quietTicks >= Self.ticksBeforeExactColor { busyTicks = 0 }
            if !usesReducedColor, busyTicks >= Self.ticksBeforeReducedColor {
                usesReducedColor = true
                return .startReducedColor
            }
            guard quietTicks >= Self.ticksBeforeExactColor, usesReducedColor || reducedArea != nil else { return nil }
            usesReducedColor = false
            pixelsBeingRestored = reducedArea.map { $0.width * $0.height } ?? 0
            quietTicks = 0
            defer { reducedArea = nil }
            return .restoreExactColor(reducedArea)
        }
    }
}
