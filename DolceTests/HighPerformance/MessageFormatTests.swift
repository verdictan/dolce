import XCTest
import zlib
@testable import Dolce

final class MessageFormatTests: XCTestCase {
    func testProtocolBuffer() {
        let buffer = ProtocolBuffer {
            $0.add(1, 300)
            $0.add(2, "hi")
            $0.add(3, ProtocolBuffer { $0.add(1, 0) })
            $0.add(16, UInt64.max)
        }
        XCTAssertEqual(
            buffer.data.bytes,
            [0x08, 0xAC, 0x02, 0x12, 2, 0x68, 0x69, 0x1A, 2, 0x08, 0, 0x80, 0x01] + Array(repeating: 0xFF, count: 9) + [1]
        )
    }

    func testMediaReply() throws {
        func reply(_ kind: Int, _ rest: Data = Data()) throws -> String {
            String(describing: try MediaReply((be16(kind) + Data(count: 6) + rest).bytes))
        }
        XCTAssertEqual(try reply(1, be16(5900, 0, 0, 5901) + Data(count: 20)), "ports(sound: 5900, video: 5901)")
        XCTAssertEqual(try reply(2), "answer")
        XCTAssertEqual(try reply(3, be32(7, 8)), "failure(type: 7, code: 8)")
        for kind in [1, 3, 4] { XCTAssertEqual(try reply(kind), "unknown") }
        assertThrows(.corruptData("media reply")) { try MediaReply([0, 2]) }
    }

    func testDisplayLayout() throws {
        let layout = try DisplayLayout((Data(count: 6) + be16(1920, 1080) + Data(count: 4) + be32(3) + Data(count: 2)).bytes)
        XCTAssertEqual(layout.size, VirtualDisplay(width: 1920, height: 1080))
        XCTAssertTrue(layout.isVirtual)
        XCTAssertFalse(try DisplayLayout([UInt8](repeating: 0, count: 20)).isVirtual)
        assertThrows(.corruptData("display layout")) { try DisplayLayout([UInt8](repeating: 0, count: 19)) }
    }

    func testReceiverReports() {
        XCTAssertEqual(ReceiverReport.alive(from: 1).bytes, [0x80, 201, 0, 1, 0, 0, 0, 1])
        XCTAssertEqual(ReceiverReport.acknowledge(9, from: 1), Data([0x80, 204, 0, 3]) + be32(1, 5, 9))
        XCTAssertEqual(ReceiverReport.requestKeyFrame(of: 2, from: 1), Data([0x81, 206, 0, 2]) + be32(1, 2))
        XCTAssertEqual(ReceiverReport.rate([3, 4, 5], from: 1), Data([0x80, 204, 0, 4]) + be32(1, 3, 4, 5))
    }

    func testMediaLeg() {
        let leg = MediaLeg()
        XCTAssertEqual([leg.toMac.count, leg.fromMac.count], [46, 46])
        XCTAssertNotEqual(leg.toMac, leg.fromMac)
        XCTAssertGreaterThan(leg.source, 0)
    }

    func testOffer() throws {
        let offer = MediaOffer()
        let reader = MemoryReader(try offer.message(for: VirtualDisplay(width: 1000, height: 600)))
        XCTAssertEqual(try reader.readUInt16(), 0x1C00)
        XCTAssertEqual(Int(try reader.readUInt16()), reader.remaining)
        XCTAssertEqual(try reader.readUInt16(), 3)
        XCTAssertEqual(try reader.readUInt32(), 5)
        let (soundLength, videoLength) = (Int(try reader.readUInt16()), Int(try reader.readUInt16()))
        try reader.skip(6)
        let session = NSUUID(uuidBytes: try reader.readBytes(16)).uuidString
        XCTAssertEqual(try reader.readBytes(92), offer.sound.toMac + offer.sound.fromMac)
        let sound = try readOffer(reader, soundLength, session: session, mode: 8)
        XCTAssertEqual(try reader.readBytes(92), offer.video.toMac + offer.video.fromMac)
        let video = try readOffer(reader, videoLength, session: session, mode: 7)
        XCTAssertEqual(reader.remaining, 0)

        let soundSource = ProtocolBuffer { $0.add(1, UInt64(offer.sound.source)) }.data
        XCTAssertNotNil(sound.range(of: soundSource))
        let size = ProtocolBuffer {
            $0.add(4, 1000)
            $0.add(5, 600)
            $0.add(6, 4)
        }.data
        XCTAssertNotNil(video.range(of: size))
    }

    private func readOffer(_ reader: MemoryReader, _ length: Int, session: String, mode: Int) throws -> Data {
        let list = try PropertyListSerialization.propertyList(from: Data(try reader.readBytes(length)), format: nil)
        let values = try XCTUnwrap(list as? [String: Any])
        XCTAssertEqual(values["avcMediaStreamNegotiatorMode"] as? Int, mode)
        XCTAssertEqual(values["avcMediaStreamOptionCallID"] as? String, session)
        XCTAssertNotNil(values["avcMediaStreamOptionRemoteEndpointInfo"] as? Data)
        let packed = try XCTUnwrap(values["avcMediaStreamNegotiatorMediaBlob"] as? Data)
        var size = uLong(4096)
        var plain = [UInt8](repeating: 0, count: 4096)
        XCTAssertEqual(uncompress(&plain, &size, packed.bytes, uLong(packed.count)), Z_OK)
        return Data(plain[..<Int(size)])
    }
}

final class VirtualDisplayTests: XCTestCase {
    private func fitted(_ width: CGFloat, _ height: CGFloat) -> [Int] {
        let display = VirtualDisplay(filling: CGSize(width: width, height: height))
        return [display.width, display.height]
    }

    func testFilling() {
        XCTAssertEqual(fitted(2400, 1300), [2400, 1300])
        XCTAssertEqual(fitted(1300, 2400), [1600, 2954], "portrait with the minimum width")
        XCTAssertEqual(fitted(4320, 7680), [2160, 3840], "portrait maximum")
        XCTAssertEqual(fitted(1200, 800), [1800, 1200], "minimum")
        XCTAssertEqual(fitted(7680, 4320), [3840, 2160], "maximum")
        XCTAssertEqual(fitted(2401, 1301), [2402, 1302], "even")
        XCTAssertEqual(fitted(2400, 1282), [2400, 1280], "remainder 2")
    }

    func testConfiguration() throws {
        let display = VirtualDisplay(width: 3000, height: 1400)
        let reader = MemoryReader(display.configurationMessage(refreshRate: 120))
        XCTAssertEqual(try reader.readUInt16(), 0x1D00)
        XCTAssertEqual(Int(try reader.readUInt16()), reader.remaining)
        XCTAssertEqual(try (0..<2).map { _ in try reader.readUInt16() }, [1, 1])
        try reader.skip(4)
        XCTAssertEqual(Int(try reader.readUInt16()), reader.remaining + 2)
        XCTAssertEqual(String(decoding: try reader.readBytes(120).prefix { $0 != 0 }, as: UTF8.self), "Screen Sharing Virtual Display")
        XCTAssertEqual(try (0..<2).map { _ in try reader.readUInt32() }, [3, 0])
        let millimetres = try (0..<2).map { _ in Float(bitPattern: try reader.readUInt32()) }
        XCTAssertEqual(millimetres[0], 369.4545, accuracy: 0.001)
        XCTAssertEqual(millimetres[1], 369.4545, accuracy: 0.001)
        XCTAssertEqual(try (0..<4).map { _ in try reader.readUInt32() }, [3840, 3840, 0, 7])
        XCTAssertEqual(try reader.readUInt16(), 5)
        XCTAssertEqual(try (0..<4).map { _ in try reader.readUInt32() }, [3000, 1400, 1500, 700])
        XCTAssertEqual(Double(bitPattern: UInt64(try reader.readUInt32()) << 32 | UInt64(try reader.readUInt32())), 120)
    }
}
