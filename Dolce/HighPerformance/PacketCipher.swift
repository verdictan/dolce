import CommonCrypto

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
