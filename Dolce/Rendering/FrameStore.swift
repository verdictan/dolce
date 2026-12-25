import CoreVideo
import Metal
import Synchronization

/// The protocol thread writes `pixels`. The screen shows `texture`, which changes only when an update is complete.
final class FrameStore: Desktop, @unchecked Sendable {
    private static let maximumSeparateCopies = 256

    let width: Int
    let height: Int
    let columns: Int
    let rows: Int
    let pixels: UnsafeMutablePointer<UInt32>
    let texture: any MTLTexture
    private let buffer: any MTLBuffer
    private var changes: [PixelRectangle] = []
    private let newestArrival = Mutex(0.0)

    var arrival: Double {
        get { newestArrival.withLock { $0 } }
        set { newestArrival.withLock { $0 = newValue } }
    }

    var bounds: PixelRectangle { PixelRectangle(x: 0, y: 0, width: columns, height: rows) }

    convenience init(width: Int, height: Int) throws {
        try self.init(columns: width, rows: height, desktop: (width, height))
    }

    init(columns: Int, rows: Int, desktop: (width: Int, height: Int)) throws {
        guard Graphics.textureSides.contains(columns), Graphics.textureSides.contains(rows) else {
            throw RFBError.desktopTooLarge
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: columns, height: rows, mipmapped: false
        )
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        guard let buffer = Graphics.shared.device.makeBuffer(length: columns * rows * 4, options: .storageModeShared),
              let texture = Graphics.shared.device.makeTexture(descriptor: descriptor)
        else { throw RFBError.desktopTooLarge }
        self.columns = columns
        self.rows = rows
        width = desktop.width
        height = desktop.height
        self.buffer = buffer
        self.texture = texture
        pixels = buffer.contents().bindMemory(to: UInt32.self, capacity: columns * rows)
        // New GPU memory contains random colors. Thus, make the buffer black first.
        markChanged(bounds)
        _ = presentChanges()
    }

    /// An update can write at the same time. The subsequent picture then corrects this one.
    func smallPicture() -> CVPixelBuffer? {
        SmallPicture.make(width: columns, height: rows) { x, y in
            let pixel = pixels[y * columns + x]
            return SIMD3(Int32(pixel >> 16 & 0xFF), Int32(pixel >> 8 & 0xFF), Int32(pixel & 0xFF))
        }
    }

    func markChanged(_ rectangle: PixelRectangle) {
        if rectangle.width > 0, rectangle.height > 0 { changes.append(rectangle) }
    }

    func copyRow(from source: UnsafeRawBufferPointer, sourceRow: Int, rectangle: PixelRectangle) {
        guard rectangle.width > 0, let base = source.baseAddress else { return }
        let rowBytes = rectangle.width * 4
        let target = pixels + (rectangle.y + sourceRow) * columns + rectangle.x
        UnsafeMutableRawPointer(target).copyMemory(from: base + sourceRow * rowBytes, byteCount: rowBytes)
    }

    /// The result is false if there is no new picture.
    func presentChanges() -> Bool {
        guard !changes.isEmpty else { return false }
        guard GraphicsAccess.isAllowed else {
            changes = [bounds]
            return false
        }
        if changes.count > Self.maximumSeparateCopies {
            changes = [bounds]
        }
        guard let commands = Graphics.shared.queue.makeCommandBuffer(),
              let copy = commands.makeBlitCommandEncoder() else { return false }
        for change in changes {
            copy.copy(
                from: buffer, sourceOffset: (change.y * columns + change.x) * 4,
                sourceBytesPerRow: columns * 4, sourceBytesPerImage: columns * change.height * 4,
                sourceSize: MTLSize(width: change.width, height: change.height, depth: 1),
                to: texture, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: change.x, y: change.y, z: 0)
            )
        }
        copy.endEncoding()
        commands.commit()
        // The next update writes to the same buffer. Thus, the copy must be complete first.
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return false }
        changes.removeAll(keepingCapacity: true)
        return true
    }
}
