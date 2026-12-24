/// The video that arrived in one interval.
struct VideoStatistics: Sendable, Equatable {
    var receivedPackets = 0
    var lostPackets = 0
    var receivedBytes = 0
    var keyFrameRequests = 0
    /// The delay that the network adds above its shortest delay, in seconds.
    var addedDelay = 0.0
    var seconds = 0.0
    /// The rate that Dolce tells the Mac the network can carry.
    var rateLimitInMegabits = 0.0

    var megabitsPerSecond: Double { seconds > 0 ? Double(receivedBytes) * 8 / 1_000_000 / seconds : 0 }

    var lossPercent: Double {
        let sent = receivedPackets + lostPackets
        return sent > 0 ? Double(lostPackets) * 100 / Double(sent) : 0
    }
}

/// Counts the video packets. A step in the sequence numbers of one source shows lost packets.
struct VideoMeter {
    private static let largestGap: UInt16 = 0x8000

    private var statistics = VideoStatistics()
    private var nextSequence: [UInt32: UInt16] = [:]

    mutating func received(_ packet: MediaPacket, bytes: Int) {
        statistics.receivedPackets += 1
        statistics.receivedBytes += bytes
        if let expected = nextSequence[packet.source] {
            let gap = packet.sequence &- expected
            if gap < Self.largestGap { statistics.lostPackets += Int(gap) }
        }
        nextSequence[packet.source] = packet.sequence &+ 1
    }

    mutating func keyFrameRequested() { statistics.keyFrameRequests += 1 }

    /// The result is nil if no video arrived.
    mutating func take(addedDelay: Double, seconds: Double) -> VideoStatistics? {
        defer { statistics = VideoStatistics() }
        guard statistics.receivedPackets > 0 else { return nil }
        statistics.addedDelay = addedDelay
        statistics.seconds = seconds
        return statistics
    }
}
