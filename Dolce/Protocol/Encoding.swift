enum Encoding: Int32 {
    case zlib = 6
    case zrle = 16
    case raw = 0
    /// An Apple encoding: zlib data with big-endian 5-5-5 pixels.
    case zlibRGB555 = 1002
    case cursorShape = -239
    case cursorPosition = -232
    case desktopSize = -223

    /// The Mac uses the first pixel encoding for all rectangles.
    static let exactColor: [Encoding] = [.zlib, .zrle, .raw, .cursorShape, .cursorPosition, .desktopSize]
    static let reducedColor: [Encoding] = [.zlibRGB555] + exactColor
}
