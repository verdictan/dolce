import CommonCrypto

final class BlockCipher {
    enum Direction { case encrypt, decrypt }
    enum Mode { case separateBlocks, chained([UInt8]) }

    private var cryptor: CCCryptorRef?

    init(_ direction: Direction, key: [UInt8], mode: Mode) {
        let operation = CCOperation(direction == .encrypt ? kCCEncrypt : kCCDecrypt)
        let status = switch mode {
        case .separateBlocks:
            CCCryptorCreate(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), key, key.count, nil, &cryptor)
        case .chained(let vector):
            CCCryptorCreate(operation, CCAlgorithm(kCCAlgorithmAES), 0, key, key.count, vector, &cryptor)
        }
        precondition(status == kCCSuccess)
    }

    deinit { CCCryptorRelease(cryptor) }

    func update(_ input: UnsafeRawBufferPointer, into output: UnsafeMutableRawPointer) {
        var written = 0
        let status = CCCryptorUpdate(cryptor, input.baseAddress, input.count, output, input.count, &written)
        precondition(status == kCCSuccess && written == input.count)
    }

    func update(_ input: [UInt8]) -> [UInt8] {
        [UInt8](unsafeUninitializedCapacity: input.count) { output, count in
            input.withUnsafeBytes { update($0, into: output.baseAddress!) }
            count = input.count
        }
    }
}
