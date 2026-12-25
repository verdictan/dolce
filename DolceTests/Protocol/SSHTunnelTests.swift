import CryptoKit
import Network
import XCTest
@testable import Dolce

final class SSHTunnelTests: XCTestCase {
    private func tunnel(
        to server: SSHServer, port: UInt16, password: String = LoginServer.account.password, identity: String? = nil,
        onIdentity: @escaping @Sendable (String) -> Void = { _ in }
    ) -> SSHTunnel {
        SSHTunnel(
            endpoint: server.endpoint, screenSharingPort: port,
            credentials: Credentials(username: LoginServer.account.username, password: password),
            knownIdentity: identity, onIdentity: onIdentity
        )
    }

    func testStandardModeThroughSSH() throws {
        let (mac, server, log) = (try LoopbackServer(), try SSHServer(), EventLog())
        let client = RFBClient(
            transport: tunnel(to: server, port: mac.port), credentials: LoginServer.account, visiblePixels: CGSize(width: 9, height: 9),
            onEvent: log.post
        )
        client.start()
        defer { client.stop() }
        let peer = try mac.accept()
        try LoginServer.acceptVNCPassword(peer)
        peer.send(LoginServer.desktop(width: 1, height: 1, name: text("Mac")))
        peer.send(Data([0, 0]) + be16(1, 0, 0, 1, 1) + signed32(0) + Data(count: 4))
        guard case .connected(let name, _) = try log.next() else { return XCTFail("Not connected") }
        XCTAssertEqual(name, "Mac")
        try log.expectFrame()
        XCTAssertEqual(client.interface, .loopback)
    }

    func testLargeDataKeepsItsSequence() throws {
        let (mac, server) = (try LoopbackServer(), try SSHServer())
        let stream = ByteStream(transport: tunnel(to: server, port: mac.port), answerTimeout: 10)
        try stream.open(timeout: 10)
        defer { stream.close() }
        let peer = try mac.accept()
        let data = Data((0..<24_000_000).map { UInt8(truncatingIfNeeded: $0 ^ $0 >> 8) })
        peer.send(data)
        var offset = 0
        while offset < data.count {
            let size = min(700_001, data.count - offset)
            XCTAssertTrue(try stream.read(size).elementsEqual(data[offset..<(offset + size)]), "offset \(offset)")
            offset += size
        }
        stream.send(data.prefix(300_000))
        XCTAssertEqual(try peer.read(300_000), data.prefix(300_000))
        peer.close()
        assertThrows(.disconnected) { try stream.readUInt8() }
    }

    func testTheIdentityProtectsThePassword() throws {
        let key = Curve25519.Signing.PrivateKey()
        let (mac, identities) = (try LoopbackServer(), Mail<String>())
        let server = try SSHServer(key: key)
        let first = tunnel(to: server, port: mac.port, onIdentity: identities.post)
        try first.open(timeout: 10)
        first.close()
        let identity = try identities.next()
        XCTAssertTrue(identity.hasPrefix("ssh-ed25519 "))
        XCTAssertEqual(MacIdentity(key: identity).fingerprint?.count, "SHA256:".count + 43)

        let same = tunnel(to: server, port: mac.port, identity: identity)
        try same.open(timeout: 10)
        same.close()
        let stranger = try SSHServer()
        assertThrows(.identityChanged) { try tunnel(to: stranger, port: mac.port, identity: identity).open(timeout: 10) }
        XCTAssertEqual(stranger.passwords.count, 0)
    }

    func testFailures() throws {
        let server = try SSHServer()
        let closedPort = try LoopbackServer().port
        assertThrows(.remoteLoginRefused) { try tunnel(to: server, port: closedPort, password: "wrong").open(timeout: 10) }
        assertThrows(.screenSharingOff) { try tunnel(to: server, port: closedPort).open(timeout: 10) }
        let nowhere = SSHTunnel(
            endpoint: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: closedPort)!), credentials: LoginServer.account,
            knownIdentity: nil, onIdentity: { _ in }
        )
        assertThrows(.remoteLoginOff) { try nowhere.open(timeout: 10) }
        assertThrows(.remoteLoginOff) { _ = try nowhere.receive(timeout: 1) }
    }

    func testAServerThatDoesNotAnswer() throws {
        let silent = try LoopbackServer()
        let tunnel = SSHTunnel(endpoint: silent.endpoint, credentials: LoginServer.account, knownIdentity: nil, onIdentity: { _ in })
        assertThrows(.noAnswer) { try tunnel.open(timeout: 0.3) }
    }

    func testCloseStopsAWaitingReader() throws {
        let (mac, server) = (try LoopbackServer(), try SSHServer())
        let tunnel = tunnel(to: server, port: mac.port)
        try tunnel.open(timeout: 10)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { tunnel.close() }
        assertThrows(.disconnected) { _ = try tunnel.receive(timeout: nil) }
    }
}
