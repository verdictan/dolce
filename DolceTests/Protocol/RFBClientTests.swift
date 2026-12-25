import XCTest
@testable import Dolce

final class RFBClientTests: XCTestCase {
    private var client: RFBClient!
    private var peer: LoopbackPeer!
    private var log: EventLog!

    override func tearDown() {
        client?.stop()
        (client, peer, log) = (nil, nil, nil)
    }

    private func connect(width: Int = 4, height: Int = 2, banner: String = "RFB 003.008\n") throws {
        let log = EventLog()
        let server = try LoopbackServer()
        client = RFBClient(transport: TCPTransport(endpoint: server.endpoint), credentials: LoginServer.account, visiblePixels: CGSize(width: 1000, height: 1000), onEvent: log.post)
        client.start()
        peer = try server.accept()
        self.log = log
        try LoginServer.acceptVNCPassword(peer, banner: banner)
        peer.send(LoginServer.desktop(width: width, height: height, name: text("Mac")))
        XCTAssertEqual(try peer.read(1), Data([1]))
        let bounds = PixelRectangle(x: 0, y: 0, width: width, height: height)
        let setup = AppleMessage.viewerInfo + AppleMessage.controlMode + AppleMessage.watchPasteboard
            + ClientMessage.bgra32PixelFormat + ClientMessage.encodings(Encoding.usual) + updateMessages(bounds)
        XCTAssertEqual(try peer.read(setup.count), setup)
    }

    private func updateMessages(_ bounds: PixelRectangle) -> Data {
        ClientMessage.updateRequest(bounds) + AppleMessage.pushUpdates(of: bounds, everyMicroseconds: 0)
    }

    private func update(_ rectangles: Data...) -> Data {
        Data([0, 0]) + be16(rectangles.count) + rectangles.reduce(Data(), +)
    }

    private func rectangle(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ encoding: Int32, _ body: Data = Data()) -> Data {
        be16(x, y, width, height) + signed32(encoding) + body
    }

    private func pixels(_ values: UInt32...) -> Data {
        values.withUnsafeBytes { Data($0) }
    }

    private func counted(_ data: Data) -> Data { be32(data.count) + data }

    private func nextStore() throws -> FrameStore {
        switch try log.next() {
        case .connected(let name, let desktop):
            XCTAssertEqual(name, "Mac")
            return try XCTUnwrap(desktop as? FrameStore)
        case .desktopReplaced(let desktop): return try XCTUnwrap(desktop as? FrameStore)
        case let other: throw RFBError.corruptData("\(other)")
        }
    }

    func testOnlyAppleGetsADisplayRequest() throws {
        let display = VirtualDisplay(width: 1600, height: 1700)
        let marker = Data([9, 8, 7])
        for (banner, request) in [("RFB 003.008\n", Data()), ("RFB 003.889\n", display.configurationMessage(refreshRate: 60))] {
            try connect(banner: banner)
            peer.send(update(rectangle(0, 0, 1, 1, 0, pixels(9))))
            _ = try nextStore()
            client.setDisplay(display)
            client.send(marker)
            XCTAssertEqual(try peer.read(request.count + marker.count), request + marker)
            client.stop()
        }
    }

    func testDisplays() throws {
        try connect(banner: "RFB 003.889\n")
        peer.send(update(rectangle(0, 0, 1, 1, 0, pixels(9))))
        let store = try nextStore()
        try log.expectFrame()
        client.requestDisplays()
        let question = ClientMessage.encodings(Encoding.withDisplays)
            + ClientMessage.updateRequest(PixelRectangle(x: 0, y: 0, width: 16, height: 16))
        XCTAssertEqual(try peer.read(question.count), question)
        func entry(_ id: Int, _ left: Int, _ width: Int, _ height: Int, _ flags: Int) -> Data {
            Data(count: 16) + be32(id) + be16(0, 0, 0, 0) + be16(0, left, height, left + width) + be32(flags) + Data(count: 16)
        }
        let layout = Data(count: 18) + be16(2) + entry(4, 0, 3200, 1800, 1) + entry(7, 3200, 1280, 800, 0)
        peer.send(update(rectangle(0, 0, 0, 0, 0x451, be16(layout.count) + layout)))
        guard case .displays(let displays) = try log.next() else { return XCTFail("No displays") }
        XCTAssertEqual(displays, [
            MacDisplay(id: 4, width: 3200, height: 1800, isMain: true), MacDisplay(id: 7, width: 1280, height: 800, isMain: false),
        ])
        client.selectDisplay(7)
        client.selectDisplay(nil)
        let expected = ClientMessage.encodings(Encoding.usual) + updateMessages(store.bounds)
            + Data([0x0D, 0, 0, 0, 0, 0, 0, 7]) + ClientMessage.updateRequest(store.bounds)
            + Data([0x0D, 1, 0, 0, 0, 0, 0, 0]) + ClientMessage.updateRequest(store.bounds)
        XCTAssertEqual(try peer.read(expected.count), expected)
    }

    func testPixelEncodings() throws {
        try connect()
        peer.send(update(rectangle(1, 1, 2, 1, 0, pixels(1, 2))))
        let store = try nextStore()
        try log.expectFrame()
        XCTAssertEqual(readPixels(store.texture), [0, 0, 0, 0, 0, 1, 2, 0])

        peer.send(update(rectangle(0, 0, 2, 2, 6, counted(Deflater.deflate(pixels(3, 4, 5, 6))))))
        try log.expectFrame()
        XCTAssertEqual(readPixels(store.texture), [3, 4, 0, 0, 5, 6, 2, 0])

        peer.send(update(rectangle(3, 0, 1, 2, 16, counted(Deflater.deflate(Data([1, 0x30, 0x20, 0x10]))))))
        try log.expectFrame()
        XCTAssertEqual(readPixels(store.texture), [3, 4, 0, 0xFF10_2030, 5, 6, 2, 0xFF10_2030])
    }

    func testDesktopSizeBeforeTheFirstFrame() throws {
        try connect()
        peer.send(update(rectangle(0, 0, 1, 1, -223), rectangle(0, 0, 1, 1, 0, pixels(9))))
        let store = try nextStore()
        XCTAssertEqual([store.width, store.height], [1, 1])
        XCTAssertEqual(readPixels(store.texture), [9])
        let messages = updateMessages(store.bounds)
        XCTAssertEqual(try peer.read(messages.count), messages)
    }

    func testDesktopSizeAfterTheFirstFrame() throws {
        try connect()
        peer.send(update(rectangle(0, 0, 1, 1, 0, pixels(9))))
        XCTAssertEqual(try nextStore().width, 4)
        try log.expectFrame()
        peer.send(update(rectangle(0, 0, 2, 1, -223), rectangle(0, 0, 2, 1, 0, pixels(7, 8))))
        XCTAssertEqual(readPixels(try nextStore().texture), [7, 8])
        try log.expectFrame()
    }

    func testCursor() throws {
        try connect()
        let colors = pixels(1, 2, 3, 4, 5, 6, 7, 8, 9)
        peer.send(update(rectangle(3, 4, 9, 1, -239, colors + Data([0b1000_0001, 0b1000_0000])), rectangle(5, 6, 0, 0, -232)))
        guard case .cursorShape(let shape) = try log.next() else { return XCTFail("No shape") }
        XCTAssertEqual([shape.width, shape.height, shape.hotspotX, shape.hotspotY], [9, 1, 3, 4])
        XCTAssertEqual(shape.premultipliedBGRA, [0xFF00_0001, 0, 0, 0, 0, 0, 0, 0xFF00_0008, 0xFF00_0009])
        guard case .cursorPosition(5, 6) = try log.next() else { return XCTFail("No position") }
    }

    func testOtherMessages() throws {
        try connect()
        let colorMap = Data([1, 0, 0, 0]) + be16(2) + Data(count: 12)
        let bell = Data([2])
        let emptyClipboard = Data([3, 0, 0, 0]) + be32(0)
        let drag = Data([0x20]) + Data(count: 11) + be32(3) + Data(count: 3)
        let clipboard = Data([3, 0, 0, 0]) + be32(2) + Data([0x68, 0xE9])
        peer.send(colorMap + bell + emptyClipboard + drag + clipboard + AppleMessage.clipboard(Clipboard(text: "new")))
        guard case .clipboard(Clipboard(text: "hé")) = try log.next() else { return XCTFail("No old clipboard") }
        guard case .clipboard(Clipboard(text: "new")) = try log.next() else { return XCTFail("No new clipboard") }
        peer.send(Data([0x14, 0]) + be16(4, 0, 2))
        XCTAssertEqual(try peer.read(8), AppleMessage.fetchPasteboard)
    }

    func testInput() throws {
        try connect()
        client.send(Data([1, 2, 3]))
        client.sendPointer(x: 1, y: 2, buttons: .right)
        XCTAssertEqual(try peer.read(9), Data([1, 2, 3]) + ClientMessage.pointer(x: 1, y: 2, buttons: .right))
    }

    func testAMacThatDoesNotAnswer() throws {
        let log = EventLog()
        let server = try LoopbackServer()
        client = RFBClient(
            transport: TCPTransport(endpoint: server.endpoint), credentials: LoginServer.account, visiblePixels: CGSize(width: 1, height: 1),
            answerTimeout: 0.2, onEvent: log.post
        )
        client.start()
        peer = try server.accept()
        guard case .ended(RFBError.noAnswer) = try log.next() else { return XCTFail("The client still waits") }
    }

    func testSilenceIsNormalAfterTheFirstPicture() throws {
        let log = EventLog()
        let server = try LoopbackServer()
        client = RFBClient(
            transport: TCPTransport(endpoint: server.endpoint), credentials: LoginServer.account, visiblePixels: CGSize(width: 9, height: 9),
            answerTimeout: 1, onEvent: log.post
        )
        client.start()
        peer = try server.accept()
        try LoginServer.acceptVNCPassword(peer)
        peer.send(LoginServer.desktop(width: 1, height: 1, name: text("Mac")))
        peer.send(update(rectangle(0, 0, 1, 1, 0, pixels(9))))
        guard case .connected = try log.next() else { return XCTFail("No picture") }
        try log.expectFrame()
        Thread.sleep(forTimeInterval: 1.3)
        peer.send(update(rectangle(0, 0, 1, 1, 0, pixels(8))))
        try log.expectFrame()
    }

    func testDamagedMessages() throws {
        let shortPixels = counted(Deflater.deflate(pixels(1)))
        let messages: [(Data, String)] = [
            (Data([99]), "message 99"),
            (update(rectangle(0, 0, 1, 1, 77)), "encoding 77"),
            (update(rectangle(3, 0, 2, 1, 0)), "rectangle outside desktop"),
            (update(rectangle(0, 0, 2, 1, 6, shortPixels)), "short rectangle"),
            (update(rectangle(0, 0, 1025, 1, -239)), "cursor size"),
            (Data([3, 0, 0, 0]) + be32((64 << 20) + 1), "length 67108865"),
        ]
        for (message, detail) in messages {
            try connect()
            peer.send(message)
            try log.expectCorruptData(detail)
        }
    }

    func testStop() throws {
        try connect()
        client.stop()
        guard case .disconnected? = try log.nextError() else { return XCTFail("Not disconnected") }
    }
}
