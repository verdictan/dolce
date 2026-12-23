import Metal

struct PixelRectangle: Sendable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    func union(_ other: PixelRectangle) -> PixelRectangle {
        let (left, top) = (min(x, other.x), min(y, other.y))
        return PixelRectangle(
            x: left, y: top,
            width: max(x + width, other.x + other.width) - left,
            height: max(y + height, other.y + other.height) - top
        )
    }
}

struct Graphics: @unchecked Sendable {
    static let shared = Graphics()
    let device: any MTLDevice
    let queue: any MTLCommandQueue

    private init() {
        device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue()!
    }
}

/// The protocol thread writes `pixels`. The screen shows `texture`, which changes only when an update is complete.
final class FrameStore: Desktop, @unchecked Sendable {
    private static let maximumSide = 16384
    private static let maximumSeparateCopies = 256

    let width: Int
    let height: Int
    let pixels: UnsafeMutablePointer<UInt32>
    let texture: any MTLTexture
    private let buffer: any MTLBuffer
    private var changes: [PixelRectangle] = []

    var bounds: PixelRectangle { PixelRectangle(x: 0, y: 0, width: width, height: height) }

    init(width: Int, height: Int) throws {
        guard (1...Self.maximumSide).contains(width), (1...Self.maximumSide).contains(height) else {
            throw RFBError.desktopTooLarge
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        guard let buffer = Graphics.shared.device.makeBuffer(length: width * height * 4, options: .storageModeShared),
              let texture = Graphics.shared.device.makeTexture(descriptor: descriptor)
        else { throw RFBError.desktopTooLarge }
        self.width = width
        self.height = height
        self.buffer = buffer
        self.texture = texture
        pixels = buffer.contents().bindMemory(to: UInt32.self, capacity: width * height)
        // New GPU memory contains random colors. Thus, make the buffer black first.
        markChanged(bounds)
        _ = presentChanges()
    }

    func markChanged(_ rectangle: PixelRectangle) {
        if rectangle.width > 0, rectangle.height > 0 { changes.append(rectangle) }
    }

    func copyRow(from source: UnsafeRawBufferPointer, sourceRow: Int, rectangle: PixelRectangle) {
        guard rectangle.width > 0, let base = source.baseAddress else { return }
        let rowBytes = rectangle.width * 4
        let target = pixels + (rectangle.y + sourceRow) * width + rectangle.x
        UnsafeMutableRawPointer(target).copyMemory(from: base + sourceRow * rowBytes, byteCount: rowBytes)
    }

    func expandRow(fromRGB555 source: UnsafeRawBufferPointer, sourceRow: Int, rectangle: PixelRectangle) {
        guard rectangle.width > 0, let base = source.baseAddress else { return }
        let line = (base + sourceRow * rectangle.width * 2).assumingMemoryBound(to: UInt16.self)
        let target = pixels + (rectangle.y + sourceRow) * width + rectangle.x
        for column in 0..<rectangle.width {
            let color = UInt32(UInt16(bigEndian: line[column]))
            let high = (color & 0x7C00) << 9 | (color & 0x03E0) << 6 | (color & 0x001F) << 3
            target[column] = 0xFF00_0000 | high | (high >> 5 & 0x0007_0707)
        }
    }

    /// The result is false if there is no new picture.
    func presentChanges() -> Bool {
        guard !changes.isEmpty else { return false }
        if changes.count > Self.maximumSeparateCopies {
            changes = [bounds]
        }
        guard let commands = Graphics.shared.queue.makeCommandBuffer(),
              let copy = commands.makeBlitCommandEncoder() else { return false }
        for change in changes {
            copy.copy(
                from: buffer, sourceOffset: (change.y * width + change.x) * 4,
                sourceBytesPerRow: width * 4, sourceBytesPerImage: width * change.height * 4,
                sourceSize: MTLSize(width: change.width, height: change.height, depth: 1),
                to: texture, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: change.x, y: change.y, z: 0)
            )
        }
        copy.endEncoding()
        commands.commit()
        // The next update writes to the same buffer. Thus, the copy must be complete first.
        commands.waitUntilCompleted()
        changes.removeAll(keepingCapacity: true)
        return true
    }
}
