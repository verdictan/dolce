import XCTest
@testable import Dolce

final class HighPerformanceClientTests: XCTestCase {
    private static let encodings: [Int32] = [1010, 0, 0x44C, 0x44D, 0x44F, 0x450, 0x451, 0x453, 0x455, -223, -224, 16]
    private let display = VirtualDisplay(width: 1600, height: 1200)
    private let onePixel = PixelRectangle(x: 0, y: 0, width: 1, height: 1)
    private let uptime = ManualUptime()
    private var timing: ManualTiming!
    private var client: HighPerformanceClient!
    private var peer: LoopbackPeer!
    private var mac: RecordPeer!
    private var log: EventLog!

    private var rearm: Data { AppleMessage.pushUpdates(of: onePixel, everyMicroseconds: 1_000_000) }
    private var updateRequest: Data { ClientMessage.updateRequest(onePixel, onlyChanges: true) }
    private var encodingsMessage: Data {
        Self.encodings.reduce(Data([2, 0]) + be16(Self.encodings.count)) { $0 + signed32($1) }
    }

    override func tearDown() {
        client?.stop()
        (client, peer, mac, log) = (nil, nil, nil, nil)
    }

    private func logIn(capabilities: [UInt8] = [0x1D], isPasswordLogin: Bool = false) throws -> [UInt8] {
        let log = EventLog()
        let server = try LoopbackServer()
        timing = ManualTiming()
        client = HighPerformanceClient(
            endpoint: server.endpoint, credentials: LoginServer.account, display: display, refreshRate: 120,
            timing: timing.timing, uptime: uptime.now, onEvent: log.post
        )
        client.start()
        peer = try server.accept()
        self.log = log
        if isPasswordLogin {
            peer.send(text("RFB 003.889\n") + Data([1, 2]) + LoginServer.challenge + be32(0))
            return []
        }
        let key = try LoginServer.acceptAppleAccount(peer)
        var bitmap = [UInt8](repeating: 0, count: 16)
        for message in capabilities { bitmap[Int(message / 8)] |= 0x80 >> (message % 8) }
        peer.send(LoginServer.desktop(width: 100, height: 100, name: Data(count: 6) + bitmap + text("Studio")))
        return key
    }

    private func connect() throws {
        let key = try logIn()
        let setup = AppleMessage.viewerInfo + AppleMessage.controlMode + AppleMessage.watchPasteboard
            + Data([0x12, 0, 0, 1, 0, 1, 0, 1, 0, 0, 0, 1]) + Data([0x12, 0, 0, 2, 0, 1, 0, 0])
        XCTAssertEqual(try peer.read(1), Data([0x81]))
        XCTAssertEqual(try peer.read(setup.count), setup)
        peer.send(Data([2]) + Data([0x14, 0]) + be16(3) + Data(count: 3) + update())
        peer.send(update(rectangle(0x44F, RecordPeer.keyMessage(key))))
        mac = RecordPeer(peer)
        try expect(display.configurationMessage(refreshRate: 120), encodingsMessage, rearm)
    }

    private func update(_ rectangles: Data...) -> Data {
        Data([0, 0]) + be16(rectangles.count) + rectangles.reduce(Data(), +)
    }

    private func rectangle(_ encoding: Int32, _ body: Data = Data(), at area: Data = Data(count: 8)) -> Data {
        area + signed32(encoding) + body
    }

    private func counted(_ body: Data) -> Data { be16(body.count) + body }

    private func layout(_ width: Int, _ height: Int, isVirtual: Bool) -> Data {
        rectangle(0x451, counted(Data(count: 6) + be16(width, height) + Data(count: 4) + be32(isVirtual ? 1 : 0) + Data(count: 2)))
    }

    private func reply(_ kind: Int, _ rest: Data = Data()) -> Data {
        rectangle(1010, counted(be16(kind) + Data(count: 6) + rest))
    }

    private func ports(_ sound: MediaPeer, _ video: MediaPeer) -> Data {
        reply(1, be16(Int(sound.port), 0, 0, Int(video.port)) + Data(count: 20))
    }

    private func expect(_ messages: Data..., file: StaticString = #filePath, line: UInt = #line) throws {
        for message in messages { XCTAssertEqual(try mac.receive(), message, file: file, line: line) }
    }

    private func expectLayoutAnswer() throws {
        var deepColor = ClientMessage.bgra32PixelFormat
        deepColor[5] = 32
        try expect(deepColor, rearm, AppleMessage.watchPasteboard)
    }

    /// Reads the offer, and gives the key of the video from the Mac.
    private func receiveOffer() throws -> [UInt8] {
        let offer = try mac.receive().bytes
        XCTAssertEqual(offer[0], 0x1C)
        let soundLength = Int(offer.bigEndian(at: 10, as: UInt16.self))
        let videoKeys = 4 + 20 - 4 + 16 + 92 + soundLength
        return Array(offer[(videoKeys + 46)..<(videoKeys + 92)])
    }

    // MARK: Login

    func testUnsupportedMacs() throws {
        _ = try logIn(isPasswordLogin: true)
        guard case .highPerformanceUnsupported? = try log.nextError() else { return XCTFail("Password login") }
        _ = try logIn(capabilities: [])
        guard case .highPerformanceUnsupported? = try log.nextError() else { return XCTFail("No capability") }
    }

    func testDamagedMessagesBeforeTheKeys() throws {
        _ = try logIn()
        peer.send(update(rectangle(5)))
        try log.expectCorruptData("encoding 5")
        _ = try logIn()
        peer.send(Data([77]))
        try log.expectCorruptData("message 77")
    }

    // MARK: Messages

    func testANewDisplaySize() throws {
        try connect()
        client.setDisplay(display)
        let tall = VirtualDisplay(width: 1600, height: 1700)
        client.setDisplay(tall)
        try expect(tall.configurationMessage(refreshRate: 120))
    }

    func testOtherMessagesAndEncodings() throws {
        try connect()
        mac.send(Data([2]) + Data([3, 0, 0, 0]) + be32(4) + Data(count: 4))
        mac.send(Data([0x20]) + Data(count: 11) + be32(0) + AppleMessage.clipboard(Clipboard(text: "copy")))
        guard case .clipboard(Clipboard(text: "copy")) = try log.next() else { return XCTFail("No clipboard") }
        mac.send(Data([0x14, 0]) + be16(4, 0, 2))
        try expect(AppleMessage.fetchPasteboard)
        mac.send(update(
            rectangle(0x453, counted(Data(count: 3))), rectangle(0x455, counted(Data(count: 2))),
            rectangle(0x44D, Data(count: 8) + be16(1) + Data(count: 28)),
            rectangle(0, Data(count: 8), at: be16(0, 0, 2, 1)), rectangle(16, be32(2) + Data(count: 2)),
            rectangle(-223), reply(4), reply(2), rectangle(0x44C, at: be16(5, 6, 0, 0)), rectangle(-224), Data()
        ))
        guard case .cursorPosition(5, 6) = try log.next() else { return XCTFail("No position") }
        try expect(updateRequest)
    }

    func testInput() throws {
        try connect()
        client.sendPointer(x: 3, y: 4, buttons: .right)
        try expect(ClientMessage.pointer(x: 3, y: 4, buttons: .middle))
    }

    func testDamagedMessages() throws {
        let messages: [(Data, String)] = [
            (Data([88]), "message 88"), (update(rectangle(123)), "encoding 123"), (update(rectangle(0x44F)), "encoding 1103"),
            (update(rectangle(0x450, be32(1, 8 << 20 + 1))), "pointer length \(8 << 20 + 1)"),
            (update(rectangle(0x450, be32(1, 1) + Data(count: 1), at: be16(0, 0, 1025, 1))), "pointer size"),
        ]
        for (message, detail) in messages {
            try connect()
            mac.send(message)
            try log.expectCorruptData(detail)
        }
    }

    func testPointerImages() throws {
        try connect()
        let planes = Data([200, 100, 50, 0, 10, 20, 30, 0, 255, 128])
        let packed = Deflater.deflate(planes)
        mac.send(update(
            rectangle(0x450, be32(7, 0)), rectangle(0x450, be32(7, packed.count) + packed, at: be16(1, 2, 2, 1)),
            rectangle(0x450, be32(7, 0))
        ))
        for _ in 0..<2 {
            guard case .cursorShape(let shape) = try log.next() else { return XCTFail("No shape") }
            XCTAssertEqual([shape.width, shape.height, shape.hotspotX, shape.hotspotY], [2, 1, 1, 2])
            XCTAssertEqual(shape.desktopPixelsPerPixel, 2)
            XCTAssertEqual(shape.premultipliedBGRA, [0xFF32_64C8, 0x801E_140A])
        }
    }

    // MARK: Video

    func testNegotiation() throws {
        try connect()
        mac.send(update(layout(1600, 1200, isVirtual: false)))
        try expectLayoutAnswer()
        try expect(updateRequest)
        mac.send(update(layout(1600, 1200, isVirtual: true)))
        try expectLayoutAnswer()
        try expect(updateRequest)
        mac.send(update(layout(1600, 1200, isVirtual: false)))
        try expectLayoutAnswer()
        try expect(display.configurationMessage(refreshRate: 120), updateRequest)
    }

    func testRefusedVideo() throws {
        try connect()
        mac.send(update(reply(3, be32(1, 0))))
        guard case .highPerformanceInUse? = try log.nextError() else { return XCTFail("Not in use") }
        try connect()
        mac.send(update(reply(3, be32(2, 5))))
        guard case .videoRefused(2, 5)? = try log.nextError() else { return XCTFail("Not refused") }
    }

    func testSilenceEndsTheSession() throws {
        let (soundPeer, videoPeer) = (try MediaPeer(), try MediaPeer())
        try connect()
        mac.send(update(layout(128, 256, isVirtual: true), ports(soundPeer, videoPeer)))
        try expectLayoutAnswer()
        _ = try receiveOffer()
        for _ in 0..<2 {
            _ = try videoPeer.receive()
            uptime.advance(1.1)
        }
        _ = try videoPeer.receive()
        uptime.advance(10.1)
        guard case .noVideo? = try log.nextError() else { return XCTFail("Not silent") }
    }

    func testVideo() throws {
        let (soundPeer, videoPeer) = (try MediaPeer(), try MediaPeer())
        try connect()
        mac.send(update(layout(128, 256, isVirtual: true)))
        try expectLayoutAnswer()
        try expect(updateRequest)
        mac.send(update(ports(soundPeer, videoPeer)))
        let video = MacMedia(masterKey: try receiveOffer(), payloadType: 100)
        try expect(updateRequest)

        mac.send(update(ports(soundPeer, videoPeer)))
        try expect(updateRequest)
        mac.send(update(reply(2)))
        try expect(encodingsMessage, updateRequest)
        mac.send(update(ports(soundPeer, videoPeer)))
        try expect(updateRequest)

        let first = try desktop(from: video, videoPeer) { event in
            guard case .connected("Studio", let desktop) = event else { return nil }
            return desktop
        }
        XCTAssertEqual([first.width, first.height], [128, 256])

        mac.send(update(layout(130, 256, isVirtual: true)))
        try expectLayoutAnswer()
        try expect(updateRequest)
        timing.advance(.seconds(2))
        mac.send(update(ports(soundPeer, videoPeer)))
        _ = try receiveOffer()
        try expect(updateRequest)
        mac.send(update(reply(2)))
        try expect(encodingsMessage, updateRequest)
        timing.advance(.seconds(2))
        mac.send(update(layout(128, 256, isVirtual: true), ports(soundPeer, videoPeer)))
        try expectLayoutAnswer()
        _ = try receiveOffer()
        let second = try desktop(from: video, videoPeer) { event in
            guard case .desktopReplaced(let desktop) = event else { return nil }
            return desktop
        }
        XCTAssertFalse(first === second)
        client.stop()
    }

    /// The receiver starts a new surface at an unknown time. Thus, the Mac sends frames until the event arrives.
    private func desktop(
        from video: MacMedia, _ peer: MediaPeer, _ match: (RFBEvent) -> (any Desktop)?
    ) throws -> any Desktop {
        for _ in 0..<500 {
            video.frame().forEach(peer.send)
            uptime.advance(0.02)
            for _ in 0..<20 where log.count == 0 { usleep(1000) }
            while log.count > 0 {
                if let desktop = match(try log.next()) { return desktop }
            }
        }
        throw RFBError.noVideo
    }
}
