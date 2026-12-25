import CoreVideo

/// Makes a smaller picture without the GPU, because iOS refuses the GPU in the background.
enum SmallPicture {
    static let maximumWidth = 960

    /// Each pixel of the result is the mean of four pixels in its part of the source.
    static func make(
        width: Int, height: Int, maximumWidth: Int = maximumWidth, color: (_ x: Int, _ y: Int) -> SIMD3<Int32>
    ) -> CVPixelBuffer? {
        let step = max(1, (width + maximumWidth - 1) / maximumWidth)
        let (columns, rows) = (width / step, height / step)
        var result: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        guard columns > 0, rows > 0,
              CVPixelBufferCreate(nil, columns, rows, kCVPixelFormatType_32BGRA, attributes, &result) == kCVReturnSuccess,
              let result else { return nil }
        CVPixelBufferLockBaseAddress(result, [])
        defer { CVPixelBufferUnlockBaseAddress(result, []) }
        guard let base = CVPixelBufferGetBaseAddress(result) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(result)
        let half = step / 2
        for row in 0..<rows {
            let line = (base + row * rowBytes).assumingMemoryBound(to: UInt32.self)
            let y = row * step
            for column in 0..<columns {
                let x = column * step
                let sum = color(x, y) &+ color(x + half, y) &+ color(x, y + half) &+ color(x + half, y + half)
                line[column] = 0xFF00_0000 | UInt32(sum.x >> 2) << 16 | UInt32(sum.y >> 2) << 8 | UInt32(sum.z >> 2)
            }
        }
        return result
    }
}
