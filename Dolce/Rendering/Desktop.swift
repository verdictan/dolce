import Metal

protocol Desktop: AnyObject, Sendable {
    var width: Int { get }
    var height: Int { get }
    var texture: any MTLTexture { get }
}

struct CursorShape: Sendable {
    var width: Int
    var height: Int
    var hotspotX: Int
    var hotspotY: Int
    var desktopPixelsPerPixel = 1
    var premultipliedBGRA: [UInt32]
}
