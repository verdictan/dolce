import XCTest
@testable import Dolce

private func pixels(of picture: CVPixelBuffer) -> [UInt32] {
    CVPixelBufferLockBaseAddress(picture, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
    return (0..<CVPixelBufferGetHeight(picture)).flatMap { row in
        let line = CVPixelBufferGetBaseAddress(picture)! + row * CVPixelBufferGetBytesPerRow(picture)
        return Array(UnsafeBufferPointer(start: line.assumingMemoryBound(to: UInt32.self), count: CVPixelBufferGetWidth(picture)))
    }
}

final class FrameStoreTests: XCTestCase {
    func testStartsBlack() throws {
        XCTAssertEqual(readPixels(try FrameStore(width: 2, height: 2).texture), [0, 0, 0, 0])
    }

    func testOnlyChangedPixelsShow() throws {
        let store = try FrameStore(width: 2, height: 2)
        XCTAssertFalse(store.presentChanges())
        for index in 0..<4 { store.pixels[index] = UInt32(index + 1) }
        store.markChanged(PixelRectangle(x: 0, y: 0, width: 0, height: 1))
        XCTAssertFalse(store.presentChanges())
        store.markChanged(PixelRectangle(x: 1, y: 0, width: 1, height: 2))
        XCTAssertTrue(store.presentChanges())
        XCTAssertEqual(readPixels(store.texture), [0, 2, 0, 4])
    }

    func testManyChangesCopyAll() throws {
        let store = try FrameStore(width: 2, height: 1)
        (store.pixels[0], store.pixels[1]) = (7, 8)
        for _ in 0..<257 { store.markChanged(PixelRectangle(x: 0, y: 0, width: 1, height: 1)) }
        XCTAssertTrue(store.presentChanges())
        XCTAssertEqual(readPixels(store.texture), [7, 8])
    }

    func testCopyRow() throws {
        let store = try FrameStore(width: 3, height: 2)
        let rows: [UInt32] = [1, 2, 3, 4]
        rows.withUnsafeBytes {
            store.copyRow(from: $0, sourceRow: 1, rectangle: PixelRectangle(x: 1, y: 0, width: 2, height: 2))
            store.copyRow(from: $0, sourceRow: 0, rectangle: PixelRectangle(x: 0, y: 0, width: 0, height: 2))
        }
        XCTAssertEqual(Array(UnsafeBufferPointer(start: store.pixels, count: 6)), [0, 0, 0, 0, 3, 4])
    }

    func testSmallPicture() throws {
        let store = try FrameStore(columns: 4, rows: 2, desktop: (4, 2))
        for index in 0..<8 { store.pixels[index] = index % 4 < 2 ? 0x0010_2030 : 0x00FF_FFFF }
        let picture = try XCTUnwrap(SmallPicture.make(width: 4, height: 2, maximumWidth: 2) { x, y in
            let pixel = store.pixels[y * 4 + x]
            return SIMD3(Int32(pixel >> 16 & 0xFF), Int32(pixel >> 8 & 0xFF), Int32(pixel & 0xFF))
        })
        XCTAssertEqual(pixels(of: picture), [0xFF10_2030, 0xFFFF_FFFF])
        XCTAssertEqual(pixels(of: try XCTUnwrap(store.smallPicture())).prefix(2), [0xFF10_2030, 0xFF10_2030])
    }

    func testImpossibleSizes() {
        assertThrows(.desktopTooLarge) { try FrameStore(width: 0, height: 1) }
        assertThrows(.desktopTooLarge) { try FrameStore(width: 1, height: 16_385) }
        assertThrows(.desktopTooLarge) { try VideoSurface(VirtualDisplay(width: 16_385, height: 1)) }
    }
}

final class VideoSurfaceTests: XCTestCase {
    func testStripsKeepThePreviousPicture() throws {
        let surface = try VideoSurface(VirtualDisplay(width: 4, height: 4))
        XCTAssertEqual([surface.width, surface.height], [4, 4])
        XCTAssertTrue(surface.show([0: makePixelBuffer(width: 6, height: 2, brightness: 255), 1: makePixelBuffer(width: 4, height: 2, brightness: 0)]))
        XCTAssertTrue(surface.show([1: makePixelBuffer(width: 4, height: 2, brightness: 128)]))
        let pixels = readPixels(surface.texture)
        XCTAssertEqual(pixels[0], 0xFFFF_FFFF)
        XCTAssertEqual(pixels[15], 0xFF80_8080)
    }

    func testSmallPictureOfAllStrips() throws {
        let surface = try VideoSurface(VirtualDisplay(width: 4, height: 4))
        XCTAssertNil(surface.smallPicture())
        _ = surface.show([0: makePixelBuffer(width: 6, height: 2, brightness: 255)])
        XCTAssertNil(surface.smallPicture(), "One strip is missing")
        _ = surface.show([1: makePixelBuffer(width: 4, height: 2, brightness: 128)])
        let shown = pixels(of: try XCTUnwrap(surface.smallPicture()))
        XCTAssertEqual([shown[0], shown[15]], [0xFFFF_FFFF, 0xFF80_8080])
    }

    func testUnusableStrips() throws {
        let surface = try VideoSurface(VirtualDisplay(width: 4, height: 4))
        XCTAssertFalse(surface.show([0: makePixelBuffer(width: 2, height: 2, brightness: 0)]))
        XCTAssertFalse(surface.show([5: makePixelBuffer(width: 4, height: 2, brightness: 0)]))
    }

    func testASurfaceCanGoAwayBeforeTheDrawingCompletes() throws {
        let queue = Graphics.shared.queue
        let release = try XCTUnwrap(Graphics.shared.device.makeSharedEvent())
        let blocker = try XCTUnwrap(queue.makeCommandBuffer())
        blocker.encodeWaitForEvent(release, value: 1)
        blocker.commit()
        weak var surface: VideoSurface?
        try autoreleasepool {
            let shown = try VideoSurface(VirtualDisplay(width: 128, height: 128))
            XCTAssertTrue(shown.show([0: makePixelBuffer(width: 128, height: 128, brightness: 9)]))
            surface = shown
        }
        XCTAssertNil(surface)
        release.signaledValue = 1
        let last = try XCTUnwrap(queue.makeCommandBuffer())
        last.commit()
        last.waitUntilCompleted()
        XCTAssertEqual(last.status, .completed)
    }
}
