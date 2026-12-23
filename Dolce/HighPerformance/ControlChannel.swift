import Foundation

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
