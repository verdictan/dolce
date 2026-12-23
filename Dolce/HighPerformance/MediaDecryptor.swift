/// Decrypts each media packet in its own memory. The result is nil if a packet is late, a duplicate or not authentic.
final class MediaDecryptor {
    private let cipher: PacketCipher
    private var newestIndex: [UInt32: UInt64] = [:]

    init(masterKey: [UInt8]) { cipher = PacketCipher(masterKey: masterKey, purpose: .media) }

    func decrypt(_ bytes: UnsafeMutableRawBufferPointer) -> MediaPacket? {
        let packet = UnsafeRawBufferPointer(bytes)
        guard packet.count >= 12 + PacketCipher.tagLength, packet[0] >> 6 == 2 else { return nil }
        var start = 12 + 4 * Int(packet[0] & 0x0F)
        let end = packet.count - PacketCipher.tagLength
        if packet[0] & 0x10 != 0 {
            guard start + 4 <= end else { return nil }
            start += 4 + 4 * Int(packet.bigEndian(at: start + 2, as: UInt16.self))
        }
        guard start <= end else { return nil }

        let sequence: UInt16 = packet.bigEndian(at: 2)
        let source: UInt32 = packet.bigEndian(at: 8)
        let index = fullIndex(sequence, source)
        let tag = cipher.tag(UnsafeRawBufferPointer(rebasing: packet[..<end]), rollover: UInt32(truncatingIfNeeded: index >> 16))
        guard tag.elementsEqual(packet[end...]) else { return nil }
        if let newest = newestIndex[source], index <= newest { return nil }
        newestIndex[source] = index

        cipher.apply(to: UnsafeMutableRawBufferPointer(rebasing: bytes[start..<end]), source: source, index: index)
        return MediaPacket(
            sequence: sequence, timestamp: packet.bigEndian(at: 4), source: source,
            payloadType: packet[1] & 0x7F, endsPicture: packet[1] & 0x80 != 0,
            payload: UnsafeRawBufferPointer(rebasing: packet[start..<end])
        )
    }

    private func fullIndex(_ sequence: UInt16, _ source: UInt32) -> UInt64 {
        guard let newest = newestIndex[source] else { return UInt64(sequence) }
        let distance = Int16(bitPattern: sequence &- UInt16(truncatingIfNeeded: newest))
        return UInt64(max(0, Int64(newest) + Int64(distance)))
    }
}
