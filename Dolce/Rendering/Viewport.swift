import CoreGraphics

/// Maps desktop pixels to screen pixels.
struct Viewport {
    var desktop = CGSize(width: 1, height: 1) { didSet { settle() } }
    var screen = CGSize(width: 1, height: 1) { didSet { settle() } }
    private(set) var zoom: CGFloat = 1
    private var center = CGPoint.zero

    private var fitScale: CGFloat { min(screen.width / desktop.width, screen.height / desktop.height) }
    private var maximumZoom: CGFloat { max(4, 3 / fitScale) }
    var scale: CGFloat { fitScale * zoom }

    var frame: CGRect {
        CGRect(
            x: (screen.width / 2 - center.x * scale).rounded(),
            y: (screen.height / 2 - center.y * scale).rounded(),
            width: desktop.width * scale, height: desktop.height * scale
        )
    }

    func desktopPoint(_ point: CGPoint) -> CGPoint {
        clampToDesktop(CGPoint(x: (point.x - frame.minX) / scale, y: (point.y - frame.minY) / scale))
    }

    func screenPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: frame.minX + point.x * scale, y: frame.minY + point.y * scale)
    }

    func clampToDesktop(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), desktop.width - 1), y: min(max(point.y, 0), desktop.height - 1))
    }

    mutating func reset() {
        zoom = 1
        center = CGPoint(x: desktop.width / 2, y: desktop.height / 2)
        settle()
    }

    mutating func zoom(by factor: CGFloat, around anchor: CGPoint) {
        let fixed = CGPoint(x: (anchor.x - frame.minX) / scale, y: (anchor.y - frame.minY) / scale)
        zoom = min(max(zoom * factor, 1), maximumZoom)
        center = CGPoint(
            x: fixed.x - (anchor.x - screen.width / 2) / scale,
            y: fixed.y - (anchor.y - screen.height / 2) / scale
        )
        settle()
    }

    mutating func pan(by delta: CGPoint) {
        center.x -= delta.x / scale
        center.y -= delta.y / scale
        settle()
    }

    mutating func reveal(_ point: CGPoint) {
        let reach = CGSize(width: screen.width * 0.35 / scale, height: screen.height * 0.35 / scale)
        center.x = min(max(center.x, point.x - reach.width), point.x + reach.width)
        center.y = min(max(center.y, point.y - reach.height), point.y + reach.height)
        settle()
    }

    private mutating func settle() {
        zoom = min(max(zoom, 1), maximumZoom)
        center.x = settled(center.x, desktop: desktop.width, visible: screen.width / scale)
        center.y = settled(center.y, desktop: desktop.height, visible: screen.height / scale)
    }

    private func settled(_ value: CGFloat, desktop: CGFloat, visible: CGFloat) -> CGFloat {
        guard visible < desktop else { return desktop / 2 }
        return min(max(value, visible / 2), desktop - visible / 2)
    }
}
