import Foundation

enum ReceiverReport {
    private static let applicationPacket: UInt8 = 204
    private static let feedbackPacket: UInt8 = 206

    static func alive(from source: UInt32) -> Data { packet(0x80, 201, source) }

    /// The Mac sends a still picture again and again until it gets this report.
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
