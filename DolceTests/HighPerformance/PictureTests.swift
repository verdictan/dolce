import XCTest
@testable import Dolce

final class PictureTests: XCTestCase {
    private let keyUnit: [UInt8] = [19 << 1, 1, 0xAA]
    private let deltaUnit: [UInt8] = [1 << 1, 1, 0xBB]

    func testCodedPicture() {
        var picture = VideoFixture.picture(0)
        XCTAssertTrue(picture.isKeyFrame)
        XCTAssertEqual(picture.parameterSets, VideoFixture.parameterSets)
        XCTAssertEqual(picture.imageUnits, [VideoFixture.images[0]])
        XCTAssertEqual(picture.codedSize, picture.units.map(\.count).reduce(0, +))
        picture.strip = 1
        XCTAssertFalse(picture.isKeyFrame)
        XCTAssertFalse(VideoFixture.picture(1).isKeyFrame)
    }

    func testSingleUnits() {
        var assembler = PictureAssembler(strip: 2)
        XCTAssertNil(assembler.add(makePacket(singleUnit(keyUnit + [1], order: 7), sequence: 65_535, ends: false)).picture)
        let result = assembler.add(makePacket(singleUnit(deltaUnit + [2], order: 7), sequence: 0))
        XCTAssertFalse(result.hasGap)
        XCTAssertEqual(result.picture?.units, [keyUnit + [1], deltaUnit + [2]])
        XCTAssertEqual(result.picture?.order, 7)
        XCTAssertEqual(result.picture?.strip, 2)
        XCTAssertEqual(result.picture?.timestamp, 1)
    }

    func testAggregate() {
        var assembler = PictureAssembler(strip: 0)
        let good: [UInt8] = [48 << 1, 1, 0, 3, 0, 3] + keyUnit + [0, 3] + deltaUnit
        XCTAssertEqual(assembler.add(makePacket(good)).picture?.units, [keyUnit, deltaUnit])
        XCTAssertNil(assembler.add(makePacket([48 << 1, 1, 0, 3, 0, 9, 1], sequence: 1)).picture)
    }

    func testFragments() {
        var assembler = PictureAssembler(strip: 0)
        func fragment(_ flags: UInt8, _ body: UInt8) -> [UInt8] { [49 << 1, 1, flags | 19, 0, 4, body] }
        XCTAssertNil(assembler.add(makePacket(fragment(0x80, 1), sequence: 0, ends: false)).picture)
        XCTAssertNil(assembler.add(makePacket(fragment(0, 2), sequence: 1, ends: false)).picture)
        XCTAssertEqual(assembler.add(makePacket(fragment(0x40, 3), sequence: 2)).picture?.units, [[19 << 1, 1, 1, 2, 3]])
        XCTAssertNil(assembler.add(makePacket(fragment(0, 2), sequence: 3)).picture, "no first fragment")
    }

    func testGapsAndShortPackets() {
        var assembler = PictureAssembler(strip: 0)
        let unit = singleUnit(deltaUnit + [1], order: 1)
        XCTAssertNil(assembler.add(makePacket([1, 2, 3], sequence: 0)).picture)
        XCTAssertNotNil(assembler.add(makePacket(unit, sequence: 1)).picture)
        let gap = assembler.add(makePacket(unit, sequence: 3, ends: false))
        XCTAssertTrue(gap.hasGap)
        XCTAssertNil(assembler.add(makePacket(unit, sequence: 4)).picture, "damaged picture")
        XCTAssertNotNil(assembler.add(makePacket(unit, sequence: 5)).picture)
    }

    func testLateAndRepeatedPackets() {
        var assembler = PictureAssembler(strip: 0)
        let unit = singleUnit(deltaUnit + [1], order: 1)
        XCTAssertNotNil(assembler.add(makePacket(unit, sequence: 65_535)).picture)
        XCTAssertNil(assembler.add(makePacket(unit, sequence: 0, ends: false)).picture)
        for late: UInt16 in [0, 65_535, 65_000] {
            let result = assembler.add(makePacket(unit, sequence: late))
            XCTAssertFalse(result.hasGap)
            XCTAssertNil(result.picture)
        }
        XCTAssertEqual(assembler.add(makePacket(unit, sequence: 1)).picture?.units.count, 2)
    }
}

final class StripStreamTests: XCTestCase {
    private var stream = StripStream()

    private func add(_ kind: UInt8, order: UInt16, strip: UInt32 = 0, sequence: UInt16 = 0) -> String {
        let unit = singleUnit([kind << 1, 1, 0, 0], order: order)
        switch stream.add(makePacket(unit, sequence: sequence, source: 1000 + strip)) {
        case .incomplete: return "incomplete"
        case .lost: return "lost"
        case .picture(let picture): return "picture \(picture.strip) \(picture.order)"
        }
    }

    func testAllStripsMakeOneSequence() {
        XCTAssertEqual(add(19, order: 65_535), "picture 0 65535")
        XCTAssertEqual(stream.source, 1000)
        XCTAssertFalse(stream.isIntact)
        for strip in 1...3 { XCTAssertEqual(add(1, order: UInt16(strip - 1), strip: UInt32(strip)), "picture \(strip) \(strip - 1)") }
        XCTAssertTrue(stream.isIntact)
        XCTAssertEqual(add(1, order: 9, sequence: 1), "lost")
        XCTAssertFalse(stream.isIntact)
    }

    func testLosses() {
        XCTAssertEqual(add(19, order: 0), "picture 0 0")
        let unfinished = makePacket(singleUnit([2, 1, 0, 0], order: 1), sequence: 5, source: 1000, ends: false)
        guard case .lost = stream.add(unfinished) else { return XCTFail("Not lost") }
        XCTAssertEqual(add(1, order: 1, sequence: 6), "lost")
        XCTAssertEqual(add(19, order: 2, sequence: 7), "picture 0 2")
        stream.waitForKeyFrame()
        XCTAssertEqual(add(1, order: 3, sequence: 8), "lost")
    }

    func testANewSourceStartsAgain() {
        XCTAssertEqual(add(19, order: 0), "picture 0 0")
        XCTAssertEqual(add(1, order: 1, strip: 50, sequence: 40), "lost")
        XCTAssertEqual(stream.source, 1050)
    }
}

final class RateMonitorTests: XCTestCase {
    private var monitor = RateMonitor()

    private func receive(timestamp: UInt32, at time: Double, source: UInt32 = 1) {
        monitor.received(makePacket([0], timestamp: timestamp), of: source, at: time)
    }

    func testReport() throws {
        XCTAssertNil(monitor.report(from: 9, at: 0, availableKilobits: RateEstimator.maximumKilobits))
        receive(timestamp: 0x0012_3400, at: 10)
        receive(timestamp: 0x0012_3400, at: 10)
        let report = try XCTUnwrap(monitor.report(from: 9, at: 10.25, availableKilobits: RateEstimator.maximumKilobits))
        let clock = Int(10.25 * 1024)
        XCTAssertEqual(
            report, Data([0x80, 204, 0, 7]) + be32(9, 0x5243_544C, 0x8500_0004, 0x1234_0000, 250, clock << 16, 2 << 16 | 60_000)
        )
        let heldLong = try XCTUnwrap(monitor.report(from: 9, at: 1000, availableKilobits: RateEstimator.maximumKilobits))
        XCTAssertEqual(heldLong[20..<24], be32(65_535))
    }

    func testDelayGrowsWithTheLag() {
        receive(timestamp: 0, at: 0)
        receive(timestamp: 24_000, at: 1)
        XCTAssertEqual(monitor.delay, 0)
        receive(timestamp: 48_000, at: 2.5)
        XCTAssertEqual(monitor.delay, 0.05 - 0.00005, accuracy: 1e-9)
        receive(timestamp: 72_000, at: 1)
        XCTAssertEqual(monitor.delay, 0)
    }

    func testRestart() {
        receive(timestamp: 0, at: 0)
        receive(timestamp: 24_000, at: 2)
        XCTAssertGreaterThan(monitor.delay, 0)
        receive(timestamp: 48_000, at: 100)
        XCTAssertEqual(monitor.delay, 0, "implausible lag")
        receive(timestamp: 72_000, at: 102)
        XCTAssertGreaterThan(monitor.delay, 0)
        receive(timestamp: 0, at: 103, source: 2)
        XCTAssertEqual(monitor.delay, 0, "new source")
    }
}
