struct RecordKeys {
    static let encodedLength = 36
    private static let blockSize = 16

    let key: [UInt8]
    let initializationVector: [UInt8]

    /// The key message has a generation number, the key and the vector. The Mac encrypts the key and the vector separately.
    init(unwrapping message: [UInt8], with loginKey: [UInt8]) {
        let cipher = BlockCipher(.decrypt, key: loginKey, mode: .separateBlocks)
        let plain = cipher.update(Array(message[4...]))
        key = Array(plain.prefix(Self.blockSize))
        initializationVector = Array(plain.suffix(Self.blockSize))
    }
}
