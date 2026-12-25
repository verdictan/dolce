import CoreGraphics
import Metal
import QuartzCore

@MainActor
final class DesktopRenderer {
    private struct Quad {
        var rectangle: SIMD4<Float>
        var viewSize: SIMD2<Float>
        var texelsPerPixel: Float
        var unused: Float = 0

        init(_ rectangle: CGRect, in size: CGSize, texelsPerPixel: CGFloat) {
            self.rectangle = SIMD4(
                Float(rectangle.minX), Float(rectangle.minY), Float(rectangle.width), Float(rectangle.height)
            )
            viewSize = SIMD2(Float(size.width), Float(size.height))
            self.texelsPerPixel = Float(texelsPerPixel)
        }
    }

    private let desktopPipeline: any MTLRenderPipelineState
    private let cursorPipeline: any MTLRenderPipelineState
    private var cursorTexture: (any MTLTexture)?
    private var cursorShape = DesktopRenderer.arrow
    private var measuredArrival = 0.0
    /// Gets the times of the arrival of a picture and of its appearance on the screen. It runs on a thread of Metal.
    var onPresented: (@Sendable (_ arrival: Double, _ appearance: Double) -> Void)?

    init() {
        let library = Graphics.shared.device.makeDefaultLibrary()!
        func makePipeline(_ fragment: String, blends: Bool) -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "quadVertex")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = blends
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try! Graphics.shared.device.makeRenderPipelineState(descriptor: descriptor)
        }
        desktopPipeline = makePipeline("desktopFragment", blends: false)
        cursorPipeline = makePipeline("cursorFragment", blends: true)
        setCursor(Self.arrow)
    }

    func setCursor(_ shape: CursorShape) {
        cursorShape = shape
        guard shape.width > 0, shape.height > 0 else {
            cursorTexture = nil
            return
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: shape.width, height: shape.height, mipmapped: false
        )
        cursorTexture = Graphics.shared.device.makeTexture(descriptor: descriptor)
        cursorTexture?.replace(
            region: MTLRegionMake2D(0, 0, shape.width, shape.height), mipmapLevel: 0,
            withBytes: shape.premultipliedBGRA, bytesPerRow: shape.width * 4
        )
    }

    func draw(_ desktop: any Desktop, viewport: Viewport, pointer: CGPoint, on layer: CAMetalLayer) -> Bool {
        let interval = Profiling.signposter.beginInterval("Draw")
        defer { Profiling.signposter.endInterval("Draw", interval) }
        guard let drawable = layer.nextDrawable(), let commands = Graphics.shared.queue.makeCommandBuffer() else {
            return false
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }

        let screen = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        let visible = viewport.area.intersection(CGRect(origin: .zero, size: screen))
        guard !visible.isEmpty else {
            encoder.endEncoding()
            return false
        }
        encoder.setScissorRect(MTLScissorRect(
            x: Int(visible.minX), y: Int(visible.minY), width: Int(visible.width), height: Int(visible.height)
        ))
        encoder.setRenderPipelineState(desktopPipeline)
        let frame = viewport.frame
        let texelsPerPixel = CGFloat(desktop.texture.width) / frame.width
        drawQuad(Quad(frame, in: screen, texelsPerPixel: texelsPerPixel), desktop.texture, encoder)

        if let cursorTexture {
            let position = viewport.screenPoint(pointer)
            let sizeOnDesktop = viewport.scale * cursorShape.desktopPixelsPerPixel
            let smallestReadableSize = layer.contentsScale / cursorShape.pixelsPerPoint
            let scale = max(sizeOnDesktop, smallestReadableSize)
            let rectangle = CGRect(
                x: position.x - CGFloat(cursorShape.hotspotX) * scale,
                y: position.y - CGFloat(cursorShape.hotspotY) * scale,
                width: CGFloat(cursorShape.width) * scale,
                height: CGFloat(cursorShape.height) * scale
            )
            encoder.setRenderPipelineState(cursorPipeline)
            drawQuad(Quad(rectangle, in: screen, texelsPerPixel: 1 / scale), cursorTexture, encoder)
        }
        encoder.endEncoding()
        // The simulator does not report the time of a picture on the screen.
        #if !targetEnvironment(simulator)
        let arrival = desktop.arrival
        if arrival > measuredArrival, let onPresented {
            measuredArrival = arrival
            drawable.addPresentedHandler { drawable in
                if drawable.presentedTime > 0 { onPresented(arrival, drawable.presentedTime) }
            }
        }
        #endif
        commands.present(drawable)
        commands.commit()
        return true
    }

    func picture(of desktop: any Desktop, maximumWidth: Int) async -> CGImage? {
        let width = min(desktop.width, maximumWidth)
        let height = max(1, desktop.height * width / desktop.width)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        let pass = MTLRenderPassDescriptor()
        guard let texture = Graphics.shared.device.makeTexture(descriptor: descriptor),
              let commands = Graphics.shared.queue.makeCommandBuffer() else { return nil }
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let size = CGSize(width: width, height: height)
        encoder.setRenderPipelineState(desktopPipeline)
        drawQuad(
            Quad(CGRect(origin: .zero, size: size), in: size, texelsPerPixel: CGFloat(desktop.texture.width) / size.width),
            desktop.texture, encoder
        )
        encoder.endEncoding()
        let isComplete = await withCheckedContinuation { continuation in
            commands.addCompletedHandler { continuation.resume(returning: $0.status == .completed) }
            commands.commit()
        }
        guard isComplete else { return nil }

        let bytesPerRow = width * 4
        var bytes = Data(count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes {
            texture.getBytes(
                $0.baseAddress!, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0
            )
        }
        guard let provider = CGDataProvider(data: bytes as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)
                .union(.byteOrder32Little),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    private func drawQuad(_ quad: Quad, _ texture: any MTLTexture, _ encoder: any MTLRenderCommandEncoder) {
        var quad = quad
        encoder.setVertexBytes(&quad, length: MemoryLayout<Quad>.stride, index: 0)
        encoder.setFragmentBytes(&quad, length: MemoryLayout<Quad>.stride, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    nonisolated static let arrow: CursorShape = {
        let (width, height) = (28, 42)
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.addLines(between: [
                CGPoint(x: 2, y: 2), CGPoint(x: 2, y: 34), CGPoint(x: 9, y: 27), CGPoint(x: 14, y: 39),
                CGPoint(x: 20, y: 36), CGPoint(x: 15, y: 25), CGPoint(x: 25, y: 25),
            ])
            context.closePath()
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.setStrokeColor(CGColor(gray: 1, alpha: 1))
            context.setLineWidth(2)
            context.setLineJoin(.round)
            context.drawPath(using: .fillStroke)
        }
        return CursorShape(
            width: width, height: height, hotspotX: 2, hotspotY: 2, pixelsPerPoint: 2, premultipliedBGRA: pixels
        )
    }()
}
