import CommonCrypto

/// AES-256 counter mode with an 80-bit HMAC-SHA1 tag (RFC 3711 and RFC 6188).
final class PacketCipher {
    static let tagLength = 10

    enum Purpose: UInt8 { case media = 0, control = 3 }

    private let cipher: BlockCipher
    private let salt: UInt128
    private var authentication = CCHmacContext()

    init(masterKey: [UInt8], purpose: Purpose) {
        let master = BlockCipher(.encrypt, key: Array(masterKey.prefix(32)), mode: .counter)
        let masterSalt = masterKey.suffix(14).reduce(UInt128(0)) { $0 << 8 | UInt128($1) }
        func derive(_ label: UInt8, _ count: Int) -> [UInt8] {
            master.restart(at: (masterSalt ^ UInt128(purpose.rawValue + label) << 48) << 16)
            return master.update([UInt8](repeating: 0, count: count))
        }
        cipher = BlockCipher(.encrypt, key: derive(0, 32), mode: .counter)
        let authenticationKey = derive(1, 20)
        CCHmacInit(&authentication, CCHmacAlgorithm(kCCHmacAlgSHA1), authenticationKey, authenticationKey.count)
        salt = derive(2, 14).reduce(0) { $0 << 8 | UInt128($1) }
    }

    func apply(to bytes: UnsafeMutableRawBufferPointer, source: UInt32, index: UInt64) {
        guard let base = bytes.baseAddress, !bytes.isEmpty else { return }
        cipher.restart(at: salt << 16 ^ UInt128(source) << 64 ^ UInt128(index) << 16)
        cipher.update(UnsafeRawBufferPointer(bytes), into: base)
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
