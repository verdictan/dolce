import CoreGraphics

/// The Mac sends each pointer image one time, and then only its identifier.
final class PointerImageDecoder {
    private static let maximumSide = 1024
    private static let maximumBytes = 8 << 20

    private let desktopPixelsPerPixel: CGFloat
    private var images: [UInt32: CursorShape] = [:]

    init(desktopPixelsPerPixel: CGFloat) { self.desktopPixelsPerPixel = desktopPixelsPerPixel }

    func decode(from reader: any ByteReader, hotspot: (x: Int, y: Int), width: Int, height: Int) throws -> CursorShape? {
        let identifier = try reader.readUInt32()
        let length = Int(try reader.readUInt32())
        guard length <= Self.maximumBytes else { throw RFBError.corruptData("pointer length \(length)") }
        let compressed = try reader.read(length)
        guard !compressed.isEmpty else { return images[identifier] }
        guard width <= Self.maximumSide, height <= Self.maximumSide else { throw RFBError.corruptData("pointer size") }

        let count = width * height
        let planes = try Inflater.inflate(compressed, size: count * 5)
        let pixels = (0..<count).map { index in
            (0..<3).reduce(UInt32(planes[count * 4 + index]) << 24) { pixel, channel in
                pixel | UInt32(planes[index * 4 + channel]) << (channel * 8)
            }
        }
        let shape = CursorShape(
            width: width, height: height, hotspotX: hotspot.x, hotspotY: hotspot.y,
            desktopPixelsPerPixel: desktopPixelsPerPixel, premultipliedBGRA: pixels
        )
        images[identifier] = shape
        return shape
    }
}
