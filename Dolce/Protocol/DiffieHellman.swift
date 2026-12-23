import Foundation
import Security

/// iOS has no public Diffie-Hellman function for prime fields. Raw RSA is the same calculation: base ^ exponent mod modulus.
struct DiffieHellman {
    private static let exponentLength = 64

    private let key: SecKey
    private let encodedLength: Int

    init?(prime: [UInt8]) {
        var generator = SystemRandomNumberGenerator()
        var exponent = (0..<Self.exponentLength).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        // SecKey accepts only odd exponents.
        exponent[Self.exponentLength - 1] |= 1

        let numbers = Self.encode(integer: prime) + Self.encode(integer: exponent)
        let encodedKey = Data([0x30] + Self.encode(length: numbers.count) + numbers)
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
        guard let key = SecKeyCreateWithData(encodedKey as CFData, attributes, nil) else { return nil }
        self.key = key
        encodedLength = prime.count
    }

    func publicKey(generator: [UInt8]) -> [UInt8]? { power(of: generator) }

    func sharedSecret(with serverKey: [UInt8]) -> [UInt8]? { power(of: serverKey) }

    private func power(of base: [UInt8]) -> [UInt8]? {
        let input = Self.pad(base, to: SecKeyGetBlockSize(key))
        guard let result = SecKeyCreateEncryptedData(key, .rsaEncryptionRaw, Data(input) as CFData, nil) else { return nil }
        return Self.pad([UInt8](result as Data), to: encodedLength)
    }

    private static func pad(_ number: [UInt8], to length: Int) -> [UInt8] {
        let digits = number.drop { $0 == 0 }
        return [UInt8](repeating: 0, count: max(0, length - digits.count)) + digits
    }

    private static func encode(integer: [UInt8]) -> [UInt8] {
        var digits = Array(integer.drop { $0 == 0 })
        if digits.first.map({ $0 & 0x80 != 0 }) ?? true { digits.insert(0, at: 0) }
        return [0x02] + encode(length: digits.count) + digits
    }

    private static func encode(length: Int) -> [UInt8] {
        switch length {
        case ..<0x80: [UInt8(length)]
        case ..<0x100: [0x81, UInt8(length)]
        default: [0x82, UInt8(length >> 8), UInt8(length & 0xFF)]
        }
    }
}
