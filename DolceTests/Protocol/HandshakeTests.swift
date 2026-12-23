import XCTest
@testable import Dolce

final class HandshakeTests: XCTestCase {
    private func logIn(
        _ dialect: Handshake.Dialect = .standard, account: Credentials = LoginServer.account,
        script: @escaping @Sendable (LoopbackPeer) throws -> Void
    ) throws -> [UInt8]? {
        let (stream, peer) = try openStream()
        let isDone = expectation(description: "script")
        Thread.detachNewThread {
            do { try script(peer) } catch { XCTFail("\(error)") }
            isDone.fulfill()
        }
        defer { wait(for: [isDone], timeout: 10) }
        return try Handshake(stream: stream, credentials: account, dialect: dialect).logIn()
    }

    private func offer(_ methods: [UInt8], then rest: Data = Data()) -> @Sendable (LoopbackPeer) throws -> Void {
        { $0.send(text("RFB 003.008\n") + [UInt8(methods.count)] + methods + rest) }
    }

    func testVNCPassword() throws {
        XCTAssertNil(try logIn { try LoginServer.acceptVNCPassword($0) })
    }

    func testAppleAccount() throws {
        let serverKey = Mail<[UInt8]>()
        let key = try logIn(.apple) { serverKey.post(try LoginServer.acceptAppleAccount($0)) }
        XCTAssertEqual(key, try serverKey.next())
    }

    func testDamagedAppleKeys() {
        assertThrows(.corruptData("key length 63")) { try logIn(script: offer([30], then: be16(2, 63))) }
        assertThrows(.corruptData("login key")) { try logIn(script: offer([30], then: be16(2, 64) + Data(count: 128))) }
    }

    func testWrongServers() {
        assertThrows(.notScreenSharing) { try logIn { $0.send(text("SSH-2.0-Open")) } }
        assertThrows(.highPerformanceUnsupported) { try logIn(.apple) { $0.send(text("RFB 003.008\n")) } }
        assertThrows(.refused("Too many")) { try logIn(script: offer([], then: be32(8) + text("Too many"))) }
        assertThrows(.corruptData("length 65537")) { try logIn(script: offer([], then: be32(65_537))) }
    }

    func testMethodSelection() throws {
        let password = Credentials(username: "", password: "x")
        XCTAssertEqual(try Authentication.select(from: [2, 30], credentials: LoginServer.account), .appleAccount)
        XCTAssertEqual(try Authentication.select(from: [2, 30], credentials: password), .vncPassword)
        assertThrows(.usernameRequired) { try Authentication.select(from: [30], credentials: password) }
        assertThrows(.unsupportedLogin([1])) { try Authentication.select(from: [1], credentials: password) }
    }

    func testRefusedLogin() {
        assertThrows(.loginFailed("Wrong")) {
            try logIn(script: offer([2], then: LoginServer.challenge + be32(1, 5) + text("Wrong")))
        }
        assertThrows(.loginFailed("")) {
            try logIn(script: offer([2], then: LoginServer.challenge + be32(1, 65_537)))
        }
        assertThrows(.loginFailed("")) {
            try logIn { peer in
                peer.send(text("RFB 003.008\n") + Data([1, 2]) + LoginServer.challenge)
                _ = try peer.read(12 + 1 + 16)
                peer.close()
            }
        }
        assertThrows(.loginFailed("")) {
            try logIn(.apple) { peer in
                peer.send(text("RFB 003.889\n") + Data([1, 2]) + LoginServer.challenge + be32(1))
            }
        }
    }

    func testOpenDesktop() throws {
        for (dialect, flags) in [(Handshake.Dialect.standard, 0x01), (.apple, 0x81)] {
            let (stream, peer) = try openStream()
            peer.send(LoginServer.desktop(width: 640, height: 480, name: text("Mac")))
            let handshake = Handshake(stream: stream, credentials: LoginServer.account, dialect: dialect)
            let server = try handshake.openDesktop()
            XCTAssertEqual([server.width, server.height], [640, 480])
            XCTAssertEqual(server.name, text("Mac").bytes)
            XCTAssertEqual(try peer.read(1).first.map(Int.init), flags)
        }
    }
}

final class DiffieHellmanTests: XCTestCase {
    func testBothSidesGetTheSameSecret() throws {
        let (first, second) = (try XCTUnwrap(DiffieHellman(prime: LoginServer.prime)), try XCTUnwrap(DiffieHellman(prime: LoginServer.prime)))
        let secret = first.sharedSecret(with: try XCTUnwrap(second.publicKey(generator: [2])))
        XCTAssertNotNil(secret)
        XCTAssertEqual(secret, second.sharedSecret(with: try XCTUnwrap(first.publicKey(generator: [2]))))
    }

    func testOneToAPowerIsOne() throws {
        let one = [UInt8](repeating: 0, count: 127) + [1]
        XCTAssertEqual(try XCTUnwrap(DiffieHellman(prime: LoginServer.prime)).publicKey(generator: [0, 1]), one)
    }

    func testImpossiblePrime() {
        XCTAssertNil(DiffieHellman(prime: [0, 0])?.publicKey(generator: [2]))
    }

    func testBaseLargerThanThePrime() throws {
        let tooLarge = [UInt8](repeating: 0xFF, count: 200)
        XCTAssertNil(try XCTUnwrap(DiffieHellman(prime: LoginServer.prime)).publicKey(generator: tooLarge))
    }
}
