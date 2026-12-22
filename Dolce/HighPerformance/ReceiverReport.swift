import Foundation

enum ReceiverReport {
    private static let applicationPacket: UInt8 = 204
    private static let feedbackPacket: UInt8 = 206

    static func alive(from source: UInt32) -> Data { packet(0x80, 201, source) }

    /// The Mac stops the repeats of a still picture when it is acknowledged.
    static func acknowledge(_ picture: UInt16, from source: UInt32) -> Data {
        let acknowledgement: UInt32 = 5
        return packet(0x80, applicationPacket, source, acknowledgement, UInt32(picture))
    }

    static func requestKeyFrame(of media: UInt32, from source: UInt32) -> Data {
        packet(0x81, feedbackPacket, source, media)
    }

    static func rate(_ words: [UInt32], from source: UInt32) -> Data {
        packet(0x80, applicationPacket, source, words)
    }

    private static func packet(_ first: UInt8, _ type: UInt8, _ source: UInt32, _ words: UInt32...) -> Data {
        packet(first, type, source, words)
    }

    private static func packet(_ first: UInt8, _ type: UInt8, _ source: UInt32, _ words: [UInt32]) -> Data {
        var data = Data([first, type])
        data.append(bigEndian: UInt16(words.count + 1))
        data.append(bigEndian: source)
        for word in words { data.append(bigEndian: word) }
        return data
    }
}

/// Measures how much the network delays the video. The Mac sets its bit rate from these reports.
struct RateMonitor {
    private static let videoClock = 24_000.0
    private static let bandwidthInKilobits: UInt32 = 60_000
    private static let name: UInt32 = 0x5243_544C
    private static let layout: UInt32 = 0x8500_0004
    private static let implausibleLag = 30.0

    private struct Origin {
        var source: UInt32
        var time: Double
    }

    private var origin: Origin?
    private var newestTimestamp: UInt32 = 0
    private var latest = (timestamp: UInt32(0), time: 0.0)
    private var ticks = 0.0
    private var receivedPackets: UInt32 = 0
    private var shortAverage = 0.0
    private var longAverage = 0.0
    private(set) var delay = 0.0

    mutating func received(_ packet: MediaPacket, of stream: UInt32, at time: Double) {
        if origin?.source != stream {
            self = Self()
            restart(packet, of: stream, at: time)
        }
        receivedPackets &+= 1
        latest = (packet.timestamp, time)
        let step = Int32(bitPattern: packet.timestamp &- newestTimestamp)
        guard step > 0, let origin else { return }
        newestTimestamp = packet.timestamp
        ticks += Double(step)
        let lag = time - origin.time - ticks / Self.videoClock
        guard lag - shortAverage <= Self.implausibleLag, longAverage - lag <= Self.implausibleLag else {
            return restart(packet, of: stream, at: time)
        }
        longAverage = 0.9999 * longAverage + 0.0001 * lag
        shortAverage = 0.9 * shortAverage + 0.1 * lag
        if shortAverage < longAverage { longAverage = shortAverage }
        delay = shortAverage - longAverage
    }

    func report(from source: UInt32, at time: Double) -> Data? {
        guard origin != nil else { return nil }
        let heldMilliseconds = UInt32(min(max(time - latest.time, 0) * 1000, 65535))
        let clock = UInt32(truncatingIfNeeded: Int(time * 1024)) & 0xFFFF
        return ReceiverReport.rate([
            Self.name,
            Self.layout,
            (latest.timestamp >> 8 & 0xFFFF) << 16,
            heldMilliseconds,
            clock << 16 | UInt32(min(delay * 8192, 65535)),
            (receivedPackets & 0xFFF) << 16 | Self.bandwidthInKilobits,
        ], from: source)
    }

    private mutating func restart(_ packet: MediaPacket, of stream: UInt32, at time: Double) {
        origin = Origin(source: stream, time: time)
        newestTimestamp = packet.timestamp
        (ticks, shortAverage, longAverage, delay) = (0, 0, 0, 0)
    }
}
