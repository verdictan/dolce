import CoreGraphics

struct CursorShape: Sendable {
    var width: Int
    var height: Int
    var hotspotX: Int
    var hotspotY: Int
    var desktopPixelsPerPixel: CGFloat = 1
    var pixelsPerPoint: CGFloat = 1
    var premultipliedBGRA: [UInt32]
}
