/// Makes pictures from the packets of one strip (RFC 7798). Apple adds a sequence number to each packet.
struct PictureAssembler {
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
