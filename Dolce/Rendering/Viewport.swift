import CoreGraphics

/// Maps desktop pixels to screen pixels.
struct Viewport {
    var desktop = CGSize(width: 1, height: 1) { didSet { limit() } }
    /// The part of the screen that can show the desktop.
    var area = CGRect(x: 0, y: 0, width: 1, height: 1) { didSet { if area != oldValue { limit() } } }
    var isTopAligned = false { didSet { settle() } }
    private(set) var zoom: CGFloat = 1
    /// The distance that the fingers moved beyond the edges, in screen pixels.
    var excess = CGPoint.zero
    private var center = CGPoint.zero

    private static let stretchiness: CGFloat = 0.35
    private static let edgeResistance: CGFloat = 0.55

    private var fitScale: CGFloat { min(area.width / desktop.width, area.height / desktop.height) }
    private var maximumZoom: CGFloat { max(4, 3 / fitScale) }
    var scale: CGFloat { fitScale * zoom }

    /// The zoom beyond its limits, as a natural logarithm.
    var stretch: CGFloat { log(zoom / limitedZoom) }
    private var limitedZoom: CGFloat { min(max(zoom, 1), maximumZoom) }

    var frame: CGRect {
        CGRect(
            x: (area.midX - center.x * scale + Self.resisted(excess.x, in: area.width)).rounded(),
            y: (area.midY - center.y * scale + Self.resisted(excess.y, in: area.height)).rounded(),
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
        excess = .zero
        center = CGPoint(x: desktop.width / 2, y: desktop.height / 2)
        settle()
    }

    mutating func zoom(by factor: CGFloat, around anchor: CGPoint) {
        setZoom(min(max(zoom * factor, 1), maximumZoom), around: anchor)
    }

    /// Follows the fingers, and resists beyond the limits of the zoom.
    mutating func pinch(by factor: CGFloat, around anchor: CGPoint) {
        let pinched = limitedZoom * exp(stretch / Self.stretchiness) * factor
        let limited = min(max(pinched, 1), maximumZoom)
        setZoom(limited * pow(pinched / limited, Self.stretchiness), around: anchor)
    }

    mutating func setStretch(_ stretch: CGFloat, around anchor: CGPoint) {
        setZoom(limitedZoom * exp(stretch), around: anchor)
    }

    private mutating func setZoom(_ newZoom: CGFloat, around anchor: CGPoint) {
        let fixed = CGPoint(x: (anchor.x - frame.minX) / scale, y: (anchor.y - frame.minY) / scale)
        zoom = newZoom
        center = CGPoint(
            x: fixed.x - (anchor.x - area.midX - Self.resisted(excess.x, in: area.width)) / scale,
            y: fixed.y - (anchor.y - area.midY - Self.resisted(excess.y, in: area.height)) / scale
        )
        settle()
    }

    mutating func pan(by delta: CGPoint) {
        center.x -= delta.x / scale
        center.y -= delta.y / scale
        settle()
    }

    /// Follows the fingers, and resists beyond the edges.
    mutating func drag(by delta: CGPoint) {
        let wanted = CGPoint(x: excess.x + delta.x, y: excess.y + delta.y)
        let before = center
        pan(by: wanted)
        excess = CGPoint(
            x: Self.remainder(wanted.x, after: (before.x - center.x) * scale),
            y: Self.remainder(wanted.y, after: (before.y - center.y) * scale)
        )
    }

    mutating func reveal(_ point: CGPoint) {
        let reach = CGSize(width: area.width * 0.35 / scale, height: area.height * 0.35 / scale)
        center.x = min(max(center.x, point.x - reach.width), point.x + reach.width)
        center.y = min(max(center.y, point.y - reach.height), point.y + reach.height)
        settle()
    }

    private mutating func limit() {
        zoom = limitedZoom
        excess = .zero
        settle()
    }

    private mutating func settle() {
        let visibleWidth = area.width / scale
        center.x = settled(center.x, desktop: desktop.width, visible: visibleWidth)
        let visibleHeight = area.height / scale
        center.y = isTopAligned && visibleHeight >= desktop.height
            ? visibleHeight / 2
            : settled(center.y, desktop: desktop.height, visible: visibleHeight)
    }

    private static func remainder(_ wanted: CGFloat, after moved: CGFloat) -> CGFloat {
        let remainder = wanted - moved
        return abs(remainder) < 0.01 ? 0 : remainder
    }

    private static func resisted(_ excess: CGFloat, in length: CGFloat) -> CGFloat {
        excess * length * edgeResistance / (length + edgeResistance * abs(excess))
    }

    private func settled(_ value: CGFloat, desktop: CGFloat, visible: CGFloat) -> CGFloat {
        guard visible < desktop else { return desktop / 2 }
        return min(max(value, visible / 2), desktop - visible / 2)
    }
}
