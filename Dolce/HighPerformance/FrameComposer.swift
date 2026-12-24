import CoreVideo
import Foundation
import os

/// Shows the strips of one frame together. A frame has only the changed strips, and the Mac does not send their quantity.
final class FrameComposer: @unchecked Sendable {
    typealias Schedule = @Sendable (DispatchQueue, DispatchTimeInterval, @escaping @Sendable () -> Void) -> Void

    private static let pauseInMotion: DispatchTimeInterval = .milliseconds(4)
    private static let pauseForSmallChange: DispatchTimeInterval = .milliseconds(1)
    private static let smallChange = 20_000

    private struct Image: @unchecked Sendable { let buffer: CVPixelBuffer }

    let surface: VideoSurface
    private let onFrame: @Sendable (VideoSurface) -> Void
    private let schedule: Schedule
    let queue = DispatchQueue(label: "dolce.composer", qos: .userInteractive)
    private var pending: [Int: CVPixelBuffer] = [:]
    private var pendingTimestamp: UInt32 = 0
    private var pendingCodedSize = 0
    private var pendingArrival = 0.0
    private var interval: OSSignpostIntervalState?
    private var addedStrips = 0
    private var neverShown = Set(0..<StripStream.stripCount)

    init(
        surface: VideoSurface,
        schedule: @escaping Schedule = { queue, pause, work in queue.asyncAfter(deadline: .now() + pause, execute: work) },
        onFrame: @escaping @Sendable (VideoSurface) -> Void
    ) {
        self.surface = surface
        self.schedule = schedule
        self.onFrame = onFrame
    }

    /// `arrival` is the time when the last packet of the strip arrived.
    func add(_ buffer: CVPixelBuffer, strip: Int, timestamp: UInt32, codedSize: Int, arrival: Double) {
        let image = Image(buffer: buffer)
        queue.async { [self] in
            if !pending.isEmpty, timestamp != pendingTimestamp { show() }
            if pending.isEmpty { interval = Profiling.signposter.beginInterval("Compose") }
            pendingTimestamp = timestamp
            pendingArrival = max(pendingArrival, arrival)
            pending[strip] = image.buffer
            pendingCodedSize += codedSize
            if pending.count == StripStream.stripCount { return show() }
            addedStrips += 1
            let newest = addedStrips
            let pause = pendingCodedSize < Self.smallChange ? Self.pauseForSmallChange : Self.pauseInMotion
            schedule(queue, pause) { [self] in
                if newest == addedStrips, !pending.isEmpty { show() }
            }
        }
    }

    private func show() {
        defer { (pending, pendingCodedSize, pendingArrival) = ([:], 0, 0) }
        if let interval { Profiling.signposter.endInterval("Compose", interval) }
        surface.arrival = pendingArrival
        guard surface.show(pending) else { return }
        neverShown.subtract(pending.keys)
        if neverShown.isEmpty { onFrame(surface) }
    }
}
