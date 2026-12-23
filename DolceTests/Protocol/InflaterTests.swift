import XCTest
@testable import Dolce

final class InflaterTests: XCTestCase {
    func testLargeOutput() throws {
        let (stream, peer) = try openStream()
        let input = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0 / 1000) })
        let packed = Deflater.deflate(input)
        peer.send(packed)
        let inflater = Inflater()
        XCTAssertTrue(try inflater.inflate(packed.count, from: stream, limit: input.count).elementsEqual(input))
    }

    func testDamagedData() throws {
        let (stream, peer) = try openStream()
        peer.send(Data([1, 2, 3, 4]))
        assertThrows(.corruptData("compressed pixels, code -3")) { try Inflater().inflate(4, from: stream, limit: 10) }
    }

    func testOutputLargerThanTheLimit() throws {
        let (stream, peer) = try openStream()
        let packed = Deflater.deflate(Data(count: 100))
        peer.send(packed)
        XCTAssertThrowsError(try Inflater().inflate(packed.count, from: stream, limit: 99))
    }
}
