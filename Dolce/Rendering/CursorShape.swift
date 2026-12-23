struct CursorShape: Sendable {
    var width: Int
    var height: Int
    var hotspotX: Int
    var hotspotY: Int
    var desktopPixelsPerPixel = 1
    var pixelsPerPoint = 1
    var premultipliedBGRA: [UInt32]
}
