import CoreVideo
import XCTest
@testable import Dolce

final class VideoDecoderTests: XCTestCase {
    private func decode(_ decoder: VideoDecoder, _ picture: CodedPicture) throws -> UInt8? {
        let result = Mail<UInt8?>()
        try decoder.decode(picture) { image in
            result.post(image.map { image in
                CVPixelBufferLockBaseAddress(image, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
                XCTAssertEqual([CVPixelBufferGetWidth(image), CVPixelBufferGetHeight(image)], [128, 64])
                return CVPixelBufferGetBaseAddressOfPlane(image, 0)!.load(fromByteOffset: 1000, as: UInt8.self)
            })
        }
        return try result.next()
    }

    func testPictures() throws {
        let decoder = VideoDecoder()
        for (index, level) in VideoFixture.levels.enumerated() {
            let brightness = try XCTUnwrap(try decode(decoder, VideoFixture.picture(index)))
            XCTAssertEqual(Double(brightness), Double(level), accuracy: 3)
        }
        XCTAssertNotNil(try decode(decoder, VideoFixture.picture(0)))
    }

    func testNewParameterSetsReplaceTheSession() throws {
        let decoder = VideoDecoder()
        XCTAssertNotNil(try decode(decoder, VideoFixture.picture(0)))
        var changed = VideoFixture.picture(0)
        changed.units[2].append(0)
        XCTAssertNotNil(try decode(decoder, changed))
    }

    func testPicturesThatCannotBeDecoded() throws {
        let decoder = VideoDecoder()
        XCTAssertNil(try decode(decoder, VideoFixture.picture(1)), "no key frame")
        XCTAssertNotNil(try decode(decoder, VideoFixture.picture(0)))
        XCTAssertNil(try decode(decoder, CodedPicture()), "no image")
        var damaged = CodedPicture()
        damaged.units = [VideoFixture.parameterSets[0], [33 << 1, 1], [34 << 1, 1]]
        XCTAssertThrowsError(try decode(VideoDecoder(), damaged)) {
            guard case RFBError.videoUndecodable = $0 else { return XCTFail("\($0)") }
        }
    }
}

final class FrameComposerTests: XCTestCase {
    private let frames = Mail<VideoSurface>()
    private let scheduled = Mail<(pause: DispatchTimeInterval, work: @Sendable () -> Void)>()
    private lazy var surface = try! VideoSurface(VirtualDisplay(width: 8, height: 8))
    private lazy var composer = FrameComposer(
        surface: surface, schedule: { [scheduled] _, pause, work in scheduled.post((pause, work)) }, onFrame: frames.post
    )

    private func add(_ strips: some Sequence<Int>, timestamp: UInt32, codedSize: Int = 1, brightness: UInt8 = 255) {
        for strip in strips {
            let image = makePixelBuffer(width: 8, height: 2, brightness: brightness)
            composer.add(image, strip: strip, timestamp: timestamp, codedSize: codedSize, arrival: 0)
        }
        composer.queue.sync {}
    }

    private func brightnesses() -> [UInt32] {
        let pixels = readPixels(surface.texture)
        return (0..<4).map { pixels[$0 * 16] & 0xFF }
    }

    func testACompleteFrameShowsImmediately() throws {
        add(0..<4, timestamp: 1)
        XCTAssertTrue(try frames.next() === surface)
        XCTAssertEqual(brightnesses(), [255, 255, 255, 255])
        XCTAssertEqual(frames.count, 0)
    }

    func testAPauseShowsAPartOfAFrame() throws {
        add(0..<4, timestamp: 1)
        _ = try frames.next()
        for _ in 0..<3 { _ = try scheduled.next() }
        add([1], timestamp: 2, brightness: 0)
        add([2], timestamp: 2, codedSize: 20_000, brightness: 0)
        let (first, second) = (try scheduled.next(), try scheduled.next())
        XCTAssertEqual(first.pause, .milliseconds(1))
        XCTAssertEqual(second.pause, .milliseconds(4))
        composer.queue.sync(execute: first.work)
        XCTAssertEqual(frames.count, 0, "A newer strip came")
        composer.queue.sync(execute: second.work)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(brightnesses(), [255, 0, 0, 255])
    }

    func testANewTimestampShowsThePreviousStrips() {
        add([0, 1], timestamp: 1)
        add([2, 3], timestamp: 2)
        XCTAssertEqual(frames.count, 0, "Two strips were never shown")
        add([0], timestamp: 3)
        XCTAssertEqual(frames.count, 1)
    }

    func testAnImageOfTheWrongSizeDoesNotShow() {
        for strip in 0..<4 {
            composer.add(makePixelBuffer(width: 4, height: 2, brightness: 0), strip: strip, timestamp: 1, codedSize: 1, arrival: 0)
        }
        composer.queue.sync {}
        XCTAssertEqual(frames.count, 0)
    }

    func testDefaultSchedule() throws {
        let composer = FrameComposer(surface: surface, onFrame: frames.post)
        for strip in 0..<4 {
            composer.add(makePixelBuffer(width: 8, height: 2, brightness: 9), strip: strip, timestamp: UInt32(strip), codedSize: 1, arrival: 0)
        }
        XCTAssertTrue(try frames.next() === surface)
    }
}
