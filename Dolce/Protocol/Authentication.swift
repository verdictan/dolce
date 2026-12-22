import CommonCrypto
import CryptoKit
import Foundation

struct Credentials: Sendable {
    var username: String
    var password: String
}

enum Authentication {
    enum Method: UInt8 {
        case vncPassword = 2
        case appleAccount = 30
    }

    private static let privateKeyLength = 64

    static func select(from offered: [UInt8], credentials: Credentials) throws -> Method {
        if !credentials.username.isEmpty, offered.contains(Method.appleAccount.rawValue) { return .appleAccount }
        if offered.contains(Method.vncPassword.rawValue) { return .vncPassword }
        if offered.contains(Method.appleAccount.rawValue) { throw RFBError.usernameRequired }
        throw RFBError.unsupportedLogin(offered)
    }

    static func perform(_ method: Method, credentials: Credentials, stream: ByteStream) throws -> [UInt8]? {
        switch method {
        case .vncPassword:
            try answerChallenge(password: credentials.password, stream: stream)
            return nil
        case .appleAccount:
            return try exchangeAppleAccount(credentials, stream: stream)
        }
    }

    private static func exchangeAppleAccount(_ credentials: Credentials, stream: ByteStream) throws -> [UInt8] {
        let generator = try stream.readBytes(2)
        let keyLength = Int(try stream.readUInt16())
        guard (64...1024).contains(keyLength) else { throw RFBError.corruptData("key length \(keyLength)") }
        let prime = try stream.readBytes(keyLength)
        let serverKey = try stream.readBytes(keyLength)
        let privateKey = randomBytes(privateKeyLength)

        guard
            let publicKey = ModularExponentiation.power(base: generator, exponent: privateKey, modulus: prime),
            let secret = ModularExponentiation.power(base: serverKey, exponent: privateKey, modulus: prime)
        else { throw RFBError.corruptData("login key") }

        var block = randomBytes(128)
        place(credentials.username, in: &block, at: 0)
        place(credentials.password, in: &block, at: 64)
        let key = Array(Insecure.MD5.hash(data: secret))
        let encrypted = encrypt(block, key: key, algorithm: kCCAlgorithmAES, blockSize: kCCBlockSizeAES128)
        stream.send(Data(encrypted + publicKey))
        return key
    }

    private static func answerChallenge(password: String, stream: ByteStream) throws {
        let challenge = try stream.readBytes(16)
        var key = Array(password.utf8.prefix(8))
        key += [UInt8](repeating: 0, count: 8 - key.count)
        let reversedKey = key.map { byte in
            (0..<8).reduce(UInt8(0)) { $0 | (byte >> $1 & 1) << (7 - $1) }
        }
        stream.send(Data(encrypt(challenge, key: reversedKey, algorithm: kCCAlgorithmDES, blockSize: kCCBlockSizeDES)))
    }

    private static func place(_ text: String, in block: inout [UInt8], at offset: Int) {
        let bytes = Array(text.utf8.prefix(63)) + [0]
        block.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
    }

    private static func randomBytes(_ count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    private static func encrypt(_ input: [UInt8], key: [UInt8], algorithm: Int, blockSize: Int) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: input.count + blockSize)
        var written = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt), CCAlgorithm(algorithm), CCOptions(kCCOptionECBMode),
            key, key.count, nil, input, input.count, &output, output.count, &written
        )
        precondition(status == kCCSuccess)
        return Array(output.prefix(written))
    }
}
