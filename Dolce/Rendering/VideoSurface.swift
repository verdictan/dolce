import CoreVideo
import Metal
import Synchronization

/// The newest video picture as an RGB texture.
final class VideoSurface: Desktop, @unchecked Sendable {
    let size: VirtualDisplay
    let texture: any MTLTexture
    private let pipeline: any MTLRenderPipelineState
    private let textureCache: CVMetalTextureCache
    private let newestArrival = Mutex(0.0)
    private let newestStrips = Mutex<[Int: Strip]>([:])

    var arrival: Double {
        get { newestArrival.withLock { $0 } }
        set { newestArrival.withLock { $0 = newValue } }
    }

    var width: Int { size.width }
    var height: Int { size.height }

    private struct Strip: @unchecked Sendable { let image: CVPixelBuffer }

    private struct ImagePlanes: @unchecked Sendable {
        let image: CVPixelBuffer
        let brightness: CVMetalTexture
        let color: CVMetalTexture
    }

    /// Core Video crashes if the cache goes away while its textures do.
    private final class Drawing: @unchecked Sendable {
        var planes: [ImagePlanes] = []
        private let textureCache: CVMetalTextureCache

        init(_ textureCache: CVMetalTextureCache) {
            self.textureCache = textureCache
        }

        deinit {
            planes.removeAll()
        }
    }

    init(_ size: VirtualDisplay) throws {
        guard Graphics.textureSides.contains(size.width), Graphics.textureSides.contains(size.height) else {
            throw RFBError.desktopTooLarge
        }
        let device = Graphics.shared.device
        let description = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size.width, height: size.height, mipmapped: false
        )
        description.storageMode = .private
        description.usage = [.shaderRead, .renderTarget]
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let texture = device.makeTexture(descriptor: description), let cache else { throw RFBError.desktopTooLarge }
        let library = device.makeDefaultLibrary()!
        let pipelineDescription = MTLRenderPipelineDescriptor()
        pipelineDescription.vertexFunction = library.makeFunction(name: "videoVertex")
        pipelineDescription.fragmentFunction = library.makeFunction(name: "videoFragment")
        pipelineDescription.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescription)
        self.size = size
        self.texture = texture
        textureCache = cache
    }

    /// Draws the changed strips on top of the previous picture. Subsequent commands on the same queue get the full result.
    func show(_ strips: [Int: CVPixelBuffer]) -> Bool {
        let newest = strips.mapValues(Strip.init)
        newestStrips.withLock { $0.merge(newest) { $1 } }
        guard GraphicsAccess.isAllowed else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let commands = Graphics.shared.queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        let interval = Profiling.signposter.beginInterval("Convert")
        encoder.setRenderPipelineState(pipeline)
        let drawing = Drawing(textureCache)
        for (strip, image) in strips {
            var firstRow = UInt32(strip * CVPixelBufferGetHeight(image))
            let rows = min(CVPixelBufferGetHeight(image), height - Int(firstRow))
            guard rows > 0, CVPixelBufferGetWidth(image) >= width,
                  let brightness = plane(0, of: image, .r8Unorm), let color = plane(1, of: image, .rg8Unorm)
            else { continue }
            encoder.setScissorRect(MTLScissorRect(x: 0, y: Int(firstRow), width: width, height: rows))
            encoder.setFragmentBytes(&firstRow, length: MemoryLayout<UInt32>.size, index: 0)
            encoder.setFragmentTexture(CVMetalTextureGetTexture(brightness), index: 0)
            encoder.setFragmentTexture(CVMetalTextureGetTexture(color), index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            drawing.planes.append(ImagePlanes(image: image, brightness: brightness, color: color))
        }
        encoder.endEncoding()
        let isComplete = drawing.planes.count == strips.count
        commands.addCompletedHandler { _ in
            Profiling.signposter.endInterval("Convert", interval)
            withExtendedLifetime(drawing) {}
        }
        commands.commit()
        return isComplete
    }

    func smallPicture() -> CVPixelBuffer? {
        let images = newestStrips.withLock { $0 }.sorted { $0.key < $1.key }.map(\.value.image)
        guard let first = images.first else { return nil }
        let stripHeight = CVPixelBufferGetHeight(first)
        guard images.count * stripHeight >= height, images.allSatisfy({ CVPixelBufferGetWidth($0) >= width }) else { return nil }
        images.forEach { CVPixelBufferLockBaseAddress($0, .readOnly) }
        defer { images.forEach { CVPixelBufferUnlockBaseAddress($0, .readOnly) } }
        let planes = images.map { image in
            (0...1).map { plane in
                (CVPixelBufferGetBaseAddressOfPlane(image, plane)!.assumingMemoryBound(to: UInt8.self),
                 CVPixelBufferGetBytesPerRowOfPlane(image, plane))
            }
        }
        return SmallPicture.make(width: width, height: height) { x, y in
            let (brightness, color) = (planes[y / stripHeight][0], planes[y / stripHeight][1])
            let row = y % stripHeight
            let light = Int32(brightness.0[row * brightness.1 + x]) << 10
            let blue = Int32(color.0[row * color.1 + 2 * x]) - 128
            let red = Int32(color.0[row * color.1 + 2 * x + 1]) - 128
            // BT.709 with 10 bits after the point, as in the shader.
            let result = SIMD3(light + 1613 * red, light - 192 * blue - 479 * red, light + 1900 * blue)
            return (result &>> 10).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255))
        }
    }

    private func plane(_ index: Int, of image: CVPixelBuffer, _ format: MTLPixelFormat) -> CVMetalTexture? {
        var result: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            nil, textureCache, image, nil, format,
            CVPixelBufferGetWidthOfPlane(image, index), CVPixelBufferGetHeightOfPlane(image, index), index, &result
        )
        return result
    }
}
