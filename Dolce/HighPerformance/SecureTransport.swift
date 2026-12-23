import CommonCrypto
import Foundation

/// AES-256 counter mode with an 80-bit HMAC-SHA1 tag (RFC 3711 and RFC 6188).
final class PacketCipher {
    static let tagLength = 10
    private static let blockSize = 16
    private static let maximumBlocks = 4096

    enum Purpose: UInt8 { case media = 0, control = 3 }

    private let cipher: BlockCipher
    private let salt: UInt128
    private var authentication = CCHmacContext()
    private var counters = [UInt128](repeating: 0, count: PacketCipher.maximumBlocks)
    private var keyStream = [UInt128](repeating: 0, count: PacketCipher.maximumBlocks)

    init(masterKey: [UInt8], purpose: Purpose) {
        let master = BlockCipher(.encrypt, key: Array(masterKey.prefix(32)), mode: .separateBlocks)
        let masterSalt = masterKey.suffix(14).reduce(UInt128(0)) { $0 << 8 | UInt128($1) }
        func derive(_ label: UInt8, _ count: Int) -> [UInt8] {
            let start = (masterSalt ^ UInt128(purpose.rawValue + label) << 48) << 16
            let blocks = (0..<UInt128((count + 15) / 16)).flatMap { index in
                withUnsafeBytes(of: (start + index).bigEndian) { Array($0) }
            }
            return Array(master.update(blocks).prefix(count))
        }
        cipher = BlockCipher(.encrypt, key: derive(0, 32), mode: .separateBlocks)
        let authenticationKey = derive(1, 20)
        CCHmacInit(&authentication, CCHmacAlgorithm(kCCHmacAlgSHA1), authenticationKey, authenticationKey.count)
        salt = derive(2, 14).reduce(0) { $0 << 8 | UInt128($1) }
    }

    func apply(to bytes: UnsafeMutableRawBufferPointer, source: UInt32, index: UInt64) {
        guard let base = bytes.baseAddress else { return }
        let start = salt << 16 ^ UInt128(source) << 64 ^ UInt128(index) << 16
        let blockCount = (bytes.count + Self.blockSize - 1) / Self.blockSize
        for block in 0..<blockCount { counters[block] = (start &+ UInt128(block)).bigEndian }
        keyStream.withUnsafeMutableBytes { target in
            counters.withUnsafeBytes {
                cipher.update(UnsafeRawBufferPointer(rebasing: $0[..<(blockCount * Self.blockSize)]), into: target.baseAddress!)
            }
        }
        keyStream.withUnsafeBytes { stream in
            let wholeBlocks = bytes.count / Self.blockSize
            for block in 0..<wholeBlocks {
                let offset = block * Self.blockSize
                let mixed = base.loadUnaligned(fromByteOffset: offset, as: UInt128.self)
                    ^ stream.load(fromByteOffset: offset, as: UInt128.self)
                base.storeBytes(of: mixed, toByteOffset: offset, as: UInt128.self)
            }
            for offset in (wholeBlocks * Self.blockSize)..<bytes.count { bytes[offset] ^= stream[offset] }
        }
    }

    func tag(_ bytes: UnsafeRawBufferPointer, rollover: UInt32? = nil) -> [UInt8] {
        var context = authentication
        CCHmacUpdate(&context, bytes.baseAddress, bytes.count)
        if let rollover {
            withUnsafeBytes(of: rollover.bigEndian) { CCHmacUpdate(&context, $0.baseAddress, $0.count) }
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        CCHmacFinal(&context, &digest)
        return Array(digest.prefix(Self.tagLength))
    }
}

struct MediaPacket {
    var sequence: UInt16
    var timestamp: UInt32
    var source: UInt32
    var payloadType: UInt8
    var endsPicture: Bool
    var payload: UnsafeRawBufferPointer
}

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

/// Encrypts the reports that Dolce sends and decrypts the reports that it receives.
final class ControlChannel {
    private static let headerLength = 8
    private static let encryptedFlag: UInt32 = 0x8000_0000

    private let outgoing: PacketCipher
    private let incoming: PacketCipher
    private var sentPackets: UInt32 = 0

    init(_ leg: MediaLeg) {
        outgoing = PacketCipher(masterKey: leg.toMac, purpose: .control)
        incoming = PacketCipher(masterKey: leg.fromMac, purpose: .control)
    }

    static func isControl(_ packet: UnsafeRawBufferPointer) -> Bool {
        packet.count > headerLength && (200...207).contains(packet[1])
    }

    func protect(_ report: Data) -> Data {
        var packet = report
        packet.withUnsafeMutableBytes { bytes in
            let source: UInt32 = UnsafeRawBufferPointer(bytes).bigEndian(at: 4)
            outgoing.apply(
                to: UnsafeMutableRawBufferPointer(rebasing: bytes[Self.headerLength...]),
                source: source, index: UInt64(sentPackets)
            )
        }
        packet.append(bigEndian: Self.encryptedFlag | sentPackets)
        sentPackets = (sentPackets + 1) & ~Self.encryptedFlag
        let tag = packet.withUnsafeBytes { outgoing.tag($0) }
        packet.append(contentsOf: tag)
        return packet
    }

    func isAuthentic(_ packet: UnsafeRawBufferPointer) -> Bool {
        let end = packet.count - PacketCipher.tagLength
        guard end >= Self.headerLength + 4 else { return false }
        return incoming.tag(UnsafeRawBufferPointer(rebasing: packet[..<end])).elementsEqual(packet[end...])
    }
}
