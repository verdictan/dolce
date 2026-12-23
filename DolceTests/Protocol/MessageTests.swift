import XCTest
@testable import Dolce

final class MessageTests: XCTestCase {
    private let area = PixelRectangle(x: 1, y: 2, width: 0x0304, height: 0x0506)

    func testClientMessages() {
        XCTAssertEqual(ClientMessage.updateRequest(area).bytes, [3, 0, 0, 1, 0, 2, 3, 4, 5, 6])
        XCTAssertEqual(ClientMessage.updateRequest(area, onlyChanges: true).bytes[1], 1)
        XCTAssertEqual(ClientMessage.key(0xFF0D, isDown: true).bytes, [4, 1, 0, 0, 0, 0, 0xFF, 0x0D])
        XCTAssertEqual(ClientMessage.key(0x61, isDown: false).bytes, [4, 0, 0, 0, 0, 0, 0, 0x61])
        XCTAssertEqual(ClientMessage.pointer(x: 258, y: -5, buttons: [.left, .right]).bytes, [5, 5, 1, 2, 0, 0])
        XCTAssertEqual(ClientMessage.encodings([Encoding.zlib, .cursorShape]).bytes, [2, 0, 0, 2, 0, 0, 0, 6, 0xFF, 0xFF, 0xFF, 0x11])
        XCTAssertEqual(ClientMessage.bgra32PixelFormat.count, 20)
    }

    func testViewerInfoListsTheHandledMessages() {
        let info = AppleMessage.viewerInfo.bytes
        XCTAssertEqual(info.count, 66)
        XCTAssertEqual(Array(info[..<6]), [0x21, 0, 0, 62, 0, 1])
        let bitmap = info.suffix(32)
        let messages = (0..<256).filter { bitmap[bitmap.startIndex + $0 / 8] >> (7 - $0 % 8) & 1 == 1 }
        XCTAssertEqual(messages, [0, 2, 3, 0x14, 0x1F, 0x22])
    }

    func testPushUpdates() {
        XCTAssertEqual(
            AppleMessage.pushUpdates(of: area, everyMicroseconds: 0x01020304).bytes,
            [9, 0, 0, 1, 1, 2, 3, 4, 0, 1, 0, 2, 3, 4, 5, 6]
        )
    }

    func testScroll() throws {
        let reader = MemoryReader(AppleMessage.scroll(x: 25, y: -10, at: (7, 70_000), phase: .changed))
        XCTAssertEqual(reader.remaining, 4 + 54)
        XCTAssertEqual(try reader.readBytes(2), [0x17, 0])
        XCTAssertEqual(try (0..<3).map { _ in try reader.readUInt16() }, [54, 1, 11])
        XCTAssertEqual(try (0..<3).map { _ in Int16(bitPattern: try reader.readUInt16()) }, [2, -1, 0])
        XCTAssertEqual(try (0..<3).map { _ in try reader.readInt32() }, [163_840, -65_536, 0])
        XCTAssertEqual(try (0..<3).map { _ in try reader.readInt32() }, [25, -10, 0])
        XCTAssertEqual(try (0..<4).map { _ in try reader.readUInt32() }, [2, 0, 0, 2])
        XCTAssertEqual(try (0..<2).map { _ in try reader.readUInt16() }, [7, 65_535])
    }

    func testClipboardMakesARoundTrip() throws {
        let clipboard = Clipboard(items: [
            [Clipboard.textType: Data("Grüße 👋".utf8), "public.html": Data("<b>Grüße</b>".utf8)], ["public.png": Data([1, 2])],
        ])
        let message = AppleMessage.clipboard(clipboard)
        XCTAssertEqual(message.first, AppleMessage.pasteboard)
        var events: [RFBEvent] = []
        let reader = MemoryReader(message.dropFirst())
        try AppleMessageReader(reader: reader, send: { _ in }, onEvent: { events.append($0) }).readPasteboard()
        guard case .clipboard(let received)? = events.first else { return XCTFail("No clipboard") }
        XCTAssertEqual(received, clipboard)
        XCTAssertEqual(reader.remaining, 0)
    }

    func testStatusAsksForAChangedPasteboard() throws {
        var sent: [Data] = []
        func read(_ body: Data) throws {
            let data = Data([0]) + be16(body.count) + body
            try AppleMessageReader(reader: MemoryReader(data), send: { sent.append($0) }, onEvent: { _ in }).readStatus()
        }
        try read(be16(0))
        try read(be16(0, 3))
        XCTAssertEqual(sent, [])
        try read(be16(0, 2))
        XCTAssertEqual(sent, [AppleMessage.fetchPasteboard])
    }

    func testReaderRefusesLargeMessages() {
        let tooLarge = PasteboardArchive.maximumSize + 1
        func reader(_ data: Data) -> AppleMessageReader {
            AppleMessageReader(reader: MemoryReader(data), send: { _ in }, onEvent: { _ in })
        }
        assertThrows(.corruptData("clipboard size \(tooLarge)")) {
            try reader(Data(count: 7) + be32(tooLarge, 1)).readPasteboard()
        }
        assertThrows(.corruptData("drag size \(tooLarge)")) { try reader(Data(count: 11) + be32(tooLarge)).skipDrag() }
    }

    func testReaderSkipsDragAndEmptyText() throws {
        let drag = MemoryReader(Data(count: 11) + be32(100_000) + Data(count: 100_001))
        try AppleMessageReader(reader: drag, send: { _ in }, onEvent: { _ in }).skipDrag()
        XCTAssertEqual(drag.remaining, 1)
        let empty = MemoryReader(AppleMessage.clipboard(Clipboard(text: "")).dropFirst())
        try AppleMessageReader(reader: empty, send: { _ in }, onEvent: { _ in XCTFail("Empty text") }).readPasteboard()
    }

    func testPasteboardArchive() {
        func counted(_ string: String) -> Data { be32(string.utf8.count) + text(string) }
        let image = counted("public.png") + be32(0, 1) + counted("tag") + counted("value") + counted("pixels")
        let plain = counted("public.utf8-plain-text") + be32(0, 0) + counted("hello")
        XCTAssertEqual(PasteboardArchive.decode((be32(1) + image + be32(1) + plain).bytes), Clipboard(items: [
            ["public.png": text("pixels")], [Clipboard.textType: text("hello")],
        ]))
        XCTAssertTrue(PasteboardArchive.decode((be32(1) + counted("other") + be32(0, 0) + counted("x")).bytes).isEmpty)
        XCTAssertTrue(PasteboardArchive.decode([]).isEmpty)
        for length in [6, 20, 25, 30, 45] {
            XCTAssertTrue(PasteboardArchive.decode((be32(1) + image).prefix(length).bytes).isEmpty, "length \(length)")
        }
    }

    func testAppleButtonOrder() {
        XCTAssertEqual(PointerButtons.left.inAppleOrder, .left)
        XCTAssertEqual(PointerButtons.middle.inAppleOrder, .right)
        XCTAssertEqual(([.left, .right] as PointerButtons).inAppleOrder, [.left, .middle])
    }

    func testDeflateAndInflate() throws {
        let input = Data((0..<10_000).map { UInt8($0 % 7) })
        let packed = Deflater.deflate(input)
        XCTAssertLessThan(packed.count, 200)
        XCTAssertEqual(try packed.withUnsafeBytes { try Inflater.inflate($0, size: input.count) }, input.bytes)
        XCTAssertEqual(try packed.withUnsafeBytes { try Inflater.inflate($0, size: 0) }, [])
        assertThrows(.corruptData("compressed data, code 1")) {
            try packed.withUnsafeBytes { try Inflater.inflate($0, size: input.count + 1) }
        }
    }
}
