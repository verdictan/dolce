import CoreGraphics

/// Maps desktop pixels to screen pixels.
struct Viewport {
    var desktop = CGSize(width: 1, height: 1) { didSet { settle() } }
    /// The part of the screen that can show the desktop.
    var area = CGRect(x: 0, y: 0, width: 1, height: 1) { didSet { settle() } }
    var isTopAligned = false { didSet { settle() } }
    private(set) var zoom: CGFloat = 1
    private var center = CGPoint.zero

    private var fitScale: CGFloat { min(area.width / desktop.width, area.height / desktop.height) }
    private var maximumZoom: CGFloat { max(4, 3 / fitScale) }
    var scale: CGFloat { fitScale * zoom }

    var frame: CGRect {
        CGRect(
            x: (area.midX - center.x * scale).rounded(),
            y: (area.midY - center.y * scale).rounded(),
            width: desktop.width * scale, height: desktop.height * scale
        )
    }

    var visibleFrame: CGRect { frame.intersection(area) }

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
            x: fixed.x - (anchor.x - area.midX) / scale,
            y: fixed.y - (anchor.y - area.midY) / scale
        )
        settle()
    }

    mutating func pan(by delta: CGPoint) {
        center.x -= delta.x / scale
        center.y -= delta.y / scale
        settle()
    }

    mutating func reveal(_ point: CGPoint) {
        let reach = CGSize(width: area.width * 0.35 / scale, height: area.height * 0.35 / scale)
        center.x = min(max(center.x, point.x - reach.width), point.x + reach.width)
        center.y = min(max(center.y, point.y - reach.height), point.y + reach.height)
        settle()
    }

    private mutating func settle() {
        zoom = min(max(zoom, 1), maximumZoom)
        center.x = settled(center.x, desktop: desktop.width, visible: area.width / scale)
        let visibleHeight = area.height / scale
        center.y = isTopAligned && visibleHeight >= desktop.height
            ? visibleHeight / 2
            : settled(center.y, desktop: desktop.height, visible: visibleHeight)
    }

    private func settled(_ value: CGFloat, desktop: CGFloat, visible: CGFloat) -> CGFloat {
        guard visible < desktop else { return desktop / 2 }
        return min(max(value, visible / 2), desktop - visible / 2)
    }
}
