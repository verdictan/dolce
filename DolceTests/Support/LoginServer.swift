import CryptoKit
import Foundation
import XCTest
@testable import Dolce

enum LoginServer {
    static let account = Credentials(username: "ada", password: "secret12")
    /// The 1024-bit prime of RFC 2409.
    static let prime = hex("""
        FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD\
        EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED\
        EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF
        """)
    static let challenge = Data(0..<16)
    /// From `openssl enc -des-ecb` with the bit-reversed password "secret12".
    static let answer = Data(hex("adcd997f8e16fee575e973f93c2b62b4"))

    static func acceptVNCPassword(_ peer: LoopbackPeer, banner: String = "RFB 003.008\n") throws {
        peer.send(text(banner))
        XCTAssertEqual(try peer.read(12), text("RFB 003.008\n"))
        peer.send(Data([1, 2]))
        XCTAssertEqual(try peer.read(1), Data([2]))
        peer.send(challenge)
        XCTAssertEqual(try peer.read(16), answer)
        peer.send(be32(0))
    }

    /// Gives the session key.
    static func acceptAppleAccount(_ peer: LoopbackPeer) throws -> [UInt8] {
        peer.send(text("RFB 003.889\n"))
        XCTAssertEqual(try peer.read(12), text("RFB 003.889\n"))
        peer.send(Data([2, 2, 30]))
        XCTAssertEqual(try peer.read(1), Data([30]))
        let key = try exchangeKeys(peer)
        peer.send(be32(0))
        return key
    }

    static func exchangeKeys(_ peer: LoopbackPeer) throws -> [UInt8] {
        let exchange = try XCTUnwrap(DiffieHellman(prime: prime))
        peer.send(be16(2, prime.count) + prime + exchange.publicKey(generator: [2])!)
        let block = try peer.read(128).bytes
        let secret = try XCTUnwrap(exchange.sharedSecret(with: try peer.read(prime.count).bytes))
        let key = Array(Insecure.MD5.hash(data: secret))
        let plain = BlockCipher(.decrypt, key: key, mode: .separateBlocks).update(block)
        XCTAssertEqual(String(decoding: plain.prefix { $0 != 0 }, as: UTF8.self), account.username)
        XCTAssertEqual(String(decoding: plain[64...].prefix { $0 != 0 }, as: UTF8.self), account.password)
        return key
    }

    static func desktop(width: Int, height: Int, name: Data) -> Data {
        be16(width, height) + Data(count: 16) + be32(name.count) + name
    }
}
