import CryptoKit
import Foundation
@testable import Dolce

/// The Mac end of the encrypted channel.
final class RecordPeer {
    static let key = [UInt8](1...16)
    static let vector = [UInt8](101...116)

    private let peer: LoopbackPeer
    private let encryptor = BlockCipher(.encrypt, key: RecordPeer.key, mode: .chained(RecordPeer.vector))
    private let decryptor = BlockCipher(.decrypt, key: RecordPeer.key, mode: .chained(RecordPeer.vector))
    private var sent = 0
    private var received = 0

    init(_ peer: LoopbackPeer) { self.peer = peer }

    static func keyMessage(_ loginKey: [UInt8]) -> Data {
        be32(1) + BlockCipher(.encrypt, key: loginKey, mode: .separateBlocks).update(key + vector)
    }

    static var keys: RecordKeys {
        let login = [UInt8](repeating: 0, count: 16)
        return RecordKeys(unwrapping: keyMessage(login).bytes, with: login)
    }

    func send(_ body: Data, declaredLength: Int? = nil, damagesChecksum: Bool = false) {
        var plain = be16(declaredLength ?? body.count) + body
        plain.append(Data(count: (16 - (plain.count + 20) % 16) % 16))
        let counter = damagesChecksum ? sent + 1 : sent
        plain.append(contentsOf: Insecure.SHA1.hash(data: be32(counter) + plain))
        sent += 1
        peer.send(be16(plain.count) + encryptor.update(plain.bytes))
    }

    func receive() throws -> Data {
        let length = Int(try peer.read(2).bytes.bigEndian(at: 0, as: UInt16.self))
        let plain = decryptor.update(try peer.read(length).bytes)
        let (covered, checksum) = (Data(plain.dropLast(20)), plain.suffix(20))
        guard Insecure.SHA1.hash(data: be32(received) + covered).elementsEqual(checksum) else { throw RFBError.disconnected }
        received += 1
        return covered.dropFirst(2).prefix(Int(plain.bigEndian(at: 0, as: UInt16.self)))
    }
}
