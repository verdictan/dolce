import Foundation

/// One HEVC picture. It contains one horizontal strip of the display.
struct CodedPicture {
    enum ParameterSet: UInt8, CaseIterable { case video = 32, sequence = 33, picture = 34 }

    var strip = 0
    var order: UInt16 = 0
    var timestamp: UInt32 = 0
    var units: [[UInt8]] = []

    var isKeyFrame: Bool { strip == 0 && units.contains { (19...20).contains(Self.kind(of: $0[0])) } }

    var parameterSets: [[UInt8]] {
        ParameterSet.allCases.compactMap { set in units.first { Self.kind(of: $0[0]) == set.rawValue } }
    }

    var codedSize: Int { units.reduce(0) { $0 + $1.count } }

    var imageUnits: [[UInt8]] { units.filter { Self.kind(of: $0[0]) < ParameterSet.video.rawValue } }

    static func kind(of firstByte: UInt8) -> UInt8 { firstByte >> 1 & 0x3F }
}

/// Makes pictures from the packets of one strip (RFC 7798). Apple adds a sequence number to each packet.
private struct PictureAssembler {
    struct Result {
        var hasGap = false
        var picture: CodedPicture?
    }

    private static let aggregate: UInt8 = 48
    private static let fragment: UInt8 = 49
    private static let orderLength = 2

    let strip: Int
    private var expected: UInt16?
    private var isDamaged = false
    private var current = CodedPicture()
    private var openUnit: [UInt8]?

    init(strip: Int) { self.strip = strip }

    mutating func add(_ packet: MediaPacket) -> Result {
        var result = Result()
        if let expected, packet.sequence != expected {
            result.hasGap = true
            discard()
            isDamaged = true
        }
        expected = packet.sequence &+ 1
        if !isDamaged {
            current.strip = strip
            current.timestamp = packet.timestamp
            isDamaged = !addPayload(packet.payload)
        }
        if packet.endsPicture {
            if !isDamaged, !current.units.isEmpty { result.picture = current }
            discard()
            isDamaged = false
        }
        return result
    }

    private mutating func discard() {
        current = CodedPicture()
        openUnit = nil
    }

    private mutating func addPayload(_ payload: UnsafeRawBufferPointer) -> Bool {
        guard payload.count > 5 else { return false }
        let kind = CodedPicture.kind(of: payload[0])
        let orderStart = kind == Self.fragment ? 3 : 2
        let content = orderStart + Self.orderLength
        current.order = payload.bigEndian(at: orderStart)
        switch kind {
        case Self.aggregate:
            var offset = content
            while offset + 2 <= payload.count {
                let size = Int(payload.bigEndian(at: offset, as: UInt16.self))
                offset += 2
                guard size > 2, offset + size <= payload.count else { return false }
                current.units.append(Array(payload[offset..<(offset + size)]))
                offset += size
            }
        case Self.fragment:
            let header = payload[2]
            if header & 0x80 != 0 { openUnit = [payload[0] & 0x81 | (header & 0x3F) << 1, payload[1]] }
            guard openUnit != nil else { return false }
            openUnit?.append(contentsOf: payload[content...])
            if header & 0x40 != 0, let finished = openUnit {
                current.units.append(finished)
                openUnit = nil
            }
        default:
            current.units.append(Array(payload[..<2]) + payload[content...])
        }
        return true
    }
}

/// Puts the pictures of all strips in the sequence for the decoder. All strips are one HEVC stream. Thus, a loss in one strip stops all strips.
struct StripStream {
    static let stripCount = 4

    enum Result { case incomplete, picture(CodedPicture), lost }

    /// The source numbers of the strips increase from this number.
    private(set) var source: UInt32?
    private var strips: [PictureAssembler] = []
    private var nextOrder: UInt16?
    private var missingKeyFrameStrips: Set<Int> = []

    var isIntact: Bool { nextOrder != nil && missingKeyFrameStrips.isEmpty }

    mutating func add(_ packet: MediaPacket) -> Result {
        let strip = strip(of: packet)
        let result = strips[strip].add(packet)
        if result.hasGap { nextOrder = nil }
        guard let picture = result.picture else { return result.hasGap ? .lost : .incomplete }
        if picture.isKeyFrame {
            missingKeyFrameStrips = Set(1..<Self.stripCount)
        } else if picture.order == nextOrder {
            missingKeyFrameStrips.remove(strip)
        } else {
            nextOrder = nil
            return .lost
        }
        nextOrder = picture.order &+ 1
        return .picture(picture)
    }

    mutating func waitForKeyFrame() { nextOrder = nil }

    private mutating func strip(of packet: MediaPacket) -> Int {
        if let source, packet.source &- source < Self.stripCount { return Int(packet.source &- source) }
        self = Self()
        source = packet.source
        strips = (0..<Self.stripCount).map(PictureAssembler.init)
        return 0
    }
}
