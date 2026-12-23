import Metal
@testable import Dolce

/// Copies a private texture to memory that the test can read.
func readPixels(_ texture: any MTLTexture) -> [UInt32] {
    let buffer = Graphics.shared.device.makeBuffer(length: texture.width * texture.height * 4, options: .storageModeShared)!
    let commands = Graphics.shared.queue.makeCommandBuffer()!
    let copy = commands.makeBlitCommandEncoder()!
    copy.copy(
        from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
        sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1), to: buffer, destinationOffset: 0,
        destinationBytesPerRow: texture.width * 4, destinationBytesPerImage: buffer.length
    )
    copy.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    let count = texture.width * texture.height
    return Array(UnsafeBufferPointer(start: buffer.contents().bindMemory(to: UInt32.self, capacity: count), count: count))
}
