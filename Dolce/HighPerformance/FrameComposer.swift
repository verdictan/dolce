import CoreVideo
import Foundation

/// Shows the strips of one frame together. A frame holds only the strips that changed, and nothing tells how many.
final class FrameComposer: @unchecked Sendable {
    private static let longestPause: DispatchTimeInterval = .milliseconds(8)

    private struct Image: @unchecked Sendable { let buffer: CVPixelBuffer }

    let surface: VideoSurface
    private let onFrame: @Sendable (VideoSurface) -> Void
    private let queue = DispatchQueue(label: "dolce.composer", qos: .userInteractive)
    private var pending: [Int: CVPixelBuffer] = [:]
    private var pendingTimestamp: UInt32 = 0
    private var addedStrips = 0
    private var neverShown = Set(0..<StripStream.stripCount)

    init(surface: VideoSurface, onFrame: @escaping @Sendable (VideoSurface) -> Void) {
        self.surface = surface
        self.onFrame = onFrame
    }

    func add(_ buffer: CVPixelBuffer, strip: Int, timestamp: UInt32) {
        let image = Image(buffer: buffer)
        queue.async { [self] in
            if !pending.isEmpty, timestamp != pendingTimestamp { show() }
            pendingTimestamp = timestamp
            pending[strip] = image.buffer
            if pending.count == StripStream.stripCount { return show() }
            addedStrips += 1
            let newest = addedStrips
            queue.asyncAfter(deadline: .now() + Self.longestPause) { [self] in
                if newest == addedStrips, !pending.isEmpty { show() }
            }
        }
    }

    private func show() {
        defer { pending = [:] }
        guard surface.show(pending) else { return }
        neverShown.subtract(pending.keys)
        if neverShown.isEmpty { onFrame(surface) }
    }
}
