import QuartzCore
import XCTest
@testable import Dolce

@MainActor
final class DesktopRendererTests: XCTestCase {
    private let renderer = DesktopRenderer()

    private func makeStore(_ width: Int, _ height: Int, _ color: (Int) -> UInt32) throws -> FrameStore {
        let store = try FrameStore(width: width, height: height)
        for index in 0..<(width * height) { store.pixels[index] = color(index) }
        store.markChanged(store.bounds)
        XCTAssertTrue(store.presentChanges())
        return store
    }

    private func pixels(_ image: CGImage) -> [UInt32] {
        let data = image.dataProvider!.data! as Data
        return data.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
    }

    func testExactPicture() async throws {
        let store = try makeStore(4, 2) { 0xFF00_0000 | UInt32($0 * 20) }
        let picture = await renderer.picture(of: store, maximumWidth: 100)
        let image = try XCTUnwrap(picture)
        XCTAssertEqual([image.width, image.height], [4, 2])
        XCTAssertEqual(pixels(image), (0..<8).map { 0xFF00_0000 | UInt32($0 * 20) })
    }

    func testSmallPicture() async throws {
        let store = try makeStore(64, 32) { _ in 0xFF40_8020 }
        let picture = await renderer.picture(of: store, maximumWidth: 16)
        let image = try XCTUnwrap(picture)
        XCTAssertEqual([image.width, image.height], [16, 8])
        XCTAssertEqual(Set(pixels(image)), [0xFF40_8020])
    }

    private func makeLayer(_ width: Int, _ height: Int) -> CAMetalLayer {
        let layer = CAMetalLayer()
        layer.device = Graphics.shared.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = false
        layer.maximumDrawableCount = 2
        layer.drawableSize = CGSize(width: width, height: height)
        return layer
    }

    private func viewport(_ store: FrameStore, area: CGRect) -> Viewport {
        var viewport = Viewport()
        viewport.desktop = CGSize(width: store.width, height: store.height)
        viewport.area = area
        viewport.reset()
        return viewport
    }

    func testDraw() throws {
        let store = try makeStore(8, 8) { _ in 0xFF11_2233 }
        let layer = makeLayer(16, 16)
        let viewport = viewport(store, area: CGRect(x: 0, y: 0, width: 16, height: 16))
        XCTAssertTrue(renderer.draw(store, viewport: viewport, pointer: CGPoint(x: 4, y: 4), on: layer))
        renderer.setCursor(CursorShape(width: 0, height: 0, hotspotX: 0, hotspotY: 0, premultipliedBGRA: []))
        XCTAssertTrue(renderer.draw(store, viewport: viewport, pointer: .zero, on: layer))
        renderer.setCursor(CursorShape(width: 1, height: 1, hotspotX: 0, hotspotY: 0, premultipliedBGRA: [0xFFFF_FFFF]))
        XCTAssertTrue(renderer.draw(store, viewport: viewport, pointer: .zero, on: layer))
    }

    func testNothingToDraw() throws {
        let store = try makeStore(8, 8) { _ in 0 }
        let outside = viewport(store, area: CGRect(x: 100, y: 100, width: 16, height: 16))
        XCTAssertFalse(renderer.draw(store, viewport: outside, pointer: .zero, on: makeLayer(16, 16)))
        let noDevice = CAMetalLayer()
        XCTAssertFalse(renderer.draw(store, viewport: outside, pointer: .zero, on: noDevice))
    }
}
