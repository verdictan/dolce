import XCTest
@testable import Dolce

final class RecordStreamTests: XCTestCase {
    private var records: RecordStream!
    private var rawPeer: LoopbackPeer!
    private var mac: RecordPeer!

    override func setUpWithError() throws {
        let (stream, peer) = try openStream()
        (records, rawPeer, mac) = (RecordStream(stream: stream, keys: RecordPeer.keys), peer, RecordPeer(peer))
    }

    override func tearDown() { (records, rawPeer, mac) = (nil, nil, nil) }

    func testSend() throws {
        records.send(text("hello"))
        records.send(Data(count: 10))
        XCTAssertEqual(try mac.receive(), text("hello"))
        XCTAssertEqual(try mac.receive(), Data(count: 10))
    }

    func testALongMessageUsesMoreRecords() throws {
        let message = Data((0..<70_000).map { UInt8(truncatingIfNeeded: $0 / 256) })
        records.send(message)
        XCTAssertEqual(try mac.receive() + mac.receive(), message)
    }

    func testReadAcrossRecords() throws {
        mac.send(Data([1, 2, 3]))
        mac.send(Data([4, 5]))
        XCTAssertEqual(try records.readUInt32(), 0x01020304)
        XCTAssertEqual(try records.readUInt8(), 5)
    }

    func testLargeReadsKeepTheSequence() throws {
        let data = Data((0..<900_000).map { UInt8(truncatingIfNeeded: $0 ^ $0 >> 8) })
        for start in stride(from: 0, to: data.count, by: 60_000) { mac.send(data[start..<(start + 60_000)]) }
        var offset = 0
        for size in Array(repeating: 25_000, count: 20) + [300_000, 100_000] {
            XCTAssertTrue(try records.read(size).elementsEqual(data[offset..<(offset + size)]), "offset \(offset)")
            offset += size
        }
    }

    func testDamagedRecords() throws {
        mac.send(Data([1]), damagesChecksum: true)
        assertThrows(.corruptData("record checksum")) { try records.readUInt8() }
        rawPeer.send(be16(17))
        assertThrows(.corruptData("record length 17")) { try records.readUInt8() }
    }

    func testABodyLongerThanTheRecord() {
        mac.send(Data([1]), declaredLength: 1000)
        assertThrows(.corruptData("record checksum")) { try records.readUInt8() }
    }
}
