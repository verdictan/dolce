import XCTest
@testable import Dolce

final class ZRLEDecoderTests: XCTestCase {
    private let (red, green, blue): (UInt32, UInt32, UInt32) = (0xFFFF_0000, 0xFF00_FF00, 0xFF00_00FF)

    private func color(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value >> 16 & 0xFF)]
    }

    private func decode(_ bytes: [UInt8], width: Int, height: Int) throws -> [UInt32] {
        let store = try FrameStore(width: width, height: height)
        try bytes.withUnsafeBytes { try ZRLEDecoder.decode($0, into: store, rectangle: store.bounds) }
        return Array(UnsafeBufferPointer(start: store.pixels, count: width * height))
    }

    func testRawTile() throws {
        XCTAssertEqual(try decode([0] + color(red) + color(green), width: 2, height: 1), [red, green])
    }

    func testSolidTilesFillAnArea() throws {
        let store = try FrameStore(width: 70, height: 3)
        let bytes = [1] + color(red) + [1] + color(blue)
        let area = PixelRectangle(x: 1, y: 1, width: 66, height: 1)
        try bytes.withUnsafeBytes { try ZRLEDecoder.decode($0, into: store, rectangle: area) }
        let row = Array(UnsafeBufferPointer(start: store.pixels + 70, count: 70))
        XCTAssertEqual(row, [0] + Array(repeating: red, count: 64) + [blue, blue, 0, 0, 0])
        XCTAssertEqual(store.pixels[1], 0)
        XCTAssertEqual(store.pixels[141], 0)
    }

    func testPackedPalettes() throws {
        XCTAssertEqual(
            try decode([2] + color(red) + color(green) + [0b0100_0000, 0b1010_0000], width: 3, height: 2),
            [red, green, red, green, red, green]
        )
        XCTAssertEqual(
            try decode([3] + color(red) + color(green) + color(blue) + [0b00_01_10_01, 0b10_000000], width: 5, height: 1),
            [red, green, blue, green, blue]
        )
        let five = color(red) + color(green) + color(blue) + color(red) + color(green)
        XCTAssertEqual(try decode([5] + five + [0x24, 0x10], width: 3, height: 1), [blue, green, green])
    }

    func testRuns() throws {
        XCTAssertEqual(
            try decode([128] + color(red) + [2] + color(blue) + [0], width: 2, height: 2), [red, red, red, blue]
        )
        let long = try decode([128] + color(green) + [255, 44], width: 60, height: 5)
        XCTAssertEqual(long, Array(repeating: green, count: 300))
        XCTAssertEqual(
            try decode([130] + color(red) + color(blue) + [1, 128, 1, 1], width: 4, height: 1), [blue, red, red, blue]
        )
    }

    func testDamagedTiles() {
        assertThrows(.corruptData("tile type 17")) { try decode([17], width: 1, height: 1) }
        assertThrows(.corruptData("short tile")) { try decode([0, 1], width: 1, height: 1) }
        assertThrows(.corruptData("run length")) { try decode([128] + color(red) + [4], width: 2, height: 2) }
    }

    func testNoBytes() throws {
        let store = try FrameStore(width: 1, height: 1)
        try ZRLEDecoder.decode(UnsafeRawBufferPointer(start: nil, count: 0), into: store, rectangle: store.bounds)
        XCTAssertEqual(store.pixels[0], 0)
    }

    func testLimit() {
        XCTAssertEqual(ZRLEDecoder.inflatedLimit(width: 65, height: 64), 65 * 64 * 4 + 2 * 382)
    }
}
